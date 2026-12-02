using System.Diagnostics;
using System.IO.Compression;
using System.Reflection;
using System.Security.Cryptography;

namespace SfxLauncher;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        var asm = Assembly.GetExecutingAssembly();
        const string resourceName = "SfxLauncher.payload.zip";
        using var stream = asm.GetManifestResourceStream(resourceName);
        if (stream is null)
        {
            return 1;
        }

        // Compute short SHA256 hash of embedded payload so updates re-extract cleanly
        var hash = Convert.ToHexString(SHA256.HashData(stream))[..12];
        stream.Position = 0;

        var extractDir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "GMTPC_recorder",
            $"app_{hash}");

        var exePath = Path.Combine(extractDir, "gmtpc_recorder.exe");
        if (!File.Exists(exePath))
        {
            var tempDir = extractDir + "_tmp";
            if (Directory.Exists(tempDir))
            {
                Directory.Delete(tempDir, recursive: true);
            }
            Directory.CreateDirectory(tempDir);
            using (var archive = new ZipArchive(stream, ZipArchiveMode.Read))
            {
                archive.ExtractToDirectory(tempDir, overwriteFiles: true);
            }
            if (Directory.Exists(extractDir))
            {
                Directory.Delete(extractDir, recursive: true);
            }
            Directory.Move(tempDir, extractDir);
        }

        var launcherDir = Path.GetDirectoryName(Environment.ProcessPath)
            ?? Environment.CurrentDirectory;

        var psi = new ProcessStartInfo
        {
            FileName = exePath,
            WorkingDirectory = extractDir,
            UseShellExecute = false
        };
        psi.Environment["GMTPC_PORTABLE_ROOT"] = launcherDir;
        foreach (var arg in args)
        {
            psi.ArgumentList.Add(arg);
        }

        using var proc = Process.Start(psi);
        return proc is null ? 1 : 0;
    }
}
