using Godot;
using Slipcrest.Gameplay;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

// Godot exposes instance properties to GDScript. Read the live C# constants here.
public partial class RideFixtures : RefCounted
{
    // Exercise the packet replay solver on both surfaces in memory. The
    // release assembly omits this fixture and only admits dry network rides.
    public void FloodBasin(Sand sand) => sand.field.Flooded = true;
    public Vector2 PlaceAt(int id) => Places.Get(id).At;
    public string PlaceName(int id) => Places.Get(id).Name;
    public int[] PlaceIds => Places.All.ToArray().Select(p => p.Id).ToArray();
    public Vector2 WashCenter => new(Simulation.Terrain.Wash.X, Simulation.Terrain.Wash.Z);
    public int WashLevel => Simulation.Terrain.Wash.Level;
    public byte[] ContactBedData => Simulation.Terrain.TerrainField.ContactData();
    public double DesertMapRange => DesertMap.RANGE;
    public int DesertSkyCycle => DesertSky.CYCLE;
    public double DesertSkyCycleLength => DesertSky.CYCLE_LENGTH;
    public Vector2 DistrictGarage => District.GARAGE;
    public Vector2 DistrictPark => District.PARK;
    public int FriendLinkBuild => FriendLink.BUILD;
    public int FriendLinkHeader => FriendLink.HEADER;
    public int FriendLinkHello => FriendLink.HELLO;
    public int FriendLinkLeave => FriendLink.LEAVE;
    public int FriendLinkMtu => FriendLink.MTU;
    public int FriendLinkStart => FriendLink.START;
    public int FriendLinkVersion => FriendLink.VERSION;
    public string FriendLobbyDirect => FriendLobby.DIRECT;
    public string FriendLobbyInternet => FriendLobby.INTERNET;
    public double FriendPoseLimit => FriendPose.LIMIT;
    public int FriendPoseMagic => FriendPose.MAGIC;
    public int FriendPosePreviousMagic => FriendPose.PREVIOUS_MAGIC;
    public int FriendPoseRutWord => FriendPose.RUT_WORD;
    public int FriendPoseWheelWords => FriendPose.WHEEL_WORDS;
    public int GameUpdatesRecheckMs => GameUpdates.RECHECK_MS;
    public int GroundMeshFarWidth => GroundMesh.FAR_WIDTH;
    public int GroundMeshNearGrid => GroundMesh.NEAR_GRID;
    public int GroundMeshW => GroundMesh.W;
    public GArray KeyBindingsActions => KeyBindings.ACTIONS;
    public GArray KeyBindingsDefaults => KeyBindings.DEFAULTS;
    public int LivingDesertPuffs => LivingDesert.PUFFS;
    public int LivingDesertWhirls => LivingDesert.WHIRLS;
    public double MachineCrashTime => Machine.CRASH_TIME;
    public double MachineThrowTime => Machine.THROW_TIME;
    public double MachineG => Machine.G;
    public double MachineIdle => Machine.IDLE;
    public int MachineMotorBigBore => Machine.Motor.BIG_BORE;
    public int MachineMotorRaceBuild => Machine.Motor.RACE_BUILD;
    public int MachineMotorStock => Machine.Motor.STOCK;
    public int MachineMx => Machine.MX;
    public GArray MachinePartCounts => Machine.PART_COUNTS;
    public int MachinePowerHoleshot => Machine.Power.HOLESHOT;
    public int MachinePowerStandard => Machine.Power.STANDARD;
    public int MachinePowerUnlimited => Machine.Power.UNLIMITED;
    public int MachineRail => Machine.RAIL;
    public GArray MachineRatedWatts => Machine.RATED_WATTS;
    public GArray MachineRatios => Machine.RATIOS;
    public double MachineRpmPerRad => Machine.RPM_PER_RAD;
    public int MachineTruck => Machine.TRUCK;
    public int MachineTwin => Machine.TWIN;
    public int MachineUtility => Machine.UTILITY;
    public int MachineUtv => Machine.UTV;
    public GArray ModePickerSolo => ModePicker.SOLO;
    public GArray ModePickerSplit => ModePicker.SPLIT;
    public int PredictionMaxLead => Prediction.MAX_LEAD;
    public int RallyConvoy => Rally.CONVOY;
    public int RallyCount => Rally.COUNT;
    public int RallyCourse => Rally.COURSE;
    public int RallyCrown => Rally.CROWN;
    public int RallyDrag => Rally.DRAG;
    public int RallyInfection => Rally.INFECTION;
    public int RallyJump => Rally.JUMP;
    public int RallyLive => Rally.LIVE;
    public int RallyHeron => Rally.HERON;
    public int RallyOpen => Rally.OPEN;
    public int RallyRescue => Rally.RESCUE;
    public int RallyResults => Rally.RESULTS;
    public int RallyStunt => Rally.STUNT;
    public int RallyTag => Rally.TAG;
    public int RideControlsLeft => RideControls.LEFT;
    public int RideControlsRight => RideControls.RIGHT;
    public int RideEventsBuild => RideEvents.BUILD;
    public int RideEventsCustom => RideEvents.CUSTOM;
    public int RideEventsDrag => RideEvents.DRAG;
    public int RideEventsHeron => RideEvents.HERON;
    public int RideEventsFollow => RideEvents.FOLLOW;
    public int RideEventsFree => RideEvents.FREE;
    public int RideEventsSprint => RideEvents.SPRINT;
    public int RideEventsStyle => RideEvents.STYLE;
    public GArray RideGameChoices => RideGame.CHOICES;
    public int RideGameMarked => RideGame.MARKED;
    public int RideGameModeFriend => RideGame.Mode.FRIEND;
    public int RideGameModeGarage => RideGame.Mode.GARAGE;
    public int RideGameModeHelp => RideGame.Mode.HELP;
    public int RideGameModeJoin => RideGame.Mode.JOIN;
    public int RideGameModePause => RideGame.Mode.PAUSE;
    public int RideGameModeRide => RideGame.Mode.RIDE;
    public int RideGameModeShop => RideGame.Mode.SHOP;
    public int RideGameModeWalk => RideGame.Mode.WALK;
    public GArray RideGameNotes => RideGame.NOTES;
    public GArray RideGameParts => RideGame.PARTS;
    public GArray RideGameRides => RideGame.RIDES;
    public int RidePreferencesAa => RidePreferences.AA;
    public double RidePreferencesBalanced => RidePreferences.BALANCED;
    public int RidePreferencesPerformance => RidePreferences.PERFORMANCE;
    public int RidePreferencesShadows => RidePreferences.SHADOWS;
    public int RideSandSteps => RideSand.STEPS;
    public int RideSandStride => RideSand.STRIDE;
    public int RideStateClock => RideState.CLOCK;
    public int RideStateHeader => RideState.HEADER;
    public GArray RideStateRest => RideState.REST;
    public int RoomCampCodec => RoomCamp.CODEC;
    public int RoomCampLimit => RoomCamp.LIMIT;
    public int RoomCampSize => RoomCamp.SIZE;
    public int RoomCampWide => RoomCamp.WIDE;
    public string RoomLinkEndpoint => RoomLink.ENDPOINT;
    public Vector2 SurfaceError(Sand a, Sand b, Vector2I center, int radius)
    {
        var error = Vector2.Zero;
        for (int y = -radius; y <= radius; ++y)
            for (int x = -radius; x <= radius; ++x)
            {
                var cell = center + new Vector2I(x, y);
                error.X = Math.Max(error.X, (float)Math.Abs(a.soil.Pixel(cell) - b.soil.Pixel(cell)));
                error.Y = Math.Max(error.Y, (float)Math.Abs(a.soil.PackedCell(cell) - b.soil.PackedCell(cell)));
            }
        return error;
    }

