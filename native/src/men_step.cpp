// SoldierBodies.step's loop over the men.
#include "bodies.hpp"

#include <godot_cpp/core/error_macros.hpp>

using namespace godot;

namespace sparta {

namespace {

// What one unit's step reads, under the names NativeBodies.gd gives it.
struct Given {
	int n = 0;
	PackedVector2Array a_pos, a_vel, a_to_place;
	Vector2 *pos = nullptr;
	Vector2 *vel = nullptr;
	Vector2 *to_place = nullptr;

	PackedVector2Array steer, facing, slots, heads, sep, pressed;
	PackedVector2Array keep_carried, keep_bodies, keep_vels;
	PackedByteArray engaged, going_in;
	PackedInt32Array keep_leaders, keep_followers, keep_dressers, keep_dressed_start, keep_dressed_by;
	PackedInt32Array file_front, file_rear;
	Points ways; // each man's way to his slot, SoldierBodies.arrival_target

	bool keeps = false, turning = false, straight_in = false, giving_ground = false, capped = false;
	int keep_guide = -1;
	Vector2 march_vel, position;
	double delta = 0.0;
	double keep_take = 0.0, keep_contact = 0.0;
	Callable guide_pace; // NativeBodies._guide_pace
	double guide_carry = 0.0, guide_short = 0.0;
	double body_accel = 0.0, max_arrive = 0.0, back_fraction = 0.0;
	double turn_rate = 0.0, mass = 0.0, top_speed = 0.0;
	double march_budget = 0.0, share_from = 0.0, share_full = 0.0;
	double arrive_eps = 0.0, min_dist = 0.0, rest_speed = 0.0, follow_dist = 0.0, follow_side = 0.0;
	double friction = 0.0, friction_boost = 0.0, friction_reference = 1.0;

	PackedFloat32Array ground; // the share of his pace each man's own ground lets him make
	double hard = 0.0; // the pace he works at on it, OwnGround.pace

	std::vector<Rect2> trunks; // where a trunk or boulder may stand within a man's look
	Callable way_round; // StepRound.way, which turns him round it by the engine's own sines
	Variant standing;
	double body_radius = 0.0, look = 0.0, walk_speed = 0.0;

