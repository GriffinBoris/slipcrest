# Multiplayer synchronization

A private pair simulates both machines and the ordered terrain stream on its host. Each free-ride room driver simulates their own vehicle and the sand it moves. The relay forwards packets to the other seats, up to ten riders in total.

## Entry and time

Pair protocol 9 exchanges compatibility records on HELLO and START. A room pose uses `FriendPose.MAGIC = 0x53435090` and carries an eight-byte record before any live cuts, historical contacts or repair data can be accepted. It contains a 32-bit FNV-1a fingerprint of the game release and revisions plus explicit 16-bit map and physics revisions. A live pose must pass the compatibility check before that rider can send challenges, pins, trails or camp ground. Before spawning, the guest can still read the leader’s starting place from a regular beacon. Camp extensions also check the combined fingerprint before the game handles any part of the beacon. Update the constants in `FriendLink` when integrating incompatible survey and solver changes. The map revision is 6 and the physics revision is 8.

The loading cover waits up to 180 simulation ticks (1.5 s) for the clock. Without a reply, the rider can start on local time. An incompatible peer produces an update message. A missing clock alone never ends the session. Once visible, even the first time correction is limited to 0.4 ms per tick. A large gap takes time to close. A resumed machine that lost three seconds needs about 63 seconds of slewing.

Every room rider echoes one peer's 16-bit tick plus turnaround in rotation. The receiver subtracts that echo modulo 65,536 and rejects round trips above 84 ticks. The longest-running active group supplies absolute time, with lower rider IDs preferred for starts within about a second. After 300 ticks of silence a source is ineligible. A slow first seat follows riders already playing. Pair snapshots use the guest input tick plus turnaround. The solver replays pair soil at the original host tick.

Wind, storm front and pulses, cloud drift, light, tide and waves use absolute sky time. The storm front repeats every 480 seconds and retains its pass number. Local soil ages remain independent. A rejoining rider keeps the displayed sky offset while collecting fresh clock samples and electing a leader.

## Room ground

