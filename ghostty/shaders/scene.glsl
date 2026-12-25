// Moving scenery behind the text, step 1 of 2: works out the color of each dot
// and fades it around text, so that stays easy to read. Step 2 (dots.glsl)
// paints the dots. Pick a scene with "scene".
//
// The scene number arrives through terminal color 16, which is black: bin/scene
// sets it to #00LLNN, where NN is the scene (0 = off) and LL the brightness.
// A scene is only calculated once per dot, not for every pixel, to stay light.
// Every scene works in a space where x runs from 0 to "wide" and y from 0
// (bottom) to 1 (top), and returns light. Black stays see-through.
const float DOTS_PER_LINE = 4.5;  // dots per line of text: more = finer picture (same in dots.glsl)
const float NEAR_TEXT = 0.12;     // how much of a dot is left right next to text

// Each dot has one pixel that carries its color from scene.glsl to dots.glsl.
// Four dots keep theirs together where they meet, which graphics cards like.
ivec2 carrier(ivec2 d, int size) { return d * size + (1 - (d & 1)) * (size - 1); }

// How much text or solid color covers a pixel: 0 = only the window's background.
float covered(vec4 c, vec4 blank) {
    if (blank.a < 0.99) return clamp((c.a - blank.a) / (1.0 - blank.a), 0.0, 1.0);
    return smoothstep(0.02, 0.25, distance(c.rgb, blank.rgb));
}

const vec3 PINK = vec3(1.0, 0.435, 0.710);
const vec3 VIOLET = vec3(0.690, 0.518, 0.941);
const vec3 BLUE = vec3(0.431, 0.659, 1.0);
const vec3 GOLD = vec3(1.0, 0.80, 0.42);
const vec3 SNOW = vec3(0.68, 0.84, 0.92);

// ---- Tools ----
float hash(vec2 p) {
    p = 50.0 * fract(p * 0.3183099 + vec2(0.71, 0.113));
    return fract(p.x * p.y * (p.x + p.y));
}
float n1(float x) {
    float i = floor(x), f = fract(x);
    return mix(hash(vec2(i, 3.7)), hash(vec2(i + 1.0, 3.7)), f * f * (3.0 - 2.0 * f));
}
float n2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
               mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float ridge(float x) { return 0.55 * n1(x) + 0.28 * n1(x * 2.7 + 9.0) + 0.12 * n1(x * 6.3 + 4.0) + 0.05 * n1(x * 15.0); }
float peaks(float x) { // sharp mountain tops
    return 0.60 * (1.0 - abs(2.0 * n1(x) - 1.0)) + 0.27 * (1.0 - abs(2.0 * n1(x * 2.3 + 5.0) - 1.0)) + 0.13 * n1(x * 9.0);
}
float bump(float d, float w) { return exp(-d * d / (w * w)); }

vec3 stars(vec2 dot_, float t, float many) {
    float h = hash(dot_);
    float twinkle = 0.55 + 0.45 * sin(t * (0.5 + 2.0 * hash(dot_ + 7.0)) + 40.0 * h);
    return step(1.0 - 0.010 * many, h) * twinkle * vec3(0.75, 0.82, 1.0);
}
float falling(vec2 dot_, float t, float speed, float many) { // snow or rain
    float s = speed * (0.6 + 0.8 * hash(vec2(dot_.x, 1.0)));
    return step(1.0 - 0.004 * many, hash(vec2(dot_.x, floor(dot_.y + t * s))));
}
float pine(vec2 p, float x, float height, float width) { // p.y counts from the ground
    float h = p.y / height;
    if (h < 0.0 || h > 1.0) return 0.0;
    float tier = fract(h * 5.0);
    return step(abs(p.x - x), width * (1.05 - h) * (1.0 - 0.55 * tier));
}
// Mirrors everything under the horizon and ripples it. Returns the depth, 0 above water.
float water(inout vec2 p, float horizon, float t) {
    if (p.y >= horizon) return 0.0;
    float depth = (horizon - p.y) / horizon;
    p.x += (0.002 + 0.016 * depth) * sin(p.y * 150.0 + t * 1.4) + 0.006 * depth * sin(p.y * 61.0 - t);
    p.y = 2.0 * horizon - p.y;
    return max(depth, 0.001);
}
vec3 sea(vec2 p, float horizon, float t, vec3 deep, vec3 crest) {
    float z = 1.0 / (horizon - p.y + 0.035);
    float wave = sin(z * 5.0 + t * 0.9 + 3.0 * n1(p.x * 3.0 + z * 0.6)) * 0.5 + 0.5;
    float chop = n2(vec2(p.x * 7.0 * sqrt(z) + t * 0.3, z * 4.0 + t * 0.7));
    return deep + crest * pow(wave, 5.0) * smoothstep(0.35, 0.8, chop) * 0.7;
}

