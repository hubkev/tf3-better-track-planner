-- Better Track Planner, a style of its own for the game's menus.
--
-- The toolbar of the tool shows the track type in the row of pictures beside the bridge and the
-- tunnel. The game draws such a picture as large as its file is: those of bridges and tunnels are
-- 60 by 38, those of tracks twice that, because the game itself shows tracks only in the list of
-- tools. This gives the picture on such a button the size the others have, whatever its file is.
-- The same in the list that opens from the button: a choice there is 80 by 62 and holds the
-- picture and, under it, the top speed. A picture of twice the size fills the choice and pushes
-- the speed out of it.
-- It holds for every tool with such a row: the game's own pictures there have that size already.
local ok, ssu = pcall(require, "::/gui/main/stylesheetutil.lua")

function data()
	local result = {}
	if not ok or type(ssu) ~= "table" or type(ssu.makeAdder) ~= "function" then return result end
	local a = ssu.makeAdder(result)

	a("R::FilterObjectsCalloutButton R::ToggleCalloutButton ToggleButton ImageView!type-icon", {
		size = { 60, 38 },
	})
	a("R::ObjectFilterBox ToggleButton ImageView!type-icon", {
		size = { 60, 38 },
	})

	return result
end
