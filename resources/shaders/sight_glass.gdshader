shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
// The glass of an open sight. The reticle is collimated like in a real one: it sits where the gun
// points, however the glass moves in front of the eye.

// 0 dot, 1 circle and dot, 2 chevron, 3 heart
uniform int reticle = 0;
uniform vec3 color : source_color = vec3(1.0, 0.2, 0.15);
uniform bool is_round = false;
uniform bool viewmodel = false;
uniform float viewmodel_fov = 58.0;
uniform float clip_scale = 0.15;

// Along the gun, in the space of the camera.
varying flat vec3 right;
varying flat vec3 up;
varying flat vec3 forward;

void vertex() {
	right = normalize((MODELVIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
	up = normalize((MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	forward = normalize((MODELVIEW_MATRIX * vec4(0.0, 0.0, -1.0, 0.0)).xyz);
	if (viewmodel) {
		float flip = sign(PROJECTION_MATRIX[1][1]);
		float aspect = PROJECTION_MATRIX[1][1] / PROJECTION_MATRIX[0][0];
		float focal = flip / tan(radians(viewmodel_fov) * 0.5);
		PROJECTION_MATRIX[0][0] = focal / aspect;
		PROJECTION_MATRIX[1][1] = focal;
		Z_CLIP_SCALE = clip_scale;
	}
}

float line(float distance_to_it, float half_width, float pixel) {
	return 1.0 - smoothstep(half_width - pixel, half_width + pixel, abs(distance_to_it));
}

// `grow` makes everything thicker, for the dark edge around the lit marks.
float draw_reticle(vec2 aim, float grow, float pixel) {
	float distance_out = length(aim);
	if (reticle == 0) {
		return line(distance_out, 0.0058 + grow, pixel);
	}
	if (reticle == 1) {
		float mark = max(line(distance_out, 0.0042 + grow, pixel), line(distance_out - 0.046, 0.0026 + grow, pixel));
		vec2 away = abs(abs(aim) - 0.046);
		float ticks = max(line(aim.x, 0.0026 + grow, pixel) * step(away.y, 0.01 + grow), line(aim.y, 0.0026 + grow, pixel) * step(away.x, 0.01 + grow));
		return max(mark, ticks);
	}
	if (reticle == 2) {
		// The tip is where the shots go.
		float below = -aim.y;
		return line((below - abs(aim.x) * 1.25) * 0.62, 0.0032 + grow, pixel) * step(below, 0.028 + grow) * step(-0.006 - grow, below);
	}
	vec2 heart = vec2(aim.x, aim.y + 0.002) / (0.0135 + grow);
	heart.y -= sqrt(abs(heart.x)) * 0.62;
	return 1.0 - smoothstep(1.0 - pixel * 90.0, 1.0 + pixel * 90.0, length(heart));
}

void fragment() {
	vec2 place = UV * 2.0 - 1.0;
	float edge = is_round ? length(place) : max(abs(place.x), abs(place.y));
	if (edge > 1.0) {
		discard;
	}
	vec3 ray = normalize(VERTEX);
	float ahead = dot(ray, forward);
	vec2 aim = vec2(dot(ray, right), dot(ray, up)) / max(ahead, 0.001);
	float pixel = max(fwidth(aim.x), 0.0002);
	float is_ahead = step(0.5, ahead);
	float mark = draw_reticle(aim, 0.0, pixel) * is_ahead;
	float shadow = draw_reticle(aim, 0.0032, pixel) * is_ahead;
	float rim = smoothstep(0.86, 1.0, edge) * 0.35;
	ALBEDO = mix(vec3(0.005, 0.012, 0.016), color * 1.25, mark);
	ALPHA = clamp(0.1 + rim + shadow * 0.55 + mark, 0.0, 1.0);
}
