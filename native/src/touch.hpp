// PushBackTouch, PushBackRoundoff, and the small readings of one man or one pair that several passes
// share. Each function carries the name it has in the script named above it.
#pragma once

#include "crowd.hpp"

namespace sparta {

// PushBackRoundoff.at
inline double roundoff_at(const Crowd &c, const Vector2 &p) {
	return c.k.roundoff * maxf(1.0, len(p));
}

// PushBackTouch._roundoff: for where man `i` stood.
inline double roundoff(const Crowd &c, int i) {
	return roundoff_at(c, c.start[i]);
}

// PushBackTouch
inline double touch(const Crowd &c, int i, int j) {
	if (c.group[i] == c.group[j]) {
		return c.group_touch[c.group[i]];
	}
	return static_cast<double>(c.radius[i]) + c.radius[j];
}

inline bool touching(const Crowd &c, int i, int j) {
	const double d = dist(c.pos[i], c.pos[j]);
	const double near = roundoff(c, i) + roundoff(c, j);
	return d > near && d <= touch(c, i, j) + near;
}

inline Vector2 stood(const Crowd &c, int i, int j) {
	const Vector2 stepped = c.start[j] + c.step[j];
	return dist_sq(c.pos[i], stepped) > dist_sq(c.pos[i], c.start[j]) ? stepped : c.start[j];
}

inline Vector2 stop_normal(const Crowd &c, int i, int j) {
	const Vector2 gap = c.pos[i] - stood(c, i, j);
	const double d = len(gap);
	return d > c.k.coincident ? gap / d : (c.start[i] - c.start[j]).normalized();
}

inline double excess(const Crowd &c, int i, int j) {
	const double t = touch(c, i, j);
	if (dist_sq(c.pos[i], c.start[j]) >= t * t) {
		return 0.0;
	}
	const double d0 = dist(c.start[i], c.start[j]);
	if (d0 <= c.k.coincident) {
		return 0.0;
	}
	return minf(d0, t) - dist(c.pos[i], stood(c, i, j));
}

// PushBackBrake._pull_up
inline double pull_up(double brake, double delta, double room) {
	const double half = 0.5 * brake * delta;
	return half + std::sqrt(half * half + 2.0 * brake * room);
}

// PushBackDoubt
inline bool on_place(const Crowd &c, int m, double delta) {
	return c.place[m] != Vector2() && std::isfinite(c.pace[m]) &&
			len(c.place[m]) <= c.pace[m] * delta;
}

// PushBackSidestep
inline Vector2 way_of(const Crowd &c, int i, const Points &want) {
	const Vector2 w = c.place[i] != Vector2() ? c.place[i] : want[i];
	const double w_len = len(w);
	return w_len > 0.0 ? w / w_len : Vector2();
}

} // namespace sparta
