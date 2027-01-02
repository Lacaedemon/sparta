#include "push_back.hpp"

#include "passes.hpp"

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

namespace sparta {

void SpartaPushBack::configure(double coincident, double roundoff, double rest_speed) {
	constants.coincident = coincident;
	constants.roundoff = roundoff;
	constants.rest_speed = rest_speed;
}

void SpartaPushBack::configure_blows(double gate, double threshold, double bracing,
		double speed_max, double flee) {
	blows = { gate, threshold, bracing, speed_max, flee };
}

PackedInt32Array SpartaPushBack::pairs(const Ref<RefCounted> &crowd, const Ref<RefCounted> &grid,
		const PackedFloat32Array &reach, const PackedFloat32Array &span) {
	PackedInt32Array out;
	read_off_grid = 0;
	Crowd c;
	c.k = constants;
	Grid g;
	if (!c.load(crowd) || !g.load(grid, c.n)) {
		return out;
	}
	ERR_FAIL_COND_V(reach.size() != c.n || span.size() != c.n, out);
	const Ints found = pairs_in_reach(c, g, reach.ptr(), span.ptr());
	out.resize(static_cast<int64_t>(found.size()));
	std::copy(found.begin(), found.end(), out.ptrw());
	read_off_grid = g.seen;
	return out;
}

void SpartaPushBack::stop_short(const Ref<RefCounted> &crowd, const PackedInt32Array &pairs,
		double delta, const Ref<RefCounted> &grid, double look, double longest, int rounds) {
	read_off_grid = 0;
	Crowd c;
	c.k = constants;
	Grid g;
	if (!c.load(crowd) || !g.load(grid, c.n)) {
		return;
	}
	const Ints both(pairs.ptr(), pairs.ptr() + pairs.size());
	ERR_FAIL_COND(both.size() % 2 != 0);
	for (const int32_t m : both) {
		ERR_FAIL_COND_MSG(m < 0 || m >= c.n, "push-back pairs: a man who is not in the crowd");
	}
	sparta::stop_short(c, both, delta, g, look, longest, rounds);
	c.store(crowd);
	read_off_grid = g.seen;
}

int64_t SpartaPushBack::candidates() const {
	return read_off_grid;
}

void SpartaPushBack::_bind_methods() {
	ClassDB::bind_method(D_METHOD("configure", "coincident", "roundoff", "rest_speed"),
			&SpartaPushBack::configure);
	ClassDB::bind_method(D_METHOD("pairs", "crowd", "grid", "reach", "span"),
			&SpartaPushBack::pairs);
	ClassDB::bind_method(
			D_METHOD("stop_short", "crowd", "pairs", "delta", "grid", "look", "longest", "rounds"),
			&SpartaPushBack::stop_short);
	ClassDB::bind_method(D_METHOD("touching", "crowd", "pairs"), &SpartaPushBack::touching);
	ClassDB::bind_method(D_METHOD("felt_lists", "crowd", "firsts"), &SpartaPushBack::felt_lists);
	ClassDB::bind_method(D_METHOD("felt_runs"), &SpartaPushBack::felt_runs);
	ClassDB::bind_method(
			D_METHOD("configure_blows", "gate", "threshold", "bracing", "speed_max", "flee"),
			&SpartaPushBack::configure_blows);
	ClassDB::bind_method(D_METHOD("go_together", "crowd", "pairs", "comrades", "before"),
			&SpartaPushBack::go_together);
	ClassDB::bind_method(
			D_METHOD("press_stop", "crowd", "pairs", "touching", "blow", "met", "passes"),
			&SpartaPushBack::press_stop);
	ClassDB::bind_method(D_METHOD("keep_on_ground", "crowd", "before", "delta"),
			&SpartaPushBack::keep_on_ground);
	ClassDB::bind_method(D_METHOD("stop_runs"), &SpartaPushBack::stop_runs);
	ClassDB::bind_method(D_METHOD("candidates"), &SpartaPushBack::candidates);
}

} // namespace sparta
