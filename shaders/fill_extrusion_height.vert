#version 460 core
#ifdef MLN_GLOBE
#include "globe.glsl"
#endif
#define UNIFORM_EXTRUSION_COLOR
#include "fill_extrusion_dd.glsl"
