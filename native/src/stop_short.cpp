#include "passes.hpp"
#include "touch.hpp"

namespace sparta {

namespace {

// PushBackDoubt._standing
Bytes standing_men(const Crowd &c, const Points &want, double delta) {
	Bytes out(c.n, 0);
	for (int m = 0; m < c.n; m++) {
		const double past = dot(want[m], want[m] - c.place[m]);
		if (past <= len(want[m]) * roundoff(c, m) && on_place(c, m, delta)) {
			out[m] = 1;
		}
	}
	return out;
}

// PushBackWedge._share_before
double share_before(const Vector2 &from, const Vector2 &step, double off) {
	const double toward = -dot(from, step);
	if (toward <= 0.0) {
		return 1.0;
	}
	const double outside = len_sq(from) - off * off;
	const double root = toward * toward - len_sq(step) * outside;
	if (root <= 0.0) {
		return 1.0;
	}
	return clampf((toward - std::sqrt(root)) / len_sq(step), 0.0, 1.0);
}

// PushBackWedge._clear_share
double clear_share(const Crowd &c, int i, int j) {
	const Vector2 apart = c.start[i] - c.start[j];
	const double off = minf(touch(c, i, j), len(apart));
	const Vector2 step = c.pos[i] - c.start[i];
	return maxf(share_before(apart, step, off), share_before(apart - c.step[j], step, off));
}

// PushBackLanes._meeting
bool meeting(const Crowd &c, int i, int j, const Points &want) {
	const Vector2 apart = c.start[j] - c.start[i];
	const double t = touch(c, i, j);
	return dot(want[i], want[j]) < 0.0 && dot(want[i], apart) > 0.0 && dot(want[j], apart) < 0.0 &&
			std::fabs(cross(apart, want[i].normalized())) < t &&
			std::fabs(cross(apart, want[j].normalized())) < t;
}

// PushBackLanes._up_to
Vector2 up_to(const Crowd &c, int i, int j, const Points &walked) {
	const Vector2 apart = c.start[i] - c.start[j];
	const Vector2 mine = walked[i] - c.start[i];
	const Vector2 both = mine - (walked[j] - c.start[j]);
	return c.start[i] + mine * share_before(apart, both, minf(touch(c, i, j), len(apart)));
}

// PushBackStopShort._stop
bool stop(Crowd &c, int i, int j) {
	if (c.stops[i] == 0 || c.dresses[j] == i) {
		return false;
	}
	const double over = excess(c, i, j);
	if (over <= roundoff(c, i)) {
		return false;
	}
	const Vector2 n = stop_normal(c, i, j); // from j toward i
	c.pos[i] += n * over;
	const double closing = -dot(c.vel[i], n) - maxf(0.0, -dot(c.seen[j], n));
	if (closing > 0.0) {
		c.vel[i] += n * closing;
	}
	return true;
}

// PushBackWedge._halt_wedged
void halt_wedged(Crowd &c, const Ints &pairs, const Bytes &cut, const Points &want,
		const Ints &rush) {
	if (std::find(cut.begin(), cut.end(), 1) == cut.end()) {
		return; // nobody stopped short
	}
	Ints stopped(c.n, 0); // how many comrades each man stopped short of
	for (size_t k = 0; k < pairs.size(); k++) {
		stopped[pairs[k]] += cut[k];
	}
	std::vector<float> share(c.n, 1.0f); // 32-bit, as the script keeps it
	for (size_t k = 0; k < pairs.size(); k++) {
		const int i = pairs[k];
		const int j = pairs[k ^ 1];
		if (stopped[i] >= 2 && c.team[i] == c.team[j] && c.down[i] == 0 && c.down[j] == 0 &&
				rush[i] != j && c.dresses[j] != i && excess(c, i, j) > roundoff(c, i)) {
			share[i] = minf(share[i], clear_share(c, i, j));
		}
	}
	for (int i = 0; i < c.n; i++) {
		if (stopped[i] < 2) {
			continue;
		}
		if (dot(c.pos[i] - c.start[i], want[i]) <= 0.0) {
			share[i] = 0.0f;
		}
		if (share[i] < 1.0f) {
			c.pos[i] = c.start[i] + (c.pos[i] - c.start[i]) * share[i];
			c.vel[i] *= share[i];
		}
	}
}

// PushBackWedge._coming_off_place
bool coming_off_place(const Crowd &c, const Points &want, int o, int m) {
	return c.place[m] != Vector2() &&
			dist(c.start[o], c.start[m] + c.place[m]) < touch(c, o, m) &&
			dot(want[o], c.start[m] - c.start[o]) > 0.0;
}

// PushBackWedge._passing
bool passing(const Crowd &c, int i, int j, const Points &want) {
	if (dot(want[i], want[j]) >= 0.0) {
		return false;
	}
	return dot(way_of(c, i, want), way_of(c, j, want)) < 0.0 || coming_off_place(c, want, j, i) ||
			coming_off_place(c, want, i, j);
}

// PushBackBeside._keep_beside, for one pair
void keep_beside(Crowd &c, int i, int j, const Points &want, const Bytes &standing) {
	if (dot(want[i], want[j]) >= 0.0 || c.team[i] != c.team[j] || c.down[i] == 1 ||
			c.down[j] == 1 || standing[i] == 1 || standing[j] == 1 || !passing(c, i, j, want)) {
		return;
	}
	Vector2 travel = want[i] - want[j];
	const double t_len = len(travel);
	if (t_len <= 0.0) {
		return;
	}
	travel /= t_len;
	if (dot(c.start[j] - c.start[i], travel) <= -touch(c, i, j)) {
		return; // past each other
	}
	for (int side = 0; side < 2; side++) {
		const int m = side == 0 ? i : j;
		const int o = side == 0 ? j : i;
		if (c.stops[m] == 0) {
			continue;
		}
		const Vector2 lane = want[o].normalized();
		const Vector2 off = c.start[o] - c.start[m];
		Vector2 toward = off - lane * dot(off, lane);
		const double t_off = len(toward);
		if (t_off <= c.k.coincident) {
			continue; // square in his lane: the rule of the road settles it
		}
		toward /= t_off;
		const double closing = dot(c.pos[m] - c.start[m], toward);
		if (closing > 0.0) {
			c.pos[m] -= toward * closing;
			c.vel[m] -= toward * maxf(0.0, dot(c.vel[m], toward));
		}
	}
}

// One end of a pair, where man `who` may stop short of man `whom` (PushBackHalts).
struct Halt {
	size_t at;
	int who;
	int whom;
	double touch_sq;
};

std::vector<Halt> halts_of(const Crowd &c, const Ints &pairs, const Ints &rush) {
	std::vector<Halt> out;
	for (size_t h = 0; h < pairs.size(); h++) {
		const int i = pairs[h];
		const int j = pairs[h ^ 1];
		if (c.stops[i] == 1 && c.team[i] == c.team[j] && c.down[i] == 0 && c.down[j] == 0 &&
				rush[i] != j && c.step[i] != Vector2()) {
			const double t = touch(c, i, j);
			out.push_back({ h, i, j, t * t });
		}
	}
	return out;
}

} // namespace

void stop_short(Crowd &c, const Ints &pairs, double delta, const Grid &grid, double look,
		double longest, int rounds) {
	const Points want(c.step, c.step + c.n); // each man's own step, before any stop
	const Bytes standing = standing_men(c, want, delta); // on their own places
	Bytes cut(pairs.size(), 0); // [k]: pairs[k] stopped short of the other man of the pair
	Ints ahead; // the comrade each man found in his way, or -1
	Ints beside; // the comrade each man found coming beside his way, or -1
	const Ints rush = brake_for(c, delta, grid, longest, ahead, beside);
	const Points walked(c.pos, c.pos + c.n); // where each man's step, braked, ends
	std::vector<Halt> walk = halts_of(c, pairs, rush); // the halts this round looks at
	Bytes fired(c.n); // the men who stopped short in this round
	for (int round = 0; round < std::max(1, rounds); round++) {
		std::fill(fired.begin(), fired.end(), 0);
		for (const Halt &halt : walk) {
			const int i = halt.who;
			const int j = halt.whom;
			if (dist_sq(c.pos[i], c.start[j]) < halt.touch_sq && stop(c, i, j)) {
				cut[halt.at] = 1;
				fired[i] = 1;
				if (standing[i] == 0 && standing[j] == 0 && meeting(c, i, j, want)) {
					c.pos[i] = up_to(c, i, j, walked);
				}
			}
		}
		const auto still = [&](const Halt &halt) { return fired[halt.who] == 0; };
		walk.erase(std::remove_if(walk.begin(), walk.end(), still), walk.end());
		if (walk.empty()) {
			break;
		}
	}
	halt_wedged(c, pairs, cut, want, rush);
	for (size_t k = 0; k < pairs.size(); k++) { // PushBackFelt._stopped
		const int i = pairs[k];
		const int j = pairs[k ^ 1];
		if (cut[k] == 1 && c.group[i] == c.group[j] && c.down[i] == 0 && c.down[j] == 0) {
			c.felt_by.push_back(i);
			c.felt_by.push_back(j);
		}
	}
	// The pairs, then each man and the comrades ahead of and beside him.
	for (size_t k = 0; k < pairs.size(); k += 2) {
		keep_beside(c, pairs[k], pairs[k + 1], want, standing);
	}
	for (int m = 0; m < c.n; m++) {
		if (ahead[m] >= 0) {
			keep_beside(c, m, ahead[m], want, standing);
		}
		if (beside[m] >= 0) {
			keep_beside(c, m, beside[m], want, standing);
		}
	}
	const Bytes doubt = give_way(c, pairs, cut, want, delta, grid, look, ahead);
	follow(c, pairs, cut, delta, doubt);
	for (int i = 0; i < c.n; i++) {
		c.step[i] = c.pos[i] - c.start[i];
	}
}

} // namespace sparta
