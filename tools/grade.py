"""Run tools/godot --headless -s tools/survey.gd first. Only sparse road control points ship."""
import math, heapq, struct
from pathlib import Path
data=struct.unpack('<'+str(276*306)+'f',Path('build/grade.bin').read_bytes())
def h(x,z):return data[round((z+360)/4)*276+round((x+600)/4)]
def delta(p,q):return (q[0]-p[0],q[1]-p[1])
def plus(p,v):return (p[0]+v[0],p[1]+v[1])
def blend(p,q,d):return tuple(a+(b-a)*d for a,b in zip(p,q))
def walk(a,b):
    root=tuple(8*round(x/8) for x in a)
    costs={root:0}; heap=[(0,root)];prev={}
    while heap:
        _,p=heapq.heappop(heap)
        if math.dist(p,b)<9:break
        for x,z in [(i*8,j*8) for i,j in [(1,0),(-1,0),(0,1),(0,-1),(1,1),(1,-1),(-1,1),(-1,-1),(2,1),(2,-1),(-2,1),(-2,-1),(1,2),(1,-2),(-1,2),(-1,-2)]]:
            q=plus(p,(x,z))
            if q[0]<-552 or q[0]>451 or q[1]<-340 or q[1]>790:continue
            if any(math.dist(q,c)<s for c,s in [((-58,72),49),((-246,432),55),((-43,38),23),((101,135),24),((-108,234),25),((125,445),21)]):continue
            l=math.hypot(x,z)
            grades=[abs(h(*k)-h(*j))/(l/2) for j,k in [(p,blend(p,q,.5)),(blend(p,q,.5),q)]]
            slope=max(grades)
            penalty=1+7*slope**2+120*max(0,slope-.20)**2
            cost=costs[p]+penalty*l
            if costs.get(q,1e8)>cost:
                costs[q]=cost;prev[q]=p;heapq.heappush(heap,(cost+math.dist(q,b),q))
    path=[b]
    while p!=root:
        path.insert(0,p);p=prev[p]
    path.insert(0,a)
    for _ in range(4):
        path=[path[0]]+[blend(blend(path[i-1],path[i+1],.5),path[i],.29) for i in range(1,len(path)-1)]+[path[-1]]
    d=[0]
    for i,p in enumerate(path[1:]):d.append(d[-1]+math.dist(p,path[i]))
    sample=[a]
    n=max(1,round(d[-1]/44))
    for i in range(1,n):
        s=i*d[-1]/n
        k=next(j for j,w in enumerate(d) if w>=s)
        sample.append(tuple(round(x) for x in blend(path[k-1],path[k],(s-d[k-1])/(d[k]-d[k-1]))))
    return sample+[b]
# Forced tangent at the service lane, mill and mine. Keep poles off jump landings.
a=(-214,-238); b=(16,42);c=(338,370)
legs=[[a,(-214,-194)]+walk((-205,-166),(12,4))+[b],
      [b,(18,73)]+walk((43,101),(326,299))+[(338,330),c],
      [c,(338,409)]+walk((311,443),(45,334))[:-1]+walk((45,334),(-181,214))[:-1]+walk((-181,214),(-315,-84))[:-1]+walk((-315,-84),(-254,-308))+[(-216,-284),a],
      walk((-181,214),(-474,321))+[(-484,362),(-484,390)]]
for i,leg in enumerate(legs):
    print(i,leg,round(sum(math.dist(p,q) for p,q in zip(leg,leg[1:]))))
def leg_source(points):
    vectors = ",\n            ".join(f"new Vector2({x}, {z})" for x, z in points)
    return "        new GArray\n        {\n            " + vectors + "\n        }"

source = """using Godot;
using GArray = Godot.Collections.Array;

namespace Slipcrest.Runtime;

public partial class Roads : RefCounted
{
    // Generated from terrain elevations by tools/grade.py
    public static readonly GArray LEGS = new GArray
    {
""" + ",\n".join(map(leg_source, legs)) + """
    };
}
"""
Path("src/delivery/Roads.cs").write_text(source, encoding="utf-8")
