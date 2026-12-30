# Multiplayer synchronization

A private pair simulates both machines and the ordered terrain stream on its host. Each free-ride room driver simulates their own vehicle and the sand it moves. The relay forwards packets to the other seats, up to ten riders in total.

## Entry and time

Pair protocol 9 exchanges compatibility records on HELLO and START. A room pose uses `FriendPose.MAGIC = 0x53435080` and carries an eight-byte record before any live cuts, historical contacts or repair data can be accepted. It contains a 32-bit FNV-1a fingerprint of the game release and revisions plus explicit 16-bit map and physics revisions. Camp extensions check the combined fingerprint. Update the constants in `FriendLink` when integrating incompatible survey and solver changes. Both revisions start at 1.

The loading cover waits up to 180 simulation ticks (1.5 s) for the clock. Without a reply, the rider can start on local time. An incompatible peer produces an update message. A missing clock alone never ends the session. Once visible, even the first time correction is limited to 0.4 ms per tick. A large gap takes time to close. A resumed machine that lost three seconds needs about 63 seconds of slewing.

Every room rider echoes one peer's 16-bit tick plus turnaround in rotation. The receiver subtracts that echo modulo 65,536 and rejects round trips above 84 ticks. The longest-running active group supplies absolute time, with lower rider IDs preferred for starts within about a second. After 300 ticks of silence a source is ineligible. A slow first seat follows riders already playing. Pair snapshots use the guest input tick plus turnaround. The solver replays pair soil at the original host tick.

Wind, storm front and pulses, cloud drift, light, tide and waves use absolute sky time. Weather can pass multiple 720-second cycles without losing the cycle count. Local soil ages remain independent. The new island rain model is absent from this checkout.

## Room ground

- **Ownership.** Every local wheel or chassis cut uses full-precision inputs. The driver owns all edited 16×16 cell squares, including the shoulders across a page edge. The key uses signed 16-bit coordinates at 0.625 m intervals. The range from −4,096 through +4,096 m needs −6,554 through +6,553. A separate monotonic 120 Hz counter aligns to the active room on a valid round trip when substantially behind. Each cut takes the greater of that counter and the previous square revision plus one. Higher rider ID breaks ties. Clock corrections cannot turn the revision counter back.
- **Flow.** A square waits for outstanding slope visits and 12 ticks without a physical write. Each slide transfer checks both ends. A collapse can claim untouched ground or a completed neighbouring square after a one-second grace period. Grain impacts can create new squares. A 1,200-tick limit bounds a continuously moving slope. Provisional remote sweeps cannot overwrite an owned square or launch duplicate slides and grains. Remote cuts may be thinned under load. Pair contacts remain quantized identically on both machines.
- **Weather.** The writer continues to run wind transport and swash. Both ends must be unclaimed or locally owned, so ambient transport stops at another rider's boundary. The writer retains its advertised samples while the solver advances. After height departs by more than 18 mm or packing by 0.085, it can offer a replacement at least 96 ticks after the previous capture. This also catches later landings. Large storm changes can temporarily exceed the quiet-ground tolerance until the new revision travels.
- **Delivery.** A 28-byte header, offers, requests and responses share 480 bytes with recent complete sets of sweeps. Frames carry up to eight eight-byte offers and twelve eleven-byte requests. Loaded tread gets three early offers, nearby bank and deposit squares two, then revisions rotate. Interest follows riders and watched vehicles within 120 m, retaining recent viewpoints for five seconds. One broadcast can satisfy multiple observers. Replies carry a whole square or independently retryable halves. Zero runs, horizontal and vertical copies and a deep-cut escape bound a half at 384 bytes plus 11 bytes of framing. Height rounds in 32 mm steps and packing uses three bits.
- **Validation.** The receiver checks interest, writer, revision, row mask, compressed length, output count and run bounds. It stages all applicable records in a frame before publishing any row. Live corrections cannot change a cell by more than 3 m, which covers the hole under a buried machine. The survey's sediment depth bounds excavation. A rounding overshoot of at most half a quantization step is clipped to the floor. Unbounded dunes also have network limits of −16 m and +4 m relative to the original bed. The same floor and absolute limits apply to restored camp pages after resizing. An unsafe record leaves the previous surface intact, so unusually deep missing tracks can remain unrepaired.
- **Storage.** The fixed index retains 8,192 square insertions with 4 MiB of quantized samples. Requests require a connected writer. Reconnection clears pending work. A private camp restores nearby missing pages separately. Buried layers, pending slides and airborne particles remain local.

## Machines