// ---- Scenes ----
vec3 aurora(vec2 p, float wide, vec2 d, float t) {
    float horizon = 0.34, depth = water(p, horizon, t), u = p.x / wide;
    vec3 c = vec3(0.012, 0.018, 0.05);
    if (depth == 0.0) c += stars(d, t, 1.0);

    float edge = 0.60 + 0.34 * pow(1.0 - u, 2.4) + 0.045 * sin(u * 7.0 + t * 0.25) + 0.025 * sin(u * 17.0 - t * 0.4) + 0.06 * smoothstep(0.8, 1.0, u);
    float up = p.y - edge;
    float rays = 0.18 + 0.95 * pow(n1(u * 48.0 + t * 0.35), 2.0);
    float tall = 0.045 + 0.20 * n1(u * 9.0 - t * 0.2);
    if (up > 0.0) {
        c += mix(vec3(0.20, 1.0, 0.45), vec3(0.12, 0.70, 0.80), clamp(up / tall * 0.5, 0.0, 1.0)) * rays * exp(-up / tall);
        c += mix(vec3(0.05, 0.30, 0.20), vec3(0.28, 0.12, 0.45), min(up * 3.0, 1.0)) * 0.45 * exp(-up / 0.32);
    }
    c += vec3(0.80, 0.45, 1.0) * bump(up, 0.007) * (0.3 + 0.7 * rays);

    vec2 g = vec2(p.x, p.y - horizon);
    float left = max(max(pine(g, 0.06 * wide, 0.24, 0.045), pine(g, 0.15 * wide, 0.36, 0.085)), max(pine(g, 0.265 * wide, 0.22, 0.075), pine(g, 0.37 * wide, 0.10, 0.05)));
    float right = max(max(pine(g, 0.855 * wide, 0.25, 0.06), pine(g, 0.95 * wide, 0.17, 0.05)), pine(g, 0.60 * wide, 0.08, 0.03));
    float frost = 0.22 + 0.75 * smoothstep(0.30, 0.75, n2(p * vec2(34.0, 60.0)));
    if (left > 0.0) c = SNOW * frost * 0.9;
    if (right > 0.0) c = vec3(0.70, 0.72, 0.95) * frost * 0.8;

    // Cabin
    vec2 h = vec2(p.x - 0.745 * wide, g.y);
    float smoke = bump(h.x - 0.035 - 0.05 * (h.y - 0.13) - 0.012 * sin(h.y * 40.0 - t * 1.2), 0.008 + 0.09 * max(h.y - 0.12, 0.0));
    if (h.y > 0.12 && h.y < 0.34) c += vec3(0.45, 0.48, 0.62) * smoke * (0.34 - h.y) * 3.0 * n2(vec2(h.x * 50.0, h.y * 30.0 - t * 1.5));
    if (abs(h.x - 0.035) < 0.008 && h.y > 0.07 && h.y < 0.13) c = vec3(0.28, 0.12, 0.18);
    if (abs(h.x) < 0.075 && h.y < 0.07 && h.y >= 0.0) c = vec3(0.20, 0.05, 0.10);
    if (abs(h.x) < 0.095 * (1.0 - (h.y - 0.065) / 0.065) && h.y >= 0.065) c = vec3(0.85, 0.88, 1.0) * (0.55 + 0.45 * n2(p * 90.0));
    vec2 w = vec2(abs(h.x) - 0.038, h.y - 0.036);
    if (abs(w.x) < 0.015 && abs(w.y) < 0.016) c = GOLD * (0.92 + 0.08 * sin(t * 3.0 + h.x * 90.0));

    if (depth > 0.0) c = c * (0.62 - 0.42 * depth) + vec3(0.10, 0.12, 0.20) * (1.0 - depth) * 0.6;
    else c += vec3(0.6, 0.65, 0.8) * falling(d, t, 5.0, 1.0) * 0.6;
    return c;
}

