// Smooth clearing, started by the shell (zsh/animate.zsh). This part moves and
// wipes the text; light.glsl adds the glowing line, in front of any scenery.
//
// The shell can't talk to a shader directly, so it sets the cursor color to a
// code for a moment: red 255, green 64 (wipe) or 72 (glide), and blue holding
// the cursor's row. The real clearing happens after the animation, in one step.
// On macOS y grows downwards, and a cursor's y is its bottom edge.
const float WIPE_TIME = 0.34;   // keep in step with _rice_wipe_time
const float GLIDE_TIME = 0.26;  // keep in step with _rice_glide_time
const float GIVE_UP = 1.5;      // never hide the screen longer than this
const vec3 PINK = vec3(1.0, 0.435, 0.710);

float easeInOut(float t) {
    t = clamp(t, 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

float seeThrough; // how solid an empty pixel is; text is fully solid

float solid(vec4 c) {
    if (seeThrough > 0.99) return 1.0;
    return clamp((c.a - seeThrough) / (1.0 - seeThrough), 0.0, 1.0);
}

// The background at p, which may be a picture or film: looks past text. It moves
// in steps of 4 pixels, as each block of 4x4 holds the frames of a film.
vec4 behind(vec2 p, vec4 blank) {
    if (seeThrough > 0.99) return blank;
    vec4 c = texelFetch(iChannel0, ivec2(clamp(p, vec2(0.5), iResolution.xy - 0.5)), 0);
    for (int i = 0; i < 14 && solid(c) > 0.02; i++) {
        float a = float(i) * 2.39996, r = 1.0 + float(i) * iCurrentCursor.w * 0.012;
        c = texelFetch(iChannel0, ivec2(clamp(p + 4.0 * round(vec2(cos(a), sin(a)) * r), vec2(0.5), iResolution.xy - 0.5)), 0);
    }
    return solid(c) > 0.02 ? vec4(iBackgroundColor * seeThrough, seeThrough) : c;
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

    // Text melts into the glow just behind the line instead of being cut off.
    float gone = smoothstep(0.0, cell * 1.6, -d);
    return gone > 0.0 ? mix(screenAt(p), behind(p, blank), gone) : screenAt(p);
}

vec4 glide(vec2 p, float progress, float cell, float top, vec4 blank) {
    float blockTop = iCurrentCursor.y - 2.0 * cell;   // the folder line above the arrow
    float distanceUp = blockTop - (top + cell);       // it lands on the second row
    float shift = distanceUp * easeInOut(progress);
    float edge = blockTop - shift;
    float lead = cell * (0.35 + 1.0 * smoothstep(0.55, 1.0, progress));
    vec4 back = behind(p, blank);
    if (p.y < edge) return mix(screenAt(p), back, smoothstep(-cell * 0.6, 0.0, p.y - (edge - lead)));

    vec2 from = vec2(p.x, p.y + shift);
    if (from.y >= iResolution.y) return back;
    vec4 text = screenAt(from); // the text moves, a picture behind it stays
    float gap = 1.0 - solid(text);
    return gap > 0.98 ? back : text + (back - behind(from, blank)) * gap;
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
    seeThrough = blank.a;
    fragColor = isWipe
        ? wipe(fragCoord, elapsed / WIPE_TIME, cell, top, blank)
        : glide(fragCoord, elapsed / GLIDE_TIME, cell, top, blank);
}
