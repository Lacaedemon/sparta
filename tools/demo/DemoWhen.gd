class_name DemoWhen
extends RefCounted
## When a check's reading was at its worst, and when it first went past its limit, so that a reader
## of a verdict knows where in the clip to look (DemoDefects).


## `verdict` with the ticks its `readings` give it, each reading [tick, value, past the limit].
## `worst_tick` is the first tick of the worst value: the greatest if `above`, else the least.
## `first_tick` is the first tick past the limit; one such reading need not fail a check that asks
## for several in a row. Each is left out when there is none: a check that counts faults and found
## none has no worst moment.
static func stamp(verdict: Dictionary, readings: Array, above: bool = true) -> Dictionary:
	var worst = null
	for reading: Array in readings:
		var value: float = float(reading[1])
		if bool(reading[2]) and not verdict.has("first_tick"):
			verdict["first_tick"] = int(reading[0])
		if above and value <= 0.0:
			continue
		if worst == null or (value > worst if above else value < worst):
			worst = value
			verdict["worst_tick"] = int(reading[0])
	return verdict


## Those of `ticks` read as `values`, one for one, as readings held to a greatest `limit`.
static func readings(ticks: Array, values: Array, limit: float) -> Array:
	var out: Array = []
	for i in range(values.size()):
		out.append([ticks[i], values[i], float(values[i]) > limit])
	return out


## What `verdict` says of its ticks, for its printed line: "" when it has none.
static func note(verdict: Dictionary) -> String:
	var out := ""
	for key: String in ["worst_tick", "first_tick"]:
		if verdict.has(key):
			out += " %s=%d" % [key, int(verdict[key])]
	return out
