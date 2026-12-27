-- Better Track Planner, the tool at work: texts at the cursor, mouse, the step of each frame, and
-- the recipe the construction menu mounts.
--
-- One of the modules of better_track_planner.script.lua, which loads them in order and hands each
-- the table B: what the modules before it share (the first lines below) and what this one adds for
-- those after it (the last lines). Plain Lua 5.1; no global variables.
return function(B)
	local RECIPE, react, builtin, constructionUi = B.RECIPE, B.react, B.builtin, B.constructionUi
	local F, warn = B.F, B.warn
	local say, tr, EV_PARAM, KEY_TRACK = B.say, B.tr, B.EV_PARAM, B.KEY_TRACK
	local KEY_UNDERGROUND, CAMERA_PACE, LEAD_START = B.KEY_UNDERGROUND, B.CAMERA_PACE, B.LEAD_START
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
	local hasSection, lockOf, setLock = B.hasSection, B.lockOf, B.setLock
	local debugOn, say = B.debugOn, B.say
	local PACE_REST = 2       -- after planning and drawing a path that follows the mouse, the mod rests this many times as long
	local PACE_MOST = 0.25    -- but no longer than this, seconds
	local PACE_FREE = 0.012   -- and not at all if the rest would be shorter than this: less than a frame
	local PERF_EVERY = 3      -- seconds between two lines of the log on how long things take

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
			local spans = spanControlsAt() or {}
			if S.menu ~= nil then
				-- The card of the section whose menu is open is not drawn: its buttons are not there to be taken.
				local shown = {}
				for name, place in pairs(spans) do
					if (spanOf(name) or shapeOf(name) or lockOf(name)) ~= S.menu.index then shown[name] = place end
				end
				spans = shown
			end
			local span, spanAngle = controlUnder(spans, ray, PICK_ANGLE * 0.6, B.signRadius())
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
			if S.leading and spanOf(control) == realCount() then return tr("Click: choose ground, bridge or tunnel for the section you draw next.") end
			return tr("Click: choose ground, bridge or tunnel for this section.")
		elseif shapeOf(control) ~= nil then
			if S.leading and shapeOf(control) == realCount() then return tr("Click: choose the shape of the section you draw next.") end
			return tr("Click: choose the shape of this section.")
		elseif lockOf(control) ~= nil then
			if S.points[lockOf(control)].lock then return tr("Click: take the lock off this section.") end
			return tr("Click: lock this section. It stays as it is unless you change it itself.")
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
		elseif control == "drop" then
			local tail = S.points[realCount()]
			if tail ~= nil and tail.drop then return tr("Click: the next waypoint keeps the height of this one again.") end
			return tr("Click: put the next waypoint on the ground, so the path comes down again.")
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
			local okType, _, template, used, asked = pcall(trackTemplate)
			if okType and not asked then
				lines[#lines + 1] = string.format(tr("Built as %s: the chosen track type is not available."), tostring(used.name))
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
			-- The section drawn next starts as the last one that is set.
			local tail, before = S.points[#S.points], S.points[#S.points - 1]
			if tail ~= nil and before ~= nil then
				tail.seg, tail.straight = (not before.segTaken) and before.seg or nil, before.straight
			end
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
		if control == "drop" then
			local tail = S.points[#S.points]
			if tail ~= nil then tail.drop = not tail.drop or nil end
			bump()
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
		if lockOf(control) ~= nil then
			S.menu = nil
			setLock(lockOf(control))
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
			local point, onGuide
			if on ~= nil and on.after < #S.points then
				-- A waypoint put on the curve keeps the curve's height there, unless both neighbours are on the ground.
				local a, b = S.points[on.after], S.points[on.after + 1]
				-- Put into a locked section, it makes two locked sections of it.
				point = { x = on.x, y = on.y, seg = a.seg, segTaken = a.segTaken, straight = a.straight, follow = a.follow, lock = a.lock }
				if on.z ~= nil and (a.z ~= nil or b.z ~= nil) then setHeight(point, on.z, GROUND_CATCH) end
				table.insert(S.points, on.after + 1, point)
				index = on.after + 1
			else
				-- While nothing is being drawn, a click in the open sets nothing: drawing is taken up
				-- with its button at the last waypoint.
				if S.lead and not S.leading and realCount() >= 1 then return end
				-- On a bridge or in a tunnel the waypoint is put where the line of sight meets the
				-- track, not on the ground behind it (B.seenAt).
				local sx, sy, aim = B.seenAt(pos)
				point = { x = sx, y = sy, aim = aim }
				-- A dock or a place beside a track goes first, then a guide.
				local dock, beside = snapsAt(sx, sy, aim)
				if S.leading and dock == nil and beside == nil then
					F.noteDirection()
					point.x, point.y, onGuide = F.guideSnap(pos.x, pos.y)
				end
				-- On an arc: the path leaves the last waypoint the way it arrived there, and stays so.
				if onGuide ~= nil and onGuide.kind == "arc" then
					local tail = S.points[#S.points]
					local plan = currentPlan()
					for _, node in ipairs(plan and plan.nodes or {}) do
						if node.waypoint == #S.points and tail.hold == nil then
							tail.hold = { z = node.z, dx = onGuide.dx0, dy = onGuide.dy0, slope = node.slope }
						end
					end
				end
				-- The end of a straight section from a waypoint that has its direction lies on its line.
				point.x, point.y = F.onLine(#S.points, point.x, point.y)
				-- A new waypoint after a raised or lowered one continues at that height: a bridge stays level.
				local last = S.points[#S.points]
				if B.heightOn(last) ~= nil then setHeight(point, B.heightOn(last), 0.25) end
				if last ~= nil then last.drop = nil end
				S.points[#S.points + 1] = point
				index = #S.points
				-- Drawing goes on from here, unless the path has just arrived at a track.
				point.snap, point.side = snapsAt(point.x, point.y, point.aim)
				S.leading = S.lead and not (index >= 2 and point.snap ~= nil and point.side == nil)
				-- The section drawn next starts as the one just set: what was chosen last stays chosen.
				-- (A kind that was only taken from the track at the start is not a choice.)
				if S.leading and last ~= nil then
					point.seg, point.straight = (not last.segTaken) and last.seg or nil, last.straight
				end
				-- A path that starts on a bridge or in a tunnel goes on as one: its first section is
				-- what the track is that it starts from, until something else is chosen for it.
				if index == 1 and point.snap ~= nil then
					point.seg = B.kindOfDock(point.snap)
					point.segTaken = point.seg ~= nil or nil
					-- (kept: while the section stays a bridge or a tunnel, the next waypoint starts
					-- at the height of the track, see B.heightOn)
					point.startKind = point.seg
				end
				proposeFollow(index - 1)
			end
			-- Docks are found once, where the waypoint is put, so zooming does not undo them. A waypoint
			-- put into a section that follows a track is beside that track as well.
			point.snap, point.side = snapsAt(point.x, point.y, point.aim)
			if point.follow then point.snap, point.side = nil, sideAt(point.x, point.y, true, point.aim or B.terrainZ(point.x, point.y)) end
			if point.side ~= nil then point.z = nil end
			-- (A waypoint on a bridge or in a tunnel is not where the cursor is on the ground: in
			-- the hand it goes where the cursor points, with nothing between.)
			S.drag = { mode = "move", ox = point.aim == nil and point.x - pos.x or 0, oy = point.aim == nil and point.y - pos.y or 0 }
			-- Put into a locked section, it holds the path as it is when the mouse lets it go.
			if F.held(index) then S.drag.rehold = index end
			-- A section set on an arc keeps its radius: it is locked as it is set.
			if onGuide ~= nil and onGuide.kind == "arc" then
				S.selected = index
				bump()
				setLock(index - 1, true)
				S.drag = nil
				redraw()
				return
			end
		end
		S.selected, S.dragging = index, true
		bump()
	end

	-- The tool is closed over the game's tool stack, which is emptied: the game puts its own tool
	-- up again, as it does on Esc. (What the game hands the tool as "abort" closes nothing, and
	-- neither does taking the tool on top off the stack: tried in the game, revisions 66 to 68.)
	local function closeTool()
		local ok, err = pcall(function() S.gameCtx.toolStack:get():getApi().clear() end)
		if not ok then warn("the tool could not be closed: " .. tostring(err)) end
		return ok
	end
	B.closeTool = closeTool

	-- A right click in the open steps back, as in the game's own track tool: the first ends what is
	-- in hand (an open menu closes; else the section that follows the cursor is let go, the path
	-- stays as it is set), the next closes the tool. The path is kept for when the tool is opened
	-- again. Returns what it did: "menu", "drawing" or "closed".
	local function stepBack()
		if S.menu ~= nil then
			S.menu = nil
			redraw()
			return "menu"
		end
		if S.leading then
			S.leading = false
			dropLead()
			-- what was chosen for a section that is not drawn after all goes with it
			local tail = S.points[#S.points]
			if tail ~= nil then
				-- (what the first section took from the track it starts from stays)
				if not tail.segTaken then tail.seg = nil end
				tail.straight, tail.follow, tail.drop = nil, nil, nil
			end
			bump()
			return "drawing"
		end
		closeTool()
		return "closed"
	end
	B.stepBack = stepBack

	local moveDragged   -- defined with the step, below
	local function onMouse(e)
		local T = api.gui.mouse.Event.Type
		if e.type == T.Moved or e.type == T.Wheel then return false end
		if e.button == 0 then
			if e.type == T.Pressed then
				local pos = cursor()
				if pos ~= nil then press(pos, e) end
				S.perf.drawnAt = nil
				return true
			elseif e.type == T.Released then
				-- A waypoint at a locked section that was moved holds the path as it now is.
				-- Where the mouse lets go is where the waypoint is, also when the last move was held back.
				pcall(moveDragged)
				local moved = S.drag ~= nil and S.drag.rehold or nil
				S.dragging, S.drag = false, nil
				bump()
				if moved ~= nil then F.rehold(moved) end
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
				-- Released and Clicked may both come for one click: it counts once.
				if moved <= CLICK_MAX_PX and os.clock() - S.lastRemove > 0.05 then
					-- On a waypoint (with no menu open): it is taken out. Anywhere else the click steps
					-- back: it closes an open menu, else stops drawing, else closes the tool.
					local pos = cursor()
					local index = S.menu == nil and #S.points > 0 and pos ~= nil and pickPoint(pos) or nil
					if index ~= nil then
						if removePoint(index) then
							S.lastRemove = os.clock()
							return true
						end
					else
						stepBack()
						S.lastRemove = os.clock()
					end
				end
				-- A right click is this tool's, whatever it did. A drag with the right button stays
				-- the game's.
				if moved <= CLICK_MAX_PX then return true end
			end
		end
		return false
	end

	-- The waypoint in the hand goes where the cursor is.
	moveDragged = function()
		local p, drag = S.points[S.selected], S.drag
		local pos = cursor()
		if p == nil or drag == nil or drag.mode ~= "move" or pos == nil then return end
		local x, y = pos.x + drag.ox, pos.y + drag.oy
		-- Pointed at a track on a bridge or in a tunnel, it goes there.
		local sx, sy, aim = B.seenAt(pos)
		if aim ~= nil then x, y = sx, sy end
		if math.abs(x - p.x) > 0.2 or math.abs(y - p.y) > 0.2 then
			-- At a locked section the waypoint lets go of the path while it is dragged: the
			-- sections at it follow, the rest of the path stays.
			if drag.rehold == nil then
				F.release(S.selected, true)
				drag.rehold = S.selected
			end
			p.x, p.y, p.aim = x, y, aim
			p.snap, p.side = snapsAt(x, y, aim)
			if p.side ~= nil then p.z = nil end
			bump()
		end
	end

	-- A path that follows the mouse is planned and drawn anew with every move. On a long path that
	-- takes long enough to be felt, so it then happens less often: after each time the mod rests for
	-- twice as long as planning and drawing took, a quarter of a second at most. A short path is done
	-- in less than a frame and follows every frame. True when it is time again.
	local function paced(what)
		local p = S.perf
		local own = (p.last.plan or 0) + (p.last.drawing or 0)
		if S.unpaced then return true end
		local rest = math.min(PACE_MOST, own * PACE_REST)
		local now = os.clock()
		p.pacedAt = p.pacedAt or {}
		if rest > PACE_FREE and now - (p.pacedAt[what] or 0) < own + rest then
			p.held = (p.held or 0) + 1
			return false
		end
		p.pacedAt[what] = now
		return true
	end

	-- The same for the drawing: every change asks for it (the cursor on another button, a ring that
	-- comes or goes), and each time all lines go to the game anew. A drawing that takes long is made
	-- less often; a click is always drawn at once.
	local function drawDue()
		if S.unpaced then return true end
		local p = S.perf
		local took = p.last.drawing or 0
		local rest = math.min(PACE_MOST, took * PACE_REST)
		local now = os.clock()
		if rest > PACE_FREE and p.drawnAt ~= nil and now - p.drawnAt < took + rest then return false end
		p.drawnAt = now
		return true
	end

	-- Once every few seconds, with the debug log on: how long the mod's own work takes and how the
	-- frames run, to tell the mod's share of a stutter from the game's.
	local function perfLog(now)
		local p = S.perf
		if p.logAt == nil then p.logAt = now end
		if now - p.logAt < PERF_EVERY then return end
		local span = now - p.logAt
		p.logAt = now
		if debugOn() and #S.points > 0 and p.frames > 0 then
			local names = {}
			for name in pairs(p.sum) do names[#names + 1] = name end
			table.sort(names)
			local parts = {}
			for k, name in ipairs(names) do
				parts[k] = string.format("%s %.1f ms x%d", name, p.sum[name] / p.count[name] * 1000, p.count[name])
			end
			local plan = S.plan
			local own = (p.sum.plan or 0) + (p.sum.proposal or 0) + (p.sum.drawing or 0) + (p.sum.check or 0)
			say(string.format(
				"perf: %d waypoints, %d track pieces, %d lines drawn (%d made, %d taken again) | frames %.1f ms, worst %.0f ms | %s | mod %.0f%% of the time | game after a preview +%.0f ms, previews %.2f s apart | held back %d",
				realCount(), plan and #plan.edges or 0, p.lines or 0, p.made or 0, p.taken or 0, p.gaps / p.frames * 1000, p.worst * 1000,
				table.concat(parts, " | "), own / span * 100,
				(p.previewCost or 0) * 1000, B.previewPace(), p.held or 0))
		end
		p.made, p.taken = 0, 0
		p.sum, p.count, p.frames, p.gaps, p.worst, p.held = {}, {}, 0, 0, 0, 0
	end

	local function step()
		-- The time between two frames, and what the game adds to it in the frames after a preview.
		do
			local p, now = S.perf, os.clock()
			if p.stepAt ~= nil then
				local gap = now - p.stepAt
				p.frames, p.gaps = p.frames + 1, p.gaps + gap
				if gap > p.worst then p.worst = gap end
				if (p.previewSent or 0) > 0 then
					p.previewSent = p.previewSent - 1
					p.previewGap = math.max(p.previewGap or 0, gap)
					if p.previewSent == 0 then
						p.previewCost = math.max(0, p.previewGap - (p.usual or 0))
						p.previewGap = nil
					end
				else
					p.usual = p.usual and (p.usual * 0.9 + gap * 0.1) or gap
				end
			end
			p.stepAt = now
			perfLog(now)
		end
		if S.busy and os.clock() - S.busySince > BUILD_TIMEOUT then
			S.busy = false
			setStatus(tr("Not built: the game gave no answer."))
		end
		-- The signs and buttons face the camera and keep their size on the screen: when the camera has
		-- turned, moved or zoomed, they are drawn again, at most CAMERA_PACE apart.
		do
			local now = os.clock()
			if S.unpaced or now - (S.camAt or 0) >= CAMERA_PACE then
				local cam = B.liveCamera()
				local seen = S.camSeen
				if cam == nil then
					S.camSeen = nil
				else
					local size, sign = markerRadius(true), B.signRadius(true)
					local moved = seen == nil
						or cam.fx * seen.fx + cam.fy * seen.fy < 0.9994
						or math.abs(cam.sin - seen.sin) > 0.02
						or math.abs(size - seen.size) > seen.size * 0.03
						or math.abs(sign - (seen.sign or sign)) > sign * 0.03
						or math.abs(cam.ex - seen.ex) + math.abs(cam.ey - seen.ey) > math.max(5, cam.ez * 0.05)
					if moved then
						cam.size, cam.sign = size, sign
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
					-- At a locked section the waypoint lets its height go while it is dragged.
					if drag.rehold == nil then
						F.release(S.selected, false)
						drag.rehold = S.selected
					end
					if setHeight(p, z, GROUND_CATCH) then bump() end
				end
			elseif p ~= nil and paced("drag") then
				moveDragged()
			end
		end
		-- The button under the cursor lights up and explains itself.
		-- When the mouse last moved on the ground: what takes the game long waits for it to rest.
		do
			local pos = cursor()
			local last = S.cursorLast
			if pos ~= nil and (last == nil or math.abs(pos.x - last.x) + math.abs(pos.y - last.y) > 0.3) then
				S.cursorLast, S.movedAt = pos, os.clock()
			end
		end
		F.settleCheck()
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
			elseif over == nil and onPoint == nil and S.menu == nil and paced("lead") then
				moveLead(at)
			end
		elseif leadIndex() ~= nil and (S.busy or not S.leading) then
			dropLead()
		end
		-- An open menu whose section is gone closes.
		if S.menu ~= nil and not hasSection(S.menu.index) then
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

	local Action = react.RegisterRecipe(RECIPE, function(param)
		-- All hooks first, in a fixed order. The isActive gate comes after them.
		local drawState = react.useState(S.draw)
		local refParam = react.useRef(param)
		local refWasActive = react.useRef(false)
		refParam:set(param)

		react.onEvent(EV_PARAM, function(_name, payload)
			if type(payload) ~= "table" or payload.key == nil then return end
			S.params[payload.key] = payload.value
			B.forgetWorld()
			bump()
		end)
		react.onStep(function()
			local prm = refParam:get()
			local active = prm.isActive == true
			-- Opened: it was not active before, or it was taken down and is up again.
			if active and (not refWasActive:get() or S.reopened) then
				S.reopened = false
				-- The toolbar fires no event for the values it starts with.
				pcall(function()
					for key, value in pairs(prm.getCurrentParams() or {}) do S.params[key] = value end
				end)
				B.forgetWorld()
				-- What the path held on to may be gone, and with it what the preview was made of.
				local ok, changed = pcall(B.revalidate)
				if not ok then warn("looking at the path again failed: " .. tostring(changed)) end
				if ok and changed then say("the path: something it held on to is gone") end
				S.preview, S.info = nil, nil
				S.session = (S.session or 0) + 1
				S.shown = S.session
				bump()
			end
			if not active and refWasActive:get() then
				S.preview, S.info = nil, nil
				S.session = (S.session or 0) + 1
			end
			refWasActive:set(active)
			if active then
				local ok, err = pcall(step)
				if not ok then warn("step failed: " .. tostring(err)) end
			end
			if drawState:old() ~= S.draw and drawDue() then drawState:set(S.draw) end
		end)

		local actionFn = function()
			local _ = drawState:old()   -- draw again after every change
			react.onMount(function() S.layerUp = true end)
			react.onUnmount(function()
				S.layerUp = false
				S.dragging, S.drag = false, nil
				-- The preview and what it found in the way name tracks and streets as they were. They
				-- are not shown to the game again: what they name may be gone when the tool is opened
				-- next, and the game comes down over a thing that is gone.
				S.preview, S.info = nil, nil
				S.session = (S.session or 0) + 1
				S.reopened = true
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
			-- Contour lines on the ground, and with the underground view, as in the game's own track
			-- tool, the ground pale and see-through so that tunnels show.
			do
				local layer = F.undergroundLayer(S.params[KEY_UNDERGROUND] == 1)
				if layer ~= nil then children[#children + 1] = builtin.LayerConfig{ config = layer } end
			end
			local inTheWay = {}
			-- Only a preview made since the tool was last opened is shown (see onUnmount).
			local preview = S.preview
			if preview ~= nil and (preview.session ~= S.session or S.shown ~= S.session) then preview = nil end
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
			local began = os.clock()
			local okBag, bag = pcall(overlay)
			B.perfDone("drawing", began)
			if okBag and type(bag) == "table" then S.perf.lines = #bag end
			if not okBag then
				warn("lines failed: " .. tostring(bag))
				bag = {}
			end
			-- Only one EdgeRenderable per recipe: the engine asserts on more.
			if #bag > 0 then
				children[#children + 1] = builtin.EdgeRenderable{ edges = bag, ignoreDepth = true }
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
				-- Esc closes the tool. The game does that itself, without asking the tool, until a
				-- control of the toolbar was used: from then on it hands Esc to the tool, here.
				onBack = function() closeTool() end,
				children = children,
			}
		end

		S.gameCtx = param.gameCtx
		if not param.isActive then return nil end
		param.setActionFn(actionFn, RECIPE)
		return nil
	end)

	B.detailText, B.Action = detailText, Action
end