vec3 tahoe(vec2 p, float wide, vec2 d, float t) {
    float horizon = 0.40, depth = water(p, horizon, t), up = (p.y - horizon) / (1.0 - horizon);
    vec3 c = mix(PINK * 0.42, vec3(0.20, 0.13, 0.42), smoothstep(0.0, 0.45, up));
    c = mix(c, vec3(0.02, 0.05, 0.16), smoothstep(0.35, 0.9, up));
    if (depth == 0.0) c += stars(d, t, 1.4) * smoothstep(0.35, 0.8, up);
    float cloud = smoothstep(0.58, 0.85, n2(vec2(p.x * 2.2 - t * 0.025, p.y * 13.0)) * 0.7 + n2(vec2(p.x * 6.0 - t * 0.04, p.y * 30.0)) * 0.3);
    c += PINK * cloud * 0.55 * (1.0 - up) * step(0.12, up);

    vec2 m = p - vec2(0.70 * wide, 0.84);
    float r = length(m);
    if (r < 0.055) c = vec3(0.95, 0.93, 1.0) * (0.72 + 0.28 * n2(m * 60.0 + 5.0));
    c += VIOLET * 0.30 * exp(-max(r - 0.055, 0.0) * 14.0);

    for (int k = 0; k < 2; k++) {
        float n = float(k), x = p.x * (1.5 + 0.8 * n) + 2.6 + 5.0 * n;
        float top = horizon + 0.06 + (0.40 - 0.17 * n) * peaks(x);
        if (p.y < top) {
            float slope = peaks(x + 0.05) - peaks(x - 0.05), rough = n2(vec2(p.x * 30.0, p.y * 18.0)) - 0.5;
            float lit = smoothstep(-0.06, 0.06, slope + 0.10 * rough);
            float snow = smoothstep(0.17, 0.25, p.y - horizon + 0.09 * n * 0.5 + 0.10 * rough);
            vec3 rock = mix(vec3(0.17, 0.15, 0.40), vec3(0.42, 0.26, 0.55), lit) * (0.75 + 0.5 * rough);
            c = mix(rock, mix(vec3(0.42, 0.42, 0.78), vec3(1.0, 0.74, 0.86), lit), snow * 0.9);
            c += PINK * 0.25 * smoothstep(0.010, 0.0, top - p.y);
        }
    }
    float near = horizon + 0.035 + 0.06 * n1(p.x * 3.0 + 7.0) + 0.045 * abs(fract(p.x * 30.0) - 0.5) * (0.5 + n1(p.x * 30.0));
    if (p.y < near) c = vec3(0.03, 0.10, 0.13) + vec3(0.05, 0.16, 0.16) * n2(p * 70.0);
    if (depth > 0.0) {
        c *= 0.70 - 0.45 * depth;
        float path = bump(p.x - 0.70 * wide, 0.03 + 0.10 * depth);
        c += vec3(0.9, 0.85, 1.0) * path * step(0.62, n2(vec2(p.x * 40.0, p.y * 120.0 + t * 2.0))) * 0.8;
    }
    return c;
}

vec3 sequoia(vec2 p, float wide, vec2 d, float t) {
    vec2 sun = vec2(0.80 * wide, 1.06), away = p - sun;
    float glow = exp(-length(away) * 1.7);
    vec3 mist = mix(vec3(0.03, 0.10, 0.11), vec3(0.10, 0.17, 0.22), p.y) + vec3(1.0, 0.70, 0.72) * glow * 0.75;
    vec3 c = mist * (0.75 + 0.35 * n2(vec2(p.x * 3.0 - t * 0.05, p.y * 5.0)));
    for (int k = 0; k < 3; k++) {
        float near = float(k) / 2.0, f = mix(6.5, 1.9, near);
        float x = p.x * f + 13.7 * float(k) + t * 0.012 * (1.0 + 2.0 * near);
        float id = floor(x), lx = fract(x) - 0.5 - 0.35 * (hash(vec2(id, float(k))) - 0.5);
        float half_ = mix(0.13, 0.17, near) * (0.7 + 0.6 * hash(vec2(id, 5.0))) * (1.0 + 0.9 * exp(-p.y * 11.0));
        if (abs(lx) < half_) {
            float bark = 0.45 + 0.55 * n2(vec2(lx * f * 9.0 + id * 7.0, p.y * 3.5)) * n1(lx * 60.0 + id);
            vec3 trunk = mix(vec3(0.34, 0.24, 0.34), vec3(0.42, 0.16, 0.20), near) * bark;
            trunk += vec3(1.0, 0.62, 0.62) * smoothstep(0.55, 1.0, lx / half_) * (0.20 + 0.9 * glow);
            c = mix(trunk, mist, 0.55 * (1.0 - near));
        }
    }
    float angle = atan(away.x, -away.y);
    float shafts = pow(n1(angle * 13.0 + t * 0.10) * 0.7 + n1(angle * 31.0 - t * 0.16) * 0.3, 3.0);
    c += vec3(1.0, 0.80, 0.70) * shafts * exp(-length(away) * 0.9) * 0.95;
    float fern = 0.075 + 0.05 * n1(p.x * 9.0) + 0.035 * abs(sin(p.x * 60.0 + 0.6 * sin(t * 0.8 + p.x * 4.0)));
    if (p.y < fern) c = mix(vec3(0.03, 0.12, 0.10), vec3(0.22, 0.62, 0.40), p.y / fern * n2(p * 50.0));
    for (int i = 0; i < 9; i++) {
        float s = float(i);
        vec2 f = vec2(wide * hash(vec2(s, 1.0)) + 0.06 * sin(t * 0.3 + s * 2.0), 0.10 + 0.42 * hash(vec2(s, 2.0)) + 0.04 * sin(t * 0.5 + s * 5.0));
        c += GOLD * 1.3 * bump(length(p - f), 0.009) * (0.5 + 0.5 * sin(t * 1.3 + s * 1.9));
    }
    return c;
}

