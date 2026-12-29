// MapLibre's projection transforms tile coordinates into clip space. The
// fallback matrix keeps the transition continuous at street-level zooms.
layout(binding = 5) uniform ProjectionUBO {
    mat4 matrix;
    mat4 fallback_matrix;
    vec4 tile_mercator_coords;
    vec4 clipping_plane;
    float transition;
    float padding;
    vec2 translate;
} globe;

const float globe_pi = 3.141592653589793;

bool globe_pole(float y) {
    return y < -32767.5 || y > 32766.5;
}

vec3 globe_sphere(vec2 pos, float raw_y) {
    if (globe_pole(raw_y)) return vec3(0.0, -sign(raw_y), 0.0);
    vec2 merc = globe.tile_mercator_coords.xy + globe.tile_mercator_coords.zw * (pos + globe.translate);
    float longitude = merc.x * globe_pi * 2.0 + globe_pi;
    float t = exp(globe_pi - merc.y * globe_pi * 2.0);
    float d = t * t + 1.0;
    return vec3(sin(longitude) * 2.0 * t, t * t - 1.0, cos(longitude) * 2.0 * t) / d;
}

vec4 globe_clip(vec2 pos, vec3 sphere, mat4 fallback) {
    vec4 projected = globe.matrix * vec4(sphere, 1.0);
    // The depth clip removes geometry beyond the horizon even without depth testing.
    projected.z = (1.0 - dot(vec4(sphere, 1.0), globe.clipping_plane)) * projected.w;
    if (globe.transition > 0.999) return projected;
    if (globe_pole(pos.y)) {
        projected.z = mix(projected.z, 100.0, pow(max((1.0 - globe.transition) / 0.02, 0.0), 8.0));
        return projected;
    }
    vec4 planar = fallback * vec4(pos, 0.0, 1.0);
    projected.xyw = mix(planar.xyw, projected.xyw, globe.transition);
    projected.z *= clamp((globe.transition - 0.2) / 0.8, 0.0, 1.0);
    return projected;
}

vec4 globe_clip(vec2 pos, vec3 sphere) {
    return globe_clip(pos, sphere, globe.fallback_matrix);
}

vec4 globe_tile(vec2 pos, mat4 fallback) {
    return globe_clip(pos, globe_sphere(pos, pos.y), fallback);
}

vec4 globe_extrusion(vec2 pos, float elevation, mat4 fallback) {
    vec3 point = globe_sphere(pos, pos.y) * (1.0 + elevation / 6371008.8);
    vec4 projected = globe.matrix * vec4(point, 1.0);
    if (globe.transition > 0.999) return projected;
    return mix(fallback * vec4(pos, elevation, 1.0), projected, globe.transition);
}

vec4 globe_corner(vec2 center, vec2 corner, vec2 angle) {
    vec3 p = globe_sphere(center, 0.0);
    vec3 right = normalize(vec3(p.z, 0.0, -p.x));
    vec3 down = normalize(cross(right, p));
    vec2 delta = tan(angle);
    return globe_clip(corner, normalize(p + right * delta.x + down * delta.y));
}

float globe_line_thickness(float y) {
    float merc_y = globe.tile_mercator_coords.y + globe.tile_mercator_coords.w * y;
    float t = exp(globe_pi - merc_y * globe_pi * 2.0);
    float thickness = (t * t + 1.0) / (2.0 * t);
    return globe.transition < 0.999 ? mix(1.0, thickness, globe.transition) : thickness;
}
