using Godot;
using Slipcrest.Gameplay;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

// Godot exposes instance properties to GDScript. Read the live C# constants here.
public partial class HudLabels : RefCounted
{
    public int BasinMxTotal => BasinCircuit.Total;
    public GArray CopperRoomGroups => CopperRoom.GROUPS;
    public double CopperRunHold => Delivery.DeliveryRoute.Hold;
    public string CopperRunLabel(int stop) => CopperRun.LABEL[stop];
    public Vector2 CopperRunStop(int stop) => CopperRun.STOPS[stop];
    public string CopperRunWork(int stage) => CopperRun.WORK[stage];
    public int DispatchTourLength => DispatchTour.LENGTH;
    public GArray DispatchTourLocations => DispatchTour.LOCATIONS;
    public GArray FieldGamesFleet => FieldGames.FLEET;
    public GArray FieldGamesGuide => FieldGames.GUIDE;
    public GArray FieldGamesHints => FieldGames.HINTS;
    public GArray FieldGamesMenu => FieldGames.MENU;
    public int FieldGamesSpeed => FieldGames.Speed;
    public int FieldGamesTag => FieldGames.Tag;
    public int FieldGamesMx => FieldGames.MX;
    public GArray KeyBindingsLabels => KeyBindings.LABELS;
    public GArray MachineDrawbar => Machine.DRAWBAR;
    public int MachineUtv => Machine.UTV;
    public int RallyCount => Rally.COUNT;
    public int RallyLive => Rally.LIVE;
    public int RallyMoto => Rally.MOTO;
    public int RallyOpen => Rally.OPEN;
    public int RallyResults => Rally.RESULTS;
    public int RallyTag => Rally.TAG;
    public GArray RallyTypes => Rally.TYPES;
    public int RideControlsLeft => RideControls.LEFT;
    public int RideControlsRight => RideControls.RIGHT;
    public int RideEventsBuild => RideEvents.BUILD;
    public int RideEventsDrag => RideEvents.DRAG;
    public int RideEventsHeron => RideEvents.HERON;
    public int RideEventsFlags => RideEvents.FLAGS;
    public int RideEventsFollow => RideEvents.FOLLOW;
    public int RideEventsFree => RideEvents.FREE;
    public GArray RideEventsNames => RideEvents.NAMES;
    public int RideEventsStyle => RideEvents.STYLE;
    public GArray RideGameCams => RideGame.CAMS;
    public GArray RideGameDescriptions => RideGame.DESCRIPTIONS;
    public int RideGameModeFriend => RideGame.Mode.FRIEND;
    public int RideGameModeGarage => RideGame.Mode.GARAGE;
    public int RideGameModeHelp => RideGame.Mode.HELP;
    public int RideGameModePause => RideGame.Mode.PAUSE;
    public int RideGameModeReplay => RideGame.Mode.REPLAY;
    public int RideGameModeRide => RideGame.Mode.RIDE;
    public int RideGameModeShop => RideGame.Mode.SHOP;
    public int RideGameModeWalk => RideGame.Mode.WALK;
    public GArray RideGameNotes => RideGame.NOTES;
    public GArray RideGameParts => RideGame.PARTS;
    public GArray RideGameRides => RideGame.RIDES;
    public GArray RidePreferencesLabels => RidePreferences.LABELS;
    public int RidePreferencesShadows => RidePreferences.SHADOWS;
    public GArray RidePreferencesTips => RidePreferences.TIPS;
    public double TowMaxDistance => Tow.MAX_DISTANCE;
    public double TowMaxSpeed => Tow.MAX_SPEED;
}
