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
## kept men renumbered in order. A dressing man who was dropped reads as none (-1). A leader who
## was dropped reads as DemoRelational.LEADER_DROPPED, not -1, so the man behind him is not taken
## for the front man of his file; and when that leader was left out of the reading
## (DemoRelational.left_out_mask), `ahead_left_out` marks the man behind him so he stays left out
## too. Each kept man keeps his own drill `following` flag. Returns [pos, rel] unchanged when no
## man is flagged.
static func drop(pos: Array, rel: Dictionary, off: Array) -> Array:
	if not off.has(1):
		return [pos, rel]
	var was_out: PackedByteArray = DemoRelational.left_out_mask(rel, pos.size())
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
	var ahead_out: Array = []
	for i in range(pos.size()):
		if renum[i] < 0:
			continue
		var leader_gone_out: bool = false
		for key in ["leaders", "dress"]:
			if rel.has(key) and i < rel[key].size():
				var j: int = int(rel[key][i])
				var gone: int = DemoRelational.LEADER_DROPPED if key == "leaders" else -1
				if j < 0 or j >= renum.size():
					out[key].append(j if key == "leaders" and j == DemoRelational.LEADER_DROPPED else -1)
				elif renum[j] < 0:
					out[key].append(gone)
					leader_gone_out = leader_gone_out or (key == "leaders" and was_out[j] != 0)
				else:
					out[key].append(renum[j])
		# A man already marked left out ahead keeps the mark, as LEADER_DROPPED does above.
		var was_ahead_out: bool = (rel.has("ahead_left_out") and i < rel["ahead_left_out"].size()
				and int(rel["ahead_left_out"][i]) != 0)
		ahead_out.append(1 if leader_gone_out or was_ahead_out else 0)
		for key in ["offsets", "dress_offsets", "following"]:
			if rel.has(key) and i < rel[key].size():
				out[key].append(rel[key][i])
	if ahead_out.has(1):
		out["ahead_left_out"] = ahead_out
	return [kept, out]
