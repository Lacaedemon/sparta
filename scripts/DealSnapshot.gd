class_name DealSnapshot
## The deal a block waits for (DealUnderWay), as a snapshot carries it.


## What a snapshot carries of `deal`, or that the last one was dropped or that the men have been given
## the places of one they waited for.
static func saved(deal: DealUnderWay, dropped: bool = false, given: bool = false) -> Dictionary:
	if deal == null:
		return {"dropped": true} if dropped else ({"given": true} if given else {})
	return {"here": deal.here, "files": deal.files.duplicate(),
			"ranks": deal.ranks.duplicate(), "file_pitch": deal.file_pitch,
			"rank_pitch": deal.rank_pitch, "last_pass": deal.last_pass.duplicate(),
			"turn": deal.turn, "next": deal.next, "crossed": deal.crossed, "men": deal.men.duplicate(),
			"due": deal.due}


## The deal made again from what saved() returned, or null for none.
static func restored(d: Dictionary) -> DealUnderWay:
	if not d.has("here"):
		return null
	var deal := DealUnderWay.new(d["here"], d["files"], d["ranks"], d["file_pitch"], d["rank_pitch"])
	for key in ["last_pass", "men"]:
		deal.set(key, d[key].duplicate())
	for key in ["turn", "next", "crossed", "due"]:
		deal.set(key, d[key])
	return deal
