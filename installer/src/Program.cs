using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Text;

namespace SCR01AudioInstaller
{
    internal class Program
    {
        private static string _workDir;
        private static string _adbExe;
        private static string _payloadDir;

        private static int Main(string[] args)
        {
            try
            {
                Console.OutputEncoding = Encoding.UTF8;
                Console.InputEncoding = Encoding.UTF8;
            }
            catch { }

            try
            {
                Console.Title = "SCR01 Audio Installer (r_submix + USB DAC)";
            }
            catch { }

            _workDir = Path.Combine(Path.GetTempPath(), "scr01_audio_kit_v110");

            try
            {
                for (int i = 0; i < args.Length; i++)
                {
                    if (args[i] == "--help" || args[i] == "-h" || args[i] == "/?")
                    {
                        PrintHelp();
                        return 0;
                    }
                }

                ExtractPayload(_workDir);
                _adbExe = Path.Combine(_workDir, "adb", "adb.exe");
                _payloadDir = Path.Combine(_workDir, "payload");

                if (!File.Exists(_adbExe))
                {
                    Console.Error.WriteLine("[ERROR] Embedded adb.exe missing.");
                    return 1;
                }

                string cliSerial = null;
                string cliAction = null;
                for (int i = 0; i < args.Length; i++)
                {
                    if (args[i] == "--serial" && i + 1 < args.Length)
                    {
                        cliSerial = args[++i];
                    }
                    else if (args[i] == "--install" || args[i] == "--status" || args[i] == "--uninstall")
                    {
                        cliAction = args[i];
                    }
                }

                if (!string.IsNullOrEmpty(cliAction))
                {
                    string serial = string.IsNullOrEmpty(cliSerial) ? SelectDevice(false) : cliSerial;
                    if (string.IsNullOrEmpty(serial)) return 1;
                    return RunAction(serial, cliAction);
                }

                RunInteractive();
                return 0;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine("[FATAL] " + ex.Message);
                WaitKeyIfInteractive(args);
                return 1;
            }
        }

        private static void PrintHelp()
        {
            Console.WriteLine("SCR01 Audio Installer v1.1.0 (r_submix + USB-C DAC + boot auto-start)");
            Console.WriteLine("Usage:");
            Console.WriteLine("  SCR01_Audio_Installer.exe                         Interactive menu");
            Console.WriteLine("  SCR01_Audio_Installer.exe --install [--serial ID] Install/update module & activate");
            Console.WriteLine("  SCR01_Audio_Installer.exe --status  [--serial ID] Inspect audio, kmod & UI status");
            Console.WriteLine("  SCR01_Audio_Installer.exe --uninstall [--serial ID] Remove module & restore stock");
        }

        private static void WaitKeyIfInteractive(string[] args)
        {
            if (args == null || args.Length == 0)
            {
                Console.WriteLine("\nPress Enter to exit...");
                Console.ReadLine();
            }
        }

