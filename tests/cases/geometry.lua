-- The geometry on its own: curves, plans, crossings. No game is needed for it.

do -- straight, flat
	local plan = geo.plan({ { x = 0, y = 0, z = 10 }, { x = 200, y = 0, z = 10 } }, { edgeLength = 40 })
	check(plan ~= nil and #plan.edges == 5 and #plan.nodes == 6, "straight: 5 edges of 40 m")
	check(near(plan.length, 200, 1e-6), "straight: length 200")
	check(near(plan.maxSlope, 0), "straight: flat")
	for _, e in ipairs(plan.edges) do
		check(near(e.length, 40, 1e-6) and near(e.t0.x, 40, 1e-6) and near(e.t0.y, 0) and near(e.t1.x, 40, 1e-6), "straight: tangent is direction times length")
		check(e.kind == "ground", "straight: ground")
	end
end

do -- two free waypoints at different heights: one even ramp
	local plan = geo.plan({ { x = 0, y = 0, z = 0 }, { x = 400, y = 0, z = 10 } }, { edgeLength = 40 })
	check(near(plan.maxSlope, 0.025, 1e-9), "ramp: even slope 2.5 %")
	check(near(plan.nodes[#plan.nodes].z, 10, 1e-9), "ramp: ends at the waypoint height")
end

do -- flyover profile: up, flat over the top, down; no overshoot
	local pts = { { x = 0, y = 0, z = 0, slope = 0, dir = { x = 1, y = 0 } }, { x = 400, y = 0, z = 8 }, { x = 500, y = 0, z = 8 }, { x = 900, y = 0, z = 0 } }
	local plan = geo.plan(pts, { edgeLength = 40, bridgeFrom = 4 }, function() return 0 end)
	local top = 0
	for _, n in ipairs(plan.nodes) do if n.z > top then top = n.z end end
	check(top <= 8 + 1e-9, "flyover: no overshoot above 8 m (" .. top .. ")")
	check(near(plan.nodes[1].slope, 0), "flyover: starts level")
	check(plan.bridgeLength > 100 and plan.bridgeLength < 700, "flyover: the raised part is a bridge (" .. plan.bridgeLength .. ")")
	check(plan.edges[1].kind == "ground", "flyover: starts on the ground")
	-- neighbouring edges agree at their shared node
	for i = 1, #plan.edges - 1 do
		local a, b = plan.edges[i], plan.edges[i + 1]
		local la, lb = a.length, b.length
		check(near(a.t1.x / la, b.t0.x / lb, 1e-9) and near(a.t1.y / la, b.t0.y / lb, 1e-9) and near(a.t1.z / la, b.t0.z / lb, 1e-9),
			"flyover: direction and slope are continuous at node " .. a.n1)
	end
	check(plan.maxSlope > 0.02 and plan.maxSlope < 0.04, "flyover: steepest slope plausible (" .. plan.maxSlope .. ")")
end

do -- curve: passes through the waypoints, directions continuous, positions on a smooth curve
	local pts = { { x = 0, y = 0, z = 0 }, { x = 200, y = 0, z = 0 }, { x = 300, y = 150, z = 0 }, { x = 300, y = 400, z = 0 } }
	local plan = geo.plan(pts, { edgeLength = 40 })
	local hit = 0
	for _, n in ipairs(plan.nodes) do
		if n.waypoint ~= nil then
			hit = hit + 1
			check(near(n.x, pts[n.waypoint].x, 1e-9) and near(n.y, pts[n.waypoint].y, 1e-9), "curve: node on waypoint " .. n.waypoint)
		end
		check(near(n.dx * n.dx + n.dy * n.dy, 1, 1e-9), "curve: unit direction")
	end
	check(hit == 4, "curve: every waypoint is a node")
	for _, e in ipairs(plan.edges) do
		local a, b = plan.nodes[e.n0], plan.nodes[e.n1]
		local chord = math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
		check(e.length >= chord - 1e-6 and e.length < chord * 1.1, "curve: edge length close to its chord")
		check(e.length > 15 and e.length < 70, "curve: edge length near the target (" .. e.length .. ")")
		-- turn within one edge stays small
		local dot = a.dx * b.dx + a.dy * b.dy
		check(dot > 0.85, "curve: turn per edge below 32 degrees (dot " .. dot .. ")")
	end
end

do -- tunnel and helpers
	local plan = geo.plan({ { x = 0, y = 0, z = 0 }, { x = 400, y = 0, z = 0 } }, { edgeLength = 40, tunnelFrom = 6 },
		function(x) if x > 150 and x < 250 then return 20 end return 0 end)
	check(plan.tunnelLength > 60 and plan.tunnelLength < 200, "tunnel: under the hill (" .. plan.tunnelLength .. ")")
	check(geo.plan({ { x = 0, y = 0, z = 0 } }) == nil, "one waypoint: no plan")
	check(geo.plan({ { x = 0, y = 0, z = 0 }, { x = 0.2, y = 0, z = 0 } }) == nil, "two waypoints on one spot: no plan")
	check(geo.pick({ { x = 0, y = 0 }, { x = 50, y = 0 } }, 48, 1, 5) == 2, "pick: nearest waypoint")
	check(geo.pick({ { x = 0, y = 0 } }, 48, 1, 5) == nil, "pick: none in reach")
	check(geo.spanNear(plan, { { x = 0, y = 0 }, { x = 400, y = 0 } }, 120, 3, 5) == 1, "spanNear: on the curve")
	check(geo.spanNear(plan, { { x = 0, y = 0 }, { x = 400, y = 0 } }, 120, 30, 5) == nil, "spanNear: off the curve")
	check(geo.slopeClass(0.01, 0.025) == "green" and geo.slopeClass(0.02, 0.025) == "yellow" and geo.slopeClass(0.03, 0.025) == "red", "slope classes")
end

do -- a marked bridge rises over what it crosses, a marked tunnel dives under it
	local pts = { { x = 0, y = 0, z = 0, auto = true }, { x = 300, y = 40, z = 0, auto = true }, { x = 600, y = 0, z = 0, auto = true } }
	local track = { p0 = { x = 300, y = -100, z = 2 }, t0 = { x = 0, y = 200, z = 0 }, p1 = { x = 300, y = 100, z = 2 }, t1 = { x = 0, y = 200, z = 0 } }
	local asked
	local function curves(polyline, kind)
		asked = kind
		return { track }
	end
	local plan = geo.plan(pts, { edgeLength = 40, sections = { { from = 1, to = 3, kind = "bridge" } }, curves = curves }, function() return 0 end)
	check(asked == "bridge" and #plan.crossings == 1 and near(plan.crossings[1].x, 300, 1e-6) and near(plan.crossings[1].need, 10, 1e-9), "section: one crossing, 8 m above the track")
	local top, atCrossing = 0, nil
	for _, nd in ipairs(plan.nodes) do
		if nd.z > top then top = nd.z end
		if math.abs(nd.x - 300) < 25 and (atCrossing == nil or math.abs(nd.x - 300) < math.abs(atCrossing.x - 300)) then atCrossing = nd end
	end
	check(near(top, 10, 1e-3), "section: the bridge tops out at the needed height (" .. top .. ")")
	check(atCrossing ~= nil and near(atCrossing.z, 10, 0.05), "section: level over the crossing, the waypoint on the ground between gives no height")
	check(near(plan.nodes[1].z, 10, 1e-9) and near(plan.nodes[#plan.nodes].z, 10, 1e-9) and near(plan.maxSlope, 0, 1e-9), "section: its end waypoints are on its level, the bridge is level")
	local ramp = geo.plan({ { x = -300, y = 0, z = 0, auto = true }, pts[1], pts[2], pts[3], { x = 900, y = 0, z = 0, auto = true } },
		{ edgeLength = 40, sections = { { from = 2, to = 4, kind = "bridge" } }, curves = curves }, function() return 0 end)
	local wp = {}
	for _, nd in ipairs(ramp.nodes) do if nd.waypoint then wp[nd.waypoint] = nd end end
	check(near(wp[1].z, 0) and near(wp[2].z, 10, 1e-9) and near(wp[4].z, 10, 1e-9) and near(wp[5].z, 0), "section: the ramps are outside, between the ends and their neighbours")
	check(near(wp[2].slope, 0, 1e-9) and ramp.edges[1].kind == "ground", "section: the track is level where the bridge starts")
	for _, e in ipairs(plan.edges) do check(e.kind == "bridge", "section: every edge is a bridge") end
	check(near(plan.bridgeLength, plan.length, 1e-6), "section: bridge length is the section")
	local under = geo.plan(pts, { edgeLength = 40, sections = { { from = 1, to = 3, kind = "tunnel" } }, curves = curves }, function() return 0 end)
	local low = 0
	for _, nd in ipairs(under.nodes) do if nd.z < low then low = nd.z end end
	check(near(low, -8, 1e-3) and under.edges[3].kind == "tunnel", "section: the tunnel passes 10 m below the track (" .. low .. ")")
	local shallow = geo.plan(pts, { edgeLength = 40, tunnelFrom = 9, sections = { { from = 1, to = 3, kind = "tunnel" } }, curves = curves }, function() return 0 end)
	local tunnels = 0
	for _, e in ipairs(shallow.edges) do if e.kind == "tunnel" then tunnels = tunnels + 1 end end
	check(tunnels == 0 and shallow.tunnelLength == 0, "section: a marked tunnel with less than 9 m of ground above it is a cutting (" .. tunnels .. ")")
	local fixed = geo.plan({ { x = 0, y = 0, z = 0 }, { x = 300, y = 40, z = 20 }, { x = 600, y = 0, z = 0 } }, { edgeLength = 40, sections = { { from = 1, to = 3, kind = "bridge" } }, curves = curves }, function() return 0 end)
	top = 0
	for _, nd in ipairs(fixed.nodes) do if nd.z > top then top = nd.z end end
	check(near(top, 20, 1e-6), "section: a waypoint with a fixed height keeps it")
	local half = geo.plan(pts, { edgeLength = 40, sections = { { from = 2, to = 3, kind = "bridge" } }, curves = function() return {} end }, function() return 0 end)
	check(half.edges[1].kind == "ground" and half.edges[#half.edges].kind == "bridge", "section: only between its two waypoints")
end

do -- docked end: forced direction is kept, the free end makes an arc
	local plan = geo.plan({ { x = 0, y = 0, z = 5, dir = { x = 1, y = 0 }, slope = 0 }, { x = 100, y = 100, z = 5 } }, { edgeLength = 40 })
	check(near(plan.nodes[1].dx, 1) and near(plan.nodes[1].dy, 0), "docked: leaves along the given direction")
	local last = plan.nodes[#plan.nodes]
	check(near(last.dx, 0, 1e-9) and near(last.dy, 1, 1e-9), "docked: arrives at a right angle, as a quarter circle does")
end
-- straight sections: the span after a waypoint with `straight` is a straight line, its neighbours bend
do
	local function pts3(s1, s2, x3, y3)
		return { { x = 0, y = 0, z = 0, straight = s1 }, { x = 400, y = 0, z = 0, straight = s2 }, { x = x3 or 800, y = y3 or 300, z = 0 } }
	end
	local curved = geo.plan(pts3(), { edgeLength = 40 })
	local off = 0
	for _, e in ipairs(curved.edges) do
		if e.span == 1 then off = math.max(off, math.abs(curved.nodes[e.n1].y)) end
	end
	check(off > 1, "straight: without it the first span bends (" .. off .. ")")
	local plan = geo.plan(pts3(true), { edgeLength = 40 })
	off = 0
	local bend = math.huge
	for _, e in ipairs(plan.edges) do
		if e.span == 1 then
			off = math.max(off, math.abs(plan.nodes[e.n0].y), math.abs(plan.nodes[e.n1].y), math.abs(e.t0.y), math.abs(e.t1.y))
			check(e.radius > 1e5, "straight: an edge of the straight span has no curve")
		else
			bend = math.min(bend, e.radius)
		end
	end
	check(off < 1e-6 and #plan.kinks == 0, "straight: every node and tangent of the span is on the line (" .. off .. ")")
	check(bend < curved.minRadius, "straight: the next span takes the whole bend and is tighter (" .. bend .. " < " .. curved.minRadius .. ")")
	check(plan.length > 400 + 500 and plan.length < 400 + 560, "straight: 400 m straight and an arc of a little over 500 m (" .. plan.length .. ")")
	local both = geo.plan(pts3(true, true), { edgeLength = 40 })
	check(#both.kinks == 1 and both.kinks[1] == 2, "straight: two straight spans at an angle are reported at their waypoint")
	local line = geo.plan(pts3(true, true, 800, 0), { edgeLength = 40 })
	check(#line.kinks == 0 and line.minRadius > 1e5, "straight: two straight spans in one line are fine")
	-- a direction given at the first waypoint (a dock) goes before the straight line
	local docked = pts3(true)
	docked[1].dir = { x = 0, y = 1 }
	local fromDock = geo.plan(docked, { edgeLength = 40 })
	check(math.abs(fromDock.edges[1].t0.x) < 1e-6 and fromDock.edges[1].t0.y > 0, "straight: a docked end keeps the direction of its track")
end
