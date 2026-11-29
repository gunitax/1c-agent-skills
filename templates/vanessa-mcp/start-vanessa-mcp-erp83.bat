@echo off
rem ============================================================
rem Vanessa Automation + MCP launcher for ERP WE project
rem Platform: 8.3.27.2074
rem Window 0: ibsrv (auto-start if cluster port 1541 is down)
rem Window 1: test client (erp_we, port 48001)
rem Window 2: test manager (va-manager) - VA + MCP server :48100
rem MCP address: http://localhost:48100/mcp
rem ============================================================

set PB=C:\Program Files\1cv8\8.3.27.2074\bin
set LOGS=C:\vanessa\logs
if not exist "%LOGS%" mkdir "%LOGS%"

rem Window 0: autonomous server (ibsrv) - auto-start if cluster port 1541 is down
powershell -NoProfile -Command "$ok=$false;try{$c=New-Object Net.Sockets.TcpClient;$ok=$c.ConnectAsync('127.0.0.1',1541).Wait(1500);$c.Close()}catch{};exit([int](-not $ok))"
if errorlevel 1 goto start_ibsrv
goto ibsrv_ok

:start_ibsrv
echo ibsrv is not running - starting C:\vanessa\start-ibsrv-erp.bat
start "ibsrv erp" "C:\vanessa\start-ibsrv-erp.bat"
echo Waiting for cluster port 1541 ...
powershell -NoProfile -Command "$n=0;while($true){try{$c=New-Object Net.Sockets.TcpClient;if($c.ConnectAsync('127.0.0.1',1541).Wait(1500)){$c.Close();exit 0};$c.Close()}catch{};$n++;if($n -ge 30){exit 1};Start-Sleep -Seconds 2}"
if errorlevel 1 echo WARNING: ibsrv is still not reachable on port 1541 - continuing anyway
:ibsrv_ok

rem user mcp: no password, dangerous-action protection is off (required by AGENTS.md)
rem Skip test client start if port 48001 is already listening
powershell -NoProfile -Command "$ok=$false;try{$c=New-Object Net.Sockets.TcpClient;$ok=$c.ConnectAsync('127.0.0.1',48001).Wait(1500);$c.Close()}catch{};exit([int](-not $ok))"
if errorlevel 1 goto start_client
echo Test client already running on port 48001 - skip
goto after_client
:start_client
start "VA testclient erp_we" "%PB%\1cv8c.exe" ENTERPRISE /IBConnectionString "Srvr=localhost:1541;Ref=erp_we;Usr=mcp;" /N"mcp" /TESTCLIENT -TPort 48001 /Lru /VLru
:after_client

rem Wait until the test client is really inside the base (title shows 1C:ERP).
rem If it is stuck (license wizard etc.) - do NOT start the manager: without a
rem live test client Vanessa launches its own clients and those end up on the
rem base-selection window (the repeated "Zapusk" popups).
echo Waiting for the test client to enter the base (up to 90 s) ...
powershell -NoProfile -Command "$ok=$false;$d=(Get-Date).AddSeconds(90);while((Get-Date) -lt $d){if(Get-Process 1cv8c -ErrorAction SilentlyContinue|Where-Object{$_.MainWindowTitle -match '1C:ERP'}){$ok=$true;break};Start-Sleep -Seconds 3};exit([int](-not $ok))"
if errorlevel 1 goto client_stuck
goto client_ok

:client_stuck
echo ============================================================
echo WARNING: test client is NOT inside the base in 90 seconds
echo (probably a license wizard window). Manager NOT started:
echo without a live test client Vanessa launches its own clients
echo and they end up on the base-selection window.
echo Close the stuck client window, fix ibsrv (fresh data dir,
echo see ibsrv skill) and run this bat again.
echo ============================================================
goto finish

:client_ok

timeout /t 5 /nobreak >nul

rem StartFeaturePlayer + reg-mcp.feature registers MCP tools
rem Skip manager start if MCP port 48100 is already listening
powershell -NoProfile -Command "$ok=$false;try{$c=New-Object Net.Sockets.TcpClient;$ok=$c.ConnectAsync('127.0.0.1',48100).Wait(1500);$c.Close()}catch{};exit([int](-not $ok))"
if errorlevel 1 goto start_mgr
echo Manager already running on port 48100 - skip
goto after_mgr
:start_mgr
start "VA manager MCP" "%PB%\1cv8c.exe" ENTERPRISE /F"C:\vanessa\va-manager" /TESTMANAGER /DisableStartupDialogs /DisableStartupMessages /Out "%LOGS%\manager-erp.log" /Execute "C:\Vanessa\vanessa-automation-single.epf" /C"StartFeaturePlayer;ЗагрузитьФичи;ВыполнитьСценарии;КаталогФич=C:\vanessa\features-mcp;runMcp;mcpPort=48100;VAParams=C:\vanessa\VAParams-mcp.json"
:after_mgr
rem After MCP-OK + feature batch (~40 s), kill leftover client-launch stubs:
rem Vanessa spawns 1cv8s stubs (wrong 8.5.1 platform) that sit on the
rem base-selection window; scenarios use the live client on 48001 anyway.
powershell -NoProfile -Command "$d=(Get-Date).AddSeconds(120);$f=0;while((Get-Date) -lt $d){$c=Get-Content 'C:\vanessa\logs\manager-erp.log' -Encoding UTF8 -ErrorAction SilentlyContinue;if($c -match 'MCP-OK'){$f=1;break};Start-Sleep -Seconds 2};if($f){Start-Sleep -Seconds 40};taskkill /F /IM 1cv8s.exe | Out-Null;if($f){echo 'MCP: OK, stubs cleaned'}else{echo 'WARNING: MCP-OK not confirmed in 120 s'}"

echo Started. MCP address: http://localhost:48100/mcp
echo Logs: %LOGS%\manager-erp.log

exit /b 0

:finish
pause