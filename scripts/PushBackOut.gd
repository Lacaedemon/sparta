class_name PushBackOut
extends PushBackGroups
## What the push-back hands back of each man of its crowd (PushBackCrowd), once resolve() has run.

## Health he lost to blows this tick, whether a blow felled him, and the group of the last enemy to
## strike him (-1 for none).
var hurt := PackedFloat32Array()
var fell := PackedByteArray()
var struck_by := PackedInt32Array()
## The velocity the comrade he dresses on came on at him, ZERO for none (PushBackDress._feel).
var felt := PackedVector2Array()
## The force pressed on him this tick (SoldierSqueeze).
var compression := PackedFloat32Array()
## By twos: man [2k] felt comrade [2k + 1] against him this tick (PushBackFelt).
var felt_by := PackedInt32Array()
## By twos: man [2k] felt comrade [2k + 1] held fast against him this tick, his body bearing on him
## the way that comrade was held (SoldierPressStop._note_held): one who did not give way to him.
var held_by := PackedInt32Array()
## Per pair of held_by: the unit way that comrade was held, which the man's body bore on.
var held_way := PackedVector2Array()
