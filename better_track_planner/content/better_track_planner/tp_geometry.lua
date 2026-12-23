-- Better Track Planner: path geometry. Pure Lua, no game API, Lua 5.1 syntax.
-- Lengths in metres, slopes as a ratio (0.025 = 2.5 %).
--
-- plan(points, opts, heightAt) turns waypoints into the nodes and edges of one
-- track: a smooth curve through the waypoints in the plane, and a smooth height
-- profile over the length of that curve.

local M = {}

M.SAMPLES = 32          -- steps per span for the length table
M.PIECES_PER_EDGE = 4   -- straight preview pieces per edge
M.MIN_SPAN = 1.0        -- waypoints closer than this are one waypoint
M.TRANSITION = 40       -- length over which the slope changes at the ends of a ramp, metres
M.CROSSING_ROOM = 12    -- least length of path on both sides of a level crossing, metres
M.CROSSING_GAP = 4      -- least length of path between two crossings: the tracks of a line lie 5 m apart
M.NODE_SHARE = 4        -- a crossing closer than this to a node of the street or track is laid at that node, as the game does
M.SIGNAL_ROOM = 4       -- least distance of a crossing from a signal on the crossed track, metres
M.CROSSING_SIN = 0.26   -- flatter than about 15 degrees is no crossing: the game takes 12 degrees for running side by side

local function len2(x, y)
	return math.sqrt(x * x + y * y)
end

local function norm2(x, y)
	local l = len2(x, y)
	if l < 1e-9 then return 0, 0, 0 end
	return x / l, y / l, l
end

-- Cubic Hermite from p0 to p1 with end tangents m0 and m1, and its derivative.
local function hermite(p0, m0, p1, m1, t)
	local t2 = t * t
	local t3 = t2 * t
	return (2 * t3 - 3 * t2 + 1) * p0 + (t3 - 2 * t2 + t) * m0 + (-2 * t3 + 3 * t2) * p1 + (t3 - t2) * m1
end

local function hermiteD(p0, m0, p1, m1, t)
	local t2 = t * t
	return (6 * t2 - 6 * t) * p0 + (3 * t2 - 4 * t + 1) * m0 + (-6 * t2 + 6 * t) * p1 + (3 * t2 - 2 * t) * m1
end

-- Second derivative of the cubic Hermite.
local function hermiteDD(p0, m0, p1, m1, t)
	return (12 * t - 6) * p0 + (6 * t - 4) * m0 + (-12 * t + 6) * p1 + (6 * t - 2) * m1
end

M.hermite = hermite

-- The smallest radius of the curve of an edge from (x0, y0) to (x1, y1) with the tangents (tx0, ty0) and
-- (tx1, ty1): the game lays the track as this cubic, and its tightest spot limits the speed.
function M.tightest(x0, y0, tx0, ty0, x1, y1, tx1, ty1)
	local most = 0
	for i = 0, 8 do
		local t = i / 8
		local dx, dy = hermiteD(x0, tx0, x1, tx1, t), hermiteD(y0, ty0, y1, ty1, t)
		local ddx, ddy = hermiteDD(x0, tx0, x1, tx1, t), hermiteDD(y0, ty0, y1, ty1, t)
		local v = dx * dx + dy * dy
		if v > 1e-9 then
			local k = math.abs(dx * ddy - dy * ddx) / (v * math.sqrt(v))
			if k > most then most = k end
		end
	end
	return most > 1e-6 and 1 / most or math.huge
end

