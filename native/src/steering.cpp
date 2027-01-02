#include "steering.hpp"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

#include <array>
#include <unordered_map>
#include <utility>

using namespace godot;

namespace sparta {

namespace {

// SoldierSpatialHash: the men by the cell each stands in, each cell's in index order, and for each cell
// the nine about it in the order SoldierSpatialHash.query reads them.
class Cells {
public:
	Cells(const Vector2 *pos, int n, double cell) : cell_of(n) {
		for (int i = 0; i < n; i++) {
			const Key key(floori(pos[i].x / cell), floori(pos[i].y / cell));
			const auto found = index.emplace(key, static_cast<int>(keys.size()));
			if (found.second) {
				keys.push_back(key);
				men.emplace_back();
			}
			cell_of[i] = found.first->second;
			men[cell_of[i]].push_back(i);
		}
		about.resize(keys.size());
		for (size_t c = 0; c < keys.size(); c++) {
			int at = 0;
			for (int dx = -1; dx <= 1; dx++) {
				for (int dy = -1; dy <= 1; dy++) {
					const auto found = index.find(Key(keys[c].first + dx, keys[c].second + dy));
					about[c][at++] = found == index.end() ? -1 : found->second;
				}
			}
		}
	}

	// Calls `visit(man)` for each man in the nine cells about man `i`.
	template <typename F>
	void near(int i, F &&visit) const {
		for (int c : about[cell_of[i]]) {
			if (c >= 0) {
				for (int j : men[c]) {
					visit(j);
				}
			}
		}
	}

private:
	using Key = std::pair<int64_t, int64_t>;
	struct KeyHash {
		size_t operator()(const Key &k) const {
			return static_cast<size_t>((static_cast<uint64_t>(k.first) * 0x9E3779B97F4A7C15ull) ^
					(static_cast<uint64_t>(k.second) * 0xC2B2AE3D27D4EB4Full));
		}
	};

	std::unordered_map<Key, int, KeyHash> index;
	std::vector<Key> keys;
	std::vector<std::vector<int>> men;
	std::vector<std::array<int, 9>> about;
	Ints cell_of;
};

// How the men of two units share a push, NativeSteering._rule: asked of the script once for two units.
class Rules {
public:
	enum : int8_t { NONE = -1, EVEN = 0, FIRST_YIELDS = 1, SECOND_YIELDS = 2, UNREAD = 3 };

	Rules(const Callable &ask, int units) :
			ask(ask), units(units), read(static_cast<size_t>(units) * units, UNREAD) {}

	int8_t of(int a, int b) {
		int8_t &known = read[static_cast<size_t>(a) * units + b];
		if (known == UNREAD) {
			known = static_cast<int8_t>(static_cast<int64_t>(ask.call(a, b)));
		}
		return known;
	}

private:
	Callable ask;
	int units;
	std::vector<int8_t> read;
};

} // namespace

Dictionary SpartaSteering::steer_pairs(const Dictionary &given) {
	const PackedVector2Array a_pos = given["pos"];
	const PackedInt32Array a_ids = given["ids"], a_unit = given["unit"], a_teams = given["teams"];
	const PackedFloat32Array a_radii = given["radii"];
	const double strength = given["strength"], band = given["band"], cell = given["cell"];
	const int units = given["units"];
	const Callable push_of = given["push"]; // SoldierSteering._pair_push
	const int n = static_cast<int>(a_pos.size());
	ERR_FAIL_COND_V(a_ids.size() != n || a_unit.size() != n || a_teams.size() != n ||
					a_radii.size() != n, Dictionary());
	const Vector2 *pos = a_pos.ptr();
	const int32_t *ids = a_ids.ptr(), *unit = a_unit.ptr(), *teams = a_teams.ptr();
	const float *radii = a_radii.ptr();
	ERR_FAIL_COND_V(std::any_of(unit, unit + n, [&](int32_t u) { return u < 0 || u >= units; }),
			Dictionary());

	const Cells cells(pos, n, cell);
	Rules rules(given["rule"], units);
	Points steer(n);
	int64_t candidates = 0, pairs = 0, roots = 0;
	for (int a = 0; a < n; a++) {
		cells.near(a, [&](int b) {
			candidates++;
			if (ids[b] <= ids[a] || teams[a] != teams[b] || unit[a] == unit[b]) {
				return;
			}
			const int8_t rule = rules.of(unit[a], unit[b]);
			if (rule == Rules::NONE) {
				return;
			}
			pairs++;
			const double min_dist = static_cast<double>(radii[a]) + radii[b];
			const Vector2 offset = pos[a] - pos[b];
			if (len_sq(offset) >= min_dist * min_dist * band) {
				return;
			}
			roots++;
			// SoldierSteering._pair_push. Two men on one spot are left to the script, which turns by the
			// engine's own sines.
			const double d = len(offset);
			if (d >= min_dist) {
				return;
			}
			const double overlap = (min_dist - d) / min_dist;
			const Vector2 push = d > 0.01 ? offset / d * (strength * overlap)
										  : Vector2(push_of.call(pos[a], pos[b], ids[a], ids[b], min_dist));
			// SoldierSteering._friendly_shares
			steer[a] += push * (rule == Rules::EVEN ? 0.5 : (rule == Rules::FIRST_YIELDS ? 1.0 : 0.0));
			steer[b] -= push * (rule == Rules::EVEN ? 0.5 : (rule == Rules::SECOND_YIELDS ? 1.0 : 0.0));
		});
	}

	PackedVector2Array out;
	out.resize(n);
	std::copy(steer.begin(), steer.end(), out.ptrw());
	Dictionary result;
	result["steer"] = out;
	result["candidates"] = candidates;
	result["pairs"] = pairs;
	result["roots"] = roots;
	return result;
}

void SpartaSteering::_bind_methods() {
	ClassDB::bind_method(D_METHOD("steer_pairs", "given"), &SpartaSteering::steer_pairs);
}

} // namespace sparta
