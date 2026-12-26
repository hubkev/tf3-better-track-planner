-- Better Track Planner, the path as a proposal to the game: laid out edge by edge, built,
-- previewed, and what the game says of it.
--
-- One of the modules of better_track_planner.script.lua, which loads them in order and hands each
-- the table B: what the modules before it share (the first lines below) and what this one adds for
-- those after it (the last lines). Plain Lua 5.1; no global variables.
return function(B)
	local MOD, geo, F, debugOn = B.MOD, B.geo, B.F, B.debugOn
	local warn, say, tr, KEY_BRIDGE = B.warn, B.say, B.tr, B.KEY_BRIDGE
	local KEY_TUNNEL, HINT_MAX, SIDE_ZOOM, PREVIEW_PACE = B.KEY_TUNNEL, B.HINT_MAX, B.SIDE_ZOOM, B.PREVIEW_PACE
	local HINT_PACE, SEGMENT_TRACK, SEGMENT_STREET, S = B.HINT_PACE, B.SEGMENT_TRACK, B.SEGMENT_STREET, B.S
	local redraw, setStatus, vec3, plain = B.redraw, B.setStatus, B.vec3, B.plain
	local cursor, markerRadius, isTrack, component = B.cursor, B.markerRadius, B.isTrack, B.component
	local edgeCurve, signalsOn, trackNodesNear, structureId = B.edgeCurve, B.signalsOn, B.trackNodesNear, B.structureId
	local trackTemplate, isEnd, leadIndex, dropLead = B.trackTemplate, B.isEnd, B.leadIndex, B.dropLead
	local trackDistance, tracksAround, snapsAt, slopeLimit = B.trackDistance, B.tracksAround, B.snapsAt, B.slopeLimit
	local currentPlan, clearPath = B.currentPlan, B.clearPath

	-- ---------------------------------------------------------------- proposal

	local function ownedBy(entry, player, like)
		local copied = false
		if like ~= nil then
			copied = pcall(function()
				local owner = component(like, "PLAYER_OWNED")
				if owner == nil then error("no owner") end
				entry.playerOwned = owner
			end)
		end
		if copied then return end
		if not pcall(function() entry.playerOwned.player = player end) then
			pcall(function()
				local owner = api.type.PlayerOwned.new()
				owner.player = player
				entry.playerOwned = owner
			end)
		end
	end

	-- The whole path as one proposal: its edges and nodes, and for an end docked onto a track the
	-- two halves that replace that track.
	local function makeProposal(plan, preview, tidy)
		local templateName, template = trackTemplate()
		local kinds = api.type.enum.BaseEdgeType
		local bridgeIndex = structureId(KEY_BRIDGE, api.res.bridgeTypeRep, "Bridge")
		local tunnelIndex = structureId(KEY_TUNNEL, api.res.tunnelTypeRep, "Tunnel")
		local player = api.engine.util.getPlayer()

		-- The docks of the two ends, by node of the plan.
		local docks, shared = {}, {}
		local splits, splitOrder, pieces = {}, {}, 0
		for i, node in ipairs(plan.nodes) do
			local point = node.waypoint and isEnd(node.waypoint) and S.points[node.waypoint]
			if point and point.snap ~= nil and point.side == nil then
				docks[i] = point.snap
				if point.snap.kind == "edge" then
					local list = splits[point.snap.edge]
					if list == nil then
						list = {}
						splits[point.snap.edge] = list
						splitOrder[#splitOrder + 1] = point.snap.edge
						pieces = pieces + 1
					end
					list[#list + 1] = { u = point.snap.u, node = i }
					pieces = pieces + 1
				end
			end
			-- A crossing at a node that is there already: the path runs through that node.
			if node.crossing ~= nil and node.crossing.node ~= nil then
				shared[i] = node.crossing.node
			-- A level crossing: the street is laid again in two parts that meet at this node.
			elseif node.crossing ~= nil then
				local id = node.crossing.edge
				local list = splits[id]
				if list == nil then
					list = {}
					splits[id] = list
					splitOrder[#splitOrder + 1] = id
					pieces = pieces + 1
				end
				list[#list + 1] = { u = node.crossing.u, node = i }
				pieces = pieces + 1
			end
		end

		-- New entities get temporary ids below zero: the edges first, then the nodes.
		local nodeIds = {}
		local nodes = {}
		local nextNode = -(#plan.edges + pieces) - 1
		for i, node in ipairs(plan.nodes) do
			if docks[i] ~= nil and docks[i].kind == "node" then
				nodeIds[i] = docks[i].node
			elseif shared[i] ~= nil then
				nodeIds[i] = shared[i]
			else
				local entry = api.type.NodeAndEntity.new()
				entry.entity = nextNode
				entry.comp.position = vec3(node.x, node.y, node.z)
				nodes[#nodes + 1] = entry
				nodeIds[i] = nextNode
				nextNode = nextNode - 1
			end
		end

		local edges = {}
		for i, edge in ipairs(plan.edges) do
			local a, b = plan.nodes[edge.n0], plan.nodes[edge.n1]
			local entry = api.type.SegmentAndEntity.new()
			entry.entity = -i
			entry.type = SEGMENT_TRACK
			entry.comp.node0 = nodeIds[edge.n0]
			entry.comp.node1 = nodeIds[edge.n1]
			entry.comp.position0 = vec3(a.x, a.y, a.z)
			entry.comp.position1 = vec3(b.x, b.y, b.z)
			entry.comp.tangent0 = vec3(edge.t0.x, edge.t0.y, edge.t0.z)
			entry.comp.tangent1 = vec3(edge.t1.x, edge.t1.y, edge.t1.z)
			if edge.kind == "bridge" and bridgeIndex >= 0 then
				entry.comp.type, entry.comp.typeIndex = kinds.BRIDGE, bridgeIndex
			elseif edge.kind == "tunnel" and tunnelIndex >= 0 then
				entry.comp.type, entry.comp.typeIndex = kinds.TUNNEL, tunnelIndex
			else
				entry.comp.type, entry.comp.typeIndex = kinds.NORMAL, -1
			end
			entry.comp.roadType = api.type.enum.RoadType.TRACK
			entry.comp.roadTemplate = templateName
			entry.comp.roadStyle = template.streetStyle
			entry.comp.laneConfigs = template.laneConfigs
			-- Without the track distance of the template, tracks side by side share no ballast bed.
			pcall(function()
				local d = template.trackDistance
				if type(d) == "number" and d > 0 then entry.comp.distance = d end
			end)
			pcall(function() entry.comp.edgeDecorations = {} end)
			pcall(function() entry.comp.roadDevelopmentLocked = false end)
			ownedBy(entry, player, nil)
			edges[#edges + 1] = entry
		end

		-- A track with a dock on it, and a street with a level crossing on it, is removed and laid again
		-- in parts that meet there.
		local removed, replaced = {}, {}
		local splitsStreet = false
		local nextEdge = -#plan.edges - 1
		for _, id in ipairs(splitOrder) do
			local list = splits[id]
			table.sort(list, function(a, b) return a.u < b.u end)
			local old = component(id, "BASE_EDGE")
			if old == nil then error(tr("The track at the end of the path is gone."), 0) end
			local street = not isTrack(old)
			if street then splitsStreet = true end
			local signals = signalsOn(old)
			if signals == nil then error(tr("A stop, a sign or a waypoint stands on a street or track that the path joins."), 0) end
			local p0, t0, p1, t1 = edgeCurve(old)
			if p0 == nil then error(tr("The track at the end of the path is gone."), 0) end
			local bounds, ends = { 0 }, { old.node0 }
			for _, s in ipairs(list) do
				if s.u - bounds[#bounds] < 1e-3 then error(tr("Both ends of the path sit on the same spot."), 0) end
				bounds[#bounds + 1] = s.u
				ends[#ends + 1] = nodeIds[s.node]
			end
			bounds[#bounds + 1] = 1
			ends[#ends + 1] = old.node1
			for k = 1, #bounds - 1 do
				local a, ta, b, tb = geo.edgePart(p0, t0, p1, t1, bounds[k], bounds[k + 1])
				local entry = api.type.SegmentAndEntity.new()
				entry.entity = nextEdge
				nextEdge = nextEdge - 1
				-- Each part is the old track's own component, read afresh.
				entry.comp = component(id, "BASE_EDGE")
				entry.type = street and SEGMENT_STREET or SEGMENT_TRACK
				entry.comp.node0, entry.comp.node1 = ends[k], ends[k + 1]
				entry.comp.position0, entry.comp.position1 = vec3(a.x, a.y, a.z), vec3(b.x, b.y, b.z)
				entry.comp.tangent0, entry.comp.tangent1 = vec3(ta.x, ta.y, ta.z), vec3(tb.x, tb.y, tb.z)
				-- Each signal goes with the part it stands on, under its own id.
				local own = {}
				for _, signal in ipairs(signals) do
					if signal.u >= bounds[k] and (signal.u < bounds[k + 1] or k == #bounds - 1) then own[#own + 1] = { signal.id, signal.kind } end
				end
				entry.comp.objects = own
				if street then
					-- A street keeps what it is: its lanes for trams and buses, and its owner if it has one.
					pcall(function()
						local lanes = component(id, "BASE_EDGE_STREET")
						if lanes ~= nil then entry.streetEdge = lanes end
					end)
					pcall(function()
						local owner = component(id, "PLAYER_OWNED")
						if owner ~= nil then entry.playerOwned = owner end
					end)
				else
					ownedBy(entry, player, id)
				end
				edges[#edges + 1] = entry
			end
			removed[#removed + 1] = id
			replaced[#replaced + 1] = { old = id, node0 = old.node0, first = nextEdge + (#bounds - 1), node1 = old.node1, last = nextEdge + 1 }
		end

		-- Junction settings. A junction keeps its own record of the lanes that turn into each other
		-- and of its crosswalks, and names its edges in it. The game cannot read a proposal that takes
		-- out an edge such a record still names: it closes ("lc.segment0 not found"). So the records
		-- at both ends of every edge laid again go out with it, and come back naming the part that
		-- now ends there: lights, phases and all else as they were. The preview only takes them out:
		-- they draw nothing.
		local configsOut, configsIn = {}, {}
		local names, order = {}, {}
		for _, r in ipairs(replaced) do
			for _, e in ipairs({ { r.node0, r.first }, { r.node1, r.last } }) do
				if names[e[1]] == nil then
					names[e[1]] = {}
					order[#order + 1] = e[1]
				end
				names[e[1]][r.old] = e[2]
			end
		end
		for _, node in ipairs(order) do
			local config = component(node, "BASE_NODE_CONFIG")
			if config ~= nil then
				configsOut[#configsOut + 1] = node
				if not preview then
					local renamed = names[node]
					local turns, walks = {}, {}
					local lanes, crosswalks = config.laneConnections, config.crosswalks
					for k = 1, (lanes and #lanes or 0) do
						local from = lanes[k]
						local turn = api.type.LaneConnection.new()
						turn.segment0, turn.lane0 = renamed[from.segment0] or from.segment0, from.lane0
						turn.segment1, turn.lane1 = renamed[from.segment1] or from.segment1, from.lane1
						turn.withRoad, turn.withTram = from.withRoad, from.withTram
						turns[#turns + 1] = turn
					end
					for k = 1, (crosswalks and #crosswalks or 0) do
						walks[#walks + 1] = renamed[crosswalks[k]] or crosswalks[k]
					end
					-- What the game hands out cannot be written to ("read only member"): a new record,
					-- with everything else taken over as it is.
					local fresh = api.type.BaseNodeConfig.new()
					fresh.laneConnections = turns
					fresh.crosswalks = walks
					fresh.trafficLightPreference = config.trafficLightPreference
					fresh.doubleSlipSwitch = config.doubleSlipSwitch
					fresh.userModifiedTrafficLightStates = config.userModifiedTrafficLightStates
					local lights, had = fresh.trafficLightConfig, config.trafficLightConfig
					local phases = {}
					local states = had and had.states
					for k = 1, (states and #states or 0) do
						local from = states[k]
						local phase = api.type.TrafficLightState.new()
						local locked = {}
						for j = 1, (from.lockedLanes and #from.lockedLanes or 0) do locked[j] = from.lockedLanes[j] end
						phase.lockedLanes, phase.duration, phase.minDuration, phase.canSkip = locked, from.duration, from.minDuration, from.canSkip
						phases[#phases + 1] = phase
					end
					lights.states = phases
					if had ~= nil then lights.trafficLightType = had.trafficLightType end
					fresh.trafficLightConfig = lights
					local entry = api.type.BaseNodeLaneConnectionAndEntity.new()
					entry.entity, entry.comp = node, fresh
					configsIn[#configsIn + 1] = entry
				end
			end
		end

		local proposal = api.type.SimpleProposal.new()
		proposal.streetProposal.nodesToAdd = nodes
		proposal.streetProposal.edgesToAdd = edges
		if #removed > 0 then proposal.streetProposal.edgesToRemove = removed end
		if not preview and #removed > 0 then
			say(string.format("laid again in parts: edges %s | junction settings carried over at nodes: %s",
				table.concat(removed, ", "), #configsOut > 0 and table.concat(configsOut, ", ") or "none"))
		end
		if #configsOut > 0 then proposal.streetProposal.nodeConfigsToRemove = configsOut end
		if #configsIn > 0 then proposal.streetProposal.nodeConfigsToAdd = configsIn end
		local context = api.type.Context.new()
		context.player = player
		-- Where a street is laid again in parts, the game's own tool lets the game tidy the street
		-- graph. Without that the game refuses a level crossing at a flat angle near an end of its
		-- piece of street ("Construction Not Possible", "Too Much Incline"): found by putting the
		-- same proposal to the game's check with and without it.
		-- Where only tracks are laid again in parts, the graph is left alone, unless the game was
		-- seen to refuse the path so and to take it tidied (`tidy`, see takeProposalData).
		if splitsStreet or (tidy and #removed > 0) then pcall(function() context.cleanupStreetGraph = true end) end
		pcall(function() context.checkTerrainAlignment = true end)
		pcall(function() context.gatherBuildings = true end)
		pcall(function() context.gatherFields = true end)
		-- Bridge pillars that would stand in something are moved aside by the game.
		pcall(function() context.extendProposalRedoPillars = true end)
		return proposal, context, templateName, #removed > 0, splitsStreet
	end

	local function gameMessages(data)
		local out = {}
		pcall(function()
			local state = data.resultProposalData.errorState
			for _, m in ipairs(state.messages or {}) do out[#out + 1] = tostring(m) end
			for _, m in ipairs(state.warnings or {}) do out[#out + 1] = tostring(m) end
		end)
		return table.concat(out, "; ")
	end

	local function build()
		if S.busy then return end
		-- Only what is set is built.
		S.leading = false
		dropLead()
		local plan = currentPlan()
		if plan == nil or #plan.edges == 0 then
			setStatus(tr("Set at least two waypoints first."))
			return
		end
		local count = #plan.edges
		local ok, err = pcall(function()
			-- A question to the game that still waited for the mouse to rest is asked now.
			if S.previewVersion == S.version then B.F.settleCheck(true) end
			local proposal, context, templateName = makeProposal(plan, false, S.preview ~= nil and S.previewVersion == S.version and S.preview.tidy == true)
			say(string.format("build: %d edges, %d new nodes, %.0f m, max slope %.2f %%, bridge %.0f m, tunnel %.0f m, template %s",
				#proposal.streetProposal.edgesToAdd, #proposal.streetProposal.nodesToAdd, plan.length, plan.maxSlope * 100,
				plan.bridgeLength, plan.tunnelLength, templateName))
			if debugOn() then
				-- Each edge: its kind and how far its lowest and highest spot are from the ground.
				local parts = {}
				for i, edge in ipairs(plan.edges) do
					parts[#parts + 1] = string.format("%d %s %.1f..%.1f", i, edge.kind, edge.minClear or 0, edge.maxClear or 0)
				end
				say("build edges: " .. table.concat(parts, " | "))
			end
			S.busy, S.busySince = true, os.clock()
			redraw()
			api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, context, false, true), function(data, success)
				S.busy = false
				B.forgetWorld()
				if success then
					clearPath()
					setStatus(string.format(tr("Built: %d track segments."), count))
				else
					local text = gameMessages(data)
					if text == "" then text = tr("the game gave no reason") end
					setStatus(tr("Not built: ") .. text)
				end
			end)
		end)
		if not ok then
			S.busy = false
			setStatus(tr("Not built: ") .. tostring(err))
		end
	end

	-- ---------------------------------------------------------------- preview by the game

	-- Hands the path to the game's own preview: it draws the tracks, bridges and tunnels as its track
	-- tool does, and says what they cost and what is in the way. While a waypoint is dragged, at most
	-- every PREVIEW_PACE seconds, because a long track takes the game a moment.
	local PREVIEW_REST, PREVIEW_MOST = 5, 2
	local PREVIEW_HEAVY, PREVIEW_WAIT = 0.03, 0.2   -- seconds: from this cost on, and how long the mouse has rested
	-- Seconds between two previews while the path follows the mouse. The game works on a preview in
	-- the frames after it is handed over, the longer the longer the path; those frames are measured
	-- (S.perf.previewCost), and the previews come so far apart that they take a fifth of the time at most.
	local function previewPace()
		return math.max(PREVIEW_PACE, math.min(PREVIEW_MOST, (S.perf.previewCost or 0) * PREVIEW_REST))
	end
	B.previewPace = previewPace

	local function refreshPreview()
		if S.previewVersion == S.version or S.busy then return end
		local now = os.clock()
		local moving = S.dragging or leadIndex() ~= nil
		if moving and now - S.previewAt < previewPace() then return end
		-- A preview the game takes long over comes when the mouse rests: one halt then, not one after
		-- the other while the path is still on its way.
		if moving and (S.perf.previewCost or 0) > PREVIEW_HEAVY and now - (S.movedAt or 0) < PREVIEW_WAIT then return end
		S.previewVersion, S.previewAt = S.version, now
		S.preview, S.info, S.infoKey = nil, nil, nil
		local plan = currentPlan()
		if plan ~= nil and #plan.edges > 0 then
			local began = os.clock()
			local ok, proposal, _, _, splits, splitsStreet = pcall(makeProposal, plan, true)
			B.perfDone("proposal", began)
			-- The game works on the preview in the frames that follow: the step measures those.
			S.perf.previewSent = 3
			if ok then
				S.previewSerial = S.previewSerial + 1
				S.preview = { session = S.session, proposal = proposal, id = MOD .. "," .. S.previewSerial, splits = splits, splitsStreet = splitsStreet }
			else
				S.info = { messages = { tostring(proposal) }, entities = {} }
			end
		end
		redraw()
	end

	-- An entity in a few words, for the log.
	local function describe(entity)
		local ok, text = pcall(function()
			local edge = component(entity, "BASE_EDGE")
			if edge ~= nil then
				local kind = isTrack(edge) and "track" or "street"
				if edge.type == api.type.enum.BaseEdgeType.BRIDGE then kind = kind .. " bridge" end
				if edge.type == api.type.enum.BaseEdgeType.TUNNEL then kind = kind .. " tunnel" end
				return kind .. " " .. entity
			end
			if component(entity, "BASE_NODE") ~= nil then return "node " .. entity end
			return "entity " .. entity
		end)
		return ok and text or ("entity " .. tostring(entity))
	end

	-- What the game found for the preview with this id.
	local function readProposalData(id, data)
		local info = { id = id, messages = {}, entities = {} }
		pcall(function() info.costs = data.costs end)
		pcall(function()
			for _, m in ipairs(data.errorState.messages or {}) do info.messages[#info.messages + 1] = tostring(m) end
		end)
		pcall(function()
			local seen = {}
			for _, c in ipairs(data.collisionInfo.collisionEntities or {}) do
				if type(c.entity) == "number" and c.entity >= 0 and not seen[c.entity] then
					seen[c.entity] = true
					info.entities[#info.entities + 1] = c.entity
				end
			end
		end)
		return info
	end
	-- What the game says to the path as it will be built: see takeProposalData. Returns that in
	-- place of `info`, what the preview said.
	local function ownCheck(id, info)
		local preview = S.preview
		local began = os.clock()
		pcall(function()
			local proposals = api.engine.util.proposal
			local function ask(tidy)
				local proposal, context = makeProposal(currentPlan(), true, tidy)
				return readProposalData(id, proposals.makeProposalData(proposal, context))
			end
			local own = ask(false)
			if #own.messages > 0 and not preview.splitsStreet then
				local tidied = ask(true)
				if #tidied.messages == 0 then
					own = tidied
					preview.tidy = true
				end
				say("tracks laid again in parts: refused as it is, with the graph tidied: " .. (#tidied.messages == 0 and "accepted" or table.concat(tidied.messages, "; ")))
			end
			if table.concat(own.messages, ";") ~= table.concat(info.messages, ";") then
				say("preview says: " .. table.concat(info.messages, "; ") .. " | as it will be built: " .. (#own.messages == 0 and "accepted" or table.concat(own.messages, "; ")))
			end
			if own.costs == nil then own.costs = info.costs end
			info = own
		end)
		B.perfDone("check", began)
		return info
	end

	local function storeInfo(id, info)
		local key = id .. "|" .. tostring(info.costs) .. "|" .. table.concat(info.messages, ";") .. "|" .. #info.entities
		if key ~= S.infoKey and S.preview ~= nil and S.preview.id == id then
			S.info, S.infoKey = info, key
			if #info.messages == 0 then
				say("preview: the game accepts it")
			else
				-- For the log: what the game refuses, and what is in the way.
				local what = {}
				for i = 1, math.min(#info.entities, 8) do what[i] = describe(info.entities[i]) end
				say("preview: " .. table.concat(info.messages, "; ") .. " | in the way: " .. table.concat(what, ", "))
			end
			redraw()
		end
	end

	local CHECK_REST = 0.35   -- seconds the mouse has to rest before the game is asked about the path as it will be built
	local function takeProposalData(id, data)
		local info = readProposalData(id, data)
		-- The game's preview judges the path without the build's own settings. Where a street is laid
		-- again in parts those matter (see makeProposal), so there the path is put to the game's check
		-- as it will be built, and that verdict counts. The game's drawing of the preview may stay red.
		-- Where only tracks are laid again in parts (a crossing of tracks, a dock), the graph is not
		-- tidied by default. If the game refuses the path so, it is asked again with the graph tidied,
		-- and if it takes it then, the path is built that way.
		-- That question takes the game as long as the preview itself. While the path follows the mouse
		-- it waits until the mouse rests (F.settleCheck, from the step); a build asks it first.
		S.checkWaiting = nil
		if #info.messages > 0 and S.preview ~= nil and S.preview.id == id and S.preview.splits then
			if (S.dragging or leadIndex() ~= nil) and os.clock() - (S.movedAt or 0) < CHECK_REST then
				S.checkWaiting = { id = id, info = info }
			else
				info = ownCheck(id, info)
			end
		end
		storeInfo(id, info)
	end
	F.settleCheck = function(force)
		local w = S.checkWaiting
		if w == nil then return end
		if S.preview == nil or S.preview.id ~= w.id then
			S.checkWaiting = nil
			return
		end
		if not force and os.clock() - (S.movedAt or 0) < CHECK_REST then return end
		S.checkWaiting = nil
		storeInfo(w.id, ownCheck(w.id, w.info))
	end

	-- Looks for docks near the cursor, a few times a second.
	local HINT_APART = 1.15   -- rings nearer to one another than this many marker radii show as one
	local function refreshHints()
		local now = os.clock()
		if now - S.hintAt < HINT_PACE then return end
		S.hintAt = now
		local hints, hover = {}, nil
		local pos = cursor()
		-- Only while a waypoint is about to be set or is in the hand: before the first one, while the
		-- path leads to the cursor, and while a waypoint is moved. Otherwise nothing would dock.
		local setting = #S.points == 0 or S.leading or (S.dragging and S.drag ~= nil and S.drag.mode == "move") or not S.lead
		if pos ~= nil and not S.busy and setting then
			local reach = markerRadius() * 12
			if reach < 80 then reach = 80 elseif reach > 400 then reach = 400 end
			hints = trackNodesNear(pos.x, pos.y, reach)
			-- Beside the streets near the cursor, on both sides: where a track along the street lies
			-- and a waypoint holds on. Only while the camera is close enough for that.
			local td = trackDistance()
			if markerRadius() <= td * SIDE_ZOOM then
				pcall(function()
					for _, t in ipairs(tracksAround(pos.x, pos.y, math.min(reach, 150))) do
						if not t.track then
							for _, u in ipairs({ 0, 0.5, 1 }) do
								local q, der = geo.edgeAt(t.p0, t.t0, t.p1, t.t1, u)
								local l = math.sqrt(der.x * der.x + der.y * der.y)
								if l > 1e-6 then
									for _, sign in ipairs({ 1, -1 }) do
										hints[#hints + 1] = {
											node = t.id * 8 + u * 4 + sign, beside = true,
											x = q.x - der.y / l * sign * t.d, y = q.y + der.x / l * sign * t.d, z = q.z,
										}
									end
								end
							end
						end
					end
				end)
			end
			-- Rings that would lie on one another, as the camera now is, are one ring: the one nearest
			-- to the cursor, which is where a click there docks. Closer in, each shows by itself.
			table.sort(hints, function(a, b)
				local da, db = (a.x - pos.x) ^ 2 + (a.y - pos.y) ^ 2, (b.x - pos.x) ^ 2 + (b.y - pos.y) ^ 2
				if da ~= db then return da < db end
				return a.node < b.node
			end)
			local apart = (markerRadius() * HINT_APART) ^ 2
			local shown = {}
			for _, h in ipairs(hints) do
				local free = true
				for _, s in ipairs(shown) do
					if (h.x - s.x) ^ 2 + (h.y - s.y) ^ 2 < apart then
						free = false
						break
					end
				end
				-- nearest first: if there are too many, the far ones go
				if free and #shown < HINT_MAX then shown[#shown + 1] = h end
			end
			hints = shown
			-- The next press, or the waypoint in the hand, would dock here.
			local sx, sy, aim = B.seenAt(pos)
			local dock, side = snapsAt(sx, sy, aim)
			if side ~= nil then
				hover = side
			elseif not S.dragging or isEnd(S.selected) then
				hover = dock
			end
		end
		local names = {}
		for i, h in ipairs(hints) do names[i] = tostring(h.node) end
		local key = table.concat(names, ",")
		if hover ~= nil then
			key = key .. ":" .. hover.kind .. (hover.node or hover.edge) .. string.format(":%.0f:%.0f", hover.x, hover.y)
		end
		if key ~= S.hintKey then
			S.hintKey, S.hints, S.hover = key, hints, hover
			redraw()
		end
	end


	-- Where and why the game refuses the path, as far as that can be told. The game only names kinds
	-- of faults ("Collision", "Too Much Curvature") and the things in the way, never the place. So the
	-- places are found here: where the things in the way are nearest to the path, the path's own
	-- tightest curve and steepest stretch, and failing all that its crossings on the ground.
	-- Each { x, y, z, span (the waypoint its section starts at), edge (of the plan), text }.
	local function faults()
		local plan = currentPlan()
		local info = S.info
		if plan == nil or info == nil or #info.messages == 0 or #plan.edges == 0 then return {} end
		local key = S.version .. "|" .. tostring(S.infoKey)
		if S.faultKey == key then return S.faults end
		local out = {}
		local ok, err = pcall(function()
			local said = string.lower(table.concat(info.messages, " "))
			local function middle(k)
				local e = plan.edges[k]
				local a, b = plan.nodes[e.n0], plan.nodes[e.n1]
				local q = geo.edgeAt(a, e.t0, b, e.t1, 0.5)
				return q.x, q.y, q.z
			end
			local function add(k, x, y, z, text)
				out[#out + 1] = { x = x, y = y, z = z, span = plan.edges[k].span, edge = k, text = text }
			end
			-- What is in the way: at the piece of the path nearest to it.
			local named = {}
			for _, id in ipairs(info.entities or {}) do
				local spots, what = {}, tr("something")
				local edge = component(id, "BASE_EDGE")
				local node = edge == nil and component(id, "BASE_NODE") or nil
				if edge ~= nil then
					local p0, t0, p1, t1 = edgeCurve(edge)
					if p0 ~= nil then
						for j = 0, 8 do spots[#spots + 1] = geo.edgeAt(p0, t0, p1, t1, j / 8) end
					end
					local types = api.type.enum.BaseEdgeType
					if edge.type == types.BRIDGE then
						what = tr("a bridge")
					elseif edge.type == types.TUNNEL then
						what = tr("a tunnel")
					elseif isTrack(edge) then
						what = tr("a track")
					else
						what = tr("a street")
					end
				elseif node ~= nil then
					spots[1] = plain(node.position)
					what = tr("a junction")
				else
					pcall(function()
						local box = component(id, "BOUNDING_VOLUME").bbox
						spots[1] = { x = (box.min.x + box.max.x) / 2, y = (box.min.y + box.max.y) / 2, z = (box.min.z + box.max.z) / 2 }
						what = tr("a building or object")
					end)
				end
				local best, bestD, at
				for _, spot in ipairs(spots) do
					for _, piece in ipairs(plan.pieces) do
						local mx, my = (piece.x0 + piece.x1) / 2, (piece.y0 + piece.y1) / 2
						local d = (mx - spot.x) ^ 2 + (my - spot.y) ^ 2
						if bestD == nil or d < bestD then best, bestD, at = piece, d, { x = mx, y = my, z = (piece.z0 + piece.z1) / 2 } end
					end
				end
				-- One mark for each kind of thing on each edge of the path.
				if best ~= nil and not named[best.edge .. what] then
					named[best.edge .. what] = true
					add(best.edge, at.x, at.y, at.z, string.format(tr("%s is in the way"), what))
				end
			end
			-- The path's own curves, against what the track needs.
			local least
			pcall(function()
				local _, template = trackTemplate()
				least = template.minCurveRadius
			end)
			local tight, steep
			for k, e in ipairs(plan.edges) do
				if tight == nil or e.radius < plan.edges[tight].radius then tight = k end
				if steep == nil or e.maxSlope > plan.edges[steep].maxSlope then steep = k end
			end
			local curved = false
			if type(least) == "number" then
				local worst, spans = {}, {}
				for k, e in ipairs(plan.edges) do
					if e.radius < least then
						if worst[e.span] == nil then spans[#spans + 1] = e.span end
						if worst[e.span] == nil or e.radius < plan.edges[worst[e.span]].radius then worst[e.span] = k end
					end
				end
				for _, span in ipairs(spans) do
					local k = worst[span]
					local has, unit = F.shownLength(plan.edges[k].radius)
					local x, y, z = middle(k)
					add(k, x, y, z, string.format(tr("curve too tight: %.0f %s, this track needs %.0f %s"), has, unit, (F.shownLength(least)), unit))
					curved = true
				end
			end
			if not curved and plan.edges[tight].radius < math.huge
				and (string.find(said, "curvature", 1, true) or string.find(said, "mmung", 1, true) or string.find(said, "kurve", 1, true)) then
				local has, unit = F.shownLength(plan.edges[tight].radius)
				local x, y, z = middle(tight)
				add(tight, x, y, z, string.format(tr("the tightest curve: %.0f %s"), has, unit))
			end
			-- Its steepest stretch, when the game speaks of the slope or nothing else was found.
			local slope = string.find(said, "incline", 1, true) or string.find(said, "slope", 1, true) or string.find(said, "steigung", 1, true)
			if slope or (#out == 0 and plan.edges[steep].maxSlope > slopeLimit() + 1e-4) then
				local x, y, z = middle(steep)
				add(steep, x, y, z, string.format(tr("the steepest stretch: %.1f %%"), plan.edges[steep].maxSlope * 100))
			end
			-- Nothing named and nothing found: the game is most particular about crossings.
			if #out == 0 then
				for k, e in ipairs(plan.edges) do
					local node = plan.nodes[e.n1]
					if node.crossing ~= nil then
						add(k, node.x, node.y, node.z, tr("the game refuses this crossing and gives no reason: try another place or angle, or a bridge"))
					end
				end
			end
		end)
		if not ok then warn("search for the fault failed: " .. tostring(err)) end
		table.sort(out, function(a, b) return a.edge < b.edge end)
		S.faultKey, S.faults = key, out
		return out
	end

	B.build, B.refreshPreview, B.takeProposalData, B.refreshHints = build, refreshPreview, takeProposalData, refreshHints
	B.faults = faults
end
