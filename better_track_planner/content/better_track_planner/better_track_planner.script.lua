-- Better Track Planner: plan a track with waypoints, see it and its slope, build it in one step.
--
-- Wiring: better_track_planner.res.lua -> getDefinition below -> ACTION_CUSTOM with the recipe
-- TrackPathPlannerAction. The construction menu mounts the recipe while the entry is shown, and the
-- recipe hands the world layer (mouse, preview, tooltip) to param.setActionFn.
-- getDefinition may run in another Lua state than the recipe, so the toolbar reaches the recipe
-- through api.gui.fireReactEvent -> react.onEvent, and through getCurrentParams() on activation.
--
-- The path lives in the state that the modules share, not in a recipe instance: the menu can mount
-- several instances of the recipe, and all of them work on the same path.
--
-- This file is the entry: it loads the modules and holds the toolbar. The work is in
--   btp_core.lua   log, settings, shared state, what is read from the game
--   btp_path.lua   the path: snapping, sections, crossings, the plan
--   btp_edit.lua   working on the path: places of buttons, picking, changes
--   btp_build.lua  the proposal to the game: build, preview, what the game refuses
--   btp_guides.lua the lines and arcs that the end of a section snaps to while drawing
--   btp_draw.lua   the drawing over the world
--   btp_input.lua  texts, mouse, the step of each frame, the recipe
--   tp_geometry.lua, tp_glyphs.lua   curves and heights (no game API), and the generated font
--
-- Plain Lua 5.1 syntax. The file creates no global variable besides data().
-- The game calls data() after it ran the file. The file also returns the same table, for a loader
-- that takes the result of the file instead.
local exports = nil

