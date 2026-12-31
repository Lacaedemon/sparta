// What the scripts call: SpartaBodies, the standoff between men of one unit
// (SoldierBodies._separate_same_unit) and which men stand near rock, trees or boulders.
#pragma once

#include "crowd.hpp"

#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/typed_array.hpp>

namespace sparta {

class SpartaBodies : public godot::RefCounted {
	GDCLASS(SpartaBodies, godot::RefCounted)

public:
	// The next three leave out the men who are dead, broken or engaged, as the script's own do.

	// SoldierBodies._any_body_off_slot
	bool any_off_slot(const godot::PackedVector2Array &pos, const godot::PackedVector2Array &slots,
			const godot::PackedFloat32Array &hp, const godot::PackedByteArray &broken,
			const godot::PackedByteArray &engaged, int n, double off_sq);

	// The men within sqrt(near_sq) of their slots, or nothing if all are.
	godot::PackedByteArray settled(const godot::PackedVector2Array &pos,
			const godot::PackedVector2Array &slots, const godot::PackedFloat32Array &hp,
			const godot::PackedByteArray &broken, const godot::PackedByteArray &engaged, int n,
			double near_sq);

	// SoldierBodies._standoff_pairs. `off_place` is a SoldierOffPlace, asked as the script asks it,
	// and `given` holds the pass's numbers.
	godot::PackedVector2Array standoff(const godot::PackedVector2Array &pos,
			const godot::PackedVector2Array &vel, const godot::PackedFloat32Array &hp,
			const godot::PackedByteArray &broken, const godot::PackedByteArray &engaged,
			const godot::PackedByteArray &settled, const godot::Ref<godot::RefCounted> &off_place,
			const godot::Dictionary &given);

	// PathField.inside_any_rect, for each man.
	godot::PackedByteArray inside(const godot::PackedVector2Array &pos,
			const godot::TypedArray<godot::Rect2> &rects);

	// The men inside any of `rects` or on its edge (PathField._on_or_inside), but those `leave_out` marks.
	godot::PackedInt32Array on_or_inside(const godot::PackedVector2Array &pos,
			const godot::TypedArray<godot::Rect2> &rects, const godot::PackedByteArray &leave_out);

	// The first `n` men who stand in any of `rects` (Rect2.has_point).
	godot::PackedInt32Array within(const godot::PackedVector2Array &pos,
			const godot::TypedArray<godot::Rect2> &rects, int n);

	// How often each of these has run since the library was loaded, by name: a test's proof that the
	// scripts call it.
	godot::Dictionary runs() const;

protected:
	static void _bind_methods();
};

} // namespace sparta
