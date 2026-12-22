extends RefCounted

# Two full laps. Positive Z down the east straight, then counterclockwise
# in XZ. Gate zero is also the finish. Check the swept line at physics rate.
const CENTER := Vector2(149.,-123.)
const START := CENTER+Vector2(42.,-53.)
const COUNT := 16
const LAPS := 2
const TOTAL := COUNT*LAPS
const WIDTH := 13.
const TAG_CENTER := Vector2(-111.,41.)
const TAG_RADIUS := 87.
var previous := Vector2.ZERO
var passed := 0
var elapsed := 0.
var done := false
var splits := [0.,0.]
var best := 0.

static func gate(n:int) -> Vector2:
	var i:=posmod(n,COUNT)
	if i<4:return CENTER+Vector2(42.,-53.+i*40.)
	if i<8:return CENTER+Vector2(0.,80.)+Vector2.from_angle((i-3.5)*PI/4.)*42.
	if i<12:return CENTER+Vector2(-42.,53.-(i-8)*40.)
	return CENTER-Vector2(0.,80.)+Vector2.from_angle((i-11.5)*PI/4.+PI)*42.

static func tangent(n:int) -> Vector2:
	return gate(n-1).direction_to(gate(n+1))

static func grid(seat:int) -> Vector2:
	return START+Vector2((seat%5-2)*4.6,-5.-floorf(seat/5.)*10.)

static func habitat(p:Vector2) -> float:
	var q:=p-CENTER
	return Vector2(q.x,maxf(0.,absf(q.y)-80.)).length()-42.

static func prepared(p:Vector2) -> float:
	return 1.-smoothstep(9.5,15.,absf(habitat(p)))

# Match basin_height() in the vertex solver. A tabletop, a smaller step-up
# and the return whoops are solid terrain with ordinary diggable sand above.
static func surface(p:Vector2,h:float) -> float:
	var v:=p-CENTER
	var radius:=Vector2(v.x,maxf(0.,absf(v.y)-80.)).length()
	if radius>=94.:return h
	var lane:=radius-42.
	var at_turn:=smoothstep(59.,93.,absf(v.y))
	var camber:=smoothstep(-5.,13.,lane)*(.32+3.14*at_turn)
	var track:=1.-smoothstep(10.5,18.,absf(lane))
	var lip:=0.
	if v.x>0.:
		lip=2.64*smoothstep(-24.,-10.,v.y)*(1.-smoothstep(2.,21.,v.y))
		lip+=1.57*smoothstep(24.,34.,v.y)*(1.-smoothstep(37.,51.,v.y))
	else:
		var bump:=.5+.5*cos((v.y-53.)*(TAU/10.5))
		lip=.42*bump*smoothstep(-16.,-4.,v.y)*(1.-smoothstep(49.,60.,v.y))
		lip+=1.82*smoothstep(-67.,-50.,v.y)*(1.-smoothstep(-41.,-24.,v.y))
	var floor_y:=15.4+v.y*.013+v.x*.008
	return lerpf(floor_y+track*(lip+camber),h,smoothstep(55.,94.,radius))

func reset(p:Vector2):
	previous=p
	passed=0
	elapsed=0.
	done=false
	splits=[0.,0.]

func advance(p:Vector2,dt:float,valid:=true) -> bool:
	if done:return false
	elapsed+=dt
	var target:=gate(passed+1)
	var along:=tangent(passed+1)
	var gap:=(target-previous).dot(along)
	var delta:=p-previous
	var reach:=delta.dot(along)
	var prior:=previous
	previous=p
	if not valid or gap<=0. or reach<gap or delta.length_squared()>100.:return false
	var point:=prior+delta*(gap/reach)
	if point.distance_squared_to(target)>WIDTH*WIDTH:return false
	passed+=1
	if passed==COUNT:splits[0]=elapsed-dt*(1.-gap/reach)
	if passed==TOTAL:
		elapsed-=dt*(1.-gap/reach)
		splits[1]=elapsed-splits[0]
		done=true
		if best==0. or elapsed<best:best=elapsed
	return true

func cue() -> String:
	if done:return "Finish   /   %.2f s   •   Best %.2f s"%[elapsed,best]
	return "Lap %d / 2   •   Gate %02d / 16   •   %.1f s"%[1+int(passed>=COUNT),1+passed%COUNT,elapsed]
