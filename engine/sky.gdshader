shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform vec4 horizon : source_color;
uniform vec4 zenith : source_color;
uniform vec4 cloud_color : source_color;
uniform vec3 sun_direction;
uniform float cloud_time;
uniform float daylight;

float hash_cell(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

varying vec2 clip_xy;

void vertex() {
	clip_xy = VERTEX.xy;
	POSITION = vec4(clip_xy, CLIP_SPACE_FAR + 0.00001, 1.0);
}

void fragment() {
	vec4 view_direction = INV_PROJECTION_MATRIX * vec4(clip_xy, 1.0, 1.0);
	vec3 d = normalize(mat3(INV_VIEW_MATRIX) * view_direction.xyz);
	float height = max(0.0, d.y);
	vec3 sky_color = mix(horizon.rgb, zenith.rgb, smoothstep(0.0, 0.78, height));
	float sun = smoothstep(0.9988, 0.9994, dot(d, sun_direction));
	float moon = smoothstep(0.9990, 0.9995, dot(d, -sun_direction));
	sky_color += sun * vec3(1.0, 0.76, 0.42) + moon * vec3(0.56, 0.66, 0.84);
	if (height > 0.10) {
		vec2 p = (d.xz / (0.25 + height) + vec2(cloud_time, cloud_time * 0.3)) * 9.0;
		float clouds = hash_cell(floor(p * 0.42)) * 0.70 + hash_cell(floor(p)) * 0.30;
		float cover = smoothstep(0.57, 0.72, clouds) * smoothstep(0.10, 0.30, height);
		sky_color = mix(sky_color, cloud_color.rgb, cover * (0.38 + 0.31 * daylight));
	}
	ALBEDO = sky_color;
}
