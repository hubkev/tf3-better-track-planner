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
	local SIGN, SHADOW = { 0.07, 0.09, 0.13, 0.72 }, { 0.03, 0.04, 0.06, 0.30 }
	-- the camera looks at the path from the south, well above it
	local look = world.look
	world.look = { x = 400, y = 30000 }
	click(0, 30000); click(400, 30000); click(800, 30000)
	-- the last waypoint set is the selected one: its height is written, though it is on the ground
	world.cursor = nil
	local selected = count(SIGN[1], SIGN[2], SIGN[3], SIGN[4])
	check(selected == 5, "look: a level path has a dark sign of two rows for each section, and the height of the selected waypoint (" .. selected .. ")")
	check(count(SHADOW[1], SHADOW[2], SHADOW[3], SHADOW[4]) == 0, "look: a path on the ground has no shadow")
	check(count(0.14, 0.36, 0.62, 0.72) == 0 and count(0.08, 0.42, 0.18, 0.72) == 0, "look: no sign has a colour while nothing is over the limit")
	check(count(0.72, 0.86, 0.66, 1) == 0 and count(0.55, 0.85, 1, 1) == 0 and count(1, 0.85, 0.30, 1) == 0, "look: no button of a section is drawn in a colour of its own while it is as by default")
	-- raised: the shadow under the path, and the waypoint's height beside it
	click(400, 30000)
	for _ = 1, 9 do byKey.tpp_raise.onChangeFn(1) end
	world.cursor = nil
	do
		-- off the ground: a pale shadow of the path and of the waypoint's ring on the ground, with a
		-- line from the ring to it, drawn before everything else
		local function dark(e)
			local c = e.colors[1]
			return near(c.x, SHADOW[1], 1e-3) and near(c.y, SHADOW[2], 1e-3) and near(c.z, SHADOW[3], 1e-3) and near(c.w, SHADOW[4], 1e-3)
		end
		-- What the shadow is made of: the lines on the ground from where to where, the rings on the
		-- ground, the upright lines, and whether all of it comes before everything else.
		local function shadow()
			local got = { lines = 0, rings = 0, joins = 0, onGround = true, from = math.huge, to = -math.huge, under = false, last = 0, ys = {} }
			for k, e in ipairs(parts(frame()).EdgeRenderable.edges) do
				if dark(e) then
					got.last = k
					local g = e.geometry
					if g.arc ~= nil then
						got.rings = got.rings + 1
						got.onGround = got.onGround and near(g.height.x, 100, 1e-6) and near(g.arc.center.x, 400, 1e-6) and near(g.arc.center.y, 30000, 1e-6)
					elseif not near(g.height.x, g.height.y, 1e-6) then
						got.joins = got.joins + 1
					else
						got.lines = got.lines + 1
						got.onGround = got.onGround and near(g.height.x, 100, 1e-6)
						for _, p in ipairs(g.straight.pos) do
							got.from, got.to = math.min(got.from, p.x), math.max(got.to, p.x)
							got.ys[#got.ys + 1] = p.y
							if near(p.x, 400, 6) then got.under = true end
						end
					end
				elseif got.first == nil then
					got.first = k
				end
			end
			return got
		end
		local got = shadow()
		check(got.lines > 3 and got.onGround, "look: a path off the ground has its shadow on the ground (" .. got.lines .. ")")
		check(got.rings == 1 and got.joins == 1, "look: the ring of a waypoint off the ground has its shadow too, and a line down to it (" .. got.rings .. ", " .. got.joins .. ")")
		check(got.first ~= nil and got.last < got.first, "look: the shadow is drawn first, everything else lies over it (" .. got.last .. " / " .. tostring(got.first) .. ")")
		-- whole: it runs on behind the ring of the waypoint, and ends only where the path comes down
		-- to less than a metre off the ground
		check(got.under, "look: the shadow runs on behind the ring of the waypoint")
		check(got.from > 5 and got.from < 200 and got.to > 600 and got.to < 795, "look: the shadow ends where the path is less than a metre off the ground (" .. got.from .. " .. " .. got.to .. ")")
		-- it is the same from wherever the camera looks, from straight above as well
		local eyeNow = world.eye
		world.eye = { x = 400, y = 29999, z = 1500 }
		local above = shadow()
		check(above.lines == got.lines and near(above.from, got.from, 1e-6) and near(above.to, got.to, 1e-6) and above.rings == 1,
			"look: the shadow is the same from straight above (" .. above.lines .. ", " .. above.from .. " .. " .. above.to .. ")")
		world.eye = eyeNow
		frame()
	end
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
	world.eye, world.look = eye, look
end
