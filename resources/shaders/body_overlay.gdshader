shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled;
// Lies over a character: the colour of its team or of an effect, with a bright outline for teams,
// and a flash when it is hit.

uniform vec4 tint : source_color = vec4(0.0);
// The outline. Transparent without a team.
uniform vec4 rim : source_color = vec4(0.0);
uniform vec4 flash : source_color = vec4(0.0);

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float edge = smoothstep(0.35, 0.85, 1.0 - facing) * rim.a;
	// Folds stay visible under the colour.
	vec3 fill = tint.rgb * (0.7 + 0.4 * facing);
	vec4 color = vec4(mix(fill, rim.rgb * 1.25, edge), max(tint.a, edge));
	ALBEDO = mix(color.rgb, flash.rgb, flash.a);
	ALPHA = max(color.a, flash.a);
}
