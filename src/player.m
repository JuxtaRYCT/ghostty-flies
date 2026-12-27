// What is playing: lyrics over a landscape of dots, the panel of the dashboard, and the controls.
//   player                      the full view, what "music" shows (bin/music)
//   player panel                the small one for the dashboard
//   player toggle|next|prev|shuffle|repeat     controls whatever plays
//   player seek SECONDS         +10 and -10 move, 90 goes there
//   player now                  what plays, as plain text
//   player listen               becomes the listener (music/listen.js), unless one is running
//   player frame FILE COLS ROWS SECONDS   one picture as raw RGBA, to look at while changing this file
// Letters and dots are real pixels in text cells (the kitty graphics protocol), as in src/logo.c.
#import <AppKit/AppKit.h>
#import <CoreAudio/CoreAudio.h>
#include <AudioToolbox/AudioServices.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <math.h>
#include <sys/event.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <termios.h>
#include <wchar.h>

typedef struct { float r, g, b; } rgb;
static const rgb PINK = {1, .435, .710}, VIOLET = {.690, .518, .941}, BLUE = {.431, .659, 1}, WHITE = {1, .97, 1}, MIST = {.62, .69, .86};
static float clampf(float x, float a, float b) { return x < a ? a : x > b ? b : x; }
static float ease(float a, float b, float x) { x = clampf((x - a) / (b - a), 0, 1); return x * x * (3 - 2 * x); }
static rgb mix(rgb a, rgb b, float t) { return (rgb){a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t}; }
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static double date(void) { struct timeval t; gettimeofday(&t, NULL); return t.tv_sec + t.tv_usec / 1e6; }

// ---- What is playing ----
static NSString *folder; // ~/.cache/rice/music
static struct { BOOL any, playing; NSString *title, *artist, *album, *bundle, *app, *can; double length, place, at, speed; } song;

static void read_song(void) {
  NSString *text = [NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"now"] encoding:NSUTF8StringEncoding error:nil];
  NSArray<NSString *> *l = [text componentsSeparatedByString:@"\n"];
  song.any = l.count >= 10;
  if (!song.any) { song.playing = NO; song.title = song.artist = song.album = song.bundle = song.app = song.can = @""; song.length = song.place = 0; return; }
  song.playing = [l[0] isEqual:@"playing"];
  song.title = l[1]; song.artist = l[2]; song.album = l[3];
  song.length = l[4].doubleValue; song.place = l[5].doubleValue; song.at = l[6].doubleValue;
  song.bundle = l[7]; song.app = l[8]; song.can = l[9];
  song.speed = l.count > 11 ? l[10].doubleValue : 1; // videos can run faster
}
static double place(void) { // seconds into the song
  double p = song.place + (song.playing ? (date() - song.at) * song.speed : 0);
  return p < 0 ? 0 : song.length > 0 && p > song.length ? song.length : p;
}
static BOOL can(NSString *what) { return [song.can containsString:what]; }
static int mode_of(NSString *what) { // of shuffle or repeat: 1 is off
  NSRange r = [song.can rangeOfString:[what stringByAppendingString:@"="]];
  return r.length ? [song.can substringFromIndex:NSMaxRange(r)].intValue : 1;
}
// For tests, RICE_MUSIC names another folder. Then nothing is controlled, only written to "sent" there.
static BOOL only_noted(NSString *what) {
  if (!getenv("RICE_MUSIC")) return NO;
  FILE *f = fopen([folder stringByAppendingPathComponent:@"sent"].fileSystemRepresentation, "a");
  if (f) { fprintf(f, "%s\n", what.UTF8String); fclose(f); }
  return YES;
}
static void *remote(const char *name) {
  static void *lib;
  if (!lib) lib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
  return lib ? dlsym(lib, name) : NULL;
}
static void command(int number) {
  if (only_noted([NSString stringWithFormat:@"command %d", number])) return;
  Boolean (*send)(int, id) = remote("MRMediaRemoteSendCommand");
  if (send) send(number, nil);
}
static void go_to(double seconds) {
  seconds = fmax(0, song.length > 0 ? fmin(seconds, song.length - 1) : seconds);
  if (!song.any || only_noted([NSString stringWithFormat:@"seek %.1f", seconds])) return;
  void (*set)(double) = remote("MRMediaRemoteSetElapsedTime");
  if (set) set(seconds);
}
static void next_mode(NSString *what, const char *setter, int most) { // off, all, one
  int mode = mode_of(what), then = mode == 1 ? 3 : mode == 3 && most == 3 ? 2 : 1;
  if (only_noted([NSString stringWithFormat:@"%@ %d", what, then])) return;
  void (*set)(int) = remote(setter);
  if (set) set(then);
}
static BOOL control(const char *what) {
  if (!strcmp(what, "toggle")) command(2);
  else if (!strcmp(what, "next")) command(4);
  else if (!strcmp(what, "prev")) command(5);
  else if (!strcmp(what, "shuffle")) next_mode(@"SetShuffleMode", "MRMediaRemoteSetShuffleMode", 2);
  else if (!strcmp(what, "repeat")) next_mode(@"SetRepeatMode", "MRMediaRemoteSetRepeatMode", 3);
  else return NO;
  return YES;
}

static AudioObjectPropertyAddress loudness = {kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMain};
static AudioDeviceID speaker(void) {
  AudioDeviceID id = 0; UInt32 size = sizeof id;
  AudioObjectPropertyAddress a = {kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
  AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, &size, &id);
  return id;
}
static float volume(void) { // below 0 when the speaker has none, as over HDMI
  Float32 v = -1; UInt32 size = sizeof v;
  return AudioObjectGetPropertyData(speaker(), &loudness, 0, NULL, &size, &v) ? -1 : v;
}
static void set_volume(float v) {
  if (only_noted([NSString stringWithFormat:@"volume %.2f", v])) return;
  Float32 x = clampf(v, 0, 1); AudioObjectSetPropertyData(speaker(), &loudness, 0, NULL, sizeof x, &x);
}

// ---- Lyrics ----
// From lrclib.net, a free collection anyone can use without an account. It gets the title,
// artist, album and length, nothing else. Songs are looked up by themselves; for videos
// on a website only after pressing l, because their titles are nobody's business.
enum { NO_SONG, LOOKING, TIMED, UNTIMED, NONE_FOUND, NOT_ASKED, NO_WORDS, OFFLINE };
static int words;                    // one of these
static NSArray<NSString *> *lines;   // what the letters show: lyrics, or the title
static double *times;                // when each line starts, if TIMED
static double shift;                 // seconds the lyrics come later, set with [ and ]
static NSString *song_key;           // which song all this belongs to
static NSDictionary *arrived;        // from the other thread, guarded by @synchronized (folder)
static int wake_up;                  // the queue to wake when it is there

static NSString *lyrics_file(NSString *key) {
  uint64_t h = 14695981039346656037ull;
  for (const char *c = key.lowercaseString.UTF8String; *c; c++) h = (h ^ (unsigned char)*c) * 1099511628211ull;
  return [folder stringByAppendingFormat:@"/lyrics/%016llx.json", h];
}
static NSString *plain_title(NSString *t) { // without "(Official Video)", "- Remastered 2011", "feat. ..."
  for (NSString *cut in @[@"\\s*[\\(\\[][^\\)\\]]*(official|video|audio|lyric|remaster|visuali|feat|ft\\.|with |version|edit|explicit|hd|4k)[^\\)\\]]*[\\)\\]]", @"\\s+-\\s+[^-]*(remaster|version|edit|live|mono|stereo)[^-]*$", @"\\s+(feat|ft)\\.? .*$", @"\\s*\\|.*$"])
    t = [t stringByReplacingOccurrencesOfString:cut withString:@"" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch range:NSMakeRange(0, t.length)];
  return [t stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}
static id fetch_once(NSString *path, NSDictionary<NSString *, NSString *> *query, NSInteger *status) {
  NSURLComponents *u = [NSURLComponents componentsWithString:[@"https://lrclib.net/api/" stringByAppendingString:path]];
  NSMutableArray *q = [NSMutableArray array];
  for (NSString *k in query) if (query[k].length) [q addObject:[NSURLQueryItem queryItemWithName:k value:query[k]]];
  u.queryItems = q;
  u.percentEncodedQuery = [u.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];
  NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:u.URL cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
  [r setValue:@"terminal-lyrics/1.0" forHTTPHeaderField:@"User-Agent"];
  __block id found; __block NSInteger code = 0;
  dispatch_semaphore_t done = dispatch_semaphore_create(0);
  [[[NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration] dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *a, NSError *e) {
    if ([a isKindOfClass:NSHTTPURLResponse.class]) code = ((NSHTTPURLResponse *)a).statusCode;
    if (d && code == 200) found = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
    dispatch_semaphore_signal(done);
  }] resume];
  dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
  *status = code;
  return found;
}
static id fetch(NSString *path, NSDictionary<NSString *, NSString *> *query, NSInteger *status) {
  id found = fetch_once(path, query, status);
  for (int again = 1; again < 4 && (*status == 429 || *status >= 500); again++) { // busy
    usleep(again * 700000);
    found = fetch_once(path, query, status);
  }
  return found;
}
static BOOL has(NSDictionary *d, NSString *key) { return [d[key] isKindOfClass:NSString.class] && [d[key] length]; }

