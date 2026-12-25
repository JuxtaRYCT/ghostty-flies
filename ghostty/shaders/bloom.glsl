// Soft bloom: bright pixels bleed a little light into their neighbours.
const float STRENGTH = 0.18;  // raise for more neon, lower for calmer text
const float RADIUS = 1.8;     // pixel spacing of the sample spiral
const float THRESHOLD = 0.2;  // ignore anything darker than this
const int SAMPLES = 12;       // kept low so it stays cheap
const float GOLDEN_ANGLE = 2.39996323;

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = fragCoord / iResolution.xy;
    vec4 glow = vec4(0.0);
    float total = 0.0;

    for (int i = 0; i < SAMPLES; i++) {
        float r = sqrt(float(i) + 1.0);
        float angle = float(i) * GOLDEN_ANGLE;
        vec2 offset = vec2(cos(angle), sin(angle)) * r * RADIUS;
        vec4 c = texture(iChannel0, uv + offset / iResolution.xy);
        float l = dot(c.rgb, vec3(0.299, 0.587, 0.114));
        float weight = 1.0 / r;
        glow += c * l * step(THRESHOLD, l) * weight;
        total += weight;
    }

    fragColor = min(texture(iChannel0, uv) + glow / total * STRENGTH, vec4(1.0));
}
