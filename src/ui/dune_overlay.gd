extends "res://src/ui/overlay_canvas.gd"

static var BasinMxApi = load("res://src/gameplay/BasinMx.cs")
static var CopperRunApi = load("res://src/delivery/CopperRun.cs")
static var FieldGamesApi = load("res://src/delivery/FieldGames.cs")
const Job = preload("res://src/delivery/CopperRun.cs")
const BOLD=preload("res://assets/fonts/BarlowCondensed-BlackItalic.ttf")
const WHITE=Color("fff9ec")
const ACCENT=Color("ff6433")
var typeface:=FontVariation.new()
var showcase
var hints:=0.

func _ready():
	typeface.base_font=preload("res://assets/fonts/Outfit.ttf")
	typeface.variation_opentype={TextServerManager.get_primary_interface().name_to_tag("weight"):570}

func label(at: Vector2, text: String, size: int, color:=WHITE, font: Font=typeface):
	draw_string(font,at,text,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)

func _draw():
	var d=showcase
	var s:=get_viewport_rect().size
	var on_pad: bool=d.pad>=0
	var intro: bool=not d.driving
	var h:=s.y
	var w:=s.x
	var white:=Color("f8f6ef")
	var key:= "A" if on_pad else "ENTER"
	var mode:= "SUNSET" if d.late else "DAYLIGHT"
	var detail:= "BALANCED" if d.reduced else "ULTRA"
	if d.play.screen>0:
		menu(d,s)
		return
	var minimal: bool=d.g.prefs.values[6]==1
	if intro or not minimal:
		gradient(0,h-165,w,165,Color("060d1200"),Color("060d12df"),false)
	if not intro:
		var m=d.g.riders[0]
		if d.g.prefs.values[6]==2:
			box(0,h-167,w,167,Color("050a12c9"))
		instruments(d,s)
		if minimal:
			txt(Vector2(w-34,h-36),"%03d MPH"%roundi(m.speed()*MPH),38,PAPER,DISPLAY,2,5)
		else:
			speedometer(m,s)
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
			label(Vector2(36,h-61),hud_labels.FieldGamesFleet[d.play.car].to_upper()+"    /    %d PTS"%int(style.score),29,PAPER,BOLD)
			var keys:="Menu    Map and events" if on_pad else "M   Map       P   Games       T   Workshop       O   Online"
			if hints>0.:
				keys=mode+"    /    "+detail+"     •     "+("Menu    Options" if on_pad else "Esc    Options")
			label(Vector2(36,h-29),keys,18,DIM)
		d.g.prefs.diagnostic(self,s)
	if d.paused:
		draw_rect(Rect2(Vector2.ZERO,s),Color("07111b60"))
		draw_string(BOLD,Vector2(0,h*.49),"RIDERS STILL LIVE" if d.online.live else "PAUSED",HORIZONTAL_ALIGNMENT_CENTER,w,76,white)
		draw_string(typeface,Vector2(0,h*.49+40),"Press A or Enter to resume",HORIZONTAL_ALIGNMENT_CENTER,w,23,white)
	if intro:
		for j in 3:
			var p:=Vector2(58+j*13,h-79)
			solid(PackedVector2Array([p,p+Vector2(8,0),p+Vector2(13,-11),p+Vector2(5,-11)]),ACCENT)
		label(Vector2(107,h-77),"SLIPCREST      /      "+hud_labels.DispatchTourLocations[d.film.stops].to_upper(),17)
		label(Vector2(53,h-29),"RIDING TOUR",51,white,BOLD)
		var left:=w-269.
		draw_rect(Rect2(left,h-86,213,53),ACCENT)
		label(Vector2(left+22,h-52),key,20,INK)
		label(Vector2(left+102,h-50),"RIDE",30,WHITE,BOLD)
		draw_rect(Rect2(0,h-4,w*d.film.ticks/float(hud_labels.DispatchTourLength),4),ACCENT)
	var x:=w*.5-292.
	if intro or d.paused:
		label(Vector2(x,h-62),mode+"      /      "+detail,21,white)
		var tips:="L  Light      F  Detail      H  Hide UI      Space  Pause      F11  Fullscreen"
		if on_pad:
			tips="LS  Light     D-pad →  Detail     View  Hide UI     RS  Pause" if intro or d.paused else "LS  Light     View  Hide UI     RS  Pause"
		label(Vector2(x,h-33),tips,17,Color("f5e6d4"))

