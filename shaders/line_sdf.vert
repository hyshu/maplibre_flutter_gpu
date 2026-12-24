// MapLibre LineSDF vertex shader. Dart expands packed LineLayoutVertex fields.
#version 460 core
#ifdef MLN_GLOBE
#include "globe.glsl"
#endif

#define scale 0.015873016
#define LINE_DISTANCE_SCALE 2.0

layout(location = 0) in vec2 a_pos_normal;
layout(location = 1) in vec4 a_data;

layout(binding = 0) uniform LineSDFDrawableUBO {
    mat4 u_matrix;
    vec2 u_patternscale_a;
    vec2 u_patternscale_b;
    float u_tex_y_a;
    float u_tex_y_b;
    float u_ratio;
    float u_color_t;
    float u_blur_t;
    float u_opacity_t;
    float u_gapwidth_t;
    float u_offset_t;
    float u_width_t;
    float u_floorwidth_t;
    float u_device_pixel_ratio;
    float drawable_pad2;
};

layout(binding = 1) uniform LineEvaluatedPropsUBO {
    vec4 u_color;
    float u_blur;
    float u_opacity;
    float u_gapwidth;
    float u_offset;
    float u_width;
    float u_floorwidth;
    float props_pad1, props_pad2;
};

layout(binding = 3) uniform MapGlobalUBO {
    vec2 u_units_to_pixels;
    vec2 u_world_size;
};

out vec2 v_normal;
out vec2 v_width2;
out vec2 v_tex_a;
out vec2 v_tex_b;
out float v_gamma_scale;
out float v_dpr;

#ifdef MLN_GLOBE
out float v_globe_tile_x;
#endif
#ifdef MLN_LINE_GRADIENT
out float v_lineprogress;
#endif
void main() {
    float dpr = max(u_device_pixel_ratio, 0.000001);
    float ANTIALIASING = 1.0 / dpr / 2.0;

    vec2 a_extrude = a_data.xy - 128.0;
    float a_direction = mod(a_data.z, 4.0) - 1.0;
    float a_linesofar = (floor(a_data.z / 4.0) + a_data.w * 64.0) * LINE_DISTANCE_SCALE;

    vec2 pos = floor(a_pos_normal * 0.5);
    vec2 normal = a_pos_normal - 2.0 * pos;
    normal.y = normal.y * 2.0 - 1.0;
    v_normal = normal;

    float gapwidth = u_gapwidth / 2.0;
    float halfwidth = u_width / 2.0;
    float offset = -1.0 * u_offset;
    float floorwidth = max(u_floorwidth, 0.01);

    float inset = gapwidth + (gapwidth > 0.0 ? ANTIALIASING : 0.0);
    float outset = gapwidth + halfwidth * (gapwidth > 0.0 ? 2.0 : 1.0) +
                   (halfwidth == 0.0 ? 0.0 : ANTIALIASING);
    vec2 dist = outset * a_extrude * scale;

    float u = 0.5 * a_direction;
    float t = 1.0 - abs(u);
    vec2 offset2 = offset * a_extrude * scale * normal.y * mat2(t, -u, u, t);

#ifdef MLN_GLOBE
    float thickness = globe_line_thickness(pos.y);
    vec2 end_pos = pos + (offset2 + dist) / u_ratio * thickness;
    vec2 base_pos = pos + offset2 / u_ratio * thickness;
    gl_Position = globe_clip(end_pos, globe_sphere(end_pos, 0.0));
    vec4 projected_extrude = gl_Position - globe_clip(base_pos, globe_sphere(base_pos, 0.0));
    v_globe_tile_x = globe.tile_mercator_coords.z * 8192.0 >= 1.0 ? end_pos.x : 0.0;
#else
    vec4 projected_extrude = u_matrix * vec4(dist / u_ratio, 0.0, 0.0);
    gl_Position = u_matrix * vec4(pos + offset2 / u_ratio, 0.0, 1.0) + projected_extrude;
#endif

    float extrude_length_without_perspective = length(dist);
    float extrude_length_with_perspective =
        length(projected_extrude.xy / gl_Position.w * u_units_to_pixels);
    v_gamma_scale = extrude_length_without_perspective /
                    extrude_length_with_perspective;
    v_dpr = dpr;

    v_tex_a = vec2(a_linesofar * u_patternscale_a.x / floorwidth,
                   normal.y * u_patternscale_a.y + u_tex_y_a);
    v_tex_b = vec2(a_linesofar * u_patternscale_b.x / floorwidth,
                   normal.y * u_patternscale_b.y + u_tex_y_b);
#ifdef MLN_LINE_GRADIENT
    v_lineprogress = a_linesofar / 32767.0;
#endif
    v_width2 = vec2(outset, inset);
}
