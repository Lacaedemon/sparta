class_name RiverMap
extends RefCounted
## Reads and writes a map's `rivers` list (BattleMap): each river a `rect` in world units
## holding the whole channel, banks included, the axis it flows along (`flow`, "x" or "y"),
## and its `depth_m`, `bank_rise_m`, `bank_run_m` and `shelf_m` in metres (see River). Its
## `fords` each run `from`..`to` along the flow axis, in world units, at their own `depth_m`. `current_mps`, 0 when
## left out, is how fast the water runs, in metres a second: below 0 it runs down the axis, toward smaller
## coordinates. A ford can give its own. `water_c` is how warm the water is, in degrees Celsius; left out, it chills nobody.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## Steepest bank or shelf a map may lay: the cost of climbing was measured up to here (Minetti et al. 2002).
const MAX_GRADE := 0.45
const LENGTH_KEYS := ["depth_m", "bank_rise_m", "bank_run_m", "shelf_m"]


## Parse `raw` into {rivers: Array[River]}, or {error: String} naming the first problem.
static func parse(raw) -> Dictionary:
	if not (raw is Array):
		return {"error": "map.rivers must be an array of river objects"}
	var rivers: Array[River] = []
	for r in raw:
		if not (r is Dictionary) or not _numbers(r.get("rect"), 4) \
				or float(r["rect"][2]) <= 0.0 or float(r["rect"][3]) <= 0.0:
			return {"error": "each map.rivers entry needs a rect: [x, y, w, h]"}
		if r.get("flow") != "x" and r.get("flow") != "y":
			return {"error": "a river's flow must be 'x' or 'y'"}
		var lengths: Array = LENGTH_KEYS.map(func(k): return r.get(k))
		if not _numbers(lengths, LENGTH_KEYS.size()) or lengths.min() < 0.0:
			return {"error": "a river needs %s, each zero or more metres" % ", ".join(LENGTH_KEYS)}
		var river := River.new()
		river.source = r
		river.rect = Rect2(float(r["rect"][0]), float(r["rect"][1]), float(r["rect"][2]), float(r["rect"][3]))
		river.flow = 0 if r["flow"] == "x" else 1
		river.depth = WorldScaleRef.m_to_wu(float(r["depth_m"]))
		river.bank_rise = WorldScaleRef.m_to_wu(float(r["bank_rise_m"]))
		river.bank_run = WorldScaleRef.m_to_wu(float(r["bank_run_m"]))
		river.shelf = WorldScaleRef.m_to_wu(float(r["shelf_m"]))
		if not _numbers([r.get("current_mps", 0.0)], 1):
			return {"error": "a river's current_mps must be a number"}
		river.current = WorldScaleRef.m_to_wu(float(r.get("current_mps", 0.0)))
		if r.has("water_c"):
			if not _numbers([r["water_c"]], 1) or float(r["water_c"]) < 0.0:
				return {"error": "a river's water_c must be a number, 0 or more"}
			river.colder = maxf(0.0, float(ColdTable.shipped()["warm_c"]) - float(r["water_c"]))
		var fords = r.get("fords", [])
		if not (fords is Array):
			return {"error": "a river's fords must be an array"}
		for f in fords:
			if not (f is Dictionary) or not _numbers([f.get("from"), f.get("to"), f.get("depth_m"),
					f.get("current_mps", 0.0)], 4) \
					or float(f["to"]) <= float(f["from"]) or float(f["depth_m"]) < 0.0:
				return {"error": "a ford needs from, to (from first) and depth_m, and a number for any current_mps"}
			river.fords.append({"from": float(f["from"]), "to": float(f["to"]),
					"depth": WorldScaleRef.m_to_wu(float(f["depth_m"])),
					"current": WorldScaleRef.m_to_wu(float(f.get("current_mps", r.get("current_mps", 0.0))))})
		if _shape_error(river) != "":
			return {"error": _shape_error(river)}
		rivers.append(river)
	return {"rivers": rivers}


## What is wrong with `river`'s cross-section, or "".
static func _shape_error(river: River) -> String:
	var deepest: float = river.depth
	for f in river.fords:
		deepest = maxf(deepest, float(f["depth"]))
	if river.bank_rise > MAX_GRADE * river.bank_run or deepest > MAX_GRADE * river.shelf:
		return "a river's banks and shelves can climb at most %.2f m in a metre" % MAX_GRADE
	if 2.0 * (river.bank_run + river.shelf) > river.rect.size[1 - river.flow]:
		return "a river's rect must be wide enough for both banks and shelves"
	return ""


## `rivers` as JSON: the very entries they were parsed from, so a replay lays the same water to the last bit.
static func serialize(rivers: Array) -> Array:
	return rivers.map(func(r: River) -> Dictionary: return r.source.duplicate(true))


## Whether `raw` is a list of `count` finite numbers.
static func _numbers(raw, count: int) -> bool:
	return raw is Array and (raw as Array).size() == count and (raw as Array).all(
			func(v) -> bool: return (v is float or v is int) and is_finite(float(v)))
