"""Draws the overlay lines of the test scene to a PNG, to judge signs and icons without the game.

Needs Python 3, lupa and Pillow. Usage:
  python tests/render.py <mod folder> <out.png> <eye x y z> <look x y z> [<number> <scene>]
The last two choose what the scene shows: "2 span" or "2 shape" open the menu of a button of that
section; "40 guides", "0 lead", "2 lock", "0 fault" and "45 short" (a last section of 45 m)
are the others.
Example: python tests/render.py better_track_planner out.png 150 8930 170 150 9030 109
"""
import sys, math, importlib, os
from PIL import Image, ImageDraw
root, outp = sys.argv[1], sys.argv[2]
eye = tuple(float(v) for v in sys.argv[3:6]); look = tuple(float(v) for v in sys.argv[6:9])
m = importlib.import_module("lupa.lua54")
lua = m.LuaRuntime(unpack_returned_tuples=True)
lua.globals().MOD_ROOT = root
lua.execute("SCENE = { eye = { x = %f, y = %f, z = %f }, look = { x = %f, y = %f } }" % (eye + look[:2]))
if len(sys.argv) > 10:
    lua.execute('SCENE.menu = { %d, "%s" }' % (int(sys.argv[9]), sys.argv[10]))
here = os.path.dirname(os.path.abspath(__file__))
# The scene is set up as a test is: after the support files, in a Lua state of its own.
lua.execute("".join(open(os.path.join(here, name), encoding="utf-8").read() + "\n"
                    for name in ["support/check.lua", "support/game_api.lua", "support/tool.lua", "scene.lua"]))
edges = [[e[i] for i in range(1, 13)] for e in lua.globals().SCENE_OUT.values()]
W, H, S = 1500, 800, 2
def norm(v):
    l = math.sqrt(sum(a*a for a in v)); return tuple(a/l for a in v)
def cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
f = norm(tuple(l-e for l, e in zip(look, eye))); r = norm(cross(f, (0, 0, 1))); u = cross(r, f)
foc = 1300
def proj(p):
    d = tuple(a-b for a, b in zip(p, eye))
    z = sum(a*b for a, b in zip(d, f))
    if z < 1: return None
    return ((W/2 + foc*sum(a*b for a, b in zip(d, r))/z)*S, (H/2 - foc*sum(a*b for a, b in zip(d, u))/z)*S)
im = Image.new("RGB", (W*S, H*S), (96, 132, 70)); d = ImageDraw.Draw(im, "RGBA")
def ribbon(a, b, w, col):
    dx, dy = b[0]-a[0], b[1]-a[1]; l = math.hypot(dx, dy)
    if l < 1e-6: return
    nx, ny = -dy/l*w, dx/l*w
    pts = [proj((a[0]+nx, a[1]+ny, a[2])), proj((b[0]+nx, b[1]+ny, b[2])), proj((b[0]-nx, b[1]-ny, b[2])), proj((a[0]-nx, a[1]-ny, a[2]))]
    if None not in pts: d.polygon(pts, fill=col)
for e in edges:
    col = tuple(int(255*c) for c in e[8:12])
    if e[0] == "L":
        ribbon((e[1], e[2], e[3]+1.5), (e[4], e[5], e[6]+1.5), e[7], col)
    else:
        n = 40
        for i in range(n):
            a0, a1 = 2*math.pi*i/n, 2*math.pi*(i+1)/n
            ribbon((e[1]+e[4]*math.cos(a0), e[2]+e[4]*math.sin(a0), e[3]+1.5), (e[1]+e[4]*math.cos(a1), e[2]+e[4]*math.sin(a1), e[3]+1.5), e[7], col)
im.resize((W, H), Image.LANCZOS).save(outp)
print(len(edges), "edges")
