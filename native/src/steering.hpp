// What the scripts call: SpartaSteering, by which men of friendly units that crowd each other steer apart
// (SoldierSteering.accumulate).
#pragma once

#include "crowd.hpp"

#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace sparta {

class SpartaSteering : public godot::RefCounted {
	GDCLASS(SpartaSteering, godot::RefCounted)

public:
	// SoldierSteering._steer_pairs, and the grid it reads (SoldierSpatialHash). `given` holds each man's
	// arrays, the pass's numbers and what is asked of the script (scripts/NativeSteering.gd). Returns
	// {steer, candidates, pairs, roots}, or an empty dictionary if `given` does not fit together.
	godot::Dictionary steer_pairs(const godot::Dictionary &given);

protected:
	static void _bind_methods();
};

} // namespace sparta
