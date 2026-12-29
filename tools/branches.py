"""Botanical spray data for the 3D branches, grasses, reeds and ferns.

Generate with python3 tools/branches.py (Pillow). The atlas contains
relative reflectance, a transmission mask, a stem mask and coverage.
"""
from math import cos, sin, pi
from cmath import phase
from pathlib import Path
from random import Random
from PIL import Image, ImageDraw

SIDE, AA = 768, 3
M = SIDE * AA
out = Path(__file__).resolve().parents[1] / "assets/ground"
rng = Random()
u = rng.uniform
canvas = Image.new('RGBA', (M, M))
draw = ImageDraw.Draw(canvas)


def direction(t):
    return complex(cos(t), sin(t))


def rgba(value, vein=.34, stem=0.):
    return tuple(min(255, max(0, round(n*255))) for n in (value, vein, stem)) + (255,)


def point(p):
    return p.real * M, p.imag * M


def polygon(points, color):
    draw.polygon([point(p) for p in points], fill=color)


def stalk(a, b, width, color, end=.5):
    perp = (b-a)*1j * width*.5/max(.000001, abs(b-a))
    polygon([a-perp, a+perp, b+end*perp, b-end*perp], color)


def shaft(a, b, w, lit):
    stalk(a, b, w, rgba(lit*.66, .07, 1))
    t = (b-a)*1j/max(.001, abs(b-a))
    stalk(a+w*.26*t, b+w*.13*t, w*.28, rgba(lit*.92, .05, 1))


def leaf(p, length, angle, light):
    # A tapered blade with asymmetric shoulders, midvein and six rib pairs.
    axis = direction(angle)*length
    side = axis*1j*u(.172, .337)
    mid = p+axis*.35
    stalk(p-axis*.235, mid, length*.013, rgba(.39, .03, .73))
    fold = u(.12,.93)
    bend = side*u(-.36,.36)
    def arc(t):
        return p + axis*t + bend*t*t
    def rim(t, scale):
        return arc(t)+scale*side*(max(0,sin(pi*t**.86))**.71)
    for scale in (1., -fold):
        value = light*(.79 if scale<0 else 1.)
        edge = [rim(j/16,scale*u(.92,1.05)) for j in range(17)]
        polygon([arc(.52)]+edge, rgba(value, .49+.17*scale))
        for j in range(5):
            t = (j+.29)*.151
            stalk(arc(t),rim(t+.18,scale*.91),length*.011,rgba(value*1.16,.75),.18)
    stalk(p,arc(.61),length*.022,rgba(light*1.19,.71))
    stalk(arc(.61),arc(1),length*.011,rgba(light*1.08,.7),.13)


def shoot(p, axis, light):
    tip=p+axis
    shaft(p,tip,.005,light)
    for i in range(40):
        f = u(.024,1.)
        tilt = (-1 if i%2 else 1)*u(.26,1.4)*(1.-.48*f)
        start=p+axis*f
        end=start+axis*direction(tilt)*u(.13,.34)
        t=u(.6,1.23)*light*(.76+.31*f)
        stalk(start,end,u(.0019,.0038),rgba(t,.25+.28*f),.07)
        if i%3==0:
            stalk(end*.47+start*.53, end,.00118,rgba(t*1.34,.63),.18)


def branch(pine, variant):
    # Foliage hugs each limb and leaves open sky between them. The gaps are
    # wide enough to survive the mips used across a clearing, so a spray never
    # closes up into one large leaf.
    base=complex(.5,.994)
    height=.751 if pine else .727
    axis=complex(u(-.07,.07),-height)
    turn=u(-.23,-.11) if variant else u(.06,.18)
    def center(t):
        return base+axis*t+turn*t*(1-t)
    count=15 if pine else 13
    for n in range(count):
        t=n/count
        shaft(center(t),center(t+1/count),.027*(1-t*.87),.84)
    limbs=[]
    for n in range(1,count):
        t=(n+u(-.24,.24))/count
        side=1 if n%2 else -1
        angle=side*(1.-t*.4)*u(.86,1.22)
        spread=(.33 if pine else .307)*u(.76,1.14)*(1.-.58*t**2)
        a=center(t)
        b=a+direction(angle-pi*.5)*spread
        m=(a+b)*.5+complex(.06*side,.048)*u(.03,.5)
        lit=u(.41,.75)*(1.+.1*t)
        shaft(a,m,.0095,lit)
        shaft(m,b,.0061,lit)
        limbs.append((a,m,b,lit))
    for n,(a,m,b,lit) in enumerate(limbs):
        steps=19 if pine else 15
        for j in range(2,steps):
            t=j/(steps-1)
            start=a*(1-t)**2+m*2*t*(1-t)+b*t*t
            tilt=(-1 if j%2 else 1)*u(.38,1.19)
            facing=(b-a)/abs(b-a)
            v=facing*direction(tilt)*(u(.030,.060) if pine else u(.022,.058))*(1.12-.42*t)
            tip=start+v
            light=lit*(.69+.54*t)
            if pine:
                shoot(start,v,light)
                if j in (7,10,13):
                    shoot(start,.9*v*direction(-tilt*.66),light*.86)
            else:
                shaft(start,start+.7*v,.0028,.65)
                leaf(start+v*.31,u(.036,.063),phase(v)-tilt*1.37,light*u(.60,.93))
                leaf(start+v*.54,u(.034,.058),phase(v)+u(.7,1.3),light*u(.72,1.1))
                leaf(start+v*.83,u(.038,.067),tilt+phase(facing),light*u(.86,1.2))
    for n in range(10 if pine else 13):
        t=u(.83,1.) if pine else u(.7,1.)
        v=direction(-pi*.5+u(-.88,.88))
        if pine:
            shoot(center(t),v*.082,u(.54,.86))
        else:
            leaf(center(t)+v*u(.0,.07),u(.041,.072),phase(v),u(.58,.95))


