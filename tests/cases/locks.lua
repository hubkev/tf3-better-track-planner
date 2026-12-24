-- Locked sections.
-- A locked section stays as it is, whatever happens to the rest of the path.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 300, y = 11200, z = 1500 }
	-- the nodes of the path up to waypoint `last`, as text
	local function shapeUpTo(last)
		local out = {}
		for _, node in ipairs(exports.plan().nodes) do
			out[#out + 1] = string.format("%.2f %.2f %.2f %.3f %.3f %.4f", node.x, node.y, node.z, node.dx, node.dy, node.slope)
			if node.waypoint == last then break end
		end
		return table.concat(out, "|")
	end
	local function press(c)
		world.cursor = aim(c.x, c.y, c.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
	end
	click(0, 11000); click(300, 11100); click(600, 11000)
	frame()
	local c = exports.spanControls()
	check(c.span1 ~= nil and c.shape1 ~= nil and c.lock1 ~= nil and near(c.span1.z, c.lock1.z, 1e-6) and near(c.shape1.z, c.lock1.z, 1e-6)
		and near(c.shape1.x * 2, c.span1.x + c.lock1.x, 1e-6) and near(c.shape1.y * 2, c.span1.y + c.lock1.y, 1e-6)
		and math.abs(c.lock1.x - c.span1.x) + math.abs(c.lock1.y - c.span1.y) > 1, "lock: its button stands beside the two others, in one level row")
	world.cursor = aim(c.lock1.x, c.lock1.y, c.lock1.z); frame()
	check(string.find(hint(), "lock this section", 1, true) ~= nil, "lock: the button says what it does (" .. hint() .. ")")
	local free = shapeUpTo(2)
	press(c.lock1)
	check(exports.lock(1) == true and exports.lock(2) == false, "lock: a click locks the section")
	check(shapeUpTo(2) == free, "lock: locking changes nothing")
	c = exports.spanControls()
	check(c.lock1 ~= nil and c.span1 ~= nil and c.shape1 ~= nil, "lock: a locked section keeps its buttons")
	-- the next waypoint is dragged far away: the locked section is as before, the free one is not
	local freeAll = shapeUpTo(3)
	world.cursor = { x = 600, y = 11000, z = 100 }
	mouse(T.Pressed, 0)
	world.cursor = { x = 500, y = 11500, z = 100 }; frame()
	mouse(T.Released, 0); frame()
	check(shapeUpTo(2) == free and shapeUpTo(3) ~= freeAll, "lock: the section stays when the next waypoint moves")
	-- a waypoint set after it, a bridge beside it, a height: still as before
	click(900, 11600)
	choose(2, "bridge")
	check(exports.section(2) == "bridge" and shapeUpTo(2) == free, "lock: and when the section after it becomes a bridge")
	choose(2, "ground")
	-- The lock keeps a section from what happens elsewhere. The section itself can still be changed.
	do
		local function line(first, last)
			local out, on = {}, false
			for _, node in ipairs(exports.plan().nodes) do
				if node.waypoint == first then on = true end
				if on then out[#out + 1] = string.format("%.2f %.2f %.3f %.3f", node.x, node.y, node.dx, node.dy) end
				if node.waypoint == last then break end
			end
			return table.concat(out, "|")
		end
		local function tightest(span)
			local least
			for _, edge in ipairs(exports.plan().edges) do
				if edge.span == span and (least == nil or edge.radius < least) then least = edge.radius end
			end
			return least
		end
		-- its kind: the line stays, only the heights follow
		local flat = line(1, 2)
		choose(1, "bridge")
		check(exports.section(1) == "bridge" and exports.lock(1) == true and line(1, 2) == flat, "lock: a locked section becomes a bridge on the same line")
		choose(1, "ground")
		check(exports.section(1) == "ground" and shapeUpTo(2) == free, "lock: and the ground again, as it was")
		exports.lock(2, true); exports.lock(3, true)
		-- a waypoint between two locked sections moves: they follow, the rest stays, the locks stay
		local last = line(3, 4)
		world.cursor = { x = 300, y = 11100, z = 100 }
		mouse(T.Pressed, 0)
		world.cursor = { x = 300, y = 11250, z = 100 }; frame()
		mouse(T.Released, 0); frame()
		local moved = exports.plan().nodes
		local at2
		for _, node in ipairs(moved) do if node.waypoint == 2 then at2 = node end end
		check(near(at2.y, 11250, 0.01) and exports.lock(1) == true and exports.lock(2) == true, "lock: a waypoint of locked sections can be moved, and they stay locked")
		check(line(3, 4) == last, "lock: the section beyond them stays as it is")
		check(exports.pointControls() ~= nil and exports.pointControls().remove ~= nil, "lock: such a waypoint has its buttons")
		-- a click on it without moving it changes nothing
		local still = shapeUpTo(4)
		world.cursor = { x = 300, y = 11250, z = 100 }
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		check(shapeUpTo(4) == still, "lock: a click on such a waypoint changes nothing")
		-- its shape: straight between its two waypoints, and locked as that
		choose(1, "straight")
		check(select(2, exports.section(1)) == "straight" and exports.lock(1) == true and tightest(1) > 1e5, "lock: a locked section becomes straight (" .. tostring(tightest(1)) .. ")")
		check(line(3, 4) == last, "lock: and the section two further on stays as it is")
		choose(1, "curve")
		-- a waypoint goes into a locked section: two locked sections
		local inside = {}
		for _, node in ipairs(exports.plan().nodes) do
			if node.waypoint == 2 then break end
			inside[#inside + 1] = node
		end
		local mid = inside[math.floor(#inside / 2) + 1]
		world.cursor = aim(mid.x, mid.y, mid.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		check(string.find(tip(), "5 waypoints", 1, true) ~= nil and exports.lock(1) == true and exports.lock(2) == true, "lock: a waypoint put into a locked section makes two locked ones")
		-- and a right click takes a waypoint of locked sections out
		elapse(0.07)
		world.cursor = { x = mid.x, y = mid.y, z = 100 }; frame()
		mouse(T.PressedOutside, 2, 10, 10); mouse(T.Clicked, 2, 10, 10); mouse(T.Released, 2, 10, 10)
		check(string.find(tip(), "4 waypoints", 1, true) ~= nil and exports.lock(1) == true, "lock: a right click takes such a waypoint out")
		exports.lock(2, false); exports.lock(3, false)
		exports.lock(1, true)
	end
	-- a menu keeps its order, and the row of what is in force lies on the button
	do
		choose(3, "straight"); choose(3, "tunnel")
		local function on(place, button)
			return place ~= nil and near(place.x, button.x, 1e-6) and near(place.y, button.y, 1e-6) and near(place.z, button.z, 1e-6)
		end
		hover(3, "shape")
		local order = exports.menuOrder()
		check(order[1] == "curve" and order[2] == "straight", "menu: the shapes keep their order (" .. table.concat(order, ", ") .. ")")
		check(on(exports.menuControls()["pick:straight"], exports.spanControls().shape3), "menu: the shape in force lies on the button")
		check(hint() == "Straight: a straight line between the two waypoints.", "menu: it opens with that choice under the cursor (" .. hint() .. ")")
		hover(3, "span")
		order = exports.menuOrder()
		check(order[1] == "ground" and order[2] == "bridge" and order[3] == "tunnel", "menu: and so do the kinds (" .. table.concat(order, ", ") .. ")")
		local m = exports.menuControls()
		check(on(m["pick:tunnel"], exports.spanControls().span3), "menu: the kind in force lies on the button")
		check(m["pick:ground"].z > m["pick:bridge"].z and m["pick:bridge"].z > m["pick:tunnel"].z, "menu: the others stand above it, in their order")
		-- each row is taken where it is drawn
		world.cursor = aim(m["pick:ground"].x, m["pick:ground"].y, m["pick:ground"].z)
		check(hint() == "Ground: the track lies on the terrain.", "menu: the row above the button is taken as what it shows (" .. hint() .. ")")
		exports.closeMenu()
		choose(3, "curve"); choose(3, "ground")
	end
	-- the lock off again: everything is free
	press(exports.spanControls().lock1)
	check(exports.lock(1) == false and exports.spanControls().span1 ~= nil, "lock: a click on the lock takes it off")
	check(shapeUpTo(2) ~= free, "lock: free again, the section follows its neighbours")
	-- two locked sections share a waypoint: taking one lock off leaves it held
	exports.lock(1, true); exports.lock(2, true)
	local both = shapeUpTo(3)
	exports.lock(1, false)
	world.cursor = { x = 0, y = 11000, z = 100 }
	mouse(T.Pressed, 0)
	world.cursor = { x = -100, y = 11300, z = 100 }; frame()
	mouse(T.Released, 0); frame()
	local now = shapeUpTo(3)
	local tailOf = function(s) return string.sub(s, -200) end
	check(tailOf(now) == tailOf(both) and now ~= both, "lock: the second section stays when the first is free again and changes")
	-- a locked bridge keeps its height
	byKey.tpp_clear.onChangeFn(1)
	click(0, 11000); click(300, 11100); click(600, 11000)
	choose(1, "bridge")
	exports.lock(1, true)
	local bridge = shapeUpTo(2)
	world.cursor = { x = 600, y = 11000, z = 100 }
	mouse(T.Pressed, 0)
	world.cursor = { x = 300, y = 11600, z = 100 }; frame()
	mouse(T.Released, 0); frame()
	check(shapeUpTo(2) == bridge, "lock: a locked bridge stays too")
	-- while drawing: locked as it is set, not as the path to the cursor bends it
	byKey.tpp_clear.onChangeFn(1)
	exports.lead(true)
	click(0, 11000); click(300, 11100)
	frame()
	local set = shapeUpTo(2)
	world.cursor = { x = 700, y = 10800, z = 100 }; frame()
	check(select(2, exports.leading()) == 3 and shapeUpTo(2) ~= set, "lock: (the path to the cursor bends the section before it)")
	press(exports.spanControls().lock1)
	check(exports.lock(1) == true and exports.leading() == true, "lock: locked while drawing, and drawing goes on")
	world.cursor = { x = 700, y = 10800, z = 100 }; frame()
	check(select(2, exports.leading()) == 3 and shapeUpTo(2) == set, "lock: the section is as it was set, whatever the cursor does")
	click(700, 10800)
	check(string.find(tip(), "3 waypoints", 1, true) ~= nil and shapeUpTo(2) == set, "lock: and when the next waypoint is set")
	-- the very first section too: one waypoint is set, and the section from it can be chosen
	byKey.tpp_clear.onChangeFn(1)
	click(0, 11000)
	frame()
	local first = exports.spanControls()
	check(first.span1 ~= nil and first.shape1 ~= nil and near(first.span1.z, first.shape1.z, 1e-6), "next section: the buttons stand at the first waypoint too")
	press(first.shape1)
	local m1 = exports.menuControls()
	check(m1["pick:straight"] ~= nil, "next section: the menu of the first section opens")
	press(m1["pick:straight"])
	check(select(2, exports.section(1)) == "straight" and exports.leading() == true and string.find(tip(), "1 waypoint", 1, true) ~= nil, "next section: the first section is chosen straight, nothing is set by that (" .. tip() .. ")")
	world.cursor = { x = 300, y = 11100, z = 100 }; frame()
	click(300, 11100)
	check(select(2, exports.section(1)) == "straight", "next section: and it is set straight")
	-- from a track the path leaves the way the track runs: a straight first section puts its end on that line
	byKey.tpp_clear.onChangeFn(1)
	world.nodes[220] = { position = { x = 0, y = 11000, z = 100 } }
	world.nodes[221] = { position = { x = -100, y = 11000, z = 100 } }
	world.edges[190] = { roadType = 1, type = 0, node0 = 221, node1 = 220, objects = {}, tangent0 = { x = 100, y = 0, z = 0 }, tangent1 = { x = 100, y = 0, z = 0 } }
	click(0, 11000); frame()
	local docked = exports.spanControls()
	check(docked.span1 ~= nil and docked.shape1 ~= nil, "next section: the buttons stand at a first waypoint on a track")
	world.cursor = { x = 300, y = 11100, z = 100 }; frame()
	local bent = exports.plan()
	check(bent ~= nil and bent.minRadius < 1e5, "next section: (from a track to the side it is a curve)")
	press(exports.spanControls().shape1)
	press(exports.menuControls()["pick:straight"])
	world.cursor = { x = 300, y = 11100, z = 100 }; frame()
	local line = exports.plan()
	local endNode = line.nodes[#line.nodes]
	check(near(endNode.x, 300, 0.01) and near(endNode.y, 11000, 0.01) and line.minRadius > 1e5, "next section: straight from a track, the path runs on in the track's line (" .. endNode.x .. ", " .. endNode.y .. ")")
	click(300, 11100)
	line = exports.plan()
	endNode = line.nodes[#line.nodes]
	check(string.find(tip(), "2 waypoints", 1, true) ~= nil and near(endNode.x, 300, 0.01) and near(endNode.y, 11000, 0.01), "next section: and its end is set on that line")
	world.edges[190], world.nodes[220], world.nodes[221] = nil, nil, nil
	exports.lead(false)
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
end
