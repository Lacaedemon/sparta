#include "passes.hpp"

namespace sparta {

Ints pairs_in_reach(const Crowd &c, const Grid &grid, const float *reach, const float *span) {
	Ints out;
	out.reserve(static_cast<size_t>(c.n) * 8);
	for (int i = 0; i < c.n; i++) {
		const Vector2 p = c.pos[i];
		const int gi = c.group[i];
		const double s = span[i];
		const double ri = c.radius[i];
		const double reach_i = reach[i];
		const double own_touch = c.group_touch[gi];
		grid.walk(p.x - s, p.y - s, p.x + s, p.y + s, [&](int32_t j) {
			const double sj = span[j];
			if (sj < s || (sj == s && j > i)) {
				grid.seen++;
				const double t = c.group[j] == gi ? own_touch : ri + c.radius[j];
				const double r = t + reach_i + reach[j];
				if (dist_sq(p, c.pos[j]) <= r * r && !c.passes(i, j)) {
					out.push_back(std::min<int32_t>(i, j));
					out.push_back(std::max<int32_t>(i, j));
				}
			}
		});
	}
	return out;
}

} // namespace sparta
