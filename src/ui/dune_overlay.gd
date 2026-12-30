extends "res://src/ui/overlay_canvas.gd"

const BasinCircuitApi = preload("res://src/gameplay/BasinCircuit.cs")
static var CopperRunApi = load("res://src/delivery/CopperRun.cs")
static var FieldGamesApi = load("res://src/delivery/FieldGames.cs")
var showcase
var hints := 0.


func _draw():
	var d=showcase
	var screen := get_viewport_rect().size
	var factor := minf(screen.x / 1600., screen.y / 900.)
	var s := screen / factor
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * factor)
	var on_pad: bool=d.pad>=0
	var intro: bool=not d.driving
	var h:=s.y
	var w:=s.x
	var white := PAPER
	var key:= "A" if on_pad else "ENTER"
	var mode:= "SUNSET" if d.late else "DAYLIGHT"
	var detail:= "BALANCED" if d.reduced else "ULTRA"
	if d.play.screen>0:
		menu(d,s)
		return
	var minimal: bool=d.g.prefs.values[6]==1
	if intro:
		gradient(0,h-165,w,165,Color("060d1200"),Color("060d12df"),false)
	if not intro:
		var m=d.g.riders[0]
		if not minimal:
			var seat := 1
			if d.online.live:
				var room = d.g.session.room
				seat = int(room.seats.get(room.you, 0)) + 1
			rider_header(s, seat, hud_labels.FieldGamesFleet[d.play.car], ORANGE)
		if d.g.prefs.values[6]==2:
			box(0,h-167,w,167,Color("050a12c9"))
		instruments(d,s)
		if minimal:
			txt(Vector2(w-34,h-36),"%03d MPH"%roundi(m.speed()*MPH),38,PAPER,DISPLAY,2,5)
		else:
			var camera = d.g.cameras[0]
			ride_gauges(m, s, camera, ORANGE)
			var style=d.play.style
			var note: String=style.tricks if style.flash>0. else ""
			if m.air>.22:
				note=""
			elif style.pending>0:
				note="HOLD THE LANDING"
			if m.disabled>0.:
				note=("Y" if on_pad else "R")+"   RESPAWN"
			if not d.paused:
				feedback(m,s,note)
			var summary := "%d PTS" % int(style.score)
			if hints > 0.:
				summary = "START   RIDE MENU" if on_pad else "ESC   RIDE MENU     /     M   MAP"
			ride_distance(m, s, camera.mode, summary)
		d.g.prefs.diagnostic(self,s)
	if d.paused:
		draw_rect(Rect2(Vector2.ZERO,s),Color("07111b60"))
		draw_string(DISPLAY,Vector2(0,h*.49),"RIDERS STILL LIVE" if d.online.live else "PAUSED",HORIZONTAL_ALIGNMENT_CENTER,w,76,white)
		draw_string(body,Vector2(0,h*.49+40),"Press A or Enter to resume",HORIZONTAL_ALIGNMENT_CENTER,w,23,white)
	if intro:
		for j in 3:
			var p:=Vector2(58+j*13,h-79)
			solid(PackedVector2Array([p,p+Vector2(8,0),p+Vector2(13,-11),p+Vector2(5,-11)]),ORANGE)
		txt(Vector2(107,h-77),"SLIPCREST      /      "+hud_labels.DispatchTourLocations[d.film.stops].to_upper(),17)
		txt(Vector2(53,h-29),"RIDING TOUR",51,white,DISPLAY)
		var left:=w-269.
		draw_rect(Rect2(left,h-86,213,53),ORANGE)
		txt(Vector2(left+22,h-52),key,20,INK)
		txt(Vector2(left+102,h-50),"RIDE",30,PAPER,DISPLAY)
		draw_rect(Rect2(0,h-4,w*d.film.ticks/float(hud_labels.DispatchTourLength),4),ORANGE)
	var x:=w*.5-292.
	if intro or d.paused:
		txt(Vector2(x,h-62),mode+"      /      "+detail,21,white)
		var tips:="L  Light      F  Detail      H  Hide UI      Space  Pause      F11  Fullscreen"
		if on_pad:
			tips="LS  Light     D-pad →  Detail     View  Hide UI     RS  Pause" if intro or d.paused else "LS  Light     View  Hide UI     RS  Pause"
		txt(Vector2(x,h-33),tips,17,Color("f5e6d4"))

