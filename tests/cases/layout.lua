-- Where signs, buttons and menus stand: beside the path and never on it.
-- Where signs and buttons stand: beside the path and never on it, the buttons of every row equally
-- far apart, and all of them as large on the screen wherever they are.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye, look = world.eye, world.look
	local SIGN, PANEL = { 0.07, 0.09, 0.13, 0.72 }, { 0.07, 0.09, 0.13, 0.86 }
	-- The plates of a colour: their middle, half their width, how tall they are, and from where to
	-- where they reach north.
	local function plates(col)
		local list = {}
		for _, e in ipairs(parts(frame()).EdgeRenderable.edges) do
			local c = e.colors[1]
			if e.geometry.straight ~= nil and near(c.x, col[1], 1e-3) and near(c.y, col[2], 1e-3) and near(c.z, col[3], 1e-3) and near(c.w, col[4], 1e-3) then
				local a, b, h = e.geometry.straight.pos[1], e.geometry.straight.pos[2], e.geometry.height
				list[#list + 1] = {
					x = (a.x + b.x) / 2, y = (a.y + b.y) / 2, half = e.width, y0 = math.min(a.y, b.y), y1 = math.max(a.y, b.y),
					tall = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2 + (h.y - h.x) ^ 2),
				}
			end
		end
		return list
	end
	local function apart(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
	-- The marker radius: a fiftieth of the camera's height above the ground, 300 m in this stub.
	local ring = 300 * 0.02
	-- A level path from west to east, seen from the south: it runs from left to right on the screen.
	world.eye = { x = 400, y = 29500, z = 500 }
	world.look = { x = 400, y = 30000 }
	click(0, 30000); click(400, 30000); click(800, 30000)
	world.cursor = nil
	do
		-- The sign of a section and its buttons are one thing, a card on one dark plate: the sign
		-- right over the row of the buttons and as wide as it, on one side of the path.
		local span = exports.spanControls()
		local below = true
		for _, place in pairs(span) do below = below and place.y < 30000 - 1 end
		check(below and span.span1 ~= nil and span.lock2 ~= nil, "place: the buttons of the sections stand below the path")
		local cards, onPath, beyond = 0, 0, 0
		for _, pl in ipairs(plates(SIGN)) do
			local row = near(pl.x, span.shape1.x, 1e-3) and span.shape1 or (near(pl.x, span.shape2.x, 1e-3) and span.shape2 or nil)
			if pl.x > 800 then
				beyond = beyond + 1
			elseif pl.y1 > 30000 - 2.5 then
				onPath = onPath + 1
			elseif row ~= nil and pl.y0 < row.y and pl.y > row.y and near(pl.half, ring * row.s * (3 * 0.9 * 0.95 + 0.2 + 0.15), 1e-6) then
				-- under its buttons and reaching up beyond them, where the sign is; a little wider than their row
				cards = cards + 1
			end
		end
		check(cards == 2 and onPath == 0, "place: the sign of a section stands right over its buttons, both on one plate, clear of the path (" .. cards .. ", " .. onPath .. ")")
		-- the speed and the slope stand side by side over the buttons: white writing above their row
		local written = 0
		for _, e in ipairs(parts(frame()).EdgeRenderable.edges) do
			local c, g = e.colors[1], e.geometry
			if g.straight ~= nil and near(c.x, 1, 1e-3) and near(c.y, 1, 1e-3) and near(c.z, 1, 1e-3) and near(c.w, 1, 1e-3) then
				local a, b = g.straight.pos[1], g.straight.pos[2]
				local top = span.shape1.y + ring * span.shape1.s * 0.9 * 0.95
				if math.min(a.y, b.y) > top and math.max(a.y, b.y) < 30000 - 2.5 and math.abs((a.x + b.x) / 2 - span.shape1.x) < ring * span.shape1.s * 2.8 then
					written = written + 1
				end
			end
		end
		check(written > 20, "place: the sign is written over the buttons (" .. written .. ")")
		check(beyond == 1, "place: the height of the last waypoint is written right of its ring, where the path does not go (" .. beyond .. ")")
		-- every row has the same gap between its buttons: a fifth of a marker radius, as large as the row is drawn
		local point, path = exports.pointControls(), exports.pathControls()
		local gaps = {
			apart(point.handle, point.remove) - ring * point.handle.s * 1.9,
			apart(path.build, path.cancel) - ring * path.build.s * 1.2 * 1.9,
			apart(span.span1, span.shape1) - ring * span.span1.s * 0.9 * 1.9,
			apart(span.shape1, span.lock1) - ring * span.span1.s * 0.9 * 1.9,
		}
		local scales = { point.handle.s, path.build.s, span.span1.s, span.span1.s }
		local same = true
		for k, gap in ipairs(gaps) do same = same and near(gap, 0.2 * ring * scales[k], 1e-6) end
		check(same, "place: the buttons of every row are equally far apart (" .. table.concat(gaps, ", ") .. ")")
		-- the path comes to the last waypoint from the side: its row stands right below it
		check(near((path.build.x + path.cancel.x) / 2, 800, 1e-6) and path.build.y < 30000, "place: build and drop stand below the last waypoint (" .. path.build.x .. ", " .. path.cancel.x .. ")")
	end
	-- The open menu keeps clear of the path. The buttons stand below the path here, and the list of
	-- a menu has the choice in force on its button: with the first choice in force it hangs down
	-- from the button, away from the path.
	local MENU = { 0.03, 0.04, 0.06, 0.92 }
	local function menuClear()
		local list = plates(MENU)
		return #list == 1 and list[1].y1 < 30000 - 2.5, list[1]
	end
	-- White lines on the path itself, from where to where: the core of the section that is pointed at.
	local function core()
		local n, from, to = 0, math.huge, -math.huge
		for _, e in ipairs(parts(frame()).EdgeRenderable.edges) do
			local c, g = e.colors[1], e.geometry
			if g.straight ~= nil and near(c.x, 1, 1e-3) and near(c.y, 1, 1e-3) and near(c.z, 1, 1e-3) and near(c.w, 1, 1e-3) then
				local a, b = g.straight.pos[1], g.straight.pos[2]
				if near(a.y, 30000, 1e-3) and near(b.y, 30000, 1e-3) and near(g.height.x, g.height.y, 1e-6) then
					n, from, to = n + 1, math.min(from, a.x, b.x), math.max(to, a.x, b.x)
				end
			end
		end
		return n, from, to
	end
	do
		check(core() == 0, "place: no section is marked on the path while none is pointed at")
		-- the cursor on a button of a section: that section has a white core in its line
		local at = exports.spanControls().lock2
		world.cursor = aim(at.x, at.y, at.z)
		frame()
		local n, from, to = core()
		check(n > 0 and near(from, 400, 1) and near(to, 800, 1), "place: the section whose button is under the cursor is marked on the path (" .. n .. ", " .. from .. " .. " .. to .. ")")
		world.cursor = nil
		frame()
	end
	do
		local dark = #plates(PANEL)
		hover(1, "span")
		local button, picks = exports.spanControls().span1, exports.menuControls()
		check(menuClear() and apart(picks["pick:ground"], button) < 1e-6, "menu: with the first choice in force the list hangs down from its button, clear of the path")
		local n, from, to = core()
		check(n > 0 and near(from, 0, 1) and near(to, 400, 1), "menu: the section whose menu is open is marked on the path (" .. n .. ", " .. from .. " .. " .. to .. ")")
		-- the three buttons of the section are under the list; its two choices not in force are dark as they were
		check(#plates(PANEL) == dark - 3 + 2, "menu: the buttons under the open menu are not drawn, the others are (" .. dark .. " / " .. #plates(PANEL) .. ")")
		-- With the second choice in force its row on the button would put the first on the path: the
		-- list hangs down from the button instead, the first choice under the cursor. The card of
		-- the section is left out while its menu is open.
		check(choose(1, "bridge"), "menu: a choice is taken from the list")
		local signs = #plates(SIGN)
		hover(1, "span")
		button, picks = exports.spanControls().span1, exports.menuControls()
		check(menuClear() and apart(picks["pick:ground"], button) < 1e-6 and picks["pick:bridge"].y < button.y,
			"menu: where the choice in force on the button would put the list on the path, the list hangs down from the button instead")
		check(#plates(SIGN) == signs - 1, "menu: the card of the section is not drawn while its menu is open (" .. signs .. " / " .. #plates(SIGN) .. ")")
		check(choose(1, "ground"), "menu: and a choice is taken from it there")
		exports.closeMenu()
		world.cursor = nil
		frame()
	end
	-- the waypoint in the middle: the path goes on to both sides of it, so its height is written below it
	click(400, 30000)
	world.cursor = nil
	do
		local below = 0
		for _, pl in ipairs(plates(SIGN)) do
			if near(pl.x, 400, 1) and pl.y1 < 30000 then below = below + 1 end
		end
		check(below == 1, "place: where the path runs to both sides of a waypoint, its height is written below it (" .. below .. ")")
	end
	-- Seen along itself from the west, the path runs up the screen: north is left, south is right.
	world.eye = { x = -300, y = 30000, z = 400 }
	world.cursor = nil
	frame()
	do
		-- The waypoint in the middle is the selected one. The path runs on up the screen behind it,
		-- where its buttons would stand: their row has moved to the side, clear of the path.
		local point = exports.pointControls()
		local half = ring * point.handle.s * 0.95
		check(math.abs(point.handle.y - 30000) - half > 2.5 and math.abs(point.remove.y - 30000) - half > 2.5,
			"place: the buttons at a waypoint stand beside the path where it runs on behind them (" .. point.remove.y .. ", " .. point.handle.y .. ")")
		check(near(point.handle.z, point.remove.z, 1e-6) and near(apart(point.handle, point.remove), ring * point.handle.s * 2.1, 1e-6),
			"place: and they are still one level row")
		check(exports.buttonsMeeting() == 0, "place: no button lies on another there (" .. exports.buttonsMeeting() .. ")")
	end
	do
		local clear, onPath, near1, far1 = 0, 0, nil, nil
		for _, pl in ipairs(plates(SIGN)) do
			if math.abs(pl.y - 30000) - pl.half > 2.5 then clear = clear + 1 else onPath = onPath + 1 end
			if near(pl.x, 200, 30) then near1 = pl elseif near(pl.x, 600, 30) then far1 = pl end
		end
		check(clear == 3 and onPath == 0, "place: where the path runs up the screen, the cards and the height stand beside it, clear of it (" .. clear .. ", " .. onPath .. ")")
		local left = true
		local span = exports.spanControls()
		for _, place in pairs(span) do left = left and place.y > 30000 + 1 end
		check(left and span.span1 ~= nil and span.span2 ~= nil, "place: the buttons of the sections stand left of it")
		check(near1 ~= nil and far1 ~= nil and near(near1.y, span.shape1.y, 1e-3) and near(far1.y, span.shape2.y, 1e-3) and near1.x > span.shape1.x,
			"place: and their signs right over them")
		-- What is farther from the camera is drawn larger, so it is the same size on the screen. The
		-- camera is 762 m from the spot it looks at. The last waypoint is 1129 m in front of it: 1.48
		-- times as far, in steps of a twentieth 1.5. The middle of the first section is 578 m in front
		-- of it: 0.75.
		local path = exports.pathControls()
		check(near(path.build.s, 1.5, 1e-9) and near(span.span1.s, 0.75, 1e-9) and span.span2.s > 1.1,
			"place: what is farther away is drawn larger by as much as it is farther (" .. path.build.s .. ", " .. span.span1.s .. ", " .. span.span2.s .. ")")
		check(near1 ~= nil and far1 ~= nil and near(far1.tall / near1.tall, span.span2.s / span.span1.s, 1e-6),
			"place: the signs as the buttons (" .. tostring(far1 and near1 and far1.tall / near1.tall) .. ")")
		-- the path comes to the last waypoint from below: its row has moved to the side of it
		local half = ring * path.build.s * 1.2 * 0.95
		check((30000 - path.build.y) - half > 0 and path.cancel.y < path.build.y, "place: build and drop stand beside the path where it comes to the last waypoint from below ("
			.. path.build.y .. ", " .. path.cancel.y .. ")")
		-- The buttons stand left of the path here, and the list of a menu runs to the right from its
		-- button, towards the path: it is moved to the left until it is clear of it, with the choice
		-- in force still in the row of the button, under the cursor.
		hover(1, "shape")
		local button, picks = exports.spanControls().shape1, exports.menuControls()
		local list = plates(MENU)
		check(#list == 1 and list[1].y - list[1].half > 30000 + 2.5, "menu: a list that would run onto the path is moved to the side, clear of it ("
			.. tostring(list[1] and list[1].y - list[1].half) .. ")")
		check(near(picks["pick:curve"].z, button.z, 1e-6) and picks["pick:curve"].y > button.y + 1 and list[1].y - list[1].half < button.y,
			"menu: and the choice in force stays in the row of the button, the button under the list (" .. picks["pick:curve"].y .. ", " .. button.y .. ")")
		check(choose(1, "straight") and choose(1, "curve"), "menu: a choice is taken from a list that was moved")
		exports.closeMenu()
		world.cursor = nil
		frame()
	end
	-- A short last section: the row of its buttons would lie on the row at the end of the path, and
	-- on its other side on the row at the selected waypoint. It stands farther from the path, where
	-- it lies on neither.
	byKey.tpp_clear.onChangeFn(1)
	world.eye = { x = 400, y = 29500, z = 500 }
	click(0, 30000); click(400, 30000); click(800, 30000)
	world.cursor = nil
	frame()
	check(exports.buttonsMeeting() == 0, "place: no button lies on another on a plain path (" .. exports.buttonsMeeting() .. ")")
	-- Seen from close by and at an angle, the path is nearer to the first place of a card than it
	-- may be. The card stands a little farther from it: that is no giving way, so it has no line
	-- to its section, and it is still beside it.
	world.eye = { x = 120, y = 30010, z = 125 }
	world.look = { x = 200, y = 30000 }
	world.cursor = nil
	frame(); frame()
	do
		local lines = 0
		for _, e in ipairs(parts(frame()).EdgeRenderable.edges) do
			local c = e.colors[1]
			if near(c.x, 1, 1e-3) and near(c.y, 1, 1e-3) and near(c.z, 1, 1e-3) and near(c.w, 0.55, 1e-3) then lines = lines + 1 end
		end
		local shape = exports.spanControls().shape1
		local clear = true
		for _, pl in ipairs(plates(SIGN)) do
			if near(pl.x, 200, 30) then clear = clear and math.abs(pl.y - 30000) - pl.half > 2.5 end
		end
		check(shape ~= nil and lines == 0 and clear and math.abs(shape.y - 30000) < 12,
			"place: from close by a card stands beside its section, clear of the path, without a line to it (" .. lines .. ", " .. tostring(shape and shape.y) .. ")")
	end
	world.eye = { x = 400, y = 29500, z = 500 }
	world.look = { x = 400, y = 30000 }
	world.cursor = nil
	frame(); frame()
	local plain = exports.spanControls().shape2
	click(850, 30000)
	world.cursor = nil
	frame()
	do
		local span = exports.spanControls()
		local meeting, count = exports.buttonsMeeting()
		check(span.shape3 ~= nil and count == 2 + 2 + 9, "place: a short section has its buttons (" .. count .. ")")
		check(meeting == 0, "place: the buttons of a short last section lie on no other button (" .. meeting .. ")")
		check(near(span.shape2.y, plain.y, 1e-6) and math.abs(span.shape3.y - 30000) > math.abs(plain.y - 30000) + 1,
			"place: they stand farther from the path than the others, which stay (" .. span.shape3.y .. ", " .. plain.y .. ")")
		-- A card that gave way has a thin pale line to the middle of its section, white where the
		-- shadow of the path is dark; one that stands where it would by itself has none.
		local function lineFrom(x)
			local n = 0
			for _, e in ipairs(parts(frame()).EdgeRenderable.edges) do
				local c, g = e.colors[1], e.geometry
				if g.straight ~= nil and near(c.x, 1, 1e-3) and near(c.y, 1, 1e-3) and near(c.z, 1, 1e-3) and near(c.w, 0.55, 1e-3) then
					local a = g.straight.pos[1]
					if near(a.x, x, 0.5) and near(a.y, 30000, 0.5) then n = n + 1 end
				end
			end
			return n
		end
		check(lineFrom(825) == 1 and lineFrom(600) == 0 and lineFrom(200) == 0, "place: a card that gave way has a line to the middle of its section ("
			.. lineFrom(825) .. ", " .. lineFrom(600) .. ", " .. lineFrom(200) .. ")")
		-- and they are taken where they stand
		check(choose(3, "bridge") and exports.section(3) == "bridge", "place: a button that has moved is taken where it stands")
	end
	byKey.tpp_clear.onChangeFn(1)
	world.eye, world.look = eye, look
end
