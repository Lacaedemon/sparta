class_name TwoCountermarchesStep
## How the columns at their two countermarches (TwoCountermarches) go on from tick to tick.


## One tick: each man sees where the man ahead of him has got to, and a column that stands goes on to its
## second countermarch, or is done. So is one in which nobody has moved for Exelismos.STUCK_S.
static func step(unit: Unit, delta: float) -> void:
	var d: Dictionary = unit._two_countermarches
	if d.is_empty() or unit._order_response_timer > 0.0:
		return
	if d["n"] != unit.soldiers or not unit.explicatio_drill_holds():
		unit._two_countermarches = {}   # a man fell: the rest go back the short way, facing front
		return
	for c: Dictionary in d["columns"].duplicate():
		var see: Dictionary = TwoCountermarches.read(unit, c)
		c["at"] = ExelismosPlan.phases(see["kind"], c["at"], see["ahead"], see["closer"], see["deep"],
				see["front"], unit.rank_pitch_wu(), 2.0 * unit.soldier_body_radius())
		var stands: bool = true
		var moves: bool = false
		for k in range(c["men"].size()):
			var i: int = c["men"][k]
			stands = stands and c["at"][k] == ExelismosPlan.HOME and unit._explicatio_places.size() > i \
					and unit._sim_soldier_pos[i].distance_to(unit._explicatio_places[i]) <= Unit.REFORM_SETTLE_EPS \
					and unit._sim_soldier_facing[i].dot(see["way"]) < -0.999
			moves = moves or unit._sim_body_vel[i].length() > Unit.REFORM_SETTLE_EPS
		c["rest"] = 0.0 if moves else float(c["rest"]) + delta
		if c["rest"] > Exelismos.STUCK_S or stands and c["second"]:
			d["columns"].erase(c)
		elif stands:
			c["second"] = true
			c["at"].fill(ExelismosPlan.WAITS)
	if d["columns"].is_empty():
		unit._two_countermarches = {}


## Lay the next place of each man of a column into the drill caches (Unit._refresh_duplicatio_follow). He
## waits in his column (Unit._explicatio_waiting) until it is done, and then goes to his own station.
## The men who stayed keep their lines meanwhile.
static func lay(unit: Unit, count: int) -> void:
	var d: Dictionary = unit._two_countermarches
	if d.is_empty() or d["n"] != count:
		return
	unit._explicatio_waiting.resize(count)
	var right: Vector2 = SoldierFollow.right_of(unit.facing)
	for i in range(count):   # the files close up only once every column stands behind them in order
		if unit._duplicatio_returning[i] == 0:
			unit._duplicatio_steer[i] -= right * (unit._duplicatio_steer[i] - unit._sim_soldier_pos[i]).dot(right)
	for c: Dictionary in d["columns"]:
		var see: Dictionary = TwoCountermarches.read(unit, c)
		var goes: PackedFloat32Array = ExelismosPlan.depths(see["kind"], c["at"], see["ahead"], see["deep"],
				see["front"], c["men"].size(), unit.rank_pitch_wu())
		if not c["second"] and c["at"][0] != ExelismosPlan.WAITS:
			goes[0] = see["front"] + c["deep"]   # the head goes as far as the last of their stations
		var line: float = unit._sim_soldier_pos[c["head"]].dot(right) + c["off"]
		for k in range(c["men"].size()):
			var i: int = c["men"][k]
			var by: bool = c["at"][k] == ExelismosPlan.PASSES
			var beside: float = 0.5 * minf(absf(c["off"]), unit.file_pitch_wu()) if by else 0.0
			unit._explicatio_places[i] = right * (line + beside) - see["way"] * goes[k]
			unit._duplicatio_steer[i] = unit._explicatio_places[i]
			unit._duplicatio_fronts[i] = -see["way"] if by else see["way"]
			unit._explicatio_leaders[i] = c["men"][k - 1] if k > 0 else SoldierFollow.HOLD
			unit._explicatio_waiting[i] = 1
