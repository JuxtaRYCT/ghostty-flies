// Cursor smear: the cursor box swept from its old to its new position.
// The head uses the live cursor color and the tail cools to blue.
const float DURATION = 0.16;                   // seconds
const float STRENGTH = 0.75;                   // 0 = off, 1 = solid
const vec3 TAIL_COLOR = vec3(0.431, 0.659, 1.0); // #6ea8ff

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

bool isClearCode(vec4 color) {
    vec2 c = floor(color.rg * 255.0 + 0.5);
    return c.r == 255.0 && (c.g == 64.0 || c.g == 72.0);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    fragColor = texture(iChannel0, fragCoord / iResolution.xy);

    float progress = clamp((iTime - iTimeCursorChange) / DURATION, 0.0, 1.0);
    if (progress >= 1.0) return;

    // While clear.glsl is animating, and right after it, there is nothing to trail.
    if (isClearCode(iCurrentCursorColor) || isClearCode(iPreviousCursorColor)) return;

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

    vec3 color = mix(TAIL_COLOR, iCurrentCursorColor.rgb, along);
    float alpha = coverage * STRENGTH * mix(0.25, 1.0, along);
    fragColor = mix(fragColor, vec4(color, 1.0), alpha);
}
