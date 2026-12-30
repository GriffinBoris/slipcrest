# Multiplayer synchronization

A private pair simulates both machines and the ordered terrain stream on its host. Each free-ride room driver simulates their own vehicle and the sand it moves. The relay forwards packets to the other seats, up to ten riders in total.

## Entry and time

Pair protocol 9 exchanges compatibility records on HELLO and START. A room pose uses `FriendPose.MAGIC = 0x53435080` and carries an eight-byte record before any live cuts, historical contacts or repair data can be accepted. It contains a 32-bit FNV-1a fingerprint of the game release and revisions plus explicit 16-bit map and physics revisions. Camp extensions check the combined fingerprint. Update the constants in `FriendLink` when integrating incompatible survey and solver changes. The map revision is 1 and the physics revision is 3.

The loading cover waits up to 180 simulation ticks (1.5 s) for the clock. Without a reply, the rider can start on local time. An incompatible peer produces an update message. A missing clock alone never ends the session. Once visible, even the first time correction is limited to 0.4 ms per tick. A large gap takes time to close. A resumed machine that lost three seconds needs about 63 seconds of slewing.

Every room rider echoes one peer's 16-bit tick plus turnaround in rotation. The receiver subtracts that echo modulo 65,536 and rejects round trips above 84 ticks. The longest-running active group supplies absolute time, with lower rider IDs preferred for starts within about a second. After 300 ticks of silence a source is ineligible. A slow first seat follows riders already playing. Pair snapshots use the guest input tick plus turnaround. The solver replays pair soil at the original host tick.

Wind, storm front and pulses, cloud drift, light, tide and waves use absolute sky time. Weather can pass multiple 720-second cycles without losing the cycle count. Local soil ages remain independent. The new island rain model is absent from this checkout.

## Room ground

- **Ownership.** Every local wheel or chassis cut uses full-precision inputs. The driver owns all edited 16×16 cell squares, including the shoulders across a page edge. The key uses signed 16-bit coordinates at 0.625 m intervals. The range from −4,096 through +4,096 m needs −6,554 through +6,553. A separate monotonic 120 Hz counter aligns to the active room on a valid round trip when substantially behind. Each cut takes the greater of that counter and the previous square revision plus one. Higher rider ID breaks ties. A local deposit below both visibility thresholds has no claim against an advertised revision. Direct cuts always participate. Clock corrections cannot turn the revision counter back.
- **Flow.** A square waits for outstanding slope visits and 12 ticks without a physical write. Each slide transfer checks both ends. A collapse can claim untouched ground or a completed neighbouring square after a one-second grace period. Grain impacts can create new squares. A 1,200-tick limit bounds a continuously moving slope. Provisional remote sweeps cannot overwrite an owned square or launch duplicate slides and grains. Remote cuts may be thinned under load. Pair contacts remain quantized identically on both machines.
- **Weather.** The writer continues to run wind transport and swash. Both ends must be unclaimed or locally owned, so ambient transport stops at another rider's boundary. The writer retains its advertised samples while the solver advances. It compares the current cell with the quantized sample the observer will install. The 18 mm height and 0.085 packing thresholds already include rounding. Beyond either threshold, the writer can replace the revision at least 96 ticks after capture. This retires queued replies for the previous revision and also catches later landings. Large storm changes can temporarily exceed the quiet-ground tolerance until the new revision travels.
- **Delivery.** A 28-byte header, offers, requests and responses share 480 bytes with recent complete sets of sweeps. Frames carry up to eight eight-byte offers and twelve eleven-byte requests. Loaded tread gets three early offers and other squares get two. For five seconds, an unanswered revision gets another chance after the initial tread offers. Spare slots favour recently captured revisions for two seconds before cycling through older tracks. This covers a rider who missed all the initial offers even if someone else received a reply. Observers request new revisions before retries, then retry the oldest requests first. Replies prioritize loaded tread, other direct cuts and finally loose deposits, nearest first in each group. Interest follows riders and watched vehicles within 120 m, retaining recent viewpoints for five seconds. One broadcast can satisfy multiple observers. Replies carry a whole square or independently retryable halves. Zero runs, horizontal and vertical copies and a deep-cut escape bound a half at 384 bytes plus 11 bytes of framing. Height rounds in 32 mm steps and packing uses three bits.
- **Validation.** The receiver checks interest, writer, revision, row mask, compressed length, output count and run bounds. It stages all applicable records in a frame before publishing any row. Live corrections cannot change a cell by more than 3 m, which covers the hole under a buried machine. The survey's sediment depth bounds excavation. A rounding overshoot of at most half a quantization step is clipped to the floor. Unbounded dunes also have network limits of −16 m and +4 m relative to the original bed. The same floor and absolute limits apply to restored camp pages after resizing. An unsafe record leaves the previous surface intact, so unusually deep missing tracks can remain unrepaired.
- **Storage.** The fixed index retains 8,192 square insertions with 4 MiB of quantized samples. Requests require a connected writer. Reconnection clears pending work. A private camp restores nearby missing pages separately. Buried layers, pending slides and airborne particles remain local.

