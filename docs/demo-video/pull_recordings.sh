#!/usr/bin/env bash
# 헤드셋에 저장된 녹화 영상을 raw/ 로 복사한다. 앱을 실행하거나 멈추지 않는다.
set -euo pipefail
cd "$(dirname "$0")"
# Git Bash가 /sdcard/... 를 Windows 경로로 바꾸지 않게 한다.
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

ADB="${ADB:-}"
if [ -z "$ADB" ]; then
  ADB=$(ls -d "/c/Program Files/Unity/Hub/Editor/"*/Editor/Data/PlaybackEngines/AndroidPlayer/SDK/platform-tools/adb.exe 2>/dev/null | head -1 || true)
fi
[ -n "$ADB" ] || { echo "adb를 찾지 못했습니다. ADB=<adb 경로> 로 지정하세요."; exit 1; }

"$ADB" get-state >/dev/null 2>&1 || { echo "헤드셋이 연결되어 있지 않습니다(USB 연결 후 헤드셋에서 USB 디버깅 허용)."; exit 1; }

mkdir -p raw
SRC=/sdcard/Oculus/VideoShots
echo "헤드셋의 녹화 파일:"
"$ADB" shell ls -la "$SRC" || exit 1
for f in $("$ADB" shell ls "$SRC" | tr -d '\r'); do
  if [ -f "raw/$f" ]; then echo "이미 있음: $f"; continue; fi
  "$ADB" pull "$SRC/$f" "raw/$f"
done
echo "완료: $(pwd)/raw"
