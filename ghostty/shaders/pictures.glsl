// Moving scenery made of pictures, step 1 of 2: works out the color of each dot
// and fades it around text, so that stays easy to read. Step 2 (dots.glsl)
// paints the dots. Pick a scene with "scene".
//
// The pictures are Ghostty's background image (ghostty/scenes/*.jpg), so this
// finds them in the pixels behind the text. Text is solid and the background is
// see-through, which tells them apart: background-opacity must stay below 1.
//
// bin/scene also sets terminal color 16, which is black, to #00LLNN: NN is the
// scene (1 to 12 here) and LL its opacity in steps of 5%.
const float DOTS_PER_LINE = 9.0;  // dots per line of text: more = finer picture (same in dots.glsl)
const float NEAR_TEXT = 0.10;     // how much of a dot is left right next to text
const float SHAPE = 1.6;          // width / height of the pictures

const vec3 PINK = vec3(1.0, 0.435, 0.710);
const vec3 BLUE = vec3(0.431, 0.659, 1.0);

// Each dot has one pixel that carries its color from here to dots.glsl.
// Four dots keep theirs together where they meet, which graphics cards like.
ivec2 carrier(ivec2 d, int size) { return d * size + (1 - (d & 1)) * (size - 1); }

float seeThrough; // how solid an empty pixel is

// How much text or solid color covers a pixel: 0 = only the background.
float covered(vec4 c) { return clamp((c.a - seeThrough) / (1.0 - seeThrough), 0.0, 1.0); }

// ---- Tools ----
float hash(vec2 p) {
    p = 50.0 * fract(p * 0.3183099 + vec2(0.71, 0.113));
    return fract(p.x * p.y * (p.x + p.y));
}
float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
vec2 swirl(vec2 p) { // turns around the hills of the noise, so it never bunches up
    const float e = 0.08;
    return vec2(noise(p + vec2(0, e)) - noise(p - vec2(0, e)), noise(p - vec2(e, 0)) - noise(p + vec2(e, 0))) / (2.0 * e);
}
float dither(ivec2 d) { // spreads steps between dot sizes over a 4x4 pattern
    int x = d.x & 3, y = d.y & 3, z = x ^ y;
    return (float(((z & 1) << 3) | ((y & 1) << 2) | (z & 2) | (y >> 1)) + 0.5) / 16.0;
}
float light(vec3 c) { return max(c.r, max(c.g, c.b)); }

// ---- The picture: q runs from 0 to 1, from its top left corner ----
vec2 home;    // where the dot sits, used when text hides the spot asked for
float reach;  // a quarter of a dot

vec3 look(vec2 q) {
    float scale = max(iResolution.x / SHAPE, iResolution.y);
    vec2 at = (q - 0.5) * vec2(SHAPE, 1.0) * scale + 0.5 * iResolution.xy;
    at = clamp(at, vec2(3.0), iResolution.xy - 3.0);
    // Four spots per dot, so thin lines don't break up.
    vec4 c = 0.25 * (texture(iChannel0, (at + vec2(-reach, -reach)) / iResolution.xy) + texture(iChannel0, (at + vec2(reach, -reach)) / iResolution.xy)
                   + texture(iChannel0, (at + vec2(-reach, reach)) / iResolution.xy) + texture(iChannel0, (at + reach) / iResolution.xy));
    if (covered(c) > 0.02) c = texture(iChannel0, home);
    return c.rgb / seeThrough;
}
// Lets the picture stream along "way" forever: two copies slide and take turns.
vec3 stream(vec2 q, vec2 way, float t) {
    float a = fract(t), b = fract(t + 0.5);
    return mix(look(q - way * (a - 0.5)), look(q - way * (b - 0.5)), abs(1.0 - 2.0 * a));
}
// Warm lights breathe, each at its own pace. Blue sky has too little red to join in.
float flicker(vec2 q, vec3 c, float t) {
    return 1.0 + smoothstep(0.50, 0.85, c.r) * 0.7 * (noise(q * vec2(14.0, 9.0) + vec2(0.0, t * 2.3)) - 0.45);
}
vec3 specks(vec2 q, float t, float rows, vec2 drift, float amount) { // small lights that drift and blink
    vec2 p = (q * vec2(SHAPE, 1.0) - drift * t) * rows, cell = floor(p);
    float seed = hash(cell);
    if (seed > amount) return vec3(0);
    float near = length(fract(p) - 0.5 - 0.3 * vec2(sin(t * 0.7 + seed * 90.0), cos(t * 0.9 + seed * 70.0)));
    float blink = 0.5 + 0.5 * sin(t * (0.8 + seed * 20.0) + seed * 400.0);
    return mix(BLUE, PINK, fract(seed * 77.0)) * smoothstep(0.16, 0.02, near) * blink;
}

