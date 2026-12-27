// Moving scenery made of real film, step 1 of 2: works out the color of each dot
// and fades it around text. Step 2 (dots.glsl) paints the dots.
//
// The film is Ghostty's background image, packed by src/film.c: each dot is a
// block of 4x4 pixels that holds its own brightness in every frame. bin/film
// puts the film's own numbers above this text: FRAMES, SECONDS, FILM (its size in
// dots) and TONES (a color for every brightness).
//
// bin/scene also sets terminal color 16, which is black, to #00LLNN: NN is 128
// for films and LL the opacity in steps of 5%.
const float NEAR_TEXT = 0.10;     // how much of a dot is left right next to text

float seeThrough; // how solid an empty pixel is

// How much text or solid color covers a pixel: 0 = only the background.
float covered(vec4 c) { return clamp((c.a - seeThrough) / (1.0 - seeThrough), 0.0, 1.0); }

float dither(ivec2 d) { // spreads steps between dot sizes over a 4x4 pattern
    int x = d.x & 3, y = d.y & 3, z = x ^ y;
    return (float(((z & 1) << 3) | ((y & 1) << 2) | (z & 2) | (y >> 1)) + 0.5) / 16.0;
}

// Calmer behind code: Neovim's cursor is one shade off the usual pink (nvim/colors/bluehour.lua).
const float BEHIND_CODE = 0.5;
float behindCode() { return floor(iCurrentCursorColor.rgb * 255.0 + 0.5) == vec3(255.0, 111.0, 180.0) ? BEHIND_CODE : 1.0; }

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    ivec2 at = ivec2(fragCoord);
    fragColor = texelFetch(iChannel0, at, 0);
    vec2 code = floor(iPalette[16].gb * 255.0 + 0.5);
    if (iPalette[16].r > 0.002 || code.y != 128.0) return;

    // The film is centered, so the blocks may start left of the window. In a
    // window with an odd width, pixels are halfway between two of the film's.
    int spare = int(iResolution.x) - FILM.x * 4, odd = spare & 1;
    ivec2 d = ivec2(at.x - (spare >> 1), at.y) >> 2;
    ivec2 corner = ivec2(d.x * 4 + (spare >> 1), d.y * 4);
    if (at != corner + 3 * (1 - (d & 1))) return; // the one pixel that dots.glsl looks at
    seeThrough = texelFetch(iChannel0, ivec2(1, int(iResolution.y) - 2), 0).a; // the padding is always empty
    if (seeThrough > 0.99 || seeThrough < 0.05) return; // solid window, or glass: no picture to see

    float frame = fract(iTime / SECONDS) * float(FRAMES);
    int now = int(frame) % FRAMES, next = (now + 1) % FRAMES;
    vec4 a = texelFetch(iChannel0, corner + ivec2(max(now & 3, odd), (now >> 2) & 3), 0);
    vec4 b = texelFetch(iChannel0, corner + ivec2(max(next & 3, odd), (next >> 2) & 3), 0);
    // Leave out dots that text touches.
    float text = covered(a) + covered(b) + covered(fragColor);
    for (int i = 0; i < 4; i++) text += covered(texelFetch(iChannel0, corner + 3 * ivec2(i & 1, i >> 1), 0));
    if (text > 0.02) return;
    float level = clamp(mix(a[now >> 4], b[next >> 4], fract(frame)) / seeThrough, 0.0, 1.0);

    // Fade dots near text, looking around the middle of the dot.
    float line = iCurrentCursor.w > 4.0 ? iCurrentCursor.w : 34.0;
    for (int i = 0; i < 12; i++) {
        float r = sqrt((float(i) + 0.5) / 12.0), turn = float(i) * 2.39996;
        text += covered(texture(iChannel0, (vec2(corner + 2) + vec2(cos(turn) * 1.05, sin(turn) * 0.72) * r * line) / iResolution.xy));
    }
    float tone = level * float(TONES.length() - 1);
    int low = min(int(tone), TONES.length() - 2);
    vec3 c = mix(TONES[low], TONES[low + 1], tone - float(low)) * code.x * 0.05 * behindCode() * mix(1.0, NEAR_TEXT, min(text, 1.0));

    // Nearly transparent marks this pixel as a message. How transparent says how
    // wide the dot is: brighter parts of the film get bigger dots.
    fragColor = vec4(c, 0.4 * clamp(level * 1.1 + (dither(d) - 0.5) / 3.0, 0.0, 1.0));
}
