shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform sampler2D glow : filter_linear, repeat_enable;
const vec3 TINT = vec3(0.32, 0.43, 0.85);
// The Compatibility renderer adds light in another way. The script sets this to keep the look the same.
uniform bool compatibility = false;
uniform float strength = 0.5;
uniform float horizon_fade = 8.0;
uniform vec3 up = vec3(0.0, 1.0, 0.0);

varying vec3 direction;
varying vec3 world;

// Put the sky just inside the far distance of the camera that is drawing now, at most 90 km away.
float sky_depth(mat4 projection) {
	float a = projection[2][2];
	float b = projection[3][2];
	float back = compatibility ? -1.0 : 0.0; // depth at the far distance
	float far_part = (a + back) / 0.95 - a;
	return max(far_part, b / 90000.0 - a);
}

void vertex() {
	direction = VERTEX;
	world = (MODEL_MATRIX * vec4(VERTEX, 0.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4((VIEW_MATRIX * vec4(world, 0.0)).xyz, 1.0);
	POSITION.z = sky_depth(PROJECTION_MATRIX) * POSITION.w;
	if (PROJECTION_MATRIX[3][3] > 0.5) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0); // no sky for orthogonal cameras
	}
}

void fragment() {
	vec3 d = normalize(direction);
	vec2 at = vec2(atan(d.y, d.x) / TAU, 0.5 - asin(clamp(d.z, -1.0, 1.0)) / PI);
	float g = textureLod(glow, at, 0.0).r;
	float altitude = degrees(asin(clamp(dot(normalize(world), up), -1.0, 1.0)));
	float fade = horizon_fade > 0.0 ? smoothstep(-1.0, horizon_fade * 2.5, altitude) : 1.0;
	// A little noise hides the steps between dark tones.
	float noise = fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453) / 255.0;
	float light = compatibility ? g * 0.75 : pow(g, 1.5) * 0.4;
	vec3 color = compatibility ? mix(TINT, vec3(0.6), 0.35) : TINT;
	ALBEDO = color * light * strength * fade + (g > 0.01 ? noise * 0.03 : 0.0);
	ALPHA = 1.0;
}
