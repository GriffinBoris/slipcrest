# Weather on the island

Run `tools/weather 1` after a Debug build. It samples every 15 seconds. Rain is at Kite Field, wetness is for a patch of mud there, Fern is at the ford, and swell is the offshore envelope at Blackreach. The weather has a history before second zero. These are model predictions for the first half hour, before vehicle or rendering integration.

| Seed | First 10 minutes | 10 to 20 minutes | 20 to 30 minutes |
|---|---|---|---|
| 1 | High tide closes Lantern at 05:15 while the swell off Blackreach passes 3 m. Lightning, then 110 mm/h at 06:45. Fern runs high from 08:30. | Fern falls back by 11:30. Mud holds puddles until 13:15. Dry after that. | A second thunderhead passes north of Kite Field at 23:00. No rain there, but Fern floods from 25:45 to 28:30. |
| 2 | Drizzle at the start and at 03:45. Low tide at 07:45 leaves the bar open under a swell of 3 m, then 154 mm/h at 09:30. | The slots flash from 10:45 to 12:00 and Fern runs high until 14:00. Puddles last until 17:00. | Showers at 21:45, 25:15 and 28:30. No flood. |
| 3 | Thunder passes to the east at 03:00 and Fern floods from 05:15 to 08:00. | Light rain at 12:30 and 16:45. | A swell of 3 m at 21:00 from a thunderhead far to the north. A shower at 28:30. |

## Numbers and tuning

All calls use absolute `SandSimulation.SeaClock` seconds and `WindSeed`. X and Z are metres east and south. The headless suite sampled 81% dry, 62% clear of both cloud and dust, and 2.1% above 70 mm/h.

- `Rain.At` gives mm/h, cloud fraction, added m/s along `StormFront.Downwind`, and seconds and metres to the leading edge along its path. Zero means raining. Infinity means no intercept in the forecast. `Cell.Make` sets width, timing and peak. Every storm is followed by two showers that travel along its path, at least 95 s behind its wall. None fall on the ground that the next storm will cover, so dust and rain never meet. One of every six cell slots brings thunder, and never in two storms running. `NextLightning` gives absolute time and X,Z strictly after the query.
- Mix `Soil.Materials` parameters by the eight cover shares. `Soil.At` gives retained mm and puddle metres. Each drop loses water linearly until its drain time. Two polynomial integrals cover every contributing pulse. Add the survey's baseline moisture separately. Use the result for grip, dust and dune mobility.
- Sample `Runoff.At` and `Runoff.Warning` once per tick. The latter forecasts 40 s ahead using rain already fallen. Three gauges per basin feed a triangular response, delayed 65 s for Fern and 52 s for slots. Warn as the forecast crosses the push threshold. The tests use 0.85 m at the ford and 0.35 m in slots. Pass filtered bed, valid water level and flow to `Channel`. Ignore flow bytes where the raw level is zero. Stage moves from 0.78 m below to 0.58 m above the survey level. Lakes stay still.
- Run `python3 tools/island/slots.py` or call its function at bake time. Filter its floor share and downstream vector for `Canyon`. Both stream functions give level and depth in metres and X,Z current in m/s. Apply drag relative to the current. Keep skimming and dry-ground rescue available.
- `Tide.At` spans ±1.85 m every 14 minutes. `Tide.Due` gives seconds to the next crossing of a height. Sample the lowest point on the Lantern route at load. Use the mud around Heron's southern and eastern edges for hints. The map pin itself stays deep in this bake.

## Sea and shader agreement

Build `Sea.At` once per tick. `State` gives swell height in metres, period in seconds, travel direction and chop amplitude in metres. `Sample` takes tide minus bed, the filtered swell share and a `Beach`. Use the normalized inland gradient of shore distance and the height of a neighbouring sandbar above the bed, sampled alongshore. Zero relief disables rips. The result gives surface Y, horizontal velocity and vertical speed at a fixed point, in metres and m/s.

Share reduced phases and cell parameters with the shaders. Repeat the three wave vectors and frequencies in `Sea.cs`, the storm delay from Blackreach (24 m/s), exposure, second harmonic, shallow limit and swash. For descending ramps use one minus an ascending smoothstep. Match rain's quartic pulse, crosswind taper, wetness and stream stages. Wheels and shaders need the same filtered survey and tide. None of the consumers are wired yet. The island rides on `Terrain.Sea` and `Terrain.Swell`, with a tide of 0.9 m every 12 minutes. The tide and the waves here are a second model with a larger range. Settle on one before the rain is wired.
