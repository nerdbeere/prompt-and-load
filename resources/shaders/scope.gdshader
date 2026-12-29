shader_type canvas_item;
// The view through a scope: black around the picture, and in it the marks of each kind of scope.

// 0 duplex, 1 mil dots, 2 combat, 3 toy, 4 digital
uniform int view = 0;
uniform vec4 frame_color : source_color = vec4(0.03, 0.03, 0.035, 1.0);

const vec3 INK = vec3(0.03, 0.03, 0.035);
const vec3 LIT = vec3(0.62, 1.0, 0.3);

float line(float distance_to_it, float half_width, float pixel) {
	return 1.0 - smoothstep(half_width - pixel * 0.5, half_width + pixel * 0.5, abs(distance_to_it));
}

void fragment() {
	vec2 size = 1.0 / fwidth(UV);
	vec2 point = (UV - 0.5) * vec2(size.x / size.y, 1.0);
	float pixel = 1.0 / size.y;
	float distance_out = length(point);
	vec2 away = abs(point);
	vec3 color = INK;
	float mark = 0.0;
	float outside;
	vec4 tint = vec4(0.0);

	if (view == 0) {
		outside = smoothstep(0.42, 0.44, distance_out);
		float gap = step(0.012, distance_out);
		mark = max(line(point.x, pixel, pixel), line(point.y, pixel, pixel)) * gap;
		mark = max(mark, max(line(point.x, pixel * 3.0, pixel), line(point.y, pixel * 3.0, pixel)) * step(0.2, distance_out)) * 0.85;
	} else if (view == 1) {
		outside = smoothstep(0.43, 0.45, distance_out);
		mark = max(line(point.x, pixel * 0.7, pixel), line(point.y, pixel * 0.7, pixel)) * step(0.01, distance_out) * 0.8;
		vec2 step_away = abs(fract(point / 0.05 + 0.5) - 0.5) * 0.05;
		float dots = max(1.0 - smoothstep(0.003, 0.004, length(vec2(point.x, step_away.y))), 1.0 - smoothstep(0.003, 0.004, length(vec2(step_away.x, point.y))));
		mark = max(mark, dots * step(0.03, distance_out) * step(distance_out, 0.27));
		mark = max(mark, max(line(point.x, pixel * 4.0, pixel), line(point.y, pixel * 4.0, pixel)) * step(0.3, distance_out));
	} else if (view == 2) {
		// A wide picture with a soft edge. Lines below the arrow are for shots that drop.
		outside = smoothstep(0.45, 0.49, distance_out);
		color = LIT;
		float below = point.y;
		mark = line((below - away.x * 1.2) * 0.64, pixel * 3.0, pixel) * step(below, 0.035) * step(-0.003, below);
		mark = max(mark, line(point.x, pixel, pixel) * step(0.045, below) * step(below, 0.17));
		for (int row = 1; row <= 3; row++) {
			float height = 0.045 + float(row) * 0.04;
			mark = max(mark, line(below - height, pixel, pixel) * step(away.x, 0.032 - float(row) * 0.007));
		}
		mark = max(mark, line(distance_out - 0.3, pixel, pixel) * 0.25);
	} else if (view == 3) {
		outside = smoothstep(0.39, 0.4, distance_out);
		float ring = smoothstep(0.39, 0.395, distance_out) * step(distance_out, 0.425);
		color = vec3(1.0, 0.32, 0.62);
		vec2 heart = vec2(point.x, -point.y) / 0.02;
		heart.y -= sqrt(abs(heart.x)) * 0.62;
		mark = 1.0 - smoothstep(0.94, 1.06, length(heart));
		mark = max(mark, max(line(point.x, pixel * 1.5, pixel), line(point.y, pixel * 1.5, pixel)) * step(0.05, distance_out) * step(distance_out, 0.16));
		mark = max(mark, ring);
		tint = vec4(1.0, 0.75, 0.9, 0.07);
	} else {
		vec2 corner = max(away - vec2(0.56, 0.34), 0.0);
		outside = smoothstep(0.045, 0.05, length(corner) + 0.0);
		color = vec3(0.45, 1.0, 0.62);
		mark = max(line(point.x, pixel, pixel), line(point.y, pixel, pixel)) * step(0.014, distance_out) * step(max(away.x, away.y), 0.045);
		vec2 bracket = abs(away - vec2(0.16, 0.11));
		mark = max(mark, max(line(bracket.x, pixel, pixel) * step(away.y, 0.11) * step(0.075, away.y), line(bracket.y, pixel, pixel) * step(away.x, 0.16) * step(0.12, away.x)));
		mark = max(mark, line(away.y - 0.3, pixel, pixel) * step(away.x, 0.3) * step(abs(fract(point.x / 0.05) - 0.5), 0.08) * 0.7);
		tint = vec4(0.2, 0.75, 0.4, 0.13 + 0.03 * step(0.5, fract(UV.y * size.y / 4.0)));
	}
	if (view == 2) {
		// A dark edge keeps the lit marks readable in front of anything.
		float shadow = line((point.y - away.x * 1.2) * 0.64, pixel * 5.5, pixel) * step(point.y, 0.039) * step(-0.008, point.y);
		tint = vec4(INK, max(shadow * 0.6, 0.04));
	}
	vec4 picture = mix(tint, vec4(color, 1.0), mark);
	picture.a = max(tint.a * (1.0 - mark), mark);
	COLOR = mix(picture, vec4(frame_color.rgb, 1.0), outside * (1.0 - (view == 3 ? mark : 0.0)));
}