- **Ownership.** Every local wheel or chassis cut uses full-precision inputs. The driver owns all edited 16×16 cell squares, including the shoulders across a page edge. The key uses signed 16-bit coordinates at 0.625 m intervals. The range from −4,096 through +4,096 m needs −6,554 through +6,553. A separate monotonic 120 Hz counter aligns to the active room on a valid round trip when substantially behind. Each new cut takes the greater of that counter and the previous square revision plus one. While the wheel stays in the square, its live revision follows the counter. Higher rider ID breaks ties. A local deposit below both visibility thresholds has no claim against an advertised revision. Direct cuts always participate. Clock corrections cannot turn the revision counter back.
- **Flow.** Normally a square waits for outstanding slope visits and 12 ticks without a physical write. A tire digging into loose ground (pressure below −0.1) can publish a moving square after 60 ticks, with tread priority. The writer serves the same snapshot and revision while the wheel keeps moving. It can refresh the snapshot after 96 ticks if the cut changed. This leaves time for a request and reply on a slow link. Each slide transfer checks both ends. A collapse can claim untouched ground or a completed neighbouring square after a one-second grace period. Grain impacts can create new squares. A 1,200-tick limit bounds a continuously moving slope. Provisional remote sweeps cannot overwrite an owned square or launch duplicate slides and grains. Remote cuts may be thinned under load. Pair contacts remain quantized identically on both machines.
- **Weather.** The writer continues to run wind transport and swash. Both ends must be unclaimed or locally owned, so ambient transport stops at another rider's boundary. The writer retains its advertised samples while the solver advances. It compares the current cell with the quantized sample the observer will install. The 18 mm height and 0.085 packing thresholds already include rounding. Beyond either threshold, the writer can replace the revision at least 96 ticks after capture. This retires queued replies for the previous revision and also catches later landings. Large storm changes can temporarily exceed the quiet-ground tolerance until the new revision travels.
- **Delivery.** A 28-byte header, offers, requests and responses share 480 bytes with recent complete sets of sweeps. Frames carry up to twelve eight-byte offers and twelve eleven-byte requests. Loaded tread gets three early offers and other squares get two. For five seconds, an unanswered revision gets another chance after the initial tread offers. Spare slots favour recently captured revisions for two seconds before cycling through older tracks. This covers a rider who missed all the initial offers even if someone else received a reply. Observers request new revisions before retries, then retry the oldest requests first. Replies prioritize loaded tread, other direct cuts and finally loose deposits, nearest first in each group. Interest follows riders and watched vehicles within 120 m, retaining recent viewpoints for five seconds. One broadcast can satisfy multiple observers. Replies carry a whole square or independently retryable halves. Height rounds in 32 mm steps and packing uses three bits. `SquareCode` guesses each cell from its western, northern and north-western neighbours and writes the misses with an adaptive arithmetic coder in integers. A recorded square of tracks averages 27 to 36 bytes, about half of the earlier run-length form. Ground too rough to guess goes out plain, which bounds a half at 256 bytes plus 11 bytes of framing.
- **Validation.** The receiver checks interest, writer, revision, row mask, the compressed length and the range of every cell. It stages all applicable records in a frame before publishing any row. Live corrections cannot change a cell by more than 3 m, which covers the hole under a buried machine. The survey's sediment depth bounds excavation. A rounding overshoot of at most half a quantization step is clipped to the floor. Unbounded dunes also have network limits of −16 m and +4 m relative to the original bed. The same floor and absolute limits apply to restored camp pages after resizing. An unsafe record leaves the previous surface intact, so unusually deep missing tracks can remain unrepaired.
- **Storage.** The fixed index retains 8,192 square insertions with 4 MiB of quantized samples. Requests require a connected writer. Reconnection clears remote requests and contacts. The rider keeps local squares and their revisions and advertises them under the new seat. A reopened camp separately sends nearby missing pages. A chunk advances only when the socket accepts it. The host tries each nearby page up to three times, giving unsent pages priority. A guest with current tracks on that page ignores the older copy. Buried layers, pending slides and airborne particles remain local.

## Stones and trees

Loose stones, driftwood, trees and bushes lie and stand in the same place for everybody, because the survey lays them out. Only what somebody has pushed or broken is sent, by its name, so a ride in which nothing has moved sends nothing. A tree and what is left of it after its foot has burst are one name, and the record says which of the two it is. One that stands again is a record like any other, at the place where it grew.

- **Room.** Every driver works out what their own machine pushes, and whoever pushed something last is right. A record takes 36 bytes: the time of the last push and who it was, then the name, place, turn, speed and spin. The first one leaves six ticks after the push, the next every twelve ticks while the push lasts, and one more as the stone comes to rest. Everybody else lets it fly on from there in the meantime. A stone rests exactly as its packet can say it, and keeps those four bytes of its turn for the next one who asks, so the last record leaves it in the same place for all. A frame holds up to three of them, before the ground, and the top bit of its length says so.
- **Trees.** A tree that breaks is told in the next frame, and the same record once more 20 ticks later, for it would stand in the way of whoever missed it for as long as it falls. Every machine bursts it, splinters included, where the record says. Whoever hears of a tree that is no longer where it grew finds it on its way or on the ground, without a crack. If two riders hit the same tree before they can know of each other, it goes down for both at once, and the later blow says where it lies.
- **Growing again.** A tree stands again a minute after it broke, or later as soon as somebody finds that nobody could see it: no rider within 60 m, and none within 600 m with the tree less than 70 degrees from the nose. A push on what lies there does not start the minute anew, and a tree that still stirs six seconds after the last push soon lies, for it tires. As long as a seat of the room has sent no pose, which is also so while a connection is lost, no tree grows.
- **Loss and newcomers.** A frame also carries a sum over the list of what has moved, whenever that has changed and in every sixteenth frame. While two sums differ for more than fifteen frames, riders repeat their lists, about 90 records a second. What changed within five seconds comes first and then what lies nearest to whoever lacks something, in rounds of 60, 240, 960 and so on. Nobody waits fifteen frames for somebody new, whose cover stays until the sums agree or 180 ticks are over.
- **Pair.** The host sends 30-byte records in the free places of its reliable batches, which grow no larger. The guest moves stones and trees ahead of the host together with its own machine. With every snapshot they go back as the machine does and are played again. A push that the host did not see is taken back 36 ticks later.

