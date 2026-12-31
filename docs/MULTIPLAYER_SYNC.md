# Multiplayer synchronization

A private pair simulates both machines and the ordered terrain stream on its host. Each free-ride room driver simulates their own vehicle and the sand it moves. The relay forwards packets to the other seats, up to ten riders in total.

## Entry and time

Pair protocol 9 exchanges compatibility records on HELLO and START. A room pose uses `FriendPose.MAGIC = 0x53435080` and carries an eight-byte record before any live cuts, historical contacts or repair data can be accepted. It contains a 32-bit FNV-1a fingerprint of the game release and revisions plus explicit 16-bit map and physics revisions. Camp extensions check the combined fingerprint. Update the constants in `FriendLink` when integrating incompatible survey and solver changes. The map revision is 2 and the physics revision is 3.

The loading cover waits up to 180 simulation ticks (1.5 s) for the clock. Without a reply, the rider can start on local time. An incompatible peer produces an update message. A missing clock alone never ends the session. Once visible, even the first time correction is limited to 0.4 ms per tick. A large gap takes time to close. A resumed machine that lost three seconds needs about 63 seconds of slewing.

Every room rider echoes one peer's 16-bit tick plus turnaround in rotation. The receiver subtracts that echo modulo 65,536 and rejects round trips above 84 ticks. The longest-running active group supplies absolute time, with lower rider IDs preferred for starts within about a second. After 300 ticks of silence a source is ineligible. A slow first seat follows riders already playing. Pair snapshots use the guest input tick plus turnaround. The solver replays pair soil at the original host tick.

Wind, storm front and pulses, cloud drift, light, tide and waves use absolute sky time. The storm front repeats every 480 seconds and retains its pass number. Local soil ages remain independent. The new island rain model is absent from this checkout.

## Room ground

- **Ownership.** Every local wheel or chassis cut uses full-precision inputs. The driver owns all edited 16×16 cell squares, including the shoulders across a page edge. The key uses signed 16-bit coordinates at 0.625 m intervals. The range from −4,096 through +4,096 m needs −6,554 through +6,553. A separate monotonic 120 Hz counter aligns to the active room on a valid round trip when substantially behind. Each new cut takes the greater of that counter and the previous square revision plus one. While the wheel stays in the square, its live revision follows the counter. Higher rider ID breaks ties. A local deposit below both visibility thresholds has no claim against an advertised revision. Direct cuts always participate. Clock corrections cannot turn the revision counter back.
- **Flow.** Normally a square waits for outstanding slope visits and 12 ticks without a physical write. A tire digging into loose ground (pressure below −0.1) can publish a moving square after 60 ticks, with tread priority. The writer serves the same snapshot and revision while the wheel keeps moving. It can refresh the snapshot after 96 ticks if the cut changed. This leaves time for a request and reply on a slow link. Each slide transfer checks both ends. A collapse can claim untouched ground or a completed neighbouring square after a one-second grace period. Grain impacts can create new squares. A 1,200-tick limit bounds a continuously moving slope. Provisional remote sweeps cannot overwrite an owned square or launch duplicate slides and grains. Remote cuts may be thinned under load. Pair contacts remain quantized identically on both machines.
- **Weather.** The writer continues to run wind transport and swash. Both ends must be unclaimed or locally owned, so ambient transport stops at another rider's boundary. The writer retains its advertised samples while the solver advances. It compares the current cell with the quantized sample the observer will install. The 18 mm height and 0.085 packing thresholds already include rounding. Beyond either threshold, the writer can replace the revision at least 96 ticks after capture. This retires queued replies for the previous revision and also catches later landings. Large storm changes can temporarily exceed the quiet-ground tolerance until the new revision travels.
- **Delivery.** A 28-byte header, offers, requests and responses share 480 bytes with recent complete sets of sweeps. Frames carry up to twelve eight-byte offers and twelve eleven-byte requests. Loaded tread gets three early offers and other squares get two. For five seconds, an unanswered revision gets another chance after the initial tread offers. Spare slots favour recently captured revisions for two seconds before cycling through older tracks. This covers a rider who missed all the initial offers even if someone else received a reply. Observers request new revisions before retries, then retry the oldest requests first. Replies prioritize loaded tread, other direct cuts and finally loose deposits, nearest first in each group. Interest follows riders and watched vehicles within 120 m, retaining recent viewpoints for five seconds. One broadcast can satisfy multiple observers. Replies carry a whole square or independently retryable halves. Height rounds in 32 mm steps and packing uses three bits. `SquareCode` guesses each cell from its western, northern and north-western neighbours and writes the misses with an adaptive arithmetic coder in integers. A recorded square of tracks averages 27 to 36 bytes, about half of the earlier run-length form. Ground too rough to guess goes out plain, which bounds a half at 256 bytes plus 11 bytes of framing.
- **Validation.** The receiver checks interest, writer, revision, row mask, the compressed length and the range of every cell. It stages all applicable records in a frame before publishing any row. Live corrections cannot change a cell by more than 3 m, which covers the hole under a buried machine. The survey's sediment depth bounds excavation. A rounding overshoot of at most half a quantization step is clipped to the floor. Unbounded dunes also have network limits of −16 m and +4 m relative to the original bed. The same floor and absolute limits apply to restored camp pages after resizing. An unsafe record leaves the previous surface intact, so unusually deep missing tracks can remain unrepaired.
- **Storage.** The fixed index retains 8,192 square insertions with 4 MiB of quantized samples. Requests require a connected writer. Reconnection clears pending work. A private camp restores nearby missing pages separately. Buried layers, pending slides and airborne particles remain local.

