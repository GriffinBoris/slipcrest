extends RefCounted

# Tire-sized features are fixed in metres. This data is independent of the
# rendering device, detail settings and rider order. See contact.gdshaderinc.
const GRAVEL := 0
const CLAY := 1
const CRUST := 2
const SCREE := 3
const PITCH := .000375
const Field = preload("res://src/simulation/terrain/TerrainField.cs")
static var data: PackedByteArray = Field.ContactData()
static var texture: ImageTexture

static func survey() -> ImageTexture:
	if not texture:
		var image := Image.create_from_data(256,256,false,Image.FORMAT_RGBA8,data)
		image.generate_mipmaps()
		texture=ImageTexture.create_from_image(image)
	return texture

static func sample(u:float, v:float, channel:int) -> float:
	return Field.ContactSample(u, v, channel)

static func lift(x:float,z:float,d:float,pad:float,mx:float,salt:float) -> float:
	return Field.Lift(x, z, d, pad, mx, salt)
