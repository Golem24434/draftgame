shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform float fade : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	float height = 1.0 - UV.y;
	float ridges = cos(UV.x * TAU * 7.0 + sin(height * 11.0 - TIME * 9.0) * 1.8);
	float tongues = smoothstep(-0.4, 0.9, ridges + sin(height * 20.0 - TIME * 18.0) * 0.35);
	float tip = 1.0 - smoothstep(0.38, 1.0, height + ridges * 0.12);
	ALBEDO = mix(vec3(1.0, 0.19, 0.045), vec3(1.0, 0.82, 0.26), tongues * (1.0 - height * 0.62));
	ALPHA = fade * tip * (0.20 + tongues * 0.53);
}
