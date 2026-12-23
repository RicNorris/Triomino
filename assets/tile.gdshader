shader_type canvas_item;

// Draws one whole tile: body, coloured corner wedges and cartoon numerals.
// Everything is a distance field, so tiles stay smooth at any size.
// Lengths are in tile sides; y points down.

uniform ivec3 numbers = ivec3(-1); // corner order as in TriominoGrid; -1 = blank
uniform bool points_down = false;
uniform float opacity = 1.0;
uniform float dim = 0.0;           // 0 = normal, 1 = fully faded
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);
uniform vec4 glow : source_color = vec4(1.0, 0.85, 0.25, 0.0);

const float QUAD_SIZE = 1.44;      // must match TriominoTileFace.QUAD_SIZE
const float WEDGE_RADIUS = 0.45;
const float NUMERAL_DISTANCE = 0.325;
const float NUMERAL_SIZE = 0.23;
const vec3 BODY = vec3(1.0, 0.97, 0.90);
const vec3 BODY_SIDE = vec3(0.80, 0.68, 0.60);

float triangle(vec2 p, float half_side, float rounding) {
	p.y = points_down ? p.y : -p.y;
	float r = half_side - rounding * 1.7320508;
	const float k = 1.7320508;
	p.x = abs(p.x) - r;
	p.y = p.y + r / k;
	if (p.x + k * p.y > 0.0) {
		p = vec2(p.x - k * p.y, -k * p.x - p.y) / 2.0;
	}
	p.x -= clamp(p.x, -2.0 * r, 0.0);
	return -length(p) * sign(p.y) - rounding;
}

float line(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
}

// Arc from angle a0 clockwise (on screen) to a1.
float arc(vec2 p, vec2 center, float radius, float a0, float a1) {
	vec2 q = p - center;
	float angle = a0 + mod(atan(q.y, q.x) - a0, TAU);
	if (angle <= a1) {
		return abs(length(q) - radius);
	}
	vec2 start = radius * vec2(cos(a0), sin(a0));
	vec2 end = radius * vec2(cos(a1), sin(a1));
	return min(length(q - start), length(q - end));
}

// Distance to the centre line of a numeral about 0.8 tall.
float numeral(vec2 p, int n) {
	if (n == 0) {
		return abs(line(p, vec2(0.0, -0.15), vec2(0.0, 0.15)) - 0.23);
	} else if (n == 1) {
		return min(line(p, vec2(0.05, -0.38), vec2(0.05, 0.38)), line(p, vec2(0.05, -0.38), vec2(-0.13, -0.24)));
	} else if (n == 2) {
		float d = arc(p, vec2(0.0, -0.16), 0.22, 3.3, 6.95);
		d = min(d, line(p, vec2(0.173, -0.024), vec2(-0.22, 0.38)));
		return min(d, line(p, vec2(-0.22, 0.38), vec2(0.23, 0.38)));
	} else if (n == 3) {
		return min(
			arc(p, vec2(-0.02, -0.19), 0.19, -2.7, 1.5708),
			arc(p, vec2(-0.02, 0.19), 0.20, -1.5708, 2.7)
		);
	} else if (n == 4) {
		float d = line(p, vec2(0.10, -0.38), vec2(-0.24, 0.15));
		d = min(d, line(p, vec2(-0.24, 0.15), vec2(0.25, 0.15)));
		return min(d, line(p, vec2(0.10, -0.38), vec2(0.10, 0.38)));
	}
	float d = line(p, vec2(0.18, -0.38), vec2(-0.16, -0.38));
	d = min(d, line(p, vec2(-0.16, -0.38), vec2(-0.185, -0.035)));
	return min(d, arc(p, vec2(-0.01, 0.14), 0.245, -2.36, 2.55));
}

vec3 number_color(int n) {
	if (n == 0) return vec3(0.26, 0.29, 0.45);
	if (n == 1) return vec3(0.16, 0.60, 0.96);
	if (n == 2) return vec3(0.16, 0.74, 0.42);
	if (n == 3) return vec3(1.00, 0.68, 0.10);
	if (n == 4) return vec3(0.97, 0.33, 0.38);
	return vec3(0.64, 0.34, 0.90);
}

void fragment() {
	vec2 p = (UV - 0.5) * QUAD_SIZE;
	float aa = fwidth(p.x);
	float outer = triangle(p, 0.49, 0.075);
	// The face sits slightly above the body, leaving a visible lower lip.
	float face = triangle(p + vec2(0.0, 0.016), 0.462, 0.06);

	vec3 body = BODY;
	vec3 wedges = body;
	float flip = points_down ? -1.0 : 1.0;
	vec2 corners[3] = {
		vec2(0.0, -0.57735) * flip, vec2(-0.5, 0.288675) * flip, vec2(0.5, 0.288675) * flip
	};
	for (int i = 0; i < 3; i++) {
		int n = numbers[i];
		if (n < 0) {
			continue;
		}
		vec3 color = number_color(n);
		float d = length(p - corners[i]) - WEDGE_RADIUS;
		vec3 shaded = color * mix(1.10, 0.93, smoothstep(-0.35, 0.0, d));
		// Pale rim, then the wedge.
		wedges = mix(wedges, mix(color, vec3(1.0), 0.55), 1.0 - smoothstep(-aa, aa, d - 0.018));
		wedges = mix(wedges, shaded, 1.0 - smoothstep(-aa, aa, d));
		vec2 q = (p + vec2(0.0, 0.014) - corners[i] - normalize(-corners[i]) * NUMERAL_DISTANCE) / NUMERAL_SIZE;
		float glyph = numeral(q, n) * NUMERAL_SIZE;
		float drop = numeral(q - vec2(0.0, 0.07), n) * NUMERAL_SIZE;
		vec3 ink = color * 0.42;
		wedges = mix(wedges, ink, 1.0 - smoothstep(-aa, aa, min(glyph, drop) - 0.044));
		wedges = mix(wedges, vec3(1.0), 1.0 - smoothstep(-aa, aa, glyph - 0.025));
	}
	// Moulded edge: light along the top, shade along the bottom.
	float lit = triangle(p - vec2(0.0, 0.004), 0.445, 0.055);
	float shaded_edge = triangle(p + vec2(0.0, 0.028), 0.445, 0.055);
	wedges = mix(wedges, vec3(1.0), 0.55 * smoothstep(-aa, aa, lit));
	wedges = mix(wedges, wedges * 0.80, 0.6 * smoothstep(-aa, aa, shaded_edge) * (1.0 - smoothstep(-aa, aa, lit)));

	vec3 side = BODY_SIDE;
	vec3 color = mix(side, wedges, 1.0 - smoothstep(-aa, aa, face));
	float grey = dot(color, vec3(0.3, 0.55, 0.15));
	color = mix(color, mix(vec3(grey), vec3(0.36, 0.31, 0.60), 0.62), dim);
	color = mix(color, tint.rgb, tint.a);
	float alpha = 1.0 - smoothstep(-aa, aa, outer);
	float halo = (1.0 - smoothstep(0.035 - aa, 0.035 + aa, outer)) * glow.a;
	COLOR = vec4(mix(glow.rgb, color, alpha), max(alpha, halo) * opacity * COLOR.a);
}
