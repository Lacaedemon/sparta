# Ground photograph credits and licensing

All seven photographs are textures from **[Poly Haven](https://polyhaven.com)**,
which releases its assets under **CC0 1.0** ([licence page](https://polyhaven.com/license)):
free to use, change and share, with no credit required.
We name the source anyway.

CC0 1.0: <https://creativecommons.org/publicdomain/zero/1.0/>

| File | Source | Painted as |
| --- | --- | --- |
| `grass_ground.jpg` | <https://polyhaven.com/a/grass_ground> | dry grass |
| `forrest_ground_01.jpg` | <https://polyhaven.com/a/forrest_ground_01> | green grass, brush, undergrowth |
| `forrest_ground_03.jpg` | <https://polyhaven.com/a/forrest_ground_03> | the floor of a wood |
| `aerial_rocks_02.jpg` | <https://polyhaven.com/a/aerial_rocks_02> | rock nobody can cross |
| `brown_mud_03.jpg` | <https://polyhaven.com/a/brown_mud_03> | bog |
| `sand_01.jpg` | <https://polyhaven.com/a/sand_01> | loose sand |
| `river_small_rocks.jpg` | <https://polyhaven.com/a/river_small_rocks> | river beds and banks, stony ground, tracks |

## Changes

Each is the 1K colour map, saved again at 512 x 512 (`aerial_rocks_02.jpg` at 1024 x 1024).
`assets/shaders/photo_ground.gdshader` recolours them as it paints.

The `.import` files beside them are kept in git on purpose:
they ask Godot for lossy storage, which keeps the download small, and for mipmaps.
