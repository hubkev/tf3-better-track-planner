-- Esc and the right click: stepping back and closing the tool.
-- A right click in the open steps back as in the game's own track tool: first out of what is in
-- hand, then out of the tool. Esc closes the tool at once, as the game does it where it does not
-- ask the tool. The path is kept.
if rawget(_G, "SCENE") == nil then
	local function wait() elapse(0.06) end
	local function rightClick(x, y)
		world.cursor = { x = x, y = y, z = 100 }
		mouse(T.Pressed, 2); mouse(T.Released, 2)
		wait()
	end
	local eye = world.eye
	world.eye = { x = 400, y = 17600, z = 500 }
	-- a section follows the cursor: Esc closes the tool all the same
	exports.lead(true)
	byKey.tpp_clear.onChangeFn(1)
	click(0, 18000); click(600, 18000)
	world.cursor = { x = 900, y = 18100, z = 100 }; frame()
	aborted = nil
	check(exports.leading() == true, "back: a section follows the cursor")
	frame().onBack()
	check(aborted == true and string.find(exports.detailText(), "2 waypoints", 1, true) ~= nil, "back: Esc closes the tool while drawing, the path is kept")
	-- the same with right clicks in the open; one click counts once though the game tells it twice
	byKey.tpp_clear.onChangeFn(1)
	click(0, 18000); click(600, 18000)
	world.cursor = { x = 900, y = 18100, z = 100 }; frame()
	aborted = nil
	rightClick(900, 18100)
	check(aborted == nil and exports.leading() == false and string.find(exports.detailText(), "2 waypoints", 1, true) ~= nil, "back: a right click in the open stops drawing")
	rightClick(900, 18100)
	check(aborted == true and string.find(exports.detailText(), "2 waypoints", 1, true) ~= nil, "back: the next right click closes the tool, the path is kept")
	-- an open menu closes first
	aborted = nil
	check(choose(1, "bridge") ~= nil, "back: a section has its menu")
	hover(1, "span")
	check(next(exports.menuControls()) ~= nil, "back: the menu is open")
	rightClick(900, 18100)
	check(aborted == nil and next(exports.menuControls()) == nil, "back: a right click in the open closes an open menu and nothing else")
	-- a right click on a waypoint still takes that waypoint out
	rightClick(600, 18000)
	check(aborted == nil and #exports.points() == 1, "back: a right click on a waypoint takes it out and closes nothing")
	-- without a path a right click closes the tool at once
	byKey.tpp_clear.onChangeFn(1)
	frame()
	aborted = nil
	rightClick(900, 18100)
	check(aborted == true, "back: with no path a right click closes the tool")
	aborted = nil
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
	exports.lead(true)
end
