class_name WhoLed
extends RefCounted
## Who led the player's army in a battle, for the campaign's news: the player, their own general (OwnGeneral),
## or both, and when that first changed.

enum Lead { NOBODY_YET, PLAYER, GENERAL, BOTH }

const OPENING_S := 5.0   # estimate: who leads by then has led from the start

var first: int = Lead.NOBODY_YET
var changed_s: float = -1.0   # when the other stepped in, in seconds of the battle, or -1


## At `seconds` into the battle the general leads `led` of the army's `all` units.
func note(led: int, all: int, seconds: float, opening: float = OPENING_S) -> void:
	if all <= 0:
		return
	var now: int = Lead.PLAYER if led == 0 else Lead.GENERAL if led >= all else Lead.BOTH
	if first == Lead.NOBODY_YET or seconds < opening:
		first = now
	elif now != first and changed_s < 0.0:
		changed_s = seconds


## It in words that go with "4 min battle", or "" for a battle nobody has led yet.
func story() -> String:
	if first == Lead.NOBODY_YET:
		return ""
	if first == Lead.BOTH:
		return "led by you and your general"
	var who: Array = ["you", "your general"] if first == Lead.PLAYER else ["your general", "you"]
	if changed_s < 0.0:
		return "led by %s" % who[0]
	return "led by %s until %s stepped in after %s" % [who[0], who[1], "%d s" % roundi(changed_s) \
			if changed_s < 60.0 else "%d min" % roundi(changed_s / 60.0)]
