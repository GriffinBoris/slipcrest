shader_type spatial;
render_mode depth_draw_never, blend_mix, cull_disabled;
#define STANDING_WATER
#define WATER_HALF_GRID 86.
#include "res://shaders/coastal_water.gdshaderinc"
