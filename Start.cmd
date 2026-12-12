@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "FWE_SELF=%~f0"
set "FWE_SCRIPT=%~dp0FixWindowsEverything.ps1"
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%FWE_SCRIPT%" (
    echo Extract the entire ZIP first. Keep Start.cmd beside FixWindowsEverything.ps1.
    pause
    exit /b 2
)
cd /d "%SystemRoot%\System32"
"%PS%" -NoProfile -NonInteractive -Command "if (([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { exit 0 }; exit 10"
if errorlevel 11 goto failed
if errorlevel 10 goto elevate
if errorlevel 1 goto failed
echo FixWindowsEverything
echo A = Audit only    R = Full repair    Q = Quit
echo Repair can remove threats, delete temporary files and install updates and drivers.
echo Back up important files and close applications before repair.
choice /C ARQ /N /M "Choose A, R or Q: "
if errorlevel 3 exit /b 0
if errorlevel 2 goto repair
if not errorlevel 1 exit /b 1
set "FWE_MODE=Audit"
goto run
:repair
set "FWE_MODE=Repair"
:run
"%PS%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference='Stop'; if ((Get-ExecutionPolicy) -in 'Restricted','AllSigned') { throw 'Policy blocks unsigned scripts. Check Get-ExecutionPolicy -List with your administrator.' }; $p=$env:FWE_SCRIPT; $hash=(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash; if ($hash -notin '057f27d52c054d7f8b536d49362b1ad35b534d11552ba18cb6ebddff0ebd02da','4ddab35e3fe8ff3ab094dd475c31a7fba323d21f3b6f2f50cbd165fd672d4c85') { throw 'Script checksum mismatch. Extract a fresh copy of the entire repository ZIP.' }; Unblock-File -LiteralPath $p; & $p -Repair:($env:FWE_MODE -eq 'Repair'); exit $LASTEXITCODE"
set "result=%errorlevel%"
echo Exit code %result%
pause
exit /b %result%
:elevate
if /i "%~1"=="elevated" goto failed
"%PS%" -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; $child=Start-Process -FilePath $env:FWE_SELF -ArgumentList 'elevated' -Verb RunAs -Wait -PassThru; exit $child.ExitCode"
exit /b %errorlevel%
:failed
echo Could not verify administrator access. Run Start.cmd as administrator.
pause
exit /b 2
