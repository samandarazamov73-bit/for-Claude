# Progress log

## Status

| | |
|---|---|
| Completed districts | None. District 1 is playable, but not signed off: it has not been run on macOS or measured on an M1 |
| Current district | 1, Lower Manhattan and waterfront |
| Next milestone | Run `--bench` on the MacBook Air, tune the presets, then finish the gaps below |

## Implemented

- **City:** 7,700 district buildings and about 250,000 skyline buildings at real positions, with mapped heights where known. Seven facade systems, setbacks, cornices, roof equipment, fire escapes, shopfronts.
- **Landmarks:** One World Trade Center, Brooklyn and Manhattan Bridges modelled individually. Woolworth, 8 Spruce, Brookfield Place and others from mapped parts with matched materials.
- **Glass:** windows reflect the real sky panorama and an approximation of the neighbouring blocks. About thirty known glass towers are set by name.
- **Asphalt:** every block has its own age, wheel paths, joints, tar-sealed cracks, utility patches, manholes and lane arrows.
- **Parks:** closed tree canopies with baked shadows, shrub borders, mown grass with leaves, paved paths.
- **Streets:** real street graph with lanes, markings, crosswalks, 64 s signals, lamps, hydrants, bus stops, subway entrances, manholes, parked cars.
- **Traffic:** ten vehicle types, car following, signal and junction rules, bus and taxi stops, bicycles, pooling.
- **Close-up models:** sedan, taxi, SUV, van, truck, bus and four people have textured, AI-generated models near the camera, two detail levels each, with repainted bodies and clothes. Walking, running and standing are baked into textures, so hundreds of people animate on the GPU.
- **People:** sidewalks, waiting and crossing on signal, doorways, joggers, dogs, bench sitters, vendors, construction workers.
- **Water:** 22 vessels on routes checked against the coast, with wakes.
- **Light:** golden hour with sun shadows baked for the whole city, real-time shadows near the camera, haze, clouds.
- **Sound:** altitude and distance dependent mix, pooled spatial events.
- **Performance tools:** threaded chunk streaming, detail levels, instancing, occluders, three presets, all sliders, automatic quality, performance monitor.

## Missing or simplified

- No terrain height: the whole city is flat at street level.
- Night is a preview of the hooks (windows, lamps, headlights), not a finished look. Sun shadows are baked for one sun position.
- Vehicles do not change lanes along a block, signal turns, or leave and enter parking spaces. Passengers do not board.
- People keep to their own slot on the sidewalk; they do not steer around each other.
- No shop lettering or street-name signs.
- Only six vehicle types have close-up models. The other types, and everything further away, are still simple shapes. There are four body types for all people, told apart by clothes and skin colour, and standing people share one pose.
- Facades of most buildings are chosen by size and mapped material, so individual buildings differ from reality.
- Sounds are synthesised, not recorded.

## Known issues

- The Brooklyn Bridge sits further away than in the photo (see `docs/VISUAL_DIRECTION.md`).
- About 0.2 % of sampled vehicles overlap another one, mostly cyclists beside cars and crossing turns.
- Godot prints "resources still in use at exit" when the project is closed. Memory is steady while it runs.
- The Compatibility renderer has slightly darker streets than Mobile.
- Reflections are an approximation: you see plausible blocks in the glass, not the exact building opposite.
- At street level the close-up models add about a million triangles on High. Whether the M1 holds 30 fps there is unknown; Medium is the safer start.

## Measurements

Measured in a Linux container **without a GPU** (software rendering). Frame rates from there say nothing about a Mac, so none are listed as a result.

| Item | Value |
|---|---|
| Start to playable, after import | about 1.5 s |
| Reference view, High | 695 draw calls, 1.0 M triangles |
| Exploration at 150 m and heaviest view | measured before the realism pass: 609 and 766 draw calls; not repeated |
| Street level, High, three views | 524 to 660 draw calls, 3.0 to 3.7 M triangles. Before the close-up models three similar views had 2.0 to 2.5 M |
| Street level, one view, Medium and Low | 2.3 M and 1.7 M triangles |
| Video memory | 387 MB in the reference view, 355 to 506 MB at street level |
| Traffic step, 480 vehicles | 2.7 to 3.5 ms |
| Pedestrian step, 800 people | 0.14 to 0.19 ms average |
| Three streaming laps | memory steady, all chunks released |
| Same route before and after the realism pass, software rendering | 5.0 to 5.2 fps before, 5.4 to 5.6 fps after |
| **Frame rate on MacBook Air M1** | **not measured** |

Behaviour suites: all passing (`tests/run.sh`).
