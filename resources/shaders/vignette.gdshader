shader_type canvas_item;

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(0.72, 0.09, 0.09, 1.0);

void fragment() {
	float edge = smoothstep(0.32, 0.78, distance(UV, vec2(0.5)));
	COLOR = vec4(tint.rgb, edge * strength);
}
