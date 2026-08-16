@echo off
rem claude-notify - Windows CLI shim. Prefers Git Bash (PowerShell-free);
rem falls back to PowerShell only if Git Bash cannot be found.
setlocal
set "GITBASH="
if exist "%ProgramFiles%\Git\bin\bash.exe" set "GITBASH=%ProgramFiles%\Git\bin\bash.exe"
if exist "%ProgramFiles(x86)%\Git\bin\bash.exe" set "GITBASH=%ProgramFiles(x86)%\Git\bin\bash.exe"
if exist "%LocalAppData%\Programs\Git\bin\bash.exe" set "GITBASH=%LocalAppData%\Programs\Git\bin\bash.exe"
set "HERE=%~dp0"
set "HERE=%HERE:\=/%"
if defined GITBASH (
  "%GITBASH%" "%HERE%claude-notify" %*
) else (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -Sta -File "%~dp0claude-notify.ps1" %*
)
