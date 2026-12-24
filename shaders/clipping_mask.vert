// Projected MapLibre tile quad used to populate the stencil attachment.
#version 460 core
#ifdef MLN_GLOBE
#include "globe.glsl"
#endif

layout(location = 0) in vec2 a_pos;

layout(binding = 0) uniform ClippingMaskDrawableUBO {
    mat4 matrix;
} drawable;

void main() {
#ifdef MLN_GLOBE
    gl_Position = globe_tile(a_pos, drawable.matrix);
#else
    gl_Position = drawable.matrix * vec4(a_pos, 0.0, 1.0);
#endif
}
