class_name Country
extends RefCounted
## What lies on the battlefield in each kind of country (data/countries.json): a province that is
## woods has woods between the armies. A place keeps its ground. The patches are dealt from the
## place's own seed, cell by cell out from the middle of the field, so that every battle fought
## there finds the same ones, and a larger army only sees more of them. Pure functions.

const TABLE_PATH := "res://data/countries.json"
const WorldScaleRef = preload("res://scripts/WorldScale.gd")
## Steps of the golden ratio, and of its like for two dimensions. They spread the dealt numbers
## evenly: of any four cells in a row, one at least falls in a share of 0.4.
const ALONG: float = 0.618034
const DEEP: float = 0.754878

static var _table: Dictionary = {}


static func table() -> Dictionary:
	if _table.is_empty():
		_table = JSON.parse_string(FileAccess.get_file_as_string(TABLE_PATH))
		assert(not _table.is_empty(), "countries.json cannot be read")
	return _table


static func has_kind(kind: String) -> bool:
	return table()["countries"].has(kind)


## What the player reads for `kind`.
static func display_name(kind: String) -> String:
	return str(table()["countries"][kind]["name"]) if has_kind(kind) else ""


## The seed of province `id` of the campaign called `campaign`.
static func seed_of(campaign: String, id: int) -> int:
	return ("%s/%d" % [campaign, id]).hash()


## The terrain patches between two armies drawn up on `spawn_lines`, as Battle.terrain holds them.
static func lay(kind: String, place_seed: int, field: Rect2, spawn_lines: Array,
		t: Dictionary = table()) -> Array:
	var lane: float = WorldScaleRef.m_to_wu(t["countries"][kind]["lane_m"])
	var out: Array = []
	for cell in _deal(kind, place_seed, field, spawn_lines, t):
		if cell["has"].has("kind"):
			out.append(_patch_in(cell["box"], cell["has"], lane, cell["deal"]))
	return out


## The hills between them that men can climb, as Battle.rises holds them. One may be deeper than the ground between
## the lines: then a line stands on its foot.
static func rises(kind: String, place_seed: int, field: Rect2, spawn_lines: Array,
		t: Dictionary = table()) -> Array[Rise]:
	var entries: Array = []
	for cell in _deal(kind, place_seed, field, spawn_lines, t):
		if cell["has"].has("grade"):
			entries.append(_rise_in(cell["box"], cell["has"], cell["deal"]))
	return Rise.parse(entries)["rises"]


## The cells of that ground which hold something: the cell's `box`, what it `has`, and the `deal` for the rest.
static func _deal(kind: String, place_seed: int, field: Rect2, spawn_lines: Array, t: Dictionary) -> Array:
	var country: Dictionary = t["countries"][kind]
	var clear: float = WorldScaleRef.m_to_wu(t["clear_of_line_m"])
	var top: float = float(spawn_lines[0]) + clear
	var depth: float = float(spawn_lines[1]) - clear - top
	var cell: float = WorldScaleRef.m_to_wu(t["cell_m"])
	var beside: int = floori(field.size.x * 0.5 / cell)
	var rows: int = maxi(1, floori(depth / cell))
	var out: Array = []
	if depth <= 0.0:
		return out
	for row in range(rows):
		for column in range(-beside, beside):
			var box := Rect2(field.get_center().x + column * cell, top + row * depth / rows, cell, depth / rows)
			var deal := RandomNumberGenerator.new()
			deal.seed = place_seed
			var drawn: float = fposmod(deal.randf() + column * ALONG + row * DEEP, 1.0)
			deal.seed = hash([place_seed, column, row])
			for thing in country.get("rises", []) + country["patches"]:
				if drawn < float(thing["share"]):
					out.append({"box": box, "has": thing, "deal": deal})
					break
				drawn -= float(thing["share"])
	return out


## `patch` somewhere in the cell `box`, half a lane clear of the cells to left and right.
static func _patch_in(box: Rect2, patch: Dictionary, lane: float, deal: RandomNumberGenerator) -> Dictionary:
	var least: float = WorldScaleRef.m_to_wu(patch["size_m"][0])
	var most: float = WorldScaleRef.m_to_wu(patch["size_m"][1])
	var wide: float = minf(deal.randf_range(least, most), box.size.x - lane)
	var deep: float = minf(deal.randf_range(least, most), box.size.y)
	var at := Vector2(box.position.x + lane * 0.5 + deal.randf() * (box.size.x - lane - wide),
			box.position.y + deal.randf() * (box.size.y - deep))
	var out: Dictionary = patch.duplicate()
	out.erase("share")
	out.erase("size_m")
	out["rect"] = Rect2(at.round(), Vector2(wide, deep).floor())
	return out


## The map entry (Rise.parse) for `thing`, a hill as steep at its steepest as the deal says, in the cell `box`.
static func _rise_in(box: Rect2, thing: Dictionary, deal: RandomNumberGenerator) -> Dictionary:
	var size_m: float = deal.randf_range(thing["size_m"][0], thing["size_m"][1])
	var size: float = floorf(WorldScaleRef.m_to_wu(size_m))
	var grade: float = deal.randf_range(thing["grade"][0], thing["grade"][1])
	var spare: Vector2 = (box.size - Vector2(size, size)).max(Vector2.ZERO)
	var at: Vector2 = box.get_center() - Vector2(size, size) * 0.5 \
			+ spare * Vector2(deal.randf() - 0.5, deal.randf() - 0.5)
	return {"rect": [roundf(at.x), roundf(at.y), size, size], "crown": thing["crown"],
			"height_m": snappedf(grade * (1.0 - float(thing["crown"])) * size_m / 3.0, 0.01)}   # Rise.steepest
