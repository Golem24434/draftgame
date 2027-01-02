shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform bool impact = false;

void fragment() {
	vec2 point = UV * 2.0 - 1.0;
	float distance_from_center = length(point);
	float angle = atan(point.y, point.x);
	float edge = 1.0 - smoothstep(0.94, 1.0, distance_from_center);
	float opacity;
	if (impact) {
		float radius = mix(0.12, 0.94, progress);
		float wave = 1.0 - smoothstep(0.02, 0.11, abs(distance_from_center - radius));
		float glow = (1.0 - smoothstep(radius - 0.22, radius, distance_from_center)) * 0.28;
		opacity = edge * (wave + glow) * (1.0 - smoothstep(0.4, 1.0, progress));
	} else {
		float rim = smoothstep(0.85, 0.94, distance_from_center);
		float charge = 1.0 - smoothstep(progress - 0.06, progress, distance_from_center);
		float marks = step(0.45, cos(angle * 16.0)) * smoothstep(0.72, 0.80, distance_from_center);
		opacity = edge * (0.12 + 0.65 * rim + 0.16 * marks + 0.20 * charge);
	}
	ALBEDO = tint.rgb;
	ALPHA = clamp(opacity, 0.0, 1.0);
}
