shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

// Set by the script: the two renderers count depth differently.
uniform bool compatibility = false;
uniform vec4 line_color : source_color = vec4(0.35, 0.55, 0.95, 0.5);
uniform vec4 highlight_color : source_color = vec4(1.0, 0.8, 0.4, 1.0);
uniform float highlight = -1.0;
uniform float line_width = 1.2;
uniform float brightness = 1.0;
uniform float horizon_fade = 8.0;
uniform vec3 up = vec3(0.0, 1.0, 0.0);

varying float altitude;

// Put the sky just inside the far distance of the camera that is drawing now, at most 90 km away.
float sky_depth(mat4 projection) {
	float a = projection[2][2];
	float b = projection[3][2];
	float back = compatibility ? -1.0 : 0.0; // depth at the far distance
	float far_part = (a + back) / 0.95 - a;
	return max(far_part, b / 90000.0 - a);
}

void vertex() {
	// NORMAL points sideways from the line, UV.y is -1 or 1, UV2.x is the constellation number.
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 0.0)).xyz;
	vec3 view = normalize((VIEW_MATRIX * vec4(world, 0.0)).xyz);
	float is_highlight = step(abs(UV2.x - highlight), 0.5);
	float width = (line_width * max(VIEWPORT_SIZE.y / 720.0, 0.7) + 0.5 * is_highlight) / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]));
	width *= pow(max(0.05, abs(view.z)), 1.5); // equally wide in the corners of the screen
	altitude = degrees(asin(clamp(dot(normalize(world), up), -1.0, 1.0)));
	world = (MODEL_MATRIX * vec4(VERTEX + NORMAL * UV.y * width * 2.0, 0.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4((VIEW_MATRIX * vec4(world, 0.0)).xyz, 1.0);
	POSITION.z = sky_depth(PROJECTION_MATRIX) * POSITION.w;
	if (PROJECTION_MATRIX[3][3] > 0.5) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0); // no sky for orthogonal cameras
	}
}

void fragment() {
	float edge = 1.0 - smoothstep(0.35, 1.0, abs(UV.y));
	vec4 c = abs(UV2.x - highlight) < 0.5 ? highlight_color : line_color;
	float fade = horizon_fade > 0.0 ? smoothstep(-1.0, horizon_fade, altitude) : 1.0;
	ALBEDO = c.rgb * c.a * edge * fade * brightness;
	ALPHA = 1.0;
}
