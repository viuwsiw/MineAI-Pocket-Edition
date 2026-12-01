uniform sampler2D atlas : source_color, filter_nearest, repeat_disable;
uniform vec3 sun_direction;
uniform vec4 fog_color : source_color;
uniform float daylight;
uniform float fog_start;
uniform float fog_end;
uniform float tile_count;

vec4 voxel_color(vec2 face_uv, float tile, vec3 illumination, vec3 normal_world) {
	vec2 texel = floor(fract(face_uv) * 16.0) + vec2(0.5);
	vec2 atlas_uv = (texel + vec2(tile * 16.0, 0.0)) / vec2(16.0 * tile_count, 16.0);
	vec4 sample_color = texture(atlas, atlas_uv);
	float sky = illumination.r * (0.11 + 0.89 * daylight);
	float diffuse = 0.72 + 0.28 * max(0.0, dot(normal_world, sun_direction));
	vec3 natural = vec3(0.85, 0.92, 1.0) * sky * diffuse;
	vec3 artificial = vec3(1.0, 0.62, 0.29) * illumination.g;
	vec3 intensity = (vec3(0.045) + max(natural, artificial)) * illumination.b;
	return vec4(sample_color.rgb * intensity, sample_color.a);
}

float visibility_at(vec3 view_position) {
	return 1.0 - smoothstep(fog_start, fog_end, length(view_position));
}
