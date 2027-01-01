shader_type spatial;
render_mode specular_disabled, shadows_disabled;

uniform sampler2D wall_texture : source_color, hint_default_white, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(1.0);
uniform bool unlit = false;
uniform float opacity : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	// Screen-space coverage keeps the wall in the opaque pass at any fade level.
	if (opacity < 1.0) {
		float threshold = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		if (threshold >= opacity) {
			discard;
		}
	}
	vec3 color = texture(wall_texture, UV).rgb * tint.rgb;
	ALBEDO = unlit ? vec3(0.0) : color;
	EMISSION = unlit ? color : vec3(0.0);
	ROUGHNESS = 1.0;
}
