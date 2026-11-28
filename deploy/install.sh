#!/usr/bin/env bash
# Installs or upgrades MqttForwarder as a systemd service. Run as root from the unpacked package:
#   sudo ./install.sh
# Safe to run again for an upgrade: the settings file and the outbox are kept.
set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo ./install.sh" >&2; exit 1; }
command -v systemctl >/dev/null || { echo "systemd is required" >&2; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"

# The .NET target for this machine's CPU.
case "$(uname -m)" in
    x86_64)        RID=linux-x64 ;;
    aarch64|arm64) RID=linux-arm64 ;;
    armv7l|armv8l) RID=linux-arm ;;
    *) echo "Unsupported CPU '$(uname -m)': .NET runs on x86_64, arm64 and ARMv7." >&2; exit 1 ;;
esac

# Run from the repo's deploy/ folder instead of an unpacked package: build the package first (as the
# invoking user, so artifacts/ is not owned by root), then run the installer inside it.
if [ ! -d "$HERE/app" ]; then
    if [ -x "$HERE/publish.sh" ] && [ -d "$HERE/../src/MqttForwarder" ]; then
        BUILDER="${SUDO_USER:-root}"
        echo "No app/ folder here: building the package with publish.sh (as $BUILDER)..."
        AS_BUILDER=(sudo -u "$BUILDER" -H bash -c)
        "${AS_BUILDER[@]}" 'command -v dotnet >/dev/null || [ -x "$HOME/.dotnet/dotnet" ]' || {
            echo "The .NET 10 SDK is not installed for $BUILDER. Install it, e.g.:" >&2
            echo "  sudo apt-get install -y dotnet-sdk-10.0" >&2
            exit 1
        }
        "${AS_BUILDER[@]}" "export PATH=\"\$HOME/.dotnet:\$PATH\"; $(printf %q "$HERE/publish.sh") $RID"
        exec "$HERE/../artifacts/mqttforwarder-$RID/install.sh"
    fi
    echo "No app/ folder next to install.sh. Run it from the unpacked mqttforwarder-$RID package." >&2
    exit 1
fi

# Refuse a package built for another CPU before anything is stopped or replaced. The ELF header's
# e_machine field (byte 18) says which CPU the program was built for.
case "$(od -An -tx1 -j18 -N1 "$HERE/app/MqttForwarder" | tr -d ' ')" in
    3e) PKG=linux-x64 ;;
    b7) PKG=linux-arm64 ;;
    28) PKG=linux-arm ;;
    *)  PKG=unknown ;;
esac
if [ "$PKG" != "$RID" ]; then
    echo "This package is built for $PKG, but this machine needs $RID." >&2
    echo "Build the right one with: ./deploy/publish.sh $RID" >&2
    exit 1
fi

APP=/opt/mqttforwarder
SETTINGS="$APP/local.settings.json"

id mqttforwarder >/dev/null 2>&1 \
    || useradd --system --no-create-home --shell /usr/sbin/nologin mqttforwarder

systemctl stop mqttforwarder 2>/dev/null || true

# Replace the program files, keep the settings file.
mkdir -p "$APP"
find "$APP" -mindepth 1 -maxdepth 1 ! -name local.settings.json -exec rm -rf {} +
cp -a "$HERE/app/." "$APP/"
chmod 755 "$APP/MqttForwarder"
chown -R root:root "$APP"

# First install: create the settings file from the example. It holds the API key and the MQTT password,
# so only root and the service may read it.
[ -f "$SETTINGS" ] || cp "$HERE/local.settings.json.example" "$SETTINGS"
chown root:mqttforwarder "$SETTINGS"
chmod 640 "$SETTINGS"

install -m 644 "$HERE/mqttforwarder.service" /etc/systemd/system/mqttforwarder.service
systemctl daemon-reload
systemctl enable mqttforwarder >/dev/null

if grep -q -e 'your-api-key-here' -e '192.168.1.x' "$SETTINGS"; then
    echo
    echo "Installed. Now fill in $SETTINGS (MQTT server, API key), then run:"
    echo "  sudo systemctl start mqttforwarder"
    echo "  journalctl -u mqttforwarder -f"
else
    systemctl restart mqttforwarder
    sleep 2
    systemctl --no-pager --lines=15 status mqttforwarder || true
fi
