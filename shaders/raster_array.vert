#version 460 core

layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec2 a_texture_pos;

layout(location = 2) in vec4 a_matrix0;
layout(location = 3) in vec4 a_matrix1;
layout(location = 4) in vec4 a_matrix2;
layout(location = 5) in vec4 a_matrix3;
layout(location = 6) in float a_slice;

#include "raster_props.glsl"

out vec2 v_pos0;
flat out float v_slice;

void main() {
    v_slice = a_slice;
    gl_Position = mat4(a_matrix0, a_matrix1, a_matrix2, a_matrix3) * vec4(a_pos, 0.0, 1.0);

    // Texture coordinates are stored scaled by 8192 (same as tile EXTENT)
    v_pos0 = (((a_texture_pos / 8192.0) - 0.5) / props.buffer_scale) + 0.5;
}