vec3 sonoma(vec2 p, float wide, vec2 d, float t) {
    vec3 c = mix(vec3(0.62, 0.36, 0.52), vec3(0.10, 0.18, 0.46), smoothstep(0.45, 0.95, p.y)) * 0.75;
    vec2 s = p - vec2(0.24 * wide, 0.70);
    c += vec3(1.0, 0.74, 0.72) * (step(length(s), 0.06) * 0.8 + 0.45 * exp(-length(s) * 5.0));
    float cloud = smoothstep(0.55, 0.80, 0.65 * n2(vec2(p.x * 2.0 - t * 0.03, p.y * 8.0)) + 0.35 * n2(vec2(p.x * 7.0 - t * 0.05, p.y * 20.0)));
    c += vec3(0.85, 0.70, 0.85) * cloud * 0.55 * smoothstep(0.55, 0.75, p.y);
    for (int k = 0; k < 5; k++) {
        float n = float(k), x = p.x + n * 3.1;
        float top = 0.62 - n * 0.115 + 0.055 * sin(x * (1.3 + 0.35 * n) + n) + 0.018 * sin(x * 4.7 + n * 2.0);
        // A few oaks on the ridges
        float id = floor(x * 4.0); vec2 o = vec2(fract(x * 4.0) - 0.5, (p.y - top - 0.012) * 4.0);
        float size = 0.05 + 0.028 * n;
        if (hash(vec2(id, n)) > 0.62 && length(o - vec2(0.0, size * 0.6)) < size) c = mix(vec3(0.10, 0.22, 0.30), vec3(0.05, 0.20, 0.14), n / 4.0) * (0.7 + 0.8 * n2(p * 80.0));
        if (p.y < top) {
            float down = top - p.y;
            float wind = n2(vec2(p.x * 5.0 - t * 0.55, down * 9.0 + n * 3.0)) * 0.7 + 0.3 * n2(vec2(p.x * 16.0 - t * 1.1, down * 30.0));
            vec3 grass = mix(vec3(0.20, 0.34, 0.50), vec3(0.24, 0.62, 0.36), n / 4.0);
            c = grass * (0.30 + 0.85 * wind) + vec3(0.75, 0.75, 0.55) * bump(down, 0.012) * 0.4;
            if (k == 3) c *= 0.65 + 0.6 * step(0.5, fract((p.x - 0.5 * wide) / (0.35 + down * 3.0) * 7.0));
        }
    }
    return c * 0.85;
}

vec3 ventura(vec2 p, float wide, vec2 d, float t) {
    vec2 q = p - vec2(0.5 * wide, -0.10);
    float a = atan(q.x, q.y), r = length(q);
    vec3 c = vec3(0.02, 0.03, 0.09) + VIOLET * 0.12 * exp(-r * 1.5);
    for (int k = 6; k >= 0; k--) {
        float n = float(k);
        float reach = (0.26 + 0.145 * n) * (1.0 + 0.035 * sin(t * 0.55 - n * 0.7));
        float petal = abs(cos(a * 2.5 + n * 1.31 + 0.16 * sin(t * 0.22 + n)));
        float edge = reach * (0.62 + 0.38 * pow(petal, 0.55));
        if (r < edge) {
            float in_ = r / edge;
            vec3 tint = n < 2.0 ? mix(vec3(1.0, 0.86, 0.94), PINK, n / 2.0) : n < 4.0 ? mix(PINK, VIOLET, (n - 2.0) / 2.0) : mix(VIOLET, vec3(0.20, 0.36, 0.95), (n - 4.0) / 2.0);
            float light = 0.10 + 0.62 * pow(in_, 5.0) + 0.25 * bump(1.0 - in_, 0.035);
            light *= 0.72 + 0.40 * petal + 0.12 * sin(a * 40.0 + n * 2.0);
            c = tint * light;
        }
    }
    return c;
}

vec3 monterey(vec2 p, float wide, vec2 d, float t) {
    vec3 c = mix(vec3(0.20, 0.10, 0.42), vec3(0.05, 0.06, 0.22), p.y);
    for (int k = 0; k < 8; k++) {
        float n = float(k);
        float edge = 1.02 - n * 0.135 + 0.13 * sin(p.x * 1.25 + n * 0.62 + t * 0.12) + 0.055 * sin(p.x * 3.1 - t * 0.17 + n * 1.7);
        float down = edge - p.y;
        if (down > 0.0) {
            float mixer = n / 7.0;
            vec3 top = mixer < 0.5 ? mix(VIOLET, PINK, mixer * 2.0) : mix(PINK, vec3(0.30, 0.45, 1.0), mixer * 2.0 - 1.0);
            c = top * (0.09 + 0.62 * exp(-down * 15.0)) + vec3(1.0, 0.85, 1.0) * 0.45 * bump(down, 0.008);
            c += top * 0.10 * n2(vec2(p.x * 5.0 - t * 0.1, down * 22.0 + n));
        }
    }
    return c;
}

