// MapLibre Raster vertex shader.
// Vertex data is expanded to float2 tile pos + float2 texture pos.
#version 460 core
#ifdef MLN_GLOBE
#include "globe.glsl"
#endif

layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec2 a_texture_pos;

layout(binding = 0) uniform RasterDrawableUBO {
    mat4 matrix;
} drawable;

#include "raster_props.glsl"

out vec2 v_pos0;

void main() {
#ifdef MLN_GLOBE
    gl_Position = globe_tile(a_pos, drawable.matrix);
#else
    gl_Position = drawable.matrix * vec4(a_pos, 0.0, 1.0);
#endif

    // Texture coordinates are stored scaled by 8192 (same as tile EXTENT)
    v_pos0 = (((a_texture_pos / 8192.0) - 0.5) / props.buffer_scale) + 0.5;
}
