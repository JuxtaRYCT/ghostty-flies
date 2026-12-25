// Moving scenery, step 2 of 2: takes the picture out from behind the text and
// paints the dots that scenery.glsl worked out instead.
const float DOTS_PER_LINE = 9.0;  // same as in scenery.glsl

// Each dot has one pixel that carries its color from scenery.glsl to dots.glsl.
// Four dots keep theirs together where they meet, which graphics cards like.
ivec2 carrier(ivec2 d, int size) { return d * size + (1 - (d & 1)) * (size - 1); }

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    ivec2 at = ivec2(fragCoord);
    fragColor = texelFetch(iChannel0, at, 0);
    float scene = floor(iPalette[16].b * 255.0 + 0.5);
    if (iPalette[16].r > 0.002 || scene < 1.0 || scene > 12.0) return;
    float seeThrough = texelFetch(iChannel0, ivec2(1, int(iResolution.y) - 2), 0).a;
    if (seeThrough > 0.99 || seeThrough < 0.05) return;

    float line = iCurrentCursor.w > 4.0 ? iCurrentCursor.w : 34.0;
    int size = int(max(3.0, floor(line / DOTS_PER_LINE + 0.5)));
    ivec2 d = at / size, from = carrier(d, size);
    vec4 message = texelFetch(iChannel0, from, 0);
    bool dot_ = message.a < 0.5; // otherwise text sits on it

    // Behind the text goes the plain background. The soft edges of letters have
    // a little of the picture mixed in, so those are mixed again: the color of
    // the most solid pixel next to them over the plain background.
    vec4 plain = vec4(iBackgroundColor * seeThrough, seeThrough);
    float solid = clamp((fragColor.a - seeThrough) / (1.0 - seeThrough), 0.0, 1.0);
    if (solid < 0.02 || (dot_ && at == from)) {
        fragColor = plain;
        solid = 0.0;
    } else if (solid < 0.98) {
        vec4 best = fragColor;
        for (int i = 0; i < 9; i++) {
            vec4 c = texelFetch(iChannel0, clamp(at + ivec2(i % 3, i / 3) - 1, ivec2(0), ivec2(iResolution.xy) - 1), 0);
            if (c.a > best.a) best = c;
        }
        vec3 letter = best.rgb * solid / clamp((best.a - seeThrough) / (1.0 - seeThrough), 0.02, 1.0);
        fragColor.rgb = min(letter, vec3(solid)) + plain.rgb * (1.0 - solid);
    }
    if (!dot_) return;

    // Dots grow with brightness but always leave a gap.
    int wide = 1 + int(message.a / 0.4 * float(size - 1) * 0.999);
    ivec2 off = at - d * size - (size - 1 - wide) / 2;
    if (min(off.x, off.y) < 0 || max(off.x, off.y) >= wide) return;
    float room = 1.0 - solid, light = max(message.r, max(message.g, message.b));
    fragColor = vec4(min(fragColor.rgb + message.rgb * room, 1.0), max(fragColor.a, light * room));
}
