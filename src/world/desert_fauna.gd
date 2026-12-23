extends "res://src/world/life_shapes.gd"
# +Z is the nose, Y up. Give the wing roots, neck and leg segments their
# own mesh so each member of a flock or herd can move independently.
const WHITE := Color("eadcc2")
const SOOT := Color("302725")
const TAN := Color("b99168")


func rounded(center: Vector3, size: Vector3, hue: Color, tilt := 0.):
	var last := PackedVector3Array()
	for j in 9:
		var ring := PackedVector3Array()
		var a := PI*(j/8.-.5)
		for k in 14:
			var r := cos(a)
			var v := Vector3(r*cos(TAU*k/14.),sin(a),r*sin(TAU*k/14.))
			ring.append(center+(size*v).rotated(Vector3.RIGHT,tilt))
		strip(last,ring,hue.darkened((8.-j)*.027),true)
		last = ring


func animals():
	# A saddle of pale fur over dark stockings and a long black tail.
	rounded(Vector3.ZERO,Vector3(.217,.298,.639),WHITE,-.035)
	rounded(Vector3(0.,.02,.354),Vector3(.225,.32,.28),WHITE)
	rounded(Vector3(0.,.023,-.435),Vector3(.231,.292,.26),WHITE)
	rounded(Vector3(0.,-.186,-.01),Vector3(.165,.135,.463),Color("ad805a"))
	for side: float in [-1.,1.]:
		rounded(Vector3(.135*side,.016,-.45),Vector3(.118,.27,.197),WHITE)
		rounded(Vector3(.195*side,-.12,.374),Vector3(.052,.136,.082),TAN)
		_pole(Vector3(.182*side,-.134,.373),Vector3(.174*side,-.166,-.46),.023,TAN)
	_pole(Vector3(0.,.123,-.62),Vector3(0.,-.19,-.821),.021,TAN)
	rounded(Vector3(0.,-.24,-.834),Vector3(.039,.124,.037),SOOT,.31)
	save("oryx")
	# Hinge at the base of the neck. Brow, nose stripe, cheek stripe and ears.
	rounded(Vector3(0.,.17,.102),Vector3(.148,.326,.16),WHITE,.5)
	rounded(Vector3(0.,.422,.278),Vector3(.112,.135,.183),WHITE,.32)
	rounded(Vector3(0.,.352,.41),Vector3(.085,.079,.166),WHITE,.55)
	rounded(Vector3(0.,.29,.515),Vector3(.077,.064,.069),SOOT)
	rounded(Vector3(0.,.445,.412),Vector3(.046,.044,.17),SOOT,.58)
	for side: float in [-1.,1.]:
		var eye := Vector3(side*.104,.456,.323)
		rounded(eye,Vector3(.018,.025,.021),SOOT)
		_pole(eye,Vector3(side*.055,.277,.506),.018,SOOT)
		_pole(eye,Vector3(side*.093,.542,.212),.021,SOOT)
		var ear := Vector3(side*.07,.5,.19)
		_pole(ear,ear+Vector3(side*.096,.098,-.083),.035,TAN)
		var tip := Vector3(side*.073,.511,.205)
		for j in 12:
			var next := tip + Vector3(side*.006,.069-.002*j,-.044-.003*j)
			_pole(tip,next,.029-.002*j,SOOT if j%2 else Color("584136"))
			tip = next
	save("neck")
	# Joint-to-joint unit lengths. Width remains independent of extension.
	rounded(Vector3(0.,.37,0.),Vector3(.078,.48,.087),WHITE)
	_pole(Vector3.UP*.43,Vector3.UP,.038,SOOT)
	save("upper")
	_pole(Vector3.ZERO,Vector3.UP*.81,.029,Color("644532"))
	_pole(Vector3.UP*.8,Vector3.UP,.029,WHITE)
	rounded(Vector3(0.,.975,.018),Vector3(.043,.087,.074),SOOT)
	save("shin")
	rounded(Vector3.ZERO,Vector3(.077,.077,.248),Color("56483f"))
	rounded(Vector3(0.,.043,.173),Vector3(.065,.062,.093),Color("453a32"))
	_pole(Vector3(0.,.042,.238),Vector3(0.,.026,.293),.015,Color("b5924a"))
	_quad(Vector3(-.048,0.,-.09),Vector3(-.128,.022,-.38),Vector3(.128,.022,-.38),
		Vector3(.048,0.,-.09),Color("302a24"))
	save("bird")
	# Tapered primary feathers, with buff edges on the secondaries.
	for j in 15:
		var f := j/15.
		var base := Vector3(.71*f,.092*sin(f*PI),.08-.17*f*f)
		var next := Vector3(.71*(j+1)/15.,.092*sin((j+1)*PI/15.),.08-.17*pow((j+1)/15.,2.))
		var long := Vector3(.07+.147*f,-.071,-.31+.138*f)
		var edge := Color("2b2726") if j>=9 else Color("7c6853")
		_quad(base,next,next+long*.78,base+long*.78,edge)
		_quad(base+long*.78,next+long*.78,next+long,base+long*.97,SOOT)
	save("wing")
