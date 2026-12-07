#version 460 core

layout(location = 0) out vec4 frag_color;

#include "raster_color.glsl"

uniform sampler2DArray u_image;
in vec2 v_pos0;
flat in float v_slice;

void main() {
    frag_color = rasterColor(texture(u_image, vec3(v_pos0, v_slice)));
}
