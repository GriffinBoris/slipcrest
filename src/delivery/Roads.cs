using Godot;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

public partial class Roads : RefCounted
{
    // Generated from terrain elevations by tools/grade.py
    public static readonly GArray LEGS = new GArray
    {
        new GArray
        {
            new Vector2(-214, -238),
            new Vector2(-214, -194),
            new Vector2(-205, -166),
            new Vector2(-172, -144),
            new Vector2(-131, -120),
            new Vector2(-96, -88),
            new Vector2(-62, -54),
            new Vector2(-27, -23),
            new Vector2(12, 4),
            new Vector2(16, 42)
        },
        new GArray
        {
            new Vector2(16, 42),
            new Vector2(18, 73),
            new Vector2(43, 101),
            new Vector2(51, 146),
            new Vector2(62, 191),
            new Vector2(82, 233),
            new Vector2(114, 266),
            new Vector2(154, 289),
            new Vector2(196, 309),
            new Vector2(240, 321),
            new Vector2(286, 321),
            new Vector2(326, 299),
            new Vector2(338, 330),
            new Vector2(338, 370)
        },
        new GArray
        {
            new Vector2(338, 370),
            new Vector2(338, 409),
            new Vector2(311, 443),
            new Vector2(275, 422),
            new Vector2(238, 403),
            new Vector2(201, 386),
            new Vector2(163, 369),
            new Vector2(125, 355),
            new Vector2(84, 347),
            new Vector2(45, 334),
            new Vector2(6, 317),
            new Vector2(-33, 299),
            new Vector2(-71, 280),
            new Vector2(-109, 261),
            new Vector2(-145, 238),
            new Vector2(-181, 214),
            new Vector2(-206, 182),
            new Vector2(-218, 143),
            new Vector2(-236, 105),
            new Vector2(-255, 69),
            new Vector2(-275, 33),
            new Vector2(-292, -5),
            new Vector2(-303, -45),
            new Vector2(-315, -84),
            new Vector2(-312, -131),
            new Vector2(-310, -178),
            new Vector2(-293, -222),
            new Vector2(-273, -265),
            new Vector2(-254, -308),
            new Vector2(-216, -284),
            new Vector2(-214, -238)
        },
        new GArray
        {
            new Vector2(-181, 214),
            new Vector2(-213, 239),
            new Vector2(-221, 279),
            new Vector2(-230, 318),
            new Vector2(-267, 335),
            new Vector2(-309, 334),
            new Vector2(-350, 328),
            new Vector2(-391, 328),
            new Vector2(-433, 325),
            new Vector2(-474, 321),
            new Vector2(-484, 362),
            new Vector2(-484, 390)
        }
    };
}
