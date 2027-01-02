// What the scripts call: SpartaPushBack, the push-back's C++ passes over a PushBackCrowd.
#pragma once

#include "crowd.hpp"

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace sparta {

class SpartaPushBack : public godot::RefCounted {
	GDCLASS(SpartaPushBack, godot::RefCounted)

public:
	// The solver's constants, from the scripts that own them. Called once, before any pass.
	void configure(double coincident, double roundoff, double rest_speed);

	// What a blow does, from the scripts that own it. Called once, before any pass.
	void configure_blows(double gate, double threshold, double bracing, double speed_max, double flee);

	// PushBackPairs._pairs
	godot::PackedInt32Array pairs(const godot::Ref<godot::RefCounted> &crowd,
			const godot::Ref<godot::RefCounted> &grid, const godot::PackedFloat32Array &reach,
			const godot::PackedFloat32Array &span);

	// PushBackStopShort._stop_short, `rounds` being SoldierPushBack.iterations.
	void stop_short(const godot::Ref<godot::RefCounted> &crowd, const godot::PackedInt32Array &pairs,
			double delta, const godot::Ref<godot::RefCounted> &grid, double look, double longest,
			int rounds);

	// PushBackFelt._touching
	void touching(const godot::Ref<godot::RefCounted> &crowd, const godot::PackedInt32Array &pairs);

	// PushBackFelt._scatter's lists, `firsts` being each unit's first man in the crowd, and then its size.
	godot::Array felt_lists(const godot::Ref<godot::RefCounted> &crowd,
			const godot::PackedInt32Array &firsts);

	// How often touching and felt_lists have run since the library was loaded: a test's proof that the
	// scripts call them.
	godot::Dictionary felt_runs() const;

	// PushBackComrades._go_together, for each pair of `pairs` that `comrades` names.
	void go_together(const godot::Ref<godot::RefCounted> &crowd, const godot::PackedInt32Array &pairs,
			const godot::PackedInt32Array &comrades, const godot::PackedVector2Array &before);

	// SoldierPressStop.settle, `passes` being how many _spread makes at most.
	int64_t press_stop(const godot::Ref<godot::RefCounted> &crowd, const godot::PackedInt32Array &pairs,
			const godot::PackedInt32Array &touching, const godot::PackedByteArray &blow,
			const godot::PackedByteArray &met, int passes);

	// PushBackGround._keep_on_ground
	void keep_on_ground(const godot::Ref<godot::RefCounted> &crowd,
			const godot::PackedVector2Array &before, double delta);

	// How often each of the three above has run, as felt_runs says for its two.
	godot::Dictionary stop_runs() const;

	// How many men the last pass read off the grid, for SimOps.GRID_CANDIDATE.
	int64_t candidates() const;

protected:
	static void _bind_methods();

private:
	Constants constants;
	Blows blows;
	int64_t read_off_grid = 0;
};

} // namespace sparta
