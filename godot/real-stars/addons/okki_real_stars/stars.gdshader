shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

// The Compatibility renderer adds light in another way. The script sets this to keep the look the same.
uniform bool compatibility = false;
uniform float brightness = 1.0;
uniform float star_size = 1.0;
uniform float magnitude_limit = 6.0;
uniform float twinkle = 0.3;
uniform float horizon_fade = 8.0; // degrees, 0 = off
uniform bool pixel_look = false;
uniform vec3 up = vec3(0.0, 1.0, 0.0);

varying float light;

// Put the sky just inside the far distance of the camera that is drawing now, at most 90 km away.
float sky_depth(mat4 projection) {
	float a = projection[2][2];
	float b = projection[3][2];
	float back = compatibility ? -1.0 : 0.0; // depth at the far distance
	float far_part = (a + back) / 0.95 - a;
	return max(far_part, b / 90000.0 - a);
}

void vertex() {
	// VERTEX is the direction of the star, UV.x its magnitude, UV.y a random number, UV2 the corner.
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 0.0)).xyz;
	float mag = UV.x;
	float px = VIEWPORT_SIZE.y / 720.0;
	light = 1.5 * pow(10.0, -0.16 * (max(mag, 0.5) - 2.0));
	float size = (1.7 + 0.95 * max(0.0, 4.5 - mag)) * star_size * max(px, 0.4);
	// Stars smaller than a pixel would flicker: draw them one pixel big and dimmer instead.
	float smallest = pixel_look ? 0.5 : 1.5;
	light *= min(1.0, (size * size) / (smallest * smallest));
	size = max(size, smallest);
	light *= step(mag, magnitude_limit + 0.0001);
	float altitude = degrees(asin(clamp(dot(normalize(world), up), -1.0, 1.0)));
	if (horizon_fade > 0.0) {
		light *= smoothstep(-1.0, horizon_fade, altitude);
	}
	float shimmer = sin(TIME * (3.0 + 5.0 * UV.y) + UV.y * 97.0) * sin(TIME * (1.7 + 2.0 * UV.y) + UV.y * 31.0);
	light *= 1.0 + shimmer * twinkle * mix(1.0, 0.45, clamp(altitude / 60.0, 0.0, 1.0));
	light *= brightness;
	if (compatibility) {
		light *= 1.7;
		size *= pixel_look ? 1.0 : 1.15;
	}
	// Always around the camera that is drawing now, so split screen works with one node.
	vec4 clip = PROJECTION_MATRIX * vec4((VIEW_MATRIX * vec4(world, 0.0)).xyz, 1.0);
	if (pixel_look) {
		size = max(1.0, round(size * 0.55)) * 0.5;
		// Snap the middle to the pixel grid so the square is always whole pixels.
		vec2 half_view = VIEWPORT_SIZE * 0.5;
		float odd = mod(size * 2.0, 2.0) * 0.5;
		vec2 at = clip.xy / clip.w * half_view;
		clip.xy = (floor(at) + odd) / half_view * clip.w;
	}
	clip.xy += UV2 * size * 2.0 / VIEWPORT_SIZE * clip.w;
	if (light <= 0.002 || clip.w <= 0.0 || PROJECTION_MATRIX[3][3] > 0.5) {
		clip = vec4(2.0, 2.0, 2.0, 1.0); // outside the screen
	}
	clip.z = sky_depth(PROJECTION_MATRIX) * clip.w;
	POSITION = clip;
}

void fragment() {
	float shape = 1.0;
	if (!pixel_look) {
		float d = length(UV2);
		shape = (exp(-d * d * 9.0) + 0.12 * exp(-d * d * 2.5)) * smoothstep(1.0, 0.6, d);
	}
	ALBEDO = COLOR.rgb * light * shape;
	ALPHA = 1.0;
}
