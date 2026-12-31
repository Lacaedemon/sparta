#include "passes.hpp"
#include "touch.hpp"

namespace sparta {

namespace {

// PushBackAhead._look_ahead
void look_ahead(const Crowd &c, double delta, const Grid &grid, double longest, Ints &ahead,
		Ints &beside) {
	for (int m = 0; m < c.n; m++) {
		const double v_len = len(c.vel[m]);
		const double brake = c.brake[m];
		if (v_len <= 0.0 || c.stops[m] == 0 || c.down[m] == 1 || !std::isfinite(brake) || brake <= 0.0) {
			continue;
		}
		const Vector2 u = c.vel[m] / v_len;
		const double pace = c.pace[m];
		const double speed = std::isfinite(pace) ? maxf(v_len, pace) : v_len;
		const double far = speed * delta + speed * speed / (2.0 * brake);
		const Vector2 p0 = c.start[m];
		const int my_team = c.team[m];
		const int my_group = c.group[m];
		const double my_touch = c.group_touch[my_group];
		const double my_r = c.radius[m];
		const double t_most = maxf(my_touch, my_r + c.max_radius);
		const Vector2 end = p0 + u * (far + t_most);
		const Vector2 band = Vector2(std::fabs(u.y), std::fabs(u.x)) * (2.0 * t_most) +
				Vector2(1, 1) * (longest + 0.01);
		const Vector2 lo = p0.min(end) - band;
		const Vector2 hi = p0.max(end) + band;
		int best = -1;
		double best_along = INF;
		double next_along = INF;
		grid.walk(lo.x, lo.y, hi.x, hi.y, [&](int32_t o) {
			const Vector2 rel = c.start[o] - p0;
			const double along = dot(rel, u);
			if (along > 0.0 && (along < best_along || along < next_along) && c.team[o] == my_team &&
					c.down[o] == 0 && (c.group[o] == my_group || !c.passes(m, o))) {
				const double t = c.group[o] == my_group ? my_touch : my_r + c.radius[o];
				if (along - t <= far) {
					const double across = std::fabs(cross(rel, u));
					if (across < t) {
						if (along < best_along) {
							best = o;
							best_along = along;
						}
					} else if (across < 2.0 * t && along < next_along && dot(c.step[o], u) < 0.0) {
						beside[m] = o;
						next_along = along;
					}
				}
			}
		});
		if (best >= 0 && c.dresses[best] != m) {
			ahead[m] = best;
		}
	}
}

// PushBackBrake._pull_up
double pull_up(double brake, double delta, double room) {
	const double half = 0.5 * brake * delta;
	return half + std::sqrt(half * half + 2.0 * brake * room);
}

// PushBackBrake._brake_meet
double brake_meet(const Crowd &c, int m, int o) {
	const Vector2 apart = c.start[m] - c.start[o];
	const double t = touch(c, m, o);
	const Vector2 u = c.vel[m].normalized();
	const double across = std::fabs(cross(apart, u));
	if (len(apart) <= t || across >= t || dot(c.seen[o], u) < 0.0) {
		return -1.0;
	}
	return maxf(0.0, -dot(apart, u) - std::sqrt(t * t - across * across));
}

} // namespace

Ints brake_for(Crowd &c, double delta, const Grid &grid, double longest, Ints &ahead, Ints &beside) {
	Ints rush(c.n, -1);
	ahead.assign(c.n, -1);
	beside.assign(c.n, -1);
	look_ahead(c, delta, grid, longest, ahead, beside);
	for (int m = 0; m < c.n; m++) {
		const int o = ahead[m];
		if (o < 0) {
			continue;
		}
		const Vector2 apart = c.start[m] - c.start[o];
		const double d = len(apart);
		if (d <= c.k.coincident) {
			continue;
		}
		const double t = touch(c, m, o);
		Vector2 n = apart / d; // from o toward m
		double room = maxf(0.0, d - t);
		const double meet = brake_meet(c, m, o);
		if (meet >= 0.0) {
			room = meet;
			n = (apart + c.vel[m].normalized() * room) / t;
		}
		const double speed = -dot(c.vel[m], n) - maxf(0.0, -dot(c.seen[o], n)); // his speed at o
		if (speed <= 0.0) {
			continue;
		}
		const double brake = c.brake[m];
		const double shed = 2.0 * brake * delta;
		if (speed - shed > pull_up(brake, delta, room)) {
			rush[m] = o;
			continue;
		}
		const double after = maxf(0.0, room - speed * delta);
		const double slow = clampf(speed - pull_up(brake, delta, after), 0.0, shed);
		const double v_len = len(c.vel[m]);
		const double into = -dot(c.vel[m], n) / v_len;
		const double gains = v_len - maxf(0.0, dot(c.seen[o], c.vel[m] / v_len));
		if (slow > 0.0 && into > 0.0 && gains > 0.0) {
			const Vector2 off = c.vel[m] / v_len * minf(slow / into, gains);
			c.vel[m] -= off;
			c.pos[m] -= off * delta;
		}
	}
	return rush;
}

} // namespace sparta
