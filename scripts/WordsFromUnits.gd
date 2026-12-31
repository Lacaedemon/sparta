class_name WordsFromUnits
extends RefCounted
## What the player's units have told him while one toast is on the screen (HUD.hear): each unit's latest
## words, those who say the same thing named together on one line. So an order to ten units that rock
## stops short is answered by all ten, not by whichever spoke last.

## How many units a line names before it counts the rest.
var names_shown: int = 3
## What the screen already said when the first of them spoke, kept above their words.
var beside: String = ""
var _said: Dictionary = {}   # uid -> [the unit's name, its words], in the order they first spoke


## Unit `uid`, called `who`, says `what`. This takes the place of what it said before.
func add(uid: int, who: String, what: String) -> void:
	_said[uid] = [who, what]


## The toast: one line for each different thing said.
func text() -> String:
	var names: Dictionary = {}   # what is said -> those who say it
	for who_what: Array in _said.values():
		names.get_or_add(who_what[1], []).append(who_what[0])
	var lines: PackedStringArray = []
	if beside != "":
		lines.append(beside)
	for what: String in names:
		lines.append("%s: %s" % [_together(names[what]), what])
	return "\n".join(lines)


## `who` as a list to read: "Infantry 1, Infantry 2 and 5 more".
func _together(who: Array) -> String:
	var parts: Array = who.slice(0, names_shown)
	if who.size() > names_shown:
		parts.append("%d more" % (who.size() - names_shown))
	if parts.size() == 1:
		return parts[0]
	return "%s and %s" % [", ".join(PackedStringArray(parts.slice(0, -1))), parts[-1]]
