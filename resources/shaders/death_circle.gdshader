shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, blend_mix;

uniform vec4 color : source_color = vec4(1.0, 0.32, 0.12, 1.0);

varying float height;
varying float around;

void vertex() {
	// The wall is 36 m high and stands on the ground.
	height = VERTEX.y + 18.0;
	around = UV.x;
}

void fragment() {
	// Densest at the ground, with slanted bands that run round the wall.
	float up = clamp(height / 16.0, 0.0, 1.0);
	float bands = smoothstep(0.35, 0.65, fract(around * 60.0 + up * 6.0 - TIME * 0.35));
	ALBEDO = color.rgb;
	ALPHA = (1.0 - up) * mix(0.35, 0.7, bands);
}
