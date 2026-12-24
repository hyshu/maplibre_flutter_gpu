// Adapted from MapLibre Native atmosphere under the BSD 2-Clause license.
#version 460 core

layout(location = 0) in vec2 a_pos;

layout(binding = 0) uniform AtmospherePropsUBO {
    mat4 inv_projection;
    vec4 globe;
    vec4 sun_position;
} atmosphere;

out vec3 v_view_direction;

void main() {
    v_view_direction = (atmosphere.inv_projection * vec4(a_pos, 0.0, 1.0)).xyz;
    gl_Position = vec4(a_pos, 0.5, 1.0);
}
