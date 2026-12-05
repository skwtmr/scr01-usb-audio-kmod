#!/system/bin/sh
set -e

STAGE="/data/local/tmp/scr01_audio_stage"
MOD="/data/adb/modules/scr01_audio_policy"
NSENTER="/system/bin/nsenter"

echo "=== SCR01 Audio Installer (device) ==="
echo "Device : $(getprop ro.product.model) / $(getprop ro.product.device)"
echo "Build  : $(getprop ro.build.display.id)"
echo "Kernel : $(uname -r)"

if [ "$(uname -r)" != "4.14.186-24165939" ]; then
    echo "[WARN] Kernel $(uname -r) != 4.14.186-24165939 (SCR01KDU1AVK2)."
    echo "[WARN] .ko modules are built for 4.14.186-24165939; insmod may fail if ABI differs."
fi

if [ ! -d /data/adb/modules ]; then
    echo "[ERROR] /data/adb/modules not found. Please root with SCRoot / KernelSU-Next first."
    exit 1
fi

# Clean any legacy vendor/ directory inside module to guarantee meta-overlayfs never overlays /vendor
rm -rf "$MOD/vendor"
mkdir -p "$MOD/config" "$MOD/kmod"

cp "$STAGE/module.prop" "$MOD/module.prop"
cp "$STAGE/boot-completed.sh" "$MOD/boot-completed.sh"
cp "$STAGE/audio_policy_configuration_sec.xml" "$MOD/config/audio_policy_configuration_sec.xml"
cp "$STAGE/snd-hwdep.ko" "$MOD/kmod/snd-hwdep.ko"
cp "$STAGE/snd-usbmidi-lib.ko" "$MOD/kmod/snd-usbmidi-lib.ko"
cp "$STAGE/snd-usb-audio.ko" "$MOD/kmod/snd-usb-audio.ko"

# Critical: prevent meta-overlayfs from mounting /vendor or adding /vendor to ksud kernel umount
: > "$MOD/skip_mount"
if [ -x /data/adb/ksud ]; then
    /data/adb/ksud kernel umount del /vendor >/dev/null 2>&1 || true
fi

chmod 0755 "$MOD" "$MOD/config" "$MOD/kmod" "$MOD/boot-completed.sh"
chmod 0644 "$MOD/module.prop" "$MOD/skip_mount" "$MOD/config/audio_policy_configuration_sec.xml" "$MOD/kmod/"*.ko

# If upgrading XML over an already-mounted /vendor/etc overlay, refresh the mount cleanly
if "$NSENTER" -t 1 -m -- grep -q " /vendor/etc " /proc/1/mountinfo 2>/dev/null; then
    if ! cmp -s "$MOD/config/audio_policy_configuration_sec.xml" /vendor/etc/audio_policy_configuration_sec.xml 2>/dev/null; then
        "$NSENTER" -t 1 -m -- umount /vendor/etc 2>/dev/null || "$NSENTER" -t 1 -m -- umount -l /vendor/etc 2>/dev/null || true
    fi
fi

# Clean staging files
rm -rf "$STAGE"

# Activate immediately without waiting for reboot
sh "$MOD/boot-completed.sh"
sleep 3

echo ""
echo "=== Post-Install Verification ==="
echo "--- Kernel modules ---"
lsmod | grep -E "snd_usb_audio|snd_usbmidi_lib|snd_hwdep" || echo "[WARN] USB audio modules not loaded!"
echo "--- Mounts (/vendor/etc + USB HAL) ---"
grep -E "/vendor/etc|/vendor/lib.*/audio\.usb\.mt6853\.so" /proc/1/mountinfo || echo "[WARN] Mounts missing!"
echo "--- AudioPolicy config source ---"
dumpsys media.audio_policy | grep -E "Config source" || true
echo "--- SystemUI & Audio services ---"
ps -A | grep -E "com\.android\.systemui|audioserver|android\.hardware\.audio\.service" || true
echo "=== Install Complete ==="