Two reserved bytes per pose cycle through three body pages and one page per wheel. They carry mud, dampness, rinse, water line, soak, damage, limp, bend, tread loss and failure. A four-wheel room vehicle refreshes the set in seven poses (233 ms without loss). Dust travels in every pose. A disabled room vehicle also carries 14 bytes of half-precision crash velocity, spin and yaw. Skeleton, spray and sound presentation remain local.

## Simulated links

The [test commands](TESTING.md#multiplayer-sync) use fixed seeds, independent message loss, ±28 ms jitter rounded to 120 Hz ticks and natural reordering. Latency is **one way**. The six-machine cases include a hold on delivery from ticks 260 through 499. Loss continues during room recovery. The pair test lets delayed soil batches drain after prediction and host time stop together.

The driver brakes under power, accelerates in sand, launches, rolls and enters the creek. Sampling excludes 0.5 s after each controlled placement. Pair compares the guest's presented prediction with the host. Room compares the driver with an observer. Late joins at 1.5 s with sender-zero contact history. Room sampling requires a pose and clock lock.

Each triple is median / p95 / worst absolute simultaneous error. Position is Euclidean distance, angle is quaternion separation, and height follows the last rear hit, held in flight. Storm time wraps over 720 s. Veil is the opacity difference at the origin. Final columns give the maxima across saved contact probes and machines five seconds after parking.

| Observer | ms | Loss | Samples | Position m | Angle ° | Height mm | Storm ms | Veil | Final sand mm | Final clock ms |
|---|---:|---:|---:|---|---|---|---|---|---:|---:|
| Pair | 40 | 2% | 7200 | 0.96/1.62/2.07 | 1.63/14.67/51.95 | 19.3/152.9/282.5 | 7.9/12.7/18.5 | 0.0002/0.0020/0.0030 | 0.0 | 14.2 |
| Room | 40 | 2% | 7200 | 0.48/11.28/20.45 | 1.49/17.45/41.44 | 62.2/259.7/508.8 | 2.9/7.7/14.2 | 0.0000/0.0010/0.0023 | 14.4 | 6.1 |
| Late | 40 | 2% | 6374 | 0.52/12.05/20.45 | 1.75/18.28/41.44 | 46.2/177.7/307.8 | 3.3/9.5/13.5 | 0.0001/0.0013/0.0027 | 14.4 | 5.4 |
| Pair | 40 | 5% | 7200 | 0.99/1.70/2.41 | 1.66/14.62/51.08 | 20.4/162.7/280.3 | 8.0/13.6/18.1 | 0.0002/0.0022/0.0033 | 0.0 | 14.6 |
| Room | 40 | 5% | 7200 | 0.50/11.35/20.68 | 1.55/17.01/32.20 | 61.8/258.8/533.7 | 2.5/8.5/13.2 | 0.0000/0.0013/0.0022 | 14.4 | 6.7 |
| Late | 40 | 5% | 6372 | 0.56/12.15/20.68 | 1.85/17.73/32.20 | 46.2/175.5/316.6 | 3.7/10.4/20.8 | 0.0002/0.0012/0.0028 | 14.4 | 5.5 |
| Pair | 120 | 2% | 7200 | 0.77/1.70/2.19 | 1.78/16.69/74.09 | 27.0/178.8/281.4 | 8.3/16.1/19.0 | 0.0002/0.0024/0.0038 | 0.0 | 14.2 |
| Room | 120 | 2% | 7200 | 1.60/11.51/20.78 | 2.53/30.50/62.36 | 61.3/238.1/451.4 | 3.4/9.1/12.6 | 0.0000/0.0013/0.0025 | 14.4 | 6.1 |
| Late | 120 | 2% | 6267 | 1.84/12.36/20.78 | 2.92/31.47/62.36 | 46.2/185.0/315.4 | 4.0/11.3/20.8 | 0.0002/0.0013/0.0024 | 14.4 | 7.2 |
| Pair | 120 | 5% | 7200 | 0.77/1.73/2.28 | 2.00/15.44/78.58 | 32.3/187.9/279.8 | 7.5/12.6/17.7 | 0.0003/0.0020/0.0033 | 0.0 | 10.9 |
| Room | 120 | 5% | 7200 | 1.61/11.53/20.90 | 2.59/31.61/72.86 | 61.4/237.0/417.0 | 3.2/8.6/12.2 | 0.0000/0.0013/0.0023 | 14.4 | 5.6 |
| Late | 120 | 5% | 6269 | 1.84/12.41/20.90 | 3.00/32.80/72.86 | 49.7/184.8/312.0 | 3.1/9.0/12.5 | 0.0001/0.0014/0.0026 | 14.4 | 10.3 |
| Pair | 250 | 2% | 7200 | 0.44/0.84/1.44 | 1.75/14.89/103.20 | 50.6/216.6/348.2 | 8.8/14.0/25.0 | 0.0002/0.0025/0.0034 | 0.0 | 11.8 |
| Room | 250 | 2% | 7177 | 3.28/11.84/21.09 | 3.95/52.95/100.03 | 63.1/218.2/353.5 | 2.9/10.9/24.6 | 0.0001/0.0014/0.0025 | 14.4 | 12.2 |
| Late | 250 | 2% | 6091 | 3.79/12.86/21.10 | 4.75/54.43/100.03 | 47.6/186.9/314.5 | 3.8/17.4/25.0 | 0.0001/0.0012/0.0025 | 14.4 | 7.1 |
| Pair | 250 | 5% | 7200 | 0.40/0.86/1.47 | 1.69/20.94/127.78 | 49.5/221.4/342.3 | 8.6/13.3/20.4 | 0.0003/0.0021/0.0030 | 0.0 | 14.8 |
| Room | 250 | 5% | 7180 | 3.31/11.84/21.18 | 3.97/53.80/104.86 | 63.1/219.2/341.5 | 3.4/10.6/16.7 | 0.0000/0.0010/0.0020 | 14.4 | 3.3 |
| Late | 250 | 5% | 6066 | 3.77/12.89/21.18 | 4.95/55.36/104.86 | 50.5/188.4/298.3 | 2.9/8.3/12.5 | 0.0001/0.0012/0.0025 | 14.4 | 6.6 |

The six machines finished their last slide, slope visit or grain flight 157–212 ticks after parking. Across both room observers, worst retained height and packing errors at the deadlines were 14.43 mm and 0.0603 at two seconds (120 ms, 2%) and five seconds (250 ms, 5%) after the sand stopped. All 36 pair runs matched on the checked equal-tick terrain.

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
| Swash | ongoing | 16.456 |

The pit settled to −0.373 m with a steepest horizontal step of 0.039 m. The face and bank peaked at 0.300 m and 0.393 m. The undercut reached −0.318 m. The storm moved 0.01337 m³ of sand. The submerged test ridge fell from 0.180 m to 0.176 m.

### Crossings, ten riders and clocks

Two drivers cross near opposite island corners and write the same cell on the same tick. A third rider joins without history two seconds later. The test compares 161×161 cells at the deadlines and again after storm erosion and delivery. A spectator parked 450 m away also receives the watched rider's old track. The ten-rider test cuts four-wheel tracks for one second, then checks three 69×69 regions per trail across 90 observer pairs. All 90 machine appearances matched the checked tolerances at one second. The 250 ms ten-rider case includes a two-second hold, the 120 ms case uses jitter and loss alone.

| Link | Deadline | Crossing mm / packing | Fresh join mm / packing | Ten trails mm / packing | Ten-clock spread after lock |
|---|---:|---:|---:|---:|---:|
| 120 ms, 2% | 2 s | 15.995 / 0.0706 | 15.995 / 0.0706 | 15.999 / 0.0706 | 16.96 ms |
| 250 ms, 5% | 5 s | 15.993 / 0.0706 | 15.993 / 0.0706 | 15.999 / 0.0706 | 37.50 ms |

The long test starts at 1,470 s on the leader and zero on the follower. It spans 88,000 ticks (733.3 s) at 250 ms with 5% loss and 150 ppm drift. Worst post-lock error was 20.84 ms. The eight-second late loader finished 4.66 ms from the continuing ride. A suspended leader recovered to 5.05 ms. The first late echo after entry recovered to 0.34 ms. Peak visible correction was 0.400 ms per tick. Persistent link asymmetry can bias the half-round-trip estimate.

### Relay budget

The measured first second includes 30 poses and five standard beacons per sender. Counts exclude transport framing, with no simulated loss deducted from the budget. Fan-out includes two sender bytes per copy.

| Link | Largest pose | Largest sender per second | All upstream per second | Nine copies per sender per second |
|---|---:|---:|---:|---:|
| 120 ms, 2% | 940 B | 28,610 B | 284,060 B | 2,562,840 B |
| 250 ms, 5% | 940 B | 28,670 B | 283,430 B | 2,557,170 B |

With maximum extensions, 30 × 940 B poses, 5 × 450 B beacons and 4 × 316 B worm messages total 39 messages and 31,714 B per sender per second. One further stop message fits the 40-message limit. No new send timer is required.

The measurements cover simulated links only. They do not establish service throughput, delivery during a partition, identical active wheel paths, graphical equivalence, or convergence of every cell on a long route. No live relay, public room, mixed executable, new island or graphics test was run.