        private static void ExtractPayload(string targetDir)
        {
            Directory.CreateDirectory(targetDir);
            string zipPath = Path.Combine(targetDir, "payload.zip");
            Assembly asm = Assembly.GetExecutingAssembly();
            using (Stream res = asm.GetManifestResourceStream("SCR01AudioInstaller.payload.zip"))
            {
                if (res == null)
                {
                    throw new InvalidOperationException("Embedded payload.zip resource not found.");
                }
                using (FileStream fs = File.Create(zipPath))
                {
                    res.CopyTo(fs);
                }
            }

            using (ZipArchive archive = ZipFile.OpenRead(zipPath))
            {
                foreach (ZipArchiveEntry entry in archive.Entries)
                {
                    string fullDest = Path.GetFullPath(Path.Combine(targetDir, entry.FullName));
                    if (!fullDest.StartsWith(Path.GetFullPath(targetDir) + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                    {
                        continue;
                    }
                    if (string.IsNullOrEmpty(entry.Name))
                    {
                        Directory.CreateDirectory(fullDest);
                        continue;
                    }
                    Directory.CreateDirectory(Path.GetDirectoryName(fullDest));
                    try
                    {
                        entry.ExtractToFile(fullDest, true);
                    }
                    catch (IOException)
                    {
                        // Ignore locked adb.exe / DLLs if an adb daemon is already running from this dir
                        if (!File.Exists(fullDest)) throw;
                    }
                }
            }
            try { File.Delete(zipPath); } catch { }
        }

        private static void RunInteractive()
        {
            while (true)
            {
                Console.WriteLine("=======================================================");
                Console.WriteLine("   Samsung SCR01 Audio Installer (r_submix + USB DAC)  ");
                Console.WriteLine("=======================================================");
                Console.WriteLine("Target : SM-H412J / SCR01 (4.14.186-24165939 + SCRoot)");
                Console.WriteLine("Feature: r_submix internal capture + USB-C DAC + boot auto-start");
                Console.WriteLine();
                Console.WriteLine("  [1] Install / Update & Activate Audio Module (推荐)");
                Console.WriteLine("  [2] Check Device Audio & Root Status");
                Console.WriteLine("  [3] Uninstall Module & Restore Stock Audio");
                Console.WriteLine("  [4] Connect Wi-Fi ADB (adb connect ip:port)");
                Console.WriteLine("  [0] Exit");
                Console.WriteLine();
                Console.Write("Select [1/2/3/4/0]: ");
                string choice = (Console.ReadLine() ?? "").Trim();

                if (choice == "0") break;

                if (choice == "4")
                {
                    Console.Write("Enter IP[:port] (default port 5555): ");
                    string ep = (Console.ReadLine() ?? "").Trim();
                    if (!string.IsNullOrEmpty(ep))
                    {
                        if (!ep.Contains(":")) ep += ":5555";
                        RunAdb(new[] { "connect", ep }, false);
                    }
                    Console.WriteLine();
                    continue;
                }

                string action = null;
                if (choice == "1") action = "--install";
                else if (choice == "2") action = "--status";
                else if (choice == "3") action = "--uninstall";
                else
                {
                    Console.WriteLine("Invalid choice.\n");
                    continue;
                }

                string serial = SelectDevice(true);
                if (!string.IsNullOrEmpty(serial))
                {
                    RunAction(serial, action);
                }
                Console.WriteLine("\nPress Enter to continue...");
                Console.ReadLine();
            }
        }

        private static string SelectDevice(bool interactive)
        {
            while (true)
            {
                var res = RunAdb(new[] { "devices" }, true);
                var online = new List<string>();
                var unauthorized = new List<string>();

                foreach (string raw in res.Output.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries))
                {
                    string line = raw.Trim();
                    if (line.StartsWith("List of devices") || line.StartsWith("*")) continue;
                    string[] parts = line.Split(new[] { '\t', ' ' }, StringSplitOptions.RemoveEmptyEntries);
                    if (parts.Length >= 2)
                    {
                        if (parts[1] == "device") online.Add(parts[0]);
                        else if (parts[1] == "unauthorized") unauthorized.Add(parts[0]);
                    }
                }

                if (online.Count == 0)
                {
                    Console.WriteLine("[WARN] No ready ADB device found.");
                    if (unauthorized.Count > 0)
                    {
                        Console.WriteLine("[HINT] Unauthorized device(s): " + string.Join(", ", unauthorized));
                        Console.WriteLine("       Please check SCR01 screen and tap 'Allow USB debugging'.");
                    }
                    else
                    {
                        Console.WriteLine("[HINT] Connect SCR01 via USB (USB debugging ON) or Wi-Fi ADB.");
                    }
                    if (!interactive) return null;
                    Console.Write("Press Enter to re-scan (or type 'q' to cancel): ");
                    string retry = (Console.ReadLine() ?? "").Trim();
                    if (retry.Equals("q", StringComparison.OrdinalIgnoreCase)) return null;
                    continue;
                }

                if (online.Count == 1)
                {
                    Console.WriteLine("[INFO] Selected device: " + online[0]);
                    return online[0];
                }

                Console.WriteLine("\nMultiple ADB devices detected:");
                for (int i = 0; i < online.Count; i++)
                {
                    string model = RunAdb(new[] { "-s", online[i], "shell", "getprop ro.product.model" }, true).Output.Trim();
                    Console.WriteLine(string.Format("  [{0}] {1} ({2})", i + 1, online[i], string.IsNullOrEmpty(model) ? "unreachable" : model));
                }
                if (!interactive) return online[0];

                Console.Write("Choose device number [1-" + online.Count + "]: ");
                int idx;
                if (int.TryParse((Console.ReadLine() ?? "").Trim(), out idx) && idx >= 1 && idx <= online.Count)
                {
                    return online[idx - 1];
                }
                Console.WriteLine("Invalid selection.");
            }
        }

        private static bool EnsureRoot(string serial)
        {
            var ping = RunAdb(new[] { "-s", serial, "shell", "echo ADB_OK" }, true);
            if (ping.ExitCode != 0 || !ping.Output.Contains("ADB_OK"))
            {
                Console.WriteLine("[ERROR] Device " + serial + " is unreachable over ADB (maybe disconnected or stale Wi-Fi ADB).");
                if (!string.IsNullOrEmpty(ping.Output.Trim()))
                {
                    Console.WriteLine("        Output: " + ping.Output.Trim());
                }
                return false;
            }

            var idRes = RunAdb(new[] { "-s", serial, "shell", "su -c id" }, true);
            if (idRes.ExitCode == 0 && idRes.Output.Contains("uid=0"))
            {
                return true;
            }
            Console.WriteLine("[ERROR] 'su' root is not active on device " + serial + ".");
            Console.WriteLine("        Wait ~60s after boot or open SCRoot on SCR01 to activate Root first.");
            if (!string.IsNullOrEmpty(idRes.Output.Trim()))
            {
                Console.WriteLine("        Output: " + idRes.Output.Trim());
            }
            return false;
        }

        private static int RunAction(string serial, string action)
        {
            if (!EnsureRoot(serial)) return 1;

            if (action == "--install")
            {
                Console.WriteLine("\n[1/3] Staging module files to /data/local/tmp/scr01_audio_stage ...");
                RunAdbOrThrow(new[] { "-s", serial, "shell", "mkdir -p /data/local/tmp/scr01_audio_stage" });

                string[] rootFiles = {
                    "module.prop",
                    "boot-completed.sh",
                    "audio_policy_configuration_sec.xml",
                    "device_install.sh"
                };
                foreach (string f in rootFiles)
                {
                    string localPath = Path.Combine(_payloadDir, f);
                    Console.WriteLine("  push " + f);
                    RunAdbOrThrow(new[] { "-s", serial, "push", localPath, "/data/local/tmp/scr01_audio_stage/" + f });
                }

                string[] koFiles = { "snd-hwdep.ko", "snd-usbmidi-lib.ko", "snd-usb-audio.ko" };
                foreach (string k in koFiles)
                {
                    string localPath = Path.Combine(_payloadDir, "kmod", k);
                    Console.WriteLine("  push kmod/" + k);
                    RunAdbOrThrow(new[] { "-s", serial, "push", localPath, "/data/local/tmp/scr01_audio_stage/" + k });
                }

                Console.WriteLine("\n[2/3] Installing module & activating audio services ...");
                var res = RunAdb(new[] { "-s", serial, "shell", "su -c 'sh /data/local/tmp/scr01_audio_stage/device_install.sh'" }, false);
                if (res.ExitCode != 0)
                {
                    Console.WriteLine("[ERROR] device_install.sh exited with code " + res.ExitCode);
                    return res.ExitCode;
                }
                Console.WriteLine("\n[3/3] Done! r_submix + USB DAC + boot auto-start are installed.");
                return 0;
            }
            else if (action == "--status")
            {
                string localPath = Path.Combine(_payloadDir, "device_status.sh");
                RunAdbOrThrow(new[] { "-s", serial, "push", localPath, "/data/local/tmp/scr01_status.sh" });
                var res = RunAdb(new[] { "-s", serial, "shell", "su -c 'sh /data/local/tmp/scr01_status.sh; rm -f /data/local/tmp/scr01_status.sh'" }, false);
                return res.ExitCode;
            }
            else if (action == "--uninstall")
            {
                Console.Write("Confirm uninstall scr01_audio_policy from " + serial + "? [y/N]: ");
                string ans = (Console.ReadLine() ?? "").Trim();
                if (!ans.Equals("y", StringComparison.OrdinalIgnoreCase) && !ans.Equals("yes", StringComparison.OrdinalIgnoreCase))
                {
                    Console.WriteLine("Cancelled.");
                    return 0;
                }
                string localPath = Path.Combine(_payloadDir, "device_uninstall.sh");
                RunAdbOrThrow(new[] { "-s", serial, "push", localPath, "/data/local/tmp/scr01_uninstall.sh" });
                var res = RunAdb(new[] { "-s", serial, "shell", "su -c 'sh /data/local/tmp/scr01_uninstall.sh; rm -f /data/local/tmp/scr01_uninstall.sh'" }, false);
                return res.ExitCode;
            }
            return 1;
        }

        private class CmdResult
        {
            public int ExitCode;
            public string Output;
        }

        private static void RunAdbOrThrow(string[] arguments)
        {
            var r = RunAdb(arguments, true);
            if (r.ExitCode != 0)
            {
                throw new InvalidOperationException("adb failed (" + string.Join(" ", arguments) + "): " + r.Output);
            }
        }

        private static CmdResult RunAdb(string[] arguments, bool captureQuietly)
        {
            var psi = new ProcessStartInfo
            {
                FileName = _adbExe,
                Arguments = BuildArguments(arguments),
                UseShellExecute = false,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                CreateNoWindow = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8
            };

            var sb = new StringBuilder();
            using (var proc = Process.Start(psi))
            {
                proc.OutputDataReceived += (s, e) =>
                {
                    if (e.Data != null)
                    {
                        sb.AppendLine(e.Data);
                        if (!captureQuietly) Console.WriteLine(e.Data);
                    }
                };
                proc.ErrorDataReceived += (s, e) =>
                {
                    if (e.Data != null)
                    {
                        sb.AppendLine(e.Data);
                        if (!captureQuietly) Console.Error.WriteLine(e.Data);
                    }
                };
                proc.BeginOutputReadLine();
                proc.BeginErrorReadLine();
                proc.WaitForExit();
                return new CmdResult { ExitCode = proc.ExitCode, Output = sb.ToString() };
            }
        }

        private static string BuildArguments(string[] args)
        {
            var quoted = new List<string>(args.Length);
            foreach (string a in args)
            {
                if (a.IndexOfAny(new[] { ' ', '\t', '"' }) >= 0)
                {
                    quoted.Add("\"" + a.Replace("\"", "\\\"") + "\"");
                }
                else
                {
                    quoted.Add(a);
                }
            }
            return string.Join(" ", quoted);
        }
    }
}
