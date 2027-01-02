// The crowd as the C++ passes read it: PushBackCrowd (scripts/PushBackCrowd.gd), its arrays held by
// raw pointer for the length of one pass.
//
// Exactness. A GDScript float is 64-bit, and a Vector2 holds two 32-bit floats. So every scalar here
// is a double, every Vector2 function's answer is widened to double at once (the helpers below), and
// Vector2 arithmetic is left to godot-cpp's own Vector2, which is the engine's. A product of two
// 32-bit answers taken before widening would round differently.
#pragma once

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/rect2.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <vector>

namespace sparta {

using godot::Rect2;
using godot::Vector2;
using godot::Vector3;

using Bytes = std::vector<uint8_t>;
using Ints = std::vector<int32_t>;
using Points = std::vector<Vector2>;

constexpr double INF = std::numeric_limits<double>::infinity();

inline double dot(const Vector2 &a, const Vector2 &b) { return a.dot(b); }
inline double cross(const Vector2 &a, const Vector2 &b) { return a.cross(b); }
inline double len(const Vector2 &a) { return a.length(); }
inline double len_sq(const Vector2 &a) { return a.length_squared(); }
inline double dist(const Vector2 &a, const Vector2 &b) { return a.distance_to(b); }
inline double dist_sq(const Vector2 &a, const Vector2 &b) { return a.distance_squared_to(b); }

// GDScript's maxf, minf, clampf, signf and floori.
inline double maxf(double a, double b) { return a > b ? a : b; }
inline double minf(double a, double b) { return a < b ? a : b; }
inline double clampf(double x, double lo, double hi) { return x < lo ? lo : (x > hi ? hi : x); }
inline double signf(double x) { return x > 0.0 ? 1.0 : (x < 0.0 ? -1.0 : 0.0); }
inline int64_t floori(double x) { return static_cast<int64_t>(std::floor(x)); }

// The solver's constants, handed over once from the scripts that own them (scripts/NativeSim.gd).
struct Constants {
	double coincident = 0.0; // SoldierPushBack.COINCIDENT
	double roundoff = 0.0; // SoldierPushBack.ROUNDOFF
	double rest_speed = 0.0; // SoldierBodies.REST_SPEED
};

// What a blow does, from SoldierCombat and GaitLimits.
struct Blows {
	double gate = 0.0; // SoldierCombat.STATIC_FRICTION_VELOCITY_GATE
	double threshold = 0.0; // SoldierCombat.STATIC_FRICTION_THRESHOLD
	double bracing = 0.0; // SoldierCombat.FRICTION_BRACING_MULTIPLIER
	double speed_max = 0.0; // SoldierCombat.KNOCKBACK_SPEED_MAX
	double flee = 0.0; // GaitLimits.FLEE_SPEED_MULTIPLIER
};

struct Crowd {
	int n = 0;
	Constants k;

	// Per man, read and written. `store` hands them back.
	Vector2 *pos = nullptr;
	Vector2 *vel = nullptr;
	Vector2 *step = nullptr;

	// Per man, read only.
	const Vector2 *start = nullptr;
	const Vector2 *seen = nullptr;
	const Vector2 *place = nullptr;
	const float *radius = nullptr;
	const float *pace = nullptr;
	const float *brake = nullptr;
	const int32_t *team = nullptr;
	const int32_t *group = nullptr;
	const int32_t *file = nullptr;
	const int32_t *leader = nullptr;
	const int32_t *dresses = nullptr;
	const uint8_t *stops = nullptr;
	const uint8_t *holds = nullptr;
	const uint8_t *down = nullptr;
	double max_radius = 0.0;

	// Per group.
	int groups = 0;
	const float *group_touch = nullptr;
	std::vector<std::vector<Rect2>> group_grown;

	// What only the passes that end contact read (stops.cpp): `load_contact` fills these.
	const float *mass = nullptr;
	const float *strength = nullptr;
	const float *brace = nullptr;
	const uint8_t *runs = nullptr;
	const Vector2 *rock_n = nullptr;
	const Vector2 *fence_n = nullptr;
	const float *group_shed = nullptr;
	const float *group_legs = nullptr;
	std::vector<Rect2> fence;
	std::vector<Rect2> group_ground;
	std::vector<std::vector<Vector3>> trunk_by;

	// By twos: man [2k] felt comrade [2k + 1]; added to PushBackOut.felt_by by `store`.
	Ints felt_by;

	// PushBackGroups.passes: whether men `i` and `j` pass through each other.
	bool passes(int i, int j) const {
		return !free.empty() && group[i] != group[j] && free[group[i] * groups + group[j]] != 0;
	}

	// Read the arrays of `crowd`, a PushBackCrowd, or say which one does not fit and return false.
	bool load(const godot::Ref<godot::RefCounted> &crowd);
	// Read the arrays that only the passes that end contact read, after `load`.
	bool load_contact(const godot::Ref<godot::RefCounted> &crowd);
	// Write back what the pass changed.
	void store(const godot::Ref<godot::RefCounted> &crowd) const;

private:
	// PushBackGroups.group_free, as a groups x groups table; empty when no pair passes.
	Bytes free;

	// The arrays the pointers above point into.
	godot::PackedVector2Array a_pos, a_vel, a_step, a_start, a_seen, a_place, a_rock_n, a_fence_n;
	godot::PackedFloat32Array a_radius, a_pace, a_brake, a_group_touch, a_mass, a_strength, a_brace,
			a_group_shed, a_group_legs;
	godot::PackedInt32Array a_team, a_group, a_file, a_leader, a_dresses;
	godot::PackedByteArray a_stops, a_holds, a_down, a_runs;
};

} // namespace sparta
