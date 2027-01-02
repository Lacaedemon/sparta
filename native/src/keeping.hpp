// What the scripts call: SpartaKeeping, by which each man of a block reads his place on the men he keeps
// on (SoldierKeeping, DressOnTheLine), and two plain sums over the men of a unit.
#pragma once

#include "crowd.hpp"

#include <godot_cpp/variant/dictionary.hpp>

namespace sparta {

class SpartaKeeping : public godot::RefCounted {
	GDCLASS(SpartaKeeping, godot::RefCounted)

public:
	// Where each man stands and faces, his file and rank, and the men he may keep on; the arrays line up,
	// or the passes below return nothing. NONE (-1) is nobody.
	void read_men(const godot::PackedVector2Array &facings, const godot::PackedInt32Array &files,
			const godot::PackedInt32Array &ranks, const godot::PackedInt32Array &leaders,
			const godot::PackedInt32Array &dressers);

	// SoldierKeeping.places
	godot::PackedVector2Array places(const godot::PackedVector2Array &bodies, double file_pitch,
			double rank_pitch);

	// SoldierKeeping.carried
	godot::PackedVector2Array carried(const godot::PackedVector2Array &vels);

	// DressOnTheLine.read
	godot::Dictionary dressing(const godot::PackedVector2Array &bodies, double file_pitch,
			double rank_pitch, double past);

	// SoldierSlotsLaidOut.laid_out: each slot, `mirrored` across the files or not, turned as `turn` is from
	// the x axis, and set about `at`.
	godot::PackedVector2Array laid_out(const godot::PackedVector2Array &slots, bool mirrored,
			const godot::Vector2 &turn, const godot::Vector2 &at);

	// SoldierBodies.step's loop by which every man of a unit billed alike gets up and gets his breath back or
	// loses it, returning {prone, stamina}.
	godot::Dictionary recover(const godot::PackedFloat32Array &prone,
			const godot::PackedFloat32Array &stamina, double delta, double flow, double rising,
			double most);

	// How often each of the five above has run since the library was loaded, by name: a test's proof that
	// the scripts call it.
	godot::Dictionary runs() const;

protected:
	static void _bind_methods();

private:
	bool lines_up(int64_t n) const;
	Vector2 place_of(int i, int lead, int dress, const Vector2 *bodies, double file_pitch,
			double rank_pitch) const;

	godot::PackedVector2Array facings;
	godot::PackedInt32Array files, ranks, leaders, dressers;
};

} // namespace sparta
