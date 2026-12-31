class_name DemoSelection
extends RefCounted
## What a scripted-input clip has selected, for a check that names it: an `expect` entry
## {"tick": t, "selected": [uids]}. A selection box can catch a unit nobody meant, for one by the
## standard it carries, which stands over the ground behind it, and the next order then goes to that
## unit too. Only a clip with such a check has `selected` in its snapshots, so every other clip's
## transcript stays as it is.


## Whether any of a script's `expect` entries names a selection.
static func is_named_in(expects) -> bool:
	if not (expects is Array):
		return false
	for e in expects:
		if e is Dictionary and e.has("selected"):
			return true
	return false


## The uids of the units selected now, in rising order.
static func uids(selected: Array) -> Array:
	var out: Array = []
	for u in selected:
		if is_instance_valid(u):
			out.append(int(u.uid))
	out.sort()
	return out


## What is wrong with an entry that has `selected`, or "" when it can be used. Its tick has been
## looked at already.
static func entry_error(e: Dictionary) -> String:
	for key in ["uid", "field", "value", "tol", "min", "max", "absent"]:
		if e.has(key):
			return "a selected entry takes no %s" % key
	if not (e["selected"] is Array):
		return "selected must be an array of uids"
	for uid in e["selected"]:
		if not (uid is float or uid is int):
			return "selected must be an array of uids"
	return ""


## The verdict on one usable entry: whether some snapshot from `lo` to `hi` has exactly these units
## selected, whatever order they are named in.
static func verdict(e: Dictionary, lo: int, hi: int, when: String, snapshots: Array) -> Dictionary:
	var wanted: Array = []
	for uid in e["selected"]:
		wanted.append(int(uid))
	wanted.sort()
	var read = null
	for snap in snapshots:
		var tick: int = int(snap.get("tick", -1))
		if tick < lo or tick > hi or not (snap.get("selected") is Array):
			continue
		read = []
		for uid in snap["selected"]:
			read.append(int(uid))
		read.sort()
		if read == wanted:
			break
	return {"uid": -1, "metric": "expect:selected@%s" % when, "pass": read == wanted,
			"worst": read if read != null else "(no snapshot with a selection in range)",
			"threshold": wanted}
