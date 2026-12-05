#!/system/bin/sh
MOD="/data/adb/modules/scr01_audio_policy"
NSENTER="/system/bin/nsenter"

echo "=== SCR01 Audio Uninstaller (device) ==="

"$NSENTER" -t 1 -m -- umount /vendor/lib/hw/audio.usb.mt6853.so 2>/dev/null || "$NSENTER" -t 1 -m -- umount -l /vendor/lib/hw/audio.usb.mt6853.so 2>/dev/null || true
"$NSENTER" -t 1 -m -- umount /vendor/lib64/hw/audio.usb.mt6853.so 2>/dev/null || "$NSENTER" -t 1 -m -- umount -l /vendor/lib64/hw/audio.usb.mt6853.so 2>/dev/null || true
"$NSENTER" -t 1 -m -- umount /vendor/etc 2>/dev/null || "$NSENTER" -t 1 -m -- umount -l /vendor/etc 2>/dev/null || true

rm -rf "$MOD" /data/local/tmp/ov_upper /data/local/tmp/ov_work /data/local/tmp/scr01_audio_stage

if [ -x /data/adb/ksud ]; then
    /data/adb/ksud kernel umount del /vendor >/dev/null 2>&1 || true
fi

rmmod snd_usb_audio 2>/dev/null || true
rmmod snd_usbmidi_lib 2>/dev/null || true
rmmod snd_hwdep 2>/dev/null || true

killall android.hardware.audio.service audioserver 2>/dev/null || true
sleep 2

echo "--- Current AudioPolicy Config source ---"
dumpsys media.audio_policy | grep -E "Config source" || true
echo "=== Uninstall Complete ==="
