shader_type canvas_item;
// Black outside a circle, fine cross hairs inside it.
uniform vec4 frame_color : source_color = vec4(0.03, 0.03, 0.035, 1.0);
uniform float radius = 0.44;

void fragment() {
	vec2 size = 1.0 / fwidth(UV);
	vec2 point = (UV - 0.5) * vec2(size.x / size.y, 1.0);
	float distance_out = length(point);
	float pixel = 1.0 / size.y;
	float outside = smoothstep(radius - 0.02, radius, distance_out);
	float gap = step(0.012, distance_out);
	float hair = max(step(abs(point.x), pixel), step(abs(point.y), pixel)) * gap;
	float post = max(step(abs(point.x), pixel * 3.0), step(abs(point.y), pixel * 3.0)) * step(radius * 0.5, distance_out);
	float dot_mark = 1.0 - step(pixel * 1.6, distance_out);
	COLOR = vec4(mix(frame_color.rgb, vec3(0.85, 0.25, 0.1), dot_mark), max(max(outside, max(hair, post) * 0.85), dot_mark));
}