-- The waypoints without those that sit on their predecessor. Each keeps `index`: its place among the
-- waypoints of the input that are not `via`. A via point is a place the curve is led through between
-- two waypoints (see the script: a section that follows an existing track); it has the index of the
-- waypoint before it. Everything the plan numbers (waypoints, spans, sections) counts without them.
local function distinct(points)
	local out = {}
	local real = 0
	for _, p in ipairs(points) do
		if not p.via then real = real + 1 end
		local last = out[#out]
		if last == nil or len2(p.x - last.x, p.y - last.y) >= M.MIN_SPAN then
			out[#out + 1] = {
				x = p.x, y = p.y, z = p.z or 0, dir = p.dir, slope = p.slope, auto = p.auto, fixed = p.fixed, straight = p.straight,
				index = math.max(real, 1), via = p.via or nil,
			}
		elseif p.via then
			-- A via point on top of its predecessor adds nothing.
		else
			if p.dir ~= nil and last.dir == nil then last.dir, last.slope = p.dir, p.slope end
			-- What comes after the pair is what the second of them says.
			last.straight = p.straight
		end
	end
	return out
end

-- d mirrored at the chord c (both unit vectors): the direction at the other end of a circular arc.
local function reflect(dx, dy, cx, cy)
	local dot = dx * cx + dy * cy
	return 2 * dot * cx - dx, 2 * dot * cy - dy
end

-- Unit direction of travel at every waypoint. A waypoint with `dir` keeps it. At the ends of a span
-- that is `straight` (said by the waypoint before it) the direction is that of the span, so the span
-- is a straight line and the bend is left to its neighbours. Where two straight spans meet at an
-- angle neither can be straight: the waypoint gets the direction between them and `kink`.
local function directions(pts)
	local n = #pts
	local dirs = {}
	local function chord(i)
		return norm2(pts[i + 1].x - pts[i].x, pts[i + 1].y - pts[i].y)
	end
	for i = 1, n do
		local p = pts[i]
		local after = i < n and p.straight == true
		local before = i > 1 and pts[i - 1].straight == true
		if p.dir ~= nil then
			local x, y = norm2(p.dir.x, p.dir.y)
			dirs[i] = { x = x, y = y, fixed = true }
		elseif after and before then
			local ax, ay = chord(i - 1)
			local bx, by = chord(i)
			local x, y, l = norm2(ax + bx, ay + by)
			if l < 1e-6 then x, y = bx, by end
			-- More than about half a degree between them is a kink.
			dirs[i] = { x = x, y = y, kink = ax * bx + ay * by < 0.99996 }
		elseif after then
			local x, y = chord(i)
			dirs[i] = { x = x, y = y }
		elseif before then
			local x, y = chord(i - 1)
			dirs[i] = { x = x, y = y }
		elseif i > 1 and i < n then
			local ax, ay = norm2(p.x - pts[i - 1].x, p.y - pts[i - 1].y)
			local bx, by = norm2(pts[i + 1].x - p.x, pts[i + 1].y - p.y)
			local x, y, l = norm2(ax + bx, ay + by)
			if l < 1e-6 then x, y = bx, by end
			dirs[i] = { x = x, y = y }
		end
	end
	if dirs[1] == nil then
		local cx, cy = norm2(pts[2].x - pts[1].x, pts[2].y - pts[1].y)
		if dirs[2] ~= nil then
			local x, y = reflect(dirs[2].x, dirs[2].y, cx, cy)
			dirs[1] = { x = x, y = y }
		else
			dirs[1] = { x = cx, y = cy }
		end
	end
	if dirs[n] == nil then
		local cx, cy = norm2(pts[n].x - pts[n - 1].x, pts[n].y - pts[n - 1].y)
		local x, y = reflect(dirs[n - 1].x, dirs[n - 1].y, cx, cy)
		dirs[n] = { x = x, y = y }
	end
	return dirs
end

-- Slope of the height profile at every knot (each has z, and may have a fixed slope), for knots at the
-- lengths s. Inner knots get the harmonic mean of the two neighbour slopes, and 0 at a crest or a dip,
-- so the profile never overshoots a knot.
local function profileSlopes(pts, s)
	local n = #pts
	local secant = {}
	for i = 1, n - 1 do
		local h = s[i + 1] - s[i]
		secant[i] = h > 1e-9 and (pts[i + 1].z - pts[i].z) / h or 0
	end
	local k = {}
	for i = 1, n do
		if pts[i].slope ~= nil then
			k[i] = pts[i].slope
		elseif i == 1 then
			k[i] = secant[1]
		elseif i == n then
			k[i] = secant[n - 1]
		else
			local a, b = secant[i - 1], secant[i]
			if a * b <= 0 then
				k[i] = 0
			else
				local h0, h1 = s[i] - s[i - 1], s[i + 1] - s[i]
				local w0, w1 = 2 * h1 + h0, h1 + 2 * h0
				k[i] = (w0 + w1) / (w0 / a + w1 / b)
			end
		end
	end
	return k
end

-- Where the polyline (points { x, y, s }) crosses the curves (existing edges, each { p0, t0, p1, t1 }):
-- a list of { x, y, s, z, sin, u, curve, t }, with s the place along the polyline, z the height of the
-- curve there, sin the sine of the crossing angle, u the place on the curve (0 to 1) and, if the points
-- of the polyline have a `t`, the t of the crossing.
function M.crossings(polyline, curves)
	local out = {}
	local STEPS = 12
	if curves == nil or #curves == 0 or #polyline < 2 then return out end
	-- The pieces of the polyline by the cells of a grid they lie in: a curve is held against the
	-- pieces near it, not against all of them. In a town a path has hundreds of curves around it.
	local CELL = 48
	local grid = {}
	for i = 1, #polyline - 1 do
		local a, b = polyline[i], polyline[i + 1]
		local x0, x1 = math.floor(math.min(a.x, b.x) / CELL), math.floor(math.max(a.x, b.x) / CELL)
		local y0, y1 = math.floor(math.min(a.y, b.y) / CELL), math.floor(math.max(a.y, b.y) / CELL)
		for cx = x0, x1 do
			for cy = y0, y1 do
				local key = cx * 4194304 + cy
				local cell = grid[key]
				if cell == nil then
					cell = {}
					grid[key] = cell
				end
				cell[#cell + 1] = i
			end
		end
	end
	local stamp = {}
	for n, c in ipairs(curves) do
		-- The curve as STEPS straight pieces, and the box they lie in: worked out once for a curve.
		local samples = c.samples
		if samples == nil then
			samples = {}
			local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
			for k = 0, STEPS do
				local q = M.edgeAt(c.p0, c.t0, c.p1, c.t1, k / STEPS)
				samples[k + 1] = q
				if q.x < x0 then x0 = q.x end
				if q.x > x1 then x1 = q.x end
				if q.y < y0 then y0 = q.y end
				if q.y > y1 then y1 = q.y end
			end
			c.samples, c.box = samples, { x0, y0, x1, y1 }
		end
		local box = c.box
		for gx = math.floor(box[1] / CELL), math.floor(box[3] / CELL) do
			for gy = math.floor(box[2] / CELL), math.floor(box[4] / CELL) do
				local cell = grid[gx * 4194304 + gy]
				if cell ~= nil then
					for m = 1, #cell do
						local i = cell[m]
						if stamp[i] ~= n then
							stamp[i] = n
							local a, b = polyline[i], polyline[i + 1]
							local px, py = b.x - a.x, b.y - a.y
							for k = 1, STEPS do
								local prev, cur = samples[k], samples[k + 1]
								local cx, cy = cur.x - prev.x, cur.y - prev.y
								local det = px * cy - py * cx
								if math.abs(det) > 1e-9 then
									local wx, wy = prev.x - a.x, prev.y - a.y
									local tp = (wx * cy - wy * cx) / det
									local tc = (wx * py - wy * px) / det
									if tp >= 0 and tp <= 1 and tc >= 0 and tc <= 1 then
										out[#out + 1] = {
											x = a.x + px * tp, y = a.y + py * tp, s = a.s + (b.s - a.s) * tp,
											z = prev.z + (cur.z - prev.z) * tc,
											sin = math.abs(det) / (len2(px, py) * len2(cx, cy)),
											id = c.id, what = c.what, curve = c, u = (k - 1 + tc) / STEPS,
											t = a.t ~= nil and b.t ~= nil and a.t + (b.t - a.t) * tp or nil,
										}
									end
								end
							end
						end
					end
				end
			end
		end
	end
	table.sort(out, function(a, b) return a.s < b.s end)
	-- A crossing at the joint of two sampled pieces is found twice.
	local unique = {}
	for _, c in ipairs(out) do
		local last = unique[#unique]
		if last == nil or c.s - last.s > 1 or math.abs(c.z - last.z) > 0.5 then unique[#unique + 1] = c end
	end
	return unique
end

-- The crossings as level stretches of the height profile: crossings close to each other share one.
-- kind "bridge": clear above the highest crossing; "tunnel": clear below the lowest.
-- Each is { lo, hi (places along the path), z }, kept inside (s0, s1). margin is added at both ends: the
-- built edges only follow the profile at their nodes, so the level stretch must hold a whole edge.
local function plateaus(crossings, kind, clear, s0, s1, margin)
	local out = {}
	local cur
	for _, c in ipairs(crossings) do
		-- A track crossed at a flat angle is under the path for longer.
		local half = 6 / math.max(c.sin or 1, 0.1)
		if half < 8 then half = 8 elseif half > 60 then half = 60 end
		half = half + margin
		local need = kind == "tunnel" and c.z - clear or c.z + clear
		if cur ~= nil and c.s - half <= cur.hi + 20 then
			if c.s + half > cur.hi then cur.hi = c.s + half end
			if kind == "tunnel" then cur.z = math.min(cur.z, need) else cur.z = math.max(cur.z, need) end
		else
			cur = { lo = c.s - half, hi = c.s + half, z = need }
			out[#out + 1] = cur
		end
	end
	for _, p in ipairs(out) do
		if p.lo < s0 + 2 then p.lo = s0 + 2 end
		if p.hi > s1 - 2 then p.hi = s1 - 2 end
		if p.hi < p.lo then
			local mid = (p.lo + p.hi) / 2
			p.lo, p.hi = mid, mid
		end
	end
	return out
end

-- opts: edgeLength (target length of an edge), bridgeFrom (height above the ground from which an edge is a
-- bridge), tunnelFrom (depth below the ground from which it is a tunnel), maxSlope (only for the report),
-- sections (list of { from, to, kind }: the path between the waypoints from and to is a "bridge" or a
-- "tunnel" whatever its height), curves(polyline, kind) (the existing edges near a section, see M.crossings),
-- clearBridge and clearTunnel (height kept above or below a crossed edge).
-- A section that crosses something is level, at the height that clears every crossing: its two end
-- waypoints sit at that height if they have `auto`, and waypoints with `auto` between them give no height.
-- An end waypoint with `fixed` (a height the user set) decides instead: with one such end the section is
-- level at its height, with two it runs from one height to the other.
-- opts.speed = { max, coeffs = { a, b, c }, bridge, tunnel } (m/s) gives every edge its speed limit:
-- a * (radius + b) ^ c in a curve, and no more than the limits of the track and of its bridge or tunnel.
-- opts.levelCrossings: where the path crosses a street outside the sections (opts.curves(polyline,
-- "ground") gives the streets), it gets a node of its own on the street, at the street's height:
-- node.crossing = { edge (the id of the curve), u, node (the id of the existing node it is at, or nil) }. plan.levelCrossings lists them.
-- A waypoint with `straight` makes the span after it a straight line (see directions); plan.kinks
-- lists the waypoints where that cannot be done.
-- heightAt(x, y) is the ground height; without it every edge outside a section is on the ground.
-- Returns nil for fewer than two distinct waypoints.
function M.plan(points, opts, heightAt)
	opts = opts or {}
	local edgeLength = opts.edgeLength or 40
	local bridgeFrom = opts.bridgeFrom or 4
	local tunnelFrom = opts.tunnelFrom or 6
	local maxSlope = opts.maxSlope or 0.025

	local pts = distinct(points or {})
	local n = #pts
	if n < 2 then return nil end
	local dirs = directions(pts)

	-- Spans: the curve between two waypoints, with a table of its length.
	local spans = {}
	local knots = { 0 }
	for i = 1, n - 1 do
		local a, b = pts[i], pts[i + 1]
		local chord = len2(b.x - a.x, b.y - a.y)
		-- How hard the curve is pulled along its two directions. With the chord's length a span that
		-- turns is tightest in its middle; pulled by 1 / cos(turn / 4)^2 more, a span whose directions
		-- lie alike to its chord is a circular arc, with one radius from end to end.
		local turn = math.acos(math.max(-1, math.min(1, dirs[i].x * dirs[i + 1].x + dirs[i].y * dirs[i + 1].y)))
		local pull = chord / math.cos(turn / 4) ^ 2
		local sp = {
			x0 = a.x, y0 = a.y, x1 = b.x, y1 = b.y,
			mx0 = dirs[i].x * pull, my0 = dirs[i].y * pull,
			mx1 = dirs[i + 1].x * pull, my1 = dirs[i + 1].y * pull,
			table = { 0 },
		}
		local px, py = a.x, a.y
		local total = 0
		for k = 1, M.SAMPLES do
			local t = k / M.SAMPLES
			local x = hermite(sp.x0, sp.mx0, sp.x1, sp.mx1, t)
			local y = hermite(sp.y0, sp.my0, sp.y1, sp.my1, t)
			total = total + len2(x - px, y - py)
			sp.table[k + 1] = total
			px, py = x, y
		end
		sp.length = total
		sp.start = knots[i]
		knots[i + 1] = knots[i] + total
		spans[i] = sp
	end
	local function lengthAt(sp, t)
		local f = t * M.SAMPLES
		local k = math.floor(f)
		if k >= M.SAMPLES then return sp.length end
		return sp.table[k + 1] + (sp.table[k + 2] - sp.table[k + 1]) * (f - k)
	end

	-- Sections, by distinct waypoint.
	local function toDistinct(index)
		local found = 1
		for i, p in ipairs(pts) do
			if not p.via and p.index <= index then found = i end
		end
		return found
	end
	local sections = {}
	for _, sec in ipairs(opts.sections or {}) do
		local a, b = toDistinct(sec.from), toDistinct(sec.to)
		if a < b then
			sections[#sections + 1] = { a = a, b = b, kind = sec.kind, s0 = knots[a], s1 = knots[b], crossings = {}, plateaus = {} }
		end
	end
	local function sectionAt(s)
		for _, sec in ipairs(sections) do
			if s > sec.s0 and s < sec.s1 then return sec end
		end
		return nil
	end

	-- What each section crosses, and the level stretches that clear it.
	local allCrossings = {}
	for _, sec in ipairs(sections) do
		if opts.curves ~= nil then
			local polyline = {}
			for i = sec.a, sec.b - 1 do
				local sp = spans[i]
				local steps = 8
				for k = (i == sec.a and 0 or 1), steps do
					local t = k / steps
					local f = t * M.SAMPLES
					local j = math.floor(f)
					local along = j >= M.SAMPLES and sp.length or sp.table[j + 1] + (sp.table[j + 2] - sp.table[j + 1]) * (f - j)
					polyline[#polyline + 1] = {
						x = hermite(sp.x0, sp.mx0, sp.x1, sp.mx1, t), y = hermite(sp.y0, sp.my0, sp.y1, sp.my1, t),
						s = sp.start + along,
					}
				end
			end
			for _, c in ipairs(M.crossings(polyline, opts.curves(polyline, sec.kind))) do
				if c.s > sec.s0 + 3 and c.s < sec.s1 - 3 then sec.crossings[#sec.crossings + 1] = c end
			end
			local clear = sec.kind == "tunnel" and (opts.clearTunnel or 10) or (opts.clearBridge or 8)
			sec.plateaus = plateaus(sec.crossings, sec.kind, clear, sec.s0, sec.s1, edgeLength * 1.25)
			for _, c in ipairs(sec.crossings) do
				c.kind = sec.kind
				c.need = sec.kind == "tunnel" and c.z - clear or c.z + clear
				if sec.level == nil then
					sec.level = c.need
				elseif sec.kind == "tunnel" then
					sec.level = math.min(sec.level, c.need)
				else
					sec.level = math.max(sec.level, c.need)
				end
				allCrossings[#allCrossings + 1] = c
			end
			sec.need = sec.level
		end
		-- Heights that the user set at the ends go before the height found from the crossings.
		local fixedA, fixedB = pts[sec.a].fixed, pts[sec.b].fixed
		if fixedA and fixedB then
			sec.level, sec.plateaus = nil, {}
		elseif fixedA and pts[sec.b].auto then
			sec.level = pts[sec.a].z
		elseif fixedB and pts[sec.a].auto then
			sec.level = pts[sec.b].z
		end
		for _, p in ipairs(sec.plateaus) do p.z = sec.level end
	end

	-- Level crossings: the streets that the path crosses on the ground, outside the sections. Each is
	-- { t, s, x, y, z (on the street), edge, u, sin }, by span. One too close to a waypoint, to another
	-- crossing or to an end of its street gets no node: there is no room for the pieces.
	local onStreet, levelAll, sharedNodes, refused = {}, {}, {}, {}
	-- A track is not cut within SIGNAL_ROOM of one of its signals (curve.signals: each { u }).
	local function nearSignal(curve, u, length)
		for _, signal in ipairs(curve.signals or {}) do
			if math.abs(signal.u - u) * length < M.SIGNAL_ROOM then return true end
		end
		return false
	end
	if opts.levelCrossings and opts.curves ~= nil then
		local lines, whole = {}, {}
		for i = 1, n - 1 do
			if sectionAt((knots[i] + knots[i + 1]) / 2) == nil then
				local sp = spans[i]
				local steps = math.max(8, math.min(64, math.ceil(sp.length / 8)))
				local line = {}
				for k = 0, steps do
					local t = k / steps
					local q = {
						x = hermite(sp.x0, sp.mx0, sp.x1, sp.mx1, t), y = hermite(sp.y0, sp.my0, sp.y1, sp.my1, t),
						s = sp.start + lengthAt(sp, t), t = t,
					}
					line[#line + 1] = q
					whole[#whole + 1] = q
				end
				lines[i] = line
			end
		end
		local streets = #whole > 0 and opts.curves(whole, "ground") or {}
		for i = 1, n - 1 do
			local list = {}
			for _, c in ipairs(lines[i] ~= nil and #streets > 0 and M.crossings(lines[i], streets) or {}) do
				local sp = spans[i]
				local s = sp.start + lengthAt(sp, c.t)
				local curve = c.curve
				local streetLength = M.edgeLength(curve.p0, curve.t0, curve.p1, curve.t1)
				local before = list[#list]
				-- Why a crossing gets no node is kept for the log (plan.refusedCrossings).
				local d0, d1 = c.u * streetLength, (1 - c.u) * streetLength
				local why, q, at
				if curve.blocked ~= nil then
					why = curve.blocked
				elseif nearSignal(curve, c.u, streetLength) then
					why = "a signal stands there"
				elseif c.sin < M.CROSSING_SIN then
					why = "angle too flat"
				elseif s - knots[i] < M.CROSSING_ROOM or knots[i + 1] - s < M.CROSSING_ROOM then
					why = "closer than " .. M.CROSSING_ROOM .. " m to a waypoint"
				elseif before ~= nil and s - before.s < M.CROSSING_GAP then
					why = before.node ~= nil and before.node == ((d0 <= d1 and curve.n0 or curve.n1) or {}).id and "same node" or "too close to the crossing before it"
				elseif math.min(d0, d1) < M.NODE_SHARE then
					-- Close to an end of the street or track, the crossing is at the node that is there
					-- already, as the game's own tool lays it, if the node can take it (curve.n0, n1:
					-- { id, x, y, z, through, why }). Elsewhere the street or track gets a new node.
					local nd = d0 <= d1 and curve.n0 or curve.n1
					if nd == nil then
						why = "at a node that could not be read"
					elseif sharedNodes[nd.id] then
						why = "same node"
					elseif not nd.through then
						why = "at node " .. tostring(nd.id) .. ": " .. tostring(nd.why)
					else
						q, at = nd, nd.id
						sharedNodes[nd.id] = true
					end
				else
					q = M.edgeAt(curve.p0, curve.t0, curve.p1, curve.t1, c.u)
				end
				if q ~= nil then
					local entry = {
						t = c.t, s = s, x = q.x, y = q.y, z = q.z, edge = c.id, u = c.u, node = at, sin = c.sin, what = c.what,
						d0 = d0, d1 = d1,
					}
					list[#list + 1] = entry
					levelAll[#levelAll + 1] = entry
				elseif why ~= "same node" then
					refused[#refused + 1] = { edge = c.id, what = c.what, why = why, sin = c.sin, d0 = d0, d1 = d1, x = c.x, y = c.y }
				end
			end
			onStreet[i] = list
		end
	end

	-- The knots of the height profile: the waypoints, the level stretches of the sections, and the
	-- level crossings at the height of their street.
	local profile = {}
	local function addKnot(s, z, slope)
		local last = profile[#profile]
		if last ~= nil and s - last.s < 0.5 then return end
		profile[#profile + 1] = { s = s, z = z, slope = slope }
	end
	for i = 1, n do
		local inside, level = false, nil
		for _, sec in ipairs(sections) do
			if i > sec.a and i < sec.b then inside = true end
			if (i == sec.a or i == sec.b) and sec.level ~= nil then level = sec.level end
		end
		if level ~= nil and pts[i].auto then
			-- The end of a bridge or tunnel is on its level, and the track is level there.
			addKnot(knots[i], level, 0)
		elseif not (inside and pts[i].auto) then
			addKnot(knots[i], pts[i].z, pts[i].slope)
		end
		if i < n then
			for _, c in ipairs(onStreet[i] or {}) do addKnot(c.s, c.z) end
			for _, sec in ipairs(sections) do
				for _, p in ipairs(sec.plateaus) do
					if p.lo > knots[i] and p.lo < knots[i + 1] then
						local to = math.min(p.hi, knots[i + 1] - 0.5)
						addKnot(p.lo, p.z, 0)
						if to - p.lo >= 0.5 then addKnot(to, p.z, 0) end
					end
				end
			end
		end
	end
	local profileS = {}
	for i, k in ipairs(profile) do profileS[i] = k.s end
	local slopes = profileSlopes(profile, profileS)
	-- A ramp between two knots climbs evenly, and its slope changes only over a short stretch at each
	-- end. One cubic from knot to knot would be half again as steep in its middle.
	do
		local knotsOut, slopesOut = {}, {}
		for j = 1, #profile do
			knotsOut[#knotsOut + 1], slopesOut[#slopesOut + 1] = profile[j], slopes[j]
			local a, b = profile[j], profile[j + 1]
			if b ~= nil and b.s - a.s > 15 then
				local h = b.s - a.s
				local t = math.min(M.TRANSITION, h / 3)
				local even = ((b.z - a.z) - (slopes[j] + slopes[j + 1]) * t / 2) / (h - t)
				knotsOut[#knotsOut + 1] = { s = a.s + t, z = a.z + (slopes[j] + even) * t / 2 }
				slopesOut[#slopesOut + 1] = even
				knotsOut[#knotsOut + 1] = { s = b.s - t, z = b.z - (even + slopes[j + 1]) * t / 2 }
				slopesOut[#slopesOut + 1] = even
			end
		end
		profile, slopes = knotsOut, slopesOut
	end
	local hint = 1
	-- Height and slope of the profile at the place s along the path.
	local function heightAt2(s)
		local count = #profile
		if hint > count - 1 or profile[hint].s > s then hint = 1 end
		while hint < count - 1 and profile[hint + 1].s < s do hint = hint + 1 end
		local a, b = profile[hint], profile[hint + 1]
		local h = b.s - a.s
		if h <= 1e-9 then return a.z, 0 end
		local u = (s - a.s) / h
		if u < 0 then u = 0 elseif u > 1 then u = 1 end
		return hermite(a.z, slopes[hint] * h, b.z, slopes[hint + 1] * h, u),
			hermiteD(a.z, slopes[hint] * h, b.z, slopes[hint + 1] * h, u) / h
	end

	-- Position, direction, height and slope at parameter t of span i.
	local function at(i, t)
		local sp = spans[i]
		local x = hermite(sp.x0, sp.mx0, sp.x1, sp.mx1, t)
		local y = hermite(sp.y0, sp.my0, sp.y1, sp.my1, t)
		local dx, dy = norm2(hermiteD(sp.x0, sp.mx0, sp.x1, sp.mx1, t), hermiteD(sp.y0, sp.my0, sp.y1, sp.my1, t))
		if t <= 0 then dx, dy = dirs[i].x, dirs[i].y elseif t >= 1 then dx, dy = dirs[i + 1].x, dirs[i + 1].y end
		local s = sp.start + lengthAt(sp, t)
		local z, slope = heightAt2(s)
		return { x = x, y = y, z = z, dx = dx, dy = dy, slope = slope, s = s }
	end

	local plan = {
		nodes = {}, edges = {}, pieces = {},
		length = knots[n], maxSlope = 0, bridgeLength = 0, tunnelLength = 0, limit = maxSlope,
		crossings = allCrossings, minRadius = math.huge, speeds = {}, slopes = {}, levelCrossings = levelAll, refusedCrossings = refused,
		kinks = {},
	}
	-- The waypoints where two straight spans meet at an angle, by their place in the input.
	for i = 1, n do
		if dirs[i].kink and not pts[i].via then plan.kinks[#plan.kinks + 1] = pts[i].index end
	end
	-- How much each crossing lacks: the height the path has there against the height it needs.
	for _, c in ipairs(allCrossings) do
		c.have = heightAt2(c.s)
		c.short = c.kind == "tunnel" and c.have - c.need or c.need - c.have
		if c.short < 0.05 then c.short = 0 end
	end
	local function addNode(i, t, waypoint)
		local node = at(i, t)
		node.waypoint = waypoint
		plan.nodes[#plan.nodes + 1] = node
		return #plan.nodes
	end

	local last = addNode(1, 0, not pts[1].via and pts[1].index or nil)
	for i = 1, n - 1 do
		-- The stretches of the span: from waypoint to waypoint, cut at its level crossings.
		local cuts = { { t = 0 } }
		for _, c in ipairs(onStreet[i] or {}) do cuts[#cuts + 1] = c end
		cuts[#cuts + 1] = { t = 1 }
		for part = 1, #cuts - 1 do
		local ta, tb = cuts[part].t, cuts[part + 1].t
		local partLength = lengthAt(spans[i], tb) - lengthAt(spans[i], ta)
		local count = math.max(1, math.floor(partLength / edgeLength + 0.5))
		for k = 1, count do
			local t0, t1 = ta + (tb - ta) * (k - 1) / count, ta + (tb - ta) * k / count
			if k == count then t1 = tb end
			local node = addNode(i, t1, k == count and tb >= 1 and not pts[i + 1].via and pts[i + 1].index or nil)
			if k == count and tb < 1 and cuts[part + 1].edge ~= nil then
				-- The node of a level crossing sits on the street.
				local c = cuts[part + 1]
				local q = plan.nodes[node]
				q.x, q.y, q.z = c.x, c.y, c.z
				q.crossing = { edge = c.edge, u = c.u, node = c.node }
			end
			local a, b = plan.nodes[last], plan.nodes[node]
			local edge = { n0 = last, n1 = node, length = b.s - a.s, span = pts[i].index, kind = "ground", maxSlope = 0 }
			-- Ground clearance along the edge decides its kind.
			local maxClear, minClear = 0, 0
			local steps = M.PIECES_PER_EDGE
			local prev = a
			for j = 1, steps do
				local cur = j == steps and b or at(i, t0 + (t1 - t0) * j / steps)
				local mid = at(i, t0 + (t1 - t0) * (j - 0.5) / steps)
				local slope = math.abs(mid.slope)
				if slope > edge.maxSlope then edge.maxSlope = slope end
				if heightAt ~= nil then
					local clear = cur.z - heightAt(cur.x, cur.y)
					if clear > maxClear then maxClear = clear end
					if clear < minClear then minClear = clear end
					clear = mid.z - heightAt(mid.x, mid.y)
					if clear > maxClear then maxClear = clear end
					if clear < minClear then minClear = clear end
				end
				plan.pieces[#plan.pieces + 1] = {
					x0 = prev.x, y0 = prev.y, z0 = prev.z, x1 = cur.x, y1 = cur.y, z1 = cur.z,
					slope = slope, edge = #plan.edges + 1, span = pts[i].index, t0 = t0 + (t1 - t0) * (j - 1) / steps, t1 = t0 + (t1 - t0) * j / steps,
				}
				prev = cur
			end
			local sec = sectionAt((a.s + b.s) / 2)
			edge.minClear, edge.maxClear = minClear, maxClear
			if sec ~= nil and sec.kind == "tunnel" and heightAt ~= nil and minClear > -tunnelFrom then
				-- Too little ground above it for a tunnel: this part of the marked tunnel is a cutting.
				edge.kind = "ground"
			elseif sec ~= nil then
				edge.kind = sec.kind
				if sec.kind == "tunnel" then
					plan.tunnelLength = plan.tunnelLength + edge.length
				else
					plan.bridgeLength = plan.bridgeLength + edge.length
				end
			elseif maxClear >= bridgeFrom then
				edge.kind = "bridge"
				plan.bridgeLength = plan.bridgeLength + edge.length
			elseif minClear <= -tunnelFrom then
				edge.kind = "tunnel"
				plan.tunnelLength = plan.tunnelLength + edge.length
			end
			if edge.maxSlope > plan.maxSlope then plan.maxSlope = edge.maxSlope end
			-- Radius of the curve at its tightest spot.
			-- Tangents as the game stores them: direction times the length of the edge.
			edge.t0 = { x = a.dx * edge.length, y = a.dy * edge.length, z = a.slope * edge.length }
			edge.t1 = { x = b.dx * edge.length, y = b.dy * edge.length, z = b.slope * edge.length }
			edge.radius = M.tightest(a.x, a.y, edge.t0.x, edge.t0.y, b.x, b.y, edge.t1.x, edge.t1.y)
			if edge.radius < plan.minRadius then plan.minRadius = edge.radius end
			local sp = opts.speed
			if sp ~= nil then
				local v = sp.max or math.huge
				if edge.radius < math.huge and sp.coeffs ~= nil then
					v = math.min(v, sp.coeffs[1] * (edge.radius + sp.coeffs[2]) ^ sp.coeffs[3])
				end
				if edge.kind == "bridge" and sp.bridge ~= nil and sp.bridge > 0 then v = math.min(v, sp.bridge) end
				if edge.kind == "tunnel" and sp.tunnel ~= nil and sp.tunnel > 0 then v = math.min(v, sp.tunnel) end
				edge.speed = v
				if plan.minSpeed == nil or v < plan.minSpeed then plan.minSpeed = v end
				if plan.maxSpeed == nil or v > plan.maxSpeed then plan.maxSpeed = v end
			end
			plan.edges[#plan.edges + 1] = edge
			last = node
		end
		end
	end
	for _, piece in ipairs(plan.pieces) do piece.kind = plan.edges[piece.edge].kind end
	-- The steepest slope between each two waypoints: { slope, length, x, y, z (the middle), nx, ny, span }.
	local from = 1
	while from <= #plan.edges do
		local to, steepest, length = from, plan.edges[from].maxSlope, plan.edges[from].length
		while to < #plan.edges and plan.edges[to + 1].span == plan.edges[from].span do
			to = to + 1
			steepest = math.max(steepest, plan.edges[to].maxSlope)
			length = length + plan.edges[to].length
		end
		local mid = plan.edges[math.floor((from + to) / 2)]
		local a, b = plan.nodes[mid.n0], plan.nodes[mid.n1]
		local dx, dy = norm2(a.dx + b.dx, a.dy + b.dy)
		plan.slopes[#plan.slopes + 1] = {
			slope = steepest, length = length, x = (a.x + b.x) / 2, y = (a.y + b.y) / 2, z = (a.z + b.z) / 2, nx = -dy, ny = dx,
			span = plan.edges[from].span,
		}
		from = to + 1
	end
	-- Stretches of one speed (whole km/h): { kmh, length, x, y, z (their middle), nx, ny (unit, across the track) }.
	local first = 1
	while opts.speed ~= nil and first <= #plan.edges do
		local kmh = math.floor(plan.edges[first].speed * 3.6 + 0.5)
		local last, length = first, plan.edges[first].length
		while last < #plan.edges and math.floor(plan.edges[last + 1].speed * 3.6 + 0.5) == kmh do
			last = last + 1
			length = length + plan.edges[last].length
		end
		local mid = plan.edges[math.floor((first + last) / 2)]
		local a, b = plan.nodes[mid.n0], plan.nodes[mid.n1]
		local dx, dy = norm2(a.dx + b.dx, a.dy + b.dy)
		plan.speeds[#plan.speeds + 1] = {
			kmh = kmh, length = length, x = (a.x + b.x) / 2, y = (a.y + b.y) / 2, z = (a.z + b.z) / 2, nx = -dy, ny = dx,
		}
		first = last + 1
	end
	return plan
end

-- Index of the waypoint within radius of (x, y), the nearest one; nil when none is.
function M.pick(points, x, y, radius)
	local best, bestD
	for i, p in ipairs(points) do
		local d = len2(p.x - x, p.y - y)
		if d <= radius and (bestD == nil or d < bestD) then best, bestD = i, d end
	end
	return best
end

-- The span of the plan whose curve passes within radius of (x, y): the index of the waypoint a new
-- waypoint would follow. nil when the curve is further away.
function M.spanNear(plan, points, x, y, radius)
	if plan == nil then return nil end
	local best, bestD
	for _, piece in ipairs(plan.pieces) do
		local ex, ey = piece.x1 - piece.x0, piece.y1 - piece.y0
		local l2 = ex * ex + ey * ey
		local t = 0
		if l2 > 1e-9 then t = ((x - piece.x0) * ex + (y - piece.y0) * ey) / l2 end
		if t < 0 then t = 0 elseif t > 1 then t = 1 end
		local d = len2(piece.x0 + ex * t - x, piece.y0 + ey * t - y)
		if d <= radius and (bestD == nil or d < bestD) then best, bestD = piece.span, d end
	end
	return best
end

-- ---------------------------------------------------------------- existing edges
-- An edge of the game is a cubic Hermite curve: p0, p1 are its ends and t0, t1 its tangents there
-- (each { x, y, z }, the tangents about as long as the edge).

-- Point and derivative of the edge at parameter u (0 at p0, 1 at p1).
function M.edgeAt(p0, t0, p1, t1, u)
	return {
		x = hermite(p0.x, t0.x, p1.x, t1.x, u), y = hermite(p0.y, t0.y, p1.y, t1.y, u), z = hermite(p0.z, t0.z, p1.z, t1.z, u),
	}, {
		x = hermiteD(p0.x, t0.x, p1.x, t1.x, u), y = hermiteD(p0.y, t0.y, p1.y, t1.y, u), z = hermiteD(p0.z, t0.z, p1.z, t1.z, u),
	}
end

-- The point of the edge nearest to (x, y) in the plane: its parameter u and its distance.
function M.nearestOnEdge(p0, t0, p1, t1, x, y)
	local function dist(u)
		return len2(hermite(p0.x, t0.x, p1.x, t1.x, u) - x, hermite(p0.y, t0.y, p1.y, t1.y, u) - y)
	end
	local steps = 24
	local bestU, bestD = 0, dist(0)
	for i = 1, steps do
		local d = dist(i / steps)
		if d < bestD then bestU, bestD = i / steps, d end
	end
	local lo, hi = math.max(0, bestU - 1 / steps), math.min(1, bestU + 1 / steps)
	for _ = 1, 30 do
		local a, b = lo + (hi - lo) / 3, hi - (hi - lo) / 3
		if dist(a) < dist(b) then hi = b else lo = a end
	end
	local u = (lo + hi) / 2
	return u, dist(u)
end

-- The part of the edge between the parameters ua and ub, as an edge of its own: p0, t0, p1, t1.
function M.edgePart(p0, t0, p1, t1, ua, ub)
	local a, da = M.edgeAt(p0, t0, p1, t1, ua)
	local b, db = M.edgeAt(p0, t0, p1, t1, ub)
	local k = ub - ua
	return a, { x = da.x * k, y = da.y * k, z = da.z * k }, b, { x = db.x * k, y = db.y * k, z = db.z * k }
end

-- Length of the edge in the plane.
function M.edgeLength(p0, t0, p1, t1)
	local total = 0
	local px, py = p0.x, p0.y
	for i = 1, 16 do
		local x, y = hermite(p0.x, t0.x, p1.x, t1.x, i / 16), hermite(p0.y, t0.y, p1.y, t1.y, i / 16)
		total = total + len2(x - px, y - py)
		px, py = x, y
	end
	return total
end

-- "green" up to three quarters of the limit, "yellow" up to the limit, "red" above it.
function M.slopeClass(slope, limit)
	if slope > limit + 1e-9 then return "red" end
	if slope > limit * 0.75 then return "yellow" end
	return "green"
end

return M