vec3 bigsur(vec2 p, float wide, vec2 d, float t) {
    float horizon = 0.50, up = (p.y - horizon) / (1.0 - horizon);
    vec2 sun = vec2(0.66 * wide, horizon + 0.05);
    vec3 c = mix(PINK * 0.75, vec3(0.32, 0.18, 0.55), smoothstep(0.0, 0.5, up));
    c = mix(c, vec3(0.04, 0.06, 0.22), smoothstep(0.4, 1.0, up));
    float cloud = smoothstep(0.55, 0.85, n2(vec2(p.x * 1.8 - t * 0.02, p.y * 18.0)) * 0.75 + 0.25 * n2(vec2(p.x * 9.0, p.y * 40.0)));
    c += vec3(1.0, 0.55, 0.65) * cloud * 0.45;
    float r = length(p - sun);
    c += vec3(1.0, 0.75, 0.70) * (step(r, 0.075) * 0.7 + 0.35 * exp(-r * 6.0));
    if (p.y < horizon) {
        c = sea(p, horizon, t, vec3(0.05, 0.08, 0.24), vec3(0.75, 0.80, 1.0));
        c += vec3(1.0, 0.62, 0.70) * bump(p.x - sun.x, 0.05 + 0.35 * (horizon - p.y)) * step(0.55, n2(vec2(p.x * 26.0, p.y * 110.0 + t * 1.6))) * 0.8;
    }
    for (int k = 0; k < 3; k++) {
        float n = float(k), reach = wide * (0.62 - 0.17 * n);
        float slope = smoothstep(reach, reach - 0.55, p.x + 0.05 * n1(p.y * 22.0 + n * 9.0));
        float top = horizon - 0.06 * n + (0.15 + 0.10 * n) * slope * (0.72 + 0.5 * ridge(p.x * 2.6 + n * 5.0));
        float foot = horizon - 0.02 - 0.115 * n - 0.03 * n1(p.x * 11.0 + n);
        if (slope > 0.0 && p.y < top && p.y > foot) {
            float face = n2(vec2(p.x * 22.0, p.y * 9.0 + n * 4.0));
            c = mix(vec3(0.34, 0.20, 0.46), vec3(0.09, 0.20, 0.22), n / 2.0) * (0.45 + 0.8 * face);
            c += vec3(1.0, 0.62, 0.70) * smoothstep(0.02, 0.0, top - p.y) * 0.45;
            c = mix(c, vec3(0.75, 0.55, 0.75) * 0.5, smoothstep(0.05, 0.0, p.y - foot) * n1(p.x * 5.0 + t * 0.12));
        }
    }
    float shore = 0.15 + 0.10 * (1.0 - p.x / wide) + 0.02 * sin(p.x * 5.0) + 0.022 * sin(t * 0.45 + p.x * 1.5);
    if (p.y < shore + 0.012) c = vec3(0.90, 0.92, 1.0) * (0.45 + 0.5 * n2(vec2(p.x * 40.0, t)));
    if (p.y < shore) c = vec3(0.40, 0.25, 0.34) * (0.4 + 0.5 * n2(p * 60.0)) + vec3(0.4, 0.3, 0.45) * bump(shore - p.y, 0.03);
    return c;
}

vec3 catalina(vec2 p, float wide, vec2 d, float t) {
    float horizon = 0.36, up = (p.y - horizon) / (1.0 - horizon);
    vec3 c = mix(vec3(0.26, 0.14, 0.42), vec3(0.02, 0.03, 0.12), smoothstep(0.0, 0.6, up)) + stars(d, t, 1.6) * smoothstep(0.1, 0.4, up);
    vec2 m = p - vec2(0.18 * wide, 0.82);
    if (length(m) < 0.05 && length(m - vec2(0.024, 0.012)) > 0.045) c = vec3(1.0, 0.94, 0.98);
    c += VIOLET * 0.18 * exp(-length(m) * 7.0);

    vec2 lamp = vec2(0.735 * wide, horizon + 0.235);
    float turn = cos(t * 0.55);
    vec2 b = p - lamp;
    float beam = step(0.0, b.x * turn) * smoothstep(0.012 + 0.10 * abs(b.x), 0.0, abs(b.y + 0.05 * b.x * sin(t * 0.55))) * exp(-abs(b.x) * 1.1) * abs(turn);
    if (p.y > horizon) c += vec3(1.0, 0.90, 0.72) * beam * 0.75;

    float x = (p.x / wide - 0.58) / 0.27;
    float land = horizon + 0.21 * smoothstep(1.0, 0.25, abs(x)) * (0.45 + 0.85 * ridge(p.x * 4.0 + 1.0));
    if (p.y < land && p.y >= horizon) {
        c = mix(vec3(0.07, 0.07, 0.17), vec3(0.42, 0.24, 0.46), n2(vec2(p.x * 24.0, p.y * 15.0)) * smoothstep(horizon, land, p.y));
        c += PINK * 0.5 * smoothstep(0.012, 0.0, land - p.y);
        float home = hash(floor(vec2(p.x * 60.0, p.y * 60.0)));
        if (home > 0.955 && p.y < horizon + 0.06) c = GOLD * 0.9;
    }
    if (abs(b.x) < 0.012 - 0.03 * b.y * -0.1 && b.y < 0.0 && p.y > horizon + 0.08) c = mix(vec3(0.85, 0.85, 0.95), PINK * 0.9, step(0.5, fract(b.y * 16.0))) * 0.75;
    if (length(b) < 0.016) c = vec3(1.0, 0.95, 0.80);

    if (p.y < horizon) {
        c = sea(p, horizon, t, vec3(0.03, 0.05, 0.16), vec3(0.45, 0.50, 0.85));
        float glint = step(0.6, n2(vec2(p.x * 34.0, p.y * 120.0 + t * 1.7)));
        c += vec3(0.95, 0.85, 1.0) * bump(p.x - 0.18 * wide, 0.03 + 0.2 * (horizon - p.y)) * glint * 0.7;
        c += vec3(1.0, 0.85, 0.62) * bump(p.x - lamp.x, 0.015 + 0.1 * (horizon - p.y)) * glint * (0.3 + 0.7 * abs(turn));
    }
    vec2 boat = p - vec2(mod(t * 0.012 + 0.25, 1.2) * wide - 0.1, horizon - 0.075 + 0.003 * sin(t));
    if (boat.y > 0.012 && boat.y < 0.10 && boat.x > 0.0 && boat.x < 0.045 * (1.0 - (boat.y - 0.012) / 0.088)) c = vec3(0.92, 0.88, 1.0) * 0.9;
    if (boat.y > 0.012 && boat.y < 0.08 && boat.x < -0.004 && boat.x > -0.03 * (1.0 - (boat.y - 0.012) / 0.068)) c = PINK * 0.85;
    if (abs(boat.y - 0.003) < 0.008 && abs(boat.x) < 0.045 - boat.y) c = vec3(0.45, 0.30, 0.50);
    return c;
}

