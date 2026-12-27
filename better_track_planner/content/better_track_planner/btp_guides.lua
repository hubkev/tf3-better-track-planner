-- Better Track Planner, the guides: lines and arcs from the last waypoint that the end of the
-- section being drawn snaps to, as the game's own track tool has its lines.
--
-- One of the modules of better_track_planner.script.lua, which loads them in order and hands each
-- the table B: what the modules before it share (the first lines below) and what this one adds for
-- those after it (the last lines). Plain Lua 5.1; no global variables.
return function(B)
	local S, F, markerRadius, trackTemplate = B.S, B.F, B.markerRadius, B.trackTemplate
	local SPEED_COEFFS, KEY_GUIDES = B.SPEED_COEFFS, B.KEY_GUIDES
	local realCount, leadIndex, currentPlan = B.realCount, B.leadIndex, B.currentPlan

	-- The lines: straight on, and 45 and 90 degrees to either side.
	local ANGLES = { 0, 45, -45, 90, -90 }
	-- The arcs are those of the track's top speed and of two speeds below it, from these.
	local NICE = { 20, 30, 40, 50, 60, 80, 100, 120, 140, 160, 200, 250, 300 }
	local ARC_MARGIN = 1.02    -- an arc is this much wider than its speed needs
	local ARC_SWEEP = math.rad(120)
	local ARC_LEAST = math.rad(60)   -- an arc is drawn at least this far round, if that is not much longer than the lines
	local REACH_AHEAD, REACH_LEAST = 2.5, 60   -- the guides reach this many times as far as the cursor is, and at least this many marker radii
	local CATCH = 1.3          -- the cursor snaps to a guide this many marker radii away

	local function on()
		return (S.params[KEY_GUIDES] or 1) == 1
	end

	-- Notes how the path is before it leads to the cursor.
	-- The way it arrives at the last waypoint, as it is set: the guides start from that.
	-- Called while nothing leads to the cursor, so the cursor has no say in it.
	F.noteDirection = function()
		local count = realCount()
		local tail = S.points[count]
		if tail == nil or leadIndex() ~= nil then return end
		tail.inDir = nil
		-- Also where the buttons of the sections stand: they keep these places while the path to the
		-- cursor bends the sections, so they can be reached.
		S.anchors = {}
		if count < 2 then return end
		local plan = currentPlan()
		for _, sl in ipairs(plan and plan.slopes or {}) do
			if sl.span ~= nil then
				local mid = F.sectionMiddle(plan, sl)
				S.anchors[sl.span] = { x = mid.x, y = mid.y, z = mid.z, nx = mid.nx, ny = mid.ny }
			end
		end
		for _, node in ipairs(plan and plan.nodes or {}) do
			if node.waypoint == count then tail.inDir = { dx = node.dx, dy = node.dy } end
		end
	end

	-- Where the guides start and which way "straight on" is, for a cursor at (cx, cy):
	-- { x, y, dx, dy, index } or nil. A first waypoint in the open has no direction and no guides.
	local function base(cx, cy)
		local index = realCount()
		local p = S.points[index]
		if p == nil or p.ex == nil then return nil end
		local toX, toY = cx - p.ex, cy - p.ey
		local dx, dy
		if p.hold ~= nil and p.hold.dx ~= nil then
			dx, dy = p.hold.dx, p.hold.dy
		elseif p.side ~= nil then
			local sign = (toX * p.side.tx + toY * p.side.ty) >= 0 and 1 or -1
			dx, dy = p.side.tx * sign, p.side.ty * sign
		elseif index == 1 and p.snap ~= nil then
			local bestDot
			for _, e in ipairs(p.snap.exits or {}) do
				local dot = e.x * toX + e.y * toY
				if bestDot == nil or dot > bestDot then dx, dy, bestDot = e.x, e.y, dot end
			end
		elseif p.inDir ~= nil then
			dx, dy = p.inDir.dx, p.inDir.dy
		end
		if dx == nil then return nil end
		local l = math.sqrt(dx * dx + dy * dy)
		if l < 1e-6 then return nil end
		return { x = p.ex, y = p.ey, dx = dx / l, dy = dy / l, index = index }
	end

	-- The radii of the arcs with their speeds: { { radius, kmh }, ... }, widest first.
	local function tiers()
		local top, coeffs, least = nil, SPEED_COEFFS, 20
		pcall(function()
			local _, template = trackTemplate()
			for _, lane in ipairs(template.laneConfigs) do
				if top == nil or lane.speed > top then top = lane.speed end
			end
			local c = template.speedCoeffs
			if c ~= nil and type(c[1]) == "number" and type(c[2]) == "number" and type(c[3]) == "number" then coeffs = { c[1], c[2], c[3] } end
			if type(template.minCurveRadius) == "number" then least = math.max(least, template.minCurveRadius) end
		end)
		if top == nil then return {} end
		local topKmh = math.floor(top * 3.6 + 0.5)
		local wanted = { topKmh }
		for _, share in ipairs({ 0.75, 0.5 }) do
			local pick
			for _, v in ipairs(NICE) do
				if v <= topKmh * share then pick = v end
			end
			if pick ~= nil and pick ~= wanted[#wanted] then wanted[#wanted + 1] = pick end
		end
		local out = {}
		for _, kmh in ipairs(wanted) do
			-- speed = a * (radius + b) ^ c, turned round
			local radius = ((kmh / 3.6) / coeffs[1]) ^ (1 / coeffs[3]) - coeffs[2]
			radius = radius * ARC_MARGIN
			if radius >= least then out[#out + 1] = { radius = radius, kmh = kmh } end
		end
		return out
	end

	-- The guides for a cursor at (cx, cy): nil where there are none, else a list of
	-- { kind = "line", x, y, dx, dy, length } and { kind = "arc", x, y (where it starts), cx, cy (its
	-- centre), radius, side (1 left, -1 right), sweep (radians), kmh }, each with `off` (how far the
	-- cursor is from it) and `px, py` (the place on it nearest to the cursor, or nil beyond its ends).
	-- A straight section whose line is given (see F.onLine) has that one line only.
	F.guides = function(cx, cy)
		if not on() or not S.leading or S.busy then return nil end
		local b = base(cx, cy)
		if b == nil then return nil end
		local tail = S.points[b.index]
		local far = math.sqrt((cx - b.x) ^ 2 + (cy - b.y) ^ 2)
		local reach = math.max(far * REACH_AHEAD, markerRadius() * REACH_LEAST)
		local out = { reach = reach, base = b }
		local fx, fy = F.onLine(b.index, b.x + b.dx * 100 - b.dy * 37, b.y + b.dy * 100 + b.dx * 37)
		local given = math.abs((fx - b.x) * b.dy - (fy - b.y) * b.dx) < 1e-3 and tail.straight
		for _, angle in ipairs(given and { 0 } or ANGLES) do
			local a = math.rad(angle)
			local dx, dy = b.dx * math.cos(a) - b.dy * math.sin(a), b.dx * math.sin(a) + b.dy * math.cos(a)
			local g = { kind = "line", angle = angle, x = b.x, y = b.y, dx = dx, dy = dy, length = reach }
			local t = (cx - b.x) * dx + (cy - b.y) * dy
			if t > 0 and t <= reach then
				g.px, g.py = b.x + dx * t, b.y + dy * t
				g.off = math.abs((cx - b.x) * dy - (cy - b.y) * dx)
			else
				g.off = far
			end
			out[#out + 1] = g
		end
		out.given = given
		if not tail.straight and not tail.follow then
			for _, tier in ipairs(tiers()) do
				for _, side in ipairs({ 1, -1 }) do
					local ox, oy = b.x - b.dy * side * tier.radius, b.y + b.dx * side * tier.radius
					local g = {
						kind = "arc", x = b.x, y = b.y, dx0 = b.dx, dy0 = b.dy, cx = ox, cy = oy, radius = tier.radius, side = side, kmh = tier.kmh,
						-- a wide arc runs on for a good part of its turn, however near the cursor is
						sweep = math.min(ARC_SWEEP, math.max(reach, math.min(tier.radius * ARC_LEAST, reach * 2.5)) / tier.radius),
					}
					local vx, vy = cx - ox, cy - oy
					local l = math.sqrt(vx * vx + vy * vy)
					-- how far round the arc the cursor is, from its start, the way the arc turns
					local sx, sy = b.x - ox, b.y - oy
					local turn = math.atan2 and math.atan2(sx * vy - sy * vx, sx * vx + sy * vy) or math.atan(sx * vy - sy * vx, sx * vx + sy * vy)
					turn = turn * side
					if l > 1e-6 and turn > 0 and turn <= g.sweep then
						g.px, g.py = ox + vx / l * tier.radius, oy + vy / l * tier.radius
						g.off = math.abs(l - tier.radius)
						g.turn = turn
					else
						g.off = far
					end
					out[#out + 1] = g
				end
			end
		end
		return out
	end

	-- The place a waypoint asked for at (x, y) is put: on the guide it is close to, or where it is.
	-- Also the guide, or nil. A line that is given needs no catching: F.onLine puts the place on it.
	F.guideSnap = function(x, y)
		local list = F.guides(x, y)
		if list == nil or list.given then return x, y, nil end
		local catch = markerRadius() * CATCH
		local best
		for _, g in ipairs(list) do
			if g.px ~= nil and g.off <= catch and (best == nil or g.off < best.off) then
				-- not right at the waypoint, where all guides meet
				if (g.px - g.x) ^ 2 + (g.py - g.y) ^ 2 > (catch * 2) ^ 2 then best = g end
			end
		end
		if best == nil then return x, y, nil end
		return best.px, best.py, best
	end
end
