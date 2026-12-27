-- What every test file starts from (tests/run.py puts this file, game_api.lua and tool.lua before
-- each file in tests/cases): the count of checks, and the clock. MOD_ROOT is set by the runner.
local CONTENT = MOD_ROOT .. "/content"
local failures, checks = 0, 0
local function check(cond, what)
	checks = checks + 1
	if not cond then
		failures = failures + 1
		io.write("FAIL: " .. what .. "\n")
	end
end
local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-6) end

-- The clock: the mod holds work back and tells one click from the next by the time that has passed.
-- A test does not sit that time out: elapse(seconds) puts the clock forward.
local realClock, clockAhead = os.clock, 0
os.clock = function() return realClock() + clockAhead end
local function elapse(seconds) clockAhead = clockAhead + seconds end

local geo = dofile(CONTENT .. "/better_track_planner/tp_geometry.lua")