vec3 mojave(vec2 p, float wide, vec2 d, float t) {
    vec3 c = mix(vec3(0.24, 0.13, 0.36), vec3(0.015, 0.025, 0.10), smoothstep(0.35, 0.85, p.y));
    float band = p.y - 0.42 - 0.42 * p.x / wide;
    float dust = n2(p * 6.0 + 3.0) * 0.6 + n2(p * 15.0) * 0.4;
    c += mix(VIOLET, PINK, dust) * bump(band, 0.13) * dust * dust * 0.85;
    c += stars(d, t, 1.5 + 6.0 * bump(band, 0.12));
    float beat = floor(t / 7.0), go = fract(t / 7.0) * 7.0;      // a shooting star now and then
    vec2 from = vec2(wide * (0.35 + 0.6 * hash(vec2(beat, 1.0))), 0.78 + 0.18 * hash(vec2(beat, 2.0)));
    vec2 dir = normalize(vec2(-1.0, -0.42)), v = p - from - dir * go * 0.9;
    float along = -dot(v, dir), side = abs(dot(v, vec2(-dir.y, dir.x)));
    if (go < 1.1 && along > 0.0) c += vec3(0.95, 0.95, 1.0) * step(side, 0.004) * exp(-along * 7.0) * 1.2;
    for (int k = 0; k < 4; k++) {
        float n = float(k), x = p.x * (0.75 + 0.22 * n) + n * 4.3;
        float bend = x + 0.25 * sin(p.y * 5.0 + n);
        float crest = 0.40 - 0.095 * n + 0.13 * (1.0 - abs(sin(x * 1.6))) * (0.6 + 0.6 * n1(x * 0.7)) ;
        if (p.y < crest) {
            float down = crest - p.y;
            float lit = step(0.0, sin(2.0 * (x + 0.55 * down) * 1.6));
            float ripples = 0.80 + 0.20 * sin(down * 190.0 + bend * 24.0);
            vec3 sand = mix(vec3(0.46, 0.34, 0.72), vec3(0.92, 0.50, 0.66), n / 3.0);
            c = sand * mix(0.12, 0.62 * ripples, lit) * (1.0 - 0.9 * down);
            c += vec3(1.0, 0.80, 0.90) * bump(down, 0.006) * 0.55;
        } else if (p.y < crest + 0.03) {
            c += vec3(1.0, 0.75, 0.85) * step(0.93, hash(vec2(d.x - floor(t * 9.0), d.y))) * 0.6 * (1.0 - (p.y - crest) / 0.03);
        }
    }
    return c;
}

