-- Better Track Planner: plan a track with waypoints, see it and its slope, build it in one step.
--
-- Wiring: better_track_planner.res.lua -> getDefinition below -> ACTION_CUSTOM with the recipe
-- TrackPathPlannerAction. The construction menu mounts the recipe while the entry is shown, and the
-- recipe hands the world layer (mouse, preview, tooltip) to param.setActionFn.
-- getDefinition may run in another Lua state than the recipe, so the toolbar reaches the recipe
-- through api.gui.fireReactEvent -> react.onEvent, and through getCurrentParams() on activation.
--
-- The path lives in the locals of this file, not in a recipe instance: the menu can mount several
-- instances of the recipe, and all of them work on the same path.
--
-- Plain Lua 5.1 syntax. The file creates no global variable besides data().
-- The game calls data() after it ran the file. The file also returns the same table, for a loader
-- that takes the result of the file instead.
local exports = nil

local function make()
	local MOD = "better_track_planner"
	local TAG = "[BetterTrackPlanner] "
	local RECIPE = "TrackPathPlannerAction"

	local function optional(path)
		local ok, module = pcall(ug_require, path)
		if ok then return module end
		return nil
	end

	local react = ug_require("::/gui/main/react.lua")
	local builtin = ug_require("::/gui/main/builtin.lua")
	local geo = ug_require(MOD .. "::/better_track_planner/tp_geometry.lua")
	local glyphs = ug_require(MOD .. "::/better_track_planner/tp_glyphs.lua")
	local constructionUi = optional("::/gui/construction/construction_react_util.tl")
	-- The game's own list of bridges and tunnels for the menu (icons, names, year, speed).
	local menuCategoryUtil = optional("::/gui/main/menu_category_util.tl")

	-- The log (stdout.txt of the game). A failure inside the mod is always written, each one once.
	-- Everything else is written only while the mod setting "Debug log" is on.
	-- Crossings on the ground: a section on the ground that crosses a street or another track is
	-- joined to it at a node, where the street or track is laid again in two parts. With a street that
	-- is a level crossing, with a track a crossing of tracks. The game makes both of such a node
	-- itself. (A first version closed the game, "lc.segment0 not found": a junction at the end of the
	-- street still named the street that was taken out. See junctionSettings in makeProposal.)
	local LEVEL_CROSSINGS = true
	local LOG_KEY, LOG_ON = "btp_log", 2   -- mod.json param; settings reach scripts as 1-based indices
	-- Lua allows 200 local names in one function, and this one is close: later additions live in tables.
	local N = { KEY = "btp_native", asked = false, on = false }   -- the trial of the game's own UI on the path (mod.json param)
	local D = {}                                                    -- what only the debug log uses
	local warned = {}

	-- Read on every use: it is only asked when there is a line to write, which is rare.
	-- The trial: with the mod setting on, the buttons at the end of the path and the signs for speed
	-- and slope are the game's own buttons and labels, set on the screen where their places in the
	-- world show, instead of being drawn from lines. Read once: a setting changes only with a reload.
	local function nativeUi()
		if not N.asked then
			N.asked = true
			pcall(function()
				local mine = api.engine.config.getModParams()[MOD]
				N.on = mine ~= nil and mine[N.KEY] == 2
			end)
		end
		return N.on
	end

	local function debugOn()
		local ok, on = pcall(function()
			local mine = api.engine.config.getModParams()[MOD]
			return mine ~= nil and mine[LOG_KEY] == LOG_ON
		end)
		return ok and on == true
	end

	local function warn(text)
		text = tostring(text)
		if warned[text] then return end
		warned[text] = true
		pcall(print, TAG .. text)
	end

	local function say(text)
		if debugOn() then pcall(print, TAG .. tostring(text)) end
	end

	-- The game's translation of a text (strings.json), or the text itself.
	local function tr(text)
		local ok, out = pcall(function() return _(text) end)
		if ok and type(out) == "string" and out ~= "" then return out end
		return text
	end

	-- Events from the toolbar to the recipe.
	local EV_PARAM = "TrackPathPlanner.param"

	-- Toolbar keys.
	local KEY_TRACK = "tpp_track"
	local KEY_CATENARY = "tpp_catenary"
	local KEY_SLOPE = "tpp_slope"
	local KEY_BRIDGE = "tpp_bridge"
	local KEY_TUNNEL = "tpp_tunnel"
	local KEY_UNDERGROUND = "undergroundMode"   -- the game's own key: its hotkey for the view finds it
	local undergroundLayer

	local TRACK_TYPES = { "simple", "standard", "high_speed" }
	local TRACK_LABELS = { "Simple track", "Standard track", "High-speed track" }
	-- Slider numbers are the slope limit in 1/100 %: 250 is 2.5 %. No number is as small as an index.
	local SLOPES = { 100, 150, 200, 250, 300, 350, 400, 500, 600 }
	local SLOPE_DEFAULT = 4
	-- Outside the marked bridges and tunnels: a part of the track this far above the ground is a bridge,
	-- this far below it a tunnel, metres. That is for ramps and for waypoints raised by hand.
	local BRIDGE_FROM = 4
	-- A tunnel needs ground above it: the game's own track tool starts its tunnels 9 m down. Less deep,
	-- the track runs in a cutting, also inside a marked tunnel.
	local TUNNEL_FROM = 9

	local EDGE_LENGTH = 40      -- target length of one track edge, metres
	local SNAP_MIN = 8          -- smallest reach of docking, metres; it grows with the camera height
	local SPLIT_MIN = 6         -- a dock on a track keeps this distance to the ends of that track, metres
	local HINT_MAX = 40         -- most dock hints drawn at once
	local STREET_GAP = 1.0      -- between the edge of a street and the bed of a track beside it, metres
	local CROSSING_BAND, CROSSING_END = 17.5, 2.6   -- the room a level crossing needs from the ends of its street (see faults)
	local CAMERA_PACE = 0.08    -- seconds between two redraws for a moving camera
	local LEAD_START = 7        -- the path leads to the cursor only this many marker radii away from the last waypoint
	local SIDE_ZOOM = 2         -- a waypoint snaps beside a track while a marker is at most this many track distances wide
	local FOLLOW_STEP = 45      -- a section that follows a track is led through a point every so many metres
	local HEIGHT_STEP = 1       -- metres per press of the height buttons
	local HEIGHT_GRID = 0.5     -- a height dragged at the waypoint moves in these steps, metres
	local GROUND_CATCH = 0.75   -- a height dragged this close to the ground is the ground again, metres
	-- The game's own track tool takes 12 m as the least height of a bridge over a track.
	local CLEAR_BRIDGE = 12     -- a marked bridge passes this far above what it crosses, metres
	local CLEAR_TUNNEL = 12     -- a marked tunnel passes this far below what it crosses, metres
	local SPEED_COEFFS = { 0.85, 30, 0.6 }   -- curve speed of the game's tracks, where the template tells none
	-- What is under the mouse is found by the angle, seen from the camera, between the mouse and the
	-- thing: that is its distance on the screen, at every camera angle. A waypoint ring is 0.02 wide.
	local PICK_ANGLE = 0.03     -- a press this close to a waypoint takes it, radians
	local LINE_ANGLE = 0.012    -- a press this close to the curve puts a waypoint on it, radians
	local HANDLE_LIFT = 2.5     -- the height handle floats this many marker radii above its waypoint
	local CLICK_MAX_PX = 6      -- a right click that moved further is a camera drag
	local BUILD_TIMEOUT = 20    -- seconds without an answer of the game
	local PREVIEW_PACE = 0.25   -- seconds between two track previews while a waypoint is dragged
	local HINT_PACE = 0.12      -- seconds between two looks for dock hints
	local SEGMENT_TRACK = 1     -- SegmentAndEntity.type of a track
	local SEGMENT_STREET = 0    -- and of a street

	-- ---------------------------------------------------------------- shared state

	local S = {
		-- { x, y (as placed), z (fixed height, nil: on the ground), mark ("bridge" | "tunnel": a bridge or
		-- tunnel starts or ends here), snap (dock), ex, ey, ez (in effect) }
		points = {},
		selected = nil,   -- index into points
		dragging = false,
		-- { mode = "move", ox, oy } or { mode = "height", offset } or, looking straight down,
		-- { mode = "height", flat = true, x, y, fx, fy, startZ }
		drag = nil,
		version = 0,      -- goes up with every change of the path or of a setting
		draw = 0,         -- goes up with every change that the world layer must draw
		params = {},      -- toolbar values by key
		status = nil,     -- last message of a build
		busy = false,     -- a build command is under way
		busySince = 0,
		layerUp = false,
		rmb = nil,        -- screen position of the right button press
		lastRemove = -1,
		plan = nil, planVersion = -1,
		preview = nil,    -- { proposal, id }: what the game draws as tracks
		previewVersion = -1, previewAt = -1, previewSerial = 0,
		info = nil,       -- what the game says of the preview: { id, costs, messages, entities }
		infoKey = nil,
		hints = {},       -- track nodes near the cursor
		hover = nil,      -- the dock under the cursor
		hintKey = "", hintAt = -1,
	}

	local function redraw()
		S.draw = S.draw + 1
	end

	local function bump()
		S.version = S.version + 1
		S.changedAt = os.clock()
		redraw()
	end

	local function setStatus(text)
		S.status = text
		if text ~= nil then say(text) end
		redraw()
	end

	-- ---------------------------------------------------------------- game reads

	local function vec2(x, y)
		return api.type.Vec2f.new(x, y)
	end

	local function vec3(x, y, z)
		return api.type.Vec3f.new(x, y, z)
	end

	local function plain(v)
		return { x = v.x, y = v.y, z = v.z }
	end

	local function terrainZ(x, y)
		local ok, h = pcall(function() return api.engine.terrain.getHeightAt(vec2(x, y)) end)
		if ok and type(h) == "number" then return h end
		return 0
	end

	local function cursor()
		local ok, pos = pcall(function()
			if not api.gui.mouse.hasTerrainPosition() then return nil end
			local p = api.gui.mouse.getTerrainPosition()
			return { x = p.x, y = p.y, z = p.z }
		end)
		if ok then return pos end
		return nil
	end

	-- Size of the waypoint markers and of the click target, in metres: larger when the camera is far away.
	local function markerRadius()
		local ok, h = pcall(function() return api.gui.camera.getHeightAboveTerrain() end)
		if not ok or type(h) ~= "number" then return 6 end
		local r = h * 0.02
		if r < 4 then r = 4 elseif r > 40 then r = 40 end
		return r
	end

	local function snapRadius()
		return math.max(SNAP_MIN, markerRadius() * 1.5)
	end

	-- The line of sight through the mouse: from the camera through the ground under the cursor.
	-- { ox, oy, oz (camera), dx, dy, dz (unit direction) }; nil when the game does not tell the camera.
	local function mouseRay(pos)
		pos = pos or cursor()
		if pos == nil then return nil end
		local ok, ray = pcall(function()
			local eye = api.gui.camera.getEye()
			local dx, dy, dz = pos.x - eye.x, pos.y - eye.y, pos.z - eye.z
			local l = math.sqrt(dx * dx + dy * dy + dz * dz)
			if l < 1e-3 then return nil end
			return { ox = eye.x, oy = eye.y, oz = eye.z, dx = dx / l, dy = dy / l, dz = dz / l }
		end)
		if ok then return ray end
		return nil
	end

	-- The angle between the line of sight and a place, seen from the camera; nil behind the camera.
	local function rayAngle(ray, x, y, z)
		local vx, vy, vz = x - ray.ox, y - ray.oy, z - ray.oz
		local t = vx * ray.dx + vy * ray.dy + vz * ray.dz
		if t <= 1e-3 then return nil end
		local px, py, pz = vx - ray.dx * t, vy - ray.dy * t, vz - ray.dz * t
		return math.sqrt(px * px + py * py + pz * pz) / t
	end

	-- The smallest angle between the line of sight and the straight piece from a to b ({ x, y, z }),
	-- and where on the piece that is (0 at a, 1 at b); nil behind the camera.
	local function raySegment(ray, a, b)
		local ex, ey, ez = b.x - a.x, b.y - a.y, b.z - a.z
		local rx, ry, rz = ray.ox - a.x, ray.oy - a.y, ray.oz - a.z
		local bb = ray.dx * ex + ray.dy * ey + ray.dz * ez
		local c = ex * ex + ey * ey + ez * ez
		local d = ray.dx * rx + ray.dy * ry + ray.dz * rz
		local e = ex * rx + ey * ry + ez * rz
		local denom = c - bb * bb
		local u = denom > 1e-9 and (e - bb * d) / denom or 0
		if u < 0 then u = 0 elseif u > 1 then u = 1 end
		local angle = rayAngle(ray, a.x + ex * u, a.y + ey * u, a.z + ez * u)
		return angle, u
	end

	-- The height at which the line of sight passes the upright line through (x, y); nil when looking
	-- straight down, where every height is on the line of sight.
	local function heightOnUpright(ray, x, y)
		local denom = 1 - ray.dz * ray.dz
		if denom < 0.03 then return nil end
		local rx, ry, rz = ray.ox - x, ray.oy - y, ray.oz
		local d = ray.dx * rx + ray.dy * ry + ray.dz * rz
		return (ray.dz * d - rz) / -denom
	end

	local function isTrack(edge)
		local ok, yes = pcall(function() return edge.roadType == api.type.enum.RoadType.TRACK end)
		return ok and yes == true
	end

	local function component(id, kind)
		return api.engine.getComponent(id, api.type.ComponentType[kind])
	end

	local function trackEdgesAt(node)
		local ok, list = pcall(function() return api.engine.system.streetSystem.getNodeTrackSegments(node) end)
		if ok and list ~= nil then return list end
		return {}
	end

	-- The ends and tangents of an existing edge, as plain tables.
	local function edgeCurve(edge)
		local n0, n1 = component(edge.node0, "BASE_NODE"), component(edge.node1, "BASE_NODE")
		if n0 == nil or n1 == nil then return nil end
		return plain(n0.position), plain(edge.tangent0), plain(n1.position), plain(edge.tangent1)
	end

	-- The signals on a track, each { id, kind, u (its place along the edge, 0 to 1) }: such a track can
	-- still be laid again in parts, each signal going with the part it stands on, under its own id, as
	-- the game's tool does when it cuts a track between its signals. nil if anything else stands on the
	-- edge (a stop, a sign, a waypoint that lines name) or a signal cannot be read: that edge is left
	-- alone. The place is taken from where the signal stands in the world, if that can be read, so it
	-- does not matter from which end the game counts.
	local function signalsOn(edge)
		local out = {}
		local objects = edge.objects
		if objects == nil or #objects == 0 then return out end
		if not isTrack(edge) then return nil end
		local ok, good = pcall(function()
			local SIGNAL = api.type.enum.EdgeObjectType.SIGNAL
			local WAYPOINT = api.type.Signal.Type.WAYPOINT
			local p0, t0, p1, t1 = edgeCurve(edge)
			for k = 1, #objects do
				local o = objects[k]
				if o[2] ~= SIGNAL then return false end
				local c = component(o[1], "EDGE_OBJECT")
				local list = component(o[1], "SIGNAL_LIST")
				if c == nil or list == nil or list.signals == nil or #list.signals == 0 then return false end
				for i = 1, #list.signals do
					if list.signals[i].type == WAYPOINT then return false end
				end
				local u
				local t = c.transf
				if p0 ~= nil and t ~= nil and type(t[13]) == "number" then
					u = geo.nearestOnEdge(p0, t0, p1, t1, t[13], t[14])
				elseif type(c.param) == "number" then
					u = c.param
				else
					return false
				end
				out[#out + 1] = { id = o[1], kind = o[2], u = u }
			end
			return true
		end)
		if ok and good then return out end
		return nil
	end

	-- For every track at the node: the unit direction in which that track would go on beyond the
	-- node, with the slope in that direction.
	local function exitsOfNode(node)
		local exits = {}
		for _, id in ipairs(trackEdgesAt(node)) do
			local edge = component(id, "BASE_EDGE")
			if edge ~= nil then
				local t, sign = edge.tangent1, 1
				if edge.node0 == node then t, sign = edge.tangent0, -1 end
				local l = math.sqrt(t.x * t.x + t.y * t.y)
				if l > 1e-6 then
					exits[#exits + 1] = { x = sign * t.x / l, y = sign * t.y / l, slope = sign * t.z / l }
				end
			end
		end
		return exits
	end

	-- Where a path can join the tracks near (x, y): the nearest track node within radius, else the
	-- nearest point of a track without signals. { kind = "node", node } or { kind = "edge", edge, u },
	-- both with x, y, z and the exits (see exitsOfNode). nil when no track is in reach.
	local function dockAt(x, y, radius)
		local ok, found = pcall(function()
			local octree = api.engine.util.octree
			local best, bestD
			for _, id in ipairs(octree.findEntitiesInCircle(vec2(x, y), radius, api.type.ComponentType.BASE_NODE) or {}) do
				local comp = component(id, "BASE_NODE")
				if comp ~= nil then
					local p = comp.position
					local d = math.sqrt((p.x - x) * (p.x - x) + (p.y - y) * (p.y - y))
					if d <= radius and (bestD == nil or d < bestD) then
						local exits = exitsOfNode(id)
						if #exits > 0 then
							best, bestD = { kind = "node", node = id, x = p.x, y = p.y, z = p.z, exits = exits }, d
						end
					end
				end
			end
			if best ~= nil then return best end
			for _, id in ipairs(octree.findEntitiesInCircle(vec2(x, y), radius, api.type.ComponentType.BASE_EDGE) or {}) do
				local edge = component(id, "BASE_EDGE")
				-- A track with a stop or a waypoint on it is not split. Signals go with their part.
				if edge ~= nil and isTrack(edge) and signalsOn(edge) ~= nil then
					local p0, t0, p1, t1 = edgeCurve(edge)
					if p0 ~= nil then
						local u, d = geo.nearestOnEdge(p0, t0, p1, t1, x, y)
						local length = geo.edgeLength(p0, t0, p1, t1)
						if d <= radius and (bestD == nil or d < bestD) and u * length >= SPLIT_MIN and (1 - u) * length >= SPLIT_MIN then
							local pos, der = geo.edgeAt(p0, t0, p1, t1, u)
							local l = math.sqrt(der.x * der.x + der.y * der.y)
							if l > 1e-6 then
								local dx, dy, slope = der.x / l, der.y / l, der.z / l
								best, bestD = {
									kind = "edge", edge = id, u = u, x = pos.x, y = pos.y, z = pos.z,
									exits = { { x = dx, y = dy, slope = slope }, { x = -dx, y = -dy, slope = -slope } },
								}, d
							end
						end
					end
				end
			end
			return best
		end)
		if ok then return found end
		warn("dock search failed: " .. tostring(found))
		return nil
	end

	-- The track nodes within radius of (x, y): where a path can start or end without splitting a track.
	local function trackNodesNear(x, y, radius)
		local out = {}
		pcall(function()
			for _, id in ipairs(api.engine.util.octree.findEntitiesInCircle(vec2(x, y), radius, api.type.ComponentType.BASE_NODE) or {}) do
				if #out >= HINT_MAX then break end
				if #trackEdgesAt(id) > 0 then
					local comp = component(id, "BASE_NODE")
					if comp ~= nil then
						local p = comp.position
						out[#out + 1] = { node = id, x = p.x, y = p.y, z = p.z }
					end
				end
			end
		end)
		return out
	end

	-- ---------------------------------------------------------------- bridges, tunnels, track types

	-- The choices of the game's own track tool: "none" first, then what the year offers for rails.
	-- Each has id (the type's id, -1 for none), name, iconPath, speedLimit. Second result: the index
	-- of the fastest one, the default. nil when the game's list is not at hand.
	local function structureObjects(rep, kind)
		if menuCategoryUtil == nil then return nil end
		local ok, objects, best = pcall(function()
			local out = { menuCategoryUtil.createNoObject(kind) }
			local rail = api.type.enum.Carrier.RAIL
			for _, object in ipairs(menuCategoryUtil.getAvailableObjectsSorted(rep, api.engine.util.getYear())) do
				for _, carrier in ipairs(object.carriers or {}) do
					if carrier == rail then
						out[#out + 1] = object
						break
					end
				end
			end
			local bestIndex
			for i, object in ipairs(out) do
				if object.id >= 0 and object.isAutoSelectable ~= false
					and (bestIndex == nil or (object.speedLimit or 0) > (out[bestIndex].speedLimit or 0)) then
					bestIndex = i
				end
			end
			return out, bestIndex
		end)
		if ok then return objects, best end
		warn("list of " .. kind .. " types failed: " .. tostring(objects))
		return nil
	end

	-- The id of the bridge or tunnel type to build with, -1 for none.
	local function structureId(key, rep, kind)
		local v = S.params[key]
		if type(v) == "number" then return math.floor(v + 0.5) end
		local objects, best = structureObjects(rep, kind)
		if objects ~= nil then
			local object = objects[best or 2] or objects[1]
			return object and object.id or -1
		end
		-- Without the game's list: the first type that is not the placeholder.
		local id = -1
		pcall(function()
			local ids = {}
			for typeId, name in pairs(rep.getAll()) do
				if string.find(tostring(name), "placeholder", 1, true) == nil then ids[#ids + 1] = typeId end
			end
			table.sort(ids)
			if ids[1] ~= nil then id = ids[1] end
		end)
		return id
	end

	local function availableIn(template, year)
		local ok, yes = pcall(function()
			local a = template.availability
			if a == nil then return true end
			local from, to = a.yearFrom or 0, a.yearTo or 0
			return (from == 0 or year >= from) and (to == 0 or year < to)
		end)
		return not ok or yes
	end

	-- The track template of the toolbar choice, or the nearest simpler one that the year offers.
	-- Results: resource name, template, index into TRACK_TYPES.
	local function trackTemplate()
		local year = api.engine.util.getYear()
		local wanted = S.params[KEY_TRACK] or 2
		if TRACK_TYPES[wanted] == nil then wanted = 2 end
		local catenary = (S.params[KEY_CATENARY] or 1) == 2
		for typeIndex = wanted, 1, -1 do
			local base = "::/infrastructure/track/" .. TRACK_TYPES[typeIndex] .. "/" .. TRACK_TYPES[typeIndex]
			local names = { base .. ".street_template" }
			if catenary then table.insert(names, 1, base .. "_catenary.street_template") end
			for _, name in ipairs(names) do
				local id = api.res.streetTemplateRep.find(name)
				if id ~= nil and id >= 0 then
					local template = api.res.streetTemplateRep.get(id)
					if availableIn(template, year) then return name, template, typeIndex end
				end
			end
		end
		error(tr("No track type is available in this year."), 0)
	end

	-- ---------------------------------------------------------------- path

	local function isEnd(index)
		return index == 1 or index == #S.points
	end

	-- The lead: while a path is being drawn, its last waypoint is not set yet but follows the cursor,
	-- so the path shows where the next click would take it, as the game's own track tool does. It is
	-- the last entry of S.points, marked `lead`. S.leading says that drawing goes on: from a click in
	-- the open that sets a waypoint at the end, until a right click in the open, a waypoint docked to
	-- a track, or the build. The lead is never selected, picked or built.
	local LEAD = true
	local function leadIndex()
		local n = #S.points
		return n > 0 and S.points[n].lead and n or nil
	end
	local function realCount()
		return #S.points - (leadIndex() ~= nil and 1 or 0)
	end
	local function dropLead()
		local i = leadIndex()
		if i == nil then return false end
		table.remove(S.points, i)
		-- No section follows the last waypoint: what the lead proposed for it goes with the lead.
		local tail = S.points[#S.points]
		if tail ~= nil then tail.follow = nil end
		bump()
		return true
	end

	-- Where each waypoint is in effect: an end sits on its dock, every other waypoint at its fixed height or on the ground.
	-- ---------------------------------------------------------------- beside an existing track

	-- The distance between the middles of two tracks side by side, for the chosen kind of track.
	local function trackDistance()
		local d = 5
		pcall(function()
			local _, template = trackTemplate()
			if type(template.trackDistance) == "number" and template.trackDistance > 0 then d = template.trackDistance end
		end)
		return d
	end

	-- The tracks near (x, y): { id, p0, t0, p1, t1 } each.
	-- Half the width of a street: its lanes lie side by side, from left to right, so their widths
	-- add up. (A lane's `offset` is not its place across the street: taking it so put the track on
	-- the street's edge.) Said once for each street in the debug log.
	local widthSaid = {}
	local function halfWidth(edge, id)
		local half, count = 0, 0
		pcall(function()
			local lanes = edge.laneConfigs
			local sum, reach = 0, 0
			for k = 1, #lanes do
				local lane = lanes[k]
				local width = type(lane.width) == "number" and lane.width or 0
				sum = sum + width
				if type(lane.offset) == "number" then reach = math.max(reach, math.abs(lane.offset) + width / 2) end
				count = count + 1
			end
			half = math.max(sum / 2, reach)
		end)
		local known = half > 0
		if not known then half = 6 end
		if id ~= nil and not widthSaid[id] and debugOn() then
			widthSaid[id] = true
			say(string.format("street %s: half width %.1f m %s", tostring(id), half, known and ("from " .. count .. " lanes") or "(lanes not readable, assumed)"))
		end
		return half
	end

	-- The tracks and the streets on the ground around (x, y), each with the distance at which a track
	-- beside it lies: one track distance from a track, from a street its half width and half a track
	-- distance, and STREET_GAP between the two.
	local function tracksAround(x, y, radius)
		local out = {}
		local td = trackDistance()
		for _, id in ipairs(api.engine.util.octree.findEntitiesInCircle(vec2(x, y), radius, api.type.ComponentType.BASE_EDGE) or {}) do
			local edge = component(id, "BASE_EDGE")
			if edge ~= nil then
				local track = isTrack(edge)
				local p0, t0, p1, t1 = edgeCurve(edge)
				if p0 ~= nil and (track or edge.type == api.type.enum.BaseEdgeType.NORMAL) then
					out[#out + 1] = {
						id = id, p0 = p0, t0 = t0, p1 = p1, t1 = t1, track = track,
						d = track and td or halfWidth(edge, id) + td / 2 + STREET_GAP,
					}
				end
			end
		end
		return out
	end

	-- The place beside an existing track or street that a waypoint at (x, y) snaps to: to its left or
	-- right, whichever side (x, y) is on, at the distance a track beside it lies (see tracksAround).
	-- Only within half a track distance of that place, where no other track or street lies yet, and
	-- only when the camera is close enough to tell the sides apart (`always` skips that).
	-- { kind = "side", edge, u, sign (1: left of the edge's own direction), x, y, z, tx, ty, slope, d,
	-- street (true beside a street) }.
	local function sideAt(x, y, always)
		local td = trackDistance()
		if not always and markerRadius() > td * SIDE_ZOOM then return nil end
		local ok, found = pcall(function()
			local tracks = tracksAround(x, y, td * 1.5 + 60)
			local best
			for _, t in ipairs(tracks) do
				local u, dist = geo.nearestOnEdge(t.p0, t.t0, t.p1, t.t1, x, y)
				local pos, der = geo.edgeAt(t.p0, t.t0, t.p1, t.t1, u)
				local l = math.sqrt(der.x * der.x + der.y * der.y)
				if l > 1e-6 then
					local tx, ty = der.x / l, der.y / l
					-- Beside it, not beyond its end, and about where a track beside it lies. Of two that
					-- fit, a track before a street, then the nearer.
					local along = (x - pos.x) * tx + (y - pos.y) * ty
					local off = math.abs(dist - t.d)
					if math.abs(along) < 1 and off <= td * 0.5
						and (best == nil or (t.track and not best.track) or (t.track == best.track and off < best.off)) then
						best = { id = t.id, u = u, off = off, track = t.track, d = t.d, x = pos.x, y = pos.y, z = pos.z, tx = tx, ty = ty, slope = der.z / l }
					end
				end
			end
			if best == nil then return nil end
			local sign = ((x - best.x) * -best.ty + (y - best.y) * best.tx) >= 0 and 1 or -1
			local px, py = best.x - best.ty * sign * best.d, best.y + best.tx * sign * best.d
			for _, t in ipairs(tracks) do
				if t.id ~= best.id then
					-- Nothing else may lie where the new track would: no track within its bed, and no
					-- street closer than this one. (The next piece of the same street or track is as far.)
					local _, dist = geo.nearestOnEdge(t.p0, t.t0, t.p1, t.t1, px, py)
					if dist < (t.track and td * 0.6 or t.d - td * 0.4) then return nil end
				end
			end
			return {
				kind = "side", edge = best.id, u = best.u, sign = sign, x = px, y = py, z = best.z,
				tx = best.tx, ty = best.ty, slope = best.slope, d = best.d, street = not best.track or nil,
			}
		end)
		if ok then return found end
		warn("search beside the track failed: " .. tostring(found))
		return nil
	end

	-- What a waypoint at (x, y) holds on to: a dock on a track (first result) or a place beside one (second).
	local function snapsAt(x, y)
		local side = sideAt(x, y)
		if side ~= nil then return nil, side end
		return dockAt(x, y, snapRadius()), nil
	end

	-- The way along the existing tracks from the place of `a` to the place of `b` (both from sideAt):
	-- a list of { id, from, to } (an edge and the stretch of it, as its own parameter), or nil.
	local function chainBetween(a, b)
		if a.edge == b.edge then
			if math.abs(a.u - b.u) < 1e-4 then return nil end
			return { { id = a.edge, from = a.u, to = b.u } }
		end
		local first = component(a.edge, "BASE_EDGE")
		if first == nil then return nil end
		-- Breadth first, edge by edge: each state is an edge and the node it is left through.
		local queue = { { id = a.edge, out = first.node1 }, { id = a.edge, out = first.node0 } }
		local seen = { [a.edge .. ":" .. tostring(first.node1)] = true, [a.edge .. ":" .. tostring(first.node0)] = true }
		local head, last = 1, nil
		while head <= #queue and #queue < 400 and last == nil do
			local state = queue[head]
			head = head + 1
			for _, id in ipairs(a.street and api.engine.system.streetSystem.getNodeSegments(state.out) or trackEdgesAt(state.out)) do
				if id ~= state.id and last == nil then
					local edge = component(id, "BASE_EDGE")
					-- Along streets only streets, along tracks only tracks.
					if edge ~= nil and isTrack(edge) == (not a.street) then
						local out = edge.node0 == state.out and edge.node1 or edge.node0
						local key = id .. ":" .. tostring(out)
						if not seen[key] then
							seen[key] = true
							local nxt = { id = id, out = out, enter = state.out, prev = state, depth = (state.depth or 0) + 1, node0 = edge.node0 }
							if id == b.edge then
								last = nxt
							elseif nxt.depth < 40 then
								queue[#queue + 1] = nxt
							end
						end
					end
				end
			end
		end
		if last == nil then return nil end
		local parts = { { id = b.edge, from = last.enter == last.node0 and 0 or 1, to = b.u } }
		local state = last.prev
		while state.prev ~= nil do
			local from = state.enter == state.node0 and 0 or 1
			table.insert(parts, 1, { id = state.id, from = from, to = 1 - from })
			state = state.prev
		end
		table.insert(parts, 1, { id = a.edge, from = a.u, to = state.out == first.node1 and 1 or 0 })
		return parts
	end

	-- A section that follows the track beside it, from the waypoint with the place `a` to the one with
	-- `b`: the points the curve is led through, each one track distance beside the track, with the
	-- track's direction, height and slope. Second and third result: whether the path runs along the
	-- edge of `a` and of `b` in the edge's own direction (1) or against it (-1). nil when the two
	-- are not beside one run of track, or on different sides of it.
	local function followVias(a, b)
		local parts = chainBetween(a, b)
		if parts == nil then return nil end
		local vias = {}
		local side, firstDir, lastDir
		for k, part in ipairs(parts) do
			local edge = component(part.id, "BASE_EDGE")
			local p0, t0, p1, t1
			if edge ~= nil then p0, t0, p1, t1 = edgeCurve(edge) end
			if p0 == nil then return nil end
			local dir = part.to >= part.from and 1 or -1
			if k == 1 then side, firstDir = a.sign * dir, dir end
			lastDir = dir
			local length = geo.edgeLength(p0, t0, p1, t1) * math.abs(part.to - part.from)
			local count = math.max(1, math.ceil(length / FOLLOW_STEP))
			for j = 1, count do
				if not (k == #parts and j == count) then
					local pos, der = geo.edgeAt(p0, t0, p1, t1, part.from + (part.to - part.from) * j / count)
					local l = math.sqrt(der.x * der.x + der.y * der.y)
					if l > 1e-6 then
						local tx, ty = der.x / l * dir, der.y / l * dir
						vias[#vias + 1] = {
							x = pos.x - ty * side * a.d, y = pos.y + tx * side * a.d, z = pos.z,
							dir = { x = tx, y = ty }, slope = der.z / l * dir, via = true,
						}
					end
				end
			end
		end
		if b.sign * lastDir ~= side then return nil end
		return vias, firstDir, lastDir
	end

	local function settle()
		for i, p in ipairs(S.points) do
			if p.side ~= nil then
				p.ex, p.ey, p.ez = p.side.x, p.side.y, p.side.z
			elseif isEnd(i) and p.snap ~= nil then
				p.ex, p.ey, p.ez = p.snap.x, p.snap.y, p.snap.z
			else
				p.ex, p.ey, p.ez = p.x, p.y, p.z or terrainZ(p.x, p.y)
			end
		end
	end

	-- The exit of a docked end that fits the path best: the one that points most toward the next waypoint.
	local function bestExit(snap, toX, toY)
		local best, bestDot
		for _, e in ipairs(snap.exits) do
			local dot = e.x * toX + e.y * toY
			if bestDot == nil or dot > bestDot then best, bestDot = e, dot end
		end
		return best
	end

	-- The sections that follow the track beside them, by the waypoint they start at: { vias, from, to }
	-- (see followVias). A section that is asked to and cannot is an ordinary curve again.
	local function follows()
		local out = {}
		for i = 1, #S.points - 1 do
			local p, q = S.points[i], S.points[i + 1]
			if p.follow then
				local vias, from, to
				if p.side ~= nil and q.side ~= nil then vias, from, to = followVias(p.side, q.side) end
				if vias ~= nil then out[i] = { vias = vias, from = from, to = to } else p.follow = nil end
			end
		end
		return out
	end

	-- The waypoints as the geometry takes them, with the points a following section is led through.
	local function geoPoints()
		local n = #S.points
		local out = {}
		local following = follows()
		for i, p in ipairs(S.points) do
			local docked = isEnd(i) and p.snap ~= nil and p.side == nil
			local g = { x = p.ex, y = p.ey, z = p.ez, straight = p.straight == true and not p.follow and i < n or nil }
			-- A waypoint on the ground gives no height inside a marked bridge or tunnel.
			g.auto = p.z == nil and not docked and p.side == nil
			g.fixed = p.z ~= nil and not docked and p.side == nil
			if p.side ~= nil and n >= 2 then
				-- Beside a track the path runs as the track does: along it or against it, as the section
				-- that follows the track says, or else as the neighbouring waypoints lie.
				local sign
				if following[i] ~= nil then
					sign = following[i].from
				elseif following[i - 1] ~= nil then
					sign = following[i - 1].to
				else
					local a, b = S.points[math.max(i - 1, 1)], S.points[math.min(i + 1, n)]
					sign = ((b.ex - a.ex) * p.side.tx + (b.ey - a.ey) * p.side.ty) >= 0 and 1 or -1
				end
				g.dir, g.slope = { x = p.side.tx * sign, y = p.side.ty * sign }, p.side.slope * sign
			elseif docked and n >= 2 then
				local other = S.points[i == 1 and 2 or n - 1]
				local e = bestExit(p.snap, other.ex - p.ex, other.ey - p.ey)
				if e ~= nil then
					-- The first waypoint leaves along the exit. The last one arrives against it.
					if i == 1 then
						g.dir, g.slope = { x = e.x, y = e.y }, e.slope
					else
						g.dir, g.slope = { x = -e.x, y = -e.y }, -e.slope
					end
				end
			end
			out[#out + 1] = g
			for _, via in ipairs(following[i] ~= nil and following[i].vias or {}) do out[#out + 1] = via end
		end
		return out
	end

	local function slopeLimit()
		local v = S.params[KEY_SLOPE]
		if type(v) ~= "number" then return SLOPES[SLOPE_DEFAULT] / 10000 end
		if SLOPES[v] ~= nil then return SLOPES[v] / 10000 end
		return v / 10000
	end

	-- The bridges and tunnels: the section after a waypoint has a kind (p.seg: nil for the ground,
	-- "bridge" or "tunnel"). Neighbouring sections of one kind are one bridge or one tunnel.
	local function sections()
		local out = {}
		local n = #S.points
		local i = 1
		while i < n do
			local kind = S.points[i].seg
			if kind ~= nil then
				local to = i + 1
				while to < n and S.points[to].seg == kind do to = to + 1 end
				out[#out + 1] = { from = i, to = to, kind = kind }
				i = to
			else
				i = i + 1
			end
		end
		return out
	end

	-- The existing tracks and streets near a stretch of the path, as curves. Not the tracks the path
	-- is docked to. For a bridge not the tunnels, for a tunnel not the bridges. For the "ground" only
	-- what can be crossed on the ground: streets and tracks on the ground with no stop, sign or signal
	-- on them.
	local function curvesNear(polyline, kind)
		local curves = {}
		local ok, err = pcall(function()
			local skip = {}
			for i, p in ipairs(S.points) do
				if isEnd(i) and p.snap ~= nil and p.side == nil then
					if p.snap.kind == "edge" then
						skip[p.snap.edge] = true
					else
						for _, id in ipairs(api.engine.system.streetSystem.getNodeSegments(p.snap.node) or {}) do skip[id] = true end
					end
				end
			end
			local types = api.type.enum.BaseEdgeType
			local seen = {}
			-- A node of a street or track that a crossing can be laid at: only two edges meet there,
			-- both of the kind of `edge` and with nothing standing on them, and they run straight
			-- through. (The game stops on a crossing at a corner.)
			local ends = {}
			local function endNode(id, edge)
				if ends[id] == nil then
					local info = false
					local node = component(id, "BASE_NODE")
					local segments = api.engine.system.streetSystem.getNodeSegments(id)
					if node ~= nil and segments ~= nil and #segments ~= 2 then
						info = { id = id, x = node.position.x, y = node.position.y, z = node.position.z, through = false, why = #segments .. " edges meet there" }
					elseif node ~= nil and segments ~= nil then
						local arms, plain = {}, true
						for k = 1, 2 do
							local e = component(segments[k], "BASE_EDGE")
							if e == nil or isTrack(e) ~= isTrack(edge) or e.type ~= types.NORMAL then
								plain = false
							else
								-- the direction in which the edge leaves the node
								local t = e.node0 == id and e.tangent0 or e.tangent1
								local sign = e.node0 == id and 1 or -1
								local length = math.sqrt(t.x * t.x + t.y * t.y)
								arms[k] = { x = sign * t.x / length, y = sign * t.y / length }
							end
						end
						local cos = plain and arms[1].x * arms[2].x + arms[1].y * arms[2].y or nil
						info = {
							id = id, x = node.position.x, y = node.position.y, z = node.position.z,
							through = plain and cos < -0.985,
							why = not plain and "a street meets a track there, or it is on a bridge or in a tunnel"
								or string.format("a corner of %.0f deg", 180 - math.deg(math.acos(math.max(-1, math.min(1, cos))))),
						}
					end
					ends[id] = info
				end
				return ends[id] or nil
			end
			local lastX, lastY
			for _, q in ipairs(polyline) do
				if lastX == nil or math.abs(q.x - lastX) + math.abs(q.y - lastY) > 30 then
					lastX, lastY = q.x, q.y
					for _, id in ipairs(api.engine.util.octree.findEntitiesInCircle(vec2(q.x, q.y), 60, api.type.ComponentType.BASE_EDGE) or {}) do
						if not seen[id] and not skip[id] then
							seen[id] = true
							local edge = component(id, "BASE_EDGE")
							if edge ~= nil and not (kind == "bridge" and edge.type == types.TUNNEL)
								and not (kind == "tunnel" and edge.type == types.BRIDGE)
								and not (kind == "ground" and edge.type ~= types.NORMAL) then
								local p0, t0, p1, t1 = edgeCurve(edge)
								local signals = {}
								if kind == "ground" then signals = signalsOn(edge) end
								if p0 ~= nil then
									curves[#curves + 1] = {
										p0 = p0, t0 = t0, p1 = p1, t1 = t1, id = id,
										-- An edge with a stop, a sign or a waypoint on it is not laid again in parts; one
										-- with signals is, but not right where a signal stands.
										blocked = signals == nil and "a stop, a sign or a waypoint stands on it" or nil,
										signals = signals,
										n0 = kind == "ground" and endNode(edge.node0, edge) or nil,
										n1 = kind == "ground" and endNode(edge.node1, edge) or nil,
										what = (isTrack(edge) and "track" or "street")
											.. (edge.type == types.TUNNEL and " tunnel" or (edge.type == types.BRIDGE and " bridge" or "")),
									}
								end
							end
						end
					end
				end
			end
		end)
		if not ok then warn("search for crossed tracks failed: " .. tostring(err)) end
		return curves
	end

	local function currentPlan()
		if S.planVersion ~= S.version then
			settle()
			-- With "no bridge" or "no tunnel" chosen, such parts stay on a dam or in a cutting.
			local from = BRIDGE_FROM
			local marked = sections()
			local bridgeId = structureId(KEY_BRIDGE, api.res.bridgeTypeRep, "Bridge")
			local tunnelId = structureId(KEY_TUNNEL, api.res.tunnelTypeRep, "Tunnel")
			-- Speed limits: of the track, of its curves, and of the bridge and tunnel types.
			local speed = { coeffs = SPEED_COEFFS }
			pcall(function()
				local _, template = trackTemplate()
				for _, lane in ipairs(template.laneConfigs) do
					if speed.max == nil or lane.speed > speed.max then speed.max = lane.speed end
				end
				local c = template.speedCoeffs
				if c ~= nil and type(c[1]) == "number" and type(c[2]) == "number" and type(c[3]) == "number" then
					speed.coeffs = { c[1], c[2], c[3] }
				end
			end)
			pcall(function() if bridgeId >= 0 then speed.bridge = api.res.bridgeTypeRep.get(bridgeId).speedLimit end end)
			pcall(function() if tunnelId >= 0 then speed.tunnel = api.res.tunnelTypeRep.get(tunnelId).speedLimit end end)
			local ok, plan = pcall(geo.plan, geoPoints(), {
				edgeLength = EDGE_LENGTH, maxSlope = slopeLimit(),
				sections = marked, clearBridge = CLEAR_BRIDGE, clearTunnel = CLEAR_TUNNEL,
				curves = curvesNear, levelCrossings = LEVEL_CROSSINGS,
				bridgeFrom = bridgeId >= 0 and from or math.huge,
				tunnelFrom = tunnelId >= 0 and TUNNEL_FROM or math.huge,
				speed = speed.max ~= nil and speed or nil,
			}, terrainZ)
			if not ok then
				warn("plan failed: " .. tostring(plan))
				plan = nil
			end
			if plan ~= nil and debugOn() then
				-- For the log: what the marked bridges and tunnels cross, once per change.
				local parts = {}
				for _, c in ipairs(plan.crossings or {}) do
					parts[#parts + 1] = string.format("%s %s at %.1f (ground %.1f), path needs %.1f, has %.1f",
						tostring(c.what), tostring(c.id), c.z, terrainZ(c.x, c.y), c.need or 0, c.have or 0)
				end
				for _, c in ipairs(plan.levelCrossings or {}) do
					parts[#parts + 1] = string.format("crossing on the ground with %s %s at %.1f (ground %.1f), %.0f deg, %s",
						tostring(c.what), tostring(c.edge), c.z, terrainZ(c.x, c.y), math.deg(math.asin(math.min(1, c.sin or 1))),
						c.node ~= nil and ("at its node " .. tostring(c.node)) or string.format("new node %.1f m and %.1f m from its ends", c.d0 or 0, c.d1 or 0))
				end
				-- The edges of the path that end at a crossing: their lengths and how they rise.
				for k, e in ipairs(plan.edges or {}) do
					local a, b = plan.nodes[e.n0], plan.nodes[e.n1]
					if a.crossing ~= nil or b.crossing ~= nil then
						local length = geo.edgeLength(a, e.t0, b, e.t1)
						parts[#parts + 1] = string.format("path edge %d at a crossing: %.1f m, %+.2f m, turns %.1f deg", k, length, b.z - a.z,
							math.deg(math.abs((math.atan2 or math.atan)(e.t0.x * e.t1.y - e.t0.y * e.t1.x, e.t0.x * e.t1.x + e.t0.y * e.t1.y))))
					end
				end
				for _, c in ipairs(plan.refusedCrossings or {}) do
					parts[#parts + 1] = string.format("NO crossing with %s %s (%s), %.0f deg, %.1f m and %.1f m from its ends",
						tostring(c.what), tostring(c.edge), tostring(c.why), math.deg(math.asin(math.min(1, c.sin or 1))), c.d0 or 0, c.d1 or 0)
				end
				local text = table.concat(parts, " | ")
				if text ~= S.crossingLog then
					S.crossingLog = text
					if text ~= "" then say("crossings: " .. text) end
				end
			end
			if plan ~= nil then
				plan.sections = marked
				-- Where the profile puts each waypoint: the end of a marked bridge is at the bridge's level.
				for _, node in ipairs(plan.nodes) do
					local p = node.waypoint and S.points[node.waypoint]
					if p then
						p.ez = node.z
						p.rest = p.z == nil and node.z or nil
					end
				end
			end
			S.plan, S.planVersion = plan, S.version
		end
		return S.plan
	end

	-- Height of a waypoint above the ground under it, metres.
	local function aboveGround(p)
		return (p.ez or p.z or 0) - terrainZ(p.ex or p.x, p.ey or p.y)
	end

	-- The waypoint under the cursor: the one nearest to the line of sight, within PICK_ANGLE. Where
	-- the game does not tell the camera, the nearest one on the map.
	local function pickPoint(pos)
		local ray = mouseRay(pos)
		if ray ~= nil then
			local best, bestA
			for i, p in ipairs(S.points) do
				local angle = p.ex ~= nil and not p.lead and rayAngle(ray, p.ex, p.ey, p.ez) or nil
				if angle ~= nil and angle <= PICK_ANGLE and (bestA == nil or angle < bestA) then best, bestA = i, angle end
			end
			return best, bestA
		end
		local flat = {}
		for i, p in ipairs(S.points) do
			if not p.lead then flat[i] = { x = p.ex or p.x, y = p.ey or p.y } end
		end
		return geo.pick(flat, pos.x, pos.y, markerRadius() * 1.5)
	end

	-- The direction from the camera to a place, on the map (unit vector), and how much longer a flat
	-- drawing there must be to look as tall as it is wide.
	local function viewBasis(x, y, z)
		local fx, fy, stretch = 0, 1, 1
		pcall(function()
			local eye = api.gui.camera.getEye()
			local dx, dy = x - eye.x, y - eye.y
			local flat = math.sqrt(dx * dx + dy * dy)
			if flat > 1e-3 then fx, fy = dx / flat, dy / flat end
			local dz = eye.z - z
			if dz > 1 then stretch = math.sqrt(flat * flat + dz * dz) / dz end
			if stretch > 2.5 then stretch = 2.5 end
		end)
		return fx, fy, stretch
	end

	-- A place on the screen-facing plane through a world position: `right` and `up` metres from it as
	-- the screen shows them. Set after the boards are defined, further down.
	local onBoard

	-- The controls that float above the selected waypoint, side by side on the screen in one level
	-- row: the height handle straight above the waypoint, right of it the button that gives up the
	-- waypoint's own height, left of it the button that takes the waypoint out. A docked waypoint has
	-- no height of its own: only the button that takes it out, straight above it.
	local function controlsAt()
		local p = S.selected and S.points[S.selected]
		if p == nil or p.ex == nil then return nil end
		local r = markerRadius()
		local up, step = r * HANDLE_LIFT, r * 2.3
		local held = p.side ~= nil or (isEnd(S.selected) and p.snap ~= nil)
		if held then return { remove = onBoard(p.ex, p.ey, p.ez, 0, up) } end
		return {
			remove = onBoard(p.ex, p.ey, p.ez, -step, up),
			handle = onBoard(p.ex, p.ey, p.ez, 0, up),
			-- Only a waypoint with a height of its own can give it up.
			reset = p.z ~= nil and onBoard(p.ex, p.ey, p.ez, step, up) or nil,
		}
	end

	-- A place in a row of buttons beside a spot of the path. The row is level on the screen, whichever
	-- way the path runs there, and its middle lies across the path's direction (dx, dy) as the screen
	-- shows it, on the side that is lower on the screen: `gap` metres between the line and the row,
	-- which is 2 * halfWidth wide and 2 * halfHeight high. So the row keeps clear of the line at every
	-- camera angle, and the signs above the line stay free. `shift` is the place in the row: metres
	-- to the right of its middle.
	local besidePath

	-- The two buttons of each section, side by side beside the path at the section's middle. "span1"
	-- for the section after the first waypoint, and so on: it shows and changes what the section is.
	-- "shape1" right of it: whether the section is a curve or straight. They stand off the line, so a
	-- click on the line there still puts a waypoint in.
	local SPAN, SHAPE = "span", "shape"
	local SPAN_BUTTON = 0.9   -- size of the buttons of a section, in marker radii
	local function numbered(control, prefix)
		if type(control) ~= "string" or string.sub(control, 1, #prefix) ~= prefix then return nil end
		return tonumber(string.sub(control, #prefix + 1))
	end
	local function spanOf(control) return numbered(control, SPAN) end
	local function shapeOf(control) return numbered(control, SHAPE) end
	local function spanControlsAt()
		local plan = currentPlan()
		if plan == nil then return nil end
		local out = {}
		-- Two buttons of SPAN_BUTTON marker radii, side by side in one level row.
		local r = markerRadius()
		local half, shift = r * SPAN_BUTTON * 0.95, r * SPAN_BUTTON * 1.05
		for _, sl in ipairs(plan.slopes or {}) do
			-- Not for the section that still follows the cursor.
			if sl.span ~= nil and S.points[sl.span + 1] ~= nil and not S.points[sl.span + 1].lead then
				out[SPAN .. sl.span] = besidePath(sl.x, sl.y, sl.z, sl.ny, -sl.nx, shift + half, half, r * 0.9, -shift)
				out[SHAPE .. sl.span] = besidePath(sl.x, sl.y, sl.z, sl.ny, -sl.nx, shift + half, half, r * 0.9, shift)
			end
		end
		return out
	end

	-- The menu of a button of a section: while the cursor is on the button, the choices stand in a row
	-- that starts on the button and runs to the right. S.menu = { name (the button), index (the
	-- waypoint the section starts at), what ("kind" or "shape") }. A choice is "pick:" and its name.
	local PICK = "pick:"
	local canFollow
	local function pickOf(control)
		if type(control) ~= "string" or string.sub(control, 1, #PICK) ~= PICK then return nil end
		return string.sub(control, #PICK + 1)
	end
	local function menuChoices()
		local menu = S.menu
		local p = menu and S.points[menu.index]
		if p == nil or S.points[menu.index + 1] == nil then return nil end
		if menu.what == "kind" then return { "ground", "bridge", "tunnel" }, p.seg or "ground" end
		local choices = { "curve", "straight" }
		-- Following a track is only on offer where the section can.
		if p.follow or canFollow(menu.index) then choices[3] = "parallel" end
		return choices, p.follow and "parallel" or (p.straight and "straight" or "curve")
	end
	-- The open menu as it stands on the screen: a list that starts on the button and runs downwards,
	-- one row for each choice with its picture and its name.
	-- { b (the board it is on), choices, current, labels, half (half a picture), row (height of a
	-- row), text (height of a digit of the writing), left, right, top, bottom (its edges on the board) }.
	local menuLayout
	-- Where the pictures of the open menu's choices are: { ["pick:bridge"] = place, ... }, their names
	-- in order, and the choice that is in force.
	local function menuControlsAt()
		local layout = menuLayout()
		if layout == nil then return nil end
		local b = layout.b
		local out = {}
		for k, name in ipairs(layout.choices) do
			local v = -(k - 1) * layout.row
			out[PICK .. name] = { x = b.x + b.ux * v, y = b.y + b.uy * v, z = b.z + b.uz * v }
		end
		return out, layout.choices, layout.current
	end

	-- The choice of the open menu that the line of sight is on: anywhere in its row, picture or name.
	local function menuUnder(ray)
		local layout = menuLayout()
		if layout == nil then return nil end
		local b = layout.b
		-- Where the line of sight meets the board: `u` to the right and `v` up from its middle.
		local nx, ny, nz = b.ry * b.uz, -b.rx * b.uz, b.rx * b.uy - b.ry * b.ux
		local along = ray.dx * nx + ray.dy * ny + ray.dz * nz
		if math.abs(along) < 1e-9 then return nil end
		local t = ((b.x - ray.ox) * nx + (b.y - ray.oy) * ny + (b.z - ray.oz) * nz) / along
		if t <= 0 then return nil end
		local px, py, pz = ray.ox + ray.dx * t - b.x, ray.oy + ray.dy * t - b.y, ray.oz + ray.dz * t - b.z
		local u, v = px * b.rx + py * b.ry, px * b.ux + py * b.uy + pz * b.uz
		if u < layout.left or u > layout.right or v > layout.top or v < layout.bottom then return nil end
		local k = math.floor(-v / layout.row + 0.5) + 1
		if k < 1 then k = 1 elseif k > #layout.choices then k = #layout.choices end
		return PICK .. layout.choices[k]
	end

	-- The two buttons below the last waypoint, side by side on the screen: build the path (left), drop
	-- it (right). nil while there is nothing to build.
	local function pathControlsAt()
		local plan = currentPlan()
		-- At the last waypoint that is set, not at the one that follows the cursor.
		local count = realCount()
		local p = S.points[count]
		if p == nil or p.ex == nil then return nil end
		-- In the trial these are the game's own buttons (nativeItems).
		if nativeUi() then return nil end
		local r = markerRadius()
		local out = {}
		if plan ~= nil and #plan.edges > 0 and count >= 2 then
			out.build = onBoard(p.ex, p.ey, p.ez, -r * 1.45, -r * 3.2)
			out.cancel = onBoard(p.ex, p.ey, p.ez, r * 1.45, -r * 3.2)
		end
		-- While nothing is being drawn: the button that takes drawing up again, in the same row.
		if LEAD and not S.leading and not S.busy then out.continue = onBoard(p.ex, p.ey, p.ez, r * 4.35, -r * 3.2) end
		if next(out) == nil then return nil end
		return out
	end

	-- Which of the controls the line of sight is on: "handle", "reset", "build", "cancel" or the button
	-- of a section ("span1", ...), the nearest within reach.
	-- With `size` (metres) a control is taken only within that distance of its middle as the eye sees
	-- it, however far away it is.
	local function controlUnder(controls, ray, reach, size)
		local names = {}
		for name in pairs(controls) do names[#names + 1] = name end
		table.sort(names)
		local best, bestA
		for _, name in ipairs(names) do
			local place = controls[name]
			local angle = rayAngle(ray, place.x, place.y, place.z)
			local limit = reach
			if size ~= nil then
				local dx, dy, dz = place.x - ray.ox, place.y - ray.oy, place.z - ray.oz
				limit = math.min(reach, size / math.max(1, math.sqrt(dx * dx + dy * dy + dz * dz)))
			end
			if angle ~= nil and angle <= limit and (bestA == nil or angle < bestA) then best, bestA = name, angle end
		end
		return best, bestA
	end

	-- The place on the curve under the cursor: { after (waypoint before it), x, y, z }. By the line of
	-- sight where the game tells the camera, because a raised curve is not above its own ground.
	local function pickCurve(pos)
		local plan = currentPlan()
		if plan == nil then return nil end
		local ray = mouseRay(pos)
		if ray == nil then
			local after = geo.spanNear(plan, geoPoints(), pos.x, pos.y, markerRadius() * 1.5)
			return after and { after = after, x = pos.x, y = pos.y } or nil
		end
		local best, bestA
		for _, piece in ipairs(plan.pieces) do
			local angle, u = raySegment(ray, { x = piece.x0, y = piece.y0, z = piece.z0 }, { x = piece.x1, y = piece.y1, z = piece.z1 })
			if angle ~= nil and angle <= LINE_ANGLE and (bestA == nil or angle < bestA) then
				bestA = angle
				best = {
					x = piece.x0 + (piece.x1 - piece.x0) * u, y = piece.y0 + (piece.y1 - piece.y0) * u,
					z = piece.z0 + (piece.z1 - piece.z0) * u,
				}
			end
		end
		if best == nil then return nil end
		best.after = geo.spanNear(plan, geoPoints(), best.x, best.y, 1)
		if best.after == nil then return nil end
		return best
	end

	local function removePoint(index)
		if S.busy then return false end
		dropLead()
		if #S.points == 0 then return false end
		table.remove(S.points, index or #S.points)
		if #S.points > 0 then
			local tail = S.points[#S.points]
			tail.seg, tail.straight, tail.follow = nil, nil, nil
		end
		S.selected = #S.points > 0 and math.min(index or #S.points, #S.points) or nil
		if #S.points == 0 then S.leading = false end
		S.dragging, S.drag = false, nil
		S.status = nil
		bump()
		return true
	end

	local function clearPath()
		S.points, S.selected, S.dragging, S.drag = {}, nil, false, nil
		S.leading = false
		bump()
	end

	-- Sets the height of a waypoint. A height near the one it has by itself lets it follow that again.
	-- The height a waypoint has by itself is the ground, or the level of its marked bridge or tunnel.
	local function setHeight(p, z, catch)
		local rest = p.rest or terrainZ(p.x, p.y)
		local before = p.z
		if z == nil or math.abs(z - rest) < catch then p.z = nil else p.z = z end
		return p.z ~= before
	end

	-- A section between two waypoints that both sit beside the same run of track is meant to run
	-- beside it: it follows that track from the start, unless it was made straight. Set after
	-- canFollow is defined, further down.
	local proposeFollow

	-- Puts the lead under the cursor, as a waypoint set there would be: at the height of the waypoint
	-- before it, and docked where it would dock.
	local function moveLead(pos)
		local i = leadIndex()
		local p = i and S.points[i]
		if p == nil then
			p = { lead = true }
			S.points[#S.points + 1] = p
		elseif math.abs(pos.x - p.x) <= 0.2 and math.abs(pos.y - p.y) <= 0.2 then
			return
		end
		p.x, p.y, p.z = pos.x, pos.y, nil
		local last = S.points[#S.points - 1]
		if last ~= nil and last.z ~= nil then setHeight(p, last.z, 0.25) end
		p.snap, p.side = snapsAt(p.x, p.y)
		if p.side ~= nil then p.z = nil end
		proposeFollow(#S.points - 1)
		bump()
	end

	local function selectedFree()
		local p = S.selected and S.points[S.selected]
		if p == nil or S.busy or p.side ~= nil or (isEnd(S.selected) and p.snap ~= nil) then return nil end
		return p
	end

	local function changeHeight(steps)
		local p = selectedFree()
		if p == nil then return end
		setHeight(p, (p.z or p.rest or terrainZ(p.x, p.y)) + steps * HEIGHT_STEP, 0.25)
		bump()
	end

	local function toGround()
		local p = selectedFree()
		if p == nil then return end
		p.z = nil
		bump()
	end

	-- What comes after a kind when the button of a section is clicked: ground, bridge, tunnel, ground.
	local NEXT_KIND = { ground = "bridge", bridge = "tunnel", tunnel = "ground" }

	-- Makes the section after waypoint `index` the ground (nil), a "bridge" or a "tunnel".
	local function setSpan(index, kind)
		local p = S.points[index]
		if p == nil or S.points[index + 1] == nil or S.busy then return end
		if kind == "ground" then kind = nil end
		if p.seg == kind then return end
		p.seg = kind
		S.status = nil
		bump()
	end

	-- Makes the section after waypoint `index` straight, or a curve again.
	-- Whether the section after waypoint `index` can follow a track: both its ends are beside one
	-- run of track, on the same side.
	canFollow = function(index)
		local p, q = S.points[index], S.points[index + 1]
		if p == nil or q == nil or p.side == nil or q.side == nil then return false end
		local ok, vias = pcall(followVias, p.side, q.side)
		return ok and vias ~= nil
	end

	proposeFollow = function(index)
		local p = S.points[index]
		if p ~= nil and not p.straight and not p.follow and canFollow(index) then p.follow = true end
	end

	-- The shape of the section after waypoint `index`: a curve, then straight, then (where it can)
	-- following the track beside it, then a curve again.
	local function toggleStraight(index)
		local p = S.points[index]
		if p == nil or S.points[index + 1] == nil or S.busy then return end
		if p.follow then
			p.follow = nil
		elseif p.straight then
			p.straight = nil
			if canFollow(index) then p.follow = true end
		else
			p.straight = true
		end
		S.status = nil
		bump()
	end

	-- Makes the section after waypoint `index` a "curve", "straight" or "parallel" to the track beside it.
	local function setShape(index, shape)
		local p = S.points[index]
		if p == nil or S.points[index + 1] == nil or S.busy then return end
		if shape == "parallel" and not canFollow(index) then return end
		p.straight = shape == "straight" or nil
		p.follow = shape == "parallel" or nil
		S.status = nil
		bump()
	end

	local function cycleSpan(index)
		local p = S.points[index]
		if p ~= nil then setSpan(index, NEXT_KIND[p.seg or "ground"]) end
	end

	-- ---------------------------------------------------------------- proposal

	local function ownedBy(entry, player, like)
		local copied = false
		if like ~= nil then
			copied = pcall(function()
				local owner = component(like, "PLAYER_OWNED")
				if owner == nil then error("no owner") end
				entry.playerOwned = owner
			end)
		end
		if copied then return end
		if not pcall(function() entry.playerOwned.player = player end) then
			pcall(function()
				local owner = api.type.PlayerOwned.new()
				owner.player = player
				entry.playerOwned = owner
			end)
		end
	end

	-- The whole path as one proposal: its edges and nodes, and for an end docked onto a track the
	-- two halves that replace that track.
	local function makeProposal(plan, preview, tweak, tidy)
		local templateName, template = trackTemplate()
		local kinds = api.type.enum.BaseEdgeType
		local bridgeIndex = structureId(KEY_BRIDGE, api.res.bridgeTypeRep, "Bridge")
		local tunnelIndex = structureId(KEY_TUNNEL, api.res.tunnelTypeRep, "Tunnel")
		local player = api.engine.util.getPlayer()

		-- The docks of the two ends, by node of the plan.
		local docks, shared = {}, {}
		local splits, splitOrder, pieces = {}, {}, 0
		for i, node in ipairs(plan.nodes) do
			local point = node.waypoint and isEnd(node.waypoint) and S.points[node.waypoint]
			if point and point.snap ~= nil and point.side == nil then
				docks[i] = point.snap
				if point.snap.kind == "edge" then
					local list = splits[point.snap.edge]
					if list == nil then
						list = {}
						splits[point.snap.edge] = list
						splitOrder[#splitOrder + 1] = point.snap.edge
						pieces = pieces + 1
					end
					list[#list + 1] = { u = point.snap.u, node = i }
					pieces = pieces + 1
				end
			end
			-- A crossing at a node that is there already: the path runs through that node.
			if node.crossing ~= nil and node.crossing.node ~= nil then
				shared[i] = node.crossing.node
			-- A level crossing: the street is laid again in two parts that meet at this node.
			elseif node.crossing ~= nil then
				local id = node.crossing.edge
				local list = splits[id]
				if list == nil then
					list = {}
					splits[id] = list
					splitOrder[#splitOrder + 1] = id
					pieces = pieces + 1
				end
				list[#list + 1] = { u = node.crossing.u, node = i }
				pieces = pieces + 1
			end
		end

		-- New entities get temporary ids below zero: the edges first, then the nodes.
		local nodeIds = {}
		local nodes = {}
		local nextNode = -(#plan.edges + pieces) - 1
		for i, node in ipairs(plan.nodes) do
			if docks[i] ~= nil and docks[i].kind == "node" then
				nodeIds[i] = docks[i].node
			elseif shared[i] ~= nil then
				nodeIds[i] = shared[i]
			else
				local entry = api.type.NodeAndEntity.new()
				entry.entity = nextNode
				entry.comp.position = vec3(node.x, node.y, node.z)
				nodes[#nodes + 1] = entry
				nodeIds[i] = nextNode
				nextNode = nextNode - 1
			end
		end

		local edges = {}
		for i, edge in ipairs(plan.edges) do
			local a, b = plan.nodes[edge.n0], plan.nodes[edge.n1]
			local entry = api.type.SegmentAndEntity.new()
			entry.entity = -i
			entry.type = SEGMENT_TRACK
			entry.comp.node0 = nodeIds[edge.n0]
			entry.comp.node1 = nodeIds[edge.n1]
			entry.comp.position0 = vec3(a.x, a.y, a.z)
			entry.comp.position1 = vec3(b.x, b.y, b.z)
			entry.comp.tangent0 = vec3(edge.t0.x, edge.t0.y, edge.t0.z)
			entry.comp.tangent1 = vec3(edge.t1.x, edge.t1.y, edge.t1.z)
			if edge.kind == "bridge" and bridgeIndex >= 0 then
				entry.comp.type, entry.comp.typeIndex = kinds.BRIDGE, bridgeIndex
			elseif edge.kind == "tunnel" and tunnelIndex >= 0 then
				entry.comp.type, entry.comp.typeIndex = kinds.TUNNEL, tunnelIndex
			else
				entry.comp.type, entry.comp.typeIndex = kinds.NORMAL, -1
			end
			entry.comp.roadType = api.type.enum.RoadType.TRACK
			entry.comp.roadTemplate = templateName
			entry.comp.roadStyle = template.streetStyle
			entry.comp.laneConfigs = template.laneConfigs
			-- Without the track distance of the template, tracks side by side share no ballast bed.
			pcall(function()
				local d = template.trackDistance
				if type(d) == "number" and d > 0 then entry.comp.distance = d end
			end)
			pcall(function() entry.comp.edgeDecorations = {} end)
			pcall(function() entry.comp.roadDevelopmentLocked = false end)
			ownedBy(entry, player, nil)
			edges[#edges + 1] = entry
		end

		-- A track with a dock on it, and a street with a level crossing on it, is removed and laid again
		-- in parts that meet there.
		local removed, replaced = {}, {}
		local splitsStreet = false
		local nextEdge = -#plan.edges - 1
		for _, id in ipairs(splitOrder) do
			local list = splits[id]
			table.sort(list, function(a, b) return a.u < b.u end)
			local old = component(id, "BASE_EDGE")
			if old == nil then error(tr("The track at the end of the path is gone."), 0) end
			local street = not isTrack(old)
			if street then splitsStreet = true end
			local signals = signalsOn(old)
			if signals == nil then error(tr("A stop, a sign or a waypoint stands on a street or track that the path joins."), 0) end
			local p0, t0, p1, t1 = edgeCurve(old)
			if p0 == nil then error(tr("The track at the end of the path is gone."), 0) end
			local bounds, ends = { 0 }, { old.node0 }
			for _, s in ipairs(list) do
				if s.u - bounds[#bounds] < 1e-3 then error(tr("Both ends of the path sit on the same spot."), 0) end
				bounds[#bounds + 1] = s.u
				ends[#ends + 1] = nodeIds[s.node]
			end
			bounds[#bounds + 1] = 1
			ends[#ends + 1] = old.node1
			for k = 1, #bounds - 1 do
				local a, ta, b, tb = geo.edgePart(p0, t0, p1, t1, bounds[k], bounds[k + 1])
				local entry = api.type.SegmentAndEntity.new()
				entry.entity = nextEdge
				nextEdge = nextEdge - 1
				-- Each part is the old track's own component, read afresh.
				entry.comp = component(id, "BASE_EDGE")
				entry.type = street and SEGMENT_STREET or SEGMENT_TRACK
				entry.comp.node0, entry.comp.node1 = ends[k], ends[k + 1]
				entry.comp.position0, entry.comp.position1 = vec3(a.x, a.y, a.z), vec3(b.x, b.y, b.z)
				entry.comp.tangent0, entry.comp.tangent1 = vec3(ta.x, ta.y, ta.z), vec3(tb.x, tb.y, tb.z)
				-- Each signal goes with the part it stands on, under its own id.
				local own = {}
				for _, signal in ipairs(signals) do
					if signal.u >= bounds[k] and (signal.u < bounds[k + 1] or k == #bounds - 1) then own[#own + 1] = { signal.id, signal.kind } end
				end
				entry.comp.objects = own
				if street then
					-- A street keeps what it is: its lanes for trams and buses, and its owner if it has one.
					pcall(function()
						local lanes = component(id, "BASE_EDGE_STREET")
						if lanes ~= nil then entry.streetEdge = lanes end
					end)
					pcall(function()
						local owner = component(id, "PLAYER_OWNED")
						if owner ~= nil then entry.playerOwned = owner end
					end)
				else
					ownedBy(entry, player, id)
				end
				edges[#edges + 1] = entry
			end
			removed[#removed + 1] = id
			replaced[#replaced + 1] = { old = id, node0 = old.node0, first = nextEdge + (#bounds - 1), node1 = old.node1, last = nextEdge + 1 }
		end

		-- Junction settings. A junction keeps its own record of the lanes that turn into each other
		-- and of its crosswalks, and names its edges in it. The game cannot read a proposal that takes
		-- out an edge such a record still names: it closes ("lc.segment0 not found"). So the records
		-- at both ends of every edge laid again go out with it, and come back naming the part that
		-- now ends there: lights, phases and all else as they were. The preview only takes them out:
		-- they draw nothing.
		local configsOut, configsIn = {}, {}
		local names, order = {}, {}
		for _, r in ipairs(replaced) do
			for _, e in ipairs({ { r.node0, r.first }, { r.node1, r.last } }) do
				if names[e[1]] == nil then
					names[e[1]] = {}
					order[#order + 1] = e[1]
				end
				names[e[1]][r.old] = e[2]
			end
		end
		for _, node in ipairs(order) do
			local config = component(node, "BASE_NODE_CONFIG")
			if config ~= nil then
				configsOut[#configsOut + 1] = node
				if not preview then
					local renamed = names[node]
					local turns, walks = {}, {}
					local lanes, crosswalks = config.laneConnections, config.crosswalks
					for k = 1, (lanes and #lanes or 0) do
						local from = lanes[k]
						local turn = api.type.LaneConnection.new()
						turn.segment0, turn.lane0 = renamed[from.segment0] or from.segment0, from.lane0
						turn.segment1, turn.lane1 = renamed[from.segment1] or from.segment1, from.lane1
						turn.withRoad, turn.withTram = from.withRoad, from.withTram
						turns[#turns + 1] = turn
					end
					for k = 1, (crosswalks and #crosswalks or 0) do
						walks[#walks + 1] = renamed[crosswalks[k]] or crosswalks[k]
					end
					-- What the game hands out cannot be written to ("read only member"): a new record,
					-- with everything else taken over as it is.
					local fresh = api.type.BaseNodeConfig.new()
					fresh.laneConnections = turns
					fresh.crosswalks = walks
					fresh.trafficLightPreference = config.trafficLightPreference
					fresh.doubleSlipSwitch = config.doubleSlipSwitch
					fresh.userModifiedTrafficLightStates = config.userModifiedTrafficLightStates
					local lights, had = fresh.trafficLightConfig, config.trafficLightConfig
					local phases = {}
					local states = had and had.states
					for k = 1, (states and #states or 0) do
						local from = states[k]
						local phase = api.type.TrafficLightState.new()
						local locked = {}
						for j = 1, (from.lockedLanes and #from.lockedLanes or 0) do locked[j] = from.lockedLanes[j] end
						phase.lockedLanes, phase.duration, phase.minDuration, phase.canSkip = locked, from.duration, from.minDuration, from.canSkip
						phases[#phases + 1] = phase
					end
					lights.states = phases
					if had ~= nil then lights.trafficLightType = had.trafficLightType end
					fresh.trafficLightConfig = lights
					local entry = api.type.BaseNodeLaneConnectionAndEntity.new()
					entry.entity, entry.comp = node, fresh
					configsIn[#configsIn + 1] = entry
				end
			end
		end

		-- For the trials of the debug log: the lists as they would go to the game, to be changed.
		if tweak ~= nil then nodes, edges, removed = tweak(nodes, edges, removed) end
		local proposal = api.type.SimpleProposal.new()
		proposal.streetProposal.nodesToAdd = nodes
		proposal.streetProposal.edgesToAdd = edges
		if #removed > 0 then proposal.streetProposal.edgesToRemove = removed end
		if not preview and #removed > 0 then
			say(string.format("laid again in parts: edges %s | junction settings carried over at nodes: %s",
				table.concat(removed, ", "), #configsOut > 0 and table.concat(configsOut, ", ") or "none"))
		end
		if #configsOut > 0 then proposal.streetProposal.nodeConfigsToRemove = configsOut end
		if #configsIn > 0 then proposal.streetProposal.nodeConfigsToAdd = configsIn end
		local context = api.type.Context.new()
		context.player = player
		-- Where a street is laid again in parts, the game's own tool lets the game tidy the street
		-- graph. Without that the game refuses a level crossing at a flat angle near an end of its
		-- piece of street ("Construction Not Possible", "Too Much Incline"): found by putting the
		-- same proposal to the game's check with and without it.
		-- Where only tracks are laid again in parts, the graph is left alone, unless the game was
		-- seen to refuse the path so and to take it tidied (`tidy`, see takeProposalData).
		if splitsStreet or (tidy and #removed > 0) then pcall(function() context.cleanupStreetGraph = true end) end
		pcall(function() context.checkTerrainAlignment = true end)
		pcall(function() context.gatherBuildings = true end)
		pcall(function() context.gatherFields = true end)
		-- Bridge pillars that would stand in something are moved aside by the game.
		pcall(function() context.extendProposalRedoPillars = true end)
		return proposal, context, templateName, #removed > 0, splitsStreet
	end

	local function gameMessages(data)
		local out = {}
		pcall(function()
			local state = data.resultProposalData.errorState
			for _, m in ipairs(state.messages or {}) do out[#out + 1] = tostring(m) end
			for _, m in ipairs(state.warnings or {}) do out[#out + 1] = tostring(m) end
		end)
		return table.concat(out, "; ")
	end

	local function build()
		if S.busy then return end
		-- Only what is set is built.
		S.leading = false
		dropLead()
		local plan = currentPlan()
		if plan == nil or #plan.edges == 0 then
			setStatus(tr("Set at least two waypoints first."))
			return
		end
		local count = #plan.edges
		local ok, err = pcall(function()
			local proposal, context, templateName = makeProposal(plan, false, nil, S.preview ~= nil and S.previewVersion == S.version and S.preview.tidy == true)
			say(string.format("build: %d edges, %d new nodes, %.0f m, max slope %.2f %%, bridge %.0f m, tunnel %.0f m, template %s",
				#proposal.streetProposal.edgesToAdd, #proposal.streetProposal.nodesToAdd, plan.length, plan.maxSlope * 100,
				plan.bridgeLength, plan.tunnelLength, templateName))
			if debugOn() then
				-- Each edge: its kind and how far its lowest and highest spot are from the ground.
				local parts = {}
				for i, edge in ipairs(plan.edges) do
					parts[#parts + 1] = string.format("%d %s %.1f..%.1f", i, edge.kind, edge.minClear or 0, edge.maxClear or 0)
				end
				say("build edges: " .. table.concat(parts, " | "))
			end
			S.busy, S.busySince = true, os.clock()
			redraw()
			api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, context, false, true), function(data, success)
				S.busy = false
				if success then
					clearPath()
					setStatus(string.format(tr("Built: %d track segments."), count))
				else
					local text = gameMessages(data)
					if text == "" then text = tr("the game gave no reason") end
					setStatus(tr("Not built: ") .. text)
				end
			end)
		end)
		if not ok then
			S.busy = false
			setStatus(tr("Not built: ") .. tostring(err))
		end
	end

	-- ---------------------------------------------------------------- preview by the game

	-- Hands the path to the game's own preview: it draws the tracks, bridges and tunnels as its track
	-- tool does, and says what they cost and what is in the way. While a waypoint is dragged, at most
	-- every PREVIEW_PACE seconds, because a long track takes the game a moment.
	local function refreshPreview()
		if S.previewVersion == S.version or S.busy then return end
		local now = os.clock()
		if (S.dragging or leadIndex() ~= nil) and now - S.previewAt < PREVIEW_PACE then return end
		S.previewVersion, S.previewAt = S.version, now
		S.preview, S.info, S.infoKey = nil, nil, nil
		local plan = currentPlan()
		if plan ~= nil and #plan.edges > 0 then
			local ok, proposal, _, _, splits, splitsStreet = pcall(makeProposal, plan, true)
			if ok then
				S.previewSerial = S.previewSerial + 1
				S.preview = { proposal = proposal, id = MOD .. "," .. S.previewSerial, splits = splits, splitsStreet = splitsStreet }
			else
				S.info = { messages = { tostring(proposal) }, entities = {} }
			end
		end
		redraw()
	end

	-- An entity in a few words, for the log.
	local function describe(entity)
		local ok, text = pcall(function()
			local edge = component(entity, "BASE_EDGE")
			if edge ~= nil then
				local kind = isTrack(edge) and "track" or "street"
				if edge.type == api.type.enum.BaseEdgeType.BRIDGE then kind = kind .. " bridge" end
				if edge.type == api.type.enum.BaseEdgeType.TUNNEL then kind = kind .. " tunnel" end
				return kind .. " " .. entity
			end
			if component(entity, "BASE_NODE") ~= nil then return "node " .. entity end
			return "entity " .. entity
		end)
		return ok and text or ("entity " .. tostring(entity))
	end

	-- What the game found for the preview with this id.
	local function readProposalData(id, data)
		local info = { id = id, messages = {}, entities = {} }
		pcall(function() info.costs = data.costs end)
		pcall(function()
			for _, m in ipairs(data.errorState.messages or {}) do info.messages[#info.messages + 1] = tostring(m) end
		end)
		pcall(function()
			local seen = {}
			for _, c in ipairs(data.collisionInfo.collisionEntities or {}) do
				if type(c.entity) == "number" and c.entity >= 0 and not seen[c.entity] then
					seen[c.entity] = true
					info.entities[#info.entities + 1] = c.entity
				end
			end
		end)
		return info
	end
	local function takeProposalData(id, data)
		local info = readProposalData(id, data)
		-- The game's preview judges the path without the build's own settings. Where a street is laid
		-- again in parts those matter (see makeProposal), so there the path is put to the game's check
		-- as it will be built, and that verdict counts. The game's drawing of the preview may stay red.
		-- Where only tracks are laid again in parts (a crossing of tracks, a dock), the graph is not
		-- tidied by default. If the game refuses the path so, it is asked again with the graph tidied,
		-- and if it takes it then, the path is built that way.
		if #info.messages > 0 and S.preview ~= nil and S.preview.id == id and S.preview.splits then
			local preview = S.preview
			pcall(function()
				local proposals = api.engine.util.proposal
				local function ask(tidy)
					local proposal, context = makeProposal(currentPlan(), true, nil, tidy)
					return readProposalData(id, proposals.makeProposalData(proposal, context))
				end
				local own = ask(false)
				if #own.messages > 0 and not preview.splitsStreet then
					local tidied = ask(true)
					if #tidied.messages == 0 then
						own = tidied
						preview.tidy = true
					end
					say("tracks laid again in parts: refused as it is, with the graph tidied: " .. (#tidied.messages == 0 and "accepted" or table.concat(tidied.messages, "; ")))
				end
				if table.concat(own.messages, ";") ~= table.concat(info.messages, ";") then
					say("preview says: " .. table.concat(info.messages, "; ") .. " | as it will be built: " .. (#own.messages == 0 and "accepted" or table.concat(own.messages, "; ")))
				end
				if own.costs == nil then own.costs = info.costs end
				info = own
			end)
		end
		local key = id .. "|" .. tostring(info.costs) .. "|" .. table.concat(info.messages, ";") .. "|" .. #info.entities
		if key ~= S.infoKey and S.preview ~= nil and S.preview.id == id then
			S.info, S.infoKey = info, key
			if #info.messages == 0 then
				say("preview: the game accepts it")
			else
				-- For the log: what the game refuses, and what is in the way.
				local what = {}
				for i = 1, math.min(#info.entities, 8) do what[i] = describe(info.entities[i]) end
				say("preview: " .. table.concat(info.messages, "; ") .. " | in the way: " .. table.concat(what, ", "))
			end
			redraw()
		end
	end

	-- Looks for docks near the cursor, a few times a second.
	local function refreshHints()
		local now = os.clock()
		if now - S.hintAt < HINT_PACE then return end
		S.hintAt = now
		local hints, hover = {}, nil
		local pos = cursor()
		-- Only while a waypoint is about to be set or is in the hand: before the first one, while the
		-- path leads to the cursor, and while a waypoint is moved. Otherwise nothing would dock.
		local setting = #S.points == 0 or S.leading or (S.dragging and S.drag ~= nil and S.drag.mode == "move") or not LEAD
		if pos ~= nil and not S.busy and setting then
			local reach = markerRadius() * 12
			if reach < 80 then reach = 80 elseif reach > 400 then reach = 400 end
			hints = trackNodesNear(pos.x, pos.y, reach)
			-- Beside the streets near the cursor, on both sides: where a track along the street lies
			-- and a waypoint holds on. Only while the camera is close enough for that.
			local td = trackDistance()
			if markerRadius() <= td * SIDE_ZOOM then
				pcall(function()
					for _, t in ipairs(tracksAround(pos.x, pos.y, math.min(reach, 150))) do
						if not t.track then
							for _, u in ipairs({ 0, 0.5, 1 }) do
								local q, der = geo.edgeAt(t.p0, t.t0, t.p1, t.t1, u)
								local l = math.sqrt(der.x * der.x + der.y * der.y)
								if l > 1e-6 and #hints < HINT_MAX then
									for _, sign in ipairs({ 1, -1 }) do
										hints[#hints + 1] = {
											node = t.id * 8 + u * 4 + sign, beside = true,
											x = q.x - der.y / l * sign * t.d, y = q.y + der.x / l * sign * t.d, z = q.z,
										}
									end
								end
							end
						end
					end
				end)
			end
			-- The next press, or the waypoint in the hand, would dock here.
			local dock, side = snapsAt(pos.x, pos.y)
			if side ~= nil then
				hover = side
			elseif not S.dragging or isEnd(S.selected) then
				hover = dock
			end
		end
		local key = #hints .. ":" .. (hints[1] and hints[1].node or 0) .. ":" .. (hints[#hints] and hints[#hints].node or 0)
		if hover ~= nil then
			key = key .. ":" .. hover.kind .. (hover.node or hover.edge) .. string.format(":%.0f:%.0f", hover.x, hover.y)
		end
		if key ~= S.hintKey then
			S.hintKey, S.hints, S.hover = key, hints, hover
			redraw()
		end
	end

	-- For the debug log: the streets and tracks around (x, y) as the game holds them, edge by edge,
	-- with their nodes. To see how the game's own tool lays something out, e.g. a level crossing.
	function D.dump(x, y, radius)
		local ok, err = pcall(function()
			local nodes, order = {}, {}
			local function f(v) return string.format("%.2f,%.2f,%.2f", v.x, v.y, v.z) end
			say(string.format("dump around %.1f, %.1f (%d m):", x, y, radius))
			for _, id in ipairs(api.engine.util.octree.findEntitiesInCircle(vec2(x, y), radius, api.type.ComponentType.BASE_EDGE) or {}) do
				local e = component(id, "BASE_EDGE")
				if e ~= nil then
					local p0, t0, p1, t1 = edgeCurve(e)
					local length = p0 ~= nil and geo.edgeLength(p0, t0, p1, t1) or -1
					local types = api.type.enum.BaseEdgeType
					say(string.format("  edge %d %s%s | nodes %d > %d | %.2f m | p0 %s t0 %s | p1 %s t1 %s | objects %d | template %s",
						id, isTrack(e) and "track" or "street", e.type == types.BRIDGE and " bridge" or (e.type == types.TUNNEL and " tunnel" or ""),
						e.node0, e.node1, length, p0 and f(p0) or "?", f(e.tangent0), p1 and f(p1) or "?", f(e.tangent1),
						#(e.objects or {}), tostring(e.roadTemplate)))
					for _, n in ipairs({ e.node0, e.node1 }) do
						if not nodes[n] then
							nodes[n] = true
							order[#order + 1] = n
						end
					end
				end
			end
			for _, n in ipairs(order) do
				local node = component(n, "BASE_NODE")
				local segments = api.engine.system.streetSystem.getNodeSegments(n) or {}
				local list = {}
				for k = 1, #segments do list[k] = tostring(segments[k]) end
				local crossing = "?"
				pcall(function() crossing = tostring(api.engine.system.railRoadCrossingSystem.getRailroadCrossingForNode(n)) end)
				say(string.format("  node %d at %s | edges %s | crossing %s | junction settings %s", n, node and f(node.position) or "?",
					table.concat(list, " "), crossing, component(n, "BASE_NODE_CONFIG") ~= nil and "yes" or "no"))
			end
		end)
		if not ok then warn("dump failed: " .. tostring(err)) end
	end

	-- For the debug log, to find out why the game refuses a crossing: the path as it stands is put
	-- to the game's check (nothing is built) in several ways that each leave out or change one thing,
	-- and each verdict is written down.
	function D.trials()
		local proposals = api.engine.util.proposal
		local plan = currentPlan()
		if not (proposals ~= nil and proposals.makeProposalData ~= nil) or plan == nil or #(plan.levelCrossings or {}) == 0 then return end
		local function shared(nodes, edges)
			-- the new nodes that a street and a track both end at
			local street, track, out = {}, {}, {}
			for _, e in ipairs(edges) do
				local set = e.type == SEGMENT_STREET and street or track
				set[e.comp.node0], set[e.comp.node1] = true, true
			end
			for _, n in ipairs(nodes) do
				if street[n.entity] and track[n.entity] then out[n.entity] = true end
			end
			return out
		end
		local trials = {
			{ "as the mod lays it", nil },
			{ "only the street in two parts, no track", function(nodes, edges, removed)
				local at = shared(nodes, edges)
				local n2, e2 = {}, {}
				for _, n in ipairs(nodes) do if at[n.entity] then n2[#n2 + 1] = n end end
				for _, e in ipairs(edges) do if e.type == SEGMENT_STREET then e2[#e2 + 1] = e end end
				return n2, e2, removed
			end },
			{ "only the track, the street left whole", function(nodes, edges)
				local e2 = {}
				for _, e in ipairs(edges) do if e.type ~= SEGMENT_STREET then e2[#e2 + 1] = e end end
				return nodes, e2, {}
			end },
			{ "the track ends at the crossing (first half only)", function(nodes, edges, removed)
				local at = shared(nodes, edges)
				local e2, done = {}, false
				for _, e in ipairs(edges) do
					if e.type == SEGMENT_STREET then
						e2[#e2 + 1] = e
					elseif not done then
						e2[#e2 + 1] = e
						if at[e.comp.node1] then done = true end
					end
				end
				local used, n2 = {}, {}
				for _, e in ipairs(e2) do used[e.comp.node0], used[e.comp.node1] = true, true end
				for _, n in ipairs(nodes) do if used[n.entity] then n2[#n2 + 1] = n end end
				return n2, e2, removed
			end },
			{ "the street parts as plain edges (no lanes record, no owner)", function(nodes, edges, removed)
				for _, e in ipairs(edges) do
					if e.type == SEGMENT_STREET then
						pcall(function() e.streetEdge = api.type.BaseEdgeStreet.new() end)
						pcall(function() e.playerOwned = api.type.PlayerOwned.new() end)
					end
				end
				return nodes, edges, removed
			end },
			{ "the track level over the crossing (tangents without rise there)", function(nodes, edges, removed)
				local at = shared(nodes, edges)
				for _, e in ipairs(edges) do
					if e.type ~= SEGMENT_STREET then
						if at[e.comp.node1] then local t = e.comp.tangent1; e.comp.tangent1 = vec3(t.x, t.y, 0) end
						if at[e.comp.node0] then local t = e.comp.tangent0; e.comp.tangent0 = vec3(t.x, t.y, 0) end
					end
				end
				return nodes, edges, removed
			end },
			{ "the track's tangents half as long at the crossing", function(nodes, edges, removed)
				local at = shared(nodes, edges)
				for _, e in ipairs(edges) do
					if e.type ~= SEGMENT_STREET and (at[e.comp.node0] or at[e.comp.node1]) then
						local a, b = e.comp.tangent0, e.comp.tangent1
						e.comp.tangent0, e.comp.tangent1 = vec3(a.x / 2, a.y / 2, a.z / 2), vec3(b.x / 2, b.y / 2, b.z / 2)
					end
				end
				return nodes, edges, removed
			end },
		}
		local contexts = {
			{ "", nil },
			{ " | context: player only", function(context)
				local plainContext = api.type.Context.new()
				plainContext.player = context.player
				return plainContext
			end },
			{ " | context: no cleanupStreetGraph", function(context)
				pcall(function() context.cleanupStreetGraph = false end)
				return context
			end },
			{ " | context: no terrain alignment check", function(context)
				pcall(function() context.checkTerrainAlignment = false end)
				return context
			end },
		}
		local function verdict(tweak, inContext)
			local ok, proposal, context = pcall(makeProposal, plan, true, tweak)
			if not ok then return "not laid out: " .. tostring(proposal) end
			if inContext ~= nil then context = inContext(context) end
			local checked, data = pcall(proposals.makeProposalData, proposal, context)
			if not checked or data == nil then return "check failed: " .. tostring(data) end
			local messages = {}
			pcall(function()
				for _, m in ipairs(data.errorState.messages or {}) do messages[#messages + 1] = tostring(m) end
			end)
			return #messages == 0 and "accepted" or table.concat(messages, "; ")
		end
		for _, trial in ipairs(trials) do
			say("trial: " .. trial[1] .. ": " .. verdict(trial[2], nil))
		end
		for k = 2, #contexts do
			say("trial: as the mod lays it" .. contexts[k][1] .. ": " .. verdict(nil, contexts[k][2]))
		end
	end

	local shownLength   -- set with the units, further down

	-- Where and why the game refuses the path, as far as that can be told. The game only names kinds
	-- of faults ("Collision", "Too Much Curvature") and the things in the way, never the place. So the
	-- places are found here: where the things in the way are nearest to the path, the path's own
	-- tightest curve and steepest stretch, and failing all that its crossings on the ground.
	-- Each { x, y, z, span (the waypoint its section starts at), edge (of the plan), text }.
	local function faults()
		local plan = currentPlan()
		local info = S.info
		if plan == nil or info == nil or #info.messages == 0 or #plan.edges == 0 then return {} end
		local key = S.version .. "|" .. tostring(S.infoKey)
		if S.faultKey == key then return S.faults end
		local out = {}
		local ok, err = pcall(function()
			local said = string.lower(table.concat(info.messages, " "))
			local function middle(k)
				local e = plan.edges[k]
				local a, b = plan.nodes[e.n0], plan.nodes[e.n1]
				local q = geo.edgeAt(a, e.t0, b, e.t1, 0.5)
				return q.x, q.y, q.z
			end
			local function add(k, x, y, z, text)
				out[#out + 1] = { x = x, y = y, z = z, span = plan.edges[k].span, edge = k, text = text }
			end
			-- What is in the way: at the piece of the path nearest to it.
			local named = {}
			for _, id in ipairs(info.entities or {}) do
				local spots, what = {}, tr("something")
				local edge = component(id, "BASE_EDGE")
				local node = edge == nil and component(id, "BASE_NODE") or nil
				if edge ~= nil then
					local p0, t0, p1, t1 = edgeCurve(edge)
					if p0 ~= nil then
						for j = 0, 8 do spots[#spots + 1] = geo.edgeAt(p0, t0, p1, t1, j / 8) end
					end
					local types = api.type.enum.BaseEdgeType
					if edge.type == types.BRIDGE then
						what = tr("a bridge")
					elseif edge.type == types.TUNNEL then
						what = tr("a tunnel")
					elseif isTrack(edge) then
						what = tr("a track")
					else
						what = tr("a street")
					end
				elseif node ~= nil then
					spots[1] = plain(node.position)
					what = tr("a junction")
				else
					pcall(function()
						local box = component(id, "BOUNDING_VOLUME").bbox
						spots[1] = { x = (box.min.x + box.max.x) / 2, y = (box.min.y + box.max.y) / 2, z = (box.min.z + box.max.z) / 2 }
						what = tr("a building or object")
					end)
				end
				local best, bestD, at
				for _, spot in ipairs(spots) do
					for _, piece in ipairs(plan.pieces) do
						local mx, my = (piece.x0 + piece.x1) / 2, (piece.y0 + piece.y1) / 2
						local d = (mx - spot.x) ^ 2 + (my - spot.y) ^ 2
						if bestD == nil or d < bestD then best, bestD, at = piece, d, { x = mx, y = my, z = (piece.z0 + piece.z1) / 2 } end
					end
				end
				-- One mark for each kind of thing on each edge of the path.
				if best ~= nil and not named[best.edge .. what] then
					named[best.edge .. what] = true
					add(best.edge, at.x, at.y, at.z, string.format(tr("%s is in the way"), what))
				end
			end
			-- The path's own curves, against what the track needs.
			local least
			pcall(function()
				local _, template = trackTemplate()
				least = template.minCurveRadius
			end)
			local tight, steep
			for k, e in ipairs(plan.edges) do
				if tight == nil or e.radius < plan.edges[tight].radius then tight = k end
				if steep == nil or e.maxSlope > plan.edges[steep].maxSlope then steep = k end
			end
			local curved = false
			if type(least) == "number" then
				local worst, spans = {}, {}
				for k, e in ipairs(plan.edges) do
					if e.radius < least then
						if worst[e.span] == nil then spans[#spans + 1] = e.span end
						if worst[e.span] == nil or e.radius < plan.edges[worst[e.span]].radius then worst[e.span] = k end
					end
				end
				for _, span in ipairs(spans) do
					local k = worst[span]
					local has, unit = shownLength(plan.edges[k].radius)
					local x, y, z = middle(k)
					add(k, x, y, z, string.format(tr("curve too tight: %.0f %s, this track needs %.0f %s"), has, unit, (shownLength(least)), unit))
					curved = true
				end
			end
			if not curved and plan.edges[tight].radius < math.huge
				and (string.find(said, "curvature", 1, true) or string.find(said, "mmung", 1, true) or string.find(said, "kurve", 1, true)) then
				local has, unit = shownLength(plan.edges[tight].radius)
				local x, y, z = middle(tight)
				add(tight, x, y, z, string.format(tr("the tightest curve: %.0f %s"), has, unit))
			end
			-- Its steepest stretch, when the game speaks of the slope or nothing else was found.
			local slope = string.find(said, "incline", 1, true) or string.find(said, "slope", 1, true) or string.find(said, "steigung", 1, true)
			if slope or (#out == 0 and plan.edges[steep].maxSlope > slopeLimit() + 1e-4) then
				local x, y, z = middle(steep)
				add(steep, x, y, z, string.format(tr("the steepest stretch: %.1f %%"), plan.edges[steep].maxSlope * 100))
			end
			-- A level crossing too close to an end of its piece of street for its angle. The game then
			-- refuses and names nothing. The room it needs was measured in the game, in some 150
			-- previews on straight streets: CROSSING_BAND / tan(angle) + CROSSING_END metres from each end
			-- of the piece, however long the path's own edges are. A crossing at a node of the street is
			-- taken at any angle.
			if #out == 0 then
				for k, e in ipairs(plan.edges) do
					local c = plan.nodes[e.n1].crossing
					local at = c ~= nil and c.node == nil and c.sin ~= nil and c.what == "street" and plan.nodes[e.n1] or nil
					if at ~= nil then
						local sin = math.min(1, c.sin)
						local need = CROSSING_BAND * math.sqrt(1 - sin * sin) / sin + CROSSING_END
						local has = math.min(c.d0, c.d1)
						if has < need then
							local hasShown, unit = shownLength(has)
							add(k, at.x, at.y, at.z, string.format(
								tr("at this angle the crossing has to be %.0f %s from the end of this piece of street, it is %.0f %s: move it, cross more squarely, or go through the node at the end"),
								(shownLength(need)), unit, hasShown, unit))
						end
					end
				end
			end
			-- Nothing named and nothing found: the game is most particular about crossings.
			if #out == 0 then
				for k, e in ipairs(plan.edges) do
					local node = plan.nodes[e.n1]
					if node.crossing ~= nil then
						add(k, node.x, node.y, node.z, tr("the game refuses this crossing and gives no reason: try another place or angle, or a bridge"))
					end
				end
			end
		end)
		if not ok then warn("search for the fault failed: " .. tostring(err)) end
		table.sort(out, function(a, b) return a.edge < b.edge end)
		S.faultKey, S.faults = key, out
		return out
	end

	-- ---------------------------------------------------------------- world layer

	local COLORS = {
		green = { 0.20, 0.80, 0.35, 0.95 },
		yellow = { 1.00, 0.80, 0.10, 0.95 },
		red = { 0.90, 0.15, 0.15, 0.95 },
		point = { 0.35, 0.70, 1.00, 0.95 },
		selected = { 1.00, 1.00, 1.00, 1.00 },
		docked = { 0.10, 0.90, 0.90, 1.00 },
		hint = { 0.10, 0.90, 0.90, 0.55 },
		bridge = { 1.00, 0.55, 0.10, 1.00 },
		tunnel = { 0.70, 0.45, 1.00, 1.00 },
		ground = { 0.72, 0.86, 0.66, 1.00 },
		crossing = { 1.00, 0.92, 0.30, 1.00 },
		shape = { 0.55, 0.85, 1.00, 1.00 },
		label = { 1.00, 1.00, 1.00, 1.00 },
		ink = { 0.07, 0.09, 0.13, 1.00 },
		reset = { 1.00, 1.00, 1.00, 1.00 },
		build = { 0.25, 0.90, 0.40, 1.00 },
		cancel = { 1.00, 0.30, 0.25, 1.00 },
		remove = { 1.00, 0.30, 0.25, 1.00 },
		speed = { 0.55, 0.85, 1.00, 1.00 },
	}

	local function color(name)
		local c = COLORS[name]
		return api.type.Vec4f.new(c[1], c[2], c[3], c[4])
	end

	local function lineEdge(piece, col, width)
		local dx, dy = piece.x1 - piece.x0, piece.y1 - piece.y0
		local len = math.sqrt(dx * dx + dy * dy)
		if len < 0.05 then return nil end
		local straight = api.type.EdgeGeometry.Straight.new()
		straight.pos = { vec2(piece.x0, piece.y0), vec2(piece.x1, piece.y1) }
		local g = api.type.EdgeGeometry.new()
		g.straight = straight
		g.height = vec2(piece.z0, piece.z1)
		g.width = width
		g.length = len
		local viz = builtin.type.EdgeRenderable.Edge.new(g)
		viz.colors = { col, col, col }
		viz.stepSize = 1
		viz.width = width
		viz.offsetZ = 1.5
		return viz
	end

	local function ringEdge(x, y, z, radius, col, width)
		local arc = api.type.EdgeGeometry.Arc.new()
		arc.center = vec2(x, y)
		arc.radius = radius
		arc.startAngle = 0
		arc.angle = 2 * math.pi
		local g = api.type.EdgeGeometry.new()
		g.arc = arc
		g.height = vec2(z, z)
		g.width = width
		g.length = 2 * math.pi * radius
		local viz = builtin.type.EdgeRenderable.Edge.new(g)
		viz.colors = { col, col, col }
		viz.stepSize = 1
		viz.width = width
		viz.offsetZ = 1.5
		return viz
	end

	-- Signs. Everything the tool writes or shows as a button stands on a board: a plane at a place in
	-- the world that faces the camera, so it reads the same from every angle, as a tooltip does. A
	-- board is made of the same lines as the rest: a line that climbs is a strip that stands upright
	-- and is as wide as the line, so one short, very wide line is a filled plate, and thin lines on it
	-- are the writing.
	-- board(x, y, z) gives the plane: r (to the right on the screen) and u (up on the screen) as world
	-- vectors, and how much wider a level line must be to look as thick as an upright one.
	-- The camera for one drawing: where it is and along which line it looks, from the camera to the
	-- spot it looks at. { ex, ey, ez, fx, fy (unit, on the map), sin, cos (of its pitch) }; nil where
	-- the game does not tell both.
	local function cameraBasis()
		local ok, cam = pcall(function()
			local eye = api.gui.camera.getEye()
			local data = api.gui.camera.getCameraData()
			local cx, cy
			pcall(function() cx, cy = data[1], data[2] end)
			if type(cx) ~= "number" or type(cy) ~= "number" then cx, cy = data.x, data.y end
			if type(cx) ~= "number" or type(cy) ~= "number" then return nil end
			local dx, dy, dz = cx - eye.x, cy - eye.y, eye.z - terrainZ(cx, cy)
			local flat = math.sqrt(dx * dx + dy * dy)
			local dist = math.sqrt(flat * flat + dz * dz)
			if dist < 1e-3 or dz <= 0 then return nil end
			local cam = { ex = eye.x, ey = eye.y, ez = eye.z, fx = 0, fy = 1, sin = dz / dist, cos = flat / dist }
			if flat > 1e-3 then cam.fx, cam.fy = dx / flat, dy / flat end
			return cam
		end)
		if ok then return cam end
		return nil
	end

	-- All boards of one drawing are parallel to the screen: they face along the camera's own line of
	-- sight (S.cam, set at the start of a drawing). Where the game does not tell it, each board faces
	-- the camera from its own place.
	local function board(x, y, z)
		local fx, fy, sin, cos = 0, 1, 1, 0
		if S.cam ~= nil then
			fx, fy, sin, cos = S.cam.fx, S.cam.fy, S.cam.sin, S.cam.cos
		else
			pcall(function()
				local eye = api.gui.camera.getEye()
				local dx, dy, dz = x - eye.x, y - eye.y, eye.z - z
				local flat = math.sqrt(dx * dx + dy * dy)
				local dist = math.sqrt(flat * flat + dz * dz)
				if flat > 1e-3 then fx, fy = dx / flat, dy / flat end
				if dist > 1e-3 and dz > 0 then sin, cos = dz / dist, flat / dist end
			end)
		end
		-- Seen level, up on the screen is straight up. A line needs some length on the map, so the board leans a little.
		if sin < 0.15 then sin = 0.15 end
		return {
			x = x, y = y, z = z, rx = fy, ry = -fx, ux = fx * sin, uy = fy * sin, uz = cos,
			gain = 1 / math.max(sin, 0.35),
		}
	end

	besidePath = function(x, y, z, dx, dy, halfWidth, halfHeight, gap, shift)
		S.cam = cameraBasis()
		local b = board(x, y, z)
		local along, rise = dx * b.rx + dy * b.ry, dx * b.ux + dy * b.uy
		local l = math.sqrt(along * along + rise * rise)
		local right, up = 0, -1
		if l > 1e-6 then
			right, up = -rise / l, along / l
			if up > 0 then right, up = -right, -up end
		end
		-- Far enough across the line that the whole row clears it, whichever way the line runs.
		local off = math.abs(right) * halfWidth + math.abs(up) * halfHeight + gap
		right, up = right * off + (shift or 0), up * off
		return { x = x + b.rx * right + b.ux * up, y = y + b.ry * right + b.uy * up, z = z + b.uz * up }
	end

	menuLayout = function()
		local choices, current = menuChoices()
		if choices == nil then return nil end
		local base = (spanControlsAt() or {})[S.menu.name]
		if base == nil then return nil end
		S.cam = cameraBasis()
		local half = markerRadius() * SPAN_BUTTON * 0.95
		local names = {
			ground = tr("Ground"), bridge = tr("Bridge"), tunnel = tr("Tunnel"),
			curve = tr("Curve"), straight = tr("Straight"), parallel = tr("Parallel"),
		}
		local layout = {
			b = board(base.x, base.y, base.z), choices = choices, current = current, labels = {},
			half = half, row = half * 2.2, text = half * 0.8,
		}
		local widest = 0
		for k, name in ipairs(choices) do
			layout.labels[k] = names[name]
			widest = math.max(widest, glyphs.width(names[name]) * layout.text)
		end
		local pad = half * 0.2
		layout.left, layout.top = -half - pad, half + pad
		layout.right = half + half * 0.45 + widest + half * 0.5
		layout.bottom = -(#choices - 1) * layout.row - half - pad
		return layout
	end

	onBoard = function(x, y, z, right, up)
		S.cam = cameraBasis()
		local b = board(x, y, z)
		return { x = x + b.rx * right + b.ux * up, y = y + b.ry * right + b.uy * up, z = z + b.uz * up }
	end

	-- The game draws a line twice as wide as the width it is given.
	local WIDTH = 0.5

	-- A line on a board from (u0, v0) to (u1, v1), in metres to the right and up from its place, `width` metres thick.
	local function boardLine(bag, b, u0, v0, u1, v1, col, width)
		local du, dv = math.abs(u1 - u0), math.abs(v1 - v0)
		-- A level line lies flat and is seen from the side: wider, to look as thick as the others.
		local level = du + dv > 1e-9 and du / (du + dv) or 0
		local viz = lineEdge({
			x0 = b.x + b.rx * u0 + b.ux * v0, y0 = b.y + b.ry * u0 + b.uy * v0, z0 = b.z + b.uz * v0,
			x1 = b.x + b.rx * u1 + b.ux * v1, y1 = b.y + b.ry * u1 + b.uy * v1, z1 = b.z + b.uz * v1,
		}, col, width * WIDTH * (1 + (b.gain - 1) * level))
		if viz ~= nil then bag[#bag + 1] = viz end
	end

	-- A filled plate on a board, from u0 to u1 and from v0 to v1: one upright line as wide as the plate.
	local function boardPlate(bag, b, u0, v0, u1, v1, col)
		local viz = lineEdge({
			x0 = b.x + b.rx * (u0 + u1) / 2 + b.ux * v0, y0 = b.y + b.ry * (u0 + u1) / 2 + b.uy * v0, z0 = b.z + b.uz * v0,
			x1 = b.x + b.rx * (u0 + u1) / 2 + b.ux * v1, y1 = b.y + b.ry * (u0 + u1) / 2 + b.uy * v1, z1 = b.z + b.uz * v1,
		}, col, math.abs(u1 - u0) * WIDTH)
		if viz ~= nil then bag[#bag + 1] = viz end
	end

	local SIGN_ALPHA, BUTTON_ALPHA = 0.72, 0.86
	local PLATES = {
		-- Signs let the ground show through, as the signs of the game's own tools do. Buttons a little less.
		dark = { 0.07, 0.09, 0.13, SIGN_ALPHA },
		panel = { 0.07, 0.09, 0.13, BUTTON_ALPHA },
		menu = { 0.03, 0.04, 0.06, 0.92 },
		lit = { 0.26, 0.34, 0.46, 0.95 },
		speed = { 0.14, 0.36, 0.62, SIGN_ALPHA },
		green = { 0.08, 0.42, 0.18, SIGN_ALPHA },
		yellow = { 0.66, 0.48, 0.04, SIGN_ALPHA },
		red = { 0.66, 0.10, 0.10, SIGN_ALPHA },
		bridge = { 0.85, 0.42, 0.04, BUTTON_ALPHA },
		tunnel = { 0.48, 0.28, 0.80, BUTTON_ALPHA },
		shape = { 0.14, 0.36, 0.62, BUTTON_ALPHA },
		build = { 0.10, 0.55, 0.22, BUTTON_ALPHA },
		white = { 1.00, 1.00, 1.00, BUTTON_ALPHA },
	}
	local function plateColor(name)
		local c = PLATES[name] or PLATES.dark
		return api.type.Vec4f.new(c[1], c[2], c[3], c[4])
	end

	-- The unit of a sign is written smaller than its number, a little apart from it.
	local UNIT_SIZE, UNIT_GAP = 0.62, 0.22

	-- Writes a word on a board: its left edge at u, its foot at v, a digit `height` high.
	local function writeText(bag, b, word, u, v, height, col)
		-- Columns side by side overlap by a hair, so no gap shows between them.
		local seam = height * 0.004
		for ch in glyphs.chars(word) do
			local g = glyphs.font[ch]
			if g ~= nil then
				-- Each character is filled columns: see tp_glyphs.lua.
				for _, run in ipairs(g.runs) do
					boardPlate(bag, b, u + run[1] * height, v + run[2] * height, u + run[3] * height + seam, v + run[4] * height, col)
				end
				u = u + (g.width + glyphs.GAP) * height
			elseif ch == " " then
				u = u + (glyphs.BLANK + glyphs.GAP) * height
			end
		end
	end

	-- The width of a sign's writing: its number and, if it has one, its unit.
	local function signWidth(text, unit, size)
		local width = glyphs.width(text) * size
		if unit ~= nil then width = width + (UNIT_GAP + glyphs.width(unit) * UNIT_SIZE) * size end
		return width
	end

	-- A sign with a number (digits, sign, point, %) and its unit: white writing on a plate. size is the
	-- height of a digit in metres. The sign stands with the left edge of its text `left` metres to
	-- the right of the place and its foot `up` metres above it.
	local function sign(bag, text, unit, x, y, z, size, plate, left, up)
		local b = board(x, y, z)
		local pad = size * 0.3
		boardPlate(bag, b, left - pad, up - pad, left + signWidth(text, unit, size) + pad, up + size + pad, plateColor(plate))
		local white = color("label")
		writeText(bag, b, text, left, up, size, white)
		if unit ~= nil then writeText(bag, b, unit, left + (glyphs.width(text) + UNIT_GAP) * size, up, size * UNIT_SIZE, white) end
	end

	-- Where a rectangle on the board at a place is on the screen, as angles from the middle of the
	-- view: { left, right, bottom, top }. nil without the camera or behind it.
	local function screenBox(x, y, z, u0, v0, u1, v1)
		local cam = S.cam
		if cam == nil then return nil end
		local dx, dy, dz = x - cam.ex, y - cam.ey, z - cam.ez
		local depth = (dx * cam.fx + dy * cam.fy) * cam.cos - dz * cam.sin
		if depth < 1 then return nil end
		local cu = dx * cam.fy - dy * cam.fx
		local cv = (dx * cam.fx + dy * cam.fy) * cam.sin + dz * cam.cos
		return { (cu + u0) / depth, (cu + u1) / depth, (cv + v0) / depth, (cv + v1) / depth }
	end

	local function overlaps(box, taken)
		for _, t in ipairs(taken) do
			if box[1] < t[2] and box[2] > t[1] and box[3] < t[4] and box[4] > t[3] then return true end
		end
		return false
	end

	-- Draws the signs ({ text, x, y, z, size, plate, left (nil: centred), up, optional }) in their
	-- order, each where it covers no button and no earlier sign: it moves up a row at a time until it
	-- is free. An optional sign that finds no room in two rows is left out.
	local function placeSigns(bag, signs, taken)
		for _, sg in ipairs(signs) do
			local width = signWidth(sg.text, sg.unit, sg.size)
			local pad = sg.size * 0.3
			local left = sg.left or -width / 2
			local row = sg.size + 2 * pad + sg.size * 0.2
			local up, show = sg.up, true
			if screenBox(sg.x, sg.y, sg.z, 0, 0, 1, 1) ~= nil then
				show = false
				for k = 0, (sg.optional and 1 or 5) do
					local box = screenBox(sg.x, sg.y, sg.z, left - pad, sg.up + k * row - pad, left + width + pad, sg.up + k * row + sg.size + pad)
					if not overlaps(box, taken) then
						taken[#taken + 1] = box
						up, show = sg.up + k * row, true
						break
					end
				end
				if not show and not sg.optional then
					show = true
					taken[#taken + 1] = screenBox(sg.x, sg.y, sg.z, left - pad, up - pad, left + width + pad, up + sg.size + pad)
				end
			end
			if show then sign(bag, sg.text, sg.unit, sg.x, sg.y, sg.z, sg.size, sg.plate, left, up) end
		end
	end

	-- A button: a square plate with its picture. Switched on, the plate has the button's colour and the
	-- picture is white; otherwise the plate is dark, with picture and frame in the button's colour.
	local function buttonEdges(bag, kind, at, on, radius, tint, taken, name)
		local b = board(at.x, at.y, at.z)
		local half = radius * 0.95
		if S.over == (name or kind) then
			-- Under the cursor: a white rim around it. Four bars, not a plate: the button lets what is
			-- behind it show through.
			local rim, white = half + radius * 0.16, color("label")
			boardPlate(bag, b, -rim, half, rim, rim, white)
			boardPlate(bag, b, -rim, -rim, rim, -half, white)
			boardPlate(bag, b, -rim, -half, -half, half, white)
			boardPlate(bag, b, half, -half, rim, half, white)
		end
		local col = color(tint == "white" and "selected" or tint or kind)
		boardPlate(bag, b, -half, -half, half, half, plateColor(on and (tint or kind) or "panel"))
		if not on then
			local frame = radius * 0.1
			boardPlate(bag, b, -half, half - frame, half, half, col)
			boardPlate(bag, b, -half, -half, half, -half + frame, col)
			boardPlate(bag, b, -half, -half + frame, -half + frame, half - frame, col)
			boardPlate(bag, b, half - frame, -half + frame, half, half - frame, col)
		end
		local ink = on and color(tint == "white" and "ink" or "label") or col
		-- The picture is filled columns: see tp_glyphs.lua.
		local icon = glyphs.icons[kind]
		local k = half * 0.74
		local seam = k * 0.006
		for _, run in ipairs(icon.runs) do
			boardPlate(bag, b, run[1] * k, run[2] * k, run[3] * k + seam, run[4] * k, ink)
		end
		local box = screenBox(at.x, at.y, at.z, -half, -half, half, half)
		if taken ~= nil and box ~= nil then taken[#taken + 1] = box end
	end

	-- The units the game is set to. It has no question for that, but it writes speeds in them: 100 m/s
	-- is 360 km/h or 224 mph.
	local function imperial()
		local ok, yes = pcall(function()
			local number = tonumber(string.match(tostring(api.util.formatSpeed(100)), "%d+"))
			return number ~= nil and number < 300
		end)
		return ok and yes == true
	end
	local MILE, FOOT = 1.609344, 0.3048
	-- A speed in km/h and a length in metres, as numbers in the game's units, and the names of those units.
	local function shownSpeed(kmh)
		if imperial() then return math.floor(kmh / MILE + 0.5), "mph" end
		return kmh, "km/h"
	end
	shownLength = function(metres)
		if imperial() then return metres / FOOT, "ft" end
		return metres, "m"
	end

	-- A height as the label shows it: "+8", "-2.5", "0".
	local function heightText(h)
		local r = math.floor(h * 2 + 0.5) / 2
		if r == 0 then return "0" end
		if r == math.floor(r) then return string.format("%+d", r) end
		return string.format("%+.1f", r)
	end

	-- The lines over the world: the curve coloured by slope (bridges wide, tunnels as a broken line),
	-- a ring per waypoint with a sign of its height above the ground beside it, a second ring on the
	-- waypoints that start or end a bridge or tunnel, above the selected waypoint the buttons for its
	-- height (middle), bridge (left), tunnel (right) and giving up its height, a small ring where a
	-- marked bridge or tunnel crosses something, a blue sign with the speed limit above each stretch,
	-- a sign with the steepest slope between each two waypoints, a tick and a cross at the last
	-- waypoint to build or drop the path, small rings on the track nodes near the cursor, and a ring
	-- where the cursor would dock.
	local function overlay()
		-- Heights on the signs: metres in steps of a half, or whole feet.
		local feet = imperial()
		local heightUnit = feet and "ft" or "m"
		local function heightLabel(h)
			if not feet then return heightText(h) end
			local r = math.floor(h / FOOT + 0.5)
			return r == 0 and "0" or string.format("%+d", r)
		end
		local bag = {}
		local plan = currentPlan()
		local limit = slopeLimit()
		local radius = markerRadius()
		local base = radius * 0.2
		S.cam = cameraBasis()
		local heights, slopes, speeds = {}, {}, {}
		-- Over the game's track preview the line is only the slope marking.
		local line = S.preview ~= nil and base * 0.6 or base
		if plan ~= nil then
			for i, piece in ipairs(plan.pieces) do
				if not (piece.kind == "tunnel" and i % 2 == 0) then
					local width = piece.kind == "bridge" and line * 2 or line
					local viz = lineEdge(piece, color(geo.slopeClass(piece.slope, limit)), width)
					if viz ~= nil then bag[#bag + 1] = viz end
				end
			end
			for _, c in ipairs(plan.crossings or {}) do
				-- At the height the path needs there: red where the path does not reach it.
				local name = c.short > 0 and "red" or (c.kind == "tunnel" and "tunnel" or "bridge")
				bag[#bag + 1] = ringEdge(c.x, c.y, c.need, radius * 0.4, color(name), base * 0.6)
			end
			-- Where the game refuses the path: that edge of it in red, and a red sign above the place.
			local marked = {}
			for _, fault in ipairs(faults()) do
				marked[fault.edge] = true
				heights[#heights + 1] = { text = "!", x = fault.x, y = fault.y, z = fault.z, size = radius * 1.1, plate = "red", up = radius * 1.4 }
			end
			if next(marked) ~= nil then
				for _, piece in ipairs(plan.pieces) do
					if marked[piece.edge] then
						local viz = lineEdge(piece, color("red"), line * 3)
						if viz ~= nil then bag[#bag + 1] = viz end
					end
				end
			end
			-- Two straight sections that meet at an angle: a red ring around their waypoint.
			for _, index in ipairs(plan.kinks or {}) do
				local p = S.points[index]
				if p ~= nil and p.ex ~= nil then bag[#bag + 1] = ringEdge(p.ex, p.ey, p.ez, radius * 1.7, color("red"), base) end
			end
			-- A level crossing: a ring on the street where the track crosses it.
			for _, c in ipairs(plan.levelCrossings or {}) do
				bag[#bag + 1] = ringEdge(c.x, c.y, c.z, radius * 0.55, color("crossing"), base * 0.6)
			end
			-- The speed limit of each stretch, in km/h: a blue sign above its middle. A stretch that
			-- differs from the last one shown by 2 km/h or less gets none.
			local shown
			for _, sp in ipairs(plan.speeds or {}) do
				local value, unit = shownSpeed(sp.kmh)
				if shown == nil or math.abs(value - shown) > 2 then
					shown = value
					speeds[#speeds + 1] = {
						text = tostring(value), unit = unit, x = sp.x, y = sp.y, z = sp.z, size = radius * 0.85, plate = "speed",
						up = radius * 0.8, optional = true,
					}
				end
			end
			-- The steepest slope between each two waypoints, in percent: a sign in the colour of the marking.
			for _, sl in ipairs(plan.slopes or {}) do
				slopes[#slopes + 1] = {
					text = string.format("%.1f%%", sl.slope * 100), x = sl.x, y = sl.y, z = sl.z, size = radius * 0.85,
					plate = geo.slopeClass(sl.slope, limit), up = radius * 0.8,
				}
			end
		end
		for _, hint in ipairs(S.hints) do
			bag[#bag + 1] = ringEdge(hint.x, hint.y, hint.z, radius * 0.5, color("hint"), base * 0.6)
		end
		if S.hover ~= nil then
			bag[#bag + 1] = ringEdge(S.hover.x, S.hover.y, S.hover.z, radius * 0.8, color("docked"), base)
		end
		for i, p in ipairs(S.points) do
			if p.ex ~= nil then
				local docked = p.side ~= nil or (isEnd(i) and p.snap ~= nil)
				local name = "point"
				if i == S.selected then name = "selected" elseif docked then name = "docked" end
				local size = i == S.selected and radius * 1.3 or radius
				bag[#bag + 1] = ringEdge(p.ex, p.ey, p.ez, size, color(name), base)
				if not docked then
					heights[#heights + 1] = {
						text = heightLabel(aboveGround(p)), unit = heightUnit, x = p.ex, y = p.ey, z = p.ez, size = radius * 0.9, plate = "dark",
						left = size * 1.5, up = -radius * 0.4,
					}
				end
			end
		end
		-- The signs first, so the buttons lie over them where they still meet. Signs keep clear of the buttons.
		local taken = {}
		local buttons = {}
		-- Each section has its button beside the path: the picture says what the section is.
		local menu = S.menu
		for name, place in pairs(spanControlsAt() or {}) do
			if menu ~= nil and (spanOf(name) or shapeOf(name)) == menu.index and (name == menu.name or menu.what == "kind") then
				-- Under the open menu.
			elseif spanOf(name) ~= nil then
				local kind = S.points[spanOf(name)].seg or "ground"
				buttonEdges(buttons, kind, place, kind ~= "ground", radius * SPAN_BUTTON, nil, taken, name)
			else
				local p = S.points[shapeOf(name)]
				local shape = p.follow and "parallel" or (p.straight and "straight" or "curve")
				buttonEdges(buttons, shape, place, shape ~= "curve", radius * SPAN_BUTTON, "shape", taken, name)
			end
		end
		local controls = controlsAt()
		if controls ~= nil then
			if controls.handle ~= nil then buttonEdges(buttons, "handle", controls.handle, true, radius, "white", taken) end
			if controls.remove ~= nil then buttonEdges(buttons, "remove", controls.remove, false, radius, "remove", taken) end
			if controls.reset ~= nil then buttonEdges(buttons, "reset", controls.reset, false, radius, nil, taken) end
		end
		local pathControls = pathControlsAt()
		if pathControls ~= nil and pathControls.build ~= nil then
			-- The tick is yellow while the game says the path cannot be built as it is.
			local refused = S.info ~= nil and #S.info.messages > 0
			buttonEdges(buttons, "build", pathControls.build, true, radius * 1.2, refused and "yellow" or nil, taken)
			buttonEdges(buttons, "cancel", pathControls.cancel, false, radius * 1.2, nil, taken)
		end
		if pathControls ~= nil and pathControls.continue ~= nil then
			buttonEdges(buttons, "continue", pathControls.continue, false, radius * 1.2, "selected", taken)
		end
		placeSigns(bag, heights, taken)
		if nativeUi() then
			S.nativeSigns = { slopes, speeds }
		else
			placeSigns(bag, slopes, taken)
			placeSigns(bag, speeds, taken)
		end
		for _, viz in ipairs(buttons) do bag[#bag + 1] = viz end
		-- The open menu over everything: a list of its choices, each with its picture and its name. The
		-- one in force has its colour, the one under the cursor is lit.
		local layout = menuLayout()
		if layout ~= nil then
			local b = layout.b
			boardPlate(bag, b, layout.left, layout.bottom, layout.right, layout.top, plateColor("menu"))
			for k, name in ipairs(layout.choices) do
				local v = -(k - 1) * layout.row
				if S.over == PICK .. name then
					boardPlate(bag, b, layout.left, v - layout.row / 2, layout.right, v + layout.row / 2, plateColor("lit"))
				end
				local place = { x = b.x + b.ux * v, y = b.y + b.uy * v, z = b.z + b.uz * v }
				buttonEdges(bag, name, place, name == layout.current, radius * SPAN_BUTTON, menu.what == "shape" and "shape" or nil, nil, "")
				writeText(bag, b, layout.labels[k], layout.half * 1.45, v - layout.text * 0.36, layout.text, color("label"))
			end
		end
		return bag
	end

	-- The control the cursor is on, and the waypoint it is on. A waypoint nearer to the cursor than the
	-- control goes first: seen from far away they lie close together.
	local function controlAt(pos, ray)
		local controls = controlsAt() or {}
		for name, place in pairs(pathControlsAt() or {}) do controls[name] = place end
		local control, controlAngle
		if ray ~= nil and S.menu ~= nil then
			-- The open menu lies over whatever is behind it.
			local choice = menuUnder(ray)
			if choice ~= nil then return choice, nil end
		end
		if ray ~= nil then
			control, controlAngle = controlUnder(controls, ray, PICK_ANGLE * 0.6)
			-- The buttons of the sections are smaller and stand close to the line: they are taken only
			-- where they show, so a click on the line beside them still puts a waypoint in.
			local span, spanAngle = controlUnder(spanControlsAt() or {}, ray, PICK_ANGLE * 0.6, markerRadius())
			if span ~= nil and (controlAngle == nil or spanAngle < controlAngle) then control, controlAngle = span, spanAngle end
		end
		local index, pointAngle = pickPoint(pos)
		if control ~= nil and pointAngle ~= nil and pointAngle < controlAngle then control = nil end
		return control, index
	end

	-- What the button under the cursor does, in words.
	local function controlText(control)
		local choice = pickOf(control)
		if choice == "ground" then
			return tr("Ground: the track lies on the terrain.")
		elseif choice == "bridge" then
			return tr("Bridge: level, above everything it crosses.")
		elseif choice == "tunnel" then
			return tr("Tunnel: level, below everything it crosses.")
		elseif choice == "curve" then
			return tr("Curve: a smooth bend from waypoint to waypoint.")
		elseif choice == "straight" then
			return tr("Straight: a straight line between the two waypoints.")
		elseif choice == "parallel" then
			return tr("Parallel: follows the track or street beside it.")
		elseif spanOf(control) ~= nil then
			return tr("Click: choose ground, bridge or tunnel for this section.")
		elseif shapeOf(control) ~= nil then
			return tr("Click: choose the shape of this section.")
		elseif control == "handle" then
			return tr("Drag up or down: height of this waypoint.")
		elseif control == "reset" then
			return tr("Click: put this waypoint back on the ground.")
		elseif control == "remove" then
			return tr("Click: remove this waypoint. A right click on the waypoint does the same.")
		elseif control == "build" then
			return tr("Click: build the whole path.")
		elseif control == "cancel" then
			return tr("Click: discard the path.")
		elseif control == "continue" then
			return tr("Click: go on drawing from the last waypoint.")
		end
		return nil
	end

	-- The text at the cursor, and whether it reports a problem. Only what cannot be read off the path
	-- itself: its length, steepest slope and speeds in one line, what the game refuses, a curve too
	-- tight for the track (the game only says that it cannot build), and the outcome of a build.
	local function tooltipText()
		local lines = {}
		local bad = false
		local about = S.over ~= nil and controlText(S.over) or nil
		if about ~= nil and not S.busy then return about, false end
		local plan = currentPlan()
		if #S.points == 0 then
			lines[#lines + 1] = tr("Click: set a waypoint. Rings on the tracks: start or end there to join them.")
		elseif plan ~= nil then
			local length, lengthUnit = shownLength(plan.length)
			local line = string.format(tr("%.0f %s | steepest %.1f %%"), length, lengthUnit, plan.maxSlope * 100)
			if plan.minSpeed ~= nil then
				local slow, speedUnit = shownSpeed(math.floor(plan.minSpeed * 3.6 + 0.5))
				local fast = shownSpeed(math.floor(plan.maxSpeed * 3.6 + 0.5))
				line = line .. " | " .. (slow == fast and string.format("%d %s", slow, speedUnit) or string.format(tr("%d to %d %s"), slow, fast, speedUnit))
			end
			lines[#lines + 1] = line
			local least
			pcall(function()
				local _, template = trackTemplate()
				least = template.minCurveRadius
			end)
			if type(least) == "number" and plan.minRadius < least then
				local has, unit = shownLength(plan.minRadius)
				lines[#lines + 1] = string.format(tr("Curve too tight: %.0f %s, this track needs %.0f %s"), has, unit, (shownLength(least)), unit)
			end
		end
		if plan ~= nil and #(plan.kinks or {}) > 0 then
			lines[#lines + 1] = string.format(tr("Two straight sections meet at an angle at waypoint %d (red ring): one of them has to be a curve."), plan.kinks[1])
		end
		if S.info ~= nil and #S.info.messages > 0 then
			bad = true
			lines[#lines + 1] = tr("Cannot be built: ") .. table.concat(S.info.messages, "; ")
			-- Where and why, as far as it can be told: the places carry a red sign on the path.
			local list = faults()
			for k = 1, math.min(#list, 3) do
				lines[#lines + 1] = string.format(tr("! Between waypoints %d and %d: %s"), list[k].span, list[k].span + 1, list[k].text)
			end
			if #list > 3 then lines[#lines + 1] = string.format(tr("... and %d more places"), #list - 3) end
		end
		if leadIndex() ~= nil and not S.busy then
			lines[#lines + 1] = tr("Click: set the next waypoint. Right click: stop drawing.")
		end
		if S.busy then lines[#lines + 1] = tr("Building ...") end
		if S.status ~= nil then lines[#lines + 1] = S.status end
		return table.concat(lines, "\n"), bad
	end

	-- Everything about the path in words, for the tests and for the log.
	local function detailText()
		local lines = {}
		local bad = false
		local plan = currentPlan()
		if realCount() == 0 then
			lines[#lines + 1] = tr("Click: set a waypoint. Drag: move it. Right click: remove it.")
			lines[#lines + 1] = tr("Rings on the tracks: start or end there to join them.")
			lines[#lines + 1] = tr("Above the selected waypoint: drag the arrow for the height. The button in the middle of a section makes it a bridge or a tunnel.")
			lines[#lines + 1] = tr("At the last waypoint: the tick builds the path, the cross drops it.")
		elseif plan == nil then
			lines[#lines + 1] = tr("Set the next waypoint.")
		else
			local limit = slopeLimit()
			local line = string.format(tr("%d waypoints | %.0f m | steepest %.1f %% (limit %.1f %%)"),
				realCount(), plan.length, plan.maxSlope * 100, limit * 100)
			if plan.maxSlope > limit + 1e-9 then line = line .. " !" end
			lines[#lines + 1] = line
			if plan.bridgeLength > 0 or plan.tunnelLength > 0 then
				lines[#lines + 1] = string.format(tr("Bridge %.0f m | Tunnel %.0f m"), plan.bridgeLength, plan.tunnelLength)
			end
			local okType, _, template, used = pcall(trackTemplate)
			if okType and used ~= (S.params[KEY_TRACK] or 2) then
				lines[#lines + 1] = string.format(tr("Built as %s: the chosen track type is not available yet."), tr(TRACK_LABELS[used]))
			end
			if plan.minRadius < 2000 then
				local least
				pcall(function() least = template.minCurveRadius end)
				if type(least) == "number" and plan.minRadius < least then
					lines[#lines + 1] = string.format(tr("Tightest curve %.0f m: too tight, this track needs %.0f m !"), plan.minRadius, least)
				else
					lines[#lines + 1] = string.format(tr("Tightest curve %.0f m"), plan.minRadius)
				end
			end
		end
		local p = S.selected and S.points[S.selected]
		if p ~= nil then
			if p.side ~= nil then
				lines[#lines + 1] = string.format(p.side.street and tr("Waypoint %d: beside the existing street") or tr("Waypoint %d: beside the existing track"), S.selected)
			elseif isEnd(S.selected) and p.snap ~= nil then
				lines[#lines + 1] = string.format(tr("Waypoint %d: docked to the existing track"), S.selected)
			else
				lines[#lines + 1] = string.format(tr("Waypoint %d: %s m to the ground"), S.selected, heightText(aboveGround(p)))
			end
		end
		if plan ~= nil then
			if #(plan.crossings or {}) > 0 then
				local short = 0
				for _, c in ipairs(plan.crossings) do short = math.max(short, c.short) end
				if short > 0 then
					bad = true
					lines[#lines + 1] = string.format(tr("Crossings: %d. Too close to one of them: %.1f m are missing (red ring) !"), #plan.crossings, short)
				else
					lines[#lines + 1] = string.format(tr("Crossings: %d, each cleared by %d m"), #plan.crossings, CLEAR_BRIDGE)
				end
			end
			if #(plan.levelCrossings or {}) > 0 then
				lines[#lines + 1] = string.format(tr("Level crossings: %d"), #plan.levelCrossings)
			end
			if plan.minSpeed ~= nil then
				local slow, fast = math.floor(plan.minSpeed * 3.6 + 0.5), math.floor(plan.maxSpeed * 3.6 + 0.5)
				lines[#lines + 1] = slow == fast and string.format(tr("Speed %d km/h"), slow)
					or string.format(tr("Speed %d to %d km/h"), slow, fast)
			end
		end
		if S.info ~= nil and #S.info.messages > 0 then
			bad = true
			lines[#lines + 1] = tr("Cannot be built: ") .. table.concat(S.info.messages, "; ")
		end
		if S.busy then lines[#lines + 1] = tr("Building ...") end
		if S.status ~= nil then lines[#lines + 1] = S.status end
		return table.concat(lines, "\n"), bad
	end

	local function press(pos, e)
		if S.busy then return end
		S.status = nil
		currentPlan()
		local ray = mouseRay(pos)
		if not S.cameraLogged then
			-- Once, for the log: whether the game tells where the camera is.
			S.cameraLogged = true
			say(ray and string.format("camera at %.0f %.0f %.0f, cursor at %.0f %.0f %.0f", ray.ox, ray.oy, ray.oz, pos.x, pos.y, pos.z)
				or "camera position not available: waypoints are picked on the map")
		end
		-- The controls above the selected waypoint come first: its two buttons and its height handle.
		local control, index = controlAt(pos, ray)
		-- What is under the cursor was found with the lead in place, as it shows. From here on the path
		-- is what is set.
		dropLead()
		if control == "remove" then
			removePoint(S.selected)
			return
		end
		if control == "continue" then
			S.leading = true
			redraw()
			return
		end
		if control == "build" then
			build()
			return
		end
		if control == "cancel" then
			clearPath()
			return
		end
		-- The menu of a section: a click on a choice takes it, a click on a button of a section opens
		-- that button's menu, and any other click only closes the open menu.
		local choice = pickOf(control)
		if choice ~= nil and S.menu ~= nil then
			local menu = S.menu
			S.menu = nil
			if menu.what == "kind" then setSpan(menu.index, choice) else setShape(menu.index, choice) end
			redraw()
			return
		end
		local section = spanOf(control) or shapeOf(control)
		if section ~= nil then
			S.menu = { name = control, index = section, what = spanOf(control) ~= nil and "kind" or "shape" }
			redraw()
			return
		end
		if S.menu ~= nil then
			S.menu = nil
			redraw()
			return
		end
		if control == "reset" then
			toGround()
			return
		end
		if control == "handle" then
			local p = S.points[S.selected]
			S.cam = cameraBasis()
			local b = board(p.ex, p.ey, p.ez)
			local at = b.uz >= 0.17 and heightOnUpright(ray, p.ex, p.ey) or nil
			if at ~= nil then
				-- The handle keeps its place under the cursor: the waypoint follows below it.
				S.drag = { mode = "height", offset = at - p.ez }
			else
				-- Looking (almost) straight down, moving the mouse up the screen raises the waypoint metre for metre.
				local l = math.sqrt(b.ux * b.ux + b.uy * b.uy)
				S.drag = { mode = "height", flat = true, x = pos.x, y = pos.y, fx = b.ux / l, fy = b.uy / l, startZ = p.ez }
			end
			S.dragging = true
			redraw()
			return
		end
		if index ~= nil then
			local p = S.points[index]
			S.drag = { mode = "move", ox = (p.ex or p.x) - pos.x, oy = (p.ey or p.y) - pos.y }
		else
			local on = pickCurve(pos)
			local point
			if on ~= nil and on.after < #S.points then
				-- A waypoint put on the curve keeps the curve's height there, unless both neighbours are on the ground.
				local a, b = S.points[on.after], S.points[on.after + 1]
				point = { x = on.x, y = on.y, seg = a.seg, straight = a.straight, follow = a.follow }
				if on.z ~= nil and (a.z ~= nil or b.z ~= nil) then setHeight(point, on.z, GROUND_CATCH) end
				table.insert(S.points, on.after + 1, point)
				index = on.after + 1
			else
				-- While nothing is being drawn, a click in the open sets nothing: drawing is taken up
				-- with its button at the last waypoint.
				if LEAD and not S.leading and realCount() >= 1 then return end
				point = { x = pos.x, y = pos.y }
				-- A new waypoint after a raised or lowered one continues at that height: a bridge stays level.
				local last = S.points[#S.points]
				if last ~= nil and last.z ~= nil then setHeight(point, last.z, 0.25) end
				S.points[#S.points + 1] = point
				index = #S.points
				-- Drawing goes on from here, unless the path has just arrived at a track.
				point.snap, point.side = snapsAt(point.x, point.y)
				S.leading = LEAD and not (index >= 2 and point.snap ~= nil and point.side == nil)
				proposeFollow(index - 1)
			end
			-- Docks are found once, where the waypoint is put, so zooming does not undo them. A waypoint
			-- put into a section that follows a track is beside that track as well.
			point.snap, point.side = snapsAt(point.x, point.y)
			if point.follow then point.snap, point.side = nil, sideAt(point.x, point.y, true) end
			if point.side ~= nil then point.z = nil end
			S.drag = { mode = "move", ox = 0, oy = 0 }
		end
		S.selected, S.dragging = index, true
		bump()
	end

	local function onMouse(e)
		local T = api.gui.mouse.Event.Type
		if e.type == T.Moved or e.type == T.Wheel then return false end
		if e.button == 0 then
			if e.type == T.Pressed then
				local pos = cursor()
				if pos ~= nil then press(pos, e) end
				return true
			elseif e.type == T.Released then
				S.dragging, S.drag = false, nil
				bump()
				return true
			end
		elseif e.button == 2 then
			if e.type == T.Pressed or e.type == T.PressedOutside then
				S.rmb = { x = e.x, y = e.y }
			elseif e.type == T.Clicked or e.type == T.Released then
				local from = S.rmb
				S.rmb = nil
				local moved = 0
				if from ~= nil and e.x ~= nil and e.y ~= nil then
					moved = math.max(math.abs(e.x - from.x), math.abs(e.y - from.y))
				end
				-- An open menu closes on a right click, and that is all the click does.
				if moved <= CLICK_MAX_PX and S.menu ~= nil then
					S.menu = nil
					S.lastRemove = os.clock()
					redraw()
					return true
				end
				-- Released and Clicked may both come for one click.
				if moved <= CLICK_MAX_PX and os.clock() - S.lastRemove > 0.05 and #S.points > 0 then
					-- On a waypoint: it is taken out. In the open: drawing stops, the path stays as it is set.
					local pos = cursor()
					local index = pos ~= nil and pickPoint(pos) or nil
					if index ~= nil then
						if removePoint(index) then
							S.lastRemove = os.clock()
							return true
						end
					elseif S.leading then
						S.leading = false
						dropLead()
						S.lastRemove = os.clock()
					end
				end
				-- With the debug log on, a right click in the open while nothing is drawn writes down what
				-- stands around the cursor.
				if moved <= CLICK_MAX_PX and not S.leading and debugOn() and os.clock() - (S.dumpAt or 0) > 0.3 then
					S.dumpAt = os.clock()
					local pos = cursor()
					if pos ~= nil and pickPoint(pos) == nil then
						D.dump(pos.x, pos.y, 60)
						-- and, with a crossing in the path that the game refuses, the trials on it
						if S.info ~= nil and #S.info.messages > 0 then
							local ok, err = pcall(D.trials)
							if not ok then warn("trials failed: " .. tostring(err)) end
						end
					end
				end
				-- A right click is this tool's, whatever it did: left to the game, it closes the tool.
				-- A drag with the right button stays the game's.
				if moved <= CLICK_MAX_PX then return true end
			end
		end
		return false
	end

	local function step()
		if S.busy and os.clock() - S.busySince > BUILD_TIMEOUT then
			S.busy = false
			setStatus(tr("Not built: the game gave no answer."))
		end
		-- The signs and buttons face the camera and keep their size on the screen: when the camera has
		-- turned, moved or zoomed, they are drawn again, at most CAMERA_PACE apart.
		if #S.points > 0 then
			local now = os.clock()
			if nativeUi() or now - (S.camAt or 0) >= CAMERA_PACE then
				local cam = cameraBasis()
				local seen = S.camSeen
				if cam ~= nil then
					local size = markerRadius()
					local moved = seen == nil
						or (nativeUi() and (cam.ex ~= seen.ex or cam.ey ~= seen.ey or cam.ez ~= seen.ez or cam.fx ~= seen.fx or cam.fy ~= seen.fy or cam.sin ~= seen.sin))
						or cam.fx * seen.fx + cam.fy * seen.fy < 0.9994
						or math.abs(cam.sin - seen.sin) > 0.02
						or math.abs(size - seen.size) > seen.size * 0.03
						or math.abs(cam.ex - seen.ex) + math.abs(cam.ey - seen.ey) > math.max(5, cam.ez * 0.05)
					if moved then
						cam.size = size
						S.camSeen, S.camAt = cam, now
						redraw()
					end
				end
			end
		end
		if S.dragging and S.selected ~= nil and S.drag ~= nil then
			local p = S.points[S.selected]
			local drag = S.drag
			if p ~= nil and drag.mode == "height" then
				local pos = cursor()
				local z
				if pos ~= nil and drag.flat then
					z = drag.startZ + (pos.x - drag.x) * drag.fx + (pos.y - drag.y) * drag.fy
				elseif pos ~= nil then
					local ray = mouseRay(pos)
					local at = ray and heightOnUpright(ray, p.ex, p.ey) or nil
					if at ~= nil then z = at - drag.offset end
				end
				if z ~= nil then
					z = math.floor(z / HEIGHT_GRID + 0.5) * HEIGHT_GRID
					if setHeight(p, z, GROUND_CATCH) then bump() end
				end
			elseif p ~= nil then
				local pos = cursor()
				if pos ~= nil then
					local x, y = pos.x + drag.ox, pos.y + drag.oy
					if math.abs(x - p.x) > 0.2 or math.abs(y - p.y) > 0.2 then
						p.x, p.y = x, y
						p.snap, p.side = snapsAt(x, y)
						if p.side ~= nil then p.z = nil end
						bump()
					end
				end
			end
		end
		-- The button under the cursor lights up and explains itself.
		local over, onPoint, at
		if not S.dragging and not S.busy then
			at = cursor()
			if at ~= nil then
				local ok, control, index = pcall(function() return controlAt(at, mouseRay(at)) end)
				if ok then over, onPoint = control, index end
			end
		end
		-- The waypoint under the cursor shows its buttons, as a click on it would.
		if onPoint ~= nil and over == nil and S.menu == nil and onPoint ~= S.selected then
			S.selected = onPoint
			redraw()
		end
		-- While drawing, the path leads to the cursor. On a button or a waypoint the lead waits where
		-- it is, so nothing moves under the cursor.
		if S.leading and at ~= nil and realCount() > 0 then
			-- Close to the last waypoint there is no lead: its buttons are there, and the path must not
			-- bend under the cursor on the way to them.
			local last = S.points[realCount()]
			local dx, dy = at.x - (last.ex or last.x), at.y - (last.ey or last.y)
			if dx * dx + dy * dy < (markerRadius() * LEAD_START) ^ 2 then
				dropLead()
			elseif over == nil and onPoint == nil and S.menu == nil then
				moveLead(at)
			end
		elseif leadIndex() ~= nil and (S.busy or not S.leading) then
			dropLead()
		end
		-- An open menu whose section is gone closes.
		if S.menu ~= nil and S.points[S.menu.index + 1] == nil then
			S.menu = nil
			redraw()
		end
		if over ~= S.over then
			S.over = over
			redraw()
		end
		refreshHints()
		refreshPreview()
	end

	-- The trial's items: what stands where on the screen. Each { key, h, v (its place as a share of
	-- the screen's width and height), text, tooltip, onClick (a button) or plate (a sign) }.
	-- The game gives the place on the screen of a place in the world (world2Screen); which way its y
	-- runs is found by asking for a place above another.
	function N.items()
		local items = {}
		local camera = api.gui.camera
		local size = camera.getSize()
		local width, height = size.x or size[1], size.y or size[2]
		if not (type(width) == "number" and type(height) == "number" and width > 0 and height > 0) then return items end
		local function screen(x, y, z)
			local q = camera.world2Screen(vec3(x, y, z))
			return q.x or q[1], q.y or q[2]
		end
		local fromTop
		local function place(x, y, z)
			local sx, sy = screen(x, y, z)
			if fromTop == nil then
				local _, above = screen(x, y, z + 50)
				fromTop = above <= sy
			end
			if not fromTop then sy = height - sy end
			if sx < 0 or sx > width or sy < 0 or sy > height then return nil end
			return sx / width, sy / height
		end
		local radius = markerRadius()
		for kind, signs in ipairs(S.nativeSigns or {}) do
			for k, sg in ipairs(signs) do
				-- slope signs a little below the place, speed signs a little above, so the two stand apart
				local h, v = place(sg.x, sg.y, sg.z + radius * (kind == 1 and 0.4 or 2.2))
				if h ~= nil then
					items[#items + 1] = { key = "sign" .. kind .. "_" .. k, h = h, v = v, text = sg.text .. (sg.unit and (" " .. sg.unit) or ""), plate = sg.plate }
				end
			end
		end
		local count = realCount()
		local p = S.points[count]
		local plan = currentPlan()
		if p ~= nil and p.ex ~= nil and not S.busy then
			local h, v = place(p.ex, p.ey, p.ez)
			if h ~= nil then
				-- one row below the waypoint: build | discard | go on drawing
				local row = math.min(0.97, v + 0.05)
				if plan ~= nil and #plan.edges > 0 and count >= 2 then
					items[#items + 1] = { key = "build", h = h - 0.045, v = row, text = tr("Build"), tooltip = tr("Click: build the whole path."), onClick = function()
						local ok, err = pcall(build)
						if not ok then warn("build failed: " .. tostring(err)) end
					end }
					items[#items + 1] = { key = "cancel", h = h, v = row, text = tr("Discard"), tooltip = tr("Click: discard the path."), onClick = function()
						clearPath()
					end }
				end
				if LEAD and not S.leading then
					items[#items + 1] = { key = "continue", h = h + 0.05, v = row, text = tr("Go on"), tooltip = tr("Click: go on drawing from the last waypoint."), onClick = function()
						S.leading = true
						redraw()
					end }
				end
			end
		end
		return items
	end

	N.PLATES = {
		speed = { 0.10, 0.28, 0.48, 0.85 }, green = { 0.12, 0.42, 0.20, 0.85 }, yellow = { 0.62, 0.48, 0.05, 0.85 }, red = { 0.66, 0.10, 0.10, 0.85 },
	}
	N.Recipe = react.RegisterRecipe(RECIPE .. "Ui", function(param)
		local children = {}
		for _, it in ipairs(param.items or {}) do
			local ok, node = pcall(function()
				local item
				if it.onClick ~= nil then
					item = builtin.Button{
						content = builtin.TextView{ text = it.text },
						onClick = it.onClick,
						meta = { localKey = it.key, tooltip = it.tooltip },
					}
				else
					-- A plate in the sign's colour, if the game's style sheet can be made here.
					local sheet
					pcall(function()
						local maker = rawget(_G, "StyleSheet") or (api.gui and api.gui.StyleSheet) or (api.type and api.type.StyleSheet)
						local made = maker.new()
						local c = N.PLATES[it.plate] or N.PLATES.speed
						made.backgroundColor = api.type.Vec4f.new(c[1], c[2], c[3], c[4])
						made.color = api.type.Vec4f.new(1, 1, 1, 1)
						made.padding = api.type.Vec4f.new(2, 6, 2, 6)
						sheet = made
					end)
					item = builtin.TextView{ text = it.text, meta = { localKey = it.key, styleSheet = sheet } }
				end
				return builtin.FloatingLayoutChild{ h = it.h, v = it.v, localKey = it.key, item = item }
			end)
			if ok then children[#children + 1] = node else warn("game UI item failed: " .. tostring(node)) end
		end
		return builtin.FloatingLayout{ children = children }
	end)

	local Action = react.RegisterRecipe(RECIPE, function(param)
		-- All hooks first, in a fixed order. The isActive gate comes after them.
		local drawState = react.useState(S.draw)
		local refParam = react.useRef(param)
		local refWasActive = react.useRef(false)
		refParam:set(param)

		react.onEvent(EV_PARAM, function(_name, payload)
			if type(payload) ~= "table" or payload.key == nil then return end
			S.params[payload.key] = payload.value
			bump()
		end)
		react.onStep(function()
			local prm = refParam:get()
			local active = prm.isActive == true
			if active and not refWasActive:get() then
				-- The toolbar fires no event for the values it starts with.
				pcall(function()
					for key, value in pairs(prm.getCurrentParams() or {}) do S.params[key] = value end
				end)
				bump()
			end
			refWasActive:set(active)
			if active then
				local ok, err = pcall(step)
				if not ok then warn("step failed: " .. tostring(err)) end
			end
			if drawState:old() ~= S.draw then drawState:set(S.draw) end
		end)

		local actionFn = function()
			local _ = drawState:old()   -- draw again after every change
			react.onMount(function() S.layerUp = true end)
			react.onUnmount(function()
				S.layerUp = false
				S.dragging, S.drag = false, nil
			end)
			-- What is in the way of the path lights up in this colour.
			local mark = api.type.Vec4f.new(1, 0.15, 0.1, 0.6)
			local children = {
				builtin.Selector{
					filter = function(_entity) return false end,
					onSelect = function() return true end,
					onProcessMouseEvent = function(e)
						local ok, consumed = pcall(onMouse, e)
						if not ok then
							warn("mouse failed: " .. tostring(consumed))
							return false
						end
						return consumed == true
					end,
					selectionColor = mark,
					selectionOutlineColor = mark,
					selectionOutlineColor1 = mark,
				},
			}
			-- Underground view, as in the game's own track tool: the ground turns pale and see-through,
			-- and tunnels show.
			if S.params[KEY_UNDERGROUND] == 1 then
				local layer = undergroundLayer()
				if layer ~= nil then children[#children + 1] = builtin.LayerConfig{ config = layer } end
			end
			local inTheWay = {}
			local preview = S.preview
			if preview ~= nil then
				children[#children + 1] = builtin.ProposalViewer{
					simpleProposal = preview.proposal,
					proposalId = preview.id,
					entityForRefundableContext = api.engine.util.getPlayer(),
					onCreateProposalData = function(proposalData)
						local ok, err = pcall(takeProposalData, preview.id, proposalData)
						if not ok then warn("preview data failed: " .. tostring(err)) end
					end,
				}
				if S.info ~= nil and S.info.id == preview.id then inTheWay = S.info.entities end
			end
			local okBag, bag = pcall(overlay)
			if not okBag then
				warn("lines failed: " .. tostring(bag))
				bag = {}
			end
			-- Only one EdgeRenderable per recipe: the engine asserts on more.
			if #bag > 0 then
				children[#children + 1] = builtin.EdgeRenderable{ edges = bag, ignoreDepth = true }
			end
			-- The trial: the game's own buttons and labels over the path.
			if nativeUi() then
				local okItems, items = pcall(N.items)
				if not okItems then
					warn("game UI failed: " .. tostring(items))
				elseif #items > 0 then
					local okUi, node = pcall(function() return builtin.FullScreenComponent{ recipe = N.Recipe, param = { items = items } } end)
					if okUi then children[#children + 1] = node else warn("game UI failed: " .. tostring(node)) end
				end
			end
			local okText, text, bad = pcall(tooltipText)
			if okText and text ~= "" and constructionUi ~= nil and type(constructionUi.SimpleTooltipRecipe) == "function" then
				local cost = nil
				if preview ~= nil and S.info ~= nil and S.info.id == preview.id and type(S.info.costs) == "number" then
					cost = S.info.costs
				end
				children[#children + 1] = builtin.ActionTooltip{
					recipe = constructionUi.SimpleTooltipRecipe,
					param = { message = { message = text, bad = bad }, cost = cost },
				}
			end
			return builtin.ActionDescriptor{
				tool = "track-path-planner-tool",
				crosshair = false,
				terrainCirclePolicy = "Never",
				highlightedEntities = inTheWay,
				-- No onBack: Esc is the construction menu's, as in every other tool.
				children = children,
			}
		end

		if not param.isActive then return nil end
		param.setActionFn(actionFn, RECIPE)
		return nil
	end)

	-- ---------------------------------------------------------------- toolbar

	local function fire(event, payload)
		pcall(function() api.gui.fireReactEvent(event, payload or {}) end)
	end

	local function enabled()
		return "Enabled"
	end

	-- The layer of the underground view; nil when the game does not offer it.
	local undergroundConfig
	undergroundLayer = function()
		if undergroundConfig == nil then
			local ok, config = pcall(function()
				local c = api.type.LayerConfig.new()
				c.undergroundMode = true
				return c
			end)
			if not ok then
				warn("underground view failed: " .. tostring(config))
				undergroundConfig = false
				return nil
			end
			-- The pale ground of the game's own tools; without it the view still works.
			pcall(function()
				local colors = api.gui.genericRep.get(api.gui.genericRep.find("::/gui/layers/layer_colors.gres")).data
				constructionUi.makeWhiteScreen(config, colors)
			end)
			undergroundConfig = config
		end
		return undergroundConfig or nil
	end

	local function choice(key, name, tooltip, values, default, uiType)
		return {
			key = key,
			name = name,
			tooltip = tooltip,
			values = values,
			defaultIndex = default,
			uiType = uiType,
			yearFrom = 0,
			yearTo = 0,
			resetOnMenuClose = false,
			location = api.type.enum.ScriptParamLocation.Toolbar,
			onChangeFn = function(newValue)
				fire(EV_PARAM, { key = key, value = newValue })
			end,
			checkEnabledFn = enabled,
		}
	end

	-- The bridge or tunnel choice as the game's track tool shows it: icons that open a list of the
	-- types the year offers, with "none" first. Its value is the id of the type, -1 for none.
	local function structure(key, rep, kind, tooltip)
		return {
			group = "resources",
			key = key,
			tooltip = tooltip,
			defaultIndex = 2,
			yearFrom = 0,
			yearTo = 0,
			location = api.type.enum.ScriptParamLocation.Toolbar,
			hideLabel = true,
			getFilterObjectsFn = function()
				local objects, best = structureObjects(rep, kind)
				return objects or {}, best
			end,
			resetOnDefinitionChange = false,
			resetOnCategoryChange = false,
			resetOnMenuClose = false,
			onChangeFn = function(newValue)
				fire(EV_PARAM, { key = key, value = newValue })
			end,
			checkEnabledFn = enabled,
		}
	end

	local function getDefinition(constructionDefinition)
		local types = api.type.enum.ScriptParamType
		local trackLabels, slopeLabels = {}, {}
		for i, text in ipairs(TRACK_LABELS) do trackLabels[i] = tr(text) end
		for i, v in ipairs(SLOPES) do slopeLabels[i] = string.format("%.1f %%", v / 100) end

		local slope = choice(KEY_SLOPE, tr("Slope limit"),
			tr("The slope marking is green up to three quarters of this slope, yellow up to it, and red above it. It does not stop the build."),
			slopeLabels, SLOPE_DEFAULT, types.Slider)
		slope.numbers = SLOPES

		local params = {
			choice(KEY_TRACK, tr("Track type"), tr("The track that is built. A type that the year does not offer yet is replaced by the next simpler one."),
				trackLabels, 2, types.Button),
			choice(KEY_CATENARY, tr("Catenary"), tr("Build the track with catenary, where the year offers it."),
				{ tr("No"), tr("Yes") }, 1, types.Button),
			slope,
		}
		-- 1 = on, as in the game's own tools.
		local underground = choice(KEY_UNDERGROUND, tr("Underground"), tr("Underground view: the ground turns see-through and tunnels show."),
			{ tr("Yes"), tr("No") }, 2, types.Button)
		underground.group = KEY_UNDERGROUND
		underground.stepValueFn = function(value) return (value % 2) + 1 end
		pcall(function() underground.displayMode = api.type.enum.ScriptParamDisplayMode.Horizontal end)
		params[#params + 1] = underground
		-- Without the game's list of types the tool takes the first bridge and tunnel by itself.
		if menuCategoryUtil ~= nil then
			params[#params + 1] = structure(KEY_BRIDGE, api.res.bridgeTypeRep, "Bridge", tr("Use this bridge type when needed."))
			params[#params + 1] = structure(KEY_TUNNEL, api.res.tunnelTypeRep, "Tunnel", tr("Use this tunnel type when needed."))
		end
		-- Nothing else is in the toolbar: heights, sections, building and dropping are done on the path.

		return {
			resName = constructionDefinition,
			name = tr("Better Track Planner"),
			description = tr("Plan a whole line with waypoints before anything is built: click to set them, drag to move them. Bridges, fly-overs, tunnels and underpasses get their height by themselves. The preview shows the tracks, slope and speed. One click builds it all."),
			icon = { icon = MOD .. "::/gui/better_track_planner/tool.tga" },
			previewIcon = { icon = MOD .. "::/gui/better_track_planner/tool_preview.tga" },
			availability = { yearFrom = 0, yearTo = 0 },
			action = "ACTION_CUSTOM",
			customAction = { recipe = Action, customParam = nil },
			constructions = {},
			categories = {},
			params = params,
			menuCategory = {
				categories = {
					{ category = "rail_tools", order = 5 },
				},
			},
		}
	end

	return {
		getDefinition = getDefinition,
		-- Not for the game: what the tests do without the mouse.
		actions = {
			raise = function(steps) changeHeight(steps or 1) end,
			ground = function() toGround() end,
			build = function() build() end,
			undo = function() removePoint(nil) end,
			clear = function()
				if not S.busy then
					S.status = nil
					clearPath()
				end
			end,
		},
		-- Not for the game: what the section after a waypoint is, for the tests: its kind and its shape.
		levelCrossings = function(on) LEVEL_CROSSINGS = on end,
		closeMenu = function() S.menu = nil end,
		lead = function(on)
			LEAD = on
			if not on then
				S.leading = false
				dropLead()
			end
		end,
		leading = function() return S.leading == true, leadIndex() end,
		pointControls = function() return controlsAt() end,
		pathControls = function() return pathControlsAt() end,
		hints = function() return S.hints, S.hover end,
		faults = function() return faults() end,
		draws = function() return S.draw end,
		native = function(on) N.asked, N.on = true, on end,
		nativeItems = function() return N.items() end,
		section = function(index)
			local p = S.points[index]
			if p == nil then return nil end
			return p.seg or "ground", p.follow and "parallel" or (p.straight and "straight" or "curve")
		end,
		-- Not for the game: where the choices of the open menu are, for the tests.
		menuControls = function()
			local ok, controls = pcall(menuControlsAt)
			return ok and controls or {}
		end,
		-- Not for the game: where the buttons of the sections are, for the tests.
		spanControls = function()
			local ok, controls = pcall(spanControlsAt)
			return ok and controls or {}
		end,
		-- Not for the game: the state of the path in words, for the tests.
		detailText = function()
			local ok, text = pcall(detailText)
			return ok and text or tostring(text)
		end,
	}
end

function data()
	if exports == nil then exports = make() end
	return exports
end

return data()
