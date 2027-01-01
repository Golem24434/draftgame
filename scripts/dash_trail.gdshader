shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled;

uniform float opacity : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.4);
	ALBEDO = mix(vec3(0.035, 0.075, 0.13), vec3(0.31, 0.79, 0.94), rim);
	ALPHA = mix(0.60, 0.88, rim) * opacity;
}
