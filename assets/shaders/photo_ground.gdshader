shader_type canvas_item;
// Paints the battlefield from photographs of ground (scripts/PhotoGround.gd). Each photo is laid
// twice, at two sizes and angles, and a slow noise picks between them, so that the eye finds no
// grid. The sizes and distances below are tuned by eye, in world units. Each photo is recoloured to a set mean, so that men read the same on all of them.

uniform sampler2D grass : filter_linear_mipmap, repeat_enable;
uniform sampler2D turf : filter_linear_mipmap, repeat_enable;
uniform sampler2D wood : filter_linear_mipmap, repeat_enable;
uniform sampler2D rock : filter_linear_mipmap, repeat_enable;
uniform sampler2D mud : filter_linear_mipmap, repeat_enable;
uniform sampler2D sand : filter_linear_mipmap, repeat_enable;
uniform sampler2D stones : filter_linear_mipmap, repeat_enable;
uniform sampler2D slow_noise : filter_linear_mipmap, repeat_enable;
// GroundPaint.maps: r wood, g rock, b mud, a sand.
uniform sampler2D cover : filter_linear, repeat_disable;
// r river bed or bank, g its depth, b brush, a stones.
uniform sampler2D water : filter_linear, repeat_disable;
uniform vec2 origin;
uniform vec2 extent;
uniform vec2 playable_from;
uniform vec2 playable_to;
uniform float ragged = 5.0;   // how far an edge wanders, in world units
uniform float beyond = 0.62;   // how bright the ground outside the playable field is

// The mean colour of each photo.
const vec3 GRASS = vec3(0.427, 0.376, 0.239);
const vec3 TURF = vec3(0.565, 0.529, 0.361);
const vec3 WOOD = vec3(0.616, 0.502, 0.396);
const vec3 ROCK = vec3(0.431, 0.365, 0.208);
const vec3 MUD = vec3(0.322, 0.286, 0.231);
const vec3 SAND = vec3(0.647, 0.584, 0.431);
const vec3 STONES = vec3(0.471, 0.424, 0.353);

varying vec2 world;

void vertex() {
	world = origin + UV * extent;
}

// A photo over its own mean, so 1 is its middle tone.
vec3 laid(sampler2D photo, vec3 mean_colour, float size, float pick) {
	vec2 turned = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80)) * world;
	vec3 near_one = texture(photo, world / size).rgb;
	vec3 far_one = texture(photo, turned / (size * 2.3) + 0.37).rgb;
	return mix(near_one, far_one, pick) / mean_colour;
}

void fragment() {
	float slow = texture(slow_noise, world / 900.0).r;
	float mid = texture(slow_noise, world / 260.0 + 0.5).r;
	float pick = smoothstep(0.35, 0.65, texture(slow_noise, world / 420.0 + 0.2).r);

	vec3 green = laid(turf, TURF, 110.0, pick);
	vec3 c = mix(green * vec3(0.335, 0.400, 0.235), laid(grass, GRASS, 120.0, pick) * vec3(0.400, 0.390, 0.250),
			smoothstep(0.42, 0.68, slow * 0.65 + mid * 0.35));
	c *= 0.90 + 0.20 * mid;

	vec2 wander = (vec2(texture(slow_noise, world / 90.0).r, texture(slow_noise, world / 90.0 + 0.4).r) - 0.5) * 2.0 * ragged;
	vec2 at = (world + wander - origin) / extent;
	vec4 is = texture(cover, at);
	vec4 wet = texture(water, at);
	// Each kind of ground is worked out only where it lies.
	if (wet.b > 0.0) {
		float clump = 0.5 * (texture(slow_noise, world / 230.0 + 0.3).r + texture(slow_noise, world.yx / 149.0 + 0.6).r);
		c = mix(c, green * mix(vec3(0.200, 0.290, 0.130), vec3(0.330, 0.360, 0.190), smoothstep(0.30, 0.66, clump)), wet.b);
	}
	if (is.r > 0.0) {
		// Under trees: fallen needles with undergrowth, in the soft shade of the crowns.
		float crown = 0.5 * (texture(slow_noise, world / 210.0 + 0.7).r + texture(slow_noise, world.yx / 137.0).r);
		vec3 under_trees = mix(laid(wood, WOOD, 110.0, pick) * vec3(0.215, 0.225, 0.120),
				green * vec3(0.140, 0.225, 0.095), smoothstep(0.25, 0.70, mid));
		c = mix(c, under_trees * mix(0.82, 1.14, smoothstep(0.32, 0.68, crown)), is.r);
	}
	if (is.g > 0.0) {
		vec3 crag = laid(rock, ROCK, 280.0, 0.0);
		c = mix(c, mix(crag, vec3(dot(crag, vec3(0.333))), 0.55) * vec3(0.440, 0.405, 0.320), is.g);
	}
	if (is.b > 0.0) {
		c = mix(c, laid(mud, MUD, 120.0, pick) * vec3(0.325, 0.262, 0.185), is.b);
	}
	if (is.a > 0.0) {
		c = mix(c, laid(sand, SAND, 120.0, pick) * vec3(0.620, 0.550, 0.390), is.a);
	}
	if (wet.r + wet.a > 0.0) {
		vec3 bed = laid(stones, STONES, 90.0, pick) * vec3(0.480, 0.440, 0.340);
		c = mix(c, bed, wet.a);
		float ripple = texture(slow_noise, vec2(world.x / 260.0, world.y / 45.0)).r;
		float sunk = 1.0 - exp(-max(wet.g - 0.12, 0.0) * 9.0);
		vec3 seen = mix(bed, vec3(0.150, 0.300, 0.360) + 0.16 * (ripple - 0.5), smoothstep(0.0, 0.05, wet.g) * (0.42 + 0.56 * sunk));
		c = mix(c, seen, wet.r);
	}
	if (any(lessThan(world, playable_from)) || any(greaterThan(world, playable_to))) {
		c *= beyond;
	}
	COLOR = vec4(c, 1.0);
}
