# Sparta documentation site

The source for Sparta's [Quarto](https://quarto.org/) website, published to GitHub
Pages at **<https://lacaedemon.github.io/sparta/>**.

It's pure-markdown Quarto -- every page is a plain `.qmd`, so building it needs only
the Quarto CLI (no R, no Python). Templated on
[d-morrison/qwt](https://github.com/d-morrison/qwt), trimmed to the website essentials.

## Build & preview locally

```bash
cd website
quarto preview      # live-reloading local server
quarto render       # one-shot build into website/_site
```

The pages re-present content whose source of truth lives in the repo root
(`README.md`, `PLAN.md`, `REPLAY.md`, `ASSETS.md`, `docs/`). Each page links back to
its source -- keep them in sync when the originals change.

## Quarto extensions

`_extensions/` holds the site's Quarto extensions, installed with `quarto add` and
**committed as plain files** in the `_extensions/<publisher>/<name>/` layout that
`_quarto.yml` references by `<publisher>/<name>`.

Checking them in is what Quarto asks for: extensions are
[treated as source code](https://quarto.org/docs/extensions/managing.html) so the
project renders far into the future without depending on an external package
manager still being reachable. They are deliberately **not** submodules -- a
submodule would reintroduce exactly the fetch dependency that checking the files
in exists to avoid.

| extension | upstream | installed with | vendored at |
|---|---|---|---|
| `d-morrison/equation-anchors` | [d-morrison/equation-anchors](https://github.com/d-morrison/equation-anchors) `9d0ff89` | `quarto add d-morrison/equation-anchors` | `_extensions/d-morrison/equation-anchors/` |

To refresh one, re-run its `quarto add` command and update the pinned commit above
so the recorded version stays accurate.

## Demo clips

The `<video>` embeds point at `media/showcase.mp4` and `media/clash.mp4` (with
`.jpg` posters). These are **not committed** -- they're recorded fresh at deploy time
by [`.github/workflows/publish-site.yml`](../.github/workflows/publish-site.yml),
which runs:

```bash
website/tools/record-demos.sh website/media
```

That plays deterministic replays back headlessly via Godot's Movie Maker and encodes
them with ffmpeg (the same pipeline as `demo-video.yml`). To record them locally you
need a Godot 4.7 binary and ffmpeg:

```bash
# macOS example:
GODOT_BIN="/Applications/Godot.app/Contents/MacOS/Godot" \
  website/tools/record-demos.sh website/media
quarto preview      # now the clips show locally
```

Set `SPARTA_RECORD_CLIPS` to a comma-separated list of clip names to record only those.

If the clips are absent (e.g. a plain local render), the `<video>` elements simply
show their poster / fallback text -- the site still builds fine.

To feature a **specific tactic** (a flank charge, a rout), play that battle in-game,
copy the saved replay from `user://replays/` into `demos/`, and add a row to the
`DEMOS` list in `website/tools/demo-catalog.sh` (shared by `record-demos.sh` and the
per-PR state-transcript diff, so a new clip joins both automatically).

## Deployment

Pushing to `main` (touching `website/**` or game code) triggers `publish-site.yml`.
Its `demos` jobs record the clips in parallel, each taking a share of the catalog.
Its `demo-media` job gathers them into one artifact.
A clip that could not be recorded keeps the copy the live site has.
The run then fails and an issue is filed, but the site still deploys.
If the clips cannot be gathered at all, nothing is deployed and the live site stays as it is.
The `publish` job calls the shared reusable workflow
[`Morrison-Lab/gha/.github/workflows/quarto-publish.yml@v2`](https://github.com/Morrison-Lab/gha),
which pulls that artifact into `website/media`, renders the Quarto project, and
deploys to the `gh-pages` branch. The render/deploy logic lives in `gha` (reused
across SERG Quarto repos), not hand-rolled here.

**One-time repo setup:** Settings → Pages → *Build and deployment* → Source =
**Deploy from a branch**, branch `gh-pages` / `(root)`.
