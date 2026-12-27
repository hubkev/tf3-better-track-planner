-- Beside existing tracks and streets, sections that follow a track, and the units of the signs.
-- beside an existing track: a waypoint snaps one track distance to its side, and a section can follow it
do
	byKey.tpp_clear.onChangeFn(1)
	local farEye = world.eye
	world.eye = { x = 200, y = 6000, z = 1300 }
	world.nodes[100] = { position = { x = 0, y = 7000, z = 100 } }
	world.nodes[101] = { position = { x = 200, y = 7000, z = 100 } }
	world.nodes[102] = { position = { x = 380, y = 7080, z = 104 } }
	world.edges[80] = { roadType = 1, type = 0, node0 = 100, node1 = 101, objects = {}, tangent0 = { x = 200, y = 0, z = 0 }, tangent1 = { x = 200, y = 0, z = 0 } }
	world.edges[81] = { roadType = 1, type = 0, node0 = 101, node1 = 102, objects = {}, tangent0 = { x = 200, y = 0, z = 0 }, tangent1 = { x = 153, y = 129, z = 8 } }
	local function curve(id)
		local e = world.edges[id]
		return world.nodes[e.node0].position, e.tangent0, world.nodes[e.node1].position, e.tangent1
	end
	-- how far a place is from the nearer of the two tracks
	local function off(x, y)
		local _, d1 = geo.nearestOnEdge(world.nodes[100].position, world.edges[80].tangent0, world.nodes[101].position, world.edges[80].tangent1, x, y)
		local _, d2 = geo.nearestOnEdge(world.nodes[101].position, world.edges[81].tangent0, world.nodes[102].position, world.edges[81].tangent1, x, y)
		return math.min(d1, d2)
	end
	-- a place `side` metres to the left of the second track at u
	local function beside(u, side)
		local p0, t0, p1, t1 = curve(81)
		local pos, der = geo.edgeAt(p0, t0, p1, t1, u)
		local l = math.sqrt(der.x * der.x + der.y * der.y)
		return pos.x - der.y / l * side, pos.y + der.x / l * side
	end
	local function hint3()
		frame()
		local tooltip = parts(frame()).ActionTooltip
		return tooltip and tooltip.param.message.message or ""
	end
	click(50, 7004); click(150, 7006.5)
	check(string.find(tip(), "Waypoint 2: beside the existing track", 1, true) ~= nil, "beside: a waypoint 6.5 m from a track holds on beside it (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	local sp7 = world.sent[#world.sent].cmd.proposal.streetProposal
	local worst, flat = 0, true
	for _, nd in ipairs(sp7.nodesToAdd) do
		worst = math.max(worst, math.abs(nd.comp.position.y - 7005))
		if not near(nd.comp.position.z, 100, 1e-6) then flat = false end
	end
	check(worst < 1e-6 and flat and #(sp7.edgesToRemove or {}) == 0, "beside: between two such waypoints the track is built 5 m beside the old one, at its height, and the old one stays (" .. worst .. ")")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- a third waypoint beside the curved track: as a curve the section does not keep the distance
	local bx, by = beside(0.85, 4)
	click(bx, by)
	check(string.find(tip(), "3 waypoints", 1, true) ~= nil and string.find(tip(), "Waypoint 3: beside the existing track", 1, true) ~= nil, "beside: a third waypoint beside the curved track (" .. tip() .. ")")
	local function spread()
		local lo, hi = math.huge, 0
		local d = frame()
		byKey.tpp_build.onChangeFn(1)
		for _, nd in ipairs(world.sent[#world.sent].cmd.proposal.streetProposal.nodesToAdd) do
			local q = nd.comp.position
			if q.x > 150 then
				local o = off(q.x, q.y)
				lo, hi = math.min(lo, o), math.max(hi, o)
			end
		end
		world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
		return lo, hi
	end
	-- set beside the same run of track as the waypoint before it, the section follows the track at once
	check(select(2, exports.section(2)) == "parallel", "follow: the default between two waypoints beside one run of track")
	local lo, hi = spread()
	check(lo > 4.9 and hi < 5.1, "follow: by default every built node is 5 m beside the track (" .. lo .. " to " .. hi .. ")")
	check(choose(2, "curve") and select(2, exports.section(2)) == "curve", "follow: a curve can be chosen instead")
	lo, hi = spread()
	check(hi - lo > 0.3, "beside: as a plain curve the section drifts from the track (" .. lo .. " to " .. hi .. ")")
	-- the shape button: curve, straight, following the track
	hover(2, "shape")
	check(exports.menuControls()["pick:parallel"] ~= nil, "follow: offered where both ends are beside one run of track")
	local onParallel = exports.menuControls()["pick:parallel"]
	world.cursor = aim(onParallel.x, onParallel.y, onParallel.z)
	check(hint3() == "Parallel: follows the track or street beside it.", "follow: the choice explains itself (" .. hint3() .. ")")
	check(choose(2, "parallel") and select(2, exports.section(2)) == "parallel", "follow: one click lets the section follow the track")
	lo, hi = spread()
	check(lo > 4.9 and hi < 5.1, "follow: every built node is 5 m beside the track, round the curve (" .. lo .. " to " .. hi .. ")")
	check(string.find(tip(), "3 waypoints", 1, true) ~= nil, "follow: the points it is led through are no waypoints (" .. tip() .. ")")
	check(exports.spanControls().span3 == nil and exports.spanControls().shape2 ~= nil, "follow: and make no sections of their own")
	-- a waypoint put into the following section is beside the track too, and both halves follow
	local ix, iy = beside(0.4, 5)
	click(ix, iy)
	check(string.find(tip(), "4 waypoints", 1, true) ~= nil and string.find(tip(), "Waypoint 3: beside the existing track", 1, true) ~= nil, "follow: a waypoint put into it is beside the track (" .. tip() .. ")")
	lo, hi = spread()
	check(lo > 4.9 and hi < 5.1, "follow: both halves still follow (" .. lo .. " to " .. hi .. ")")
	mouse(T.PressedOutside, 2, 10, 10); mouse(T.Clicked, 2, 11, 10); mouse(T.Released, 2, 11, 10)
	choose(2, "curve")
	check(select(2, exports.section(2)) == "curve", "follow: and it is a curve again")
	-- the far end on the other side of the track: the section cannot follow
	byKey.tpp_undo.onChangeFn(1)
	bx, by = beside(0.85, -4)
	click(bx, by)
	check(choose(2, "parallel") == false, "follow: not offered when the ends are on different sides")
	-- from far away the sides cannot be told apart: the waypoint docks onto the track instead
	byKey.tpp_clear.onChangeFn(1)
	local camera = api.gui.camera
	local height = camera.getHeightAboveTerrain
	camera.getHeightAboveTerrain = function() return 2000 end
	click(100, 7004)
	check(string.find(tip(), "beside", 1, true) == nil, "beside: not from far away (" .. tip() .. ")")
	camera.getHeightAboveTerrain = height
	-- Beside a street: its lanes make it 6 m wide, so a track beside it lies 3 + 2.5 + 1 = 6.5 m from
	-- its middle. Two waypoints there, and the section between them follows the street.
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[110] = { position = { x = 0, y = 7300, z = 103 } }
	world.nodes[111] = { position = { x = 200, y = 7300, z = 103 } }
	world.nodes[112] = { position = { x = 400, y = 7300, z = 103 } }
	local lanes = { { width = 1, offset = 0 }, { width = 2, offset = 0 }, { width = 2, offset = 0 }, { width = 1, offset = 0 } }
	world.edges[85] = { roadType = 0, type = 0, town = true, node0 = 110, node1 = 111, objects = {}, laneConfigs = lanes, tangent0 = { x = 200, y = 0, z = 0 }, tangent1 = { x = 200, y = 0, z = 0 } }
	world.edges[86] = { roadType = 0, type = 0, town = true, node0 = 111, node1 = 112, objects = {}, laneConfigs = lanes, tangent0 = { x = 200, y = 0, z = 0 }, tangent1 = { x = 200, y = 0, z = 0 } }
	world.joints = true
	-- rings beside the street, on both sides, show where a waypoint would hold on
	world.cursor = { x = 60, y = 7310, z = 103 }
	elapse(0.15)
	frame(); frame()
	local besides, onSide = 0, 0
	for _, h in ipairs((exports.hints())) do
		if h.beside then
			besides = besides + 1
			if near(math.abs(h.y - 7300), 6.5, 1e-6) and near(h.z, 103, 1e-6) then onSide = onSide + 1 end
		end
	end
	check(besides >= 6 and onSide == besides, "beside a street: rings on both sides of it, where a track would lie (" .. besides .. ", " .. onSide .. ")")
	click(50, 7305.5); click(350, 7308)
	check(string.find(tip(), "Waypoint 2: beside the existing street", 1, true) ~= nil, "beside a street: a waypoint holds on beside it (" .. tip() .. ")")
	check(select(2, exports.section(1)) == "parallel", "beside a street: the section between two such waypoints follows the street")
	byKey.tpp_build.onChangeFn(1)
	local sp12 = world.sent[#world.sent].cmd.proposal.streetProposal
	local worst2, level = 0, true
	for _, nd in ipairs(sp12.nodesToAdd) do
		worst2 = math.max(worst2, math.abs(nd.comp.position.y - 7306.5))
		if not near(nd.comp.position.z, 103, 1e-6) then level = false end
	end
	check(worst2 < 1e-6 and level and sp12.edgesToRemove == nil, "beside a street: the track is built 6.5 m from its middle, at its height, and the street stays (" .. worst2 .. ")")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- on the street itself, or far from it, nothing holds on
	byKey.tpp_clear.onChangeFn(1)
	click(50, 7301); click(150, 7312)
	check(string.find(tip(), "beside", 1, true) == nil, "beside a street: not on it and not far from it (" .. tip() .. ")")
	world.joints = nil
	world.edges[85], world.edges[86], world.nodes[110], world.nodes[111], world.nodes[112] = nil, nil, nil, nil, nil
	byKey.tpp_clear.onChangeFn(1)
	world.edges[80], world.edges[81], world.nodes[100], world.nodes[101], world.nodes[102] = nil, nil, nil, nil, nil
	world.eye = farEye
end

-- units: the signs and the text at the cursor are in the units the game is set to
do
	byKey.tpp_clear.onChangeFn(1)
	click(0, 5500); click(600, 5500)
	world.cursor = { x = 300, y = 5700, z = 100 }
	local function hint4()
		frame()
		local tooltip = parts(frame()).ActionTooltip
		return tooltip and tooltip.param.message.message or ""
	end
	local function drawn4() return #parts(frame()).EdgeRenderable.edges end
	check(string.find(hint4(), "600 m | steepest", 1, true) ~= nil and string.find(hint4(), "100 km/h", 1, true) ~= nil, "units: metric where the game says nothing else (" .. hint4() .. ")")
	local metric = drawn4()
	api.util = api.util or {}
	local before = api.util.formatSpeed
	api.util.formatSpeed = function(v) return tostring(math.floor(v * 2.23694 + 0.5)) .. " mph" end
	exports.actions.raise(0)
	check(string.find(hint4(), "1969 ft | steepest", 1, true) ~= nil and string.find(hint4(), "62 mph", 1, true) ~= nil, "units: feet and miles per hour when the game is set to them (" .. hint4() .. ")")
	check(drawn4() ~= metric, "units: the signs are written anew (" .. metric .. " / " .. drawn4() .. ")")
	api.util.formatSpeed = before
	byKey.tpp_clear.onChangeFn(1)
end
