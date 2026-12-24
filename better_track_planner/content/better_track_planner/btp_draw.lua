-- Better Track Planner, the drawing over the world: lines, rings, signs, buttons and the menu, all
-- made of the game's line renderer.
--
-- One of the modules of better_track_planner.script.lua, which loads them in order and hands each
-- the table B: what the modules before it share (the first lines below) and what this one adds for
-- those after it (the last lines). Plain Lua 5.1; no global variables.
return function(B)
	local optional, builtin, geo, glyphs = B.optional, B.builtin, B.geo, B.glyphs
	local F, tr, S = B.F, B.tr, B.S
	local vec2, terrainZ, markerRadius, isEnd = B.vec2, B.terrainZ, B.markerRadius, B.isEnd
	local halfWidth, slopeLimit, currentPlan, aboveGround = B.halfWidth, B.slopeLimit, B.currentPlan, B.aboveGround
	local controlsAt, SPAN_BUTTON, spanOf, shapeOf = B.controlsAt, B.SPAN_BUTTON, B.spanOf, B.shapeOf
	local spanControlsAt, PICK, menuChoices, pathControlsAt = B.spanControlsAt, B.PICK, B.menuChoices, B.pathControlsAt
	local build, faults = B.build, B.faults

	-- ---------------------------------------------------------------- world layer

	-- Colour says one thing each. On the line: the slope, green, yellow or red. On a sign or a button:
	-- that something is not as it is by default (a slope over the limit, a bridge, a tunnel, a straight,
	-- a lock) or the one thing that builds. Everything else is white on dark.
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
		crossing = { 1.00, 0.92, 0.30, 1.00 },
		label = { 1.00, 1.00, 1.00, 1.00 },
		ink = { 0.07, 0.09, 0.13, 1.00 },
		remove = { 1.00, 0.30, 0.25, 1.00 },
		shadow = { 0.03, 0.04, 0.06, 0.30 },
	}

	-- One object for each colour, made once: a drawing uses each many hundred times.
	local made = {}
	local function color(name)
		local col = made[name]
		if col == nil then
			local c = COLORS[name]
			col = api.type.Vec4f.new(c[1], c[2], c[3], c[4])
			made[name] = col
		end
		return col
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
	-- liveCamera() is the camera as it is now. cameraBasis() is the camera the last drawing was made
	-- for (S.camSeen, which the step takes anew when the camera has moved enough to be seen): so
	-- signs and buttons stand the same from one drawing to the next, where they are drawn and where
	-- they are clicked, and their lines can be kept.
	local function liveCamera()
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
			local cam = { ex = eye.x, ey = eye.y, ez = eye.z, fx = 0, fy = 1, sin = dz / dist, cos = flat / dist, dist = dist }
			if flat > 1e-3 then cam.fx, cam.fy = dx / flat, dy / flat end
			return cam
		end)
		if not ok then cam = nil end
		return cam
	end
	local function cameraBasis()
		return S.camSeen or liveCamera()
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

	F.besidePath = function(x, y, z, dx, dy, halfWidth, halfHeight, gap, shift)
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

	F.menuLayout = function()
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
		-- The choices keep their order. The list is moved so that the one in force lies on the button:
		-- `shift` is how far its first row stands above the button.
		layout.shift = 0
		for k, name in ipairs(choices) do
			if name == current then layout.shift = (k - 1) * layout.row end
		end
		layout.left, layout.top = -half - pad, layout.shift + half + pad
		layout.right = half + half * 0.45 + widest + half * 0.5
		layout.bottom = layout.shift - (#choices - 1) * layout.row - half - pad
		return layout
	end

	F.onBoard = function(x, y, z, right, up)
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
		faint = { 0.07, 0.09, 0.13, 0.45 },
		panel = { 0.07, 0.09, 0.13, BUTTON_ALPHA },
		menu = { 0.03, 0.04, 0.06, 0.92 },
		lit = { 0.26, 0.34, 0.46, 0.95 },
		yellow = { 0.66, 0.48, 0.04, SIGN_ALPHA },
		red = { 0.66, 0.10, 0.10, SIGN_ALPHA },
		bridge = { 0.85, 0.42, 0.04, BUTTON_ALPHA },
		tunnel = { 0.48, 0.28, 0.80, BUTTON_ALPHA },
		shape = { 0.14, 0.36, 0.62, BUTTON_ALPHA },
		build = { 0.10, 0.55, 0.22, BUTTON_ALPHA },
		lock = { 0.62, 0.46, 0.05, BUTTON_ALPHA },
		white = { 1.00, 1.00, 1.00, BUTTON_ALPHA },
	}
	local plates = {}
	local function plateColor(name)
		if plates[name] ~= nil then return plates[name] end
		local c = PLATES[name] or PLATES.dark
		plates[name] = api.type.Vec4f.new(c[1], c[2], c[3], c[4])
		return plates[name]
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
	-- A sign or a button is some hundred lines, and most of them are the same from one drawing to the
	-- next: a path that follows the mouse changes at its end only. The lines of each are kept under a
	-- key that says all that makes them (what, where, how large) and are taken again for as long as
	-- the camera looks the same way. `build(list)` puts the lines into list when they are not kept.
	local kept, keeping, keptFor = {}, {}, nil
	local whites = {}   -- white at each strength, made once
	local pathKept      -- the line of the path of the last drawing: { plan, line, limit, view, keys, lines }
	local function keep(bag, key, build)
		local list = kept[key]
		if list == nil then
			list = {}
			build(list)
			S.perf.made = (S.perf.made or 0) + #list
		else
			S.perf.taken = (S.perf.taken or 0) + #list
		end
		keeping[key] = list
		local n = #bag
		for i = 1, #list do bag[n + i] = list[i] end
	end
	-- The same for one line: a piece of the path, a dash of a guide.
	local function keepLine(bag, piece, colName, col, width)
		local key = string.format("l|%.2f|%.2f|%.2f|%.2f|%.2f|%.2f|%s|%.3f", piece.x0, piece.y0, piece.z0, piece.x1, piece.y1, piece.z1, colName, width)
		local viz = kept[key]
		if viz == nil then
			viz = lineEdge(piece, col, width) or false
			S.perf.made = (S.perf.made or 0) + 1
		else
			S.perf.taken = (S.perf.taken or 0) + 1
		end
		keeping[key] = viz
		if viz then bag[#bag + 1] = viz end
		return key, viz
	end
	-- At the start of a drawing: what the last one kept is at hand, unless the camera has turned or zoomed.
	local function keepStart()
		local cam = S.cam
		local view = cam == nil and "none" or string.format("%.4f|%.4f|%.4f|%.3f", cam.fx, cam.fy, cam.sin, markerRadius())
		if view ~= keptFor then kept, keptFor = {}, view end
		keeping = {}
	end
	local function keepEnd()
		kept = keeping
	end

	local function sign(bag, text, unit, x, y, z, size, plate, left, up)
		keep(bag, string.format("s|%s|%s|%.2f|%.2f|%.2f|%.3f|%s|%.3f|%.3f", text, tostring(unit), x, y, z, size, tostring(plate), left, up), function(list)
			local b = board(x, y, z)
			local pad = size * 0.3
			boardPlate(list, b, left - pad, up - pad, left + signWidth(text, unit, size) + pad, up + size + pad, plateColor(plate))
			local white = color("label")
			writeText(list, b, text, left, up, size, white)
			if unit ~= nil then writeText(list, b, unit, left + (glyphs.width(text) + UNIT_GAP) * size, up, size * UNIT_SIZE, white) end
		end)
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

	-- Whether a place can be on the screen at all: in front of the camera and not far off to a side.
	-- What stands elsewhere is not drawn: on a long path that is most of its signs and buttons. The
	-- bounds are wide, for any screen; without the camera everything counts as seen.
	local SEEN_SIDE, SEEN_UP, SEEN_FAR = 1.7, 1.1, 3
	local function seen(x, y, z)
		local cam = S.cam
		if cam == nil then return true end
		local dx, dy, dz = x - cam.ex, y - cam.ey, z - cam.ez
		local depth = (dx * cam.fx + dy * cam.fy) * cam.cos - dz * cam.sin
		-- Nor what is so far behind the spot the camera looks at that it would be a third as large there.
		if depth < 1 or (cam.dist ~= nil and depth > cam.dist * SEEN_FAR) then return false end
		local cu = dx * cam.fy - dy * cam.fx
		local cv = (dx * cam.fx + dy * cam.fy) * cam.sin + dz * cam.cos
		return math.abs(cu) < depth * SEEN_SIDE and math.abs(cv) < depth * SEEN_UP
	end

	-- What is taken on the screen: a list of boxes (see screenBox).
	local function take(taken, box)
		if box ~= nil then taken[#taken + 1] = box end
	end
	local function overlaps(box, taken)
		for _, t in ipairs(taken) do
			if box[1] < t[2] and box[2] > t[1] and box[3] < t[4] and box[4] > t[3] then return true end
		end
		return false
	end

	-- Draws signs of several rows ({ rows = { { text, unit, plate }, ... }, x, y, z, size, up }): the
	-- rows one right under the other, all as wide as the widest, the first on top. Each stands centred
	-- above its place, where it covers no button and no earlier sign: it moves up until it is free.
	local function placeBlocks(bag, blocks, taken)
		for _, bl in ipairs(blocks) do
		 if seen(bl.x, bl.y, bl.z) then
			local size = bl.size
			local pad = size * 0.3
			local width = 0
			for _, row in ipairs(bl.rows) do width = math.max(width, signWidth(row.text, row.unit, size)) end
			local rowHeight = size + 2 * pad
			local height = rowHeight * #bl.rows
			local left, up = -width / 2 - pad, bl.up - pad
			if screenBox(bl.x, bl.y, bl.z, 0, 0, 1, 1) ~= nil then
				for k = 0, 5 do
					local box = screenBox(bl.x, bl.y, bl.z, left, bl.up - pad + k * rowHeight, left + width + 2 * pad, bl.up - pad + k * rowHeight + height)
					if not overlaps(box, taken) or k == 5 then
						if k == 5 then box = screenBox(bl.x, bl.y, bl.z, left, up, left + width + 2 * pad, up + height) else up = bl.up - pad + k * rowHeight end
						take(taken, box)
						break
					end
				end
			end
			local words = {}
			for k, row in ipairs(bl.rows) do words[k] = row.text .. "/" .. tostring(row.unit) .. "/" .. tostring(row.plate) end
			keep(bag, string.format("b|%s|%.2f|%.2f|%.2f|%.3f|%.3f", table.concat(words, "|"), bl.x, bl.y, bl.z, size, up), function(list)
				local b = board(bl.x, bl.y, bl.z)
				local white = color("label")
				for k, row in ipairs(bl.rows) do
					local bottom = up + (#bl.rows - k) * rowHeight
					boardPlate(list, b, left, bottom, left + width + 2 * pad, bottom + rowHeight, plateColor(row.plate))
					local start = -signWidth(row.text, row.unit, size) / 2
					writeText(list, b, row.text, start, bottom + pad, size, white)
					if row.unit ~= nil then writeText(list, b, row.unit, start + (glyphs.width(row.text) + UNIT_GAP) * size, bottom + pad, size * UNIT_SIZE, white) end
				end
			end)
		 end
		end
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
						take(taken, box)
						up, show = sg.up + k * row, true
						break
					end
				end
				if not show and not sg.optional then
					show = true
					take(taken, screenBox(sg.x, sg.y, sg.z, left - pad, up - pad, left + width + pad, up + sg.size + pad))
				end
			end
			if show and seen(sg.x, sg.y, sg.z) then sign(bag, sg.text, sg.unit, sg.x, sg.y, sg.z, sg.size, sg.plate, left, up) end
		end
	end

	-- A button: a square plate with its picture. Switched on, the plate has the button's colour;
	-- otherwise it is dark. The picture is white, and red on the two buttons that take something away.
	local TAKES_AWAY = { remove = true, cancel = true }
	local function buttonEdges(bag, kind, at, on, radius, tint, taken, name)
		if not seen(at.x, at.y, at.z) then return end
		local half = radius * 0.95
		local lit = S.over == (name or kind)
		keep(bag, string.format("k|%s|%s|%s|%s|%.2f|%.2f|%.2f|%.3f", kind, tostring(on), tostring(tint), tostring(lit), at.x, at.y, at.z, radius), function(list)
			local b = board(at.x, at.y, at.z)
			if S.over == (name or kind) then
				-- Under the cursor: a white rim around it. Four bars, not a plate: the button lets what is
				-- behind it show through.
				local rim, white = half + radius * 0.16, color("label")
				boardPlate(list, b, -rim, half, rim, rim, white)
				boardPlate(list, b, -rim, -rim, rim, -half, white)
				boardPlate(list, b, -rim, -half, -half, half, white)
				boardPlate(list, b, half, -half, rim, half, white)
			end
			boardPlate(list, b, -half, -half, half, half, plateColor(on and (tint or kind) or "panel"))
			local ink = color("label")
			if on and tint == "white" then ink = color("ink") elseif not on and TAKES_AWAY[kind] then ink = color("remove") end
			-- The picture is filled columns: see tp_glyphs.lua.
			local icon = glyphs.icons[kind]
			local k = half * 0.74
			local seam = k * 0.006
			for _, run in ipairs(icon.runs) do
				boardPlate(list, b, run[1] * k, run[2] * k, run[3] * k + seam, run[4] * k, ink)
			end
		end)
		local box = screenBox(at.x, at.y, at.z, -half, -half, half, half)
		if taken ~= nil and box ~= nil then take(taken, box) end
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
	F.shownLength = function(metres)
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

	-- The shadow of the path: how far it is off the ground shows as the gap between the path and a
	-- dark line on the ground right under it, along the whole path, and between the ring of a
	-- waypoint and the same ring on the ground, with a thin line that joins the two.
	-- The shadow is pale and lies behind everything: it is drawn first and lets the ground show
	-- through, so where it runs behind a ring or a line it does not take from them. It is whole
	-- wherever the path is SHADOW_FROM metres or more off the ground, however the camera stands;
	-- seen from straight above it lies under the path.
	-- Made anew when the path, the camera's direction or zoom, or the selected waypoint changes.
	local SHADOW_FROM = 1
	local shadowKept
	local function shadows(plan, line, radius, base)
		local key = string.format("%s|%.3f|%s", tostring(keptFor), line, tostring(S.selected))
		if shadowKept ~= nil and shadowKept.plan == plan and shadowKept.key == key then return shadowKept.list end
		local list = {}
		shadowKept = { plan = plan, key = key, list = list }
		local cam = S.cam
		local col = color("shadow")
		for _, piece in ipairs(plan.pieces) do
			local g0, g1 = terrainZ(piece.x0, piece.y0), terrainZ(piece.x1, piece.y1)
			local h0, h1 = piece.z0 - g0, piece.z1 - g1
			local dx, dy = piece.x1 - piece.x0, piece.y1 - piece.y0
			local len = math.sqrt(dx * dx + dy * dy)
			if len > 1e-6 and math.max(math.abs(h0), math.abs(h1)) >= SHADOW_FROM then
				-- The part of the piece that is far enough above the ground, and the part far enough below it.
				for sign = 1, -1, -2 do
					local a0, a1 = sign * h0 - SHADOW_FROM, sign * h1 - SHADOW_FROM
					local from, to
					if a0 >= 0 and a1 >= 0 then
						from, to = 0, 1
					elseif a0 >= 0 then
						from, to = 0, a0 / (a0 - a1)
					elseif a1 >= 0 then
						from, to = a0 / (a0 - a1), 1
					end
					if from ~= nil then
						local viz = lineEdge({
							x0 = piece.x0 + dx * from, y0 = piece.y0 + dy * from, z0 = g0 + (g1 - g0) * from,
							x1 = piece.x0 + dx * to, y1 = piece.y0 + dy * to, z1 = g0 + (g1 - g0) * to,
						}, col, line * 0.9)
						if viz ~= nil then list[#list + 1] = viz end
					end
				end
			end
		end
		-- The shadow of each ring, and the line from the waypoint to it as the eye sees it, upright on
		-- the screen.
		for i, p in ipairs(S.points) do
			local docked = p.ex ~= nil and (p.side ~= nil or (isEnd(i) and p.snap ~= nil))
			local above = (p.ex == nil or docked) and 0 or aboveGround(p)
			if math.abs(above) >= SHADOW_FROM and seen(p.ex, p.ey, p.ez) then
				local size = i == S.selected and radius * 1.3 or radius
				list[#list + 1] = ringEdge(p.ex, p.ey, p.ez - above, size, col, base * 0.7)
				local b = board(p.ex, p.ey, p.ez)
				-- On the screen a line straight down is as long as its height times this.
				local reach = -above * b.uz
				local thick = base * 0.3
				boardPlate(list, b, -thick, math.min(0, reach), thick, math.max(0, reach), col)
			end
		end
		return list
	end

	-- The lines over the world: the curve coloured by slope (bridges wide, tunnels as a broken line),
	-- a ring per waypoint, with its height beside it where it is off the ground, above the
	-- selected waypoint its buttons, a small ring where a marked bridge or tunnel crosses something,
	-- a sign with the lowest speed and the steepest slope above each section, the buttons of each
	-- section beside it, a tick and a cross at the last waypoint to build or drop the path, small
	-- rings on the track nodes near the cursor, and a ring where the cursor would dock.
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
		local began = os.clock()
		local plan = currentPlan()
		local limit = slopeLimit()
		local radius = markerRadius()
		S.cam = cameraBasis()
		keepStart()
		local base = radius * 0.2
		S.cam = cameraBasis()
		local heights, blocks, details = {}, {}, {}
		-- Over the game's track preview the line is only the slope marking.
		local line = S.preview ~= nil and base * 0.6 or base
		-- The shadow first: everything else lies over it.
		if plan ~= nil then
			for _, viz in ipairs(shadows(plan, line, radius, base)) do bag[#bag + 1] = viz end
		end
		if plan ~= nil then
			-- The line of a path that has not changed since the last drawing is taken as it was.
			local same = pathKept ~= nil and pathKept.plan == plan and pathKept.line == line and pathKept.limit == limit and pathKept.view == keptFor
			if same then
				for k, key in ipairs(pathKept.keys) do
					local viz = pathKept.lines[k]
					keeping[key] = viz
					if viz then bag[#bag + 1] = viz end
				end
			else
				local keys, lines = {}, {}
				for i, piece in ipairs(plan.pieces) do
					if not (piece.kind == "tunnel" and i % 2 == 0) then
						local width = piece.kind == "bridge" and line * 2 or line
						local class = geo.slopeClass(piece.slope, limit)
						keys[#keys + 1], lines[#lines + 1] = keepLine(bag, piece, class, color(class), width)
					end
				end
				pathKept = { plan = plan, line = line, limit = limit, view = keptFor, keys = keys, lines = lines }
			end
			for _, c in ipairs(plan.crossings or {}) do
				-- At the height the path needs there: red where the path does not reach it.
				local name = c.short > 0 and "red" or (c.kind == "tunnel" and "tunnel" or "bridge")
				bag[#bag + 1] = ringEdge(c.x, c.y, c.need, radius * 0.4, color(name), base * 0.6)
			end
			-- Where the game refuses the path: that edge of it hatched in red, and a red sign above the place.
			local marked = {}
			for _, fault in ipairs(faults()) do
				marked[fault.edge] = true
				heights[#heights + 1] = { text = "!", x = fault.x, y = fault.y, z = fault.z, size = radius * 1.1, plate = "red", up = radius * 1.4 }
			end
			-- Red on the line is a slope. What the game refuses is hatched: short red strokes across the
			-- track, one after the other along that stretch.
			if next(marked) ~= nil then
				local step, reach, left = radius * 0.9, radius * 0.85, 0
				for _, piece in ipairs(plan.pieces) do
					if marked[piece.edge] then
						local dx, dy = piece.x1 - piece.x0, piece.y1 - piece.y0
						local len = math.sqrt(dx * dx + dy * dy)
						if len > 1e-6 then
							local nx, ny = -dy / len * reach, dx / len * reach
							local s = left
							while s <= len do
								local t = s / len
								local x, y, z = piece.x0 + dx * t, piece.y0 + dy * t, piece.z0 + (piece.z1 - piece.z0) * t
								if seen(x, y, z) then
									keepLine(bag, { x0 = x - nx, y0 = y - ny, z0 = z, x1 = x + nx, y1 = y + ny, z1 = z }, "red", color("red"), base * 0.6)
								end
								s = s + step
							end
							left = s - len
						end
					else
						left = 0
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
			-- Each section has one sign above its middle, as the game's own track tool has: its lowest
			-- speed, and right under it its steepest slope, in the colour of the marking where that is
			-- yellow or red.
			-- Closer in, where there is room for them, the stretches of a section that differ in speed
			-- carry small, pale signs of their own, the slowest first: from far away only the one sign shows.
			local slowest, stretches = {}, {}
			for _, edge in ipairs(plan.edges) do
				if edge.speed ~= nil and edge.span ~= nil then
					local sl = slowest[edge.span]
					if sl == nil then
						sl = { least = edge.speed, most = edge.speed }
						slowest[edge.span] = sl
					end
					if edge.speed < sl.least then sl.least = edge.speed end
					if edge.speed > sl.most then sl.most = edge.speed end
					local kmh = math.floor(edge.speed * 3.6 + 0.5)
					local last = stretches[#stretches]
					if last == nil or last.span ~= edge.span or last.kmh ~= kmh then
						last = { span = edge.span, kmh = kmh, length = 0, edges = {} }
						stretches[#stretches + 1] = last
					end
					last.length = last.length + edge.length
					last.edges[#last.edges + 1] = edge
				end
			end
			local middles = {}
			for _, sl in ipairs(plan.slopes or {}) do
				if sl.span ~= nil then middles[sl.span] = sl end
			end
			table.sort(stretches, function(a, b)
				if a.span ~= b.span then return a.span < b.span end
				return a.kmh < b.kmh
			end)
			local shownIn = {}
			for _, st in ipairs(stretches) do
				local slow, mid = slowest[st.span], middles[st.span]
				local least = slow and math.floor(slow.least * 3.6 + 0.5) or st.kmh
				-- Only in a section whose speed changes, and only a stretch long enough on the screen.
				if slow ~= nil and mid ~= nil and (slow.most - slow.least) * 3.6 > 2 and st.length >= radius * (st.kmh == least and 2.5 or 5) then
					local edge = st.edges[math.floor((#st.edges + 1) / 2)]
					local a, b = plan.nodes[edge.n0], plan.nodes[edge.n1]
					local x, y, z = (a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2
					local known = shownIn[st.span] or {}
					-- not where the section's own sign stands, and not a speed that already shows
					local skip = (x - mid.x) ^ 2 + (y - mid.y) ^ 2 < (radius * 5) ^ 2
					for _, v in ipairs(known) do
						if math.abs(v - st.kmh) <= 2 then skip = true end
					end
					if not skip then
						known[#known + 1] = st.kmh
						shownIn[st.span] = known
						local value, unit = shownSpeed(st.kmh)
						details[#details + 1] = {
							text = tostring(value), unit = unit, x = x, y = y, z = z, size = radius * 0.55, plate = "faint",
							up = radius * 0.6, optional = true,
						}
					end
				end
			end
			for _, sl in ipairs(plan.slopes or {}) do
				local rows = {}
				local slow = sl.span ~= nil and slowest[sl.span] or nil
				if slow ~= nil then
					local value, unit = shownSpeed(math.floor(slow.least * 3.6 + 0.5))
					rows[#rows + 1] = { text = tostring(value), unit = unit, plate = "dark" }
				end
				-- The line has the colour of its slope already: the sign takes it only over the green.
				local class = geo.slopeClass(sl.slope, limit)
				rows[#rows + 1] = { text = string.format("%.1f%%", sl.slope * 100), plate = class == "green" and "dark" or class }
				-- A section too short on the screen for its sign has none: closer in it has.
				if sl.length >= radius * B.SIGN_ROOM then
					blocks[#blocks + 1] = { rows = rows, x = sl.x, y = sl.y, z = sl.z, size = radius * 0.85, up = radius * 0.8 }
				end
			end
		end
		-- The guides, while the path leads to the cursor: dashed lines and arcs from the last waypoint.
		-- The one the cursor is on is strong, the others fade the farther they are from the cursor.
		local guideLabels = {}
		local guides = B.leadIndex() ~= nil and S.guideAt ~= nil and S.menu == nil and F.guides(S.guideAt.x, S.guideAt.y) or nil
		if guides ~= nil then
			local dash = radius * 1.6
			local fade = math.max(guides.reach * 0.3, radius * 6)
			for _, g in ipairs(guides) do
				local hit = S.guideHit ~= nil and S.guideHit.kind == g.kind and S.guideHit.angle == g.angle
					and S.guideHit.radius == g.radius and S.guideHit.side == g.side
				-- in steps, so the dashes of a guide stay the same lines while the cursor moves a little
				local alpha = hit and 0.95 or math.floor(math.max(0.34, 0.75 * (1 - g.off / fade)) * 12 + 0.5) / 12
				local tone = string.format("w%.3f", alpha)
				local col = whites[tone]
				if col == nil then
					col = api.type.Vec4f.new(1, 1, 1, alpha)
					whites[tone] = col
				end
				local width = hit and base * 0.75 or base * 0.5
				local length = g.kind == "arc" and g.radius * g.sweep or g.length
				local function at(s)
					if g.kind == "line" then return g.x + g.dx * s, g.y + g.dy * s end
					local a = s / g.radius * g.side
					local sx, sy = g.x - g.cx, g.y - g.cy
					return g.cx + sx * math.cos(a) - sy * math.sin(a), g.cy + sx * math.sin(a) + sy * math.cos(a)
				end
				local s = radius * 2.5
				while s < length do
					local e = math.min(s + dash, length)
					local x0, y0 = at(s)
					local x1, y1 = at(e)
					keepLine(bag, { x0 = x0, y0 = y0, z0 = terrainZ(x0, y0), x1 = x1, y1 = y1, z1 = terrainZ(x1, y1) }, tone, col, width)
					s = e + dash * 0.8
				end
				-- An arc carries the speed its curve allows, near the cursor or at its far end: plain writing
				-- in the colour of the arc, without a plate, so it is not taken for a speed of the path.
				if g.kind == "arc" then
					local x, y = at(g.turn ~= nil and math.min(g.turn * g.radius + radius * 4, length) or length)
					local value, unit = shownSpeed(g.kmh)
					guideLabels[#guideLabels + 1] = {
						text = tostring(value), unit = unit, x = x, y = y, z = terrainZ(x, y), size = radius * (hit and 0.75 or 0.6),
						alpha = hit and 0.95 or 0.6,
					}
				end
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
				local above = docked and 0 or aboveGround(p)
				-- The height is written where it says something: off the ground, and at the selected waypoint.
				if not docked and (i == S.selected or heightLabel(above) ~= "0") then
					heights[#heights + 1] = {
						text = heightLabel(above), unit = heightUnit, x = p.ex, y = p.ey, z = p.ez, size = radius * 0.9, plate = "dark",
						left = size * 1.5, up = -radius * 0.4,
					}
				end
			end
		end
		-- The signs first, so the buttons lie over them where they still meet. Signs keep clear of the buttons.
		B.perfDone("draw path", began)
		began = os.clock()
		local taken = {}
		local buttons = {}
		-- Each section has its button beside the path: the picture says what the section is.
		local menu = S.menu
		for name, place in pairs(spanControlsAt() or {}) do
			if menu ~= nil and (spanOf(name) or shapeOf(name)) == menu.index and (name == menu.name or menu.what == "kind") then
				-- Under the open menu.
			elseif menu ~= nil and B.lockOf(name) == menu.index then
				-- Beside the open menu, which is wider than its button.
			elseif B.lockOf(name) ~= nil then
				local locked = S.points[B.lockOf(name)].lock == true
				buttonEdges(buttons, locked and "lock" or "unlock", place, locked, radius * SPAN_BUTTON, "lock", taken, name)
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
		if pathControls ~= nil and pathControls.drop ~= nil then
			local tail = S.points[B.realCount()]
			buttonEdges(buttons, "reset", pathControls.drop, tail ~= nil and tail.drop == true, radius * SPAN_BUTTON, "white", taken, "drop")
		end
		if pathControls ~= nil and pathControls.continue ~= nil then
			buttonEdges(buttons, "continue", pathControls.continue, false, radius * 1.2, "selected", taken)
		end
		B.perfDone("draw buttons", began)
		began = os.clock()
		placeSigns(bag, heights, taken)
		placeBlocks(bag, blocks, taken)
		placeSigns(bag, details, taken)
		B.perfDone("draw signs", began)
		-- The speeds of the guides last, and only where nothing else is.
		for _, sg in ipairs(guideLabels) do
			local width = signWidth(sg.text, sg.unit, sg.size)
			local left, up = -width / 2, radius * 0.5
			local box = screenBox(sg.x, sg.y, sg.z, left, up, left + width, up + sg.size)
			if box ~= nil and not overlaps(box, taken) then
				take(taken, box)
				keep(bag, string.format("g|%s|%s|%.2f|%.2f|%.2f|%.3f|%.2f", sg.text, sg.unit, sg.x, sg.y, sg.z, sg.size, sg.alpha), function(list)
					local b = board(sg.x, sg.y, sg.z)
					local col = api.type.Vec4f.new(1, 1, 1, sg.alpha)
					writeText(list, b, sg.text, left, up, sg.size, col)
					writeText(list, b, sg.unit, left + (glyphs.width(sg.text) + UNIT_GAP) * sg.size, up, sg.size * UNIT_SIZE, col)
				end)
			end
		end
		for _, viz in ipairs(buttons) do bag[#bag + 1] = viz end
		-- The open menu over everything: a list of its choices, always in the same order, each with its
		-- picture and its name. The one in force has its colour and lies on the button, the one under
		-- the cursor is lit.
		local layout = F.menuLayout()
		if layout ~= nil then
			local b = layout.b
			boardPlate(bag, b, layout.left, layout.bottom, layout.right, layout.top, plateColor("menu"))
			for k, name in ipairs(layout.choices) do
				local v = layout.shift - (k - 1) * layout.row
				if S.over == PICK .. name then
					boardPlate(bag, b, layout.left, v - layout.row / 2, layout.right, v + layout.row / 2, plateColor("lit"))
				end
				local place = { x = b.x + b.ux * v, y = b.y + b.uy * v, z = b.z + b.uz * v }
				buttonEdges(bag, name, place, name == layout.current, radius * SPAN_BUTTON, menu.what == "shape" and "shape" or nil, nil, "")
				writeText(bag, b, layout.labels[k], layout.half * 1.45, v - layout.text * 0.36, layout.text, color("label"))
			end
		end
		keepEnd()
		return bag
	end

	B.liveCamera = liveCamera
	B.cameraBasis, B.board, B.shownSpeed, B.heightText = cameraBasis, board, shownSpeed, heightText
	B.overlay, B.imperial = overlay, imperial
end
