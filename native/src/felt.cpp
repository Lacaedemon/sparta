// PushBackFelt: which comrades each man felt against him this tick.
#include "push_back.hpp"
#include "touch.hpp"

#include <godot_cpp/core/error_macros.hpp>

using namespace godot;

namespace sparta {

namespace {

int64_t touchings = 0;
int64_t listings = 0;

} // namespace

void SpartaPushBack::touching(const Ref<RefCounted> &crowd, const PackedInt32Array &pairs) {
	touchings++;
	Crowd c;
	c.k = constants;
	if (!c.load(crowd)) {
		return;
	}
	const int32_t *at = pairs.ptr();
	for (int64_t k = 0; k + 1 < pairs.size(); k += 2) {
		const int i = at[k];
		const int j = at[k + 1];
		ERR_FAIL_COND_MSG(i < 0 || i >= c.n || j < 0 || j >= c.n, "push-back pairs: a man who is not in the crowd");
		// Only men of one unit note each other (_note), so no others need the roots.
		if (c.group[i] != c.group[j] || c.down[i] != 0 || c.down[j] != 0) {
			continue;
		}
		const double near = roundoff(c, i) + roundoff(c, j);
		if (dist(c.pos[i], c.pos[j]) <= touch(c, i, j) + near) {
			for (const int32_t m : { i, j, j, i }) {
				c.felt_by.push_back(m);
			}
		}
	}
	c.store(crowd);
}

Array SpartaPushBack::felt_lists(const Ref<RefCounted> &crowd, const PackedInt32Array &firsts) {
	listings++;
	const PackedInt32Array group = crowd->get("group");
	const PackedInt32Array felt_by = crowd->get("felt_by");
	const int64_t n = group.size();
	const int64_t units = firsts.size() - 1;
	Array out;
	ERR_FAIL_COND_V(units < 0 || firsts[units] != n, out);
	std::vector<Ints> each(n);
	for (int64_t q = 0; q + 1 < felt_by.size(); q += 2) {
		const int32_t m = felt_by[q];
		ERR_FAIL_COND_V(m < 0 || m >= n || group[m] < 0 || group[m] >= units, out);
		const int32_t him = felt_by[q + 1] - firsts[group[m]];
		if (std::find(each[m].begin(), each[m].end(), him) == each[m].end()) {
			each[m].push_back(him);
		}
	}
	for (int64_t g = 0; g < units; g++) {
		Array men;
		men.resize(firsts[g + 1] - firsts[g]);
		for (int64_t i = 0; i < men.size(); i++) {
			const Ints &his = each[firsts[g] + i];
			PackedInt32Array felt;
			if (!his.empty()) {
				felt.resize(static_cast<int64_t>(his.size()));
				std::copy(his.begin(), his.end(), felt.ptrw());
			}
			men[i] = felt;
		}
		out.append(men);
	}
	return out;
}

Dictionary SpartaPushBack::felt_runs() const {
	Dictionary out;
	out["touching"] = touchings;
	out["felt_lists"] = listings;
	return out;
}

} // namespace sparta
