extends RefCounted
## What CampaignQuickBattle reckons with, by unit type: how fast each fells the others, when it
## breaks and how many then get away. Measured from battles that were played out, one regiment
## against one, fresh, with both told to attack.

## The foes that each man of a regiment fells in a second, by its type and then by theirs.
const FELLS := {
	"Spearmen": {"Spearmen": 0.029, "Infantry": 0.053, "Archers": 0.014, "Cavalry": 0.016},
	"Infantry": {"Spearmen": 0.010, "Infantry": 0.014, "Archers": 0.044, "Cavalry": 0.011},
	"Archers": {"Spearmen": 0.002, "Infantry": 0.0002, "Archers": 0.011, "Cavalry": 0.0005},
	"Cavalry": {"Spearmen": 0.0003, "Infantry": 0.008, "Archers": 0.042, "Cavalry": 0.0075},
}
## The share of its men a fresh regiment has left when it breaks, by its type and then its foe's.
const BREAKS_AT := {
	"Spearmen": {"Spearmen": 0.23, "Infantry": 0.25, "Archers": 0.25, "Cavalry": 0.25},
	"Infantry": {"Spearmen": 0.30, "Infantry": 0.32, "Archers": 0.30, "Cavalry": 0.26},
	"Archers": {"Spearmen": 0.52, "Infantry": 0.33, "Archers": 0.17, "Cavalry": 0.31},
	"Cavalry": {"Spearmen": 0.48, "Infantry": 0.65, "Archers": 0.30, "Cavalry": 0.30},
}
## The share of the men who break that gets off the field, by their type and then their foe's.
const GETS_AWAY := {
	"Spearmen": {"Spearmen": 0.5, "Infantry": 0.5, "Archers": 0.8, "Cavalry": 0.2},
	"Infantry": {"Spearmen": 0.36, "Infantry": 0.8, "Archers": 0.8, "Cavalry": 0.1},
	"Archers": {"Spearmen": 0.32, "Infantry": 0.5, "Archers": 0.8, "Cavalry": 0.07},
	"Cavalry": {"Spearmen": 0.97, "Infantry": 0.97, "Archers": 0.95, "Cavalry": 0.95},
}
## How far training tells: a regiment trained by d more than its type is raised with fells
## exp(TRAINING_TELLS * d) times as many, and loses that many times fewer.
const TRAINING_TELLS := 1.5
## With no morale at all, a regiment breaks this share of its losses sooner than a fresh one.
const MORALE_TELLS := 0.15
## The seconds before the lines meet and after the last regiment breaks.
const UNFOUGHT_S := 36.5
