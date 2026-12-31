// Prints processor, memory and battery use, the live cricket score, what is playing and unread
// WhatsApp chats, for the tmux ribbon.
// One small program instead of the dozen that ps, vm_stat, pmset and awk need.
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/ps/IOPSKeys.h>
#include <IOKit/ps/IOPowerSources.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

static int ticks(uint64_t *busy, uint64_t *total) {
  host_cpu_load_info_data_t c;
  mach_msg_type_number_t n = HOST_CPU_LOAD_INFO_COUNT;
  if (host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, (host_info_t)&c, &n)) return -1;
  uint64_t used = (uint64_t)c.cpu_ticks[CPU_STATE_USER] + c.cpu_ticks[CPU_STATE_SYSTEM] + c.cpu_ticks[CPU_STATE_NICE];
  *busy = used;
  *total = used + c.cpu_ticks[CPU_STATE_IDLE];
  return 0;
}

static int memory(void) {
  vm_statistics64_data_t v;
  mach_msg_type_number_t n = HOST_VM_INFO64_COUNT;
  uint64_t size = 0;
  size_t len = sizeof size;
  if (host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&v, &n)) return -1;
  if (sysctlbyname("hw.memsize", &size, &len, NULL, 0) || !size) return -1;
  uint64_t pages = (uint64_t)v.internal_page_count + v.wire_count + v.compressor_page_count - v.purgeable_count;
  return (int)(pages * vm_kernel_page_size * 100 / size);
}

static int battery(int *charging) {
  CFTypeRef info = IOPSCopyPowerSourcesInfo();
  CFArrayRef list = info ? IOPSCopyPowerSourcesList(info) : NULL;
  int percent = -1;
  for (CFIndex i = 0; list && i < CFArrayGetCount(list); i++) {
    CFDictionaryRef d = IOPSGetPowerSourceDescription(info, CFArrayGetValueAtIndex(list, i));
    CFStringRef type = d ? CFDictionaryGetValue(d, CFSTR(kIOPSTypeKey)) : NULL;
    if (!type || !CFEqual(type, CFSTR(kIOPSInternalBatteryType))) continue;
    int now = 0, max = 100;
    CFNumberRef a = CFDictionaryGetValue(d, CFSTR(kIOPSCurrentCapacityKey)), b = CFDictionaryGetValue(d, CFSTR(kIOPSMaxCapacityKey));
    if (a) CFNumberGetValue(a, kCFNumberIntType, &now);
    if (b) CFNumberGetValue(b, kCFNumberIntType, &max);
    CFStringRef state = CFDictionaryGetValue(d, CFSTR(kIOPSPowerSourceStateKey));
    *charging = state && CFEqual(state, CFSTR(kIOPSACPowerValue));
    percent = max ? now * 100 / max : 0;
    break;
  }
  if (list) CFRelease(list);
  if (info) CFRelease(info);
  return percent;
}

// Starts a program of its own, which tmux must not wait for.
static void start(const char *path, const char *what) {
  fflush(stdout);
  if (fork()) return;
  setsid();
  int null = open("/dev/null", O_RDWR);
  for (int i = 0; i < 3; i++) dup2(null, i);
  execl(path, path, what, (char *)NULL);
  _exit(1);
}

// The live cricket score. bin/cricket writes it down together with the time of
// the next look, so this only reads a small file and starts that look when due.
static void cricket(void) {
  const char *home = getenv("HOME");
  char path[1024], text[512] = "";
  long due = 0;
  if (!home) return;
  snprintf(path, sizeof path, "%s/.cache/rice/cricket/ribbon", home);
  FILE *f = fopen(path, "r");
  if (f) {
    if (fscanf(f, "%ld", &due) == 1 && fgetc(f) == '\n' && fgets(text, sizeof text, f)) fputs(text, stdout);
    fclose(f);
  }
  fflush(stdout);
  if (time(NULL) < due) return;
  snprintf(path, sizeof path, "%s/dotfiles/bin/cricket", home);
  start(path, "ribbon");
}

