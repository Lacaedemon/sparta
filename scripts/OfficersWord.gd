class_name OfficersWord
extends RefCounted
## A unit's officer changes the width of his block himself, by giving an order. He sees that half
## his men are gone and has the ranks close, or sees foes beyond the ends of his line and has it
## widen (Unit.ORDER_MULTIPLE_ENGAGE, Unit.ORDER_FLANKING_MANEUVER). His men begin once they have
## heard him, after the time the unit takes to answer any order (Unit.order_response_delay).
##
## He gives one order at a time. What he sees while it is on its way does not change it, and he asks
## for no other width until the men at the ends have had time to walk to their new files. So a width
## that changes from tick to tick is no order from tick to tick, and no wait of its own is needed.

## No order is on its way.
const NONE: float = -1.0


## The officer of `unit` looks at his losses for a tick of `delta` seconds, and an order to close the
## ranks, or to open them again, comes nearer to being heard. An order for another width is dropped
## once the unit no longer fights, or no longer fights in a way that leaves its width to him.
static func step(unit: Unit, delta: float, answers_in: float = unit.order_response_delay) -> void:
	if unit.state != Unit.State.FIGHTING or not unit.order_mode in [
			Unit.ORDER_MULTIPLE_ENGAGE, Unit.ORDER_FLANKING_MANEUVER]:
		unit._width_word = 0
		unit._width_word_in = NONE
	if UnitFormation.half_have_fallen(unit.soldiers, unit.max_soldiers) == unit._ranks_closed:
		unit._ranks_word_in = NONE
		return
	unit._ranks_word_in = answers_in if unit._ranks_word_in < 0.0 else unit._ranks_word_in - delta
	if unit._ranks_word_in <= 0.0:
		_turn_ranks(unit)


## The men of `unit` have heard the order to close their ranks or open them, and do it. Only a block
## whose width is left to its officer has other places to go to: one ordered to a width keeps it, and
## a square has its own.
static func _turn_ranks(unit: Unit) -> void:
	var files: int = UnitFormation.frontage(unit)
	unit._ranks_word_in = NONE
	unit._ranks_closed = not unit._ranks_closed
	if unit.frontage_override == 0 and not unit.in_square():
		unit._arm_standoff_settle_window(unit._reshape_timeout(files))


## The officer of `unit` would have his line `wanted` files wide, as he sees the fight this tick.
static func wants_width(unit: Unit, wanted: int, delta: float,
		answers_in: float = unit.order_response_delay) -> void:
	if unit._width_word_in >= 0.0:
		unit._width_word_in -= delta
		if unit._width_word_in > 0.0:
			return
		unit._width_word_in = NONE
		if unit._width_word > 0:
			_widen(unit)
			return
	var files: int = clampi(wanted, 1, maxi(1, unit.soldiers))
	if files != unit.formation_files(unit.soldiers) and files != unit.frontage_override:
		unit._width_word = files
		unit._width_word_in = answers_in
		if answers_in <= 0.0:
			_widen(unit)


## The men of `unit` have heard how wide to stand, and go there. The officer waits while a man at the
## end of the line walks half the change, as the line grows or shrinks at both ends.
static func _widen(unit: Unit) -> void:
	var was: int = unit.formation_files(unit.soldiers)
	var files: int = unit._width_word
	unit._width_word = 0
	unit.set_frontage(files)
	unit._width_word_in = absi(files - was) * unit.file_pitch_wu() * 0.5 / maxf(1.0, unit.jog_speed)
