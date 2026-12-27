-- Guides, the rings on tracks, and the signs of a section.
-- Guides: lines and arcs from the last waypoint, which the end of the section being drawn snaps to.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 400, y = 12000, z = 1500 }
	check(byKey.tpp_guides ~= nil and byKey.tpp_guides.defaultIndex == 1, "guides: the switch is in the toolbar, on at first")
	exports.lead(true)
	local function leadEnd()
		local nodes = exports.plan().nodes
		return nodes[#nodes]
	end
	-- a first waypoint in the open has no direction: no guides
	click(0, 12000)
	world.cursor = { x = 200, y = 12050, z = 100 }; frame()
	check(exports.guides(200, 12050) == nil, "guides: none from a first waypoint in the open")
	click(300, 12000)
	-- straight on, and 45 and 90 degrees to both sides; arcs to both sides for three speeds
	world.cursor = { x = 600, y = 12003, z = 100 }; frame()
	local list = exports.guides(600, 12003)
	local lines, arcs, speeds = 0, 0, {}
	for _, g in ipairs(list or {}) do
		if g.kind == "line" then lines = lines + 1 else arcs = arcs + 1; speeds[g.kmh] = g.radius end
	end
	check(lines == 5 and arcs == 6 and speeds[100] ~= nil and speeds[60] ~= nil and speeds[50] ~= nil, "guides: five lines and three arcs to each side (" .. lines .. ", " .. arcs .. ")")
	check(speeds[100] > speeds[60] and speeds[60] > speeds[50] and near(speeds[60], 114.9, 1), "guides: the arcs are as wide as their speed needs (" .. tostring(speeds[60]) .. ")")
	-- close to the line straight on: the end is put on it
	local hit = exports.guideHit()
	check(hit ~= nil and hit.kind == "line" and hit.angle == 0 and near(leadEnd().y, 12000, 0.01) and near(leadEnd().x, 600, 0.01), "guides: near the line straight on, the end is on it (" .. leadEnd().y .. ")")
	-- the nearest guide is the one with the least distance: it is drawn strongest
	local nearest
	for _, g in ipairs(list) do if nearest == nil or g.off < nearest.off then nearest = g end end
	check(nearest.kind == "line" and nearest.angle == 0, "guides: the line under the cursor is the nearest")
	-- the 45 degree line
	world.cursor = { x = 500, y = 12197, z = 100 }; frame()
	hit = exports.guideHit()
	check(hit ~= nil and hit.angle == 45 and near(leadEnd().x - 300, leadEnd().y - 12000, 0.01), "guides: near the 45 degree line, the end is on it (" .. leadEnd().x .. ", " .. leadEnd().y .. ")")
	-- in the open between the guides: the end is under the cursor
	world.cursor = { x = 600, y = 12120, z = 100 }; frame()
	check(exports.guideHit() == nil and near(leadEnd().x, 600, 0.01) and near(leadEnd().y, 12120, 0.01), "guides: away from them the end is under the cursor")
	-- they are drawn, and not with the switch off
	local with = #parts(frame()).EdgeRenderable.edges
	exports.setGuides(false)
	world.cursor = { x = 600, y = 12003, z = 100 }; frame()
	check(exports.guides(600, 12003) == nil and exports.guideHit() == nil and near(leadEnd().y, 12003, 0.01), "guides: switched off, nothing snaps")
	world.cursor = { x = 600, y = 12120, z = 100 }; frame()
	local without = #parts(frame()).EdgeRenderable.edges
	check(with > without + 20, "guides: they are drawn while drawing (" .. with .. " against " .. without .. ")")
	exports.setGuides(true)
	-- the buttons of the section before stay where they are while the path to the cursor bends it
	do
		world.cursor = { x = 600, y = 12120, z = 100 }; frame()
		local before = exports.spanControls().lock1
		local bent = exports.plan().slopes[1]
		world.cursor = { x = 350, y = 12300, z = 100 }; frame()
		local after = exports.spanControls().lock1
		local now = exports.plan().slopes[1]
		check(math.abs(now.x - bent.x) + math.abs(now.y - bent.y) > 0.5, "buttons: (the path to the cursor bends the section before it)")
		check(near(before.x, after.x, 1e-6) and near(before.y, after.y, 1e-6), "buttons: those of a set section stand still while drawing")
	end
	-- an arc: 60 degrees round the left arc of 60 km/h
	local r = speeds[60]
	local ax, ay = 300 + r * math.sin(math.rad(60)), 12000 + r * (1 - math.cos(math.rad(60)))
	world.cursor = { x = ax + 1, y = ay - 1, z = 100 }; frame()
	hit = exports.guideHit()
	check(hit ~= nil and hit.kind == "arc" and hit.kmh == 60 and hit.side == 1, "guides: near an arc, the end is on it")
	local function arcSpeed()
		local plan = exports.plan()
		local slow, tight
		for _, edge in ipairs(plan.edges) do
			if edge.span == 2 then
				if slow == nil or edge.speed < slow then slow = edge.speed end
				if tight == nil or edge.radius < tight then tight = edge.radius end
			end
		end
		return slow * 3.6, tight
	end
	local kmh, tight = arcSpeed()
	check(kmh >= 59.9 and kmh < 63 and tight > r * 0.985, "guides: the path to the cursor is that arc, with its speed (" .. kmh .. " km/h, " .. tight .. " m)")
	-- set there, the section is the arc and is locked, so it keeps its radius
	mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
	check(string.find(tip(), "3 waypoints", 1, true) ~= nil and exports.lock(2) == true and exports.leading() == true, "guides: set on an arc, the section is locked, and drawing goes on")
	kmh, tight = arcSpeed()
	check(kmh >= 59.9 and tight > r * 0.985, "guides: set, it is the arc (" .. kmh .. " km/h)")
	world.cursor = { x = 700, y = 12400, z = 100 }; frame()
	click(700, 12400)
	kmh, tight = arcSpeed()
	check(kmh >= 59.9 and tight > r * 0.985, "guides: and stays it when the path goes on (" .. kmh .. " km/h)")
	-- a straight section after a straight one has its line: that one guide only
	byKey.tpp_clear.onChangeFn(1)
	click(0, 12000)
	local c = exports.spanControls()
	world.cursor = aim(c.shape1.x, c.shape1.y, c.shape1.z); frame()
	mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
	local m = exports.menuControls()
	world.cursor = aim(m["pick:straight"].x, m["pick:straight"].y, m["pick:straight"].z); frame()
	mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
	world.cursor = { x = 300, y = 12000, z = 100 }; frame()
	click(300, 12000)
	world.cursor = { x = 600, y = 12100, z = 100 }; frame()
	list = exports.guides(600, 12100)
	check(list ~= nil and #list == 1 and list[1].kind == "line" and list[1].angle == 0, "guides: a straight after a straight shows its one line (" .. (list and #list or -1) .. ")")
	exports.lead(false)
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
end

-- Rings on tracks that would lie on one another show as one; closer in, each shows.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.nodes[320] = { position = { x = 2000, y = 13000, z = 100 } }
	world.nodes[321] = { position = { x = 2030, y = 13000, z = 100 } }
	world.nodes[322] = { position = { x = 2060, y = 13000, z = 100 } }
	world.edges[290] = { roadType = 1, type = 0, node0 = 320, node1 = 321, objects = {}, tangent0 = { x = 30, y = 0, z = 0 }, tangent1 = { x = 30, y = 0, z = 0 } }
	world.edges[291] = { roadType = 1, type = 0, node0 = 321, node1 = 322, objects = {}, tangent0 = { x = 30, y = 0, z = 0 }, tangent1 = { x = 30, y = 0, z = 0 } }
	local function rings()
		elapse(0.15)
		frame(); frame()
		local n = 0
		for _, h in ipairs((exports.hints())) do
			if h.y == 13000 then n = n + 1 end
		end
		return n
	end
	world.eye = { x = 2030, y = 12900, z = 400 }
	world.cursor = { x = 2034, y = 13010, z = 100 }
	check(rings() == 3, "rings: close in, each node of the track has its ring")
	local camera = api.gui.camera
	local height = camera.getHeightAboveTerrain
	camera.getHeightAboveTerrain = function() return 2000 end
	world.cursor = { x = 2035, y = 13010, z = 100 }
	local far = rings()
	camera.getHeightAboveTerrain = height
	local first = (exports.hints())[1]
	check(far == 1 and first.x == 2030, "rings: from far away those that would lie on one another are one, the one nearest to the cursor (" .. far .. ")")
	-- with more nodes in reach than rings are drawn, the nearest ones have theirs
	camera.getHeightAboveTerrain = function() return 300 end
	for k = 1, 60 do
		world.nodes[2000 + k] = { position = { x = 2100 - k, y = 13070, z = 100 } }
		world.nodes[3000 + k] = { position = { x = 2100 - k, y = 13071, z = 100 } }
		world.edges[2000 + k] = { roadType = 1, type = 0, node0 = 2000 + k, node1 = 3000 + k, objects = {}, tangent0 = { x = 0, y = 1, z = 0 }, tangent1 = { x = 0, y = 1, z = 0 } }
	end
	world.cursor = { x = 2030, y = 13004, z = 100 }
	rings()
	local nearestShown = false
	for _, h in ipairs((exports.hints())) do
		if h.x == 2030 and h.y == 13000 then nearestShown = true end
	end
	check(nearestShown, "rings: with very many nodes in reach, the one at the cursor still has its ring")
	camera.getHeightAboveTerrain = height
	for k = 1, 60 do world.nodes[2000 + k], world.nodes[3000 + k], world.edges[2000 + k] = nil, nil, nil end
	world.edges[290], world.edges[291], world.nodes[320], world.nodes[321], world.nodes[322] = nil, nil, nil, nil, nil
	world.eye = eye
	byKey.tpp_clear.onChangeFn(1)
end

-- The signs of a section: one from far away, and closer in the stretches that differ in speed as well.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 300, y = 13800, z = 1500 }
	click(0, 14000); click(300, 14000); click(420, 14150); click(420, 14500)
	world.cursor = nil
	local camera = api.gui.camera
	local height = camera.getHeightAboveTerrain
	camera.getHeightAboveTerrain = function() return 2000 end
	elapse(0.1)
	local far = #parts(frame()).EdgeRenderable.edges
	camera.getHeightAboveTerrain = function() return 200 end
	elapse(0.1)
	frame()
	local close = #parts(frame()).EdgeRenderable.edges
	camera.getHeightAboveTerrain = height
	check(close > far + 30, "signs: closer in, a section shows the speeds of its stretches too (" .. close .. " against " .. far .. ")")
	world.eye = eye
	byKey.tpp_clear.onChangeFn(1)
end
