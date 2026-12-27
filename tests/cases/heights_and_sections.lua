-- Heights at waypoints, bridges and tunnels by section, and the buttons and menus of a section.
-- height at the waypoint: the handle above the selected waypoint is dragged up
byKey.tpp_clear.onChangeFn(1)
-- an existing track from (0, 600) to (400, 600), rising 4 m
world.nodes[70] = { position = { x = 0, y = 600, z = 100 } }
world.nodes[71] = { position = { x = 400, y = 600, z = 104 } }
world.edges[61] = { roadType = 1, node0 = 70, node1 = 71, objects = {}, typeIndex = -1, tangent0 = { x = 400, y = 0, z = 4 }, tangent1 = { x = 400, y = 0, z = 4 } }
click(0, 1000); click(400, 1000)
check(string.find(tip(), "Waypoint 2: 0 m", 1, true) ~= nil, "height: a new waypoint is on the ground")
world.cursor = aim(400, 1000, 115)   -- the handle floats 15 m above the waypoint
check(mouse(T.Pressed, 0) == true, "handle: press is consumed")
world.cursor = aim(400, 1000, 123.2)
frame()
check(string.find(tip(), "2 waypoints", 1, true) ~= nil and string.find(tip(), "Waypoint 2: +8 m", 1, true) ~= nil, "handle: dragged 8 m up it stays under the cursor, in half-metre steps, no waypoint added (" .. tip() .. ")")
world.cursor = aim(400, 1000, 115.4)
frame()
check(string.find(tip(), "Waypoint 2: 0 m", 1, true) ~= nil, "handle: near the ground it catches the ground")
world.cursor = aim(400, 1000, 121.6)
frame()
mouse(T.Released, 0)
check(string.find(tip(), "Waypoint 2: +6.5 m", 1, true) ~= nil, "handle: released at 6.5 m")
-- the next waypoint continues at that height, though the ground is elsewhere
click(800, 1000)
check(string.find(tip(), "Waypoint 3: +6.5 m", 1, true) ~= nil, "inherit: the next waypoint keeps the height of the one before (" .. tip() .. ")")
byKey.tpp_ground.onChangeFn(1)
check(string.find(tip(), "Waypoint 3: 0 m", 1, true) ~= nil, "to ground: back on the ground")
-- a raised waypoint is taken where it shows on the screen, and dragged without a jump
world.cursor = aim(400, 1000, 106.5)   -- the ring of waypoint 2 is 6.5 m above its ground spot
mouse(T.Pressed, 0)
world.cursor = { x = world.cursor.x + 20, y = world.cursor.y, z = 100 }
frame()
mouse(T.Released, 0)
check(string.find(tip(), "3 waypoints", 1, true) ~= nil and string.find(tip(), "Waypoint 2: +6.5 m", 1, true) ~= nil, "pick: the raised waypoint is taken at its ring")
byKey.tpp_build.onChangeFn(1)
local sp3 = world.sent[#world.sent].cmd.proposal.streetProposal
local moved = false
for _, nd in ipairs(sp3.nodesToAdd) do
	if near(nd.comp.position.x, 420, 1e-6) and near(nd.comp.position.y, 1000, 1e-6) and near(nd.comp.position.z, 106.5, 1e-6) then moved = true end
end
check(moved, "pick: dragged 20 m east, it keeps its place relative to the cursor and its height")
world.sent[#world.sent].callback({}, true)

-- a marked bridge: between two marked waypoints, over the track it crosses
world.nodes[80] = { position = { x = 300, y = 1900, z = 101 } }
world.nodes[81] = { position = { x = 300, y = 2100, z = 101 } }
world.edges[62] = { roadType = 1, type = 0, node0 = 80, node1 = 81, objects = {}, tangent0 = { x = 0, y = 200, z = 0 }, tangent1 = { x = 0, y = 200, z = 0 } }
click(0, 2000); click(600, 2000); click(900, 2000)
click(0, 2000)
-- Each section has a button beside its middle. Under the cursor it explains itself, and lights up.
local function spanAt(i)
	local c = exports.spanControls()["span" .. i]
	return aim(c.x, c.y, c.z)
end
hover(1, "span")
check(hint() == "Ground: the track lies on the terrain.", "menu: a click on the button opens it, the first choice under the cursor (" .. hint() .. ")")
local offered = exports.menuControls()
check(offered["pick:ground"] ~= nil and offered["pick:bridge"] ~= nil and offered["pick:tunnel"] ~= nil, "menu: ground, bridge and tunnel are on offer")
local kinds = exports.spanControls()
check(near(offered["pick:ground"].x, kinds.span1.x, 1e-6) and near(offered["pick:ground"].z, kinds.span1.z, 1e-6), "menu: the list starts on the button")
check(offered["pick:bridge"].z < offered["pick:ground"].z and offered["pick:tunnel"].z < offered["pick:bridge"].z, "menu: and runs downwards, one row for each choice")
-- a row is taken anywhere along it, on its name as well as on its picture
do
	local row = offered["pick:tunnel"]
	world.cursor = aim(row.x + 12, row.y, row.z)
	check(hint() == "Tunnel: level, below everything it crosses.", "menu: the name of a choice is part of its row (" .. hint() .. ")")
	hover(1, "span")
end
local lit = drawn()
world.cursor = { x = 300, y = 2300, z = 100 }
check(string.find(hint(), " m | steepest", 1, true) ~= nil, "hover: away from the buttons the path is described (" .. hint() .. ")")
check(next(exports.menuControls()) ~= nil, "menu: it stays open when the cursor leaves")
-- a click beside the menu closes it and does nothing else; so does a right click
mouse(T.Pressed, 0); mouse(T.Released, 0)
check(drawn() < lit and next(exports.menuControls()) == nil and string.find(tip(), "3 waypoints", 1, true) ~= nil, "menu: a click beside it closes it and sets no waypoint (" .. lit .. " / " .. drawn() .. ")")
hover(1, "span")
mouse(T.PressedOutside, 2, 10, 10)
check(mouse(T.Clicked, 2, 10, 10) == true and next(exports.menuControls()) == nil and string.find(tip(), "3 waypoints", 1, true) ~= nil, "menu: a right click closes it and removes nothing")
mouse(T.Released, 2, 10, 10)
do
	local c = exports.spanControls().span1
	world.cursor = aim(c.x, c.y, c.z)
	check(hint() == "Click: choose ground, bridge or tunnel for this section." and next(exports.menuControls()) == nil, "menu: the cursor on the button only says what a click does (" .. hint() .. ")")
end
world.cursor = aim(0, 2000, 115)
check(string.find(hint(), "Drag up or down", 1, true) ~= nil, "hover: the height handle says what it does")
-- a click on the line beside the button still puts a waypoint in
click(300, 2000)
check(string.find(tip(), "4 waypoints", 1, true) ~= nil, "section button: the line beside it still takes a waypoint (" .. tip() .. ")")
do
	-- the right click that closed the menu just before must be over: two within 0.05 s count as one
	elapse(0.07)
end
mouse(T.PressedOutside, 2, 10, 10); mouse(T.Clicked, 2, 11, 10); mouse(T.Released, 2, 11, 10)
check(string.find(tip(), "3 waypoints", 1, true) ~= nil, "section button: and the waypoint is gone again")
-- one click in the menu: the section is a bridge over the track it crosses, both its ends on the bridge's level
hover(1, "span")
local onBridge = exports.menuControls()["pick:bridge"]
world.cursor = aim(onBridge.x, onBridge.y, onBridge.z)
check(hint() == "Bridge: level, above everything it crosses.", "menu: the choice under the cursor explains itself (" .. hint() .. ")")
check(choose(1, "bridge"), "menu: bridge can be chosen")
local text3 = tip()
check(string.find(text3, "3 waypoints", 1, true) ~= nil and string.find(text3, "Crossings: 1", 1, true) ~= nil and string.find(text3, "Bridge", 1, true) ~= nil,
	"section: one click makes it a bridge (" .. text3 .. ")")
check(exports.section(1) == "bridge", "menu: the click makes the section what was chosen")
choose(1, "tunnel")
check(exports.section(1) == "tunnel", "section: any kind is one click away")
check(string.find(tip(), "Tunnel", 1, true) ~= nil and string.find(tip(), "Bridge 0 m", 1, true) ~= nil, "section: the tunnel replaces the bridge (" .. tip() .. ")")
choose(1, "ground")
check(exports.section(1) == "ground", "section: and back on the ground")
check(string.find(tip(), "Crossings", 1, true) == nil, "section: on the ground nothing is crossed over or under (" .. tip() .. ")")
choose(1, "bridge")
click(600, 2000)
text3 = tip()
check(string.find(text3, "Speed 90 to 100 km/h", 1, true) ~= nil, "speed: the stone bridge allows 90, the track 100 (" .. text3 .. ")")
-- a height set at one end of the bridge goes for the whole bridge
world.cursor = aim(600, 2000, 113 + 15)
mouse(T.Pressed, 0)
world.cursor = aim(600, 2000, 113 + 15 + 7)
frame()
mouse(T.Released, 0)
local raised = tip()
check(string.find(raised, "Waypoint 2: +20 m", 1, true) ~= nil and string.find(raised, "each cleared", 1, true) ~= nil, "bridge height: the end is dragged to +20 (" .. raised .. ")")
click(0, 2000)
check(string.find(tip(), "Waypoint 1: +20 m", 1, true) ~= nil, "bridge height: the other end follows, the bridge stays level (" .. tip() .. ")")
click(600, 2000)
for _ = 1, 15 do byKey.tpp_lower.onChangeFn(1) end
check(string.find(tip(), "Waypoint 2: +5 m", 1, true) ~= nil and string.find(tip(), "8.0 m are missing", 1, true) ~= nil, "bridge height: set too low, 8 m are missing (" .. tip() .. ")")
-- the reset button floats right of the height handle: back to the level found from the crossing
world.cursor = aim(600 + 14.4, 2000, 105 + 15)
mouse(T.Pressed, 0); mouse(T.Released, 0)
check(string.find(tip(), "3 waypoints", 1, true) ~= nil and string.find(tip(), "Waypoint 2: +13 m", 1, true) ~= nil, "reset at the waypoint: its own height is given up (" .. tip() .. ")")
byKey.tpp_build.onChangeFn(1)
local sp4 = world.sent[#world.sent].cmd.proposal.streetProposal
local over, bridgeEdges = nil, 0
for _, nd in ipairs(sp4.nodesToAdd) do
	if math.abs(nd.comp.position.x - 300) < 25 then over = nd.comp.position.z end
end
for _, e in ipairs(sp4.edgesToAdd) do if e.comp.type == 1 then bridgeEdges = bridgeEdges + 1 end end
check(over ~= nil and near(over, 113, 1e-6), "section: the bridge is 12 m above the crossed track (" .. tostring(over) .. ")")
local startZ, endZ, lastZ
for _, nd in ipairs(sp4.nodesToAdd) do
	local q = nd.comp.position
	if near(q.x, 0, 1e-6) then startZ = q.z end
	if near(q.x, 600, 1e-6) then endZ = q.z end
	if near(q.x, 900, 1e-6) then lastZ = q.z end
end
check(startZ ~= nil and near(startZ, 113, 1e-6) and near(endZ, 113, 1e-6) and near(lastZ, 100, 1e-6), "section: both ends of the section are on the bridge's level, the ramp comes after")
check(string.find(text3, "Waypoint 2: +13 m", 1, true) ~= nil, "section: the label of a waypoint at the bridge shows the level (" .. text3 .. ")")
check(bridgeEdges >= 15 and sp4.edgesToAdd[15].comp.type == 1 and sp4.edgesToAdd[#sp4.edgesToAdd].comp.type == 0, "section: bridge in the section and down the ramp while it is high, ground at its foot (" .. bridgeEdges .. " of " .. #sp4.edgesToAdd .. ")")
world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
-- a waypoint put into a bridge leaves both halves a bridge; two sections of one kind are one bridge
local function bridgeLength() return tonumber(string.match(tip(), "Bridge (%d+) m")) end
local whole = bridgeLength()
world.cursor = aim(150, 2000, 113)
mouse(T.Pressed, 0); mouse(T.Released, 0)
check(string.find(tip(), "4 waypoints", 1, true) ~= nil and math.abs(bridgeLength() - whole) < 10 and string.find(tip(), "Crossings: 1", 1, true) ~= nil,
	"section: a waypoint put into the bridge keeps it one bridge (" .. tostring(whole) .. " / " .. tip() .. ")")
local inTwo = bridgeLength()
choose(2, "tunnel")
check(bridgeLength() < inTwo - 100 and string.find(tip(), "Tunnel 0 m", 1, true) == nil, "section: the second half alone becomes a tunnel (" .. tip() .. ")")
choose(2, "bridge")
check(bridgeLength() == inTwo, "section: made a bridge again, it is the same bridge (" .. tip() .. ")")
-- the last waypoint has no section after it: taken away, the bridge ends with the path
byKey.tpp_undo.onChangeFn(1); byKey.tpp_undo.onChangeFn(1)
click(900, 2000)
check(string.find(tip(), "3 waypoints", 1, true) ~= nil and exports.spanControls().span3 == nil, "section: no button after the last waypoint")

-- straight or curve: the second button of a section
do
	world.sent[#world.sent].callback({}, true)
	byKey.tpp_clear.onChangeFn(1)
	local farEye = world.eye
	world.eye = { x = 400, y = 5000, z = 1300 }
	click(0, 6000); click(400, 6000); click(800, 6300)
	frame()
	local function shapeAt(i)
		local c = exports.spanControls()["shape" .. i]
		return aim(c.x, c.y, c.z)
	end
	local function hint2()
		frame()
		local tooltip = parts(frame()).ActionTooltip
		return tooltip and tooltip.param.message.message or ""
	end
	local kindPlace, shapePlace = exports.spanControls().span1, exports.spanControls().shape1
	check(kindPlace ~= nil and shapePlace ~= nil and math.abs(kindPlace.x - shapePlace.x) + math.abs(kindPlace.y - shapePlace.y) > 8,
		"shape: each section has its two buttons side by side")
	-- the two buttons stand in one level row on the screen, also where the path runs at a slant
	for i = 1, 2 do
		local k, h = exports.spanControls()["span" .. i], exports.spanControls()["shape" .. i]
		local mx, my = (k.x + h.x) / 2 - world.eye.x, (k.y + h.y) / 2 - world.eye.y
		local across = ((h.x - k.x) * mx + (h.y - k.y) * my) / math.sqrt(mx * mx + my * my)
		check(math.abs(h.z - k.z) < 1e-6 and math.abs(across) < 0.5, "shape: the buttons of section " .. i .. " are level with each other (" .. (h.z - k.z) .. ", " .. across .. ")")
	end
	hover(1, "shape")
	check(hint2() == "Curve: a smooth bend from waypoint to waypoint.", "shape: its menu opens under the cursor (" .. hint2() .. ")")
	check(exports.menuControls()["pick:straight"] ~= nil and exports.menuControls()["pick:parallel"] == nil, "shape: curve and straight are on offer, parallel only beside a track")
	choose(1, "straight")
	check(select(2, exports.section(1)) == "straight", "shape: one click makes it straight")
	byKey.tpp_build.onChangeFn(1)
	local sp6 = world.sent[#world.sent].cmd.proposal.streetProposal
	local offLine, onSpan = 0, 0
	for _, nd in ipairs(sp6.nodesToAdd) do
		local q = nd.comp.position
		if q.x <= 400 + 1e-6 then
			onSpan = onSpan + 1
			offLine = math.max(offLine, math.abs(q.y - 6000))
		end
	end
	check(onSpan == 11 and offLine < 1e-6, "shape: the built nodes of the straight section are on one line (" .. onSpan .. ", " .. offLine .. ")")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- the next section straight as well: they meet at an angle
	choose(2, "straight")
	world.cursor = { x = 400, y = 6400, z = 100 }
	check(string.find(hint2(), "Two straight sections meet at an angle at waypoint 2", 1, true) ~= nil, "shape: two straight sections at an angle are named (" .. hint2() .. ")")
	choose(2, "curve")
	world.cursor = { x = 400, y = 6400, z = 100 }
	check(string.find(hint2(), "Two straight", 1, true) == nil, "shape: a curve again, the note is gone")
	-- a waypoint put into the straight section leaves both halves straight
	click(200, 6000)
	check(string.find(tip(), "4 waypoints", 1, true) ~= nil, "shape: a waypoint goes into the straight section")
	check(select(2, exports.section(1)) == "straight" and select(2, exports.section(2)) == "straight", "shape: both halves stay straight")
	world.cursor = { x = 400, y = 6400, z = 100 }
	check(string.find(hint2(), "Two straight", 1, true) == nil, "shape: two straight halves in one line are no kink")
	byKey.tpp_clear.onChangeFn(1)
	world.eye = farEye
end