vec3 city(vec2 p, float wide, vec2 d, float t) {
    float horizon = 0.24, depth = water(p, horizon, t * 1.6);
    float up = p.y - horizon;
    vec3 c = mix(vec3(0.40, 0.12, 0.36), vec3(0.03, 0.03, 0.12), smoothstep(0.0, 0.62, up));
    for (int k = 0; k < 3; k++) {
        float n = float(k), f = 9.0 - 2.3 * n, x = p.x * f + n * 17.0;
        float id = floor(x), lx = fract(x), h1 = hash(vec2(id, n + 1.0)), h2 = hash(vec2(id, n + 9.0));
        float tall = (0.62 - 0.14 * n) * (0.35 + 0.65 * h1);
        float body = step(0.03, lx) * step(lx, 0.97) * step(up, tall);
        if (abs(lx - 0.5) < 0.02 && h2 > 0.55 && up < tall + 0.07) c = mix(vec3(0.25, 0.2, 0.4), PINK * 1.2, step(tall + 0.055, up) * step(0.5, fract(t * 0.5 + h1)));
        if (body > 0.0) {
            c = mix(vec3(0.13, 0.08, 0.26), vec3(0.04, 0.04, 0.12), n / 2.0);
            vec2 g = vec2(lx * floor(4.0 + 3.0 * h2), up * 46.0), w = fract(g), wid = floor(g) + id * 31.0;
            float on = hash(wid + n), flick = hash(vec2(wid.x + wid.y * 7.0, floor(t * 0.25 + on * 9.0)));
            if (w.x > 0.22 && w.x < 0.80 && w.y > 0.30 && w.y < 0.80 && on > 0.52 && flick > 0.12)
                c = (on > 0.90 ? PINK : on > 0.80 ? vec3(0.35, 0.90, 1.0) : on > 0.70 ? VIOLET : GOLD) * (0.40 + 0.22 * n);
            if (h2 > 0.62 && k > 0 && abs(lx - 0.86) < 0.055 && up > tall * 0.35 && up < tall * 0.85) // neon signs
                c = (h1 > 0.5 ? PINK : vec3(0.30, 0.90, 1.0)) * (0.75 + 0.25 * step(0.1, fract(t * (0.4 + h1)))) * step(0.25, fract(up * 34.0));
        }
    }
    float train = p.x - mod(t * 0.42, wide * 2.4) + 0.5; // an elevated train
    if (abs(up - 0.068) < 0.004) c = vec3(0.30, 0.26, 0.46);
    if (up > 0.0 && up < 0.066 && abs(fract(p.x * 3.0) - 0.5) < 0.03) c = vec3(0.16, 0.13, 0.28);
    if (up > 0.074 && up < 0.112 && train > -0.75 && train < 0.0) c = abs(up - 0.095) < 0.009 && fract(train * 16.0) > 0.25 ? vec3(1.0, 0.92, 0.75) : vec3(0.75, 0.40, 0.62) * 0.7;
    if (depth > 0.0) c = c * (0.75 - 0.4 * depth) + PINK * 0.05;
    c += vec3(0.55, 0.65, 0.95) * falling(vec2(d.x + floor(d.y * 0.12), floor(d.y / 3.0)), t, 16.0, 5.0) * 0.42;
    return c;
}

vec3 earthrise(vec2 p, float wide, vec2 d, float t) {
    vec3 c = stars(d, t, 1.8);
    vec2 e = (p - vec2(0.60 * wide, 0.66)) / 0.235;
    float r = length(e);
    c += vec3(0.25, 0.50, 1.0) * 0.55 * exp(-max(r - 1.0, 0.0) * 9.0) * step(1.0, r);
    if (r < 1.0) {
        float z = sqrt(1.0 - r * r);
        vec2 globe = vec2(atan(e.x, z) * 1.2 + t * 0.045, asin(e.y) * 1.3);
        float land = n2(globe * 2.3 + 11.0) * 0.6 + n2(globe * 5.5) * 0.28 + n2(globe * 13.0) * 0.12;
        float cloud = n2(vec2(globe.x * 2.6 + t * 0.02, globe.y * 6.0) + 40.0) * 0.6 + n2(globe * 9.0 + 3.0) * 0.4;
        vec3 ground = mix(vec3(0.05, 0.22, 0.68), mix(vec3(0.14, 0.52, 0.34), vec3(0.55, 0.50, 0.42), smoothstep(0.55, 0.68, land)), smoothstep(0.50, 0.54, land));
        ground = mix(ground, vec3(0.92, 0.95, 1.0), smoothstep(0.55, 0.70, cloud) * 0.9);
        ground = mix(ground, vec3(0.9), smoothstep(1.55, 1.75, abs(globe.y)));
        float sun = smoothstep(-0.12, 0.45, dot(vec3(e, z), normalize(vec3(-0.75, 0.42, 0.45))));
        c = ground * sun + vec3(0.35, 0.60, 1.0) * pow(1.0 - z, 3.0) * 0.6 * sun;
        c += GOLD * 0.7 * (1.0 - sun) * step(0.56, land) * step(0.93, hash(floor(globe * 45.0)));
    }
    float ground = 0.25 + 0.05 * sin(p.x * 1.4 + 0.5) + 0.05 * ridge(p.x * 3.0);
    if (p.y < ground) {
        float z = 1.0 / (0.55 - p.y);
        vec2 m = vec2((p.x - 0.5 * wide) * z * 1.6 + t * 0.012, z * 5.0);
        float shade = 0.34 + 0.34 * n2(m * 3.0) + 0.14 * n2(m * 11.0);
        for (int k = 0; k < 2; k++) {
            vec2 g = m * (0.55 + 0.75 * float(k)), id = floor(g), o = fract(g) - 0.5 - 0.3 * (vec2(hash(id), hash(id + 5.0)) - 0.5);
            float size = 0.14 + 0.20 * hash(id + 9.0), rim = length(o);
            if (hash(id + 2.0) > 0.35) shade += 0.40 * bump(rim - size, 0.05) * sign(-o.x + 0.3 * o.y) - 0.22 * step(rim, size) * step(-o.x, 0.05);
        }
        c = vec3(0.72, 0.70, 0.84) * clamp(shade, 0.05, 1.0) * (0.55 + 1.2 * p.y);
        c += vec3(0.7, 0.75, 0.95) * bump(ground - p.y, 0.008) * 0.4;
    }
    return c;
}

