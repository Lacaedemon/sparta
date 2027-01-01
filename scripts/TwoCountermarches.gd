class_name TwoCountermarches
## The duplicatio done by the countermarches proper (DuplicatioMarch.Reading.TWO_COUNTERMARCHES): each
## column an explicatio sent up an interval goes back in two of them, as Asclepiodotus has each.
##   first, the Laconian (10.14): its head faces about and goes past his whole column, each man follows
##          as the man ahead has gone by, and the last faces about where he stands. They end behind the
##          men who stayed, facing the rear.
##   then the Cretan, or Choral (10.15): head and last man change places, the men going by each other, and
##          the column fronts as before, its head first, each man level with his own station.
## Then each steps across behind his file. The men go by what they see of the man ahead and of the last
## of their column (ExelismosPlan). Which two of the three are meant no source says: the sim's reading.
## The state is Unit._two_countermarches: "front" (the block's front line), "columns" and "n", the men it
## counts. Of a column: "men" from its head back, "off" (how far across from the file's leader it stands),
## "deep" (how far behind the front its last station lies), "at" (ExelismosPlan), "second", and "rest".


## Whether the men who went up under `drill` have their stations together behind those who stayed.
static func fits(drill: int) -> bool:
	return drill == UnitFormation.ExplicatioDrill.HALF_FILE


## Every column of `unit`'s intervals takes up its first countermarch.
static func begin(unit: Unit) -> void:
	var right: Vector2 = SoldierFollow.right_of(unit.facing)
	var files: Dictionary = {}
	var heads: Dictionary = {}
	for i in range(unit.soldiers):
		var f: int = unit._sim_soldier_file[i]
		if unit._duplicatio_returning[i] == 1:
			files.get_or_add(f, []).append(i)
		elif unit._sim_soldier_rank[i] == 0:
			heads[f] = i
	var columns: Array[Dictionary] = []
	for f: int in files:
		var men: Array = files[f]
		men.sort_custom(func(a: int, b: int) -> bool: return unit._sim_soldier_rank[a] < unit._sim_soldier_rank[b])
		var head: int = heads.get(f, men[0])
		var at := PackedByteArray()
		at.resize(men.size())
		columns.append({"men": PackedInt32Array(men), "at": at, "second": false, "rest": 0.0, "head": head,
				"off": (unit._sim_soldier_pos[men[0]] - unit._sim_soldier_pos[head]).dot(right),
				"deep": unit._sim_soldier_rank[men[-1]] * unit.rank_pitch_wu()})
	unit._two_countermarches = {"n": unit.soldiers, "columns": columns,
			"front": -unit._explicatio_stand_point.dot(unit.facing)}


## What the men of column `c` see: the man ahead of each and the last of the column, how deep each stands
## along the front they go by now, and where that front's line lies.
static func read(unit: Unit, c: Dictionary) -> Dictionary:
	var way: Vector2 = -unit.facing if c["second"] else unit.facing
	var ahead := PackedInt32Array()
	var closer := PackedInt32Array()
	var deep := PackedFloat32Array()
	for k in range(c["men"].size()):
		ahead.push_back(k - 1)
		closer.push_back(c["men"].size() - 1)
		deep.push_back(-unit._sim_soldier_pos[c["men"][k]].dot(way))
	var front: float = unit._two_countermarches["front"]
	return {"way": way, "ahead": ahead, "closer": closer, "deep": deep,
			"front": -(front + c["deep"]) if c["second"] else front,
			"kind": Unit.CountermarchVariant.CHORAL if c["second"] else Unit.CountermarchVariant.LACONIAN}


## Whether each of `unit`'s men faces away from its front in these countermarches; empty when none is on.
static func turned(unit: Unit) -> PackedByteArray:
	var out := PackedByteArray()
	if unit._two_countermarches.is_empty() or unit._two_countermarches["n"] != unit._sim_soldier_facing.size():
		return out
	out.resize(unit._sim_soldier_facing.size())
	for c: Dictionary in unit._two_countermarches["columns"]:
		var see: Dictionary = read(unit, c)
		var about: PackedByteArray = ExelismosPlan.faces_about(see["kind"], c["at"], see["ahead"], see["deep"])
		for k in range(c["men"].size()):
			out[c["men"][k]] = 1 - about[k] if c["second"] else about[k]
	return out
