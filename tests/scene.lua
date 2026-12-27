-- A scene for a picture of the overlay (tests/render.py): only when the runner asks for it.
if rawget(_G, "SCENE") then
	byKey.tpp_clear.onChangeFn(1)
	world.year = 1950
	-- The path is made from above, where every section has its buttons; then the camera goes to
	-- where the picture is taken from.
	world.eye = { x = 240, y = 8760, z = 330 }
	click(0, 9000); click(150, 9030); click(330, 9000); click(480, 9040)
	click(150, 9030)
	for _ = 1, 9 do byKey.tpp_raise.onChangeFn(1) end
	choose(2, "bridge")
	choose(3, "straight")
	-- the raised waypoint is taken at its ring, 9 m above its ground spot
	world.cursor = aim(150, 9030, 109)
	mouse(T.Pressed, 0); mouse(T.Released, 0)
	world.eye = SCENE.eye
	-- The camera of the picture is as high above the ground as it stands: close by, the markers
	-- keep their least size and the signs and buttons their size on the screen.
	api.gui.camera.getHeightAboveTerrain = function() return math.max(1, SCENE.eye.z - 100) end
	frame(); frame()
	-- The picture can show the menu of a section: SCENE.menu = { section, "span" or "shape" }.
	if SCENE.menu ~= nil and SCENE.menu[2] == "lead" then
		-- Drawing goes on: the path runs to the cursor, which then rests on a waypoint.
		exports.lead(true)
		click(600, 9010)
		world.cursor = { x = 720, y = 9060, z = 100 }; frame()
		world.cursor = aim(600, 9010, 100); frame()
	elseif SCENE.menu ~= nil and SCENE.menu[2] == "guides" then
		-- Drawing goes on, with the cursor in the open: the guides show.
		exports.lead(true)
		world.cursor = nil; frame()
		local go = exports.pathControls().continue
		world.cursor = aim(go.x, go.y, go.z); frame()
		mouse(T.Pressed, 0); mouse(T.Released, 0); frame()
		local nodes = exports.plan().nodes
		local tail = nodes[#nodes]
		local count = 0
		for _, node in ipairs(nodes) do if node.waypoint then count = node.waypoint end end
		exports.setShape(count, "curve")
		world.cursor = { x = tail.x + 150, y = tail.y + 20, z = 100 }; frame()
		world.cursor = { x = tail.x + 150 + SCENE.menu[1], y = tail.y + SCENE.menu[1], z = 100 }; frame()
	elseif SCENE.menu ~= nil and SCENE.menu[2] == "fault" then
		-- The game refuses the path for its slope: the steepest stretch is hatched, with its sign.
		world.cursor = nil
		frame()
		parts(frame()).ProposalViewer.onCreateProposalData({ costs = 1, errorState = { messages = { "Too Much Incline" } }, collisionInfo = { collisionEntities = {} } })
		frame()
	elseif SCENE.menu ~= nil and SCENE.menu[2] == "short" then
		-- A short last section, its end selected: three rows of buttons meet in little room.
		click(480 + SCENE.menu[1], 9044)
		world.cursor = nil
		frame()
	elseif SCENE.menu ~= nil and SCENE.menu[2] == "lock" then
		-- A locked section: only its lock beside it.
		exports.lock(SCENE.menu[1], true)
		world.cursor = nil
		frame()
	elseif SCENE.menu ~= nil then
		hover(SCENE.menu[1], SCENE.menu[2])
	else
		world.cursor = nil
		frame()
	end
	local out = {}
	for _, e in ipairs(parts(frame()).EdgeRenderable.edges) do
		local g = e.geometry
		local c = e.colors[1]
		if g.straight then
			out[#out + 1] = { "L", g.straight.pos[1].x, g.straight.pos[1].y, g.height.x, g.straight.pos[2].x, g.straight.pos[2].y, g.height.y, e.width, c.x, c.y, c.z, c.w }
		else
			out[#out + 1] = { "A", g.arc.center.x, g.arc.center.y, g.height.x, g.arc.radius, 0, 0, e.width, c.x, c.y, c.z, c.w }
		end
	end
	rawset(_G, "SCENE_OUT", out)
	exports.lead(false)
end
