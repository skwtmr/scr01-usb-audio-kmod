#!/system/bin/sh
MODDIR="${0%/*}"
LOG="$MODDIR/service.log"
NSENTER=/system/bin/nsenter

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"
}

global_exec() {
    "$NSENTER" -t 1 -m -- "$@"
}

log "scr01_audio_policy boot-completed start"

# 1. Load USB audio kernel modules in dependency order
for m in snd-hwdep.ko snd-usbmidi-lib.ko snd-usb-audio.ko; do
    modname=$(echo "${m%.ko}" | tr '-' '_')
    if ! grep -q "^${modname} " /proc/modules 2>/dev/null; then
        if insmod "$MODDIR/kmod/$m" 2>>"$LOG"; then
            log "insmod $m ok"
        else
            log "insmod $m failed"
        fi
    fi
done

NEED_RESTART=0

# Locate policy XML (supports both new config/ layout and legacy vendor/etc/ layout)
XML_SRC="$MODDIR/config/audio_policy_configuration_sec.xml"
if [ ! -f "$XML_SRC" ] && [ -f "$MODDIR/vendor/etc/audio_policy_configuration_sec.xml" ]; then
    XML_SRC="$MODDIR/vendor/etc/audio_policy_configuration_sec.xml"
fi

# 2. Overlay only /vendor/etc in pid 1 mount namespace (never overlay /vendor root)
if [ -f "$XML_SRC" ] && ! global_exec test -f /vendor/etc/audio_policy_configuration_sec.xml; then
    log "mounting /vendor/etc overlayfs in init namespace"
    rm -rf /data/local/tmp/ov_upper /data/local/tmp/ov_work
    mkdir -p /data/local/tmp/ov_upper /data/local/tmp/ov_work
    cp "$XML_SRC" /data/local/tmp/ov_upper/audio_policy_configuration_sec.xml
    cp "$XML_SRC" /data/local/tmp/ov_upper/audio_policy_configuration.xml
    chmod 0755 /data/local/tmp/ov_upper /data/local/tmp/ov_work
    chmod 0644 /data/local/tmp/ov_upper/*.xml
    chcon -R u:object_r:vendor_configs_file:s0 /data/local/tmp/ov_upper /data/local/tmp/ov_work 2>/dev/null || true
    if global_exec mount -t overlay overlay -o lowerdir=/vendor/etc,upperdir=/data/local/tmp/ov_upper,workdir=/data/local/tmp/ov_work /vendor/etc 2>>"$LOG"; then
        log "/vendor/etc overlayfs ok"
        NEED_RESTART=1
    else
        log "/vendor/etc overlayfs failed"
    fi
fi

# 3. Bind-mount stock AOSP USB audio HAL over broken MTK USB HAL in pid 1 namespace
if [ -f /vendor/lib/hw/audio.usb.default.so ] && [ -f /vendor/lib/hw/audio.usb.mt6853.so ]; then
    if ! global_exec cmp -s /vendor/lib/hw/audio.usb.default.so /vendor/lib/hw/audio.usb.mt6853.so 2>/dev/null; then
        if global_exec mount -o bind /vendor/lib/hw/audio.usb.default.so /vendor/lib/hw/audio.usb.mt6853.so 2>>"$LOG"; then
            log "bind-mounted 32-bit audio.usb.default.so"
            NEED_RESTART=1
        else
            log "bind-mount 32-bit audio.usb.default.so failed"
        fi
    fi
fi

if [ -f /vendor/lib64/hw/audio.usb.default.so ] && [ -f /vendor/lib64/hw/audio.usb.mt6853.so ]; then
    if ! global_exec cmp -s /vendor/lib64/hw/audio.usb.default.so /vendor/lib64/hw/audio.usb.mt6853.so 2>/dev/null; then
        if global_exec mount -o bind /vendor/lib64/hw/audio.usb.default.so /vendor/lib64/hw/audio.usb.mt6853.so 2>>"$LOG"; then
            log "bind-mounted 64-bit audio.usb.default.so"
            NEED_RESTART=1
        else
            log "bind-mount 64-bit audio.usb.default.so failed"
        fi
    fi
fi

# 4. Allow AudioPlaybackCapture for AudioRelay if installed
if pm path com.azefsw.audioconnect >/dev/null 2>&1; then
    appops set com.azefsw.audioconnect PROJECT_MEDIA allow >/dev/null 2>&1 || true
fi

# 5. Restart audio HAL and audioserver so they load the overlaid policy + USB HAL
if [ "$NEED_RESTART" -eq 1 ] || ! dumpsys media.audio_policy 2>/dev/null | grep -q "audio_policy_configuration_sec.xml"; then
    log "restarting android.hardware.audio.service and audioserver"
    killall android.hardware.audio.service audioserver 2>>"$LOG" || true
fi

log "scr01_audio_policy boot-completed done"
