-- The script as the game loads it: what it defines, its place in the menu, its toolbar, and the
-- layer of the tool before any waypoint is set.
check(dataDefined, "script: defines data()")
check(exports == chunkResult and type(exports.getDefinition) == "function", "script: data() and the file return the same table with getDefinition")
check(#created == 1 and created[1] == "data", "script: the only new global is data (" .. table.concat(created, ",") .. ")")
check(resData.type == "construction_tool" and resData.data.getDefinitionFn.fileName == "better_track_planner::/better_track_planner/better_track_planner.script@getDefinition", "res: names the script function")
check(def.action == "ACTION_CUSTOM" and type(def.customAction.recipe) == "function", "definition: custom action with the recipe")
check(def.menuCategory.categories[1].category == "rail_tools", "definition: in the rail tools")
local inToolbar = {}
for _, p in ipairs(def.params) do
	inToolbar[p.key] = true
	if p.getFilterObjectsFn == nil then
		check(p.defaultIndex >= 1 and p.defaultIndex <= #p.values, "param " .. p.key .. ": default inside its values")
	end
	check(p.location == "Toolbar" and p.checkEnabledFn() == "Enabled", "param " .. p.key .. ": toolbar, enabled")
	check(type(p.group) == "string", "param " .. p.key .. ": in a group of the toolbar")
end
-- The toolbar in groups: the track, the view, and the row of the game's pictures.
do
	local groups = {}
	for _, p in ipairs(def.params) do
		if groups[#groups] == nil or groups[#groups].group ~= p.group then groups[#groups + 1] = { group = p.group, keys = {} } end
		table.insert(groups[#groups].keys, p.key)
	end
	local text = {}
	for k, g in ipairs(groups) do text[k] = table.concat(g.keys, " ") end
	check(table.concat(text, " | ") == "tpp_catenary_on | tpp_slope tpp_guides undergroundMode | tpp_track_type tpp_bridge tpp_tunnel",
		"toolbar: what belongs together stands together (" .. table.concat(text, " | ") .. ")")
	-- every switch reads the same way: yes first, as the game's own
	for _, key in ipairs({ "tpp_catenary_on", "tpp_guides", "undergroundMode" }) do
		check(byKey[key].values[1] == "Yes" and byKey[key].values[2] == "No", "toolbar: " .. key .. " reads Yes | No")
	end
	check(byKey.tpp_catenary_on.defaultIndex == 2 and byKey.tpp_guides.defaultIndex == 1, "toolbar: catenary off at first, guides on")
	check(byKey.tpp_track == nil and byKey.tpp_catenary == nil, "toolbar: the old keys of track type and catenary are gone")
end
-- The toolbar holds settings only: heights, building and dropping are done at the path.
for _, key in ipairs({ "tpp_raise", "tpp_lower", "tpp_ground", "tpp_build", "tpp_undo", "tpp_clear", "tpp_mark_bridge", "tpp_mark_tunnel" }) do
	check(not inToolbar[key], "toolbar: no button " .. key)
end
do
	local objects, best = byKey.tpp_bridge.getFilterObjectsFn()
	check(#objects == 3 and objects[1].id == -1 and objects[2].name == "trestle" and objects[3].name == "stone", "bridge choice: none, then the rail bridges of the year")
	check(objects[best].name == "stone", "bridge choice: the fastest bridge is the default")
	objects, best = byKey.tpp_tunnel.getFilterObjectsFn()
	check(#objects == 2 and objects[best].id == 3, "tunnel choice: none and the tunnel")
end
check(d.widget == "ActionDescriptor" and parts(d).Selector ~= nil, "layer: descriptor with a selector")
check(parts(d).EdgeRenderable == nil, "layer: nothing drawn without waypoints")
check(string.find(details(d), "Click", 1, true) ~= nil, "layer: hint in the tooltip")
