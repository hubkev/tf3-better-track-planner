-- Better Track Planner, what the other modules stand on: the log, the settings, the shared state
-- of the path, and what is read from the game (ground, camera, edges, docks, bridge, tunnel and
-- track types).
--
-- One of the modules of better_track_planner.script.lua, which loads them in order and hands each
-- the table B: what the modules before it share (the first lines below) and what this one adds for
-- those after it (the last lines). Plain Lua 5.1; no global variables.
return function(B)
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

	-- Functions that an earlier module calls and a later one defines (the places of buttons are needed
	-- to pick them, and depend on how things are drawn).
	local F = {}

	-- The log (stdout.txt of the game). A failure inside the mod is always written, each one once.
	-- Everything else is written only while the mod setting "Debug log" is on, which is read on every
	-- use: it is only asked when there is a line to write.
	local LOG_KEY, LOG_ON = "btp_log", 2   -- mod.json param; settings reach scripts as 1-based indices
	local warned = {}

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
	-- The track type and the catenary have keys of their own since the type is chosen from the game's
	-- list: what the game kept under the old keys (an index of three buttons) means nothing here.
	local KEY_TRACK = "tpp_track_type"       -- the id of the track's street template
	local KEY_CATENARY = "tpp_catenary_on"   -- 1 = with catenary, as the game's own switches count
	local KEY_SLOPE = "tpp_slope"
	local KEY_BRIDGE = "tpp_bridge"
	local KEY_TUNNEL = "tpp_tunnel"
	local KEY_GUIDES = "tpp_guides"
	-- Tracks within so many metres of a height are at that height: on the ground at a place, or
	-- where the line of sight meets a bridge or a tunnel.
	local LEVEL = 3
	local KEY_UNDERGROUND = "undergroundMode"   -- the game's own key: its hotkey for the view finds it

	-- The track types of the game itself, for where it does not list its street templates, and the
	-- one that is chosen at first.
	local TRACK_TYPES = { "simple", "standard", "high_speed" }
	local TRACK_FIRST = "standard"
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
	local NODE_PULL = 0.4       -- a track node docks from this share of the docking reach farther than a point on a track
	local SPLIT_MIN = 6         -- a dock on a track keeps this distance to the ends of that track, metres
	local HINT_MAX = 40         -- most dock hints drawn at once
	local STREET_GAP = 1.0      -- between the edge of a street and the bed of a track beside it, metres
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
		levelCrossings = true,   -- sections on the ground are joined to the streets and tracks they cross
		lead = true,             -- while drawing, the path runs on to the cursor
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

	-- How long the mod's own work takes, for the log and for pacing that work on long paths.
	-- perfDone("plan", t0) notes one run that began at os.clock() == t0. S.perf.last[name] is the time
	-- of the last run in seconds; sum and count are per log line.
	S.perf = { last = {}, sum = {}, count = {}, frames = 0, gaps = 0, worst = 0 }
	local function perfDone(name, t0)
		local p = S.perf
		local took = os.clock() - t0
		p.last[name] = took
		p.sum[name] = (p.sum[name] or 0) + took
		p.count[name] = (p.count[name] or 0) + 1
		return took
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

	-- What is read from the world while a path is planned: the same places are asked for with every
	-- move of the mouse, and each question to the game takes its time. The answers are kept until the
	-- world may have changed: the tool is opened, something is built, a setting changes, or
	-- WORLD_KEEP seconds have passed. z: terrain heights by place; cells and curves: see curvesNear.
	local WORLD_KEEP = 20
	local function world()
		local w = S.world
		local now = os.clock()
		-- (The checks change their world between two plans without a word: there nothing is kept past a change of the path.)
		if w == nil or now - w.at > WORLD_KEEP or w.count > 400000 or (S.unpaced and w.version ~= S.version) then
			w = { at = now, z = {}, cells = {}, curves = { ground = {}, bridge = {}, tunnel = {} }, count = 0, version = S.version }
			S.world = w
		end
		return w
	end
	local function forgetWorld()
		S.world = nil
	end

	-- The height of the terrain, kept by place on a grid of a quarter of a metre.
	local function terrainZ(x, y)
		local w = world()
		local key = math.floor(x * 4 + 0.5) * 4194304 + math.floor(y * 4 + 0.5)
		local z = w.z[key]
		if z ~= nil then return z end
		local ok, h = pcall(function() return api.engine.terrain.getHeightAt(vec2(x, y)) end)
		z = ok and type(h) == "number" and h or 0
		w.z[key] = z
		w.count = w.count + 1
		return z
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
	-- The size is that of the camera as it was last drawn for (S.camSeen, see the step): signs and
	-- buttons are then the same from one drawing to the next and their lines can be kept.
	local function markerRadius(live)
		if not live and S.camSeen ~= nil and S.camSeen.size ~= nil then return S.camSeen.size end
		local ok, h = pcall(function() return api.gui.camera.getHeightAboveTerrain() end)
		local r = 6
		if ok and type(h) == "number" then
			r = h * 0.02
			if r < 4 then r = 4 elseif r > 40 then r = 40 end
		end
		return r
	end

	-- Size of the signs and buttons, in metres: that of the markers, but never more than a share of
	-- how far the camera is from the spot it looks at. From close by a marker keeps its least size,
	-- so it stays larger than the track is wide and can be taken; a sign or a button of that size
	-- would fill the screen. So from close by they stay as large on the screen as they are from
	-- farther away, however flat the camera looks.
	local SIGN_SHARE, SIGN_LEAST = 0.016, 0.3
	local function signRadius(live)
		if not live and S.camSeen ~= nil and S.camSeen.sign ~= nil then return S.camSeen.sign end
		local r = markerRadius(live)
		local cam = B.liveCamera ~= nil and B.liveCamera() or nil
		if cam ~= nil and cam.dist ~= nil then r = math.min(r, math.max(cam.dist * SIGN_SHARE, SIGN_LEAST)) end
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

	-- The streets and tracks at a node, whichever way the game lists them.
	local function segmentsAt(id)
		local out = {}
		local system = api.engine.system.streetSystem
		for _, list in ipairs({ system.getNodeSegments(id) or {}, system.getNodeTrackSegments(id) or {} }) do
			for _, edge in ipairs(list) do out[#out + 1] = edge end
		end
		return out
	end
	-- Whether a node the path remembers is still a node. One that was taken out can stay behind in
	-- the game as an empty shell, and to ask the game for the node part of a shell, or to name the
	-- shell in a proposal, brings the game down. A node that is a node has streets or tracks at it,
	-- and that can be asked of any thing.
	local function nodeAlive(id)
		if id == nil then return false end
		local ok, there = pcall(function()
			return api.engine.entityExists(id) and #segmentsAt(id) > 0
		end)
		return ok and there == true
	end

	-- Whether what a waypoint of the path holds on to is still there: a node (dock.node), or an
	-- edge (dock.edge) with the two nodes it was seen to end at (dock.node0, dock.node1). An edge is
	-- there if both its nodes are and it is one of the streets or tracks at the first. Asked when the
	-- tool is opened again: tracks, streets and stations are only taken out while it is closed.
	local function stillThere(dock)
		if dock == nil then return true end
		if dock.edge == nil then return nodeAlive(dock.node) end
		if not nodeAlive(dock.node0) or not nodeAlive(dock.node1) then return false end
		local ok, found = pcall(function()
			for _, id in ipairs(segmentsAt(dock.node0)) do
				if id == dock.edge then return true end
			end
			return false
		end)
		return ok and found == true
	end
	B.stillThere = stillThere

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

	-- What the track at a dock is: "bridge", "tunnel" or nil for a track on the ground. At a node
	-- where tracks of different kinds meet (a bridge's or a tunnel's end) it is the ground.
	local function kindOfDock(dock)
		local ok, kind = pcall(function()
			local types = api.type.enum.BaseEdgeType
			local function kindOf(id)
				local edge = component(id, "BASE_EDGE")
				if edge == nil then return nil end
				return edge.type == types.BRIDGE and "bridge" or (edge.type == types.TUNNEL and "tunnel" or "ground")
			end
			if dock.kind == "edge" then return kindOf(dock.edge) end
			local found
			for _, id in ipairs(trackEdgesAt(dock.node)) do
				local one = kindOf(id)
				if one ~= nil then
					if found ~= nil and found ~= one then return nil end
					found = one
				end
			end
			return found
		end)
		if ok and kind ~= "ground" then return kind end
		return nil
	end
	B.kindOfDock = kindOfDock

	-- Where a path can join the tracks near (x, y): a track node within radius, or a point of a track
	-- without stops on it. { kind = "node", node } or { kind = "edge", edge, u }, both with x, y, z and
	-- the exits (see exitsOfNode). nil when no track is in reach.
	-- A node goes before a point on a track, which has to be split, unless the track is clearly
	-- nearer: beside a switch the cursor on the next track docks to that track, not to the switch.
	-- Of two nodes close together the open end of a track goes first, where a track goes on from:
	-- at the end of a station's track that is the one a line out of the station starts at.
	-- With `level` only tracks at about that height count (within LEVEL): a place on the ground
	-- under a bridge or over a tunnel is not on the bridge or in the tunnel.
	local function dockAt(x, y, radius, level)
		local ok, found = pcall(function()
			local octree = api.engine.util.octree
			local pull = radius * NODE_PULL
			local node, nodeD, nodeScore
			for _, id in ipairs(octree.findEntitiesInCircle(vec2(x, y), radius, api.type.ComponentType.BASE_NODE) or {}) do
				local comp = component(id, "BASE_NODE")
				if comp ~= nil then
					local p = comp.position
					local d = math.sqrt((p.x - x) * (p.x - x) + (p.y - y) * (p.y - y))
					if d <= radius and (level == nil or math.abs(p.z - level) <= LEVEL) then
						local exits = exitsOfNode(id)
						local score = d - (#exits == 1 and pull or 0)
						if #exits > 0 and (nodeScore == nil or score < nodeScore) then
							node, nodeD, nodeScore = { kind = "node", node = id, x = p.x, y = p.y, z = p.z, exits = exits }, d, score
						end
					end
				end
			end
			local best, bestD
			for _, id in ipairs(octree.findEntitiesInCircle(vec2(x, y), radius, api.type.ComponentType.BASE_EDGE) or {}) do
				local edge = component(id, "BASE_EDGE")
				-- A track with a stop or a waypoint on it is not split. Signals go with their part.
				local signals = edge ~= nil and isTrack(edge) and signalsOn(edge) or nil
				if signals ~= nil then
					local p0, t0, p1, t1 = edgeCurve(edge)
					if p0 ~= nil then
						local u, d = geo.nearestOnEdge(p0, t0, p1, t1, x, y)
						local length = geo.edgeLength(p0, t0, p1, t1)
						-- Right at a signal the game builds no switch: the dock keeps a little distance to
						-- each signal of the track, on the side of it where the cursor is.
						local room = geo.SIGNAL_ROOM * 1.1 / math.max(length, 1e-6)
						for _ = 1, 2 do
							for _, signal in ipairs(signals) do
								if math.abs(u - signal.u) < room then u = signal.u + (u >= signal.u and room or -room) end
							end
						end
						for _, signal in ipairs(signals) do
							if math.abs(u - signal.u) < room * 0.99 or u <= 0 or u >= 1 then d = radius + 1 end
						end
						if d <= radius and (bestD == nil or d < bestD) and u * length >= SPLIT_MIN and (1 - u) * length >= SPLIT_MIN then
							local pos, der = geo.edgeAt(p0, t0, p1, t1, u)
							local l = math.sqrt(der.x * der.x + der.y * der.y)
							if l > 1e-6 and (level == nil or math.abs(pos.z - level) <= LEVEL) then
								local dx, dy, slope = der.x / l, der.y / l, der.z / l
								best, bestD = {
									kind = "edge", edge = id, node0 = edge.node0, node1 = edge.node1, u = u, x = pos.x, y = pos.y, z = pos.z,
									exits = { { x = dx, y = dy, slope = slope }, { x = -dx, y = -dy, slope = -slope } },
								}, d
							end
						end
					end
				end
			end
			if node ~= nil and (best == nil or nodeD <= bestD + pull) then return node end
			return best
		end)
		if ok then return found end
		warn("dock search failed: " .. tostring(found))
		return nil
	end

	-- The track nodes within radius of (x, y): where a path can start or end without splitting a track.
	-- If there are more than HINT_MAX, the nearest: not the first the game happens to name, which left
	-- out nodes right at the cursor and showed ones farther away.
	local function trackNodesNear(x, y, radius)
		local out = {}
		pcall(function()
			for _, id in ipairs(api.engine.util.octree.findEntitiesInCircle(vec2(x, y), radius, api.type.ComponentType.BASE_NODE) or {}) do
				if #trackEdgesAt(id) > 0 then
					local comp = component(id, "BASE_NODE")
					if comp ~= nil then
						local p = comp.position
						out[#out + 1] = { node = id, x = p.x, y = p.y, z = p.z, far = (p.x - x) ^ 2 + (p.y - y) ^ 2 }
					end
				end
			end
		end)
		table.sort(out, function(a, b)
			if a.far ~= b.far then return a.far < b.far end
			return a.node < b.node
		end)
		for k = #out, HINT_MAX + 1, -1 do out[k] = nil end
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

	-- The track types on offer, as the game's own choice of a bridge or tunnel takes them: every
	-- street template that is a track, of the game or of any mod, that the year offers. A type with
	-- catenary is not listed by itself: it is the twin of the one without, and the switch of the
	-- toolbar chooses between the two. Slowest first.
	-- Each has id (the template's id), name, iconPath, speedLimit, availability, menuCategory and
	-- carriers: plain values only, as they go to the game's list.
	-- Second result: the index of the one that is chosen at first. Third: for the mod itself, by
	-- id, { res (the template's resource name), template }.
	local function trackName(id, name)
		-- The name as the game finds the template by it: the build hands it that name.
		local plain = tostring(name)
		for _, candidate in ipairs({ plain, (string.gsub(plain, "^[^:]*::", "::")), "::" .. plain }) do
			local ok, found = pcall(function() return api.res.streetTemplateRep.find(candidate) end)
			if ok and found == id then return candidate end
		end
		return plain
	end
	-- The templates do not change while the game runs, and what the year offers changes with the
	-- year only: both are looked up once.
	local allTracks, tracksOf = nil, {}
	local function trackObjects()
		local year = api.engine.util.getYear()
		if tracksOf.year == year then return tracksOf.objects, tracksOf.first, tracksOf.info end
		if allTracks == nil then
			allTracks = {}
			pcall(function()
				local track = api.type.enum.RoadType.TRACK
				for id, name in pairs(api.res.streetTemplateRep.getAll()) do
					local template = api.res.streetTemplateRep.get(id)
					local twin = template.catenaryRemove
					if (template.roadType == track or tostring(template.roadType) == "TRACK") and (twin == nil or twin == "") then
						allTracks[#allTracks + 1] = { id = id, res = trackName(id, name), template = template }
					end
				end
			end)
			if #allTracks == 0 then
				-- Without the game's list: its own three types, by their names.
				for _, kind in ipairs(TRACK_TYPES) do
					local res = "::/infrastructure/track/" .. kind .. "/" .. kind .. ".street_template"
					local id = api.res.streetTemplateRep.find(res)
					if id ~= nil and id >= 0 then
						allTracks[#allTracks + 1] = { id = id, res = res, template = api.res.streetTemplateRep.get(id) }
					end
				end
			end
			for _, entry in ipairs(allTracks) do
				local template = entry.template
				pcall(function() entry.speed = template.laneConfigs[1].speed end)
				pcall(function() entry.name, entry.icon = template.description.name, template.description.icon end)
				entry.speed, entry.name, entry.icon = entry.speed or 0, entry.name or entry.res, entry.icon or ""
			end
			table.sort(allTracks, function(a, b)
				if a.speed ~= b.speed then return a.speed < b.speed end
				return a.res < b.res
			end)
		end
		local objects, info, first = {}, {}, nil
		for _, entry in ipairs(allTracks) do
			if availableIn(entry.template, year) then
				local from, to = 0, 0
				pcall(function() from, to = entry.template.availability.yearFrom or 0, entry.template.availability.yearTo or 0 end)
				objects[#objects + 1] = {
					id = entry.id, name = entry.name, iconPath = entry.icon, speedLimit = entry.speed,
					availability = { yearFrom = from, yearTo = to },
					-- The game's list keeps its order by this: the order of this one.
					menuCategory = { categories = { { category = "tracks", order = #objects + 1, filterCategories = {} } } },
					carriers = { api.type.enum.Carrier.RAIL }, isAutoSelectable = true,
				}
				info[entry.id] = entry
				if string.find(entry.res, "/" .. TRACK_FIRST .. ".street_template", 1, true) ~= nil then first = #objects end
			end
		end
		first = first or (#objects > 0 and 1 or nil)
		tracksOf = { year = year, objects = objects, first = first, info = info }
		return objects, first, info
	end

	-- The track template that is built: the type chosen in the toolbar, with its catenary twin where
	-- the switch asks for it and the year offers it. A choice that is not on offer (any more) gives
	-- way to the one that is chosen at first.
	-- Results: resource name, template, the type it is built as (an entry of trackObjects), and
	-- whether that is the type the toolbar asked for.
	local function trackTemplate()
		local year = api.engine.util.getYear()
		local objects, first, info = trackObjects()
		local wanted = S.params[KEY_TRACK]
		local chosen
		for _, object in ipairs(objects) do
			if object.id == wanted then chosen = object end
		end
		local asked = chosen ~= nil or wanted == nil
		chosen = chosen or objects[first or 1]
		if chosen == nil then error(tr("No track type is available in this year."), 0) end
		local entry = info[chosen.id]
		if (S.params[KEY_CATENARY] or 2) == 1 then
			local res, twin
			pcall(function()
				res = entry.template.catenaryAdd
				local id = res ~= nil and res ~= "" and api.res.streetTemplateRep.find(res) or -1
				if id ~= nil and id >= 0 then twin = api.res.streetTemplateRep.get(id) end
			end)
			if twin ~= nil and availableIn(twin, year) then return res, twin, chosen, asked end
		end
		return entry.res, entry.template, chosen, asked
	end

	B.MOD, B.RECIPE, B.optional, B.react = MOD, RECIPE, optional, react
	B.builtin, B.geo, B.glyphs, B.constructionUi = builtin, geo, glyphs, constructionUi
	B.menuCategoryUtil, B.F = menuCategoryUtil, F
	B.debugOn, B.warn, B.say, B.tr = debugOn, warn, say, tr
	B.EV_PARAM, B.KEY_TRACK, B.KEY_CATENARY, B.KEY_SLOPE = EV_PARAM, KEY_TRACK, KEY_CATENARY, KEY_SLOPE
	B.KEY_GUIDES = KEY_GUIDES
	B.KEY_BRIDGE, B.KEY_TUNNEL, B.KEY_UNDERGROUND = KEY_BRIDGE, KEY_TUNNEL, KEY_UNDERGROUND
	B.SLOPES, B.SLOPE_DEFAULT, B.BRIDGE_FROM, B.TUNNEL_FROM = SLOPES, SLOPE_DEFAULT, BRIDGE_FROM, TUNNEL_FROM
	B.perfDone, B.world, B.forgetWorld = perfDone, world, forgetWorld
	B.EDGE_LENGTH, B.HINT_MAX, B.STREET_GAP, B.CAMERA_PACE = EDGE_LENGTH, HINT_MAX, STREET_GAP, CAMERA_PACE
	B.LEAD_START, B.SIDE_ZOOM, B.FOLLOW_STEP, B.HEIGHT_STEP = LEAD_START, SIDE_ZOOM, FOLLOW_STEP, HEIGHT_STEP
	B.HEIGHT_GRID, B.GROUND_CATCH, B.CLEAR_BRIDGE, B.CLEAR_TUNNEL = HEIGHT_GRID, GROUND_CATCH, CLEAR_BRIDGE, CLEAR_TUNNEL
	B.SPEED_COEFFS, B.PICK_ANGLE, B.LINE_ANGLE, B.HANDLE_LIFT = SPEED_COEFFS, PICK_ANGLE, LINE_ANGLE, HANDLE_LIFT
	B.CLICK_MAX_PX, B.BUILD_TIMEOUT, B.PREVIEW_PACE, B.HINT_PACE = CLICK_MAX_PX, BUILD_TIMEOUT, PREVIEW_PACE, HINT_PACE
	B.SEGMENT_TRACK, B.SEGMENT_STREET, B.S, B.redraw = SEGMENT_TRACK, SEGMENT_STREET, S, redraw
	B.bump, B.setStatus, B.vec2, B.vec3 = bump, setStatus, vec2, vec3
	B.plain, B.terrainZ, B.cursor, B.markerRadius = plain, terrainZ, cursor, markerRadius
	B.signRadius = signRadius
	B.snapRadius, B.mouseRay, B.rayAngle, B.raySegment = snapRadius, mouseRay, rayAngle, raySegment
	B.heightOnUpright, B.isTrack, B.component, B.trackEdgesAt = heightOnUpright, isTrack, component, trackEdgesAt
	B.edgeCurve, B.signalsOn, B.dockAt, B.trackNodesNear = edgeCurve, signalsOn, dockAt, trackNodesNear
	B.LEVEL = LEVEL
	B.structureObjects, B.structureId, B.trackTemplate = structureObjects, structureId, trackTemplate
	B.trackObjects = trackObjects
end
