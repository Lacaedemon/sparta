class_name BorderRiver
extends RefCounted
## The rivers that part provinces of a campaign map (its `rivers`): an army that attacks over one has to
## win its fords. Each entry has a `name`, `between`, the pairs of province ids it parts, and `course`,
## the points it is drawn through on the map. It may give any figure of data/border_rivers.json its own
## value. A river keeps its fords: they are dealt from the seed of the two provinces, evenly along the
## stream out from the middle of the field, so that every battle there finds them in the same places, and
## a wider field only sees more of them. Pure functions.

const FIGURES_PATH := "res://data/border_rivers.json"
const WorldScaleRef = preload("res://scripts/WorldScale.gd")
static var _figures: Dictionary = {}


static func figures() -> Dictionary:
	if _figures.is_empty():
		_figures = JSON.parse_string(FileAccess.get_file_as_string(FIGURES_PATH))
		_figures.erase("_comment")
	return _figures


## The river between provinces `a` and `b` among a map's `rivers`, with every figure filled in, {} with none.
static func between(rivers: Array, a: int, b: int, base: Dictionary = figures()) -> Dictionary:
	for river: Dictionary in rivers:
		for pair: Array in river["between"]:
			if [int(pair[0]), int(pair[1])] in [[a, b], [b, a]]:
				return river.merged(base)
	return {}


## How far apart two armies draw up with `river` between them.
static func gap_m(river: Dictionary) -> float:
	return float(river["width_m"]) + 2.0 * float(river["stand_off_m"])


## The seed of the stretch of river between provinces `a` and `b` of the campaign called `campaign`.
static func seed_of(campaign: String, a: int, b: int) -> int:
	return ("%s/%d/%d" % [campaign, mini(a, b), maxi(a, b)]).hash()


## The entry of a battle map's `rivers` (RiverMap.parse) for `river`, midway between two armies drawn up
## on `spawn_lines` of `field`, flowing across the whole of it.
static func entry(river: Dictionary, place_seed: int, field: Rect2, spawn_lines: Array) -> Dictionary:
	var width: float = WorldScaleRef.m_to_wu(river["width_m"])
	var middle: float = (float(spawn_lines[0]) + float(spawn_lines[1])) * 0.5
	var out: Dictionary = {"flow": "x", "fords": _fords(river, place_seed, field),
			"rect": [field.position.x, roundf(middle - width * 0.5), field.size.x, width]}
	for key: String in RiverMap.LENGTH_KEYS + ["current_mps", "water_c"]:
		if river.has(key):
			out[key] = float(river[key])
	return out


static func _fords(river: Dictionary, place_seed: int, field: Rect2) -> Array:
	var every: float = WorldScaleRef.m_to_wu(river["ford_every_m"])
	var wide: float = WorldScaleRef.m_to_wu(river["ford_width_m"])
	var beside: int = ceili(field.size.x * 0.5 / every)
	var out: Array = []
	for cell in range(-beside, beside):
		var deal := RandomNumberGenerator.new()
		deal.seed = hash([place_seed, cell])
		var at: float = roundf(field.get_center().x + cell * every + deal.randf() * (every - wide))
		if at >= field.position.x and at + wide <= field.end.x:
			out.append({"from": at, "to": at + wide, "depth_m": snappedf(
					deal.randf_range(river["ford_depth_m"][0], river["ford_depth_m"][1]), 0.01)})
	return out


## The ground of `country` (Country) between two armies drawn up on `spawn_lines`: with a river among
## `rivers`, dealt for each bank on its own, and no hill reaches into the water.
static func country_by(rivers: Array[River], country: String, place_seed: int, field: Rect2,
		spawn_lines: Array) -> Dictionary:
	var out: Dictionary = {"terrain": [], "rises": []}
	var banks: Array = [spawn_lines]
	if not rivers.is_empty():
		banks = [[spawn_lines[0], rivers[0].rect.position.y], [rivers[0].rect.end.y, spawn_lines[1]]]
	for i in range(banks.size()):
		out["terrain"].append_array(Country.lay(country, place_seed + i, field, banks[i]))
		for rise in Country.rises(country, place_seed + i, field, banks[i]):
			if not rivers.any(func(r: River) -> bool: return r.rect.intersects(rise.rect)):
				out["rises"].append(rise)
	return out


## What is wrong with `raw`, a map's `rivers`, where `adjacency` lists each province's neighbours, or "".
static func error_in(raw: Variant, adjacency: Dictionary) -> String:
	if not raw is Array:
		return "'rivers' must be an array of rivers"
	for river: Variant in raw:
		if not (river is Dictionary and river.get("name") is String and river.get("between") is Array
				and river.get("course") is Array and river["course"].size() >= 2
				and river["course"].all(func(at: Variant) -> bool: return RiverMap._numbers(at, 2))):
			return "each river needs a 'name', the pairs it is 'between', and a 'course' of 2 points or more"
		for pair: Variant in river["between"]:
			if not RiverMap._numbers(pair, 2) or not int(pair[1]) in adjacency.get(int(pair[0]), []):
				return "%s must lie between pairs of neighbouring provinces, not %s" % [river["name"], pair]
		var trial: Dictionary = entry(river.merged(figures()), 0, Rect2(0, 0, 2000, 2000), [0, 2000])
		if RiverMap.parse([trial]).has("error"):
			return "%s: %s" % [river["name"], RiverMap.parse([trial])["error"]]
	return ""
