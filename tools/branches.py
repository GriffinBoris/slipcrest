"""Botanical spray data for the sedges, reeds, cattails and ferns.

Generate with python3 tools/branches.py (Pillow). The atlas contains
relative reflectance, a transmission mask, a stem mask and coverage. This
fills its last four squares. tools/boughs.py models the tree boughs above them.
"""
from math import cos, sin, pi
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


atlas = Image.open(out / "sprigs.png").convert('RGBA')
for index in range(4, 8):
    rng.seed(163402+index*104)
    draw.rectangle((0,0,M,M),fill=(0,0,0,0))
    if index<6:
        reed(index==4)
    elif index==6:
        cattail()
    else:
        fern()
    tile=canvas.resize((SIDE,SIDE),Image.Resampling.LANCZOS)
    atlas.paste(tile,(index%2*SIDE,index//2*SIDE))
atlas.save(out / "sprigs.png")
