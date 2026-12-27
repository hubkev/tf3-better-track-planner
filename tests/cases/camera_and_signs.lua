-- The camera: picking under a flat and a steep view, the row at the last waypoint, signs that face the camera.
-- a flat camera: a waypoint far along the view is still taken where it shows, and no new one is made
byKey.tpp_clear.onChangeFn(1)
world.eye = { x = 0, y = 2900, z = 160 }   -- 60 m above the ground, looking north
click(0, 3200); click(40, 3600); click(0, 4000)
world.cursor = aim(46, 3600, 100)   -- 6 m beside waypoint 2: on its ring
local ground = world.cursor
check(math.abs(ground.x - 46) < 1e-6, "flat camera: the cursor is beside the waypoint")
world.cursor = { x = 43, y = 3640, z = 100 }   -- 40 m behind it on the map, a few pixels above it on the screen
mouse(T.Pressed, 0); mouse(T.Released, 0)
check(string.find(tip(), "3 waypoints", 1, true) ~= nil and string.find(tip(), "Waypoint 2:", 1, true) ~= nil, "flat camera: a press just above the ring takes the waypoint (" .. tip() .. ")")
world.cursor = { x = 200, y = 3300, z = 100 }
mouse(T.Pressed, 0); mouse(T.Released, 0)
check(string.find(tip(), "4 waypoints", 1, true) ~= nil, "flat camera: a press away from every waypoint still adds one")
world.eye = { x = 0, y = -1500, z = 1500 }
-- looking straight down: the handle is dragged along the screen
byKey.tpp_clear.onChangeFn(1)
click(0, 5000); click(400, 5000)
world.eye = { x = 400, y = 5000, z = 700 }
world.cursor = { x = 400, y = 5015, z = 100 }   -- the handle sits 2.5 marker radii up the screen from its waypoint
mouse(T.Pressed, 0)
world.cursor = { x = 400, y = 5020, z = 100 }
frame()
mouse(T.Released, 0)
check(string.find(tip(), "2 waypoints", 1, true) ~= nil and string.find(tip(), "Waypoint 2: +5 m", 1, true) ~= nil, "top view: the handle moved 5 m up the screen raises 5 m (" .. tip() .. ")")
world.eye = { x = 0, y = -1500, z = 1500 }

-- the path is built and dropped at its last waypoint
byKey.tpp_clear.onChangeFn(1)
world.eye = { x = 200, y = 6400, z = 400 }
click(0, 7000); click(400, 7000)
-- the buttons lie 19.2 m from the last waypoint toward the camera: the tick 9.6 m to the left, the cross to the right
local function pathButton(px, py, side)
	local fx, fy = px - world.eye.x, py - world.eye.y
	local l = math.sqrt(fx * fx + fy * fy)
	fx, fy = fx / l, fy / l
	return { x = px - fx * 19.2 + fy * 9.6 * side, y = py - fy * 19.2 - fx * 9.6 * side, z = 100 }
end
world.cursor = pathButton(400, 7000, 1)
mouse(T.Pressed, 0); mouse(T.Released, 0)
check(string.find(tip(), "Click", 1, true) ~= nil, "cross at the last waypoint: the path is dropped (" .. tip() .. ")")
click(0, 7000); click(400, 7000)
local sentBefore = #world.sent
world.cursor = pathButton(400, 7000, -1)
mouse(T.Pressed, 0); mouse(T.Released, 0)
check(#world.sent == sentBefore + 1 and string.find(tip(), "2 waypoints", 1, true) ~= nil, "tick at the last waypoint: the path is sent to be built, no waypoint added")
world.sent[#world.sent].callback({}, true)
-- a curve: the speed comes from its tightest spot
world.eye = { x = 200, y = 7400, z = 400 }
click(0, 8000); click(300, 8000); click(450, 8150)
local curveTip = tip()
local slow = tonumber(string.match(curveTip, "Speed (%d+) to"))
check(slow ~= nil and slow < 100 and string.find(curveTip, "Tightest curve", 1, true) ~= nil, "speed: a curve is slower than the straight (" .. curveTip .. ")")
world.eye = { x = 0, y = -1500, z = 1500 }

-- the signs face the camera: when it turns, they are drawn again without anything else changing
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 300, y = 11500, z = 600 }
	world.look = { x = 300, y = 12000 }
	click(0, 12000); click(600, 12000)
	world.cursor = { x = 300, y = 11800, z = 100 }
	frame(); frame()
	elapse(0.1)
	frame()
	local before = exports.draws()
	frame()
	check(exports.draws() == before, "camera: at rest nothing is drawn again")
	world.eye = { x = 900, y = 11700, z = 600 }
	elapse(0.1)
	frame()
	check(exports.draws() > before, "camera: turned, the signs are drawn again")
	world.look = nil
	world.eye = eye
	byKey.tpp_clear.onChangeFn(1)
end
