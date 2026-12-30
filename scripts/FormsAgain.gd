class_name FormsAgain
extends RefCounted
## How a block whose men have left their places in a fight forms again. The men who kept their places
## stand fast, and those who went in or were thrown aside (Unit._off_his_place) go back to their own files.
## Then the men dress on each other as always (SoldierKeeping), from the leader of the middle file, where
## the game draws the standard, or of the nearest file whose leader stood. Dressed on a right-hand man who
## had gone in, the whole block slid off after him. In Caesar's landing in Britain, with the ranks lost,
## each man joined whatever standard he came upon (BG 4.26). That it stands with the middle file is the
## sim's own modelling.

const NONE := SoldierKeepingPlan.NONE
## What Unit._off_his_place holds for a man who has come back, and how far it counts, from 1, for one on
## his way before he gives up: a tick without headway counts one up, a tick with it one down.
const BACK: int = 255
const GIVES_UP: int = 31


## As the men of `unit` begin to keep on each other: hands the guide's part to that leader where the
## fight has left men off their places, unless a guide is already waiting for the right-hand file. He
## has it till that file has its interval again (SoldierKeepingGuide.give_to_the_right).
static func on_the_standard(unit: Unit) -> void:
	if not unit.forms_on_standard:
		unit._off_his_place = PackedByteArray()
	if unit._kept_on_men:
		return
	for i in range(unit._off_his_place.size()):   # the fight's own count for each man is over
		unit._off_his_place[i] = mini(1, unit._off_his_place[i])
	WhoStrayed.mark(unit)
	if unit.guide_awaits_right or not unit._off_his_place.has(1):
		return
	var n: int = mini(unit.soldiers, unit._sim_soldier_pos.size())
	var was: int = SoldierKeepingGuide.guide_of(unit)
	var to: int = WhoStrayed.middle_leader(unit, n)
	if was != NONE and to != was:
		SoldierKeepingGuide.take_over(unit, was, to, unit._sim_soldier_file[to])
		unit.guide_awaits_right = true


## While men of `unit` are still off their places after a fight, sets in `keeping` (what
## SoldierKeeping.targets gave) where each man goes: those who kept their places stand, and each other
## man goes to his own rank and file from the nearest of them, one of his own file first. He is back
## within a man's breadth of it, or once he has made no headway for half a second (GIVES_UP). When all
## are back, on a march, or with nobody left who stood, they keep on each other as always.
static func back_to_their_files(unit: Unit, keeping: Dictionary) -> void:
	var away: PackedByteArray = unit._off_his_place
	var places: PackedVector2Array = keeping.get("places", PackedVector2Array())
	var n: int = places.size()
	if n == 0 and unit._stood_tick >= Engine.get_physics_frames() - 1:
		return   # the fight goes on
	if n == 0 or away.size() != n or not away.has(0) or not unit.stands_unordered():
		unit._off_his_place = PackedByteArray()
		return
	var ranks: PackedInt32Array = unit.soldier_ranks(n)
	var bodies: PackedVector2Array = keeping["bodies"]
	var fronts: PackedVector2Array = GuideFlank.fronts(unit)
	var carried := PackedVector2Array()
	carried.resize(n)
	var stood: Dictionary = {}   # the foremost man of each file who kept his place
	for i in range(n):
		var f: int = unit._sim_soldier_file[i]
		if away[i] == 0 and (not stood.has(f) or ranks[i] < ranks[stood[f]]):
			stood[f] = i
	var going: bool = false
	for i in range(n):
		if away[i] == 0:
			places[i] = bodies[i]
			continue
		var by: int = nearest(stood, unit._sim_soldier_file[i])
		places[i] = SoldierKeeping.place_of(i, NONE, by, bodies, fronts, unit._sim_soldier_file, ranks,
				unit.file_pitch_wu(), unit.rank_pitch_wu())
		if bodies[i].distance_to(places[i]) <= DressOnTheLine.PAST:
			away[i] = BACK
		elif away[i] != BACK:
			var pace: float = keeping["vels"][i].dot(bodies[i].direction_to(places[i]))
			away[i] = away[i] + 1 if pace < NextToHim.NO_HEADWAY * unit.walk_speed else maxi(1, away[i] - 1)
			away[i] = BACK if away[i] >= GIVES_UP else away[i]
			going = going or away[i] != BACK
	unit._off_his_place = away if going else PackedByteArray()
	if going:
		keeping["places"] = places
		keeping["carried"] = carried


## The man in `stood` (file to man) whose file is nearest file `f`, and of two as near the one on its right.
static func nearest(stood: Dictionary, f: int) -> int:
	var best: int = f
	for g: int in stood:
		if not stood.has(best) or absi(g - f) < absi(best - f) or absi(g - f) == absi(best - f) and g > best:
			best = g
	return stood[best]
