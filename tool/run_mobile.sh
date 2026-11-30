#!/bin/zsh
# 웹(Chrome 7357)은 그대로 두고, 연결된 기기/시뮬레이터로 네이티브 앱을 실행한다.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ "${1:-}" == "--devices" ]]; then
  flutter devices
  exit 0
fi

DEVICE="${1:-}"
if [[ -z "$DEVICE" ]]; then
  echo "사용법: tool/run_mobile.sh <deviceId>"
  echo "기기 목록: tool/run_mobile.sh --devices"
  echo "예: tool/run_mobile.sh android"
  echo "예: tool/run_mobile.sh ios"
  exit 1
fi

flutter pub get
flutter run -d "$DEVICE"
