// The liquid profile's lens, for glass the compositor cannot draw (the session lock): HyprGlass
// 1.1.1's default refraction model, ported. docs/notes/desktop/lockscreen.md
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // the pane, in px
    float radius;     // its corner radius, in px
    float refraction; // HyprGlass refraction_strength: the rim bends by this x 50 px
    float spread;     // refraction_spread: 0 keeps the bend on the rim, 1 lets it reach the centre
    float edge;       // edge_thickness: the rim's width as a fraction of the pane's smaller side
    float fresnel;    // fresnel_strength: the rim's own glow
    float specular;   // specular_strength: the light pooled under the top rim
    vec4 tint;        // rgb, and in a the share of the tint over the glass
};
layout(binding = 1) uniform sampler2D source; // the backdrop under the pane, already blurred

float roundedBoxSdf(vec2 p, vec2 halfSize, float r) {
    vec2 q = abs(p) - (halfSize - r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float luma(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

void main() {
    vec2 px = qt_TexCoord0 * size;
    vec2 fromCentre = px - size * 0.5;
    float sdf = roundedBoxSdf(fromCentre, size * 0.5, radius);
    float bezel = max(edge * min(size.x, size.y), 1e-4);
    float prox = min(exp(sdf / bezel), 1.0); // 1 on the rim, falling off inward

    // The bend: toward the centre, strongest on the rim, the flat centre left for the text.
    float fall = prox;
    if (spread < 0.999) {
        float tail = 1.0 - smoothstep(1.5 * bezel, 3.0 * bezel, -sdf);
        fall = mix(prox * tail, prox, spread);
    }
    float len = length(fromCentre);
    vec2 dir = len > 0.1 ? -fromCentre / len : vec2(0.0);
    vec2 uv = qt_TexCoord0 + dir * fall * refraction * 50.0 / size;
    vec3 col = texture(source, clamp(uv, vec2(0.0), vec2(1.0))).rgb;

    // The dark theme's tone mapping, as the shell's glass: a little less color, bright areas dimmed.
    float blurredLum = luma(col);
    col = mix(vec3(blurredLum), col, 0.8);
    col *= 0.85 * (1.0 - 0.4 * smoothstep(0.25, 0.55, blurredLum));
    col = mix(vec3(0.5), col, 0.95);
    float l = luma(col);
    float sat = max(col.r, max(col.g, col.b)) - min(col.r, min(col.g, col.b));
    col = mix(vec3(l), col, 1.0 + 0.15 * sat);

    col = mix(col, tint.rgb, tint.a);

    // The rim catches the light: a glow all round, the top brighter, the foot in a faint shadow.
    float gy = qt_TexCoord0.y;
    col += vec3(prox * prox * fresnel * 0.15);
    col += vec3(1.0, 0.99, 0.97) * pow(max(1.0 - gy, 0.0), 2.0) * prox * prox * specular * 0.08;
    col *= 1.0 - pow(gy, 2.0) * prox * prox * 0.06;

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * qt_Opacity;
}
