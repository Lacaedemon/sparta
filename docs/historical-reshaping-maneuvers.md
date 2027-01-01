# Historical analysis and design: Unit reshaping vs. formal maneuvers

Status: **design drafted** -- establishes historical grounding, tactical manual precedents, and simulation mechanics for unit reshaping vs. formal drill maneuvers.
Builds on [#1327](https://github.com/Lacaedemon/sparta/issues/1327) and relates to [#453](https://github.com/Lacaedemon/sparta/issues/453), [#819](https://github.com/Lacaedemon/sparta/issues/819), and [`docs/orders-queue-design.md`](orders-queue-design.md).

## Historical record and tactical manuals

Ancient military manuals (Asclepiodotus, *Tactica* X-XII;
Aelian, *Tactica* XXVII-XXIX;
Arrian, *Ars Tactica* 20-24;
Vegetius, *De Re Militari* III.14-16) and narrative historians (Xenophon, *Cyropaedia* and *Anabasis*;
Polybius XVIII) make clear that ancient armies did not reshape formations by arbitrary single-file increments:

- **Mathematical Ratios and Subunit Integrity**:
  Formations were organized into discrete files (*lochoi* of 8, 12, or 16 men in the phalanx;
  *contubernia* / *decuriae* of 8-10 men in the legion).
  Reshaping was executed at the file level: an entire file moved as a cohesive subunit behind or beside its neighbor.

- **Formal Maneuvers (*Explicatio* & *Duplicatio*)**:
  - *Duplicatio* (*epidiplasiasmos*): Doubling formation depth by placing odd files behind even files, reducing frontage by exactly half while doubling ranks (e.g. 16 files of 8 deep becoming 8 files of 16 deep for shock column penetration).

  - *Explicatio* (*diplasiasmos tou mēkous*, doubling of the length): Unfolding depth into frontage by bringing part of each file up into the interval beside it, halving depth and doubling width to match or overlap opposing battle lines.
    See [The explicatio drills](#the-explicatio-drills) for the sources and for the two drills the sim models.

  - *Countermarch* (*chorios*, *lakonikos*, *makedonikos*): Inverting front and rear ranks while maintaining positional frontage.

- **Chaos of Ad-Hoc Reshaping**:
  Attempting arbitrary file adjustments in the field without drill cadences broke dressing, destroyed shoulder-to-shoulder cohesion (*synaspismos*), and opened fatal seams in the line that cavalry or peltasts could exploit.

## The explicatio drills

What the sources say, and what they leave open.
Aelian is quoted from John Bingham's translation, *The Tactiks of Aelian* (1616), by his chapter and section numbers,
together with Bingham's own notes on the chapter, which are his rather than Aelian's
(Text Creation Partnership, [EEBO-TCP A05855](https://github.com/textcreationpartnership/A05855)).

- **Doubling the length "in number".**
  Asclepiodotus defines doubling of men "by length" (Tactics 10.17): "we interject or insert between the original files other files of equal strength,
  maintaining all the while the length of the phalanx, so that a compact order arises".
  It keeps the length: the inserted files fill the spaces between the files that were there.
  Aelian says the same (29.3): "of a front of 124 files we make a front (keeping the same ground) of 248 files,
  by inserting in the spaces betwixt file and file, some of the followers, that stood in the depth."
  Bingham's note on 29.3 says it "must be done in open order",
  and gives the drill: "These middle men with the hinder halfe file march vp to the front, & so doubling the front in number leaue yet the same measure of length."
  To undo it, "we shall command the men who have changed their position to counter-march to their original stations" (Asclepiodotus 10.20);
  Aelian has "command those, that were inserted, to countermarch to the place, they had before" (29.3).
  (Asclepiodotus in the Loeb Classical Library text, as reproduced on [LacusCurtius](https://penelope.uchicago.edu/Thayer/E/Roman/Texts/Asclepiodotus/10*.html).)

- **Doubling "of place".**
  Asclepiodotus's doubling of place "by length" (10.18) keeps the men and opens the spacing instead:
  "when we change the above mentioned compact formation by length into a loose formation",
  to outflank the enemy or to avoid being outflanked.
  The interpolated passage Bingham prints in his note on 29.2 does it by "commanding some to turne to the Pike, some to the Target,
  till the Phalange be stretched out to a convenient length, as from 5 furlongs to 10".
  Bingham's note on 29.3 gives "two other waies, when the Phalange standeth in close order", "both which double the number, and place",
  in which the middlemen and their followers march out round one flank or both and come up level with the file leaders,
  but says "I finde them not expressed in Aelian".

- **Every second man.**
  Polyaenus (Stratagems 2.10.4) tells how Cleandridas, his phalanx drawn up deep,
  ordered the epistatai to pass over into the place of a parastates, a side-man
  (παρήγγειλε τοὺς ἐπιστάτας μεταβαίνειν εἰς παραστάτην,
  the English rendering being the sim's own),
  each rear-rank man stepping up beside the man ahead of him,
  and so made his line "much longer" (πολλῷ ... ὑπερμηκεστέραν) and outflanked the Lucanians
  (Greek text of Woelfflin and Melber, 1887, on [attalus.org](https://www.attalus.org/greek/polyaenus2.html);
  its [English translation](https://www.attalus.org/translate/polyaenus2.html) renders ἐπιστάτας as "his own officers", where Bingham's "followers" fits the drill).
  Bingham's note on Aelian 29.3 reads the same passage as "to insert the euen ranks man by man into the odde".

- **Which files stand.**
  Aelian's chapter 33 opens a phalanx it has closed.
  Closed on the right wing, "the rightwing-corner-file to stand (for it hath the right place already) and the rest proceeding on to the Target";
  "a contrarie course" for the left wing;
  and closed to the middle, "the right Diphalange turning to the Pike, and the left Diphalange to the Target",
  each wing moving out away from the middle.
  Bingham's note on chapter 33, restoring a phalanx closed to the middle, reads
  "The files next the middle section stand fast, and the right wing turne faces to the Target, the left to the Pike, and moue on till the first distance recouered",
  each wing turning inward, against Aelian's text.
  For a phalanx closed to a wing the note agrees with the text:
  "The right-wing-corner-file stand firme;
  the rest turne faces to the Target, and proceede to your first distance."
  The sim builds both readings of the middle (see the inward reading below).

- **The names.**
  Asclepiodotus names the half of a file the half-file (*hemilochion*) and its leader the half-file leader (*hemilochites*),
  and calls the file leader a front-rank man (*protostates*) and the man behind him a rear-rank man (*epistates*),
  "so that in the whole file there comes first a front-rank-man, then a rear-rank-man, then successively a front-rank-man and a rear-rank-man, and so on":
  every second man of a file is an epistates
  (Tactics 2.2-2.3, [LacusCurtius](https://penelope.uchicago.edu/Thayer/E/Roman/Texts/Asclepiodotus/2*.html)).

- **Xenophon**, Cyropaedia 2.3.21 (translated by Henry Graham Dakyns, [Project Gutenberg](https://www.gutenberg.org/ebooks/2085)),
  describes a brigadier "marching his regiment up from the river back to their quarters",
  its companies in single file, and unfolding them into line as they go.
  At the word "Companies in twos" "the captains-of-ten came into line",
  and at "Companies in fours" the captains of five.
  It is a drill done on the march ([#1967](https://github.com/Lacaedemon/sparta/issues/1967)).
  Xenophon does not say on which side the rear parts come up, or that the front halts:
  that each captain leads his part up beside the part ahead of it is an inference from "came into line".

- **Spacing.**
  Asclepiodotus (4.1) gives three orders of spacing:
  the most open, "in which the men are spaced both in length and depth four cubits apart",
  the most compact, "with locked shields", a cubit apart "on all sides",
  and the intermediate, "also called a 'compact formation'", two cubits apart "on all sides"
  ([LacusCurtius](https://penelope.uchicago.edu/Thayer/E/Roman/Texts/Asclepiodotus/4*.html)).
  The sim's loose, normal and tight orders stand at four, two and one times its authored pitch.

The sim models two drills, chosen on the frontage-doubling order (`UnitFormation.ExplicatioDrill`).
The B key gives the half-file drill until Alt+B steps to the alternate-rank drill.

- **Half-file** (the default, Bingham's note on Aelian 29.3).
  Each file's rear half marches up the interval beside its own file, led by its hemilochites, the man who headed the rear half.
  The front half keeps its ranks and stays on the line it stood on, opening out sideways.

- **Alternate rank** (every second man, Polyaenus 2.10.4).
  Every epistates, every second man of the file counting the file leader as the first, steps into the interval beside the man who stood ahead of him,
  led by the first of them, the man behind the file leader.
  Polyaenus does not say on which side.
  By default the sim uses the same side as the half-file drill.

Where the sources differ or are silent, each reading is its own variant, with a short name, chosen on the same order as the drill.
Every variant works with both drills.
The B key deals the chosen reading, the defaults until Alt+B (drill), Alt+Shift+B (side) or Alt+Ctrl+B (ground) steps one;
the order (`Battle.enqueue_file_double`, `Order.new_file_double`) and the replay entry (`"explicatio_side"`, `"explicatio_ground"`) carry each one.

Which side of each file its interval opens on (`UnitFormation.ExplicatioSide`):

- **`outward`** (the default, Aelian 33's text).
  Widened about the middle (B), the files next to the middle stand and each wing opens outward.
  Of an even number of files the two middle files stand, and of an odd number the middle file and the file on its left.
  Every interval of the left wing opens on the left of its file, and every interval of the right wing on the right.
  With an even number of files the two flanks step out alike.
  With an odd number the middle file belongs to the right wing, which gains one file more, so its flank steps out one file pitch farther:
  9 files doubled to 18 move the left flank out 4 file pitches and the right 5.
  Held on the right flank (Shift+B), the right corner file stands and every interval opens on the left;
  held on the left (Ctrl+B), the mirror.

- **`inward`** (Bingham's note on Aelian 33).
  Widened about the middle, every interval of the left wing opens on the right of its file, toward the middle, and every interval of the right wing on the left.
  The intervals of the two files next to the middle then both open between them,
  so only one of the two can stand fast:
  which one is the sim's choice, not the note's.
  The right-hand one stands, as the guide does in the outward reading, and the left-hand one steps out two file pitches to make room.
  9 files doubled to 18 move the left flank out 5 file pitches and the right 4.
  Held on a flank there is no inward reading, since the note's words of command for a wing move "the rest" to the Target as the text does,
  so an inward widen held on a flank is the outward one.

- **`spear_side`** and **`shield_side`** (where Polyaenus 2.10.4 and Xenophon are silent).
  Every interval opens on the right of its file (the spear, or Pike, side), or every one on the left (the shield, or Target, side), whichever wing it is in.
  The file that stands is the same as in the outward reading: the files next to the middle, or the corner file of a held flank.
  9 files doubled to 18 about the middle move the left flank out 4 file pitches and the right 5 on the spear side, and the left 5 and the right 4 on the shield side.
  Held on the right flank, the shield side is the outward reading,
  and the spear side opens the standing corner file's interval beyond it, so the held flank steps out one file pitch;
  held on the left, the mirror.

Whether the doubled line keeps its pitch or its ground (`UnitFormation.ExplicatioGround`):

- **`lengthen`** (the default).
  The sim keeps the file pitch, so the front's length doubles with the number of its files.
  Aelian's doubling in number keeps the length, and fills the spaces of an open order.
  This widen is that insertion with the opening out of 10.18 done at once,
  so it rests on 10.18 rather than 10.17,
  on Polyaenus, whose line grew "much longer",
  and on Xenophon's company, whose line grows as each part comes up beside the part ahead of it.

- **`same_ground`** (Asclepiodotus 10.17, Aelian 29.3).
  The line keeps its length.
  The block closes one order of spacing as its files double, open order into compact and compact into locked shields, on both axes (Asclepiodotus 4.1),
  so the file pitch halves.
  Asclepiodotus inserts the new files "between the original files":
  every original file keeps its place, file leader included,
  and each new file comes up in the gap beside the file it opened from.
  That needs every interval on the same side of its file, so the same ground takes the spear side or the shield side, the sources saying neither.
  The outward reading would leave the two middle original files with no gap between them, and the inward reading would leave two gaps there,
  so under either some original files could not keep their places.
  Asked for either in a widen about the middle (B), the sim takes the spear side instead.
  That default is the sim's choice.
  A widen held on a flank (Shift+B, Ctrl+B) already opens every interval away from the held flank, outward or inward,
  so it keeps that side and the held flank keeps its ground.
  The one new file beyond the last original file then lengthens the line by half the old pitch on the open flank,
  on the right on the spear side and on the left on the shield side, which is also the sim's inference.
  Bingham's note on 29.3 says it "must be done in open order".
  A block in close order opens out to open order first under the default close-order reading (below),
  so it does this drill from open order and closes to compact.
  A block that does not open first and has no closer order to take, at locked shields or in a shield wall, testudo or square,
  cannot keep its ground: the order is not issued to it.

When the files open, against when the men step into the intervals (`ExplicatioOpening.Reading`):

- **`together`** (the default, the sim's own inference).
  The files open out sideways while the men who change file step out and come up the intervals.
  A man comes up his interval only where it has opened: no man of another file stands in his lane ahead of him, and none still has to step across it to reach his place.
  Bodies do not pass through each other, so a file still opening across an interval keeps the column out of it until the file has passed.

- **`files_first`** (also the sim's inference).
  Each old file opens out to its distance as a whole, every man keeping his place in it behind the man ahead of him,
  and only once its file leader settles, on his place or held short of it, does the man behind him step out into the interval beside it and come up,
  and each man behind him once the man ahead of him in his line has settled and passed the word back on the last tick, or has stepped out.
  A man has settled when he stands at rest or stopped on his own place and has the word from the man he dresses on, file leader or not.
  He has settled too when he is held short of his place, standing there at rest or stopped.
  A man is read at rest only from how far his body went since the last tick, so a man shoved about where he is held never reads at rest;
  he is stopped when he is at rest, or when he is pressed and gets no nearer his place than on the last tick.
  What holds him is one of these:
  a rock face with his place across it, however he jostles on the rock (sliding along the face toward his place, toward a place just past its corner, or along a face away from its corner, he is not held);
  a body of another regiment touching him in his way to his place (one against his far flank holds nothing);
  being the file's leader, gone from where he stood when the drill began;
  or a man of another file touching him in his way, of whom he reads only the body: that man stands there at rest, or pressed by another body (the rock face alone does not count) and not drawing away from him,
  and is gone from his own ground or against the rock, unless his body is pressed into the held man's, when his ground does not matter.
  A man of an interval file whose lane a man of another file stands in, read the same way, is held there as by a man touching him.
  Held by a man in his way or in his lane, or as the file's leader, but still shoved about, a man who dresses on the man ahead of him in his file settles only once his body is behind that man's body, so the man behind him does not walk on past him.
  A file's leader, or a column's leader, dresses level with the man beside him, with nobody of his file ahead of him, so he settles where he is held, with no check of where his body stands against that man's.
  Rock and another regiment hold a man however little he has moved, and he settles where they hold him, with no such check, so a file leader held from the first tick still lets his file go;
  a man still waiting in his unopened file settles nothing, since the file holds him, whatever else stops him there.
  A man trailing at a rank pitch already stands on his place by the deal, so sight alone cannot tell him from a man settled there;
  the word passes back along the file a man at a time, each man hearing it from the man he dresses on by the deal.
  That passed word is the sim's inference.
  Aelian 35 (*The Tactiks of Aelian*, 1616, p. 143) has directions given by voice, by visible signs and by trumpet,
  and says nothing of a word passed along a file.
  Asclepiodotus 12.10 to 12.11 gives commands by voice, visible signals and bugle, and is silent on it too.
  Whether Arrian's *Tactica* says anything of a word passed along a file was not checked;
  that gap covers only the passed word, and chapter 25's doubling is read below.
  A man of the column merely at rest behind the man ahead is not settled, since the column comes to rest as a whole, and every man stands at rest before the drill moves.
  While he waits he trails the man ahead of him, a rank pitch behind.
  What he sees of that man's motion cannot tell a man stepping out from one trailing the file sideways as it opens
  (in a centred alternate-rank drill all 8061 offsets of men stepping out, 0 to 4.6 wu, lay within the 5.64 wu trailing men reached, traced on commit 2fbd9c88),
  so the step-out is read from the deal and from where he stands between two others.
  A man of the file that stays only trails.
  A man the deal put in the interval file has stepped out once he stands over half a file pitch outside both the line of the man behind him and their file leader's, to the same side.
  As the file opens each man is a little less far over than the man ahead of him, so a man who only trails stands between those two lines, however far off the line of the man behind him.
  Once a man has gone and stands off his leader's line he has stepped out and never falls back to wait in his file,
  as a man who has taken his place never follows again;
  and once he has the word to go he has it for good, and never waits in his file again, however the man ahead of him is jostled after.
  No source gives the order of opening and inserting in the lengthening drill, which does both at once.
  Bingham's note on Aelian 29.3 (*The Tactiks of Aelian*, 1616, p. 134, EEBO-TCP A05855) is about the doubling on the same ground:
  it has the files of 16 "standing in open order" when the middlemen march up between them, and says that doubling "must be done in open order".
  Asclepiodotus 10.17 and Aelian 29.3 themselves insert on the same ground, the phalanx keeping its length,
  so they are the `same_ground` reading, not this one.
  Aelian 33 has files open out to their distance, "the rest proceeding on to the Target" (p. 141),
  and Bingham's note on it "moue on till the first distance recouered" (p. 142):
  how a file opens, not when in a lengthening drill.
  The files open one after another, the files next to the one that stands first and the flank files last, since each file leader dresses on the next one in toward it.
  In the alternate-rank drill this keeps every file leader on the line he stood on.
  Together, each epistates steps out from right behind his file leader while the leader is still opening out and presses him ahead:
  1.07 wu for 140 Spearmen 9 files by 16 widened about the middle, and 1.24 wu held on the right.
  Files first, the file leaders stay within 0.05 wu of it (0.08 wu held on the right).
  But files first does not keep the front as a whole on its line.
  The epistates coming up into line beside his file leader runs past it before he settles,
  1.35 wu widened about the middle, a little further than the file leaders run ahead together,
  and 0.31 wu held on the right
  ([#1989](https://github.com/Lacaedemon/sparta/issues/1989)).
  These figures are measurements, not asserted values: the farthest the front stood ahead of the line it began on,
  all taken 2026-12-01 by `test/unit/test_explicatio_opening.gd`'s `_walk` (seed 1967)
  on a block drilling in close order, before blocks opened out to open order first (`CloseOrderDrill`),
  whose tests assert only that the file leaders stay within a fortieth of a rank pitch files first and the front within a quarter.
  So the front's run ahead in the alternate-rank drill moves from the file leaders to the column leaders and is not removed.

What a drill does when it is ordered to a block standing closer than open order (`CloseOrderDrill.Reading`):
the explicatio, the duplicatio that undoes it, and the countermarch.
Bingham's note on Aelian 29.3 (p. 134) has the files "standing in open order" for the doubling and says it "must be done in open order".
Open order is four cubits a man in length and depth (Asclepiodotus 4.1), the sim's loose order, four times its authored pitch.
The sim's compact order, its locked shields, its shield wall and its testudo all stand closer.
Bodies do not pass through each other, so in those orders a man has no room to pass between two files, or a file to pass through another.
No source says what a commander does with a block that stands closer when he orders the drill,
so each reading below is the sim's own, and Alt+Shift+N steps from one to the next.
The order (`Battle.enqueue_file_double`, `Battle.enqueue_countermarch`) and the replay entry (`"close_order"`) carry the reading.

- **`open then drill`** (the default).
  The block first opens out to open order, and then does the drill from open order.
  Each man keeps his file and rank as it opens, as the files open in Aelian 33 ("moue on till the first distance recouered", Bingham's note, p. 142):
  every man behind the head of his file keeps a rank pitch of open order behind the man ahead of him, on his file leader's line,
  and every file leader dresses on the next file leader toward the file that stands, a file pitch of open order across from him.
  That file is the one the drill stands on (the explicatio's file on the flank it holds, the duplicatio's on the flank its explicatio held, the middle file for the countermarch),
  and its leader holds the ground he stands on.
  Where the drill is ordered about the middle and rock lies in the way of one wing only,
  the file on that flank stands instead, and the rest open and then double away from the rock (`OpensAway`).
  That is how Aelian 33 opens a phalanx closed on a wing: "the rightwing-corner-file to stand ... and the rest proceeding on to the Target" (p. 141).
  That a block does so for want of ground is the sim's own reading: no source found says what one did beside rock.
  A block already in open order, told to widen onto new ground about its middle, does the same.
  With rock on both sides the block still opens away from the rock beside it if there is room for the files it has.
  Where rock bars a wing all the same, a file leader sees the rock beyond him and the files between,
  and opens only so far that each of them has its file pitch, so nobody is pressed against the rock (`LeavesRoom`).
  Where that leaves less than two pitches between two old files, the men who would step into the interval stay in their file:
  the wing stands as deep as it did, and the rest of the block doubles.
  The manuals say nothing of ground that lacks the distance: this too is the sim's own reading.
  A friendly unit that stands beside the block is ground it has not got, as rock is (`GroundTaken`):
  the file next to him stands and the rest open away from him, or, with friends on both sides, the files open as far as leaves everyone his distance.
  Once he marches off the files on that side open and their men step up.
  With too little ground even for the files it has, a close block opens out only as far as there is ground, its files sharing it alike.
  A friend who comes up later sends no file back.
  Nobody walks to a slot.
  Once every man stands on his place behind a man at rest, the drill begins from where the men stand.
  A man who falls while the block opens does not stop it:
  the drill then begins from where the men stand.
  A march, a fight or another order, a change of formation included, cancels the drill along with the opening.

- **`refuse in close order`**.
  The order is not accepted from close order.
  The toast says why: the drill is done in open order, and the block stands closer.
  The block keeps its width, order and facing.

A form-up that deals a block onto another number of files re-forms it where it stands, in whatever order of spacing it has, before it marches.
The men do not open out for it first, as they do for the doublings above.
Each man is dealt his file and rank once, from where he stands as the order is given.
This is for drilled foot, which keeps its files.
Cavalry and undisciplined foot are dealt by ranks, and their men may still be sent past each other.
The deal sends no two men opposite ways past each other (`UncrossedDeal`):
the way from one man's place to another's never points against the way from where the one stands to where the other does, by more than a right angle.
So of two men side by side neither is sent to the other's far side, and of two in file neither is sent past the other.
It rules out no more than that: two men's ways may still cross at a slant, and a man may still find a comrade in his way.
Bodies do not pass through each other, and in normal order the gap between two men in their places is only one body wide.
Men dealt places opposite ways past each other would therefore meet and stand pressed against each other.
A block of up to 500 men has its places in the tick the order reaches it.
A bigger one looks at a fixed number of pairs of men a tick (`DealUnderWay`), and its men stand fast until the deal is done, as the men of a long line wait for a word passed down it.
That takes about 4 ticks for 501 men, 40 for 2,000 and 780 for 8,000, and the block gets the same places as if it were dealt at once.
What the block does before then settles what becomes of its men:

- If it marches off, attacks, goes to support another, has a foe in contact or routs, the deal is dropped.
  Its men keep the first deal, by which they may still be sent past each other, and go round each other as at any other time.
  An order does this only once the block answers it.

- If it forms square, or a reserve files into it, the deal is dropped and its men take the places that gives them.

- If it is ordered to march after a hold to re-form, or has only just left a fight, its men wait on.

- If it marches to its rear or its side by turning first, each man turns where he stands, and they wait until the turn is done.
  Then it marches off, and the deal is dropped.
  If it was to re-form before the march, and turns about with a short rear rank, it first halts to bring a full rank to its new front, and a new deal begins.
  It marches once its men have settled in those places, or once the time allowed for that runs out.

- An about-face, a wheel or a countermarch by itself is refused while a block holds to re-form.
  A block widened or narrowed with the plain `[` and `]` keys does not hold, so it can still do any of them while its places are dealt, and its men wait on.
  If it has to open out before it countermarches, its men open out once they have their places.

- If it is ordered onto other files, or its files are numbered afresh for any other order, a new deal begins from where its men stand.

- If a man falls, he leaves his place to the men behind him in his file.

No source we hold says how long men waited to be given their places, so the wait is the sim's own: it is as long as the count makes it.
Each man then walks straight to his place, and a man held up who cannot see his way round follows his file leader, as anywhere in the sim.
At locked shields there is no gap between two men in their places at all, so a man who comes in after his neighbours can find his place shut.

Two men who still block each other may change places, file and rank, if both choose to (`NeighboursTrade`).
A man changes only with a comrade he is up against, body to body, never with one a file away in normal order.
Each man picks for himself the one such comrade he would change with:
the one with whom the change brings the two of them, taken together, nearest their places.
He goes by where the men and their places stood last tick, and nobody decides for another.
Two men change only when they picked each other.
Some changes bring the two hardly any nearer, such as one between a man and the man right behind him when their places lie side by side.
With the hold off, a block re-squares its files as it marches, and its men may change places in the same way.
The men of a square do so as they close up, as it marches and as it stands, since they end body to body on every side.
So may the men of a square, or of a block that keeps its ranks, whom an about-face on its ground sends round its flank:
the first to come in along his rank goes on to the place further in when the next man comes up behind him.

A block that keeps its files does the same while it stands with nothing to do,
or waits its turn at a ford with its men on their slots (levies, for one), for the men its last fight left out of their ranks.
There a man who makes no headway may ask any comrade next to him, not only one he is up against (`NextToHim`).
A man thrown among the ranks behind stops a hand's breadth short of every comrade, so he is up against nobody.
The same clears the jam as a block closes up into compact order or a shield wall, where all come in at once.
Two men of a standing block change only where the longer of their two walks gets shorter, so no two change back and forth.
No source we hold says how men sorted themselves out after a fight, so this too is the sim's reading.

No source we hold covers any of this: neither how the men of such a re-form were told off to their places, nor what two men in each other's way did.
Both are the sim's own reading.

Arrian's *Tactica* (25.3 to 25.5, Hercher's Greek text on [classics.andrewgadsden.com](https://classics.andrewgadsden.com/library/arrian/tactica/25)) runs the other way:
the men from the depth are first put into the spaces between the hoplites, and the front "is made dense" (πυκνοῦται),
and only to double the ground as well are they then ordered to wheel out (ἐξελίσσεσθαι, 25.5):
the men put in from the depth to the right, and "the rest and half of them" (τοὺς δὲ λοιποὺς καὶ ἡμίσεας αὐτῶν) to the left,
beginning from the second companies at the wings.
Asclepiodotus 10.18 likewise doubles the ground of an inserted line "when the interjected men counter-march by rank".
That order is the same-ground reading followed by an opening of the order, both of which the sim already deals,
so it is not a third reading here.

The leader of the file that stands is the guide the front rank dresses on.
Chapter 33 is about opening a closed phalanx, not about doubling it, so applying it to the explicatio is the sim's inference, in every reading.
Xenophon's drill on the march (Cyropaedia 2.3.21) is the same order given to a block that marches ("The drill on the march", below).

Nobody walks to a slot laid out from the unit's centre: each man follows a man he can see (`SoldierFollow`).

- Every man behind the head of his file keeps a rank's distance behind the man ahead of him, so nobody passes him.

- The leader of each file that stays dresses on the next file leader toward the file that stands,
  and takes his depth from the guide, who holds the ground he stood on.
  If the guide falls and nobody closes up into his place,
  the leader of the nearest file that stays becomes the guide where he stands.
  So the front rank stays on the line it stood on while it opens out sideways.

- The man whose role it is to lead a new file up an interval (the hemilochites, or the first epistates, behind the file leader) comes up beside the leader of the file he opened from.
  He steps out of his file before he comes up,
  and slows his step across as he nears his new file's line, within his own acceleration,
  rather than running on past it,
  and comes up along it with what he has to spare
  (the sources say only that he steps into the interval, so this is the sim's physics, not a reading of them;
  [#2079](https://github.com/Lacaedemon/sparta/issues/2079)).
  He comes up only while nobody of another file stands in his lane,
  from level with him to a rank ahead,
  within the lesser of a body's width and the file pitch less the reform settle distance, measured from his place's line
  (8 wu at the 9 wu pitch of close order, a body's width in open order).
  The men of his column behind him do the same.
  Only a man with the role leads: the head of an interval without it stays where he is.

- If a leader falls, the man behind him takes his place and his role.
  The roles belong to the files the explicatio dealt, and a later re-deal of the files, such as a duplicatio, takes them away.

- Each man stops following for good once he stands within the reform settle distance of his place
  and the man he dresses on stands at rest, read from that man's body:
  he has gone no further since the last tick than a body the sim counts at rest goes in a tick.
  A man of another regiment pressing him does not make him at rest.
  A man on his place stands at rest, so this is all a man reads of the man ahead,
  never what the drill made of him.
  Until the drill ends he goes on dressing on that man, so he keeps his place as the man ahead settles.

- Every other man keeps following.
  A man held off his place, by a face of rock, a friend's body, or a man of another regiment pressing him,
  stands where it holds him because his body can go no further, and goes on the tick nothing holds him;
  the men behind him dress on him where he stands.
  A friendly block that presses men and then marches off leaves them to go on to their places.
  In the files-first reading a man still waiting in his unopened old file goes once the man ahead of him in his line has settled and passed the word back, or has stepped out.
  Two things are for good: taking one's place, and, files first, stepping out of one's old file or being told to go.
  A man held where he stands, shoved about by the rock, another regiment or the men in his way, never reads at rest,
  so he counts as stopped when he is pressed and gets no nearer his place, and settles as a man at rest does;
  a man of an interval file whose lane men of other files stand in is held there as by a man touching him.
  Of the man in his way he reads only the body: that man stands there at rest, or pressed and not drawing away from him.
  Held so but still shoved about, a man who dresses on the man ahead of him in his file settles only once his body is behind that man's body,
  so the man behind him does not walk on past him;
  a file's or a column's leader, who dresses level with the man beside him, and a man the rock or another regiment holds settle where they are held;
  and a man waiting in his file keeps his rank pitch behind the man ahead of him but is not carried past his own place's rank,
  so once he goes he does not come back through the men behind him.
  So next to another regiment, or a face of rock, every file that has ground to open on still goes (the sim's own modelling).
  So each file is dressed from the front back, each man once the man ahead of him is,
  by what each man sees of his own place and of the man ahead.
  Nothing measures the block against its slots, and nothing times it.

The block's position is read off its men while the drill runs.
The drill ends only once every man has taken his place,
and the slot grid is then laid on the men where they stand.
Each man's place hangs off the man ahead of him and the grid is fitted to the men by its centre,
so how far a man's target moves as the drill ends is measured, not guaranteed:
at most 0.10 wu in every case the tests walk
(the half-file and alternate-rank drills centred and held on a flank, files first, a man killed mid-drill,
the guide's whole file shot down, a friendly block pressing and then marching off, and a block freed from the rock),
measured 2026-12-01.
When the guide's whole file has fallen, the guide is picked again first, from the nearest file that stays and has a leader.
When every man of the file a column opened from has fallen,
the man leading the column dresses on the leader of the next file that stays along that file's chain toward the guide,
taking his own column's place beside it.
A block with files that have no ground to open on beside a hill stays in the drill,
their men standing in their files, and never walks back.
It stays in the drill until a new order or contact ends it.

A block standing still does the drill from wherever its men stand, settled on their slots or not.
Any other change of width that happens to double the files (a drag or [ ] resize, a form-up) is the lateral deal.

#### The drill on the march

A block that marches by its men's own keeping on each other (`SoldierKeeping`) does the drill as it goes (`MarchingExplicatio`),
with either drill, either side and any flank held.
The files are numbered for twice as many, and the file leaders dress at the new intervals from their guide, who marches on.
Nobody is put in the drill's own following: each man goes by his leader and the man he dresses on, as on any march.

- **When the men step out** (`IntervalsOpen`, the sim's inference).
  The men dealt to an interval keep their places in their file until the man who leads it has room beside him,
  so nobody has to push past the man ahead.
  Read as `files first`, they wait until every file has its room.

- **The guide.**
  He keeps the role until the man who comes up on his right is level with him.
  The flank the order holds settles only which side of its file each interval is on.

- **Close order.**
  A block closer than open order opens out first, or refuses, by the same choice as a standing block.

- **Twice in a row.**
  A second doubling waits until the front is level and every file has closed up, as Xenophon's second word follows the first.

- **A halt.**
  A block that halts in the middle of the drill ends it where it stands.

- **Not built.**
  The same-ground reading, and a block whose men keep no files (horse, levies), have the lateral deal on the march.
  So has the duplicatio.

A block that has turned about does the drill in the frame its men stand in now (`SquaresFirst`).
Its files keep their men, and each man counts his rank, and his file in the line, from the new front,
so the men now in front lead the files and the old front half goes up the intervals.
The passages quoted in this section name no countermarch before the doubling,
so whether a real block brought its file leaders to the front first is not known here.
A block whose ranks stand askew, or are still coming round after a halt, dresses first
and does the drill once its ranks are square.
The turn-and-unfold combo's widen doubles the files the turned block stands on across its new facing,
its old ranks, dealt afresh from where its men stand, so it is the drill for a block of any depth.

## The duplicatio in reverse

A block whose files an explicatio dealt halves its front (N) by undoing that explicatio.
Asclepiodotus 10.20 and Aelian 29.3, quoted above under the doubling "in number", undo the doubling by sending the men who changed their position back to their original stations.
Both undo the insertion on the same ground (10.17) and the compact formation it made.
Undoing by the same drill a widen that also opened the files out, the sim's default, is the sim's inference.
Neither source says how the files that stayed close up, or how a man walks back.
In the same section Asclepiodotus notes that some condemn such doublings, "especially when the enemy is near".

What the sim builds (`DuplicatioDrill`, `Unit._begin_duplicatio`):

- **Who goes back where** is read off the men, not chosen.
  The explicatio left each man his file, rank and role, and the man with a role heads his interval.
  A man with the epistates role says every second man went up, so each file and its interval interleave again, the file's men at the even ranks and the interval's at the odd ones.
  Otherwise the half-file went up, and the interval falls in behind the men of its file.
  A file a casualty has shortened still closes into one unbroken file.

- **How they go back.**
  Each man who stayed follows the man who will stand ahead of him in his old file, a rank behind, and covers his file leader.
  Each column of an interval goes back with its rear man leading, as in the face-about reading below (`DuplicatioMarch.march_plan`), since the man at its head cannot go back through the men of his column behind him: that order is the sim's inference.
  Each man takes his line across his front from where his file leader stands, so a file closes only as its leader does and none of its men cuts ahead of him into the next file's way.
  He steps across to his file's line only while nobody of the other part of the block (the men who went up, or the men who stayed) stands level with him between him and that line.
  Until then he keeps his own line and drops back along it.
  So the men of each interval fall back down it in column, the rear man first, and each steps across to his file's line once he is behind its last man who stayed.
  The files that stayed close up only once the intervals beside them are empty, down to each file's last man, since a file closes on its leader's line along its whole depth.
  That walk, facing front, is the sim's inference, and the default.
  The sources say "countermarch", and a countermarch turns the men about, so the sim also builds a reading with the men facing about, below.

- **The face-about reading** (`DuplicatioMarch.FACE_ABOUT`, chosen by Alt+N before N).
  Each man of an interval faces about where he stands, marches back down his interval with its rear man leading, and faces front again on his station.
  The men who stayed in the files do not turn: they did not change their position.
  He turns through his own facing at the drill's turn rate (`Unit.CONVERSIO_TURN_RATE`, half a second for a half turn), through his right when he faces straight away from where he turns to, never in a snap.
  He faces about until he has taken his station, then turns front again.
  The column's rear man leads it, as in the walk: each man with a man of his own column to stand right behind him follows that man, a rank ahead of him, and the others follow the nearest man of their file ahead of them who stayed (`DuplicatioMarch.march_plan`).
  So after the half-file drill the column's rear man marches back until he stands as many ranks behind his file's last man as his column has men, and the men before him follow him down.
  After the every-second-man drill each man follows the man he will stand behind, as in the walk.
  He covers the same file leader and waits on the same men as in the walk, and steers by his file's front, which he reads off his file leader, since his own facing is turned about.
  Facing the way he goes, he is not held to the slower pace of a man stepping backward (`back_speed_fraction`), so the men are back sooner than in the walk.
  If the drill is cut short, each man still turned turns on to the front at the same rate.

  Why this reading.
  Asclepiodotus describes three kinds of countermarch (10.13 to 10.15), each done by file or by rank.
  10.16 says when the countermarch by rank is used; it adds no fourth kind.
  In the Macedonian the file leaders hold their ground and the files end on the ground before them;
  in the Laconian the file closers hold theirs and the files end beyond them;
  in the Cretan, or Persian, the leader and the closer change places and the files keep their ground.
  Each turns a file to face the other way with its leader at its new head.
  So with a foe behind the phalanx the Macedonian gives ground and the Laconian gains it.
  Aelian (28) prefers the Laconian for that reason: the Macedonian looks like flight, the Laconian like a charge.
  The game's `Unit.countermarch` ends each on that ground, and a block whose men keep files does it man by man (`Exelismos`, `ExelismosPlan`).
  In the Macedonian the leader faces about where he stands, and each man goes by him on the right and stands a rank behind the man he followed.
  In the Laconian the leader faces about and goes by his whole file, each man follows once the man ahead of him has gone by, and the closer faces about on his own ground.
  In the Choral the leader goes down to the closer's ground, and the file comes up to the front and follows him round.
  The men go back in the interval to the right of their file, halfway to the next one, so the block has to stand in open order.
  The sources have the men pass on the right in the Macedonian and the Laconian.
  The game uses the same side for the Choral.
  Horsemen, squares, single ranks and foot whose men keep no files still do it as one body (an about-face, a reform and a march).
  Neither 10.20 nor Aelian 29.3 says which the men of an interval perform.
  An interval's men end on stations behind them, facing front, in the order they stood: any of the three, done once, would leave the column facing the rear with its head at the far end, so no man would stand on his own station.
  The face-about reading is none of the three.
  It keeps what every countermarch ends with, each man facing about, and keeps the order of the column, so its rear man leads it back: that is the sim's inference.

- **The two countermarches** (`DuplicatioMarch.TWO_COUNTERMARCHES`, `TwoCountermarches`, chosen by Alt+N before N).
  Two countermarches, each done as Asclepiodotus has it, do bring every man back to his own station.
  First each column does the Laconian (10.14).
  Its head faces about and goes down past his whole column, each man follows once the man ahead of him has gone by, and the last man faces about where he stands.
  The column ends behind the men who stayed, facing the rear, with its head at the far end.
  Then it does the Cretan, or Choral (10.15).
  Head and last man change places, the men going by each other, and the column faces front again, its head first, each man level with his own station.
  The men who stayed hold their lines until the columns are done, and each man then steps across behind his own file.
  Every man goes by what he sees of the man ahead of him and of the last of his column (`ExelismosPlan`), as in the countermarch of a whole block.
  He passes on the right, halfway to the file beside him.
  No source says which two are meant, or that there were two: that is the sim's reading.
  It takes more than twice as long as the face-about reading.
  After the every-second-man drill a man's station lies between two men who stayed, and no column can end there, so those men face about instead.
  If a man falls on the way back, the rest go back the short way, facing front.

- **The front rank holds its line.**
  The file that stands is the one the explicatio stood on, which the block records with the ground: the middle file after a widen about the middle, or the held flank's corner file after one held on a flank, so a held flank does not move on the way back either.
  Its leader is the guide, and every file leader dresses his depth on him.
  If that whole file falls, the leader of the nearest file left becomes the guide.
  He holds the ground he stands on when he takes over, as in the explicatio, and the other files close on him by their relations.

- **The ground the explicatio kept.**
  The men go back to their original stations (10.20), so the duplicatio undoes whichever ground the explicatio kept, and the order does not choose it.
  Two men who have changed places on a march since the explicatio (`NeighboursTrade`) each go back with the place he holds now, to the station of the other.
  That is the sim's inference too.
  The block records that ground when the explicatio is dealt.
  An explicatio that lengthened the line is undone by closing the files on the file that stands, so the line halves its length again.
  No source describes that reverse, so it is the sim's inference.
  An explicatio on the same ground (Asclepiodotus 10.17, Aelian 29.3) is undone by sending the inserted men back out of the gaps.
  The files that stayed keep their places, and the block opens one order of spacing again, locked shields into compact and compact into open order (Asclepiodotus 4.1).
  A block that has since changed to an order with no opener line order to take keeps its pitch and closes its files instead: that is the sim's choice.
  Undoing an explicatio on the other ground than it kept would leave the line at another spacing and length than it had, so that is not offered.

The drill is for a block standing still, square to its facing, and not fighting, as the explicatio is.
A block no explicatio dealt, or one whose files a re-deal has taken since, narrows with the lateral deal, as before.
The sources describe no other drill for it.
An about-face or countermarch since the explicatio turns the block about, so the head of each interval stands at its rear.
While the block stands turned its grid faces away from its men, and it is not undone (`Unit.explicatio_undoable` reads the turned grid).
The reform that follows the turn takes the roles away, on a full grid as on one with a short rear rank, and the block then narrows with the lateral deal too.
If an explicatio or duplicatio is still under way at that reform, the roles are kept for it, but a block whose grid is still mirrored by the turn is not undone.

## Game Design and Mechanics Framework

To balance historical realism with player UX affordance, Sparta adopts a **tiered maneuver framework**:

### 1. First-Class Formal Drill Maneuvers (Hotkeys / Orders)

- *Duplicatio* (Halve Frontage / Double Depth): Fast, zero disorder penalty, maintains lock-step pacing.

- *Explicatio* (Double Frontage / Halve Depth): Standard drill cadence, orderly rank expansion into pre-calculated intervals.

- *About Face*: Every man turns on his own ground, so nobody changes his place.

- *Countermarch*: Each file turns round on itself in open order, man by man, and ends before, behind or on its old ground.

### 2. Arbitrary UI Drag Reshaping (Affordance with Realistic Cost)

- Players are allowed to arbitrarily drag frontage handles (for accessibility, intuitive map positioning, and hugging natural defiles/gaps).

- However, arbitrary single-file adjustments carry a **Cohesion & Time Cost**:
  - *Standard multiples* (divisible by base file size) execute rapidly with negligible disorder.

  - *Irregular widths* incur a transient cohesion dip and reform delay while soldiers find and assign new slot coordinates.

  - *In-Melee Reshaping*: Strictly prohibited or heavily penalized with immediate rout/flank collapse checks.

## Implementation Roadmap

1. **Phase 1 (Design & Manual Documentation)**:
   Draft historical analysis in `docs/historical-reshaping-maneuvers.md` (this document).

2. **Phase 2 (Formal Maneuver Orders Polish)**:
   Ensure `FileDoubleOrder` and `ExplicatioOrder` have dedicated UI shortcuts and distinct audio/visual feedback.

3. **Phase 3 (Cohesion & Disorder Scaling on Arbitrary Resize)**:
   Scale reform duration and momentary cohesion disruption based on deviation from standard file multipliers in `scripts/Unit.gd`.
