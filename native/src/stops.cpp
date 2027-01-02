// What ends a tick's contact: comrades who touch go on together (PushBackComrades), men held fast stop
// the men behind them down a press (SoldierPressStop, PressHolds, PushBackStopInto), and the edge of a
// man's ground holds off what blows left him (PushBackGround).
#include "push_back.hpp"
#include "touch.hpp"

#include <godot_cpp/core/error_macros.hpp>

using namespace godot;

namespace sparta {

namespace {

int64_t meetings = 0;
int64_t stoppings = 0;
int64_t groundings = 0;

// PressHolds
struct Holds {
	static constexpr int NONE = -1;
	Ints first;
	Ints next;
	Points way;

	explicit Holds(int n) : first(n, NONE) {}

	bool add(int i, const Vector2 &w) {
		for (int e = first[i]; e >= 0; e = next[e]) {
			if (way[e] == w) {
				return false;
			}
		}
		next.push_back(first[i]);
		way.push_back(w);
		first[i] = static_cast<int32_t>(way.size()) - 1;
		return true;
	}

	// Each of `ways`, one axis at a time.
	void add_axes(int i, const Vector2 &ways) {
		if (ways.x != 0.0f) {
			add(i, Vector2(ways.x, 0.0f));
		}
		if (ways.y != 0.0f) {
			add(i, Vector2(0.0f, ways.y));
		}
	}
};

// PushBackHold.rock_holds
Vector2 rock_holds(const Crowd &c, int i) {
	const Vector2 n = c.rock_n[i];
	Vector2 out;
	if (n == Vector2()) {
		return out;
	}
	const Vector2 p = c.pos[i];
	const double px = p.x;
	const double py = p.y;
	const double near = roundoff_at(c, p);
	for (const Rect2 &r : c.group_grown[c.group[i]]) {
		const Rect2 r_out = r.grow(near);
		const bool along_x = p.x >= r_out.position.x && p.x <= r_out.get_end().x;
		const bool along_y = p.y >= r_out.position.y && p.y <= r_out.get_end().y;
		const double off_x = n.x > 0.0f ? px - r.get_end().x : r.position.x - px;
		const double off_y = n.y > 0.0f ? py - r.get_end().y : r.position.y - py;
		if (n.x != 0.0f && along_y && std::fabs(off_x) <= near) {
			out.x = -signf(n.x);
		}
		if (n.y != 0.0f && along_x && std::fabs(off_y) <= near) {
			out.y = -signf(n.y);
		}
	}
	return out;
}

// PushBackHold.fence_holds
Vector2 fence_holds(const Crowd &c, int i) {
	const Vector2 n = c.fence_n[i];
	Vector2 out;
	if (n == Vector2()) {
		return out;
	}
	const Rect2 f = c.fence[i];
	const Vector2 p = c.pos[i];
	const double px = p.x;
	const double py = p.y;
	const double near = roundoff_at(c, p);
	const double x_off = n.x < 0.0f ? f.get_end().x - px : px - f.position.x;
	const double y_off = n.y < 0.0f ? f.get_end().y - py : py - f.position.y;
	if (n.x != 0.0f && std::fabs(x_off) <= near) {
		out.x = -n.x;
	}
	if (n.y != 0.0f && std::fabs(y_off) <= near) {
		out.y = -n.y;
	}
	return out;
}

// PushBackHold.trunk_holds, each way it finds going to `holds`
void trunk_holds(const Crowd &c, int i, Holds &holds) {
	const Vector2 p = c.pos[i];
	const double near = roundoff_at(c, p);
	for (const Vector3 &by : c.trunk_by[i]) {
		const Vector2 centre(by.x, by.y);
		const double d = dist(p, centre);
		if (d > near && std::fabs(d - by.z) <= near) {
			holds.add(i, (centre - p).normalized());
		}
	}
}

// PressHolds.of
Holds holds_of(const Crowd &c, const int32_t *pairs, const PackedInt32Array &touching) {
	Holds holds(c.n);
	for (int i = 0; i < c.n; i++) {
		if (c.down[i] == 1) {
			continue;
		}
		holds.add_axes(i, rock_holds(c, i));
		holds.add_axes(i, fence_holds(c, i));
		trunk_holds(c, i, holds);
	}
	for (int64_t m = 0; m < touching.size(); m++) {
		const int i = pairs[2 * touching[m]];
		const int j = pairs[2 * touching[m] + 1];
		if (c.team[i] != c.team[j] && c.down[i] == 0 && c.down[j] == 0) {
			holds.add(i, Vector2());
			holds.add(j, Vector2());
		}
	}
	return holds;
}

// PushBackStopInto.stop_into
bool stop_into(Crowd &c, int i, int j, const Vector2 &w) {
	if (c.down[i] == 1 || c.down[j] == 1 || !touching(c, i, j)) {
		return false;
	}
	const double ci = dot(c.vel[i], w) - maxf(0.0, dot(c.vel[j], w));
	if (ci <= 0.0) {
		return false;
	}
	c.vel[i] -= w * ci;
	return true;
}

// SoldierPressStop._against
bool against(Crowd &c, Holds &holds, int i, int j, bool stop) {
	int e = holds.first[j];
	if (e < 0 || c.down[i] == 1 || c.down[j] == 1) {
		return false;
	}
	const Vector2 toward = c.pos[j] - c.pos[i];
	bool changed = false;
	while (e >= 0) {
		const Vector2 held = holds.way[e];
		e = holds.next[e];
		const Vector2 w = held == Vector2() ? toward.normalized() : held;
		if (dot(toward, w) <= 0.0) {
			continue;
		}
		if (stop && stop_into(c, i, j, w)) {
			changed = true;
		}
		if (dot(c.step[i], w) > roundoff_at(c, c.pos[i]) && holds.add(i, held)) {
			changed = true;
		}
	}
	return changed;
}

// SoldierCombat.capped_knockback_velocity
Vector2 capped(const Vector2 &vel, const Vector2 &impulse, double speed_cap) {
	return (vel + impulse).limit_length(maxf(len(vel), speed_cap));
}

// SoldierCollision.overcomes_static_friction, with SoldierCombat.effective_mass
bool overcomes_static_friction(const Blows &b, double impulse, double speed_sq, double mass, double brace) {
	if (speed_sq > b.gate * b.gate) {
		return true;
	}
	return impulse > b.threshold * (maxf(0.0, mass) * (1.0 + b.bracing * maxf(0.0, brace)));
}

// PushBackComrades._go_together
void go_together(Crowd &c, const Blows &b, int i, int j, const Vector2 *before) {
	if (c.down[i] == 1 || c.down[j] == 1) {
		return;
	}
	const Vector2 gap = c.pos[i] - c.pos[j];
	const double d = len(gap);
	if (d <= c.k.coincident || d > touch(c, i, j) * (1.0 + 1e-4)) {
		return;
	}
	const Vector2 n = gap / d;
	const double vi = dot(c.vel[i], n);
	const double vj = dot(c.vel[j], n);
	if (vj <= vi) {
		return;
	}
	const double mi = maxf(c.mass[i], 0.01);
	const double mj = maxf(c.mass[j], 0.01);
	double together = (mi * vi + mj * vj) / (mi + mj);
	const double blow = (vj - vi) * mi * mj / (mi + mj);
	const int struck = std::fabs(vi) < std::fabs(vj) ? i : j;
	const int other = struck == i ? j : i;
	const double v_struck = struck == i ? vi : vj;
	const double v_other = struck == i ? vj : vi;
	if (c.dresses[struck] != other &&
			!overcomes_static_friction(b, blow, len_sq(before[struck]), c.mass[struck], c.brace[struck])) {
		together = v_struck;
	}
	const Vector2 gain = n * (together - v_struck);
	const double legs = c.group_legs[c.group[struck]] * (c.runs[struck] == 1 ? b.flee : 1.0);
	const Vector2 took = capped(c.vel[struck], gain, maxf(b.speed_max, legs));
	if (took != c.vel[struck] + gain) {
		together = dot(took, n);
	}
	c.vel[struck] = took;
	c.vel[other] += n * (together - v_other);
}

// PushBackGround._carry_cap
double carry_cap(const Crowd &c, int m, const Vector2 &way, double delta) {
	const Rect2 f = c.group_ground[c.group[m]];
	if (!f.has_area() || way == Vector2()) {
		return INF;
	}
	const double px = c.pos[m].x;
	const double py = c.pos[m].y;
	double room = INF;
	if (way.x > 0.0f) {
		room = minf(room, (f.get_end().x - px) / way.x);
	} else if (way.x < 0.0f) {
		room = minf(room, (f.position.x - px) / way.x);
	}
	if (way.y > 0.0f) {
		room = minf(room, (f.get_end().y - py) / way.y);
	} else if (way.y < 0.0f) {
		room = minf(room, (f.position.y - py) / way.y);
	}
	if (room < 0.0) {
		return 0.0;
	}
	double shed = c.group_shed[c.group[m]];
	if (!std::isfinite(shed)) {
		shed = c.strength[m] / maxf(c.mass[m], 0.01);
	}
	return pull_up(shed, delta, room);
}

// Whether each of `some` names one of `pairs`, and each of those two men of the crowd.
bool fit(const Crowd &c, const PackedInt32Array &pairs, const PackedInt32Array &some) {
	const int32_t *at = pairs.ptr();
	for (int64_t m = 0; m < some.size(); m++) {
		const int64_t q = some[m];
		ERR_FAIL_COND_V_MSG(q < 0 || 2 * q + 1 >= pairs.size(), false, "push-back: no such pair");
		for (const int32_t man : { at[2 * q], at[2 * q + 1] }) {
			ERR_FAIL_COND_V_MSG(man < 0 || man >= c.n, false, "push-back pairs: a man who is not in the crowd");
		}
	}
	return true;
}

} // namespace

void SpartaPushBack::go_together(const Ref<RefCounted> &crowd, const PackedInt32Array &pairs,
		const PackedInt32Array &comrades, const PackedVector2Array &before) {
	meetings++;
	Crowd c;
	c.k = constants;
	if (!c.load(crowd) || !c.load_contact(crowd) || !fit(c, pairs, comrades)) {
		return;
	}
	ERR_FAIL_COND(before.size() != c.n);
	const int32_t *at = pairs.ptr();
	for (int64_t m = 0; m < comrades.size(); m++) {
		const int64_t q = comrades[m];
		sparta::go_together(c, blows, at[2 * q], at[2 * q + 1], before.ptr());
	}
	c.store(crowd);
}

int64_t SpartaPushBack::press_stop(const Ref<RefCounted> &crowd, const PackedInt32Array &pairs,
		const PackedInt32Array &touching, const PackedByteArray &blow, const PackedByteArray &met,
		int passes) {
	stoppings++;
	Crowd c;
	c.k = constants;
	if (!c.load(crowd) || !c.load_contact(crowd) || !fit(c, pairs, touching)) {
		return 0;
	}
	// The script reads these only at the touching pairs, so longer arrays are as good.
	ERR_FAIL_COND_V(blow.size() * 2 < pairs.size() || met.size() * 2 < pairs.size(), 0);
	const int32_t *at = pairs.ptr();
	Holds holds = holds_of(c, at, touching);
	const Points was(c.vel, c.vel + c.n);
	const int64_t count = touching.size();
	int64_t looks = 0;
	// SoldierPressStop._spread
	for (int pass = 0; pass < (holds.way.empty() ? 0 : passes); pass++) {
		looks += count;
		bool changed = false;
		for (int64_t m = 0; m < count; m++) {
			const int64_t q = touching[pass % 2 == 0 ? m : count - 1 - m];
			const int i = at[2 * q];
			const int j = at[2 * q + 1];
			const bool stop = blow[q] == 0 && !(met[q] == 1 && c.vel[i] == was[i] && c.vel[j] == was[j]);
			changed = against(c, holds, i, j, stop) || changed;
			changed = against(c, holds, j, i, stop) || changed;
		}
		if (!changed) {
			break;
		}
	}
	c.store(crowd);
	PackedByteArray held_fast;
	held_fast.resize(c.n);
	for (int i = 0; i < c.n; i++) {
		held_fast.set(i, holds.first[i] >= 0 ? 1 : 0);
	}
	crowd->set("held_fast", held_fast);
	return looks;
}

void SpartaPushBack::keep_on_ground(const Ref<RefCounted> &crowd, const PackedVector2Array &before,
		double delta) {
	groundings++;
	Crowd c;
	c.k = constants;
	if (!c.load(crowd) || !c.load_contact(crowd)) {
		return;
	}
	ERR_FAIL_COND(before.size() != c.n);
	// Vector2.RIGHT, LEFT, DOWN and UP, in the script's order.
	const Vector2 axes[] = { Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1) };
	for (int m = 0; m < c.n; m++) {
		Vector2 v = c.vel[m];
		if (v == before[m] || !c.group_ground[c.group[m]].has_area()) {
			continue;
		}
		for (const Vector2 &axis : axes) {
			const double off = dot(v, axis);
			if (off <= 0.0) {
				continue;
			}
			const double most = maxf(dot(before[m], axis), carry_cap(c, m, axis, delta));
			if (off > most) {
				v -= axis * (off - most);
			}
		}
		c.vel[m] = v;
	}
	c.store(crowd);
}

Dictionary SpartaPushBack::stop_runs() const {
	Dictionary out;
	out["go_together"] = meetings;
	out["press_stop"] = stoppings;
	out["keep_on_ground"] = groundings;
	return out;
}

} // namespace sparta
