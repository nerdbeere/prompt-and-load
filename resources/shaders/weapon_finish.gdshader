shader_type spatial;
// Paints a merged weapon mesh. COLOR.r is the paint zone (0, 0.5, 1), COLOR.g half its brightness.

uniform vec3 primary : source_color = vec3(0.4);
uniform vec3 secondary : source_color = vec3(0.15);
uniform vec3 accent : source_color = vec3(0.6);
uniform vec3 glow : source_color = vec3(0.0);
// 0 factory, 1 gold, 2 rust, 3 ice, 4 lava, 5 glitch, 6 neon, 7 chrome, 8 candy, 9 camo, 10 slime, 11 galaxy
uniform int finish = 0;
uniform bool viewmodel = false;
uniform float viewmodel_fov = 58.0;
uniform float clip_scale = 0.15;

varying vec3 model_position;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	model_position = VERTEX;
	if (viewmodel) {
		float flip = sign(PROJECTION_MATRIX[1][1]);
		float aspect = PROJECTION_MATRIX[1][1] / PROJECTION_MATRIX[0][0];
		float focal = flip / tan(radians(viewmodel_fov) * 0.5);
		PROJECTION_MATRIX[0][0] = focal / aspect;
		PROJECTION_MATRIX[1][1] = focal;
		Z_CLIP_SCALE = clip_scale;
	}
}

void fragment() {
	vec3 p = model_position;
	float is_secondary = 1.0 - min(abs(COLOR.r - 0.5) * 4.0, 1.0);
	float is_accent = step(0.75, COLOR.r);
	float is_primary = step(COLOR.r, 0.25);
	float shade = COLOR.g * 2.0;
	vec3 albedo = primary * is_primary + secondary * is_secondary + accent * is_accent;
	float roughness = 0.95;
	float metallic = 0.0;
	vec3 emission = glow * is_accent * (0.7 + 0.5 * sin(TIME * 4.0 + p.z * 20.0));
	float grain = noise(p * 45.0);

	if (finish == 1) {
		albedo = mix(vec3(0.83, 0.55, 0.12), vec3(0.95, 0.75, 0.3), is_accent) * mix(1.0, 0.35, is_secondary);
		metallic = 0.55; roughness = 0.35;
	} else if (finish == 2) {
		float rust = step(0.5, noise(p * 38.0) * 0.7 + noise(p * 110.0) * 0.4);
		albedo = mix(albedo, mix(vec3(0.42, 0.17, 0.06), vec3(0.6, 0.29, 0.1), grain), rust);
	} else if (finish == 3) {
		float frost = smoothstep(0.35, 0.75, noise(p * 24.0) + max(NORMAL.y, 0.0) * 0.3);
		albedo = mix(albedo * vec3(0.6, 0.85, 1.1), vec3(0.8, 0.94, 1.0), frost);
		emission += vec3(0.05, 0.16, 0.24) * frost; roughness = 0.3;
	} else if (finish == 4) {
		float crack = 1.0 - smoothstep(0.0, 0.11, abs(noise(p * 26.0 + vec3(0.0, TIME * 0.12, 0.0)) - 0.5));
		albedo = mix(albedo * 0.35, vec3(0.05), 0.4);
		emission += vec3(1.8, 0.45, 0.06) * crack * (0.8 + 0.4 * sin(TIME * 3.0 + p.z * 15.0));
	} else if (finish == 5) {
		float band = step(0.72, hash(vec3(floor(p.z * 34.0), floor(p.y * 28.0), floor(TIME * 7.0))));
		albedo = mix(albedo, vec3(hash(vec3(floor(p.z * 34.0), 1.0, floor(TIME * 7.0))), 0.15, 0.9), band);
		emission += band * vec3(0.5, 0.05, 0.55);
	} else if (finish == 6) {
		albedo = mix(vec3(0.03), albedo * 0.15, is_accent);
		float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 1.6);
		emission += primary * (edge * 1.8 + is_accent * 1.6) + accent * step(0.93, fract(p.z * 9.0 - TIME * 0.6)) * 1.5;
	} else if (finish == 7) {
		albedo = mix(vec3(0.75, 0.78, 0.82), primary, is_accent * 0.6) * mix(1.0, 0.35, is_secondary);
		metallic = 0.7; roughness = 0.18;
	} else if (finish == 8) {
		albedo = mix(primary, vec3(1.0, 0.95, 0.92), step(0.5, fract((p.z + p.y) * 11.0))) * mix(1.0, 0.6, is_secondary);
		roughness = 0.4;
	} else if (finish == 9) {
		float patches = noise(p * 22.0);
		albedo = mix(primary, primary * 0.45, step(0.5, patches));
		albedo = mix(albedo, accent * 0.7, step(0.68, noise(p * 19.0 + 7.0)));
		albedo *= mix(1.0, 0.5, is_secondary);
	} else if (finish == 10) {
		float drip = smoothstep(0.42, 0.55, noise(vec3(p.x * 30.0, p.y * 12.0 + TIME * 0.25, p.z * 30.0)));
		albedo = mix(albedo, vec3(0.3, 0.85, 0.12), drip);
		emission += vec3(0.08, 0.3, 0.02) * drip; roughness = mix(0.9, 0.15, drip);
	} else if (finish == 11) {
		float cloud = noise(p * 14.0 + TIME * 0.05);
		albedo = mix(vec3(0.04, 0.02, 0.1), vec3(0.28, 0.06, 0.36), cloud);
		emission += step(0.985, hash(floor(p * 160.0))) * vec3(1.6) + vec3(0.1, 0.02, 0.2) * cloud + primary * is_accent * 0.6;
	}
	ALBEDO = albedo * shade;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	SPECULAR = 0.25;
	EMISSION = emission;
}