vec3 lanterns(vec2 p, float wide, vec2 d, float t) {
    float horizon = 0.30, depth = water(p, horizon, t), up = p.y - horizon;
    vec3 c = mix(vec3(0.20, 0.10, 0.34), vec3(0.02, 0.03, 0.12), smoothstep(0.0, 0.5, up));
    if (depth == 0.0) c += stars(d, t, 1.0) * 0.8;
    float far = 0.05 + 0.22 * ridge(p.x * 1.7 + 6.0), near = 0.02 + 0.10 * ridge(p.x * 3.3 + 1.0);
    if (up < far) c = vec3(0.10, 0.08, 0.24) + VIOLET * 0.35 * smoothstep(0.012, 0.0, far - up);
    if (up < near) c = vec3(0.04, 0.05, 0.13);
    for (int k = 0; k < 4; k++) {
        float n = float(k), f = 7.0 - 1.55 * n;
        vec2 g = vec2(p.x * f + 0.25 * sin(t * 0.25 + n * 2.0), up * f - t * (0.10 + 0.05 * n) + n * 3.3), id = floor(g);
        vec2 o = fract(g) - 0.5 - 0.42 * (vec2(hash(id + n), hash(id + n + 4.0)) - 0.5);
        o.x += 0.03 * sin(t * 0.9 + id.x * 3.0);
        if (hash(id + n * 13.0) < 0.42) continue;
        vec3 glow = hash(id + 21.0) > 0.45 ? vec3(1.0, 0.60, 0.70) : GOLD;
        float fade = smoothstep(1.0, 0.45, p.y) * smoothstep(0.0, 0.10, up) * (0.45 + 0.18 * n);
        c += glow * exp(-length(o) * 11.0) * 0.55 * fade;
        if (abs(o.x) < 0.075 + 0.025 * o.y / 0.1 && abs(o.y) < 0.10) c = mix(c, glow * (0.72 + 0.45 * smoothstep(0.10, -0.10, o.y) + 0.08 * sin(t * 5.0 + id.x * 9.0)), fade * 1.1);
    }
    if (depth > 0.0) c = c * (0.85 - 0.55 * depth) + vec3(0.03, 0.03, 0.08);
    return c;
}

vec3 drawScene(int id, vec2 p, float wide, vec2 d, float t) {
    if (id == 1) return aurora(p, wide, d, t);
    if (id == 2) return tahoe(p, wide, d, t);
    if (id == 3) return sequoia(p, wide, d, t);
    if (id == 4) return sonoma(p, wide, d, t);
    if (id == 5) return ventura(p, wide, d, t);
    if (id == 6) return monterey(p, wide, d, t);
    if (id == 7) return bigsur(p, wide, d, t);
    if (id == 8) return catalina(p, wide, d, t);
    if (id == 9) return mojave(p, wide, d, t);
    if (id == 10) return city(p, wide, d, t);
    if (id == 11) return earthrise(p, wide, d, t);
    return lanterns(p, wide, d, t);
}

// ---- Handing the dots over ----
float dither(ivec2 d) { // 4x4 pattern that decides which dots light up fully
    int x = (d.x ^ d.y) & 3, y = d.y & 3;
    return (float(((x & 1) << 3) | ((y & 1) << 2) | (x & 2) | ((y & 2) >> 1)) + 0.5) / 16.0;
}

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
    vec4 blank = texelFetch(iChannel0, ivec2(1, int(iResolution.y) - 2), 0); // the padding is always empty
    if (covered(fragColor, blank) > 0.04) return;   // text sits on this dot

    vec2 dot_ = vec2(d.x, floor(iResolution.y / float(size)) - float(d.y)); // counts from the bottom
    vec2 p = (dot_ + 0.5) * float(size) / iResolution.y;
    vec3 c = clamp(drawScene(id, p, iResolution.x / iResolution.y, dot_, iTime), 0.0, 1.0);
    float level = max(c.r, max(c.g, c.b));

    // Bright parts become full squares, dark parts a grid of tiny points.
    bool lit = level > 0.16 + 0.62 * dither(d);
    c = level < 0.02 ? vec3(0.0) : c / level * (lit ? mix(0.62, 1.0, level) : 0.10 + 0.75 * level);

    // Fade dots near text, looking around the middle of the dot.
    vec2 mid = (vec2(d) + 0.5) * float(size);
    float text = 0.0;
    for (int i = 0; i < 12; i++) {
        float r = sqrt((float(i) + 0.5) / 12.0), a = float(i) * 2.39996;
        text += covered(texture(iChannel0, (mid + vec2(cos(a) * 1.05, sin(a) * 0.72) * r * line) / iResolution.xy), blank);
    }
    float strength = code.x == 1.0 ? 0.38 : code.x == 2.0 ? 1.0 : 0.66;
    c *= strength * mix(1.0, NEAR_TEXT, min(text, 1.0));

    // Nearly transparent marks this pixel as a message: 0.25 a square, 0 a point.
    fragColor = vec4(c, lit ? 0.25 : 0.0);
}
