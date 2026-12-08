#include "raster_props.glsl"

vec4 rasterColor(vec4 color) {
    if (color.a > 0.0) {
        color.rgb /= color.a; // unpremultiply
    }
    color.a *= props.opacity;
    vec3 rgb = color.rgb;

    // spin (hue rotate)
    rgb = vec3(
        dot(rgb, props.spin_weights.xyz),
        dot(rgb, props.spin_weights.zxy),
        dot(rgb, props.spin_weights.yzx));

    // saturation
    float average = (color.r + color.g + color.b) / 3.0;
    rgb += (average - rgb) * props.saturation_factor;

    // contrast
    rgb = (rgb - 0.5) * props.contrast_factor + 0.5;

    // brightness
    vec3 high_vec = vec3(props.brightness_low);
    vec3 low_vec = vec3(props.brightness_high);

    return vec4(mix(high_vec, low_vec, rgb) * color.a, color.a);
}
