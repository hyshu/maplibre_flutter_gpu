#version 460 core
#ifdef MLN_GLOBE
#include "globe.glsl"
#endif

layout(location = 0) in vec4 a_pos_texture;
layout(location = 0) out vec2 v_pos;

layout(binding = 0) uniform ColorReliefDrawableUBO {
    mat4 matrix;
} drawable;

layout(binding = 2) uniform ColorReliefTilePropsUBO {
    vec4 unpack;
    vec2 dimension;
    int ramp_size;
    float padding;
} tile;

void main() {
    vec2 pos = a_pos_texture.xy;
#ifdef MLN_GLOBE
    gl_Position = globe_tile(pos, drawable.matrix);
#else
    gl_Position = drawable.matrix * vec4(pos, 0.0, 1.0);
#endif
    // Each elevation tile has a one-texel border shared with its neighbors.
    v_pos = (a_pos_texture.zw / 8192.0 * (tile.dimension - 2.0) + 1.0) / tile.dimension;
    if (pos.y < -32767.5) v_pos.y = 0.0;
    if (pos.y > 32766.5) v_pos.y = 1.0;
}
