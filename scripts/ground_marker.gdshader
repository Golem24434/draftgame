shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float ground_gap = 0.0;

void fragment() {
	float radius = length((UV - vec2(0.5)) * 2.0);
	float airborne = smoothstep(0.08, 0.40, ground_gap);
	float range_fade = 1.0 - smoothstep(2.9, 4.0, ground_gap);
	float shadow = (1.0 - smoothstep(0.14, 0.74, radius)) * mix(0.54, 0.38, airborne);
	float edge = abs(radius - 0.68);
	float ring = (1.0 - smoothstep(0.025, 0.080, edge)) * airborne * 0.72;
	ALBEDO = mix(vec3(0.025, 0.032, 0.055), vec3(0.53, 0.80, 0.91), ring / max(0.001, ring + shadow));
	ALPHA = (ring + shadow * (1.0 - ring)) * range_fade;
}
