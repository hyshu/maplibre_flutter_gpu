#version 460 core
#include "globe.glsl"

layout(location = 0) in vec2 a_pos;

void main() {
    gl_Position = globe_extrusion(a_pos, 0.0, globe.fallback_matrix);
}
