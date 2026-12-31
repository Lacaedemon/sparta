#include "passes.hpp"
#include "touch.hpp"

namespace sparta {

namespace {

// PushBackDoubt._give_up_steps
void give_up_steps(Crowd &c, const Ints &pairs, const Bytes &moved) {
	Bytes held(c.n, 0);
	for (size_t k = 0; k < pairs.size(); k++) {
		const int i = pairs[k];
		const int j = pairs[k ^ 1];
		if (moved[i] == 0 || held[i] == 1 || j == c.leader[i] || c.team[i] != c.team[j] ||
				c.down[j] == 1) {
			continue;
		}
		const double t = touch(c, i, j);
		const double d_sq = dist_sq(c.pos[i], c.start[j]);
		if (d_sq < t * t && d_sq < dist_sq(c.start[i], c.start[j])) {
			held[i] = 1;
		}
	}
	for (int m = 0; m < c.n; m++) {
		if (held[m] == 1) {
			c.pos[m] = c.start[m];
			c.vel[m] = Vector2();
		}
	}
}

} // namespace

void follow(Crowd &c, const Ints &pairs, const Bytes &cut, double delta, const Bytes &taken) {
	Bytes doubt = taken; // PushBackDoubt._in_doubt
	for (size_t k = 0; k < pairs.size(); k++) {
		const int m = pairs[k];
		if (cut[k] == 1 && c.place[m] != Vector2() &&
				dot(c.pos[m] - c.start[m], c.place[m]) <= 0.0) {
			doubt[m] = 1;
		}
	}
	if (std::find(doubt.begin(), doubt.end(), 1) == doubt.end()) {
		return; // nobody is in doubt
	}
	Bytes moved(c.n, 0);
	for (int m = 0; m < c.n; m++) {
		const int l = c.leader[m];
		if (doubt[m] == 0 || l < 0 || c.down[m] == 1 || c.down[l] == 1 || on_place(c, m, delta)) {
			continue;
		}
		const Vector2 to = c.start[l] - c.start[m];
		const double room = len(to) - touch(c, m, l);
		Vector2 s = to.normalized() * minf(c.pace[m] * delta, room);
		if (room <= 0.0) {
			const Vector2 own = c.start[m] + c.place[m];
			const Vector2 file = c.start[l] + c.place[l] - own; // from his place to his leader's
			if (dot(own - c.start[l], file) >= 0.0) {
				c.pos[m] = c.start[m];
				c.vel[m] = Vector2();
				continue;
			}
			const Vector2 u = to.normalized();
			s = (c.place[m] - u * dot(c.place[m], u)).limit_length(c.pace[m] * delta);
		}
		c.pos[m] = c.start[m] + s;
		c.vel[m] = s / delta;
		moved[m] = 1;
	}
	give_up_steps(c, pairs, moved);
}

} // namespace sparta
