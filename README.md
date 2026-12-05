# Samsung SCR01 (`SM-H412J` / `SCR01KDU1AVK2`) Audio Restore & USB-C DAC Kit

针对已 Root（`SCRoot` + `KernelSU-Next`）的三星 Galaxy 5G Mobile Wi-Fi **`SCR01`**（Android 11 / `mt6853` / 内核 `4.14.186-24165939`），完整修复并持久化以下两项被精简的音频能力：

1. **内录 / Wi-Fi 音频推流（`r_submix` + `AudioRelay` / `a2dp` 蓝牙音频）**
2. **系统全局 USB-C 声卡 / 解码耳放输出（支持浏览器、系统应用及海贝音乐等）**

---

## 一、一键安装与移植（新机器可直接用）

进入仓库中的 [`installer/`](installer/) 目录：

- **最简单方式（单文件免环境）**：直接下载并双击 [`installer/SCR01_Audio_Installer.exe`](installer/SCR01_Audio_Installer.exe)（约 `1.35 MB`，已内嵌 `adb`、内核模块、策略 XML 与开机自启脚本）。
- **开源脚本方式**：克隆仓库后双击 [`installer/SCR01_Audio_Setup.bat`](installer/SCR01_Audio_Setup.bat) 或运行 [`installer/SCR01_Audio_Installer.ps1`](installer/SCR01_Audio_Installer.ps1)。

### 使用步骤
1. 新 `SCR01` 开启 **USB 调试**，并已通过 **SCRoot** 激活 Root（`su` 可用）。
2. 连接电脑，运行 `SCR01_Audio_Installer.exe`（或 `SCR01_Audio_Setup.bat`），输入 `1` 回车。
3. 脚本会自动推送模块至 `/data/adb/modules/scr01_audio_policy/` 并**立即激活（无需重启）**，随后重启也会通过 `boot-completed.sh` 自动恢复。

命令行支持：
```bat
SCR01_Audio_Installer.exe --install
SCR01_Audio_Installer.exe --status
SCR01_Audio_Installer.exe --uninstall
SCR01_Audio_Installer.exe --serial <ADB_SERIAL> --install
```

详细说明见 [`installer/README.md`](installer/README.md)。

---

## 二、问题排查与技术原理总结

### 1. 音频策略缺失（`AudioPolicyConfig::setDefault`）
- 原厂 `/system/lib64/libaudiopolicymanagerdefault.so` 仅在 `/odm/etc`、`/vendor/etc`、`/system/etc` 查找 `audio_policy_configuration_sec.xml` / `audio_policy_configuration_base.xml`，设备里均缺失，导致回退到仅含 `primary` 的默认配置（无 `r_submix`、无 `usb`、无 `a2dp`）。
- 本项目提供完整自包含的 [`installer/payload/audio_policy_configuration_sec.xml`](installer/payload/audio_policy_configuration_sec.xml)，不依赖 `<xi:include>` 外部碎片文件。

### 2. 内核缺少 USB Audio 驱动（`CONFIG_SND_USB_AUDIO`）
- 原厂内核开启了 `CONFIG_MODVERSIONS=y` 与特定 `struct module` 布局（`768` 字节，`.init` 偏移 `0x158`，`.exit` 偏移 `0x2e8`）。
- 仓库 `main` 分支（配合 `samsung-src` 分支中的三星 `SM-H412J` 内核源码）通过 GitHub Actions（Android Clang `r383902` 11.0.1）编译出与真机完全匹配的：
  - `snd-hwdep.ko`
  - `snd-usbmidi-lib.ko`
  - `snd-usb-audio.ko`
- 预编译成品及校验报告已放在 [`installer/payload/kmod/`](installer/payload/kmod/)（`83/83` 符号 CRC 全匹配，`0` 缺失，`0` 不匹配）。

### 3. 系统应用 USB 声卡崩溃（MTK USB HAL 缺陷）
- 原厂 `/vendor/lib*/hw/audio.usb.mt6853.so` 在打开 USB 音频流时调用 `dlsym("createMTKAudioUSBPlaybackHandler")` 失败，导致 `android.hardware.audio.service` 在 `android::out_write` 处 `SIGSEGV` 崩溃，表现为海贝（自研 USB 独占驱动）能出声但浏览器/系统无声。
- 自启脚本将设备原厂自带的 AOSP `audio.usb.default.so`（32 位与 64 位）bind-mount 覆盖 `audio.usb.mt6853.so`，即可让浏览器及全系统正常通过 USB DAC 发声（如海贝音乐开启了 USB 独占，需退出独占或重插声卡交回系统接管）。

### 4. 开机自启与避坑：`meta-overlayfs` 导致 `SystemUI` 黑屏循环
- `SCRoot` 的 `meta-overlayfs` 若扫描到模块内存在 `vendor/` 目录，会给整个 `/vendor` 挂载 Overlay 并执行 `/data/adb/ksud kernel umount add -f 2 /vendor`。KernelSU 的 kernel umount 机制会在隔离后的应用进程中隐藏 `/vendor`，导致 `com.android.systemui` 找不到 `gralloc-mapper`（`Abort message: 'gralloc-mapper is missing'`）不断崩溃黑屏。
- 解决方案：
  1. 策略 XML 存放在模块 `config/` 目录而非 `vendor/`，并创建空文件 `skip_mount`；
  2. [`installer/payload/boot-completed.sh`](installer/payload/boot-completed.sh) 通过 `/system/bin/nsenter -t 1 -m` 直接在全局 `init` 命名空间中**仅**对 `/vendor/etc` 挂载 OverlayFS、对两份 `audio.usb.mt6853.so` 执行 bind-mount，随后重启 `android.hardware.audio.service` 与 `audioserver`。

---

## 三、仓库结构（含内核模块 CI 构建）

- `device.config`：从真机 `/proc/config.gz` 提取的内核配置。
- `Module.symvers`：从真机 `boot.img` 提取的 `__ksymtab` + `__kcrctab`（与 `/vendor/lib/modules/fpsgo.ko` 32/32 校验一致）。
- `scripts/patch_module.py` / `scripts/verify_abi.py`：模块 `vermagic`、三星 `struct module` 布局与 `genksyms` ABI CRC 自动化校验脚本。
- `.github/workflows/build.yml`：GitHub Actions 自动构建脚本。
- `installer/`：Windows 一键安装包、`.exe` 构建源码与设备端全套部署/自启脚本。
