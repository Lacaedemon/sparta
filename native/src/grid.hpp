// PushBackGrid (scripts/PushBackGrid.gd): the men by the cell each stood in, built by the script and
// read here.
#pragma once

#include "crowd.hpp"

namespace sparta {

struct Grid {
	double cell = 1.0;
	int64_t x0 = 0;
	int64_t y0 = 0;
	int64_t rows = 0;
	int64_t cols = 0;
	const int32_t *col = nullptr;
	const int32_t *head = nullptr;
	const int32_t *nxt = nullptr;

	// How many men the lookups have read, for SimOps.GRID_CANDIDATE.
	mutable int64_t seen = 0;

	bool load(const godot::Ref<godot::RefCounted> &grid, int n);

	// Calls `visit(man)` for each man in the cells that the box from `lo` to `hi` meets, column by
	// column, each column's rows upwards and each cell's men in index order.
	template <typename F>
	void walk(double lo_x, double lo_y, double hi_x, double hi_y, F &&visit) const {
		const int64_t y_lo = std::max<int64_t>(floori(lo_y / cell) - y0, 0);
		const int64_t y_past = std::min<int64_t>(floori(hi_y / cell) - y0 + 1, rows);
		const int64_t x_past = std::min<int64_t>(floori(hi_x / cell) - x0 + 1, cols);
		for (int64_t x = std::max<int64_t>(floori(lo_x / cell) - x0, 0); x < x_past; x++) {
			if (col[x] < 0) {
				continue;
			}
			for (int64_t at = col[x] + y_lo; at < col[x] + y_past; at++) {
				for (int32_t j = head[at]; j >= 0; j = nxt[j]) {
					visit(j);
				}
			}
		}
	}

	// PushBackGrid.near: the men whose cells lie within `within` of `p`, until `visit` returns false.
	// The script lists the men before it looks at any, so a caller that stops early has still read
	// them all: they are counted that way here too.
	template <typename F>
	void near(const Vector2 &p, double within, F &&visit) const {
		const Vector2 by(within, within);
		const Vector2 lo = p - by;
		const Vector2 hi = p + by;
		bool going = true;
		walk(lo.x, lo.y, hi.x, hi.y, [&](int32_t j) {
			seen++;
			going = going && visit(j);
		});
	}

private:
	godot::PackedInt32Array a_col, a_head, a_nxt;
};

} // namespace sparta
