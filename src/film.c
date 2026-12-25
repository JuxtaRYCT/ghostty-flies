// Packs a short film into one picture, so Ghostty can show it as a background.
// bin/film runs this; ghostty/shaders/scenery/film.glsl plays the result.
//
//   film WIDTH HEIGHT FRAMES OVERLAP PINK out.png out.glsl < frames as raw rgb24
//
// Every dot of the scenery is a block of 4x4 pixels. Its 16 pixels have three
// colors each, which makes 48 numbers: the dot's brightness in 48 frames. The red
// of all pixels comes first, then green, then blue. Text in front of a block
// then only hides that one dot. Colors are the same for the whole film: TONES in
// out.glsl holds one for every brightness.
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <zlib.h>

enum { SLOTS = 48, TONES = 9, LEVELS = 64 }; // fewer levels make a smaller file
#define BRIGHTNESS .36 // average, 0 to 1

static void die(const char *why) { fprintf(stderr, "film: %s\n", why); exit(1); }
static float clamp01(float x) { return x < 0 ? 0 : x > 1 ? 1 : x; }

// Averages every pixel with its neighbors, three times, which comes close to a soft blur.
static void blur(const float *in, float *out, float *tmp, int w, int h, int r) {
    memcpy(out, in, sizeof(float) * w * h);
    for (int pass = 0; pass < 3; pass++) {
        for (int y = 0; y < h; y++) {
            float sum = 0;
            for (int x = -r; x <= r; x++) sum += out[y * w + (x < 0 ? 0 : x)];
            for (int x = 0; x < w; x++) {
                tmp[y * w + x] = sum / (2 * r + 1);
                int add = x + r + 1 < w ? x + r + 1 : w - 1, drop = x - r > 0 ? x - r : 0;
                sum += out[y * w + add] - out[y * w + drop];
            }
        }
        for (int x = 0; x < w; x++) {
            float sum = 0;
            for (int y = -r; y <= r; y++) sum += tmp[(y < 0 ? 0 : y) * w + x];
            for (int y = 0; y < h; y++) {
                out[y * w + x] = sum / (2 * r + 1);
                int add = y + r + 1 < h ? y + r + 1 : h - 1, drop = y - r > 0 ? y - r : 0;
                sum += tmp[add * w + x] - tmp[drop * w + x];
            }
        }
    }
}

static void chunk(FILE *f, const char *name, const unsigned char *data, unsigned n) {
    unsigned char b[4] = {n >> 24, n >> 16, n >> 8, n};
    fwrite(b, 1, 4, f), fwrite(name, 1, 4, f);
    if (n) fwrite(data, 1, n, f);
    unsigned crc = crc32(crc32(0, (const unsigned char *)name, 4), data, n);
    unsigned char c[4] = {crc >> 24, crc >> 16, crc >> 8, crc};
    fwrite(c, 1, 4, f);
}

static void writePng(const char *path, const unsigned char *rgb, int w, int h) {
    size_t row = (size_t)w * 3 + 1, size = row * h;
    unsigned char *raw = malloc(size);
    for (int y = 0; y < h; y++) { // each pixel is stored as the change from the one before it
        unsigned char *o = raw + row * y;
        const unsigned char *p = rgb + (size_t)y * w * 3;
        *o++ = 1;
        for (int x = 0; x < w * 3; x++) o[x] = p[x] - (x < 3 ? 0 : p[x - 3]);
    }
    uLongf n = compressBound(size);
    unsigned char *z = malloc(n);
    if (compress2(z, &n, raw, size, 6) != Z_OK) die("could not compress the picture");
    FILE *f = fopen(path, "wb");
    if (!f) die("could not write the picture");
    unsigned char head[13] = {w >> 24, w >> 16, w >> 8, w, h >> 24, h >> 16, h >> 8, h, 8, 2, 0, 0, 0};
    fwrite("\x89PNG\r\n\x1a\n", 1, 8, f);
    chunk(f, "IHDR", head, 13), chunk(f, "IDAT", z, n), chunk(f, "IEND", NULL, 0);
    if (fclose(f)) die("could not write the picture");
}

