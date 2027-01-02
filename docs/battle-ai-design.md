# Design note: chain-of-command battle AI

Status: **historical design note -- phases 1-5 shipped.
Phase 5 shipped its team-wide half only
(see "Implementation status" below);
commander-scoped narrowing, up-the-chain report propagation,
and last-known-contact memory for the AI are deferred,
tracked as their own follow-ups.**

Every date in this document is Pacific, including ones translated from a
GitHub timestamp, which the API reports in UTC.
This note originally consolidated #498 (the battle half of #387) into one
spec, following the same design-doc-first pattern as #516
(`docs/orders-queue-design.md`), #535 (`docs/soldier-loadout-design.md`),
and #550 (`docs/large-scale-simulation-design.md`), and laid out the model and
the phased plan tracked by the phase issues linked below
([#584](https://github.com/Lacaedemon/sparta/issues/584)-[#588](https://github.com/Lacaedemon/sparta/issues/588),
sub-issues of #498).
As of 2026-09-19, phases 1-4 have shipped, and as of 2026-09-22 phase 5's
team-wide fogged view has shipped too; #498 stays
open by design (the epic tracks the whole build-out, not just these
phases).
See "Implementation status" immediately below for what shipped, what phase
5 still defers, and why phase 5 / #588 spent over two weeks closed in error.
Except
where marked, the rest of this document is preserved as originally
written -- a design proposal, in present and future tense, describing the
system *before* any of it existed -- rather than rewritten to describe
today's code.

## Implementation status (verified 2026-09-19)


| Phase | Issue | State |
| --- | --- | --- |
| 1 -- unit leaders replace `_run_enemy_ai` | [#584](https://github.com/Lacaedemon/sparta/issues/584) | closed -- shipped |
| 2 -- subcommanders | [#585](https://github.com/Lacaedemon/sparta/issues/585) | closed -- shipped |
| 3 -- the general | [#586](https://github.com/Lacaedemon/sparta/issues/586) | closed -- shipped |
| 4 -- player delegation | [#587](https://github.com/Lacaedemon/sparta/issues/587) | closed -- shipped |
| 5 -- perception honors fog of war | [#588](https://github.com/Lacaedemon/sparta/issues/588) | shipped (team-wide view); closed in error 2026-09-02, reopened 2026-09-19 -- see below |

`Battle._run_enemy_ai()` now calls `General.decide_army`,
`Subcommander.decide_group`, and `UnitLeader.decide`, and applies every
resulting order through `Battle._apply_order_cmd` -- the same apply path a
player order goes through (`scripts/Battle.gd:3318-3337`).
The direct
`u.target_enemy = nearest` write the "Today's AI is a backdoor" section
below describes no longer exists anywhere in the enemy-AI path; that
section is preserved as a historical description of the pre-phase-1 code,
not of the code today.
`Battle._run_player_delegated_ai()` (phase 4)
mirrors the same pipeline for player-delegated groups.
`scripts/OwnGeneral.gd` stands a `General` up for the units the player hands to his own general.
Where orders travel, his go by messenger too, and his officers act on the last word they had (`HeldDirectives`), as the enemy's do.

**Orders-queue phases 2-3 (#523, #524), which phase 1 below lists as a
dependency, are both closed.**
Two "in flight" notes on that dependency were
stale, and both are corrected in place below.

**Fog of war (#414) has partially landed, and the interaction with phase 5
is where this document and `docs/fog-of-war-design.md` need to be read
together.**
Battle-side visibility and rendering for the *player* --
`scripts/Perception.gd`, `scripts/FogGhostLayer.gd`, the
`Settings.fog_of_war` toggle, and a `sight` axis on terrain patches --
shipped in [#1560](https://github.com/Lacaedemon/sparta/pull/1560) and
[#1594](https://github.com/Lacaedemon/sparta/pull/1594) (merged
2026-09-11 and 2026-09-12, Pacific).
Campaign- and saga-side fog have not shipped.
Separately, and this is the part phase 5 below actually needed: as of
2026-09-19, **no `CommanderView` class existed**, and `scripts/UnitLeader.gd`,
`scripts/Subcommander.gd`, `scripts/General.gd`, and
`scripts/PlayerDelegation.gd` still each documented their perception source
as omniscient: `UnitLeader.gd` called it "the omniscient placeholder" in
those words, and the other three named an "omniscient perception source" or
an "omniscient, already-serialized order".
The
formal perception-view interface this document describes below as
existing "from phase 1, day one" was never actually built as a type; the
shipped phases passed the caller's units array directly instead.

**Update, 2026-09-22: the team-wide half of that swap has shipped, still
without a formal `CommanderView` type.**
`Battle._ai_perceptible_units(team)` is the interposed perception source: a
team's own units are always included (own-command knowledge stays exempt
from fog), and an enemy unit is included only when fog of war is off
(reproducing the prior omniscient set exactly) or when `team` currently
perceives it via `Perception.visible_enemy_uids` -- the same test that
drives the player's own fog rendering.
`Battle._run_enemy_ai` and `_run_player_delegated_ai` read `all_units` from
it instead of an unfiltered group query, and `UnitLeader.decide`'s own
advance/attack fallback (which used to bypass `all_units` entirely and
re-query the live groups directly through `UnitTargeting.nearest_enemy_to`)
now searches only the caller's own array (`UnitLeader._nearest_enemy_in`).
Independent unfogged paths were found and closed the same way during review,
across two rounds:
`Unit._think()`'s auto-advance-on-detect fallback and ranged-fire-at-standoff branch,
and `Unit._support_tick`'s own chase and ranged-fire branches,
each ran every physics tick (not gated by the AI decision cadence at all)
and picked a target from a bare `detection_range`/`SUPPORT_GUARD_RADIUS` scan
with no line-of-sight or fog test;
the ranged-fire branches were the sharper miss,
since firing is a visible tell
(a volley loosed at a unit the player's own screen still hides)
and `missile_range` can reach well past what fog actually lets a team see.
Despite this document's own AI framing,
most of those branches are not AI-exclusive:
only the auto-advance-on-detect fallback is actually gated to the AI-driven army
(`auto_advance_on_detect`);
the ranged-fire and `_support_tick` branches run identically for a player-commanded unit,
a deliberate symmetric choice
(see `docs/fog-of-war-design.md`'s own "What the AI can see" update for why).
Every one of them now consults `Battle.ai_team_perceives`
(`Unit._enemy_is_perceived`, which lists the currently-gated branches in its own doc comment
rather than a bare count here, so this prose can't drift out of sync with the code again)
before chasing, or firing a standoff volley,
on an enemy not yet in MELEE contact --
leaving combat already in melee contact untouched
(soldier-level melee-contact combat stays unfogged, per `docs/fog-of-war-design.md`;
missile fire at standoff is itself one of the gated branches,
not exempt the same way).
**Update, 2026-09-23: three more fresh-acquisition gaps found and closed during a later
review round -- `_think()`'s ORDER_SKIRMISH kite branch, its ORDER_SWEEP_ROUTERS and
ORDER_ROLL_THE_LINE target acquisitions, and the `chasing`-with-no-committed-`target_enemy`
half of the chase branch below (its `target_enemy != null` half stays the disclosed
exception it always was) -- plus the same FRESH-reacquisition gap in `FarTierCombat.
engaged_target` (far-tier attrition). See `Unit._enemy_is_perceived`'s own doc comment for
the complete, current list.**
Deliberately still no formal `CommanderView` type --
the caller's array remains the interface,
exactly as it was for the omniscient implementation,
so this phase really is the swap-not-a-retrofit the design intended.
Two pieces of the original design sketch came later, as follow-ups to #588's own acceptance test:
commander-scoped narrowing and up-the-chain report propagation
([#1625](https://github.com/Lacaedemon/sparta/issues/1625)),
and officers who act on where a foe was last seen, not only on what is in view
([#1626](https://github.com/Lacaedemon/sparta/issues/1626)).

**Why #588 spent over two weeks closed:** it was closed mechanically, not
because anything shipped. #588 closed at the same moment
[#1499](https://github.com/Lacaedemon/sparta/pull/1499) merged -- a
docs-only PR that added `docs/fog-of-war-design.md` and stated in its own
description "There is no `CommanderView` class in the tree."
That PR's
commit message contained a sentence describing what a *future* phase 3
would do, with a closing keyword sitting next to the number; GitHub's
issue-closing parser matches any `<keyword> #N` substring regardless of the
surrounding sentence, so it closed the issue on that incidental phrasing rather
than on completed work.

[#588](https://github.com/Lacaedemon/sparta/issues/588) was reopened on 2026-09-19 once the cause was traced.
The same parser
behaviour also caught #1565, and those two cases are written up in
[#1614](https://github.com/Lacaedemon/sparta/issues/1614), which a later
comment extends to cover a third instance, #603.
That third case is also
described, with its own evidence, in
[`docs/campaign-layer-design.md`](campaign-layer-design.md).

The lasting lesson for this document's own prose: never let a closing
keyword sit beside an issue number in text that may reach a commit
message or a PR description, even when the sentence around it says the
opposite.

The goal, per #498: a **chain of command** -- a general who orchestrates army
movements through subcommander AIs assigned control of unit groups, with
possibly multiple hierarchical levels of subcommanders, down to single-unit
leaders who make small-scale tactical decisions. Suggestions and requests flow
**up** the chain; orders flow **down** it; no level controls a peer. Factions
at different time periods can have different command structures, and the
player can tap in by assigning their own unit groups to AI subcommanders with
period-flavored rank names (a Marian-era Roman army has centurions).

## Motivation

### Today's AI is a backdoor

*(As designed -- this section describes the pre-phase-1 code and is kept
in its original present tense as a historical record.
See "Implementation
status" above for what `_run_enemy_ai()` does today.)*

The entire battle AI is one function: `Battle._run_enemy_ai()`, run every
`ai_period` ticks (default `AI_PERIOD` = 60 -- once per second at
`Replay.PHYSICS_TPS` 60). Each idle enemy unit finds the nearest player unit
and takes it as a target by writing the unit's state directly:

```gdscript
# scripts/Battle.gd, _run_enemy_ai() -- the line phase 1 replaces
u.target_enemy = nearest
```

That direct write bypasses the entire order pipeline. No `Order` is
constructed, nothing enters the unit's `orders` queue, `current_order` stays
empty, and the state transcript (#500/#501) records no decision -- an
AI-driven unit's transcript shows *effects* (state flips to FIGHTING) with no
visible cause. The player has no equivalent gesture: a player attack order
goes through `Battle.enqueue_order` → `Battle._apply_order_cmd` and lands in
the queue; the AI's "order" is a private field write the queue never sees.

This violates the **compositionality pillar** (`PLAN.md`, pillar 3) directly:
the orders queue exists precisely so that every command -- whoever issues it --
is one legible, composable `Order` on one apply path. An AI that mutates unit
state behind the queue's back is a second, hidden command channel. The first
job of this design is to close it.

What today's AI does right is worth naming, because the design keeps all of
it: it runs on a fixed tick cadence (`_tick % ai_period == 0`), it is a pure
function of sim state with no RNG and no wall-clock, and playback **re-runs
it** rather than recording it -- per the comment at its call site: "Enemy AI is
part of the deterministic sim (not player input): re-run it on the same
cadence during playback so it reaches the same decisions." Those three
properties (tick cadence, purity, re-derivation on replay) are the
determinism contract below, inherited rather than invented.

### What the orders-queue migration enables

The orders-queue design (#516) is what makes an orders-only AI practical.
Phase 1 of that design is merged (PR #555): the `Order` value type
(`scripts/Order.gd`) exists with types `MOVE` / `ATTACK` / `RELIEF` /
`SUPPORT` / `WHEEL` / `NUDGE` / `FORMATION` / `FRONTAGE`, every unit carries
an `orders` queue with a transcript-visible `current_order`, and
`Battle._apply_order_cmd` is the single exactly-once apply site.
Phases 2-3
([#523](https://github.com/Lacaedemon/sparta/issues/523) /
[#524](https://github.com/Lacaedemon/sparta/issues/524), both closed as of
2026-09-19) migrate execution itself onto the queue.

Once that lands, "the AI issues real orders" stops being aspirational: an AI
attack decision becomes `Order.new_attack(uid)` on the same apply path as a
player click, and the transcript shows it as `current_order: ATTACK` exactly
as it would for the player. AI behavior becomes verifiable by the same state
dumps (`verify-via-state-dump`) used for everything else -- a reviewer can read
*what the AI decided* per tick, not just infer it from motion.

### Why a hierarchy, not a smarter monolith

A single "army brain" that computes every unit's move each tick is the
top-down heuristic the **bottom-up emergence pillar** (`PLAN.md`, pillar 2)
tells us to avoid: it approximates coordinated behavior with an omniscient
script instead of letting coordination emerge from local rules. The chain of
command puts each decision at the organizational level where the information
naturally lives -- a unit leader sees the cavalry bearing down on its own
flank; a subcommander sees its group's line bowing; a general sees the
reserve pool and the enemy's committed weight. Army-level behavior (a line
that advances together, a flank that gets refused, reserves that arrive where
they're needed) should **emerge** from those local decisions composing, the
same way formation shape now emerges from per-soldier physics.

## The model: a chain of command

Three roles form the baseline. The structure is recursive -- a faction's
command profile can insert additional subcommander levels between the general
and the unit leaders (#498 explicitly wants multiple hierarchy levels), and a
small battle can run with a degenerate chain (a general directly commanding
unit leaders). Each role has one job at one scale:

### Unit leader (one per AI-controlled unit)

Executes the directive its superior gave it, and makes the small-scale
tactical calls that need no permission:

- **Face a flank threat** -- an enemy closing on the unit's flank or rear gets
  a facing change (the professional maneuvers the game already has: wheel,
  quarter-turn, about-face) before it gets a charge into the unit's side.
- **Form anti-cavalry square** -- cavalry closing on a spear unit triggers
  `Order.new_formation(Unit.FORMATION_SQUARE)` while there is still time to
  form it.
  He goes by the riders nearest his men and the pace they could reach
  (`SquareInTime`), so a wide line of horse and a deep column bring the word alike;
  horse that stand, or ride elsewhere, do not.
  He opens the square again once no horse could reach his men before they had opened out and squared up once more.

- **Call for relief when wavering** -- a unit low on morale or stamina with a
  fresh ally behind it requests relief; the ally's leader (or the
  subcommander) answers with an `Order.Type.RELIEF` order.
  With no such ally near, he asks the general (see "Requests are answered" below).
  A unit being relieved is left to fall back until its friend has taken over.

This is where the core of #385 lands: *disciplined units use the implemented
professional battlefield maneuvers to execute orders*. The unit leader is the
decision-maker that picks the right maneuver for the situation and the unit's
discipline -- a drilled unit wheels to face a threat in good order; a mob
(per #385's undisciplined-unit framing) just turns and walks. (#385's input-gesture
system -- click count selecting pace -- is player-facing UX, separate from this
design.)

### Subcommander (one per unit group)

Keeps its group fighting as a group:

- **Line integrity** -- units in a advancing line hold alignment; no unit
  races ahead into an unsupported melee.
- **Mutual support** -- an engaged unit's unengaged neighbor gets a directive
  to support (the queue already has `Order.Type.SUPPORT` for the actuation).
- **Flank coverage** -- a group flank left open by casualties or maneuver gets
  refused or covered by a repositioned unit.

- **Skirmisher screen** -- where the general's doctrine asks for one
  (`skirmisher_screen` in the doctrine profile), the group's light troops are
  pushed out ahead of the heavy line to contest the ground between the armies
  and recalled through the line's own intervals as the enemy closes.
  Off by default, so a doctrine without the key behaves exactly as before.
  See `scripts/SkirmisherScreen.gd` and the "Skirmisher screening" section of
  [`deployment-distance-design.md`](deployment-distance-design.md).

The subcommander interprets the general's plan for its group and translates
it into per-unit directives; it also aggregates its unit leaders' reports and
passes what matters upward (contact on the left, cavalry sighted, two units
wavering).

### General (one per AI army)

Owns the army-scale decisions, driven by a **doctrine profile** (data, below):

- **Army plan selection** -- advance in line, refuse a flank, envelop, hold
  and skirmish; picked from the doctrine's plan set against what the
  general's perception shows.

- **Holding a river bank** -- where the army defends and a river with fords parts it from the foe (`Battle.holds_bank`, set for every campaign battle over a river).
  Its units stand behind the fords and strike the foe as his first rank comes out of the water (`scripts/HoldsTheBank.gd`, after Caesar, *Gallic War* 2.9).
  Nobody is sent round a flank meanwhile.
  Once the middle of the foe is over, the doctrine's own plans apply again.

- **Going round the flank** -- what "envelop" sends men to do.
  One wing, or both, goes round the end of the enemy's line while the rest hold it in front.
  The general picks the units once (`scripts/WingsSent.gd`): horse before foot, the outermost first, no archers.
  The way is the business of the officers he sends (`scripts/RoundTheFlank.gd`):
  the first bears away until his block will clear the last of the foes he sees, goes on past them and turns in,
  and each unit behind follows in his track and turns in where it comes level.
  The general does not call a unit on its way back into the line or the reserve.
  With no room between the enemy's end and the field's edge, nobody is sent and the army advances in line.
  A doctrine may name the form:

  - `envelop_wings`: `one` (the default), as the Spartan right went round the Athenians at the Nemea
    (Xenophon, *Hellenica* 4.2.19-21),
    or `both`, as Hannibal's Africans closed on both flanks at Cannae (Polybius 3.115).
    Told to send both, he sends one alone where only one way is open as he starts.

  - `envelop_onto`: `flank` (the Nemea) or `rear`, as Hasdrubal's horse fell on the legions from behind at Cannae
    (Polybius 3.116, Livy 22.48).
    Left out, horse take the rear and foot the flank.
    With the enemy's back near the field's edge, they turn in from as far round as there is ground.

  - `wing_share`: the part of the line sent in each wing, a third if left out.
    This, and the 5 m berth the wing gives the men it passes, are the sim's own: no source read so far gives them.

- **Reserve commitment** -- when and where the uncommitted units go.
  Until then each unit held back follows one unit of the line (`scripts/FollowsInReserve.gd`).
  Its officer is told once whom to follow, and keeps his place behind that unit by his own eyes.
  He is told another only when the one he follows has fallen, run, or left the line.

- **Rout exploitation** -- a breaking enemy unit draws pursuit or a
  follow-through into the gap, per doctrine (a cautious doctrine holds the
  line instead).

### Orders given before the battle

A doctrine can also have the general tell the officers of his reserve, before the battle, what to watch for
(`reserve_instructions`, `scripts/StandingInstructions.gd`).
Without the key they are told nothing, so every doctrine that lacks it behaves as before.

Each instruction names an event and a way of setting it off.
The events are:

- `friends_surrounded`: a friend is pressed from two sides at once, one of them his flank or rear.

- `friends_taken_in_flank`: a looser reading of the same words.
  A foe has attacked a friend from beside or behind, though no other presses him.

- `horse_round_the_wing`: enemy horse are well behind the foot of the line nearest them, or abreast of it and in its sight.
  Horse who broke in through a gap count from there on too.
  Where there is none of the line's foot to judge by, any horse the reserve itself has in sight count.

The sources describe two ways, so both are built:

- `own_sight`: the officer goes when he sees it himself, and waits for no word.
  At Gaugamela the commanders of Alexander's second line had directions to wheel round and receive the enemy
  "if they should see their own comrades surrounded" (Arrian, *Anabasis* 3.12, Chinnock's translation).

- `signal`: he knows what to do, and waits for the general's signal.
  At Pharsalus Caesar showed the six cohorts of his fourth line beforehand what he wanted (*Civil War* 3.89),
  and gave them the signal when the enemy's horse came round his wing (3.93).
  Where orders travel by trumpet or flag, this one can go that way, because the men know already what it means.
  It says only "go", once: from then on the officer finds the foe with his own eyes
  (judging by what foot of the line he can see),
  and keeps to his general's other orders while he sees none.
  A unit of foot sees about 15 m, so a reserve posted far from the wing may hear the signal and see nobody.
  Any other new task still needs a rider.

Either way he goes to meet the foe who brought it about, and sees that foe off before he turns to another.
He gives him up once the foe flees, falls or leaves his sight, and goes back to what the general last ordered.
Where the general has left him to himself, he looks for the nearest foe as any other unit does.
No point on the field is named: he goes by which friend is in trouble and which foe he sees.
Beside and behind are judged from the way the officer himself faced behind the line as he was told,
whichever way a friend has since turned to meet a foe.
A line that has wheeled far from that front can therefore be misjudged.
Arrian's officers were to receive the attack; here they go to meet it,
since there is no order yet to turn and stand facing a foe.

`second_line.json` and `fourth_line.json` are the shipped examples.
Like every profile but `aggressive`, nothing in the game selects them yet.

The player tells his own units beforehand in another way: an order given to them waits for his signal
(`scripts/SignalOrders.gd`), as the Illyrians' did at Sellasia (Plutarch, *Philopoemen* 6).
The event there is his own judgement, and not one that the officer watches for.

### A plan made before the battle

The enemy's general can fight by a plan made for him before the first tick (`Battle.general_plan`)
instead of by a doctrine profile.
It is there for a model to plan by, as the next section describes.

- **What it settles** (`scripts/ModelPlan.gd`): what a doctrine settles, and no more.
  That is one of three plans, the part or the lines held back, when they go in, whether to pursue and to screen,
  and what the officers of the reserve are told beforehand.
  A plan with anything out of range or unknown in it is refused whole.

- **How it is carried out**: the plan becomes a doctrine,
  and the same general, subcommanders and unit leaders fight by it as by any other.
  They are not told where to stand.

- **The replay** holds the plan (`general_plan`), and playing it back fights by it and asks no model.

An army in one line holds back the last units in the order of battle,
so a plan says how many wait but not which.
An army drawn up in several lines holds back its rear lines (`scripts/ArmyInLines.gd`),
and its plan says how many lines go in from the start (`lines_first`) in place of a share.
The lines that wait go in one after another, each when the men in the fight lose heart.

### A model that plans before the battle

With the menu's "Claude plans his battle" on (`Settings.model_general`, off by default),
the enemy's general has a model make his plan.
The battle stands still before its first tick while he does, and the player can begin without waiting.

- **What he is told** (`scripts/GeneralsBrief.gd`): his own units, the foes his army can see as it forms up,
  and how the ground lies, in words such as "ahead and to your left".
  He gets no points on a map, and no foe that the fog of war hides from his army.
  He knows the whole ground beforehand, as a general who has had it scouted does,
  even where the player's own map is still dark.
  Claude Code's own opening words, which name the player's folder and system, are replaced by one line.
  Where orders travel by messenger, the built-in general knows only the foes he has had word of;
  this one is told of every foe his army sees at the start.

- **What he may answer**: a plan as above, and no more.

- **Who is asked** (`scripts/ModelGeneral.gd`): the player's own Claude Code, by its `claude` command.
  The game asks first how it is signed in, and goes on only when that is with a Claude subscription.
  A subscription used through a token (`CLAUDE_CODE_OAUTH_TOKEN`) is refused as well,
  since Claude Code does not tell it apart from a token that is paid by use.
  It also starts it without the environment variables that would make it use a pay-per-use key.
  The model gets no tools and none of the player's own plugins, hooks or notes.

- **When no plan comes**: the built-in general fights as always, and the player is told why.
  That covers a machine without Claude Code, a usage limit, a bad answer and a wait of over two minutes.

Three limits are known.
The game looks for `claude` in its own `PATH` and in `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin`,
so one installed anywhere else may not be found when the game is opened from the desktop.
It has not been tried on Windows, where it needs the installed `claude.exe` rather than npm's `claude.cmd`.
He says only that he means to go round the flank: which flank, with whom and onto what are the game's own choice.

### Orders flow down; suggestions flow up

The contract between levels, in both directions:

- **Down: directives.** Each level issues directives to the level directly
  below -- the general to subcommanders ("your group advances on the left"),
  subcommanders to unit leaders ("hold this line segment; support the unit on
  your right"). A directive states intent at the subordinate's scale and
  leaves execution to the subordinate. Only the **bottom** level actuates:
  unit leaders turn directives into real `Order`s on the unit's queue. Higher
  levels never write unit state and never place orders on a unit's queue
  directly -- a directive to a subordinate AI is data between commanders, not
  actuation.
- **Up: suggestions and requests.** A unit leader reports state and asks for
  what it can't do alone ("wavering, request relief", "cavalry on my flank");
  a subcommander requests reserves or reports its group's situation.
  Suggestions are advisory data -- the superior weighs them; nothing about a
  request compels the parent, and (per #498) no level controls a peer.
- **Local autonomy within intent.** A subordinate executes its directive by
  its own local decisions -- which maneuver, which target, which formation.
  This is the bottom-up pillar applied to command: the general's plan
  constrains, the unit leader's tactics decide.

- **Every boundary is two-way, the player's included.**
  Communication between any two command levels runs in both directions, and so does communication
  between an AI module and the player whenever the player directs one
  (a group delegated to a subcommander, or an order a unit's leader carries
  out).
  Whoever issued an order hears back about it: a subordinate that amends or
  refuses an order (a destination cut short of impassable terrain, a march
  with no way through, a maneuver that cannot start) reports what it was
  asked, what it will do instead, and why.
  A superior that receives a request can grant or deny it, and the
  subordinate learns which.
  The player is a superior like any other, so these reports reach the player
  in the HUD, attributed to the unit or commander that sent them.
  Tracked as #1712 (umbrella), with sighting reports in #1625 and
  order-outcome reports in #1711 (maintainer directive, 2026-10-04).
  As of 2026-10-05 the first order-outcome slice is in: a unit reports a
  move destination cut short of impassable terrain or the field edge, or
  refused so that it holds.
  A player-commanded unit's report shows in the HUD; an AI-commanded or
  delegated unit's report collects in `Battle.ai_report_inbox`, which no
  commander reads yet.
  Where orders travel, both go by rider (`WordToGeneral`); a delegated unit still
  tells its subcommander at once.
  Requests are answered as of 2026-12-30 (`scripts/CallsForHelp.gd`).
  An enemy officer whose men waver in a fight, with no fresh friend near enough to relieve him, asks his general,
  who sends a unit of the reserve or refuses, and he learns which.
  He asks again only after a refusal, once his men's morale has fallen by half.
  A player's officer asks the player in the HUD, and an order that sends him a friend is the grant.
  Commanders acting on reports, maneuver refusals, and coalescing a group's
  messages are tracked in #1732.

### Orders-only actuation -- no AI backdoors

The hard rule, restated as the design's first invariant: **every command
level acts on the game exclusively through the same `Order` objects, the same
queue, and the same apply path the player uses.** Concretely:

- A unit leader's decision becomes an `Order` (via the same constructors --
  `Order.new_attack`, `Order.new_move`, `Order.new_formation`, ...) applied
  through the single apply site (`Battle._apply_order_cmd` today; whatever
  the queue migration's final entry point is).
- Anything the AI can do, the player could do by hand with the same orders;
  anything the player can do, the AI does the same way. No AI-only order
  types with private semantics, no direct writes to `target_enemy`,
  `move_target`, formation fields, or any other unit state.
- The transcript therefore records AI intent for free: an AI-commanded unit's
  `current_order` is as legible as a player-commanded unit's, which is how
  every phase below gets verified.

**Replay handling: re-derive, don't record.** Player orders are recorded into
the replay stream (`Replay.record_order`) because they are outside the sim.
AI orders stay *inside* the sim, as today: playback re-runs the AI on the
same cadence and -- because the AI is deterministic (below) -- it reaches the
same decisions and issues the same orders. This keeps replay files small,
keeps the existing replay format unchanged, and makes determinism a tested
property rather than a hope (a replay diverges loudly if the AI ever stops
being pure). The one cost: the AI must never consume anything that isn't
serialized sim state -- which the perception interface enforces structurally.

## Perception: every decision reads a view, not the world

*(As designed.
In the shipped phases 1-4, this "perception view" is not a
formal interface type -- see "Implementation status" above.)*

Every AI decision, at every level, reads a **perception view** -- "what this
commander can currently see and know" -- never raw game state. This interface
was meant to exist from phase 1, day one, as the only door between AI code and
the battle.

**Requirement (owner decision): the AI honors fog of war.** When fog of war
lands for the AI side (#414's remaining scope -- see "Implementation status"
above: fog of war has landed for the player's rendering and targeting, but
the AI-side perception swap has not), the perception interface returns the
*fogged* view to AI commanders exactly as it does to the player -- same
visibility rules, same information, no omniscient fallback, no cheating.
The
first implementation of the interface was omniscient because, at the time
this was designed, fog of war did not exist yet; that omniscience is a
**placeholder implementation detail, not a design property**, and it
remains the omniscient placeholder today even though fog of war has since
landed for the player.
AI code written against the interface cannot tell the difference,
which is the point: phase 5 swaps the implementation and every commander at
every level starts fighting on partial information without a line of AI logic
changing.

A sketch of the shape -- **design, not implementation**; names and signatures
are illustrative and will be settled in phase 1:

```gdscript
# DESIGN SKETCH -- not implementation. The contract is the important part:
# AI code takes one of these as its only window onto the battle.
class_name CommanderView

## Units of `team` this commander can currently perceive. Omniscient
## implementation: all living units. Fogged implementation (phase 5):
## only units inside some friendly unit's perception.
func visible_units(team: int) -> Array

## Last known contact for a unit that has been seen before but is not
## visible now: position/facing/strength as of the tick it was last seen,
## plus that tick. Empty if never seen. (Only meaningful once fog of war
## exists; the omniscient implementation never needs it.)
func last_known(uid: int) -> Dictionary

## The commander's own command: always fully known, fog or no fog
## (a commander knows where its own units are and what state they're in).
func own_units() -> Array

## Reports and requests received from direct subordinates this decision
## tick -- the up-flowing half of the command contract.
func reports() -> Array
```

Two boundaries the sketch bakes in:

- **Own-command knowledge is exempt from fog.** A commander always knows its
  own units' positions and states -- fog of war governs knowledge of the
  *enemy* (and, once #414 defines it, possibly distant friendlies outside
  the command). The exact friendly-knowledge rule is #414's call; the
  interface just has to route whatever #414 decides.
  #414's design ([`docs/fog-of-war-design.md`](fog-of-war-design.md)) answers it: same-team units are always visible.
- **Suggestions ride the same interface.** What a subordinate reported is
  part of what a commander "knows", so it lives in the view too -- which
  means a fogged general can know about a flanking force *because a unit
  leader saw it and the report propagated*, which is exactly the historical
  texture the chain of command is for.

## Determinism rules

The battle AI is part of the deterministic sim, holding the same two
invariants as the orders-queue design (`docs/orders-queue-design.md`, "Two
invariants"). Concretely, every level of the chain obeys:

- **Tick cadence.** Decisions run on a fixed physics-tick cadence keyed off
  the existing `ai_period` (default 60 ticks -- once per second at
  `Replay.PHYSICS_TPS` 60), exactly like `_run_enemy_ai()` today. Different
  levels may use different (fixed, serialized) cadences or offsets -- a
  general deciding less often than a unit leader is fine, and staggering
  levels across ticks spreads the cost -- but never a frame-rate-, render-, or
  wall-clock-dependent one.
- **Seeded randomness only.** Any stochastic choice (doctrine-weighted plan
  selection, a tie-break) draws from the one seeded RNG the whole simulation
  uses -- `Replay.rng`, whose seed is set once per battle and which must never
  be reseeded or bypassed elsewhere (per `scripts/Replay.gd`'s own contract).
  Same battle seed → same rolls → same decisions.
- **Pure functions of serialized state.** A decision is a pure function of
  (perception view, doctrine data, seeded RNG state). The perception view is
  itself a pure function of serialized sim state -- including the fogged
  implementation, whose visibility computation must also be deterministic.
  No reading the camera, the UI, node iteration order, or anything else that
  can differ across runs or machines.
- **Replays re-derive AI decisions** (see "re-derive, don't record" above),
  so replay validity is a standing regression test of all of the above.

These rules are also what keep the **lockstep-multiplayer door open** (#290):
a deterministic, seed-driven AI runs identically on every peer, so AI-driven
units need no network traffic beyond what player orders already need.

## Doctrine profiles are data; LLMs stay offline

**Doctrine profiles** are the data that makes one army fight differently from
another -- per faction, per period (ties into #427, factions grouped by time
period). A profile carries, roughly:

- the **command structure** itself -- how many subcommander levels, group
  sizes, and the **rank names** per level (#502: a Marian-era Roman army has
  centurions; phase 4 surfaces these to the player);
- the general's **plan set and weights** -- which army plans this doctrine
  knows and favors, aggression/caution parameters, reserve-commitment
  thresholds;
- subcommander and unit-leader **tuning** -- how tightly lines are held, when
  a unit leader calls for relief, formation preferences against which
  threats.

The runtime that consumes these profiles is **deterministic classical AI** --
utility scoring and doctrine-table lookups, evaluated under the determinism
rules above. Nothing heavier is needed: the decisions are discrete, the
inputs are small, and legibility ("why did it do that" must be answerable
from the transcript plus the profile) is a feature.

**LLMs are offline authoring tools, never runtime dependencies.** This is the
design's answer to #387's "use modern AI models if feasible": feasible, but
at authoring time. An LLM can draft doctrine profiles (plausible plan weights
for a given historical army), command personalities, and period flavor (rank
names, report phrasings) -- a human reviews the output and it is committed as
plain data files the deterministic runtime reads like any other data. At
runtime there are no model calls, no network, no nondeterminism, no latency --
a battle behaves identically with the network cable pulled.

**There is one exception (maintainer decision, 2026-12-27, issue #2368).**
An optional general, off by default, asks a model for his plan once, before the battle starts:
see [A model that plans before the battle](#a-model-that-plans-before-the-battle).
No model is called while the battle runs.

## Phase plan

*(As designed.
See "Implementation status" above for which phases have
since shipped -- by 2026-09-19, four of the five below.)*
Design only, at
the time this was written -- no implementation had yet been dispatched by
this doc.
Each phase below is filed as its own tracking issue, linked
from #498 and from here.
Every phase holds the two standing invariants:
orders-only actuation, and determinism on replay.

### Phase 1 -- unit leaders replace `_run_enemy_ai` -- [#584](https://github.com/Lacaedemon/sparta/issues/584)

**Shipped.**
See "Implementation status" above.

**Scope.** Give every AI-controlled unit a unit leader that decides through
the perception interface (omniscient implementation) and acts only by issuing
real orders through the queue. Delete `Battle._run_enemy_ai()` and its direct
`target_enemy` write. First tactical repertoire: advance/attack (subsuming
today's nearest-enemy behavior), face a flank threat, form anti-cavalry
square when cavalry closes, call inter-unit relief when wavering (the core
of #385).

**Dependencies.**
Orders-queue phases 2-3
([#523](https://github.com/Lacaedemon/sparta/issues/523) /
[#524](https://github.com/Lacaedemon/sparta/issues/524), both closed as of
2026-09-19) -- unit leaders need orders that actually execute from the
queue, not the phase-1 mirror.

**Acceptance criteria.** `_run_enemy_ai()` is gone; every AI decision is
visible in the transcript as a queue order on an AI unit (`current_order`
reads ATTACK / MOVE / FORMATION / RELIEF with the right targets); a
fixed-seed battle replays to identical AI orders tick-for-tick; the existing
enemy behavior (idle enemies advance on the nearest player unit) is preserved
or deliberately improved, with the change described.

**Showcase demo (one clip).** Enemy infantry advances in line toward the
player; enemy spearmen form square as player cavalry closes on them; a unit
whose flank the player threatens turns to face the threat. Three legible
behaviors, none of which today's AI can do, all issued as visible orders.

### Phase 2 -- subcommanders: groups, line integrity, mutual support -- [#585](https://github.com/Lacaedemon/sparta/issues/585)

**Shipped.**
See "Implementation status" above.

**Scope.** Subcommander entities commanding unit groups: line-integrity
(aligned advance), mutual support (unengaged neighbor supports an engaged
unit), flank coverage (refuse or cover an open group flank). Directives down
to unit leaders; reports and requests up. Builds on the multi-unit maneuver
foundations (#369 friendly-target hook, #377 passage-of-lines relief, #378
reinforcement insertion, #379 echelon/oblique order) -- the subcommander is
the first *caller* with the standing job of coordinating those maneuvers.

**Dependencies.** Phase 1 (#584).

**Acceptance criteria.** A grouped enemy line advances as a line (no unit
races ahead unsupported); an engaged unit's neighbor moves to support it; a
group reacts to an exposed flank; all of it deterministic on replay and
legible in the transcript as unit-leader-issued orders.

### Phase 3 -- the general: doctrine, plans, reserves -- [#586](https://github.com/Lacaedemon/sparta/issues/586)

**Shipped.**
See "Implementation status" above.

**Scope.** The general and the doctrine-profile data format: army plan
selection from the profile's plan set, group assignment to subcommanders,
reserve commitment, rout exploitation. First doctrine profiles authored for
the existing roster (period flavor per #427's faction/period direction).

**Dependencies.** Phase 2 (#585).

**Acceptance criteria.** Two doctrine profiles produce visibly different army
behavior from the same battle seed; reserve commitment fires on legible
serialized-state conditions; profiles are data files a non-programmer could
edit; the full chain replays deterministically.

### Phase 4 -- player delegation -- [#587](https://github.com/Lacaedemon/sparta/issues/587)

**Shipped.**
See "Implementation status" above.

**Scope.** The player taps into the same system (#135): assign player unit
groups to AI subcommanders, give group-level directives as the general, take
manual control back at any time. Rank names and flavor surface from the
doctrine profile (#502 -- Roman officer ranks for a Roman-period army). A
manual player order to a delegated unit always wins over the subcommander's
directive (the player outranks the AI).

**Dependencies.** Phase 3 (#586) for doctrine-profile rank data; phase 2
machinery pointed at team 0.

**Acceptance criteria.** Delegation and un-delegation work mid-battle; a
delegated group's orders are structurally indistinguishable from hand-issued
ones in the transcript; period rank names render from the profile; a
delegated group in a replay behaves identically on re-run.

### Phase 5 -- perception honors fog of war -- [#588](https://github.com/Lacaedemon/sparta/issues/588)

**Shipped its team-wide half on 2026-09-22.** #588 was closed in error on
2026-09-02 and reopened on 2026-09-19 -- see "Implementation status" above
for why, and for what shipped.

**Scope.**
Swap the omniscient placeholder implementation of the perception interface
for the fogged view,
when fog of war (#414, battle side) lands.
Every command level reads the same fogged information the player gets.
**As shipped:** every level of one team's chain reads the SAME team-wide fogged view this AI tick
(`Battle._ai_perceptible_units`) --
the acceptance criteria below only need a team ever perceiving the enemy,
not which of its own units did.
**Deferred, per the original design's own sequencing
("team-wide fogged view first;
commander-scoped narrowing plus report propagation second,"
`docs/fog-of-war-design.md`):**
subordinate reports as the way information legitimately travels up the chain
(a general reacting to a flanking force *because a unit saw it*,
rather than because the team overall perceives it)
is [#1625](https://github.com/Lacaedemon/sparta/issues/1625);
AI reasoning over a stale `last_known` contact once it drops out of current perception
is [#1626](https://github.com/Lacaedemon/sparta/issues/1626).

**Dependencies.** Phase 1 (#584) for the interface; #414 for fog of war
itself. (Phases 2-4 don't gate this -- the swap covers whatever levels exist
when it lands.)

**Acceptance criteria.**
An explicit "AI honors fog of war" test:
an AI general cannot react to an unseen flanking force
until it enters some friendly unit's perception,
and reacts on the first decision tick after it does --
met, `test/unit/test_battle_ai_fog.gd`.
No AI code path reads unfogged state
(enforced by the interface being the only door) --
met for the four command scripts
(a grep-based regression test that also rejects a direct `get_nodes_in_group` call
and misuse of the `BattleRef` token --
not every possible untyped-Battle-instance access,
a known gap the test's own header records)
and, discovered and closed during review across three rounds so far,
for the independent per-unit paths that ran outside the command layer entirely
(`Unit._think()`'s and `Unit._support_tick`'s own not-yet-engaged targeting decisions, plus
far-tier attrition's own re-acquisition fallback) --
all now gated through `Battle.ai_team_perceives`,
whose caller list is enumerated (and kept current) in `Unit._enemy_is_perceived`'s own doc comment
rather than here,
to avoid this description drifting out of sync with the code again.
**Order guards are gated too:**
`OrderGuards.enemy_in_range` (backing `Order.Guard.ENEMY_IN_RANGE`)
counts only an enemy the unit's own side perceives,
or one already in melee contact with it,
through the same `Unit.fresh_pick_allowed` test every fresh target pick uses,
so a queued order's "enemy in range" wait condition cannot fire on a hidden enemy
and leak its position through the order's timing
([#1641](https://github.com/Lacaedemon/sparta/issues/1641)).
**A target already given:**
a unit sent against a target that has since slipped out of its side's sight
marches to where that target was last seen (`SoughtFoe`, `Battle.last_seen`).
It goes for him again once anyone on its side sees him, and halts if it comes there and sees nobody.
An officer with nothing in view and no word from his general reads that memory too (`LooksForFoes`):
for each foe his side has lost, the nearest such unit marches to where he was last seen.
A place found empty is not searched again until that foe is seen anew.
The general does not weigh remembered foes in his plan.
Determinism on replay is preserved with fog active --
met, `test_ai_decisions_replay_identically_with_fog_active`.

## Non-goals

- **Campaign AI.** #387's campaign half is a separate epic with its own
  future design; nothing here addresses strategic-map decisions.

- **LLM calls while a battle runs.**
  Ruled out above.
  The one exception agreed there is made before the battle starts.

- **Fog of war itself.** #414 owns visibility rules, rendering, and player
  UX; this design only consumes the resulting view through the perception
  interface.
- **Per-soldier AI.** The chain of command ends at the unit leader. Behavior
  below the unit -- individual soldier motion, slot ownership, per-soldier
  orders -- is #547's territory and unchanged here.
- **New order types.** The AI speaks the existing (and in-flight #516) order
  vocabulary. If a phase discovers a genuinely missing verb, that is an
  orders-queue change first, an AI change second.

## Open questions

- **Command-entity representation.** Nodes in the scene tree vs plain
  `RefCounted` objects owned by `Battle` -- settle in phase 1 (lean: plain
  objects; commanders need no transform, no rendering, no tree lifecycle).
- **Chain latency.** Should a directive crossing a command level incur a
  delay? Units already model `order_response_delay` per order; a per-level
  lag (messenger time) would add historical texture and make deep hierarchies
  meaningfully slower than flat ones -- but also complicates tuning. Defer to
  phase 2, default to no extra latency beyond the existing per-unit delay.
  *Since built, off by default:* `OrderCarriage` gives four ways an order can travel,
  and a fifth that uses each for what it suits.
  The enemy general's directives go out by rider or by word along the line (`HeldDirectives`).
  A player's delegated groups still hear their subcommander at once.
  Reports go back up by rider too (`WordToGeneral`): a unit's change to an order, and, under fog,
  the foes the enemy's units see, which their general plans on only once he has been told.
  What he then knows of a foe is still where the foe is now, not where he was reported (#1626).

- **Group assignment dynamics.** Are unit groups fixed at spawn from the
  doctrine profile, or can the general re-group mid-battle (e.g. fold a
  mauled group into a neighbor)? Phase 3 decides; start static.
- **Commander casualties.** Can a general or subcommander be killed, and
  what does that do to the chain (promotion from below, a morale shock, a
  command vacuum)? Rich flavor, not scoped in any phase here -- file when a
  phase wants it.
- **Difficulty knobs.** Player-facing difficulty should come from doctrine
  quality and doctrine parameters (a "poor commander" profile), never from
  letting the AI cheat perception or determinism. Named here so the cheap
  alternative stays off the table.

## Relationship to existing issues

- **#498** -- this doc is its design deliverable; phases
  [#584](https://github.com/Lacaedemon/sparta/issues/584)-[#588](https://github.com/Lacaedemon/sparta/issues/588)
  are its tracked sub-issues. The epic stays open through implementation.
- **#387** -- the battle half of "build battle and campaign AI"; the "modern
  AI models" question is answered by the offline-LLM stance above. Campaign
  AI remains for a later epic.
- **#385** -- its core ("disciplined units use the implemented professional
  battlefield maneuvers to execute orders") lands in phase 1's unit leaders;
  its click-count pace-gesture system is separate player-input UX.
- **#523 / #524** -- orders-queue phases 2-3, the gate for phase 1.
- **#369 / #377 / #378 / #379** -- the multi-unit maneuver foundations phase
  2's subcommanders coordinate.
- **#427** -- factions by time period; doctrine profiles (phase 3) are the AI
  side of that data.
- **#135 / #502** -- player delegation and period rank names, phase 4.
- **#414** -- fog of war; phase 5 (team-wide half shipped -- see
  "Implementation status" above) integrates it through the perception
  interface, with the AI honoring it by requirement.
  Its design lives in
  [`docs/fog-of-war-design.md`](fog-of-war-design.md), which settles the
  friendly-knowledge rule this document leaves open above (same-team units
  are always visible to their own side) and whose battle-side visibility
  and rendering phases have shipped alongside the AI-consumption phase this
  document's phase 5 now partly ships too -- commander-scoped narrowing and
  report propagation remain, tracked as
  [#1625](https://github.com/Lacaedemon/sparta/issues/1625).

- **#290** -- lockstep multiplayer; the determinism rules keep that door open.
- **#516** (`docs/orders-queue-design.md`) -- the actuation layer this whole
  design speaks through; its two invariants are inherited here.
- **#550** (`docs/large-scale-simulation-design.md`) -- a far-tier formation
  still receives queue orders at unit granularity, so the chain of command
  works unchanged across simulation tiers.
