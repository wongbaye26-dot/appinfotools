@echo off
REM Windows 双击入口：把参数原样转给 run_acceptance.py。
REM 优先用 `py -3`（官方安装器默认带），退回到 `python`。
setlocal
where py >nul 2>nul
if %ERRORLEVEL%==0 (
  py -3 "%~dp0run_acceptance.py" %*
) else (
  python "%~dp0run_acceptance.py" %*
)
set EXITCODE=%ERRORLEVEL%
echo.
echo 退出码 %EXITCODE%（0=GO，1=NO-GO，2=未完成）
pause
exit /b %EXITCODE%
