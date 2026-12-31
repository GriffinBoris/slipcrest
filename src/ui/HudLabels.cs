using Godot;
using Slipcrest.Gameplay;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

// Godot exposes instance properties to GDScript. Read the live C# constants here.
public partial class HudLabels : RefCounted
{
    public string DrivingHint => GarageMenu.HINTS["Driving"].AsString();
    public GArray KeyBindingsLabels => KeyBindings.LABELS;
    public GArray MachineDrawbar => Machine.DRAWBAR;
    public int MachineUtv => Machine.UTV;
    public int RideControlsLeft => RideControls.LEFT;
    public int RideControlsRight => RideControls.RIGHT;
    public int RideEventsBuild => RideEvents.BUILD;
    public int RideEventsDrag => RideEvents.DRAG;
    public int RideEventsFlags => RideEvents.FLAGS;
    public int RideEventsFollow => RideEvents.FOLLOW;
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
    public bool RideMenuExit(string label) => RideMenu.exit(label);
    public GArray RidePreferencesLabels => RidePreferences.LABELS;
    public int RidePreferencesShadows => RidePreferences.SHADOWS;
    public GArray RidePreferencesTips => RidePreferences.TIPS;
    public double TowMaxDistance => Tow.MAX_DISTANCE;
    public double TowMaxSpeed => Tow.MAX_SPEED;
}
