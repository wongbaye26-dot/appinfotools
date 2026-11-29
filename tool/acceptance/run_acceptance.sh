#!/usr/bin/env bash
# Linux / macOS 入口：把参数原样转给 run_acceptance.py。
#
# 用法示例：
#   ./run_acceptance.sh --artifact ~/Downloads/AppInfoTool-3.0.0-rc.1-Linux-x86_64.AppImage \
#       --version 3.0.0-rc.1
set -u
here="$(cd "$(dirname "$0")" && pwd)"
if ! command -v python3 >/dev/null 2>&1; then
  echo "需要 python3（Ubuntu: sudo apt install python3；macOS 自带）" >&2
  exit 2
fi
exec python3 "$here/run_acceptance.py" "$@"
