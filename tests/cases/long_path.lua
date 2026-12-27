-- A long path: the mod's own work is timed and paced. The slowest of the files.
-- A long path: how long the mod's own work takes, and that it holds back when that is long.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 4000, y = 19000, z = 3000 }
	exports.lead(false)
	for i = 0, 39 do
		local c0 = os.clock()
		click(i * 200, 20000 + (i % 2) * 150)
		if os.getenv("BTP_TIMES") then realPrint(string.format("  click %d: %.0f ms (plan %.1f, drawing %.1f)", i + 1, (os.clock() - c0) * 1000, (exports.perf().last.plan or 0) * 1000, (exports.perf().last.drawing or 0) * 1000)) end
	end
	world.cursor = nil; frame()
	check(string.find(tip(), "40 waypoints", 1, true) ~= nil, "perf: (a path of 40 waypoints)")
	-- a waypoint in its middle is dragged, frame by frame
	exports.pace(true)
	world.cursor = { x = 4000, y = 20000, z = 100 }
	mouse(T.Pressed, 0)
	frame()
	exports.perf().sum, exports.perf().count, exports.perf().held = {}, {}, 0
	local t1 = os.clock()
	for k = 1, 60 do
		world.cursor = { x = 4000 + k, y = 20000 - k * 3, z = 100 }
		frame()
	end
	local perf = exports.perf()
	realPrint(string.format("  long path: 40 waypoints, %d pieces, %d lines | plan %.1f ms x%d, drawing %.1f ms x%d | 60 frames in %.0f ms, held back %d",
		#exports.plan().edges, perf.lines or 0, (perf.sum.plan or 0) / math.max(1, perf.count.plan or 0) * 1000, perf.count.plan or 0,
		(perf.sum.drawing or 0) / math.max(1, perf.count.drawing or 0) * 1000, perf.count.drawing or 0, (os.clock() - t1) * 1000, perf.held or 0))
	check(perf.last.plan ~= nil and perf.last.drawing ~= nil, "perf: planning and drawing are timed")
	check((perf.held or 0) > 0, "perf: on a long path a dragged waypoint is not planned anew in every frame")
	mouse(T.Released, 0); frame()
	local at
	for _, node in ipairs(exports.plan().nodes) do if node.waypoint == 21 then at = node end end
	check(at ~= nil and near(at.x, 4060, 0.01) and near(at.y, 19820, 0.01), "perf: and it is where the mouse let it go (" .. tostring(at and at.x) .. ", " .. tostring(at and at.y) .. ")")
	exports.pace(false)
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
end
