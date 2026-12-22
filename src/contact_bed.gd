extends RefCounted

# Tire-sized features are fixed in metres. This data is independent of the
# rendering device, detail settings and rider order. See contact.gdshaderinc.
const GRAVEL := 0
const CLAY := 1
const CRUST := 2
const SCREE := 3
const PITCH := .000375
static var data := FileAccess.get_file_as_bytes("res://assets/sand/contact.bin")
static var texture: ImageTexture

static func survey() -> ImageTexture:
	if not texture:
		var image := Image.create_from_data(256,256,false,Image.FORMAT_RGBA8,data)
		image.generate_mipmaps()
		texture=ImageTexture.create_from_image(image)
	return texture

# Packed linear height, with the same wrapping and half-texel offset as
# the 2K source. Never read a lossy GPU texture back into the simulation.
static func sample(u:float, v:float, channel:int) -> float:
	var x:=u*256.-.5
	var z:=v*256.-.5
	var i:=floori(x)
	var j:=floori(z)
	var l:=(i&255)*4+channel
	var r:=((i+1)&255)*4+channel
	var a:=(j&255)*1024
	var b:=((j+1)&255)*1024
	return (lerpf(lerpf(data[a+l],data[a+r],x-i),lerpf(data[b+l],data[b+r],x-i),z-j)-128.)*PITCH

# Project the two scans across one continuous, warped surface. Material
# boundaries and wear are smooth so a wheel never crosses a tile step.
static func lift(x:float,z:float,d:float,pad:float,mx:float,salt:float) -> float:
	if pad+mx+salt==0. and d>=5.4:
		return 0.
	var layer:=GRAVEL
	var cover:=0.
	var ore:=0.
	var wear:=0.
	var shoulder:=0.
	var size:=3.
	var toe:=0.
	var scuff:=0.
	if salt>0.:
		layer=CRUST
		cover=salt
		size=1.5
		x-=11469.
	elif mx>0.:
		layer=CLAY
		cover=smoothstep(0.,.94,mx)
		size=1.5
		var lane:=Vector2(x-149.,maxf(0.,absf(z+123.)-80.)).length()-42.
		# Two paths wander around the bank. The wide packed line loses
		# loose relief, with narrow troughs and pushed-up edges inside.
		var path:=lane+1.43*sin(.047*x+.036*z)+.63*sin(.139*z-.106*x)
		var sweep:=sin(.262*z+.173*x)
		var left:=absf(path+2.47+.23*sweep)
		var right:=absf(path-.89+.49*cos(.154*z-.121*x))
		var crossing:=minf(left,right)
		var groove:=1.-smoothstep(.088,.395,crossing)
		var edge:=1.-smoothstep(.034,.226,absf(crossing-.447))
		var line:=1.-smoothstep(2.,8.5,absf(path+.96))
		wear=minf(.95,line*(.61+.14*sweep)+groove*.28)
		scuff=(.016*edge-.047*groove)*(.84+.24*sweep)
		shoulder=smoothstep(3.5,8.5,absf(lane))
	else:
		var road:=1.-smoothstep(2.8,5.4,d)
		cover=maxf(road,smoothstep(.01,.81,pad))
		if cover<=0.:
			return 0.
		ore=1.-smoothstep(49.,82.,Vector2(x-338.,z-370.).length())
		wear=maxf(.16*pad,.71*(1.-smoothstep(.10,.71,absf(d-1.12))))
		shoulder=smoothstep(2.36,3.44,d)*(1.-smoothstep(3.73,5.4,d))
		toe=1.-smoothstep(.04,.39,absf(d-1.66))
	var sx:=sin(.179*x+.121*z)
	var sz:=cos(.203*z-.082*x)
	var bx:=sin(.863*x-.439*z+1.84*sz)
	var bz:=sin(.531*x+1.017*z+1.57*sx)
	var pocket:=sin(3.452*x+1.897*z+2.15*bx+sz)
	var crown:=cos(3.971*z-2.37*x+2.26*bz+sx)
	var w:=smoothstep(.12,.88,.5+.27*pocket+.21*crown+.16*bx+.12*sz)
	var other:=layer
	if layer==GRAVEL:
		other=SCREE
		w=lerpf(.032+.58*w,.42+.56*w,ore)*(1.-.65*wear)
	var u:=x+.94*sx+.144*bx
	var v:=z+.83*sz+.127*bz
	var a:=sample(u/size,v/size,layer)
	u=x+.65*sz-.136*bx
	v=z+.73*sx-.143*bz
	var inv:=.847/(2. if other==SCREE else size)
	var b:=sample((.517*u-.856*v)*inv+.39,(.856*u+.517*v)*inv+.14,other)
	# Raised fragments stand proud where two beds meet. The broader
	# lenses vary with the bank and leave finer material in traffic lines.
	w=smoothstep(.075,.925,w+(b-a)*13.*w*(1.-w))
	var lens:=.53*pocket+.31*crown+.16*bx
	var mass:=.009 if layer==CRUST else .027+.015*ore+.018*shoulder
	var ridge:=.022*toe+.032*shoulder
	return cover*(scuff+(lerpf(a,b,w)+lens*mass)*(1.-.69*wear)+ridge*(.79+.32*bx+.27*crown))
