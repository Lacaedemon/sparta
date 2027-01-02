# Design note: traversable terrain with gameplay effects

The plan for ground that men can cross and that changes how they move, keep order and fight.
It is tracked by [#1723](https://github.com/Lacaedemon/sparta/issues/1723) (umbrella)
and its sub-issues
[#2129](https://github.com/Lacaedemon/sparta/issues/2129)-[#2135](https://github.com/Lacaedemon/sparta/issues/2135).
Elevation rendering and the heightfield sampler are
[#951](https://github.com/Lacaedemon/sparta/issues/951);
battle maps are [#386](https://github.com/Lacaedemon/sparta/issues/386).

The core idea: **ground is a property of the spot a man stands on, read by that man.**
Speed, effort, footing in a shove, gaps in the line and sight all come from
each man's own body, load and ground,
never from a per-unit-type table or a formation-level modifier.

## What the game has today

- Map patches are axis-aligned rectangles with `kind` = `block` (impassable rock)
  or `slow` (a speed scale), plus `sight` = `clear` / `screen` / `block`
  ([`BattleMap.gd`](../scripts/BattleMap.gd)).

- `PathField.speed_at()` returns the last-registered slow rect's scale;
  A* never routes around slow zones ([`PathField.gd`](../scripts/PathField.gd)).

- Every man reads that scale at his own feet: men fleeing and pursuing
  (`SoldierFlightStep`, `SoldierPursuitStep`), and men in their ranks
  ([`OwnGround.gd`](../scripts/OwnGround.gd), step 2 below).

- Each man has his own stamina, spent by gait band ([`StaminaFlow.gd`](../scripts/StaminaFlow.gd)):
  the band of the block's pace, or of his own effort where his ground slows him.

- Footing already exists in combat: each man is friction-anchored,
  with a static-friction threshold scaled by his mass
  ([`combat-model.md`](combat-model.md), "friction-anchored pivot").

- Elevation reaches pace and effort only ([Rises](#rises-step-6)).

## Design rules

1. **One ground record per spot.**
   `ground_at(pos)` returns physical quantities only:
   terrain cost factor, foot friction, obstacle layout, water depth,
   and (after #951) height and grade.
   No ground type knows about unit types.

2. **Speed and effort come from the man's own body.**
   The [Pandolf equation](https://en.wikipedia.org/wiki/Pandolf_equation)
   multiplies walking cost by a terrain factor
   (blacktop 1.0, dirt road 1.1, light brush 1.2, heavy brush 1.5, swampy bog 1.8, loose sand 2.1;
   factors from Soule and Goldman 1972, [review](https://jhp-ojs-tamucc.tdl.org/jhp/article/view/67)),
   and cost scales with body mass plus load.
   A hoplite in panoply therefore slows more in bog than a psilos with no table saying so.
   Slope cost follows [Minetti et al. 2002](https://iris.unibs.it/handle/11379/540545):
   walking is cheapest near a 10% downhill grade
   and costs about ten times level ground at +45%.

3. **A man walks at the pace he can sustain and pays in his own stamina.**
   Stamina moves from per-regiment gait bands to per-man energy spent.

4. **Disorder is never a number.**
   Each man dresses on his file leader and neighbours.
   Where ground under some men is slower, or a trunk or boulder stands in a man's way,
   gaps and bends open on their own.
   Leaders then choose: press on, halt and redress, or switch to a drill suited to the ground.

5. **Footing feeds combat through the existing friction anchor.**
   The most a man can push or resist is bounded by his foot friction times his weight.
   Mud and marsh lower friction;
   a slope adds his weight's downhill share to a push.
   There is no "higher ground" bonus table.

6. **Missiles and sight follow geometry.**
   A throw from higher ground travels further because the flight is longer;
   a man on a crest sees over the men below; woods screen as they do now.

7. **Project rules hold:** no snapping, anchoring or slot targets;
   values authored in metres per [`units-convention.md`](units-convention.md);
   every coefficient lives in a ground-type data file, caller-configurable;
   ground lookups are pure functions of position,
   and an all-open flat map replays bit-identical.

## Terrain types

| Terrain | Terrain factor | Movement | Formation order | Combat | Evidence |
| --- | --- | --- | --- | --- | --- |
| Open firm ground | 1.0-1.1 | Full pace | Holds | Full footing | Polybius 18: the phalanx needs flat, bare ground without ditches, hollows, banks or riverbeds ([translation](https://sourcebooks.web.fordham.edu/ancient/polybius-maniple.asp)) |
| Rough, stony ground | open question | Men step round stones; pace varies man to man | Gaps open where neighbours slow unevenly | Patchy footing | Pydna: uneven ground opened gaps that Roman maniples entered ([Plutarch, Aem. 20](https://cts.perseids.org/read/greekLit/tlg0007/tlg019/perseus-eng2/20.1-20.10)); Cynoscephalae: the Macedonian left could not keep its depth ([Livius](https://www.livius.org/articles/battle/cynoscephalae-197-bce/)) |
| Scrub and brush | 1.2 light, 1.5 heavy | Slower; heavier men pay more | Mild drift; heavy brush breaks the line | Light troops keep pace; heavy foot tire | Pandolf factors |
| Woods | heavy brush plus trees | Trunks are bodies men step round | Files split; dense woods break a block into knots | Screens sight and missiles | Aetolia ([Thuc. 3.98](https://cts.perseids.org/read/greekLit/tlg0003/tlg001/1st1K-eng1/3.98.1-3.98.5)); Teutoburg, men colliding with trees ([Dio 56.21](https://lexundria.com/dio/56.21/cy)) |
| Marsh, bog, mud | 1.8 | Slow; heaviest men slowest | Strung out | Low friction: weak push, easy to topple | Long Bridges, AD 15 ([Tacitus, Ann. 1.63-68](https://en.wikipedia.org/wiki/Germanicus%27s_expedition_into_Germania)) |
| Loose sand | 2.1 | Very slow | Strung out | Low friction | Pandolf factors |
| Slopes | Minetti grade cost | Uphill slow and tiring; each man has a climbable limit, so a cliff blocks one way only | A line climbing uneven slope breaks | Downhill push gains weight share; faster downhill charge; longer downhill throws | Mantinea 418 ([Thuc. 5.65](https://cts.perseids.org/read/greekLit/tlg0003/tlg001/1st1K-eng1/5.65.1-5.65.6)); Cynoscephalae |
| Streams and fords | rises with depth | Wading drag grows with depth; no crossing past about chest depth | Banks and current split the line | Poor footing in water against men on the bank | Trebia, breast-deep wading ([sources](https://www.historyskills.com/finding-sources/ancient-history/ticinus-and-trebia-sources/)); Granicus banks |
| Ditches, ravines, banks | slope plus a drop | A short steep grade in and out | Line breaks at the cut | Defender on the far lip has height and footing | Polybius 18; Aetolia |
| Roads and tracks | 1.0 | Full pace in column | Only a column fits | none | Pandolf factors |

Weather (rain turning ground to mud, cold water, wind) stays in #1723 as a later
layer that changes these same values.

## Named drill options where sources differ

| Option | What the men do | Source |
| --- | --- | --- |
| Hold the line | Cross broken ground in battle line, each man dressing on his neighbours | Cynoscephalae and Pydna phalanxes. Built between units as the march in line: `scripts/MarchInLine.gd` |
| Company columns | Companies in column with intervals; each captain leads by the best ground | Xenophon against the Colchians ([Anab. 4.8](https://cts.perseids.org/read/greekLit/tlg0032/tlg006/perseus-eng2/4.8.8-4.8.14)). Built as a form-up split: `scripts/CompanyColumns.gd` |
| Halt and redress | Leaders stop and the files close up before going on | Arrian on the slow advance at Issus, with rests ([Anab. 2.10](https://topostext.org/work/205)). Built as part of the march in line: a leader halts for a neighbour who is held back |
| Oblique ford | Enter a river slanting with the stream's bend to come out on a broad front | Arrian on the Granicus |
| Column ford | Cross in column and deploy on the far bank | Parmenion's expectation at the Granicus |
| Decline the slope | Refuse to attack a strong hill position | Agis at Mantinea ([Thuc. 5.65](https://cts.perseids.org/read/greekLit/tlg0003/tlg001/1st1K-eng1/5.65.1-5.65.6)) |

Historical maps ship both an "ancient account" and a "modern survey" version where
sources disagree: ancient writers call the Granicus hard to cross while modern
observers find it easy
([JHS](https://cambridge.org/core/journals/journal-of-hellenic-studies/article/battle-of-the-granicus-river/1C19CEF8F59308BED47331BE7063BB2C)),
and Dio's wild-forest Teutoburg may be literary colour
([Livius](https://www.livius.org/articles/battle/teutoburg-forest-9-ce/teutoburg-forest-5)).

## How other open-source games model terrain

See the terrain section of [`related-games.md`](related-games.md).
In short: borrow 0 A.D.'s and Spring's idea of testing physical slope and water depth
against limits, moved onto each man;
avoid the per-unit-type terrain tables of OpenRA, Wesnoth and Total War mods.

## Ground data model (step 1)

Ground types live in [`data/ground_types.json`](../data/ground_types.json),
each with a Pandolf terrain factor, water depth in metres,
the spacing and breadth of whatever stands on it in metres,
and foot friction relative to firm ground.
[`GroundTable.gd`](../scripts/GroundTable.gd) parses the file strictly
and converts its lengths to world units once, at load.
[`GroundTypes.gd`](../scripts/GroundTypes.gd) caches the shipped table
and says which ground a terrain patch stands for.
[`GroundField.gd`](../scripts/GroundField.gd) answers `ground_at(pos)`,
with the last-registered patch winning where patches overlap, as `PathField.speed_at` does.

A map patch may name its ground with a `ground` key.
A patch without one keeps loading:
a legacy `type` such as `forest` maps to a ground type through the table's `legacy_patch_types`,
any other passable patch gets the default open ground,
and an impassable patch carries no ground, since no man stands on it.
A patch that only lays ground is a `slow` patch with `speed` 1.0:
its ground alone then says how much it slows a man (step 2 below).

Footing is 1.0 on every shipped type until its own step gives it sourced values,
and only `woods` and `boulders` have anything standing on them (step 4 below).
Water lies in a map's rivers (step 5 below) rather than in a ground type, whose water depth stays 0.
Polygon patches are left for a later step;
patches are rectangles, like every other terrain reader today.

## Each man on his own ground (step 2)

**Pace.**
Pandolf's equation puts the power a man spends walking on the level at a part for standing under his load,
the same on any ground,
and a part that grows with the terrain factor times the square of his speed.
At a given power his speed therefore goes as `1 / sqrt(terrain factor)`, whatever he weighs or carries:
91% in light brush, 82% in heavy brush, 75% in a bog, 69% in loose sand
(`GroundTypes.pace_share`).
A map patch's own `speed` counts where it slows a man more than that,
as the default map's forest does at 60%, against 82% from its ground alone.

**Who goes at it.**
The man who leads a block sets its pace by the ground under his own feet,
or by the ground under the block's middle for levies, horse and any block in a fight or a chase.
Every other man out of the fight makes what his own ground lets him
([`OwnGround.gd`](../scripts/OwnGround.gd)).
To keep his place he works as hard as at a jog, or at the block's own pace where that is quicker, and no harder.
So a block that walks keeps its line through a wood on one flank, and the men in the wood tire.
A block that jogs leaves them behind, and those who dress on them stay back with them,
until it halts and they run up into their places.

**Stamina.**
A man on slow ground pays for his effort, not for the ground he covers:
he is billed at the pace the same effort would give him on firm ground.
In a unit in contact with a foe every man is billed alike, on any ground: a fight charges effort by the blow.
Men on firm ground pay for the block's pace, as before.

Not modelled yet: a leader who slows or halts for the men behind (step 7).

## Trees and boulders (step 4)

A map patch whose `ground` is `woods` or `boulders` has round bodies standing on it
([`StandingBodies.gd`](../scripts/StandingBodies.gd)):
one to each square of the ground's spacing, each somewhere within its own square.
Where in it is dealt from the patch's place on the map, so a map has the same trees in every battle and every replay.
None stands in a river, in rock, or where a later patch lies over the wood.

`woods` takes its numbers from the primeval beech forest of Uholka in Ukraine:
435 living trees and 36.6 m2 of trunk to the hectare (Stillhard et al. 2019, Ecology 100(11), e02845),
which makes one tree to each square 4.8 m a side, with a mean trunk 0.33 m across.
Those figures were read in a search excerpt, not in the paper itself.
`boulders` (6 m apart, 1.5 m across) is the sim's own choice, as we have found no measured boulder field.

Each man goes round by himself ([`StepRound.gd`](../scripts/StepRound.gd)).
He sees the trunk a few paces off and bears off just enough to clear it,
on the side his own way already passes it, and he is back on his way beyond it.
So files part and close again with nobody ordering it.
Between men at 0.9 m a file a trunk takes about the room there is, so a block passes with its men brushing past each other.
A boulder takes more: the men behind it wait until there is room beside it, and the block strings out.
Routed men and riders in a chase go round in the same way,
and neither a man's own step nor a press of bodies carries him into a trunk.
A man in a fight keeps his feet and is only held off it.

The forest of the standard battlefield is `woods`, so its trunks stand in the way there too.
A map written before names no ground for its forest, and plays as it did.
Not modelled yet: a trunk as cover from missiles, and a block marching with no man simulated one by one.

## Footing in the shove (step 3)

Each man in a melee exchange reads the foot friction under his own feet through `GroundField.foot_friction_at`.
The striker's knockback impulse is scaled by his own friction, since a man with no grip cannot put his weight into a blow.
The struck man's footing anchor (`SoldierCombat.anchor_capacity`) and his file's bracing capacity are scaled by his friction, so slick ground holds less of a shove.
His fall threshold (`SoldierCombat.prone_chance`) is scaled by the same factor, in both melee strikes and hard body collisions.
So slick ground weakens his hold and his balance in proportion, and the ratio between sliding and falling stays as it is on firm ground.
This models a man whose feet go out from under him: on bog he is shoved back and felled more easily.

The pivot model in [`combat-model.md`](combat-model.md) suggests a second reading.
There only the slide threshold depends on friction, so on slick enough ground a man would slide back on his feet before he tipped.
That reading is listed under open questions below.

Firm ground is 1.0, which multiplies every product by exactly 1, so an all-firm map replays bit-identical.
Every shipped ground type still has a foot friction of 1.0:
no measured shoe-on-mud or shoe-on-sand friction has been found yet, so this step ships the mechanism and leaves the values open.
Shoving in the press (`SoldierEnemyContact`'s body contact) does not read friction yet.

## Rivers and fords (step 5)

A map lays a river with a `rivers` entry ([`RiverMap.gd`](../scripts/RiverMap.gd)):
a rect holding the whole channel, the axis it flows along, its depth, its banks and shelving edges,
and any number of fords, each a stretch with a shallower bed.
[`River.gd`](../scripts/River.gd) answers the depth at any spot from that one cross-section.

**How deep a man will go.**
The sources differ, so the limit is named, and a map chooses one with `wading_limit`
([`data/wading.json`](../data/wading.json)):

| Name | On foot | Mounted | Source |
| --- | --- | --- | --- |
| `breast_deep` (default) | 1.22 m | 1.52 m | Halleck's fords: infantry about four feet, cavalry four to five ([text](https://www.gutenberg.org/files/16170/16170-h/16170-h.htm)). Romans crossed breast-high water at the Trebia (Livy 21.54); water above the breast turned Xenophon's men back at the Centrites (Anab. 4.3.6) |
| `heads_clear` | 1.40 m | 1.52 m | Caesar's legionaries forded the Thames with only their heads clear ([Gallic War 5.18](https://penelope.uchicago.edu/Thayer/E/Roman/Texts/Caesar/Gallic_War/5A*.html)) |

Deeper water is closed ground, and nobody is pushed into it.
It stops neither sight nor a blow.
Horsemen ford some water that stops men on foot.

**How a block goes over** ([`FordPassage.gd`](../scripts/FordPassage.gd)).
Its guide leads it the shortest way with a ford in it, as he leads it past standing friends.
Where the ford is narrower than its front, its outer files fall back behind the middle ones,
as at any narrow gap (Xenophon, *Anabasis* 3.4.19-23),
and come up again once the last man is out of the ford.
With friends standing close behind, it first marches on until there is room there for the deeper column (`GapPassage`).
Only drilled foot can fall back.
Horsemen and undrilled men go over only by a ford as wide as they are,
so they must be given a narrower front first.
With no way across, a block ordered over halts on the near side,
and one going at a foe beyond it stops when its first man reaches his depth
([`RiverCrossing.gd`](../scripts/RiverCrossing.gd)).
A block that keeps on its men's relations rather than on the grid (`relational_keeping`)
goes round rock and deep water behind its guide ([`GuideWay.gd`](../scripts/GuideWay.gd)),
and narrows its front for a ford as any block does ([`GuideGap.gd`](../scripts/GuideGap.gd)).

**Whose turn it is** ([`FordTurn.gd`](../scripts/FordTurn.gd)).
Friendly blocks on the march cross one after another, as Xenophon's companies did at a bridge (*Anabasis* 3.4.23).
One that follows another keeps clear of its rear.
Of two that come from either bank, the one farther from the ford waits on its own bank until the other is over and past it.
It halts far enough from the water for the other to come out and wheel round it.
The one that comes out keeps to its way round the waiting block, also while it backs off to have room to turn.
Where it stands nearer than that, as after a fight, it first steps back.
No source tells how two friendly blocks met at a ford, so that second rule is the sim's own reading.
A block bound for ground where the other stands waiting halts short of it, as for any standing friend.
One that meets a foe while it waits fights, and marches on when its turn comes, its ranks dressed first where the fight left them askew.
One that a foe presses against the deep fights there too, and goes on by the ford, if there is one, once he lets go of it.
Blocks sent at a foe do not wait for each other.

## Wading (step 5)

[`Wading.gd`](../scripts/Wading.gd) says what water and a bank do to one body, a man on foot or a horse with its rider,
from the depth and the slope at its own feet ([`River.gd`](../scripts/River.gd)).
Its figures are in [`data/wading.json`](../data/wading.json).

**Pace.**
A body spends the same effort a second in the water as at its pace on dry level ground.
With `r` its pace in the water as a share of that dry pace:

`carry * r + drag * r^3 = 1`

- `carry` is the share of its weight still on its feet, times the cost of the slope.
  The share comes from men weighed standing in water:
  59% at the hip bone, 35% at the tip of the breastbone, 12% at the collarbone
  ([Schneider et al. 2007](https://www.thieme-connect.de/products/ejournals/abstract/10.1055/s-2007-960475), men).
  A horse carries 10-15% less at elbow depth and 75% less at hip depth
  ([UC Davis](https://cehhorsereport.vetmed.ucdavis.edu/node/1191)).
  Water does not bear up the armour, or the rider.
  The slope's cost is Minetti's, used up to the 45% grade he measured.
  Going down a bank is no faster than the flat.

- `drag` is the water's resistance on the part of the body under it, over the effort of moving that body's mass.
  The drag widths are our own estimate.
  At a walk they give a man 38% off his pace in 0.35 m of still water;
  [Li et al. 2026](https://ojs.cvut.cz/ojs/index.php/APP/article/view/11596)
  measured 38.6%, and found, as this does, that each further step of depth costs less.
  Running and riding paces are carried over from that walking fit, not measured.

**Footing.**
A man's grip against a blow is his ground's friction times the share of his weight still on his feet,
so a man deep in a ford is knocked back and felled more easily than the man on the bank.
Pushing man against man in the press does not read it yet, as it does not read friction.

**Who reads it** ([`WaterUnderfoot.gd`](../scripts/WaterUnderfoot.gd)).
Routed and pursuing men, and every man who strikes or is struck, read the water at their own feet.
On the march the man who leads a block goes by the water at his own feet, and each man behind him wades at his own pace,
as on slow ground (step 2): he works as hard as at a jog to keep his place, and is billed for it in stamina.
So a block draws out as its first men climb the far bank and stride on, and closes up once the last are over.
A column of 48 spearmen, 5 m deep, is 17 m deep as the last of them leave a stream 11 m across and 0.85 m deep.
Levies and horse, which have no such leader, go by the water at their middle.
As it presses on or gives ground in a fight, a block goes at the pace of the man the water or the bank slows most,
since men packed in their ranks can go no faster.
A block so far from any foe that its men are not simulated one by one goes by the water at its middle.
A rider with an order, or with news for the general, goes over where a horse can, and the water slows him too.

**The current.**
A river may name how fast its water runs (`current_mps`, 0 when left out), and a ford may name its own.
The current pushes on the same surface as the drag above, and does three things.

- **Pace.**
  With `s` the current along his way and `c` across it, both as shares of his dry pace, the drag term becomes
  `drag * r * |(r - s, c)| * (r - s)`.
  Water across his way or against it slows him, and water behind him helps him up to his dry pace.

- **Footing.**
  He leans into the stream on the grip his feet have, so only what is left of it holds him against a blow.
  His feet hold 0.4 of the weight still on them.
  Flood studies use 0.3 to 0.65; [Arrighi et al. 2017](https://hess.copernicus.org/articles/21/515/2017/) take 0.3.

- **Where he can stand.**
  Where the stream takes more than his whole grip it carries him off, so that water is closed to him as deep water is.
  No officer leads men into it, and they go round by a ford they can stand in.
  It is reckoned for a man of 75 kg without armour, and for a horse with him on it.

| Depth | Fastest water a man on foot stands in | Depth times speed |
| --- | --- | --- |
| 0.3 m | 2.4 m/s | 0.73 m²/s |
| 0.5 m | 1.8 m/s | 0.89 m²/s |
| 0.8 m | 1.3 m/s | 1.03 m²/s |
| 1.0 m | 1.0 m/s | 1.01 m²/s |
| 1.2 m | 0.7 m/s | 0.88 m²/s |

Adults in tanks lost their feet at 0.6 to 2.1 m²/s in three series of tests
([Australian Rainfall and Runoff](https://arr.ga.gov.au/__data/assets/pdf_file/0006/40488/ARR_People_and_Vehicles_stability.pdf)).
We read that report and Arrighi's paper in search excerpts, not in full.
Being toppled is not reckoned apart from sliding, though it decides in deep slow water.
The table stays inside the tests all the same.
No test on horses was found: a horse stands in about 2.4 times the current in 1 m of water, from its weight and our estimate of its drag.

At the Segre Caesar set pack-horses in the river above and below the ford;
a few men were carried off by the stream, the horsemen took them up, and none was lost
([Civil War 1.64](https://penelope.uchicago.edu/Thayer/E/Roman/Texts/Caesar/Civil_Wars/1C*.html)).
At the Loire his riders were spread out to weaken the stream
([Gallic War 7.56](https://fgh.perseids.org/read/latinLit/phi0448/phi001/perseus-eng2/7.55-7.58)).
Both are drills to add, and with them men who are carried off.

**The cold** ([`ColdWater.gd`](../scripts/ColdWater.gd), figures in [`data/cold_water.json`](../data/cold_water.json)).
A river may name how warm its water is (`water_c`); left out, it chills nobody.
Each man carries the degrees his own muscles have lost, and two things change that number.

- **He cools** toward the water's temperature by Newton's law, at a rate set by the share of his skin under water where he stands.
  The legs are 36% of his skin and the trunk as much again ([rule of nines](https://www.ncbi.nlm.nih.gov/books/NBK513287/)).
  He holds his arms and weapons clear.
  The time constant, 53 minutes, is fitted to one measurement: ten minutes at 10 &deg;C took 4.5 &deg;C off thigh muscle 2 cm deep
  ([review of 2021](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC8136288/)).
  It then gives 2.0 &deg;C for four minutes at 8 &deg;C, where
  [Costello et al. 2012](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC3491015/) measured 1.7 &deg;C at 3 cm.

- **He warms** again with a time constant of 40 minutes, by the share of him that is out of the water.
  That figure is our estimate.
  A chilled forearm had not recovered its grip after 15 minutes, and had nearly done so within 40
  ([Coppin et al. 1978](https://pubmed.ncbi.nlm.nih.gov/718577/)).

Each degree costs him 5% of his strength, both to strike and to ward off a blow, as tiredness does.
[Bergh and Ekblom 1979](https://scilit.com/publications/baf11b09fc551c28d024736089a39fa4) measured 4 to 6% a degree for strength in movement,
with the muscle between 30 and 39 &deg;C.
Below 30 &deg;C the game carries the same line on, which nobody measured.

| Time breast-deep (1.22 m) | Lost at 5 &deg;C | Strength left |
| --- | --- | --- |
| 1 minute | 0.4 &deg;C | 98% |
| 5 minutes | 1.7 &deg;C | 91% |
| 15 minutes | 4.6 &deg;C | 77% |
| 30 minutes | 8.0 &deg;C | 60% |

So a crossing in the course of a battle costs little, and a long stand or a line of channels before it costs a great deal.
A scenario can therefore start a unit as its wading left it (`waded`, in [`demos/README.md`](../demos/README.md)).
That is the Trebia, where Sempronius' men waded a river swollen by the night's rain up to their breasts,
and came out so stiff that they could hardly hold their weapons
([Livy 21.54](https://www.thelatinlibrary.com/livy/liv.21.shtml)).
We read the physiology in abstracts and search excerpts, not in full.

Not reckoned: cold wind and sleet on wet men, fires and oil (Hannibal's men had both), the cold of the horse itself,
slower legs, and fingers too numb for a bowstring.

Not modelled yet: men carried downstream, wet missiles, swimming, and an officer who halts beyond the water till his men are up (step 7).

## Rises (step 6)

A rise is a hill that men can climb, where a `hill` terrain patch is rock that nobody can ([`Rise.gd`](../scripts/Rise.gd)).
A map lays them by its `rises` key, and a map without that key is level.
A campaign battle in a province of hills has them too (`data/countries.json`).
Each is an oval that swells smoothly from the field to a crown, at most 0.45 m in a metre, which is as steep as Minetti measured.
Where two meet, their heights and slopes add up.

**Pace.**
Each man reads the slope at his own feet, and pays for it as he does for a river bank ([Wading](#wading-step-5)).
He spends the same effort a second as on the level, so his pace falls by the cost of the climb:
to about half at a grade of 10%, and to a third at 19%.
[Naismith's rule](https://en.wikipedia.org/wiki/Naismith%27s_rule) for hill walkers, 5 km an hour and an hour more for each 600 m climbed,
gives 55% and 39%.
The same curve serves for horses, for want of one of their own.
Downhill he goes as on the level.

**What follows from it.**
The leader on the slope slows, and those behind him with him.
As he comes over the top he strides on, and the ranks still climbing fall behind and run up later, at a cost in stamina.
A line whose one end crosses a slope bends back there, and straightens beyond.
A charge uphill meets the foe at the pace its horses have left.

**Sight.**
A man's eyes are 1.6 m above the ground he stands on, and the man he looks for is 1.7 m tall ([`Crest.gd`](../scripts/Crest.gd)).
Where the ground between them stands above the straight line from the one to the other, he sees nobody.
So a hill lower than his eyes hides no one, and from its top he sees down both sides.
It holds for a regiment, which looks from its middle, and for each man who looks about for himself.

**Not built yet:** the weight a man's slope adds to a push, a faster run downhill, missiles from a height
or stopped by one, a way round chosen by the climb it saves, and the enemy general's use of high ground.

## Build order

1. [#2129](https://github.com/Lacaedemon/sparta/issues/2129) Ground types with
   physical values, read per spot.

2. [#2130](https://github.com/Lacaedemon/sparta/issues/2130) Each formed man walks
   and tires on his own ground.

3. [#2131](https://github.com/Lacaedemon/sparta/issues/2131) Ground friction in the
   shove and bracing.

4. [#2132](https://github.com/Lacaedemon/sparta/issues/2132) Trees and boulders as
   bodies men step round.

5. [#2133](https://github.com/Lacaedemon/sparta/issues/2133) Water depth, wading
   and fords.

6. [#2134](https://github.com/Lacaedemon/sparta/issues/2134) Elevation effects.
   Pace and effort are in; the 3D picture of a hill waits for #951.

7. [#2135](https://github.com/Lacaedemon/sparta/issues/2135) Named drills and
   leader choices for bad ground.

## Open questions

- No measured terrain factor yet for stony ground or a woods floor.

- No measured foot friction yet for bog, mud or loose sand,
  so every shipped ground type keeps a foot friction of 1.0.

- Whether slick ground should lower the fall threshold (feet going out, as shipped)
  or leave it alone, so that a man slides on his feet before he tips (the pivot model's reading).
  If the sources leave this open, both can ship as named options.

- Texts to check against full translations before the matching step ships:
  Vegetius 3.13 on choosing ground, Thucydides 4.96 on Delium's ravines,
  and Arrian 1.13-16 on the Granicus.
  Some citations above rest on search excerpts and secondary pages.
