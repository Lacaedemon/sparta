class_name ExelismosPlan
## Where each man of a countermarch goes next, read off the man ahead of him in his file.
## Asclepiodotus 10.13 to 10.16 and Aelian 27 and 28: the files go through the intervals beside them.
##   MACEDONIAN -- the leader faces about where he stands; each man behind him in turn goes on past him
##                 on the right, stands behind the man who went before him, and faces about.
##   LACONIAN   -- the leader faces about and goes past his whole file; each man faces about as the man
##                 ahead has gone by and follows him; the closer faces about on his own ground.
##   CHORAL     -- the leader faces about and goes down to where the closer stood; the file goes up to
##                 the front after him and round, and the closer ends where the leader stood.
## Men go forward on their file's line and back in the interval to its right, so none meet head on.
## Pure: functions of their arguments only. Depths run to the rear of the old front, along its back.

## What a man is at: standing (or going up) in his file, in the interval, or going to his new place.
enum { WAITS, PASSES, HOME }


## What each man is at now, from what each was at (`was`). `ahead` and `closer` name the man ahead of
## each man (-1 for a leader) and the last man of his file; `deep` is how deep each stands; `front` is
## the old front line's depth; `pitch` the space between ranks, and `body` a man's breadth.
static func phases(variant: int, was: PackedByteArray, ahead: PackedInt32Array,
		closer: PackedInt32Array, deep: PackedFloat32Array, front: float, pitch: float,
		body: float) -> PackedByteArray:
	var out := PackedByteArray(was)
	for i in range(was.size()):
		var a: int = ahead[i]
		var c: int = closer[i]
		match variant:
			Unit.CountermarchVariant.MACEDONIAN:
				if a < 0:
					out[i] = HOME
				elif was[i] == WAITS and (ahead[a] < 0 or deep[a] <= deep[i] - pitch - body):
					out[i] = PASSES
				elif was[i] == PASSES and was[a] == HOME and deep[i] <= deep[a] - pitch + body:
					out[i] = HOME
			Unit.CountermarchVariant.LACONIAN:
				if c == i:
					out[i] = HOME
				elif was[i] == WAITS and (a < 0 or deep[a] >= deep[i] + body):
					out[i] = PASSES
				elif was[i] == PASSES and deep[i] >= deep[c] + pitch - body:
					out[i] = HOME
			_:
				var up: bool = deep[i] <= front + body
				if was[i] == WAITS and up and (a < 0 or was[a] != WAITS and deep[a] >= front + pitch):
					out[i] = HOME if c == i else PASSES
				elif was[i] == PASSES and (was[c] == HOME or deep[c] <= deep[i] - pitch):
					out[i] = HOME   # the last man of his file has come up by him
	return out


## How deep each man's next place lies, given what he is at (`at`); `ranks` counts the block's. A man who
## goes on past his file in the interval keeps close behind the one ahead, half a rank's space if they halt.
static func depths(variant: int, at: PackedByteArray, ahead: PackedInt32Array,
		deep: PackedFloat32Array, front: float, ranks: int, pitch: float) -> PackedFloat32Array:
	var out := PackedFloat32Array(deep)
	var back: float = float(ranks - 1) * pitch
	for i in range(at.size()):
		var a: int = ahead[i]
		if variant == Unit.CountermarchVariant.MACEDONIAN:
			if a < 0:
				out[i] = front
			elif at[i] != WAITS:
				out[i] = deep[a] - pitch if at[a] == HOME else minf(deep[i], deep[a] + 0.5 * pitch)
		elif at[i] != WAITS:
			var close: float = 0.5 if a >= 0 and at[i] == PASSES and at[a] == PASSES \
					and variant == Unit.CountermarchVariant.LACONIAN else 1.0
			var far: float = front + (2.0 * back if variant == Unit.CountermarchVariant.LACONIAN else back)
			out[i] = far if a < 0 else maxf(deep[i], deep[a] - close * pitch)
			if a >= 0 and at[i] == HOME and at[a] == HOME:
				out[i] = deep[a] - pitch   # he dresses on the man ahead, back too where the file has bunched
		elif variant == Unit.CountermarchVariant.CHORAL:
			out[i] = minf(deep[i], deep[a] + pitch if a >= 0 and at[a] == WAITS else front)
	return out


## Whether each man has faced about, or does: the leader of a Macedonian file and every man once he
## goes to his place in it; in the others whoever has set out, and a closer once he is passed.
static func faces_about(variant: int, at: PackedByteArray, ahead: PackedInt32Array,
		deep: PackedFloat32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(at.size())
	for i in range(at.size()):
		var a: int = ahead[i]
		if at[i] == HOME:
			out[i] = 1 if variant != Unit.CountermarchVariant.LACONIAN or a < 0 or deep[a] > deep[i] else 0
		elif at[i] == PASSES:
			out[i] = 0 if variant == Unit.CountermarchVariant.MACEDONIAN else 1
	return out