    public Vector2I ThinBed()
    {
        for (int z = -4000; z <= 4000; z += 32)
            for (int x = -4000; x <= 4000; x += 32)
            {
                var cell = new Vector2I(x * 16, z * 16);
                double step = Simulation.Multiplayer.PatchRepair.Step;
                if (Simulation.Terrain.TerrainField.SedimentDepth(x * step, z * step) < .25) return cell;
            }
        throw new InvalidOperationException("No shallow sediment found in the survey.");
    }

    public int ClockSource(RoomSand sand) => sand.Sync.Source;
    public bool CanEnter(RoomSand sand) => sand.Sync.Enter(sand.ticks);
    public void RefreshRoster(RoomRide ride) => ride.ground.Sync.Roster(ride.room, ride.ground.repair);
    public int RoomRepairBlock => Simulation.Multiplayer.PatchRepair.Block;
    public double RoomRepairStep => Simulation.Multiplayer.PatchRepair.Step;
    public int SandAllEdges => Sand.ALL_EDGES;
    public Vector3 SandDownwind => Sand.DOWNWIND;
    public int SandEdgeX => Sand.EDGE_X;
    public int SandN => Sand.N;
    public double SandPeriod => Sand.PERIOD;
    public double SandPitch => Sand.PITCH;
    public int SandPlumesCap => SandPlumes.CAP;
    public double SandSpan => Sand.SPAN;
    public int SandTile => Sand.TILE;
    public double TowMaxForce => Tow.MAX_FORCE;
    public int TrailStoreKeep => TrailStore.KEEP;
    public int TrailStoreMagic => TrailStore.MAGIC;
    public GArray VehicleRigBodyTag => VehicleRig.BODY_TAG;
    public GArray VehicleRigDetails => VehicleRig.DETAILS;
    public GArray VehicleRigPaints => VehicleRig.PAINTS;
    public GArray VehicleRigRims => VehicleRig.RIMS;
    public PackedScene VehicleRigSport => VehicleRig.SPORT;
    public GArray WorkshopLabels => Workshop.LABELS;
}
