class_name Exelismos
## A block's countermarch (exelismos) done by its men: each goes by what he sees of the man ahead of
## him and of the last man of his file (ExelismosPlan), and none by a slot. It needs open order, so a
## man can go through the interval between two files. The drill's state is Unit._exelismos: "variant",
## and once it has begun "at" (what each man is at), "lines" (how far across each file stood), "front"
## (the old front line), "ranks", and "rest" (how long nobody has moved, s).

const STUCK_S: float = 1.5   # nobody moves for so long: rock or friends bar the way, and they stop there


## Whether `unit` can countermarch man by man: it has its men (close tier), they keep files
## (UnitFormation.file_major_block_slots), more than one deep, and two bodies pass in the interval between files `pitch` wu apart.
static func can(unit: Unit, pitch: float) -> bool:
	return unit._sim_soldier_pos.size() == unit.soldiers and unit._effective_file_major_reform() \
			and not unit.in_square() and SquaresFirst.is_square(unit) \
			and UnitFormation.ranks_for(unit.soldiers, unit.formation_files(unit.soldiers)) > 1 \
			and 0.5 * pitch >= 2.0 * unit.soldier_body_radius()


## The men step off: write down where the files and the front line stand.
static func begin(unit: Unit) -> void:
	var n: int = unit.soldiers
	var files: int = unit.formation_files(n)
	unit._ensure_file_assignment(n, files)
	unit.write_down_ranks()
	var right: Vector2 = SoldierFollow.right_of(unit.facing)
	var lines: Dictionary = {}
	for i in range(n):
		if unit._sim_soldier_rank[i] == 0:
			lines[unit._sim_soldier_file[i]] = unit._sim_soldier_pos[i].dot(right)
			if unit._sim_soldier_file[i] == files / 2 or not unit._exelismos.has("front"):
				unit._exelismos["front"] = -unit._sim_soldier_pos[i].dot(unit.facing)
	var at := PackedByteArray()
	at.resize(n)
	unit._exelismos.merge({"at": at, "lines": lines, "rest": 0.0, "ranks": UnitFormation.ranks_for(n, files)})
	unit._explicatio_following = PackedByteArray()
	unit._explicatio_following.resize(n)
	unit._explicatio_following.fill(1)
	unit._per_soldier_facing = true
	unit._duplicatio_facing_owned = true


## The man ahead of each man in his file and the last man of it, and how deep each stands.
static func read(unit: Unit, count: int) -> Dictionary:
	var stands: Dictionary = {}
	var last: Dictionary = {}
	var deep := PackedFloat32Array()
	for i in range(count):
		var f: int = unit._sim_soldier_file[i]
		stands[Vector2i(f, unit._sim_soldier_rank[i])] = i
		if not last.has(f) or unit._sim_soldier_rank[i] > unit._sim_soldier_rank[last[f]]:
			last[f] = i
		deep.push_back(-unit._sim_soldier_pos[i].dot(unit.facing))
	var ahead := PackedInt32Array()
	var closer := PackedInt32Array()
	for i in range(count):
		var f: int = unit._sim_soldier_file[i]
		ahead.push_back(stands.get(Vector2i(f, unit._sim_soldier_rank[i] - 1), -1))
		closer.push_back(last[f])
	return {"ahead": ahead, "closer": closer, "deep": deep}


## Read this tick's places into the drill caches (Unit._refresh_explicatio_follow). False when the
## men no longer match the drill.
static func refresh(unit: Unit, count: int) -> bool:
	var d: Dictionary = unit._exelismos
	if not d.has("at") or d["at"].size() != count or unit._sim_soldier_file.size() != count \
			or unit._sim_soldier_rank.size() != count:
		return false
	var v: int = d["variant"]
	var at: PackedByteArray = d["at"]
	var men: Dictionary = read(unit, count)
	var pitch: float = unit.rank_pitch_wu()
	var goes: PackedFloat32Array = ExelismosPlan.depths(v, at, men["ahead"], men["deep"], d["front"],
			d["ranks"], pitch)
	var right: Vector2 = SoldierFollow.right_of(unit.facing)
	var places := PackedVector2Array()
	var fronts := PackedVector2Array()
	for i in range(count):
		var line: float = d["lines"].get(unit._sim_soldier_file[i], unit._sim_soldier_pos[i].dot(right))
		if at[i] == ExelismosPlan.PASSES:
			line += 0.5 * unit.file_pitch_wu()
		places.push_back(right * line - unit.facing * goes[i])
		# Going back in the interval he steers by his new front; clear of his file, straight for his place.
		var on: bool = v == Unit.CountermarchVariant.MACEDONIAN or at[i] != ExelismosPlan.PASSES
		fronts.push_back(unit.facing if on else -unit.facing)
	unit._explicatio_leaders = men["ahead"]
	unit._explicatio_places = places
	unit._duplicatio_steer = places.duplicate()
	unit._duplicatio_fronts = fronts
	unit._explicatio_rooms.resize(count)
	unit._explicatio_rooms.fill(1.0)
	return true
