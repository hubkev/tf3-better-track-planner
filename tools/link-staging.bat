@echo off
rem Links the mod folder of this repository into the staging area of Transport Fever 3,
rem so the game always reads the working copy and nothing has to be copied by hand.
rem It creates a directory junction, which needs no administrator rights.
rem
rem Usage:  tools\link-staging.bat ["path to staging_area"]
rem Without a path, the staging area is searched below the default Steam folder.
rem A mod folder that already exists in the staging area is not deleted: it is moved
rem to .staging-backup in this repository first.
rem To undo the link:  rmdir "<staging_area>\better_track_planner"  (removes the link only)
setlocal EnableExtensions EnableDelayedExpansion

set "MOD=better_track_planner"
for %%I in ("%~dp0..") do set "REPO=%%~fI"
set "SOURCE=!REPO!\!MOD!"
if not exist "!SOURCE!\mod.json" goto :nosource

set "STAGING=%~1"
if defined STAGING goto :havestaging
set "PF86=%ProgramFiles(x86)%"
for /d %%D in ("!PF86!\Steam\userdata\*") do if exist "%%D\3493540\local\staging_area" set "STAGING=%%D\3493540\local\staging_area"
if not defined STAGING goto :nostaging

:havestaging
if not exist "!STAGING!" goto :nostaging
set "LINK=!STAGING!\!MOD!"

rem Is it a link already? dir /AL lists links only.
dir /AL /B "!STAGING!" 2>nul | findstr /I /X /C:"!MOD!" >nul
if not errorlevel 1 goto :linked

if not exist "!LINK!" goto :makelink
set "BACKUP=!REPO!\.staging-backup\!MOD!-!RANDOM!"
echo Moving the existing folder to "!BACKUP!"
robocopy "!LINK!" "!BACKUP!" /E /MOVE /NFL /NDL /NJH /NJS >nul
if errorlevel 8 goto :movefailed
if exist "!LINK!" rmdir "!LINK!"
if exist "!LINK!" goto :movefailed

:makelink
mklink /J "!LINK!" "!SOURCE!"
if errorlevel 1 goto :linkfailed
echo Done. The game now reads the mod from "!SOURCE!".
exit /b 0

:linked
echo "!LINK!" is already a link. Nothing to do.
exit /b 0

:nosource
echo The mod folder was not found at "!SOURCE!".
exit /b 1

:nostaging
echo The staging area was not found. Pass its path, for example:
echo   tools\link-staging.bat "C:\Program Files (x86)\Steam\userdata\YOUR_ID\3493540\local\staging_area"
exit /b 1

:movefailed
echo The existing folder could not be moved. Close the game and try again.
exit /b 1

:linkfailed
echo The link could not be created.
exit /b 1