local function make()
	local MODULES = "better_track_planner::/better_track_planner/btp_"
	-- What the modules share. Each takes from it what those before it put there, and adds its own.
	local B = {}
	for _, name in ipairs({ "core", "path", "guides", "edit", "build", "draw", "input" }) do
		ug_require(MODULES .. name .. ".lua")(B)
	end
	local MOD, constructionUi, menuCategoryUtil = B.MOD, B.constructionUi, B.menuCategoryUtil
	local F, warn, tr, EV_PARAM = B.F, B.warn, B.tr, B.EV_PARAM
	local KEY_TRACK, KEY_CATENARY, KEY_SLOPE, KEY_BRIDGE = B.KEY_TRACK, B.KEY_CATENARY, B.KEY_SLOPE, B.KEY_BRIDGE
	local KEY_TUNNEL, KEY_UNDERGROUND, SLOPES = B.KEY_TUNNEL, B.KEY_UNDERGROUND, B.SLOPES
	local SLOPE_DEFAULT, S, structureObjects, leadIndex = B.SLOPE_DEFAULT, B.S, B.structureObjects, B.leadIndex
	local dropLead, controlsAt, spanControlsAt, menuControlsAt = B.dropLead, B.controlsAt, B.spanControlsAt, B.menuControlsAt
	local pathControlsAt, removePoint, clearPath, changeHeight = B.pathControlsAt, B.removePoint, B.clearPath, B.changeHeight
	local toGround, build, faults, detailText = B.toGround, B.build, B.faults, B.detailText
	local Action, imperial = B.Action, B.imperial

	-- ---------------------------------------------------------------- toolbar

	local function fire(event, payload)
		pcall(function() api.gui.fireReactEvent(event, payload or {}) end)
	end

	local function enabled()
		return "Enabled"
	end

	-- What the game shows of the world while the tool is open, as in its own track tool: contour lines
	-- on the ground, always, and with the underground view the pale, see-through ground. One layer
	-- for each of the two cases, made once; nil when the game does not offer it.
	local layers = {}
	F.undergroundLayer = function(underground)
		local key = underground and "under" or "plain"
		if layers[key] == nil then
			local ok, config = pcall(function()
				local c = api.type.LayerConfig.new()
				if underground then c.undergroundMode = true end
				return c
			end)
			if not ok then
				warn("layer failed: " .. tostring(config))
				layers[key] = false
				return nil
			end
			local colors
			pcall(function() colors = api.gui.genericRep.get(api.gui.genericRep.find("::/gui/layers/layer_colors.gres")).data end)
			-- The pale ground of the game's own tools; without it the view still works.
			if underground then pcall(function() constructionUi.makeWhiteScreen(config, colors) end) end
			-- The game's own contour lines: its levels, colours and widths, in metres or in feet as the
			-- game is set.
			local okLines, why = pcall(function()
				local list = imperial() and colors.Terrain.ContoursImperial or colors.Terrain.Contours
				local lines = {}
				for k = 1, #list do
					local from = list[k]
					local line = api.type.LayerConfig.TerrainContours.Contour.new()
					local col = from.color
					if not pcall(function() line.color = col end) then
						line.color = api.type.Vec4f.new(col[1] or col.x or col.r, col[2] or col.y or col.g, col[3] or col.z or col.b, col[4] or col.w or col.a or 1)
					end
					line.level, line.thickness, line.fadeDistance = from.level, from.thickness, from.fadeDistance
					lines[#lines + 1] = line
				end
				local contours = api.type.LayerConfig.TerrainContours.new()
				contours.contours = lines
				config.contours = contours
			end)
			if not okLines then warn("contour lines failed: " .. tostring(why)) end
			layers[key] = config
		end
		return layers[key] or nil
	end

	local function choice(group, key, name, tooltip, values, default, uiType)
		return {
			group = group,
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
	-- The track type is chosen the same way, in the same row: `objectsFn` gives its list.
	local function structure(key, rep, kind, tooltip, objectsFn)
		return {
			group = "resources",
			key = key,
			tooltip = tooltip,
			defaultIndex = objectsFn ~= nil and 1 or 2,
			yearFrom = 0,
			yearTo = 0,
			location = api.type.enum.ScriptParamLocation.Toolbar,
			hideLabel = true,
			getFilterObjectsFn = objectsFn or function()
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
		local slopeLabels = {}
		for i, v in ipairs(SLOPES) do slopeLabels[i] = string.format("%.1f %%", v / 100) end
		-- Every switch reads "Yes | No", 1 = on, as in the game's own tools.
		local yesNo = { tr("Yes"), tr("No") }
		-- The track: whether it carries catenary.
		local TRACK, VIEW = "tpp_group_track", KEY_UNDERGROUND
		local params = {
			choice(TRACK, KEY_CATENARY, tr("Catenary"), tr("Build the track with catenary, where the year offers it."),
				yesNo, 2, types.Button),
		}

		-- What the tool shows: the slope marking, the guides, and the game's own underground view.
		local slope = choice(VIEW, KEY_SLOPE, tr("Slope limit"),
			tr("The slope marking is green up to three quarters of this slope, yellow up to it, and red above it. It does not stop the build."),
			slopeLabels, SLOPE_DEFAULT, types.Slider)
		slope.numbers = SLOPES
		params[#params + 1] = slope
		params[#params + 1] = choice(VIEW, B.KEY_GUIDES, tr("Guides"),
			tr("While drawing: lines and arcs from the last waypoint that the next one snaps to. The arcs carry the speed their curve allows."),
			yesNo, 1, types.Button)
		local underground = choice(VIEW, KEY_UNDERGROUND, tr("Underground"), tr("Underground view: the ground turns see-through and tunnels show."),
			yesNo, 2, types.Button)
		underground.stepValueFn = function(value) return (value % 2) + 1 end
		pcall(function() underground.displayMode = api.type.enum.ScriptParamDisplayMode.Horizontal end)
		params[#params + 1] = underground

		-- What is built, in one row of the game's own pictures: the track type, and the bridge and the
		-- tunnel that are used when needed.
		params[#params + 1] = structure(KEY_TRACK, nil, nil, tr("The track type that is built."), function()
			local objects, first = B.trackObjects()
			return objects, first
		end)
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
			-- contour lines while the tool is open, as the game's own track tool has them
			terrainContours = true,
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
		levelCrossings = function(on) S.levelCrossings = on end,
		closeMenu = function() S.menu = nil end,
		lead = function(on)
			S.lead = on
			if not on then
				S.leading = false
				dropLead()
			end
		end,
		leading = function() return S.leading == true, leadIndex() end,
		pointControls = function() return controlsAt() end,
		pathControls = function() return pathControlsAt() end,
		-- Not for the game: how many pairs of buttons lie on one another on the screen.
		buttonsMeeting = function()
			local boxes = {}
			local function add(places, size)
				for _, place in pairs(places) do
					local half = B.signRadius() * (place.s or 1) * size * 0.95
					boxes[#boxes + 1] = F.boxAt(place.x, place.y, place.z, -half, -half, half, half)
				end
			end
			add(controlsAt() or {}, 1)
			local path = pathControlsAt() or {}
			add({ build = path.build, cancel = path.cancel, continue = path.continue }, 1.2)
			add({ drop = path.drop }, B.SPAN_BUTTON)
			local ok, spans = pcall(spanControlsAt)
			add(ok and spans or {}, B.SPAN_BUTTON)
			local meeting = 0
			for i = 1, #boxes do
				for j = i + 1, #boxes do
					if F.boxesMeet(boxes[i], boxes[j]) then meeting = meeting + 1 end
				end
			end
			return meeting, #boxes
		end,
		hints = function() return S.hints, S.hover end,
		faults = function() return faults() end,
		draws = function() return S.draw end,
		section = function(index)
			local p = S.points[index]
			if p == nil then return nil end
			return p.seg or "ground", p.follow and "parallel" or (p.straight and "straight" or "curve")
		end,
		-- Not for the game: locks the section after a waypoint (or takes the lock off), and whether it is locked.
		lock = function(index, on)
			if on ~= nil then B.setLock(index, on) end
			return S.points[index] ~= nil and S.points[index].lock == true
		end,
		-- Not for the game: the waypoints of the path as they are kept.
		points = function() return S.points end,
		-- Not for the game: the kind of the section after a waypoint is chosen.
		setSpan = function(index, kind) B.setSpan(index, kind) end,
		-- Not for the game: the guides for a cursor, and the guide the path to the cursor is on.
		guides = function(x, y) return F.guides(x, y) end,
		guideHit = function() return S.guideHit end,
		setGuides = function(on) S.params[B.KEY_GUIDES] = on and 1 or 2 end,
		setShape = function(index, shape) B.setShape(index, shape) end,
		-- Not for the game: the choices of the open menu, from the top.
		menuOrder = function() return (B.menuChoices()) end,
		-- Not for the game: how long the mod's work takes.
		perf = function() return S.perf end,
		-- Not for the game: with false, a path that follows the mouse is planned anew in every frame.
		pace = function(on) S.unpaced = not on end,
		-- Not for the game: the path as it is planned.
		plan = function() return B.currentPlan() end,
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
