-- The underground view, and a tool that is closed and opened again.
-- Underground view: the toolbar switch adds the game's layer with the underground mode on.
do
	check(byKey.undergroundMode ~= nil and byKey.undergroundMode.defaultIndex == 2, "underground: the switch is in the toolbar, off at first")
	local plainLayer = parts(frame()).LayerConfig
	check(plainLayer ~= nil and plainLayer.config.undergroundMode == nil, "underground: off, the layer leaves the ground as it is")
	-- contour lines, always: the game's own levels and colours
	local lines = plainLayer and plainLayer.config.contours and plainLayer.config.contours.contours or {}
	check(#lines == 2 and lines[1].level == 5 and lines[2].level == 25 and lines[2].thickness == 2 and lines[1].fadeDistance == 900 and lines[1].color.x == 0.1,
		"contours: the game's contour lines are on the ground while the tool is open (" .. #lines .. ")")
	byKey.undergroundMode.onChangeFn(1)
	local layer = parts(frame()).LayerConfig
	check(layer ~= nil and layer.config.undergroundMode == true, "underground: on, the layer shows what is under the ground")
	check(layer ~= nil and layer.config.contours ~= nil and #layer.config.contours.contours == 2, "contours: with the underground view too")
	byKey.undergroundMode.onChangeFn(2)
	check(parts(frame()).LayerConfig.config.undergroundMode == nil, "underground: off again")
end
-- What a path holds on to is taken away while the tool is closed: opened again, the path lets go
-- of it and asks the game nothing about what is gone.
if rawget(_G, "SCENE") == nil then
	byKey.tpp_clear.onChangeFn(1)
	exports.lead(false)
	world.nodes[9101] = { position = { x = -100, y = 17000, z = 100 } }
	world.nodes[9102] = { position = { x = 0, y = 17000, z = 100 } }
	world.edges[9103] = { roadType = 1, node0 = 9101, node1 = 9102, objects = {}, tangent0 = { x = 100, y = 0, z = 0 }, tangent1 = { x = 100, y = 0, z = 0 } }
	click(0, 17000); frame(); click(3000, 17000)
	frame()
	check(#exports.points() == 2 and exports.points()[1].snap ~= nil and exports.points()[1].snap.node == 9102, "gone: the path starts at the end of a track")
	-- The tool is closed: the game takes the action down. When it is put up again, the game draws it
	-- before the mod has taken a step: nothing of the old preview may be shown then, for what it
	-- names may be gone (that brought the game down).
	local before = parts(frame())
	check(before.ProposalViewer ~= nil, "gone: the path has a preview while the tool is open")
	before.ProposalViewer.onCreateProposalData({ costs = 1, errorState = { messages = { "Collision" } }, collisionInfo = { collisionEntities = { { entity = 9103 } } } })
	instances[1].unmount()
	local again = parts(actionFn())
	check(again.ProposalViewer == nil, "gone: put up again, the old preview is not shown")
	check(#(again.Selector.highlightedEntities or {}) == 0, "gone: nor is what was in its way")
	frame(); frame()
	check(parts(frame()).ProposalViewer ~= nil, "gone: after its first step the tool has a preview again")
	param.isActive = false
	frame()
	-- the node at the path's start stays behind as an empty shell, as in the game
	world.shells = { [9102] = { x = 0, y = 17000 } }
	world.nodes[9101], world.nodes[9102], world.edges[9103] = nil, nil, nil
	world.deadReads = 0
	param.isActive = true
	frame(); frame()
	world.cursor = { x = 2, y = 17001, z = 100 }
	frame()
	check(world.deadReads == 0, "gone: the game is asked nothing about what is no longer there (" .. tostring(world.deadReads) .. ")")
	check(exports.points()[1].snap == nil and #exports.points() == 2 and string.find(tip(), "2 waypoints", 1, true) ~= nil, "gone: the path lets go of the track and stays (" .. tostring(exports.points()[1].snap) .. " " .. #exports.points() .. " " .. tip() .. ")")
	-- and nothing of it reaches the game with the build
	byKey.tpp_build.onChangeFn(1)
	local usesShell = false
	local sent = world.sent[#world.sent].cmd.proposal.streetProposal
	for _, e in ipairs(sent.edgesToAdd) do usesShell = usesShell or e.comp.node0 == 9102 or e.comp.node1 == 9102 end
	check(not usesShell and world.deadReads == 0, "gone: the build names nothing that is gone")
	world.sent[#world.sent].callback({}, false)
	world.shells = nil
	byKey.tpp_clear.onChangeFn(1)
	exports.lead(true)
end
