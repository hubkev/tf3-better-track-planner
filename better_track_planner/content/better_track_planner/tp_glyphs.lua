-- Better Track Planner: the writing and the pictures of its signs, as strokes. Pure Lua 5.1, no game API.
--
-- A stroke is { u0, v0, u1, v1 }: a straight line, u to the right and v up.
-- M.font[ch] = { width, strokes }: a character in a box `width` wide and 1 high, its foot at v = 0.
-- M.icons[name] = { plates, strokes, thick }: a picture in a box from -1 to 1; a plate is a filled
-- rectangle { u0, v0, u1, v1 }; thick is the width of its strokes in the same units.

local M = { font = {}, icons = {} }

-- The points of an ellipse arc from angle a0 to a1 (degrees, counter-clockwise from the right) in n steps.
local function arc(cx, cy, rx, ry, a0, a1, n)
	local pts = {}
	for i = 0, n do
		local a = math.rad(a0 + (a1 - a0) * i / n)
		pts[#pts + 1] = { cx + rx * math.cos(a), cy + ry * math.sin(a) }
	end
	return pts
end

-- Strokes along the points of each path. Inside a path every stroke reaches a little past its
-- ends, so the corners between strokes close instead of showing a notch.
M.OVERLAP = 0.035
local function strokes(...)
	local out = {}
	for _, path in ipairs({ ... }) do
		for i = 1, #path - 1 do
			local x0, y0, x1, y1 = path[i][1], path[i][2], path[i + 1][1], path[i + 1][2]
			local dx, dy = x1 - x0, y1 - y0
			local l = math.sqrt(dx * dx + dy * dy)
			if l > 1e-9 then
				local ex, ey = dx / l * M.OVERLAP, dy / l * M.OVERLAP
				if i > 1 then x0, y0 = x0 - ex, y0 - ey end
				if i < #path - 1 then x1, y1 = x1 + ex, y1 + ey end
				out[#out + 1] = { x0, y0, x1, y1 }
			end
		end
	end
	return out
end

local function join(...)
	local out = {}
	for _, path in ipairs({ ... }) do
		for _, p in ipairs(path) do out[#out + 1] = p end
	end
	return out
end

local function glyph(ch, width, ...)
	M.font[ch] = { width = width, strokes = strokes(...) }
end

-- Digits with round bowls, like the game's own sans-serif writing.
glyph("0", 0.6, arc(0.3, 0.5, 0.27, 0.5, 0, 360, 24))
glyph("1", 0.42, { { 0.04, 0.74 }, { 0.3, 1 }, { 0.3, 0 } })
glyph("2", 0.6, join(arc(0.3, 0.72, 0.26, 0.28, 168, -38, 14), { { 0.03, 0 }, { 0.58, 0 } }))
glyph("3", 0.6, arc(0.28, 0.75, 0.24, 0.25, 152, -90, 12), arc(0.28, 0.25, 0.28, 0.25, 90, -152, 14))
glyph("4", 0.62, { { 0.44, 0 }, { 0.44, 1 }, { 0.02, 0.3 }, { 0.62, 0.3 } })
glyph("5", 0.6, join({ { 0.54, 1 }, { 0.12, 1 }, { 0.08, 0.56 } }, arc(0.28, 0.31, 0.29, 0.31, 133, -152, 16)))
glyph("6", 0.6, join(arc(0.33, 0.5, 0.3, 0.5, 52, 180, 9), { { 0.03, 0.3 } }), arc(0.31, 0.3, 0.28, 0.3, 180, -180, 22))
glyph("7", 0.58, { { 0.02, 1 }, { 0.58, 1 }, { 0.2, 0 } })
glyph("8", 0.6, arc(0.3, 0.75, 0.22, 0.25, 0, 360, 18), arc(0.3, 0.26, 0.27, 0.26, 0, 360, 22))
glyph("9", 0.6, arc(0.29, 0.7, 0.28, 0.3, 0, 360, 22), join({ { 0.57, 0.7 } }, arc(0.27, 0.5, 0.3, 0.5, 0, -128, 9)))
glyph("+", 0.56, { { 0.04, 0.5 }, { 0.52, 0.5 } }, { { 0.28, 0.26 }, { 0.28, 0.74 } })
glyph("-", 0.44, { { 0.04, 0.5 }, { 0.4, 0.5 } })
glyph(".", 0.22, { { 0.11, 0 }, { 0.11, 0.13 } })
glyph("%", 0.82, { { 0.14, 0 }, { 0.68, 1 } }, arc(0.17, 0.78, 0.15, 0.2, 0, 360, 12), arc(0.65, 0.22, 0.15, 0.2, 0, 360, 12))

-- Width of a text: the characters and the gaps between them.
M.GAP = 0.17
function M.width(text)
	local w = 0
	for i = 1, #text do
		local g = M.font[string.sub(text, i, i)]
		if g ~= nil then w = w + g.width + (i > 1 and M.GAP or 0) end
	end
	return w
end

-- A bridge: a level deck carried by one wide arch above it, with hangers, standing on two piers.
M.icons.bridge = {
	plates = {
		{ -1, -0.38, 1, -0.14 },                                   -- deck
		{ -0.72, -0.9, -0.52, -0.38 }, { 0.52, -0.9, 0.72, -0.38 },   -- piers
		{ -0.45, -0.14, -0.37, 0.48 }, { -0.04, -0.14, 0.04, 0.72 }, { 0.37, -0.14, 0.45, 0.48 },   -- hangers
	},
	strokes = strokes(arc(0, -0.14, 0.86, 0.9, 180, 0, 20)),
	thick = 0.17,
}
-- A tunnel: a heavy round portal on the ground, and a track that runs into it.
M.icons.tunnel = {
	plates = { { -1, -0.86, 1, -0.68 }, { -0.36, -0.5, 0.36, -0.42 }, { -0.26, -0.2, 0.26, -0.13 } },
	strokes = strokes(
		join({ { -0.8, -0.68 } }, arc(0, -0.1, 0.8, 0.86, 180, 0, 20), { { 0.8, -0.68 } }),
		{ { -0.38, -0.68 }, { -0.12, 0.12 } }, { { 0.38, -0.68 }, { 0.12, 0.12 } }),
	thick = 0.17,
}
-- A section on the ground: a track seen from the side, a rail on its sleepers.
M.icons.ground = {
	plates = {
		{ -1, -0.02, 1, 0.2 },
		{ -0.86, -0.42, -0.6, -0.02 }, { -0.38, -0.42, -0.12, -0.02 }, { 0.12, -0.42, 0.38, -0.02 }, { 0.6, -0.42, 0.86, -0.02 },
	},
	strokes = {},
	thick = 0.17,
}
-- The shape of a section: a curve between two ends, or a straight line between them.
M.icons.curve = {
	plates = { { -0.86, -0.86, -0.5, -0.5 }, { 0.5, 0.5, 0.86, 0.86 } },
	strokes = strokes(arc(0.68, -0.68, 1.36, 1.36, 180, 90, 14)),
	thick = 0.18,
}
M.icons.straight = {
	plates = { { -0.86, -0.86, -0.5, -0.5 }, { 0.5, 0.5, 0.86, 0.86 } },
	strokes = strokes({ { -0.68, -0.68 }, { 0.68, 0.68 } }),
	thick = 0.18,
}
-- Back to the ground: an arrow down onto a line.
M.icons.reset = {
	plates = { { -0.85, -0.85, 0.85, -0.68 }, { -0.09, -0.35, 0.09, 0.85 } },
	strokes = strokes({ { -0.5, 0.05 }, { 0, -0.52 }, { 0.5, 0.05 } }),
	thick = 0.2,
}
-- The height handle: an arrow up and down.
M.icons.handle = {
	plates = { { -0.08, -0.62, 0.08, 0.62 } },
	strokes = strokes({ { -0.45, 0.42 }, { 0, 0.9 }, { 0.45, 0.42 } }, { { -0.45, -0.42 }, { 0, -0.9 }, { 0.45, -0.42 } }),
	thick = 0.2,
}
-- Build: a tick. Drop: a cross.
M.icons.build = { plates = {}, strokes = strokes({ { -0.75, 0.0 }, { -0.25, -0.6 }, { 0.8, 0.7 } }), thick = 0.26 }
M.icons.cancel = {
	plates = {}, strokes = strokes({ { -0.62, -0.62 }, { 0.62, 0.62 } }, { { -0.62, 0.62 }, { 0.62, -0.62 } }), thick = 0.26,
}

return M