const MUTED=Color('b2c1be')
const DARK=Color('101c20f5')
const MINT=Color('8ce3c1')
const ROWS=["Resume ride","Copper Wells","Redwind Mill","Iron Cut","Six Pack","Restart delivery","Watch the tour","Return to garage"]
const TASK=["Depot   /   Start and finish","Pump house   /   Stop to fit the belt","Mine   /   Collect the samples","Practice   /   Six consecutive jumps"]

func map_point(world:Vector2,origin:Vector2,size:float)->Vector2:
	return origin+(world+Vector2(575.,337.))*(size/1024.)

func menu(d,s:Vector2):
	var p=d.play
	var job=d.route
	var pad:bool=d.pad>=0
	var page:int=p.screen
	var list:Array=d.online.labels() if page==4 else [[],ROWS,hud_labels.FieldGamesMenu,hud_labels.FieldGamesTrim][page]
	var x:=44.
	var top:float=(s.y-802.)*.5
	if page!=3:draw_rect(Rect2(Vector2.ZERO,s),Color('06111582'))
	draw_rect(Rect2(x,top,578.,802.),DARK)
	draw_rect(Rect2(x,top,5.,802.),ACCENT)
	label(Vector2(x+30,top+39),"SLIPCREST     /     RIDE MENU",17,MUTED)
	label(Vector2(x+411,top+39),"LB     /     RB" if pad else "Q     /     E",17,MUTED)
	for k in 4:
		var dx:float=x+30.+[0.,100.,222.,406.][k]
		var col:=ACCENT if page==k+1 else Color("e0e4dc")
		label(Vector2(dx,top+98),["MAP","GAMES","WORKSHOP","ONLINE"][k],30,col,BOLD)
		draw_rect(Rect2(dx,top+111,[84.,106.,168.,113.][k],3),col if page==k+1 else Color('34454a'))
	var stride:=48. if page==3 else (52. if page==1 else (57. if page==2 else 62.))
	for i in list.size():
		var y:=top+133.+stride*i
		var focused:bool=i==p.row
		if focused:draw_rect(Rect2(x+24.,y,528.,stride-3.),ACCENT)
		var col:=INK if focused else WHITE
		var baseline:=y+stride*.5+6.
		label(Vector2(x+42,baseline),list[i],22,col)
		if page==4:
			var item:=online_value(d,i)
			if item!="":
				draw_string(typeface,Vector2(x+279,baseline),item,HORIZONTAL_ALIGNMENT_RIGHT,250,20,col)
		elif page==3:
			var choice:String=p.value(i)
			draw_string(typeface,Vector2(x+220,baseline),("‹   "+choice+"   ›") if focused else choice,HORIZONTAL_ALIGNMENT_RIGHT,310,21,col)
		else:
			draw_string(typeface,Vector2(x+380,baseline),("›" if focused else ("0"+str(i) if page==1 and i in [1,2,3,4] else "")),HORIZONTAL_ALIGNMENT_RIGHT,149,22,col if focused else MUTED)
	if page==4:
		online_menu(d,s,top)
		return
	label(Vector2(x+35,top+773),("D-pad   Adjust      A   Select      B   Resume" if pad else "Arrows   Adjust      Enter   Select      Esc   Resume"),18,MUTED)
	if page==3:
		var m=d.g.riders[0]
		label(Vector2(x+36,top+647),hud_labels.FieldGamesHints[p.row],17,MUTED)
		label(Vector2(x+36,top+705),"%d HP      /      %d MPH  AT REDLINE"%[roundi(m.dyno(7800.).x),roundi(FieldGamesApi.redline(m))],28,WHITE,BOLD)
		label(Vector2(x+36,top+731),"Save failed • Check free space" if p.save_error else ("Locked during your challenge" if d.online.locked() else "Each build saves automatically when you leave."),17,ACCENT if p.save_error else MINT)
		return
	if page==2:
		var edge:=Vector2(680.,top+130.)
		draw_rect(Rect2(edge,Vector2(s.x-740.,420.)),DARK)
		draw_rect(Rect2(edge,Vector2(7.,420.)),MINT)
		label(edge+Vector2(44,59),"RIDE GUIDE    /    %02d"%[p.row+1],18,MINT)
		label(edge+Vector2(44,148),hud_labels.FieldGamesMenu[p.row].to_upper(),65,WHITE,BOLD)
		label(edge+Vector2(44,198),hud_labels.FieldGamesGuide[p.row],20,WHITE)
		var help:=["LS pitch  •  LB / RB roll  •  LS steer to spin","Hold A in a turn to drift. Land clean to bank air points."] if pad else ["Q / E pitch  •  Z / X roll  •  A / D spin","Hold Shift in a turn to drift. Land clean to bank air points."]
		if p.row==hud_labels.FieldGamesMx:help=["Take the banked turns, then link the rollers on the return.","Best time    /    %.2f s"%p.circuit.best if p.circuit.best>0. else "The timer starts when you move. Recover restarts the run."]
		elif p.row==5:help=["A tag reverses the chase. You have 2.7 seconds to break away.","Stay inside the flags. Most time free wins."]
		elif p.row==4:help=["Accelerate from rest to time 0–60 mph.","Open the workshop between runs to compare gearing."]
		label(edge+Vector2(44,298),help[0],19,MUTED)
		label(edge+Vector2(44,336),help[1],19,MUTED)
		label(Vector2(x+39,top+651),"Freestyle     /     %d pts"%int(p.style.score),22,MINT)
		label(Vector2(x+39,top+698),"Dropping in leaves your delivery in progress.",18,MUTED)
		return
	draw_rect(Rect2(648,top,s.x-692.,802.),DARK)
	var origin:=Vector2((s.x+648.-44.-698.)*.5,top+46.)
	var scale_px:=698.
	draw_texture_rect(job.paper,Rect2(origin,Vector2.ONE*scale_px),false)
	for j in job.legs.size():
		var line:=PackedVector2Array()
		for point in job.legs[j].get_baked_points():
			line.append(map_point(point,origin,scale_px))
		stroke(line,INK,7.,true)
		stroke(line,ACCENT if job.stage==j and j<3 else (MINT if j==3 else Color("edcf9c")),3.,true)
	var lap:=PackedVector2Array()
	for gate in hud_labels.BasinMxCount+1:
		lap.append(map_point(BasinMxApi.gate(gate),origin,scale_px))
	stroke(lap,INK,7.,true)
	stroke(lap,ACCENT,3.,true)
	var mx_at:=map_point(hud_labels.BasinMxCenter,origin,scale_px)
	draw_rect(Rect2(mx_at+Vector2(-61,-16),Vector2(122,31)),INK)
	label(mx_at+Vector2(-51,6),"Red Basin MX",16,WHITE)
	for j in 4:
		var pos:=map_point(hud_labels.CopperRunStops[j],origin,scale_px)
		var dx:=-163. if j==2 else 14.
		draw_rect(Rect2(pos+Vector2(dx,-16),Vector2(146,31)),INK)
		label(pos+Vector2(dx+9.,6.),hud_labels.CopperRunLabel[j],17,WHITE)
		disc(pos,12.,ACCENT if j==job.target() else WHITE)
		label(pos+Vector2(-5,6),str(j+1),16,INK)
	var m=d.g.riders[0]
	var here:=map_point(Vector2(m.p.x,m.p.z),origin,scale_px)
	if Rect2(origin,Vector2.ONE*scale_px).has_point(here):
		disc(here,7.,INK)
		disc(here,5.,MINT)
		draw_line(here,here+Vector2(m.basis.z.x,m.basis.z.z)*18.,MINT,4.,true)
	if d.online.live:
		for peer in d.g.session.peers.values():
			var v:Vector3=peer.model.p
			var q:=map_point(Vector2(v.x,v.z),origin,scale_px)
			if Rect2(origin,Vector2.ONE*scale_px).has_point(q):
				disc(q,7.,INK)
				disc(q,5.,Color("6abaff"))
	if not job.tagging:
		disc(map_point(job.truck_pos,origin,scale_px),4.,Color("ffca6b"))
	label(origin+Vector2(0,34+scale_px),"MINT   Rider           GOLD   Service truck           ORANGE   Delivery route",16,WHITE)
	var note:String=TASK[p.row-1] if p.row>=1 and p.row<=4 else CopperRunApi.objective(job)
	label(Vector2(x+40,top+619),note,19,MINT)
	label(Vector2(x+40,top+660),"Stop at each delivery for a moment. Follow the poles.",18,MUTED)
	label(Vector2(x+40,top+692),"Fast travel leaves the job open and skips the time record.",17,MUTED)
	if is_finite(job.best):label(Vector2(x+40,top+730),"Best delivery    %.1f s"%job.best,18,WHITE)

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
		pin=BasinMxApi.gate(p.circuit.passed+1)
		arrow=not p.circuit.done
	elif p.activity==5:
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
		var dist:float=here.distance_to(hud_labels.CopperRunStops[r.target()])
		if dist<8.:
			title="Stop to unload" if m.speed()>7.99 else hud_labels.CopperRunWork[r.stage]+"…"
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
				pin=BasinMxApi.gate(race.circuit.passed+1)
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
	var w:=maxf(367.,typeface.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,22).x+48.)
	w=maxf(w,typeface.get_string_size(sub,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x+48.)
	w=minf(w,s.x*.5-94.)
	draw_rect(Rect2(41,34,w,85),Color('0c171ce5'))
	draw_rect(Rect2(41,34,4,85),ACCENT)
	label(Vector2(63,66),sub,fit(sub,typeface,17,w-43),CYAN)
	label(Vector2(63,99),title,fit(title,typeface,23,w-43),WHITE)
	if r.progress>0.:
		draw_rect(Rect2(42,115,w*r.progress/hud_labels.CopperRunHold,5),MINT)
	if arrow:
		var center:=Vector2(s.x*.5,64.)
		var v:Vector2=pin-here
		var dir:=Vector2(m.basis.z.x,m.basis.z.z)
		var angle:=dir.angle_to(v)
		var ray:=Vector2.UP.rotated(angle)
		disc(center,27.,Color("0c171cde"))
		solid(PackedVector2Array([center+ray*17.,center-ray*11.+ray.orthogonal()*12.,center-ray*6.,center-ray*11.-ray.orthogonal()*12.]),ACCENT)
	if not d.online.live and d.g.prefs.values[6]!=1:
		txt(Vector2(s.x-37,61),"PEAK   %d MPH"%roundi(p.stats.Peak),25,WHITE,DISPLAY,2,4)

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
	var origin:=Vector2(656.,top)
	var width:=s.x-700.
	draw_rect(Rect2(origin,Vector2(width,802.)),DARK)
	draw_rect(Rect2(origin,Vector2(5.,802.)),MINT)
	if not net.active:
		label(origin+Vector2(43,66),"PRIVATE RIDE     /     UP TO 10",18,MINT)
		label(origin+Vector2(43,143),"RIDE TOGETHER",55,WHITE,BOLD)
		label(origin+Vector2(43,200),"Everyone needs the same Slipcrest version.",23)
		label(origin+Vector2(43,235),"Use a four-digit code to share a fresh stretch of dunes.",21,MUTED)
		if net.entering:
			for i in 4:
				var x:=origin+Vector2(46+i*114,297)
				draw_rect(Rect2(x,Vector2(98,121)),ACCENT if net.digit==i else INK)
				label(x+Vector2(30,87),net.digits[i],68,WHITE,BOLD)
			label(origin+Vector2(46,480),"Left / right   Move     •     Up / down   Change digit",21,MINT)
			label(origin+Vector2(46,526),"A   Join     •     B   Cancel" if pad else "Type a code     •     Enter   Join     •     Esc   Cancel",21)
		else:
			for i in 3:
				var pos:=origin+Vector2(47,343+i*112)
				label(pos,hud_labels.CopperRoomGroups[i].to_upper(),30,WHITE,BOLD)
				label(pos+Vector2(0,38),["Bump a rider to pass it on. Most time free wins.","Two laps on the banked circuit. Fastest finish wins.","Land tricks and link slides for 60 seconds."][i],20,MUTED)
	elif net.live:
		var session=d.g.session
		var room=session.room
		var r=session.rally
		label(origin+Vector2(43,56),room.title.to_upper()+"     /     %d OF 10"%room.seats.size(),18,MINT)
		label(origin+Vector2(43,124),"CODE    "+room.invite,57,WHITE,BOLD)
		var y:=189.
		var sorted_ids:Array=room.seats.keys()
		sorted_ids.sort()
		if r.owner:sorted_ids=r.standings()+sorted_ids.filter(func(id):return not r.roster.has(id))
		for id in sorted_ids:
			if not room.seats.has(id):continue
			var color:=MINT if id==room.you else WHITE
			var car:int=d.play.car if id==room.you else (net.syncs[id][1][0] if net.syncs.has(id) else -1)
			label(origin+Vector2(43,y),"P%d%s"%[room.seats[id]+1, "   YOU" if id==room.you else ""],22,color)
			label(origin+Vector2(176,y),hud_labels.FieldGamesFleet[car] if car>=0 else "Joining…",21,color)
			var stat:="Riding"
			if r.owner:
				stat="Watching" if not r.roster.has(id) else ("Ready" if r.phase<=hud_labels.RallyCount else r.label(r.roster[id]))
				if r.kind==hud_labels.RallyTag and id==r.extra.carrier:stat+="   •   IT"
				if r.kind==hud_labels.RallyMoto and r.phase==hud_labels.RallyLive and r.roster.has(id) and not r.roster[id]:
					var n:int=r.circuit.passed if id==room.you else (net.syncs[id][2] if net.syncs.has(id) else 0)
					stat="%d / %d gates"%[n,hud_labels.BasinMxTotal]
			draw_string(typeface,origin+Vector2(width-274.,y),stat,HORIZONTAL_ALIGNMENT_RIGHT,222.,20,MINT)
			y+=48.
		label(origin+Vector2(43,739),"The ride keeps moving while this menu is open.",19,MUTED)
		var help:String=r.hint(room.you) if r.owner else ["Bump to pass it on. Stay inside the flags.","Bank both turns and pass every gate in order.","Chain tricks, drifts and wheelies for a minute."][net.event]
		draw_multiline_string(typeface,Vector2(82,top+445),help,HORIZONTAL_ALIGNMENT_LEFT,487.,20,3,WHITE)
	else:
		label(origin+Vector2(45,114),"CONNECTING",49,WHITE,BOLD)
	draw_multiline_string(typeface,Vector2(82,top+588),net.status,HORIZONTAL_ALIGNMENT_LEFT,470.,20,4,MINT)
	label(Vector2(82,top+764),"D-pad   Adjust     A   Select     B   Back" if pad else "Arrows   Adjust     Enter   Select     Esc   Back",18,MUTED)
