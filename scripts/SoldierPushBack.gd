class_name SoldierPushBack
extends RefCounted
## Body contact between soldiers, run once a soldier tick after every unit's bodies have stepped
## and before each regiment couples to its men (Battle._on_soldier_tick). In order:
##
## 1. A man stops short (PushBackStopShort._stop_short). He does not walk into a comrade's body:
##    the part of his step that would carry him nearer than touching a comrade, as that comrade
##    stood when the tick began and less what that comrade steps away from him, is not taken, nor
##    the speed that would carry him on into him. He may still go round the man or along with him.
##    But he does not stop short of the man who dresses on him, who yields to his press and steps
##    off with him the tick after he feels it (PushBackDress).
##    A man running from the enemy does not stop short, nor does a rider riding one down
##    (PushBackUnits.gather): a crowd in flight shoves. A fighting man stops short like any other,
##    so the rear ranks of a block in the fight do not lean on the men ahead of them, as the ranks
##    behind the fifth of a phalanx did (Asclepiodotus, Tactica 5.2); that press is not modelled
##    here. Two men who block each other, with no free way to slide along each other, then follow
##    a rule of the road, each reading it for himself from his own heading, how he saw the other
##    going on the last tick and how far each is from his place (PushBackGiveWay._give_way): the
##    one heading for the other steps aside, at right angles to the line between them
##    (PushBackSidestep._sidestep); of two heading for each other, the farther from his place, and
##    both when they are as far from their places.
## 2. Bodies do not overlap (PushBackPart._part). Two bodies nearer than touching are pushed apart
##    until they touch, whatever either man is steering for, by an impulse that acts on both,
##    equal and opposite. A man is pressed by another when the other has come at him this tick
##    (his own step and every shove he took, together) further than he has stepped at the other
##    himself. A pressed man pushes back with his own legs against the overlap still left, up to
##    his own strength for the tick (his mass x Unit.push_back_accel_mult x his body acceleration,
##    times delta). So he gives ground only to a press stronger than his own push, two men merely
##    standing touching press on each other with nothing, and a man driving into another is not
##    pressed by him. Stopping short never switches this off: a man who has stopped still pushes
##    back on a man, or a body, shoved into him.
## 3. Rock holds (PushBackHold._rock). A body pressed into impassable terrain is held on its
##    margin, its drawn edge grown by the body's radius, as SoldierBodies._keep_out_of_terrain
##    holds a man in his own step; a body that began the tick inside the drawn rock is left alone,
##    by the same rule. The edge of the ground a man may stand on (PushBackHold._fence;
##    UnitTargeting.ground_of: the field, or for a man in flight the field and its margin) holds
##    him the same way: contact never carries a man further off the field than his own step took
##    him.
##
## Contact changes the velocity only of men it touches, and along the line between them. A man
## standing with his feet planted stops a comrade who comes into him, unless the blow beats his grip
## on the ground; then, as when both are on the move, the two go on together as their weights say
## (PushBackComrades._go_together). Two enemies collide
## (PushBackCollide._collide): their momentum carries them on together, as their masses say, and
## the man driven back pushes back with his legs; the blow presses on both (SoldierSqueeze).
## The cap on how fast a blow drives a man (SoldierCombat.capped_knockback_velocity) holds his whole
## speed, so where it binds he loses some across that line as well.
## The edge of his ground holds off speed blows would carry him off it with
## (PushBackGround._carry_cap, PushBackGround._keep_on_ground), which may take speed off him
## across those lines too. A man touching nobody keeps the velocity his own step gave him. (A
## horse refusing a formed body, or a man pulling up short of an enemy of his own accord, is a
## choice of his, not contact, and is not modelled here.)
## A man lying felled is under the feet of the press, not standing in it: nobody stops short of him
## or is held off him, and he is held off nobody (what trampling does to him is not modelled here).
## Two bodies already overlapping when the tick began (a man getting up under a comrade) step
## apart at no more than walking pace (Unit.walk_speed, the slower man's), not thrown clear at once.
##
## A man's compression is the force pressed on him over the tick by every body touching him and
## by the rock (not by the edge of his ground), read by SoldierSqueeze from how much of each man's
## own step contact took away, and written to Unit._sim_compression. A press piles up
## from behind: each man passes on what presses him and adds what he drives with, so a file
## driven into a standing man presses on him with more than any one man of it could.
## Deterministic: units are taken in uid order, their men in index order, and the pairs in the
## order a fixed grid walk finds them.

## Default for Unit.push_back_accel_mult: a man pushes back with the strength his legs walk with.
const PUSH_BACK_ACCEL_MULT: float = 1.0
const WorldScaleRef = preload("res://scripts/WorldScale.gd")
## Default for Unit.pull_up_accel (wu/s^2): how hard a man brakes to pull up short of a body in
## his way. A man pulls up from a walk within about one pace: walking at 2.25 m/s
## (FarTierFormation.DEFAULT_MARCH_SPEED) with a pace of 0.75 m, v^2 / (2 d) = 2.25^2 / 1.5 =
## 3.375 m/s^2. From a sprint (4.5 m/s) that gives 3 m, four paces, which is "a few paces" as it
## should. The body steering's acceleration (Unit.accel, 30 wu/s^2 = 1.5 m/s^2) is how hard a man
## gets going and settles on his place, and would stop a walker only after 34 wu (1.7 m, over two
## paces), so it is not used here.
const PULL_UP_ACCEL: float = 3.375 * WorldScaleRef.WU_PER_M
## Passes of the pair and rock corrections per tick: a solver convergence count, not a gameplay
## parameter. One pass settles a pair; a press several men deep passes its push along one man
## per pass.
const ITERATIONS: int = 4
## Passes the rock correction may take to clear a body from rects packed tighter than a body
## (PathField.push_out_of_rects), as the step's own backstop does.
const ROCK_PASSES: int = 4
## Below this distance (wu) two body centres count as coincident, and are parted along a fixed
## direction taken from their indices. A solver epsilon.
const COINCIDENT: float = 1e-6
## The roundoff of a position, as a fraction of its distance from the origin: a few units in the
## last place of the 32-bit floats positions are stored in. A step shorter than this is roundoff,
## not a step. A solver epsilon.
const ROUNDOFF: float = 1e-6

## The solver's pass count; tests may set it.
static var iterations: int = ITERATIONS

## The crowd the solver works on (PushBackCrowd), as tests build one.
const Crowd = preload("res://scripts/PushBackCrowd.gd")