// Anyone can upload lyrics there, and some have times that somebody made up: a line every
// 5.2 seconds, past the end of the song. So this collects many versions and takes the one
// whose times most of the others confirm.
static NSRegularExpression *stamp(void) {
  static NSRegularExpression *r;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ r = [NSRegularExpression regularExpressionWithPattern:@"\\[(\\d+):(\\d+(?:[.:]\\d+)?)\\]" options:0 error:nil]; });
  return r;
}
static NSString *bare(NSString *t) { // only letters and digits, to compare
  t = [t stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
  return [[t componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet] componentsJoinedByString:@""];
}
static NSArray<NSArray *> *timed_lines(NSString *text) { // [seconds, words], in order
  NSMutableArray<NSArray *> *all = [NSMutableArray array];
  for (NSString *row in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
    NSArray<NSTextCheckingResult *> *found = [stamp() matchesInString:row options:0 range:NSMakeRange(0, row.length)];
    if (!found.count) continue;
    NSString *said = [[row substringFromIndex:NSMaxRange(found.lastObject.range)] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    said = [said stringByReplacingOccurrencesOfString:@"<\\d+:[\\d.]+>\\s*" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0, said.length)];
    for (NSTextCheckingResult *m in found) {
      double s = [row substringWithRange:[m rangeAtIndex:1]].doubleValue * 60 + [[row substringWithRange:[m rangeAtIndex:2]] stringByReplacingOccurrencesOfString:@":" withString:@"."].doubleValue;
      [all addObject:@[@(s), said]];
    }
  }
  [all sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [a[0] compare:b[0]]; }];
  return all;
}
static NSArray<NSArray *> *sung_lines(NSDictionary *d) { // the same without empty ones, ready to compare
  NSMutableArray *all = [NSMutableArray array];
  for (NSArray *l in timed_lines(d[@"syncedLyrics"])) { NSString *w = bare(l[1]); if (w.length) [all addObject:@[l[0], w]]; }
  return all;
}
static BOOL made_up(NSArray<NSArray *> *l, double length) { // times that can't be right
  if (l.count < 2) return YES;
  if (length > 0 && [l.lastObject[0] doubleValue] > length + 1.5) return YES;
  int even = 0;
  double first = [l[1][0] doubleValue] - [l[0][0] doubleValue];
  for (NSUInteger i = 1; i < l.count; i++) even += fabs([l[i][0] doubleValue] - [l[i - 1][0] doubleValue] - first) < .015;
  return l.count > 6 && even > .8 * (l.count - 1);
}
static double confirmed(NSArray<NSArray *> *a, NSArray<NSArray *> *b) { // 1: b has every line of a at the same time
  double sum = 0;
  NSUInteger from = 0;
  for (NSArray *l in a) {
    double t = [l[0] doubleValue], best = 0;
    while (from < b.count && [b[from][0] doubleValue] < t - .8) from++;
    for (NSUInteger i = from; i < b.count && [b[i][0] doubleValue] < t + .8; i++)
      if ([b[i][1] isEqual:l[1]]) best = fmax(best, 1 - fabs([b[i][0] doubleValue] - t) / .8);
    sum += best;
  }
  return sum / a.count;
}
static NSDictionary *best_of(NSArray<NSDictionary *> *found, double length) {
  NSMutableArray<NSDictionary *> *kept = [NSMutableArray array];
  NSMutableArray<NSArray *> *sheets = [NSMutableArray array];
  NSDictionary *plain = nil;
  for (NSDictionary *d in found) {
    double off = length > 0 ? fabs([d[@"duration"] isKindOfClass:NSNumber.class] ? [d[@"duration"] doubleValue] - length : 99) : 0;
    if (off > 12) continue;
    if (!plain && (has(d, @"plainLyrics") || [d[@"instrumental"] isEqual:@YES])) plain = d;
    if (off > 6 || !has(d, @"syncedLyrics")) continue;
    NSArray *l = sung_lines(d);
    if (made_up(l, length) || [sheets containsObject:l]) continue; // copies don't count twice
    [kept addObject:d]; [sheets addObject:l];
  }
  NSDictionary *best = nil;
  double most = -1;
  for (NSUInteger i = 0; i < kept.count; i++) {
    double votes = 0, off = length > 0 ? fabs([kept[i][@"duration"] doubleValue] - length) : 0;
    for (NSUInteger j = 0; j < kept.count; j++) if (i != j) votes += confirmed(sheets[i], sheets[j]);
    votes = (votes + .1) * (off > 3 ? .5 : 1); // other lengths are often other recordings
    if (votes > most) most = votes, best = kept[i];
  }
  if (best || !plain) return best;
  NSMutableDictionary *words_only = [plain mutableCopy]; // better no times than wrong ones
  [words_only removeObjectForKey:@"syncedLyrics"];
  return words_only;
}

static void look_up(NSString *key, NSString *title, NSString *artist, NSString *album, double length) {
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    NSString *simple = plain_title(title), *by = artist;
    NSRange dash = [simple rangeOfString:@" - "];
    if (!album.length && dash.length) { by = [simple substringToIndex:dash.location]; simple = [simple substringFromIndex:NSMaxRange(dash)]; } // "Artist - Song", as videos are called
    BOOL known = album.length || dash.length;
    // Three questions at once, because each returns 20 versions at most
    NSArray *questions = @[
      album.length && length > 0 ? @[@"get", @{@"track_name": title, @"artist_name": artist, @"album_name": album, @"duration": [NSString stringWithFormat:@"%.0f", length]}] : @[],
      known ? @[@"search", @{@"track_name": simple, @"artist_name": by}] : @[],
      @[@"search", @{@"q": known ? [NSString stringWithFormat:@"%@ %@", simple, by] : simple}]];
    NSMutableArray<NSDictionary *> *found = [NSMutableArray array];
    __block BOOL complete = YES;
    NSString *who = bare(by), *first = bare([by componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",&;"]].firstObject);
    dispatch_apply(questions.count, DISPATCH_APPLY_AUTO, ^(size_t i) {
      if (![questions[i] count]) return;
      NSInteger code = 0;
      id a = fetch(questions[i][0], questions[i][1], &code);
      @synchronized (found) {
        if (code != 200 && code != 404) complete = NO;
        if (i == 0 && [a isKindOfClass:NSDictionary.class]) a = @[a];
        if ([a isKindOfClass:NSArray.class]) for (NSDictionary *d in a) {
          if (![d isKindOfClass:NSDictionary.class]) continue;
          if (i == 2 && known) { // loose search: the same artist, please
            NSString *theirs = has(d, @"artistName") ? bare(d[@"artistName"]) : @"";
            if (!theirs.length || !([theirs containsString:first] || [who containsString:theirs])) continue;
          }
          [found addObject:d];
        }
      }
    });
    NSDictionary *best = best_of(found, length);
    NSMutableDictionary *keep = [NSMutableDictionary dictionary];
    for (NSString *k in @[@"syncedLyrics", @"plainLyrics"]) if (has(best, k)) keep[k] = best[k];
    if ([best[@"instrumental"] isEqual:@YES]) keep[@"instrumental"] = @YES;
    if (!keep.count) keep[@"missing"] = @(complete ? date() : 0); // 0: could not ask
    if (complete) { // half an answer is good enough for now, but not to keep
      keep[@"checked"] = @2; // chosen by comparing
      [[NSJSONSerialization dataWithJSONObject:keep options:0 error:nil] writeToFile:lyrics_file(key) atomically:YES];
    }
    keep[@"key"] = key;
    @synchronized (folder) { arrived = keep; }
    struct kevent e; EV_SET(&e, 1, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL);
    kevent(wake_up, &e, 1, NULL, 0, NULL);
  });
}

