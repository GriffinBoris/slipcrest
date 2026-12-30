# Weather on the island

Run `tools/weather 1` after a Debug build. It samples every 15 seconds. Rain is at Kite Field, wetness is for a patch of mud there, Fern is at the ford, and swell is the offshore envelope at Blackreach. The weather has a history before second zero. These are model predictions for the first half hour, before vehicle or rendering integration.

| Seed | First 10 minutes | 10 to 20 minutes | 20 to 30 minutes |
|---|---|---|---|
| 1 | Lantern closes around 01:00. A shower peaks at 06:45. | A few drops at 11:45, then a shower at 18:00. | Blackreach swell passes 2 m at 21:30. Lightning, then 152 mm/h at 23:30. Fern runs high from 24:45 to 27:15. The slots flash around 25:00 and empty by 26:30. Mud still holds puddles at 30:00. |
| 2 | A shower tails off at the start. Low tide at 08:00 leaves the bar open in light rain. | Showers at 11:00, then a dry run through high tide at 15:00. | Low tide at 22:00. Showers at 22:30 and 30:00. No flood. |
| 3 | Puddles drain by 03:00. The tide covers the crossing around 05:20. | Rain at 10:30 and 18:15. Fern stays low. | A shower at 22:00. Swell exceeds 2 m at 29:45 and lightning arrives with the bar still open. |

## Numbers and tuning

All calls use absolute `SandSimulation.SeaClock` seconds and `WindSeed`. X and Z are metres east and south. The headless suite sampled 83.5% dry, 58% clear of both cloud and dust, and 2.1% above 70 mm/h.

- `Rain.At` gives mm/h, cloud fraction, added m/s along `StormFront.Downwind`, and seconds and metres to the leading edge along its path. Zero means raining. Infinity means no intercept in the forecast. `Cell.Make` sets width, timing and peak. The first drops trail the dust wall by at least 155 s. One of every six cell slots brings thunder. `NextLightning` gives absolute time and X,Z strictly after the query.
- Mix `Soil.Materials` parameters by the eight cover shares. `Soil.At` gives retained mm and puddle metres. Each drop loses water linearly until its drain time. Two polynomial integrals cover every contributing pulse. Add the survey's baseline moisture separately. Use the result for grip, dust and dune mobility.
- Sample `Runoff.At` and `Runoff.Warning` once per tick. The latter forecasts 40 s ahead using rain already fallen. Three gauges per basin feed a triangular response, delayed 65 s for Fern and 52 s for slots. Warn as the forecast crosses the push threshold. The tests use 0.85 m at the ford and 0.35 m in slots. Pass filtered bed, valid water level and flow to `Channel`. Ignore flow bytes where the raw level is zero. Stage moves from 0.78 m below to 0.58 m above the survey level. Lakes stay still.
- Run `python3 tools/island/slots.py` or call its function at bake time. Filter its floor share and downstream vector for `Canyon`. Both stream functions give level and depth in metres and X,Z current in m/s. Apply drag relative to the current. Keep skimming and dry-ground rescue available.
- `Tide.At` spans ±1.85 m every 14 minutes. `Tide.Due` gives seconds to the next crossing of a height. Sample the lowest point on the Lantern route at load. Use the mud around Heron's southern and eastern edges for hints. The map pin itself stays deep in this bake.

## Sea and shader agreement

Build `Sea.At` once per tick. `State` gives swell height in metres, period in seconds, travel direction and chop amplitude in metres. `Sample` takes tide minus bed, the filtered swell share and a `Beach`. Use the normalized inland gradient of shore distance and the height of a neighbouring sandbar above the bed, sampled alongshore. Zero relief disables rips. The result gives surface Y, horizontal velocity and vertical speed at a fixed point, in metres and m/s.

Share reduced phases and cell parameters with the shaders. Repeat the three wave vectors and frequencies in `Sea.cs`, the storm delay from Blackreach (24 m/s), exposure, second harmonic, shallow limit and swash. For descending ramps use one minus an ascending smoothstep. Match rain's quartic pulse, crosswind taper, wetness and stream stages. Wheels and shaders need the same filtered survey and tide. None of the consumers are wired yet.
