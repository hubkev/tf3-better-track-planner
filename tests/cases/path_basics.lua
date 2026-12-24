-- Setting, moving and removing waypoints, the game's preview, building, and a dock on a track.
-- an existing track that ends at (0, 0), running east
world.nodes[50] = { position = { x = 0, y = 0, z = 100 } }
world.nodes[49] = { position = { x = -100, y = 0, z = 100 } }
world.edges[60] = { roadType = 1, node0 = 49, node1 = 50, objects = {}, tangent0 = { x = 100, y = 0, z = 0 }, tangent1 = { x = 100, y = 0, z = 0 } }

-- dock hints: the track node near the cursor gets a ring before any waypoint is set
world.cursor = { x = 4, y = 3, z = 100 }
elapse(0.15)
frame()
d = frame()
check(parts(d).EdgeRenderable ~= nil and #parts(d).EdgeRenderable.edges == 2, "hints: a ring on the track node and one where the cursor would dock")

click(3, 2)        -- docks to node 50
click(400, 0)
click(500, 0)
click(900, 60)
d = frame()
check(#parts(d).EdgeRenderable.edges > 20, "layer: preview drawn")
check(string.find(details(d), "4 waypoints", 1, true) ~= nil, "tooltip: counts the waypoints")

-- select waypoint 2 by a press on it, raise it 8 times, same for waypoint 3
click(400, 0)
for _ = 1, 8 do byKey.tpp_raise.onChangeFn(1) end
click(500, 0)
for _ = 1, 9 do byKey.tpp_raise.onChangeFn(1) end
byKey.tpp_lower.onChangeFn(1)
d = frame()
local text = details(d)
check(string.find(text, "Waypoint 3: +8 m", 1, true) ~= nil, "height: waypoint 3 is 8 m up, each press counted once (" .. text .. ")")
check(string.find(text, "Bridge", 1, true) ~= nil, "tooltip: bridge length shown")

-- drag waypoint 4
world.cursor = { x = 900, y = 60, z = 100 }
mouse(T.Pressed, 0)
world.cursor = { x = 900, y = 0, z = 100 }
frame()
mouse(T.Released, 0)

-- insert a waypoint on the curve between 3 and 4, then remove it with a right click
click(700, 0)
check(string.find(details(frame()), "5 waypoints", 1, true) ~= nil, "insert: a press on the curve adds a waypoint")
mouse(T.PressedOutside, 2, 10, 10)
check(mouse(T.Clicked, 2, 11, 10) == true, "right click: consumed")
mouse(T.Released, 2, 11, 10)
check(string.find(details(frame()), "4 waypoints", 1, true) ~= nil, "right click: removes one waypoint, once")
mouse(T.PressedOutside, 2, 10, 10)
mouse(T.Clicked, 2, 200, 10)
check(string.find(details(frame()), "4 waypoints", 1, true) ~= nil, "right drag: keeps the waypoints")

-- the game's preview: tracks drawn by the game, its cost and what is in the way
frame()
d = frame()
local viewer = parts(d).ProposalViewer
check(viewer ~= nil and #viewer.simpleProposal.streetProposal.edgesToAdd >= 20 and viewer.entityForRefundableContext == 7, "preview: the proposal goes to the game's viewer")
viewer.onCreateProposalData({ costs = 1234, errorState = { messages = { "Kollision" } }, collisionInfo = { collisionEntities = { { entity = 77 }, { entity = -3 } } } })
d = frame()
check(parts(d).ProposalViewer.proposalId == viewer.proposalId, "preview: the same path keeps its preview")
check(parts(d).ActionTooltip.param.cost == 1234 and parts(d).ActionTooltip.param.message.bad == true, "preview: cost and problem reach the tooltip")
check(string.find(details(d), "Cannot be built: Kollision", 1, true) ~= nil, "preview: the game's reason is shown")
local shown = parts(d).ActionTooltip.param.message.message
check(string.match(shown, "^%d+ m | steepest %d+%.%d %% | %d+ to %d+ km/h\nCannot be built: Kollision$") ~= nil, "tooltip: one line for the path, one for what the game refuses (" .. shown .. ")")
check(#d.highlightedEntities == 1 and d.highlightedEntities[1] == 77, "preview: what is in the way is highlighted")
check(byKey.tpp_preview == nil, "preview: there is no choice to switch the tracks off")

-- build
byKey.tpp_build.onChangeFn(1)
check(#world.sent == 1, "build: one command for the whole track (" .. #world.sent .. ")")
local cmd = world.sent[1].cmd
local sp = cmd.proposal.streetProposal
check(cmd.ignoreErrors == false and cmd.playerInitiated == true and cmd.context.player == 7, "build: not forced, by the player")
check(cmd.context.cleanupStreetGraph == nil, "build: the street graph is left alone where no street is touched")
check(#sp.edgesToAdd >= 20, "build: edges " .. #sp.edgesToAdd)
check(#sp.nodesToAdd == #sp.edgesToAdd, "build: one new node per edge, the first node is the existing one")
local ids, bridges, grounds = {}, 0, 0
for _, n in ipairs(sp.nodesToAdd) do
	check(n.entity < -#sp.edgesToAdd and not ids[n.entity], "build: node ids below the edge ids, unique")
	ids[n.entity] = n.comp.position
end
ids[50] = world.nodes[50].position
check(sp.edgesToAdd[1].comp.node0 == 50, "build: starts at the existing node")
check(near(sp.edgesToAdd[1].comp.tangent0.y, 0, 1e-9) and sp.edgesToAdd[1].comp.tangent0.x > 0, "build: leaves the existing track straight on")
local prevNode = 50
for i, e in ipairs(sp.edgesToAdd) do
	local c = e.comp
	check(e.entity == -i and e.type == 1, "edge " .. i .. ": id and track type")
	check(c.node0 == prevNode and ids[c.node1] ~= nil, "edge " .. i .. ": chained")
	prevNode = c.node1
	local p0, p1 = ids[c.node0], ids[c.node1]
	check(near(c.position0.x, p0.x) and near(c.position0.z, p0.z) and near(c.position1.x, p1.x) and near(c.position1.z, p1.z), "edge " .. i .. ": positions are those of its nodes")
	local chord = math.sqrt((p1.x - p0.x) ^ 2 + (p1.y - p0.y) ^ 2)
	local tl = math.sqrt(c.tangent0.x ^ 2 + c.tangent0.y ^ 2)
	check(tl >= chord - 1e-6 and tl < chord * 1.1, "edge " .. i .. ": tangent length is the edge length")
	check(c.roadType == 1 and c.roadTemplate == "::/infrastructure/track/standard/standard_catenary.street_template" and c.roadStyle == "style2" and c.distance == 5, "edge " .. i .. ": track template with catenary")
	check(e.playerOwned.player == 7, "edge " .. i .. ": owned by the player")
	if c.type == 1 then
		bridges = bridges + 1
		check(c.typeIndex == 1, "edge " .. i .. ": stone bridge")
	else
		grounds = grounds + 1
		check(c.type == 0 and c.typeIndex == -1, "edge " .. i .. ": ground")
	end
end
check(bridges >= 4 and grounds >= 4, "build: bridge over the top, ground at both ends (" .. bridges .. "/" .. grounds .. ")")
check(near(ids[prevNode].x, 900, 1e-6) and near(ids[prevNode].z, 100, 1e-6), "build: ends at the last waypoint on the ground")

byKey.tpp_build.onChangeFn(1)
check(#world.sent == 1, "build: no second command while one is under way")

-- refusal keeps the path, success clears it
world.sent[1].callback({ resultProposalData = { errorState = { messages = { "Collision" }, warnings = {} } } }, false)
text = details(frame())
check(string.find(text, "Not built: Collision", 1, true) ~= nil and string.find(text, "4 waypoints", 1, true) ~= nil, "refusal: reason shown, path kept (" .. text .. ")")
world.year = 1900   -- before catenary
byKey.tpp_build.onChangeFn(1)
check(#world.sent == 2 and world.sent[2].cmd.proposal.streetProposal.edgesToAdd[1].comp.roadTemplate == "::/infrastructure/track/standard/standard.street_template", "year: no catenary before it exists")
world.sent[2].callback({}, true)
text = details(frame())
check(string.find(text, "Built: ", 1, true) ~= nil and string.find(text, "Click", 1, true) ~= nil, "success: path cleared (" .. text .. ")")

-- Esc: with nothing in hand it closes the tool, as in the game's own tools; the path is not touched by it
do
	local back = frame().onBack
	check(type(back) == "function", "back: Esc is handed on")
	aborted = nil
	if back then back() end
	check(aborted == true, "back: with nothing in hand Esc closes the tool")
	aborted = nil
end

-- a toolbar change reaches the plan
click(0, 300); click(400, 300)
click(400, 300)
for _ = 1, 3 do byKey.tpp_raise.onChangeFn(1) end
check(string.find(details(frame()), "Bridge", 1, true) == nil, "threshold: 3 m is no bridge at 4 m")
check(byKey.tpp_bridge_from == nil, "threshold: no longer a choice")
for _ = 1, 3 do byKey.tpp_raise.onChangeFn(1) end
check(string.find(details(frame()), "Bridge", 1, true) ~= nil, "threshold: 6 m is a bridge")
byKey.tpp_slope.onChangeFn(100)
check(string.find(details(frame()), "limit 1.0 %", 1, true) ~= nil, "slope limit: slider number is taken")
byKey.tpp_bridge.onChangeFn(-1)
check(string.find(details(frame()), "Bridge", 1, true) == nil, "no bridge chosen: the raised part stays a dam")
byKey.tpp_bridge.onChangeFn(1)
world.year = 1900
-- the track type is chosen from the game's own list, in the row of the bridge and the tunnel
do
	local objects, first = byKey.tpp_track_type.getFilterObjectsFn()
	local names = {}
	for k, object in ipairs(objects) do names[k] = object.name end
	check(table.concat(names, ",") == "Narrow gauge,Simple track,Standard track",
		"track choice: every track type of the year, slowest first, no street and no catenary twin (" .. table.concat(names, ",") .. ")")
	check(objects[first].id == 1, "track choice: the standard track is chosen at first")
	check(objects[1].iconPath == "::other_mod/narrow.street_template.tga" and math.abs(objects[1].speedLimit - 40 / 3.6) < 1e-9,
		"track choice: each with the game's picture and its speed")
	for _, object in ipairs(objects) do
		for key, value in pairs(object) do
			check(type(value) ~= "userdata" and type(value) ~= "function", "track choice: " .. object.name .. "." .. key .. " is a plain value")
		end
		check(#object.menuCategory.categories[1].filterCategories == 0 and object.availability.yearTo == 0, "track choice: " .. object.name .. " has what the game's list reads")
	end
	check(byKey.tpp_track_type.group == "resources" and byKey.tpp_bridge.group == "resources" and byKey.tpp_tunnel.group == "resources"
		and byKey.tpp_track_type.hideLabel == true, "track choice: in one row with the bridge and the tunnel")
	local order = {}
	for k, p in ipairs(def.params) do order[p.key] = k end
	check(order.tpp_track_type + 1 == order.tpp_bridge and order.tpp_bridge + 1 == order.tpp_tunnel, "track choice: right before the bridge and the tunnel")
	world.year = 1970
	objects, first = byKey.tpp_track_type.getFilterObjectsFn()
	check(#objects == 4 and objects[4].name == "High-speed track" and objects[first].id == 1, "track choice: a later year offers the high-speed track too, the standard track stays the first choice")
	world.year = 1900
end
-- a type that the year does not offer gives way to the first choice, and the tooltip says so
byKey.tpp_track_type.onChangeFn(4)
check(string.find(details(frame()), "Built as Standard track", 1, true) ~= nil, "track type: the tooltip names the type that is built instead")
-- a track of another mod is built under the name the game finds it by
byKey.tpp_track_type.onChangeFn(6)
check(string.find(details(frame()), "Built as", 1, true) == nil, "track type: a type on offer is built as it is")
byKey.tpp_build.onChangeFn(1)
check(world.sent[#world.sent].cmd.proposal.streetProposal.edgesToAdd[1].comp.roadTemplate == "::other_mod/narrow.street_template",
	"track type: the build names the chosen template (" .. tostring(world.sent[#world.sent].cmd.proposal.streetProposal.edgesToAdd[1].comp.roadTemplate) .. ")")
-- the game refuses that build here, so the path of these checks stays as it was
world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
world.sent[#world.sent] = nil
byKey.tpp_track_type.onChangeFn(1)

-- a path that starts in the middle of a track: the track is split at the dock
byKey.tpp_clear.onChangeFn(1)
world.nodes[70] = { position = { x = 0, y = 600, z = 100 } }
world.nodes[71] = { position = { x = 400, y = 600, z = 104 } }
world.edges[61] = { roadType = 1, node0 = 70, node1 = 71, objects = {}, typeIndex = -1, tangent0 = { x = 400, y = 0, z = 4 }, tangent1 = { x = 400, y = 0, z = 4 } }
click(100, 602)
click(300, 800)
d = frame()
check(string.find(details(d), "docked", 1, true) == nil, "dock on a track: the last waypoint is free")
click(100, 600)
check(string.find(details(frame()), "Waypoint 1: docked", 1, true) ~= nil, "dock on a track: the first waypoint sits on the track")
local before = #world.sent
byKey.tpp_build.onChangeFn(1)
check(#world.sent == before + 1, "dock on a track: build sent")
local sp2 = world.sent[#world.sent].cmd.proposal.streetProposal
check(sp2.edgesToRemove ~= nil and #sp2.edgesToRemove == 1 and sp2.edgesToRemove[1] == 61, "split: the old track is removed")
local n = #sp2.edgesToAdd
local h1, h2 = sp2.edgesToAdd[n - 1], sp2.edgesToAdd[n]
local first = sp2.edgesToAdd[1]
check(h1.comp.node0 == 70 and h2.comp.node1 == 71 and h1.comp.node1 == h2.comp.node0 and h1.comp.node1 == first.comp.node0, "split: both halves and the path meet in one new node")
check(h1.entity == -(n - 1) and h2.entity == -n and first.comp.node0 < -n, "split: ids of the halves follow the path's, the node ids come after")
check(near(h1.comp.position1.x, 100, 1e-3) and near(h1.comp.position1.y, 600, 1e-6) and near(h1.comp.position1.z, 101, 1e-3), "split: the dock is on the track, at its height")
check(near(h1.comp.tangent0.x, 100, 1e-3) and near(h2.comp.tangent1.x, 300, 1e-3) and near(h1.comp.tangent1.z, 1, 1e-3), "split: tangents scaled to the halves")
check(h1.playerOwned.player == 9 and h1.comp.roadType == 1 and h1.type == 1, "split: the halves keep the old track's owner and kind")
check(near(first.comp.tangent0.y, 0, 1e-6) and near(first.comp.tangent0.z / first.comp.tangent0.x, 0.01, 1e-6), "split: the path leaves along the track, with its slope")
local found = false
for _, node in ipairs(sp2.nodesToAdd) do
	if node.entity == first.comp.node0 then found = near(node.comp.position.x, 100, 1e-3) and near(node.comp.position.z, 101, 1e-3) end
end
check(found, "split: the new node is at the dock")
world.sent[#world.sent].callback({}, true)
world.edges[61].objects = { { 5, 1 } }
click(100, 604)
check(string.find(details(frame()), "docked", 1, true) == nil, "dock on a track: not on a track with a signal")

-- with the debug setting on, the builds above were written to the log
check(#printed >= 4, "log: build lines written")
