-- Drawing on from a raised waypoint, and docking at switches, open ends and signals.
-- Drawing on from a raised waypoint keeps its height; a button at that waypoint puts the next one on the ground.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 300, y = 14800, z = 1500 }
	exports.lead(true)
	click(0, 15000); click(300, 15000)
	check(exports.pathControls().drop == nil, "down: no button at a waypoint on the ground")
	byKey.tpp_raise.onChangeFn(1); byKey.tpp_raise.onChangeFn(1)
	frame()
	local row = exports.pathControls()
	check(row.drop ~= nil and near(row.drop.z, row.build.z, 1e-6), "down: a button in the row at a raised waypoint, while drawing")
	world.cursor = { x = 700, y = 15000, z = 100 }; frame()
	local nodes = exports.plan().nodes
	local up = nodes[#nodes].z
	check(up > 100.5, "down: (the path to the cursor keeps the height: " .. up .. ")")
	row = exports.pathControls()
	world.cursor = aim(row.drop.x, row.drop.y, row.drop.z); frame()
	check(string.find(hint(), "on the ground", 1, true) ~= nil, "down: the button says what it does (" .. hint() .. ")")
	mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
	check(string.find(tip(), "2 waypoints", 1, true) ~= nil and exports.leading() == true, "down: a click sets nothing and drawing goes on")
	world.cursor = { x = 700, y = 15000, z = 100 }; frame()
	nodes = exports.plan().nodes
	check(near(nodes[#nodes].z, 100, 0.01), "down: the path to the cursor comes down to the ground (" .. nodes[#nodes].z .. ")")
	click(700, 15000)
	nodes = exports.plan().nodes
	check(string.find(tip(), "3 waypoints", 1, true) ~= nil and near(nodes[#nodes].z, 100, 0.01) and exports.pathControls().drop == nil, "down: set, the waypoint is on the ground, and the button is gone")
	exports.lead(false)
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
end

-- Docking: beside a switch the next track, and of two nodes close together the open end.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 3000, y = 15800, z = 600 }
	local function track(id, a, b)
		world.edges[id] = { roadType = 1, type = 0, node0 = a, node1 = b, objects = {},
			tangent0 = { x = world.nodes[b].position.x - world.nodes[a].position.x, y = 0, z = 0 },
			tangent1 = { x = world.nodes[b].position.x - world.nodes[a].position.x, y = 0, z = 0 } }
	end
	-- one track with a node in its middle (the switch), and a second track 5 m beside it without one there
	world.nodes[400] = { position = { x = 2900, y = 16000, z = 100 } }
	world.nodes[401] = { position = { x = 3000, y = 16000, z = 100 } }
	world.nodes[402] = { position = { x = 3100, y = 16000, z = 100 } }
	world.nodes[403] = { position = { x = 2900, y = 16005, z = 100 } }
	world.nodes[404] = { position = { x = 3100, y = 16005, z = 100 } }
	track(390, 400, 401); track(391, 401, 402); track(392, 403, 404)
	exports.lead(false)
	click(3000, 16005)
	check(string.find(details(frame()), "Waypoint 1: docked", 1, true) ~= nil, "dock: on the track beside a switch the waypoint docks")
	click(3050, 16200)
	local first = exports.plan().nodes[1]
	check(near(first.y, 16005, 0.01) and near(first.x, 3000, 0.01), "dock: to that track, not to the switch 5 m away (" .. first.x .. ", " .. first.y .. ")")
	byKey.tpp_clear.onChangeFn(1)
	click(3001, 16001)
	click(3050, 15800)
	first = exports.plan().nodes[1]
	check(near(first.y, 16000, 0.01) and near(first.x, 3000, 0.01), "dock: near the switch on its own track, to the switch")
	byKey.tpp_clear.onChangeFn(1)
	-- the end of a station's track: a node and, 4 m on, the open end
	world.nodes[410] = { position = { x = 2900, y = 16100, z = 100 } }
	world.nodes[411] = { position = { x = 3000, y = 16100, z = 100 } }
	world.nodes[412] = { position = { x = 3004, y = 16100, z = 100 } }
	track(395, 410, 411); track(396, 411, 412)
	click(3001.5, 16100.5)
	click(3100, 16150)
	first = exports.plan().nodes[1]
	check(near(first.x, 3004, 0.01), "dock: of two nodes close together, to the open end (" .. first.x .. ")")
	byKey.tpp_clear.onChangeFn(1)
	click(2998, 16100.5)
	click(3000, 16300)
	first = exports.plan().nodes[1]
	check(near(first.x, 3000, 0.01), "dock: clearly nearer to the other node, to that one (" .. first.x .. ")")
	byKey.tpp_clear.onChangeFn(1)
	for _, id in ipairs({ 390, 391, 392, 395, 396 }) do world.edges[id] = nil end
	for id = 400, 412 do world.nodes[id] = nil end
	world.eye = eye
end

-- A dock on a track keeps a little distance to the signals of that track.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye, objects = world.eye, world.objects
	world.eye = { x = 3000, y = 16800, z = 600 }
	world.nodes[420] = { position = { x = 2900, y = 17000, z = 100 } }
	world.nodes[421] = { position = { x = 3100, y = 17000, z = 100 } }
	world.edges[397] = { roadType = 1, type = 0, node0 = 420, node1 = 421, objects = { { 520, 2 } },
		tangent0 = { x = 200, y = 0, z = 0 }, tangent1 = { x = 200, y = 0, z = 0 } }
	world.objects = { [520] = { object = { param = 0.5 }, list = { signals = { { type = 0 } } } } }
	exports.lead(false)
	-- right at the signal, a little after it: the dock is 4.4 m after it
	click(3001, 17000)
	click(3050, 17200)
	local first = exports.plan().nodes[1]
	check(near(first.y, 17000, 0.01) and near(first.x, 3004.4, 0.05), "signal: a dock right after a signal keeps its distance (" .. first.x .. ")")
	byKey.tpp_clear.onChangeFn(1)
	click(2999, 17000)
	click(2950, 17200)
	first = exports.plan().nodes[1]
	check(near(first.x, 2995.6, 0.05), "signal: and one right before it, on its side (" .. first.x .. ")")
	byKey.tpp_clear.onChangeFn(1)
	-- away from the signal the dock is where the cursor is
	click(3030, 17000)
	click(3050, 17200)
	first = exports.plan().nodes[1]
	check(near(first.x, 3030, 0.05), "signal: away from it the dock is under the cursor (" .. first.x .. ")")
	byKey.tpp_clear.onChangeFn(1)
	world.edges[397], world.nodes[420], world.nodes[421] = nil, nil, nil
	world.objects, world.eye = objects, eye
end
