extends CompositorEffect
# Counts the pixels of a finished picture that are no number, infinite, below zero or
# brighter than `limit`, before glow and tone mapping hide where they came from. With `bare`
# also those that are black, where a shader has left the ground without a colour.
const KEEP := 64
const CODE := """#version 450
layout(local_size_x=8,local_size_y=8) in;
layout(rgba16f,set=0,binding=0) uniform readonly image2D picture;
layout(set=0,binding=1,std430) buffer Found {uint lost,bright,most,count;uvec4 spots[];};
layout(push_constant) uniform Limit {float limit;uint keep;float least;};
void main(){
	ivec2 at=ivec2(gl_GlobalInvocationID.xy);
	if(any(greaterThanEqual(at,imageSize(picture))))return;
	vec3 c=imageLoad(picture,at).rgb;
	// Ask for the bits. A compiler may take for granted that every number is one.
	bool bad=any(greaterThanEqual(floatBitsToUint(c)&0x7fffffffu,uvec3(0x7f800000u)));
	float top=max(c.r,max(c.g,c.b)),low=min(c.r,min(c.g,c.b));
	if(!bad)atomicMax(most,floatBitsToUint(max(top,0.)));
	if(!bad && top<=limit && low>-.01 && top>least)return;
	if(bad)atomicAdd(lost,1u);
	else atomicAdd(bright,1u);
	uint slot=atomicAdd(count,1u);
	if(slot<keep)spots[slot]=uvec4(at,bad?1u:0u,floatBitsToUint(low<=-.01?low:top));
}"""
var limit := 40.
var bare := false
# Asked for before a frame is drawn, answered a few frames later under the same name.
var ask := ""
var answers := {}   # Name to [no numbers, too bright or below zero, brightest, [[pixel, is no number, value]…]]
var _pipe: RID
var _shader: RID
var _stores: Array[RID] = []


func _init():
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT


func _render_callback(_type: int, data: RenderData):
	if ask == "":
		return
	var rd := RenderingServer.get_rendering_device()
	if not _pipe.is_valid():
		var source := RDShaderSource.new()
		source.source_compute = CODE
		var built := rd.shader_compile_spirv_from_source(source)
		assert(built.compile_error_compute == "", built.compile_error_compute)
		_shader = rd.shader_create_from_spirv(built)
		_pipe = rd.compute_pipeline_create(_shader)
	var picture: RenderSceneBuffersRD = data.get_render_scene_buffers()
	var size := picture.get_internal_size()
	var store: RID = _stores.pop_back() if _stores else rd.storage_buffer_create(16 + 16 * KEEP)
	rd.buffer_clear(store, 0, 16 + 16 * KEEP)
	var look := RDUniform.new()
	look.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	look.add_id(picture.get_color_layer(0))
	var found := RDUniform.new()
	found.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	found.binding = 1
	found.add_id(store)
	var push := PackedByteArray()
	push.resize(12)
	push.encode_float(0, limit)
	push.encode_u32(4, KEEP)
	push.encode_float(8, 1e-3 if bare else -1.)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, _pipe)
	rd.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(_shader, 0, [look, found]), 0)
	rd.compute_list_set_push_constant(list, push, push.size())
	rd.compute_list_dispatch(list, (size.x + 7) / 8, (size.y + 7) / 8, 1)
	rd.compute_list_end()
	rd.buffer_get_data_async(store, _read.bind(ask, store))
	ask = ""


func _read(raw: PackedByteArray, name: String, store: RID):
	_stores.append(store)
	var spots := []
	for i in mini(KEEP, raw.decode_u32(12)):
		var at := 16 + 16 * i
		spots.append([Vector2i(raw.decode_u32(at), raw.decode_u32(at + 4)), raw.decode_u32(at + 8) == 1, raw.decode_float(at + 12)])
	answers[name] = [raw.decode_u32(0), raw.decode_u32(4), raw.decode_float(8), spots]
