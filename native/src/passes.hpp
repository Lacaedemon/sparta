// The passes of the push-back that have a C++ version. Each says which script it is a copy of: the
// script is the rule, and both change together (native/README.md).
#pragma once

#include "crowd.hpp"
#include "grid.hpp"

namespace sparta {

// PushBackPairs._pairs
Ints pairs_in_reach(const Crowd &c, const Grid &grid, const float *reach, const float *span);

// PushBackStopShort._stop_short
void stop_short(Crowd &c, const Ints &pairs, double delta, const Grid &grid, double look,
		double longest, int rounds);

// PushBackBrake._brake_for (with PushBackAhead._look_ahead)
Ints brake_for(Crowd &c, double delta, const Grid &grid, double longest, Ints &ahead, Ints &beside);

// PushBackGiveWay._give_way (with PushBackGoRound, PushBackYield, PushBackSidestep, PushBackAlongRow)
Bytes give_way(Crowd &c, const Ints &pairs, const Bytes &cut, const Points &want, double delta,
		const Grid &grid, double look, const Ints &ahead);

// PushBackFollow._follow (with PushBackDoubt)
void follow(Crowd &c, const Ints &pairs, const Bytes &cut, double delta, const Bytes &taken);

} // namespace sparta
