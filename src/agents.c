// Knows what every Claude Code session on this Mac is doing, for the pill in the ribbon.
//   agents hook          Claude Code runs this on its events (bin/claude-pill sets it up)
//   agents pill [WIDTH]  the pill
//   agents menu CLIENT   a click on it: jumps to the one that waits, or lists all of them
//   agents seen PANE     you looked at this pane, so "done" is no news any more
// Each session has a small file in ~/.cache/rice/claude, named after its process.
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <libproc.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

enum { READY, WORKING, ASKS, PERMISSION, DONE, FAILED, STATES };
static const char *names[] = {"ready", "working", "asks", "permission", "done", "failed"};
typedef struct {
  int pid, state;
  long born, since; // when the process started, and this state
  char pane[32], dir[1024], id[64], label[256], detail[256], agent[64];
} session;

static char folder[1024];

static long born(int pid) { // process numbers are used again, so the time tells them apart
  struct proc_bsdinfo b;
  return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &b, sizeof b) == sizeof b ? (long)b.pbi_start_tvsec : 0;
}

// ---- The files ----

static void line(FILE *f, char *into, size_t size) {
  if (!fgets(into, (int)size, f)) into[0] = 0;
  into[strcspn(into, "\n")] = 0;
}
static int load(int pid, session *s) {
  char path[1100], number[64];
  memset(s, 0, sizeof *s);
  s->pid = pid;
  snprintf(path, sizeof path, "%s/%d", folder, pid);
  FILE *f = fopen(path, "r");
  if (!f) return 0;
  line(f, number, sizeof number);
  for (int i = 0; i < STATES; i++) if (!strcmp(number, names[i])) s->state = i;
  line(f, number, sizeof number); s->since = atol(number);
  line(f, number, sizeof number); s->born = atol(number);
  line(f, s->pane, sizeof s->pane);
  line(f, s->dir, sizeof s->dir);
  line(f, s->id, sizeof s->id);
  line(f, s->label, sizeof s->label);
  line(f, s->detail, sizeof s->detail);
  line(f, s->agent, sizeof s->agent);
  fclose(f);
  return 1;
}
static void save(const session *s) {
  char path[1100], fresh[1110];
  snprintf(path, sizeof path, "%s/%d", folder, s->pid);
  snprintf(fresh, sizeof fresh, "%s.new", path);
  FILE *f = fopen(fresh, "w");
  if (!f) return;
  fprintf(f, "%s\n%ld\n%ld\n%s\n%s\n%s\n%s\n%s\n%s\n", names[s->state], s->since, s->born, s->pane, s->dir, s->id, s->label, s->detail, s->agent);
  if (!fclose(f)) rename(fresh, path);
}

// A command that you allowed runs as a child of Claude Code, but nothing says so until it ends
static int runs_something(const session *s) {
  int all[256], n = proc_listchildpids(s->pid, all, sizeof all);
  for (int i = 0; i < n && i < 256; i++) if (born(all[i]) > s->since) return 1;
  return 0;
}

static int all_sessions(session *out, int most) {
  DIR *d = opendir(folder);
  struct dirent *e;
  int n = 0;
  while (d && n < most && (e = readdir(d))) {
    int pid = atoi(e->d_name);
    if (pid <= 0 || strchr(e->d_name, '.')) continue;
    if (!load(pid, &out[n])) continue;
    if (born(pid) != out[n].born) { // it ended without saying so
      char path[1100];
      snprintf(path, sizeof path, "%s/%d", folder, pid);
      unlink(path);
      continue;
    }
    if (out[n].state == PERMISSION && runs_something(&out[n])) out[n].state = WORKING;
    n++;
  }
  if (d) closedir(d);
  return n;
}

// ---- Just enough JSON ----

