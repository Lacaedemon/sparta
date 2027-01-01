class_name ExelismosStep
## How a countermarch goes on from tick to tick, and how it ends (Exelismos, ExelismosPlan).


## One tick of the countermarch `unit` is at: once its order has been heard, each man sees where the
## man ahead of him has got to. It ends when every man stands in his new place faced about, or when
## nobody has moved for Exelismos.STUCK_S, since rock or friends bar the way.
static func step(unit: Unit, delta: float) -> void:
	if unit._order_response_timer > 0.0:
		return
	if not unit._exelismos.has("at"):
		Exelismos.begin(unit)
	var d: Dictionary = unit._exelismos
	var n: int = unit.soldiers
	if d["at"].size() != n or unit._sim_soldier_file.size() != n or unit._sim_soldier_rank.size() != n:
		unit._end_explicatio_drill()
		return
	var men: Dictionary = Exelismos.read(unit, n)
	d["at"] = ExelismosPlan.phases(d["variant"], d["at"], men["ahead"], men["closer"], men["deep"],
			d["front"], unit.rank_pitch_wu(), 2.0 * unit.soldier_body_radius())
	unit._explicatio_follow_frame = -1
	unit._refresh_explicatio_follow(n)
	var done: bool = true
	var moves: bool = false
	for i in range(n):
		done = done and d["at"][i] == ExelismosPlan.HOME and unit._sim_soldier_facing[i].dot(unit.facing) < -0.999 \
				and unit._sim_soldier_pos[i].distance_to(unit._explicatio_places[i]) <= Unit.REFORM_SETTLE_EPS
		moves = moves or unit._sim_body_vel[i].length() > Unit.REFORM_SETTLE_EPS
	d["rest"] = 0.0 if moves else float(d["rest"]) + delta
	if done or float(d["rest"]) > Exelismos.STUCK_S:
		unit._end_explicatio_drill()


## Whether each of `unit`'s men faces about in the countermarch it is at; empty when it is at none.
static func turned(unit: Unit) -> PackedByteArray:
	if not unit._exelismos.has("at") or unit._exelismos["at"].size() != unit._sim_soldier_rank.size():
		return PackedByteArray()
	var men: Dictionary = Exelismos.read(unit, unit._sim_soldier_rank.size())
	return ExelismosPlan.faces_about(unit._exelismos["variant"], unit._exelismos["at"], men["ahead"], men["deep"])


## The countermarch is over, done or broken off: the block fronts the way most of its men face. Each
## man keeps his file and his rank in it, so the leaders lead still; the files are counted from the
## men's own left, so where the block has faced about they are numbered from its other end. An
## explicatio's roles go, as after any half-turn of the block: they belonged to the files it dealt.
static func end(unit: Unit) -> void:
	var about: int = 0
	for f in unit._sim_soldier_facing:
		about += 1 if f.dot(unit.facing) < 0.0 else 0
	unit._exelismos = {}
	if 2 * about <= unit._sim_soldier_facing.size():
		return
	unit.facing = -unit.facing
	unit.frontage_anchor_offset = -unit.frontage_anchor_offset
	for i in range(unit._sim_soldier_file.size()):
		unit._sim_soldier_file[i] = unit._file_assignment_files - 1 - unit._sim_soldier_file[i]
	if unit.keep_guide_file >= 0:
		unit.keep_guide_file = unit._file_assignment_files - 1 - unit.keep_guide_file
	unit._sim_soldier_role = PackedByteArray()
	unit.note_file_assignment_changed(DealUnderWay.Then.OVER)
