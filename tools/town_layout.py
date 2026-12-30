"""Places of the painted signs in assets/ground/town_signs.png, in pixels."""

SHEET = (2048, 1536)
# Left, top, width, height.
SIGNS = {
    "canopy": (0, 0, 2048, 150), "parts": (0, 158, 1000, 250), "service": (1024, 158, 1000, 250),
    "fuel": (0, 416, 760, 200), "cafe": (768, 416, 640, 250), "post": (1416, 416, 632, 200),
    "logo": (0, 624, 240, 240), "pump": (248, 624, 180, 240), "prices": (436, 624, 240, 390),
    "menu": (684, 674, 220, 340), "ice": (912, 674, 260, 150), "open": (912, 832, 260, 110),
    "cola": (1180, 674, 200, 340), "danger": (1388, 674, 200, 140), "poster": (1388, 822, 140, 192),
    "mail": (1536, 822, 170, 90), "tyres": (1596, 624, 440, 190),
    "plate": (0, 872, 428, 150),
}
BOARDS = ["COPPER WELLS", "SIX PACK", "HIGH DIVIDE", "STAR PASS", "HERON WASH", "MIRAGE FLATS", "1/2 MI", "ALDER FLATS"]


def cell(name):
    if name in SIGNS:
        return SIGNS[name]
    i = BOARDS.index(name)
    return (i % 2 * 1024, 1024 + i // 2 * 110, 1024, 110)