`hits.gd` lets four riders push 36 stones at will with 3% loss, one of them late and one leaving, and compares every stone at the end. Then it rides the guest of a pair through a field of stones.

`trees.gd` lets four riders break 42 trees and bushes of the island and push what lies there. A third of them is hit by two riders within 16 ticks. One rider comes late, and one drops out, rides on alone and comes back. Over 35 seeds with frames 2 to 25 ticks on their way:

| | 3% loss | 10% loss |
|---|---:|---:|
| Trees that lie differently for anybody at the end | 0 | 0 |
| Longest time that a tree was down for one and stood for another | 0.2 to 0.6 s, once 1.3 s | 0.4 to 1.2 s |
| Heard later than it broke, at most | 0.6 s | 0.7 s |
| Heard beside the place where it stood, at most | 0.8 m | 0.8 m |
| Heard twice or not at all by somebody who was there | 0 | 0 |
| Standing again for all at the end | 42 | 42 |

In a pair the host and the guest hit the same tree side by side, the guest is set right by 0.37 m at most, and both hear every tree break once. Somebody who joins one rider after 300 trees and 3,000 stones have moved knows all of them within 150 m after 1.0 s, so before the cover lifts, those within a kilometre after 24 s and the last one after 87 s. With 300 trees and 300 stones that takes 1.0, 5.4 and 20 s, and with 40 in all 0.9 s.

## Machines

Only a newer sender tick can move a live rider, replace a machine or replay tire contacts. Older packets can still answer a request for a specific ground revision. Sender zero carries contact history without a live rider. In a private pair, the receiver checks the unsigned sequence and the full controls or snapshot before changing the remote loadout or pause state.

Everybody rides on the same physics as alone. A pose takes 300 bytes for a bike and 444 for four wheels and holds all that one tick of a machine leaves to the next: motion, controls, gear, clutch, boost and crank, which way the ground under it faces, and for each tire its spring, speed, load, depth, what it is caught in and how far it has sheared the ground it stands on. The angle of the bars, the slide and the readings of the screen follow from these and are worked out on arrival. So a guest can ride on from any pose. `friend_pose.gd` does that beside the real machine, with every field the solver has, and names a number that is missing. In a room nobody rides another rider's machine on. It is shown, struck and towed where its pose puts it.

Two reserved bytes per pose cycle through three body pages and one page per wheel. They carry mud, dampness, rinse, water line, soak, damage, limp, bend, tread loss and failure. A four-wheel room vehicle refreshes the set in seven poses (233 ms without loss). Dust travels in every pose. A disabled room vehicle also carries 14 bytes of half-precision crash velocity, spin and yaw. Skeleton, spray and sound presentation remain local.

## Simulated links

