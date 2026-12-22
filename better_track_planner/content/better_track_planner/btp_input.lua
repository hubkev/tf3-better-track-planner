-- Better Track Planner, the tool at work: texts at the cursor, mouse, the step of each frame, and
-- the recipe the construction menu mounts.
--
-- One of the modules of better_track_planner.script.lua, which loads them in order and hands each
-- the table B: what the modules before it share (the first lines below) and what this one adds for
-- those after it (the last lines). Plain Lua 5.1; no global variables.
return function(B)
	local RECIPE, react, builtin, constructionUi = B.RECIPE, B.react, B.builtin, B.constructionUi
	local N, F, nativeUi, warn = B.N, B.F, B.nativeUi, B.warn
	local say, tr, EV_PARAM, KEY_TRACK = B.say, B.tr, B.EV_PARAM, B.KEY_TRACK
	local KEY_UNDERGROUND, TRACK_LABELS, CAMERA_PACE, LEAD_START = B.KEY_UNDERGROUND, B.TRACK_LABELS, B.CAMERA_PACE, B.LEAD_START
	local HEIGHT_GRID, GROUND_CATCH, CLEAR_BRIDGE, PICK_ANGLE = B.HEIGHT_GRID, B.GROUND_CATCH, B.CLEAR_BRIDGE, B.PICK_ANGLE
	local CLICK_MAX_PX, BUILD_TIMEOUT, S, redraw = B.CLICK_MAX_PX, B.BUILD_TIMEOUT, B.S, B.redraw
	local bump, setStatus, vec3, cursor = B.bump, B.setStatus, B.vec3, B.cursor
	local markerRadius, mouseRay, heightOnUpright, trackTemplate = B.markerRadius, B.mouseRay, B.heightOnUpright, B.trackTemplate
	local isEnd, leadIndex, realCount, dropLead = B.isEnd, B.leadIndex, B.realCount, B.dropLead
	local sideAt, snapsAt, slopeLimit, currentPlan = B.sideAt, B.snapsAt, B.slopeLimit, B.currentPlan
	local aboveGround, pickPoint, controlsAt, spanOf = B.aboveGround, B.pickPoint, B.controlsAt, B.spanOf
	local shapeOf, spanControlsAt, pickOf, menuUnder = B.shapeOf, B.spanControlsAt, B.pickOf, B.menuUnder
	local pathControlsAt, controlUnder, pickCurve, removePoint = B.pathControlsAt, B.controlUnder, B.pickCurve, B.removePoint
	local clearPath, setHeight, proposeFollow, moveLead = B.clearPath, B.setHeight, B.proposeFollow, B.moveLead
	local toGround, setSpan, setShape, build = B.toGround, B.setSpan, B.setShape, B.build
	local refreshPreview, takeProposalData, refreshHints, faults = B.refreshPreview, B.takeProposalData, B.refreshHints, B.faults
	local cameraBasis, board, shownSpeed, heightText = B.cameraBasis, B.board, B.shownSpeed, B.heightText
	local overlay = B.overlay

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
			local length, lengthUnit = F.shownLength(plan.length)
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
				local has, unit = F.shownLength(plan.minRadius)
				lines[#lines + 1] = string.format(tr("Curve too tight: %.0f %s, this track needs %.0f %s"), has, unit, (F.shownLength(least)), unit)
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
				if S.lead and not S.leading and realCount() >= 1 then return end
				point = { x = pos.x, y = pos.y }
				-- A new waypoint after a raised or lowered one continues at that height: a bridge stays level.
				local last = S.points[#S.points]
				if last ~= nil and last.z ~= nil then setHeight(point, last.z, 0.25) end
				S.points[#S.points + 1] = point
				index = #S.points
				-- Drawing goes on from here, unless the path has just arrived at a track.
				point.snap, point.side = snapsAt(point.x, point.y)
				S.leading = S.lead and not (index >= 2 and point.snap ~= nil and point.side == nil)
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
				if S.lead and not S.leading then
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
		-- The layer covers the screen. It must let the mouse through where none of its items is, or
		-- no click reaches the path under it.
		return builtin.Component{ name = "BetterTrackPlannerUi", mouseTransparent = true, layout = builtin.FloatingLayout{ children = children } }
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
				local layer = F.undergroundLayer()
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

	B.detailText, B.Action = detailText, Action
end
