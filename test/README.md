# Tests

Unit tests use [GUT](https://github.com/bitwes/Gut) (Godot Unit Test), pinned to
**v9.7.0** (the Godot 4.7 release).

GUT itself is **not committed** to this repo -- CI vendors it at run time and you
install it locally the same way:

```sh
git clone --depth 1 --branch v9.7.0 https://github.com/bitwes/Gut.git /tmp/gut
mkdir -p addons && cp -r /tmp/gut/addons/gut addons/gut
```

## Running

Headless (what CI runs -- see `.github/workflows/godot-ci.yml`):

```sh
godot --headless --fixed-fps 60 -s addons/gut/gut_cmdln.gd -gdir=res://test -ginclude_subdirs -gexit
```

`--fixed-fps 60` runs one physics tick per frame, as fast as the machine can step.
Without it Godot paces physics to the wall clock,
so a test that plays a battle takes as long as the battle does.
To run one file, replace `-gdir=res://test -ginclude_subdirs`
with `-gdir= -gtest=res://test/unit/<file>.gd`.

A run counts only if it ends with GUT's totals (the `Scripts`, `Tests` and `Passing Tests` lines).
Without them it was cut short, whatever its exit status;
`tools/check.sh test` checks this for you.

CI runs the suite in parallel parts:
[`tools/ci/coverage-shards.sh`](../tools/ci/coverage-shards.sh) assigns each test script to one part,
and each part runs `tools/check.sh test` with `SPARTA_CHECK_TEST_LIST`.

Or, in the editor, enable the GUT plugin (**Project → Project Settings →
Plugins**) and use the GUT bottom panel.

Or run [`tools/check.sh`](../tools/check.sh) (no args), which vendors GUT on
demand and runs the suite alongside the project's other CI checks -- see
[`tools/README.md`](../tools/README.md).

## Layout

```
test/
  unit/        fast, isolated tests of game logic (test_*.gd, extends GutTest)
```

Test files must be named `test_*.gd` and extend `GutTest`.

## Coverage

Line coverage is measured with
[`jamie-pate/godot-code-coverage`](https://github.com/jamie-pate/godot-code-coverage)
(its `godot4` branch), committed under [`../addons/coverage/`](../addons/coverage/)
and pinned to commit `9c8d4a9`. Unlike GUT, the coverage addon **is** committed --
it is small, has no releases to pin a tag against, and reviewers can see the exact
instrumented code in the diff.
The local deviations from that pin are listed in a comment next to
`DEBUG_SCRIPT_COVERAGE` in `Coverage.gd`:
that debug constant set to `0`
(so instrumenting the tree doesn't dump every script's source into the logs),
and a block-counting fix
(`_strip_trailing_comment` and the `_erase_string_literals` port from upstream `main`)
so a bracket inside a trailing comment or a string literal
cannot leave the rest of a file uninstrumented.
`test/unit/test_coverage_addon.gd` guards that fix against
`test/fixtures/coverage_trailing_comment_bracket.gd`.

Two GUT hooks drive it:

- [`pre_run_hook.gd`](pre_run_hook.gd) instruments `res://scripts` before the suite runs.
- [`post_run_hook.gd`](post_run_hook.gd) writes an `lcov.info` report afterward.

Run coverage locally the same way CI does
(see [`.github/workflows/test-coverage.yml`](../.github/workflows/test-coverage.yml)),
or via `tools/check.sh coverage`:

```sh
COVERAGE_LCOV_FILE=res://coverage/lcov.info \
  godot --headless --fixed-fps 60 -s addons/gut/gut_cmdln.gd \
    -gdir=res://test -ginclude_subdirs -gexit \
    -gpre_run_script=res://test/pre_run_hook.gd \
    -gpost_run_script=res://test/post_run_hook.gd
```

CI runs the suite in parallel shards instead of one run:
[`tools/ci/coverage-shards.sh`](../tools/ci/coverage-shards.sh) assigns each test script to a shard,
each shard runs `tools/check.sh coverage` with `SPARTA_CHECK_COVERAGE_TEST_LIST`,
and [`tools/ci/merge-lcov.sh`](../tools/ci/merge-lcov.sh) sums the shards' reports into one.

The slowest battle tests play fewer cases or ticks under coverage
([`helpers/coverage_length.gd`](helpers/coverage_length.gd)).
The plain run in [`godot-ci.yml`](../.github/workflows/godot-ci.yml) always plays them in full.
When you shorten another test,
check that the lines the full test covers are still covered,
by the short test or by the rest of the suite.

The report lands at `coverage/lcov.info` (git-ignored). CI uploads it to Codecov
in a **separate, non-gating** job, so a coverage dip never blocks a PR; the fast
gate stays in `godot-ci.yml`.

Two known limitations, both inherent to the instrumenter:

- **Autoloads are excluded.** `Settings`, `Replay`, and `Sfx` are already
  instantiated before the pre-run hook fires, so reloading their scripts to
  instrument them is unreliable; `pre_run_hook.gd` skips them.
  Each autoload is a thin wrapper whose logic lives in instrumented helpers
  (Sfx: `scripts/SfxSynth.gd`;
  Settings: `scripts/SettingsStorage.gd` and `scripts/SettingsKeybindings.gd`;
  Replay: `scripts/ReplayOrders.gd`,
  `scripts/ReplayOrderEntry.gd`,
  `scripts/ReplayCameraTrack.gd`,
  `scripts/ReplayPointerTrack.gd`,
  `scripts/ReplayKeyTrack.gd`,
  `scripts/ReplayTimeScaleTrack.gd`,
  `scripts/ReplayStorage.gd`,
  `scripts/ReplayCodec.gd`,
  and `scripts/ReplayDecoder.gd`).

- Instrumentation reloads each script with injected line counters, so the
  coverage run is a little slower than the plain `test` job -- another reason it
  runs separately.
