#include "crowd.hpp"

#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/vector2i.hpp>

using namespace godot;

namespace sparta {

namespace {

// Read property `name` of `from` into `array` and point `at` into it. False if it is not `want` long.
template <typename A, typename T>
bool read(const Ref<RefCounted> &from, const char *name, int64_t want, A &array, const T *&at) {
	array = from->get(name);
	ERR_FAIL_COND_V_MSG(array.size() != want, false,
			vformat("push-back crowd: %s has %d entries, not %d", name, array.size(), want));
	at = array.ptr();
	return true;
}

template <typename A, typename T>
bool edit(const Ref<RefCounted> &from, const char *name, int64_t want, A &array, T *&at) {
	const T *unused = nullptr;
	if (!read(from, name, want, array, unused)) {
		return false;
	}
	at = array.ptrw();
	return true;
}

} // namespace

bool Crowd::load(const Ref<RefCounted> &crowd) {
	ERR_FAIL_COND_V(crowd.is_null(), false);
	n = static_cast<int>(PackedVector2Array(crowd->get("pos")).size());
	groups = static_cast<int>(PackedFloat32Array(crowd->get("group_touch")).size());
	const bool fits = edit(crowd, "pos", n, a_pos, pos) && edit(crowd, "vel", n, a_vel, vel) &&
			edit(crowd, "step", n, a_step, step) && read(crowd, "start", n, a_start, start) &&
			read(crowd, "seen", n, a_seen, seen) && read(crowd, "place", n, a_place, place) &&
			read(crowd, "radius", n, a_radius, radius) && read(crowd, "pace", n, a_pace, pace) &&
			read(crowd, "brake", n, a_brake, brake) && read(crowd, "team", n, a_team, team) &&
			read(crowd, "group", n, a_group, group) && read(crowd, "file", n, a_file, file) &&
			read(crowd, "leader", n, a_leader, leader) &&
			read(crowd, "dresses", n, a_dresses, dresses) &&
			read(crowd, "stops", n, a_stops, stops) && read(crowd, "holds", n, a_holds, holds) &&
			read(crowd, "down", n, a_down, down) &&
			read(crowd, "group_touch", groups, a_group_touch, group_touch);
	if (!fits) {
		return false;
	}
	for (int i = 0; i < n; i++) {
		ERR_FAIL_COND_V_MSG(group[i] < 0 || group[i] >= groups, false, "push-back crowd: a man of no group");
		ERR_FAIL_COND_V_MSG(leader[i] >= n || dresses[i] >= n, false, "push-back crowd: a man who is not there");
	}
	max_radius = crowd->get("max_radius");

	const Array grown = crowd->get("group_grown");
	ERR_FAIL_COND_V_MSG(grown.size() != groups, false, "push-back crowd: group_grown does not fit");
	group_grown.assign(groups, {});
	for (int g = 0; g < groups; g++) {
		const Array rects = grown[g];
		for (int r = 0; r < rects.size(); r++) {
			group_grown[g].push_back(rects[r]);
		}
	}

	free.clear();
	const Array pairs = Dictionary(crowd->get("group_free")).keys();
	if (!pairs.is_empty()) {
		free.assign(static_cast<size_t>(groups) * groups, 0);
	}
	for (int q = 0; q < pairs.size(); q++) {
		const Vector2i pair = pairs[q];
		ERR_FAIL_COND_V_MSG(pair.x < 0 || pair.x >= groups || pair.y < 0 || pair.y >= groups, false,
				"push-back crowd: group_free names no group");
		free[pair.x * groups + pair.y] = 1;
		free[pair.y * groups + pair.x] = 1;
	}
	return true;
}

bool Crowd::load_contact(const Ref<RefCounted> &crowd) {
	if (!(read(crowd, "mass", n, a_mass, mass) && read(crowd, "strength", n, a_strength, strength) &&
				read(crowd, "brace", n, a_brace, brace) && read(crowd, "runs", n, a_runs, runs) &&
				read(crowd, "rock_n", n, a_rock_n, rock_n) && read(crowd, "fence_n", n, a_fence_n, fence_n) &&
				read(crowd, "group_shed", groups, a_group_shed, group_shed) &&
				read(crowd, "group_legs", groups, a_group_legs, group_legs))) {
		return false;
	}
	const Array grounds = crowd->get("group_ground");
	const Array fences = crowd->get("fence");
	const Array trunks = crowd->get("trunk_by");
	// Until PushBackHold._lay_fence lays the fence, the array is empty and the fence holds nobody.
	ERR_FAIL_COND_V_MSG(grounds.size() != groups || trunks.size() != n || (fences.size() != n && !fences.is_empty()),
			false, "push-back crowd: group_ground, fence or trunk_by does not fit");
	group_ground.clear();
	for (int g = 0; g < groups; g++) {
		group_ground.push_back(grounds[g]);
	}
	fence.assign(n, Rect2());
	trunk_by.assign(n, {});
	for (int i = 0; i < n; i++) {
		if (fence_n[i] != Vector2() && !fences.is_empty()) {
			fence[i] = fences[i];
		}
		const PackedVector3Array by = trunks[i];
		trunk_by[i].assign(by.ptr(), by.ptr() + by.size());
	}
	return true;
}

void Crowd::store(const Ref<RefCounted> &crowd) const {
	crowd->set("pos", a_pos);
	crowd->set("vel", a_vel);
	crowd->set("step", a_step);
	if (!felt_by.empty()) {
		PackedInt32Array felt = crowd->get("felt_by");
		const int64_t had = felt.size();
		felt.resize(had + static_cast<int64_t>(felt_by.size()));
		int32_t *at = felt.ptrw() + had;
		for (size_t q = 0; q < felt_by.size(); q++) {
			at[q] = felt_by[q];
		}
		crowd->set("felt_by", felt);
	}
}

} // namespace sparta
