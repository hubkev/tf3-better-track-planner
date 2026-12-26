-- Better Track Planner, the path itself: where waypoints hold on to tracks and streets, the
-- sections, what the path crosses, and the plan that the geometry makes of it.
--
-- One of the modules of better_track_planner.script.lua, which loads them in order and hands each
-- the table B: what the modules before it share (the first lines below) and what this one adds for
-- those after it (the last lines). Plain Lua 5.1; no global variables.
return function(B)
	local geo, debugOn, warn, say = B.geo, B.debugOn, B.warn, B.say
	local KEY_SLOPE, KEY_BRIDGE, KEY_TUNNEL, SLOPES = B.KEY_SLOPE, B.KEY_BRIDGE, B.KEY_TUNNEL, B.SLOPES
	local SLOPE_DEFAULT, BRIDGE_FROM, TUNNEL_FROM, EDGE_LENGTH = B.SLOPE_DEFAULT, B.BRIDGE_FROM, B.TUNNEL_FROM, B.EDGE_LENGTH
	local STREET_GAP, SIDE_ZOOM, FOLLOW_STEP, CLEAR_BRIDGE = B.STREET_GAP, B.SIDE_ZOOM, B.FOLLOW_STEP, B.CLEAR_BRIDGE
	local CLEAR_TUNNEL, SPEED_COEFFS, S, bump = B.CLEAR_TUNNEL, B.SPEED_COEFFS, B.S, B.bump
	local vec2, plain, terrainZ, markerRadius = B.vec2, B.plain, B.terrainZ, B.markerRadius
	local snapRadius, isTrack, component, trackEdgesAt = B.snapRadius, B.isTrack, B.component, B.trackEdgesAt
	local edgeCurve, signalsOn, dockAt, structureId = B.edgeCurve, B.signalsOn, B.dockAt, B.structureId
	local trackTemplate = B.trackTemplate
	local LEVEL, mouseRay = B.LEVEL, B.mouseRay

	-- ---------------------------------------------------------------- path

	local function isEnd(index)
		return index == 1 or index == #S.points
	end

	-- The lead: while a path is being drawn, its last waypoint is not set yet but follows the cursor,
	-- so the path shows where the next click would take it, as the game's own track tool does. It is
	-- the last entry of S.points, marked `lead`. S.leading says that drawing goes on: from a click in
	-- the open that sets a waypoint at the end, until a right click in the open, a waypoint docked to
	-- a track, or the build. The lead is never selected, picked or built.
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
	-- add up. (A lane's `offset` is not its place across the street.)
	local function halfWidth(edge)
		local half = 0
		pcall(function()
			local lanes = edge.laneConfigs
			local sum, reach = 0, 0
			for k = 1, #lanes do
				local lane = lanes[k]
				local width = type(lane.width) == "number" and lane.width or 0
				sum = sum + width
				if type(lane.offset) == "number" then reach = math.max(reach, math.abs(lane.offset) + width / 2) end
			end
			half = math.max(sum / 2, reach)
		end)
		-- lanes that cannot be read: a street of 12 m
		if half <= 0 then half = 6 end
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
						id = id, p0 = p0, t0 = t0, p1 = p1, t1 = t1, track = track, node0 = edge.node0, node1 = edge.node1,
						d = track and td or halfWidth(edge) + td / 2 + STREET_GAP,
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
	-- With `level` only tracks and streets at about that height count (see dockAt).
	local function sideAt(x, y, always, level)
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
					if math.abs(along) < 1 and off <= td * 0.5 and (level == nil or math.abs(pos.z - level) <= LEVEL)
						and (best == nil or (t.track and not best.track) or (t.track == best.track and off < best.off)) then
						best = { id = t.id, node0 = t.node0, node1 = t.node1, u = u, off = off, track = t.track, d = t.d, x = pos.x, y = pos.y, z = pos.z, tx = tx, ty = ty, slope = der.z / l }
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
					local u, dist = geo.nearestOnEdge(t.p0, t.t0, t.p1, t.t1, px, py)
					-- (what passes above or below, on a bridge or in a tunnel, is not in the way)
					local there = geo.edgeAt(t.p0, t.t0, t.p1, t.t1, u)
					if dist < (t.track and td * 0.6 or t.d - td * 0.4) and math.abs(there.z - best.z) <= LEVEL then return nil end
				end
			end
			return {
				kind = "side", edge = best.id, node0 = best.node0, node1 = best.node1, u = best.u, sign = sign, x = px, y = py, z = best.z,
				tx = best.tx, ty = best.ty, slope = best.slope, d = best.d, street = not best.track or nil,
			}
		end)
		if ok then return found end
		warn("search beside the track failed: " .. tostring(found))
		return nil
	end

	-- What a waypoint at (x, y) holds on to: a dock on a track (first result) or a place beside one (second).
	-- `level` is the height the place is meant at: that of a bridge or a tunnel the cursor pointed
	-- at when the waypoint was put there (its `aim`, see seenAt), else the ground.
	local function snapsAt(x, y, level)
		level = level or terrainZ(x, y)
		local side = sideAt(x, y, nil, level)
		if side ~= nil then return nil, side end
		return dockAt(x, y, snapRadius(), level), nil
	end

	-- What the cursor points at, as far as tracks go. The game tells the place on the ground under
	-- the cursor. A track on a bridge or in a tunnel is seen elsewhere: where the line of sight
	-- passes it, in front of that place or beyond it. Returns x, y and `aim`: the place on the line
	-- of sight at the height of the nearest such track that a waypoint would hold on to, with that
	-- height; or the place on the ground and nil.
	local SEEN_UP, SEEN_DOWN, SEEN_FAR = 60, 60, 150
	local function seenAt(pos)
		local ray = mouseRay(pos)
		if ray == nil or ray.dz > -0.05 then return pos.x, pos.y, nil end
		local function at(z)
			local t = (z - ray.oz) / ray.dz
			return ray.ox + ray.dx * t, ray.oy + ray.dy * t, t
		end
		local function capped(x, y)
			local dx, dy = x - pos.x, y - pos.y
			local l = math.sqrt(dx * dx + dy * dy)
			if l > SEEN_FAR then return pos.x + dx * SEEN_FAR / l, pos.y + dy * SEEN_FAR / l end
			return x, y
		end
		local ok, x, y, aim = pcall(function()
			-- The tracks along the line of sight, from well above the ground to well below it.
			local hx, hy = capped(at(pos.z + SEEN_UP))
			local lx, ly = capped(at(pos.z - SEEN_DOWN))
			local reach = snapRadius()
			local span = math.sqrt((hx - lx) ^ 2 + (hy - ly) ^ 2) / 2
			local seen = {}
			for _, t in ipairs(tracksAround((hx + lx) / 2, (hy + ly) / 2, span + reach + 60)) do
				-- Where the line of sight is at the height the track has there: a few rounds find it.
				local z, qx, qy, far, u, dist = pos.z, nil, nil, nil, nil, nil
				for _ = 1, 4 do
					qx, qy, far = at(z)
					u, dist = geo.nearestOnEdge(t.p0, t.t0, t.p1, t.t1, qx, qy)
					z = geo.edgeAt(t.p0, t.t0, t.p1, t.t1, u).z
				end
				qx, qy, far = at(z)
				u, dist = geo.nearestOnEdge(t.p0, t.t0, t.p1, t.t1, qx, qy)
				if far > 0 and math.abs(z - pos.z) > LEVEL and z <= pos.z + SEEN_UP and z >= pos.z - SEEN_DOWN
					and dist <= t.d * 1.5 + reach then
					seen[#seen + 1] = { x = qx, y = qy, z = z, far = far }
				end
			end
			-- Nearest to the camera first: a bridge is in front of the ground, the ground in front
			-- of a tunnel.
			table.sort(seen, function(a, b) return a.far < b.far end)
			local _, _, ground = at(pos.z)
			local asked = false
			for _, c in ipairs(seen) do
				if c.far > ground and not asked then
					asked = true
					local dock, side = snapsAt(pos.x, pos.y, pos.z)
					if dock ~= nil or side ~= nil then return pos.x, pos.y, nil end
				end
				local dock, side = snapsAt(c.x, c.y, c.z)
				if dock ~= nil or side ~= nil then return c.x, c.y, c.z end
			end
			return pos.x, pos.y, nil
		end)
		if ok then return x, y, aim end
		warn("line of sight failed: " .. tostring(x))
		return pos.x, pos.y, nil
	end
	B.seenAt = seenAt

	-- The tool is opened again: tracks, streets and stations may have gone since the path was laid.
	-- A waypoint that holds on to something that is no longer there looks afresh for what lies at
	-- its place, and holds on to nothing if nothing does.
	B.revalidate = function()
		local changed = false
		for _, p in ipairs(S.points) do
			local snap, side = p.snap, p.side
			local good = B.stillThere(snap) and B.stillThere(side)
			if not good then
				changed = true
				p.snap, p.side = nil, nil
				local ok, newSnap, newSide = pcall(snapsAt, p.x, p.y, p.aim)
				if ok then p.snap, p.side = newSnap, newSide end
				if p.follow then
					local okSide, beside = pcall(sideAt, p.x, p.y, true, p.aim or terrainZ(p.x, p.y))
					p.snap, p.side = nil, okSide and beside or nil
					if p.side == nil then p.follow = nil end
				end
			end
		end
		return changed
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

	-- Where the end of a straight section goes that starts at waypoint `index`, when (x, y) is asked
	-- for. A waypoint docked to a track, beside one or at a locked section has its direction: the path
	-- leaves it that way, so a section from it is straight only if its end lies on that line. The
	-- place is put on the line. So has a waypoint at the end of a straight section: two straight
	-- sections in a row are one line. Any other waypoint turns as the section needs: the place stays.
	B.F.onLine = function(index, x, y)
		local p = S.points[index]
		if p == nil or p.ex == nil or not p.straight or p.follow then return x, y end
		local toX, toY = x - p.ex, y - p.ey
		local dx, dy
		if p.hold ~= nil and p.hold.dx ~= nil then
			dx, dy = p.hold.dx, p.hold.dy
		elseif p.side ~= nil then
			local sign = (toX * p.side.tx + toY * p.side.ty) >= 0 and 1 or -1
			dx, dy = p.side.tx * sign, p.side.ty * sign
		elseif index == 1 and p.snap ~= nil then
			local e = bestExit(p.snap, toX, toY)
			if e ~= nil then dx, dy = e.x, e.y end
		end
		local before = S.points[index - 1]
		if dx == nil and before ~= nil and before.ex ~= nil and before.straight and not before.follow then
			dx, dy = p.ex - before.ex, p.ey - before.ey
		end
		if dx == nil then return x, y end
		local l = math.sqrt(dx * dx + dy * dy)
		if l < 1e-6 then return x, y end
		dx, dy = dx / l, dy / l
		local t = math.max(toX * dx + toY * dy, 1)
		return p.ex + dx * t, p.ey + dy * t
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
			-- A waypoint at a locked section stays as it was when the section was locked: its height, the
			-- way the path runs through it and how steep it is there. So the section between two such
			-- waypoints is the same whatever happens to the rest of the path.
			-- While the section itself is changed, a part of that is let go and taken anew (see F.rehold).
			if p.hold ~= nil then
				if p.hold.dx ~= nil then g.dir = { x = p.hold.dx, y = p.hold.dy } end
				if p.hold.z ~= nil then g.z, g.auto = p.hold.z, false end
				if p.hold.slope ~= nil then g.slope = p.hold.slope end
			end
			-- The path to the cursor on an arc of the guides: it leaves the last waypoint the way the
			-- path arrived there, as the arc does.
			local after = S.points[i + 1]
			if after ~= nil and after.lead and after.onArc and g.dir == nil and p.inDir ~= nil then
				g.dir = { x = p.inDir.dx, y = p.inDir.dy }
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
			-- The world is asked by cells of CELL metres, each once (see world() in btp_core.lua): the
			-- edges within 60 m of any place in the cell. An edge is read once for each kind as well.
			local w = B.world()
			local known = w.curves[kind]
			local function record(id)
				local rec = known[id]
				if rec ~= nil then return rec end
				rec = false
				local edge = component(id, "BASE_EDGE")
				if edge ~= nil and not (kind == "bridge" and edge.type == types.TUNNEL)
					and not (kind == "tunnel" and edge.type == types.BRIDGE)
					and not (kind == "ground" and edge.type ~= types.NORMAL) then
					local p0, t0, p1, t1 = edgeCurve(edge)
					local signals = {}
					if kind == "ground" then signals = signalsOn(edge) end
					if p0 ~= nil then
						rec = {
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
				known[id] = rec
				return rec
			end
			local CELL = 64
			local visited = {}
			local function visit(x, y)
				local cx, cy = math.floor(x / CELL), math.floor(y / CELL)
				local key = cx * 4194304 + cy
				if visited[key] then return end
				visited[key] = true
				local ids = w.cells[key]
				if ids == nil then
					ids = {}
					local found = api.engine.util.octree.findEntitiesInCircle(
						vec2((cx + 0.5) * CELL, (cy + 0.5) * CELL), CELL * 0.7072 + 60, api.type.ComponentType.BASE_EDGE) or {}
					for k, id in ipairs(found) do ids[k] = id end
					w.cells[key] = ids
				end
				for _, id in ipairs(ids) do
					if not seen[id] and not skip[id] then
						seen[id] = true
						local rec = record(id)
						if rec then curves[#curves + 1] = rec end
					end
				end
			end
			local last
			for _, q in ipairs(polyline) do
				if last ~= nil then
					-- also between two places of the path that lie far apart
					local far = math.sqrt((q.x - last.x) ^ 2 + (q.y - last.y) ^ 2)
					local steps = math.floor(far / (CELL * 0.75))
					for k = 1, steps do
						visit(last.x + (q.x - last.x) * k / (steps + 1), last.y + (q.y - last.y) * k / (steps + 1))
					end
				end
				visit(q.x, q.y)
				last = q
			end
		end)
		if not ok then warn("search for crossed tracks failed: " .. tostring(err)) end
		return curves
	end

	local function currentPlan()
		if S.planVersion ~= S.version then
			local began = os.clock()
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
			B.perfDone("plan settle", began)
			local geoBegan = os.clock()
			local ok, plan = pcall(geo.plan, geoPoints(), {
				edgeLength = EDGE_LENGTH, maxSlope = slopeLimit(),
				sections = marked, clearBridge = CLEAR_BRIDGE, clearTunnel = CLEAR_TUNNEL,
				curves = curvesNear, levelCrossings = S.levelCrossings,
				bridgeFrom = bridgeId >= 0 and from or math.huge,
				tunnelFrom = tunnelId >= 0 and TUNNEL_FROM or math.huge,
				speed = speed.max ~= nil and speed or nil,
			}, terrainZ)
			B.perfDone("plan geometry", geoBegan)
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
			B.perfDone("plan", began)
		end
		return S.plan
	end

	B.isEnd, B.leadIndex, B.realCount, B.dropLead = isEnd, leadIndex, realCount, dropLead
	B.trackDistance, B.halfWidth, B.tracksAround, B.sideAt = trackDistance, halfWidth, tracksAround, sideAt
	B.snapsAt, B.followVias, B.geoPoints, B.slopeLimit = snapsAt, followVias, geoPoints, slopeLimit
	B.currentPlan = currentPlan
end
