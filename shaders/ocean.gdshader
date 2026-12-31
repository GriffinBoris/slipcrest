shader_type spatial;
render_mode depth_draw_always, blend_mix, cull_disabled;
#define WATER_OPTICS
#define WATER_HALF_GRID 144.
#include "res://shaders/coastal_water.gdshaderinc"
