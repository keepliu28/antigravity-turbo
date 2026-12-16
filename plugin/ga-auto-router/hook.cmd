@echo off
setlocal
set "SCRIPT_DIR=%~dp0"
set "EVENT=%~1"
if "%EVENT%"=="" set "EVENT=PreInvocation"
set "NODE_BIN="

for %%P in (
  "%ProgramFiles%\nodejs\node.exe"
  "%LOCALAPPDATA%\Programs\nodejs\node.exe"
  "%USERPROFILE%\.local\bin\node.exe"
) do (
  if not defined NODE_BIN if exist "%%~P" set "NODE_BIN=%%~P"
)

if not defined NODE_BIN (
  for /f "delims=" %%I in ('where node.exe 2^>nul') do (
    if not defined NODE_BIN set "NODE_BIN=%%I"
  )
)

if not defined NODE_BIN goto :fallback

"%NODE_BIN%" "%SCRIPT_DIR%hook.mjs" %*
if errorlevel 1 goto :fallback
exit /b 0

:fallback
if /I "%EVENT%"=="Stop" (
  echo {"decision":"allow"}
) else (
  echo {"injectSteps":[]}
)
exit /b 0
