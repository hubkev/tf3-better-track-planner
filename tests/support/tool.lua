-- The mod under test: its script is loaded against the stand-in for the game (game_api.lua), the
-- tool is put up as the construction menu does it, and the mouse is at hand.
local MOD = "better_track_planner"
world.modFiles[MOD] = CONTENT
world.modParams[MOD] = function() return { btp_log = world.logSetting or 2 } end
-- the geometry is the same table for the mod and for the tests
world.modules[MOD .. "::/" .. MOD .. "/tp_geometry.lua"] = geo

local chunkResult = dofile(CONTENT .. "/better_track_planner/better_track_planner.script.lua")
local dataDefined = type(data) == "function"
local exports = data()
-- The checks move the cursor frame by frame and look at once: no holding back, except where that is checked.
exports.pace(false)
-- The lead to the cursor is switched off unless a test is about it.
exports.lead(false)

local res = dofile(CONTENT .. "/better_track_planner/better_track_planner.res.lua")
local resData = data()
rawset(_G, "data", nil)

local def = exports.getDefinition("better_track_planner::/better_track_planner/better_track_planner.res")
local byKey = {}
for _, p in ipairs(def.params) do byKey[p.key] = p end
-- The tests reach those actions without the mouse, under their old names.
byKey.tpp_raise = { onChangeFn = function() exports.actions.raise(1) end }
byKey.tpp_lower = { onChangeFn = function() exports.actions.raise(-1) end }
byKey.tpp_ground = { onChangeFn = function() exports.actions.ground() end }
byKey.tpp_build = { onChangeFn = function() exports.actions.build() end }
byKey.tpp_undo = { onChangeFn = function() exports.actions.undo() end }
byKey.tpp_clear = { onChangeFn = function() exports.actions.clear() end }

-- mount two instances of the recipe, as the menu may
local actionFn, aborted
local param = {
	isActive = true,
	setActionFn = function(fn) actionFn = fn end,
	getCurrentParams = function() return { tpp_track_type = 1, tpp_catenary_on = 1, tpp_slope = 250, tpp_bridge_from = 3, tpp_bridge = 1, tpp_tunnel = 3, tpp_preview = 1 } end,
	-- in the game "abort" closes nothing: the tool is closed by emptying the tool stack
	abort = function() end,
	gameCtx = { toolStack = { get = function() return { getApi = function() return {
		clear = function() aborted = true end,
	} end } end } },
}
local instances = { { hooks = {}, at = 0 }, { hooks = {}, at = 0 } }
local function render(i)
	instance = instances[i]
	instance.at = 0
	local out = def.customAction.recipe(param)
	instance.rendered = true
	return out
end
render(1); render(2)
local function frame()
	for _, s in ipairs(world.steps) do s() end
	render(1); render(2)
	instance = instances[1]
	instance.at = 100
	local d = actionFn()
	return d
end
-- The state of the path in words, after the frame given.
local function details(_frame)
	return exports.detailText()
end
local function parts(d)
	local out = {}
	for _, c in ipairs(d.children) do out[c.widget] = c end
	return out
end
local d = frame()
instances[1].mount()

local function mouse(kind, button, x, y)
	return parts(frame()).Selector.onProcessMouseEvent({ type = kind, button = button, x = x or 0, y = y or 0 })
end
-- The ground under the cursor (height 100) when the mouse points at a place in the world.
local function aim(x, y, z)
	local e = world.eye
	local k = (100 - e.z) / (z - e.z)
	return { x = e.x + (x - e.x) * k, y = e.y + (y - e.y) * k, z = 100 }
end
local function click(x, y)
	world.cursor = { x = x, y = y, z = 100 }
	check(mouse(T.Pressed, 0) == true, "mouse: press is consumed")
	check(mouse(T.Released, 0) == true, "mouse: release is consumed")
end
-- The buttons of a section open a menu under the cursor. choose() goes to the button of section i,
-- then to the choice in the menu, and clicks it; false when the menu does not offer the choice.
local KINDS = { ground = true, bridge = true, tunnel = true }
local function hover(i, what)
	exports.closeMenu()
	frame()
	local c = exports.spanControls()[what .. i]
	world.cursor = aim(c.x, c.y, c.z)
	frame()
	-- the menu opens on a click, not under the passing cursor
	if next(exports.menuControls()) ~= nil then error("menu open without a click") end
	mouse(T.Pressed, 0); mouse(T.Released, 0)
	frame(); frame()
end
local function choose(i, name)
	hover(i, KINDS[name] and "span" or "shape")
	local place = exports.menuControls()["pick:" .. name]
	if place == nil then return false end
	world.cursor = aim(place.x, place.y, place.z)
	frame()
	mouse(T.Pressed, 0); mouse(T.Released, 0)
	frame()
	return true
end

-- What the tool says: the state of the path in words, the text at the cursor, and how many lines
-- it draws.
local function tip() return details(frame()) end
local function hint()
	frame()
	local tooltip = parts(frame()).ActionTooltip
	return tooltip and tooltip.param.message.message or ""
end
local function drawn() return #parts(frame()).EdgeRenderable.edges end

-- From here on a test that sets a global has forgotten a `local`.
setmetatable(_G, { __newindex = function(_, key) error("a test sets the global " .. tostring(key), 2) end })
