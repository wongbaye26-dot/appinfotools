# Windows runtime smoke: start the packaged executable and verify it stays alive.
#
# Scope: **startup + window maximize**. APK analysis / report export / Explorer
# thumbnail / association / installer / uninstall are covered by the Stage E
# manual acceptance checklist and (for install/uninstall)
# tool/windows_install_smoke.ps1.
#
# 为什么覆盖最大化：真实用户在 Windows 上「一最大化就闪退」，而启动冒烟一直
# 是绿的。这里用 user32 的 ShowWindow(SW_MAXIMIZE) 复现同一条路径；CI 的
# 无头桌面同样会走 WM_SIZE → 子窗口 resize → Flutter 重排。
param(
  [Parameter(Mandatory = $true)][string]$ExePath
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path $ExePath)) { throw "windows runtime smoke: exe not found: $ExePath" }

$work = Split-Path -Parent $ExePath
$p = Start-Process -FilePath $ExePath -WorkingDirectory $work -PassThru
try {
  Start-Sleep -Seconds 10
  $p.Refresh()
  if ($p.HasExited) {
    $code = $p.ExitCode
    $eventDetail = ''
    try {
      $events = Get-WinEvent -FilterHashtable @{LogName='Application'; StartTime=(Get-Date).AddMinutes(-2)} -ErrorAction SilentlyContinue |
        Where-Object { $_.Message -match 'AppInfoTool|apk_info_tool' } |
        Select-Object -First 3
      $eventDetail = ($events | ForEach-Object { $_.Message }) -join ' | '
    } catch { }
    if ($eventDetail.Length -gt 1200) { $eventDetail = $eventDetail.Substring(0, 1200) }
    Write-Host "::error title=Windows runtime smoke failed::exit=$code; $eventDetail"
    throw "windows runtime smoke: app exited during startup (exit $code)"
  }
  Write-Host 'windows runtime smoke: OK (app stayed alive for 10s)'

  # ---- maximize pass -------------------------------------------------------
  Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class AppInfoToolWinSmoke {
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
}
"@ -ErrorAction Stop
  $p.Refresh()
  $hwnd = $p.MainWindowHandle
  if ($hwnd -eq [IntPtr]::Zero) {
    Write-Host '::warning title=Windows runtime smoke::main window handle is zero, skip maximize pass'
  } else {
    [AppInfoToolWinSmoke]::ShowWindow($hwnd, 3) | Out-Null  # SW_MAXIMIZE
    Start-Sleep -Seconds 6
    $p.Refresh()
    $nativePath = Join-Path $env:TEMP 'AppInfoTool-native.log'
    $nativeLines = @()
    if (Test-Path $nativePath) { $nativeLines = Get-Content $nativePath -Tail 12 }
    $nativeBrief = ($nativeLines -join ' | ')
    if ($nativeBrief.Length -gt 700) { $nativeBrief = $nativeBrief.Substring($nativeBrief.Length - 700) }
    # 无论成败都写一条 notice：这样即使没有崩溃，也能从公共的 check-run
    # annotations 里确认「最大化这一步真的执行了」以及原生层到了哪。
    Write-Host "::notice title=Windows maximize smoke::hwnd=$hwnd alive=$(-not $p.HasExited) native=$nativeBrief"
    if ($p.HasExited) {
      $native = Join-Path $env:TEMP 'AppInfoTool-native.log'
      $nativeTail = ''
      if (Test-Path $native) {
        $nativeTail = (Get-Content $native -Tail 20) -join ' | '
      }
      if ($nativeTail.Length -gt 1500) { $nativeTail = $nativeTail.Substring($nativeTail.Length - 1500) }
      Write-Host "::error title=Windows maximize smoke failed::exit=$($p.ExitCode); native=$nativeTail"
      throw "windows runtime smoke: app exited after maximize (exit $($p.ExitCode))"
    }
    Write-Host 'windows runtime smoke: OK (app stayed alive 6s after maximize)'
  }
}
finally {
  if (-not $p.HasExited) {
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
  }
}
