-- The log.
-- The log: with the mod setting off, planning and a refused build write nothing.
do
	local lines, realPrint = 0, print
	world.logSetting = 1
	print = function(...) lines = lines + 1 end
	byKey.tpp_clear.onChangeFn(1)
	byKey.tpp_build.onChangeFn(1)
	frame()
	click(0, 7000); click(300, 7000)
	frame()
	print = realPrint
	world.logSetting = 2
	check(lines == 0, "log: nothing is written while the debug setting is off (" .. lines .. " lines)")
	byKey.tpp_clear.onChangeFn(1)
end