// What is playing, with buttons (tmux.conf says what a click on each range does). The
// listener writes it down and wakes tmux when it changes, see music/listen.js. The part
// of the title that has played has a brighter background.
static void music(void) {
  const char *home = getenv("HOME");
  char path[1024], line[11][1024] = {{0}};
  if (!home) return;
  snprintf(path, sizeof path, "%s/.cache/rice/music/asked", home); // the listener ends when nobody asks any more
  int fd = open(path, O_CREAT | O_WRONLY | O_CLOEXEC, 0600);
  if (fd >= 0) futimes(fd, NULL), close(fd);
  snprintf(path, sizeof path, "%s/.cache/rice/music/lock", home);
  fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0600);
  int alone = !flock(fd, LOCK_EX | LOCK_NB) || fd < 0;
  if (fd >= 0) close(fd);
  snprintf(path, sizeof path, "%s/.cache/rice/music/now", home);
  FILE *f = alone ? NULL : fopen(path, "r"); // without a listener it may be old
  int lines = 0;
  while (f && lines < 11 && fgets(line[lines], sizeof line[0], f)) line[lines][strcspn(line[lines], "\n")] = 0, lines++;
  if (f) fclose(f);
  if (alone) {
    snprintf(path, sizeof path, "%s/.cache/rice/player", home);
    start(path, "listen");
  }
  if (lines < 10) return;
  struct timeval now;
  gettimeofday(&now, NULL);
  int playing = !strcmp(line[0], "playing");
  double length = atof(line[4]), since = now.tv_sec - atof(line[6]), place = atof(line[5]) + (playing ? since * (lines > 10 ? atof(line[10]) : 1) : 0);
  if (!playing && since > 600) return; // paused and forgotten

  // Websites choose their titles, so nothing in them may mean something to tmux
  char name[2100];
  snprintf(name, sizeof name, "%s%s%s", line[1], line[2][0] ? " · " : "", line[2]);
  int cells = 0, end = 0, most = 30, starts[64], n = 0, more = 0;
  for (unsigned char *c = (unsigned char *)name; c[end];) {
    int size = c[end] < 0x80 ? 1 : c[end] < 0xe0 ? 2 : c[end] < 0xf0 ? 3 : 4, wide = size == 4 || (size == 3 && c[end] >= 0xe3) ? 2 : 1;
    if (cells + wide > most || n > 60) { more = 1; break; }
    if (c[end] == '#' || c[end] == '`' || c[end] < 0x20) c[end] = ' ';
    starts[n++] = end; cells += wide;
    for (int i = 0; i < size && c[end]; i++) end++;
  }
  starts[n] = end;
  int done = length > 0 ? (int)(n * place / length + .5) : 0;
  if (done > n) done = n;
  if (done < 0) done = 0;
  const char *text = playing ? "#dde4f5" : "#7785a6";
  printf("#[range=user|music]#[fg=#222c4a]\ue0b6#[bg=#222c4a]#[fg=#ff6fb5]\U000f075a #[fg=%s]#[bg=#4a3a78]%.*s#[bg=#222c4a]%.*s%s#[norange]", text, starts[done], name, end - starts[done], name + starts[done], more ? "…" : "");
  printf(" #[range=user|mprev]#[fg=%s] \U000f04ae #[norange]#[range=user|mtoggle]#[fg=#ff6fb5] %s #[norange]#[range=user|mnext]#[fg=%s] \U000f04ad#[norange]#[bg=default]#[fg=#222c4a]\ue0b4 ",
         strstr(line[9], "PreviousTrack") ? "#9aa7c7" : "#3a4668", playing ? "\U000f03e4" : "\U000f040a", strstr(line[9], "NextTrack") ? "#9aa7c7" : "#3a4668");
}

