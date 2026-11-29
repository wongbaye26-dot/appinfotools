@echo off
REM Windows 入口：把参数原样转给 run_acceptance.py。
REM 优先用 `py -3`（官方安装器默认带），退回到 `python`。
REM
REM 双击（不带参数）时脚本无法运行（缺少 --artifact），这里提示用法并暂停，
REM 免得窗口一闪而过；带参数从命令行调用时不停顿，方便批处理。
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
if "%~1"=="" (
  echo 用法：run_acceptance.bat --artifact .\AppInfoTool.exe --version 3.0.0-rc.1
  pause
)
exit /b %EXITCODE%
