# Progress log

## Status

| | |
|---|---|
| Completed districts | None. The city is playable from the Battery to Central Park, but not signed off: it has not been run on macOS or measured on an M1 |
| Current area | Battery to 59th Street and the facing Brooklyn and Queens shore, 38 km² of land in full detail |
| Next milestone | Run `--bench` on the MacBook Air, tune the presets, then finish the gaps below |

## Implemented

- **City:** 36,400 detailed buildings and about 250,000 skyline buildings at real positions, with mapped heights where known. Seven facade systems, setbacks, cornices, roof equipment, fire escapes, shopfronts.
- **Landmarks:** One World Trade Center, Brooklyn, Manhattan, Williamsburg and Queensboro Bridges modelled individually. Woolworth, 8 Spruce, Brookfield Place and others from mapped parts with matched materials.
- **Glass:** windows reflect the real sky panorama and an approximation of the neighbouring blocks. About thirty known glass towers are set by name.
- **Asphalt:** every block has its own age, wheel paths, joints, tar-sealed cracks, utility patches, manholes and lane arrows.
- **Parks:** closed tree canopies with baked shadows, shrub borders, mown grass with leaves, paved paths.
- **Streets:** real street graph with lanes, markings, crosswalks, 64 s signals, lamps, hydrants, bus stops, subway entrances, manholes, parked cars.
- **Traffic:** ten vehicle types, car following, signal and junction rules, bus and taxi stops, bicycles, pooling.
- **Close-up models:** sedan, taxi, SUV, van, truck, bus and four people have textured, AI-generated models near the camera, two detail levels each, with repainted bodies and clothes. Walking, running and standing are baked into textures, so hundreds of people animate on the GPU.
- **People:** sidewalks as strips that lead around trees, lamps, shelters and stairs; people follow, overtake, step aside and queue at the kerb within 150 m of the viewer; crossing on signal, doorways, joggers, dogs, bench sitters, vendors, construction workers.
- **Water:** 22 vessels on routes checked against the coast, with wakes.
- **Light:** golden hour with sun shadows baked for the whole city, real-time shadows near the camera, haze, clouds.
- **Sound:** altitude and distance dependent mix, pooled spatial events.
- **Signs:** real street names on green blades at the corners; 64 invented, generic shop names on lit fascias.
- **Night:** lamps, shop windows and a city glow light the streets (preview; the sun shadows belong to one sun position).
- **Performance tools:** threaded three-level streaming, detail levels, instancing, occluders, three presets, all sliders, automatic quality, performance monitor.

## Fixed in the whole-city audit

- The detailed city ended at a rectangle north of Canal Street: streets stopped and blocks were cut. It now runs to Central Park, and mapped streets, parks and yards continue for 2.6 km beyond that.
- Roofs and facades close to the camera were cut open, because the near clipping distance grew with altitude. It now follows the nearest surface.
- People walked through trees, lamps, shelters and one another, and over grass verges and parts of the roadway.
- A vehicle could drop out of its queue and block a junction for good.
- After a fast flight the streets ahead were empty. They now fill before the viewer arrives.
- Scaffolding stood inside walls, parked cars ignored bus stops, two stray wake lines crossed the whole river, the dog was a white dummy, shaded streets and the night were nearly black.

## Missing or simplified

- No terrain height: the whole city is flat at street level.
- Night is a preview: every street gets the same even lamp light, lamps cast no shadows, the water stays dark. Sun shadows are baked for one sun position.
- Vehicles do not change lanes along a block, signal turns, or leave and enter parking spaces. Passengers do not board.
- People avoid one another only within 150 m of the viewer, and waiting groups can still brush shoulders: 0.9 % of close-range samples are nearer than 28 cm.
- Times Square has its buildings but not its video screens.
- Beyond 59th Street and inland of the Brooklyn and Queens shore the city is simplified, and the camera is kept higher there.
- Only six vehicle types have close-up models. The other types, and everything further away, are still simple shapes. There are four body types for all people, told apart by clothes and skin colour, and standing people share one pose.
- Facades of most buildings are chosen by size and mapped material, so individual buildings differ from reality.
- Sounds are synthesised, not recorded.

## Known issues

- The Brooklyn Bridge sits further away than in the photo (see `docs/VISUAL_DIRECTION.md`).
- About 0.3 to 0.5 % of sampled vehicles overlap another one, mostly cyclists beside cars and crossing turns.
- Godot prints "resources still in use at exit" when the project is closed. Memory is steady while it runs.
- The Compatibility renderer has slightly darker streets than Mobile.
- Reflections are an approximation: you see plausible blocks in the glass, not the exact building opposite.
- At street level the close-up models add about a million triangles on High. Whether the M1 holds 30 fps there is unknown; Medium is the safer start.

## Measurements

Measured in a Linux container **without a GPU** (software rendering). Frame rates from there say nothing about a Mac, so none are listed as a result.

| Item | Value |
|---|---|
| Start to playable, after import | about 1.5 s |
| Reference view, Low, Medium, High | 420, 429, 667 draw calls; 2.0, 2.1, 2.3 M triangles |
| One view 54 m up in Chelsea, Low, Medium, High | 618, 735, 1127 draw calls; 1.9, 2.9, 4.1 M triangles |
| Video memory | 448 to 490 MB in the reference view, 488 to 614 MB in the Chelsea view |
| Size on disk | 246 MB of assets |
| Traffic step, 480 vehicles | 2.3 to 2.4 ms |
| Pedestrian step, 800 people | 0.12 to 0.14 ms average, viewer high up (the avoidance near the viewer is not included) |
| Three streaming laps | memory steady, all chunks released |
| **Frame rate on MacBook Air M1** | **not measured** |

Behaviour suites: all passing (`tests/run.sh`).
