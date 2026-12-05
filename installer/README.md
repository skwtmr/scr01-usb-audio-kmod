# SCR01 一键音频修复与移植安装包 (`r_submix` + USB-C 声卡 + 开机自启)

适用机型：**Samsung Galaxy 5G Mobile Wi-Fi (`SCR01` / `SM-H412J`)**  
目标系统：Android 11 / `SCR01KDU1AVK2` / 内核 `4.14.186-24165939` + `SCRoot` (`KernelSU-Next`)

---

## 包含内容

1. **`SCR01_Audio_Installer.exe`**（单文件便携版）：内嵌 `adb`、内核模块、音频策略与自启脚本，直接复制到任意 Windows 电脑即可运行。
2. **`SCR01_Audio_Setup.bat` / `SCR01_Audio_Installer.ps1`**（透明脚本版）：与 EXE 功能完全一致，可自行查看或修改。
3. **`payload/`**：
   - `kmod/snd-hwdep.ko`、`snd-usbmidi-lib.ko`、`snd-usb-audio.ko`：基于三星 `SM-H412J` 官方内核源码针对 `4.14.186-24165939` 编译并通过全部 83 个导出符号 CRC 校验的 USB Audio 内核模块。
   - `audio_policy_configuration_sec.xml`：完整独立的音频策略（恢复 `r_submix` 内录、`usb` 声卡输出/输入、`a2dp` 蓝牙、`primary`）。
   - `boot-completed.sh`：开机在 `SCRoot` 激活后自动加载 `.ko` 模块、在 `pid 1` 全局命名空间挂载 `/vendor/etc` OverlayFS、将系统自带的 AOSP `audio.usb.default.so` bind-mount 覆盖有缺陷的联发科 `audio.usb.mt6853.so`，并重启 `audioserver` 与音频 HAL。
   - `module.prop`：KernelSU 模块元数据（部署时自动生成 `skip_mount`，避免 `meta-overlayfs` 挂载整个 `/vendor` 导致 `SystemUI` `gralloc-mapper is missing` 黑屏崩溃）。

---

## 移植到新机器的步骤

1. **新 SCR01 先完成基础准备**：
   - 开启 **USB 调试**（或无线 ADB）。
   - 已安装并激活 **SCRoot**（`su` 可用，`/data/adb/modules` 目录存在）。
2. **电脑端运行安装程序**：
   - 直接双击 **`SCR01_Audio_Installer.exe`**（或 **`SCR01_Audio_Setup.bat`**）。
   - 输入 **`1`** 回车，工具会自动检测设备、推送文件、部署至 `/data/adb/modules/scr01_audio_policy/` 并**立即激活（无需重启即可测试）**。
3. **命令行用法（可选）**：
   ```bat
   SCR01_Audio_Installer.exe --install
   SCR01_Audio_Installer.exe --status
   SCR01_Audio_Installer.exe --uninstall
   SCR01_Audio_Installer.exe --serial RFBTB01DMDK --install
   ```

---

## 注意事项

- **海贝音乐独占模式**：如果使用海贝音乐打开了“USB 独占访问”，系统浏览器等应用在独占期间无法共享该声卡；关闭独占或重新插拔声卡即可由 Android 系统统一接管输出。
- **跨固件版本**：如果新机器不是 `4.14.186-24165939`，`.ko` 内核模块可能因内核符号校验不同而无法加载，但 `r_submix` 策略仍可正常启用；同版本源码与编译工具链位于 [scr01-usb-audio-kmod](file:///C:/Users/Riddle/.gemini/antigravity/scratch/scr01-usb-audio-kmod)。
