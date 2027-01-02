extends RefCounted
## What CampaignQuickBattle reckons with, by unit type: how fast each fells the others, when it
## breaks and how many then get away. Measured from battles that were played out, one regiment
## against one, fresh, with both told to attack.
## Known limits. Armies of four or five regiments come out near played battles in who wins and in
## the men left to each side as a whole, but not type by type: played, archers in such a line nearly
## all fall (some 8 of 90 left, against 40 to 70 here), and other beaten regiments lose fewer.
## Foot alone, two or three regiments a side, and one regiment against two, lose more men when
## played, where those who broke rally and fight on. For that reason a played battle also lasts two
## to five minutes, against about one here. A regiment that never broke keeps all its morale here.
## One more regiment moves every place in the line, and now and then that loses a battle.

const CampaignArmyRef = preload("res://scripts/campaign/CampaignArmy.gd")

## The foes that each man of a regiment fells in a second, by its type and then by theirs.
var fells: Dictionary = {
	"Spearmen": {"Spearmen": 0.029, "Infantry": 0.053, "Archers": 0.014, "Cavalry": 0.016},
	"Infantry": {"Spearmen": 0.010, "Infantry": 0.014, "Archers": 0.044, "Cavalry": 0.011},
	"Archers": {"Spearmen": 0.002, "Infantry": 0.0002, "Archers": 0.011, "Cavalry": 0.0005},
	"Cavalry": {"Spearmen": 0.0003, "Infantry": 0.008, "Archers": 0.042, "Cavalry": 0.0075},
}
## The share of its men a fresh regiment has left when it breaks, by its type and then its foe's.
var breaks_at: Dictionary = {
	"Spearmen": {"Spearmen": 0.23, "Infantry": 0.25, "Archers": 0.25, "Cavalry": 0.25},
	"Infantry": {"Spearmen": 0.30, "Infantry": 0.32, "Archers": 0.30, "Cavalry": 0.26},
	"Archers": {"Spearmen": 0.52, "Infantry": 0.33, "Archers": 0.17, "Cavalry": 0.31},
	"Cavalry": {"Spearmen": 0.48, "Infantry": 0.65, "Archers": 0.30, "Cavalry": 0.30},
}
## The share of the men who break that gets off the field, by their type and then their foe's.
var gets_away: Dictionary = {
	"Spearmen": {"Spearmen": 0.5, "Infantry": 0.5, "Archers": 0.8, "Cavalry": 0.2},
	"Infantry": {"Spearmen": 0.36, "Infantry": 0.8, "Archers": 0.8, "Cavalry": 0.1},
	"Archers": {"Spearmen": 0.32, "Infantry": 0.5, "Archers": 0.8, "Cavalry": 0.07},
	"Cavalry": {"Spearmen": 0.97, "Infantry": 0.97, "Archers": 0.95, "Cavalry": 0.95},
}
## How far training tells: a regiment trained by d more than its type is raised with fells
## exp(training_tells * d) times as many, and loses that many times fewer.
var training_tells: float = 1.5
## With no morale at all, a regiment breaks this share of its losses sooner than a fresh one.
var morale_tells: float = 0.15
## The share of a regiment that also presses the foe beside the one it fights. Fitted to lines of
## four and five regiments.
var reaches_beside: float = 0.35
## How many places away, at most, a foe is beside another.
var beside_places: float = 1.0
## The share of the foes that attackers fell where they have to win the fords of a river first. They come
## out a few at a time, and the foe who holds the bank (HoldsTheBank) strikes each rank as it does: he
## falls about half as fast as on open ground, and they as fast as ever. Measured
## from lines of four regiments, foot alone and with horse and archers.
var over_a_river: float = 0.55
## The seconds before the lines meet and after the last regiment breaks.
var unfought_s: float = 36.5


## The share of its heart that a regiment of `men` loses in a second with `foes` upon it. Simpler
## than UnitMorale.tick_morale, whose rates it uses: that one also counts the friends near by.
func heart_lost(men: float, foes: float) -> float:
	var ratio: float = men / maxf(1.0, foes)
	var loss: float = UnitMorale.OUTNUMBERED_MORALE_EROSION_PER_SEC * maxf(0.0, 1.0 - ratio)
	if ratio < UnitMorale.COMBAT_BALANCE_LOSING:
		loss += UnitMorale.LOSING_DECISIVELY_COMBAT_MORALE_EROSION_PER_SEC
	elif ratio < UnitMorale.COMBAT_BALANCE_BALANCED:
		loss += UnitMorale.LOSING_COMBAT_MORALE_EROSION_PER_SEC
	return loss / CampaignArmyRef.FULL_MORALE