const TABS := ["RIDE", "GAMES", "WORKSHOP", "ONLINE"]
const DARK := Color("0a141ef4")


func district_name(d) -> String:
	var activity: int = d.play.activity
	if d.online.live:
		return "Online races & tag"
	if activity >= 0:
		return hud_labels.FieldGamesMenu[activity]
	return "Delivery route"


func menu(d, s: Vector2):
	var p = d.play
	var page: int = p.screen
	if page == 5:
		d.draw_map(self, s)
		return
	var pad: bool = d.pad >= 0
	var list: Array = d.menu_rows()
	menu_backdrop(s, page != 3)
	ride_header(district_name(d), d.online.live)
	menu_tabs(TABS, page - 1, MENU_TOP)
	var step := menu_spacing(s, list.size())
	for i in list.size():
		var entry: String = list[i]
		var value := ""
		if page == 4:
			value = online_value(d, i)
		elif page == 3 and i < list.size() - 1:
			value = "‹   " + str(p.value(i)) + "   ›"
		elif page == 1:
			match entry:
				"Map": value = "Copper Run   ›"
				"Swap vehicle": value = "Workshop   ›"
				"Teleport to rider": value = "View list   ›"
				"Challenge": value = "Online   ›"
				"Leave ride": value = "Garage   ›"
		menu_choice(MENU_X, MENU_LIST + step * i, MENU_W, step - 4., entry, value, i == p.row)
	if page == 4:
		online_menu(d, s, (s.y - 900.) * .5 + 42.)
		return
	if page == 1:
		if d.online.live:
			ride_code(s, d.g.session.room)
		var hint := "The ride stays live while the menu is open." if d.online.live else "Your ride is paused."
		match list[p.row]:
			"Map": hint = "Find a place and set a waypoint." if d.online.live else "Pin a stop or fast travel to a drop."
			"Swap vehicle": hint = "Choose a vehicle and tune it in the workshop."
			"Restart delivery": hint = "Start the delivery again at Copper Wells."
			"Watch the tour": hint = "Watch the district tour. Press A or Enter to ride."
			"Leave ride", "Return to garage": hint = "Leave this ride and return to the garage."
			"Teleport to rider": hint = "Choose a rider to meet in the Online tab."
			"Challenge": hint = "Choose a race or a game of tag in the Online tab."
		menu_footer(s, hint)
		return
	if page == 3:
		var m = d.g.riders[0]
		var stats := "%d HP      /      %d MPH AT REDLINE" % [roundi(m.dyno(7800.).x),roundi(FieldGamesApi.redline(m))]
		txt(Vector2(s.x - MENU_X, s.y - 165.), stats, 31, PAPER, DISPLAY, 2, 4)
		var note := "Locked during your challenge" if d.online.locked() else "Changes save when you leave."
		if p.save_error: note = "Save failed. Check free space."
		txt(Vector2(s.x - MENU_X, s.y - 123.), note, 21, ORANGE if p.save_error else CYAN, body, 2, 3)
		menu_footer(s, hud_labels.FieldGamesHints[p.row], "← →   Change       A / Enter   Select       B / Esc   Resume")
		return
	if page==2:
		var edge:=Vector2(677.,MENU_TOP + 24.)
		draw_rect(Rect2(edge,Vector2(s.x-756.,420.)),DARK)
		draw_rect(Rect2(edge,Vector2(7.,420.)),CYAN)
		txt(edge+Vector2(44,59),"RIDE GUIDE    /    %02d"%[p.row+1],18,CYAN)
		txt(edge+Vector2(44,148),hud_labels.FieldGamesMenu[p.row].to_upper(),65,PAPER,DISPLAY)
		txt(edge+Vector2(44,198),hud_labels.FieldGamesGuide[p.row],20,PAPER)
		var help:=["LS pitch  •  LB / RB roll  •  LS steer to spin","Hold A in a turn to drift. Land clean to bank air points."] if pad else ["Q / E pitch  •  Z / X roll  •  A / D spin","Hold Shift in a turn to drift. Land clean to bank air points."]
		if p.row==hud_labels.FieldGamesMx:help=["Take the banked turns, then link the rollers on the return.","Best time    /    %.2f s"%p.circuit.best if p.circuit.best>0. else "The timer starts when you move. Recover restarts the run."]
		elif p.row==hud_labels.FieldGamesTag:help=["A tag reverses the chase. You have 2.7 seconds to break away.","Stay inside the flags. Most time free wins."]
		elif p.row==hud_labels.FieldGamesSpeed:help=["Accelerate from rest to time 0–60 mph.","Open the workshop between runs to compare gearing."]
		txt(edge+Vector2(44,298),help[0],19,DIM)
		txt(edge+Vector2(44,336),help[1],19,DIM)
		var guide := "Freestyle    /    %d pts" % int(p.style.score)
		menu_footer(s, "Open Online to choose a room challenge." if d.online.active else guide + "     •     Your delivery stays open.")
		return