static const char *space(const char *p) { while (*p && isspace((unsigned char)*p)) p++; return p; }
static const char *past_string(const char *p) { // p is at the opening quote
  for (p++; *p && *p != '"'; p++) if (*p == '\\' && p[1]) p++;
  return *p ? p + 1 : p;
}
static const char *past(const char *p) { // after any value
  p = space(p);
  if (*p == '"') return past_string(p);
  if (*p == '{' || *p == '[') {
    int deep = 0;
    do {
      if (*p == '"') { p = past_string(p); continue; }
      if (*p == '{' || *p == '[') deep++;
      if (*p == '}' || *p == ']') deep--;
      if (*p) p++;
    } while (*p && deep);
    return p;
  }
  while (*p && !strchr(",}]", *p) && !isspace((unsigned char)*p)) p++;
  return p;
}
static const char *find(const char *p, const char *key) { // the value of a key in an object, or NULL
  if (!p || *(p = space(p)) != '{') return NULL;
  size_t n = strlen(key);
  for (p = space(p + 1); *p == '"';) {
    const char *name = p + 1, *end = past_string(p);
    p = space(end);
    if (*p != ':') return NULL;
    p = space(p + 1);
    if ((size_t)(end - name - 1) == n && !strncmp(name, key, n)) return p;
    p = space(past(p));
    if (*p == ',') p = space(p + 1);
  }
  return NULL;
}
static const char *first(const char *p) { // the first thing in a list
  if (!p || *(p = space(p)) != '[') return NULL;
  p = space(p + 1);
  return *p == ']' ? NULL : p;
}
static int is(const char *p, const char *word) { size_t n = strlen(word); return p && *p == '"' && !strncmp(p + 1, word, n) && p[n + 1] == '"'; }

// Copies a string as one line without anything that tmux or the terminal would obey.
static void text(const char *p, char *out, size_t size) {
  size_t n = 0;
  if (p && *p == '"') for (p++; *p && *p != '"' && n + 5 < size; p++) {
    unsigned c = (unsigned char)*p;
    if (c == '\\') {
      c = (unsigned char)*++p;
      if (!c) break;
      if (c == 'u') {
        unsigned v = 0, low = 0;
        if (sscanf(p + 1, "%4x", &v) != 1) break;
        p += 4;
        if (v >= 0xd800 && v < 0xdc00 && p[1] == '\\' && p[2] == 'u' && sscanf(p + 3, "%4x", &low) == 1) v = 0x10000 + ((v - 0xd800) << 10) + (low - 0xdc00), p += 6;
        if (v < 0x20 || (v >= 0x7f && v < 0xa0) || v == '#' || (v >= 0xd800 && v < 0xe000) || (v >= 0x200e && v <= 0x202e)) { if (n && out[n - 1] != ' ') out[n++] = ' '; continue; }
        if (v < 0x80) out[n++] = (char)v;
        else if (v < 0x800) out[n++] = (char)(0xc0 | v >> 6), out[n++] = (char)(0x80 | (v & 63));
        else if (v < 0x10000) out[n++] = (char)(0xe0 | v >> 12), out[n++] = (char)(0x80 | (v >> 6 & 63)), out[n++] = (char)(0x80 | (v & 63));
        else out[n++] = (char)(0xf0 | v >> 18), out[n++] = (char)(0x80 | (v >> 12 & 63)), out[n++] = (char)(0x80 | (v >> 6 & 63)), out[n++] = (char)(0x80 | (v & 63));
        continue;
      }
      if (c == 'n' || c == 't' || c == 'r' || c == 'b' || c == 'f') c = ' ';
    }
    if (c < 0x20 || c == 0x7f || c == '#') c = ' ';
    if (c == ' ' && (!n || out[n - 1] == ' ')) continue;
    out[n++] = (char)c;
  }
  while (n && (((unsigned char)out[n - 1] & 0xc0) == 0x80) && n + 5 >= size) n--; // not half a letter
  if (n && (unsigned char)out[n - 1] >= 0xc0) n--;
  while (n && out[n - 1] == ' ') n--;
  out[n] = 0;
}

// ---- Telling tmux ----

