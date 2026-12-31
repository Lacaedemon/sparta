#include "grid.hpp"

#include <godot_cpp/core/error_macros.hpp>

using namespace godot;

namespace sparta {

bool Grid::load(const Ref<RefCounted> &grid, int n) {
	ERR_FAIL_COND_V(grid.is_null(), false);
	cell = grid->get("cell");
	x0 = grid->get("x0");
	y0 = grid->get("y0");
	rows = grid->get("rows");
	a_col = grid->get("col");
	a_head = grid->get("head");
	a_nxt = grid->get("nxt");
	ERR_FAIL_COND_V_MSG(a_nxt.size() != n, false, "push-back grid: it holds another crowd");
	cols = a_col.size();
	col = a_col.ptr();
	head = a_head.ptr();
	nxt = a_nxt.ptr();
	return true;
}

} // namespace sparta
