// Light in front of everything: the glowing line of the clear animations (the
// text itself moves in clear.glsl), and the trail behind a jumping cursor.
const float WIPE_TIME = 0.34;   // these three as in clear.glsl
const float GLIDE_TIME = 0.26;
const float GIVE_UP = 1.5;
const float TRAIL_TIME = 0.16;  // seconds
const float TRAIL = 0.75;       // strength: 0 = off, 1 = solid
const vec3 PINK = vec3(1.0, 0.435, 0.710);
const vec3 VIOLET = vec3(0.690, 0.518, 0.941);
const vec3 BLUE = vec3(0.431, 0.659, 1.0);

float easeInOut(float t) {
    t = clamp(t, 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

vec3 glowColor(float t) { // pink next to the line, blue far from it
    return t < 0.5 ? mix(PINK, VIOLET, t * 2.0) : mix(VIOLET, BLUE, min(t * 2.0 - 1.0, 1.0));
}

vec4 addLight(vec4 base, vec3 light, float amount) {
    amount = clamp(amount, 0.0, 1.0);
    return vec4(min(base.rgb + light * amount, vec3(1.0)), max(base.a, amount + base.a * (1.0 - amount)));
}

// Where the wiping line is at height y. Rows far from the cursor start later,
// so the line grows out of the cursor and bends like a brush.
float lineX(float y, float progress, float cursorY, float top) {
    float reach = max(cursorY - top, iResolution.y - cursorY);
    float lag = 0.22 * smoothstep(0.0, 1.0, abs(y - cursorY) / max(reach, 1.0));
    float start = iCurrentCursor.x;
    return start + (iResolution.x * 1.12 - start) * easeInOut((progress - lag) / 0.78);
}

vec4 wipeLight(vec4 color, vec2 p, float progress, float cell, float top) {
    float cursorY = iCurrentCursor.y - cell * 0.5;
    float x = lineX(p.y, progress, cursorY, top);
    float slope = (lineX(p.y + 1.0, progress, cursorY, top) - lineX(p.y - 1.0, progress, cursorY, top)) * 0.5;
    float d = (p.x - x) / sqrt(1.0 + slope * slope); // below 0: already wiped
    float moved = smoothstep(0.0, cell * 0.5, x - iCurrentCursor.x);
    float fade = 1.0 - smoothstep(0.80, 1.0, progress);

    float behind = max(-d, 0.0) / (iResolution.x * 0.22);
    color = addLight(color, glowColor(behind * 1.4), step(d, 0.0) * 0.42 * exp(-behind * 4.5) * moved * fade);
    color = addLight(color, PINK, step(0.0, d) * 0.22 * exp(-d / (cell * 0.7)) * moved);

    float width = max(cell * 0.07, 1.5);
    float core = 1.0 - smoothstep(width, width + 1.5, abs(d));
    float near = 1.0 - smoothstep(cell * 0.4, cell * 0.6, abs(p.y - cursorY)); // the cursor before it grows
    return mix(color, vec4(mix(PINK, vec3(1.0), 0.25), 1.0), core * max(moved, near));
}

vec4 glideLight(vec4 color, vec2 p, float progress, float cell, float top) {
    float blockTop = iCurrentCursor.y - 2.0 * cell;   // the folder line above the arrow
    float edge = blockTop - (blockTop - (top + cell)) * easeInOut(progress);
    float speed = sin(3.14159 * clamp(progress, 0.0, 1.0));

    // The line leads the prompt, then runs ahead at the end to sweep the last row.
    float lead = cell * (0.35 + 1.0 * smoothstep(0.55, 1.0, progress));
    float d = p.y - (edge - lead);                    // above 0: under the line
    vec3 across = glowColor(p.x / iResolution.x);
    float under = p.y - (edge + 2.0 * cell);
    color = addLight(color, across, smoothstep(0.0, cell * 2.5, under) * 0.26 * exp(-max(under, 0.0) / (iResolution.y * 0.09)) * speed);
    color = addLight(color, across, step(d, 0.0) * 0.30 * exp(d / (cell * 0.8)) * speed);

    float width = max(cell * 0.06, 1.25);
    float core = (1.0 - smoothstep(width, width + 1.5, abs(d))) * smoothstep(0.0, 0.25, speed);
    return mix(color, vec4(mix(across, vec3(1.0), 0.2), 1.0), core);
}

// Position along the sweep (0 = tail, 1 = head), or -1.0 when p is outside it.
float sweep(vec2 p, vec2 tail, vec2 head, vec2 halfSize) {
    vec2 d = head - tail;
    d = mix(d, vec2(1e-3), lessThan(abs(d), vec2(1e-3)));
    vec2 a = (p - tail - halfSize) / d;
    vec2 b = (p - tail + halfSize) / d;
    float tIn = max(max(min(a.x, b.x), min(a.y, b.y)), 0.0);
    float tOut = min(min(max(a.x, b.x), max(a.y, b.y)), 1.0);
    return tIn <= tOut ? tOut : -1.0;
}

int clearCode(vec4 color) { // 1 = wipe, 2 = glide, 0 = an ordinary cursor
    vec2 c = floor(color.rg * 255.0 + 0.5);
    return c.r != 255.0 ? 0 : c.g == 64.0 ? 1 : c.g == 72.0 ? 2 : 0;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    fragColor = texture(iChannel0, fragCoord / iResolution.xy);
    float elapsed = iTime - iTimeCursorChange;
    if (elapsed > GIVE_UP) return;

    int code = clearCode(iCurrentCursorColor);
    if (code > 0) {
        float cell = iCurrentCursor.w;
        float top = iCurrentCursor.y - floor(iCurrentCursorColor.b * 255.0 + 0.5) * cell; // everything above is the ribbon
        if (fragCoord.y < top) return;
        fragColor = code == 1
            ? wipeLight(fragColor, fragCoord, elapsed / WIPE_TIME, cell, top)
            : glideLight(fragColor, fragCoord, elapsed / GLIDE_TIME, cell, top);
        return;
    }

    // The trail: the cursor box swept from its old to its new place. Its head has
    // the cursor's color, its tail cools to blue. None right after clearing.
    float progress = elapsed / TRAIL_TIME;
    if (progress >= 1.0 || clearCode(iPreviousCursorColor) > 0) return;

    vec2 size = iCurrentCursor.zw;
    vec2 toCenter = vec2(0.5, -0.5);
    vec2 head = iCurrentCursor.xy + size * toCenter;
    vec2 origin = iPreviousCursor.xy + iPreviousCursor.zw * toCenter;

    // Ordinary typing moves one cell; only smear on real jumps.
    if (distance(head, origin) < iPreviousCursor.w) return;

    // Leave the glyph under the cursor untouched.
    vec2 fromHead = abs(fragCoord - head);
    if (fromHead.x <= size.x * 0.5 && fromHead.y <= size.y * 0.5) return;

    vec2 tail = mix(origin, head, 1.0 - pow(1.0 - progress, 3.0));

    float coverage = 0.0;
    float along = 0.0;
    for (int i = 0; i < 4; i++) {
        vec2 jitter = vec2(float(i % 2), float(i / 2)) * 0.5 - 0.25;
        float t = sweep(fragCoord + jitter, tail, head, size * 0.5);
        if (t >= 0.0) {
            coverage += 0.25;
            along += t * 0.25;
        }
    }
    if (coverage <= 0.0) return;
    along /= coverage;

    vec3 color = mix(BLUE, iCurrentCursorColor.rgb, along);
    float alpha = coverage * TRAIL * mix(0.25, 1.0, along);
    fragColor = mix(fragColor, vec4(color, 1.0), alpha);
}
