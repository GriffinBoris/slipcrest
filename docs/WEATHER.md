# Weather on the island

All of it follows from the shared sky time (`SandSimulation.SeaClock`) and the seed of the ride (`WindSeed`). Nothing is stored and nothing is sent, so every rider of a room, a late joiner and a replayed tick meet the same shower.

## When and where it rains

A dust storm crosses the island every eight minutes (see [the engine](ENGINE.md)). Some have a shower behind them, which goes the same way at the same 23 m/s, at least 95 s behind the wall. One of every three brings a thunderstorm, never two in a row, and a third of the others a light shower. Where the next dust storm will pass, the rain dries up on its way down, so dust and rain never share ground. Every number that decides how often and how hard it rains is at the top of `Shower.cs`.

| | Thunderstorm | Light shower | The weather "Rain" |
|---|---|---|---|
| One comes | every 24 min | about every 34 min | every 8 min |
| Width | 4 km | 1.6 to 2.8 km | the whole island at once |
| At its height | 120 to 160 mm/h | 6 to 16 mm/h | 110 to 150 mm/h |
| Falls on one spot for | 95 to 115 s | 50 to 90 s | 200 to 230 s |
| Lightning | 7 strikes at most | none | 7 strikes at most |

So it rains on any one spot for 1 to 6 % of a ride, and the first thunderstorm comes 2 to 10 minutes into it. `tools/weather 1` prints the first half hour of a ride with the seed 1, with the second and place of each lightning. Run it after a Debug build.

"Rain" has no dust storms, and the first drops fall after 15 s. It travels to rooms and friends in the field of a ride that once held the seed (`FriendLink.prepare_world`), so the relay needs no change.

## What it does to the ground

`Rain` keeps the three showers that can fall or dry at the same time. `Kept` gives the millimetres that are left of them in the ground at a spot. Every drop leaves it within the time in the table, at first faster than at last, and that has a closed form. `Shower.Wets` turns millimetres into a wetness from 0 to 1. `Water.At` adds that to what the sea, the lakes and the streams do, so tires, sand, effects and sounds learn of rain where they already ask for water.

| Ground | Dry after | Keeps of its grip | What else |
|---|---|---|---|
| Sand | 300 s | 99 % | Carries a little better, raises no dust and does not drift |
| Turf | 360 s | 88 % | Stays firm where it is whole |
| Litter | 400 s | 86 % | |
| Clay | 420 s | as mud | |
| Lava | 140 s | 86 % | |
| Sandstone | 180 s | 85 % | |
| Salt | 260 s | 85 % | Wide sheets of water |
| Gravel | 170 s | 91 % | |

Rain may not take more than 15 % of the grip of rock and turf. A wet corner has to feel slower, never loose.

Where traffic has worn off what grows on earth, the bare earth turns to mud (`Water.Churned`). On 30 % of the worn tracks the top 5 to 6 cm turn greasy, and on 10 % there is mud up to 12 cm deep. Water stands in ruts almost to the brim and in the shallow hollows of level ground (`Water.Puddle`). `ground.gdshader` draws the same mud and puddles from the same noise, so change both together. Rain never erases a rut.

Nothing gets wet under a roof, in a tunnel or in a gallery (`Passage.Roofed`). Bridges and open cuttings do.

## How it looks

`showers.gdshaderinc` repeats the curves of `Shower.cs`. Only what hangs in the sky or over a rim reads it, and `rain_map.gdshader`, which draws the rain over the whole island into one small picture per frame while there is any. All that gets wet looks up its place there through `rain.gdshaderinc`. That keeps dry weather free: a shader that carries the mathematics itself is slower even where it skips it. For the same reason the ground knows mud and puddles only in a shader of its own, which `GroundMesh.Kind` puts on while rain or wet ground is within 2 km.

- `downpour.gdshader` draws the cloud, its underside and the curtain of rain over the finished scene, as `dust_storm.gdshader` does for dust. It lays the shadow of the cloud on the land that lies under more of it than the local riders do. The cloud is a plate from `tools/cumulus.gd`.
- `Raindrops` holds the drops around each camera and their splashes on hard ground. There are none on the lens.
- The one sun and the one sky that all views share turn grey with the cloud over the local riders (`DesertSky.Overcast`).
- `RimFalls` lets muddy water come over the rims of the canyons while it pours. `tools/floods.py` finds the places in the finished survey and writes `assets/island/floods.bin`. Run it after every bake. The suite `rain` fails while the file belongs to another height map.

## How it sounds

Rain crosses over to a downpour with the millimetres that fall, birds and frogs keep quiet meanwhile, and thunder comes as late as the lightning was far.

## What checks it

`weather` holds the numbers above, `rain` what the rain leaves on every soil and track, `wet_slides` how all six machines turn, slide and stop on it, and `ford_sync` and `shared_ground` that everybody has the same ruts afterwards. `white_spots.gd` takes a weather and a second, for example `-- trails sea weather=6 second=262` for the first sun on wet ground.