// ---- Scenes ----
vec3 medusa(vec2 q, float t) { // breathes; light runs down the arms
    float below = smoothstep(0.30, 1.0, q.y);
    vec2 at = q;
    at.x = 0.5 + (q.x - 0.5) * (1.0 + 0.022 * sin(t * 1.1 - q.y * 2.5));
    at += vec2(sin(q.y * 9.0 - t * 1.2 + q.x * 3.0) * 0.010 * below, sin(t * 1.1 + abs(q.x - 0.5) * 5.0) * 0.007);
    vec3 c = look(at);
    float wave = fract(t * 0.13) * 1.7 - 0.25;
    float pulse = exp(-pow((q.y + 0.25 * abs(q.x - 0.5) - wave) * 7.0, 2.0));
    return c * (0.80 + 0.9 * pulse) + specks(q, t, 11.0, vec2(0.006, -0.018), 0.12) * 0.7;
}
vec3 jellyfish(vec2 q, float t) { // threads sway more the lower they hang
    float hang = smoothstep(0.30, 1.0, q.y), side = q.x < 0.54 ? 0.0 : 2.1;
    vec2 at = q + vec2(sin(q.y * 11.0 - t * 1.3 + side) * 0.013 * hang + sin(t * 0.45 + side) * 0.006, sin(t * 0.8 + side) * 0.009);
    vec3 c = look(at);
    float wave = fract(t * 0.16 + side * 0.2) * 1.6 - 0.2;
    return c * (0.82 + 0.8 * exp(-pow((q.y - wave) * 7.0, 2.0))) + specks(q, t, 12.0, vec2(0.004, -0.022), 0.14) * 0.7;
}
vec3 nocturne(vec2 q, float t) { // the brush strokes of the sky stream around, lamps breathe
    vec2 middle = (q - vec2(0.66, 0.10)) * vec2(SHAPE, 1.0);
    float sky = smoothstep(0.66, 0.50, q.y);
    vec2 way = vec2(-middle.y, middle.x) / (0.35 + length(middle)) * 0.035 * sky;
    way += vec2(0.018, 0.0) * smoothstep(0.70, 0.80, q.y);
    vec3 c = stream(q, way, t * 0.16);
    return c * flicker(q, c, t);
}
vec3 crystal(vec2 q, float t) { // turning rays, glinting facets, a calm sea
    vec2 out_ = (q - vec2(0.5, 0.52)) * vec2(SHAPE, 1.0);
    float sea = smoothstep(0.76, 0.86, q.y);
    vec3 c = look(q + vec2(sin(q.y * 70.0 + t * 1.5) * 0.004, 0.0) * sea);
    float angle = atan(out_.x, -out_.y);
    float outside = smoothstep(0.30, 0.50, length(out_ * vec2(1.0, 0.72)));
    c *= mix(1.0, 0.45 + 1.35 * noise(vec2(angle * 5.0 + t * 0.25, t * 0.35)), outside);
    float glint = noise(q * vec2(26.0, 17.0) + vec2(t * 0.35, -t * 0.22));
    return c * (1.0 + (1.0 - outside) * 0.9 * smoothstep(0.62, 0.95, glint) * light(c));
}
vec3 meteors(vec2 q, float t) { // light falls along the trails, stars twinkle
    float water = smoothstep(0.90, 0.94, q.y) * smoothstep(0.70, 0.80, q.x);
    vec3 c = look(q + vec2(sin(q.y * 160.0 + t * 2.0) * 0.003, 0.0) * water);
    // Where the light is: every lane has its own falling front with a tail.
    vec2 p = q * vec2(SHAPE, 1.0);
    float lane = (p.x + p.y * 0.30) * 15.0, streak = 0.0;
    for (int i = 0; i < 2; i++) {
        float n = floor(lane) + float(i), near = 1.0 - abs(lane - n);
        float fall = fract(t * (0.22 + 0.16 * hash(vec2(n, 1.0))) + hash(vec2(n, 5.0)) - p.y * 0.55);
        streak += near * pow(1.0 - fall, 6.0);
    }
    float trail = smoothstep(0.30, 0.55, c.r) * smoothstep(0.88, 0.76, q.y); // the sky has hardly any red
    float star = 0.75 + 0.5 * noise(vec2(t * 2.5, 0.0) + floor(q * vec2(40.0, 25.0)) * 3.0);
    c *= (mix(1.0, 0.62, trail) + 1.9 * trail * streak) * mix(1.0, star, smoothstep(0.75, 0.95, light(c)));

    // New meteors now and then, falling the way the painted ones do.
    for (int i = 0; i < 3; i++) {
        float n = float(i), turn = t / (3.1 + n * 1.3) + n * 0.37, age = fract(turn) * (3.1 + n * 1.3);
        vec2 start = vec2(0.25 + 1.45 * hash(vec2(floor(turn), n)), -0.05 + 0.30 * hash(vec2(floor(turn), n + 9.0)));
        vec2 way = normalize(vec2(-0.30 - 0.12 * n, 1.0)), from = p - start;
        float along = dot(from, way) - age * 0.75, off = abs(from.x * way.y - from.y * way.x);
        float tail = step(along, 0.0) * exp(along * 7.0) * step(0.0, dot(from, way));
        float fade = smoothstep(0.95, 0.55, age) * smoothstep(0.86, 0.74, q.y);
        c += mix(BLUE, vec3(1.0, 0.85, 0.95), tail) * (tail * smoothstep(0.0045, 0.0015, off) + smoothstep(0.012, 0.003, length(vec2(along, off)))) * fade;
    }
    return c;
}
vec3 saturn(vec2 q, float t) { // bright patches travel around the rings
    vec3 c = look(q);
    vec2 p = (q - vec2(0.49, 0.497)) * vec2(SHAPE, 1.0);
    p = mat2(0.996, 0.087, -0.087, 0.996) * p;                // the rings lean a little
    vec2 flat_ = p * vec2(1.0, 3.3);
    float ring = smoothstep(0.42, 0.47, length(p)), far = length(flat_);
    float turn = atan(flat_.y, flat_.x) - t * 0.16 / max(far, 0.3);
    float patches = noise(vec2(cos(turn), sin(turn)) * 3.0 + floor(far * 26.0) * 5.3);
    c *= mix(0.92 + 0.16 * noise(vec2(q.y * 30.0, t * 0.3)), 0.55 + 0.95 * patches, ring);
    float dark = smoothstep(0.10, 0.03, light(c)) * ring;
    vec2 cell = floor(q * vec2(96.0, 60.0));
    float seed = hash(cell), near = length((fract(q * vec2(96.0, 60.0)) - 0.5));
    return c + dark * step(0.965, seed) * smoothstep(0.35, 0.1, near) * (0.45 + 0.4 * sin(t * (1.0 + seed * 9.0) + seed * 300.0)) * vec3(0.75, 0.85, 1.0);
}
vec3 church(vec2 q, float t) { // snow drifts past, the sky moves on
    float sky = smoothstep(0.50, 0.40, q.y);
    vec3 c = stream(q, vec2(0.030, 0.004) * sky, t * 0.10);
    c *= 1.0 + 0.30 * sky * (noise(q * vec2(5.0, 3.0) + vec2(-t * 0.10, 0)) - 0.5);
    float lamp = exp(-dot((q - vec2(0.499, 0.49)) * vec2(60.0, 32.0), (q - vec2(0.499, 0.49)) * vec2(60.0, 32.0)));
    c += PINK * lamp * (0.55 + 0.35 * noise(vec2(t * 3.0, 1.0)));
    float snow = 0.0;
    for (int i = 0; i < 3; i++) {
        float n = float(i), rows = 13.0 + n * 9.0;
        vec2 p = q * vec2(SHAPE, 1.0) * rows + vec2(sin(t * 0.4 + n * 2.0 + q.y * 4.0) * 0.7 - t * 0.25, -t * (1.5 + n * 0.35));
        vec2 cell = floor(p);
        float seed = hash(cell + n * 17.0);
        float flake = length(fract(p) - vec2(0.2 + 0.6 * fract(seed * 13.0), 0.2 + 0.6 * fract(seed * 29.0)));
        snow += step(0.62, seed) * smoothstep(0.17, 0.05, flake) * (0.85 - n * 0.2);
    }
    return c + snow * vec3(0.72, 0.84, 1.0) * 0.8;
}
vec3 aurora(vec2 q, float t) { // the beams shimmer and lean, stars twinkle
    vec2 p = (q - vec2(0.485, 1.10)) * vec2(SHAPE, 1.0);
    float far = length(p), angle = atan(p.x, -p.y), sky = smoothstep(0.42, 0.55, far);
    float lean = 0.020 * sin(t * 0.35 + far * 3.0) * sky;
    vec2 turned = far * vec2(sin(angle + lean), -cos(angle + lean));
    vec3 c = look(vec2(0.485, 1.10) + turned / vec2(SHAPE, 1.0));
    float beams = noise(vec2(angle * 9.0 - t * 0.22, t * 0.30));
    float rise = noise(vec2(angle * 5.0, far * 5.0 - t * 0.75));
    c *= mix(1.0, 0.45 + 0.85 * beams + 0.45 * rise, sky);
    float star = smoothstep(0.45, 0.05, q.y) * smoothstep(0.45, 0.8, light(c));
    return c * (1.0 + star * 0.9 * (noise(vec2(t * 3.0, 0.0) + floor(q * vec2(50.0, 32.0)) * 3.0) - 0.4));
}
vec3 plankton(vec2 q, float t) { // the sea turns around the island
    vec3 still = look(q);
    float sea = smoothstep(-0.02, 0.10, still.b - still.r);
    vec2 way = swirl(q * vec2(SHAPE, 1.0) * 3.2 + 3.0) * 0.022 + vec2(0.010, -0.016);
    vec3 c = stream(q, way * sea, t * 0.12);
    float glow = noise(q * vec2(7.0, 4.5) + vec2(t * 0.20, -t * 0.13));
    return c * mix(0.70, 0.70 + 0.75 * glow, sea);
}
vec3 jupiter(vec2 q, float t) { // storm bands stream past each other
    vec2 p = q * vec2(SHAPE, 1.0);
    vec2 way = swirl(p * 2.6 + 9.0) * 0.030 + vec2(0.042, 0.024) * exp(-pow((q.y - 0.10 - q.x * 0.55) * 4.5, 2.0));
    vec3 c = stream(q, way, t * 0.13);
    return c * (0.75 + 0.55 * noise(p * 3.5 - vec2(t * 0.22, t * 0.08)));
}
vec3 river(vec2 q, float t) { // ripples, lamps, fireflies, leaves in the wind
    float water = smoothstep(0.47, 0.52, q.y) * smoothstep(-0.03, 0.05, q.x + q.y * 0.55 - 0.62 + max(0.0, q.y - 0.72) * 0.9);
    vec2 at = q + vec2(sin(q.y * 150.0 + t * 1.8) * 0.0035 + sin(q.y * 61.0 - t * 1.1) * 0.0030, 0.0) * water;
    float leaves = max(smoothstep(0.40, 0.10, q.y) * step(0.12, q.x), smoothstep(0.72, 0.85, q.x) * (1.0 - smoothstep(0.80, 0.9, q.y)));
    at += vec2(noise(q * 9.0 + t * 0.6) - 0.5, noise(q * 9.0 + 40.0 + t * 0.5) - 0.5) * 0.010 * leaves;
    vec3 c = look(at);
    c *= 1.0 + water * 0.45 * (noise(vec2(q.x * 9.0, q.y * 55.0 - t * 0.9)) - 0.5);
    return c * flicker(q, c, t) + specks(q, t, 9.0, vec2(0.010, -0.004), 0.11) * smoothstep(0.35, 0.6, q.y);
}
vec3 alley(vec2 q, float t) { // rain, and lamps trembling in the wet street
    float street = smoothstep(0.60, 0.70, q.y);
    vec2 at = q + vec2(sin(q.y * 120.0 - t * 2.4) * 0.004 + sin(q.y * 47.0 + t * 1.5) * 0.004, 0.0) * street;
    vec3 c = look(at);
    c *= flicker(q, c, t);
    float rain = 0.0;
    for (int i = 0; i < 2; i++) {
        float n = float(i);
        vec2 p = vec2(q.x * SHAPE + q.y * 0.10, q.y) * vec2(75.0 + n * 40.0, 3.0 + n);
        float lane = floor(p.x), seed = hash(vec2(lane, n + 2.0));
        float drop = fract(p.y - t * (3.2 + seed * 1.6) + seed * 9.0);
        rain += step(0.55, seed) * smoothstep(0.88, 1.0, drop) * smoothstep(0.5, 0.2, abs(fract(p.x) - 0.5)) * (0.6 - n * 0.2);
    }
    return c + rain * vec3(0.62, 0.78, 1.0) * 0.8;
}

