class_name CloseOrderDrill
## What a drill that marches men between files or through the block does when it is ordered to a
## block standing closer than open order (Unit.in_close_order): the explicatio, the duplicatio
## that undoes it, and the countermarch. Bingham's note on Aelian 29.3 (The Tactiks of Aelian,
## 1616, p. 134, EEBO-TCP A05855) has the files "standing in open order" for the doubling and says
## it "must be done in open order"; no source says what a commander does with a block that stands
## closer, so each plausible reading is its own variant (docs/historical-reshaping-maneuvers.md,
## "The explicatio drills", CloseOrderDrill.Reading):
## - OPEN_FIRST, the default ("open then drill"): the block first opens out to open order
##   (Unit.FORMATION_LOOSE, four cubits a man in length and depth, Asclepiodotus 4.1), each man
##   keeping his file and rank behind the man ahead of him and each file leader dressing on the
##   next one toward the file that stands (Unit._begin_opening); once every man has taken his
##   place the block does the drill from open order.
## - REFUSE ("refuse in close order"): the order is not accepted, and the refusal says why
##   (refusal); the block stands as it was.
## Pure.

enum Reading { OPEN_FIRST = 0, REFUSE = 1 }

const READINGS := [Reading.OPEN_FIRST, Reading.REFUSE]
const NAMES := {Reading.OPEN_FIRST: "open then drill", Reading.REFUSE: "refuse in close order"}


## The words a unit refuses a drill (REFUSE) with, to follow its name. `what` names the drill.
static func refusal(what: String) -> String:
	return "no %s -- it is done in open order, and the block stands closer" % what
