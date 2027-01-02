extends RefCounted
## Loads a campaign map from a JSON data file into the in-memory dictionary
## that CampaignState (rules) and CampaignMap (rendering) consume. Externalizing maps
## to data lets several campaigns ship without code changes (see Campaigns.gd) and
## paves the way for the saga layer.
##
## File schema (see data/campaigns/gallic_war.json):
##   {
##     "name": "Gallic War",                 # display name (optional)
##     "blurb": "...",                        # one-line description (optional)
##     "factions": [{"name","color","roster"}, ...],   # color is an HTML hex string.
##                                            # roster (optional): the types of regiment the
##                                            #   faction raises, in order; "army": N takes
##                                            #   them in turn. Absent = the default line.
##     "rulers": [{"name","trait"}, ...],     # optional; parallel to factions.
##                                            # name: ruler's personal name (default "").
##                                            # trait: "aggressive", "defensive", or "normal"
##                                            #   (default "normal"). Controls AI war/peace
##                                            #   thresholds for that faction.
##     "provinces": [
##       {"id","name","owner","army","adj":[ids], "polygon":[[x,y],...], "label":[x,y],
##        "regiments": [{"type","count","morale","training"}, ...],   # optional; the army
##                               # regiment by regiment, in place of "army". A type is one of
##                               # CampaignArmy.TYPES, and what a regiment leaves out is its
##                               # type's own. "army": N raises N full regiments of the
##                               # owner's roster.
##        "one_way": <bool>,     # optional, default false; declares this province's
##                               # one-way exits intentional, suppressing the asymmetry warning
##        "deployment_gap_m": <m>,  # optional; metres between the two armies' spawn lines
##                               # when a clash over this province is fought out in the
##                               # tactical battle (absent = the battle's default gap)
##        "country": <kind>      # optional; the kind of country the province is, one of
##                               # data/countries.json (absent = the standard battlefield)}
##     ],
##     "peace": [[factionA, factionB], ...],   # optional; pairs that start at peace.
##                                              # A 3rd element sets an initial truce in
##                                              # turns: [factionA, factionB, truceTurns].
##     "rivers": [{"name", "between": [[id, id], ...], "course": [[x,y],...]}, ...],
##                                              # optional; rivers that part provinces, and may
##                                              # give their own figures (BorderRiver)
##     "ticks_per_day": 24,                    # optional; campaign clock ticks in one
##                                              # campaign day. Positive integer.
##     "begins": [3, 28],                       # optional; the month and day the war begins on
##                                              # (absent = 1 April)
##     "metres_per_unit": 800.0,               # optional; ground metres one map-plane
##                                              # unit spans. Positive.
##     "origin": [lat, lon]                    # optional; the geographic position the
##                                              # plane's (0, 0) sits at -- its NORTH-WEST
##                                              # corner, since x grows east and y south.
##   }
##
## parse_map() is pure (takes already-parsed JSON) so it's unit-tested without files;
## load_map() reads + JSON-decodes a res:// path and delegates to it. A schema error
## is recoverable (the caller falls back to the default map), so both push_warning()
## with a clear message and return {} (empty = failure) rather than a hard error.

const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")
const CampaignCalendarRef = preload("res://scripts/campaign/CampaignCalendar.gd")
const CampaignYearRef = preload("res://scripts/campaign/CampaignYear.gd")
const CampaignProjectionRef = preload("res://scripts/campaign/CampaignProjection.gd")

const DEFAULT_FACTION_COLOR := Color(0.7, 0.7, 0.7)
## Latitude/longitude bounds an "origin" must fall inside, so a swapped or
## mistyped pair is caught here rather than projecting somewhere impossible.
const MAX_LATITUDE := 90.0
const MAX_LONGITUDE := 180.0