## Machines

Two reserved bytes per pose cycle through three body pages and one page per wheel. They carry mud, dampness, rinse, water line, soak, damage, limp, bend, tread loss and failure. A four-wheel room vehicle refreshes the set in seven poses (233 ms without loss). Dust travels in every pose. A disabled room vehicle also carries 14 bytes of half-precision crash velocity, spin and yaw. Skeleton, spray and sound presentation remain local.

## Simulated links

The [test commands](TESTING.md#multiplayer-sync) use fixed seeds, random message loss, ±28 ms jitter rounded to 120 Hz ticks and natural reordering. In the six-machine test, both observers see the same forward packets. Their requests are sent separately. The burst test drops packets for one observer only. Latency is **one way**. The six-machine cases include a hold on delivery from ticks 260 through 499. Loss continues during room recovery. The pair test lets delayed soil batches drain after prediction and host time stop together.

The driver brakes under power, accelerates in sand, launches, rolls and enters the creek. Sampling excludes 0.5 s after each controlled placement. Pair compares the guest's presented prediction with the host. Room compares the driver with an observer. Late joins at 1.5 s with sender-zero contact history. Room sampling requires a pose and clock lock.

The tables in this section were measured on the former desert, before map revision 2. A slope of loose sand can take ten seconds to come to rest, and a track more than 120 m from everyone may then stay unrepaired until someone rides near it.

Each triple is median / p95 / worst absolute simultaneous error. Position is Euclidean distance, angle is quaternion separation, and height follows the last rear hit, held in flight. Storm error uses the absolute pass number and the distance the front travelled at 23 m/s. Veil is the opacity difference at the origin. Final clock and pair sand are measured five seconds after parking. Room and late sand are the worst nearby contact errors at the first deadline after rest, with the room observer by the creek and the late observer at the starting site.

| Observer | ms | Loss | Samples | Position m | Angle ° | Height mm | Storm ms | Veil | Final sand mm | Final clock ms |
|---|---:|---:|---:|---|---|---|---|---|---:|---:|
| Pair | 40 | 2% | 7200 | 1.04/4.51/5.64 | 1.62/20.02/53.58 | 25.3/175.6/295.6 | 7.9/12.6/18.5 | 0.0000/0.0000/0.0000 | 0.0 | 14.1 |
| Room | 40 | 2% | 7200 | 0.52/16.37/29.25 | 1.60/18.93/48.96 | 53.3/194.7/327.1 | 2.9/7.7/14.2 | 0.0000/0.0000/0.0000 | 15.5 | 6.1 |
| Late | 40 | 2% | 6374 | 0.57/17.37/29.26 | 1.89/19.86/48.96 | 49.1/192.8/327.1 | 3.2/9.5/13.5 | 0.0000/0.0000/0.0000 | 14.4 | 5.4 |
| Pair | 40 | 5% | 7200 | 1.05/5.05/5.93 | 1.61/21.24/44.06 | 27.0/183.0/294.3 | 8.0/13.6/18.1 | 0.0000/0.0000/0.0001 | 0.0 | 14.6 |
| Room | 40 | 5% | 7200 | 0.55/16.59/29.56 | 1.62/18.51/49.04 | 54.0/192.8/308.5 | 2.5/8.5/13.2 | 0.0000/0.0000/0.0000 | 15.5 | 6.7 |
| Late | 40 | 5% | 6372 | 0.61/17.53/29.57 | 1.90/19.84/49.04 | 51.3/190.8/309.9 | 3.7/10.4/20.8 | 0.0000/0.0000/0.0000 | 14.4 | 5.5 |
| Pair | 120 | 2% | 7200 | 1.03/2.88/5.30 | 1.96/21.47/79.78 | 28.5/198.8/289.3 | 8.3/16.1/19.0 | 0.0000/0.0000/0.0001 | 0.0 | 14.2 |
| Room | 120 | 2% | 7200 | 1.68/16.86/30.08 | 2.46/35.71/72.02 | 52.2/199.9/327.1 | 3.4/9.1/12.6 | 0.0000/0.0000/0.0000 | 15.5 | 6.1 |
| Late | 120 | 2% | 6267 | 2.03/17.95/30.09 | 2.79/37.03/72.02 | 51.1/198.9/327.1 | 4.0/11.3/20.8 | 0.0000/0.0000/0.0000 | 14.4 | 7.2 |
| Pair | 120 | 5% | 7200 | 1.04/2.87/4.69 | 2.25/21.42/88.83 | 36.1/198.9/287.4 | 7.5/12.6/17.7 | 0.0000/0.0000/0.0000 | 0.0 | 10.9 |
| Room | 120 | 5% | 7200 | 1.68/16.96/30.04 | 2.39/35.32/70.94 | 54.2/199.9/309.3 | 3.2/8.7/12.2 | 0.0000/0.0000/0.0000 | 15.5 | 5.6 |
| Late | 120 | 5% | 6269 | 2.04/18.06/30.05 | 2.74/37.44/70.94 | 51.7/198.9/308.5 | 3.1/9.0/12.5 | 0.0000/0.0000/0.0000 | 14.4 | 10.3 |
| Pair | 250 | 2% | 7200 | 0.52/1.25/2.78 | 1.68/19.21/103.85 | 43.0/212.5/305.2 | 8.8/14.0/25.0 | 0.0000/0.0000/0.0000 | 0.0 | 11.8 |
| Room | 250 | 2% | 7177 | 3.42/17.64/31.26 | 3.18/61.48/114.46 | 50.5/200.2/308.5 | 2.9/10.9/24.6 | 0.0000/0.0000/0.0000 | 15.5 | 12.1 |
| Late | 250 | 2% | 6091 | 4.31/18.93/31.27 | 3.51/63.80/114.46 | 46.8/201.1/308.5 | 3.8/17.3/25.0 | 0.0000/0.0000/0.0000 | 14.4 | 7.1 |
| Pair | 250 | 5% | 7200 | 0.47/1.26/2.79 | 1.73/19.77/114.14 | 46.1/216.6/312.1 | 8.6/13.3/20.4 | 0.0000/0.0000/0.0001 | 0.0 | 14.8 |
| Room | 250 | 5% | 7180 | 3.44/17.66/31.02 | 3.21/60.60/121.90 | 48.0/200.0/308.5 | 3.4/10.6/16.7 | 0.0000/0.0000/0.0000 | 15.5 | 3.3 |
| Late | 250 | 5% | 6066 | 4.32/18.96/31.03 | 3.56/63.16/121.90 | 47.2/201.1/308.5 | 3.0/8.3/12.5 | 0.0000/0.0000/0.0000 | 14.4 | 6.6 |

The six machines finished their last slide, slope visit or grain flight 130–434 ticks after parking. All 36 pair runs matched on the checked equal-tick terrain.

### Recovery under loss

The test keeps one observer at each site after parking and checks that every saved rear-wheel contact is measured within 120 m at both deadlines. The limits are 20 mm and 0.1 packing at two seconds after rest for the 40 and 120 ms links and five seconds after rest for 250 ms. The second measurement comes at twice the deadline. Loss, the clock and the solver stay active. At rest the fixture renews the normal 20-second protection against wind erosion on all three machines. Separate wind and return tests cover fresh erosion.

Previously both observers left the creek at tick 1,440. At 120 ms and 5% loss a 231 mm UTV cut still read flat over two kilometres away at tick 2,040. Returning to the creek brought the worst local error down to 13.086 mm within 240 ticks. The UTV took 434 ticks to settle, leaving just 1.38 seconds of delivery time at five seconds after parking. That instant remains the pose and clock check. At 250 ms the worst nearby UTV error at that instant was still 252.7 mm with 2% loss and 261.0 mm with 5% loss. The rail showed 238.7 mm with 5% loss. Sampling every 12 ticks, the nearby height error stayed below 20 mm by 5.41 seconds after parking for the rail and the 2% UTV run, and by 5.81 seconds for the 5% UTV run. The ground results below measure from rest.

All 36 room drives passed both measurements. A separate sweep repeated the four previously failing cases across 20 loss patterns each. The UTV at 120 ms and 5% loss, the UTV at 250 ms with 2% and 5% loss, and the rail at 250 ms and 5% loss passed 80/80 at both deadlines. Each row gives the worst result across three latencies and two loss rates for one machine. A partition can delay delivery indefinitely.

| Machine index | On time | Within twice | Height mm, first / second | Packing, first / second |
|---|---:|---:|---:|---:|
| 0 | 6/6 | 6/6 | 12.995 / 12.995 | 0.0566 / 0.0566 |
| 1 | 6/6 | 6/6 | 15.324 / 15.324 | 0.0635 / 0.0635 |
| 2 | 6/6 | 6/6 | 14.239 / 14.239 | 0.0585 / 0.0585 |
| 3 | 6/6 | 6/6 | 15.535 / 15.535 | 0.0610 / 0.0610 |
| 4 | 6/6 | 6/6 | 13.086 / 13.086 | 0.0607 / 0.0607 |
| 5 | 6/6 | 6/6 | 14.269 / 14.269 | 0.0588 / 0.0588 |

The burst test fills the rotation with 768 old tracks. One of two observers loses 64 consecutive simulation ticks of new frames, including all three early offers. The other observer continues requesting and receiving updates. The missing rut arrived 142 ticks (1.18 s) after the cut.

### Comparing solo and room sand

`sync_flow.gd` compares a 201×201 cell region in an offline world, a one-seat room, a two-seat writer and a receiving rider. Both writers matched offline height and packing exactly in all eight scenarios at both link settings. The first six rows measure after two seconds of rest at 120 ms and 2% loss and five seconds at 250 ms and 5% loss. Wind runs for 30 seconds, then pauses for the same delivery windows. Swash is measured during ongoing erosion at tick 2,000.

| Scenario | Last active tick, zero-based | Largest replica height error, mm |
|---|---:|---:|
| Wheel skid | 35 | 15.944 |
| 13×13 pit | 96 | 15.987 |
| Long face | 109 | 16.000 |
| Bank collapse | 86 | 15.994 |
| Undercut | 78 | 15.985 |
| Grain impact | 48 | 15.978 |
| Wind | ongoing | 17.494 |
| Swash | ongoing | 17.118 |

The pit settled to −0.373 m with a steepest horizontal step of 0.039 m. The face and bank peaked at 0.300 m and 0.393 m. The undercut reached −0.318 m. The storm moved 0.01337 m³ of sand. The submerged test ridge fell from 0.180 m to 0.175 m. In two additional storm runs the observer left the track, travelled 450 m away and returned after the wind had moved sand. The surface difference fell from 79.967 mm on return to 17.494 mm within each link's deadline.

### Ongoing digging

At 5% loss a nearby rider previously saw flat ground at tick 1,380 in the 231 mm UTV rut. The observer now saw 224 mm at tick 1,248 on the 120 ms link and tick 1,287 on the 250 ms link, 1.00 and 1.33 seconds after the first deep sample. During an eight-second stationary burnout, speculative sweeps could also dig too deep. The first 50 mm of visible depth arrived within 63 ticks on both links. These are moving cuts, so the quiet-ground tolerances do not apply yet.

| Machine | Writer depth | Observer before, 120 / 250 ms | Observer now, 120 / 250 ms |
|---|---:|---:|---:|
| MX | 563 mm | 3,754 / 3,703 mm | 521 / 518 mm |
| UTV | 336 mm | 1,551 / 1,550 mm | 335 / 335 mm |

### Crossings, ten riders and clocks

Two drivers cross near opposite island corners and write the same cell on the same tick. A third rider joins without history two seconds later. The test compares 161×161 cells at the deadlines and again after storm erosion and delivery. The offset sweep used a 5 m tile with 128 cells per side. Along each axis it sampled cells `9i mod 128` for `i` from 0 through 15, covering all 16 positions in a repair square and all eight square indices. It also sampled all 25 whole-metre offsets. At each link setting all 281 crossings passed for both the original riders and the late arrival, with worst errors of 16.0 mm and 0.0706. The regression suite includes a lossless crossing where a few grains on one machine used to hide the other rider's wheel cut.

A spectator parked 450 m away also receives the watched rider's old track. The ten-rider test cuts four-wheel tracks for one second, then checks three 69×69 regions per trail across 90 observer pairs. All 90 machine appearances matched the checked tolerances at one second. The 250 ms ten-rider case includes a two-second hold, the 120 ms case uses jitter and loss alone.

| Link | Deadline | Crossing mm / packing | Fresh join mm / packing | Ten trails mm / packing | Ten-clock spread after lock |
|---|---:|---:|---:|---:|---:|
| 120 ms, 2% | 2 s | 15.995 / 0.0706 | 15.995 / 0.0706 | 15.999 / 0.0706 | 16.96 ms |
| 250 ms, 5% | 5 s | 16.000 / 0.0706 | 16.000 / 0.0706 | 15.999 / 0.0706 | 37.50 ms |

The long test starts at 1,470 s on the leader and zero on the follower. It spans 88,000 ticks (733.3 s) at 250 ms with 5% loss and 150 ppm drift. Worst post-lock error was 20.84 ms. The eight-second late loader finished 4.66 ms from the continuing ride. A suspended leader recovered to 5.05 ms. The first late echo after entry recovered to 0.34 ms. Peak visible correction was 0.400 ms per tick. Persistent link asymmetry can bias the half-round-trip estimate.

### Relay budget

The measured first second includes 30 poses and five standard beacons per sender. Counts exclude transport framing, with no simulated loss deducted from the budget. Fan-out includes two sender bytes per copy.

| Link | Largest pose | Largest sender per second | All upstream per second | Nine copies per sender per second |
|---|---:|---:|---:|---:|
| 120 ms, 2% | 940 B | 28,610 B | 284,210 B | 2,564,190 B |
| 250 ms, 5% | 940 B | 28,670 B | 283,310 B | 2,556,090 B |

With maximum extensions, 30 × 940 B poses, 5 × 450 B beacons and 4 × 316 B worm messages total 39 messages and 31,714 B per sender per second. One further stop message fits the 40-message limit. No new send timer is required.

The measurements cover simulated links only. They do not establish service throughput, delivery during a partition, identical active wheel paths, graphical equivalence, or convergence of every cell on a long route. No live relay, public room, mixed executable, new island or graphics test was run.
