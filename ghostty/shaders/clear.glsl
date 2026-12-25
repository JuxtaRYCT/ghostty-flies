// Smooth clearing, started by the shell (zsh/animate.zsh).
//
// The shell can't talk to a shader directly, so it sets the cursor color to a
// code for a moment: red 255, green 64 (wipe) or 72 (glide), and blue holding
// the cursor's row. The real clearing happens after the animation, in one step.
// On macOS y grows downwards, and a cursor's y is its bottom edge.
const float WIPE_TIME = 0.60;   // keep in step with _rice_wipe_time
const float GLIDE_TIME = 0.45;  // keep in step with _rice_glide_time
const float GIVE_UP = 1.5;      // never hide the screen longer than this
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

vec4 screenAt(vec2 p) {
    vec4 c = texture(iChannel0, p / iResolution.xy);
    // Show the cursor in its own pink, not in the code color.
    return distance(c.rgb, iCurrentCursorColor.rgb) < 0.02 ? vec4(PINK, c.a) : c;
}

// Where the wiping line is at height y. Rows far from the cursor start later,
// so the line grows out of the cursor and bends like a brush.
float lineX(float y, float progress, float cursorY, float top) {
    float reach = max(cursorY - top, iResolution.y - cursorY);
    float lag = 0.22 * smoothstep(0.0, 1.0, abs(y - cursorY) / max(reach, 1.0));
    float start = iCurrentCursor.x;
    return start + (iResolution.x * 1.12 - start) * easeInOut((progress - lag) / 0.78);
}

vec4 wipe(vec2 p, float progress, float cell, float top, vec4 blank) {
    float cursorY = iCurrentCursor.y - cell * 0.5;
    float x = lineX(p.y, progress, cursorY, top);
    float slope = (lineX(p.y + 1.0, progress, cursorY, top) - lineX(p.y - 1.0, progress, cursorY, top)) * 0.5;
    float d = (p.x - x) / sqrt(1.0 + slope * slope); // below 0: already wiped
    float moved = smoothstep(0.0, cell * 0.5, x - iCurrentCursor.x);
    float tail = iResolution.x * 0.22;
    float fade = 1.0 - smoothstep(0.80, 1.0, progress);

    // Text melts into the glow just behind the line instead of being cut off.
    float gone = smoothstep(0.0, cell * 1.6, -d);
    vec4 color = mix(screenAt(p), blank, gone);

    float behind = max(-d, 0.0) / tail;
    color = addLight(color, glowColor(behind * 1.4), step(d, 0.0) * 0.42 * exp(-behind * 4.5) * moved * fade);
    color = addLight(color, PINK, step(0.0, d) * 0.22 * exp(-d / (cell * 0.7)) * moved);

    float width = max(cell * 0.07, 1.5);
    float core = 1.0 - smoothstep(width, width + 1.5, abs(d));
    float near = 1.0 - smoothstep(cell * 0.4, cell * 0.6, abs(p.y - cursorY)); // the cursor before it grows
    return mix(color, vec4(mix(PINK, vec3(1.0), 0.25), 1.0), core * max(moved, near));
}

vec4 glide(vec2 p, float progress, float cell, float top, vec4 blank) {
    float blockTop = iCurrentCursor.y - 2.0 * cell;   // the folder line above the arrow
    float distanceUp = blockTop - (top + cell);       // it lands on the second row
    float shift = distanceUp * easeInOut(progress);
    float edge = blockTop - shift;
    float speed = sin(3.14159 * clamp(progress, 0.0, 1.0));

    // The line leads the prompt, then runs ahead at the end to sweep the last row.
    float lead = cell * (0.35 + 1.0 * smoothstep(0.55, 1.0, progress));
    float d = p.y - (edge - lead);                    // above 0: under the line
    vec4 color;
    if (p.y >= edge) {
        float from = p.y + shift;
        color = from < iResolution.y ? screenAt(vec2(p.x, from)) : blank;
    } else {
        color = mix(screenAt(p), blank, smoothstep(-cell * 0.6, 0.0, d));
    }

    vec3 across = glowColor(p.x / iResolution.x);
    float under = p.y - (edge + 2.0 * cell);
    color = addLight(color, across, smoothstep(0.0, cell * 2.5, under) * 0.26 * exp(-max(under, 0.0) / (iResolution.y * 0.09)) * speed);
    color = addLight(color, across, step(d, 0.0) * 0.30 * exp(d / (cell * 0.8)) * speed);

    float width = max(cell * 0.06, 1.25);
    float core = (1.0 - smoothstep(width, width + 1.5, abs(d))) * smoothstep(0.0, 0.25, speed);
    return mix(color, vec4(mix(across, vec3(1.0), 0.2), 1.0), core);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec4 code = floor(iCurrentCursorColor * 255.0 + 0.5);
    bool isWipe = code.r == 255.0 && code.g == 64.0;
    bool isGlide = code.r == 255.0 && code.g == 72.0;
    float elapsed = iTime - iTimeCursorChange;

    fragColor = texture(iChannel0, fragCoord / iResolution.xy);
    if (!(isWipe || isGlide) || elapsed > GIVE_UP) return;

    float cell = iCurrentCursor.w;
    float top = iCurrentCursor.y - code.b * cell; // everything above is the ribbon
    if (fragCoord.y < top) return;

    // The window's padding is always empty, so its corner shows the background.
    vec4 blank = texture(iChannel0, vec2(1.5, iResolution.y - 1.5) / iResolution.xy);
    fragColor = isWipe
        ? wipe(fragCoord, elapsed / WIPE_TIME, cell, top, blank)
        : glide(fragCoord, elapsed / GLIDE_TIME, cell, top, blank);
}
