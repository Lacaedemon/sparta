extends RefCounted
## What the tests of a plan made before the battle share.
## Not a GUT test (no test_ prefix), so the runner never collects it; preload it as a const.

const PLAN := {
	"plan": "defend", "reserve_fraction": 0.4, "reserve_commit_morale": 35.0, "pursue_routers": false,
	"skirmisher_screen": true, "reserve_instructions": [{"when": "horse_round_the_wing", "go": "signal"}],
	"reason": "They have more horse.",
}


## `count` units of `team` side by side at `y`, facing the other team, freed when `test` is done.
static func line(test: GutTest, team: int, count: int, y: float) -> Array:
	var out: Array = []
	for i in count:
		var u := Unit.new()
		u.team = team
		u.uid = team * 100 + i
		u.unit_name = "%s %d" % ["Own" if team == 1 else "Foe", i]
		u.max_soldiers = 60
		test.add_child_autofree(u)
		u.position = Vector2(500.0 + 200.0 * i, y)
		u.facing = Vector2.UP if team == 1 else Vector2.DOWN
		out.append(u)
	return out


## Where every man of the battle stands, and every unit's morale.
static func state(battle: Node) -> Array:
	return battle._by_uid.values().map(func(u: Unit) -> Array:
			return [u.uid, u.position, u.morale, u._sim_soldier_pos.duplicate()])
