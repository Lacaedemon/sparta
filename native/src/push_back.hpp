// What the scripts call: SpartaPushBack, the push-back's C++ passes over a PushBackCrowd.
#pragma once

#include "crowd.hpp"

namespace sparta {

class SpartaPushBack : public godot::RefCounted {
	GDCLASS(SpartaPushBack, godot::RefCounted)

public:
	// The solver's constants, from the scripts that own them. Called once, before any pass.
	void configure(double coincident, double roundoff, double rest_speed);

	// PushBackPairs._pairs
	godot::PackedInt32Array pairs(const godot::Ref<godot::RefCounted> &crowd,
			const godot::Ref<godot::RefCounted> &grid, const godot::PackedFloat32Array &reach,
			const godot::PackedFloat32Array &span);

	// PushBackStopShort._stop_short, `rounds` being SoldierPushBack.iterations.
	void stop_short(const godot::Ref<godot::RefCounted> &crowd, const godot::PackedInt32Array &pairs,
			double delta, const godot::Ref<godot::RefCounted> &grid, double look, double longest,
			int rounds);

	// How many men the last pass read off the grid, for SimOps.GRID_CANDIDATE.
	int64_t candidates() const;

protected:
	static void _bind_methods();

private:
	Constants constants;
	int64_t read_off_grid = 0;
};

} // namespace sparta