// The ribbon is drawn again at once. When a session is done and you are looking at it, that is no news.
static void tell(const session *s) {
  if (!getenv("TMUX") || fork()) return;
  setsid();
  int null = open("/dev/null", O_RDWR);
  for (int i = 0; i < 3; i++) dup2(null, i);
  setenv("PANE", s->state == DONE || s->state == FAILED ? s->pane : "", 1);
  execl("/bin/sh", "sh", "-c",
        "PATH=/opt/homebrew/bin:/usr/local/bin:$PATH\n"
        "[ -n \"$PANE\" ] && tmux list-clients -F '#{client_flags} #{pane_id}' | grep -q \"focused.* $PANE\\$\" && \"$HOME/.cache/rice/agents\" seen \"$PANE\"\n"
        "tmux list-clients -F '#{client_name}' | while read -r c; do tmux refresh-client -S -t \"$c\"; done", (char *)NULL);
  _exit(1);
}

static int hook(void) {
  // Everything has to be read, or Claude Code would complain. Results of tools can be large.
  size_t size = 1 << 16, n = 0;
  char *in = malloc(size + 1), rest[65536];
  ssize_t got;
  while (in && (got = read(0, n < size ? in + n : rest, n < size ? size - n : sizeof rest)) > 0)
    if (n < size && (n += (size_t)got) == size && size < 1 << 24) { char *more = realloc(in, (size *= 4) + 1); if (!more) return 0; in = more; }
  const char *pane = getenv("TMUX_PANE");
  if (!in || !pane || !*pane) return 0; // not in tmux, so nobody could jump there
  in[n] = 0;
  const char *event = find(in, "hook_event_name"), *tool = find(in, "tool_name");
  char agent[64];
  text(find(in, "agent_id"), agent, sizeof agent);

  session s;
  int pid = getppid(), known = load(pid, &s);
  if (known && s.born != born(pid)) known = 0;
  if (!known) { memset(&s, 0, sizeof s); s.pid = pid; s.born = born(pid); }
  if (!s.born) return 0;
  int was = s.state, now = was;
  char label[256] = "", detail[256] = "";

  if (is(event, "SessionStart")) {
    if (is(find(in, "source"), "compact") && known) return 0; // it tidies up while it works
    now = READY;
    text(find(in, "session_title"), label, sizeof label);
    snprintf(s.label, sizeof s.label, "%s", label);
  } else if (is(event, "UserPromptSubmit")) {
    now = WORKING;
    text(find(in, "prompt"), label, sizeof label);
    if (*label && *label != '<') snprintf(s.label, sizeof s.label, "%s", label); // < is a message of Claude Code itself
  } else if (is(event, "PreToolUse")) {
    now = ASKS;
    const char *question = find(first(find(find(in, "tool_input"), "questions")), "question");
    if (question) text(question, detail, sizeof detail);
    else snprintf(detail, sizeof detail, "Is this plan all right?");
  } else if (is(event, "Elicitation")) {
    now = ASKS;
    text(find(in, "message"), detail, sizeof detail);
  } else if (is(event, "PermissionRequest")) {
    if (is(tool, "AskUserQuestion") || is(tool, "ExitPlanMode")) return 0;
    now = PERMISSION;
    char name[64];
    text(tool, name, sizeof name);
    snprintf(detail, sizeof detail, "May it use %s?", *name ? name : "a tool");
  } else if (is(event, "PostToolUse") || is(event, "PostToolUseFailure") || is(event, "PermissionDenied") || is(event, "ElicitationResult")) {
    if (was == WORKING || strcmp(agent, s.agent)) return 0; // another agent went on, the question is still there
    now = WORKING;
  } else if (is(event, "Stop")) {
    now = DONE;
    // Agents of its own that still run will wake it up again
    for (const char *t = first(find(in, "background_tasks")); t && *t == '{';) {
      const char *type = find(t, "type");
      if (is(type, "subagent") || is(type, "workflow") || is(type, "teammate")) now = WORKING;
      t = space(past(t));
      t = *t == ',' ? space(t + 1) : NULL;
    }
  } else if (is(event, "StopFailure")) {
    now = FAILED;
    text(find(in, "last_assistant_message"), detail, sizeof detail);
  } else if (is(event, "Interrupt")) {
    now = READY;
  } else if (is(event, "SessionEnd")) {
    const char *why = find(in, "reason");
    if (!is(why, "clear") && !is(why, "resume")) {
      char path[1100];
      snprintf(path, sizeof path, "%s/%d", folder, pid);
      unlink(path);
      tell(&s);
      return 0;
    }
    now = READY;
  } else return 0;

  s.state = now;
  if (now != was || !known || now == WORKING) s.since = now == WORKING && was == WORKING && known && !is(event, "UserPromptSubmit") ? s.since : time(NULL);
  snprintf(s.pane, sizeof s.pane, "%s", pane);
  snprintf(s.detail, sizeof s.detail, "%s", detail);
  snprintf(s.agent, sizeof s.agent, "%s", now == PERMISSION ? agent : "");
  text(find(in, "cwd"), s.dir, sizeof s.dir);
  text(find(in, "session_id"), s.id, sizeof s.id);
  save(&s);
  if (now != was || !known) tell(&s);
  return 0;
}