vec3 drawScene(int id, vec2 q, float t) {
    if (id == 1) return medusa(q, t);
    if (id == 2) return jellyfish(q, t);
    if (id == 3) return nocturne(q, t);
    if (id == 4) return crystal(q, t);
    if (id == 5) return meteors(q, t);
    if (id == 6) return saturn(q, t);
    if (id == 7) return church(q, t);
    if (id == 8) return aurora(q, t);
    if (id == 9) return plankton(q, t);
    if (id == 10) return jupiter(q, t);
    if (id == 11) return river(q, t);
    return alley(q, t);
}

// Calmer behind code: Neovim's cursor is one shade off the usual pink (nvim/colors/bluehour.lua).
const float BEHIND_CODE = 0.5;
float behindCode() { return floor(iCurrentCursorColor.rgb * 255.0 + 0.5) == vec3(255.0, 111.0, 180.0) ? BEHIND_CODE : 1.0; }

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    ivec2 at = ivec2(fragCoord);
    fragColor = texelFetch(iChannel0, at, 0);
    vec2 code = floor(iPalette[16].gb * 255.0 + 0.5);
    int id = int(code.y);
    if (iPalette[16].r > 0.002 || id < 1 || id > 12) return;

    float line = iCurrentCursor.w > 4.0 ? iCurrentCursor.w : 34.0;
    int size = int(max(3.0, floor(line / DOTS_PER_LINE + 0.5)));
    ivec2 d = at / size;
    if (at != carrier(d, size)) return;
    seeThrough = texelFetch(iChannel0, ivec2(1, int(iResolution.y) - 2), 0).a; // the padding is always empty
    if (seeThrough > 0.99 || seeThrough < 0.05) return; // solid window, or glass: no picture to see
    if (covered(fragColor) > 0.02) return;              // text sits on this dot

    vec2 mid = (vec2(d) + 0.5) * float(size);
    home = fragCoord / iResolution.xy;
    reach = float(size) * 0.25;
    vec2 q = (mid - 0.5 * iResolution.xy) / (vec2(SHAPE, 1.0) * max(iResolution.x / SHAPE, iResolution.y)) + 0.5;
    vec3 c = clamp(drawScene(id, q, iTime), 0.0, 1.0);

    // Fade dots near text, looking around the middle of the dot.
    float text = 0.0;
    for (int i = 0; i < 12; i++) {
        float r = sqrt((float(i) + 0.5) / 12.0), a = float(i) * 2.39996;
        text += covered(texture(iChannel0, (mid + vec2(cos(a) * 1.05, sin(a) * 0.72) * r * line) / iResolution.xy));
    }
    float level = light(c);
    c *= code.x * 0.05 * behindCode() * mix(1.0, NEAR_TEXT, min(text, 1.0));

    // Nearly transparent marks this pixel as a message. How transparent says how
    // wide the dot is: brighter parts of the picture get bigger dots.
    fragColor = vec4(c, 0.4 * clamp(level * 1.1 + (dither(d) - 0.5) / float(size - 1), 0.0, 1.0));
}