def blade(root, h, x, bend, width, lit, dry):
    def at(t):
        return root + complex(x*t*t,-h*t+bend*t**3)
    for n in range(16):
        t=n/16
        a,b=at(t),at(t+1/16)
        w=width*(.36+.54*min(1.,t*6))*(1.-t**2.2)
        value=lit*(.42+.67*t)
        stalk(a,b,w,rgba(value,.58,dry),.96 if n<15 else .08)
        if n<15:
            stalk(a+.17*w,b+.17*w,w*.26,rgba(value*1.39,.87,dry),.91)


def reed(seed):
    for n in range(58 if seed else 85):
        x=u(-.422,.422)
        h=u(.35,.82)*(1.19-abs(x))
        bend=h*u(.02,.41)*(.47+abs(x))
        root=complex(.5+u(-.106,.106),1.)
        dry=u(.31,.87) if n%5==0 else u(.0,.29)
        blade(root,h,x,bend,u(.006,.021),u(.35,.94),dry)
    if seed:
        for n in range(8):
            a=complex(.5+u(-.1,.1),1.)
            b=complex(.5+u(-.32,.32),u(.11,.43))
            shaft(a,b,.0046,.74)
            for j in range(80):
                p=b+(b-a)*u(.0,.096)
                stalk(p,p+complex(u(-.019,.019),-.017),u(.002,.005),rgba(u(.47,1),.26,.77))


def cattail():
    for i in range(7):
        p=complex(.5+u(-.18,.18),1.01)
        bend=u(-.232,.232)
        q=p+complex(bend,-u(.56,.87))
        stalk(p,q,.013,rgba(u(.38,.69),.45,.24),.38)
        if i%3!=0:
            stalk(q+(p-q)*.068,q-(p-q)*.077,.022,rgba(.29,.02,1),.98)
            stalk(q-(p-q)*.077,q-(p-q)*.114,.0049,rgba(.73,.082,1))
        for j in range(5):
            blade(p,u(.37,.89),u(-.26,.26),u(.03,.27),u(.018,.036),u(.43,.87),u(.03,.22))


def fern():
    def stem(t):
        return complex(.5+.046*sin(t*5),.997-t*.914)
    for j in range(43):
        t=j/43
        p=stem(t)
        shaft(p,stem(t+1/43),.013*(1-t*.7),.9)
        if j<3: continue
        v=complex((-1 if j%2 else 1)*.412*sin(t*pi)**.66,-.163)*(1-t*.43)
        shaft(p,p+v,.0049,.74)
        light=u(.47,.78)
        for i in range(2,27):
            f=i/27
            bud=p+v*f
            d=v*direction((1 if i%2 else -1)*1.14)*.175*(1.-f*.58)
            stalk(bud, bud+d, .014*(1.-f*.64),rgba(light*(.73+.29*f+u(.01,.17)),.48),.17)


atlas = Image.new('RGBA', (SIDE*2, SIDE*4))
for index in range(8):
    rng.seed(163402+index*104)
    draw.rectangle((0,0,M,M),fill=(0,0,0,0))
    if index<4:
        branch(index<2,index%2)
    elif index<6:
        reed(index==4)
    elif index==6:
        cattail()
    else:
        fern()
    tile=canvas.resize((SIDE,SIDE),Image.Resampling.LANCZOS)
    atlas.paste(tile,(index%2*SIDE,index//2*SIDE))
atlas.save(out / "sprigs.png")
