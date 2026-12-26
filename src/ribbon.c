// Prints processor, memory and battery use, and the live cricket score, for the tmux ribbon.
// One small program instead of the dozen that ps, vm_stat, pmset and awk need.
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/ps/IOPSKeys.h>
#include <IOKit/ps/IOPowerSources.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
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
  if (time(NULL) < due || fork()) return;
  setsid(); // tmux must not wait for it
  int null = open("/dev/null", O_RDWR);
  for (int i = 0; i < 3; i++) dup2(null, i);
  snprintf(path, sizeof path, "%s/dotfiles/bin/cricket", home);
  execl(path, path, "ribbon", (char *)NULL);
  _exit(1);
}

int main(int argc, char **argv) {
  if (argc > 1 && !strcmp(argv[1], "cricket")) {
    cricket();
    return 0;
  }
  if (argc > 1 && !strcmp(argv[1], "battery")) {
    int charging = 0, p = battery(&charging);
    if (p < 0) return 0;
    const char *icon = charging ? "\U000f0084" : p >= 90 ? "\U000f0079" : p >= 60 ? "\U000f0080" : p >= 30 ? "\U000f007d" : "\U000f007a";
    printf("%s %d%%", icon, p);
    return 0;
  }
  uint64_t b0, t0, b1, t1;
  int cpu = 0;
  if (!ticks(&b0, &t0)) {
    usleep(300000); // asleep, so measuring costs nothing
    if (!ticks(&b1, &t1) && t1 > t0) cpu = (int)((b1 - b0) * 100 / (t1 - t0));
  }
  printf("\U000f0ee0 %d%%  \U000f035b %d%%", cpu, memory());
  return 0;
}
