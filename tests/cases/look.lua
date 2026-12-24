-- The look of the overlay: colour only where something is not as it is by default.
-- The look: colour only where something is not as it is by default.
do
	byKey.tpp_clear.onChangeFn(1)
	local eye = world.eye
	world.eye = { x = 400, y = 29500, z = 500 }
	local function count(r, g, b, a)
		local n = 0
		for _, e in ipairs(parts(frame()).EdgeRenderable.edges) do
			local c = e.colors[1]
			if near(c.x, r, 1e-3) and near(c.y, g, 1e-3) and near(c.z, b, 1e-3) and near(c.w, a, 1e-3) then n = n + 1 end
		end
		return n
	end
	local SIGN, STEM = { 0.07, 0.09, 0.13, 0.72 }, { 1, 1, 1, 0.70 }
	click(0, 30000); click(400, 30000); click(800, 30000)
	-- the last waypoint set is the selected one: its height is written, though it is on the ground
	world.cursor = nil
	local selected = count(SIGN[1], SIGN[2], SIGN[3], SIGN[4])
	check(selected == 5, "look: a level path has a dark sign of two rows for each section, and the height of the selected waypoint (" .. selected .. ")")
	check(count(STEM[1], STEM[2], STEM[3], STEM[4]) == 0, "look: a waypoint on the ground has no stem")
	check(count(0.14, 0.36, 0.62, 0.72) == 0 and count(0.08, 0.42, 0.18, 0.72) == 0, "look: no sign has a colour while nothing is over the limit")
	check(count(0.72, 0.86, 0.66, 1) == 0 and count(0.55, 0.85, 1, 1) == 0 and count(1, 0.85, 0.30, 1) == 0, "look: no button of a section is drawn in a colour of its own while it is as by default")
	-- raised: the stem under the waypoint, and its height beside it
	click(400, 30000)
	for _ = 1, 9 do byKey.tpp_raise.onChangeFn(1) end
	world.cursor = nil
	check(count(STEM[1], STEM[2], STEM[3], STEM[4]) == 2, "look: a raised waypoint stands on a stem with a ring on the ground (" .. count(STEM[1], STEM[2], STEM[3], STEM[4]) .. ")")
	check(count(0.66, 0.10, 0.10, 0.72) + count(0.66, 0.48, 0.04, 0.72) >= 1, "look: a slope over the limit colours its row of the sign")
	-- selecting another waypoint: the raised one keeps its height sign, the level one before it had none
	local raised = count(SIGN[1], SIGN[2], SIGN[3], SIGN[4])
	click(0, 30000)
	world.cursor = nil
	check(count(SIGN[1], SIGN[2], SIGN[3], SIGN[4]) == raised + 1, "look: the height of a waypoint off the ground stays written, that of the selected one is added ("
		.. raised .. " / " .. count(SIGN[1], SIGN[2], SIGN[3], SIGN[4]) .. ")")
	-- a bridge has its colour, as the one thing that is not as by default
	choose(1, "bridge")
	world.cursor = nil
	check(count(0.85, 0.42, 0.04, 0.86) == 1, "look: the button of a bridge is filled in its colour (" .. count(0.85, 0.42, 0.04, 0.86) .. ")")
	byKey.tpp_clear.onChangeFn(1)
	world.eye = eye
end
