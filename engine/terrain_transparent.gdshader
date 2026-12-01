shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, shadows_disabled;

#include "res://engine/terrain_lighting.gdshaderinc"

varying vec3 world_normal;

void vertex() {
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec4 surface = voxel_color(UV, UV2.x, COLOR.rgb, world_normal);
	float visibility = visibility_at(VERTEX);
	ALBEDO = mix(fog_color.rgb, surface.rgb, visibility);
	ALPHA = surface.a * (UV2.x < 8.0 ? 0.66 : 1.0) * visibility;
}