// ---- The pill and the menu ----

static int rank(const session *s) { return (int[]){4, 3, 0, 0, 2, 1}[s->state]; }
static int by_rank(const void *a, const void *b) {
  int d = rank(a) - rank(b);
  return d ? d : (int)(((const session *)b)->since - ((const session *)a)->since);
}

static void pill(int width) {
  static session all[128];
  int count[STATES] = {0}, n = all_sessions(all, 128), words = width >= 170;
  for (int i = 0; i < n; i++) count[all[i].state]++;
  int asks = count[ASKS] + count[PERMISSION];
  if (!asks && !count[WORKING] && !count[DONE] && !count[FAILED]) return;
  const char *bg = asks ? "#ffdb7d" : "#222c4a", *sep = "";
  printf("#[range=user|agents]#[fg=%s]\ue0b6#[bg=%s]#[fg=%s]\U000f06a9 ", bg, bg, asks ? "#0b1020" : "#b084f0");
  struct { int n; const char *icon, *word, *color; } part[] = {
      {asks, "\U000f02d7", asks == 1 ? "waits for you" : "wait for you", "#0b1020"},
      {count[FAILED], "\U000f0026", "failed", asks ? "#a02040" : "#ff6b7d"},
      {count[DONE], "\U000f012c", "done", asks ? "#0b1020" : "#7fd6a0"},
      {count[WORKING], "\U000f051f", "working", asks ? "#4a4060" : "#9aa7c7"}};
  for (int i = 0; i < 4; i++) {
    if (!part[i].n) continue;
    if (words) printf("%s#[fg=%s]%d %s", sep, part[i].color, part[i].n, part[i].word);
    else printf("%s#[fg=%s]%s %d", sep, part[i].color, part[i].icon, part[i].n);
    sep = words ? " · " : "  ";
  }
  printf("#[bg=default]#[fg=%s]\ue0b4#[norange] ", bg);
}

static void ago(long since, char *out, size_t size) {
  long s = time(NULL) - since;
  if (s < 60) snprintf(out, size, "just now");
  else if (s < 3600) snprintf(out, size, "%ld min", s / 60);
  else if (s < 86400) snprintf(out, size, "%ld h %ld min", s / 3600, s / 60 % 60);
  else snprintf(out, size, "%ld days", s / 86400);
}
static void cut(char *s, int most) { // to a number of letters
  int n = 0;
  for (char *p = s; *p; p++) if (((unsigned char)*p & 0xc0) != 0x80 && n++ == most) { snprintf(p, 4, "…"); return; }
}

