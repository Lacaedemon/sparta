extends RefCounted
## Hand-off between the campaign map and a tactical battle (M3).
##
## A contested province clash on the campaign map can be fought out in the real
## tactical battle (scenes/Battle.tscn) instead of being settled on the map by
## CampaignState. Because Godot's change_scene_to_file is one-way, this static
## holder ferries data across the round-trip (same persist-across-scenes pattern as
## Campaigns.selected_path):
##
##   Campaign -> Battle : `pending` (who's fighting, with which regiments) + `snapshot`
##                        (the campaign state to restore on return).
##   Battle -> Campaign : `result` (attacker_won + the regiments each side has left).
##
## `active` marks a battle as campaign-launched so Battle.tscn seeds its armies from
## the clash and offers "Return to Campaign", and CampaignMap knows to resume from
## the snapshot and apply the result. Cleared once the campaign consumes the result
## (and defensively whenever the main menu loads).

# The most regiments a side has on the field at a time. The rest of a larger army stands in
# reserve, and shares the army's fate without fighting.
const MAX_UNITS := 40

# A campaign-launched battle is in progress / awaiting pickup. False for the
# standalone "Tactical Battle" menu option (which spawns the default loadout).
static var active: bool = false

# Clash context the battle reads: {from, to, attacker, defender (each side's regiments, as
# CampaignArmy keeps them), learnt_in_a_fight (CampaignState's own), attacker_name, defender_name, attacker_color, defender_color, to_name}, plus an
# optional deployment_gap_m: the distance in metres between the two armies' spawn
# lines for THIS clash (the defended province's own value, when its campaign data
# declares one). Absent means Battle's default line gap, so a campaign whose
# provinces declare nothing fights on exactly the battlefield a standalone battle uses.
# An optional country and country_seed likewise: the kind of country the defended province is
# (data/countries.json) and the seed its ground is dealt from. Absent means the standard field.
# In real time, the `column` that fights and the `foe` it met on the road, as indices into CampaignState.marches
# (`foe` is -1 where it attacks a province).
# An optional river and river_seed: the river they meet over (BorderRiver.between), and the seed of its fords.
static var pending: Dictionary = {}

# Outcome the campaign applies (CampaignState.resolve_attack): {attacker_won, attacker,
# defender, seconds, led}: the regiments each side has left, how long it took, and who led the
# player's army (WhoLed.story). Empty until the battle ends.
static var result: Dictionary = {}

# CampaignState.snapshot() taken before the fight, restored when control returns so
# the rest of the campaign (other provinces, turn, diplomacy) survives the scene swap.
static var snapshot: Dictionary = {}

# Whether the player's own general (OwnGeneral) commands from the first moment of a campaign battle. The player's
# choice on the campaign map, kept from one battle to the next, so clear() leaves it alone.
static var general_leads: bool = false

# Whether armies march across the campaign map in real time (RealTime) rather than by turns. The player's choice
# too, and kept in the same way.
static var real_time: bool = false

# Whether armies on the campaign map need food (CampaignFood). Kept in the same way.
static var armies_eat: bool = false

# Campaign clock tick at the moment the battle launched, and the seconds past it that earlier
# battles took. Campaign time freezes for the whole world while a battle is fought, so they ride
# across the scene swap with the snapshot. The campaign picks up where it stopped, and then pays
# for the time the battle took.
static var campaign_tick: int = 0
static var campaign_seconds_past: float = 0.0


## Forget any in-flight battle (after the campaign applies the result, or when the
## main menu loads so a later standalone battle isn't mistaken for a campaign one).
static func clear() -> void:
	active = false
	pending = {}
	result = {}
	snapshot = {}
	campaign_tick = 0
	campaign_seconds_past = 0.0