	bool load(const Dictionary &d);
	void hold();
	double pace_of_the_guide();
	bool load_keeping(const Dictionary &d);
	bool load_ways(const Dictionary &d);
};

bool Given::load_keeping(const Dictionary &d) {
	keep_carried = d["carried"];
	keep_bodies = d["bodies"];
	keep_vels = d["vels"];
	keep_leaders = d["leaders"];
	keep_followers = d["followers"];
	keep_dressers = d["dressers"];
	keep_dressed_start = d["dressed_start"];
	keep_dressed_by = d["dressed_by"];
	ERR_FAIL_COND_V(keep_carried.size() != n || keep_bodies.size() != n || keep_vels.size() != n, false);
	ERR_FAIL_COND_V(keep_leaders.size() != n || keep_followers.size() != n ||
					keep_dressers.size() != n || keep_dressed_start.size() != n + 1,
			false);
	int32_t before = 0;
	for (int i = 0; i <= n; i++) {
		ERR_FAIL_COND_V(keep_dressed_start[i] < before, false);
		before = keep_dressed_start[i];
	}
	ERR_FAIL_COND_V(before > keep_dressed_by.size(), false);
	return true;
}

// The straight way to his slot for each man but the far ones, whose ways the script worked out.
bool Given::load_ways(const Dictionary &d) {
	const PackedInt32Array far = d["far"];
	const PackedVector2Array far_ways = d["far_ways"];
	ERR_FAIL_COND_V(far.size() != far_ways.size(), false);
	ways.resize(n);
	for (int i = 0; i < n; i++) {
		ways[i] = slots[i] - a_pos[i];
	}
	for (int64_t k = 0; k < far.size(); k++) {
		ERR_FAIL_INDEX_V(far[k], n, false);
		ways[far[k]] = far_ways[k];
	}
	return true;
}

bool Given::load(const Dictionary &d) {
	a_pos = d["pos"];
	a_vel = d["vel"];
	n = static_cast<int>(a_pos.size());
	steer = d["steer"];
	facing = d["facing"];
	slots = d["slots"];
	heads = d["heads"];
	engaged = d["engaged"];
	sep = d["sep"];
	pressed = d["pressed"];
	going_in = d["going_in"];
	file_front = d["file_front"];
	file_rear = d["file_rear"];
	ERR_FAIL_COND_V(a_vel.size() != n || steer.size() != n || facing.size() != n || slots.size() != n ||
					heads.size() != n || engaged.size() != n,
			false);
	ERR_FAIL_COND_V(!sep.is_empty() && sep.size() != n, false);
	ERR_FAIL_COND_V(file_front.size() == n && file_rear.size() != n, false);
	keeps = d["keeps"];
	keep_guide = d["keep_guide"];
	if ((keeps && !load_keeping(d["keeping"])) || !load_ways(d)) {
		return false;
	}
	ground = d["ground"];
	ERR_FAIL_COND_V(!ground.is_empty() && ground.size() != n, false);
	hard = d["hard"];
	trunks = plain_rects(d["trunks"]);
	way_round = d["way_round"];
	standing = d["standing"];
	body_radius = d["body_radius"];
	look = d["look"];
	walk_speed = d["walk_speed"];
	turning = d["turning"];
	straight_in = d["straight_in"];
	giving_ground = d["giving_ground"];
	capped = d["capped"];
	march_vel = d["march_vel"];
	position = d["position"];
	delta = d["delta"];
	keep_take = d["keep_take"];
	keep_contact = d["keep_contact"];
	guide_pace = d["guide_pace"];
	guide_carry = d["guide_carry"];
	guide_short = d["guide_short"];
	body_accel = d["body_accel"];
	max_arrive = d["max_arrive"];
	back_fraction = d["back_fraction"];
	turn_rate = d["turn_rate"];
	mass = d["mass"];
	top_speed = d["top_speed"];
	march_budget = d["march_budget"];
	share_from = d["share_from"];
	share_full = d["share_full"];
	arrive_eps = d["arrive_eps"];
	min_dist = d["min_dist"];
	rest_speed = d["rest_speed"];
	follow_dist = d["follow_dist"];
	follow_side = d["follow_side"];
	friction = d["friction"];
	friction_boost = d["friction_boost"];
	friction_reference = d["friction_reference"];
	a_to_place = d["to_place"];
	ERR_FAIL_COND_V(a_to_place.size() != n, false);
	hold();
	return true;
}

// Point at the arrays, which are copied first where a script holds them too.
void Given::hold() {
	pos = a_pos.ptrw();
	vel = a_vel.ptrw();
	to_place = a_to_place.ptrw();
}

// The guide's pace, asked when his turn comes, with the men as they then stand: the answer may hang on
// where those before him have stepped to, and asking it leaves its mark on the unit.
double Given::pace_of_the_guide() {
	const double pace = guide_pace.call(a_pos, a_vel, a_to_place);
	hold();
	return pace;
}

// SoldierCollision.apply_kinetic_friction
Vector2 after_friction(const Given &g, const Vector2 &v) {
	if (len_sq(v) < 0.0001) {
		return Vector2();
	}
	const double fraction = minf(1.0, len(v) / g.friction_reference);
	double factor = g.friction + g.friction_boost * (1.0 - fraction);
	factor *= 1.0 / maxf(0.01, g.mass);
	return v * (1.0 - minf(1.0, factor * g.delta));
}

// SoldierBodies.march_share_frac
double march_share(double d, double lo, double hi) {
	if (d <= lo) {
		return 0.0;
	}
	if (hi <= lo || d >= hi) {
		return 1.0;
	}
	return (d - lo) / (hi - lo);
}

// SoldierKeepingGuide.turn_first
Vector2 turn_first(const Vector2 &vel, const Vector2 &desired, double accel, double delta) {
	const double budget = accel * delta;
	const double speed = len(desired);
	if (speed == 0.0) {
		return vel.move_toward(desired, budget);
	}
	const Vector2 way = desired / speed;
	const Vector2 turned = vel.move_toward(way * clampf(dot(vel, way), 0.0, speed), budget);
	return turned.move_toward(desired, maxf(0.0, budget - dist(vel, turned)));
}

// SoldierBodies.carried_on
bool carried_on(const Vector2 &vel, const Vector2 &landed, double gain) {
	return len(landed) <= (dot(vel, landed) >= 0.0 ? len(vel) : 0.0) + gain;
}

// SoldierBodies.closing_on
Vector2 closing_on(const Vector2 &my_pos, const Vector2 &vel, const Vector2 &other_pos,
		const Vector2 &other_vel, double contact) {
	const Vector2 gap = other_pos - my_pos;
	const double d = len(gap);
	if (d >= contact || d <= 0.0) {
		return Vector2();
	}
	const Vector2 toward = gap / d;
	return toward * maxf(0.0, dot(vel, toward) - maxf(0.0, dot(other_vel, toward)));
}

// SoldierBodies._cap_body_speed_vec
Vector2 cap_speed(const Vector2 &vel, const Vector2 &facing, double jog, double back_fraction) {
	if (len_sq(facing) < 0.0001) {
		return vel.limit_length(jog);
	}
	const double forward = dot(vel, facing);
	if (forward >= 0.0) {
		return vel.limit_length(jog);
	}
	const double back_cap = jog * back_fraction;
	Vector2 along = facing * forward;
	const Vector2 side = vel - along;
	if (len_sq(along) > back_cap * back_cap) {
		along = along.normalized() * back_cap;
	}
	return (along + side).limit_length(jog);
}

// SoldierBodies.with_contact
Vector2 with_contact(const Vector2 &vel, const Vector2 &shove, double cap) {
	if (len_sq(vel + shove) <= cap * cap) {
		return vel + shove;
	}
	if (len_sq(shove) >= cap * cap) {
		return shove.limit_length(cap);
	}
	const double a = len_sq(vel);
	const double b = dot(vel, shove);
	const double c = len_sq(shove) - cap * cap;
	const double s = (-b + std::sqrt(b * b - a * c)) / a;
	return vel * clampf(s, 0.0, 1.0) + shove;
}

// PushBackDress._yield_to
Vector2 yield_to(const Vector2 &want, const Vector2 &press) {
	const double pace = len(press);
	if (pace <= 0.0) {
		return want;
	}
	const Vector2 way = press / pace;
	return want + way * maxf(0.0, pace - dot(want, way));
}

// What man `i`, who keeps on another, carries of that man's step, less the share of his offset he
// takes up (keep_part in the script).
Vector2 keeping_part(const Given &g, int i) {
	const Vector2 off = g.slots[i] - g.pos[i];
	const double off_len = len(off);
	const Vector2 carried = g.keep_carried[i];
	if (!(off_len > g.min_dist && g.delta > 0.0)) {
		return carried;
	}
	double s = minf(g.keep_take,
			minf(g.max_arrive, std::sqrt(2.0 * g.body_accel * off_len)) * g.delta / off_len);
	const double along = dot(carried, off) / off_len;
	if (along > 0.0 && off_len / g.delta > along) {
		s = minf(s,
				(std::sqrt(along * along + 2.0 * g.body_accel * off_len) - along) /
						(off_len / g.delta - along));
	}
	const Vector2 onto = off / g.delta - carried;
	const double a = len_sq(onto);
	const double b = dot(carried, onto);
	const double cap = maxf(len(carried), g.max_arrive);
	const double c = len_sq(carried) - cap * cap;
	if (a > 0.0) {
		s = clampf((-b + std::sqrt(maxf(0.0, b * b - a * c))) / a, 0.0, s);
	}
	return carried + onto * s;
}

// The lane follower's cap: man `i` goes no faster than `other`, close before him in his file.
void hold_behind(const Given &g, int i, int other, const Vector2 &way, double &my_speed,
		Vector2 &step_vel, Vector2 &new_vel) {
	if (other < 0 || other >= g.n) {
		return;
	}
	const Vector2 to_him = g.pos[other] - g.pos[i];
	const double ahead = dot(to_him, way);
	if (!(ahead > 0.0 && ahead < g.follow_dist && std::fabs(cross(to_him, way)) < g.follow_side)) {
		return;
	}
	const double his = maxf(0.0, dot(g.vel[other], way));
	if (my_speed > his) {
		const double excess = my_speed - his;
		step_vel -= way * excess;
		new_vel -= way * excess;
		my_speed = his;
	}
}

// A man keeping on his men does not walk into those beside him in his file and rank. The guide's kept
// speed is trimmed by its own way toward each, as he may have stopped on his mark by a step of another.
void hold_off_neighbours(const Given &g, int i, Vector2 &step_vel, Vector2 &new_vel) {
	const int first = g.keep_dressed_start[i];
	const int last = g.keep_dressed_start[i + 1];
	const int before[3] = { g.keep_leaders[i], g.keep_followers[i], g.keep_dressers[i] };
	for (int side = 0; side < 3 + last - first; side++) {
		const int other = side < 3 ? before[side] : g.keep_dressed_by[first + side - 3];
		if (other >= 0 && other < g.n) {
			const Vector2 closing = closing_on(g.keep_bodies[i], step_vel, g.keep_bodies[other],
					g.keep_vels[other], g.keep_contact);
			step_vel -= closing;
			new_vel -= i != g.keep_guide ? closing
										 : closing_on(g.keep_bodies[i], new_vel, g.keep_bodies[other],
												   g.keep_vels[other], g.keep_contact);
		}
	}
}

// The velocity man `i` steers at once his own ground and the trunks and boulders have had their say.
Vector2 over_the_ground(const Given &g, int i, Vector2 desired, const Vector2 &carried) {
	if (!g.ground.is_empty() && g.ground[i] < 1.0f) {
		desired = desired.limit_length(g.hard * g.ground[i]);
	}
	for (const Rect2 &r : g.trunks) {
		if (r.has_point(g.pos[i])) {
			return g.way_round.call(g.standing, g.pos[i], desired, g.body_radius, g.look, g.to_place[i],
					len(carried) <= g.rest_speed, g.walk_speed);
		}
	}
	return desired;
}

// One man's tick. Returns whether he moves visibly.
bool step_man(Given &g, int i) {
	const Vector2 pos = g.pos[i];
	const double delta = g.delta;
	const bool engaged = g.engaged[i] == 1;
	const Vector2 steer = g.steer[i];
	g.to_place[i] = g.heads[i] - pos;

	const bool keeps_i = g.keeps && !engaged;
	const bool keeper = keeps_i && i != g.keep_guide;
	const bool goes_in = i < g.going_in.size() && g.going_in[i] != 0;
	Vector2 feed_forward =
			keeps_i || (engaged && !g.giving_ground) ? steer : g.march_vel + steer;
	const double arrive_cap = keeps_i && !keeper ? g.pace_of_the_guide() : g.max_arrive;
	const Vector2 own_slot = g.slots[i];
	if (g.turn_rate != 0.0 && !engaged && !keeps_i) {
		const Vector2 arm = own_slot - g.position;
		feed_forward += Vector2(-arm.y, arm.x) * g.turn_rate;
	}
	Vector2 to_slot;
	if (!g.turning) {
		to_slot = keeps_i || goes_in || g.straight_in ? g.heads[i] - pos : g.ways[i];
	}

	Vector2 desired = feed_forward;
	const double away = len(to_slot);
	if (keeper) {
		desired += keeping_part(g, i);
		if (i < g.pressed.size()) {
			desired = yield_to(desired, g.pressed[i]);
		}
	} else if (away > g.arrive_eps) {
		const bool on_guide = keeps_i && i == g.keep_guide;
		const double carry = on_guide ? g.guide_carry : 0.0;
		const double left = on_guide ? maxf(0.0, away - g.guide_short) : away;
		double speed = minf(arrive_cap, std::sqrt(carry * carry + 2.0 * g.body_accel * left));
		if (delta > 0.0) {
			speed = minf(speed, away / delta);
		}
		desired += (to_slot / away) * speed;
	} else if (away > g.min_dist && delta > 0.0) {
		desired += (to_slot / away) * (away / delta);
	}

	if (!engaged) {
		desired = over_the_ground(g, i, desired, keeper ? g.keep_carried[i] : feed_forward);
	}

	const double speed_before = len(g.vel[i]);
	const Vector2 damped = after_friction(g, g.vel[i]);
	double accel = g.body_accel;
	if (!engaged && g.march_budget > 0.0 && !keeps_i) {
		accel += g.march_budget * march_share(dist(own_slot, pos), g.share_from, g.share_full);
	}
	Vector2 new_vel;
	if (keeps_i && !keeper) {
		new_vel = turn_first(damped, desired, accel, delta);
	} else {
		new_vel = damped.move_toward(desired, accel * delta);
	}

	Vector2 step_vel = new_vel;
	if (!g.turning && delta > 0.0 && away > g.min_dist && !keeper) {
		const Vector2 dir = to_slot / away;
		const Vector2 arrival = new_vel - (feed_forward - steer) - dir * maxf(0.0, dot(steer, dir));
		const double inbound = dot(arrival, dir);
		const double max_inbound = away / delta;
		if (inbound >= max_inbound && carried_on(g.vel[i], new_vel - dir * inbound, accel * delta)) {
			step_vel -= dir * (inbound - max_inbound);
			new_vel = step_vel - dir * max_inbound;
		}
	}
	if (keeps_i) {
		hold_off_neighbours(g, i, step_vel, new_vel);
	} else if (g.file_front.size() == g.n) {
		const double speed_sq = len_sq(step_vel);
		if (speed_sq > 0.01) {
			double my_speed = std::sqrt(speed_sq);
			const Vector2 way = step_vel / my_speed;
			hold_behind(g, i, g.file_front[i], way, my_speed, step_vel, new_vel);
			hold_behind(g, i, g.file_rear[i], way, my_speed, step_vel, new_vel);
		}
	}
	const Vector2 sep = g.sep.is_empty() ? Vector2() : g.sep[i];
	if (sep != Vector2()) {
		step_vel += sep;
	}
	if (g.capped && !keeps_i) {
		const double back = g.back_fraction * g.max_arrive / maxf(g.max_arrive, g.min_dist);
		step_vel = cap_speed(step_vel, g.facing[i], g.max_arrive, back);
		new_vel = cap_speed(new_vel, g.facing[i], g.max_arrive, back);
	}
	const double ceiling = maxf(g.top_speed, speed_before);
	g.vel[i] = new_vel.limit_length(ceiling);
	g.pos[i] += with_contact(step_vel - sep, sep, ceiling) * delta;
	return len_sq(g.vel[i]) > g.rest_speed * g.rest_speed;
}

} // namespace

Dictionary SpartaBodies::step(const Dictionary &given) {
	Given g;
	Dictionary out;
	if (!g.load(given)) {
		return out;
	}
	bool moved = false;
	for (int i = 0; i < g.n; i++) {
		moved = step_man(g, i) || moved;
	}
	out["pos"] = g.a_pos;
	out["vel"] = g.a_vel;
	out["to_place"] = g.a_to_place;
	out["moved"] = moved;
	return out;
}

} // namespace sparta
