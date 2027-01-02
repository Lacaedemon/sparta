# Sparta -- Project Plan & Handoff

> Self-contained record so any new session (cloud or local) can continue without prior chat context.
> Last edited -- see this file's git history (`git log -- PLAN.md`) rather than a hand-maintained date, which drifts.

## Vision
A game fusing **dynastic grand-strategy** campaign mechanics with **real-time
tactical battles**. Built solo by a developer **new to gamedev**, so the strategy is a
**vertical slice**: build the hardest/most-differentiating piece (a battle) first, get it playable,
then grow outward.

## Locked decisions
- **Engine:** Godot **4.7.x Standard build** (GDScript, *not* the C#/.NET build).
- **Battles:** 2D top-down today; a conversion to a Total War-style **3D battle
  view** is planned (#69) -- the deterministic sim stays planar and only the
  presentation/camera/input shell changes. See `docs/3d-conversion-design.md`
  for the architecture, the Godot-vs-Unity assessment (staying on Godot), and
  the phased roadmap. The campaign map stays 2D.
- **Art:** **CC0 only** -- Kenney, OpenGameArt (Toen's Medieval Strategy pack). See `ASSETS.md`.
  - ⚠️ **Not** commercial-game mod assets -- they are copyrighted, not public domain.
- **Commercial Total War engines:** stay on Godot. REX/M2EX (and any leaked CA
  source or patched RTW/M2TW executable) are design-only; do not reconstruct,
  disassemble, or vendor them. See [`docs/related-games.md`](docs/related-games.md).

- **First milestone:** one self-contained tactical battle, with no campaign map.
  Held, and now discharged: the battle shipped first and the campaign map followed.
  Kept because it records the sequencing decision.
  The present state is in "Current status".

- **Performance target (#549, hardware floor revised with #69):** **60fps at a representative
  large-battle scale** (several hundred soldiers across multiple regiments, actively engaged
  in melee and ranged combat -- the biggest battle the game is expected to support), on named
  reference hardware: the **developer's PC with a discrete GPU** (currently an NVIDIA RTX
  3060 Ti). A **discrete GPU is a hardware requirement**: the 2022 MacBook Air (Apple M2)
  was dropped as a reference machine when the 3D conversion was planned, and integrated-GPU
  hardware (Apple silicon included) is no longer a supported performance target. This is the
  standing budget
  future per-entity-granularity decisions (per-soldier speed, weapon/shield objects,
  individual slot orders -- see the bottom-up-emergence direction below) get measured against,
  not a guess. GitHub Actions CI runners are not this hardware, so CI can only run a
  *relative* regression check (did a PR measurably slow the sim down on the runner, not "is it
  fast enough"); the real target is checked by hand on the reference hardware. See
  `tools/benchmark/README.md` for the reference large-battle scenario, the benchmark runner,
  and both checks.

## Design pillars
1. **Collision is core -- treat it as a first-class system, not polish.** In a large-scale tactical
   battle, where bodies are on the field *is* the game: units must physically occupy space,
   press against each other, hold formation, and be blocked by friend and foe. Flanking, screening
   spearmen, cavalry charges, and chokepoints are only meaningful if units cannot pass through or
   stack on one another. Every movement/combat feature is designed around this constraint, and
   collision correctness/perf takes priority over new feature breadth.
   - **Current state:** soft separation in `Unit.gd` → `_separate()` -- each frame a unit pushes
     out of any overlapping unit (live or routing) by half the overlap (neighbor corrects the rest),
     using a **per-type** center-to-center floor (cavalry wider than infantry) rather than a shared
     `RADIUS`. It is intentionally *soft* so regiments still press into melee contact (attack reach >
     separation floor) instead of bouncing apart -- except against a spearman screen, where `_separate()`
     → `_push_share()` gives cavalry the full correction so it can't ride through the line. Neighbor
     lookups run on the `SpatialHash` grid rather than an O(n²) scan. All five roadmap items below
     have landed.
   - **Individual-soldier layer (#164, phases 1-3 landed):** alongside the regiment circle, soldiers
     exist as simulated bodies (`_sim_soldier_pos`), seeded from formation slots, separated
     per-soldier across regiments (engaged front ranks, on a `SoldierSpatialHash`), and **rendered
     at those positions** so the on-screen soldiers reflect the collision -- behind
     `Unit.INDIVIDUAL_COLLISION` (on) and **non-authoritative** for the sim (combat/movement still use
     the regiment circle). Next: phase 4 makes combat per-soldier (the first gameplay change), then
     phase 5 retires the circle. See `docs/individual-collision-design.md`.
   - **Roadmap (in priority order):**
     1. ✅ No-stack soft separation between live units.
     2. ✅ Per-type footprint (cavalry wider than infantry) so charges and screens read correctly.
        Landed as the per-type separation radii (`SEPARATION_RADIUS_INFANTRY`/`_SPEARMEN`/`_CAVALRY`)
        in `Unit.gd`.
     3. ✅ Formation cohesion: a regiment holds a block/line shape while moving, not a blob. Landed as
        the block/line slot geometry in `UnitFormation.gd`.
     4. ✅ Hard blocking interactions: spearmen screen and physically stop cavalry passage; lines
        form chokepoints. This is where collision and the rock-paper-scissors design meet. Landed as
        the asymmetric push-share in `Unit.gd` → `_push_share()`: a spearman takes none of the
        separation correction against cavalry, so the horse can't push through.
     5. ✅ Scale: replace the O(n²) neighbor scan with a spatial grid (and/or move to Godot
        `CharacterBody2D`/`move_and_slide`) before unit counts grow past a few dozen. Landed as
        `SpatialHash.gd`/`SoldierSpatialHash.gd`; see `docs/individual-collision-design.md` for the
        full individual-collision design.
2. **Bottom-up emergence over top-down heuristics.** As we move away from control-theory/springs/
   heuristics, we add more realistic behaviors at each organizational level -- soldier, file/rank,
   unit/regiment, army -- and let system-level phenomena (formation shape, morale/routing,
   rank-closing, combat outcomes) *emerge* from the aggregate interaction of those local rules,
   rather than approximating the desired system-level outcome directly with a top-down formula or
   magic-number lookup. We're building the game model bottom-up, not top-down.
   - **Soldier body motion (#448/#497, merged):** replaced a damped spring/control-theory heuristic
     (stiffness/damping constants steering each body toward a target slot) with bounded-force
     "arrive" physics per soldier. The block looking solid is now a side effect of every body
     independently obeying real kinematics, not a shared control law.
   - **Combat resolution (#535, design, in flight):** replacing abstract combat-multiplier
     heuristics (`flank_multiplier()`, `charge_multiplier()` as magic-number lookups) with concrete
     per-soldier `Weapon`/`Shield` objects whose properties (reach, defense) directly drive outcomes.
   - **Formation shape (#530, in flight as PR #534):** replacing "formation = a combat-multiplier
     flag" with real soldier-by-soldier geometric restructuring -- a square is actually square, a
     shield wall is actually tighter -- so the formation's tactical effect emerges from its real
     geometry, not an abstracted flag.
   - **Slot ownership and reshaping (#547, design, just filed):** replacing the block-level
     "recompute the whole formation and reassign soldiers by array index" heuristic (the source of
     #541's identity-swap bug) with individual soldiers receiving explicit orders -- one-shot
     reshaping instructions plus bounded standing orders like "advance if your file-mate dies" --
     from their unit commander. Formation-level behavior (rank-closing, reshaping) emerges from
     individually-ordered soldiers, not a centralized recompute.
   - **Square as sub-unit folding (#1161, design in `docs/square-formation-design.md`):**
     the same principle applied to drill --- a square should form by its *existing* files
     folding onto four faces as a genuine hollow shell, with footprint emerging from the
     fold, rather than re-filing every man onto a solid `ceil(sqrt(n))` grid. Subsumes the
     recurring array-index identity-swap bug family (#541/#668/#802/#1146) by making "a man
     crossed his own formation" structurally unrepresentable. Ships independently of #547,
     which only the optional last phase uses.
   - **Per-type subunit structure (#1218, design in `docs/subunit-structure-design.md`):**
     a unit type declares the subunit it is organised into, instead of every type getting a
     file count derived from its roster size by `ceil(sqrt(n * 1.7))`.
     The sources put the four types on genuinely different footings --- a file of declared
     size for the phalanx,
     a lateral left/right century for Roman-style infantry, a ten-man group inside a
     selectable wedge/rhomboid/square for cavalry, and no attested structure at all for
     light troops.
     Separates *type* structure (doctrine) from *formation* structure (the square's four
     faces), and re-expresses unit-level reforms as subunit-level operations, the way
     `reversed_ranks_within_files` already does for the countermarch reform.
   - **Rout/discipline (#529, in flight as PR #533):** stays at the current unit-level morale-scalar
     architecture for now -- a candidate for later, not scoped now. Individual soldier morale/fear
     (nearby casualties, whether neighbors are routing, commander proximity) aggregating into
     unit-level rout/rally is the natural next step in this direction, but nothing is decided or
     in progress on it yet.
   - **Going forward:** when a system-level behavior needs modeling -- or an existing one needs
     revisiting -- prefer defining realistic local rules at the right organizational level (soldier /
     file/rank / unit / army) and letting the system-level outcome emerge, over directly encoding
     the system-level outcome as a heuristic/formula/multiplier at the top. Weigh this against the
     standing performance constraint: per-entity realism must stay array-based/SoA at the
     soldier-count scale this game targets. The #497/#535 resolution is the general pattern --
     concrete shared `Type` objects plus per-soldier array state, not per-soldier heap-allocated
     objects -- so bottom-up realism doesn't cost bottom-up performance.
3. **Compositionality -- small units that combine, not monoliths.** We build lots of small,
   focused, single-responsibility units -- functions, classes, order primitives, behaviors -- and
   combine them into larger structures, rather than building large monolithic units that directly
   encode complex behavior wholesale. A big capability should be assembled from small composable
   pieces, not authored as one big piece.
   - **Order composability (#516, design merged as `docs/orders-queue-design.md` via PR #527):**
     the unified orders-queue model is explicitly composable via two disciplined mechanisms --
     intra-order **phasing** (a single order like move-to-rear carries internal phases: turn-in-place
     then march) and macro **expansion** (a higher-level command expands into a flat sequence of
     primitive orders) -- and explicitly rejects a deep nested order-tree/behavior-tree in favor of
     this flat composition, for both legibility and determinism.
     **Superseded (#822, design in `docs/atomic-order-decomposition-design.md`):** this flat-only
     position is being revisited in favor of a genuinely nested order tree, for the conceptual-chunking
     legibility a flat queue can't provide to either a player or the battle AI.
   - **Individual-soldier orders (#547, design, just filed):** replacing block-level monolithic
     layout recomputation with small, individually-addressed per-soldier orders (one-shot reshaping
     instructions, bounded standing orders) that compose into unit-level and formation-level
     emergent behavior -- a direct instance of both this pillar and pillar 2 (bottom-up emergence) at
     once; the two pillars reinforce each other here.
   - **Reform as a separate composable phase, not baked into conversio (#552, just scoped):** the
     about-face (`conversio`) primitive stays narrow and single-purpose; a "reform to fill the new
     front rank" step is a separate phase that composite orders combine alongside `conversio`
     (before or after a march phase, depending on order intent) rather than logic bolted onto the
     `conversio` primitive itself -- a concrete example of keeping primitives small and composing
     them, rather than growing one primitive to do more.
   - **Weapon/Shield as small composable objects (#535, design, in flight):** concrete, focused
     `Weapon`/`Shield` type objects (each responsible for its own reach/defense/behavior) referenced
     by soldiers, rather than a single monolithic combat-multiplier lookup table encoding every
     equipment interaction directly.
   - **Going forward:** when designing a new system or extending an existing one, prefer decomposing
     into several small, focused, independently-testable units (a pure function, a narrow class, an
     order primitive) that compose via a clear, disciplined composition mechanism -- phasing,
     macro-expansion, references/ids -- over building one large unit that directly encodes the whole
     behavior wholesale. Avoid deep inheritance trees and sprawling god-objects/god-functions; those
     are monoliths by another name. This pillar and pillar 2 (bottom-up emergence) are complementary,
     not identical: bottom-up emergence is about *where* behavior should live (the right
     organizational level, letting system behavior emerge from local rules), while compositionality
     is about *how* units at any level should be structured (small and combinable, not monolithic).
     #547 is the clearest example of both principles operating together.

## Prioritized roadmap (synced with GitHub issues)
Tracked as issues on `Lacaedemon/sparta` with `P0`-`P3` labels (a GitHub Project board groups them).
Order reflects dependencies -- validate the foundation, then build the collision pillar, then the
features that depend on it, then independent polish.

An epic (a design doc, a multi-phase cluster like the campaign layer, a survey issue) carries its
concrete follow-up work as GitHub **sub-issues** rather than as a plain-text checklist in its body --
link each phase/spike/follow-up issue to its epic with the sub-issues panel (or
`POST /repos/{owner}/{repo}/issues/{issue_number}/sub_issues`, with the epic as `{issue_number}`
and the child's numeric id as the `sub_issue_id` body field) as soon as it's filed, so the tracker itself
shows which issues belong to which epic instead of relying on prose that can drift.

- **P0 -- Foundation (do first):**
  - #12 M1 first run & verification in Godot -- done in practice:
    CI imports the project and runs the GUT suite in the engine on every PR, and gameplay PRs record a demo.

  - #13 Spacebar active pause -- shipped (`HUD.gd` → `_toggle_pause()`).
- **P1 -- Collision pillar (core, in dependency order):**
  - #6 Per-type footprint (`_separate()` now uses per-type separation radii instead of the shared `RADIUS`). (shipped)
  - #10 NavigationAgent2D pathfinding (decide path-vs-collision split here). (shipped)
  - #9 Scale beyond O(n²) -- pairs with #10. (shipped)
  - #7 Formation cohesion (depends on #6). (shipped)
  - #8 Hard blocking: spears stop cavalry (depends on solid collision + formations). (shipped)
- **P2 -- Features on the shared "collision-exemption" primitive (build it once in #5, reuse):**
  - #5 Friendly pass-through (simplest; establishes the primitive) -- shipped.
  - #4 Line relief (adds fatigue stat + handoff) -- shipped.
  - #3 Unit merging (stat blending + "strangers" debuff) -- shipped.
- **P3 -- Independent polish:**
  - #11 Richer selection (double-click type-select, control groups) -- shipped.

Everything in this original roadmap has landed.
Current priorities live in the open `P0`-`P3` issues, not in this list.

## Current status -- both layers playable and joined
The tactical battle (M1) is shipped and under continuous development.
The campaign map (M2) and the campaign-to-battle hand-off (M3) have landed as playable slices.
"Milestones" covers what each one includes and what remains.
Tagged releases start at `v0.1.0` (`git tag` lists them).

This section used to describe the first scaffold (five scripts, never run in the engine).
That description is kept only in git history (`git log -- PLAN.md`), because it no longer matches the code.

### Where the current picture lives
This file records vision, locked decisions, and design pillars.
It does not try to mirror the code, which moves faster than a hand-kept inventory can.

- **Layout and how to run:** `README.md` ("Project layout", "Run it").
- **Architecture, simulation tiers, determinism:** `website/architecture.qmd`.
- **Combat model:** `docs/combat-model.md`.
- **Per-feature designs:** the `*-design.md` files under `docs/`.
- **Replays:** `REPLAY.md`.
- **Open work:** the `P0`-`P3` issues on `Lacaedemon/sparta`.

### Standing deviation from a scene-heavy design
UI is built in code (for example `HUD.gd`) instead of separate `.tscn` files,
and units are instantiated in code (`Unit.new()` in `Battle.gd`) instead of from a `Unit.tscn`.
Fewer scene files means fewer files to corrupt and cleaner diffs.

## Verification
The engine checks every change, so a new session verifies with the same commands CI runs:

1. Install Godot 4.7.x Standard (`AGENTS.md` has a one-line headless install).
2. Run `tools/check.sh` for import validation, the GUT suite, and the doc checks.
   The full suite takes several minutes; it is not hung.

3. For a change under `scripts/`, add `patch_coverage` to the same invocation (see `CLAUDE.md`).
4. To see the game without a display, record a demo (see `demos/README.md`).

To play it, open the folder in Godot and press **F5**.
The main menu launches a battle, a custom battle, or a campaign.

## Added since scaffold
- **Reproducible replays** (`scripts/Replay.gd`): deterministic sim + order log
  (a genre-standard approach). Every battle auto-records to `user://replays/`; "Watch
  Replay" re-runs it. Made the sim deterministic (single seeded RNG via
  `Replay.rng`; AI + orders on the fixed physics tick). Verified end-to-end:
  a recorded battle replays bit-identically tick-for-tick. See `REPLAY.md`.

## Milestones
- **M1 polish (optional, after first run is fun):**
  - Swap token `_draw()` for real CC0 `Sprite2D` art (see README "Swapping placeholder art").
  - Stretch: render each regiment as an NxM block of soldier sprites that thins with casualties
    (the true massed-formation look); unit facing arrows; pre-battle deployment phase.
- **M2 -- dynastic campaign map:** clickable provinces, characters/realms, turn-based
  diplomacy & war. Battles **auto-resolved** at first (no tactical layer yet).
  - **Thin slice landed (#70):** a Gallic War map (`scenes/Campaign.tscn`) -- Rome vs
    the Gallic tribes (plus the neutral Germanic tribes, see #123) over clickable
    polygon provinces. Turn-based: move/attack an army into an adjacent province,
    auto-resolved combat, a greedy enemy AI, and a conquest victory. Reached from a new
    `scenes/MainMenu.tscn` (now the main scene) that also launches the M1 battle. Logic
    lives in `scripts/campaign/` with the rules (`CampaignState.gd`) unit-tested
    headlessly.
  - **Maps are data-driven (#125):** campaigns load from JSON under `data/campaigns/`
    via `CampaignLoader.gd`; the menu lists them from `Campaigns.gd`. Adding a
    campaign is a JSON file + one registry row.
  - **Diplomacy (#123):** `CampaignState` tracks per-faction war/peace stances and
    gates province entry on being at war (you can only enter/attack a faction you're at
    war with). The Gallic War now ships a **neutral third faction** (the Germanic
    tribes, at peace with both belligerents -- declared via the map's optional `peace`
    list) that the player can court (stay at peace, avoid a second front) or conquer
    (declare war). The HUD has a **diplomacy panel** to declare war / sue for peace per
    faction and surfaces current stances; the AI only attacks factions it's at war with.
    Total-conquest victory is unchanged, so finishing the war means eventually dealing
    with the neutral too.

  - **The ground of a province (#604):** a province may declare its `country` (woods, marsh, hills, open),
    and a battle there is fought on such ground (`Country`, `data/countries.json`).
    A river between two provinces is fought for at its fords (`BorderRiver`, `data/border_rivers.json`).

  - **Auto-resolve by composition (#604):** a battle settled on the map is fought regiment
    against regiment (`CampaignQuickBattle`), by figures measured from battles that were played out.

  - **Faction rosters, first slice (#604, #427):** a faction of a campaign may name the types of
    regiment it raises (`roster` in its map file).
    The Gallic War does so for Rome, the Gauls and the Germans.

  - **Diplomacy follow-ups landed (#138, #139, #140):** suing for peace can carry a
    **truce** (a set number of turns during which war can't be re-declared; the HUD
    greys the toggle out and counts the turns down, and a map's `peace` entries take an
    optional third truce-length element). The AI now has **diplomatic agency** -- on its
    turn it sues for peace with its strongest enemy when overextended and outmatched, and
    declares war on a weak bordering neighbour it clearly outweighs (deterministic, no
    RNG; truces respected). A second campaign, **The Four Kingdoms**, ships a balanced
    four-faction map to exercise multi-sided war. Characters/dynasty (#124) and the saga
    layer (#126) remain follow-ups.
- **M3 -- Integration:** an army battle on the campaign map launches into the M1 battle scene
  and returns a result (winner, casualties) to the campaign. This is where the two genres meet;
  the battle scene was kept self-contained specifically to make this hand-off clean.
  - **Hand-off landed (#122):** a player attack on a **defended** enemy province now
    launches `scenes/Battle.tscn` instead of auto-resolving.
    Each side deploys the
    regiments of its campaign army as they are (`CampaignArmy`), and on the battle's end
    what is left of each regiment (`CampaignRoll`) goes back to the campaign via
    `CampaignState.resolve_attack` -- the same state transition auto-resolve uses, so the
    two converge.
    The campaign state is snapshotted across the one-way scene
    swap (`CampaignState.snapshot`/`restore`, held in the `CampaignBattle` static) and the
    battle's end screen gains a **Return to Campaign** button. Auto-resolve stays available
    as a HUD **"quick resolve"** toggle, and **AI attacks always auto-resolve** (no nested
    scene changes during the enemy turn). Remaining: launching battles for AI-vs-AI or
    AI-vs-player clashes, and armies raised from province/unit data.

## Feature backlog (original design notes -- all three have shipped)
Unit merging (#3), line relief with fatigue (#4), and friendly pass-through (#5) below have all landed.
The notes are kept as the record of the design intent and open questions at the time.
Their "code touch-points" predate the split of `Unit.gd` into helpers such as `UnitCombat.gd`, `UnitRelief.gd`, and `UnitMorale.gd`.

- **Unit merging -- combine two units into one.** Player can merge two friendly units into a single
  regiment. Two intended uses:
  1. **Consolidation:** fold depleted units together after casualties so a thinned line becomes one
     viable regiment instead of several near-broken ones.
  2. **Formation locking:** deliberately bind units into a single wider, coordinated block that
     moves and fights as one (ties directly into the collision/formation pillar -- a merged unit has
     a larger footprint and held shape).
  - **"Strangers" debuff:** merging forces soldiers from different regiments together, so the result
    starts with a penalty (e.g. reduced morale and/or attack/cohesion) representing unfamiliarity.
    Lean toward a *temporary* debuff that decays over time as the merged unit "gels," rather than a
    permanent tax -- keeps merging worthwhile without making it free.
  - **Open design questions (decide when scheduled):**
    - Merged `max_soldiers` = sum, or capped at a regiment ceiling (excess lost/disbanded)?
    - Restrictions: same team only? same/compatible unit types only (can cavalry merge into
      infantry)? proximity required (must be adjacent)?
    - Reversible? Can a merged unit later split back into sub-units?
    - Stat blending: average attack/defense, weight by soldier count, or take the stronger?
    - Debuff shape: flat % for N seconds, or a "cohesion" stat that ramps from low to full.
  - **Code touch-points (current architecture):** `Unit.gd` (new merge method; `soldiers`/
    `max_soldiers`/`morale` blending; a cohesion/debuff timer alongside the existing state machine),
    `SelectionManager.gd` (a merge order/input), and the collision footprint (`RADIUS` in `_separate()`)
    for the wider merged body.

- **Line relief -- cycle tired units out of combat.** A fresh unit can "relieve" an already-engaged
  friendly: the fresh unit moves into the front-line slot while the tired one peels back to the rear,
  letting the player rotate exhausted regiments out and rest them.
  - **Requires a new fatigue/stamina stat** (does not exist yet): accumulates while `FIGHTING`
    (faster when taking casualties), recovers while idle/out of contact. Fatigue should bite into
    combat performance (attack/defense/morale) so relief is a real tactical lever, not flavor.
  - **Smooth swap mechanism (the hard part):** choreograph the exchange so it reads well and isn't
    exploitable --
    - The relieving unit advances into the slot *as* the relieved unit withdraws; ideally the fresh
      unit arrives/screens before the tired one fully disengages so the enemy doesn't get a free
      gap to pour through.
    - The two units must **pass through each other** during the maneuver -- directly exercises the
      collision pillar. Plan: temporarily exempt the swapping pair from mutual `_separate()` (and/or
      lane them past each other) until the swap completes, then re-enable.
    - Define the window: brief protected/"relieving" state vs. fully simulated handoff with risk.
  - **Open design questions:** relief only with adjacent/behind friendlies? same type only, or any?
    can a routing/near-broken unit be relieved (rescue) or only steady ones? does the incoming unit
    inherit the target enemy automatically? cooldown to prevent infinite fresh-unit churn?
  - **Code touch-points:** `Unit.gd` (fatigue stat + recovery; a `RELIEVING`/handoff sub-state in the
    state machine; per-pair collision exemption in `_separate()`), `SelectionManager.gd` (a relieve
    order targeting an engaged friendly), and AI in `Battle.gd` (so the enemy also rotates lines).

- **Move-through friendly units -- coordinated pass-through.** Let one unit move *through* an idle
  friendly unit smoothly (ranks interleave / the idle unit parts and reforms) instead of colliding,
  shoving, or detouring around it. Ref: https://www.youtube.com/shorts/7VTVNe_C5No
  - Shares the **collision-exemption** mechanism with line relief: while a unit is passing through a
    designated friendly, suspend mutual `_separate()` between them (and/or lane them) so they
    interpenetrate cleanly, then re-enable once clear. The idle unit may shuffle aside and reform to
    sell the effect.
  - Distinct from line relief: here the mover keeps going (transit), it doesn't take over the
    friendly's slot. Relief, merging, and pass-through should likely share one underlying
    "soft-pass / collision-exemption" primitive.
  - **Open design questions:** automatic (any friendly in the path yields) vs. an explicit order?
    only through *idle* friendlies, or moving ones too? does an enemy nearby cancel the courtesy?
    how wide a corridor does the idle unit open?
  - **Code touch-points:** `Unit.gd` (`_separate()` per-pair exemption; a transit/pass-through
    flag), movement/path logic, and `SelectionManager.gd` if an explicit order is chosen.

## Pointers
- Tune unit stats / loadout in `Battle.gd` → `_spawn_line()` array.
- Collision spacing / soft-resolve logic in `Unit.gd` → `_separate()` (center-to-center floor =
  `RADIUS + other.RADIUS`). Tune spawn gaps via `spacing` in `Battle.gd` → `_spawn_line()`.
- Tune movement pace in `Battle.gd` → `SPEED_SCALE` constant (lower = slower).
- Combat math in `UnitCombat.gd` → `strike()` / `take_casualties()` / `flank_multiplier()`.
- Active pause: `HUD.gd` → `_toggle_pause()` (Space); selection/camera stay live via `PROCESS_MODE_ALWAYS`.
- Enemy AI in `Battle.gd` → `_run_enemy_ai()`, which layers `General.gd` (army plan), `Subcommander.gd` (groups),
  and `UnitLeader.gd` (per-unit orders).
  The original spec is `docs/battle-ai-design.md`, a design record written before the work.
  Treat its own status line as unreliable until #1611 resolves.
  Read the scripts for current behaviour.
