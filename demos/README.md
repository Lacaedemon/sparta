# Gameplay demos in PRs

**Every PR needs a fresh demo** so reviewers can *see* the change, not just read the diff.
[`.github/workflows/demo-video.yml`](../.github/workflows/demo-video.yml) plays a
replay or scripted-input scenario back headlessly (Godot Movie Maker → ffmpeg)
and upserts it into the PR **description** as an inline GIF that **plays once**
(it freezes on the final frame instead of looping) --
plus a link to an **MP4 with sound** (the GIF is silent; see [Sound](#sound) below).
It lives in the description (not a comment)
so it stays visible at the top of the PR page no matter how long the review thread grows;
a compact **state transcript** (when one dumps) still posts as its own comment --
see [CI posts the transcript automatically](#ci-posts-the-transcript-automatically).
An inline GIF is used rather than a poster-linked MP4
because GitHub's blob-view video player doesn't work on the mobile site or app,
while a GIF renders inline everywhere.

CI can't infer what a diff changed,
so to make the clip *demonstrate your change* you **declare what to show**:
commit a small **manifest** (`demos/demo.<slug>.json`)
pointing at a **freshly authored scripted input** (`demos/inputs/*.json`) that exercises it.
Every PR must include a fresh demo
rather than relying on generic showcases or copying stale scenarios without tailoring.

## The contract

Add a manifest on your PR branch, named **`demos/demo.<slug>.json`** -- `<slug>`
is your issue or PR number (e.g. `demos/demo.371.json`). Each PR's manifest gets
its own unique filename, so two PRs in flight never conflict editing the same
file.
A PR that brings no manifest fails the "Demo video" check
(see [Which manifest CI picks](#which-manifest-ci-picks)):

```json
{
  "replay": "demos/showcase.json",
  "caption": "What this PR changes and what to watch for in the clip.",
  "fixed_fps": 30,
  "max_frames": 300,
  "fps": 12,
  "width": 640
}
```

| Field | Required | Meaning |
| --- | --- | --- |
| `input` | preferred | Repo-relative path to a **scripted-input** demo (`demos/inputs/*.json`) -- **no `res://` prefix**. Recorded live through the real controls. The standard way to author a demo; see [Scripted-input demos](#scripted-input-demos). Wins over `replay` when both are present. |
| `replay` | alt | Repo-relative path to a saved replay JSON to play back -- **no `res://` prefix**. The older path; prefer `input`. See [Getting a replay](#getting-a-replay-that-shows-your-change). |
| `caption` | recommended | Explains the change; shown above the GIF. |
| `fixed_fps` | no (30) | Sim/record framerate Movie Maker runs at. |
| `max_frames` | no (300) | Recording length in frames (`300 / fixed_fps` ≈ seconds). |
| `fps` | no (12) | Output GIF framerate. |
| `width` | no (640) | Output GIF width in px (height auto). |
| `skip` | no (false) | Set `true` when the change **can't** be shown by a recorded battle (a paused-overlay interaction, an editor-only tool, a non-visual refactor). CI then records nothing and posts a short note instead of an unrelated clip. See [No clip applies](#no-clip-applies). |
| `reason` | no | Used only with `skip` -- the explanation shown in the note (falls back to `caption`). |

`demo.example.json` is a copy-paste starting point -- copy it to
`demos/demo.<slug>.json`.
Any **other** keys are
ignored by the workflow (its `jq` only reads the fields above), so a leading
`"_comment"` note -- as used in `demo.example.json` itself -- is safe to include.

### Which manifest CI picks

CI's "Resolve demo source" step
([`tools/ci/find-demo-manifest.sh`](../tools/ci/find-demo-manifest.sh))
uses the `demos/demo.<slug>.json` that your PR adds or modifies,
compared with the base branch.
There is nothing to fall back on:
an older manifest or a generic battle would describe some other change under your PR's name.
The check fails when:

- the PR adds or modifies no manifest,

- the manifest names neither `input` nor `replay` at its top level
  and is not a `"skip": true` with a `reason`, or

- the clip it names does not exist.

If your PR touches more than one manifest, CI warns.
It picks one the PR added before one it only modified,
then the first alphabetically, so stick to one new manifest per PR.

## Scripted-input demos

**The standard way to author a demo.** Instead of a recorded or hand-authored
replay, write a deterministic **input script** -- a list of mouse clicks/drags and
keystrokes stamped with the physics tick they fire on. The recorder
(`tools/demo/DemoInputRecorder.gd`) drives a live battle by injecting those as real
`InputEvent`s through the same `SelectionManager` code a player's mouse drives, while
Movie Maker records. So the clip is produced by the actual controls (a demo doubles
as an input smoke test), and the script is editable text you can tune without replaying
the game.

Point your `demos/demo.<slug>.json` at it with the `input` field, and put the
script under `demos/inputs/`:

```json
{
  "seed": "12345",
  "camera": [ { "tick": 0, "x": 510.0, "y": 380.0, "zoom": 1.9 } ],
  "steps": [
    { "tick": 8,  "click": [500, 300] },
    { "tick": 24, "rmb_drag": { "from": [620, 460], "to": [385, 460] } }
  ]
}
```

- `seed` -- the battle seed (string). Use `"12345"` for the documented standard 5v5
  layout (the unit table below); spawn **positions** are seed-independent, so clicks
  land regardless -- the seed only fixes combat RNG for reproducibility.

- `time_scale` / `slow_motion` (optional) -- set a starting speed scalar (e.g. `"time_scale": 0.5`)
  or declare a keyframed speed track `[{"tick": 0, "value": 1.0}, {"tick": 60, "value": 0.25}]`.

- `camera` (optional) -- a list of keyframes `{tick,x,y,zoom}` (world coordinates), sorted
  by tick. The recorder interpolates position and zoom linearly between them, so the clip
  pans and zooms over time; outside the track's range it holds the first / last frame. A
  single keyframe just statically frames the whole clip. Omit for the default whole-field
  camera. (`demos/inputs/camera-zoom.json` shows a multi-keyframe pan-and-zoom.)

- `steps` -- each stamped with a `tick` (physics ticks, 60/s). Coordinates are world-space:
  - `click [x,y]` / `shift_click [x,y]` / `rmb_click [x,y]` -- a press+release at a point.
  - `box { "from": [x,y], "to": [x,y] }` -- a left-drag box-select.
  - `rmb_drag { "from": [x,y], "to": [x,y], "shift": false }` -- a right-drag (move / form-up;
    `shift` toggles the form-up ordering variant). Drags animate over a few ticks so the
    live preview renders.

  - `cancel_order <index>` -- cancel an order of the first selected unit, as the cross in the unit panel does (0 is the one under way).
  - `time_scale <val>` / `slow_motion <val>` -- change the engine playback speed / slow motion
    at that tick (e.g. `{"tick": 60, "time_scale": 0.25}` or `{"tick": 60, "slow_motion": true}`).

  - `key "Y"` -- a gameplay hotkey press (formation cycle, order stance, etc.). Add
    `"ctrl": true` to chord it with Ctrl (e.g. `{"key": "H", "ctrl": true}` writes the
    Hold stance on the selection in place -- see the stance-order gesture in
    `how-to-play.qmd`) or `"shift": true` to chord it with Shift (e.g.
    `{"key": "O", "shift": true}` jumps straight to the schiltron stance, sharing
    orbis's O key -- see "Square: orbis and schiltron" in `how-to-play.qmd`).

- `map` (optional) -- **declare the demo's own battlefield** instead of the default map:
  `{"field": [w, h], "terrain": [{"rect": [x, y, w, h], "type": "hill", "kind": "block"},
  {"rect": [...], "type": "forest", "kind": "slow", "speed": 0.6}], "spawn_lines":
  [attacker_y, defender_y]}`. Every key is optional -- an absent key keeps the default
  map's value (the `Battle.FIELD`/`TERRAIN`/`SPAWN_LINE_YS` consts). Applied before the
  battle spawns, like `drill`/`scenario` above, so the camera bounds, routing grid, rout
  margins, and default-line spawns all rebuild on the declared battlefield. Strict like
  `steps`/`scenario`: a malformed block fails the recording loudly (map geometry decides
  WHAT battle runs). Use it to isolate a mechanic on purpose-built terrain rather than
  contorting a staging around the default map's fixed forest and hill -- and note a replay
  recorded on a custom map carries it in its header, so playback reconstructs the same
  battlefield (`demos/inputs/custom-map-defile.json` is the worked example).
  Its `orders` block sets how orders travel: `carried_by` (`at_once`, `rider`, `trumpet`,
  `trumpet_to_all`, `flag`, `word_along_line` or `all_means`),
  and any setting in `OrderCarriage.DEFAULTS`
  (`demos/inputs/rider-carries-the-order.json` uses one).
  `general_stands` says where both generals are: `behind` the army (the default), or in the front rank on the `right` or in the `centre`
  (`demos/inputs/orders-from-the-centre-2263.json`).
  A list of two says it for each side, team 0 first (`demos/inputs/a-general-on-each-wing-2263.json`).
  A unit the general is with has `"has_general": true` in the state dump, and an `expect` can ask for it.

  - `rivers` lays water: `[{"rect": [x, y, w, h], "flow": "x", "depth_m": 1.8,
    "bank_rise_m": 0.3, "bank_run_m": 1.5, "shelf_m": 4.0,
    "fords": [{"from": 500, "to": 740, "depth_m": 0.7}]}]`.
    `rect` (the whole channel, banks included), `from` and `to` are in world units, every `_m` value is in metres, and the river runs along the axis `flow`.
    Each bank falls `bank_rise_m` from the field to the water's edge over a width of `bank_run_m`, and `shelf_m` is how far the bed takes to reach its full depth.
    `"current_mps": 1.3` makes the water run at that speed, up the axis `flow`, or down it when negative.
    Without it the water stands still, and a ford may give its own (`demos/inputs/foot-go-round-a-swift-ford-2341.json`).
    `"water_c": 5` says how warm the water is, in degrees Celsius.
    Cold water weakens the men who stand in it, and a river without this key chills nobody.
    `wading_limit` beside it names how deep men will wade, `"breast_deep"` (the default) or `"heads_clear"` (`data/wading.json`), as in `demos/inputs/river-ford-crossing.json`.
    `"holds_bank": true` beside it has the enemy's general defend the river: his units stand behind the fords and strike men who come out (`demos/inputs/bank-of-the-rhone-604.json`).

  - `rises` lays hills that men can climb: `[{"rect": [x, y, w, h], "height_m": 1.2, "crown": 0.1}]`.
    Each is an oval inside its `rect` (world units), and `crown` is the share of the way out that is level ground on top (0 if left out).
    The block is refused where a slope would pass 0.45 m in a metre.
    `demos/inputs/over-the-rise-2134.json` uses one.

- `deployment_gap_m` (optional) -- **open the battle at a chosen deployment distance**:
  the distance in metres between the two spawn lines, which is where the two armies' front ranks stand (the default map's is 18 m).
  Team 0's line stays put,
  team 1's line moves to that distance below it,
  and the field grows downward with it so team 1 keeps its ground behind the line.
  It is the same `Battle.deployment_gap_m` a campaign clash sets from its defended province's `deployment_gap_m`,
  so a demo can stage a per-clash deployment without a campaign.
  Applied after `map`, on the map's own lines, so the two compose.
  Strict like `map`:
  a non-numeric, non-positive, or non-finite value fails the recording loudly.
  Beyond 30 m both armies open in the far tier (see `tier_ranges` below for the thresholds)
  and promote back as they close.
  (`demos/inputs/campaign-deployment-gap.json` is the worked example.)

- `country` and `country_seed` (optional) -- **fight on the ground of a kind of country**:
  `country` names one of the kinds in `data/countries.json`, and `country_seed` is the place it is dealt from.
  The patches, and in the hills the rises, lie between the two spawn lines and replace the map's own.
  A campaign battle sets the same two fields of `Battle` from the defended province,
  with `Country.seed_of(<campaign name>, <province id>)` as the seed.
  (`demos/inputs/ground-of-belgica-604.json` is the worked example.)

- `drill` (optional bool, **default it to `true` unless the demo needs an enemy**) -- solo/
  no-opponent rehearsal: only the player army (team 0) deploys and the battle never auto-ends
  on "no enemies", so a unit can rehearse a maneuver with no combat. Set `"drill": true` for
  any demo that isn't specifically about combat/enemy interaction (a clash, a rout, an
  engagement mechanic, morale under fire) -- maneuver, formation, order-queue, HUD, and UI
  demos have no reason to spawn an enemy at all, and a nearby enemy AI can introduce
  engagement/proximity noise that has nothing to do with what the demo is showing (a reviewer
  cross-checking a caption against the state transcript then has to account for combat state
  that's irrelevant to the actual change). Only omit `drill` (or set it `false`) when the demo
  genuinely needs a live opponent.
  A clip that must keep sampling AFTER one side is wiped
  (wipe, then idle/coast) keeps `"drill": true`
  even though it stages an enemy from the `scenario` list.
  The reason:
  drill only suppresses `Battle`'s own team-1 default-line spawn
  and the battle-end (victory) check,
  so a `scenario` enemy still deploys and fights;
  without drill the battle ends at the last kill
  and `DemoInputRecorder` stops recording there,
  so no later tick can be sampled or pinned with `expect`
  (`demos/inputs/idle-speed-friction.json` and
  `demos/inputs/run-down-a-router.json` are the worked examples).

- `explicatio` (optional object) -- **the explicatio the script's B presses deal**:
  `{"drill": ..., "side": ..., "ground": ...}`, each optional, by short name
  (`drill`: `half_file` or `alternate_rank`;
  `side`: `outward`, `inward`, `spear_side` or `shield_side`;
  `ground`: `lengthen` or `same_ground`; the first of each is the default).
  The recorder sets them on the live `SelectionManager`, so B, Shift+B and Ctrl+B still go through the real control path;
  no key chooses them yet.
  A block that is not an object, or names a field or reading that does not exist, fails the recording (`DemoExplicatio`).
  (`demos/inputs/explicatio-inward-1971.json` is the worked example.)

- `doctrine` (optional string) -- override team 1's battle-AI doctrine profile (a
  `DoctrineRegistry` id, e.g. `"aggressive"` or `"cautious"` -- see `data/doctrines/*.json`
  and `docs/battle-ai-design.md`'s phase-3 section). Set before the battle spawns, like
  `drill`/`scenario` above. Omit to use `Battle.ai_doctrine`'s own default.

- `general_plan` (optional object) -- the plan team 1's general made before the battle, as a model would answer it
  (every key of `ModelPlan.KEYS`; see `docs/battle-ai-design.md`, "A plan made before the battle").
  For an army in several lines, `lines_first` takes the place of `reserve_fraction`: how many lines go in from the start.
  He then fights by it instead of a `doctrine`.
  A recording never asks a model.

- `tier_ranges` (optional) -- **override the simulation-tier trigger distances** for this
  demo: `{"promote": <wu>, "demote": <wu>}`, in world units, replacing
  `FormationTier.PROMOTE_RANGE` / `DEMOTE_RANGE` on the spawned battle
  (`Battle.promote_range` / `demote_range`).
  Needed by any demo *about* far-tier behaviour:
  the shipped promote range (400 wu) sits far outside every combat reach (melee contact is
  ~62 wu, `RANGED_RANGE` 160 wu), so at the default a formation always promotes back to the
  close tier before anything can strike it, and a clip captioned as a far-tier fight would
  actually be a close-tier one.
  Applied before the battle spawns, like `drill`/`scenario` above.
  Strict like `scenario`/`map` (it decides which tier the demo simulates, so a
  malformed block fails the recording loudly): the block must carry both keys, with
  `0 <= promote < demote` so the hysteresis gap survives.
  For a block of at most 500 men (`Battle.tier_edge_gap_max_soldiers`),
  both distances are measured as the **edge gap** between the two blocks
  (centre distance less each block's reach toward the other, never below zero),
  and a larger block is judged centre to centre.
  Two blocks in melee sit at a gap of exactly 0: a melee demo that must stay far-tier through contact sets
  `"promote": 0` (never promote), and its blocks must start with an edge gap above `demote`.
  `demos/inputs/far-tier-contact-1485.json` is the worked example.

- `all_teams_control` (optional bool, default `false`) -- debug/testing mode: the player
  commands every team's units directly (`SelectionManager`'s team checks are relaxed) and
  team 1's AI never runs, so a script can select and order BOTH sides of a real clash by
  hand instead of only team 0 against the AI. Unlike `drill`, both armies still spawn -- set
  before the battle spawns, like `drill`/`scenario`/`doctrine` above. See
  `scripts/AllTeamsControl.gd` and `demos/inputs/all-teams-control.json`.

- `rosters` (optional) -- the two armies of a **custom battle**, as the custom battle screen would hand them on:
  how many regiments of each unit a side fields, by roster name, such as
  `"rosters": [{"Hastati": 10, "Velites": 3}, {"Hypaspists": 6}]`.
  The battle deploys them itself, in several lines when an army is too large for one.
  A name that no faction has, a count that is not a whole number of 1 or more, or a `scenario` beside it fails the recording.

- `factions` (optional) -- the faction each team fights under, one name per team in team order:
  `"factions": ["Sparta", "Rome"]`.
  Names, not enum ints, and matched case-insensitively against `Faction.FACTION_NAMES`
  in either its full form (`"Rome (Latin / Roman)"`) or its bare leading name (`"Rome"`).
  Strict on length as well as spelling:
  a non-empty list tags default-line spawns --
  both teams in a normal battle (exactly two entries),
  or team 0 only when `drill` is set
  (the default team-1 line never spawns in a drill,
  and a scenario-staged team-1 enemy in a drill
  cannot be named through `factions`
  and fights with no faction (HUD lookups return none)).
  A one-entry list on a
  non-drill battle would otherwise silently leave team 1 with no faction.
  An unrecognized name, or a list of the wrong length, fails the recording loudly,
  like a malformed `steps`/`scenario`.
  This is **display identity only** -- nothing in the simulation reads it.
  What it changes is the HUD: the control-bar formation button, its drop-up menu,
  the info panel's Formation line, the Menu's form-up items, and the panel's own
  Faction / Doctrine lines all pick up that side's historical names
  (`Faction.HISTORICAL_FORMATIONS` / `HISTORICAL_FORM_UP` / `FACTION_STRATEGIES`).
  So a Spartan block reads `0.9 m (pyknosis)` where a Roman one reads `0.9 m (acies)`.
  Each caption follows the SHOWN unit's own team, so a clip using `all_teams_control`
  can select from both sides and see each named in its own language.
  Omit for no faction, which is what every script written before this field says,
  and which renders exactly the plain captions it always did.
  Set before the battle spawns, like `drill`/`scenario`/`doctrine` above.
  `demos/inputs/faction-identity-hud.json` is the worked example.

- `show_soldier_ids` (optional bool, **default `true`**) -- session-only: enables the
  per-soldier-ID HUD overlay for the recording without touching a developer's saved
  settings. On by default so scripted-input recordings show this debugging/verification
  signal for reviewers; set `"show_soldier_ids": false` to opt a script back out. Note
  this alone isn't enough to render the overlay -- it also requires the unit to be
  `selected` and the camera at detailed LOD (`Unit._draw`'s
  `if selected and Settings.show_soldier_ids and _detailed_lod` gate), so a demo that
  doesn't already select a unit and zoom in past `LOD_ZOOM_IN` won't show IDs
  regardless of this default.
- `show_position_anchor` (optional bool, default `false`) -- session-only: draws a small dot
  at each unit's `position` (the regiment's own kinematic anchor, `SoldierBodies.couple()`)
  for the recording, without touching a developer's saved settings. Off by default; set
  `"show_position_anchor": true` for a demo specifically about how `position` tracks (or
  doesn't track) the block.

- `fog_of_war` (optional bool, default `false`) -- session-only:
  starts the recording with fog of war on
  (`Settings.fog_of_war`:
  enemies outside every friendly unit's sight radius
  are hidden and leave a fading ghost marker where they were last seen),
  without touching a developer's saved settings.
  Leave it off and script a `{"key": "F7"}` step instead
  when the demo is about the toggle itself.

- `scenario` (optional) -- **stage a custom matchup** instead of the default 5v5 lines, so a
  demo can show a *specific* fight the default battle won't produce on its own (a weak unit
  that routs, an enemy placed off a unit's flank, cavalry vs a single target). A list of unit
  specs; when present it replaces the default spawn entirely. Each spec:
  - `team` -- `0` (player, deploys facing down by default) or `1` (enemy, facing up).
  - `type` -- one of `"Spearmen"`, `"Infantry"`, `"Archers"`, `"Cavalry"` (uses that type's
    full stat block from the default loadout).
  - `x`, `y` -- world-space spawn position.
  - `facing` (optional `[x, y]`) -- an explicit heading; defaults to facing the enemy half.
  - `front_on_line` (optional bool) -- `x`, `y` is then where the block's front rank stands, not its centre, as in the default line spawn.
  - `count` (optional) -- soldier-count override (a smaller unit routs sooner; a bigger one
    holds longer).
  - `morale` (optional) -- starting morale (default 100; set low to stage a quick rout).
  - `formation` (optional) -- starting stance, as the int value of the matching
    `FORMATION_*` const on `scripts/Unit.gd` (read them there; a value list copied to
    here is how Schiltron went undocumented for a while). Square and Schiltron are the
    anti-cavalry rings; the two shielded stances plant and barely move but blunt missile
    fire (testudo from all sides, shield wall from the front).
  - `atomic_response_s` (optional) -- seconds the unit holds between a drill command
    (wheel, about-face, quarter-turn, countermarch) and the men starting the evolution
    (default 0.2, `Unit.atomic_response_delay`). Lower stages an elite regiment's
    snappier drill; higher a raw levy's sluggish one.
  - `starting_state` (optional) -- force the unit's initial `Unit.State` on spawn, for
    staging a state a normal battle can't otherwise reach: `3` (`ROUTING`) starts the
    unit already fleeing/recovering -- routing is normally only reachable as a side
    effect of real combat casualties -- and `4` (`DEAD`) sets it dead in place. This is
    the one scenario field that is **not strict** about a bad value: an unrecognized
    `starting_state` warns (`push_warning`) and leaves the unit at the default `IDLE`,
    rather than failing the recording outright. Pair `starting_state: 3` with a low
    `morale` override -- a unit that starts ROUTING at the default morale (100) is
    already above the rally threshold and rallies in a single tick, showing no
    recovery at all. See `demos/inputs/morale-recovery.json` (morale `1.0`, so the
    climb back to the ~35 rally threshold is gradual and visible).

  - `missile` (optional) -- missile profile integer ID from `LoadoutRegistry`.
    Sets the unit's ranged profile.
    Maps to `401` for `MISSILE_BOW` or `402` for `MISSILE_PILUM`.
    An unknown ID logs a warning (`push_warning`).
    It keeps the default bow profile (`MISSILE_BOW`) rather than aborting.
    See `demos/inputs/missile-profile-reach.json`.

  - `ammo` (optional) -- ammunition count override for the unit's missile profile
    (`-1` for unlimited, positive integer for finite capacity).

  - `waded` (optional) -- a cold river the unit's men came through before the battle, as
    `{"water_c": 5, "depth_m": 1.2, "minutes": 15, "minutes_since": 10}`.
    They start as cold as that leaves them (`demos/inputs/out-of-a-cold-river-2342.json`).
    `minutes_since` is the time they have had on dry land, 0 when left out.

  - `under_fire_morale_floor` (optional) -- lowest morale value
    (default 50.0 / `THRESHOLD_SHAKEN`)
    that unanswered incoming missile fire can erode the unit down to.
    See `demos/inputs/suppression-ammo-1567.json`.

  - `rout_follow` (optional) -- how the unit's men take a line from each other once it breaks,
    as the int value of `SoldierFlight.Follow`
    (`0` with the crowd, `1` in files, `2` each alone, `3`, the default, every man makes up his own mind).

  - `rout_refuge` (optional) -- where they run to, as the int value of `SoldierFlight.Refuge`
    (`0` their own camp edge, `1` the nearest friends, `2`, the default, every man makes up his own mind).
    See `demos/inputs/each-man-his-own-flight-1997.json`.

  - `behind_the_fight` (optional) -- what the unit does on its way to a foe behind friends
    already fighting, as the int value of `BehindTheFight.Way`
    (`0` halts a rank's distance behind them, `1` presses on into their rear).

  - `missile_range` (optional) -- world-unit missile range override for the unit.
    Also updates `detection_range` and `skirmish_kite_distance` proportionally.
    See `demos/inputs/trajectory-lob-1567.json`.

  - `missile_launch_angle` (optional) -- launch angle override in radians above horizontal.
    See `demos/inputs/trajectory-lob-1567.json`.

  Example -- stage a lone, low-morale infantry unit against a strong cavalry force so it routs
  (then rallies, if the build has that): `demos/inputs/rout-rally.json`.
- `frames` (optional) -- a list of physics ticks to save a viewport PNG at, for visual
  verification (see [Verifying a demo visually](#verifying-a-demo-visually-frame-capture)). The
  `SPARTA_DEMO_FRAMES` env var adds to this list, so a reviewer can capture frames from any demo
  without editing its script. Ignored during a normal movie recording (capture only runs when a
  frame is armed).
- `state` (optional) -- a list of physics ticks to dump a machine-readable JSON game-state snapshot
  at, for AI verification (see [Verifying a demo by state](#verifying-a-demo-by-state-ai-verification)).
  The `SPARTA_DEMO_STATE` env var adds to this list, so a reviewer can dump state from any demo
  without editing its script. Ignored during a normal movie recording.
- `spawn_fingerprint` (optional string) -- a **stale-artifact guard**. A scripted-input demo clicks
  fixed world coordinates, so a change to the spawn table (issue #926 re-spaced every unit's x by
  tens of world units) can silently move a unit out from under a click, leaving the gesture a
  no-op with no error. Stamp the script with the layout's fingerprint (`SpawnFingerprint`, a digest
  of every unit's type, roster size, and rounded spawn position) and the recorder fails **loudly**
  (a `push_error` + non-zero exit) when it no longer matches this build's spawn -- instead of
  recording a clip whose clicks land on empty ground. **Opt-in**: an unstamped script isn't gated
  (existing scripts keep working). To stamp a new script, run it once and copy the
  `[demo-input] spawn fingerprint: <hex>` line the recorder always prints into a
  `"spawn_fingerprint": "<hex>"` field. A `scenario`-array script gets its own scenario's
  fingerprint (self-contained, so it never drifts); a default-spawn script gets the default layout's
  (which does drift). Replays carry the same stamp automatically (written by `Replay.save`, checked
  on load -- a mismatch warns the player and desyncs are flagged rather than silently mis-targeting).

A malformed `camera`, `frames`, or `state` field (a non-array value, e.g. `"state": "8,60"`)
**degrades instead of failing** in the recorder, which warns and ignores the field. CI's
transcript tick parser degrades the same way, but only reads `frames`/`state` -- a malformed
`camera` field doesn't affect it. `steps` and `scenario` stay strict -- a typo there would
change what the demo simulates, so the recording fails loudly instead.

The standard 5v5 (`seed "12345"`) unit positions are in [Hand-authoring a scenario](#hand-authoring-a-scenario)
below -- clicks target those world coordinates.

## Verifying a demo visually (frame capture)

A demo that *runs* clean isn't proof it *shows the right thing* -- the camera can frame the
wrong spot, the intended unit can sit off-screen, an effect can fail to appear. To catch
that, render the demo to **PNG frames at chosen ticks** and look at them.

The scripted-input recorder (`tools/demo/DemoInputRecorder.gd`) captures frames when the
`SPARTA_DEMO_FRAMES` env var is **set** (to a comma-separated tick list like `10,60,120`). At
each listed physics tick it saves the drawn viewport to `SPARTA_DEMO_FRAME_DIR/frame_<tick>.png`
(a temp dir by default), then quits once the last frame is saved. A demo's input script can also
carry a `"frames": [10, 60, 120]` array; when the env var is set, the two lists are merged (an
empty env value falls back to the script's list). Capture is **env-gated**: with the env var
unset -- the CI movie-recording path -- it never arms, so a demo's own `frames` array never
truncates the recording and normal recording is unchanged.

**A real renderer is required.** `--headless` uses the dummy renderer and produces null/blank
textures, so capture must run **without `--headless`** using `--rendering-driver opengl3` (a
window may open locally -- that's fine). The viewport texture is only valid after the frame is
drawn, so the recorder waits for `RenderingServer.frame_post_draw` before `save_png` -- the
saved PNGs are real 1280x720 frames, not black.

### The wrapper

`tools/demo/capture-frames.sh` wraps it:

```sh
tools/demo/capture-frames.sh <input-script> <ticks> [out-dir]
```

Concrete command that works on **Windows** (Git Bash), from the repo root:

```sh
GODOT_BIN="C:\Users\you\Documents\apps\Godot_v4.7-stable_win64_console.exe" \
  tools/demo/capture-frames.sh demos/inputs/rout-rally.json 10,20,40 /tmp/frames
```

On Linux/CI, drop `GODOT_BIN` if `godot` is on `PATH`; the render still runs windowed
(`--rendering-driver opengl3`), so wrap it in `xvfb-run -a` on a headless box.

Or invoke Godot directly (no wrapper):

```sh
SPARTA_DEMO_INPUT="res://demos/inputs/wheel.json" \
  SPARTA_DEMO_FRAMES="10,80,150" \
  SPARTA_DEMO_FRAME_DIR="/tmp/frames" \
  "$GODOT_BIN" --rendering-driver opengl3 --path . res://tools/demo/DemoInputRecorder.tscn
```

Then `Read` each `/tmp/frames/frame_<tick>.png` and confirm the intended units/behaviour are
on-screen. The filenames are zero-padded (`frame_00010.png`) so a directory listing sorts in
tick order.

**Pick ticks the demo actually reaches.** A battle freezes its physics tick the moment it ends
(a rout resolves, one side is wiped), so a frame armed past that tick never fires. For a
staged rout (`rout-rally.json`) capture *early* ticks (the clash, then the break); for a
no-opponent `drill` demo (`wheel.json`, `quarter-turn.json`) the sim never auto-ends, so any
tick up to the script's length works. The recorder also quits after a wall-clock timeout, so
an over-long tick can't hang the run -- it just won't produce that frame.

### Required demo self-check (do this before opening a PR)

**Every demo PR must render a couple of frames at key ticks and confirm the change is visible
before the PR is opened.** "It runs clean" is not enough, and "can't verify visually" is no
longer a valid skip -- with scenario staging (a custom matchup) and frame capture, a demo can
always be staged *and seen*. Concretely, for the demo your PR adds or changes:

1. Render 2-3 frames at the ticks where the behaviour should be on-screen (the command above).
2. Open each PNG and confirm the intended units/effect are framed and doing the intended thing.
3. If a frame shows the wrong thing (off-camera, wrong unit, no effect), fix the script
   (camera keyframes, tick timing, scenario placement) and re-render until it's right.

Only after the frames confirm the behaviour is on-screen is the demo ready. If a change
genuinely can't be shown in a battle frame at all (a paused-overlay interaction, an editor-only
tool), use the `skip` manifest ([No clip applies](#no-clip-applies)) with an honest reason --
don't use the self-check's difficulty as the excuse.

## Verifying a demo by state (AI verification)

A rendered frame (above) proves the behaviour is *on-screen*, but reading it back means
**interpreting pixels** -- is that unit routing? what's its morale? A **machine-readable state
dump** answers those precisely: at the ticks a demo cares about, it writes the authoritative
game state to JSON, so a reviewing agent (or a test) reads **exact values** and asserts on them
-- "at tick 280, 'Infantry 1' is at morale 19, down to 8 soldiers, engaged" -- instead of eyeballing
a GIF. It's the machine-readable companion to the [frame capture](#verifying-a-demo-visually-frame-capture)
above: same recorder, same tick-list plumbing, but it emits readable state rather than pixels.

The recorder (`tools/demo/DemoInputRecorder.gd`) dumps state when the `SPARTA_DEMO_STATE` env var
is **set** (to a comma-separated tick list like `8,60,140`). At each listed physics tick it writes
`SPARTA_DEMO_STATE_DIR/state_<tick>.json` (a temp dir by default), then quits once the last snapshot
is written. A demo's input script can also carry a `"state": [8, 60, 140]` array; when the env var is
set, the two lists are merged (an empty env value falls back to the script's list -- the same
merge rule as `frames`). Dumping is **env-gated**: with the env var unset -- the CI movie-recording
path -- it never arms, so normal recording and the frame-capture path are both unchanged.

**Replay playback dumps state the same way.** A `SPARTA_DEMO_REPLAY` run
(`tools/demo/DemoRunner.tscn`) honors the same `SPARTA_DEMO_STATE` /
`SPARTA_DEMO_STATE_DIR` / `SPARTA_DEMO_STATE_FULL` env vars via
`tools/demo/DemoStateSink.gd` -- a root-level node that survives the runner's scene swap
and writes the identical snapshot shape (both paths share `DemoState.build_snapshot`).
The one difference: a replay file carries no `"state"` array, so the tick list comes from
the env var alone. This is what lets the website demo-diff workflow transcript-sweep the
catalog's `type=replay` rows, not just the scripted-input ones.

Unlike frame capture, the dump reads **sim state, not the drawn frame**, so it runs under
`--headless` (no real renderer needed) -- faster, and no window opens.

**When a battle ends before the last tick asked for**, both paths write one closing snapshot with `"battle_over": true` and quit.
A run without that mark and without its last tick was cut off.

**Units that ran off the map** are listed under `"escaped"` in every snapshot after they went,
each with its `uid`, `team`, the `men` it had left and the `tick` it was gone.
A unit that is in neither list was cut down.
A snapshot with nobody gone has no such list.

Each `state_<tick>.json` holds the battle tick and a record per unit -- **including routing
units**. The dumper walks the `"units"` and `"routers"` groups together (a ROUTING unit has
left `"units"` but is still on the field and may rally -- the same union the victory check
scans), so a mid-rout unit stays transcript-visible: its `state` reads `ROUTING` and its
recovering `morale` and fleeing `position` can be followed tick by tick. Records are sorted
by `uid`, so a unit keeps its row across the rout/rally group changes:

| Field | Meaning |
| --- | --- |
| `uid`, `name`, `team` | Stable unit id, display name, side (0 player / 1 enemy). |
| `position`, `facing` | World-space `[x, y]` pairs (rounded). |
| `position_m` | `position` mirrored in metres (`WorldScale.WU_PER_M`), so a reviewer reads real distances without dividing by the world scale by hand. |
| `move_target` | Where the unit is heading, `[x, y]`, after any order clamp, or `null` with no move target (including every tick after it arrives). Sampled while the unit is still marching, a target short of the point it was ordered to shows the order was clamped. |
| `requested_move_target` | The point the latest write to `move_target` asked for, `[x, y]`, before the footprint clamp, or `null` before the first write. Any writer counts: a player or AI order, a promoted queued leg, or a disengage, relief or reinforcement step. It keeps the last request after the unit arrives or its order is cancelled, so beside `move_target` one sample shows whether a write was pulled back. |
| `morale` | Current morale (100 = fresh; a rout triggers at 0). |
| `state` | Readable `State` name -- `IDLE` / `MOVING` / `FIGHTING` / `ROUTING` / `DEAD`. |
| `formation` | Readable formation -- `NORMAL` / `TIGHT` / `LOOSE` / `SQUARE` / `SHIELD_WALL` / `TESTUDO` / `SCHILTRON`. |
| `frontage` | Current file count -- the durable width a `FRONTAGE` order last wrote, or the type-derived default when none has. |
| `soldiers` | Living soldier count (drops as the unit takes casualties). |
| `current_speed` | Current movement speed (world units/s). |
| `current_speed_mps` | The same speed in m/s (folding in `Battle.SPEED_SCALE`, so it reads back as the loadout's declared figure). |
| `stamina_mean` | Mean per-soldier stamina (including zero-stamina values) for close tier, or the far tier's aggregate scalar once demoted. |
| `cold_mean_c` | How many degrees of muscle warmth its men have lost in cold water, on the mean; absent when none is chilled. |
| `order_mode` | Readable order stance (`Normal`, `Hold`, `Attack flank`, …). |
| `rank_relief` | Whether the intra-unit rank-relief mode is on (rear ranks rotate forward to relieve their own fighting line; written by a stance order). |
| `current_order` | The head of the unit's orders queue -- readable `Order.Type` name (`MOVE`, `ATTACK`, `RELIEF`, `WHEEL`, …), or `null` when idle. |
| `order_phase` | The current order's active phase (`NONE`, or `TURN` / `REFORM` / `MARCH` / `RETURN_TURN` / `WHEEL`), or `null` when idle; a combo order reports its active step's own type name instead (`QUARTER_TURN`, `ABOUT_FACE`, `FRONTAGE`, or `COMBO` between steps). `REFORM` covers BOTH a phased rear-move/lateral-pivot's interstitial hold and an ordinary move/form-up's reform-before-move pause (`Unit.reform_before_move`, a per-unit field defaulting on for most types) -- both hold on a REFORM leaf order and read identically here. `RETURN_TURN` is a lateral pivot's closing quarter-turn back to its original facing; `WHEEL` is a wheel-turn composite's flank-pivot phase, between its opening about-face and its march. |
| `order_guard` | The current order's pending terminal condition -- readable `Order.Guard` name (`ENEMY_IN_RANGE`, `CONTACT_MADE`, `MORALE_BELOW`, `ALLY_EXHAUSTED`, `TICKS_ELAPSED`, `FLANKED`, `ENGAGED_FRACTION_ABOVE`), or `null` when the order carries no guard (or there is no current order). |
| `queue_tail` | The not-yet-current queued orders behind `current_order`, as an array of `Order.Type` names in queue order -- `[]` (not `null`) when nothing is queued. |
| `target_enemy_uid` | The uid this unit is attacking, or `null`. |
| `engaged` | Whether the regiment is in the engaged tier (front ranks in/just-out of melee) -- a COMBAT-state decision (see `Unit.is_engaged()`). |
| `in_enemy_contact` | Whether ANY live enemy regiment is within melee contact range, from proximity alone, regardless of combat state (`Unit._in_enemy_contact`). A "disengaging" unit (a plain move order with no attack target) can read `in_enemy_contact: true, engaged: false` at once -- physical contact still holds even though it never decided to fight. |
| `maneuver` | A single readable label for the in-progress drill/maneuver -- `IDLE` / `MARCHING` / `FIGHTING` / `CONVERSIO` / `QUARTER_TURN` / `WHEELING` / `FILE_DOUBLE_DEEPEN` / `FILE_DOUBLE_WIDEN` / `NUDGE_SIDESTEP` / `NUDGE_BACKSTEP` / `NUDGE_FORWARD_STEP` / `CYCLE_CHARGE` / `COUNTERMARCH` / `REINFORCING`. Consolidates `current_order`/`order_phase`/`order_mode` into one field, so e.g. a conversio and a centre-pivot (both otherwise `MOVE`/`TURN` vs `QUARTER_TURN`) are distinguishable directly. `FILE_DOUBLE_DEEPEN`/`WIDEN` only show on the exact tick the reshape order applied -- the order itself retires the same tick. A block in close order opening out to open order before a drill (CloseOrderDrill) reads `COUNTERMARCH` while it opens for a countermarch, and `IDLE` while it opens for an explicatio or a duplicatio, as those drills themselves read. See `Unit.current_maneuver()`. |
| `countermarch_variant` | Which exelismos variant a `maneuver: "COUNTERMARCH"` is running, or is waiting on while the block opens out to open order first -- `MACEDONIAN` / `LACONIAN` / `CHORAL`, or `null` when the unit isn't countermarching (`maneuver` alone can't distinguish the three). See `Unit.countermarch_variant()`. |
| `tier` | The formation's **simulation tier** -- `CLOSE` (full per-soldier arrays) or `FAR` (aggregate record, no individual bodies). See `docs/large-scale-simulation-design.md`. |
| `soldier_summary` | Per-soldier `{count, centroid:[x,y], bbox:[w,h], prone_count, broken_count}` -- a compact digest, **not** the full per-soldier arrays. `broken_count` is how many soldiers have individually broken from a SHIELD_WALL/TESTUDO stance under encirclement (`Unit._sim_soldier_broken` / `SoldierEncirclement`) -- always 0 for a formation that can't break (`NORMAL`/`TIGHT`/`LOOSE`/`SQUARE`/`SCHILTRON`). **Close-tier units only.** |
| `soldier_summary_m` | The summary's `{centroid_m, bbox_m}` mirrored in metres, derived from the same positions so the two can never disagree. Close-tier only, like its wu sibling. |
| `blow_beats` | How many beats the unit's men strike on: of the men still recovering from a blow, how many different waits they have left (`Unit._sim_attack_cd`). `1` when they all struck on the same tick, `0` when none is recovering. Pin it with `expect` to claim each man strikes on his own timer. Close-tier only. |
| `soldiers_in_block_terrain` | How many of the unit's soldiers stand inside impassable (`block`) terrain, such as the default hill. Pin it with `expect` to claim no man ends up inside the terrain. Close-tier only. |
| `soldiers_wading` | How many of the unit's soldiers stand in a river or on its banks, where each goes at his own pace. A block strung out by a ford is not judged for straying (`follow_error`) while any man wades, nor until its last men have had time to close up. Close-tier only. |
| `soldiers_at_block_terrain_edge` | How many of the unit's soldiers stand pressed against impassable (`block`) terrain: outside it, but within a body radius plus 1 wu of its edge, where the soldier terrain backstop holds a man running into it. `soldiers_in_block_terrain` reads 0 for those men. Close-tier only. |
| `body_overlap_max` | The deepest, in wu, that any of the unit's soldiers stands inside another body's touching distance: two bodies' radii for a man of another unit, the unit's own touching distance (`PushBackUnits.same_unit_touch`) for one of its own. `0` when no body overlaps another. Pin it near 0 with `expect` to claim bodies never overlap (`SoldierPushBack`). Close-tier only. |
| `compression_max` | The most force any of the unit's soldiers was pressed with on the last soldier tick: the sum of every body and rock face pressing on him (`Unit._sim_compression`, in sim mass x wu/s^2). `0` when nobody is pressed: men merely standing touching press on nobody. A man holding his ground against one comrade driving into him with his walking strength reads that strength (a foot soldier's is 30); a man pinned by a file or against rock reads more. `-1` when the array no longer matches the unit's men (it was not rewritten since men were added or lost), so nothing was read. Close-tier only. |

A `tier: "FAR"` record carries **no per-soldier payload at all** -- no `soldier_summary`, no
`soldiers_full` -- because a far-tier formation has no individual bodies to derive them from.
The explicit `tier` field is what tells that apart from "per-soldier detail not requested"
(a close-tier dump without the full flag, which still gets the summary).

Set `SPARTA_DEMO_STATE_FULL=1` to also dump `soldiers_full` -- the raw per-soldier arrays
(`pos`, `facing`, `slots`, `hp`, `prone`, `stamina`, `compression`, `broken`) -- for deep debugging.
Off by default (the
summary is what a reviewer needs; the full arrays are ~20x larger). `slots` is the unit's
canonical slot grid (`Unit.soldier_world_slots`) at the same tick -- the *ordered* shape the
bodies chase -- and a `motion_ref` dict rides alongside with the per-unit constants an offline
analyzer derives thresholds from (`formation_spacing`, the per-axis pitches,
`soldier_body_radius` -- the physical-contact basis for the blob/overlap floors, distinct
from the grid pitch -- the three gait speeds, `pivot_radius`, `turn_rate`), so analysis
reads the sim's own tuning rather than hardcoding a copy.
`relations` is who stands behind and beside whom (`DemoRelations.plan`, read off the unit's grid
as laid out before any traverse arc or corridor bends it):
for each man the index of the man ahead of him in his file (`leaders`) and of the man to his right
in his rank (`dress`), `-1` for none, with the matching `offsets` and `dress_offsets` as
(to his right, behind him) pairs in the grid's own frame.
While the block opens its files to let a relief through, the offsets are those of the opened files,
and `opened_aside` is how far aside the farthest man's place then lies (world units, absent with the files closed).
`following` is 1 for each man of an explicatio or duplicatio drill under way who has not yet taken his place,
and empty when no drill is under way.
It is also empty while the drill's flags no longer line up with the men,
as when a reinforcement joins the block mid-drill.
(A casualty takes his flag with him, so the flags stay in line.)
The drill ends on that tick (`Unit._advance_explicatio_drill`),
so at most that one sample judges men still walking to their places.
A man's place is his identity, so the relational defect metrics below judge the men against these
men and never against a point of the grid in the world.

### Declared expectations (`expect`)

An input script can declare its own intent as data -- an optional `expect` list of
`{"tick": N, "uid": U, "field": F, "value": V}` entries (tick may be a `[lo, hi]` range for
drift-tolerant claims: the expectation passes when ANY snapshot inside the range matches).
Fields are the compact per-unit record fields every dump carries (`state`, `current_order`,
`order_mode`, `formation`, `engaged`, `target_enemy_uid`, ...). On a dump run the recorder
automatically arms a state snapshot at every expect tick, so declaring an expectation is
enough to make the data it checks exist; the analyzer evaluates them offline:

```sh
"$GODOT_BIN" --headless --path . -s tools/demo/analyze_transcript.gd -- <dump-dir> \
    --script demos/inputs/<name>.json
```

Three optional keys widen what an entry can say:

- `"tol": N` -- match a number, or each component of an `[x, y]` pair such as `position`,
  within `N` (inclusive) instead of exactly.
  Use it for a late-tick position, which can drift by a fraction of a world unit across platforms.
  Only valid when `value` is a number or an array of numbers.

- `"absent": true` -- in place of `field`/`value` (an absent entry takes neither, nor a
  `tol`): the unit has left play (annihilated, escaped, merged) by some snapshot inside the
  range, i.e. that snapshot carries no record for its uid while an earlier one did.
  A uid that never appeared, or any snapshot inside the range with no `units` list,
  fails rather than passing.

- `"selected": [uids]` -- in place of `uid`, `field` and `value`: exactly these units are selected,
  in whatever order they are named.
  `[]` says that nothing is selected.
  A box can catch a unit by the raised standard it carries, which is drawn over the ground behind it,
  and the next order then goes to that unit as well.
  Read it at least 17 ticks after a `box` step, which takes that long to close.
  Only a clip with such an entry has `selected` in its dumps.

Five fields read the men themselves from a FULL dump (`SPARTA_DEMO_STATE_FULL=1`, which CI's
defect scan uses), each man against the men he follows through the dump's `relations`
(`DemoRelationalFields`), never against a slot, the unit's position or a fit of the whole block.
Prefer them for any new claim about a formation:

- `interval_error_max` -- the largest gap, over every leader and dressing pair, between how far
  apart the two men stand and how far apart their file and rank put them,
  in world units, rounded to 0.1: a man crowded onto, or strayed from, the man ahead of him or beside him.
  It reads distances only, so a man the right distance from his neighbour reads 0 whichever side of him he stands:
  a file whose ranks are reversed, or a man mirrored in depth, keeps its gaps and reads nothing.

- `file_offset_max` -- the farthest any man stands sideways of his place on his file leader's line,
  in world units, rounded to 0.1.
  The line runs back from his leader (the man ahead of him in his file) along the file as it runs
  through that leader, read off the leader's own neighbours, so a turn or fold of the block reads nothing.
  His place on it is where his planned offset from his leader puts him.

- `rank_offset_max` -- the farthest any man stands ahead of or behind his place on the line through his dressing man,
  along that man's own rank, in world units, rounded to 0.1.

- `rank_off_facing` -- how far the men's ranks run off square to the men's own facings,
  in degrees from 0 to 180, rounded to 0.1: the median, over every dressing pair, of the angle between
  where the dressing man stands and where the man's facing puts the place beside him.
  A turn the men made in place without moving (an engage re-face, a fold) reads its size;
  ranks the men have not yet walked into read as far off as they stand.
  The facings are dumped to 2 decimals, which alone can move it by a few tenths of a degree.

- `men_out_of_order` -- how many men stand mirrored among their neighbours:
  the men ahead of and behind him in his file and the men beside him in his rank stand round him
  with the other hand than his place plans, or he stands on the line through them.
  A man walked through his own block stands across a neighbour and counts;
  a turn of the block, or of the men in place, does not.
  It is an exact count; pin it with `"value": 0`.
  Sampled on the tick a deal changes the relations, it also counts men the deal asks to step past a neighbour in depth.

A dump without `soldiers_full.relations` cannot supply any of these,
`men_out_of_order` needs at least one man with both a file and a rank neighbour,
and `rank_off_facing` also needs the per-man facings to line up with the bodies
(on a casualty's own tick the facings can still carry the fallen,
so sample it a tick later).

Seven more fields are derived from a FULL dump rather than read from the compact record (`DemoDefects.derived_field`).
The slot-based ones among them (the first five) measure a deal of the slot grid, which is what the sim
still sends the men to.
They are kept only for the pins whose relational reading does not hold at the same bound
(the clips that still pin one say why in their `_comment`),
and they retire with the slot grid.
A swing of the slot grid in one tick leaves the men and their relations where they were,
so a reading of the men a few ticks later cannot see it.
Such pins stay on the slot grid.
The first three measure sideways from the unit's position.
The first two compare every man's body with his own slot, along the unit's lateral axis.
Sampled the tick after a reshape, they show where the reshape sends the men before anyone has walked:

- `slots_across_centreline` -- how many men have their slot across the unit's centreline
  from them, each more than half a file pitch off it.

- `slot_lateral_excess` -- the farthest any man's slot lies sideways of his place,
  in world units, rounded to 0.1.
  A man standing outside the new block is measured from its near edge instead,
  since he has to come in to it anyway.
  Pin it with `"value": 0` and a `tol` in world units with a stated basis.
  For a block standing on its slots and widened by `k` files, allow `(k + 1) / 2` file pitches
  plus a float margin (such as 0.5 wu): the outermost men spread `k / 2` pitches,
  and the new grid's centring can shift half a pitch more.
  That is one pitch for a one-file widening, and three for doubling 5 files to 10 (which reads 2.5).
  A narrowing's men inside the new width move within one pitch,
  and those outside it are measured from its edge.
  The pitch is the unit's `motion_ref.file_pitch`, which already carries any spacing scale.
  Men standing off their slots (scattered by a fight, or still settling) need more.
  State how much more and why in the script's `_comment`,
  rather than tuning the `tol` to the value one run reads.

- `slots_beyond_flanks` -- how many men have their slot more than half a file pitch
  outside the slot grid's own footprint, `motion_ref.slot_grid`.
  The footprint is the grid's file axis and its extent along it,
  read off the slots the unit lays out before a drill moves one.
  It is measured along the grid's own axis,
  so a block whose grid is folded off its facing reads its own width.
  These are the men a drill sends out beside the block rather than through it.
  It reads slots against the grid, not against the bodies,
  so the count does not change with how far the men have got.
  It is an exact count, so pin it without a `tol`.

- `grid_off_heading` -- how far the slot grid's front rank faces off the unit's heading,
  in degrees from 0 to 180, rounded to 0.1:
  the angle between `motion_ref.slot_grid.front` and `facing`.
  A grid square to its heading reads close to 0 but not exactly:
  `facing` is dumped to 2 decimals (`DemoState.POSITION_DECIMAL_PLACES`),
  which alone moves the reading by up to about 0.4 degrees,
  so a square grid can read a few tenths of a degree.
  A turn the men made in place without turning the grid (an engage re-face, a drill,
  a foot block's re-face at grips) reads its size.
  Pin a squared grid with `"value": 0` and a `tol` of at least half a degree, with a stated basis.

- `slot_distance_max` -- the farthest any man's slot lies from where he stands,
  in world units, rounded to 0.1, in any direction.
  The lateral fields above cannot see a walk in depth,
  such as a re-square that sends a man to the other end of his own file;
  this one can.
  Pin it with `"value": 0` and a `tol` in world units with a stated basis,
  such as a number of rank pitches (`motion_ref.rank_pitch`).

- `pairs_within_body_radius` -- how many pairs of the unit's men stand with their centres
  closer than one body radius (`motion_ref.soldier_body_radius`),
  each overlapping the other by more than half his body:
  a man walking through another rather than past him.
  It is an exact count; pin it with `"value": 0`.

- `front_rank_line` -- `[nearest, farthest]` the front rank stands along the unit's facing,
  in world units, rounded to 0.01:
  the men whose slot lies within half a rank pitch (`motion_ref.rank_pitch`) of the front-most slot,
  read off their bodies.
  A front rank standing on one line reads the same value twice.
  Pin it with that value twice and a `tol` in rank pitches;
  the tol applies to each end.

A dump without the full arrays cannot supply any of the first three fields, `slot_distance_max`,
`pairs_within_body_radius` or `front_rank_line`,
and one without `motion_ref.slot_grid` cannot supply `grid_off_heading`.
Neither can one whose per-soldier bodies and slots are empty or differ in count
(a casualty the body layer has not caught up with yet).
The expectation then fails as uncheckable rather than passing on nothing.

An expectation that cannot be checked (no snapshot in range, no such unit, no such field)
FAILS rather than skips -- an uncheckable claim is an authoring error. This is how a demo
that stops demonstrating its own caption (a rebound hotkey arming the wrong stance, a rally
where a flee was staged) turns into a red exit code instead of an eyeball catch.

### Algorithmic defect scan

`tools/demo/DemoDefects.gd` turns a FULL dump into deterministic defect verdicts -- the
machine-checkable core of the demo-review checklist (blob/compression, soldier overlap,
follow error, men standing behind the wrong man, facing whipsaw, facing
flutter, sustained super-physical speed, and crossing routes).
The follow error, misslot and file-crossing checks are relational, from the dump's `relations`:
`follow_error` is the larger of two readings.
One is the RMS error of every man from the place behind his leader and of his interval to his dressing man.
The other is the RMS walk of every man to his identity place, which the relations chain back through his file and rank,
one rotation and shift per connected piece of men (men no relation connects are pieces of their own, fitted separately,
and the verdict data carries the largest number of pieces read as `pieces`)
(so a block compressed, spread, sheared or bent as a whole reads, where each edge stays near its pitch).
Both are taken after fitting the one rotation the men's relations share from the men themselves,
so a turn, a fold or a shift of the slot grid cannot read as a defect.
The identity places are the unit's own grid as laid out without traverse arcs, its files opened while a relief passes,
so the whole-block reading is the rigid residual against that grid.
A re-deal, a reflow or a reshape changes the grid under men who have not yet walked, and is forgiven only by the transit window.
That window ends early once the men stand in their places and no longer draw away from them.
Files close behind a relief faster than men can walk, so men walking back in are forgiven too,
for as long as the walk takes and no farther off than the opened files had put them (`DemoDefects.closing_files`).
So are men who step up into the places of the fallen, for as long as that walk takes
and no farther off than a rank's depth for each man lost (`DemoDefects.stepping_up`).
`misslotted` is the fraction of men standing behind another man than their own leader
(the nearest man ahead in their column),
or in the place of their dressing man as he stands in theirs,
or who have their leader more than half a rank pitch behind them in their column,
or who lead their file and have a man in their column where a leader would stand
(half a rank pitch to a rank pitch and a half ahead, as `DemoRelations.plan` looks,
with the plan's own rank pitch: the median distance behind his leader that the leader offsets name).
A man's column runs through the line his leader stands on, so a rank centred half a file under the one ahead
reads through its own leaders.
A man within half a rank pitch of him, ahead or behind, his leader included, stands level with him, in his rank.
Each man's column and sides are read in the turn his own relations and his neighbours' fit
(the man he follows, the man he dresses on, and the men who follow or dress on him),
never in a turn read off the whole block, so a grid that looks the same half a turn round
(a rear rank centred under the ones ahead) cannot turn every relation round.
That fit is read the way round the grid's front faces (`motion_ref.slot_grid.front`, turned about with the grid
when the men face about): neighbours alone cannot tell men in their places from a part of the block
standing half a turn round in place, each with his leader behind him, and the front can.
The front is the unit's, not any man's own facing, because the men of a block faced about
(after a rout, or in a wheel-turn) face away from it while every man still stands behind his leader by the grid,
and it names no place: it tells which of two half-turned readings the men's own relations mean.
A part of the block standing turned round in place by more than an eighth of a turn
is read by the turn itself (`DemoTurnedMen`), since in his own turn each of its men finds his leader ahead of him.
A man pressed in the ranks can have neighbours who fit as large a turn,
so what is asked is whether they stand on it:
his own leader, follower and dressing men must all stand within a quarter of the spacing (RMS)
of where that turn puts them.
The men beside him are turned with him while they stand where his turn puts them.
When half or more of the block stands turned, the block as a whole stands across its front
and nobody in it is read as turned.
A man whose own turn lies a quarter turn from the front, to within rounding
(`DemoRelational.QUARTER_TURN_ROUNDING`), is read as he stands, whichever way the front faces.
A dump with relations but no front is still read, without the half-turn read.
The verdict counts those samples in its `front_missing` field, and the analyzer logs a Godot warning (`push_warning`).
The verdict itself still passes or fails as usual: it is not a `WARN`.
A man still following in an explicatio or duplicatio drill (the dump's per-man `following`) is left out of the fraction,
and so is every man behind him in his file, since the relations are the finished grid's
and none of them stands in it yet.
A man left out neither stands in another man's column nor turns the frame another man is read in.
A man whose leader rides a runner down (`DemoChasers`) is not read as the front man of his file.
A man is judged only when some relation between men in their places reaches him.
The verdict reports the most men left out at any sample (`walking_max`) and at the last (`walking_last`).
A sample with no man judged holds no reading: it reads neither 0 nor ends a run of failing samples around it.
A man still in a drill is judged by what the drill gives him, in `drill_out_of_place`.
While a drill is under way the dump's `relations.drill` carries, for each man, whom he follows (`leaders`),
his place off that man as (to his right, behind him) in the front he steers by (`offsets` and `fronts`),
and whether he still waits in his old file (`waiting`).
The verdict looks only at a drill that has stalled:
not one of its men has moved more than a twentieth of the grid pitch for `DRILL_STALL_SECONDS` (one second).
It then fails when any man stands more than a quarter of the grid pitch from the place his leader gives him,
and its worst is the number of such men.
While anybody still walks, a man standing off his place may only be waiting for his leader or for the way to clear,
so nothing is read.
A man who follows nobody, or who waits in his old file, is where the drill has him.
Men whom rock holds short of their places fail it too,
so a clip that shows that names it in `defect_exemptions`.
Measured on 2026-12-24 over the 20 clips that deal a drill (seed run 0, a sample every 30 ticks),
only the two clips that stage men held by rock fail,
`explicatio-held-against-rock-1967` and `explicatio-files-first-rock-2011`, each with 6 men,
and both read the same on seed runs 1 to 3.
A drill stalled at the clip's end is also reported by its own verdict, `drill_stalled`,
which never fails the clip but carries a warning (`WARN` in the analyzer's output,
`drill_stalled (uidN) [warn]` in the website sweep's and delta's summaries)
whose worst is the number of men still following.
It warns when men still follow, not one of them taking his place
and no man of the block moving more than a twentieth of the grid pitch,
over a run of samples that ends the clip and spans at least `DRILL_STALL_SECONDS` (one second).
Measured on seed run 0 over all 263 clips, and on seed runs 1-4 over every clip where men still walk in a drill
and every clip whose `misslotted` reading changed, only `explicatio-held-against-rock-1967`
(men the rock holds short) was reported, on every seed run.
On 2026-12-31, with the men required to stand still, seed run 0 over 19 clips of files doubled
reported the two clips that stage men held by rock, that one and `explicatio-files-first-rock-2011`, and no other.
A drill still under way, a drill begun at the last sample, a single sample,
and final samples closer than that say nothing of a stall and are not reported.
Whether a stall is meant (men held short against terrain) or a fault is the reader's to judge.
It is only judged while the men stand on the grid whoever stands where
(each man near some place, each place near some man) and still among themselves,
so a scramble, a block with every file reversed or a single rank traded in places is read,
while men walking into a reflow, in transit, or trailing off the grid's end are not.
A headcount drop or a change of who follows whom opens a window until the men settle.
`file_crossing` is the largest share of any one file's men whose route crosses another man's of that file
(or who pass through each other along it) between two judged samples.
Like `path_crossing`, it fails when more than 15% of a file's men do so over two samples running.
The slot-based `shape_residual` verdict is retired:
it read a fold of the grid, and the arcs and corridors laid over it, under the men as a defect,
and `follow_error` reads the same deformation of the men themselves where it is real.
An exemption can only name a metric the analyzer emits, so one keyed on a retired metric is refused.
A dump taken before `relations` existed is not judged by the relational checks.
Facing flutter is the small-amplitude counterpart of whipsaw: a facing that flips back and
forth sample after sample, however small each swing, while marching out of contact.
It fails on more than three reversals in a row, with the samples, and the turns themselves, at most four ticks apart.
A heading that changes each tick reads as steady when every second tick is sampled.
So the close samples of `website/tools/dump-demo-states.sh` stand 1, 2, 1 and 3 ticks apart, over and over (`SPARTA_STATE_DENSE_STEP`).
A search over every such list of up to five gaps found that this one sees nine kinds of flicker of 2 to 6 ticks, whichever tick it starts on.
`snapped_round` reads how far each man's own body turns between two samples less than 30 ticks apart.
It fails when any man turns faster than a man on foot can, 360 degrees a second, in a fight or a rout too.
A clip whose samples lie farther apart is not judged by it, since a man can turn right about between them.
Run it headless over a dump directory:

```sh
"$GODOT_BIN" --headless --path . -s tools/demo/analyze_transcript.gd -- <dump-dir> [--json] [--script <input>] [--ignore-exemptions]
```

Exit `0` = clean, `1` = at least one defect (the verdict lines name the unit, metric, worst
value, threshold, and where to look: `worst_tick` and `first_tick`, below), `2` = unusable input (e.g. the dump wasn't taken with
`SPARTA_DEMO_STATE_FULL=1`), `3` = the script's own `expect`/`defect_exemptions` block is
malformed. `2` and `3` differ in whether anything could have been judged: `2` means the data
is absent, so callers warn and move on, while `3` means an authoring typo stopped the scan
before it computed a single metric -- CI gates on that, since otherwise one bad character in
a declaration would silently disable every check for the clip. Post-contact samples are exempt from the spacing/shape checks --
melee press legitimately compresses a block -- and the sustained checks are
convergence-aware: a long transition (a reshape, a big commanded turn) that steadily
improves toward tolerance is read as healthy, while the same magnitude holding flat or
worsening is a defect.

`worst_tick` is the tick at which a metric's reading was worst, and `first_tick` is the first tick
at which it was past its threshold.
Dump the clip around either to see what the men were doing.
A metric that wants several bad samples in a row can pass and still show a `first_tick`.
A count, such as reversals, is worst when it last rose.
For crossing routes and for speed the tick is the end of the interval they were read over.

Misslot only counts once the men are actually standing in their
places (who a man stands behind is noise mid-transit).

`path_crossing` is the one metric that scores the ROUTE rather than the destination, and it
exists because every other check above is blind in exactly the same place. Misslot is
switched off while a block is in transit, and the sustained checks forgive a series that
steadily converges -- so a reshape that reaches a perfectly correct end state by an absurd
route (men walking clear across their own formation and swapping sides on the way) passes
every one of them. Between two consecutive judged samples this metric removes the block's
own rigid motion, leaving each soldier's travel *within* his formation, and counts the men
whose residual paths cross. An assignment minimizing total travel provably has no crossing
straight-line paths, so the reading measures how far a reshape's slot assignment sits from
optimal rather than standing in for it; a rigid turn or march leaves every residual empty
and cannot register. It deliberately does **not** use the convergence-aware sustain rule,
which would forgive precisely the defect it is built to catch. Sub-floor travel is dropped
first, so ordinary press-jitter cannot accumulate into a verdict.
Routes are read twice: between every two samples,
and again over windows of at least a second (`DemoRouteWindows`).
On samples a few ticks apart a man at a walk never clears that floor,
so without the second reading a clip could pass just by being sampled more closely.
Men on walks of several seconds do not all meet in the same one,
so over those windows the men who cross are also added up over ten seconds:
it fails when more than 15% do so beyond the worst single window.
A man who rides a runner down at any sample of a window is left out of it.
Two men who go one behind the other in one line do not count, although round a bend the second
man's route cuts across the first's: neither came to the other's side.

What it cannot do is read intent. A counter-march, an about-face, and a form-up all move
men across their own block on purpose, and geometry alone does not distinguish a drill
that reorders the ranks deliberately from a reshape that does it by accident. So a script
whose maneuver legitimately trips a metric declares an exemption, naming the units it
covers and stating why:

```json
"defect_exemptions": {
  "path_crossing": {
    "uids": [0],
    "reason": "The exelismos marches files through each other by design; see #123."
  }
}
```

Both fields are mandatory. The `uids` list keeps the claim as narrow as the maneuver
behind it: most clips carry several units, and a metric-wide exemption would forgive every
one of them, including a unit whose failure of that same metric is genuine and unrelated.
The reason is mandatory because an exemption with no argument is indistinguishable from
silencing a real defect, and the point of a deterministic scan is that suppressing it has
to be justified in writing. Exemptions never hide: the verdict still prints, as `EXEMPT`
with its reason attached, and one whose metric has started passing on its own prints as
`STALE` so it gets deleted rather than outliving the problem it was written for. A stale
exemption is reported, not failed -- failing it would redden the very PR that fixed the
underlying defect.

An excused fault counts as a pass, and the last line says how many there are.
To measure whether an exemption is needed, or to compare its figure with another branch, add `--ignore-exemptions`:
each verdict then passes or fails on its own figure.
Take the dump with `SPARTA_DEMO_STATE_FULL=1`.
Without the men's bodies only the `expect` entries are judged, and the analyzer says so.
The PR comment on changed clips lists an excused fault that the base does not have as a new warning.

CI runs this scan on every PR demo (the demo workflow's "Demo defect scan" step, with the
script's own `expect` assertions included) and appends the verdict table to the posted
state-transcript comment; a failing verdict fails the job **after** the GIF and transcript
publish, so the artifacts you need to debug are always there. Run it pre-push with
`tools/check.sh demo_defects` -- it scans exactly the input scripts and replay sidecars
(`demos/*.defects.json`, below) your diff adds or edits.

### Sidecar declarations for a replay clip (`<name>.defects.json`)

`expect` and `defect_exemptions` above are read from the clip's own input script.
A `type=replay` catalog row has no input script:
its `SOURCE` is a played-and-saved replay file (the `replay` field, documented above),
so there is nowhere to put either declaration.
A replay clip that legitimately needs one
(a maneuver that trips a metric on purpose, a platform-dependent reading that needs pinning)
carries a **sidecar file** instead:
same directory as the replay, same basename, `.defects.json` in place of `.json`.
`demos/charge_demo.json` would pair with `demos/charge_demo.defects.json`.
No clip has one at present.

The sidecar holds the two keys documented above, with the identical schema;
the analyzer reads only those two, so a `_comment` key is tolerated and ignored.
It is otherwise structurally unrelated to a replay file, and `DemoRunner` never reads it.
The shared shell helper (`tools/lib/demo-defect-metrics.sh`'s `demo_clip_script_source()`)
hands it to the analyzer via `--script` for a replay row only when the file exists in the tree,
so a replay clip without one behaves exactly as before:
no `expect` or `defect_exemptions` is applied,
and both stay optional once the file exists.

No sidecar ships as an empty starter for `demos/showcase.json` or any other clip.
An empty sidecar changes no verdict,
but it adds a new file that every manifest-less PR's fallback scan has to read.
Create one only when a clip actually has an `expect` or `defect_exemptions` declaration to make,
quoting a measured worst/threshold reading in any exemption's `reason`.

`tools/check.sh demo_defects` gates a changed sidecar locally the same way it gates a changed input script.
It shape-checks the file first (`expect` absent or an array, `defect_exemptions` absent or an object).
A shape failure fails the check,
since a malformed declaration silently disables every metric for the clip.
When this tree carries `tools/demo/DemoStateSink.gd`,
it also drives the paired replay through `DemoRunner.tscn`/`SPARTA_DEMO_REPLAY` for a FULL state dump
and runs the analyzer against it,
exactly like the input-script loop.
On a tree without `DemoStateSink.gd` the sidecar is shape-validated locally only,
and the analyzer pass for a replay sidecar runs in CI's sweep instead.

In a per-PR delta run (`tools/ci/website-demo-defect-delta.sh`),
the PR tree's sidecar declarations are applied to BOTH sides' transcripts,
the same "join the scan on both sides" rule input scripts already follow,
so a sidecar added on a PR also shapes the main-side verdict in that PR's diff.

### Per-tick hash stream (`hash_stream.jsonl`)

Every armed dump run also streams a per-tick, two-tier hash of the sim state into the
same directory (`tools/demo/DemoStateHash.gd`, adapted from 0 A.D.'s replay state hash):
a **cheap** tier every tick (unit + soldier positions, hashed as raw float bits), and a
**full** tier every 20 ticks (the cheap fields plus facings, morale/state/order fields,
the per-soldier hp/prone/stamina arrays, and the replay RNG state). Nothing needs arming
beyond the state dump itself -- the stream rides along wherever `SPARTA_DEMO_STATE` is set.

Two streams from different runs of the same clip localize a divergence to the exact tick
it first appears, replacing an eyeball diff of full field-level dumps:

```sh
"$GODOT_BIN" --headless --path . -s tools/demo/analyze_transcript.gd -- <dump-dir-a>     --compare-hashes <dump-dir-b>
```

Exit `0` = the common tick range is hash-identical, `1` = divergent (the output names the
first divergent tick and tier: a `cheap` divergence is positional, a `full`-only one means
non-position state -- morale, orders, the RNG -- moved first), `2` = a stream is missing.
Compare streams from the SAME dump path (recorder vs recorder, sink vs sink): the two
paths sample the tick at slightly different points in the frame, so their streams are
only comparable to themselves across runs. This is the diagnostic for "when did two runs
of this clip diverge" (local vs CI, headless vs rendered -- both known to drift late in
long battles); it diagnoses drift, it does not fix it.

The **whole-catalog** counterpart drives `website-demo-diff.yml`'s hash-first pre-filter:

```sh
"$GODOT_BIN" --headless --path . -s tools/demo/analyze_transcript.gd -- <base-tree>     --compare-hash-trees <pr-tree>
```

It prints one `HASHCMP<TAB><clip><TAB>SAME|CHANGED|ADDED|REMOVED|UNKNOWN[<TAB>tick<TAB>tier]`
line per clip (robust against Godot's banner, and always exits 0 -- the verdict is per-line).
The CI diff runs this first over both transcript trees: because the every-tick hash stream is a
strict digest, a clip it calls `SAME` is genuinely unchanged and skips the expensive per-tick
`jq` field-level compare entirely, so the field analysis runs only for the clips the hash flagged
-- each reported with its exact first divergent tick and tier. `UNKNOWN` (a tree lacking a stream,
e.g. one predating the hashing) falls back to the full `jq` compare.

### Judging a melee change: perturbed runs

A clip's router and casualty outcomes are one draw from a chaotic fight.
A 0.0001 rad facing nudge flips them, so a hash or defect delta that shows a router breaking later on one clip is not, by itself, evidence of a regression.
For a change to melee dynamics, run `tools/ci/melee-outcome-delta.sh <base-tree> <head-tree> <out-dir>`.
It plays every melee clip on K seeds per side and flags only the shifts in break, contact-break, travel, contact and headcount metrics that are both significant and large.
Then paste its `melee-delta.md` into the PR.
A row it does not flag says little about changes smaller than its minimum detectable change, the change it would catch 80% of the time,
so name the clips and metrics your change is about (`MELEE_DELTA_CLIPS`, `MELEE_DELTA_METRICS`).
The seed comes from `SPARTA_DEMO_SEED_RUN`, which either demo scene accepts.
Leave it unset for a recording: the clip then plays its own seed.
See `tools/README.md`, "Perturbed melee-outcome delta", for the settings and the cost.

### Reproducing a sweep verdict

The weekly absolute sweep (`.github/workflows/website-demo-defect-sweep.yml`,
reporting to the `demo-defect-sweep` tracking issue) judges every catalog clip on the
Linux runner.
A second job of the same run judges the scripted inputs in `demos/inputs` that no catalog row plays,
and reports to an issue of its own.
Both scripts take that set with `SPARTA_DEMO_SET=others`.
A verdict is a pure function of its transcript
plus the analyzer and the clip's `expect`/`defect_exemptions` declarations at the commit
(`DemoDefects` is deterministic),
but a transcript is **not** a pure function of the commit:
the sim is bit-exact only within one build and platform
(`docs/individual-collision-design.md`, decision 4),
and a Windows dump of the same commit diverges from the runner's within the first second,
contact or not.
Measured 2026-09-09 over six clips:
four (`sidestep`, `support`, `cycle_charge`, `showcase`) first differ in the cheap
(positions) tier at tick 21,
`rout_rally` in the cheap tier at tick 61,
and `general_doctrine_reserves` in the full tier at tick 60
(non-position state moved before any position did).
`sidestep` is a lone regiment side-stepping with no enemy in reach;
its gap is sub-`0.01` wu by tick 300,
and melee then amplifies the gap to whole soldiers' positions
(tracked in #1566).
So a verdict row is never reproduced by re-dumping the clip on another machine.
It is reproduced from the runner's own transcript, which every sweep run publishes,
with the checkout at the run's commit so the analyzer and declarations match too:

```sh
# 0. Check out the commit the tracking issue's `Commit:` line names.
#    The analyzer and the clip's declarations are inputs to the row as much as the
#    transcript is;
#    re-judging an old dump with newer code can legitimately differ.
#    (The stored analyzer JSON in the artifact is the historical verdict as judged.)
git checkout <commit>

# 1. The run's artifact, kept 90 days;
#    the tracking issue names the run and artifact.
#    It holds transcripts/ (hash streams and full state dumps, one directory per clip,
#    plus platform.txt), analyzer-json/ (the raw per-clip verdicts) and sweep.md.
#    (the report on the clips that are on no page has an artifact ending in -others)
gh run download <run-id> -R Lacaedemon/sparta -n website-demo-defect-sweep-<run-id> -D /tmp/tx-ci
cat /tmp/tx-ci/transcripts/platform.txt   # os=Linux, the Godot version, the tick cadence

# 2. Re-judge one clip from the runner's dump.
#    At the run's commit this reproduces the row on any platform.
#    (Verified once: CI's six-clip report re-judged on Windows was identical.)
#    The --script argument follows the row's catalog type, exactly as the sweep passes
#    it (demo_clip_script_source in tools/lib/demo-defect-metrics.sh).
#    An input row (`type=input`) takes its own scripted-input file:
"$GODOT_BIN" --headless --path . -s tools/demo/analyze_transcript.gd -- /tmp/tx-ci/transcripts/<clip> \
    --json --script demos/inputs/<clip-script>.json
#    A replay row has no input script.
#    When its sidecar exists -- the catalog SOURCE with .json replaced by
#    .defects.json, e.g. demos/charge_demo.json would pair with
#    demos/charge_demo.defects.json -- pass that:
"$GODOT_BIN" --headless --path . -s tools/demo/analyze_transcript.gd -- /tmp/tx-ci/transcripts/<clip> \
    --json --script demos/<replay-source>.defects.json
#    and when it does not, pass no --script at all:
"$GODOT_BIN" --headless --path . -s tools/demo/analyze_transcript.gd -- /tmp/tx-ci/transcripts/<clip> \
    --json

# 3. To see how far YOUR platform's sim drifts from the runner's on that clip, dump it
#    here and compare the hash streams (first divergent tick + tier).
#    CLIP_SET is the set the report covers: catalog, or others for the scripts on no page.
SPARTA_DEMO_SET=<CLIP_SET> SPARTA_DUMP_CLIPS=<clip> website/tools/dump-demo-states.sh /tmp/tx-local
"$GODOT_BIN" --headless --path . -s tools/demo/analyze_transcript.gd -- /tmp/tx-ci/transcripts/<clip> \
    --compare-hashes /tmp/tx-local/<clip>
```

`SPARTA_DUMP_CLIPS` narrows both the dump and the sweep script to the named rows
(comma-separated), so a one-clip local reproduction costs one clip, not the whole set.
A name that is not in the chosen set stops the script with an error.
When the clip you need is not in the latest sweep's artifact, dispatch a narrowed run
from any branch without touching the tracking issue:

```sh
gh workflow run website-demo-defect-sweep.yml -R Lacaedemon/sparta --ref <branch> \
    -f report=false -f clip_set=<CLIP_SET> -f clips=<clip>[,<clip>...]
```

Its artifact lands on that run under the same name.
Decide anything that turns on a verdict from the runner's transcript, not a local one
-- the local number is fine to report and wrong to gate on.

### State dump wrapper (`dump-state.sh`) and comparator (`compare-demos.sh`)

`tools/demo/dump-state.sh` wraps it, mirroring `capture-frames.sh`:

```sh
tools/demo/dump-state.sh <input-script> <ticks> [out-dir]
```

Concrete command that works on **Windows** (Git Bash), from the repo root:

```sh
GODOT_BIN="C:\Users\you\Documents\apps\Godot_v4.7-stable_win64_console.exe" \
  tools/demo/dump-state.sh demos/inputs/rout-rally.json 8,60,140 /tmp/state
```

On Linux/CI, drop `GODOT_BIN` if `godot` is on `PATH`. No `xvfb-run` needed -- the dump is headless.

`tools/demo/compare-demos.sh` compares two demo state dump runs or checks whether a branch changed simulation behavior relative to a base commit:

```sh
# Compare state and hash streams between two dump directories:
tools/demo/compare-demos.sh --dirs /tmp/state1 /tmp/state2

# Run a demo scenario against a base commit and compare against this branch:
tools/demo/compare-demos.sh demos/inputs/rout-rally.json origin/main 30,60,120
```

Or invoke Godot directly (no wrapper):

```sh
SPARTA_DEMO_INPUT="res://demos/inputs/rout-rally.json" \
  SPARTA_DEMO_STATE="8,60,140" \
  SPARTA_DEMO_STATE_DIR="/tmp/state" \
  "$GODOT_BIN" --headless --path . res://tools/demo/DemoInputRecorder.tscn
```

Then `Read` each `/tmp/state/state_<tick>.json` and assert on the values. As with frame capture,
**pick ticks the demo actually reaches** -- a battle freezes its physics tick when it ends, so a
tick armed past that never fires (the run quits on a wall-clock timeout, warning which snapshots
it managed to write).

### Worked example -- the staged rout

`demos/inputs/rout-rally.json` stages a lone, low-morale (25) player infantry unit of 60 against
two 80-man cavalry that hit it head-on. Dumping at `8,60,140` (and on to `280`) shows the collapse
in exact numbers, no frame-reading required:

- **tick 8** -- `Infantry 1`: `state MOVING`, `morale 25.3`, `soldiers 60`, `engaged false`; the two
  cavalry (`morale 100`, `soldiers 80`) closing, `target_enemy_uid 0` (both targeting the infantry).
- **tick 140** -- `state FIGHTING`, `morale 25.4`, `soldiers 38`, `engaged true`; the weak unit is
  locked in melee and already down a third of its men while the cavalry stay near full.
- **tick 280** -- `morale 19.1`, `soldiers 8`; the unit is nearly annihilated (it's ground down
  before morale reaches the rout threshold of 0).

A reviewer asserts on those values directly -- the low morale, the falling `soldiers`, the
`engaged`/`FIGHTING` transition -- rather than judging a routed-looking sprite from a GIF.

### CI posts the transcript automatically

You don't have to run the dump by hand for a reviewer to see the state -- `demo-video.yml`
does it for every PR whose demo is a **scripted-input** recording (a manifest with an `input`
field). Alongside the GIF/MP4, CI runs the same headless dump for the same input script, at the
ticks the script already cares about (its `state` list, else its `frames` list, else a default
`8,60,140`), then posts two things:

- **A compact per-tick table in a PR comment** -- a `🔬 Per-tick state transcript` heading with
  one table holding a row per unit per dumped tick (tick / State / formation / order mode / morale /
  soldier count / centroid), and a link to the full JSON.
  The table is capped at a byte budget so the comment stays under GitHub's 65,536-character limit.
  When a dense `state` list (per-tick sampling, say) would overflow it, a head block and a tail block of rows are kept, each about half the budget, and one marker row between them names the omitted ticks.
  The linked JSON always holds every tick.
  It's a **comment**, not part of the description, because
  it's large technical detail most reviewers don't need at a glance; the description (where the
  GIF lives) links to it. Both a human reviewer and the `@claude` review bot read PR comments
  directly -- the bot reviews the PR thread and diff, not the media branch, so this is what makes
  the transcript actually reach it.
- **A link to the full JSON** -- `Full machine-readable state transcript (JSON)`, the complete
  per-tick snapshots (every field, including `soldier_summary`) published next to the GIF/MP4 on
  the `demo-media` branch for detail.

The `claude-code-review.yml` reviewer is told to prefer this transcript over the video clip when
verifying behaviour.

It's **best-effort**, like the MP4 encode: a dump failure never blocks the GIF or fails the job --
the demo just posts without a transcript. It applies only to scripted-input demos; a **replay**
records via `DemoRunner`, which has no state-dump path, so
it posts the clip alone.
A `"skip": true` manifest posts neither clip nor transcript.

The summary block is built by [`../tools/ci/state-transcript-summary.sh`](../tools/ci/state-transcript-summary.sh),
which merges the per-tick `state_<tick>.json` files into one JSON and renders the markdown table.
Its optional fourth argument sets the table's byte budget (default 45000).

## Getting a replay that shows your change

Replays are the project's deterministic seed-plus-orders logs (see
[`../REPLAY.md`](../REPLAY.md)). Two ways to produce one:

1. **Play it.** Run the game, play a battle that demonstrates your change, then
   grab the saved file from `user://replays/` (on Linux:
   `~/.local/share/godot/app_userdata/sparta/replays/`) and commit it under
   `demos/`. Point `replay` at it. This is how you show *specific tactics* (a
   flank charge, a rout, a new ability).
2. **Seed-only.** For changes visible in any battle (unit art, HUD, balance),
   `demos/showcase.json` is a ready-made deterministic auto-battle (seed `12345`,
   no orders). Copy it and change the seed if you want a different battle.

A replay only reproduces on the **same build**, which is exactly the point here --
CI replays it against *your PR's* build, so the clip reflects your change.

### Camera moves (presentation track)

A replay also records the **camera** -- pan and zoom over time -- as a presentation
track alongside the orders (see [`../REPLAY.md`](../REPLAY.md)). When CI records the
clip it drives the camera from that track, so a recorded session **pans and zooms
exactly as it was played**. This is how to show a change that only appears at a
non-default camera -- e.g. the zoomed-in soldier figures: record a battle while you
zoom into the clash, and the clip zooms in too. `demos/camera-showcase.json` is a
ready-made example (an auto-battle that zooms into the melee and back out).

A demo can also **open already zoomed in or panned** -- the clip starts on the
track's first keyframe (the recorder snaps to it before the first frame), so you
don't have to begin every demo on the wide default view.

The track is cosmetic and additive: a replay with no camera track (every older
recording, and hand-authored scenarios) plays with the default static camera, so
nothing here changes existing demos.

**Raise the framerate for a moving camera.** The defaults (`fixed_fps` 30, GIF
`fps` 12) are tuned for static-camera battle demos, where only the units move
slowly. A panning/zooming camera looks choppy at 12 fps, so for a camera-motion
demo bump the manifest -- e.g. `"fixed_fps": 60, "max_frames": 600, "fps": 30` --
to record at the full physics-tick rate and output a smooth 30 fps GIF (at the
cost of a larger file). The manifest here uses those values.

### Order markers (what was commanded)

During a demo recording the clip also draws the **player's orders** over the
field, so a viewer sees *what was commanded*, not only the resulting moves: a
green dashed path with a destination ring (plus dots for shift-waypoints) for a
move, and a red line with a crosshair for an attack. It's driven from the orders
already in the replay, so any scenario with player orders shows them
automatically -- no manifest field to set. The overlay is recording-only: in-app
**Watch Replay** keeps orders on the hold-Space survey, unchanged.

The clip also replays the player's **mouse**, captured into the replay's `pointer`
track (see `REPLAY.md`): the cursor reticle, yellow edges on the men of the selected
regiments, the multi-select drag-box, a pulse ringing out where each order is issued,
and a label + tint on the cursor when a stance is armed. It's captured live while a
battle is recorded -- same as the orders and camera -- so playing and saving a replay
records your real mouse for free (`demos/scenarios/pointer-demo.json` is one such
recording). Replays without a pointer track simply show no cursor overlay.

The clip also flashes the **keyboard hotkeys** you pressed, captured into the replay's
`keys` track: each gameplay hotkey (stances, `T` formation, `[`/`]` line width, merge,
control groups) pops up as a labelled chip by the cursor and fades over ~0.7 s, so a
keyboard-driven change reads on screen rather than happening invisibly
(`demos/scenarios/resizable-widths.json` is one such recording). Like the pointer track
it's captured live and back-compatible -- replays without a keys track show no chips.

## Hand-authoring a scenario

You can also write a replay JSON by hand -- a **scenario** -- to stage a specific
clash deterministically, rather than recording one by playing. The files under
`demos/scenarios/` (and `charge_demo.json`, `clash.json`)
are built this way. A scenario is an ordinary replay file (see
[`../REPLAY.md`](../REPLAY.md) for the schema): a `seed` plus a list of `orders`,
each stamped with the physics `tick` it fires on.

To get the timing right you need the default battle's layout. A standard 5v5
(seed `"12345"`, no campaign) spawns these units, by `uid`:

| Unit | Team 0 (player, top, front rank on `y=300`) | Team 1 (enemy, bottom, front rank on `y=660`) |
| --- | --- | --- |
| Spearmen | 0 | 5 |
| Infantry | 1 | 6 |
| Archers | 2 | 7 |
| Cavalry | 3 | 8 |
| Cavalry | 4 | 9 |

The field is `Rect2(0, -960, 1600, 2680)`,
and each block's front rank stands on its line,
so the fronts start **360 wu** apart and every block's depth runs back from its line.
Unit centres therefore sit behind the lines:
team 0's Spearmen, Infantry, Archers and Cavalry at y = 232.5, 237, 192 and -180,
and team 1's mirrored about y = 660, at 727.5, 723, 768 and 1140.
Every block opens inside the close-tier band
(`FormationTier.DEMOTE_RANGE`, measured edge to edge) from the first tick.
The horizontal spacing is no longer a flat 150 px per unit (issue
#677: a flat spacing let a wide LOOSE-order Archers regiment overlap its
Infantry neighbour) -- each adjacent pair's gap widens to fit their actual
formation widths, the bodies of their outer men counted, so the standard 5v5's `x` positions are:

| uid | Type | `x` |
| --- | --- | --- |
| 0 / 5 | Spearmen | 91.0 |
| 1 / 6 | Infantry | 271.0 |
| 2 / 7 | Archers | 631.0 |
| 3 / 8 | Cavalry | 1030.5 |
| 4 / 9 | Cavalry | 1379.5 |

Cavalry rows sit on their own wider grid pitch (2.0 m between files, 6.0 m
between ranks at the Normal default; 1 m x 3 m when packed Tight), and the
foot regiments now stand at the 2x pyknosis default rather than the old
synaspismos floor -- the line re-spaced around those wider blocks, which is
why every unit's `x` shifted from an earlier table (452.0 / 602.0 / 781.99 /
978.93 / 1148.09).
They shifted again (from 120.0 / 291.0 / 641.99 / 1026.92 / 1356.09)
once the gaps counted the outer men's bodies.
A scripted click aimed at a unit must use the coordinates above; a click at a
unit's old position can land in dead ground and silently select nothing (see
the input-script contract's warning about silent no-op gestures).

Each unit's sprint speed is stated
in the loadout in **metres/second** (`sprint_mps`); effective px/s is
`sprint_mps x WORLD_UNITS_PER_METER` (`20`) `x SPEED_SCALE` (`1.0`):

| Unit | sprint speed (m/s) | effective px/s |
| --- | --- | --- |
| Spearmen | 2.8 | 56 |
| Infantry | 4.0 | 80 |
| Archers | 4.5 | 90 |
| Cavalry | 8.5 | 170 |

**Only team 1 advances on its own.** The enemy AI (`Battle.gd` →
`_run_enemy_ai()`) walks each idle enemy toward the nearest player unit. Team 0
units stay put until you order them, so a scenario that needs the player line to
engage **must** issue a move (or attack) order early -- for example the tick-12
order in `demos/scenarios/line-relief.json` and `charge_demo.json`. Forget it and
the clip records the player line standing still while only the enemy closes.

With both sides closing over the 580 px gap, a head-on meet takes roughly
`580 / (sum of the two effective speeds)` seconds: about 5.2 s for
spearmen-vs-spearmen (`56 + 56`), about 1.7 s for cavalry-vs-cavalry (`170 + 170`)
-- and substantially longer when either side only walks (the enemy AI's default
advance pace), so budget windows from the walk speeds, not the sprint table.
These are approximations -- the enemy AI re-targets only every `ai_period` (default 1 s),
and cavalry carry a 0.3 s order-response delay -- so work the timing out on paper
**before** spending a CI run on it; a mistimed scenario silently records the
wrong moment.

Note that `max_frames` counts **output video frames at `fixed_fps`**, not physics
ticks: at the default 30 fps, 480 frames ≈ 16 s and 600 ≈ 20 s.

**`camera`/`max_frames` and `state`/`frames` ticks live on two different tick bases --
author each against the right one.** The recorded clip (`--fixed-fps` from the
manifest, default 30) and a state/frame dump (`dump-state.sh`/`capture-frames.sh`,
which never pass `--fixed-fps` and so run at the project's default 60 physics
ticks/second) are two *separate* Godot runs of the same input script. Sim behavior
(morale recovery, rout timers, movement) is driven by real elapsed seconds via
`delta`, so it converges at the same wall-clock moment either way -- but the tick
*count* that moment falls on differs by the ratio of the two rates (a `fixed_fps: 30`
recording needs half as many ticks to reach a given real-time point as a 60 Hz state
dump does). Concretely: author `camera` keyframes and reason about `max_frames`
against the manifest's own `fixed_fps`; author `state`/`frames` ticks (and any tick
numbers you verify with `dump-state.sh`/`capture-frames.sh`) against the default 60
Hz -- don't reuse one script's `state` tick numbers as if they were also valid
`camera` tick numbers, or vice versa. A `scenario`-only demo with no `steps` (like
`demos/inputs/morale-recovery.json`) only has `camera` on the recording-basis side,
since there are no player-input ticks to fall out of sync between the two runs.

A script that runs the battle faster (F8) covers more ticks than its film length says.
Give it a `covers_ticks` field with the last tick the film reaches.
The tools that sample every website clip read it, so they follow the clip to its end.

## When it runs

- On any same-repo PR that touches `scenes/`, `scripts/`, `assets/`, or
  `project.godot` (a "user-visible change"). Docs/CI/test-only PRs don't trigger it.
  Fork PRs are excluded because CI needs write access to push the clip to the
  `demo-media` branch.

- **A manifest is required on those PRs.**
  CI records the clip your `demos/demo.<slug>.json` names.
  Without a manifest the check fails with a message saying what to add.

- **Unless you opt out.** A manifest with `"skip": true` posts a short note
  instead of a clip -- see below.

## No clip applies

Some user-visible changes genuinely can't be shown by the recorded-battle pipeline:
a **paused-overlay** interaction (e.g. previewing a queued waypoint while the sim is
paused), an **editor-only** tool, or a change that's visible only through input the
replay format doesn't capture. In those cases a generic showcase clip is worse than
nothing -- it shows an unrelated battle and implies it's a demo of your change (see
issue #75).

To say so, commit a `demos/demo.<slug>.json` that opts out:

```json
{
  "skip": true,
  "reason": "Previews a queued waypoint in the paused Space overlay -- a paused-overlay interaction the recorded-battle pipeline can't capture."
}
```

CI records nothing and upserts the demo section of the PR **description** with an
honest note (`🚫 No gameplay clip for this PR -- <reason>`) rather than a misleading
GIF. Only use this when the change really can't be filmed -- for anything visible in
a normal battle, a tailored clip is far better.

## Still images for static features

A recorded battle is the right tool for *motion* -- a charge, a rout, an ability
firing. For **static** changes a single labelled frame is clearer: a new
**interface/menu/HUD**, **new or improved art**, a layout or visual-polish change.
For those, post informative **image(s) in the PR description** (the body), in
addition to a clip when motion also matters -- a reviewer then judges the change at a
glance without opening media.

### Producing the PNG

- **Battle-visible art** (units, HUD, effects): record as usual with the launcher
  command from [Trying the launcher locally](#trying-the-launcher-locally), then pull
  a single frame out of the AVI:

  ```sh
  ffmpeg -ss 5 -i /tmp/demo.avi -frames:v 1 demos/shots/your-change.png
  ```

  `-ss 5` grabs the frame ~5s in; pick a moment that shows your change.

- **A new menu/HUD/screen** the replay-driven battle doesn't reach: run that scene
  under Xvfb and save a viewport screenshot from a short throwaway script -- after the
  frame draws, call

  ```gdscript
  get_viewport().get_texture().get_image().save_png("res://demos/shots/your-change.png")
  ```

  Crop or scale with ffmpeg or an image tool afterwards if needed.

### Posting it

Commit the PNG under `demos/shots/` on your PR branch (create the dir if needed),
then embed it in the **PR description** by raw URL with a caption:

```md
![What changed](https://github.com/lacaedemon/sparta/raw/COMMIT_SHA/demos/shots/YOUR_IMAGE.png)
```

Use the **commit SHA** (immutable) so the image keeps rendering after the branch is
deleted on merge -- a branch-name URL works while the PR is open but breaks once the
branch is gone. The PNG is committed in-repo, so it's permanent in `main` after merge.

This is independent of the `demos/demo.<slug>.json` manifest: the manifest drives the CI
gameplay **clip**, which CI itself inserts into the PR **description** (see
[Where the GIF lives](#where-the-gif-lives)), while these images live in the same
**description** but you add them yourself, by hand, outside CI's marked section. For
a static UI a battle can't film, combine them -- opt the clip out with `"skip": true`
(see [No clip applies](#no-clip-applies)) and post a still in the description instead.

## Where the GIF lives

The GIF (and the MP4 -- see [Sound](#sound)) is pushed to a long-lived
**`demo-media`** branch and embedded/linked by raw URL. This deliberately avoids
committing to your PR's own branch: it never disturbs the PR's required status
checks, and the clip keeps working after the PR branch is deleted on merge. CI
upserts it into the PR **description** between `<!-- sparta-demo -->` /
`<!-- /sparta-demo -->` markers, replacing only that section in place on each push
(no spam, and the rest of your description is left untouched) -- see
[`tools/ci/upsert-pr-body-section.sh`](../tools/ci/upsert-pr-body-section.sh). The
filename carries the commit SHA so GitHub never shows a stale cached frame.

Every PR pushes to that one branch, and
[`tools/ci/publish-demo-media.sh`](../tools/ci/publish-demo-media.sh) does it.
It reads only the list of clips already there, never the clips themselves,
so the time in which another PR can get in between is a second or two.
When one does, it tries again on the new tip.

## Sound

The inline preview is a GIF (it plays once and freezes on the final frame), and
**GIF can't carry audio** -- so the clip you see in the description is silent. The
workflow also encodes an **MP4 with sound** (Godot's Movie Maker captures the game's
audio into the recording; the GIF step just drops it) and links it under the GIF as
*"watch with sound"*. Click it to play the clip with audio, pause, and scrub. SFX
are off by default in-game, so whichever recorder runs turns them on for the recording
([`../tools/demo/DemoInputRecorder.gd`](../tools/demo/DemoInputRecorder.gd) for scripted
input, [`../tools/demo/DemoRunner.gd`](../tools/demo/DemoRunner.gd) for a replay) -- that's
how the MP4 ends up with the battle's sound.

Why a GIF plus a link, and not an inline player: GitHub renders an inline, playable
`<video>` **only** for files uploaded through its browser-only attachment CDN
(`user-attachments` / `user-images.githubusercontent.com`), which needs a logged-in
session and is unreachable from CI. A `<video>` tag or bare link pointing at our
`demo-media` raw URL renders as a dead/greyed player or a download. Linking the
poster to the MP4's blob page (so a click opens GitHub's file-view player) works on
desktop but **not on mobile** -- the blob-view video player doesn't play there -- so
an inline GIF (which renders everywhere, including mobile) plus a click-to-play MP4
link is the honest best CI can post. The
recorder force-enables SFX, so the MP4 is silent only if no sound events happen to
fire during the recorded battle.

## Trying the launcher locally

```sh
godot --headless --import        # once, to import the project
SPARTA_DEMO_REPLAY="res://demos/showcase.json" \
  xvfb-run -a godot --rendering-driver opengl3 \
  --write-movie /tmp/demo.avi --fixed-fps 30 --quit-after 300 \
  res://tools/demo/DemoRunner.tscn
# Silent, play-once GIF (inline preview; -loop -1 = no infinite loop):
ffmpeg -i /tmp/demo.avi -vf "fps=12,scale=640:-1:flags=lanczos" -loop -1 /tmp/demo.gif
# MP4 with sound (the AVI already holds the audio track):
ffmpeg -i /tmp/demo.avi -vf "scale=640:-2:flags=lanczos" \
  -c:v libx264 -pix_fmt yuv420p -profile:v high -movflags +faststart -c:a aac -b:a 128k /tmp/demo.mp4
```

[`../tools/demo/DemoRunner.gd`](../tools/demo/DemoRunner.gd) is the headless entry
point: it arms replay playback from `SPARTA_DEMO_REPLAY`, then switches to the
battle scene while Movie Maker records. It's tooling only -- it changes no
simulation code.
