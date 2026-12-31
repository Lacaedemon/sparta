class_name DemoRouteWindows
extends RefCounted
## Which pairs of samples a man's route within his block is read between (DemoDefects, path_crossing
## and file_crossing).
##
## A route counts only once it is longer than a floor, so read between two samples a few ticks apart
## a man at a walk never has one: nobody is looked at, and the check reads clean however the men
## cross. So routes are read a second time over windows long enough for a walk to clear the floor.
## A transcript already sampled that sparsely gives the same pairs both times.

## The shortest window (seconds) a route is read over, whatever the samples' spacing.
const WINDOW_SECONDS := 1.0
## How long (seconds) crossings a few men at a time are added up over: the walk across a troop.
const SPREAD_SECONDS := 10.0


## The stretches of consecutive samples whose routes can be read: every sample admitted by `mask`
## and the headcount unchanged, since a casualty renumbers the men. Each is a list of sample
## indices, two or more.
static func stretches(counts: Array, mask: Array) -> Array:
	var out: Array = []
	var run: Array = []
	for i in range(counts.size()):
		if not run.is_empty() and (not bool(mask[i]) or counts[i] != counts[i - 1]):
			if run.size() > 1:
				out.append(run)
			run = []
		if bool(mask[i]):
			run.append(i)
	if run.size() > 1:
		out.append(run)
	return out


## The samples of `stretch` at which its windows of at least `seconds` begin and end. What is
## left at the end, too short for a window of its own, belongs to the last one; a stretch shorter
## than one window is read from end to end.
static func ends(stretch: Array, ticks: Array, seconds: float = WINDOW_SECONDS,
		tps: float = 60.0) -> Array:
	var window: int = roundi(seconds * tps)
	var last: int = stretch[-1]
	var out: Array = [stretch[0]]
	for i: int in stretch:
		if int(ticks[i]) - int(ticks[out[-1]]) >= window and int(ticks[last]) - int(ticks[i]) >= window:
			out.append(i)
	out.append(last)
	return out


## The largest share of any one group's men who crossed within `seconds`, beyond the group's worst
## window there: what is left once a single bad window is forgiven as a transient. `met` holds, for
## each window between two of `at` (sample indices), the men who crossed as man -> group; `sizes`
## the men in each group. A window twice WINDOW_SECONDS long or more, between samples far apart, adds
## nothing: there a man walks well onto the ground of the man ahead, and their routes cross though
## neither has passed the other. `raised` gets [tick, share] each time a later window raises the share.
static func spread(met: Array, at: Array, ticks: Array, sizes: Dictionary,
		seconds: float = SPREAD_SECONDS, tps: float = 60.0, raised: Array = []) -> float:
	var out := 0.0
	for first in range(met.size()):
		var men: Dictionary = {}   # group -> the men of it who crossed so far, each once
		var worst: Dictionary = {}   # group -> the most of it who crossed in one window
		for w in range(first, met.size()):
			if int(ticks[at[w + 1]]) - int(ticks[at[first]]) > roundi(seconds * tps):
				break
			if int(ticks[at[w + 1]]) - int(ticks[at[w]]) >= roundi(2.0 * WINDOW_SECONDS * tps):
				continue
			for man in met[w]:
				var group: int = met[w][man]
				men.get_or_add(group, {})[man] = true
				worst[group] = maxi(int(worst.get(group, 0)), met[w].values().count(group))
			for group in men:
				var share: float = float(men[group].size() - int(worst[group])) / float(sizes[group])
				if share > out:
					raised.append([ticks[at[w + 1]], share])
					out = share
	return out
