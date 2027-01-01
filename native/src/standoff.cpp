// The standoff between men of one unit (SoldierBodies._separate_same_unit), and the readings of rock
// and of a man's place that SoldierBodies.step takes of every man.
#include "bodies.hpp"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

#include <unordered_map>
#include <utility>

using namespace godot;

namespace sparta {

namespace {

constexpr double TURN = 6.28318530717958647692528676655900577; // GDScript's TAU

using Cell = std::pair<int64_t, int64_t>;

struct CellHash {
	size_t operator()(const Cell &c) const {
		return static_cast<size_t>((static_cast<uint64_t>(c.first) * 0x9E3779B97F4A7C15ull) ^
				(static_cast<uint64_t>(c.second) * 0xC2B2AE3D27D4EB4Full));
	}
};

// Whether man `i` lives, holds formation and stands out of the fight, so that he keeps his distance.
bool stands_off(const PackedFloat32Array &hp, const PackedByteArray &broken,
		const PackedByteArray &engaged, int64_t i) {
	return !(i < hp.size() && hp[i] <= 0.0f) && !(i < broken.size() && broken[i] != 0) &&
			!(i < engaged.size() && engaged[i] == 1);
}

// The way a man goes from another on the very same spot. The engine turns it, since its sine and
// the one linked here may round differently.
Vector2 tie_break(int lower, int directions) {
	const double angle = static_cast<double>(lower % directions) / static_cast<double>(directions) * TURN;
	const Vector2 turned = Variant(Vector2(1.0, 0.0)).call("rotated", angle);
	return -turned;
}

enum Pass { ANY_OFF_SLOT, SETTLED, STANDOFF, INSIDE, ON_OR_INSIDE, WITHIN, PASSES };
constexpr const char *PASS_NAMES[PASSES] = { "any_off_slot", "settled", "standoff", "inside",
	"on_or_inside", "within" };
int64_t ran[PASSES] = {};

} // namespace

std::vector<Rect2> plain_rects(const TypedArray<Rect2> &rects) {
	std::vector<Rect2> out;
	for (int r = 0; r < rects.size(); r++) {
		out.push_back(rects[r]);
	}
	return out;
}

PackedInt32Array SpartaBodies::far_from_slot(const PackedVector2Array &pos,
		const PackedVector2Array &slots, const PackedByteArray &broken, int n, double near_sq) {
	PackedInt32Array out;
	ERR_FAIL_COND_V(pos.size() < n || slots.size() < n, out);
	for (int i = 0; i < n; i++) {
		if (i < broken.size() && broken[i] != 0) {
			continue;
		}
		if (!(len_sq(slots[i] - pos[i]) <= near_sq)) {
			out.append(i);
		}
	}
	return out;
}

bool SpartaBodies::any_off_slot(const PackedVector2Array &pos, const PackedVector2Array &slots,
		const PackedFloat32Array &hp, const PackedByteArray &broken, const PackedByteArray &engaged,
		int n, double off_sq) {
	ran[ANY_OFF_SLOT]++;
	ERR_FAIL_COND_V(pos.size() < n, false);
	const int64_t last = std::min(static_cast<int64_t>(n), slots.size());
	for (int64_t i = 0; i < last; i++) {
		if (stands_off(hp, broken, engaged, i) && len_sq(pos[i] - slots[i]) > off_sq) {
			return true;
		}
	}
	return false;
}

PackedByteArray SpartaBodies::settled(const PackedVector2Array &pos, const PackedVector2Array &slots,
		const PackedFloat32Array &hp, const PackedByteArray &broken, const PackedByteArray &engaged,
		int n, double near_sq) {
	ran[SETTLED]++;
	PackedByteArray out;
	ERR_FAIL_COND_V(pos.size() < n, out);
	out.resize(n);
	uint8_t *at = out.ptrw();
	bool any_off = false;
	for (int i = 0; i < n; i++) {
		const bool asked = stands_off(hp, broken, engaged, i);
		at[i] = asked && i < slots.size() && len_sq(pos[i] - slots[i]) <= near_sq ? 1 : 0;
		any_off = any_off || (asked && at[i] == 0);
	}
	return any_off ? out : PackedByteArray();
}

PackedVector2Array SpartaBodies::standoff(const PackedVector2Array &pos, const PackedVector2Array &vel,
		const PackedFloat32Array &hp, const PackedByteArray &broken, const PackedByteArray &engaged,
		const PackedByteArray &settled, const Ref<RefCounted> &off_place, const Dictionary &given) {
	ran[STANDOFF]++;
	const int n = static_cast<int>(settled.size());
	PackedVector2Array out;
	out.resize(n);
	Vector2 *sep = out.ptrw();
	std::fill(sep, sep + n, Vector2());
	ERR_FAIL_COND_V(pos.size() < n || off_place.is_null(), out);
	const double min_sep = given["min_sep"];
	const double push_speed = given["push_speed"];
	const double stop_cap = given["stop_cap"];
	const double contact_sep = given["contact_sep"];
	const double min_dist = given["min_dist"];
	const int directions = given["directions"];
	const double inv_min_sep = 1.0 / min_sep;
	const double min_sep_sq = min_sep * min_sep;
	const bool has_vel = vel.size() == n;

	std::unordered_map<Cell, Ints, CellHash> cells;
	std::vector<Cell> cell_of(n);
	Bytes counts(n);
	for (int i = 0; i < n; i++) {
		counts[i] = stands_off(hp, broken, engaged, i) ? 1 : 0;
		if (counts[i] != 0) {
			cell_of[i] = { floori(pos[i].x * inv_min_sep), floori(pos[i].y * inv_min_sep) };
			cells[cell_of[i]].push_back(i);
		}
	}
	Points stops(n);
	const auto meet = [&](int i, int j) {
		const Vector2 offset = pos[i] - pos[j];
		const double d_sq = len_sq(offset);
		if (d_sq >= min_sep_sq) {
			return;
		}
		const double d = std::sqrt(d_sq);
		const double overlap = (min_sep - d) * inv_min_sep;
		const Vector2 axis = d > min_dist ? offset / d : tie_break(i, directions);
		const Vector2 push = axis * (push_speed * overlap);
		Vector2 stop;
		if (d < contact_sep && has_vel) {
			const double closing = dot(vel[j] - vel[i], axis);
			if (closing > 0.0 &&
					(bool(off_place->call("is_off", i)) || bool(off_place->call("is_off", j)))) {
				stop = axis * (closing * 0.5);
			}
		}
		stops[i] += stop;
		stops[j] -= stop;
		sep[i] += push;
		sep[j] -= push;
	};
	for (int i = 0; i < n; i++) {
		if (counts[i] == 0) {
			continue;
		}
		for (int dx = -1; dx < 2; dx++) {
			for (int dy = -1; dy < 2; dy++) {
				const auto cell = cells.find({ cell_of[i].first + dx, cell_of[i].second + dy });
				if (cell == cells.end()) {
					continue;
				}
				for (const int j : cell->second) {
					if (j > i && !(settled[i] == 1 && settled[j] == 1)) {
						meet(i, j);
					}
				}
			}
		}
	}
	for (int i = 0; i < n; i++) {
		if (len_sq(sep[i]) > push_speed * push_speed) {
			sep[i] = sep[i].limit_length(push_speed);
		}
		if (len_sq(stops[i]) > stop_cap * stop_cap) {
			stops[i] = stops[i].limit_length(stop_cap);
		}
		sep[i] += stops[i];
	}
	return out;
}

PackedByteArray SpartaBodies::inside(const PackedVector2Array &pos, const TypedArray<Rect2> &rects) {
	ran[INSIDE]++;
	const std::vector<Rect2> all = plain_rects(rects);
	PackedByteArray out;
	out.resize(pos.size());
	uint8_t *at = out.ptrw();
	for (int64_t i = 0; i < pos.size(); i++) {
		const Vector2 p = pos[i];
		at[i] = 0;
		for (const Rect2 &r : all) {
			const Vector2 end = r.get_end();
			if (p.x > r.position.x && p.x < end.x && p.y > r.position.y && p.y < end.y) {
				at[i] = 1;
				break;
			}
		}
	}
	return out;
}

PackedInt32Array SpartaBodies::on_or_inside(const PackedVector2Array &pos,
		const TypedArray<Rect2> &rects, const PackedByteArray &leave_out) {
	ran[ON_OR_INSIDE]++;
	const std::vector<Rect2> all = plain_rects(rects);
	PackedInt32Array out;
	for (int64_t i = 0; i < pos.size(); i++) {
		if (i < leave_out.size() && leave_out[i] != 0) {
			continue;
		}
		const Vector2 p = pos[i];
		for (const Rect2 &r : all) {
			const Vector2 end = r.get_end();
			if (p.x >= r.position.x && p.x <= end.x && p.y >= r.position.y && p.y <= end.y) {
				out.append(static_cast<int32_t>(i));
				break;
			}
		}
	}
	return out;
}

PackedInt32Array SpartaBodies::within(const PackedVector2Array &pos, const TypedArray<Rect2> &rects,
		int n) {
	ran[WITHIN]++;
	const std::vector<Rect2> all = plain_rects(rects);
	PackedInt32Array out;
	ERR_FAIL_COND_V(pos.size() < n, out);
	for (int i = 0; i < n; i++) {
		if (std::any_of(all.begin(), all.end(), [&](const Rect2 &r) { return r.has_point(pos[i]); })) {
			out.append(i);
		}
	}
	return out;
}

Dictionary SpartaBodies::runs() const {
	Dictionary out;
	for (int p = 0; p < PASSES; p++) {
		out[PASS_NAMES[p]] = ran[p];
	}
	return out;
}

void SpartaBodies::_bind_methods() {
	ClassDB::bind_method(D_METHOD("step", "given"), &SpartaBodies::step);
	ClassDB::bind_method(D_METHOD("far_from_slot", "pos", "slots", "broken", "n", "near_sq"),
			&SpartaBodies::far_from_slot);
	ClassDB::bind_method(D_METHOD("runs"), &SpartaBodies::runs);
	ClassDB::bind_method(
			D_METHOD("any_off_slot", "pos", "slots", "hp", "broken", "engaged", "n", "off_sq"),
			&SpartaBodies::any_off_slot);
	ClassDB::bind_method(
			D_METHOD("settled", "pos", "slots", "hp", "broken", "engaged", "n", "near_sq"),
			&SpartaBodies::settled);
	ClassDB::bind_method(D_METHOD("standoff", "pos", "vel", "hp", "broken", "engaged", "settled",
								 "off_place", "given"),
			&SpartaBodies::standoff);
	ClassDB::bind_method(D_METHOD("inside", "pos", "rects"), &SpartaBodies::inside);
	ClassDB::bind_method(D_METHOD("on_or_inside", "pos", "rects", "leave_out"),
			&SpartaBodies::on_or_inside);
	ClassDB::bind_method(D_METHOD("within", "pos", "rects", "n"), &SpartaBodies::within);
}

} // namespace sparta
