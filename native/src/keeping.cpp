#include "keeping.hpp"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>

using namespace godot;

namespace sparta {

namespace {

constexpr int NONE = -1; // SoldierKeepingPlan.NONE

// DressOnTheLine's own: how a man stands.
enum Stands : uint8_t { UNREAD, OUT, IN_LINE, IN_PLACE };

enum Pass { PLACES, CARRIED, DRESSING, LAID_OUT, RECOVER, PASSES };
constexpr const char *PASS_NAMES[PASSES] = { "places", "carried", "dressing", "laid_out", "recover" };
int64_t ran[PASSES] = {};

bool name_men(const PackedInt32Array &who, int64_t n) {
	return std::all_of(who.ptr(), who.ptr() + who.size(), [&](int32_t m) { return m >= NONE && m < n; });
}

} // namespace

void SpartaKeeping::read_men(const PackedVector2Array &p_facings, const PackedInt32Array &p_files,
		const PackedInt32Array &p_ranks, const PackedInt32Array &p_leaders,
		const PackedInt32Array &p_dressers) {
	facings = p_facings;
	files = p_files;
	ranks = p_ranks;
	leaders = p_leaders;
	dressers = p_dressers;
}

bool SpartaKeeping::lines_up(int64_t n) const {
	return facings.size() >= n && files.size() == n && ranks.size() == n && leaders.size() == n &&
			dressers.size() == n && name_men(leaders, n) && name_men(dressers, n);
}

// SoldierKeeping.place_of
Vector2 SpartaKeeping::place_of(int i, int lead, int dress, const Vector2 *bodies, double file_pitch,
		double rank_pitch) const {
	const int ref = lead != NONE ? lead : dress;
	if (ref == NONE || facings[ref].is_zero_approx()) {
		return bodies[i];
	}
	const Vector2 front = facings[ref].normalized();
	const Vector2 right(-front.y, front.x);
	const Vector2 across = lead != NONE
			? bodies[lead]
			: bodies[dress] - right * static_cast<double>(files[dress] - files[i]) * file_pitch;
	const int beside = dress != NONE ? dress : lead;
	const Vector2 depth =
			bodies[beside] - front * static_cast<double>(ranks[i] - ranks[beside]) * rank_pitch;
	return right * dot(across, right) + front * dot(depth, front);
}

PackedVector2Array SpartaKeeping::places(const PackedVector2Array &bodies, double file_pitch,
		double rank_pitch) {
	ran[PLACES]++;
	PackedVector2Array out;
	const int n = static_cast<int>(bodies.size());
	if (!lines_up(n)) {
		return out;
	}
	out.resize(n);
	Vector2 *at = out.ptrw();
	for (int i = 0; i < n; i++) {
		at[i] = place_of(i, leaders[i], dressers[i], bodies.ptr(), file_pitch, rank_pitch);
	}
	return out;
}

PackedVector2Array SpartaKeeping::carried(const PackedVector2Array &vels) {
	ran[CARRIED]++;
	PackedVector2Array out;
	const int n = static_cast<int>(vels.size());
	if (!lines_up(n)) {
		return out;
	}
	out.resize(n);
	Vector2 *at = out.ptrw();
	for (int i = 0; i < n; i++) {
		const int ref = leaders[i] != NONE ? leaders[i] : dressers[i];
		at[i] = ref == NONE || facings[ref].is_zero_approx()
				? Vector2()
				: place_of(i, leaders[i], dressers[i], vels.ptr(), 0.0, 0.0);
	}
	return out;
}

Dictionary SpartaKeeping::dressing(const PackedVector2Array &bodies, double file_pitch,
		double rank_pitch, double past) {
	ran[DRESSING]++;
	const int n = static_cast<int>(bodies.size());
	if (!lines_up(n)) {
		return Dictionary();
	}
	PackedInt32Array on_whom = dressers.duplicate();
	int32_t *out = on_whom.ptrw();
	PackedByteArray how;
	how.resize(n);
	uint8_t *stands = how.ptrw();
	std::fill(stands, stands + n, UNREAD);
	Ints waiting;
	for (int i = 0; i < n; i++) {
		// Read the man ahead of him and the men between him and the guide first.
		waiting.assign(1, i);
		while (!waiting.empty()) {
			const int m = waiting.back();
			const int lead = leaders[m];
			int on = dressers[m];
			if (stands[m] == UNREAD && lead != NONE && stands[lead] == UNREAD) {
				waiting.push_back(lead);
				continue;
			}
			if (stands[m] == UNREAD && on != NONE && stands[on] == UNREAD) {
				waiting.push_back(on);
				continue;
			}
			waiting.pop_back();
			if (stands[m] != UNREAD) {
				continue;
			}
			if (lead != NONE && stands[lead] == OUT) {
				out[m] = NONE;
				stands[m] = OUT;
				continue;
			}
			while (on != NONE && stands[on] == OUT && dressers[on] != NONE) {
				on = dressers[on];
			}
			out[m] = on;
			const Vector2 off =
					bodies[m] - place_of(m, lead, on, bodies.ptr(), file_pitch, rank_pitch);
			if (std::abs(dot(off, facings[on != NONE ? on : m].normalized())) > past) {
				stands[m] = OUT;
			} else if (len(off) > past || (on != NONE && stands[on] != IN_PLACE)) {
				stands[m] = IN_LINE;
			} else {
				stands[m] = IN_PLACE;
			}
		}
	}
	Dictionary read;
	read["dressers"] = on_whom;
	read["stands"] = how;
	return read;
}

PackedVector2Array SpartaKeeping::laid_out(const PackedVector2Array &slots, bool mirrored,
		const Vector2 &turn, const Vector2 &at) {
	ran[LAID_OUT]++;
	PackedVector2Array out;
	out.resize(slots.size());
	Vector2 *to = out.ptrw();
	for (int64_t i = 0; i < slots.size(); i++) {
		Vector2 slot = slots[i];
		if (mirrored) {
			slot.x = -slot.x;
		}
		to[i] = at + Vector2(slot.x * turn.x - slot.y * turn.y, slot.x * turn.y + slot.y * turn.x);
	}
	return out;
}

Dictionary SpartaKeeping::recover(const PackedFloat32Array &prone, const PackedFloat32Array &stamina,
		double delta, double flow, double rising, double most) {
	ran[RECOVER]++;
	Dictionary out;
	ERR_FAIL_COND_V(prone.size() != stamina.size(), out);
	PackedFloat32Array lies = prone;
	PackedFloat32Array has = stamina;
	float *down = lies.ptrw();
	float *left = has.ptrw();
	for (int64_t i = 0; i < prone.size(); i++) {
		const bool was_prone = down[i] > 0.0f;
		down[i] = static_cast<float>(maxf(0.0, down[i] - delta));
		const double paid = was_prone && down[i] == 0.0f ? rising : 0.0;
		left[i] = static_cast<float>(clampf(left[i] + flow - paid, 0.0, most));
	}
	out["prone"] = lies;
	out["stamina"] = has;
	return out;
}

Dictionary SpartaKeeping::runs() const {
	Dictionary out;
	for (int p = 0; p < PASSES; p++) {
		out[PASS_NAMES[p]] = ran[p];
	}
	return out;
}

void SpartaKeeping::_bind_methods() {
	ClassDB::bind_method(D_METHOD("read_men", "facings", "files", "ranks", "leaders", "dressers"),
			&SpartaKeeping::read_men);
	ClassDB::bind_method(
			D_METHOD("places", "bodies", "file_pitch", "rank_pitch"), &SpartaKeeping::places);
	ClassDB::bind_method(D_METHOD("carried", "vels"), &SpartaKeeping::carried);
	ClassDB::bind_method(D_METHOD("dressing", "bodies", "file_pitch", "rank_pitch", "past"),
			&SpartaKeeping::dressing);
	ClassDB::bind_method(
			D_METHOD("laid_out", "slots", "mirrored", "turn", "at"), &SpartaKeeping::laid_out);
	ClassDB::bind_method(
			D_METHOD("recover", "prone", "stamina", "delta", "flow", "rising", "most"),
			&SpartaKeeping::recover);
	ClassDB::bind_method(D_METHOD("runs"), &SpartaKeeping::runs);
}

} // namespace sparta
