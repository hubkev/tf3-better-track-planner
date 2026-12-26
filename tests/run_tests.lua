-- Tests of the mod against a stub of the game. MOD_ROOT is set by the runner.
local CONTENT = MOD_ROOT .. "/content"
local failures, checks = 0, 0
local function check(cond, what)
	checks = checks + 1
	if not cond then
		failures = failures + 1
		io.write("FAIL: " .. what .. "\n")
	end
end
local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-6) end

-- ------------------------------------------------------------ geometry
local geo = dofile(CONTENT .. "/better_track_planner/tp_geometry.lua")

do -- straight, flat
	local plan = geo.plan({ { x = 0, y = 0, z = 10 }, { x = 200, y = 0, z = 10 } }, { edgeLength = 40 })
	check(plan ~= nil and #plan.edges == 5 and #plan.nodes == 6, "straight: 5 edges of 40 m")
	check(near(plan.length, 200, 1e-6), "straight: length 200")
	check(near(plan.maxSlope, 0), "straight: flat")
	for _, e in ipairs(plan.edges) do
		check(near(e.length, 40, 1e-6) and near(e.t0.x, 40, 1e-6) and near(e.t0.y, 0) and near(e.t1.x, 40, 1e-6), "straight: tangent is direction times length")
		check(e.kind == "ground", "straight: ground")
	end
end

do -- two free waypoints at different heights: one even ramp
	local plan = geo.plan({ { x = 0, y = 0, z = 0 }, { x = 400, y = 0, z = 10 } }, { edgeLength = 40 })
	check(near(plan.maxSlope, 0.025, 1e-9), "ramp: even slope 2.5 %")
	check(near(plan.nodes[#plan.nodes].z, 10, 1e-9), "ramp: ends at the waypoint height")
end

do -- flyover profile: up, flat over the top, down; no overshoot
	local pts = { { x = 0, y = 0, z = 0, slope = 0, dir = { x = 1, y = 0 } }, { x = 400, y = 0, z = 8 }, { x = 500, y = 0, z = 8 }, { x = 900, y = 0, z = 0 } }
	local plan = geo.plan(pts, { edgeLength = 40, bridgeFrom = 4 }, function() return 0 end)
	local top = 0
	for _, n in ipairs(plan.nodes) do if n.z > top then top = n.z end end
	check(top <= 8 + 1e-9, "flyover: no overshoot above 8 m (" .. top .. ")")
	check(near(plan.nodes[1].slope, 0), "flyover: starts level")
	check(plan.bridgeLength > 100 and plan.bridgeLength < 700, "flyover: the raised part is a bridge (" .. plan.bridgeLength .. ")")
	check(plan.edges[1].kind == "ground", "flyover: starts on the ground")
	-- neighbouring edges agree at their shared node
	for i = 1, #plan.edges - 1 do
		local a, b = plan.edges[i], plan.edges[i + 1]
		local la, lb = a.length, b.length
		check(near(a.t1.x / la, b.t0.x / lb, 1e-9) and near(a.t1.y / la, b.t0.y / lb, 1e-9) and near(a.t1.z / la, b.t0.z / lb, 1e-9),
			"flyover: direction and slope are continuous at node " .. a.n1)
	end
	check(plan.maxSlope > 0.02 and plan.maxSlope < 0.04, "flyover: steepest slope plausible (" .. plan.maxSlope .. ")")
end

do -- curve: passes through the waypoints, directions continuous, positions on a smooth curve
	local pts = { { x = 0, y = 0, z = 0 }, { x = 200, y = 0, z = 0 }, { x = 300, y = 150, z = 0 }, { x = 300, y = 400, z = 0 } }
	local plan = geo.plan(pts, { edgeLength = 40 })
	local hit = 0
	for _, n in ipairs(plan.nodes) do
		if n.waypoint ~= nil then
			hit = hit + 1
			check(near(n.x, pts[n.waypoint].x, 1e-9) and near(n.y, pts[n.waypoint].y, 1e-9), "curve: node on waypoint " .. n.waypoint)
		end
		check(near(n.dx * n.dx + n.dy * n.dy, 1, 1e-9), "curve: unit direction")
	end
	check(hit == 4, "curve: every waypoint is a node")
	for _, e in ipairs(plan.edges) do
		local a, b = plan.nodes[e.n0], plan.nodes[e.n1]
		local chord = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
		check(e.length >= chord - 1e-6 and e.length < chord * 1.1, "curve: edge length close to its chord")
		check(e.length > 15 and e.length < 70, "curve: edge length near the target (" .. e.length .. ")")
		-- turn within one edge stays small
		local dot = a.dx * b.dx + a.dy * b.dy
		check(dot > 0.85, "curve: turn per edge below 32 degrees (dot " .. dot .. ")")
	end
end

do -- tunnel and helpers
	local plan = geo.plan({ { x = 0, y = 0, z = 0 }, { x = 400, y = 0, z = 0 } }, { edgeLength = 40, tunnelFrom = 6 },
		function(x) if x > 150 and x < 250 then return 20 end return 0 end)
	check(plan.tunnelLength > 60 and plan.tunnelLength < 200, "tunnel: under the hill (" .. plan.tunnelLength .. ")")
	check(geo.plan({ { x = 0, y = 0, z = 0 } }) == nil, "one waypoint: no plan")
	check(geo.plan({ { x = 0, y = 0, z = 0 }, { x = 0.2, y = 0, z = 0 } }) == nil, "two waypoints on one spot: no plan")
	check(geo.pick({ { x = 0, y = 0 }, { x = 50, y = 0 } }, 48, 1, 5) == 2, "pick: nearest waypoint")
	check(geo.pick({ { x = 0, y = 0 } }, 48, 1, 5) == nil, "pick: none in reach")
	check(geo.spanNear(plan, { { x = 0, y = 0 }, { x = 400, y = 0 } }, 120, 3, 5) == 1, "spanNear: on the curve")
	check(geo.spanNear(plan, { { x = 0, y = 0 }, { x = 400, y = 0 } }, 120, 30, 5) == nil, "spanNear: off the curve")
	check(geo.slopeClass(0.01, 0.025) == "green" and geo.slopeClass(0.02, 0.025) == "yellow" and geo.slopeClass(0.03, 0.025) == "red", "slope classes")
end

do -- a marked bridge rises over what it crosses, a marked tunnel dives under it
	local pts = { { x = 0, y = 0, z = 0, auto = true }, { x = 300, y = 40, z = 0, auto = true }, { x = 600, y = 0, z = 0, auto = true } }
	local track = { p0 = { x = 300, y = -100, z = 2 }, t0 = { x = 0, y = 200, z = 0 }, p1 = { x = 300, y = 100, z = 2 }, t1 = { x = 0, y = 200, z = 0 } }
	local asked
	local function curves(polyline, kind)
		asked = kind
		return { track }
	end
	local plan = geo.plan(pts, { edgeLength = 40, sections = { { from = 1, to = 3, kind = "bridge" } }, curves = curves }, function() return 0 end)
	check(asked == "bridge" and #plan.crossings == 1 and near(plan.crossings[1].x, 300, 1e-6) and near(plan.crossings[1].need, 10, 1e-9), "section: one crossing, 8 m above the track")
	local top, atCrossing = 0, nil
	for _, nd in ipairs(plan.nodes) do
		if nd.z > top then top = nd.z end
		if math.abs(nd.x - 300) < 25 and (atCrossing == nil or math.abs(nd.x - 300) < math.abs(atCrossing.x - 300)) then atCrossing = nd end
	end
	check(near(top, 10, 1e-3), "section: the bridge tops out at the needed height (" .. top .. ")")
	check(atCrossing ~= nil and near(atCrossing.z, 10, 0.05), "section: level over the crossing, the waypoint on the ground between gives no height")
	check(near(plan.nodes[1].z, 10, 1e-9) and near(plan.nodes[#plan.nodes].z, 10, 1e-9) and near(plan.maxSlope, 0, 1e-9), "section: its end waypoints are on its level, the bridge is level")
	local ramp = geo.plan({ { x = -300, y = 0, z = 0, auto = true }, pts[1], pts[2], pts[3], { x = 900, y = 0, z = 0, auto = true } },
		{ edgeLength = 40, sections = { { from = 2, to = 4, kind = "bridge" } }, curves = curves }, function() return 0 end)
	local wp = {}
	for _, nd in ipairs(ramp.nodes) do if nd.waypoint then wp[nd.waypoint] = nd end end
	check(near(wp[1].z, 0) and near(wp[2].z, 10, 1e-9) and near(wp[4].z, 10, 1e-9) and near(wp[5].z, 0), "section: the ramps are outside, between the ends and their neighbours")
	check(near(wp[2].slope, 0, 1e-9) and ramp.edges[1].kind == "ground", "section: the track is level where the bridge starts")
	for _, e in ipairs(plan.edges) do check(e.kind == "bridge", "section: every edge is a bridge") end
	check(near(plan.bridgeLength, plan.length, 1e-6), "section: bridge length is the section")
	local under = geo.plan(pts, { edgeLength = 40, sections = { { from = 1, to = 3, kind = "tunnel" } }, curves = curves }, function() return 0 end)
	local low = 0
	for _, nd in ipairs(under.nodes) do if nd.z < low then low = nd.z end end
	check(near(low, -8, 1e-3) and under.edges[3].kind == "tunnel", "section: the tunnel passes 10 m below the track (" .. low .. ")")
	local shallow = geo.plan(pts, { edgeLength = 40, tunnelFrom = 9, sections = { { from = 1, to = 3, kind = "tunnel" } }, curves = curves }, function() return 0 end)
	local tunnels = 0
	for _, e in ipairs(shallow.edges) do if e.kind == "tunnel" then tunnels = tunnels + 1 end end
	check(tunnels == 0 and shallow.tunnelLength == 0, "section: a marked tunnel with less than 9 m of ground above it is a cutting (" .. tunnels .. ")")
	local fixed = geo.plan({ { x = 0, y = 0, z = 0 }, { x = 300, y = 40, z = 20 }, { x = 600, y = 0, z = 0 } }, { edgeLength = 40, sections = { { from = 1, to = 3, kind = "bridge" } }, curves = curves }, function() return 0 end)
	top = 0
	for _, nd in ipairs(fixed.nodes) do if nd.z > top then top = nd.z end end
	check(near(top, 20, 1e-6), "section: a waypoint with a fixed height keeps it")
	local half = geo.plan(pts, { edgeLength = 40, sections = { { from = 2, to = 3, kind = "bridge" } }, curves = function() return {} end }, function() return 0 end)
	check(half.edges[1].kind == "ground" and half.edges[#half.edges].kind == "bridge", "section: only between its two waypoints")
end

do -- docked end: forced direction is kept, the free end makes an arc
	local plan = geo.plan({ { x = 0, y = 0, z = 5, dir = { x = 1, y = 0 }, slope = 0 }, { x = 100, y = 100, z = 5 } }, { edgeLength = 40 })
	check(near(plan.nodes[1].dx, 1) and near(plan.nodes[1].dy, 0), "docked: leaves along the given direction")
	local last = plan.nodes[#plan.nodes]
	check(near(last.dx, 0, 1e-9) and near(last.dy, 1, 1e-9), "docked: arrives at a right angle, as a quarter circle does")
end

-- ------------------------------------------------------------ tool script against a stub of the game
local created = {}
setmetatable(_G, { __newindex = function(t, k, v) created[#created + 1] = k; rawset(t, k, v) end })

local function ctor(fields)
	return { new = function(a, b, c, d)
		local o = {}
		if fields then for i, f in ipairs(fields) do o[f] = ({ a, b, c, d })[i] end end
		return o
	end }
end

-- straight sections: the span after a waypoint with `straight` is a straight line, its neighbours bend
do
	local function pts3(s1, s2, x3, y3)
		return { { x = 0, y = 0, z = 0, straight = s1 }, { x = 400, y = 0, z = 0, straight = s2 }, { x = x3 or 800, y = y3 or 300, z = 0 } }
	end
	local curved = geo.plan(pts3(), { edgeLength = 40 })
	local off = 0
	for _, e in ipairs(curved.edges) do
		if e.span == 1 then off = math.max(off, math.abs(curved.nodes[e.n1].y)) end
	end
	check(off > 1, "straight: without it the first span bends (" .. off .. ")")
	local plan = geo.plan(pts3(true), { edgeLength = 40 })
	off = 0
	local bend = math.huge
	for _, e in ipairs(plan.edges) do
		if e.span == 1 then
			off = math.max(off, math.abs(plan.nodes[e.n0].y), math.abs(plan.nodes[e.n1].y), math.abs(e.t0.y), math.abs(e.t1.y))
			check(e.radius > 1e5, "straight: an edge of the straight span has no curve")
		else
			bend = math.min(bend, e.radius)
		end
	end
	check(off < 1e-6 and #plan.kinks == 0, "straight: every node and tangent of the span is on the line (" .. off .. ")")
	check(bend < curved.minRadius, "straight: the next span takes the whole bend and is tighter (" .. bend .. " < " .. curved.minRadius .. ")")
	check(plan.length > 400 + 500 and plan.length < 400 + 560, "straight: 400 m straight and an arc of a little over 500 m (" .. plan.length .. ")")
	local both = geo.plan(pts3(true, true), { edgeLength = 40 })
	check(#both.kinks == 1 and both.kinks[1] == 2, "straight: two straight spans at an angle are reported at their waypoint")
	local line = geo.plan(pts3(true, true, 800, 0), { edgeLength = 40 })
	check(#line.kinks == 0 and line.minRadius > 1e5, "straight: two straight spans in one line are fine")
	-- a direction given at the first waypoint (a dock) goes before the straight line
	local docked = pts3(true)
	docked[1].dir = { x = 0, y = 1 }
	local fromDock = geo.plan(docked, { edgeLength = 40 })
	check(math.abs(fromDock.edges[1].t0.x) < 1e-6 and fromDock.edges[1].t0.y > 0, "straight: a docked end keeps the direction of its track")
end

local world = { eye = { x = 0, y = -1500, z = 1500 }, cursor = nil, nodes = {}, edges = {}, sent = {}, events = {}, steps = {}, year = 1950 }
local T = { Pressed = 1, Released = 2, Clicked = 3, Moved = 4, PressedOutside = 5 }
local function terrain(v) if v.x > 380 and v.x < 520 then return 100 end return 100 end

rawset(_G, "api", {
	type = {
		Vec2f = ctor({ "x", "y" }), Vec3f = ctor({ "x", "y", "z" }), Vec4f = ctor({ "x", "y", "z", "w" }),
		EdgeGeometry = { new = function() return {} end, Straight = ctor(), Arc = ctor() },
		NodeAndEntity = { new = function() return { comp = {} } end },
		SegmentAndEntity = { new = function() return { comp = {}, playerOwned = {} } end },
		SimpleProposal = { new = function() return { streetProposal = {} } end },
		LayerConfig = { new = function() return {} end, TerrainContours = { new = function() return {} end, Contour = { new = function() return {} end } } },
		Context = ctor(), PlayerOwned = ctor(),
		LaneConnection = { new = function() return {} end },
		BaseNodeConfig = { new = function() return { laneConnections = {}, crosswalks = {}, trafficLightConfig = { states = {}, trafficLightType = -1 } } end },
		TrafficLightState = { new = function() return {} end },
		BaseNodeLaneConnectionAndEntity = { new = function() return {} end },
		ComponentType = { BASE_NODE = "BASE_NODE", BASE_EDGE = "BASE_EDGE", BASE_EDGE_STREET = "BASE_EDGE_STREET", PLAYER_OWNED = "PLAYER_OWNED", BASE_NODE_CONFIG = "BASE_NODE_CONFIG", EDGE_OBJECT = "EDGE_OBJECT", SIGNAL_LIST = "SIGNAL_LIST" },
		Signal = { Type = { SIGNAL = 0, ONE_WAY_SIGNAL = 1, WAYPOINT = 2 } },
		enum = {
			Carrier = { ROAD = 0, RAIL = 1 },
			EdgeObjectType = { STOP_LEFT = 0, STOP_RIGHT = 1, SIGNAL = 2 },
			RoadType = { STREET = 0, TRACK = 1 }, BaseEdgeType = { NORMAL = 0, BRIDGE = 1, TUNNEL = 2 },
			ScriptParamType = { Button = "Button", Slider = "Slider", ComboBox = "ComboBox" },
			ScriptParamLocation = { Toolbar = "Toolbar" },
		},
	},
	engine = {
		config = { getModParams = function() return { better_track_planner = { btp_log = world.logSetting or 2 } } end },
		terrain = { getHeightAt = terrain },
		entityExists = function(id) return world.nodes[id] ~= nil or world.edges[id] ~= nil or (world.shells ~= nil and world.shells[id] ~= nil) end,
		getComponent = function(id, kind)
			-- the game comes down when it is asked for a part of a thing that is gone: counted here
			if (kind == "BASE_NODE" and world.nodes[id] == nil) or (kind == "BASE_EDGE" and world.edges[id] == nil) then
				world.deadReads = (world.deadReads or 0) + 1
			end
			if kind == "BASE_NODE" then return world.nodes[id] end
			if kind == "EDGE_OBJECT" then return world.objects and world.objects[id] and world.objects[id].object end
			if kind == "SIGNAL_LIST" then return world.objects and world.objects[id] and world.objects[id].list end
			if kind == "BASE_NODE_CONFIG" then
				-- as the game hands it out: it can be read, and not written to
				local c = world.configs and world.configs[id]
				if c == nil then return nil end
				return setmetatable({}, { __index = c, __newindex = function(_, k) error("cannot write to read only member '" .. tostring(k) .. "'") end })
			end
			if kind == "PLAYER_OWNED" then return world.edges[id] and not world.edges[id].town and { player = 9 } or nil end
			if kind == "BASE_EDGE_STREET" then return world.edges[id] and world.edges[id].roadType == 0 and { tramTrackType = 3 } or nil end
			local e = world.edges[id]
			if e == nil then return nil end
			local copy = {}
			for k, v in pairs(e) do copy[k] = v end
			return copy
		end,
		system = { streetSystem = { getNodeSegments = function(node)
			local out = {}
			if world.joints then
				for id, e in pairs(world.edges) do
					if e.node0 == node or e.node1 == node then out[#out + 1] = id end
				end
				table.sort(out)
			end
			return out
		end, getNodeTrackSegments = function(node)
			local out = {}
			for id, e in pairs(world.edges) do
				if e.node0 == node or e.node1 == node then out[#out + 1] = id end
			end
			return out
		end } },
		util = {
			proposal = { makeProposalData = function(proposal, context)
				world.checked = (world.checked or 0) + 1
				return world.verdict ~= nil and world.verdict(proposal, context) or { errorState = { messages = {} } }
			end },
			getYear = function() return world.year end,
			getPlayer = function() return 7 end,
			octree = { findEntitiesInCircle = function(c, r, kind)
				local out = {}
				if kind == "BASE_NODE" then
					for id, n in pairs(world.nodes) do
						if math.sqrt((n.position.x - c.x) ^ 2 + (n.position.y - c.y) ^ 2) <= r then out[#out + 1] = id end
					end
				else
					for id in pairs(world.edges) do out[#out + 1] = id end
				end
				return out
			end },
		},
	},
	res = {
		streetTemplateRep = {
			find = function(name)
				if name == "::/infrastructure/track/standard/standard.street_template" then return 1 end
				if name == "::/infrastructure/track/standard/standard_catenary.street_template" then return 2 end
				if name == "::/infrastructure/track/simple/simple.street_template" then return 3 end
				return -1
			end,
			get = function(id)
				return { streetStyle = "style" .. id, laneConfigs = { { speed = 100 / 3.6 } }, trackDistance = 5, minCurveRadius = 40,
					availability = { yearFrom = id == 2 and 1930 or 0, yearTo = 0 } }
			end,
		},
		bridgeTypeRep = { kind = "bridge", get = function(id) return { speedLimit = id == 1 and 90 / 3.6 or 60 / 3.6 } end },
		tunnelTypeRep = { kind = "tunnel" },
	},
	cmd = {
		makeWorldBuildProposalCmd = function(proposal, context, ignoreErrors, playerInitiated)
			return { proposal = proposal, context = context, ignoreErrors = ignoreErrors, playerInitiated = playerInitiated }
		end,
		sendCommand = function(cmd, callback) world.sent[#world.sent + 1] = { cmd = cmd, callback = callback } end,
	},
	gui = {
		-- the game's layer colours: two contour lines, every 5 m thin and every 25 m thick
		genericRep = {
			find = function(name) return name == "::/gui/layers/layer_colors.gres" and 3 or -1 end,
			get = function() return { data = { Terrain = {
				Contours = { { color = { x = 0.1, y = 0.1, z = 0.1, w = 0.5 }, level = 5, thickness = 1, fadeDistance = 900 }, { color = { x = 0.1, y = 0.1, z = 0.1, w = 0.8 }, level = 25, thickness = 2, fadeDistance = 3000 } },
				ContoursImperial = { { color = { x = 0.1, y = 0.1, z = 0.1, w = 0.5 }, level = 20, thickness = 1, fadeDistance = 900 } },
			} } } end,
		},
		mouse = {
			Event = { Type = T },
			hasTerrainPosition = function() return world.cursor ~= nil end,
			getTerrainPosition = function() return world.cursor end,
		},
		camera = {
			getHeightAboveTerrain = function() return 300 end,
			-- seen from the south, from well above
			getEye = function() return world.eye end,
			getCameraData = function()
				local look = (rawget(_G, "SCENE") and SCENE.look) or world.look
				if look == nil then error("no camera data in this stub") end
				return { look.x, look.y, 0, 0, 0 }
			end,
		},
		fireReactEvent = function(name, payload)
			for _, h in ipairs(world.events[name] or {}) do h(name, payload) end
		end,
	},
})

-- react: hooks are kept per instance, in call order
local instance
local function hook(make)
	instance.at = instance.at + 1
	if instance.hooks[instance.at] == nil then instance.hooks[instance.at] = make() end
	return instance.hooks[instance.at]
end
local reactStub = {
	RegisterRecipe = function(name, fn) return fn end,
	useState = function(v)
		return hook(function()
			local s = { v = v }
			function s:old() return self.v end
			function s:set(x) self.v = x end
			return s
		end)
	end,
	useRef = function(v)
		return hook(function()
			local r = { v = v }
			function r:get() return self.v end
			function r:set(x) self.v = x end
			return r
		end)
	end,
	onEvent = function(name, fn)
		if instance.rendered then return end
		world.events[name] = world.events[name] or {}
		table.insert(world.events[name], fn)
	end,
	onStep = function(fn) if not instance.rendered then world.steps[#world.steps + 1] = fn end end,
	onMount = function(fn) instance.mount = fn end,
	onUnmount = function(fn) instance.unmount = fn end,
}
local function widget(kind) return function(p) p.widget = kind return p end end
local builtinStub = {
	Selector = widget("Selector"), EdgeRenderable = widget("EdgeRenderable"), ActionTooltip = widget("ActionTooltip"),
	ActionDescriptor = widget("ActionDescriptor"), ProposalViewer = widget("ProposalViewer"), LayerConfig = widget("LayerConfig"), BoxLayout = widget("BoxLayout"), TextView = widget("TextView"),
	type = { Orientation = { Horizontal = "H" }, EdgeRenderable = { Edge = { new = function(g) return { geometry = g } end } } },
}
rawset(_G, "ug_require", function(path)
	if path == "::/gui/main/react.lua" then return reactStub end
	if path == "::/gui/main/builtin.lua" then return builtinStub end
	if path == "::/gui/construction/construction_react_util.tl" then return { SimpleTooltipRecipe = function() end } end
	if path == "better_track_planner::/better_track_planner/tp_geometry.lua" then return geo end
	if path == "better_track_planner::/better_track_planner/tp_glyphs.lua" then return dofile(CONTENT .. "/better_track_planner/tp_glyphs.lua") end
	local module = string.match(path, "^better_track_planner::/better_track_planner/(btp_[%w_]+%.lua)$")
	if module ~= nil then return dofile(CONTENT .. "/better_track_planner/" .. module) end
	if path == "::/gui/main/menu_category_util.tl" then
		return {
			createNoObject = function(kind) return { id = -1, name = "No " .. kind, speedLimit = 0 } end,
			getAvailableObjectsSorted = function(rep, year)
				if rep.kind == "tunnel" then return { { id = 3, name = "tunnel", speedLimit = 30, carriers = { 1 } } } end
				return {
					{ id = 0, name = "trestle", speedLimit = 16, carriers = { 1 }, isAutoSelectable = true },
					{ id = 1, name = "stone", speedLimit = 25, carriers = { 1 }, isAutoSelectable = true },
					{ id = 2, name = "road only", speedLimit = 99, carriers = { 0 }, isAutoSelectable = true },
				}
			end,
		}
	end
	error("unknown module " .. path)
end)
rawset(_G, "_", function(s) return s end)
local printed = {}
local realPrint = print
rawset(_G, "print", function(...) printed[#printed + 1] = table.concat({ ... }, " ") end)

local chunkResult = dofile(CONTENT .. "/better_track_planner/better_track_planner.script.lua")
check(type(data) == "function", "script: defines data()")
local exports = data()
-- The checks move the cursor frame by frame and look at once: no holding back, except where that is checked.
exports.pace(false)
-- The lead to the cursor is switched off for the checks written before it; its own are at the end.
exports.lead(false)
check(exports == chunkResult and type(exports.getDefinition) == "function", "script: data() and the file return the same table with getDefinition")
check(#created == 1 and created[1] == "data", "script: the only new global is data (" .. table.concat(created, ",") .. ")")

local res = dofile(CONTENT .. "/better_track_planner/better_track_planner.res.lua")
local resData = data()
rawset(_G, "data", nil)
check(resData.type == "construction_tool" and resData.data.getDefinitionFn.fileName == "better_track_planner::/better_track_planner/better_track_planner.script@getDefinition", "res: names the script function")

local def = exports.getDefinition("better_track_planner::/better_track_planner/better_track_planner.res")
check(def.action == "ACTION_CUSTOM" and type(def.customAction.recipe) == "function", "definition: custom action with the recipe")
check(def.menuCategory.categories[1].category == "rail_tools", "definition: in the rail tools")
local byKey = {}
for _, p in ipairs(def.params) do
	byKey[p.key] = p
	if p.getFilterObjectsFn == nil then
		check(p.defaultIndex >= 1 and p.defaultIndex <= #p.values, "param " .. p.key .. ": default inside its values")
	end
	check(p.location == "Toolbar" and p.checkEnabledFn() == "Enabled", "param " .. p.key .. ": toolbar, enabled")
end
-- The toolbar holds settings only: heights, building and dropping are done at the path.
for _, key in ipairs({ "tpp_raise", "tpp_lower", "tpp_ground", "tpp_build", "tpp_undo", "tpp_clear", "tpp_mark_bridge", "tpp_mark_tunnel" }) do
	check(byKey[key] == nil, "toolbar: no button " .. key)
end
-- The tests reach those actions without the mouse, under their old names.
byKey.tpp_raise = { onChangeFn = function() exports.actions.raise(1) end }
byKey.tpp_lower = { onChangeFn = function() exports.actions.raise(-1) end }
byKey.tpp_ground = { onChangeFn = function() exports.actions.ground() end }
byKey.tpp_build = { onChangeFn = function() exports.actions.build() end }
byKey.tpp_undo = { onChangeFn = function() exports.actions.undo() end }
byKey.tpp_clear = { onChangeFn = function() exports.actions.clear() end }
do
	local objects, best = byKey.tpp_bridge.getFilterObjectsFn()
	check(#objects == 3 and objects[1].id == -1 and objects[2].name == "trestle" and objects[3].name == "stone", "bridge choice: none, then the rail bridges of the year")
	check(objects[best].name == "stone", "bridge choice: the fastest bridge is the default")
	objects, best = byKey.tpp_tunnel.getFilterObjectsFn()
	check(#objects == 2 and objects[best].id == 3, "tunnel choice: none and the tunnel")
end

-- mount two instances of the recipe, as the menu may
local actionFn, aborted
local param = {
	isActive = true,
	setActionFn = function(fn) actionFn = fn end,
	getCurrentParams = function() return { tpp_track = 2, tpp_catenary = 2, tpp_slope = 250, tpp_bridge_from = 3, tpp_bridge = 1, tpp_tunnel = 3, tpp_preview = 1 } end,
	-- in the game "abort" closes nothing: the tool is closed by emptying the tool stack
	abort = function() end,
	gameCtx = { toolStack = { get = function() return { getApi = function() return {
		clear = function() aborted = true end,
	} end } end } },
}
local instances = { { hooks = {}, at = 0 }, { hooks = {}, at = 0 } }
local function render(i)
	instance = instances[i]
	instance.at = 0
	local out = def.customAction.recipe(param)
	instance.rendered = true
	return out
end
render(1); render(2)
local function frame()
	for _, s in ipairs(world.steps) do s() end
	render(1); render(2)
	instance = instances[1]
	instance.at = 100
	local d = actionFn()
	return d
end
-- The state of the path in words, after the frame given.
local function details(_frame)
	return exports.detailText()
end
local function parts(d)
	local out = {}
	for _, c in ipairs(d.children) do out[c.widget] = c end
	return out
end
local d = frame()
instances[1].mount()
check(d.widget == "ActionDescriptor" and parts(d).Selector ~= nil, "layer: descriptor with a selector")
check(parts(d).EdgeRenderable == nil, "layer: nothing drawn without waypoints")
check(string.find(details(d), "Click", 1, true) ~= nil, "layer: hint in the tooltip")

local function mouse(kind, button, x, y)
	return parts(frame()).Selector.onProcessMouseEvent({ type = kind, button = button, x = x or 0, y = y or 0 })
end
-- The ground under the cursor (height 100) when the mouse points at a place in the world.
local function aim(x, y, z)
	local e = world.eye
	local k = (100 - e.z) / (z - e.z)
	return { x = e.x + (x - e.x) * k, y = e.y + (y - e.y) * k, z = 100 }
end
local function click(x, y)
	world.cursor = { x = x, y = y, z = 100 }
	check(mouse(T.Pressed, 0) == true, "mouse: press is consumed")
	check(mouse(T.Released, 0) == true, "mouse: release is consumed")
end
-- The buttons of a section open a menu under the cursor. choose() goes to the button of section i,
-- then to the choice in the menu, and clicks it; false when the menu does not offer the choice.
local KINDS = { ground = true, bridge = true, tunnel = true }
local function hover(i, what)
	exports.closeMenu()
	frame()
	local c = exports.spanControls()[what .. i]
	world.cursor = aim(c.x, c.y, c.z)
	frame()
	-- the menu opens on a click, not under the passing cursor
	if next(exports.menuControls()) ~= nil then error("menu open without a click") end
	mouse(T.Pressed, 0); mouse(T.Released, 0)
	frame(); frame()
end
local function choose(i, name)
	hover(i, KINDS[name] and "span" or "shape")
	local place = exports.menuControls()["pick:" .. name]
	if place == nil then return false end
	world.cursor = aim(place.x, place.y, place.z)
	frame()
	mouse(T.Pressed, 0); mouse(T.Released, 0)
	frame()
	return true
end

-- an existing track that ends at (0, 0), running east
world.nodes[50] = { position = { x = 0, y = 0, z = 100 } }
world.nodes[49] = { position = { x = -100, y = 0, z = 100 } }
world.edges[60] = { roadType = 1, node0 = 49, node1 = 50, objects = {}, tangent0 = { x = 100, y = 0, z = 0 }, tangent1 = { x = 100, y = 0, z = 0 } }

-- dock hints: the track node near the cursor gets a ring before any waypoint is set
world.cursor = { x = 4, y = 3, z = 100 }
local t1 = os.clock()
while os.clock() - t1 < 0.15 do end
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
byKey.tpp_track.onChangeFn(3)
check(string.find(details(frame()), "Built as Standard track", 1, true) ~= nil, "track type: the tooltip names the type that the year allows")
byKey.tpp_track.onChangeFn(2)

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

-- height at the waypoint: the handle above the selected waypoint is dragged up
byKey.tpp_clear.onChangeFn(1)
world.edges[61].objects = {}
local function tip() return details(frame()) end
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
local function hint()
	frame()
	local tooltip = parts(frame()).ActionTooltip
	return tooltip and tooltip.param.message.message or ""
end
local function drawn() return #parts(frame()).EdgeRenderable.edges end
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
	local t0 = os.clock()
	while os.clock() - t0 < 0.07 do end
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
	local tw = os.clock()
	while os.clock() - tw < 0.15 do end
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

-- a level crossing: a section on the ground that crosses a street gets a node on the street, at the
-- street's height, and the street is laid again in two parts that meet there
do
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[90] = { position = { x = 300, y = 4900, z = 102 } }
	world.nodes[91] = { position = { x = 300, y = 5100, z = 102 } }
	world.edges[70] = { roadType = 0, type = 0, town = true, node0 = 90, node1 = 91, objects = {}, tangent0 = { x = 0, y = 200, z = 0 }, tangent1 = { x = 0, y = 200, z = 0 } }
	-- switched off, the street is left alone
	exports.levelCrossings(false)
	click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings", 1, true) == nil, "level crossing: none while switched off (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	check(#(world.sent[#world.sent].cmd.proposal.streetProposal.edgesToRemove or {}) == 0, "level crossing: switched off, the street is not touched")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	exports.levelCrossings(true)
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "level crossing: found where the ground section crosses the street (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	local sp5 = world.sent[#world.sent].cmd.proposal.streetProposal
	check(#(sp5.edgesToRemove or {}) == 1 and sp5.edgesToRemove[1] == 70, "level crossing: the street is taken out")
	local shared
	for _, nd in ipairs(sp5.nodesToAdd) do
		local q = nd.comp.position
		if near(q.x, 300, 1e-6) and near(q.y, 5000, 1e-6) then shared = nd end
	end
	check(shared ~= nil and near(shared.comp.position.z, 102, 1e-6), "level crossing: a node on the street, at the street's height")
	local streets, tracks, owned, lanes = 0, 0, 0, 0
	for _, e in ipairs(sp5.edgesToAdd) do
		local touches = shared ~= nil and (e.comp.node0 == shared.entity or e.comp.node1 == shared.entity)
		if e.type == 0 then
			if touches then streets = streets + 1 end
			if e.playerOwned ~= nil and e.playerOwned.player ~= nil then owned = owned + 1 end
			if e.streetEdge ~= nil and e.streetEdge.tramTrackType == 3 then lanes = lanes + 1 end
		elseif touches then
			tracks = tracks + 1
		end
	end
	check(streets == 2 and tracks == 2, "level crossing: two parts of the street and two track edges meet at the node (" .. streets .. ", " .. tracks .. ")")
	check(owned == 0 and lanes == 2, "level crossing: the street keeps its lanes and gets no owner (" .. owned .. ", " .. lanes .. ")")
	check(#sp5.edgesToAdd == 16 + 2, "level crossing: eight track edges on each side (" .. #sp5.edgesToAdd .. ")")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	check(sp5.nodeConfigsToRemove == nil and sp5.nodeConfigsToAdd == nil, "level crossing: no junction settings touched where the street's ends have none")
	-- A junction at the street's far end has settings that name the street (edge 70) and another
	-- edge (71). The game closes on a proposal that takes out an edge such settings still name: they
	-- go out with the street and come back naming the part of the street that ends there.
	world.configs = { [91] = {
		laneConnections = { { segment0 = 70, lane0 = 1, segment1 = 71, lane1 = 0, withRoad = true, withTram = false }, { segment0 = 71, lane0 = 2, segment1 = 70, lane1 = 3, withRoad = true, withTram = true } },
		crosswalks = { 70, 71 }, doubleSlipSwitch = false, trafficLightPreference = 2, userModifiedTrafficLightStates = true,
		trafficLightConfig = { trafficLightType = 4, states = { { lockedLanes = { 1, 3 }, duration = 20, minDuration = 5, canSkip = true } } },
	} }
	byKey.tpp_build.onChangeFn(1)
	local sp6 = world.sent[#world.sent].cmd.proposal.streetProposal
	local farPart
	for _, e in ipairs(sp6.edgesToAdd) do
		if e.type == 0 and e.comp.node1 == 91 then farPart = e.entity end
	end
	local out, back = sp6.nodeConfigsToRemove or {}, sp6.nodeConfigsToAdd or {}
	check(#out == 1 and out[1] == 91, "junction: the settings at the street's end go out with the street")
	local c = back[1] and back[1].comp
	check(#back == 1 and back[1].entity == 91 and farPart ~= nil and farPart < 0, "junction: and come back at the same node")
	check(c ~= nil and c.laneConnections[1].segment0 == farPart and c.laneConnections[1].segment1 == 71 and c.laneConnections[2].segment0 == 71 and c.laneConnections[2].segment1 == farPart,
		"junction: its turns name the part of the street that ends there, the other edges as before")
	check(c ~= nil and c.laneConnections[1].lane0 == 1 and c.laneConnections[2].lane1 == 3 and c.laneConnections[2].withTram == true and c.laneConnections[1].withTram == false, "junction: lanes and tram stay")
	check(c ~= nil and c.crosswalks[1] == farPart and c.crosswalks[2] == 71, "junction: so do its crosswalks")
	check(c ~= nil and c.trafficLightPreference == 2 and c.trafficLightConfig.trafficLightType == 4 and c.userModifiedTrafficLightStates == true and c.doubleSlipSwitch == false
		and #c.trafficLightConfig.states == 1 and c.trafficLightConfig.states[1].lockedLanes[2] == 3 and c.trafficLightConfig.states[1].duration == 20
		and c.trafficLightConfig.states[1].minDuration == 5 and c.trafficLightConfig.states[1].canSkip == true, "junction: lights and phases are taken over as they are")
	check(world.configs[91].laneConnections[1].segment0 == 70, "junction: the game's own record is not written to")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- the preview takes the settings out and puts nothing in
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	local shown = parts(frame()).ProposalViewer.simpleProposal.streetProposal
	check(#(shown.nodeConfigsToRemove or {}) == 1 and shown.nodeConfigsToAdd == nil and #(shown.edgesToRemove or {}) == 1, "junction: the preview only takes the settings out" .. " (" .. #(shown.nodeConfigsToRemove or {}) .. "," .. tostring(shown.nodeConfigsToAdd) .. "," .. #(shown.edgesToRemove or {}) .. ")")
	world.configs = nil
	-- another track on the ground is crossed the same way: a node on it, the track in two parts
	world.edges[70].roadType = 1
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "track crossing: found where the section crosses a track on the ground (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	local sp7 = world.sent[#world.sent].cmd.proposal.streetProposal
	local arms = 0
	local meet
	for _, nd in ipairs(sp7.nodesToAdd) do
		local q = nd.comp.position
		if near(q.x, 300, 1e-6) and near(q.y, 5000, 1e-6) then meet = nd.entity end
	end
	for _, e in ipairs(sp7.edgesToAdd) do
		if e.type == 1 and (e.comp.node0 == meet or e.comp.node1 == meet) then arms = arms + 1 end
	end
	check(meet ~= nil and arms == 4 and #(sp7.edgesToRemove or {}) == 1, "track crossing: four track edges meet at one node, the old track is laid again in two parts (" .. arms .. ")")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- Only a track is laid again in parts: the graph is not tidied. But where the game refuses the
	-- path so and takes it tidied, it is built tidied.
	check(world.sent[#world.sent].cmd.context.cleanupStreetGraph == nil, "track crossing: the graph is left alone")
	world.cursor = { x = 300, y = 4700, z = 100 }
	frame()
	world.verdict = function(_, context)
		return { costs = 5, errorState = { messages = context.cleanupStreetGraph and {} or { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } }
	end
	parts(frame()).ProposalViewer.onCreateProposalData({ costs = 1, errorState = { messages = { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } })
	frame()
	check(string.find(hint(), "Cannot be built", 1, true) == nil, "track crossing: refused as it is and accepted tidied counts as accepted (" .. hint() .. ")")
	byKey.tpp_build.onChangeFn(1)
	check(world.sent[#world.sent].cmd.context.cleanupStreetGraph == true, "track crossing: and is then built tidied")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	world.verdict = nil
	-- a line of two tracks, 5 m apart: a crossing with each of them
	world.nodes[92] = { position = { x = 305, y = 4900, z = 102 } }
	world.nodes[93] = { position = { x = 305, y = 5100, z = 102 } }
	world.edges[71] = { roadType = 1, type = 0, node0 = 92, node1 = 93, objects = {}, tangent0 = { x = 0, y = 200, z = 0 }, tangent1 = { x = 0, y = 200, z = 0 } }
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 2", 1, true) ~= nil, "track crossing: both tracks of a double line (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	local sp8 = world.sent[#world.sent].cmd.proposal.streetProposal
	local meets, shortest = {}, math.huge
	for _, nd in ipairs(sp8.nodesToAdd) do
		local q = nd.comp.position
		if near(q.y, 5000, 1e-6) and (near(q.x, 300, 1e-6) or near(q.x, 305, 1e-6)) then meets[nd.entity] = 0 end
	end
	for _, e in ipairs(sp8.edgesToAdd) do
		for _, nd in ipairs({ e.comp.node0, e.comp.node1 }) do
			if meets[nd] ~= nil then meets[nd] = meets[nd] + 1 end
		end
		if meets[e.comp.node0] ~= nil and meets[e.comp.node1] ~= nil then shortest = geo.edgeLength(e.comp.position0, e.comp.tangent0, e.comp.position1, e.comp.tangent1) end
	end
	local full = 0
	for _, count in pairs(meets) do if count == 4 then full = full + 1 end end
	check(full == 2 and #(sp8.edgesToRemove or {}) == 2, "track crossing: a node of four track edges on each track of the line (" .. full .. ")")
	check(near(shortest, 5, 0.01), "track crossing: one edge of 5 m joins the two nodes (" .. tostring(shortest) .. ")")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- Signals on the second track, one before and one after the crossing: the track is still laid
	-- again in two parts, and each signal goes with the part it stands on, under its own id. The
	-- first is placed by where it stands in the world, the second by its place along the edge.
	local function transf(x, y, z)
		local t = {}
		for k = 1, 16 do t[k] = 0 end
		t[13], t[14], t[15] = x, y, z
		return t
	end
	world.objects = {
		[500] = { object = { param = 0.9, transf = transf(307, 4950, 102) }, list = { signals = { { type = 0 } } } },
		[501] = { object = { param = 0.9 }, list = { signals = { { type = 1 } } } },
	}
	world.edges[71].objects = { { 500, 2 }, { 501, 2 } }
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 2", 1, true) ~= nil, "signals: a track with signals on it is crossed (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	local sp11 = world.sent[#world.sent].cmd.proposal.streetProposal
	local before, after, others = nil, nil, 0
	for _, e in ipairs(sp11.edgesToAdd) do
		if e.comp.node0 == 92 then before = e.comp.objects
		elseif e.comp.node1 == 93 then after = e.comp.objects
		elseif e.comp.objects ~= nil and #e.comp.objects > 0 then others = others + 1 end
	end
	check(before ~= nil and #before == 1 and before[1][1] == 500 and before[1][2] == 2, "signals: the one before the crossing goes with the first part, placed by where it stands")
	check(after ~= nil and #after == 1 and after[1][1] == 501 and after[1][2] == 2, "signals: the one after it with the second part")
	check(others == 0 and sp11.edgeObjectsToRemove == nil, "signals: on no other edge, and none removed")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- not right where a signal stands
	world.objects[501].object.param = 0.51
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "signals: no crossing where a signal stands (" .. tip() .. ")")
	world.objects[501].object.param = 0.9
	-- a waypoint is named by lines, and a stop by its station: such a track is left alone
	world.objects[501].list.signals[1].type = 2
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "signals: a track with a waypoint on it is not crossed (" .. tip() .. ")")
	world.objects[501].list.signals[1].type = 0
	world.edges[71].objects = { { 500, 0 } }
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "signals: nor one with a stop on it (" .. tip() .. ")")
	world.objects = nil
	world.edges[71], world.nodes[92], world.nodes[93] = nil, nil, nil
	world.edges[70].roadType = 0
	-- too flat an angle is no crossing: the game takes that for running side by side
	byKey.tpp_clear.onChangeFn(1); click(270, 4920); click(330, 5080)
	check(string.find(tip(), "Level crossings", 1, true) == nil, "level crossing: not at a flat angle (" .. tip() .. ")")
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	-- A crossing at a node that is there already: the street is two edges that meet at (300, 5000).
	-- The path passes a metre beside the node and is laid through it; the street stays as it is.
	world.joints = true
	world.nodes[91] = { position = { x = 300, y = 5000, z = 102 } }
	world.nodes[94] = { position = { x = 300, y = 5100, z = 102 } }
	world.edges[70].tangent0, world.edges[70].tangent1 = { x = 0, y = 100, z = 0 }, { x = 0, y = 100, z = 0 }
	world.edges[72] = { roadType = 0, type = 0, town = true, node0 = 91, node1 = 94, objects = {}, tangent0 = { x = 0, y = 100, z = 0 }, tangent1 = { x = 0, y = 100, z = 0 } }
	byKey.tpp_clear.onChangeFn(1); click(0, 5001); click(600, 5001)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "crossing at a node: found once, though both edges are met there (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	local sp9 = world.sent[#world.sent].cmd.proposal.streetProposal
	local arms9, onNode = 0, true
	for _, e in ipairs(sp9.edgesToAdd) do
		for _, side in ipairs({ { e.comp.node0, e.comp.position0 }, { e.comp.node1, e.comp.position1 } }) do
			if side[1] == 91 then
				arms9 = arms9 + 1
				onNode = onNode and e.type == 1 and near(side[2].x, 300, 1e-6) and near(side[2].y, 5000, 1e-6) and near(side[2].z, 102, 1e-6)
			end
		end
	end
	check(arms9 == 2 and onNode, "crossing at a node: two track edges end at the node, at its place and height (" .. arms9 .. ")")
	check(sp9.edgesToRemove == nil and #sp9.nodesToAdd == #sp9.edgesToAdd, "crossing at a node: the street is not touched and gets no new node (" .. #sp9.nodesToAdd .. " nodes, " .. #sp9.edgesToAdd .. " edges)")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- 20 m from the node the street gets a node of its own as before
	byKey.tpp_clear.onChangeFn(1); click(0, 5020); click(600, 5020)
	byKey.tpp_build.onChangeFn(1)
	local sp10 = world.sent[#world.sent].cmd.proposal.streetProposal
	check(#(sp10.edgesToRemove or {}) == 1 and sp10.edgesToRemove[1] == 72, "crossing away from the node: that edge of the street is laid again in two parts")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- a corner of the street takes no crossing, and neither does a junction
	world.edges[72].tangent0 = { x = 100, y = 0, z = 0 }
	byKey.tpp_clear.onChangeFn(1); click(0, 5001); click(600, 5001)
	check(string.find(tip(), "Level crossings", 1, true) == nil, "crossing at a node: not at a corner (" .. tip() .. ")")
	world.edges[72].tangent0 = { x = 0, y = 100, z = 0 }
	world.nodes[95] = { position = { x = 400, y = 5000, z = 102 } }
	world.edges[73] = { roadType = 0, type = 0, town = true, node0 = 91, node1 = 95, objects = {}, tangent0 = { x = 100, y = 0, z = 0 }, tangent1 = { x = 100, y = 0, z = 0 } }
	byKey.tpp_clear.onChangeFn(1); click(200, 4900); click(380, 5090)
	check(string.find(tip(), "Level crossings", 1, true) == nil, "crossing at a node: not at a junction (" .. tip() .. ")")
	world.edges[72], world.edges[73], world.nodes[94], world.nodes[95] = nil, nil, nil, nil
	world.joints = nil
	world.nodes[91] = { position = { x = 300, y = 5100, z = 102 } }
	world.edges[70].tangent0, world.edges[70].tangent1 = { x = 0, y = 200, z = 0 }, { x = 0, y = 200, z = 0 }
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	-- as a bridge the section goes over the street instead
	choose(1, "bridge")
	check(string.find(tip(), "Level crossings", 1, true) == nil and string.find(tip(), "Crossings: 1", 1, true) ~= nil, "level crossing: none under a bridge (" .. tip() .. ")")
	choose(1, "ground")
	-- a street with a stop on it is left alone
	world.edges[70].objects = { 1 }
	byKey.tpp_undo.onChangeFn(1); click(600, 5000)
	check(string.find(tip(), "Level crossings", 1, true) == nil, "level crossing: not on a street with a stop or sign on it (" .. tip() .. ")")
	world.edges[70], world.nodes[90], world.nodes[91] = nil, nil, nil
	byKey.tpp_clear.onChangeFn(1)
end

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
	local t0 = os.clock()
	while os.clock() - t0 < 0.1 do end
	frame()
	local before = exports.draws()
	frame()
	check(exports.draws() == before, "camera: at rest nothing is drawn again")
	world.eye = { x = 900, y = 11700, z = 600 }
	t0 = os.clock()
	while os.clock() - t0 < 0.1 do end
	frame()
	check(exports.draws() > before, "camera: turned, the signs are drawn again")
	world.look = nil
	world.eye = eye
	byKey.tpp_clear.onChangeFn(1)
end

-- the lead: while a path is drawn, it runs on to the cursor; a right click in the open stops that
do
	exports.lead(true)
	local eye = world.eye
	world.eye = { x = 400, y = 7600, z = 500 }
	byKey.tpp_clear.onChangeFn(1)
	click(0, 8000)
	world.cursor = { x = 300, y = 8000, z = 100 }; frame()
	local on, at = exports.leading()
	check(on and at == 2, "lead: after the first waypoint the path runs to the cursor")
	check(string.find(tip(), "1 waypoints", 1, true) ~= nil, "lead: it is not counted as a waypoint (" .. tip() .. ")")
	check(string.find(hint(), "300 m", 1, true) ~= nil and string.find(hint(), "Right click: stop drawing", 1, true) ~= nil, "lead: length to the cursor, and how to stop (" .. hint() .. ")")
	world.cursor = { x = 500, y = 8000, z = 100 }; frame()
	check(string.find(hint(), "500 m", 1, true) ~= nil, "lead: follows the cursor (" .. hint() .. ")")
	click(500, 8000)
	world.cursor = { x = 800, y = 8100, z = 100 }; frame()
	on, at = exports.leading()
	check(on and at == 3 and string.find(tip(), "2 waypoints", 1, true) ~= nil, "lead: goes on from the waypoint just set")
	-- only what is set is built
	local sentBefore = #world.sent
	byKey.tpp_build.onChangeFn(1)
	local sp = world.sent[#world.sent].cmd.proposal.streetProposal
	local far = 0
	for _, e in ipairs(sp.edgesToAdd) do far = math.max(far, e.comp.position1.x, e.comp.position0.x) end
	check(#world.sent == sentBefore + 1 and near(far, 500, 1e-6), "lead: the build ends at the last waypoint set (" .. far .. ")")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	frame()
	on, at = exports.leading()
	check(not on and at == nil, "lead: gone after the build")
	-- While nothing is drawn a click in the open sets nothing. The button at the last waypoint takes
	-- drawing up again; a right click in the open stops it and removes nothing.
	click(800, 8100)
	check(string.find(tip(), "2 waypoints", 1, true) ~= nil, "not drawing: a click in the open sets no waypoint (" .. tip() .. ")")
	local go = exports.pathControls()
	check(go ~= nil and go.continue ~= nil and go.build ~= nil and near(go.continue.z, go.build.z, 1e-6) and near(go.cancel.z, go.build.z, 1e-6),
		"continue: a button in one level row with build and cancel")
	world.cursor = aim(go.continue.x, go.continue.y, go.continue.z); frame()
	check(string.find(hint(), "go on drawing", 1, true) ~= nil, "continue: says what it does (" .. hint() .. ")")
	mouse(T.Pressed, 0); mouse(T.Released, 0)
	check(exports.leading() == true and exports.pathControls().continue == nil and string.find(tip(), "2 waypoints", 1, true) ~= nil,
		"continue: takes drawing up again, sets nothing itself, and is gone while drawing")
	-- While drawing, the section that comes next can be given its kind and shape before its end is
	-- set: its two buttons stand at the last waypoint, in the row of the others.
	do
		local c = exports.spanControls()
		local row = exports.pathControls()
		check(c.span2 ~= nil and c.shape2 ~= nil and near(c.span2.z, c.shape2.z, 1e-6) and near(c.span2.z, row.build.z, 1e-6) and c.span2.x < c.shape2.x,
			"next section: its two buttons at the last waypoint, in one level row with build and discard")
		world.cursor = aim(c.span2.x, c.span2.y, c.span2.z); frame()
		check(string.find(hint(), "for the section you draw next", 1, true) ~= nil, "next section: the button says so (" .. hint() .. ")")
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		local m = exports.menuControls()
		check(m["pick:bridge"] ~= nil, "next section: a click opens its menu, though the section has no end yet")
		world.cursor = aim(m["pick:bridge"].x, m["pick:bridge"].y, m["pick:bridge"].z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		check(exports.section(2) == "bridge" and string.find(tip(), "2 waypoints", 1, true) ~= nil, "next section: chosen as a bridge, and no waypoint is set by that")
		c = exports.spanControls()
		world.cursor = aim(c.shape2.x, c.shape2.y, c.shape2.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		m = exports.menuControls()
		world.cursor = aim(m["pick:straight"].x, m["pick:straight"].y, m["pick:straight"].z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		check(select(2, exports.section(2)) == "straight", "next section: and straight")
		-- the path to the cursor is drawn so, and the click that sets its end keeps it
		world.cursor = { x = 900, y = 8000, z = 100 }; frame()
		check(exports.leading() == true and select(2, exports.leading()) == 3 and string.find(tip(), "Bridge 400 m", 1, true) ~= nil, "next section: the path to the cursor is a bridge (" .. tip() .. ")")
		click(900, 8000)
		check(string.find(tip(), "3 waypoints", 1, true) ~= nil and exports.section(2) == "bridge" and select(2, exports.section(2)) == "straight", "next section: set, it is the bridge that was chosen")
		check(exports.section(3) == "bridge" and select(2, exports.section(3)) == "straight", "next section: the one after it starts as what was chosen last")
		-- straight after straight is one line: the path to the cursor stays on the line of the section before
		world.cursor = { x = 1300, y = 8300, z = 100 }; frame()
		do
			local nodes = exports.plan().nodes
			local a, b, e
			for _, node in ipairs(nodes) do
				if node.waypoint == 2 then a = node elseif node.waypoint == 3 then b = node end
			end
			e = nodes[#nodes]
			local cross = (b.x - a.x) * (e.y - a.y) - (b.y - a.y) * (e.x - a.x)
			local along = (b.x - a.x) * (e.x - b.x) + (b.y - a.y) * (e.y - b.y)
			check(select(2, exports.leading()) == 4 and math.abs(cross) < 0.5 and along > 0, "next section: a straight after a straight runs on in its line (" .. cross .. ")")
			check(string.find(tip(), "Two straight", 1, true) == nil, "next section: no kink between them")
		end
		-- chosen and then not drawn: a right click in the open stops drawing, and the choice goes with it
		c = exports.spanControls()
		world.cursor = aim(c.span3.x, c.span3.y, c.span3.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		m = exports.menuControls()
		world.cursor = aim(m["pick:tunnel"].x, m["pick:tunnel"].y, m["pick:tunnel"].z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		check(exports.section(3) == "tunnel", "next section: a tunnel is chosen")
		world.cursor = { x = 1200, y = 8200, z = 100 }; frame()
		local t0 = os.clock()
		while os.clock() - t0 < 0.07 do end
		mouse(T.PressedOutside, 2, 10, 10); mouse(T.Clicked, 2, 10, 10); mouse(T.Released, 2, 10, 10)
		check(exports.leading() == false and exports.section(3) == "ground" and exports.spanControls().span3 == nil, "next section: not drawn after all, the choice is gone and so are the buttons")
		-- back to two waypoints and drawing, as the checks after this expect
		world.cursor = aim(900, 8000, 100); frame()
		t0 = os.clock()
		while os.clock() - t0 < 0.07 do end
		mouse(T.PressedOutside, 2, 10, 10); mouse(T.Clicked, 2, 10, 10); mouse(T.Released, 2, 10, 10)
		choose(1, "ground"); choose(1, "curve")
		local again = exports.pathControls().continue
		world.cursor = aim(again.x, again.y, again.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0)
		check(string.find(tip(), "2 waypoints", 1, true) ~= nil and exports.leading() == true, "next section: (two waypoints and drawing again)")
	end
	-- rings on existing tracks show only while a waypoint is about to be set
	do
		local function wait()
			local t0 = os.clock()
			while os.clock() - t0 < 0.15 do end
			frame(); frame()
		end
		world.nodes[120] = { position = { x = 700, y = 8050, z = 100 } }
		world.nodes[121] = { position = { x = 800, y = 8050, z = 100 } }
		world.edges[90] = { roadType = 1, type = 0, node0 = 120, node1 = 121, objects = {}, tangent0 = { x = 100, y = 0, z = 0 }, tangent1 = { x = 100, y = 0, z = 0 } }
		world.cursor = { x = 702, y = 8052, z = 100 }
		wait()
		local hints, hover = exports.hints()
		check(#hints > 0 and hover ~= nil, "hints: while drawing, the track node near the cursor shows")
		mouse(T.PressedOutside, 2, 10, 10); mouse(T.Clicked, 2, 10, 10); mouse(T.Released, 2, 10, 10)
		wait()
		hints, hover = exports.hints()
		check(exports.leading() == false and #hints == 0 and hover == nil, "hints: none while nothing is being drawn")
		local again = exports.pathControls().continue
		world.cursor = aim(again.x, again.y, again.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0)
		world.cursor = { x = 702, y = 8052, z = 100 }
		wait()
		hints = exports.hints()
		check(exports.leading() == true and #hints > 0, "hints: back with the drawing")
		world.edges[90], world.nodes[120], world.nodes[121] = nil, nil, nil
		wait()
	end
	-- close to the last waypoint the path does not lead to the cursor yet
	world.cursor = { x = 502, y = 8002, z = 100 }; frame()
	on, at = exports.leading()
	check(on and at == nil, "lead: not yet close to the last waypoint, where its buttons are")
	world.cursor = { x = 800, y = 8100, z = 100 }; frame()
	on, at = exports.leading()
	check(on and at == 3, "lead: farther away it is there")
	click(800, 8100)
	world.cursor = { x = 1000, y = 8300, z = 100 }; frame()
	on, at = exports.leading()
	check(on and at == 4, "lead: goes on from the waypoint just set")
	mouse(T.PressedOutside, 2, 10, 10)
	check(mouse(T.Clicked, 2, 10, 10) == true, "lead: the right click that stops drawing is consumed")
	mouse(T.Released, 2, 10, 10)
	on, at = exports.leading()
	check(not on and at == nil and string.find(tip(), "3 waypoints", 1, true) ~= nil, "lead: a right click in the open stops drawing and keeps the waypoints (" .. tip() .. ")")
	mouse(T.PressedOutside, 2, 10, 10)
	check(mouse(T.Clicked, 2, 10, 10) == true and mouse(T.Released, 2, 10, 10) == true, "right click in the open, not drawing: kept from the game, which would close the tool")
	mouse(T.PressedOutside, 2, 10, 10)
	check(mouse(T.Released, 2, 300, 10) ~= true, "right drag: left to the game")
	check(string.find(tip(), "3 waypoints", 1, true) ~= nil, "right click in the open, not drawing: removes nothing")
	world.cursor = { x = 1200, y = 8300, z = 100 }; frame()
	check(string.find(hint(), "stop drawing", 1, true) == nil, "lead: stays away while the cursor moves on")
	-- the cursor on a waypoint shows its buttons; the bin takes the waypoint out
	world.cursor = aim(500, 8000, 100); frame()
	local c = exports.pointControls()
	check(c ~= nil and c.remove ~= nil and c.handle ~= nil and near(c.handle.x, 500, 8), "hover: the waypoint under the cursor shows its buttons")
	check(near(c.remove.z, c.handle.z, 1e-6) and c.remove.x < c.handle.x, "remove: left of the handle, in one level row")
	world.cursor = aim(c.remove.x, c.remove.y, c.remove.z); frame()
	check(string.find(hint(), "remove this waypoint", 1, true) ~= nil, "remove: says what it does (" .. hint() .. ")")
	mouse(T.Pressed, 0); mouse(T.Released, 0)
	check(string.find(tip(), "2 waypoints", 1, true) ~= nil, "remove: the button takes the waypoint out (" .. tip() .. ")")
	on = exports.leading()
	check(not on, "remove: does not take drawing up")
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
	exports.lead(false)
end

-- A street laid again in parts: the build's settings, and what counts when the game's preview and the
-- game's check of the build disagree.
do
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[140] = { position = { x = 300, y = 9900, z = 100 } }
	world.nodes[141] = { position = { x = 300, y = 10100, z = 100 } }
	world.edges[97] = { roadType = 0, type = 0, town = true, node0 = 140, node1 = 141, objects = {}, tangent0 = { x = 0, y = 200, z = 0 }, tangent1 = { x = 0, y = 200, z = 0 } }
	local eye = world.eye
	world.eye = { x = 300, y = 9500, z = 700 }
	-- The build lets the game tidy the street graph where a street is laid again in parts: without
	-- it the game refuses flat crossings near the end of the street.
	click(100, 9800); click(500, 10200)
	byKey.tpp_build.onChangeFn(1)
	check(world.sent[#world.sent].cmd.context.cleanupStreetGraph == true, "crossing: the build asks the game to tidy the street graph")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- The game's preview knows nothing of that and may refuse; the path as it will be built is then
	-- put to the game's check, and that verdict counts.
	world.cursor = { x = 300, y = 9700, z = 100 }
	frame()
	local seen
	world.verdict = function(_, context)
		seen = context
		return { costs = 77, errorState = { messages = {} }, collisionInfo = { collisionEntities = {} } }
	end
	parts(frame()).ProposalViewer.onCreateProposalData({ costs = 1, errorState = { messages = { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } })
	frame()
	check(seen ~= nil and seen.cleanupStreetGraph == true and string.find(hint(), "Cannot be built", 1, true) == nil and #exports.faults() == 0,
		"crossing: refused by the preview but accepted as it will be built: not shown as a fault (" .. hint() .. ")")
	-- from here on this game refuses it either way
	world.verdict = function() return { costs = 1, errorState = { messages = { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } } end
	byKey.tpp_clear.onChangeFn(1)
	-- refused either way and nothing in the way: the crossing is marked, and no reason is made up
	byKey.tpp_clear.onChangeFn(1)
	click(100, 9800); click(500, 10200)
	frame()
	view = parts(frame()).ProposalViewer
	view.onCreateProposalData({ costs = 1, errorState = { messages = { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } })
	frame()
	local list
	list = exports.faults()
	check(#list == 1 and string.find(list[1].text, "gives no reason", 1, true) ~= nil, "crossing with room: the refusal is passed on as it is (" .. (list[1] and list[1].text or "none") .. ")")
	world.verdict = nil
	world.edges[97], world.nodes[140], world.nodes[141] = nil, nil, nil
	world.eye = eye
	byKey.tpp_clear.onChangeFn(1)
end

-- what the game refuses is shown at its place: a red sign on the path, and the section named in words
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 300, y = 9100, z = 600 }
	world.nodes[130] = { position = { x = 450, y = 9400, z = 100 } }
	world.nodes[131] = { position = { x = 450, y = 9600, z = 100 } }
	world.edges[95] = { roadType = 1, type = 1, node0 = 130, node1 = 131, objects = {}, tangent0 = { x = 0, y = 200, z = 0 }, tangent1 = { x = 0, y = 200, z = 0 } }
	click(0, 9500); click(300, 9500); click(600, 9500)
	world.cursor = { x = 300, y = 9300, z = 100 }
	frame()
	local view = parts(frame()).ProposalViewer
	check(#exports.faults() == 0, "faults: none before the game has spoken")
	local before = drawn()
	view.onCreateProposalData({ costs = 1, errorState = { messages = { "Collision" } }, collisionInfo = { collisionEntities = { { entity = 95 } } } })
	frame()
	local list = exports.faults()
	check(#list == 1 and list[1].span == 2 and math.abs(list[1].x - 450) < 10 and near(list[1].y, 9500, 1), "faults: the thing in the way is found on the path, in the second section (" .. #list .. ")")
	check(string.find(hint(), "! Between waypoints 2 and 3: a bridge is in the way", 1, true) ~= nil, "faults: the tooltip names the section and the reason (" .. hint() .. ")")
	check(drawn() > before, "faults: a red sign and a red stretch are drawn (" .. before .. " / " .. drawn() .. ")")
	-- the slope, when the game speaks of it: at the steepest stretch
	view = parts(frame()).ProposalViewer
	view.onCreateProposalData({ costs = 1, errorState = { messages = { "Too Much Incline" } }, collisionInfo = { collisionEntities = {} } })
	frame()
	list = exports.faults()
	check(#list == 1 and string.find(list[1].text, "the steepest stretch", 1, true) ~= nil, "faults: the steepest stretch for a slope (" .. (list[1] and list[1].text or "none") .. ")")
	-- no reason and nothing in the way, and no crossing: only what the game says
	view.onCreateProposalData({ costs = 1, errorState = { messages = { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } })
	frame()
	check(#exports.faults() == 0 and string.find(hint(), "Cannot be built: Construction Not Possible", 1, true) ~= nil and string.find(hint(), "!", 1, true) == nil, "faults: nothing is made up (" .. hint() .. ")")
	world.edges[95], world.nodes[130], world.nodes[131] = nil, nil, nil
	world.eye = eye
	byKey.tpp_clear.onChangeFn(1)
end

-- A locked section stays as it is, whatever happens to the rest of the path.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 300, y = 11200, z = 1500 }
	-- the nodes of the path up to waypoint `last`, as text
	local function shapeUpTo(last)
		local out = {}
		for _, node in ipairs(exports.plan().nodes) do
			out[#out + 1] = string.format("%.2f %.2f %.2f %.3f %.3f %.4f", node.x, node.y, node.z, node.dx, node.dy, node.slope)
			if node.waypoint == last then break end
		end
		return table.concat(out, "|")
	end
	local function press(c)
		world.cursor = aim(c.x, c.y, c.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
	end
	click(0, 11000); click(300, 11100); click(600, 11000)
	frame()
	local c = exports.spanControls()
	check(c.span1 ~= nil and c.shape1 ~= nil and c.lock1 ~= nil and near(c.span1.z, c.lock1.z, 1e-6) and near(c.shape1.z, c.lock1.z, 1e-6)
		and near(c.shape1.x * 2, c.span1.x + c.lock1.x, 1e-6) and near(c.shape1.y * 2, c.span1.y + c.lock1.y, 1e-6)
		and math.abs(c.lock1.x - c.span1.x) + math.abs(c.lock1.y - c.span1.y) > 1, "lock: its button stands beside the two others, in one level row")
	world.cursor = aim(c.lock1.x, c.lock1.y, c.lock1.z); frame()
	check(string.find(hint(), "lock this section", 1, true) ~= nil, "lock: the button says what it does (" .. hint() .. ")")
	local free = shapeUpTo(2)
	press(c.lock1)
	check(exports.lock(1) == true and exports.lock(2) == false, "lock: a click locks the section")
	check(shapeUpTo(2) == free, "lock: locking changes nothing")
	c = exports.spanControls()
	check(c.lock1 ~= nil and c.span1 ~= nil and c.shape1 ~= nil, "lock: a locked section keeps its buttons")
	-- the next waypoint is dragged far away: the locked section is as before, the free one is not
	local freeAll = shapeUpTo(3)
	world.cursor = { x = 600, y = 11000, z = 100 }
	mouse(T.Pressed, 0)
	world.cursor = { x = 500, y = 11500, z = 100 }; frame()
	mouse(T.Released, 0); frame()
	check(shapeUpTo(2) == free and shapeUpTo(3) ~= freeAll, "lock: the section stays when the next waypoint moves")
	-- a waypoint set after it, a bridge beside it, a height: still as before
	click(900, 11600)
	choose(2, "bridge")
	check(exports.section(2) == "bridge" and shapeUpTo(2) == free, "lock: and when the section after it becomes a bridge")
	choose(2, "ground")
	-- The lock keeps a section from what happens elsewhere. The section itself can still be changed.
	do
		local function line(first, last)
			local out, on = {}, false
			for _, node in ipairs(exports.plan().nodes) do
				if node.waypoint == first then on = true end
				if on then out[#out + 1] = string.format("%.2f %.2f %.3f %.3f", node.x, node.y, node.dx, node.dy) end
				if node.waypoint == last then break end
			end
			return table.concat(out, "|")
		end
		local function tightest(span)
			local least
			for _, edge in ipairs(exports.plan().edges) do
				if edge.span == span and (least == nil or edge.radius < least) then least = edge.radius end
			end
			return least
		end
		-- its kind: the line stays, only the heights follow
		local flat = line(1, 2)
		choose(1, "bridge")
		check(exports.section(1) == "bridge" and exports.lock(1) == true and line(1, 2) == flat, "lock: a locked section becomes a bridge on the same line")
		choose(1, "ground")
		check(exports.section(1) == "ground" and shapeUpTo(2) == free, "lock: and the ground again, as it was")
		exports.lock(2, true); exports.lock(3, true)
		-- a waypoint between two locked sections moves: they follow, the rest stays, the locks stay
		local last = line(3, 4)
		world.cursor = { x = 300, y = 11100, z = 100 }
		mouse(T.Pressed, 0)
		world.cursor = { x = 300, y = 11250, z = 100 }; frame()
		mouse(T.Released, 0); frame()
		local moved = exports.plan().nodes
		local at2
		for _, node in ipairs(moved) do if node.waypoint == 2 then at2 = node end end
		check(near(at2.y, 11250, 0.01) and exports.lock(1) == true and exports.lock(2) == true, "lock: a waypoint of locked sections can be moved, and they stay locked")
		check(line(3, 4) == last, "lock: the section beyond them stays as it is")
		check(exports.pointControls() ~= nil and exports.pointControls().remove ~= nil, "lock: such a waypoint has its buttons")
		-- a click on it without moving it changes nothing
		local still = shapeUpTo(4)
		world.cursor = { x = 300, y = 11250, z = 100 }
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		check(shapeUpTo(4) == still, "lock: a click on such a waypoint changes nothing")
		-- its shape: straight between its two waypoints, and locked as that
		choose(1, "straight")
		check(select(2, exports.section(1)) == "straight" and exports.lock(1) == true and tightest(1) > 1e5, "lock: a locked section becomes straight (" .. tostring(tightest(1)) .. ")")
		check(line(3, 4) == last, "lock: and the section two further on stays as it is")
		choose(1, "curve")
		-- a waypoint goes into a locked section: two locked sections
		local inside = {}
		for _, node in ipairs(exports.plan().nodes) do
			if node.waypoint == 2 then break end
			inside[#inside + 1] = node
		end
		local mid = inside[math.floor(#inside / 2) + 1]
		world.cursor = aim(mid.x, mid.y, mid.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		check(string.find(tip(), "5 waypoints", 1, true) ~= nil and exports.lock(1) == true and exports.lock(2) == true, "lock: a waypoint put into a locked section makes two locked ones")
		-- and a right click takes a waypoint of locked sections out
		local t0 = os.clock()
		while os.clock() - t0 < 0.07 do end
		world.cursor = { x = mid.x, y = mid.y, z = 100 }; frame()
		mouse(T.PressedOutside, 2, 10, 10); mouse(T.Clicked, 2, 10, 10); mouse(T.Released, 2, 10, 10)
		check(string.find(tip(), "4 waypoints", 1, true) ~= nil and exports.lock(1) == true, "lock: a right click takes such a waypoint out")
		exports.lock(2, false); exports.lock(3, false)
		exports.lock(1, true)
	end
	-- a menu lists what is in force first
	do
		choose(3, "straight"); choose(3, "tunnel")
		hover(3, "shape")
		local order = exports.menuOrder()
		check(order[1] == "straight" and order[2] == "curve", "menu: the shape in force is first in its list (" .. table.concat(order, ", ") .. ")")
		hover(3, "span")
		order = exports.menuOrder()
		check(order[1] == "tunnel" and order[2] == "ground" and order[3] == "bridge", "menu: and so is the kind (" .. table.concat(order, ", ") .. ")")
		exports.closeMenu()
		choose(3, "curve"); choose(3, "ground")
	end
	-- the lock off again: everything is free
	press(exports.spanControls().lock1)
	check(exports.lock(1) == false and exports.spanControls().span1 ~= nil, "lock: a click on the lock takes it off")
	check(shapeUpTo(2) ~= free, "lock: free again, the section follows its neighbours")
	-- two locked sections share a waypoint: taking one lock off leaves it held
	exports.lock(1, true); exports.lock(2, true)
	local both = shapeUpTo(3)
	exports.lock(1, false)
	world.cursor = { x = 0, y = 11000, z = 100 }
	mouse(T.Pressed, 0)
	world.cursor = { x = -100, y = 11300, z = 100 }; frame()
	mouse(T.Released, 0); frame()
	local now = shapeUpTo(3)
	local tailOf = function(s) return string.sub(s, -200) end
	check(tailOf(now) == tailOf(both) and now ~= both, "lock: the second section stays when the first is free again and changes")
	-- a locked bridge keeps its height
	byKey.tpp_clear.onChangeFn(1)
	click(0, 11000); click(300, 11100); click(600, 11000)
	choose(1, "bridge")
	exports.lock(1, true)
	local bridge = shapeUpTo(2)
	world.cursor = { x = 600, y = 11000, z = 100 }
	mouse(T.Pressed, 0)
	world.cursor = { x = 300, y = 11600, z = 100 }; frame()
	mouse(T.Released, 0); frame()
	check(shapeUpTo(2) == bridge, "lock: a locked bridge stays too")
	-- while drawing: locked as it is set, not as the path to the cursor bends it
	byKey.tpp_clear.onChangeFn(1)
	exports.lead(true)
	click(0, 11000); click(300, 11100)
	frame()
	local set = shapeUpTo(2)
	world.cursor = { x = 700, y = 10800, z = 100 }; frame()
	check(select(2, exports.leading()) == 3 and shapeUpTo(2) ~= set, "lock: (the path to the cursor bends the section before it)")
	press(exports.spanControls().lock1)
	check(exports.lock(1) == true and exports.leading() == true, "lock: locked while drawing, and drawing goes on")
	world.cursor = { x = 700, y = 10800, z = 100 }; frame()
	check(select(2, exports.leading()) == 3 and shapeUpTo(2) == set, "lock: the section is as it was set, whatever the cursor does")
	click(700, 10800)
	check(string.find(tip(), "3 waypoints", 1, true) ~= nil and shapeUpTo(2) == set, "lock: and when the next waypoint is set")
	-- the very first section too: one waypoint is set, and the section from it can be chosen
	byKey.tpp_clear.onChangeFn(1)
	click(0, 11000)
	frame()
	local first = exports.spanControls()
	check(first.span1 ~= nil and first.shape1 ~= nil and near(first.span1.z, first.shape1.z, 1e-6), "next section: the buttons stand at the first waypoint too")
	press(first.shape1)
	local m1 = exports.menuControls()
	check(m1["pick:straight"] ~= nil, "next section: the menu of the first section opens")
	press(m1["pick:straight"])
	check(select(2, exports.section(1)) == "straight" and exports.leading() == true and string.find(tip(), "1 waypoint", 1, true) ~= nil, "next section: the first section is chosen straight, nothing is set by that (" .. tip() .. ")")
	world.cursor = { x = 300, y = 11100, z = 100 }; frame()
	click(300, 11100)
	check(select(2, exports.section(1)) == "straight", "next section: and it is set straight")
	-- from a track the path leaves the way the track runs: a straight first section puts its end on that line
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[220] = { position = { x = 0, y = 11000, z = 100 } }
	world.nodes[221] = { position = { x = -100, y = 11000, z = 100 } }
	world.edges[190] = { roadType = 1, type = 0, node0 = 221, node1 = 220, objects = {}, tangent0 = { x = 100, y = 0, z = 0 }, tangent1 = { x = 100, y = 0, z = 0 } }
	click(0, 11000); frame()
	local docked = exports.spanControls()
	check(docked.span1 ~= nil and docked.shape1 ~= nil, "next section: the buttons stand at a first waypoint on a track")
	world.cursor = { x = 300, y = 11100, z = 100 }; frame()
	local bent = exports.plan()
	check(bent ~= nil and bent.minRadius < 1e5, "next section: (from a track to the side it is a curve)")
	press(exports.spanControls().shape1)
	press(exports.menuControls()["pick:straight"])
	world.cursor = { x = 300, y = 11100, z = 100 }; frame()
	local line = exports.plan()
	local endNode = line.nodes[#line.nodes]
	check(near(endNode.x, 300, 0.01) and near(endNode.y, 11000, 0.01) and line.minRadius > 1e5, "next section: straight from a track, the path runs on in the track's line (" .. endNode.x .. ", " .. endNode.y .. ")")
	click(300, 11100)
	line = exports.plan()
	endNode = line.nodes[#line.nodes]
	check(string.find(tip(), "2 waypoints", 1, true) ~= nil and near(endNode.x, 300, 0.01) and near(endNode.y, 11000, 0.01), "next section: and its end is set on that line")
	world.edges[190], world.nodes[220], world.nodes[221] = nil, nil, nil
	exports.lead(false)
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
end

-- Guides: lines and arcs from the last waypoint, which the end of the section being drawn snaps to.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 400, y = 12000, z = 1500 }
	check(byKey.tpp_guides ~= nil and byKey.tpp_guides.defaultIndex == 1, "guides: the switch is in the toolbar, on at first")
	exports.lead(true)
	local function leadEnd()
		local nodes = exports.plan().nodes
		return nodes[#nodes]
	end
	-- a first waypoint in the open has no direction: no guides
	click(0, 12000)
	world.cursor = { x = 200, y = 12050, z = 100 }; frame()
	check(exports.guides(200, 12050) == nil, "guides: none from a first waypoint in the open")
	click(300, 12000)
	-- straight on, and 45 and 90 degrees to both sides; arcs to both sides for three speeds
	world.cursor = { x = 600, y = 12003, z = 100 }; frame()
	local list = exports.guides(600, 12003)
	local lines, arcs, speeds = 0, 0, {}
	for _, g in ipairs(list or {}) do
		if g.kind == "line" then lines = lines + 1 else arcs = arcs + 1; speeds[g.kmh] = g.radius end
	end
	check(lines == 5 and arcs == 6 and speeds[100] ~= nil and speeds[60] ~= nil and speeds[50] ~= nil, "guides: five lines and three arcs to each side (" .. lines .. ", " .. arcs .. ")")
	check(speeds[100] > speeds[60] and speeds[60] > speeds[50] and near(speeds[60], 114.9, 1), "guides: the arcs are as wide as their speed needs (" .. tostring(speeds[60]) .. ")")
	-- close to the line straight on: the end is put on it
	local hit = exports.guideHit()
	check(hit ~= nil and hit.kind == "line" and hit.angle == 0 and near(leadEnd().y, 12000, 0.01) and near(leadEnd().x, 600, 0.01), "guides: near the line straight on, the end is on it (" .. leadEnd().y .. ")")
	-- the nearest guide is the one with the least distance: it is drawn strongest
	local nearest
	for _, g in ipairs(list) do if nearest == nil or g.off < nearest.off then nearest = g end end
	check(nearest.kind == "line" and nearest.angle == 0, "guides: the line under the cursor is the nearest")
	-- the 45 degree line
	world.cursor = { x = 500, y = 12197, z = 100 }; frame()
	hit = exports.guideHit()
	check(hit ~= nil and hit.angle == 45 and near(leadEnd().x - 300, leadEnd().y - 12000, 0.01), "guides: near the 45 degree line, the end is on it (" .. leadEnd().x .. ", " .. leadEnd().y .. ")")
	-- in the open between the guides: the end is under the cursor
	world.cursor = { x = 600, y = 12120, z = 100 }; frame()
	check(exports.guideHit() == nil and near(leadEnd().x, 600, 0.01) and near(leadEnd().y, 12120, 0.01), "guides: away from them the end is under the cursor")
	-- they are drawn, and not with the switch off
	local with = #parts(frame()).EdgeRenderable.edges
	exports.setGuides(false)
	world.cursor = { x = 600, y = 12003, z = 100 }; frame()
	check(exports.guides(600, 12003) == nil and exports.guideHit() == nil and near(leadEnd().y, 12003, 0.01), "guides: switched off, nothing snaps")
	world.cursor = { x = 600, y = 12120, z = 100 }; frame()
	local without = #parts(frame()).EdgeRenderable.edges
	check(with > without + 20, "guides: they are drawn while drawing (" .. with .. " against " .. without .. ")")
	exports.setGuides(true)
	-- the buttons of the section before stay where they are while the path to the cursor bends it
	do
		world.cursor = { x = 600, y = 12120, z = 100 }; frame()
		local before = exports.spanControls().lock1
		local bent = exports.plan().slopes[1]
		world.cursor = { x = 350, y = 12300, z = 100 }; frame()
		local after = exports.spanControls().lock1
		local now = exports.plan().slopes[1]
		check(math.abs(now.x - bent.x) + math.abs(now.y - bent.y) > 0.5, "buttons: (the path to the cursor bends the section before it)")
		check(near(before.x, after.x, 1e-6) and near(before.y, after.y, 1e-6), "buttons: those of a set section stand still while drawing")
	end
	-- an arc: 60 degrees round the left arc of 60 km/h
	local r = speeds[60]
	local ax, ay = 300 + r * math.sin(math.rad(60)), 12000 + r * (1 - math.cos(math.rad(60)))
	world.cursor = { x = ax + 1, y = ay - 1, z = 100 }; frame()
	hit = exports.guideHit()
	check(hit ~= nil and hit.kind == "arc" and hit.kmh == 60 and hit.side == 1, "guides: near an arc, the end is on it")
	local function arcSpeed()
		local plan = exports.plan()
		local slow, tight
		for _, edge in ipairs(plan.edges) do
			if edge.span == 2 then
				if slow == nil or edge.speed < slow then slow = edge.speed end
				if tight == nil or edge.radius < tight then tight = edge.radius end
			end
		end
		return slow * 3.6, tight
	end
	local kmh, tight = arcSpeed()
	check(kmh >= 59.9 and kmh < 63 and tight > r * 0.985, "guides: the path to the cursor is that arc, with its speed (" .. kmh .. " km/h, " .. tight .. " m)")
	-- set there, the section is the arc and is locked, so it keeps its radius
	mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
	check(string.find(tip(), "3 waypoints", 1, true) ~= nil and exports.lock(2) == true and exports.leading() == true, "guides: set on an arc, the section is locked, and drawing goes on")
	kmh, tight = arcSpeed()
	check(kmh >= 59.9 and tight > r * 0.985, "guides: set, it is the arc (" .. kmh .. " km/h)")
	world.cursor = { x = 700, y = 12400, z = 100 }; frame()
	click(700, 12400)
	kmh, tight = arcSpeed()
	check(kmh >= 59.9 and tight > r * 0.985, "guides: and stays it when the path goes on (" .. kmh .. " km/h)")
	-- a straight section after a straight one has its line: that one guide only
	byKey.tpp_clear.onChangeFn(1)
	click(0, 12000)
	local c = exports.spanControls()
	world.cursor = aim(c.shape1.x, c.shape1.y, c.shape1.z); frame()
	mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
	local m = exports.menuControls()
	world.cursor = aim(m["pick:straight"].x, m["pick:straight"].y, m["pick:straight"].z); frame()
	mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
	world.cursor = { x = 300, y = 12000, z = 100 }; frame()
	click(300, 12000)
	world.cursor = { x = 600, y = 12100, z = 100 }; frame()
	list = exports.guides(600, 12100)
	check(list ~= nil and #list == 1 and list[1].kind == "line" and list[1].angle == 0, "guides: a straight after a straight shows its one line (" .. (list and #list or -1) .. ")")
	exports.lead(false)
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
end

-- Rings on tracks that would lie on one another show as one; closer in, each shows.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.nodes[320] = { position = { x = 2000, y = 13000, z = 100 } }
	world.nodes[321] = { position = { x = 2030, y = 13000, z = 100 } }
	world.nodes[322] = { position = { x = 2060, y = 13000, z = 100 } }
	world.edges[290] = { roadType = 1, type = 0, node0 = 320, node1 = 321, objects = {}, tangent0 = { x = 30, y = 0, z = 0 }, tangent1 = { x = 30, y = 0, z = 0 } }
	world.edges[291] = { roadType = 1, type = 0, node0 = 321, node1 = 322, objects = {}, tangent0 = { x = 30, y = 0, z = 0 }, tangent1 = { x = 30, y = 0, z = 0 } }
	local function rings()
		local t0 = os.clock()
		while os.clock() - t0 < 0.15 do end
		frame(); frame()
		local n = 0
		for _, h in ipairs((exports.hints())) do
			if h.y == 13000 then n = n + 1 end
		end
		return n
	end
	world.eye = { x = 2030, y = 12900, z = 400 }
	world.cursor = { x = 2034, y = 13010, z = 100 }
	check(rings() == 3, "rings: close in, each node of the track has its ring")
	local camera = api.gui.camera
	local height = camera.getHeightAboveTerrain
	camera.getHeightAboveTerrain = function() return 2000 end
	world.cursor = { x = 2035, y = 13010, z = 100 }
	local far = rings()
	camera.getHeightAboveTerrain = height
	local first = (exports.hints())[1]
	check(far == 1 and first.x == 2030, "rings: from far away those that would lie on one another are one, the one nearest to the cursor (" .. far .. ")")
	-- with more nodes in reach than rings are drawn, the nearest ones have theirs
	camera.getHeightAboveTerrain = function() return 300 end
	for k = 1, 60 do
		world.nodes[2000 + k] = { position = { x = 2100 - k, y = 13070, z = 100 } }
		world.nodes[3000 + k] = { position = { x = 2100 - k, y = 13071, z = 100 } }
		world.edges[2000 + k] = { roadType = 1, type = 0, node0 = 2000 + k, node1 = 3000 + k, objects = {}, tangent0 = { x = 0, y = 1, z = 0 }, tangent1 = { x = 0, y = 1, z = 0 } }
	end
	world.cursor = { x = 2030, y = 13004, z = 100 }
	rings()
	local nearestShown = false
	for _, h in ipairs((exports.hints())) do
		if h.x == 2030 and h.y == 13000 then nearestShown = true end
	end
	check(nearestShown, "rings: with very many nodes in reach, the one at the cursor still has its ring")
	camera.getHeightAboveTerrain = height
	for k = 1, 60 do world.nodes[2000 + k], world.nodes[3000 + k], world.edges[2000 + k] = nil, nil, nil end
	world.edges[290], world.edges[291], world.nodes[320], world.nodes[321], world.nodes[322] = nil, nil, nil, nil, nil
	world.eye = eye
	byKey.tpp_clear.onChangeFn(1)
end

-- The signs of a section: one from far away, and closer in the stretches that differ in speed as well.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 300, y = 13800, z = 1500 }
	click(0, 14000); click(300, 14000); click(420, 14150); click(420, 14500)
	world.cursor = nil
	local camera = api.gui.camera
	local height = camera.getHeightAboveTerrain
	camera.getHeightAboveTerrain = function() return 2000 end
	local t0 = os.clock()
	while os.clock() - t0 < 0.1 do end
	local far = #parts(frame()).EdgeRenderable.edges
	camera.getHeightAboveTerrain = function() return 200 end
	t0 = os.clock()
	while os.clock() - t0 < 0.1 do end
	frame()
	local close = #parts(frame()).EdgeRenderable.edges
	camera.getHeightAboveTerrain = height
	check(close > far + 30, "signs: closer in, a section shows the speeds of its stretches too (" .. close .. " against " .. far .. ")")
	world.eye = eye
	byKey.tpp_clear.onChangeFn(1)
end

-- Drawing on from a raised waypoint keeps its height; a button at that waypoint puts the next one on the ground.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 300, y = 14800, z = 1500 }
	exports.lead(true)
	click(0, 15000); click(300, 15000)
	check(exports.pathControls().drop == nil, "down: no button at a waypoint on the ground")
	byKey.tpp_raise.onChangeFn(1); byKey.tpp_raise.onChangeFn(1)
	frame()
	local row = exports.pathControls()
	check(row.drop ~= nil and near(row.drop.z, row.build.z, 1e-6), "down: a button in the row at a raised waypoint, while drawing")
	world.cursor = { x = 700, y = 15000, z = 100 }; frame()
	local nodes = exports.plan().nodes
	local up = nodes[#nodes].z
	check(up > 100.5, "down: (the path to the cursor keeps the height: " .. up .. ")")
	row = exports.pathControls()
	world.cursor = aim(row.drop.x, row.drop.y, row.drop.z); frame()
	check(string.find(hint(), "on the ground", 1, true) ~= nil, "down: the button says what it does (" .. hint() .. ")")
	mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
	check(string.find(tip(), "2 waypoints", 1, true) ~= nil and exports.leading() == true, "down: a click sets nothing and drawing goes on")
	world.cursor = { x = 700, y = 15000, z = 100 }; frame()
	nodes = exports.plan().nodes
	check(near(nodes[#nodes].z, 100, 0.01), "down: the path to the cursor comes down to the ground (" .. nodes[#nodes].z .. ")")
	click(700, 15000)
	nodes = exports.plan().nodes
	check(string.find(tip(), "3 waypoints", 1, true) ~= nil and near(nodes[#nodes].z, 100, 0.01) and exports.pathControls().drop == nil, "down: set, the waypoint is on the ground, and the button is gone")
	exports.lead(false)
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
end

-- Docking: beside a switch the next track, and of two nodes close together the open end.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 3000, y = 15800, z = 600 }
	local function track(id, a, b)
		world.edges[id] = { roadType = 1, type = 0, node0 = a, node1 = b, objects = {},
			tangent0 = { x = world.nodes[b].position.x - world.nodes[a].position.x, y = 0, z = 0 },
			tangent1 = { x = world.nodes[b].position.x - world.nodes[a].position.x, y = 0, z = 0 } }
	end
	-- one track with a node in its middle (the switch), and a second track 5 m beside it without one there
	world.nodes[400] = { position = { x = 2900, y = 16000, z = 100 } }
	world.nodes[401] = { position = { x = 3000, y = 16000, z = 100 } }
	world.nodes[402] = { position = { x = 3100, y = 16000, z = 100 } }
	world.nodes[403] = { position = { x = 2900, y = 16005, z = 100 } }
	world.nodes[404] = { position = { x = 3100, y = 16005, z = 100 } }
	track(390, 400, 401); track(391, 401, 402); track(392, 403, 404)
	exports.lead(false)
	click(3000, 16005)
	check(string.find(details(frame()), "Waypoint 1: docked", 1, true) ~= nil, "dock: on the track beside a switch the waypoint docks")
	click(3050, 16200)
	local first = exports.plan().nodes[1]
	check(near(first.y, 16005, 0.01) and near(first.x, 3000, 0.01), "dock: to that track, not to the switch 5 m away (" .. first.x .. ", " .. first.y .. ")")
	byKey.tpp_clear.onChangeFn(1)
	click(3001, 16001)
	click(3050, 15800)
	first = exports.plan().nodes[1]
	check(near(first.y, 16000, 0.01) and near(first.x, 3000, 0.01), "dock: near the switch on its own track, to the switch")
	byKey.tpp_clear.onChangeFn(1)
	-- the end of a station's track: a node and, 4 m on, the open end
	world.nodes[410] = { position = { x = 2900, y = 16100, z = 100 } }
	world.nodes[411] = { position = { x = 3000, y = 16100, z = 100 } }
	world.nodes[412] = { position = { x = 3004, y = 16100, z = 100 } }
	track(395, 410, 411); track(396, 411, 412)
	click(3001.5, 16100.5)
	click(3100, 16150)
	first = exports.plan().nodes[1]
	check(near(first.x, 3004, 0.01), "dock: of two nodes close together, to the open end (" .. first.x .. ")")
	byKey.tpp_clear.onChangeFn(1)
	click(2998, 16100.5)
	click(3000, 16300)
	first = exports.plan().nodes[1]
	check(near(first.x, 3000, 0.01), "dock: clearly nearer to the other node, to that one (" .. first.x .. ")")
	byKey.tpp_clear.onChangeFn(1)
	for _, id in ipairs({ 390, 391, 392, 395, 396 }) do world.edges[id] = nil end
	for id = 400, 412 do world.nodes[id] = nil end
	world.eye = eye
end

-- A dock on a track keeps a little distance to the signals of that track.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye, objects = world.eye, world.objects
	world.eye = { x = 3000, y = 16800, z = 600 }
	world.nodes[420] = { position = { x = 2900, y = 17000, z = 100 } }
	world.nodes[421] = { position = { x = 3100, y = 17000, z = 100 } }
	world.edges[397] = { roadType = 1, type = 0, node0 = 420, node1 = 421, objects = { { 520, 2 } },
		tangent0 = { x = 200, y = 0, z = 0 }, tangent1 = { x = 200, y = 0, z = 0 } }
	world.objects = { [520] = { object = { param = 0.5 }, list = { signals = { { type = 0 } } } } }
	exports.lead(false)
	-- right at the signal, a little after it: the dock is 4.4 m after it
	click(3001, 17000)
	click(3050, 17200)
	local first = exports.plan().nodes[1]
	check(near(first.y, 17000, 0.01) and near(first.x, 3004.4, 0.05), "signal: a dock right after a signal keeps its distance (" .. first.x .. ")")
	byKey.tpp_clear.onChangeFn(1)
	click(2999, 17000)
	click(2950, 17200)
	first = exports.plan().nodes[1]
	check(near(first.x, 2995.6, 0.05), "signal: and one right before it, on its side (" .. first.x .. ")")
	byKey.tpp_clear.onChangeFn(1)
	-- away from the signal the dock is where the cursor is
	click(3030, 17000)
	click(3050, 17200)
	first = exports.plan().nodes[1]
	check(near(first.x, 3030, 0.05), "signal: away from it the dock is under the cursor (" .. first.x .. ")")
	byKey.tpp_clear.onChangeFn(1)
	world.edges[397], world.nodes[420], world.nodes[421] = nil, nil, nil
	world.objects, world.eye = objects, eye
end

-- A long path: how long the mod's own work takes, and that it holds back when that is long.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 4000, y = 19000, z = 3000 }
	exports.lead(false)
	for i = 0, 39 do
		local c0 = os.clock()
		click(i * 200, 20000 + (i % 2) * 150)
		if os.getenv("BTP_TIMES") then realPrint(string.format("  click %d: %.0f ms (plan %.1f, drawing %.1f)", i + 1, (os.clock() - c0) * 1000, (exports.perf().last.plan or 0) * 1000, (exports.perf().last.drawing or 0) * 1000)) end
	end
	world.cursor = nil; frame()
	check(string.find(tip(), "40 waypoints", 1, true) ~= nil, "perf: (a path of 40 waypoints)")
	-- a waypoint in its middle is dragged, frame by frame
	exports.pace(true)
	world.cursor = { x = 4000, y = 20000, z = 100 }
	mouse(T.Pressed, 0)
	frame()
	exports.perf().sum, exports.perf().count, exports.perf().held = {}, {}, 0
	local t1 = os.clock()
	for k = 1, 60 do
		world.cursor = { x = 4000 + k, y = 20000 - k * 3, z = 100 }
		frame()
	end
	local perf = exports.perf()
	realPrint(string.format("  long path: 40 waypoints, %d pieces, %d lines | plan %.1f ms x%d, drawing %.1f ms x%d | 60 frames in %.0f ms, held back %d",
		#exports.plan().edges, perf.lines or 0, (perf.sum.plan or 0) / math.max(1, perf.count.plan or 0) * 1000, perf.count.plan or 0,
		(perf.sum.drawing or 0) / math.max(1, perf.count.drawing or 0) * 1000, perf.count.drawing or 0, (os.clock() - t1) * 1000, perf.held or 0))
	check(perf.last.plan ~= nil and perf.last.drawing ~= nil, "perf: planning and drawing are timed")
	check((perf.held or 0) > 0, "perf: on a long path a dragged waypoint is not planned anew in every frame")
	mouse(T.Released, 0); frame()
	local at
	for _, node in ipairs(exports.plan().nodes) do if node.waypoint == 21 then at = node end end
	check(at ~= nil and near(at.x, 4060, 0.01) and near(at.y, 19820, 0.01), "perf: and it is where the mouse let it go (" .. tostring(at and at.x) .. ", " .. tostring(at and at.y) .. ")")
	exports.pace(false)
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
end

for _, line in ipairs(printed) do check(string.find(line, "failed", 1, true) == nil, "log: " .. line) end
check(#printed >= 4, "log: build lines written")
realPrint(string.format("%d checks, %d failures", checks, failures))

-- A scene for a picture of the overlay (tests/render.py): only when the runner asks for it.
if rawget(_G, "SCENE") then
	byKey.tpp_clear.onChangeFn(1)
	world.year = 1950
	world.eye = SCENE.eye
	click(0, 9000); click(150, 9030); click(330, 9000); click(480, 9040)
	click(150, 9030)
	for _ = 1, 9 do byKey.tpp_raise.onChangeFn(1) end
	choose(2, "bridge")
	choose(3, "straight")
	-- the raised waypoint is taken at its ring, 9 m above its ground spot
	world.cursor = aim(150, 9030, 109)
	mouse(T.Pressed, 0); mouse(T.Released, 0)
	-- The picture can show the menu of a section: SCENE.menu = { section, "span" or "shape" }.
	if SCENE.menu ~= nil and SCENE.menu[2] == "lead" then
		-- Drawing goes on: the path runs to the cursor, which then rests on a waypoint.
		exports.lead(true)
		click(600, 9010)
		world.cursor = { x = 720, y = 9060, z = 100 }; frame()
		world.cursor = aim(600, 9010, 100); frame()
	elseif SCENE.menu ~= nil and SCENE.menu[2] == "guides" then
		-- Drawing goes on, with the cursor in the open: the guides show.
		exports.lead(true)
		world.cursor = nil; frame()
		local go = exports.pathControls().continue
		world.cursor = aim(go.x, go.y, go.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		local nodes = exports.plan().nodes
		local tail = nodes[#nodes]
		local count = 0
		for _, node in ipairs(nodes) do if node.waypoint then count = node.waypoint end end
		exports.setShape(count, "curve")
		world.cursor = { x = tail.x + 150, y = tail.y + 20, z = 100 }; frame()
		world.cursor = { x = tail.x + 150 + SCENE.menu[1], y = tail.y + SCENE.menu[1], z = 100 }; frame()
	elseif SCENE.menu ~= nil and SCENE.menu[2] == "lock" then
		-- A locked section: only its lock beside it.
		exports.lock(SCENE.menu[1], true)
		world.cursor = nil
		frame()
	elseif SCENE.menu ~= nil then
		hover(SCENE.menu[1], SCENE.menu[2])
	else
		world.cursor = nil
		frame()
	end
	local out = {}
	for _, e in ipairs(parts(frame()).EdgeRenderable.edges) do
		local g = e.geometry
		local c = e.colors[1]
		if g.straight then
			out[#out + 1] = { "L", g.straight.pos[1].x, g.straight.pos[1].y, g.height.x, g.straight.pos[2].x, g.straight.pos[2].y, g.height.y, e.width, c.x, c.y, c.z, c.w }
		else
			out[#out + 1] = { "A", g.arc.center.x, g.arc.center.y, g.height.x, g.arc.radius, 0, 0, e.width, c.x, c.y, c.z, c.w }
		end
	end
	rawset(_G, "SCENE_OUT", out)
	exports.lead(false)
end
-- Underground view: the toolbar switch adds the game's layer with the underground mode on.
do
	check(byKey.undergroundMode ~= nil and byKey.undergroundMode.defaultIndex == 2, "underground: the switch is in the toolbar, off at first")
	local plainLayer = parts(frame()).LayerConfig
	check(plainLayer ~= nil and plainLayer.config.undergroundMode == nil, "underground: off, the layer leaves the ground as it is")
	-- contour lines, always: the game's own levels and colours
	local lines = plainLayer and plainLayer.config.contours and plainLayer.config.contours.contours or {}
	check(#lines == 2 and lines[1].level == 5 and lines[2].level == 25 and lines[2].thickness == 2 and lines[1].fadeDistance == 900 and lines[1].color.x == 0.1,
		"contours: the game's contour lines are on the ground while the tool is open (" .. #lines .. ")")
	byKey.undergroundMode.onChangeFn(1)
	local layer = parts(frame()).LayerConfig
	check(layer ~= nil and layer.config.undergroundMode == true, "underground: on, the layer shows what is under the ground")
	check(layer ~= nil and layer.config.contours ~= nil and #layer.config.contours.contours == 2, "contours: with the underground view too")
	byKey.undergroundMode.onChangeFn(2)
	check(parts(frame()).LayerConfig.config.undergroundMode == nil, "underground: off again")
end
-- What a path holds on to is taken away while the tool is closed: opened again, the path lets go
-- of it and asks the game nothing about what is gone.
if rawget(_G, "SCENE") == nil then
	byKey.tpp_clear.onChangeFn(1)
	exports.lead(false)
	world.nodes[9101] = { position = { x = -100, y = 17000, z = 100 } }
	world.nodes[9102] = { position = { x = 0, y = 17000, z = 100 } }
	world.edges[9103] = { roadType = 1, node0 = 9101, node1 = 9102, objects = {}, tangent0 = { x = 100, y = 0, z = 0 }, tangent1 = { x = 100, y = 0, z = 0 } }
	click(0, 17000); frame(); click(3000, 17000)
	frame()
	check(#exports.points() == 2 and exports.points()[1].snap ~= nil and exports.points()[1].snap.node == 9102, "gone: the path starts at the end of a track")
	-- The tool is closed: the game takes the action down. When it is put up again, the game draws it
	-- before the mod has taken a step: nothing of the old preview may be shown then, for what it
	-- names may be gone (that brought the game down).
	local before = parts(frame())
	check(before.ProposalViewer ~= nil, "gone: the path has a preview while the tool is open")
	before.ProposalViewer.onCreateProposalData({ costs = 1, errorState = { messages = { "Collision" } }, collisionInfo = { collisionEntities = { { entity = 9103 } } } })
	instances[1].unmount()
	local again = parts(actionFn())
	check(again.ProposalViewer == nil, "gone: put up again, the old preview is not shown")
	check(#(again.Selector.highlightedEntities or {}) == 0, "gone: nor is what was in its way")
	frame(); frame()
	check(parts(frame()).ProposalViewer ~= nil, "gone: after its first step the tool has a preview again")
	param.isActive = false
	frame()
	-- the node at the path's start stays behind as an empty shell, as in the game
	world.shells = { [9102] = { x = 0, y = 17000 } }
	world.nodes[9101], world.nodes[9102], world.edges[9103] = nil, nil, nil
	world.deadReads = 0
	param.isActive = true
	frame(); frame()
	world.cursor = { x = 2, y = 17001, z = 100 }
	frame()
	check(world.deadReads == 0, "gone: the game is asked nothing about what is no longer there (" .. tostring(world.deadReads) .. ")")
	check(exports.points()[1].snap == nil and #exports.points() == 2 and string.find(tip(), "2 waypoints", 1, true) ~= nil, "gone: the path lets go of the track and stays (" .. tostring(exports.points()[1].snap) .. " " .. #exports.points() .. " " .. tip() .. ")")
	-- and nothing of it reaches the game with the build
	byKey.tpp_build.onChangeFn(1)
	local usesShell = false
	local sent = world.sent[#world.sent].cmd.proposal.streetProposal
	for _, e in ipairs(sent.edgesToAdd) do usesShell = usesShell or e.comp.node0 == 9102 or e.comp.node1 == 9102 end
	check(not usesShell and world.deadReads == 0, "gone: the build names nothing that is gone")
	world.sent[#world.sent].callback({}, false)
	world.shells = nil
	byKey.tpp_clear.onChangeFn(1)
	exports.lead(true)
end
-- A path that starts from a bridge or a tunnel: its first section is a bridge or a tunnel as well.
if rawget(_G, "SCENE") == nil then
	local eye = world.eye
	world.eye = { x = 400, y = 18600, z = 500 }
	exports.lead(true)
	-- a click on a place above the ground: the cursor is on the ground behind it
	local function clickAt(x, y, z)
		local g = aim(x, y, z)
		click(g.x, g.y)
	end
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[90] = { position = { x = 0, y = 19000, z = 112 } }
	world.nodes[91] = { position = { x = 400, y = 19000, z = 112 } }
	world.edges[62] = { roadType = 1, type = 1, node0 = 90, node1 = 91, objects = {}, typeIndex = 0, tangent0 = { x = 400, y = 0, z = 0 }, tangent1 = { x = 400, y = 0, z = 0 } }
	-- from the open end of a bridge
	clickAt(400, 19000, 112)
	click(800, 19000)
	local pts = exports.points()
	check(pts[1].snap ~= nil and pts[1].seg == "bridge", "start kind: from the end of a bridge the first section is a bridge (" .. tostring(pts[1].seg) .. ")")
	check(pts[2].seg == nil, "start kind: the section after it starts on the ground (" .. tostring(pts[2].seg) .. ")")
	check(pts[2].z ~= nil and near(pts[2].z, 112), "start kind: the bridge goes on level, the next waypoint is at the height of the track (" .. tostring(pts[2].z) .. ")")
	click(1200, 19000)
	check(near(exports.points()[3].z or 0, 112), "start kind: and the one after it, as after any raised waypoint")
	-- made the ground by hand, the next waypoint is on the ground as ever
	byKey.tpp_clear.onChangeFn(1)
	clickAt(400, 19000, 112)
	exports.setSpan(1, "ground")
	click(800, 19000)
	check(exports.points()[2].z == nil, "start kind: a first section made the ground by hand comes down to the ground")
	-- chosen otherwise, it is a choice like any other and stays chosen for the next section
	byKey.tpp_clear.onChangeFn(1)
	clickAt(400, 19000, 112)
	exports.setSpan(1, "tunnel")
	click(800, 19000)
	pts = exports.points()
	check(pts[1].seg == "tunnel" and pts[2].seg == "tunnel", "start kind: a kind chosen for the first section stays chosen (" .. tostring(pts[1].seg) .. " " .. tostring(pts[2].seg) .. ")")
	-- from the middle of a tunnel
	byKey.tpp_clear.onChangeFn(1)
	world.edges[62].type = 2
	clickAt(200, 19000, 112)
	click(200, 19400)
	pts = exports.points()
	check(pts[1].snap ~= nil and pts[1].snap.kind == "edge" and pts[1].seg == "tunnel", "start kind: from the middle of a tunnel the first section is a tunnel (" .. tostring(pts[1].seg) .. ")")
	-- from a track on the ground, and where a bridge meets the ground
	byKey.tpp_clear.onChangeFn(1)
	world.edges[62].type = 0
	clickAt(400, 19000, 112)
	check(exports.points()[1].seg == nil, "start kind: from a track on the ground the first section is on the ground")
	click(400, 19400)
	check(exports.points()[2].z == nil, "start kind: and the next waypoint is on the ground")
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[92] = { position = { x = 800, y = 19000, z = 112 } }
	world.edges[63] = { roadType = 1, type = 1, node0 = 91, node1 = 92, objects = {}, typeIndex = 0, tangent0 = { x = 400, y = 0, z = 0 }, tangent1 = { x = 400, y = 0, z = 0 } }
	clickAt(400, 19000, 112)
	check(exports.points()[1].snap ~= nil and exports.points()[1].seg == nil, "start kind: where a bridge meets a track on the ground the first section is on the ground")
	-- a path that only ends on a bridge takes nothing over
	byKey.tpp_clear.onChangeFn(1)
	click(1200, 19400)
	clickAt(800, 19000, 112)
	pts = exports.points()
	check(pts[1].seg == nil and pts[2].snap ~= nil and pts[2].seg == nil, "start kind: a path that ends on a bridge takes nothing over")
	-- The line of sight: a track on a bridge is where it is seen, not over the place on the ground
	-- that the cursor is on.
	byKey.tpp_clear.onChangeFn(1)
	clickAt(800, 19000, 112)
	pts = exports.points()
	check(pts[1].snap ~= nil and pts[1].snap.node == 92 and near(pts[1].x, 800, 0.5) and near(pts[1].y, 19000, 0.5) and near(pts[1].aim or 0, 112, 0.5),
		"sight: pointed at the end of a bridge, the waypoint docks there (" .. tostring(pts[1].x) .. " " .. tostring(pts[1].y) .. " " .. tostring(pts[1].aim) .. ")")
	byKey.tpp_clear.onChangeFn(1)
	click(800, 19000)
	pts = exports.points()
	check(pts[1].snap == nil and pts[1].aim == nil and near(pts[1].x, 800) and near(pts[1].y, 19000), "sight: pointed at the ground under the bridge, it holds on to nothing")
	-- a track on the ground that passes under the bridge is taken where the cursor is on the ground
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[93] = { position = { x = 600, y = 18800, z = 100 } }
	world.nodes[94] = { position = { x = 600, y = 19200, z = 100 } }
	world.edges[64] = { roadType = 1, type = 0, node0 = 93, node1 = 94, objects = {}, typeIndex = 0, tangent0 = { x = 0, y = 400, z = 0 }, tangent1 = { x = 0, y = 400, z = 0 } }
	click(600, 19000)
	pts = exports.points()
	check(pts[1].snap ~= nil and pts[1].snap.edge == 64 and pts[1].aim == nil, "sight: under the bridge, the track on the ground is taken (" .. tostring(pts[1].snap and pts[1].snap.edge) .. ")")
	byKey.tpp_clear.onChangeFn(1)
	clickAt(600, 19000, 112)
	pts = exports.points()
	check(pts[1].snap ~= nil and pts[1].snap.edge == 63, "sight: above it, the track on the bridge is taken (" .. tostring(pts[1].snap and pts[1].snap.edge) .. ")")
	-- the waypoint that follows the cursor docks the same way
	byKey.tpp_clear.onChangeFn(1)
	click(1200, 19400)
	world.cursor = aim(800, 19000, 112); frame()
	pts = exports.points()
	check(pts[2] ~= nil and pts[2].lead and pts[2].snap ~= nil and pts[2].snap.node == 92, "sight: the path to the cursor docks on the bridge it points at")
	world.cursor = { x = 800, y = 19000, z = 100 }; frame()
	pts = exports.points()
	check(pts[2] ~= nil and pts[2].lead and pts[2].snap == nil, "sight: and not on the bridge above the place on the ground")
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[90], world.nodes[91], world.nodes[92], world.edges[62], world.edges[63] = nil, nil, nil, nil, nil
	world.nodes[93], world.nodes[94], world.edges[64] = nil, nil, nil
	world.eye = eye
end
-- A right click in the open steps back as in the game's own track tool: first out of what is in
-- hand, then out of the tool. Esc closes the tool at once, as the game does it where it does not
-- ask the tool. The path is kept.
if rawget(_G, "SCENE") == nil then
	local function wait() local t0 = os.clock(); while os.clock() - t0 < 0.06 do end end
	local function rightClick(x, y)
		world.cursor = { x = x, y = y, z = 100 }
		mouse(T.Pressed, 2); mouse(T.Released, 2)
		wait()
	end
	local eye = world.eye
	world.eye = { x = 400, y = 17600, z = 500 }
	-- a section follows the cursor: Esc closes the tool all the same
	exports.lead(true)
	byKey.tpp_clear.onChangeFn(1)
	click(0, 18000); click(600, 18000)
	world.cursor = { x = 900, y = 18100, z = 100 }; frame()
	aborted = nil
	check(exports.leading() == true, "back: a section follows the cursor")
	frame().onBack()
	check(aborted == true and string.find(exports.detailText(), "2 waypoints", 1, true) ~= nil, "back: Esc closes the tool while drawing, the path is kept")
	-- the same with right clicks in the open; one click counts once though the game tells it twice
	byKey.tpp_clear.onChangeFn(1)
	click(0, 18000); click(600, 18000)
	world.cursor = { x = 900, y = 18100, z = 100 }; frame()
	aborted = nil
	rightClick(900, 18100)
	check(aborted == nil and exports.leading() == false and string.find(exports.detailText(), "2 waypoints", 1, true) ~= nil, "back: a right click in the open stops drawing")
	rightClick(900, 18100)
	check(aborted == true and string.find(exports.detailText(), "2 waypoints", 1, true) ~= nil, "back: the next right click closes the tool, the path is kept")
	-- an open menu closes first
	aborted = nil
	check(choose(1, "bridge") ~= nil, "back: a section has its menu")
	hover(1, "span")
	check(next(exports.menuControls()) ~= nil, "back: the menu is open")
	rightClick(900, 18100)
	check(aborted == nil and next(exports.menuControls()) == nil, "back: a right click in the open closes an open menu and nothing else")
	-- a right click on a waypoint still takes that waypoint out
	rightClick(600, 18000)
	check(aborted == nil and #exports.points() == 1, "back: a right click on a waypoint takes it out and closes nothing")
	-- without a path a right click closes the tool at once
	byKey.tpp_clear.onChangeFn(1)
	frame()
	aborted = nil
	rightClick(900, 18100)
	check(aborted == true, "back: with no path a right click closes the tool")
	aborted = nil
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
	exports.lead(true)
end
-- The log: with the mod setting off, planning and a refused build write nothing.
do
	local lines, realPrint = 0, print
	world.logSetting = 1
	print = function(...) lines = lines + 1 end
	byKey.tpp_clear.onChangeFn(1)
	byKey.tpp_build.onChangeFn(1)
	frame()
	click(0, 7000); click(300, 7000)
	frame()
	print = realPrint
	world.logSetting = 2
	check(lines == 0, "log: nothing is written while the debug setting is off (" .. lines .. " lines)")
	byKey.tpp_clear.onChangeFn(1)
end
return failures
