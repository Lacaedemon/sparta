# The C++ library

Some of the per-man simulation can run in C++, through Godot's GDExtension.
It is there for speed alone.
The battle is the same bit for bit with the library and without it.

The library is optional.
The game opens and plays without it, on the scripts, and needs no compiler.

## Build it

You need CMake 3.17 or later, a C++17 compiler, Python 3, git and Godot 4.7.
On Windows, install the "Desktop development with C++" part of Visual Studio, and use Git Bash.

```sh
tools/native/build.sh            # build it into addons/sparta_native/
tools/native/build.sh --remove   # take it out again
```

The first build fetches [godot-cpp](https://github.com/godotengine/godot-cpp), the engine's C++ bindings,
at the version pinned in `CMakeLists.txt`.
Git ignores both the library and its build tree.
Restart the editor after a build.

**Build it again after you pull.**
The build notes which scripts, which C++ and which build settings it was made from.
Where they have changed since, the game says so once, and runs on the scripts until you build again.

Set `SPARTA_NATIVE=0` to run on the scripts alone with the library built.

## What runs in it

| Script | C++ |
| --- | --- |
| `PushBackPairs._pairs`, which finds each man's neighbours | `src/pairs.cpp` |
| `PushBackStopShort._stop_short`, by which men stop short of men in their way | `src/stop_short.cpp` and the files it calls |
| `SoldierBodies.step`'s loop over the men, by which each walks to his place | `src/men_step.cpp` |
| `SoldierBodies._separate_same_unit` and `_standoff_pairs`, by which men of one unit keep apart | `src/standoff.cpp` |
| `SoldierSteering._steer_pairs`, by which men of friendly units that crowd each other steer apart, and the grid it reads (`SoldierSpatialHash`) | `src/steering.cpp` |
| `SoldierKeeping.places` and `carried`, and `DressOnTheLine.read`, by which each man reads his place on the men he keeps on | `src/keeping.cpp` |
| `PushBackFelt._touching` and `_lists`, by which each man feels the comrades against him | `src/felt.cpp` |
| `SoldierPressStop.settle`, by which men held fast stop the men behind them, `PushBackComrades._meet`, by which comrades who run into each other go on together, and `PushBackGround._keep_on_ground`, by which no blow carries a man off the field | `src/stops.cpp` |
| Two sums over every man: where his slot lies (`SoldierSlotsLaidOut`), and how he gets his breath back (`SoldierBodies.step`) | `src/keeping.cpp` |
| Which men stand near rock, trees or boulders (`SoldierBodies`, `StepRound.hold`) | `src/standoff.cpp` |

`scripts/NativeBodies.gd` hands the men's step over.
It leaves a unit's rare cases to the script:
men who chase, pull up, ride home or follow another man, units on a map with a river,
and a unit that brakes harder than it speeds up.

The rest of the push-back and of the men's step still run in the scripts.
The clips on the website are recorded on the scripts.

## Ship it

The release workflow builds the library on Windows, Linux and macOS.
`tools/native/ship.sh` then has the exports carry it,
and `tools/native/check-export.sh` starts a battle in the exported Linux game and checks that the library runs.
The "C++ library" workflow tries both on every pull request.

The committed export presets leave the library out, so an export you make yourself runs on the scripts.
An exported game cannot tell an old library from a new one.

## Rules for the code here

- **The script is the rule, and the C++ is a copy of it.**
  Change both in the same pull request.
  Each script file or function with a copy here says so in its comment.

- **Same sums, in the same order.**
  A GDScript `float` has 64 bits, and a `Vector2` holds two of 32.
  So work out a `float` in `double`, use godot-cpp's `Vector2` as the script does,
  and widen what `length()`, `dot()` and the like return before you reckon with it.

- **No fast maths.**
  `CMakeLists.txt` forbids the compiler to fuse or reorder sums, which would change the last bits.

- **Count the same work.**
  Where the script adds to `SimOps`, the C++ hands back the same count.

- **Take constants from the script** that owns them, through `configure`, rather than write them twice.

## Check it

```sh
tools/native/same-battle.sh demos/inputs/ranks-close-up-behind-the-fight-2491.json 480
```

This fights one scripted battle twice, with the library and without it,
and compares hashes of the two:
every man's position on every tick, and his facing, health and the like on every twentieth.
It fails if the library did not run.

`test/unit/test_native_push_back.gd` settles sixty made-up crowds both ways and compares them byte for byte.
`test/unit/test_native_bodies.gd` steps 160 made-up blocks both ways and does the same.
`test/unit/test_native_steering.gd` crowds a few units together sixty times and steers their men both ways.
`test/unit/test_native_keeping.gd` has the men of made-up blocks read their places both ways.
`test/unit/test_native_stops.gd` ends the contact of eighty made-up crowds both ways.
`test/unit/test_native_battles.gd` fights two small battles on orders both ways.
The "C++ library" workflow builds the library on Linux, Windows and macOS, and runs those tests,
the rest of the push-back's, the men's step's and the steering's tests, and four battles fought both ways.

## Move another pass

1. Profile a big battle, and pick the pass that takes the longest.
2. Port it here, and call it from the script through `scripts/NativeSim.gd`, with the script's own code left as it is.
3. Add a test that runs both on the same made-up input.
4. Fight several battles both ways with `same-battle.sh`.
