#version 460 core

layout(location = 0) in vec2 v_pos;
layout(location = 0) out vec4 frag_color;

layout(binding = 1) uniform ColorReliefEvaluatedPropsUBO {
    float opacity;
    float pad1;
    float pad2;
    float pad3;
} props;

layout(binding = 2) uniform ColorReliefTilePropsUBO {
    vec4 unpack;
    vec2 dimension;
    int ramp_size;
    float padding;
} tile;

uniform sampler2D u_image;
uniform sampler2D u_color_ramp;

// The second row stores little-endian float32 elevations in RGBA8 texels.
float elevation(int index) {
    uvec4 bytes = uvec4(round(texelFetch(u_color_ramp, ivec2(index, 1), 0) * 255.0));
    return uintBitsToFloat(bytes.r | (bytes.g << 8u) | (bytes.b << 16u) | (bytes.a << 24u));
}

void main() {
    vec3 data = texture(u_image, v_pos).rgb * 255.0;
    float height = dot(vec4(data, -1.0), tile.unpack);
    int left = 0;
    int right = tile.ramp_size - 1;
    while (right - left > 1) {
        int mid = (left + right) / 2;
        if (height < elevation(mid)) right = mid;
        else left = mid;
    }
    float low = elevation(left);
    float span = elevation(right) - low;
    float t = abs(span) < 0.0001 ? 0.0 : clamp((height - low) / span, 0.0, 1.0);
    vec4 a = texelFetch(u_color_ramp, ivec2(left, 0), 0);
    vec4 b = texelFetch(u_color_ramp, ivec2(right, 0), 0);
    frag_color = mix(a, b, t) * props.opacity;
}
