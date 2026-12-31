class_name FrameSteps
extends RefCounted
## How many ticks one frame may run. When ticks cost more than the time they stand for, the engine
## runs as many as it may in each frame to catch up, never does, and the picture freezes between
## frames. Fewer ticks a frame leave the battle at the same pace and the picture moving.

## The longest a frame should spend on ticks, in seconds: about 15 frames a second.
const FRAME_S := 1.0 / 15.0


## The ticks a frame may run when each takes `tick_s` seconds to work out and stands for `stands_for`
## seconds: `most` while the battle keeps up, else as many as fit in `frame_s`, and at least one.
static func allowed(tick_s: float, stands_for: float, most: int, frame_s: float = FRAME_S) -> int:
	if tick_s <= stands_for:
		return most
	return clampi(floori(frame_s / tick_s), 1, most)