## Machines

Two reserved bytes per pose cycle through three body pages and one page per wheel. They carry mud, dampness, rinse, water line, soak, damage, limp, bend, tread loss and failure. A four-wheel room vehicle refreshes the set in seven poses (233 ms without loss). Dust travels in every pose. A disabled room vehicle also carries 14 bytes of half-precision crash velocity, spin and yaw. Skeleton, spray and sound presentation remain local.

## Simulated links

The [test commands](TESTING.md#multiplayer-sync) use fixed seeds, random message loss, ±28 ms jitter rounded to 120 Hz ticks and natural reordering. In the six-machine test, both observers see the same forward packets. Their requests are sent separately. The burst test drops packets for one observer only. Latency is **one way**. The six-machine cases include a hold on delivery from ticks 260 through 499. Loss continues during room recovery. The pair test lets delayed soil batches drain after prediction and host time stop together.

The driver brakes under power, accelerates in sand, launches, rolls and enters the creek. Sampling excludes 0.5 s after each controlled placement. Pair compares the guest's presented prediction with the host. Room compares the driver with an observer. Late joins at 1.5 s with sender-zero contact history. Room sampling requires a pose and clock lock.

The tables in this section were measured on the former desert, before map revision 2. On the island everyone parks where both test tracks lie within the 120 m a room keeps repairing. A slope of loose sand can take ten seconds to come to rest, and a track farther away than that may then stay unrepaired until someone rides near it.

Each triple is median / p95 / worst absolute simultaneous error. Position is Euclidean distance, angle is quaternion separation, and height follows the last rear hit, held in flight. Storm time wraps over 720 s. Veil is the opacity difference inside the passing storm. Final columns give the maxima across saved contact probes and machines five seconds after parking.

| Observer | ms | Loss | Samples | Position m | Angle ° | Height mm | Storm ms | Veil | Final sand mm | Final clock ms |
|---|---:|---:|---:|---|---|---|---|---|---:|---:|
| Pair | 40 | 2% | 7200 | 1.04/4.59/5.54 | 1.85/18.77/47.21 | 21.6/153.0/280.5 | 7.9/12.7/18.5 | 0.0002/0.0020/0.0030 | 0.0 | 14.2 |
| Room | 40 | 2% | 7200 | 0.49/16.75/29.06 | 1.75/16.92/42.49 | 56.7/223.0/407.0 | 2.9/7.7/14.2 | 0.0000/0.0010/0.0023 | 13.1 | 6.1 |
| Late | 40 | 2% | 6374 | 0.54/17.73/29.07 | 2.09/17.64/42.49 | 47.1/171.8/268.8 | 3.3/9.5/13.5 | 0.0001/0.0013/0.0027 | 13.1 | 5.4 |
| Pair | 40 | 5% | 7200 | 1.05/5.07/5.88 | 1.88/18.81/48.54 | 24.2/156.3/279.7 | 8.0/13.6/18.1 | 0.0002/0.0022/0.0033 | 0.0 | 14.6 |
| Room | 40 | 5% | 7200 | 0.51/16.94/29.37 | 1.79/16.77/32.98 | 56.3/225.3/427.2 | 2.5/8.5/13.2 | 0.0000/0.0013/0.0022 | 13.1 | 6.7 |
| Late | 40 | 5% | 6372 | 0.58/17.91/29.37 | 2.07/17.47/32.98 | 48.4/172.4/345.8 | 3.7/10.4/20.8 | 0.0002/0.0012/0.0028 | 13.1 | 5.5 |
| Pair | 120 | 2% | 7200 | 1.01/2.94/4.98 | 2.32/21.60/92.50 | 24.4/180.6/279.5 | 8.3/16.1/19.0 | 0.0002/0.0024/0.0038 | 0.0 | 14.2 |
| Room | 120 | 2% | 7200 | 1.66/17.25/29.87 | 2.69/30.68/69.27 | 53.5/217.1/359.5 | 3.4/9.1/12.6 | 0.0000/0.0013/0.0025 | 13.1 | 6.1 |
| Late | 120 | 2% | 6267 | 1.90/18.31/29.88 | 3.14/31.97/69.27 | 46.5/186.0/359.5 | 4.0/11.3/20.8 | 0.0002/0.0013/0.0024 | 13.1 | 7.2 |
| Pair | 120 | 5% | 7200 | 1.11/2.93/4.65 | 2.57/21.96/97.83 | 28.0/182.0/282.4 | 7.5/12.6/17.7 | 0.0003/0.0020/0.0033 | 0.0 | 10.9 |
| Room | 120 | 5% | 7200 | 1.67/17.38/29.83 | 2.58/30.51/65.94 | 53.5/216.0/367.0 | 3.2/8.6/12.2 | 0.0000/0.0013/0.0023 | 13.1 | 5.6 |
| Late | 120 | 5% | 6269 | 1.91/18.46/29.84 | 3.01/31.83/65.94 | 46.6/187.7/359.5 | 3.1/9.0/12.5 | 0.0001/0.0014/0.0026 | 13.1 | 10.3 |
| Pair | 250 | 2% | 7200 | 0.54/1.56/2.66 | 1.96/22.14/110.77 | 34.3/199.9/293.5 | 8.8/14.0/25.0 | 0.0002/0.0025/0.0034 | 0.0 | 11.8 |
| Room | 250 | 2% | 7177 | 3.39/18.07/31.01 | 3.31/51.10/100.38 | 53.7/199.1/359.5 | 2.9/10.9/24.6 | 0.0001/0.0014/0.0025 | 13.1 | 12.2 |
| Late | 250 | 2% | 6091 | 4.14/19.30/31.02 | 3.74/53.81/100.38 | 47.3/188.4/359.5 | 3.8/17.4/25.0 | 0.0001/0.0012/0.0025 | 13.1 | 7.1 |
| Pair | 250 | 5% | 7200 | 0.49/1.45/2.68 | 1.98/25.61/138.57 | 35.4/206.0/290.1 | 8.6/13.3/20.4 | 0.0003/0.0021/0.0030 | 0.0 | 14.8 |
| Room | 250 | 5% | 7180 | 3.44/18.04/30.79 | 3.23/51.83/103.05 | 53.9/198.3/345.8 | 3.4/10.6/16.7 | 0.0000/0.0010/0.0020 | 13.1 | 3.3 |
| Late | 250 | 5% | 6066 | 4.18/19.35/30.80 | 3.70/54.05/103.05 | 47.0/188.4/345.8 | 2.9/8.3/12.5 | 0.0001/0.0012/0.0025 | 13.1 | 6.6 |

The six machines finished their last slide, slope visit or grain flight 170–326 ticks after parking. All 36 pair runs matched on the checked equal-tick terrain.

### Recovery under loss

A trial checks the worst error across both observers and every saved rear-wheel contact probe. The height limit is 20 mm and the packing limit is 0.1. Measure at two seconds after rest for 40 and 120 ms links, and five seconds for 250 ms links. Repeat the measurement at twice the deadline, even for trials that already passed. Loss, the clock and the solver stay active throughout. At rest the fixture renews the normal 20-second protection against wind erosion on all three machines. The first deadline precedes natural erosion even without this step. By the second deadline at 250 ms, wind would otherwise have started a new edit at the first site. The separate wind and return tests below cover those changes. For each model and link combination at least 99% must pass the first measurement and every trial must pass the second. These are sampled outcomes. A partition can delay the update indefinitely.

The full sweep ran 20 loss patterns per machine at each of six link settings. Every combination passed 20/20 at both measurements. The table gives the worst error across all six settings at each measurement. At 120 ms, 5% loss, another 30 truck and 50 ATV patterns also passed both checks. The measured rates apply to the tested patterns.

| Machine index | On time | Within twice | Height mm, first / second | Packing, first / second |
|---|---:|---:|---:|---:|
| 0 | 120/120 | 120/120 | 13.090 / 13.090 | 0.0548 / 0.0548 |
| 1 | 120/120 | 120/120 | 10.729 / 10.729 | 0.0652 / 0.0652 |
| 2 | 120/120 | 120/120 | 11.577 / 11.577 | 0.0570 / 0.0570 |
| 3 | 120/120 | 120/120 | 13.124 / 13.124 | 0.0616 / 0.0616 |
| 4 | 120/120 | 120/120 | 10.978 / 10.978 | 0.0600 / 0.0600 |
| 5 | 120/120 | 120/120 | 12.560 / 12.560 | 0.0645 / 0.0645 |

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
| Swash | ongoing | 16.456 |

The pit settled to −0.373 m with a steepest horizontal step of 0.039 m. The face and bank peaked at 0.300 m and 0.393 m. The undercut reached −0.318 m. The storm moved 0.01337 m³ of sand. The submerged test ridge fell from 0.180 m to 0.176 m. In two additional storm runs the observer left the track, travelled 450 m away and returned after the wind had moved sand. The surface difference fell from 79.967 mm on return to 17.494 mm within each link's deadline.

### Crossings, ten riders and clocks

Two drivers cross near opposite island corners and write the same cell on the same tick. A third rider joins without history two seconds later. The test compares 161×161 cells at the deadlines and again after storm erosion and delivery. The offset sweep used a 5 m tile with 128 cells per side. Along each axis it sampled cells `9i mod 128` for `i` from 0 through 15, covering all 16 positions in a repair square and all eight square indices. It also sampled all 25 whole-metre offsets. At each link setting all 281 crossings passed for both the original riders and the late arrival, with worst errors of 16.0 mm and 0.0706. The regression suite includes a lossless crossing where a few grains on one machine used to hide the other rider's wheel cut.

A spectator parked 450 m away also receives the watched rider's old track. The ten-rider test cuts four-wheel tracks for one second, then checks three 69×69 regions per trail across 90 observer pairs. All 90 machine appearances matched the checked tolerances at one second. The 250 ms ten-rider case includes a two-second hold, the 120 ms case uses jitter and loss alone.

| Link | Deadline | Crossing mm / packing | Fresh join mm / packing | Ten trails mm / packing | Ten-clock spread after lock |
|---|---:|---:|---:|---:|---:|
| 120 ms, 2% | 2 s | 15.995 / 0.0706 | 15.995 / 0.0706 | 15.999 / 0.0706 | 16.96 ms |
| 250 ms, 5% | 5 s | 15.993 / 0.0706 | 15.993 / 0.0706 | 15.999 / 0.0706 | 37.50 ms |

The long test starts at 1,470 s on the leader and zero on the follower. It spans 88,000 ticks (733.3 s) at 250 ms with 5% loss and 150 ppm drift. Worst post-lock error was 20.84 ms. The eight-second late loader finished 4.66 ms from the continuing ride. A suspended leader recovered to 5.05 ms. The first late echo after entry recovered to 0.34 ms. Peak visible correction was 0.400 ms per tick. Persistent link asymmetry can bias the half-round-trip estimate.

### Relay budget

The measured first second includes 30 poses and five standard beacons per sender. Counts exclude transport framing, with no simulated loss deducted from the budget. Fan-out includes two sender bytes per copy.

| Link | Largest pose | Largest sender per second | All upstream per second | Nine copies per sender per second |
|---|---:|---:|---:|---:|
| 120 ms, 2% | 940 B | 28,610 B | 284,210 B | 2,564,190 B |
| 250 ms, 5% | 940 B | 28,670 B | 283,430 B | 2,557,170 B |

With maximum extensions, 30 × 940 B poses, 5 × 450 B beacons and 4 × 316 B worm messages total 39 messages and 31,714 B per sender per second. One further stop message fits the 40-message limit. No new send timer is required.

The measurements cover simulated links only. They do not establish service throughput, delivery during a partition, identical active wheel paths, graphical equivalence, or convergence of every cell on a long route. No live relay, public room, mixed executable, new island or graphics test was run.