func instruments(d,s:Vector2):
	var p=d.play
	var r=d.route
	var m=d.g.riders[0]
	var here:=Vector2(m.p.x,m.p.z)
	var title:String=CopperRunApi.objective(r)
	var sub:="DELIVERY    /    %d OF 3    •    %.1f s"%[mini(3,r.stage+1),r.elapsed]
	var arrow:=false
	var pin:=Vector2.ZERO
	if p.activity==hud_labels.FieldGamesMx:
		sub="RED BASIN MX    /    2 LAPS"
		title=p.circuit.Cue()
		pin=BasinCircuitApi.Gate(p.circuit.passed+1)
		arrow=not p.circuit.done
	elif p.activity==hud_labels.FieldGamesTag:
		title="Tag the truck" if p.stats.Chasing else "Escape the truck"
		sub="TAG    /    %.1f s LEFT     •    FREE %.1f s"%[p.stats.Remaining,p.stats.FreeTime]
		if p.stats.Shield>0.:title+="    %.1f s shield"%p.stats.Shield
		else:title+="    %d ft"%roundi(here.distance_to(r.truck_pos)*3.28084)
		if p.stats.Result:title=p.stats.Result
		pin=r.truck_pos
		arrow=p.stats.Result.is_empty()
	elif p.activity>=1:
		sub=hud_labels.FieldGamesMenu[p.activity].to_upper()+"    /    FREE RIDE"
		title=("%.0f MPH peak    /    "%p.stats.Peak)+("0–60   %.2f s"%p.stats.Sixty if p.stats.Sixty>0. else "0–60   Launch from rest")
	elif r.sprint:
		sub="FREESTYLE    /    SIX PACK"
	elif r.stage<3:
		var dist:float=here.distance_to(hud_labels.CopperRunStop(r.target()))
		if dist<8.:
			title="Stop to unload" if m.speed()>7.99 else hud_labels.CopperRunWork(r.stage)+"…"
		else:
			title+="    %d ft"%roundi(dist*3.28084)
			arrow=true
			pin=r.closest_marker(here)
	else:
		sub="DELIVERED    /    %.1f s"%r.elapsed
	if r.cooldown>0.:title=r.notice
	if d.online.live:
		var session=d.g.session
		var race=session.rally
		var room=session.room
		room_plate(s,room)
		sub="ONLINE"
		if not race.owner:
			sub="ONLINE    /    FREE RIDE"
			title="Open Online to pick a challenge"
			arrow=false
		if race.owner:
			arrow=false
			sub+="    •    "+hud_labels.RallyTypes[race.kind].to_upper()
			if race.phase==hud_labels.RallyOpen:
				title="Online menu   /   "+race.action(room.you)
			elif race.phase==hud_labels.RallyCount:
				title="Starts in  %d"%ceili(-race.elapsed)
			elif race.phase==hud_labels.RallyResults:
				var ids=race.standings()
				title="Results   /   Online menu" if not ids else "Leader   /   P%d    %s"%[room.seats.get(ids[0],0)+1,race.label(race.roster[ids[0]])]
			elif not race.playing:
				title="Spectating   /   %.0f s left"%(race.duration()-race.elapsed)
			elif race.kind==hud_labels.RallyMoto:
				title=race.circuit.Cue()
				pin=BasinCircuitApi.Gate(race.circuit.passed+1)
				arrow=not race.circuit.done
			else:
				title=race.extra.cue(d.g,race)+"   /   %.1f s"%maxf(0.,race.duration()-race.elapsed)
				if race.kind==hud_labels.RallyTag:
					title+="   •   Free %.1f"%race.score
					var target:int=race.extra.carrier
					if target==room.you:
						var close:=INF
						for other in race.roster:
							if session.peers.has(other):
								var dist:float=m.p.distance_squared_to(session.peers[other].model.p)
								if dist<close:
									close=dist
									target=other
					if session.peers.has(target):
						var other:Vector3=session.peers[target].model.p
						pin=Vector2(other.x,other.z)
						arrow=true
					if race.extra.grace>0.:title+="   •   Shield %.1f"%race.extra.grace
		if room.recovering:title="Reconnecting…"
		elif d.g.status_time>0. and not race.owner:title=d.g.status
	if r.sprint and r.passed==6 and not d.online.live:title=CopperRunApi.objective(r)
	if d.waypoint and not d.online.locked():
		pin = d.map_place(d.waypoint)
		sub = "WAYPOINT    /    %d FT" % roundi(here.distance_to(pin) * FEET)
		title = "Red Basin MX" if d.waypoint == 5 else hud_labels.CopperRunLabel(d.waypoint - 1)
		arrow = true
	var w:=maxf(367.,body.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,22).x+48.)
	w=maxf(w,body.get_string_size(sub,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x+48.)
	w=minf(w,s.x*.5-94.)
	draw_rect(Rect2(31,86,w,85),Color("0a141ee5"))
	draw_rect(Rect2(31,86,4,85),ORANGE)
	txt(Vector2(53,118),sub,fit(sub,body,17,w-43),CYAN)
	txt(Vector2(53,151),title,fit(title,body,23,w-43),PAPER)
	if r.progress>0.:
		draw_rect(Rect2(31,167,w*r.progress/hud_labels.CopperRunHold,5),CYAN)
	if arrow:
		var center:=Vector2(s.x*.5,64.)
		var v:Vector2=pin-here
		var dir:=Vector2(m.basis.z.x,m.basis.z.z)
		var angle:=dir.angle_to(v)
		var ray:=Vector2.UP.rotated(angle)
		disc(center,27.,Color("0a141ede"))
		solid(PackedVector2Array([center+ray*17.,center-ray*11.+ray.orthogonal()*12.,center-ray*6.,center-ray*11.-ray.orthogonal()*12.]),ORANGE)
	if not d.online.live and d.g.prefs.values[6]!=1:
		txt(Vector2(s.x-33,54),district_name(d).to_upper(),24,PAPER,DISPLAY,2,3)
		txt(Vector2(s.x-33,82),"PEAK   %d MPH"%roundi(p.stats.Peak),19,PAPER,DISPLAY,2,2)

func online_value(d,row:int)->String:
	var net=d.online
	if not net.live:return ""
	var s=d.g.session
	var r=s.rally
	if row==0:
		return r.status(s.room.you) if r.owner else "‹   "+hud_labels.CopperRoomGroups[net.event]+"   ›"
	if row==1:
		var ids:Array=s.peers.keys()
		ids.sort()
		if ids:
			return "‹    P%d    ›"%(1+s.room.seats[ids[net.vehicle_key%ids.size()]])
	return ""

func online_menu(d,s:Vector2,top:float):
	var net=d.online
	var pad:bool=d.pad>=0
	var origin:=Vector2(677.,top)
	var width:=s.x-756.
	draw_rect(Rect2(origin,Vector2(width,742.)),DARK)
	draw_rect(Rect2(origin,Vector2(5.,742.)),CYAN)
	if not net.active:
		txt(origin+Vector2(43,66),"PRIVATE RIDE     /     UP TO 10",18,CYAN)
		txt(origin+Vector2(43,143),"RIDE TOGETHER",55,PAPER,DISPLAY)
		txt(origin+Vector2(43,200),"Everyone needs the same Slipcrest version.",23)
		txt(origin+Vector2(43,235),"Use a four-digit code to share a fresh stretch of dunes.",21,DIM)
		if net.entering:
			for i in 4:
				var x:=origin+Vector2(46+i*114,297)
				draw_rect(Rect2(x,Vector2(98,121)),ORANGE if net.digit==i else INK)
				txt(x+Vector2(30,87),net.digits[i],68,INK if net.digit == i else PAPER,DISPLAY)
			txt(origin+Vector2(46,480),"Left / right   Move     •     Up / down   Change digit",21,CYAN)
			txt(origin+Vector2(46,526),"A   Join     •     B   Cancel" if pad else "Type a code     •     Enter   Join     •     Esc   Cancel",21)
		else:
			for i in 3:
				var pos:=origin+Vector2(47,343+i*112)
				txt(pos,hud_labels.CopperRoomGroups[i].to_upper(),30,PAPER,DISPLAY)
				txt(pos+Vector2(0,38),["Bump a rider to pass it on. Most time free wins.","Two laps on the banked circuit. Fastest finish wins.","Land tricks and link slides for 60 seconds."][i],20,DIM)
	elif net.live:
		var session=d.g.session
		var room=session.room
		var r=session.rally
		txt(origin+Vector2(43,56),room.title.to_upper()+"     /     %d OF 10"%room.seats.size(),18,CYAN)
		txt(origin+Vector2(43,124),"CODE    "+room.invite,57,PAPER,DISPLAY)
		var y:=189.
		var sorted_ids:Array=room.seats.keys()
		sorted_ids.sort()
		if r.owner:sorted_ids=r.standings()+sorted_ids.filter(func(id):return not r.roster.has(id))
		for id in sorted_ids:
			if not room.seats.has(id):continue
			var color:=CYAN if id==room.you else PAPER
			var car:int=d.play.car if id==room.you else (net.syncs[id][1][0] if net.syncs.has(id) else -1)
			txt(origin+Vector2(43,y),"P%d%s"%[room.seats[id]+1, "   YOU" if id==room.you else ""],22,color)
			txt(origin+Vector2(176,y),hud_labels.FieldGamesFleet[car] if car>=0 else "Joining…",21,color)
			var stat:="Riding"
			if r.owner:
				stat="Watching" if not r.roster.has(id) else ("Ready" if r.phase<=hud_labels.RallyCount else r.label(r.roster[id]))
				if r.kind==hud_labels.RallyTag and id==r.extra.carrier:stat+="   •   IT"
				if r.kind==hud_labels.RallyMoto and r.phase==hud_labels.RallyLive and r.roster.has(id) and not r.roster[id]:
					var n:int=r.circuit.passed if id==room.you else (net.syncs[id][2] if net.syncs.has(id) else 0)
					stat="%d / %d gates"%[n,hud_labels.BasinMxTotal]
			draw_string(body,origin+Vector2(width-274.,y),stat,HORIZONTAL_ALIGNMENT_RIGHT,222.,20,CYAN)
			y+=48.
		txt(origin+Vector2(43,710),"The ride keeps moving while this menu is open.",19,DIM)
		var help:String=r.hint(room.you) if r.owner else ["Bump to pass it on. Stay inside the flags.","Bank both turns and pass every gate in order.","Chain tricks, drifts and wheelies for a minute."][net.event]
		draw_multiline_string(body,Vector2(MENU_X, MENU_LIST + 305),help,HORIZONTAL_ALIGNMENT_LEFT,487.,20,3,PAPER)
	else:
		txt(origin+Vector2(45,114),"CONNECTING",49,PAPER,DISPLAY)
	draw_multiline_string(body,Vector2(MENU_X, MENU_LIST + 425),net.status,HORIZONTAL_ALIGNMENT_LEFT,MENU_W,20,3,CYAN)
	var action := "← →   Adjust       A / Enter   Select       B / Esc   Resume"
	if net.entering: action = "A / Enter   Join       B / Esc   Cancel"
	menu_footer(s, "Play online with up to ten riders.", action)
