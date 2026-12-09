#!/usr/bin/env bash
# AVD をヘッドレスで起動し、sys.boot_completed=1 まで待つ共通スクリプト。
#
# 使い方: scripts/boot_emulator.sh [AVD名] [ポート] [タイムアウト秒]
#   既定: puni_arm64 / 5554 / 600
# 環境変数:
#   ACCEL=on|off  既定 on（KVM 前提。プローブで KVM 不可と判明した場合は off を指定）
set -euo pipefail

AVD_NAME="${1:-puni_arm64}"
PORT="${2:-5554}"
TIMEOUT="${3:-600}"
ACCEL="${ACCEL:-on}"
ADB="${ADB:-$ANDROID_HOME/platform-tools/adb}"
EMU="$ANDROID_HOME/emulator/emulator"
SERIAL="emulator-$PORT"

echo "[boot] AVD=$AVD_NAME port=$PORT accel=$ACCEL timeout=${TIMEOUT}s"
nohup "$EMU" -avd "$AVD_NAME" -port "$PORT" \
  -no-window -gpu swiftshader_indirect -no-audio -no-boot-anim \
  -no-snapshot -no-metrics -memory 2048 -cores 2 \
  -accel "$ACCEL" \
  > emulator-boot.log 2>&1 &
echo "[boot] emulator pid: $!"

"$ADB" -s "$SERIAL" wait-for-device || true

ELAPSED=0
while [ "$ELAPSED" -lt "$TIMEOUT" ]; do
  VAL="$("$ADB" -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
  echo "[boot] ${ELAPSED}s: sys.boot_completed=$VAL"
  if [ "$VAL" = "1" ]; then
    echo "[boot] BOOT_COMPLETED=yes (${ELAPSED}s)"
    "$ADB" -s "$SERIAL" shell getprop ro.build.version.release || true
    "$ADB" -s "$SERIAL" shell getprop ro.product.cpu.abi || true
    exit 0
  fi
  sleep 10
  ELAPSED=$((ELAPSED + 10))
done

echo "[boot] BOOT_COMPLETED=no (timeout ${TIMEOUT}s)" >&2
tail -50 emulator-boot.log >&2 || true
exit 1
