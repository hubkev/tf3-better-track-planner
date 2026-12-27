-- Starting from a bridge or a tunnel, and docking by the line of sight.
-- A path that starts from a bridge or a tunnel: its first section is a bridge or a tunnel as well.
if rawget(_G, "SCENE") == nil then
	local eye = world.eye
	world.eye = { x = 400, y = 18600, z = 500 }
	exports.lead(true)
	-- a click on a place above the ground: the cursor is on the ground behind it
	local function clickAt(x, y, z)
		local g = aim(x, y, z)
		click(g.x, g.y)
	end
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[90] = { position = { x = 0, y = 19000, z = 112 } }
	world.nodes[91] = { position = { x = 400, y = 19000, z = 112 } }
	world.edges[62] = { roadType = 1, type = 1, node0 = 90, node1 = 91, objects = {}, typeIndex = 0, tangent0 = { x = 400, y = 0, z = 0 }, tangent1 = { x = 400, y = 0, z = 0 } }
	-- from the open end of a bridge
	clickAt(400, 19000, 112)
	click(800, 19000)
	local pts = exports.points()
	check(pts[1].snap ~= nil and pts[1].seg == "bridge", "start kind: from the end of a bridge the first section is a bridge (" .. tostring(pts[1].seg) .. ")")
	check(pts[2].seg == nil, "start kind: the section after it starts on the ground (" .. tostring(pts[2].seg) .. ")")
	check(pts[2].z ~= nil and near(pts[2].z, 112), "start kind: the bridge goes on level, the next waypoint is at the height of the track (" .. tostring(pts[2].z) .. ")")
	click(1200, 19000)
	check(near(exports.points()[3].z or 0, 112), "start kind: and the one after it, as after any raised waypoint")
	-- made the ground by hand, the next waypoint is on the ground as ever
	byKey.tpp_clear.onChangeFn(1)
	clickAt(400, 19000, 112)
	exports.setSpan(1, "ground")
	click(800, 19000)
	check(exports.points()[2].z == nil, "start kind: a first section made the ground by hand comes down to the ground")
	-- chosen otherwise, it is a choice like any other and stays chosen for the next section
	byKey.tpp_clear.onChangeFn(1)
	clickAt(400, 19000, 112)
	exports.setSpan(1, "tunnel")
	click(800, 19000)
	pts = exports.points()
	check(pts[1].seg == "tunnel" and pts[2].seg == "tunnel", "start kind: a kind chosen for the first section stays chosen (" .. tostring(pts[1].seg) .. " " .. tostring(pts[2].seg) .. ")")
	-- from the middle of a tunnel
	byKey.tpp_clear.onChangeFn(1)
	world.edges[62].type = 2
	clickAt(200, 19000, 112)
	click(200, 19400)
	pts = exports.points()
	check(pts[1].snap ~= nil and pts[1].snap.kind == "edge" and pts[1].seg == "tunnel", "start kind: from the middle of a tunnel the first section is a tunnel (" .. tostring(pts[1].seg) .. ")")
	-- from a track on the ground, and where a bridge meets the ground
	byKey.tpp_clear.onChangeFn(1)
	world.edges[62].type = 0
	clickAt(400, 19000, 112)
	check(exports.points()[1].seg == nil, "start kind: from a track on the ground the first section is on the ground")
	click(400, 19400)
	check(exports.points()[2].z == nil, "start kind: and the next waypoint is on the ground")
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[92] = { position = { x = 800, y = 19000, z = 112 } }
	world.edges[63] = { roadType = 1, type = 1, node0 = 91, node1 = 92, objects = {}, typeIndex = 0, tangent0 = { x = 400, y = 0, z = 0 }, tangent1 = { x = 400, y = 0, z = 0 } }
	clickAt(400, 19000, 112)
	check(exports.points()[1].snap ~= nil and exports.points()[1].seg == nil, "start kind: where a bridge meets a track on the ground the first section is on the ground")
	-- a path that only ends on a bridge takes nothing over
	byKey.tpp_clear.onChangeFn(1)
	click(1200, 19400)
	clickAt(800, 19000, 112)
	pts = exports.points()
	check(pts[1].seg == nil and pts[2].snap ~= nil and pts[2].seg == nil, "start kind: a path that ends on a bridge takes nothing over")
	-- The line of sight: a track on a bridge is where it is seen, not over the place on the ground
	-- that the cursor is on.
	byKey.tpp_clear.onChangeFn(1)
	clickAt(800, 19000, 112)
	pts = exports.points()
	check(pts[1].snap ~= nil and pts[1].snap.node == 92 and near(pts[1].x, 800, 0.5) and near(pts[1].y, 19000, 0.5) and near(pts[1].aim or 0, 112, 0.5),
		"sight: pointed at the end of a bridge, the waypoint docks there (" .. tostring(pts[1].x) .. " " .. tostring(pts[1].y) .. " " .. tostring(pts[1].aim) .. ")")
	byKey.tpp_clear.onChangeFn(1)
	click(800, 19000)
	pts = exports.points()
	check(pts[1].snap == nil and pts[1].aim == nil and near(pts[1].x, 800) and near(pts[1].y, 19000), "sight: pointed at the ground under the bridge, it holds on to nothing")
	-- a track on the ground that passes under the bridge is taken where the cursor is on the ground
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[93] = { position = { x = 600, y = 18800, z = 100 } }
	world.nodes[94] = { position = { x = 600, y = 19200, z = 100 } }
	world.edges[64] = { roadType = 1, type = 0, node0 = 93, node1 = 94, objects = {}, typeIndex = 0, tangent0 = { x = 0, y = 400, z = 0 }, tangent1 = { x = 0, y = 400, z = 0 } }
	click(600, 19000)
	pts = exports.points()
	check(pts[1].snap ~= nil and pts[1].snap.edge == 64 and pts[1].aim == nil, "sight: under the bridge, the track on the ground is taken (" .. tostring(pts[1].snap and pts[1].snap.edge) .. ")")
	byKey.tpp_clear.onChangeFn(1)
	clickAt(600, 19000, 112)
	pts = exports.points()
	check(pts[1].snap ~= nil and pts[1].snap.edge == 63, "sight: above it, the track on the bridge is taken (" .. tostring(pts[1].snap and pts[1].snap.edge) .. ")")
	-- the waypoint that follows the cursor docks the same way
	byKey.tpp_clear.onChangeFn(1)
	click(1200, 19400)
	world.cursor = aim(800, 19000, 112); frame()
	pts = exports.points()
	check(pts[2] ~= nil and pts[2].lead and pts[2].snap ~= nil and pts[2].snap.node == 92, "sight: the path to the cursor docks on the bridge it points at")
	world.cursor = { x = 800, y = 19000, z = 100 }; frame()
	pts = exports.points()
	check(pts[2] ~= nil and pts[2].lead and pts[2].snap == nil, "sight: and not on the bridge above the place on the ground")
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[90], world.nodes[91], world.nodes[92], world.edges[62], world.edges[63] = nil, nil, nil, nil, nil
	world.nodes[93], world.nodes[94], world.edges[64] = nil, nil, nil
	world.eye = eye
end
