extends RefCounted
## The time of year on the campaign map, and how much the land grows in it. The grain comes in over the
## summer: it stood ripe in Attica at the end of May (Thucydides 2.19), and was not yet ripe in the
## middle of Gaul some weeks after a war that began on 28 March (Caesar, Gallic War 1.6 and 1.16).

const MONTHS: Array[String] = ["January", "February", "March", "April", "May", "June", "July", "August",
		"September", "October", "November", "December"]
const DAYS: Array[int] = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
const DAYS_IN_A_YEAR := 365
## [month, day] on which a war begins if its map does not say.
const BEGINS: Array = [4, 1]
## What travels with the state through a battle.
const KEPT: Array[String] = ["today", "by_month"]

## What the land gives in each month, as a multiple of an average month. Our own figures: the harvest is
## for Gaul, and even in winter there is some fodder, and beasts to slaughter.
var by_month: Array = [0.5, 0.5, 0.6, 0.7, 0.8, 1.0, 2.2, 2.0, 1.4, 1.0, 0.7, 0.6]
## The day of the year, from 0.
var today: int


func _init(begins: Array = BEGINS) -> void:
	today = int(begins[1]) - 1 + _before(int(begins[0]) - 1)


## Whether `date` is a [month, day] of the year, as a map may give it.
static func is_a_date(date: Variant) -> bool:
	return date is Array and date.size() == 2 and date.all(func(n: Variant) -> bool: return n is float or n is int) \
			and int(date[0]) in range(1, 13) and int(date[1]) in range(1, DAYS[int(date[0]) - 1] + 1)


## The days of the year before the month `m`, from 0.
static func _before(m: int) -> int:
	return DAYS.slice(0, m).reduce(func(sum: int, n: int) -> int: return sum + n, 0)


func pass_day() -> void:
	today = (today + 1) % DAYS_IN_A_YEAR


func month() -> int:
	return range(12).filter(func(m: int) -> bool: return _before(m) <= today).back()


func growth() -> float:
	return by_month[month()]


## "9 April"
func label() -> String:
	return "%d %s" % [today - _before(month()) + 1, MONTHS[month()]]
