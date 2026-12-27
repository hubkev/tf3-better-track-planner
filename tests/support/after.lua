-- What every test file ends with: nothing in the mod has failed on the way. A failure inside the
-- mod is caught there and written to the log, so that the game goes on; here it is an error.
for _, line in ipairs(printed) do check(string.find(line, "failed", 1, true) == nil, "log: " .. line) end
return failures, checks
