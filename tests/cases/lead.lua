-- The lead: the path that runs on to the cursor while it is drawn.
-- the lead: while a path is drawn, it runs on to the cursor; a right click in the open stops that
do
	exports.lead(true)
	local eye = world.eye
	world.eye = { x = 400, y = 7600, z = 500 }
	byKey.tpp_clear.onChangeFn(1)
	click(0, 8000)
	world.cursor = { x = 300, y = 8000, z = 100 }; frame()
	local on, at = exports.leading()
	check(on and at == 2, "lead: after the first waypoint the path runs to the cursor")
	check(string.find(tip(), "1 waypoints", 1, true) ~= nil, "lead: it is not counted as a waypoint (" .. tip() .. ")")
	check(string.find(hint(), "300 m", 1, true) ~= nil and string.find(hint(), "Right click: stop drawing", 1, true) ~= nil, "lead: length to the cursor, and how to stop (" .. hint() .. ")")
	world.cursor = { x = 500, y = 8000, z = 100 }; frame()
	check(string.find(hint(), "500 m", 1, true) ~= nil, "lead: follows the cursor (" .. hint() .. ")")
	click(500, 8000)
	world.cursor = { x = 800, y = 8100, z = 100 }; frame()
	on, at = exports.leading()
	check(on and at == 3 and string.find(tip(), "2 waypoints", 1, true) ~= nil, "lead: goes on from the waypoint just set")
	-- only what is set is built
	local sentBefore = #world.sent
	byKey.tpp_build.onChangeFn(1)
	local sp = world.sent[#world.sent].cmd.proposal.streetProposal
	local far = 0
	for _, e in ipairs(sp.edgesToAdd) do far = math.max(far, e.comp.position1.x, e.comp.position0.x) end
	check(#world.sent == sentBefore + 1 and near(far, 500, 1e-6), "lead: the build ends at the last waypoint set (" .. far .. ")")
	world.sent[#world.sent].callback({ resultProposalData = { errorState = { messages = { "x" } } } }, false)
	frame()
	on, at = exports.leading()
	check(not on and at == nil, "lead: gone after the build")
	-- While nothing is drawn a click in the open sets nothing. The button at the last waypoint takes
	-- drawing up again; a right click in the open stops it and removes nothing.
	click(800, 8100)
	check(string.find(tip(), "2 waypoints", 1, true) ~= nil, "not drawing: a click in the open sets no waypoint (" .. tip() .. ")")
	local go = exports.pathControls()
	check(go ~= nil and go.continue ~= nil and go.build ~= nil and near(go.continue.z, go.build.z, 1e-6) and near(go.cancel.z, go.build.z, 1e-6),
		"continue: a button in one level row with build and cancel")
	world.cursor = aim(go.continue.x, go.continue.y, go.continue.z); frame()
	check(string.find(hint(), "go on drawing", 1, true) ~= nil, "continue: says what it does (" .. hint() .. ")")
	mouse(T.Pressed, 0); mouse(T.Released, 0)
	check(exports.leading() == true and exports.pathControls().continue == nil and string.find(tip(), "2 waypoints", 1, true) ~= nil,
		"continue: takes drawing up again, sets nothing itself, and is gone while drawing")
	-- While drawing, the section that comes next can be given its kind and shape before its end is
	-- set: its two buttons stand at the last waypoint, in the row of the others.
	do
		local c = exports.spanControls()
		local row = exports.pathControls()
		check(c.span2 ~= nil and c.shape2 ~= nil and near(c.span2.z, c.shape2.z, 1e-6) and near(c.span2.z, row.build.z, 1e-6) and c.span2.x < c.shape2.x,
			"next section: its two buttons at the last waypoint, in one level row with build and discard")
		world.cursor = aim(c.span2.x, c.span2.y, c.span2.z); frame()
		check(string.find(hint(), "for the section you draw next", 1, true) ~= nil, "next section: the button says so (" .. hint() .. ")")
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		local m = exports.menuControls()
		check(m["pick:bridge"] ~= nil, "next section: a click opens its menu, though the section has no end yet")
		world.cursor = aim(m["pick:bridge"].x, m["pick:bridge"].y, m["pick:bridge"].z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		check(exports.section(2) == "bridge" and string.find(tip(), "2 waypoints", 1, true) ~= nil, "next section: chosen as a bridge, and no waypoint is set by that")
		c = exports.spanControls()
		world.cursor = aim(c.shape2.x, c.shape2.y, c.shape2.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		m = exports.menuControls()
		world.cursor = aim(m["pick:straight"].x, m["pick:straight"].y, m["pick:straight"].z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		check(select(2, exports.section(2)) == "straight", "next section: and straight")
		-- the path to the cursor is drawn so, and the click that sets its end keeps it
		world.cursor = { x = 900, y = 8000, z = 100 }; frame()
		check(exports.leading() == true and select(2, exports.leading()) == 3 and string.find(tip(), "Bridge 400 m", 1, true) ~= nil, "next section: the path to the cursor is a bridge (" .. tip() .. ")")
		click(900, 8000)
		check(string.find(tip(), "3 waypoints", 1, true) ~= nil and exports.section(2) == "bridge" and select(2, exports.section(2)) == "straight", "next section: set, it is the bridge that was chosen")
		check(exports.section(3) == "bridge" and select(2, exports.section(3)) == "straight", "next section: the one after it starts as what was chosen last")
		-- straight after straight is one line: the path to the cursor stays on the line of the section before
		world.cursor = { x = 1300, y = 8300, z = 100 }; frame()
		do
			local nodes = exports.plan().nodes
			local a, b, e
			for _, node in ipairs(nodes) do
				if node.waypoint == 2 then a = node elseif node.waypoint == 3 then b = node end
			end
			e = nodes[#nodes]
			local cross = (b.x - a.x) * (e.y - a.y) - (b.y - a.y) * (e.x - a.x)
			local along = (b.x - a.x) * (e.x - b.x) + (b.y - a.y) * (e.y - b.y)
			check(select(2, exports.leading()) == 4 and math.abs(cross) < 0.5 and along > 0, "next section: a straight after a straight runs on in its line (" .. cross .. ")")
			check(string.find(tip(), "Two straight", 1, true) == nil, "next section: no kink between them")
		end
		-- chosen and then not drawn: a right click in the open stops drawing, and the choice goes with it
		c = exports.spanControls()
		world.cursor = aim(c.span3.x, c.span3.y, c.span3.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		m = exports.menuControls()
		world.cursor = aim(m["pick:tunnel"].x, m["pick:tunnel"].y, m["pick:tunnel"].z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		check(exports.section(3) == "tunnel", "next section: a tunnel is chosen")
		world.cursor = { x = 1200, y = 8200, z = 100 }; frame()
		elapse(0.07)
		mouse(T.PressedOutside, 2, 10, 10); mouse(T.Clicked, 2, 10, 10); mouse(T.Released, 2, 10, 10)
		check(exports.leading() == false and exports.section(3) == "ground" and exports.spanControls().span3 == nil, "next section: not drawn after all, the choice is gone and so are the buttons")
		-- back to two waypoints and drawing, as the checks after this expect
		world.cursor = aim(900, 8000, 100); frame()
		elapse(0.07)
		mouse(T.PressedOutside, 2, 10, 10); mouse(T.Clicked, 2, 10, 10); mouse(T.Released, 2, 10, 10)
		choose(1, "ground"); choose(1, "curve")
		local again = exports.pathControls().continue
		world.cursor = aim(again.x, again.y, again.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0)
		check(string.find(tip(), "2 waypoints", 1, true) ~= nil and exports.leading() == true, "next section: (two waypoints and drawing again)")
	end
	-- rings on existing tracks show only while a waypoint is about to be set
	do
		local function wait()
			elapse(0.15)
			frame(); frame()
		end
		world.nodes[120] = { position = { x = 700, y = 8050, z = 100 } }
		world.nodes[121] = { position = { x = 800, y = 8050, z = 100 } }
		world.edges[90] = { roadType = 1, type = 0, node0 = 120, node1 = 121, objects = {}, tangent0 = { x = 100, y = 0, z = 0 }, tangent1 = { x = 100, y = 0, z = 0 } }
		world.cursor = { x = 702, y = 8052, z = 100 }
		wait()
		local hints, hover = exports.hints()
		check(#hints > 0 and hover ~= nil, "hints: while drawing, the track node near the cursor shows")
		mouse(T.PressedOutside, 2, 10, 10); mouse(T.Clicked, 2, 10, 10); mouse(T.Released, 2, 10, 10)
		wait()
		hints, hover = exports.hints()
		check(exports.leading() == false and #hints == 0 and hover == nil, "hints: none while nothing is being drawn")
		local again = exports.pathControls().continue
		world.cursor = aim(again.x, again.y, again.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0)
		world.cursor = { x = 702, y = 8052, z = 100 }
		wait()
		hints = exports.hints()
		check(exports.leading() == true and #hints > 0, "hints: back with the drawing")
		world.edges[90], world.nodes[120], world.nodes[121] = nil, nil, nil
		wait()
	end
	-- close to the last waypoint the path does not lead to the cursor yet
	world.cursor = { x = 502, y = 8002, z = 100 }; frame()
	on, at = exports.leading()
	check(on and at == nil, "lead: not yet close to the last waypoint, where its buttons are")
	world.cursor = { x = 800, y = 8100, z = 100 }; frame()
	on, at = exports.leading()
	check(on and at == 3, "lead: farther away it is there")
	click(800, 8100)
	world.cursor = { x = 1000, y = 8300, z = 100 }; frame()
	on, at = exports.leading()
	check(on and at == 4, "lead: goes on from the waypoint just set")
	mouse(T.PressedOutside, 2, 10, 10)
	check(mouse(T.Clicked, 2, 10, 10) == true, "lead: the right click that stops drawing is consumed")
	mouse(T.Released, 2, 10, 10)
	on, at = exports.leading()
	check(not on and at == nil and string.find(tip(), "3 waypoints", 1, true) ~= nil, "lead: a right click in the open stops drawing and keeps the waypoints (" .. tip() .. ")")
	mouse(T.PressedOutside, 2, 10, 10)
	check(mouse(T.Clicked, 2, 10, 10) == true and mouse(T.Released, 2, 10, 10) == true, "right click in the open, not drawing: kept from the game, which would close the tool")
	mouse(T.PressedOutside, 2, 10, 10)
	check(mouse(T.Released, 2, 300, 10) ~= true, "right drag: left to the game")
	check(string.find(tip(), "3 waypoints", 1, true) ~= nil, "right click in the open, not drawing: removes nothing")
	world.cursor = { x = 1200, y = 8300, z = 100 }; frame()
	check(string.find(hint(), "stop drawing", 1, true) == nil, "lead: stays away while the cursor moves on")
	-- the cursor on a waypoint shows its buttons; the bin takes the waypoint out
	world.cursor = aim(500, 8000, 100); frame()
	local c = exports.pointControls()
	check(c ~= nil and c.remove ~= nil and c.handle ~= nil and near(c.handle.x, 500, 8), "hover: the waypoint under the cursor shows its buttons")
	check(near(c.remove.z, c.handle.z, 1e-6) and c.remove.x < c.handle.x, "remove: left of the handle, in one level row")
	world.cursor = aim(c.remove.x, c.remove.y, c.remove.z); frame()
	check(string.find(hint(), "remove this waypoint", 1, true) ~= nil, "remove: says what it does (" .. hint() .. ")")
	mouse(T.Pressed, 0); mouse(T.Released, 0)
	check(string.find(tip(), "2 waypoints", 1, true) ~= nil, "remove: the button takes the waypoint out (" .. tip() .. ")")
	on = exports.leading()
	check(not on, "remove: does not take drawing up")
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
	exports.lead(false)
end
