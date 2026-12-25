@echo off
rem Opens the ClimaGuard web version like a normal program.
rem Starts Apache and MySQL (XAMPP) first when they are not running yet.
title ClimaGuard
set API=http://localhost/climaguard_api/sync.php

tasklist /FI "IMAGENAME eq httpd.exe" | find /I "httpd.exe" >nul
if errorlevel 1 start "Apache" /min C:\xampp\apache_start.bat
tasklist /FI "IMAGENAME eq mysqld.exe" | find /I "mysqld.exe" >nul
if errorlevel 1 start "MySQL" /min C:\xampp\mysql_start.bat

echo Starting ClimaGuard...
set /a TRIES=0
:wait
curl.exe -s -m 3 %API% | find "ClimaGuard API is running" >nul
if not errorlevel 1 goto open
set /a TRIES+=1
if %TRIES% GEQ 20 goto failed
ping -n 2 127.0.0.1 >nul
goto wait

:open
start "" chrome --app=http://localhost/climaguard/
exit /b 0

:failed
echo.
echo Apache or MySQL did not start. Open the XAMPP Control Panel and check both.
pause
exit /b 1
