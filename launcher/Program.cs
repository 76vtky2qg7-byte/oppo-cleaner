using System;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.Cryptography;
using System.Windows.Forms;

[assembly: AssemblyTitle("OPPO Cleaner")]
[assembly: AssemblyProduct("OPPO Cleaner")]
[assembly: AssemblyVersion("1.4.0.0")]
[assembly: AssemblyFileVersion("1.4.0.0")]

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        bool test = Array.IndexOf(args, "--self-test") >= 0;
        try
        {
            string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OPPOCleaner", "engine");
            Directory.CreateDirectory(root);
            using (var mutex = new System.Threading.Mutex(false, "Local\\OPPOCleaner-1.2"))
            {
                bool locked = false;
                try
                {
                    try { locked = mutex.WaitOne(0); }
                    catch (System.Threading.AbandonedMutexException) { locked = true; }
                    if (!locked) throw new InvalidOperationException("OPPO Cleaner уже запущен.");
                    string home = Extract(root);
                    string adb = Path.Combine(home, "adb.exe");
                    string script = Path.Combine(home, "wizard.ps1");
                    string database = Path.Combine(home, "uad_lists.json");
                    if (!File.Exists(adb) || !File.Exists(script) || !File.Exists(database))
                        throw new IOException("Неполный встроенный комплект.");
                    string adbVersion = "";
                    if (test)
                    {
                        var check = Run(adb, "version", home, false, false);
                        if (check.Item1 != 0 || !check.Item2.Contains("Android Debug Bridge"))
                            throw new IOException("ADB version failed: " + check.Item2);
                        adbVersion = check.Item2;
                    }
                    string powershell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
                    // EncodedCommand avoids Windows command-line quoting ambiguities.
                    string payload = "[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false); $ProgressPreference='SilentlyContinue'; $ErrorActionPreference='Stop'; try { & ([scriptblock]::Create([IO.File]::ReadAllText((Join-Path $env:OPPO_CLEANER_HOME 'wizard.ps1'),[Text.Encoding]::UTF8))) } catch { [Console]::Error.WriteLine($_.ToString() + [Environment]::NewLine + $_.ScriptStackTrace); exit 1 }";
                    string command = "-NoLogo -NoProfile -STA -EncodedCommand " + Convert.ToBase64String(System.Text.Encoding.Unicode.GetBytes(payload));
                    var result = Run(powershell, command, home, true, test);
                    if (result.Item1 != 0) throw new IOException("Мастер завершился с ошибкой:\n" + result.Item2);
                    if (test)
                    {
                        if (!result.Item2.Contains("PASS: GUI construction")) throw new IOException("GUI smoke test did not finish:\n" + result.Item2);
                        File.WriteAllText(Path.Combine(Path.GetTempPath(),"oppo-cleaner-selftest-ok.txt"),"PASS: embedded " + adbVersion + result.Item2);
                    }
                    return 0;
                }
                finally { if (locked) mutex.ReleaseMutex(); }
            }
        }
        catch (Exception ex)
        {
            if (test)
            {
                try { File.WriteAllText(Path.Combine(Path.GetTempPath(),"oppo-cleaner-selftest-error.txt"),ex.ToString()); } catch {}
            }
            else MessageBox.Show(ex.Message,"OPPO Cleaner",MessageBoxButtons.OK,MessageBoxIcon.Error);
            return 1;
        }
    }

    private static string Extract(string root)
    {
        using (Stream resource = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
        {
            if (resource == null) throw new IOException("Встроенный архив не найден.");
            string hash;
            using (var sha = SHA256.Create()) hash = BitConverter.ToString(sha.ComputeHash(resource)).Replace("-", "").ToLowerInvariant();
            resource.Position = 0;
            string home = Path.Combine(root, hash);
            Directory.CreateDirectory(home);
            using (var zip = new ZipArchive(resource, ZipArchiveMode.Read))
            {
                foreach (var item in zip.Entries)
                {
                    string target = Path.GetFullPath(Path.Combine(home,item.FullName));
                    if (!target.StartsWith(home + Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase)) throw new IOException("Недопустимый путь архива.");
                    if (String.IsNullOrEmpty(item.Name)) { Directory.CreateDirectory(target); continue; }
                    Directory.CreateDirectory(Path.GetDirectoryName(target));
                    bool same = false;
                    if (File.Exists(target))
                    {
                        using (var sha = SHA256.Create())
                        using (var existing = File.OpenRead(target))
                        using (var original = item.Open())
                            same = BitConverter.ToString(sha.ComputeHash(existing)) == BitConverter.ToString(sha.ComputeHash(original));
                    }
                    if (!same)
                    {
                        string temp = target + "." + Guid.NewGuid().ToString("N") + ".tmp";
                        try
                        {
                            using (var src = item.Open())
                            using (var dest = File.Create(temp)) src.CopyTo(dest);
                            if (File.Exists(target)) File.Replace(temp,target,null);
                            else File.Move(temp,target);
                        }
                        finally { if (File.Exists(temp)) File.Delete(temp); }
                    }
                }
            }
            return home;
        }
    }

    private static Tuple<int,string> Run(string file, string arguments, string home, bool wizard, bool smokeTest)
    {
        var start = new ProcessStartInfo(file,arguments) {
            UseShellExecute=false, CreateNoWindow=true, WorkingDirectory=home,
            RedirectStandardOutput=true, RedirectStandardError=true,
            StandardOutputEncoding=System.Text.Encoding.UTF8, StandardErrorEncoding=System.Text.Encoding.UTF8
        };
        start.EnvironmentVariables["OPPO_CLEANER_HOME"]=home;
        start.EnvironmentVariables["OPPO_CLEANER_SMOKE_TEST"]=smokeTest ? "1" : "0";
        using (var p=Process.Start(start))
        {
            var stdout=p.StandardOutput.ReadToEndAsync();
            var stderr=p.StandardError.ReadToEndAsync();
            if ((!wizard || smokeTest) && !p.WaitForExit(smokeTest ? 120000 : 20000)) { p.Kill(); throw new TimeoutException("Self-test timeout."); }
            p.WaitForExit();
            return Tuple.Create(p.ExitCode,stdout.Result+"\n"+stderr.Result);
        }
    }
}
