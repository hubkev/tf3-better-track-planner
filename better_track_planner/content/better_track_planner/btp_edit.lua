-- Better Track Planner, working on the path: where its buttons stand, what is under the cursor,
-- and the changes a click makes (waypoints, heights, sections).
--
-- One of the modules of better_track_planner.script.lua, which loads them in order and hands each
-- the table B: what the modules before it share (the first lines below) and what this one adds for
-- those after it (the last lines). Plain Lua 5.1; no global variables.
return function(B)
	local geo, F, HEIGHT_STEP = B.geo, B.F, B.HEIGHT_STEP
	local PICK_ANGLE, LINE_ANGLE, HANDLE_LIFT, S = B.PICK_ANGLE, B.LINE_ANGLE, B.HANDLE_LIFT, B.S
	local bump, terrainZ, markerRadius, mouseRay = B.bump, B.terrainZ, B.markerRadius, B.mouseRay
	local rayAngle, raySegment, isEnd, leadIndex = B.rayAngle, B.raySegment, B.isEnd, B.leadIndex
	local realCount, dropLead, snapsAt, followVias = B.realCount, B.dropLead, B.snapsAt, B.followVias
	local geoPoints, currentPlan = B.geoPoints, B.currentPlan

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
		if held then return { remove = F.onBoard(p.ex, p.ey, p.ez, 0, up) } end
		return {
			remove = F.onBoard(p.ex, p.ey, p.ez, -step, up),
			handle = F.onBoard(p.ex, p.ey, p.ez, 0, up),
			-- Only a waypoint with a height of its own can give it up.
			reset = p.z ~= nil and F.onBoard(p.ex, p.ey, p.ez, step, up) or nil,
		}
	end

	-- A place in a row of buttons beside a spot of the path. The row is level on the screen, whichever
	-- way the path runs there, and its middle lies across the path's direction (dx, dy) as the screen
	-- shows it, on the side that is lower on the screen: `gap` metres between the line and the row,
	-- which is 2 * halfWidth wide and 2 * halfHeight high. So the row keeps clear of the line at every
	-- camera angle, and the signs above the line stay free. `shift` is the place in the row: metres
	-- to the right of its middle.

	-- The two buttons of each section, side by side beside the path at the section's middle. "span1"
	-- for the section after the first waypoint, and so on: it shows and changes what the section is.
	-- "shape1" right of it: whether the section is a curve or straight. They stand off the line, so a
	-- click on the line there still puts a waypoint in.
	-- "lock1" right of them: whether the section is locked.
	local BUTTON_ROOM, SIGN_ROOM = 6, 4   -- a section this many marker radii long has room for its buttons, for its sign
	B.SIGN_ROOM = SIGN_ROOM
	local SPAN, SHAPE, LOCK = "span", "shape", "lock"
	local SPAN_BUTTON = 0.9   -- size of the buttons of a section, in marker radii
	local function numbered(control, prefix)
		if type(control) ~= "string" or string.sub(control, 1, #prefix) ~= prefix then return nil end
		return tonumber(string.sub(control, #prefix + 1))
	end
	local function spanOf(control) return numbered(control, SPAN) end
	local function shapeOf(control) return numbered(control, SHAPE) end
	local function lockOf(control) return numbered(control, LOCK) end
	-- Whether waypoint `index` is an end of a locked section.
	F.held = function(index)
		local p, before = S.points[index], S.points[index - 1]
		return (p ~= nil and p.lock == true) or (before ~= nil and before.lock == true)
	end
	-- What a waypoint at a locked section holds is let go while the section itself is changed: its
	-- height and slope only (`all` false), or the way the path runs through it as well. F.rehold takes
	-- it anew from the path as it then is, so the change stays within the sections at that waypoint.
	F.release = function(index, all)
		local p = S.points[index]
		if p == nil or p.hold == nil then return end
		if all then p.hold = nil else p.hold.z, p.hold.slope = nil, nil end
	end
	F.rehold = function(index)
		local p = S.points[index]
		if p == nil then return end
		if not F.held(index) then
			p.hold = nil
			return
		end
		local plan = currentPlan()
		for _, node in ipairs(plan and plan.nodes or {}) do
			if node.waypoint == index then
				local h = p.hold or {}
				if h.dx == nil then h.dx, h.dy = node.dx, node.dy end
				if h.z == nil then h.z = node.z end
				if h.slope == nil then h.slope = node.slope end
				p.hold = h
			end
		end
	end
	-- After waypoints went: no section follows the last one, and what is no end of a locked section holds nothing.
	F.tidyHolds = function()
		local last = S.points[realCount()]
		if last ~= nil then last.lock = nil end
		for i, p in ipairs(S.points) do
			if not F.held(i) then p.hold = nil end
		end
	end
	-- Whether there is a section after waypoint `index`: one that is set, or, while drawing, the one
	-- that is about to be drawn from the last waypoint. That one can be given its kind and shape
	-- before its end is set.
	local function hasSection(index)
		if S.points[index] == nil then return false end
		local after = S.points[index + 1]
		if after ~= nil and not after.lead then return true end
		return S.leading == true and index == realCount()
	end

	local function spanControlsAt()
		local plan = currentPlan()
		local out = {}
		-- While drawing: the two buttons of the section that comes next, at the last waypoint in the
		-- row of its other buttons, where they stay while the end of the section follows the cursor.
		local last = realCount()
		local tail = S.points[last]
		if S.leading and tail ~= nil and tail.ex ~= nil and not S.busy then
			local r = markerRadius()
			out[SPAN .. last] = F.onBoard(tail.ex, tail.ey, tail.ez, r * 4.2, -r * 3.2)
			out[SHAPE .. last] = F.onBoard(tail.ex, tail.ey, tail.ez, r * 6.1, -r * 3.2)
		end
		if plan == nil then return out end
		-- Two buttons of SPAN_BUTTON marker radii, side by side in one level row.
		local r = markerRadius()
		local half, shift = r * SPAN_BUTTON * 0.95, r * SPAN_BUTTON * 1.05
		local leading = leadIndex() ~= nil
		for _, sl in ipairs(plan.slopes or {}) do
			local span = sl.span
			-- Not for the section that still follows the cursor. And not for a section too short on the
			-- screen for its three buttons: closer in it has them.
			if span ~= nil and S.points[span + 1] ~= nil and not S.points[span + 1].lead and sl.length >= r * BUTTON_ROOM then
				-- While the path leads to the cursor, the buttons stay where they stood before it did.
				local at = leading and S.anchors ~= nil and S.anchors[span] or sl
				local wide = 2 * shift + half
				out[SPAN .. span] = F.besidePath(at.x, at.y, at.z, at.ny, -at.nx, wide, half, r * 0.9, -2 * shift)
				out[SHAPE .. span] = F.besidePath(at.x, at.y, at.z, at.ny, -at.nx, wide, half, r * 0.9, 0)
				out[LOCK .. span] = F.besidePath(at.x, at.y, at.z, at.ny, -at.nx, wide, half, r * 0.9, 2 * shift)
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
		if p == nil or not hasSection(menu.index) then return nil end
		-- What is in force comes first: the menu opens on its button, which shows just that.
		local function first(choices, current)
			local out = { current }
			for _, name in ipairs(choices) do
				if name ~= current then out[#out + 1] = name end
			end
			return out, current
		end
		if menu.what == "kind" then return first({ "ground", "bridge", "tunnel" }, p.seg or "ground") end
		local choices = { "curve", "straight" }
		-- Following a track is only on offer where the section can.
		if p.follow or canFollow(menu.index) then choices[3] = "parallel" end
		return first(choices, p.follow and "parallel" or (p.straight and "straight" or "curve"))
	end
	-- The open menu as it stands on the screen: a list that starts on the button and runs downwards,
	-- one row for each choice with its picture and its name.
	-- { b (the board it is on), choices, current, labels, half (half a picture), row (height of a
	-- row), text (height of a digit of the writing), left, right, top, bottom (its edges on the board) }.
	-- Where the pictures of the open menu's choices are: { ["pick:bridge"] = place, ... }, their names
	-- in order, and the choice that is in force.
	local function menuControlsAt()
		local layout = F.menuLayout()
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
		local layout = F.menuLayout()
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
		local r = markerRadius()
		local out = {}
		if plan ~= nil and #plan.edges > 0 and count >= 2 then
			out.build = F.onBoard(p.ex, p.ey, p.ez, -r * 1.45, -r * 3.2)
			out.cancel = F.onBoard(p.ex, p.ey, p.ez, r * 1.45, -r * 3.2)
		end
		-- While nothing is being drawn: the button that takes drawing up again, in the same row.
		if S.lead and not S.leading and not S.busy then out.continue = F.onBoard(p.ex, p.ey, p.ez, r * 4.35, -r * 3.2) end
		-- While drawing from a waypoint with a height of its own, the next one keeps that height. The
		-- button at the end of the row puts the next one on the ground again.
		if S.leading and (p.z ~= nil or (p.startKind ~= nil and p.seg ~= nil and p.snap ~= nil)) and not S.busy then out.drop = F.onBoard(p.ex, p.ey, p.ez, r * 8.0, -r * 3.2) end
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
		F.tidyHolds()
		if #S.points > 0 then
			local tail = S.points[#S.points]
			if not tail.segTaken then tail.seg = nil end
			tail.straight, tail.follow = nil, nil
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
	-- The height the waypoint after `last` starts at: that of `last` where it has one of its own,
	-- so a bridge stays level. A path that starts on a bridge or in a tunnel and goes on as one
	-- starts level as well, at the height of the track it starts from. nil: on the ground.
	local function heightOn(last)
		if last == nil or last.drop then return nil end
		if last.z ~= nil then return last.z end
		if last.startKind ~= nil and last.seg ~= nil and last.snap ~= nil and last.side == nil then return last.snap.z end
		return nil
	end
	B.heightOn = heightOn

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
			F.noteDirection()
			p = { lead = true }
			S.points[#S.points + 1] = p
		elseif math.abs(pos.x - p.askX) <= 0.2 and math.abs(pos.y - p.askY) <= 0.2 then
			return
		end
		-- asked for under the cursor; a straight section may put it elsewhere
		p.askX, p.askY = pos.x, pos.y
		-- A dock or a place beside a track goes first, then a guide, then the line of a straight section.
		-- (On a bridge or in a tunnel it is where the line of sight meets the track, see B.seenAt.)
		local x, y, aim = B.seenAt(pos)
		local hit
		local snap, side = snapsAt(x, y, aim)
		if snap == nil and side == nil then x, y, hit = F.guideSnap(x, y) end
		p.aim = aim
		S.guideAt, S.guideHit = { x = pos.x, y = pos.y }, hit
		p.onArc = hit ~= nil and hit.kind == "arc" or nil
		p.x, p.y = F.onLine(#S.points - 1, x, y)
		p.z = nil
		local last = S.points[#S.points - 1]
		if heightOn(last) ~= nil then setHeight(p, heightOn(last), 0.25) end
		p.snap, p.side = snapsAt(p.x, p.y, p.aim)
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
		F.release(S.selected, false)
		setHeight(p, (p.z or p.rest or terrainZ(p.x, p.y)) + steps * HEIGHT_STEP, 0.25)
		bump()
		F.rehold(S.selected)
	end

	local function toGround()
		local p = selectedFree()
		if p == nil then return end
		F.release(S.selected, false)
		p.z = nil
		bump()
		F.rehold(S.selected)
	end

	-- What comes after a kind when the button of a section is clicked: ground, bridge, tunnel, ground.
	local NEXT_KIND = { ground = "bridge", bridge = "tunnel", tunnel = "ground" }

	-- Makes the section after waypoint `index` the ground (nil), a "bridge" or a "tunnel".
	local function setSpan(index, kind)
		local p = S.points[index]
		if p == nil or not hasSection(index) or S.busy then return end
		if kind == "ground" then kind = nil end
		if p.seg == kind then return end
		-- A locked section keeps its line: only the heights at its ends follow its new kind.
		F.release(index, false); F.release(index + 1, false)
		p.seg, p.segTaken = kind, nil
		S.status = nil
		bump()
		F.rehold(index); F.rehold(index + 1)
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
		if p == nil or not hasSection(index) or S.busy then return end
		F.release(index, true); F.release(index + 1, true)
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
		F.rehold(index); F.rehold(index + 1)
	end

	-- Makes the section after waypoint `index` a "curve", "straight" or "parallel" to the track beside it.
	local function setShape(index, shape)
		local p = S.points[index]
		if p == nil or not hasSection(index) or S.busy then return end
		if shape == "parallel" and not canFollow(index) then return end
		-- A locked section takes its new shape between its two waypoints; the path runs through them
		-- as the shape needs, and they hold that from then on.
		F.release(index, true); F.release(index + 1, true)
		p.straight = shape == "straight" or nil
		p.follow = shape == "parallel" or nil
		S.status = nil
		bump()
		F.rehold(index); F.rehold(index + 1)
	end

	-- Locks the section after waypoint `index`, or takes the lock off. Locked, its two waypoints keep
	-- what the path has there now (see geoPoints), and neither they nor the section can be changed.
	-- Without the lead: the section is locked as it is set, not as the path to the cursor bends it.
	local function setLock(index, on)
		local p, q = S.points[index], S.points[index + 1]
		if p == nil or q == nil or q.lead or S.busy then return false end
		if on == nil then on = not p.lock end
		if on == (p.lock == true) then return false end
		if on then
			dropLead()
			q = S.points[index + 1]
			if currentPlan() == nil or q == nil then return false end
			p.lock = true
			F.rehold(index); F.rehold(index + 1)
		else
			p.lock = nil
			for i = index, index + 1 do
				if not F.held(i) then S.points[i].hold = nil end
			end
		end
		S.status = nil
		bump()
		return true
	end

	local function cycleSpan(index)
		local p = S.points[index]
		if p ~= nil then setSpan(index, NEXT_KIND[p.seg or "ground"]) end
	end

	B.aboveGround, B.pickPoint, B.controlsAt, B.SPAN_BUTTON = aboveGround, pickPoint, controlsAt, SPAN_BUTTON
	B.spanOf, B.shapeOf, B.spanControlsAt, B.PICK = spanOf, shapeOf, spanControlsAt, PICK
	B.hasSection, B.lockOf, B.setLock = hasSection, lockOf, setLock
	B.pickOf, B.menuChoices, B.menuControlsAt, B.menuUnder = pickOf, menuChoices, menuControlsAt, menuUnder
	B.pathControlsAt, B.controlUnder, B.pickCurve, B.removePoint = pathControlsAt, controlUnder, pickCurve, removePoint
	B.clearPath, B.setHeight, B.proposeFollow, B.moveLead = clearPath, setHeight, proposeFollow, moveLead
	B.changeHeight, B.toGround, B.setSpan, B.setShape = changeHeight, toGround, setSpan, setShape
end
