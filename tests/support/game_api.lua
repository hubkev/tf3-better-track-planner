-- A stand-in for the game: the parts of its Lua API that the mod uses, over a small world that the
-- tests fill (world.nodes, world.edges, the cursor, the camera, the year, what was sent to build).
-- Nothing in here knows the mod: it is what the game would be to any script. A mod is made known
-- to it as to the game, by its id: where its files are (world.modFiles), its settings
-- (world.modParams), and modules that are loaded already (world.modules). See tool.lua.

-- The globals that a script makes are noted: a mod is to make none but what the game asks for.
local created = {}
setmetatable(_G, { __newindex = function(t, k, v) created[#created + 1] = k; rawset(t, k, v) end })

local function ctor(fields)
	return { new = function(a, b, c, d)
		local o = {}
		if fields then for i, f in ipairs(fields) do o[f] = ({ a, b, c, d })[i] end end
		return o
	end }
end

local world = { eye = { x = 0, y = -1500, z = 1500 }, cursor = nil, nodes = {}, edges = {}, sent = {}, events = {}, steps = {}, year = 1950, modFiles = {}, modParams = {}, modules = {} }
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
		config = { getModParams = function()
			local out = {}
			for id, params in pairs(world.modParams) do out[id] = type(params) == "function" and params() or params end
			return out
		end },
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
		-- The game's street templates: three track types, the catenary twin of one of them, a street,
		-- and a track of another mod. The game lists them without the "::" its names start with.
		streetTemplateRep = (function()
			local track = "/infrastructure/track/"
			local list = {
				[1] = { name = track .. "standard/standard.street_template", title = "Standard track", speed = 100, from = 0, add = "::" .. track .. "standard/standard_catenary.street_template" },
				[2] = { name = track .. "standard/standard_catenary.street_template", title = "Standard track with catenary", speed = 100, from = 1930, remove = "::" .. track .. "standard/standard.street_template" },
				[3] = { name = track .. "simple/simple.street_template", title = "Simple track", speed = 60, from = 0 },
				[4] = { name = track .. "high_speed/high_speed.street_template", title = "High-speed track", speed = 200, from = 1960 },
				[5] = { name = "/infrastructure/street/town_small.street_template", title = "Small street", speed = 50, from = 0, street = true },
				[6] = { name = "other_mod/narrow.street_template", title = "Narrow gauge", speed = 40, from = 0 },
			}
			return {
				getAll = function()
					local out = {}
					for id, entry in pairs(list) do out[id] = entry.name end
					return out
				end,
				find = function(name)
					for id, entry in pairs(list) do
						if name == "::" .. entry.name then return id end
					end
					return -1
				end,
				get = function(id)
					local entry = list[id]
					return { streetStyle = "style" .. id, laneConfigs = { { speed = entry.speed / 3.6 } }, trackDistance = 5, minCurveRadius = 40,
						roadType = entry.street and 0 or 1, catenaryAdd = entry.add, catenaryRemove = entry.remove,
						description = { name = entry.title, icon = "::" .. entry.name .. ".tga" },
						availability = { yearFrom = entry.from, yearTo = 0 } }
				end,
			}
		end)(),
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
	-- a file of a mod: "<mod id>::/<path below its content folder>"
	if world.modules[path] ~= nil then return world.modules[path] end
	local mod, file = string.match(path, "^([%w_]+)::/(.+%.lua)$")
	if mod ~= nil and world.modFiles[mod] ~= nil then return dofile(world.modFiles[mod] .. "/" .. file) end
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