int main(int argc, char **argv) {
    if (argc != 8) die("usage: film WIDTH HEIGHT FRAMES OVERLAP PINK out.png out.glsl < rgb24");
    int w = atoi(argv[1]), h = atoi(argv[2]), frames = atoi(argv[3]), overlap = atoi(argv[4]);
    float pink = atof(argv[5]);
    if (w < 8 || h < 8 || frames < 2 || frames > SLOTS || overlap < 0 || overlap > frames) die("bad size");
    size_t area = (size_t)w * h;
    int all = frames + overlap;
    unsigned char *in = malloc(area * 3 * all);
    if (fread(in, 1, area * 3 * all, stdin) != area * 3 * all) die("the film is too short");

    // The end melts into the beginning, so it can repeat without a jump.
    for (int i = 0; i < overlap; i++) {
        float t = (i + 1.f) / (overlap + 1);
        unsigned char *a = in + area * 3 * i, *b = in + area * 3 * (frames + i);
        for (size_t p = 0; p < area * 3; p++) a[p] = a[p] * t + b[p] * (1 - t) + .5f;
    }

    // Brightness: use the full range, bring out detail, and set the overall level.
    float *l = malloc(sizeof(float) * area * frames), *soft = malloc(sizeof(float) * area), *tmp = malloc(sizeof(float) * area);
    long count[256] = {0};
    for (size_t p = 0; p < area * frames; p++) {
        l[p] = (.30f * in[p * 3] + .59f * in[p * 3 + 1] + .11f * in[p * 3 + 2]) / 255;
        count[(int)(l[p] * 255)]++;
    }
    long total = area * frames, seen = 0;
    int dark = 0, bright = 255;
    while (dark < 255 && (seen += count[dark]) < total * .01) dark++;
    seen = 0;
    while (bright > dark + 1 && (seen += count[bright]) < total * .002) bright--;
    for (int f = 0; f < frames; f++) {
        float *a = l + area * f;
        for (size_t p = 0; p < area; p++) a[p] = clamp01((a[p] * 255 - dark) / (bright - dark));
        for (int step = 0; step < 2; step++) {
            blur(a, soft, tmp, w, h, step ? 1 : 7);
            for (size_t p = 0; p < area; p++) a[p] = clamp01(a[p] + (a[p] - soft[p]) * .6f);
        }
    }
    long fine[1024] = {0};
    for (size_t p = 0; p < area * frames; p++) fine[(int)(l[p] * 1023)]++;
    float low = .3f, high = 4, power = 1;
    for (int i = 0; i < 20; i++) {
        double mean = 0;
        power = (low + high) / 2;
        for (int b = 0; b < 1024; b++) mean += fine[b] * pow(b / 1023., power);
        if (mean / total > BRIGHTNESS) low = power; else high = power;
    }
    for (size_t p = 0; p < area * frames; p++) l[p] = powf(l[p], power);

    // Color: the average one at each brightness, moved toward blue, violet and pink.
    static const float house[TONES][3] = {{.03, .05, .16}, {.09, .15, .46}, {.14, .29, .80}, {.27, .40, 1}, {.52, .42, 1},
                                          {.86, .44, .92}, {1, .47, .76}, {1, .64, .84}, {1, .90, .97}};
    double sum[TONES][4] = {{0}};
    for (size_t p = 0; p < area * frames; p += 3) {
        int t = l[p] * (TONES - 1) + .5f;
        for (int k = 0; k < 3; k++) sum[t][k] += in[p * 3 + k];
        sum[t][3]++;
    }
    FILE *g = fopen(argv[7], "w");
    if (!g) die("could not write the colors");
    fprintf(g, "const ivec2 FILM = ivec2(%d, %d);\nconst int FRAMES = %d;\nconst vec3 TONES[%d] = vec3[%d](", w, h, frames, TONES, TONES);
    for (int t = 0; t < TONES; t++) {
        float c[3], top = 1e-6, least = 255, want = 0;
        for (int k = 0; k < 3; k++) c[k] = sum[t][3] ? sum[t][k] / sum[t][3] : 128, least = fminf(least, c[k]);
        for (int k = 0; k < 3; k++) c[k] -= least * .6f, top = fmaxf(top, c[k]); // stronger colors
        for (int k = 0; k < 3; k++) want = fmaxf(want, house[t][k]);
        float level = t / (TONES - 1.f);
        fprintf(g, "%s\n    vec3(", t ? "," : "");
        for (int k = 0; k < 3; k++) {
            float own = c[k] / top, ours = house[t][k] / want;
            fprintf(g, "%s%.3f", k ? ", " : "", level * (own * (1 - pink) + ours * pink));
        }
        fprintf(g, ")");
    }
    fprintf(g, ");\n");
    fclose(g);

    unsigned char *out = calloc((size_t)w * 4 * h * 4, 3);
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) for (int s = 0; s < SLOTS; s++) {
        int px = x * 4 + s % 4, py = y * 4 + s / 4 % 4;
        int level = l[area * (s % frames) + (size_t)y * w + x] * (LEVELS - 1) + .5f;
        out[((size_t)py * w * 4 + px) * 3 + s / 16] = (level * 255 + (LEVELS - 1) / 2) / (LEVELS - 1);
    }
    writePng(argv[6], out, w * 4, h * 4);
    return 0;
}
