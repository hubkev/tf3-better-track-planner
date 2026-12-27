-- Level crossings and crossings with existing tracks.
-- a level crossing: a section on the ground that crosses a street gets a node on the street, at the
-- street's height, and the street is laid again in two parts that meet there
do
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[90] = { position = { x = 300, y = 4900, z = 102 } }
	world.nodes[91] = { position = { x = 300, y = 5100, z = 102 } }
	world.edges[70] = { roadType = 0, type = 0, town = true, node0 = 90, node1 = 91, objects = {}, tangent0 = { x = 0, y = 200, z = 0 }, tangent1 = { x = 0, y = 200, z = 0 } }
	-- switched off, the street is left alone
	exports.levelCrossings(false)
	click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings", 1, true) == nil, "level crossing: none while switched off (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	check(#(world.sent[#world.sent].cmd.proposal.streetProposal.edgesToRemove or {}) == 0, "level crossing: switched off, the street is not touched")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	exports.levelCrossings(true)
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "level crossing: found where the ground section crosses the street (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	local sp5 = world.sent[#world.sent].cmd.proposal.streetProposal
	check(#(sp5.edgesToRemove or {}) == 1 and sp5.edgesToRemove[1] == 70, "level crossing: the street is taken out")
	local shared
	for _, nd in ipairs(sp5.nodesToAdd) do
		local q = nd.comp.position
		if near(q.x, 300, 1e-6) and near(q.y, 5000, 1e-6) then shared = nd end
	end
	check(shared ~= nil and near(shared.comp.position.z, 102, 1e-6), "level crossing: a node on the street, at the street's height")
	local streets, tracks, owned, lanes = 0, 0, 0, 0
	for _, e in ipairs(sp5.edgesToAdd) do
		local touches = shared ~= nil and (e.comp.node0 == shared.entity or e.comp.node1 == shared.entity)
		if e.type == 0 then
			if touches then streets = streets + 1 end
			if e.playerOwned ~= nil and e.playerOwned.player ~= nil then owned = owned + 1 end
			if e.streetEdge ~= nil and e.streetEdge.tramTrackType == 3 then lanes = lanes + 1 end
		elseif touches then
			tracks = tracks + 1
		end
	end
	check(streets == 2 and tracks == 2, "level crossing: two parts of the street and two track edges meet at the node (" .. streets .. ", " .. tracks .. ")")
	check(owned == 0 and lanes == 2, "level crossing: the street keeps its lanes and gets no owner (" .. owned .. ", " .. lanes .. ")")
	check(#sp5.edgesToAdd == 16 + 2, "level crossing: eight track edges on each side (" .. #sp5.edgesToAdd .. ")")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	check(sp5.nodeConfigsToRemove == nil and sp5.nodeConfigsToAdd == nil, "level crossing: no junction settings touched where the street's ends have none")
	-- A junction at the street's far end has settings that name the street (edge 70) and another
	-- edge (71). The game closes on a proposal that takes out an edge such settings still name: they
	-- go out with the street and come back naming the part of the street that ends there.
	world.configs = { [91] = {
		laneConnections = { { segment0 = 70, lane0 = 1, segment1 = 71, lane1 = 0, withRoad = true, withTram = false }, { segment0 = 71, lane0 = 2, segment1 = 70, lane1 = 3, withRoad = true, withTram = true } },
		crosswalks = { 70, 71 }, doubleSlipSwitch = false, trafficLightPreference = 2, userModifiedTrafficLightStates = true,
		trafficLightConfig = { trafficLightType = 4, states = { { lockedLanes = { 1, 3 }, duration = 20, minDuration = 5, canSkip = true } } },
	} }
	byKey.tpp_build.onChangeFn(1)
	local sp6 = world.sent[#world.sent].cmd.proposal.streetProposal
	local farPart
	for _, e in ipairs(sp6.edgesToAdd) do
		if e.type == 0 and e.comp.node1 == 91 then farPart = e.entity end
	end
	local out, back = sp6.nodeConfigsToRemove or {}, sp6.nodeConfigsToAdd or {}
	check(#out == 1 and out[1] == 91, "junction: the settings at the street's end go out with the street")
	local c = back[1] and back[1].comp
	check(#back == 1 and back[1].entity == 91 and farPart ~= nil and farPart < 0, "junction: and come back at the same node")
	check(c ~= nil and c.laneConnections[1].segment0 == farPart and c.laneConnections[1].segment1 == 71 and c.laneConnections[2].segment0 == 71 and c.laneConnections[2].segment1 == farPart,
		"junction: its turns name the part of the street that ends there, the other edges as before")
	check(c ~= nil and c.laneConnections[1].lane0 == 1 and c.laneConnections[2].lane1 == 3 and c.laneConnections[2].withTram == true and c.laneConnections[1].withTram == false, "junction: lanes and tram stay")
	check(c ~= nil and c.crosswalks[1] == farPart and c.crosswalks[2] == 71, "junction: so do its crosswalks")
	check(c ~= nil and c.trafficLightPreference == 2 and c.trafficLightConfig.trafficLightType == 4 and c.userModifiedTrafficLightStates == true and c.doubleSlipSwitch == false
		and #c.trafficLightConfig.states == 1 and c.trafficLightConfig.states[1].lockedLanes[2] == 3 and c.trafficLightConfig.states[1].duration == 20
		and c.trafficLightConfig.states[1].minDuration == 5 and c.trafficLightConfig.states[1].canSkip == true, "junction: lights and phases are taken over as they are")
	check(world.configs[91].laneConnections[1].segment0 == 70, "junction: the game's own record is not written to")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- the preview takes the settings out and puts nothing in
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	local shown = parts(frame()).ProposalViewer.simpleProposal.streetProposal
	check(#(shown.nodeConfigsToRemove or {}) == 1 and shown.nodeConfigsToAdd == nil and #(shown.edgesToRemove or {}) == 1, "junction: the preview only takes the settings out" .. " (" .. #(shown.nodeConfigsToRemove or {}) .. "," .. tostring(shown.nodeConfigsToAdd) .. "," .. #(shown.edgesToRemove or {}) .. ")")
	world.configs = nil
	-- another track on the ground is crossed the same way: a node on it, the track in two parts
	world.edges[70].roadType = 1
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "track crossing: found where the section crosses a track on the ground (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	local sp7 = world.sent[#world.sent].cmd.proposal.streetProposal
	local arms = 0
	local meet
	for _, nd in ipairs(sp7.nodesToAdd) do
		local q = nd.comp.position
		if near(q.x, 300, 1e-6) and near(q.y, 5000, 1e-6) then meet = nd.entity end
	end
	for _, e in ipairs(sp7.edgesToAdd) do
		if e.type == 1 and (e.comp.node0 == meet or e.comp.node1 == meet) then arms = arms + 1 end
	end
	check(meet ~= nil and arms == 4 and #(sp7.edgesToRemove or {}) == 1, "track crossing: four track edges meet at one node, the old track is laid again in two parts (" .. arms .. ")")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- Only a track is laid again in parts: the graph is not tidied. But where the game refuses the
	-- path so and takes it tidied, it is built tidied.
	check(world.sent[#world.sent].cmd.context.cleanupStreetGraph == nil, "track crossing: the graph is left alone")
	world.cursor = { x = 300, y = 4700, z = 100 }
	frame()
	world.verdict = function(_, context)
		return { costs = 5, errorState = { messages = context.cleanupStreetGraph and {} or { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } }
	end
	parts(frame()).ProposalViewer.onCreateProposalData({ costs = 1, errorState = { messages = { "Construction Not Possible" } }, collisionInfo = { collisionEntities = {} } })
	frame()
	check(string.find(hint(), "Cannot be built", 1, true) == nil, "track crossing: refused as it is and accepted tidied counts as accepted (" .. hint() .. ")")
	byKey.tpp_build.onChangeFn(1)
	check(world.sent[#world.sent].cmd.context.cleanupStreetGraph == true, "track crossing: and is then built tidied")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	world.verdict = nil
	-- a line of two tracks, 5 m apart: a crossing with each of them
	world.nodes[92] = { position = { x = 305, y = 4900, z = 102 } }
	world.nodes[93] = { position = { x = 305, y = 5100, z = 102 } }
	world.edges[71] = { roadType = 1, type = 0, node0 = 92, node1 = 93, objects = {}, tangent0 = { x = 0, y = 200, z = 0 }, tangent1 = { x = 0, y = 200, z = 0 } }
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 2", 1, true) ~= nil, "track crossing: both tracks of a double line (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	local sp8 = world.sent[#world.sent].cmd.proposal.streetProposal
	local meets, shortest = {}, math.huge
	for _, nd in ipairs(sp8.nodesToAdd) do
		local q = nd.comp.position
		if near(q.y, 5000, 1e-6) and (near(q.x, 300, 1e-6) or near(q.x, 305, 1e-6)) then meets[nd.entity] = 0 end
	end
	for _, e in ipairs(sp8.edgesToAdd) do
		for _, nd in ipairs({ e.comp.node0, e.comp.node1 }) do
			if meets[nd] ~= nil then meets[nd] = meets[nd] + 1 end
		end
		if meets[e.comp.node0] ~= nil and meets[e.comp.node1] ~= nil then shortest = geo.edgeLength(e.comp.position0, e.comp.tangent0, e.comp.position1, e.comp.tangent1) end
	end
	local full = 0
	for _, count in pairs(meets) do if count == 4 then full = full + 1 end end
	check(full == 2 and #(sp8.edgesToRemove or {}) == 2, "track crossing: a node of four track edges on each track of the line (" .. full .. ")")
	check(near(shortest, 5, 0.01), "track crossing: one edge of 5 m joins the two nodes (" .. tostring(shortest) .. ")")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- Signals on the second track, one before and one after the crossing: the track is still laid
	-- again in two parts, and each signal goes with the part it stands on, under its own id. The
	-- first is placed by where it stands in the world, the second by its place along the edge.
	local function transf(x, y, z)
		local t = {}
		for k = 1, 16 do t[k] = 0 end
		t[13], t[14], t[15] = x, y, z
		return t
	end
	world.objects = {
		[500] = { object = { param = 0.9, transf = transf(307, 4950, 102) }, list = { signals = { { type = 0 } } } },
		[501] = { object = { param = 0.9 }, list = { signals = { { type = 1 } } } },
	}
	world.edges[71].objects = { { 500, 2 }, { 501, 2 } }
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 2", 1, true) ~= nil, "signals: a track with signals on it is crossed (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	local sp11 = world.sent[#world.sent].cmd.proposal.streetProposal
	local before, after, others = nil, nil, 0
	for _, e in ipairs(sp11.edgesToAdd) do
		if e.comp.node0 == 92 then before = e.comp.objects
		elseif e.comp.node1 == 93 then after = e.comp.objects
		elseif e.comp.objects ~= nil and #e.comp.objects > 0 then others = others + 1 end
	end
	check(before ~= nil and #before == 1 and before[1][1] == 500 and before[1][2] == 2, "signals: the one before the crossing goes with the first part, placed by where it stands")
	check(after ~= nil and #after == 1 and after[1][1] == 501 and after[1][2] == 2, "signals: the one after it with the second part")
	check(others == 0 and sp11.edgeObjectsToRemove == nil, "signals: on no other edge, and none removed")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- not right where a signal stands
	world.objects[501].object.param = 0.51
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "signals: no crossing where a signal stands (" .. tip() .. ")")
	world.objects[501].object.param = 0.9
	-- a waypoint is named by lines, and a stop by its station: such a track is left alone
	world.objects[501].list.signals[1].type = 2
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "signals: a track with a waypoint on it is not crossed (" .. tip() .. ")")
	world.objects[501].list.signals[1].type = 0
	world.edges[71].objects = { { 500, 0 } }
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "signals: nor one with a stop on it (" .. tip() .. ")")
	world.objects = nil
	world.edges[71], world.nodes[92], world.nodes[93] = nil, nil, nil
	world.edges[70].roadType = 0
	-- too flat an angle is no crossing: the game takes that for running side by side
	byKey.tpp_clear.onChangeFn(1); click(270, 4920); click(330, 5080)
	check(string.find(tip(), "Level crossings", 1, true) == nil, "level crossing: not at a flat angle (" .. tip() .. ")")
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	-- A crossing at a node that is there already: the street is two edges that meet at (300, 5000).
	-- The path passes a metre beside the node and is laid through it; the street stays as it is.
	world.joints = true
	world.nodes[91] = { position = { x = 300, y = 5000, z = 102 } }
	world.nodes[94] = { position = { x = 300, y = 5100, z = 102 } }
	world.edges[70].tangent0, world.edges[70].tangent1 = { x = 0, y = 100, z = 0 }, { x = 0, y = 100, z = 0 }
	world.edges[72] = { roadType = 0, type = 0, town = true, node0 = 91, node1 = 94, objects = {}, tangent0 = { x = 0, y = 100, z = 0 }, tangent1 = { x = 0, y = 100, z = 0 } }
	byKey.tpp_clear.onChangeFn(1); click(0, 5001); click(600, 5001)
	check(string.find(tip(), "Level crossings: 1", 1, true) ~= nil, "crossing at a node: found once, though both edges are met there (" .. tip() .. ")")
	byKey.tpp_build.onChangeFn(1)
	local sp9 = world.sent[#world.sent].cmd.proposal.streetProposal
	local arms9, onNode = 0, true
	for _, e in ipairs(sp9.edgesToAdd) do
		for _, side in ipairs({ { e.comp.node0, e.comp.position0 }, { e.comp.node1, e.comp.position1 } }) do
			if side[1] == 91 then
				arms9 = arms9 + 1
				onNode = onNode and e.type == 1 and near(side[2].x, 300, 1e-6) and near(side[2].y, 5000, 1e-6) and near(side[2].z, 102, 1e-6)
			end
		end
	end
	check(arms9 == 2 and onNode, "crossing at a node: two track edges end at the node, at its place and height (" .. arms9 .. ")")
	check(sp9.edgesToRemove == nil and #sp9.nodesToAdd == #sp9.edgesToAdd, "crossing at a node: the street is not touched and gets no new node (" .. #sp9.nodesToAdd .. " nodes, " .. #sp9.edgesToAdd .. " edges)")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- 20 m from the node the street gets a node of its own as before
	byKey.tpp_clear.onChangeFn(1); click(0, 5020); click(600, 5020)
	byKey.tpp_build.onChangeFn(1)
	local sp10 = world.sent[#world.sent].cmd.proposal.streetProposal
	check(#(sp10.edgesToRemove or {}) == 1 and sp10.edgesToRemove[1] == 72, "crossing away from the node: that edge of the street is laid again in two parts")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	-- a corner of the street takes no crossing, and neither does a junction
	world.edges[72].tangent0 = { x = 100, y = 0, z = 0 }
	byKey.tpp_clear.onChangeFn(1); click(0, 5001); click(600, 5001)
	check(string.find(tip(), "Level crossings", 1, true) == nil, "crossing at a node: not at a corner (" .. tip() .. ")")
	world.edges[72].tangent0 = { x = 0, y = 100, z = 0 }
	world.nodes[95] = { position = { x = 400, y = 5000, z = 102 } }
	world.edges[73] = { roadType = 0, type = 0, town = true, node0 = 91, node1 = 95, objects = {}, tangent0 = { x = 100, y = 0, z = 0 }, tangent1 = { x = 100, y = 0, z = 0 } }
	byKey.tpp_clear.onChangeFn(1); click(200, 4900); click(380, 5090)
	check(string.find(tip(), "Level crossings", 1, true) == nil, "crossing at a node: not at a junction (" .. tip() .. ")")
	world.edges[72], world.edges[73], world.nodes[94], world.nodes[95] = nil, nil, nil, nil
	world.joints = nil
	world.nodes[91] = { position = { x = 300, y = 5100, z = 102 } }
	world.edges[70].tangent0, world.edges[70].tangent1 = { x = 0, y = 200, z = 0 }, { x = 0, y = 200, z = 0 }
	byKey.tpp_clear.onChangeFn(1); click(0, 5000); click(600, 5000)
	-- as a bridge the section goes over the street instead
	choose(1, "bridge")
	check(string.find(tip(), "Level crossings", 1, true) == nil and string.find(tip(), "Crossings: 1", 1, true) ~= nil, "level crossing: none under a bridge (" .. tip() .. ")")
	choose(1, "ground")
	-- a street with a stop on it is left alone
	world.edges[70].objects = { 1 }
	byKey.tpp_undo.onChangeFn(1); click(600, 5000)
	check(string.find(tip(), "Level crossings", 1, true) == nil, "level crossing: not on a street with a stop or sign on it (" .. tip() .. ")")
	world.edges[70], world.nodes[90], world.nodes[91] = nil, nil, nil
	byKey.tpp_clear.onChangeFn(1)
end
