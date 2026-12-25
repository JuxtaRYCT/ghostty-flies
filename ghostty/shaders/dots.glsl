// Moving scenery, step 2 of 2: takes a picture or film out from behind the text
// and paints the dots that step 1 (pictures, drawn or film.glsl) worked out.
//
// The scene number in terminal color 16 says which one it was: 1 to 63 a
// picture, 64 to 127 drawn, 128 a film.
const float PICTURE_DOTS = 9.0, DRAWN_DOTS = 6.0; // dots per line of text, as in step 1
const int FILM_WIDTH = 760;                       // dots, always 4 pixels wide

int size;     // of a dot with its gap
int shift;    // where the first dot starts
bool encoded; // drawn scenes: text on a messenger pixel has its transparency halved

// Each dot has one pixel that carries its color from step 1 to here. Four dots
// keep theirs together where they meet, which graphics cards like.
ivec2 dotAt(ivec2 at) { return ivec2(at.x - shift, at.y) / size; }
ivec2 carrier(ivec2 d) { return d * size + (1 - (d & 1)) * (size - 1) + ivec2(shift, 0); }

vec4 pixel(ivec2 at) {
    vec4 c = texelFetch(iChannel0, at, 0);
    if (encoded && c.a >= 0.5 && at == carrier(dotAt(at))) c.a = c.a * 2.0 - 1.0;
    return c;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    ivec2 at = ivec2(fragCoord);
    fragColor = texelFetch(iChannel0, at, 0);
    float scene = floor(iPalette[16].b * 255.0 + 0.5);
    if (iPalette[16].r > 0.002 || scene < 1.0 || scene > 128.0) return;
    bool film = scene == 128.0;
    encoded = scene >= 64.0 && !film;

    float line = iCurrentCursor.w > 4.0 ? iCurrentCursor.w : 34.0;
    size = film ? 4 : int(max(3.0, floor(line / (encoded ? DRAWN_DOTS : PICTURE_DOTS) + 0.5)));
    shift = film ? (((int(iResolution.x) - FILM_WIDTH * 4) >> 1) & 7) - 8 : 0;
    // The padding is always empty; this pixel of it never carries a message.
    float seeThrough = texelFetch(iChannel0, ivec2((shift & 7) + 1, int(iResolution.y) - 2), 0).a;
    if (seeThrough > 0.99 || (seeThrough < 0.05 && !encoded)) return;

    ivec2 d = dotAt(at), from = carrier(d);
    vec4 message = texelFetch(iChannel0, from, 0);
    bool dot_ = message.a < 0.5; // otherwise text sits on it
    if (at == from) fragColor = pixel(at);

    // Behind the text goes the plain background. The soft edges of letters have
    // a little of the picture mixed in, so those are mixed again: the color of
    // the most solid pixel next to them over the plain background.
    vec4 plain = vec4(iBackgroundColor * seeThrough, seeThrough);
    float solid = clamp((fragColor.a - seeThrough) / (1.0 - seeThrough), 0.0, 1.0);
    if (solid < 0.02 || (dot_ && at == from)) {
        fragColor = plain;
        solid = 0.0;
    } else if (solid < 0.98 && !encoded) {
        vec4 best = fragColor;
        for (int i = 0; i < 9; i++) {
            vec4 c = pixel(clamp(at + ivec2(i % 3, i / 3) - 1, ivec2(0), ivec2(iResolution.xy) - 1));
            if (c.a > best.a) best = c;
        }
        vec3 letter = best.rgb * solid / clamp((best.a - seeThrough) / (1.0 - seeThrough), 0.02, 1.0);
        fragColor.rgb = min(letter, vec3(solid)) + plain.rgb * (1.0 - solid);
    }
    if (!dot_) return;

    // Dots grow with brightness but always leave a gap.
    int wide = 1 + int(message.a / 0.4 * float(size - 1) * 0.999);
    ivec2 off = at - d * size - ivec2(shift, 0) - (size - 1 - wide) / 2;
    if (min(off.x, off.y) < 0 || max(off.x, off.y) >= wide) return;
    float room = 1.0 - solid, light = max(message.r, max(message.g, message.b));
    fragColor = vec4(min(fragColor.rgb + message.rgb * room, 1.0), max(fragColor.a, light * room));
}