// How many WhatsApp chats have something new. wa (a program of its own) writes the number
// down and runs wa/on-unread when it changes. It stays connected while this touches "asked".
static void whatsapp(void) {
  const char *home = getenv("HOME"), *other = getenv("WA_HOME");
  char dir[1024], path[1100];
  int chats = 0, mentions = 0, linked = 1;
  if (!home) return;
  if (other) snprintf(dir, sizeof dir, "%s", other);
  else snprintf(dir, sizeof dir, "%s/.local/share/wa", home);
  snprintf(path, sizeof path, "%s/keys.db", dir);
  if (access(path, F_OK)) return; // never used
  snprintf(path, sizeof path, "%s/unread", dir);
  FILE *f = fopen(path, "r");
  if (f) {
    if (fscanf(f, "%d %d %d", &chats, &mentions, &linked) < 3) chats = 0;
    fclose(f);
  }
  if (linked && chats > 0)
    printf("#[range=user|whatsapp]#[fg=#222c4a]\ue0b6#[bg=#222c4a]#[fg=#7fd6a0]\U000f05a3 #[fg=#dde4f5]%s%d#[bg=default]#[fg=#222c4a]\ue0b4#[norange] ", mentions > 0 ? "@ " : "", chats);
  // Easy mode saves battery: then the number is only right while wa is open
  snprintf(path, sizeof path, "%s/.local/state/rice/easy.conf", home);
  if (!linked || !access(path, F_OK)) return;
  snprintf(path, sizeof path, "%s/asked", dir);
  int fd = open(path, O_CREAT | O_WRONLY | O_CLOEXEC, 0600);
  if (fd >= 0) futimes(fd, NULL), close(fd);
  snprintf(path, sizeof path, "%s/lock", dir);
  fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0600);
  int alone = fd >= 0 && !flock(fd, LOCK_EX | LOCK_NB);
  if (fd >= 0) close(fd);
  snprintf(path, sizeof path, "%s/.local/bin/wa", home);
  if (alone && !access(path, X_OK)) start(path, "serve");
}

// Once a minute bin/keep writes down which windows are open, to bring them back after a restart.
static void keep(void) {
  const char *home = getenv("HOME");
  char path[1024];
  struct stat s;
  if (!home) return;
  snprintf(path, sizeof path, "%s/.local/state/rice/keep/off", home);
  if (!access(path, F_OK)) return;
  snprintf(path, sizeof path, "%s/.local/state/rice/keep/now", home);
  if (!stat(path, &s) && time(NULL) - s.st_mtime < 60) return;
  snprintf(path, sizeof path, "%s/dotfiles/bin/keep", home);
  start(path, "save");
}

int main(int argc, char **argv) {
  if (argc > 1 && !strcmp(argv[1], "whatsapp")) {
    whatsapp();
    return 0;
  }
  if (argc > 1 && !strcmp(argv[1], "cricket")) {
    cricket();
    return 0;
  }
  if (argc > 1 && !strcmp(argv[1], "music")) {
    music();
    return 0;
  }
  if (argc > 1 && !strcmp(argv[1], "battery")) {
    int charging = 0, p = battery(&charging);
    if (p < 0) return 0;
    const char *icon = charging ? "\U000f0084" : p >= 90 ? "\U000f0079" : p >= 60 ? "\U000f0080" : p >= 30 ? "\U000f007d" : "\U000f007a";
    printf("%s %d%%", icon, p);
    return 0;
  }
  keep();
  uint64_t b0, t0, b1, t1;
  int cpu = 0;
  if (!ticks(&b0, &t0)) {
    usleep(300000); // asleep, so measuring costs nothing
    if (!ticks(&b1, &t1) && t1 > t0) cpu = (int)((b1 - b0) * 100 / (t1 - t0));
  }
  printf("\U000f0ee0 %d%%  \U000f035b %d%%", cpu, memory());
  return 0;
}
