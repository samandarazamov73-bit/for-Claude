# New York City: The Living Metropolis

District 1: Lower Manhattan, both rivers, the Brooklyn waterfront and the two bridges, in native Godot 4 (GDScript).

![Reference view](docs/reference_view.jpg)

## Run it

1. Install **Godot 4.5.1** or a later 4.x (standard build, Apple silicon).
2. In the Project Manager choose *Import* and select `nyc_metropolis/project.godot`. The first import takes a moment.
3. Press **F5**.

The project uses the Mobile renderer. To try the fallback, start Godot with `--rendering-method gl_compatibility`.

| Input | Action |
|---|---|
| Drag | Look around |
| Wheel, pinch | Zoom |
| W A S D, Q / E | Move, down / up |
| Shift | Faster |
| 1 2 3 4 | Reference aerial, exploration, building inspection, street level |
| R | Back to the reference view |
| Space | Pause the simulation |
| Tab | Settings |
| F3 | Performance monitor |
| H | Hide the help line |

## Measure it on your Mac

No frame rate has been measured on an M1 yet. This flies a fixed route for a minute and prints real numbers:

```
/Applications/Godot.app/Contents/MacOS/Godot --path nyc_metropolis -- --preset=1 --bench=60
```

`--preset` is 0 low, 1 medium, 2 high. `scale` and `auto_step` in the result show whether automatic quality had to step down.

## Test it

`tests/run.sh /path/to/Godot` runs four behaviour suites (traffic, people, streaming, systems) without a window in about 20 seconds.

## Layout

| Folder | Content |
|---|---|
| `scripts/` | `core` world, quality, data. `city` streaming. `sim` traffic, people, vessels, street life. `env`, `camera`, `audio`, `ui` |
| `shaders/` | One shader per surface family, with shared sunlight code |
| `assets/` | Everything the game loads; nothing is fetched at run time |
| `tools/pipeline/` | Python that turns open map data into meshes, maps and models |
| `bake/` | Converts pipeline output to Godot resources |
| `docs/`, `PROGRESS.md`, `ASSET_LICENSES.md` | Direction, status, licences |

Rebuilding the assets is optional. It needs Python with numpy, scipy, shapely, pyproj, pyarrow, mapbox_earcut and pillow: run `tools/pipeline/fetch_overture.py` for each map layer, then `tools/build.sh <work_dir> <godot>`.

The close-up vehicles and people come from `game_assets/meshy/` and are built separately: `python tools/pipeline/meshy_import.py ../game_assets/meshy <out_dir>`, then `godot --headless --path . --script res://bake/bake_hero.gd -- <out_dir>` and `godot --headless --path . --import`.
