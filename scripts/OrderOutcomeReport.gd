class_name OrderOutcomeReport
extends RefCounted
## What a unit tells whoever gave it a move order when it amends or refuses that order:
## the destination it was asked for, where it will go instead (or that it holds), and why.
## Built by Unit at the one point a move_target write is clamped (see
## Unit._report_order_outcome), as a pure function of sim state, so live play and replay
## derive the same report without recording it. An order carried out as given produces none.

## Why the order was amended or refused.
enum Reason {
	## Pulled back along the move short of impassable block terrain.
	CLAMPED_TERRAIN,
	## Pulled back along the move so the footprint stays on the field.
	CLAMPED_FIELD_EDGE,
	## Nothing along the move is clear: the unit holds where it stands.
	REFUSED_HOLD,
}

## The unit that amended or refused the order.
var unit: Unit
## The destination the order asked for.
var requested: Vector2
## The destination the unit will march to instead; the unit's own position when it holds.
var granted: Vector2
var reason: int


## Build a report for `from_unit` whose order toward `asked` was cut to `given`.
static func create(from_unit: Unit, asked: Vector2, given: Vector2, why: int) -> OrderOutcomeReport:
	var r := OrderOutcomeReport.new()
	r.unit = from_unit
	r.requested = asked
	r.granted = given
	r.reason = why
	return r


## Whether the order was refused outright (the unit holds) rather than cut short.
func is_hold() -> bool:
	return reason == Reason.REFUSED_HOLD


## The one-line, plain text a player is shown, naming the unit.
func message() -> String:
	return "%s: %s" % [unit.unit_name if unit != null else "Unit", words()]


## What the unit says, without its name.
func words() -> String:
	match reason:
		Reason.CLAMPED_TERRAIN:
			return "halting short of impassable ground"
		Reason.CLAMPED_FIELD_EDGE:
			return "halting at the edge of the field"
		_:
			return "no way through -- holding"


## `of`'s latest report for a snapshot, while it still answers an order `of` has (or none): it is what
## keeps the same answer from being sent twice. Empty when a repeat could no longer match it.
static func saved(of: Unit) -> Dictionary:
	var last: OrderOutcomeReport = of.last_order_report
	var at: int = of.orders.find(of._reported_order)
	if last == null or (at < 0 and of._reported_order != null):
		return {}
	return {"order": at, "requested": last.requested, "granted": last.granted, "reason": last.reason}


## Give `to` the report `held` (from saved()), once its orders are back.
static func restore(to: Unit, held: Dictionary) -> void:
	to.last_order_report = null if held.is_empty() \
			else create(to, held["requested"], held["granted"], int(held["reason"]))
	to._reported_order = null if int(held.get("order", -1)) < 0 else to.orders[int(held["order"])]
	to._reported_request = held.get("requested", Vector2.ZERO)
