shader_type spatial;
render_mode depth_draw_always, blend_mix, cull_back, world_vertex_coords;
#define WATER_OPTICS
#define BREAKER
#include "res://shaders/coastal_water.gdshaderinc"
