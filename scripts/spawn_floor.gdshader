shader_type spatial;
render_mode specular_disabled, shadows_disabled;

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float band(float distance, float width, float feather) {
	return 1.0 - smoothstep(width, width + feather, distance);
}

void fragment() {
	vec2 local = abs(UV - vec2(0.5));
	float bevel = max(max(local.x, local.y), (local.x + local.y + 0.11) * 0.5);
	float aa = max(fwidth(bevel), 0.003);
	float plate = band(bevel, 0.475, aa);
	float trim = band(abs(bevel - 0.441), 0.005, aa) * plate;
	float inlay = band(abs(local.x - 0.34), 0.007, aa) * band(local.y, 0.17, aa);
	float dark = mod(floor(world_position.x * 0.5) + floor(world_position.z * 0.5), 2.0);
	vec3 metal = mix(vec3(0.20, 0.27, 0.35), vec3(0.23, 0.30, 0.39), dark);
	ALBEDO = mix(vec3(0.075, 0.11, 0.16), metal, plate) + trim * vec3(0.065, 0.09, 0.12);
	float stripe = band(abs(abs(world_position.x) - 2.25), 0.021, 0.018);
	float dash = smoothstep(0.20, 0.25, fract(world_position.z * 0.5)) * (1.0 - smoothstep(0.74, 0.80, fract(world_position.z * 0.5)));
	EMISSION = vec3(0.07, 0.39, 0.49) * (stripe * dash + inlay * 0.21);
	ROUGHNESS = 0.89;
}