static void forget_letters(void);
static void show_title(void) { // no lyrics: the title in up to two lines, and who it is by
  NSString *t = song.any ? song.title : @"Nothing is playing";
  NSMutableArray *l = [NSMutableArray array];
  if (t.length > 34) {
    NSUInteger half = t.length / 2, best = 0;
    for (NSUInteger i = 1; i + 1 < t.length; i++) if ([t characterAtIndex:i] == ' ' && labs((long)i - (long)half) < labs((long)best - (long)half)) best = i;
    if (best) { [l addObject:[t substringToIndex:best]]; t = [t substringFromIndex:best + 1]; }
  }
  [l addObject:t];
  if (song.artist.length) [l addObject:song.artist];
  lines = l;
  forget_letters();
}
static void take(NSDictionary *d) { // lyrics from the file or from the internet
  free(times); times = NULL;
  shift = [d[@"shift"] doubleValue];
  if (has(d, @"syncedLyrics")) {
    NSArray<NSArray *> *all = timed_lines(d[@"syncedLyrics"]);
    if (all.count) {
      times = malloc(all.count * sizeof *times);
      NSMutableArray *l = [NSMutableArray array];
      for (NSUInteger i = 0; i < all.count; i++) { times[i] = [all[i][0] doubleValue]; [l addObject:[all[i][1] length] ? all[i][1] : @"·"]; }
      lines = l; words = TIMED; forget_letters();
      return;
    }
  }
  if (has(d, @"plainLyrics")) {
    NSMutableArray *l = [NSMutableArray array];
    for (NSString *row in [d[@"plainLyrics"] componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) [l addObject:row.length ? row : @"·"];
    lines = l; words = UNTIMED; forget_letters();
    return;
  }
  words = d[@"instrumental"] ? NO_WORDS : [d[@"missing"] doubleValue] > 0 ? NONE_FOUND : OFFLINE;
  show_title();
}
static BOOL is_music(void) {
  return song.album.length || [@[@"com.spotify.client", @"com.apple.Music", @"com.tidal.desktop", @"com.deezer.deezer-desktop", @"com.amazon.music", @"com.coppertino.Vox", @"com.foobar2000.mac"] containsObject:song.bundle];
}
static void find_lyrics(BOOL asked) {
  NSString *file = lyrics_file(song_key);
  NSData *saved = [NSData dataWithContentsOfFile:file];
  NSDictionary *d = saved ? [NSJSONSerialization JSONObjectWithData:saved options:0 error:nil] : nil;
  double missing = [d isKindOfClass:NSDictionary.class] ? [d[@"missing"] doubleValue] : 0;
  if ([d isKindOfClass:NSDictionary.class] && [d[@"checked"] intValue] == 2 && (!missing || (!asked && date() - missing < 86400 * 3))) { take(d); return; }
  free(times); times = NULL; shift = 0;
  words = asked || is_music() ? LOOKING : NOT_ASKED;
  show_title();
  if (words == LOOKING) look_up(song_key, song.title, song.artist, song.album, song.length);
}
static void save_shift(void) {
  NSString *file = lyrics_file(song_key);
  NSData *saved = [NSData dataWithContentsOfFile:file];
  NSMutableDictionary *d = saved ? [NSJSONSerialization JSONObjectWithData:saved options:NSJSONReadingMutableContainers error:nil] : nil;
  if (![d isKindOfClass:NSMutableDictionary.class]) return;
  d[@"shift"] = @(shift);
  [[NSJSONSerialization dataWithJSONObject:d options:0 error:nil] writeToFile:file atomically:YES];
}
static int line_at(double t) { // -1 before the first
  if (words != TIMED) return 0;
  int i = -1;
  while (i + 1 < (int)lines.count && times[i + 1] + shift <= t) i++;
  return i;
}

// ---- Pictures ----
typedef struct { unsigned char *px; int w, h; } canvas; // straight alpha, so empty places stay clear
static inline void over(unsigned char *o, rgb c, float a) {
  float b = o[3] / 255.f, all = a + b * (1 - a);
  if (a <= .002f) return;
  float k = a / all;
  o[0] = (unsigned char)((c.r * k + o[0] / 255.f * (1 - k)) * 255 + .5f);
  o[1] = (unsigned char)((c.g * k + o[1] / 255.f * (1 - k)) * 255 + .5f);
  o[2] = (unsigned char)((c.b * k + o[2] / 255.f * (1 - k)) * 255 + .5f);
  o[3] = (unsigned char)(all * 255 + .5f);
}
static void in_parallel(int n, void (^work)(int)) {
  dispatch_apply(n, dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^(size_t i) { work((int)i); });
}

static int colors; // 0 pink to blue, 1 white
static rgb across(float t) { // the colors of the rice from left to right
  if (colors) return (rgb){.93, .91, .88};
  return t < .5f ? mix(PINK, VIOLET, clampf(t, 0, 1) * 2) : mix(VIOLET, BLUE, clampf(t, 0, 1) * 2 - 1);
}

// ---- Letters ----
// Each line is drawn once, upright for the one being sung and slanted for the others.
// Moving, fading and lighting up only mixes these.
typedef struct { int w, h; unsigned char *up, *slant, *glow; } ink; // glow has a quarter of the size
static ink *inks;
static int inks_n, type, widest; // size of the letters and room for a line, in pixels

static void forget_letters(void) {
  for (int i = 0; i < inks_n; i++) { free(inks[i].up); free(inks[i].slant); free(inks[i].glow); }
  free(inks); inks = NULL; inks_n = 0;
}
static CTLineRef typeset(NSString *text, BOOL slant, float size) {
  NSFont *f = [NSFont fontWithName:slant ? @"BodoniSvtyTwoITCTT-BookIta" : @"BodoniSvtyTwoITCTT-Book" size:size] ?: [NSFont fontWithName:slant ? @"Georgia-Italic" : @"Georgia" size:size];
  NSAttributedString *s = [[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName: f, NSKernAttributeName: @(-.012 * size), (id)kCTForegroundColorFromContextAttributeName: @YES}];
  return CTLineCreateWithAttributedString((CFAttributedStringRef)s);
}
static unsigned char *print_line(CTLineRef line, int w, int h) {
  unsigned char *m = calloc(w, h);
  CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
  CGContextRef c = CGBitmapContextCreate(m, w, h, 8, w, gray, (CGBitmapInfo)kCGImageAlphaNone);
  CGContextSetGrayFillColor(c, 1, 1);
  CGContextSetShouldSmoothFonts(c, false);
  double wide = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
  CGContextSetTextPosition(c, (w - wide) / 2, h * .32);
  CTLineDraw(line, c);
  CGContextRelease(c); CGColorSpaceRelease(gray); CFRelease(line);
  return m;
}
static BOOL one; // letters and dots share a picture, in a small view
static BOOL is_title(void) { return words != TIMED && words != UNTIMED; }
static float title_size(void) { return is_title() && !one ? 1.6f : 1; }
static ink *letters_of(int i) {
  if (!inks) inks = calloc(inks_n = (int)lines.count, sizeof *inks);
  ink *k = &inks[i];
  if (k->up) return k;
  float size = type * title_size(), least = type * .45f, full = size;
  CTLineRef up = typeset(lines[i], NO, size), slant = typeset(lines[i], YES, size);
  double wide = fmax(CTLineGetTypographicBounds(up, NULL, NULL, NULL), CTLineGetTypographicBounds(slant, NULL, NULL, NULL));
  if (wide > widest - type) { // a long line gets smaller letters
    size = fmax(least, size * (widest - type) / wide);
    CFRelease(up); CFRelease(slant);
    up = typeset(lines[i], NO, size); slant = typeset(lines[i], YES, size);
    wide *= size / full;
  }
  k->w = (int)fmin(wide + type, widest) & ~3; k->h = (int)(full * 1.6f) & ~3;
  k->up = print_line(up, k->w, k->h); k->slant = print_line(slant, k->w, k->h);
  int w = k->w / 4, h = k->h / 4, r = type / 14 + 1;
  float *a = calloc(w * h, 4), *b = calloc(w * h, 4);
  for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { int s = 0; for (int j = 0; j < 4; j++) for (int q = 0; q < 4; q++) s += k->up[(y * 4 + j) * k->w + x * 4 + q]; a[y * w + x] = s / 16.f; }
  for (int pass = 0; pass < 2; pass++) { // boxes, twice, look like a soft blur
    for (int y = 0; y < h; y++) { float s = 0; for (int x = -r; x < w; x++) { if (x + r < w) s += a[y * w + x + r]; if (x - r > 0) s -= a[y * w + x - r - 1]; if (x >= 0) b[y * w + x] = s / (2 * r + 1); } }
    for (int x = 0; x < w; x++) { float s = 0; for (int y = -r; y < h; y++) { if (y + r < h) s += b[(y + r) * w + x]; if (y - r > 0) s -= b[(y - r - 1) * w + x]; if (y >= 0) a[y * w + x] = s / (2 * r + 1); } }
  }
  k->glow = malloc(w * h);
  for (int i = 0; i < w * h; i++) k->glow[i] = (unsigned char)clampf(a[i] * 1.5f, 0, 255);
  free(a); free(b);
  return k;
}

static int sung = -2, before = -2;   // the line being sung, and the one before it
static double lit_at;                // when that changed
static float from_line, to_line;     // the view glides between lines
static double glide_at;
#define GLIDE .60f // seconds
#define LIGHT .55f
static float middle(double t) { float p = clampf((t - glide_at) / GLIDE, 0, 1); p = 1 - (1 - p) * (1 - p) * (1 - p); return from_line + (to_line - from_line) * p; }

// t: the time. x, y: the middle of the letters. gap: from line to line.
static void draw_letters(canvas c, double t, float x, float y, float gap) {
  float pos = is_title() ? ((int)lines.count - 1) / 2.f : middle(t), since = (float)(t - lit_at);
  int first = (int)fmaxf(0, floorf(pos - y / gap - 1)), last = (int)fminf(lines.count - 1, ceilf(pos + (c.h - y) / gap + 1));
  for (int i = first; i <= last; i++) {
    ink *k = letters_of(i);
    float d = fabsf(i - pos), top = y + (i - pos) * gap - k->h * .52f;
    static const float fades[] = {.62, .50, .33, .20, .11, .05, 0};
    float dim = d < 6 ? fades[(int)d] + (fades[(int)d + 1] - fades[(int)d]) * (d - (int)d) : 0;
    if (words == UNTIMED) dim = .80f * (1 - ease(1.5f, 6, d));
    // Lit is 1 behind the front of light that runs through a line when it starts
    BOOL title = is_title() && i < (int)lines.count - (song.artist.length ? 1 : 0);
    BOOL on = title ? song.any : words == TIMED && i == sung;
    float leaving = words == TIMED && i == before ? 1 - ease(0, .4f, since) : 0;
    float front = on ? since / LIGHT * 1.35f : 0, soft = .35f;
    if (is_title() && !title) dim = .6f;
    int left = (int)(x - k->w / 2.f), y0 = (int)floorf(top);
    float part = top - y0;
    if (dim <= .004f && !on && leaving <= 0) continue;
    // How lit each column is, and in which color: the same for every row
    typedef struct { float lit, glow, r, g, b; } column;
    column *light = malloc(k->w * sizeof *light);
    for (int q = 0; q < k->w; q++) {
      float along = (float)q / k->w, lit = on ? ease(0, soft, front - along) : leaving;
      rgb full = colors ? WHITE : mix(across(along), WHITE, ease(.1f, .9f, front - along) * (on ? 1 : .5f) * .92f);
      light[q] = (column){lit, colors ? 0 : .30f / 255 * lit * (on ? 1 + 1.6f * (1 - ease(0, .8f, front - along)) : 1), full.r, full.g, full.b};
    }
    rgb pale = colors ? (rgb){.80, .79, .77} : MIST;
    BOOL any = on || leaving > 0;
    static const unsigned char none[8192];
    in_parallel(2, ^(int half) {
      for (int r = half * (k->h / 2); r < (half ? k->h + 1 : k->h / 2); r++) {
        int Y = y0 + r;
        if (Y < 0 || Y >= c.h) continue;
        float edge = ease(0, gap * .8f, Y) * ease(0, gap * .8f, c.h - 1 - Y);
        if (edge <= 0) continue;
        const unsigned char *u1 = r < k->h ? k->up + r * k->w : none, *u0 = r ? k->up + (r - 1) * k->w : none;
        const unsigned char *s1 = r < k->h ? k->slant + r * k->w : none, *s0 = r ? k->slant + (r - 1) * k->w : none;
        int gw = k->w / 4, gy = r / 4 < k->h / 4 ? r / 4 : k->h / 4 - 1, gy2 = gy + 1 < k->h / 4 ? gy + 1 : gy;
        const unsigned char *g0 = k->glow + gy * gw, *g1 = k->glow + gy2 * gw;
        float fy = (r & 3) / 4.f;
        for (int q = left < 0 ? -left : 0; q < k->w && left + q < c.w; q++) {
          int gx = q >> 2, slant = s1[q] | s0[q];
          if (!slant && (!any || !(g0[gx] | g1[gx] | u1[q] | u0[q]))) continue;
          const column *l = &light[q];
          unsigned char *o = c.px + (Y * c.w + left + q) * 4;
          if (l->lit > 0) {
            int gx2 = gx + 1 < gw ? gx + 1 : gx;
            float fx = (q & 3) / 4.f, g = (g0[gx] * (1 - fx) + g0[gx2] * fx) * (1 - fy) + (g1[gx] * (1 - fx) + g1[gx2] * fx) * fy;
            if (g > 1 && l->glow > 0) over(o, across((float)q / k->w), g * l->glow * edge);
          }
          if (slant && l->lit < 1) over(o, pale, (s1[q] * (1 - part) + s0[q] * part) / 255 * dim * (1 - l->lit) * edge);
          if (l->lit > 0 && (u1[q] | u0[q])) over(o, (rgb){l->r, l->g, l->b}, (u1[q] * (1 - part) + u0[q] * part) / 255 * l->lit * edge);
        }
      }
    });
    free(light);
  }
}

// ---- Dots ----
static inline unsigned scramble(int x, int y) { unsigned h = (unsigned)x * 374761393u + (unsigned)y * 668265263u; h = (h ^ h >> 13) * 1274126177u; return h ^ h >> 16; }
static inline float chance(int x, int y) { return (scramble(x, y) & 0xffffff) / 16777216.f; }
static float noise(float x, float y) { // smooth hills between 0 and 1
  int X = (int)floorf(x), Y = (int)floorf(y);
  float fx = x - X, fy = y - Y, u = fx * fx * fx * (fx * (fx * 6 - 15) + 10), v = fy * fy * fy * (fy * (fy * 6 - 15) + 10);
  float a = chance(X, Y), b = chance(X + 1, Y), c = chance(X, Y + 1), d = chance(X + 1, Y + 1);
  return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v;
}
static float hills(float x, float y) { return .52f * noise(x, y) + .27f * noise(x * 2.03f + 17, y * 2.03f + 9) + .14f * noise(x * 4.1f + 5, y * 4.1f + 31) + .07f * noise(x * 8.3f + 3, y * 8.3f + 7); }

static void dot(canvas c, float x, float y, float r, rgb color, float a) {
  int x0 = (int)fmaxf(0, ceilf(x - r - .5f)), x1 = (int)fminf(c.w - 1, floorf(x + r + .5f)), y0 = (int)fmaxf(0, ceilf(y - r - .5f)), y1 = (int)fminf(c.h - 1, floorf(y + r + .5f));
  for (int Y = y0; Y <= y1; Y++) for (int X = x0; X <= x1; X++) {
    float d = r + .5f - sqrtf((X - x) * (X - x) + (Y - y) * (Y - y));
    if (d > 0) over(c.px + (Y * c.w + X) * 4, color, a * fminf(d, 1));
  }
}

static float flow, speed;      // the landscape's own time, which stands still in a pause
static double waves[3];        // when lines started: each sends a ring of light through the dots
static int wave;

static void stars(canvas c, float size, float down, BOOL twinkle) { // size: pixels per screen pixel
  float cell = 118 * size;
  for (int j = 0; j * cell < c.h; j++) for (int i = 0; i * cell < c.w; i++) {
    int J = j + (int)(down * 7);
    if (chance(i + 311, J) > .42f) continue;
    float a = .16f + .5f * chance(i, J + 77);
    if (twinkle) a *= .65f + .35f * sinf(flow * (.5f + 2 * chance(i + 9, J)) + 40 * chance(i, J));
    dot(c, (i + chance(i, J)) * cell, (j + chance(i + 50, J)) * cell, (1.2f + chance(i, J + 5)) * size, across(chance(i + 3, J)), a);
  }
}

typedef struct { float x, y, r, a; rgb c; } speck;
typedef struct { float a, b, fold, slope; } ground;
static void landscape(canvas c, float size, double t, float quiet) { // quiet: how much darker it is behind letters
  float s = 12.2f * size;
  int cols = (int)(c.w / s) + 2, rows = (int)(c.h / (s * .84f)) + 2;
  static speck *all; static ground *map; static int room, map_room;
  if (cols * rows > room) all = realloc(all, (room = cols * rows) * sizeof *all);
  // The hills are measured every 34 pixels only, and are smooth in between. All of this takes
  // about 2 ms on one processor; waking the others 30 times a second would cost more.
  float step = 34 * size;
  int gw = (int)(c.w / step) + 3, gh = (int)(c.h / step) + 3;
  if (gw * gh > map_room) map = realloc(map, (map_room = gw * gh) * sizeof *map);
  for (int j = 0; j < gh; j++)
    for (int i = 0; i < gw; i++) {
      float X = i * step / size / 1000, Y = j * step / size / 1000;
      ground *g = &map[j * gw + i];
      g->a = hills(X * 1.25f + flow * .055f, Y * 1.7f - flow * .035f);
      g->b = hills(X * 1.25f + 7.1f - flow * .04f, Y * 1.7f + 3.3f + flow * .02f);
      float fx = X * 1.15f + 2.2f * g->a + flow * .03f, fy = Y * 2.2f + 2.0f * g->b;
      g->fold = hills(fx, fy);
      g->slope = g->fold - hills(fx + .05f, fy + .11f);
    }
  for (int j = 0; j < rows; j++)
    for (int i = 0; i < cols; i++) {
      speck *k = &all[j * cols + i];
      float x = (i + (j & 1) * .5f) * s, y = j * s * .84f, v = y / c.h, X = x / size / 1000;
      k->a = 0;
      if (v > 1.05f) continue;
      float u = x / step, w = y / step;
      int U = (int)u, V = (int)w;
      u -= U; w -= V;
      const ground *g = &map[V * gw + U], *h = g + gw;
#define SMOOTH(what) ((g[0].what * (1 - u) + g[1].what * u) * (1 - w) + (h[0].what * (1 - u) + h[1].what * u) * w)
      float a = SMOOTH(a), b = SMOOTH(b), fold = SMOOTH(fold), slope = SMOOTH(slope);
      float crest = .46f + .85f * (noise(X * .95f + flow * .045f, 11.3f) - .5f) + .34f * (noise(X * 2.5f - flow * .06f, 4.2f) - .5f);
      float in = v - crest + .55f * (a - .5f), solid = ease(-.20f, .22f, in), spray = .09f * ease(-.55f, -.08f, in);
      float shine = clampf(ease(.33f, .70f, fold) * .85f + slope * 3.2f, 0, 1); // height, and light from the top left
      if (chance(i, j) > (spray + solid * (.42f + .9f * shine + .35f * v)) * ease(-.02f, .20f, v)) continue;
      float light = (.19f + 1.0f * powf(shine, 1.6f)) * (.42f + .58f * solid);
      for (int w = 0; w < 3; w++) { // a ring of light for every new line
        float age = (float)(t - waves[w]);
        if (waves[w] <= 0 || age > 2.2f) continue;
        float far = hypotf(x - c.w / 2.f, (y + c.h * .35f) * 1.6f) / size / 1000, ring = (far - .25f - age * 1.05f) / .13f;
        light += .75f * expf(-ring * ring) * (1 - ease(.2f, 2.2f, age));
      }
      if (quiet > 0) { float qx = (x / c.w - .5f) / .42f, qy = (v - .44f) / .42f; light *= 1 - quiet * expf(-(qx * qx + qy * qy)); }
      light = clampf(light, 0, 1.25f);
      *k = (speck){x + (b - .5f) * s * 2.6f, y + (a - .5f) * s * 2.6f, (1.55f + 1.15f * light) * size, clampf(.16f + .84f * light, 0, 1), mix(across(x / c.w + .5f * (b - .5f)), WHITE, clampf(light - .55f, 0, 1) * .85f)};
    }
  for (int i = 0; i < cols * rows; i++) if (all[i].a > 0) dot(c, all[i].x, all[i].y, all[i].r, all[i].c, all[i].a);
}

static void planet(canvas c, float size, float x, float y, float r, int which, rgb tint) {
  for (int Y = (int)fmaxf(0, y - r - 2); Y < c.h && Y < y + r + 2; Y++) for (int X = (int)fmaxf(0, x - r - 2); X < c.w && X < x + r + 2; X++) // it hides what is behind it
    if (hypotf(X - x, Y - y) < r + 2 * size) memset(c.px + (Y * c.w + X) * 4, 0, 4);
  float s = 6.4f * size;
  int n = (int)(r / s) + 1, m = (int)(r / s / .84f) + 1;
  for (int j = -m; j <= m; j++) for (int i = -n; i <= n; i++) {
    float dx = (i + (j & 1) * .5f) * s / r, dy = j * s * .84f / r, d = dx * dx + dy * dy;
    if (d > 1) continue;
    float dz = sqrtf(1 - d), light = -.50f * dx - .58f * dy + .64f * dz;
    float skin = hills(asinf(clampf(dx / sqrtf(1.0001f - dy * dy), -1, 1)) * 1.6f + flow * .12f + which * 9, dy * 2.2f + 40 + 1.2f * hills(dx + which, dy * 3));
    float bright = clampf(light, 0, 1) * (.35f + 1.15f * ease(.25f, .75f, skin)) + .05f;
    if (chance(i + which * 71, j + 900) > .22f + 1.5f * bright) continue;
    dot(c, x + dx * r, y + dy * r, (1.35f + 1.1f * bright) * size, mix(tint, WHITE, clampf(bright - .35f, 0, .8f)), clampf(.18f + bright, 0, 1));
  }
}
// The outer planet goes around once per song.
static void orbit(canvas c, float size, float x) {
  stars(c, size, 3, YES);
  float tall = fminf(c.h * .40f, c.w * (one ? .066f : .145f)), y = c.h * .52f;
  float done = song.length > 0 ? place() / song.length : 0;
  float turn[] = {flow * .21f + 1, 3.6f - flow * .13f, 6.28318f * done - 1.5708f};
  static const float part[] = {.40f, .70f, 1}, big[] = {.15f, .19f, .30f};
  for (int k = 0; k < 3; k++) {
    float b = tall * part[k], a = b * 2.9f;
    int n = (int)(4.6f * a / (9.5f * size));
    for (int i = 0; i < n; i++) {
      float at = (float)i / n, w = 6.28318f * at - 1.5708f, near = .5f + .5f * sinf(w);
      BOOL past = k == 2 && at <= done;
      dot(c, x + a * cosf(w) + (chance(i, k) - .5f) * 3 * size, y + b * sinf(w) - a * .05f * cosf(w) + (chance(i, k + 9) - .5f) * 3 * size, (1.1f + .8f * near + (past ? .7f : 0)) * size,
          past ? mix(across(.5f + .5f * cosf(w)), WHITE, .25f) : colors ? across(0) : MIST, past ? .65f + .35f * near : .18f + .30f * near);
    }
  }
  for (int i = 0; i < 9; i++) dot(c, x + 9 * size * cosf(i * .698f + flow * .4f), y + 6 * size * sinf(i * .698f + flow * .4f), 1.7f * size, across(.2f), .8f);
  int order[] = {0, 1, 2}; // those further away first
  for (int i = 0; i < 2; i++) for (int j = 0; j < 2; j++) if (sinf(turn[order[j]]) > sinf(turn[order[j + 1]])) { int o = order[j]; order[j] = order[j + 1]; order[j + 1] = o; }
  for (int i = 0; i < 3; i++) {
    int k = order[i];
    float b = tall * part[k], a = b * 2.9f, w = turn[k];
    planet(c, size, x + a * cosf(w), y + b * sinf(w) - a * .05f * cosf(w), tall * big[k] * (1 + .22f * sinf(w)), k, across(k == 0 ? 1 : k == 1 ? .5f : 0));
  }
}

// ---- The terminal ----
// Cells that show an image: a private character, with marks that number row and column.
static const int marks[] = {
    0x0305, 0x030d, 0x030e, 0x0310, 0x0312, 0x033d, 0x033e, 0x033f, 0x0346, 0x034a, 0x034b, 0x034c, 0x0350, 0x0351,
    0x0352, 0x0357, 0x035b, 0x0363, 0x0364, 0x0365, 0x0366, 0x0367, 0x0368, 0x0369, 0x036a, 0x036b, 0x036c, 0x036d,
    0x036e, 0x036f, 0x0483, 0x0484, 0x0485, 0x0486, 0x0487, 0x0592, 0x0593, 0x0594, 0x0595, 0x0597, 0x0598, 0x0599,
    0x059c, 0x059d, 0x059e, 0x059f, 0x05a0, 0x05a1, 0x05a8, 0x05a9, 0x05ab, 0x05ac, 0x05af, 0x05c4, 0x0610, 0x0611,
    0x0612, 0x0613, 0x0614, 0x0615, 0x0616, 0x0617, 0x0657, 0x0658, 0x0659, 0x065a, 0x065b, 0x065d, 0x065e, 0x06d6,
    0x06d7, 0x06d8, 0x06d9, 0x06da, 0x06db, 0x06dc, 0x06df, 0x06e0, 0x06e1, 0x06e2, 0x06e4, 0x06e7, 0x06e8, 0x06eb,
    0x06ec, 0x0730, 0x0732, 0x0733, 0x0735, 0x0736, 0x073a, 0x073d, 0x073f, 0x0740, 0x0741, 0x0743, 0x0745, 0x0747,
    0x0749, 0x074a, 0x07eb, 0x07ec, 0x07ed, 0x07ee, 0x07ef, 0x07f0, 0x07f1, 0x07f3, 0x0816, 0x0817, 0x0818, 0x0819,
    0x081b, 0x081c, 0x081d, 0x081e, 0x081f, 0x0820, 0x0821, 0x0822, 0x0823, 0x0825, 0x0826, 0x0827, 0x0829, 0x082a,
    0x082b, 0x082c, 0x082d, 0x0951, 0x0953, 0x0954, 0x0f82, 0x0f83, 0x0f86, 0x0f87, 0x135d, 0x135e, 0x135f, 0x17dd,
    0x193a, 0x1a17, 0x1a75, 0x1a76, 0x1a77, 0x1a78, 0x1a79, 0x1a7a, 0x1a7b, 0x1a7c, 0x1b6b, 0x1b6d, 0x1b6e, 0x1b6f,
    0x1b70, 0x1b71, 0x1b72, 0x1b73, 0x1cd0, 0x1cd1, 0x1cd2, 0x1cda, 0x1cdb, 0x1ce0, 0x1dc0, 0x1dc1, 0x1dc3, 0x1dc4,
    0x1dc5, 0x1dc6, 0x1dc7, 0x1dc8, 0x1dc9, 0x1dcb, 0x1dcc, 0x1dd1, 0x1dd2, 0x1dd3, 0x1dd4, 0x1dd5, 0x1dd6, 0x1dd7,
    0x1dd8, 0x1dd9, 0x1dda, 0x1ddb, 0x1ddc, 0x1ddd, 0x1dde, 0x1ddf, 0x1de0, 0x1de1, 0x1de2, 0x1de3, 0x1de4, 0x1de5,
    0x1de6, 0x1dfe, 0x20d0, 0x20d1, 0x20d4, 0x20d5, 0x20d6, 0x20d7, 0x20db, 0x20dc, 0x20e1, 0x20e7, 0x20e9, 0x20f0,
    0x2cef, 0x2cf0, 0x2cf1, 0x2de0, 0x2de1, 0x2de2, 0x2de3, 0x2de4, 0x2de5, 0x2de6, 0x2de7, 0x2de8, 0x2de9, 0x2dea,
    0x2deb, 0x2dec, 0x2ded, 0x2dee, 0x2def, 0x2df0, 0x2df1, 0x2df2, 0x2df3, 0x2df4, 0x2df5, 0x2df6, 0x2df7, 0x2df8,
    0x2df9, 0x2dfa, 0x2dfb, 0x2dfc, 0x2dfd, 0x2dfe, 0x2dff, 0xa66f, 0xa67c, 0xa67d, 0xa6f0, 0xa6f1, 0xa8e0, 0xa8e1,
    0xa8e2, 0xa8e3, 0xa8e4, 0xa8e5, 0xa8e6, 0xa8e7, 0xa8e8, 0xa8e9, 0xa8ea, 0xa8eb, 0xa8ec, 0xa8ed, 0xa8ee, 0xa8ef,
    0xa8f0, 0xa8f1, 0xaab0, 0xaab2, 0xaab3, 0xaab7, 0xaab8, 0xaabe, 0xaabf, 0xaac1, 0xfe20, 0xfe21, 0xfe22, 0xfe23,
    0xfe24, 0xfe25, 0xfe26, 0x10a0f, 0x10a38, 0x1d185, 0x1d186, 0x1d187, 0x1d188, 0x1d189, 0x1d1aa, 0x1d1ab, 0x1d1ac, 0x1d1ad,
    0x1d242, 0x1d243, 0x1d244,
};
static FILE *out;   // collects what to print, so that it arrives in one piece
static char *text; static size_t text_n;
static void begin(void) { free(text); text = NULL; out = open_memstream(&text, &text_n); }
static void finish(void) {
  fclose(out); out = NULL;
  for (size_t i = 0; i < text_n;) { ssize_t n = write(1, text + i, text_n - i); if (n <= 0) { if (errno == EINTR || errno == EAGAIN) continue; break; } i += n; }
}
static void utf8(int c) {
  if (c < 0x80) fputc(c, out);
  else if (c < 0x800) fprintf(out, "%c%c", 0xc0 | c >> 6, 0x80 | (c & 63));
  else if (c < 0x10000) fprintf(out, "%c%c%c", 0xe0 | c >> 12, 0x80 | (c >> 6 & 63), 0x80 | (c & 63));
  else fprintf(out, "%c%c%c%c", 0xf0 | c >> 18, 0x80 | (c >> 12 & 63), 0x80 | (c >> 6 & 63), 0x80 | (c & 63));
}
static void at(int y, int x) { fprintf(out, "\033[%d;%dH", y, x); }
static void pen(rgb c) { fprintf(out, "\033[38;2;%d;%d;%dm", (int)(c.r * 255 + .5f), (int)(c.g * 255 + .5f), (int)(c.b * 255 + .5f)); }

static NSString *ask_tmux(NSString *what) { // about this pane
  char line[256] = "";
  FILE *p = popen([NSString stringWithFormat:@"PATH=/opt/homebrew/bin:$PATH tmux display-message -p -t '%s' '%@' 2>/dev/null", getenv("TMUX_PANE") ?: "", what].UTF8String, "r");
  if (p) { if (!fgets(line, sizeof line, p)) line[0] = 0; pclose(p); }
  return [@(line) stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
}
static BOOL is_easy(void) { return access([NSHomeDirectory() stringByAppendingPathComponent:@".local/state/rice/easy.conf"].fileSystemRepresentation, F_OK) == 0; }

#define RING 6
typedef struct { int id, x, y, cols, rows, sent; canvas c; unsigned char *file[RING]; } picture;
static picture letters, dots;
static BOOL shows_images, easy, watched = YES;
static int windows = 1;   // terminals that look at this pane
static int W, H, cell_w, cell_h;
static BOOL panel;

static NSString *file_name(picture *p, int n) { return [NSTemporaryDirectory() stringByAppendingFormat:@"rice-player-%d-%d-%d", getpid(), p->id & 1, n]; }
static void memory_name(picture *p, int n, char *name) { snprintf(name, 32, "/rice-p%d-%d-%d", getpid(), p->id & 1, n); }
static void forget_picture(picture *p) {
  char name[32];
  for (int i = 0; i < RING; i++) {
    memory_name(p, i, name); shm_unlink(name);
    if (p->file[i]) { munmap(p->file[i], (size_t)p->c.w * p->c.h * 4); p->file[i] = NULL; unlink(file_name(p, i).fileSystemRepresentation); }
  }
}
// One terminal gets the picture through shared memory, which it removes after reading. With
// more terminals the first would take it from the others, so they share a file.
static BOOL send_picture(picture *p, void (^draw)(canvas)) {
  int n = p->sent++ % (windows > 1 ? 3 : RING);
  size_t bytes = (size_t)p->c.w * p->c.h * 4;
  char name[256];
  unsigned char *m = MAP_FAILED;
  if (!bytes) return NO;
  if (windows > 1) {
    snprintf(name, sizeof name, "%s", file_name(p, n).fileSystemRepresentation);
    if (!p->file[n]) {
      int fd = open(name, O_CREAT | O_TRUNC | O_RDWR | O_NOFOLLOW, 0600);
      if (fd < 0) return NO;
      m = ftruncate(fd, bytes) ? MAP_FAILED : mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
      close(fd);
      if (m == MAP_FAILED) return NO;
      p->file[n] = m;
    } else memset(m = p->file[n], 0, bytes);
  } else {
    memory_name(p, n, name);
    shm_unlink(name);
    int fd = shm_open(name, O_CREAT | O_EXCL | O_RDWR, 0600);
    if (fd < 0) return NO;
    m = ftruncate(fd, bytes) ? MAP_FAILED : mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (m == MAP_FAILED) { shm_unlink(name); return NO; }
  }
  draw((canvas){m, p->c.w, p->c.h});
  if (windows <= 1) munmap(m, bytes);
  NSString *where = [[NSData dataWithBytes:name length:strlen(name)] base64EncodedStringWithOptions:0];
  NSString *order = [NSString stringWithFormat:@"\033_Ga=T,U=1,q=2,f=32,t=%c,i=%d,p=1,s=%d,v=%d,c=%d,r=%d;%@\033\\", windows > 1 ? 'f' : 's', p->id, p->c.w, p->c.h, p->cols, p->rows, where];
  if (getenv("TMUX")) order = [NSString stringWithFormat:@"\033Ptmux;%@\033\\", [order stringByReplacingOccurrencesOfString:@"\033" withString:@"\033\033"]];
  fputs(order.UTF8String, out);
  return YES;
}
static void place_picture(picture *p, int cut_y, int cut_x, int cut_n) { // the cells that show it, except those under the controls
  for (int y = 0; y < p->rows; y++) {
    fprintf(out, "\033[38;2;%d;%d;%dm", p->id >> 16 & 255, p->id >> 8 & 255, p->id & 255); // the color is the number of the image
    BOOL jump = YES;
    for (int x = 0; x < p->cols; x++) {
      if (p->y + y == cut_y && p->x + x >= cut_x && p->x + x < cut_x + cut_n) { jump = YES; continue; }
      if (jump) { at(p->y + y, p->x + x); jump = NO; }
      utf8(0x10eeee); utf8(marks[y]); utf8(marks[x]);
    }
  }
  fputs("\033[39m", out);
}

// ---- The controls ----
enum { NOTHING, SHUFFLE, PREV, TOGGLE, NEXT, REPEAT, SEEK, QUIETER, LOUDER, SCENE, COLORS, HELP, LYRICS, LINE };
typedef struct { int x0, x1, act; } spot;
static spot spots[24];
static int spots_n, bar_y, bar_x, bar_w, seek_x, seek_w, hover;
static int scene, scenes[2] = {0, 1}; // 0 waves, 1 orbit: what is shown, and the choice for lyrics and for titles
static BOOL helping, dirty = YES;
static NSString *bar_was, *head_was;
static float gap, text_x, text_y; // of the letters, in pixels of their picture
static double browsing;           // until when the view stays where the wheel left it

static int cells_in(NSString *s) { // cells
  int n = 0;
  const char *c = s.UTF8String;
  wchar_t w; mbstate_t st = {0};
  for (size_t k; *c && (k = mbrtowc(&w, c, 8, &st)) && k < 9; c += k) { int one = wcwidth(w); n += w >= 0xf0000 || (w >= 0xe000 && w < 0xf900) ? 1 : one > 0 ? one : 0; }
  return n;
}
static NSString *cut(NSString *s, int room) {
  if (cells_in(s) <= room) return s;
  while (s.length && cells_in(s) >= room) s = [s substringToIndex:[s rangeOfComposedCharacterSequenceAtIndex:s.length - 1].location];
  return room > 0 ? [s stringByAppendingString:@"…"] : @"";
}
static NSString *clock_of(double s) { int n = (int)s; return n >= 3600 ? [NSString stringWithFormat:@"%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60] : [NSString stringWithFormat:@"%d:%02d", n / 60, n % 60]; }
static NSString *hint(int act) {
  switch (act) {
    case SHUFFLE: return @"shuffle  s"; case PREV: return @"previous  p"; case TOGGLE: return song.playing ? @"pause  space" : @"play  space"; case NEXT: return @"next  n"; case REPEAT: return @"repeat  r";
    case SEEK: return @"jump  ← →"; case QUIETER: return @"quieter  -"; case LOUDER: return @"louder  ="; case SCENE: return scene ? @"waves  v" : @"orbit  v"; case COLORS: return colors ? @"in color  c" : @"white  c";
    case LYRICS: return @"find lyrics  l"; case HELP: return @"all keys  ?";
  }
  return @"";
}

static const rgb DIM = {.42, .47, .62}, SOFT = {.60, .66, .80}, INK = {.87, .90, .96}, DARK = {.13, .17, .29};
static NSMutableString *bar;
static int bar_at;
static void piece(NSString *s, rgb c, int act) {
  if (act && act == hover) c = PINK;
  if (act) spots[spots_n++] = (spot){bar_at, bar_at + cells_in(s), act};
  [bar appendFormat:@"\033[38;2;%d;%d;%dm%@", (int)(c.r * 255), (int)(c.g * 255), (int)(c.b * 255), s];
  bar_at += cells_in(s);
}
static void measure_bar(void) {
  int fixed = panel ? 53 : 64;
  seek_w = W - fixed - (panel ? 2 : 8);
  if (seek_w > (panel ? 44 : 60)) seek_w = panel ? 44 : 60;
  if (seek_w < 6) seek_w = 0;
  bar_w = fixed + seek_w; if (bar_w > W) bar_w = W;
  bar_x = (W - bar_w) / 2 + 1;
}
static void draw_bar(void) {
  bar = [NSMutableString string]; spots_n = 0; bar_at = bar_x;
  double t = place();
  float v = volume();
  BOOL jump = can(@"SeekToPlaybackPosition") || !song.can.length;
  piece(@"  ", DIM, 0);
  piece(@"󰒟", !can(@"ShuffleMode") ? DARK : mode_of(@"SetShuffleMode") > 1 ? PINK : DIM, can(@"ShuffleMode") ? SHUFFLE : 0); piece(@"  ", DIM, 0);
  piece(@"󰒮", can(@"PreviousTrack") ? INK : DARK, can(@"PreviousTrack") ? PREV : 0); piece(@" ", DIM, 0);
  piece(song.playing ? @" 󰏤 " : @" 󰐊 ", song.any ? PINK : DARK, song.any ? TOGGLE : 0); piece(@" ", DIM, 0);
  piece(@"󰒭", can(@"NextTrack") ? INK : DARK, can(@"NextTrack") ? NEXT : 0); piece(@"  ", DIM, 0);
  int again = mode_of(@"SetRepeatMode");
  piece(again == 2 ? @"󰑘" : @"󰑖", !can(@"RepeatMode") ? DARK : again > 1 ? PINK : DIM, can(@"RepeatMode") ? REPEAT : 0); piece(@"   ", DIM, 0);
  NSString *a = song.any ? clock_of(t) : @"-:--", *b = song.length > 0 ? clock_of(song.length) : @"-:--";
  piece([a stringByPaddingToLength:a.length > 5 ? 7 : 5 withString:@" " startingAtIndex:0], SOFT, 0);
  seek_x = bar_at;
  if (seek_w) {
    float full = song.length > 0 ? clampf(t / song.length, 0, 1) * (seek_w - 1) : 0;
    BOOL lit = hover == SEEK && jump;
    int from = bar_at;
    for (int i = 0; i < seek_w; i++) piece(i == (int)full && song.length > 0 ? @"●" : i < full ? @"━" : @"─", i == (int)full && song.length > 0 ? WHITE : i < full ? across((float)i / seek_w) : lit ? DIM : DARK, 0);
    if (jump && song.length > 0) spots[spots_n++] = (spot){from, bar_at, SEEK};
  }
  piece([@" " stringByAppendingString:b], SOFT, 0); piece(@"   ", DIM, 0);
  piece(@"󰝞", v < 0 ? DARK : DIM, v < 0 ? 0 : QUIETER); piece(v < 0 ? @"  –  " : [NSString stringWithFormat:@"%4.0f ", v * 100], SOFT, 0); piece(@"󰝝", v < 0 ? DARK : DIM, v < 0 ? 0 : LOUDER); piece(@"   ", DIM, 0);
  piece(scene ? @"󰀘" : @"󰞍", DIM, SCENE); piece(@"  ", DIM, 0); piece(@"󰏘", DIM, COLORS); piece(@"  ", DIM, 0); piece(@"󰋗", helping ? PINK : DIM, HELP);
  int left = bar_x + bar_w - bar_at;
  if (left > 3) { NSString *h = cut([@"  " stringByAppendingString:hint(hover)], left - 1); piece([h stringByPaddingToLength:h.length + left - cells_in(h) withString:@" " startingAtIndex:0], VIOLET, 0); }
  if ([bar isEqual:bar_was]) return;
  bar_was = bar;
  at(bar_y, bar_x); fprintf(out, "\033[0m%s\033[0m", bar.UTF8String);
}

static NSString *note(void) {
  switch (words) {
    case LOOKING: return @"looking for lyrics"; case NONE_FOUND: return @"no lyrics for this one"; case NOT_ASKED: return @"press l to look for lyrics";
    case OFFLINE: return @"could not reach the lyrics, l tries again"; case UNTIMED: return @"these lyrics have no times, scroll to read"; case NO_WORDS: return @"instrumental";
  }
  return @"";
}
static void draw_head(void) {
  NSString *left = !song.any ? @"" : is_title() ? song.app : song.artist.length ? [NSString stringWithFormat:@"%@ · %@", song.title, song.artist] : song.title;
  NSString *right = song.any ? note() : @"";
  if (fabs(shift) > .01 && words == TIMED) right = [NSString stringWithFormat:@"lyrics %+.2g s", shift];
  if (!panel) left = left.uppercaseString;
  int room = W - 6 - (right.length ? cells_in(right) + 3 : 0);
  left = cut(left, room);
  NSString *all = [NSString stringWithFormat:@"%@|%@", left, right];
  if ([all isEqual:head_was]) return;
  head_was = all;
  int y = panel ? 1 : 2, n = cells_in(left) + (right.length ? 3 + cells_in(right) : 0);
  at(y, 1); fputs("\033[0m\033[2K", out);
  at(y, panel ? 3 : (W - n) / 2 + 1);
  pen(SOFT); fputs(left.UTF8String, out);
  if (right.length) { pen(DIM); fprintf(out, "%s%s", left.length ? " · " : "", right.UTF8String); }
  fputs("\033[0m", out);
}
static void stars_in_cells(void) { // beside the picture with the letters
  for (int y = letters.y; y < letters.y + letters.rows; y++) for (int x = 1; x <= W; x++) {
    if ((x >= letters.x && x < letters.x + letters.cols) || chance(x + 500, y) > .016f) continue;
    float a = .15f + .4f * chance(x, y + 600);
    rgb c = across(chance(x + 7, y));
    at(y, x); pen((rgb){.043f + c.r * a, .063f + c.g * a, .125f + c.b * a});
    utf8(0x2800 | 1 << (scramble(x, y) & 7));
  }
}
static void draw_help(void) {
  static const char *keys[][2] = {
    {"space", "play or pause"}, {"n  p", "next, previous"}, {"← →", "5 seconds back or ahead"}, {"↑ ↓", "look through the lyrics"}, {"click a line", "jump to it"},
    {"-  =", "quieter, louder"}, {"s  r", "shuffle, repeat"}, {"[  ]", "lyrics earlier or later"}, {"l", "find lyrics, also for videos"}, {"v  c", "waves or orbit, color or white"},
    {"o", "open the app that plays"}, {"q", "close"},
  };
  int columns = W >= 84 ? 2 : 1, n = panel ? 11 : 12, rows = (n + columns - 1) / columns, x = (W - columns * 42) / 2 + 1, y = letters.y + (letters.rows - rows) / 2;
  if (x < 1) x = 1;
  for (int r = 0; r < letters.rows; r++) { at(letters.y + r, letters.x); fprintf(out, "\033[0m%*s", letters.cols, ""); }
  for (int i = 0; i < n; i++) {
    if (y + i % rows < letters.y || y + i % rows >= letters.y + letters.rows) continue;
    at(y + i % rows, x + i / rows * 42);
    int pad = 13 - cells_in(@(keys[i][0]));
    pen(PINK); fprintf(out, "%*s%s  ", pad, "", keys[i][0]);
    pen(SOFT); fputs(keys[i][1], out);
  }
  fputs("\033[0m", out);
}

// ---- The view ----
static void lay_out(void) {
  struct winsize s = {0};
  ioctl(1, TIOCGWINSZ, &s);
  W = s.ws_col ?: 80; H = s.ws_row ?: 24;
  cell_w = s.ws_xpixel / W; cell_h = s.ws_ypixel / H;
  if (cell_w < 4 || cell_h < 8 || cell_w > 60 || cell_h > 120) cell_w = 17, cell_h = 37;
}
static void arrange(void) { // where everything goes in W x H cells
  forget_picture(&letters); forget_picture(&dots); forget_letters();
  int most = (int)(sizeof marks / sizeof *marks);
  int id = 0x5a0000 + getpid() % 0x4000 * 2;
  one = panel || H < 24 || W < 90;
  int top = one ? (H < 6 ? 1 : 2) : 3;
  bar_y = one ? H : H - 1;
  measure_bar();
  letters = (picture){.id = id, .x = 1, .y = top}; dots = (picture){.id = id + 1, .x = 1};
  if (one) {
    letters.cols = W; letters.rows = H - top;
    if (H < 4) letters.rows = 0;
  } else {
    letters.cols = W > 150 ? 150 : W; letters.x = (W - letters.cols) / 2 + 1;
    letters.rows = (int)(H * .47f);
    dots.y = top + letters.rows; dots.rows = H - dots.y + 1; dots.cols = W;
  }
  if (letters.rows > most) letters.rows = most;
  if (letters.cols > most) letters.cols = most;
  if (dots.rows > most) dots.rows = most;
  if (dots.cols > most) dots.cols = most;
  letters.c = (canvas){NULL, letters.cols * cell_w, letters.rows * cell_h};
  dots.c = (canvas){NULL, dots.cols * cell_w / 2, dots.rows * cell_h / 2}; // half as fine: a dot is still round
  widest = (int)(letters.c.w * (one ? scene ? .60f : .94f : .98f)) & ~3;
  type = one ? (int)fminf(letters.c.h / 5.4f, letters.c.w / 22.f) : (int)fminf(letters.c.h / 10.2f, W * cell_w / 34.f);
  if (type < 18) type = 18;
  gap = type * (one ? 1.24f : 1.20f);
  text_x = letters.c.w * (one && scene ? .315f : .5f); text_y = letters.c.h * (one ? .44f : .50f);
  dirty = YES;
}
static void paint_letters(canvas c, double t) {
  if (one) { if (scene) orbit(c, 1, c.w * .81f); else { stars(c, 1, 0, YES); landscape(c, .8f, t, .90f); } }
  else stars(c, 1, 0, NO);
  draw_letters(c, t, text_x, is_title() ? c.h * (one ? .48f : .60f) : text_y, gap * title_size() * (is_title() ? 1.05f : 1));
}
static void paint_dots(canvas c, double t) { if (scene) orbit(c, .5f, c.w / 2.f); else { stars(c, .5f, 6, YES); landscape(c, .5f, t, 0); } }

static void words_in_cells(void) { // for terminals without pictures
  int middle_row = letters.y + letters.rows / 2, c = is_title() ? (int)lines.count / 2 : (int)roundf(to_line);
  for (int r = 0; r < letters.rows; r++) {
    int i = c + letters.y + r - middle_row;
    at(letters.y + r, 1); fputs("\033[0m\033[2K", out);
    if (i < 0 || i >= (int)lines.count) continue;
    NSString *s = cut(lines[i], W - 2);
    at(letters.y + r, (W - cells_in(s)) / 2 + 1);
    if (is_title() || i == sung) { pen(WHITE); fputs("\033[1m", out); } else { pen(abs(i - c) < 3 ? SOFT : DIM); fputs("\033[3m", out); }
    fprintf(out, "%s\033[0m", s.UTF8String);
  }
}

static void glide_to(float line, double t) { if (line == to_line) return; from_line = middle(t); to_line = line; glide_at = t; }
static int kind(void) { return words != TIMED && words != UNTIMED && words != LOOKING; } // 0 lyrics, 1 only a title
static void new_song(void) { // or other lyrics
  if (scene != scenes[kind()]) { scene = scenes[kind()]; arrange(); }
  sung = before = -2; browsing = 0;
  from_line = to_line = words == UNTIMED ? 2 : fmaxf(0, line_at(place()));
  lit_at = now(); glide_at = 0; head_was = nil; dirty = YES;
}
static BOOL follow(double t) { // the lyrics; tells whether the line changed
  if (words != TIMED) { if (sung != 0) { sung = 0; lit_at = t; return YES; } return NO; }
  int i = line_at(place() + .25); // the light needs a moment to run through
  BOOL changed = i != sung;
  if (changed) { before = sung; sung = i; lit_at = t; if (before >= -1 && !easy) { waves[wave++ % 3] = t; } }
  if (t > browsing) glide_to(fmaxf(0, i), t);
  return changed;
}
static void refresh_song(void) {
  read_song();
  NSString *key = song.any ? [NSString stringWithFormat:@"%@\n%@\n%@\n%.0f", song.title, song.artist, song.album, song.length] : @"";
  if ([key isEqual:song_key]) return;
  song_key = key;
  if (song.any) find_lyrics(NO); else { free(times); times = NULL; words = NO_SONG; show_title(); }
  new_song();
}

static NSString *settings(void) { return [NSHomeDirectory() stringByAppendingPathComponent:@".local/state/rice/music"]; }
static void act(int what, int x) {
  double t = place();
  switch (what) {
    case TOGGLE: control("toggle"); break;
    case NEXT: control("next"); break;
    case PREV: control("prev"); break;
    case SHUFFLE: control("shuffle"); break;
    case REPEAT: control("repeat"); break;
    case SEEK: if (seek_w > 1 && song.length > 0) go_to(song.length * clampf((x - seek_x) / (seek_w - 1.f), 0, 1)); break;
    case QUIETER: case LOUDER: { float v = volume(); if (v >= 0) set_volume(v + (what == LOUDER ? .05f : -.05f)); break; }
    case SCENE: scene = scenes[kind()] = !scene; arrange(); break;
    case COLORS: colors = !colors; dirty = YES; break;
    case HELP: helping = !helping; dirty = YES; break;
    case LYRICS: if (song.any && (is_title() || words == UNTIMED) && words != LOOKING) { find_lyrics(YES); new_song(); } break;
    case LINE: if (words == TIMED && x >= 0 && x < (int)lines.count) { browsing = 0; go_to(times[x] + shift + .02); } break;
    case NOTHING: break;
  }
  (void)t;
  if (what == SCENE || what == COLORS) [[NSString stringWithFormat:@"%d %d %d\n", scenes[0], scenes[1], colors] writeToFile:settings() atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
static void look_through(float by, double t) {
  if (is_title()) return;
  glide_to(clampf(roundf(to_line) + by, 0, lines.count - 1), t);
  browsing = words == TIMED ? t + 4 : 1e18;
}
static int line_under(int x, int y, double t) { // the lyrics line in this cell
  if (words != TIMED || helping || y < letters.y || y >= letters.y + letters.rows || x < letters.x || x >= letters.x + letters.cols) return -1;
  int i = shows_images ? (int)roundf(middle(t) + ((y - letters.y + .5f) * cell_h - text_y) / gap) : (int)roundf(to_line) + y - letters.y - letters.rows / 2;
  return i >= 0 && i < (int)lines.count ? i : -1;
}

static BOOL input(const char *b, ssize_t n, double t) { // NO when it is time to go
  for (ssize_t i = 0; i < n; i++) {
    if (b[i] == 27 && i + 1 < n && (b[i + 1] == '[' || b[i + 1] == 'O')) {
      ssize_t j = i + 2;
      while (j < n && (b[j] < 0x40 || b[j] > 0x7e)) j++;
      if (j >= n) break;
      char end = b[j];
      if (b[i + 2] == '<' && (end == 'M' || end == 'm')) {
        int k = 0, x = 0, y = 0;
        sscanf(b + i + 3, "%d;%d;%d", &k, &x, &y);
        int over_it = NOTHING;
        for (int s = 0; s < spots_n; s++) if (y == bar_y && x >= spots[s].x0 && x < spots[s].x1) over_it = spots[s].act;
        if (k & 64) look_through(k & 1 ? 1 : -1, t);
        else if (k & 32) { hover = over_it; if ((k & 3) == 0 && over_it == SEEK) act(SEEK, x); }
        else if (end == 'M' && (k & 3) == 0) {
          if (over_it) act(over_it, x);
          else act(LINE, line_under(x, y, t));
        }
      } else if (end == 'A') look_through(-1, t);
      else if (end == 'B') look_through(1, t);
      else if (end == 'C') go_to(place() + 5);
      else if (end == 'D') go_to(place() - 5);
      i = j;
      continue;
    }
    switch (b[i]) {
      case ' ': act(TOGGLE, 0); break;
      case 'n': case '.': act(NEXT, 0); break;
      case 'p': case ',': act(PREV, 0); break;
      case 's': act(SHUFFLE, 0); break;
      case 'r': act(REPEAT, 0); break;
      case '-': act(QUIETER, 0); break;
      case '=': case '+': act(LOUDER, 0); break;
      case 'v': act(SCENE, 0); break;
      case 'c': act(COLORS, 0); break;
      case 'l': act(LYRICS, 0); break;
      case '?': case 'h': act(HELP, 0); break;
      case '[': case ']': if (words == TIMED) { shift += b[i] == '[' ? -.25 : .25; save_shift(); head_was = nil; } break;
      case 'o': if (song.bundle.length) [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/usr/bin/open"] arguments:@[@"-b", song.bundle] error:nil terminationHandler:nil]; break;
      case 27: if (helping) { act(HELP, 0); break; } // else like q
      case 'q': case 3: if (!panel) return NO; else if (helping) act(HELP, 0); break;
    }
  }
  return YES;
}

static void make_folder(void) {
  folder = getenv("RICE_MUSIC") ? @(getenv("RICE_MUSIC")) : [NSHomeDirectory() stringByAppendingPathComponent:@".cache/rice/music"];
  [NSFileManager.defaultManager createDirectoryAtPath:[folder stringByAppendingPathComponent:@"lyrics"] withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @0700} error:nil];
}
static void keep_listening(void) { // tells the listener that somebody cares, and starts it if there is none
  if (getenv("RICE_MUSIC")) return;
  const char *asked = [folder stringByAppendingPathComponent:@"asked"].fileSystemRepresentation;
  close(open(asked, O_CREAT | O_WRONLY, 0600)); utimes(asked, NULL);
  int fd = open([folder stringByAppendingPathComponent:@"lock"].fileSystemRepresentation, O_CREAT | O_RDWR | O_CLOEXEC, 0600);
  BOOL alone = fd >= 0 && !flock(fd, LOCK_EX | LOCK_NB);
  if (fd >= 0) close(fd);
  if (alone) [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:NSProcessInfo.processInfo.arguments[0]] arguments:@[@"listen"] error:nil terminationHandler:nil];
}
static int listen_to_mac(void) {
  if (getenv("RICE_MUSIC")) return 0;
  int fd = open([folder stringByAppendingPathComponent:@"lock"].fileSystemRepresentation, O_CREAT | O_RDWR, 0600);
  if (fd < 0 || flock(fd, LOCK_EX | LOCK_NB)) return 0; // there is one. The lock lasts as long as osascript has the file
  setsid();
  int none = open("/dev/null", O_RDWR);
  for (int i = 0; i < 3; i++) dup2(none, i);
  execl("/usr/bin/osascript", "osascript", "-l", "JavaScript", [NSHomeDirectory() stringByAppendingPathComponent:@"dotfiles/music/listen.js"].fileSystemRepresentation, NULL);
  return 1;
}

static struct termios was;
static void leave(void) {
  begin();
  for (int i = 0; i < 2; i++) {
    NSString *gone = [NSString stringWithFormat:@"\033_Ga=d,d=I,q=2,i=%d\033\\", (i ? dots : letters).id];
    if (getenv("TMUX")) gone = [NSString stringWithFormat:@"\033Ptmux;%@\033\\", [gone stringByReplacingOccurrencesOfString:@"\033" withString:@"\033\033"]];
    if (shows_images) fputs(gone.UTF8String, out);
  }
  fputs("\033[?1003l\033[?1006l\033[?1004l\033[?25h\033[0m\033[?1049l", out);
  finish();
  forget_picture(&letters); forget_picture(&dots);
  tcsetattr(0, TCSAFLUSH, &was);
}
static void look_around(void) { // is anybody watching, on how many terminals, and is easy mode on
  BOOL was_easy = easy; int had = windows;
  easy = is_easy();
  if (getenv("TMUX")) {
    int attached = 1, active = 1;
    sscanf(ask_tmux(@"#{session_attached} #{window_active}").UTF8String, "%d %d", &attached, &active);
    BOOL see = attached > 0 && active;
    if (see && !watched) dirty = YES;
    watched = see; windows = attached > 0 ? attached : 1;
  }
  if (easy != was_easy || (windows > 1) != (had > 1)) { forget_picture(&letters); forget_picture(&dots); dirty = YES; }
}

static int view(void) {
  if (!isatty(0) || !isatty(1)) return 2;
  make_folder();
  keep_listening();
  NSArray *saved = [[NSString stringWithContentsOfFile:settings() encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@" "];
  if (saved.count == 3) scenes[0] = [saved[0] intValue] != 0, scenes[1] = [saved[1] intValue] != 0, colors = [saved[2] intValue] != 0;
  NSString *terminal = getenv("TMUX") ? ask_tmux(@"#{client_termname}") : @(getenv("TERM") ?: "");
  shows_images = [terminal containsString:@"ghostty"] || [terminal containsString:@"kitty"] || (!terminal.length && getenv("GHOSTTY_RESOURCES_DIR"));

  tcgetattr(0, &was);
  struct termios raw = was;
  raw.c_lflag &= ~(ICANON | ECHO | ISIG | IEXTEN); raw.c_iflag &= ~(IXON | ICRNL);
  tcsetattr(0, TCSAFLUSH, &raw);
  lay_out(); arrange();
  look_around();
  refresh_song();

  int kq = wake_up = kqueue(), dir = open(folder.fileSystemRepresentation, O_EVTONLY | O_CLOEXEC);
  fcntl(kq, F_SETFD, FD_CLOEXEC);
  static const int signals[] = {SIGWINCH, SIGTERM, SIGHUP, SIGINT};
  struct kevent e[8];
  for (int i = 0; i < 4; i++) { signal(signals[i], SIG_IGN); EV_SET(&e[i], signals[i], EVFILT_SIGNAL, EV_ADD, 0, 0, NULL); }
  EV_SET(&e[4], 0, EVFILT_READ, EV_ADD, 0, 0, NULL);
  EV_SET(&e[5], dir, EVFILT_VNODE, EV_ADD | EV_CLEAR, NOTE_WRITE, 0, NULL);
  EV_SET(&e[6], 1, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, NULL);
  kevent(kq, e, 7, NULL, 0, NULL);
  signal(SIGPIPE, SIG_IGN);

  begin(); fputs("\033[?1049h\033[?25l\033[?1003h\033[?1006h\033[?1004h\033[2J", out); finish();
  double last = now(), looked = last, asked = last;
  FILE *bell = NULL; // rings when the dashboard comes back into view
  BOOL going = YES;
  while (going) @autoreleasepool { // so that nothing piles up while it runs
    double t = now(), dt = fmin(t - last, .1);
    last = t;
    if (t - looked > (watched ? 3 : 5) || !watched) { if (t - looked > .2) { look_around(); looked = t; } }
    if (t - asked > 60) { keep_listening(); asked = t; }

    BOOL changed = follow(t);
    float want = song.playing && watched && !easy;
    speed += (want - speed) * fmin(1, dt * 3);
    if (fabsf(want - speed) < .02f) speed = want;
    flow += dt * speed;
    BOOL gliding = !easy && (t - glide_at < GLIDE + .05 || t - lit_at < LIGHT + .1), moving = speed > 0 || (!easy && t - waves[(wave + 2) % 3] < 2.2 && !scene && wave);
    if (easy) { from_line = to_line; if (t - lit_at < 1) lit_at = t - 10; }

    if (watched) {
      begin();
      fputs("\033[?2026h", out);
      if (dirty) { bar_was = head_was = nil; if (one || shows_images) fputs("\033[0m\033[2J", out); }
      if (H >= 2) draw_head();
      static BOOL was_gliding;
      static double drawn;
      BOOL due = t - drawn > 1 / 31.; // the dots move slowly, 30 pictures a second are plenty
      if (letters.rows > 0) {
        if (shows_images) {
          BOOL draw_one = dirty || changed || gliding || was_gliding || (one && moving && due), draw_two = !one && (dirty || (moving && due) || (easy && changed));
          if (draw_one && !helping) send_picture(&letters, ^(canvas c) { paint_letters(c, t); });
          if (draw_two) send_picture(&dots, ^(canvas c) { paint_dots(c, t); });
          if (draw_two || (one && draw_one)) drawn = t;
          if (dirty && !helping) place_picture(&letters, 0, 0, 0);
          if (dirty && !one) { place_picture(&dots, bar_y, bar_x, bar_w); stars_in_cells(); }
        } else if (dirty || changed || gliding) words_in_cells();
        if (helping && dirty) draw_help();
      }
      was_gliding = gliding;
      draw_bar();
      fputs("\033[?2026l", out);
      dirty = NO;
      finish();
    }

    double rest; // until the next thing happens
    if (!watched) rest = 5;
    else if (gliding && shows_images) rest = 1 / 60.;
    else if (moving && shows_images && letters.rows > 0) rest = 1 / 30.;
    else if (song.playing) { // the clock, or the next line
      rest = 1 - fmod(place(), 1) + .01;
      if (words == TIMED && sung + 1 < (int)lines.count) rest = fmin(rest, fmax(.01, times[sung + 1] + shift - place() - .11));
    } else rest = 30;
    if (browsing > t && browsing < 1e17) rest = fmin(rest, browsing - t + .01);
    rest = fmax(.001, rest - (now() - t));
    if (!watched && !bell && getenv("TMUX")) {
      bell = popen("PATH=/opt/homebrew/bin:$PATH exec tmux wait-for dash-shown 2>/dev/null", "r");
      if (bell) { struct kevent b; EV_SET(&b, fileno(bell), EVFILT_READ, EV_ADD, 0, 0, NULL); kevent(kq, &b, 1, NULL, 0, NULL); }
    }
    int n = kevent(kq, NULL, 0, e, 8, &(struct timespec){(time_t)rest, (long)((rest - (time_t)rest) * 1e9)});
    for (int i = 0; i < n; i++) {
      if (e[i].filter == EVFILT_SIGNAL) { if (e[i].ident == SIGWINCH) { lay_out(); arrange(); } else going = NO; }
      else if (e[i].filter == EVFILT_VNODE) refresh_song();
      else if (e[i].filter == EVFILT_USER) {
        NSDictionary *d;
        @synchronized (folder) { d = arrived; arrived = nil; }
        if ([d[@"key"] isEqual:song_key]) { take(d); new_song(); }
      } else if (bell && (int)e[i].ident == fileno(bell)) { pclose(bell); bell = NULL; looked = 0; }
      else if (e[i].ident == 0) {
        char b[1024];
        ssize_t got = read(0, b, sizeof b - 1);
        if (got <= 0) { going = NO; continue; }
        b[got] = 0;
        if (strstr(b, "\033[I")) looked = 0; // somebody came back
        going = input(b, got, now()) && going;
      }
    }
  }
  if (bell) { system([NSString stringWithFormat:@"pkill -P %d -f 'wait-for dash-shown'", getpid()].UTF8String); pclose(bell); }
  leave();
  return 0;
}

static int frame(const char *file, double seconds) { // everything in one picture, on the background of the terminal
  shows_images = YES; cell_w = 17; cell_h = 37;
  colors = getenv("WHITE") != NULL; scene = scenes[0] = scenes[1] = getenv("ORBIT") != NULL;
  make_folder(); arrange(); refresh_song();
  for (int i = 0; i < 150 && words == LOOKING; i++) { usleep(100000); @synchronized (folder) { if (arrived) { take(arrived); new_song(); } } }
  song.playing = NO; song.place = seconds; flow = seconds;
  int i = sung = words == TIMED ? line_at(seconds) : 0;
  before = i - 1; lit_at = words == TIMED && i >= 0 ? 100 + times[i] + shift - seconds : 0;
  to_line = fmaxf(0, i); from_line = fmaxf(0, i - 1); glide_at = lit_at;
  if (words == TIMED) waves[0] = lit_at;
  int w = W * cell_w, h = H * cell_h;
  unsigned char *all = malloc((size_t)w * h * 4);
  for (int k = 0; k < w * h; k++) memcpy(all + k * 4, (unsigned char[]){11, 16, 32, 255}, 4);
  double took = now();
  for (int k = 0; k < 2; k++) {
    picture *p = k ? &dots : &letters;
    if (!p->rows) continue;
    canvas c = p->c; c.px = calloc(c.w * c.h, 4);
    if (k) paint_dots(c, 100); else paint_letters(c, 100);
    int s = k ? 2 : 1;
    for (int y = 0; y < c.h * s; y++) for (int x = 0; x < c.w * s; x++) {
      int X = (p->x - 1) * cell_w + x, Y = (p->y - 1) * cell_h + y;
      unsigned char *f = c.px + (y / s * c.w + x / s) * 4;
      if (X < w && Y < h) over(all + ((size_t)Y * w + X) * 4, (rgb){f[0] / 255.f, f[1] / 255.f, f[2] / 255.f}, f[3] / 255.f);
    }
    free(c.px);
    fprintf(stderr, "%s %.1f ms\n", k ? "dots" : "letters", (now() - took) * 1e3); took = now();
  }
  FILE *f = fopen(file, "wb");
  if (!f) return 1;
  fwrite(all, 4, (size_t)w * h, f); fclose(f);
  return 0;
}

int main(int argc, char **argv) {
  @autoreleasepool {
    setlocale(LC_CTYPE, "en_US.UTF-8");
    const char *what = argc > 1 ? argv[1] : "";
    make_folder();
    if (!strcmp(what, "listen")) return listen_to_mac();
    if (!strcmp(what, "frame") && argc > 5) { W = atoi(argv[3]); H = atoi(argv[4]); panel = getenv("PANEL") != NULL; return frame(argv[2], atof(argv[5])); }
    if (!*what || !strcmp(what, "panel")) { panel = *what; int bad = view(); if (bad != 2) return bad; what = "now"; }
    keep_listening();
    read_song();
    if (!strcmp(what, "now")) {
      if (!song.any) { puts("Nothing is playing."); return 0; }
      printf("%s%s%s\n%s%s of %s, %s\n", song.title.UTF8String, song.artist.length ? " · " : "", song.artist.UTF8String, song.playing ? "" : "paused at ", clock_of(place()).UTF8String, song.length > 0 ? clock_of(song.length).UTF8String : "?", song.app.UTF8String);
      return 0;
    }
    if (!strcmp(what, "seek") && argc > 2) { double s = atof(argv[2]); go_to(argv[2][0] == '+' || argv[2][0] == '-' ? place() + s : s); }
    else if (!control(what)) { fprintf(stderr, "usage: music [toggle | next | prev | shuffle | repeat | seek SECONDS | now]\n"); return 1; }
    [NSThread sleepForTimeInterval:.15]; // the message still has to leave
  }
  return 0;
}
