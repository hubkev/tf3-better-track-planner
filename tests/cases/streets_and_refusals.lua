-- Streets laid again in parts, and what the game refuses.
-- A street laid again in parts: the build's settings, and what counts when the game's preview and the
-- game's check of the build disagree.
do
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[140] = { position = { x = 300, y = 9900, z = 100 } }
	world.nodes[141] = { position = { x = 300, y = 10100, z = 100 } }
	world.edges[97] = { roadType = 0, type = 0, town = true, node0 = 140, node1 = 141, objects = {}, tangent0 = { x = 0, y = 200, z = 0 }, tangent1 = { x = 0, y = 200, z = 0 } }
	local eye = world.eye
	world.eye = { x = 300, y = 9500, z = 700 }
	-- The build lets the game tidy the street graph where a street is laid again in parts: without
	-- it the game refuses flat crossings near the end of the street.
	click(100, 9800); click(500, 10200)
	byKey.tpp_build.onChangeFn(1)
	check(world.sent[#world.sent].cmd.context.cleanupStreetGraph == true, "crossing: the build asks the game to tidy the street graph")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- The game's preview knows nothing of that and may refuse; the path as it will be built is then
	-- put to the game's check, and that verdict counts.
	world.cursor = { x = 300, y = 9700, z = 100 }
	frame()
	local seen
	world.verdict = function(_, context)
		seen = context
		return { costs = 77, errorState = { messages = {} }, collisionInfo = { collisionEntities = {} } }
	end
	parts(frame()).ProposalViewer.onCreateProposalData({ costs = 1, errorState = { messages = { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } })
	frame()
	check(seen ~= nil and seen.cleanupStreetGraph == true and string.find(hint(), "Cannot be built", 1, true) == nil and #exports.faults() == 0,
		"crossing: refused by the preview but accepted as it will be built: not shown as a fault (" .. hint() .. ")")
	-- from here on this game refuses it either way
	world.verdict = function() return { costs = 1, errorState = { messages = { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } } end
	byKey.tpp_clear.onChangeFn(1)
	-- refused either way and nothing in the way: the crossing is marked, and no reason is made up
	byKey.tpp_clear.onChangeFn(1)
	click(100, 9800); click(500, 10200)
	frame()
	local view = parts(frame()).ProposalViewer
	view.onCreateProposalData({ costs = 1, errorState = { messages = { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } })
	frame()
	local list
	list = exports.faults()
	check(#list == 1 and string.find(list[1].text, "gives no reason", 1, true) ~= nil, "crossing with room: the refusal is passed on as it is (" .. (list[1] and list[1].text or "none") .. ")")
	world.verdict = nil
	world.edges[97], world.nodes[140], world.nodes[141] = nil, nil, nil
	world.eye = eye
	byKey.tpp_clear.onChangeFn(1)
end

-- what the game refuses is shown at its place: a red sign on the path, and the section named in words
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 300, y = 9100, z = 600 }
	world.nodes[130] = { position = { x = 450, y = 9400, z = 100 } }
	world.nodes[131] = { position = { x = 450, y = 9600, z = 100 } }
	world.edges[95] = { roadType = 1, type = 1, node0 = 130, node1 = 131, objects = {}, tangent0 = { x = 0, y = 200, z = 0 }, tangent1 = { x = 0, y = 200, z = 0 } }
	click(0, 9500); click(300, 9500); click(600, 9500)
	world.cursor = { x = 300, y = 9300, z = 100 }
	frame()
	local view = parts(frame()).ProposalViewer
	check(#exports.faults() == 0, "faults: none before the game has spoken")
	local before = drawn()
	view.onCreateProposalData({ costs = 1, errorState = { messages = { "Collision" } }, collisionInfo = { collisionEntities = { { entity = 95 } } } })
	frame()
	local list = exports.faults()
	check(#list == 1 and list[1].span == 2 and math.abs(list[1].x - 450) < 10 and near(list[1].y, 9500, 1), "faults: the thing in the way is found on the path, in the second section (" .. #list .. ")")
	check(string.find(hint(), "! Between waypoints 2 and 3: a bridge is in the way", 1, true) ~= nil, "faults: the tooltip names the section and the reason (" .. hint() .. ")")
	check(drawn() > before, "faults: a red sign and a red stretch are drawn (" .. before .. " / " .. drawn() .. ")")
	do
		-- the stretch is hatched: short red strokes across the track, none of them a wide band along it
		local strokes, bands = 0, 0
		for _, e in ipairs(parts(frame()).EdgeRenderable.edges) do
			local c, g = e.colors[1], e.geometry
			if g.straight ~= nil and near(c.x, 0.90, 1e-3) and near(c.y, 0.15, 1e-3) and near(c.w, 0.95, 1e-3) then
				local a, b = g.straight.pos[1], g.straight.pos[2]
				-- the path of this check runs along x: a stroke across it runs along y
				if math.abs(b.y - a.y) > math.abs(b.x - a.x) then strokes = strokes + 1 elseif e.width > 3 then bands = bands + 1 end
			end
		end
		check(strokes >= 3 and bands == 0, "faults: that stretch is hatched across the track, not a wide red line (" .. strokes .. " / " .. bands .. ")")
	end
	-- the slope, when the game speaks of it: at the steepest stretch
	view = parts(frame()).ProposalViewer
	view.onCreateProposalData({ costs = 1, errorState = { messages = { "Too Much Incline" } }, collisionInfo = { collisionEntities = {} } })
	frame()
	list = exports.faults()
	check(#list == 1 and string.find(list[1].text, "the steepest stretch", 1, true) ~= nil, "faults: the steepest stretch for a slope (" .. (list[1] and list[1].text or "none") .. ")")
	-- no reason and nothing in the way, and no crossing: only what the game says
	view.onCreateProposalData({ costs = 1, errorState = { messages = { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } })
	frame()
	check(#exports.faults() == 0 and string.find(hint(), "Cannot be built: Construction Not Possible", 1, true) ~= nil and string.find(hint(), "!", 1, true) == nil, "faults: nothing is made up (" .. hint() .. ")")
	world.edges[95], world.nodes[130], world.nodes[131] = nil, nil, nil
	world.eye = eye
	byKey.tpp_clear.onChangeFn(1)
end
