class_name DemoChasers
extends RefCounted
## The men a formation's shape is judged on (DemoDefects.analyze): a rider riding a runner down
## (the dump's per-man `chasing`, SoldierPursuitStep.chasing) and a rallied man still pulling up from
## his flight (the dump's per-man `pulling_up`, Unit.pulling_up) are off their places by design, so
## each is left out of the relational read, and the relations that run to him with him.


## Per man of the dump's `soldiers_full` `full`, 1 when he is off his place by design (`chasing` or
## `pulling_up`), else 0. A dump taken before a field existed reads none flagged by it.
static func off_place(full: Dictionary) -> Array:
	var chasing: Array = full.get("chasing", [])
	var pulling: Array = full.get("pulling_up", [])
	var out: Array = []
	for i in range(maxi(chasing.size(), pulling.size())):
		var c: bool = i < chasing.size() and int(chasing[i]) == 1
		var p: bool = i < pulling.size() and int(pulling[i]) == 1
		out.append(1 if c or p else 0)
	return out


## `pos` and the relations `rel` (DemoState.relations) without the men flagged in `off`: the
## kept men renumbered in order, and a leader or dressing man who was dropped read as none (-1).
## Each kept man keeps his own drill `following` flag. Returns [pos, rel] unchanged when no man is
## flagged.
static func drop(pos: Array, rel: Dictionary, off: Array) -> Array:
	if not off.has(1):
		return [pos, rel]
	var renum := PackedInt32Array()
	renum.resize(pos.size())
	var kept: Array = []
	for i in range(pos.size()):
		var out_of_place: bool = i < off.size() and int(off[i]) == 1
		renum[i] = -1 if out_of_place else kept.size()
		if not out_of_place:
			kept.append(pos[i])
	var out: Dictionary = {}
	for key in ["leaders", "offsets", "dress", "dress_offsets", "following"]:
		if rel.has(key):
			out[key] = []
	for i in range(pos.size()):
		if renum[i] < 0:
			continue
		for key in ["leaders", "dress"]:
			if rel.has(key) and i < rel[key].size():
				var j: int = int(rel[key][i])
				out[key].append(renum[j] if j >= 0 and j < renum.size() else -1)
		for key in ["offsets", "dress_offsets", "following"]:
			if rel.has(key) and i < rel[key].size():
				out[key].append(rel[key][i])
	return [kept, out]