The [test commands](TESTING.md#multiplayer-sync) use fixed seeds, random message loss, ±28 ms jitter rounded to 120 Hz ticks and natural reordering. In the six-machine test, both observers see the same forward packets. Their requests are sent separately. The burst test drops packets for one observer only. Latency is **one way**. The six-machine cases include a hold on delivery from ticks 260 through 499. Loss continues during room recovery. The pair test lets delayed soil batches drain after prediction and host time stop together.

The driver brakes under power, accelerates in sand, launches, rolls and enters the creek. Sampling excludes 0.5 s after each controlled placement. Pair compares the guest's presented prediction with the host. Room compares the driver with an observer. Late joins at 1.5 s with sender-zero contact history. Room sampling requires a pose and clock lock.

These measurements use the island on map revision 6 and physics revision 7. A track more than 120 m from every observer may stay unrepaired until someone rides near it.

Each triple is median / p95 / worst absolute simultaneous error. Position is Euclidean distance, angle is quaternion separation, and height follows the last rear hit, held in flight. Storm error uses the absolute pass number and the distance the front travelled at 23 m/s. Veil is the opacity difference at a point inside the storm. Final clock and pair sand are measured five seconds after parking. The largest position errors of a pair come from the hold: the host parks the silent guest's machine, which rolls on for up to 7 m, while the guest rides at most 24 ticks past the last snapshot. Room and late sand are the worst nearby contact errors at the first deadline after rest, with the room observer by the creek and the late observer at the starting site.

| Observer | ms | Loss | Samples | Position m | Angle ° | Height mm | Storm ms | Veil | Final sand mm | Final clock ms |
|---|---:|---:|---:|---|---|---|---|---|---:|---:|
| Pair | 40 | 2% | 7200 | 0.62/3.85/5.35 | 0.86/8.91/60.46 | 3.4/53.1/108.6 | 7.9/12.6/18.5 | 0.0000/0.0009/0.0016 | 0.0 | 14.1 |
| Room | 40 | 2% | 7200 | 0.42/6.12/13.71 | 0.83/9.33/69.85 | 7.7/57.4/115.3 | 2.9/7.7/14.2 | 0.0000/0.0004/0.0014 | 14.7 | 6.1 |
| Late | 40 | 2% | 6374 | 0.54/6.43/13.71 | 0.97/10.58/69.85 | 7.7/59.2/115.3 | 3.2/9.5/13.5 | 0.0000/0.0003/0.0009 | 15.1 | 5.4 |
| Pair | 40 | 5% | 7200 | 0.69/3.91/5.31 | 0.84/9.21/62.13 | 3.6/55.4/112.1 | 8.0/13.6/18.1 | 0.0000/0.0008/0.0018 | 0.0 | 14.6 |
| Room | 40 | 5% | 7200 | 0.45/6.28/13.92 | 0.85/8.94/59.73 | 7.5/57.6/115.3 | 2.5/8.5/13.2 | 0.0000/0.0003/0.0014 | 14.7 | 6.7 |
| Late | 40 | 5% | 6372 | 0.58/6.59/13.93 | 1.00/9.60/59.73 | 7.5/59.7/115.3 | 3.7/10.4/20.8 | 0.0000/0.0004/0.0015 | 15.1 | 5.5 |
| Pair | 120 | 2% | 7200 | 0.62/3.65/5.39 | 0.99/10.45/109.03 | 3.8/56.1/106.8 | 8.3/16.1/19.0 | 0.0000/0.0009/0.0015 | 0.0 | 14.2 |
| Room | 120 | 2% | 7200 | 1.32/6.50/14.35 | 1.25/17.81/92.44 | 7.7/58.3/115.3 | 3.4/9.1/12.6 | 0.0000/0.0004/0.0013 | 14.7 | 6.1 |
| Late | 120 | 2% | 6267 | 1.61/6.87/14.36 | 1.37/20.16/92.44 | 7.6/60.2/115.3 | 4.0/11.3/20.8 | 0.0000/0.0003/0.0014 | 15.1 | 7.2 |
| Pair | 120 | 5% | 7200 | 0.65/3.58/5.26 | 1.01/10.73/110.93 | 4.1/56.0/107.9 | 7.5/12.6/17.7 | 0.0000/0.0008/0.0016 | 0.0 | 10.9 |
| Room | 120 | 5% | 7200 | 1.34/6.60/14.35 | 1.26/17.60/97.12 | 7.4/58.1/115.3 | 3.2/8.7/12.2 | 0.0000/0.0004/0.0011 | 14.7 | 5.6 |
| Late | 120 | 5% | 6269 | 1.65/6.95/14.35 | 1.41/19.38/97.12 | 7.4/60.2/115.3 | 3.1/9.0/12.5 | 0.0000/0.0002/0.0009 | 15.1 | 10.3 |
| Pair | 250 | 2% | 7200 | 0.42/3.49/4.82 | 0.74/11.23/148.33 | 4.1/53.3/117.6 | 8.8/14.0/25.0 | 0.0000/0.0009/0.0027 | 0.0 | 11.8 |
| Room | 250 | 2% | 7177 | 2.43/7.70/15.12 | 1.66/32.64/155.52 | 7.7/58.6/115.3 | 2.9/10.9/24.6 | 0.0000/0.0005/0.0026 | 14.7 | 12.1 |
| Late | 250 | 2% | 6091 | 3.23/8.06/15.14 | 1.79/36.89/155.52 | 7.5/61.2/115.3 | 3.8/17.3/25.0 | 0.0000/0.0005/0.0015 | 15.1 | 7.1 |
| Pair | 250 | 5% | 7200 | 0.42/3.33/4.66 | 0.76/11.42/143.39 | 4.4/52.7/125.9 | 8.6/13.3/20.4 | 0.0000/0.0007/0.0022 | 0.0 | 14.8 |
| Room | 250 | 5% | 7180 | 2.43/7.48/14.91 | 1.67/32.63/155.66 | 7.7/58.6/115.3 | 3.4/10.6/16.7 | 0.0000/0.0005/0.0018 | 14.7 | 3.3 |
| Late | 250 | 5% | 6066 | 3.26/7.77/14.92 | 1.86/36.91/155.66 | 7.5/61.3/115.3 | 3.0/8.3/12.5 | 0.0000/0.0002/0.0007 | 15.1 | 6.6 |

The six machines finished their last slide, slope visit or grain flight 170–277 ticks after parking. All 36 pair runs matched on the checked equal-tick terrain.

### Recovery under loss

The test keeps one observer at each site after parking and checks that every saved rear-wheel contact is measured within 120 m at both deadlines. The limits are 20 mm and 0.1 packing at two seconds after rest for the 40 and 120 ms links and five seconds after rest for 250 ms. The second measurement comes at twice the deadline. Loss, the clock and the solver stay active. At rest the fixture renews the normal 20-second protection against wind erosion on all three machines. Separate wind and return tests cover fresh erosion.

All 36 room drives passed both measurements. Each row gives the worst result across three latencies and two loss rates for one machine. A partition can delay delivery indefinitely.

| Machine index | On time | Within twice | Height mm, first / second | Packing, first / second |
|---|---:|---:|---:|---:|
| 0 | 6/6 | 6/6 | 15.135 / 15.135 | 0.0621 / 0.0621 |
| 1 | 6/6 | 6/6 | 13.553 / 13.553 | 0.0624 / 0.0624 |
| 2 | 6/6 | 6/6 | 14.482 / 14.482 | 0.0643 / 0.0643 |
| 3 | 6/6 | 6/6 | 14.691 / 14.691 | 0.0589 / 0.0589 |
| 4 | 6/6 | 6/6 | 14.253 / 14.253 | 0.0680 / 0.0680 |
| 5 | 6/6 | 6/6 | 13.923 / 13.923 | 0.0577 / 0.0577 |

The burst test fills the rotation with 768 old tracks. One of two observers loses 64 consecutive simulation ticks of new frames, including all three early offers. The other observer continues requesting and receiving updates. The missing rut arrived 142 ticks (1.18 s) after the cut.

### Comparing solo and room sand

`sync_flow.gd` compares a 201×201 cell region in an offline world, a one-seat room, a two-seat writer and a receiving rider. Both writers matched offline height and packing exactly in all eight scenarios at both link settings. The first six rows measure after two seconds of rest at 120 ms and 2% loss and five seconds at 250 ms and 5% loss. Wind runs for 30 seconds, then pauses for the same delivery windows. Swash is measured during ongoing erosion at tick 2,000.

| Scenario | Last active tick, zero-based | Largest replica height error, mm |
|---|---:|---:|
| Wheel skid | 35 | 15.981 |
| 13×13 pit | 72 | 15.945 |
| Long face | 78 | 15.997 |
| Bank collapse | 71 | 15.903 |
| Undercut | 67 | 15.989 |
| Grain impact | 48 | 15.860 |
| Wind | ongoing | 17.448 |
| Swash | ongoing | 17.125 |

In two additional storm runs the observer left the track, travelled 450 m away and returned after the wind had moved sand. The surface difference fell from 75.84 mm on return to 15.93 mm within each link's deadline.

### Ongoing digging

With full gas against the brake the observer saw the first 50 mm of digging 16 to 37 ticks after they were cut, on both links. The MX dug 290 mm and the observer saw 287 mm. The ATV dug 237 mm and the observer saw 236 mm. It creeps while it digs, and where it enters a square the observer already holds a copy of, the hole shows with the next copy, 0.9 s later at 120 ms and 1.3 s at 250 ms. The quiet-ground tolerances apply only after the cut settles.

### Crossings, ten riders and clocks

Two drivers cross on a dune or on black sand and write the same cell on the same tick. A third rider joins without history two seconds later. The test compares 161×161 cells at the deadlines and again after storm erosion and delivery. The regression suite includes a lossless crossing where a few grains on one machine used to hide the other rider's wheel cut.

A spectator parked 450 m away also receives the watched rider's old track. The ten-rider test cuts four-wheel tracks for one second, then checks three 69×69 regions per trail across 90 observer pairs. All 90 machine appearances matched the checked tolerances at one second. The 250 ms ten-rider case includes a two-second hold, the 120 ms case uses jitter and loss alone.

| Link | Deadline | Crossing mm / packing | Fresh join mm / packing | Ten trails mm / packing | Ten-clock spread after lock |
|---|---:|---:|---:|---:|---:|
| 120 ms, 2% | 2 s | 15.999 / 0.0706 | 15.999 / 0.0706 | 16.000 / 0.0706 | 16.96 ms |
| 250 ms, 5% | 5 s | 15.996 / 0.0706 | 15.996 / 0.0706 | 16.000 / 0.0706 | 37.50 ms |

The long test starts at 1,470 s on the leader and zero on the follower. It spans 88,000 ticks (733.3 s) at 250 ms with 5% loss and 150 ppm drift. Worst post-lock error was 20.84 ms. The eight-second late loader finished 4.66 ms from the continuing ride. A suspended leader recovered to 5.05 ms. The first late echo after entry recovered to 0.34 ms. Peak visible correction was 0.400 ms per tick. The reconnect test also changes the follower’s seat with a 1,470 s offset and checks that the tide stays within 100 ms and an earlier unshared track reaches the leader. Persistent link asymmetry can bias the half-round-trip estimate.

### Relay budget

The measured first second includes 30 poses and five standard beacons per sender. Counts exclude transport framing, with no simulated loss deducted from the budget. Fan-out includes two sender bytes per copy.

| Link | Largest pose | Largest sender per second | All upstream per second | Nine copies per sender per second |
|---|---:|---:|---:|---:|
| 120 ms, 2% | 940 B | 28,400 B | 282,350 B | 2,547,450 B |
| 250 ms, 5% | 940 B | 28,190 B | 280,370 B | 2,529,630 B |

With maximum extensions, 30 × 940 B poses, 5 × 450 B beacons and 4 × 316 B worm messages total 39 messages and 31,714 B per sender per second. One further stop message fits the 40-message limit. No new send timer is required.

The measurements cover simulated links only. They do not establish service throughput, delivery during a partition, identical active wheel paths, graphical equivalence, or convergence of every cell on a long route. The runs used local headless clients and simulated transport.
