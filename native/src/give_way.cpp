#include "passes.hpp"
#include "touch.hpp"

namespace sparta {

namespace {

// PushBackYield
bool heads(const Crowd &c, int i, int j, const Points &want, double delta) {
	return dot(want[i], c.start[j] - c.start[i]) > 0.0 && !on_place(c, i, delta);
}

bool gets_on(const Crowd &c, int i, const Points &want) {
	return dot(c.pos[i] - c.start[i], want[i]) > 0.0;
}

int yields(const Crowd &c, int m, int o, const Points &want, const Points &saw, double delta) {
	const bool m_heads = heads(c, m, o, want, delta);
	const bool o_heads = heads(c, o, m, saw, delta);
	if (m_heads && o_heads) {
		return len_sq(c.place[m]) >= len_sq(c.place[o]) ? m : o;
	}
	if (m_heads) {
		return m;
	}
	return o_heads ? o : -1;
}

// PushBackLanes
bool in_lane(const Crowd &c, int i, int j, const Points &want, const Points &saw) {
	if (dot(want[i], saw[j]) >= 0.0) {
		return false;
	}
	const double t = touch(c, i, j);
	if (dist_sq(c.start[i], c.start[j]) <= t * t) {
		return false;
	}
	Vector2 travel = want[i] - saw[j];
	const double t_len = len(travel);
	if (t_len <= 0.0) {
		return false;
	}
	travel /= t_len;
	const Vector2 apart = c.start[j] - c.start[i];
	const double along = dot(apart, travel);
	return along > 0.0 && len(apart - travel * along) < t;
}

bool keeps_behind(const Crowd &c, int y, int o) {
	if (c.group[y] != c.group[o] || c.file[y] < 0 || c.file[y] != c.file[o]) {
		return false;
	}
	const Vector2 toward = c.start[o] - c.start[y];
	const Vector2 places = (c.start[y] + c.place[y]) - (c.start[o] + c.place[o]);
	return dot(places, toward) < 0.0 && dot(c.place[y], places) <= 0.0;
}

// PathField.inside_any_rect
bool inside_any_rect(const Vector2 &p, const std::vector<Rect2> &rects) {
	for (const Rect2 &r : rects) {
		const Vector2 end = r.get_end();
		if (p.x > r.position.x && p.x < end.x && p.y > r.position.y && p.y < end.y) {
			return true;
		}
	}
	return false;
}

// PushBackSidestep._side_open
bool side_open(const Crowd &c, const Grid &grid, double look, int y, int o, const Vector2 &s) {
	const Vector2 q = c.start[y] + s;
	if (c.holds[y] == 1 && inside_any_rect(q, c.group_grown[c.group[y]])) {
		return false;
	}
	bool open = true;
	grid.near(c.start[y], look + len(s), [&](int32_t b) {
		if (b == y || b == o || c.down[b] == 1 || c.passes(y, b)) {
			return true;
		}
		const double t = touch(c, y, b);
		const double d_sq = dist_sq(q, c.start[b]);
		open = !(d_sq < t * t && d_sq < dist_sq(c.start[y], c.start[b]));
		return open;
	});
	return open;
}

// PushBackAlongRow
bool stands_apart(const Crowd &c, int y, int b) {
	return c.group[b] != c.group[y] && len(c.seen[b]) <= c.k.rest_speed && !c.passes(y, b);
}

int closes_with(const Crowd &c, const Grid &grid, double look, int y, int o, const Vector2 &way) {
	const Vector2 to = c.start[o] - c.start[y];
	if (way == Vector2() || dot(to, way) <= 0.0 || !stands_apart(c, y, o)) {
		return -1;
	}
	int best = -1;
	double nearest = INF;
	grid.near(c.start[y], look, [&](int32_t b) {
		if (b == o || c.group[b] != c.group[o] || c.down[b] == 1 || !stands_apart(c, y, b)) {
			return true;
		}
		const Vector2 at = c.start[b] - c.start[y];
		const double d = len_sq(at);
		if (d < nearest && dot(at, way) > 0.0 && cross(way, at) * cross(way, to) < 0.0 &&
				dist(c.start[b], c.start[o]) < touch(c, y, o) + touch(c, y, b)) {
			best = b;
			nearest = d;
		}
		return true;
	});
	return best;
}

bool in_hollow(const Crowd &c, const Grid &grid, double look, int y, int o, const Points &want,
		double delta) {
	if (c.group[y] == c.group[o] || want[y] == Vector2() || !std::isfinite(c.pace[y])) {
		return false;
	}
	const double reach = touch(c, y, o) + c.pace[y] * delta;
	return dist_sq(c.start[y], c.start[o]) <= reach * reach &&
			closes_with(c, grid, look, y, o, way_of(c, y, want)) >= 0;
}

Vector2 step_along_row(const Crowd &c, const Grid &grid, double look, int y, int o, int b,
		const Vector2 &way, double far) {
	const Vector2 row = (c.start[b] - c.start[o]).normalized();
	double lean = dot(row, way);
	if (lean == 0.0) {
		lean = dot(row, Vector2(-way.y, way.x)); // his right, in the y-down frame
	}
	const int f = lean > 0.0 ? b : o; // the man of the two he goes round
	const Vector2 apart = (c.start[f] - c.start[y]).normalized();
	Vector2 along(-apart.y, apart.x);
	along *= signf(dot(along, row) * lean) * far;
	return side_open(c, grid, look, y, f, along) ? along : Vector2();
}

// PushBackSidestep._sidestep
Vector2 sidestep(const Crowd &c, const Grid &grid, double look, int y, int o, const Points &want,
		const Points &steps, double delta) {
	const Vector2 apart = c.start[o] - c.start[y];
	const double d = len(apart);
	if (d <= c.k.coincident) {
		return Vector2();
	}
	Vector2 side = Vector2(-apart.y, apart.x) / d; // his right, facing `o`, in the y-down frame
	double lean = 0.0;
	if (steps[o] != Vector2()) {
		const Vector2 lane = steps[o].normalized();
		const Vector2 off = c.start[y] - c.start[o];
		lean = dot(side, off - lane * dot(off, lane)); // which side of o's line he stands on
		if (std::fabs(lean) <= roundoff(c, y)) {
			lean = 0.0;
		}
	}
	const Vector2 way = way_of(c, y, want);
	if (lean == 0.0) {
		lean = dot(side, way);
	}
	const bool square = lean == 0.0; // square on the line: either side will do
	if (lean < 0.0) {
		side = -side;
	}
	if (dot(side, way) < 0.0) {
		side = -side;
	}
	const double far = std::isfinite(c.pace[y]) ? c.pace[y] * delta : len(want[y]);
	if (far <= 0.0) {
		return Vector2();
	}
	const int next = closes_with(c, grid, look, y, o, way);
	if (next >= 0) {
		return step_along_row(c, grid, look, y, o, next, way, far);
	}
	for (int attempt = 0; attempt < (square ? 2 : 1); attempt++) {
		const Vector2 s = attempt == 0 ? side : -side;
		if (side_open(c, grid, look, y, o, s * far)) {
			return s * far;
		}
	}
	return Vector2();
}

// PushBackFollow._place_taken
bool place_taken(const Crowd &c, const Grid &grid, double look, int m) {
	if (c.place[m] == Vector2()) {
		return false;
	}
	const Vector2 q = c.start[m] + c.place[m];
	bool taken = false;
	grid.near(q, look, [&](int32_t b) {
		if (c.group[b] == c.group[m] || c.down[b] == 1 || c.passes(m, b)) {
			return true;
		}
		const double t = touch(c, m, b);
		taken = dist_sq(q, c.start[b]) < t * t;
		return !taken;
	});
	return taken;
}

// PushBackGoRound
Vector2 go_round(const Crowd &c, const Grid &grid, double look, int m, int o, const Points &want,
		const Points &saw, double delta, Bytes &doubt) {
	const int y = yields(c, m, o, want, saw, delta);
	if (y < 0 || keeps_behind(c, y, m + o - y)) {
		return Vector2();
	}
	if (y == m) {
		if (place_taken(c, grid, look, m)) {
			doubt[m] = 1;
			return Vector2();
		}
		return sidestep(c, grid, look, m, o, want, saw, delta);
	}
	if (!heads(c, m, o, want, delta)) {
		return Vector2();
	}
	if (!place_taken(c, grid, look, o) &&
			sidestep(c, grid, look, o, m, saw, want, delta) != Vector2()) {
		return Vector2();
	}
	return sidestep(c, grid, look, m, o, want, saw, delta);
}

bool rather(const Crowd &c, int m, const Points &want, double d, const Vector2 &s, double was,
		const Vector2 &had) {
	if (d != was) {
		return d < was;
	}
	const Vector2 way = way_of(c, m, want);
	const Vector2 right(-way.y, way.x); // in the y-down frame
	if (dot(s, right) != dot(had, right)) {
		return dot(s, right) > dot(had, right);
	}
	return dot(s, way) > dot(had, way);
}

} // namespace

Bytes give_way(Crowd &c, const Ints &pairs, const Bytes &cut, const Points &want, double delta,
		const Grid &grid, double look, const Ints &ahead) {
	Bytes doubt(c.n, 0); // the men whose place lies under a man of another unit
	Points saw(c.n); // each man's step as his comrades saw him going last tick
	for (int m = 0; m < c.n; m++) {
		saw[m] = c.seen[m] * delta;
	}
	Points step(c.n); // the sidestep each man picked, from where he began the tick
	std::vector<double> nearest(c.n, INF); // how far off the comrade he picked it for stood, squared
	const auto meet = [&](int i, int j, bool i_cut, bool j_cut) {
		if (c.team[i] != c.team[j] || c.down[i] == 1 || c.down[j] == 1 || c.stops[i] == 0 ||
				c.stops[j] == 0) {
			return;
		}
		for (int side = 0; side < 2; side++) {
			const int m = side == 0 ? i : j;
			const int o = side == 0 ? j : i;
			const bool stuck = ((side == 0 ? i_cut : j_cut) && !gets_on(c, m, want)) ||
					in_hollow(c, grid, look, m, o, want, delta);
			if (!stuck && !in_lane(c, m, o, want, saw)) {
				continue;
			}
			const Vector2 s = go_round(c, grid, look, m, o, want, saw, delta, doubt);
			const double d = dist_sq(c.start[m], c.start[o]);
			if (s != Vector2() && rather(c, m, want, d, s, nearest[m], step[m])) {
				nearest[m] = d;
				step[m] = s;
			}
		}
	};
	// The pairs, then each man and the comrade in his way.
	for (size_t k = 0; k < pairs.size(); k += 2) {
		meet(pairs[k], pairs[k + 1], cut[k] == 1, cut[k + 1] == 1);
	}
	for (int m = 0; m < c.n; m++) {
		if (ahead[m] >= 0) {
			meet(m, ahead[m], false, false);
		}
	}
	for (int m = 0; m < c.n; m++) {
		if (step[m] != Vector2() && doubt[m] == 0) {
			c.pos[m] = c.start[m] + step[m];
			c.vel[m] = Vector2();
		}
	}
	return doubt;
}

} // namespace sparta
