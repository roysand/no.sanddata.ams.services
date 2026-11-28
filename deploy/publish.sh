#!/usr/bin/env bash
# Builds a self-contained Linux package (no .NET install needed on the target machine):
#   ./deploy/publish.sh                 # linux-x64 (PC/server)
#   ./deploy/publish.sh linux-arm64     # Raspberry Pi with a 64-bit OS
#   ./deploy/publish.sh linux-arm       # Raspberry Pi with a 32-bit OS (ARMv7)
# Creates artifacts/mqttforwarder-<target>.tar.gz
# Copy it to the machine, unpack it and run install.sh there (see README, "Running as a service").
set -euo pipefail
cd "$(dirname "$0")/.."

RID="${1:-linux-x64}"
case "$RID" in
    linux-x64|linux-arm64|linux-arm) ;;
    *) echo "Unknown target '$RID'. Use linux-x64, linux-arm64 or linux-arm." >&2; exit 1 ;;
esac

NAME=mqttforwarder-$RID
OUT="artifacts/$NAME"
rm -rf "$OUT" "artifacts/$NAME.tar.gz"

dotnet publish src/MqttForwarder -c Release -r "$RID" --self-contained true -o "$OUT/app"

# Never ship secrets or local data, whatever the project file says.
rm -f "$OUT/app/local.settings.json" "$OUT/app/outbox.db"

cp deploy/install.sh deploy/mqttforwarder.service src/MqttForwarder/local.settings.json.example "$OUT/"
chmod +x "$OUT/install.sh"

COPYFILE_DISABLE=1 tar -C artifacts -czf "artifacts/$NAME.tar.gz" "$NAME"
echo "Created artifacts/$NAME.tar.gz"
