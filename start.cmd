@echo off
rem Builds and starts Sam's Monday Desk, then opens the dashboard.
cd /d "%~dp0"
docker compose up -d --build || (echo Docker Desktop must be running. & pause & exit /b 1)
echo Waiting for the desk to answer...
:wait
curl -fs -u superuser:SYS http://localhost:52773/api/monday/kpis >nul 2>&1 || (timeout /t 2 >nul & goto wait)
echo Ready: http://localhost:52773  (login superuser / SYS)
start http://localhost:52773
