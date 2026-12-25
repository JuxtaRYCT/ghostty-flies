// Moving scenery, step 2 of 2: paints the dots that scene.glsl worked out.
const float DOTS_PER_LINE = 4.5;  // same as in scene.glsl

// Each dot has one pixel that carries its color from scene.glsl to dots.glsl.
// Four dots keep theirs together where they meet, which graphics cards like.
ivec2 carrier(ivec2 d, int size) { return d * size + (1 - (d & 1)) * (size - 1); }

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    ivec2 at = ivec2(fragCoord);
    fragColor = texelFetch(iChannel0, at, 0);
    float scene = floor(iPalette[16].b * 255.0 + 0.5);
    if (iPalette[16].r > 0.002 || scene < 1.0 || scene > 12.0) return;

    float line = iCurrentCursor.w > 4.0 ? iCurrentCursor.w : 34.0;
    int size = int(max(3.0, floor(line / DOTS_PER_LINE + 0.5)));
    ivec2 d = at / size, from = carrier(d, size);
    vec4 message = texelFetch(iChannel0, from, 0);
    if (message.a > 0.5) return;                    // text sits on this dot
    if (at == from) fragColor = texelFetch(iChannel0, at + 2 * (d & 1) - 1, 0); // put a normal pixel back

    vec2 off = abs(fragCoord - (vec2(d) + 0.5) * float(size)) * 2.0 / float(size);
    if (max(off.x, off.y) > (message.a > 0.1 ? 0.88 : 0.36)) return;
    float light = max(message.r, max(message.g, message.b));
    // Solid pixels (text) keep their color; see-through ones let the dot shine.
    float room = clamp((1.0 - fragColor.a) / 0.15, 0.0, 1.0);
    if (fragColor.a > 0.99) room = 1.0 - smoothstep(0.05, 0.3, distance(fragColor.rgb, iBackgroundColor));
    fragColor = vec4(min(fragColor.rgb + message.rgb * room, 1.0), max(fragColor.a, light * room));
}
