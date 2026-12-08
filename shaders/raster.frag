// MapLibre Raster fragment shader for raster-* paint properties (opacity,
// hue-rotate via spin weights, saturation, contrast, brightness).
// The drawable path binds the same texture to image0/image1, so the
// parent-tile crossfade branch is omitted (it would mix identical colors).
#version 460 core

layout(location = 0) out vec4 frag_color;

#include "raster_color.glsl"

uniform sampler2D u_image;
in vec2 v_pos0;

void main() {
    frag_color = rasterColor(texture(u_image, v_pos0));
}