static int menu(const char *client) {
  static session all[128];
  static char words[600][400];
  char *argv[640];
  int n = all_sessions(all, 128), a = 0, w = 0, asks = 0, news = 0;
  const char *home = getenv("HOME");
  for (int i = 0; i < n; i++) asks += all[i].state == ASKS || all[i].state == PERMISSION, news += all[i].state == DONE || all[i].state == FAILED;
  qsort(all, (size_t)n, sizeof *all, by_rank);
  setenv("PATH", "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin", 1);
  if (asks == 1 || (!asks && news == 1)) { // only one that wants you
    char go[1024];
    snprintf(go, sizeof go, "%s/dotfiles/bin/goto", home);
    execl(go, go, all[0].pane, client, (char *)NULL);
    return 1;
  }
#define ADD(...) (snprintf(words[w], sizeof words[w], __VA_ARGS__), argv[a++] = words[w++])
  argv[a++] = "tmux"; argv[a++] = "display-menu"; argv[a++] = "-M"; argv[a++] = "-O"; argv[a++] = "-c"; ADD("%s", client);
  argv[a++] = "-x"; argv[a++] = "R"; argv[a++] = "-y"; argv[a++] = "S"; argv[a++] = "-b"; argv[a++] = "rounded";
  argv[a++] = "-S"; argv[a++] = "fg=magenta"; argv[a++] = "-H"; argv[a++] = "bg=#2a3560,fg=#dde4f5"; argv[a++] = "-T"; argv[a++] = " Claude Code ";
  static const char *icon[] = {"\U000f0130", "\U000f051f", "\U000f02d7", "\U000f02d7", "\U000f012c", "\U000f0026"};
  static const char *color[] = {"#7785a6", "#9aa7c7", "#ffdb7d", "#ffdb7d", "#7fd6a0", "#ff6b7d"};
  for (int i = 0; i < n && i < 30; i++) {
    session *s = &all[i];
    char when[64], key[4] = "";
    const char *dir = strrchr(s->dir, '/');
    ago(s->since, when, sizeof when);
    if (!*s->label) snprintf(s->label, sizeof s->label, "New conversation");
    cut(s->label, 46);
    if (i < 9) snprintf(key, sizeof key, "%d", i + 1);
    ADD("#[fg=%s]%s#[default] %s #[fg=#7785a6] %s, %s", color[s->state], icon[s->state], s->label, home && !strcmp(s->dir, home) ? "~" : dir ? dir + 1 : s->dir, when);
    ADD("%s", key);
    ADD("run-shell -b \"$HOME/dotfiles/bin/goto '%s' '%s'\"", s->pane, client);
    if (*s->detail && s->state != READY) { // a line of its own that can't be chosen
      cut(s->detail, 60);
      ADD("-  #[fg=%s]%s", color[s->state], s->detail);
      argv[a++] = ""; argv[a++] = "";
    }
  }
  if (!n) { ADD("-No Claude Code is open"); argv[a++] = ""; argv[a++] = ""; }
  argv[a] = NULL;
  execvp("tmux", argv);
  return 1;
}

static int seen(const char *pane) {
  static session all[128];
  int n = all_sessions(all, 128), changed = 0;
  for (int i = 0; i < n; i++) if (!strcmp(all[i].pane, pane) && (all[i].state == DONE || all[i].state == FAILED)) all[i].state = READY, save(&all[i]), changed = 1;
  if (changed) { session none = {0}; tell(&none); }
  return 0;
}

int main(int argc, char **argv) {
  const char *home = getenv("HOME"), *what = argc > 1 ? argv[1] : "", *where = getenv("RICE_AGENTS");
  if (!home) return 0;
  umask(077);
  if (where) snprintf(folder, sizeof folder, "%s", where); // for tests
  else snprintf(folder, sizeof folder, "%s/.cache/rice/claude", home);
  mkdir(folder, 0700);
  signal(SIGCHLD, SIG_IGN);
  if (!strcmp(what, "hook")) return hook();
  if (!strcmp(what, "pill")) { pill(argc > 2 ? atoi(argv[2]) : 0); return 0; }
  if (!strcmp(what, "menu") && argc > 2) return menu(argv[2]);
  if (!strcmp(what, "seen") && argc > 2) return seen(argv[2]);
  if (!strcmp(what, "list")) { // for scripts and bin/keep: pane, state, id, folder
    static session all[128];
    for (int i = 0, n = all_sessions(all, 128); i < n; i++) printf("%s\t%s\t%s\t%s\n", all[i].pane, names[all[i].state], all[i].id, all[i].dir);
    return 0;
  }
  fprintf(stderr, "usage: agents hook | pill [width] | menu client | seen pane | list\n");
  return 1;
}