## Read and parse a campaign map from `path` (res://...). Returns {} on any error.
static func load_map(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("Campaign map: file not found: %s" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text == "":
		push_warning("Campaign map: empty or unreadable file: %s" % path)
		return {}
	var json := JSON.new()
	if json.parse(text) != OK:
		push_warning("Campaign map: invalid JSON in %s (line %d): %s"
				% [path, json.get_error_line(), json.get_error_message()])
		return {}
	if typeof(json.data) != TYPE_DICTIONARY:
		push_warning("Campaign map: %s must contain a JSON object" % path)
		return {}
	return parse_map(json.data)


## Validate and convert an already-parsed map dict into the in-memory format
## (PackedVector2Array polygons, Color factions, etc). Returns {} on any error.
static func parse_map(raw: Dictionary) -> Dictionary:
	var factions: Array = raw.get("factions", [])
	if factions.is_empty():
		push_warning("Campaign map: 'factions' must be a non-empty array")
		return {}
	var faction_names: Array[String] = []
	var faction_colors: Array[Color] = []
	var rosters: Array = []
	for f in factions:
		if typeof(f) != TYPE_DICTIONARY or not f.has("name"):
			push_warning("Campaign map: each faction needs a 'name'")
			return {}
		faction_names.append(str(f["name"]))
		faction_colors.append(Color.from_string(str(f.get("color", "")), DEFAULT_FACTION_COLOR))
		var roster: Variant = f.get("roster", CampaignArmyRef.LINE)
		if typeof(roster) != TYPE_ARRAY or roster.is_empty() \
				or not roster.all(func(type: Variant) -> bool: return CampaignArmyRef.TYPES.has(type)):
			push_warning("Campaign map: the 'roster' of %s must name types of regiment, each one of %s"
					% [f["name"], CampaignArmyRef.TYPES.keys()])
			return {}
		rosters.append(roster)

	var raw_provinces: Array = raw.get("provinces", [])
	if raw_provinces.is_empty():
		push_warning("Campaign map: 'provinces' must be a non-empty array")
		return {}

	var provinces: Array = []
	var ids := {}
	for p in raw_provinces:
		if typeof(p) != TYPE_DICTIONARY:
			push_warning("Campaign map: each province must be an object")
			return {}
		for key in ["id", "name", "owner", "adj", "polygon"]:
			if not p.has(key):
				push_warning("Campaign map: province is missing '%s': %s" % [key, p])
				return {}
		var id := int(p["id"])
		if p.has("army") == p.has("regiments"):
			push_warning("Campaign map: province %d needs either an 'army' or its 'regiments'" % id)
			return {}
		if ids.has(id):
			push_warning("Campaign map: duplicate province id %d" % id)
			return {}
		ids[id] = true
		var owner := int(p["owner"])
		if owner < 0 or owner >= faction_names.size():
			push_warning("Campaign map: province %d has owner %d outside 0..%d"
					% [id, owner, faction_names.size() - 1])
			return {}
		var regiments: Variant = CampaignArmyRef.raise(int(p["army"]), rosters[owner]) if p.has("army") \
				else _parse_regiments(p["regiments"], "Campaign map: province %d" % id)
		if regiments == null:
			return {}
		var poly := _to_polygon(p["polygon"])
		if poly.size() < 3:
			push_warning("Campaign map: province %d needs a polygon of >= 3 points" % id)
			return {}
		var adj: Array[int] = []
		var adj_seen := {}
		for n in p["adj"]:
			var neighbor := int(n)
			if neighbor == id:
				push_warning("Campaign map: province %d lists itself in 'adj'" % id)
				return {}
			if adj_seen.has(neighbor):
				push_warning("Campaign map: province %d has duplicate neighbour %d in 'adj'" % [id, neighbor])
				return {}
			adj_seen[neighbor] = true
			adj.append(neighbor)
		var label: Vector2 = polygon_centre(poly)
		if p.has("label"):
			var lbl = _parse_point(p["label"])
			if lbl != null:
				label = lbl
		# Optional "one_way" flag: declares this province's exits intentionally one-way, so
		# the asymmetry check below skips it. Validation-only — movement is already directed.
		# Require a real boolean: bool("false") is true and bool(0) is false in GDScript, so
		# coercing a stray string/number would silently flip intent. Reject instead.
		var one_way := false
		if p.has("one_way"):
			if typeof(p["one_way"]) != TYPE_BOOL:
				push_warning("Campaign map: province %d 'one_way' must be a boolean (true/false)" % id)
				return {}
			one_way = p["one_way"]
		var province: Dictionary = {
			"id": id, "name": str(p["name"]), "owner": owner, "regiments": regiments,
			"adj": adj, "polygon": poly, "label": label,
			"one_way": one_way,
		}
		# Optional "deployment_gap_m": how far apart (metres) the two armies deploy when a
		# clash over this province is fought out in the tactical battle -- an open plain
		# opens wider than a defile. Absent means the battle's own default gap, and it stays
		# absent (not defaulted) so the battle can tell "declared" from "unset". A zero or
		# negative gap would put the defender on or above the attacker's line, so a value
		# must be a positive, finite number; reject it here rather than let the battle assert.
		# BattleMap.parse_line_gap_m is the shared rule, so the demo recorder's input scripts
		# and a campaign's provinces accept and reject exactly the same values.
		if p.has("deployment_gap_m"):
			var gap: Dictionary = BattleMap.parse_line_gap_m(p["deployment_gap_m"])
			if gap.has("error"):
				push_warning("Campaign map: province %d: %s" % [id, gap["error"]])
				return {}
			province["deployment_gap_m"] = gap["gap_m"]
		# Optional "country": the kind of country the province is, which decides the ground a
		# battle there is fought on. Absent means the standard battlefield.
		if p.has("country"):
			if not (p["country"] is String and Country.has_kind(p["country"])):
				push_warning("Campaign map: province %d: country must name a kind in data/countries.json" % id)
				return {}
			province["country"] = p["country"]
		provinces.append(province)

	# Adjacency must reference provinces that exist.
	for prov in provinces:
		for n in prov["adj"]:
			if not ids.has(n):
				push_warning("Campaign map: province %d lists unknown neighbour %d" % [prov["id"], n])
				return {}

	# Adjacency may be one-way: movement uses directed adjacency, so an edge A->B
	# without B->A is a legal one-way pass (e.g. a mountain pass or river crossing). The
	# far more common cause of asymmetry, though, is a hand-edit typo, so warn on any
	# un-flagged one-way edge — unless the source province opts in with "one_way": true,
	# declaring its asymmetric exits intentional. Either way the map still loads; this is
	# a lint, not a hard error (the unknown-neighbour check above already rejects edges to
	# ids that don't exist). The flag is province-level: it silences the warning for *all*
	# of the province's exits, not one edge (simple common case; an edge-level opt-in can
	# follow if a map ever needs mixed intentional/typo exits on the same province).
	var adj_index: Dictionary = {}
	for prov in provinces:
		adj_index[prov["id"]] = prov["adj"]
	for prov in provinces:
		if prov["one_way"]:
			continue
		for n in prov["adj"]:
			if not (prov["id"] in adj_index[n]):
				push_warning(("Campaign map: adjacency %d -> %d is one-way (province %d doesn't list %d back). "
						+ "Set \"one_way\": true on province %d if that's intentional; otherwise it's likely a typo.")
						% [prov["id"], n, n, prov["id"], prov["id"]])

	# Optional rivers between provinces, which a battle over that border is then fought across.
	var river_error: String = BorderRiver.error_in(raw.get("rivers", []), adj_index)
	if river_error != "":
		push_warning("Campaign map: " + river_error)
		return {}

	# Optional initial diplomacy: pairs of faction indices that start at peace,
	# with an optional third element giving an initial truce length in turns.
	# Validated here so a typo is caught at load time rather than silently ignored.
	var peace: Array = []
	var seen_pairs := {}
	for pair in raw.get("peace", []):
		if typeof(pair) != TYPE_ARRAY or pair.size() < 2:
			push_warning("Campaign map: each 'peace' entry must be a [factionA, factionB] pair")
			return {}
		var a := int(pair[0])
		var b := int(pair[1])
		if a < 0 or a >= faction_names.size() or b < 0 or b >= faction_names.size():
			push_warning("Campaign map: 'peace' pair [%d, %d] references an unknown faction" % [a, b])
			return {}
		if a == b:
			# A faction can't be at peace with itself; this is almost certainly a typo,
			# so surface it at load time rather than silently dropping it.
			push_warning("Campaign map: 'peace' pair [%d, %d] lists a faction with itself" % [a, b])
			return {}
		var lo := mini(a, b)
		var hi := maxi(a, b)
		var key := "%d-%d" % [lo, hi]
		if seen_pairs.has(key):
			# Duplicate pair (possibly reversed, e.g. [0, 2] and [2, 0]); make_peace is
			# idempotent so it's harmless, but a redundant entry is a hand-edit slip —
			# reject it at load time to stay consistent with the checks above.
			push_warning("Campaign map: duplicate 'peace' pair [%d, %d]" % [a, b])
			return {}
		seen_pairs[key] = true
		var entry := [lo, hi]
		if pair.size() >= 3:
			var truce_turns := int(pair[2])
			if truce_turns < 0:
				push_warning("Campaign map: 'peace' pair [%d, %d] has a negative truce length %d"
						% [a, b, truce_turns])
				return {}
			# Carry a positive truce through; 0 means "peace, no truce", same as a bare pair.
			if truce_turns > 0:
				entry.append(truce_turns)
		peace.append(entry)

	# Optional rulers: one {name, trait} per faction, surfaced in the turn banner and
	# used to flavour AI diplomacy. CampaignState._init() normalises bad data defensively
	# (truncates/pads to the faction count, unknown traits fall back to "normal"), so this
	# is a soft lint that surfaces likely typos at load time rather than a hard rejection.
	var raw_rulers: Variant = raw.get("rulers", [])
	if typeof(raw_rulers) != TYPE_ARRAY:
		push_warning("Campaign map: 'rulers' should be an array of {name, trait} objects")
	else:
		for r in raw_rulers:
			if typeof(r) != TYPE_DICTIONARY:
				push_warning("Campaign map: each 'rulers' entry should be a {name, trait} object")
				continue
			var t := str(r.get("trait", "normal"))
			if t != "normal" and t != "aggressive" and t != "defensive":
				push_warning(("Campaign map: ruler trait '%s' is not one of "
						+ "normal/aggressive/defensive; it will default to normal") % t)

	# Optional clock and ground-scale parameters. Same validate-and-reject discipline as
	# the keys above, because both fail silently downstream rather than loudly: a
	# non-positive day length pins the date at day one for the whole campaign, and a
	# non-positive scale clamps every march label to millimetres of ground.
	var ticks_per_day: Variant = _parse_ticks_per_day(raw)
	if ticks_per_day == null:
		return {}
	var metres_per_unit: Variant = _parse_metres_per_unit(raw)
	if metres_per_unit == null:
		return {}
	if not CampaignYearRef.is_a_date(raw.get("begins", CampaignYearRef.BEGINS)):
		push_warning("Campaign map: 'begins' must be [month, day], got %s" % str(raw["begins"]))
		return {}
	var origin: Variant = _parse_origin(raw)
	if origin == null:
		return {}

	return {
		"name": str(raw.get("name", "Campaign")),
		"blurb": str(raw.get("blurb", "")),
		"rivers": raw.get("rivers", []),
		"faction_names": faction_names,
		"faction_colors": faction_colors,
		"provinces": provinces,
		"peace": peace,
		"rulers": raw_rulers,
		"ticks_per_day": int(ticks_per_day),
		"begins": raw.get("begins", CampaignYearRef.BEGINS),
		"metres_per_unit": float(metres_per_unit),
		"origin": origin,
	}


## Campaign clock ticks in one campaign day, or null when the map declares a
## non-positive one (which CampaignCalendar can only answer by returning day one
## forever). Defaults to CampaignCalendar's own day length.
static func _parse_ticks_per_day(raw: Dictionary) -> Variant:
	if not raw.has("ticks_per_day"):
		return CampaignCalendarRef.DEFAULT_TICKS_PER_DAY
	var ticks := int(raw["ticks_per_day"])
	if ticks <= 0:
		push_warning("Campaign map: 'ticks_per_day' must be a positive integer, got %s"
				% str(raw["ticks_per_day"]))
		return null
	return ticks


## Ground metres one map-plane unit spans, or null when the map declares a
## non-positive scale (which CampaignProjection can only clamp, silently).
static func _parse_metres_per_unit(raw: Dictionary) -> Variant:
	if not raw.has("metres_per_unit"):
		return CampaignProjectionRef.DEFAULT_METRES_PER_UNIT
	var scale := float(raw["metres_per_unit"])
	if scale <= 0.0:
		push_warning("Campaign map: 'metres_per_unit' must be a positive number, got %s"
				% str(raw["metres_per_unit"]))
		return null
	return scale


## The campaign's projection origin as [lat, lon], or null when the map declares a
## malformed or out-of-range one. Defaults to CampaignProjection's own origin.
static func _parse_origin(raw: Dictionary) -> Variant:
	if not raw.has("origin"):
		return [CampaignProjectionRef.DEFAULT_ORIGIN_LAT, CampaignProjectionRef.DEFAULT_ORIGIN_LON]
	var point = _parse_point(raw["origin"])
	if point == null:
		push_warning("Campaign map: 'origin' must be a [latitude, longitude] pair, got %s"
				% str(raw["origin"]))
		return null
	if absf(point.x) > MAX_LATITUDE or absf(point.y) > MAX_LONGITUDE:
		push_warning("Campaign map: 'origin' [%f, %f] is outside +/-%d latitude, +/-%d longitude"
				% [point.x, point.y, int(MAX_LATITUDE), int(MAX_LONGITUDE)])
		return null
	return [point.x, point.y]


static func _to_polygon(points: Variant) -> PackedVector2Array:
	var out := PackedVector2Array()
	if typeof(points) != TYPE_ARRAY:
		return out
	for pt in points:
		var v = _parse_point(pt)
		if v == null:
			# A malformed vertex invalidates the whole polygon, so the caller's
			# ">= 3 points" check rejects the province (no spurious origin vertex).
			return PackedVector2Array()
		out.append(v)
	return out


## Parse an [x, y] point, or null if malformed (caller rejects or falls back).
static func _parse_point(pt: Variant) -> Variant:
	if typeof(pt) == TYPE_ARRAY and pt.size() >= 2:
		return Vector2(float(pt[0]), float(pt[1]))
	return null


## Average of a polygon's vertices -- a province's default map anchor, used for its
## label point here and for the point marches measure between (CampaignGeography).
## Deliberately not the area centroid: it is cheap, it is what the label wants, and
## for a concave province it can fall outside the polygon, so anything that must be
## INSIDE a province needs its own point rather than this one.
static func polygon_centre(poly: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for v in poly:
		sum += v
	return sum / maxi(1, poly.size())


## The regiments of a map file's list, or null, with a warning naming `where`, if one is no
## regiment. Only its type must be given.
static func _parse_regiments(raw: Variant, where: String) -> Variant:
	if typeof(raw) != TYPE_ARRAY:
		push_warning("%s 'regiments' must be an array of {type, count, morale, training}" % where)
		return null
	var out: Array = []
	for r: Variant in raw:
		if typeof(r) != TYPE_DICTIONARY or not CampaignArmyRef.TYPES.has(str(r.get("type", ""))):
			push_warning("%s has a regiment that is none of %s: %s" % [where, ", ".join(CampaignArmyRef.TYPES.keys()), r])
			return null
		var own: Dictionary = CampaignArmyRef.regiment(str(r["type"]))
		for key: String in ["count", "morale", "training"]:
			if r.has(key) and typeof(r[key]) != TYPE_INT and typeof(r[key]) != TYPE_FLOAT:
				push_warning("%s has a regiment whose '%s' is no number: %s" % [where, key, r])
				return null
		own["count"] = int(r.get("count", own["count"]))
		own["morale"] = float(r.get("morale", own["morale"]))
		own["training"] = float(r.get("training", own["training"]))
		if own["count"] < 1 or own["morale"] <= 0.0 or own["morale"] > CampaignArmyRef.FULL_MORALE \
				or own["training"] < 0.0 or own["training"] > 1.0:
			push_warning("%s has a regiment with a figure out of range: %s" % [where, r])
			return null
		out.append(own)
	return out
