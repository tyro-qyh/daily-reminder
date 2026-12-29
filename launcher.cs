using System;
using System.Diagnostics;
using System.IO;
using System.Text;

class ReminderLauncher
{
    static string Quote(string value)
    {
        if (value.Length == 0) return "\"\"";
        bool needQuotes = false;
        foreach (char c in value)
        {
            if (char.IsWhiteSpace(c) || c == '"') { needQuotes = true; break; }
        }
        if (!needQuotes) return value;
        return "\"" + value.Replace("\"", "\\\"") + "\"";
    }

    static int Main(string[] args)
    {
        string root = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(root, "reminder.ps1");
        string powershell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");

        try
        {
            if (!File.Exists(script)) throw new FileNotFoundException("reminder.ps1 not found", script);

            StringBuilder arguments = new StringBuilder();
            arguments.Append("-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ");
            arguments.Append(Quote(script));
            foreach (string arg in args)
            {
                arguments.Append(' ');
                arguments.Append(Quote(arg));
            }

            ProcessStartInfo info = new ProcessStartInfo();
            info.FileName = powershell;
            info.Arguments = arguments.ToString();
            info.WorkingDirectory = root;
            info.UseShellExecute = false;
            info.CreateNoWindow = true;
            info.WindowStyle = ProcessWindowStyle.Hidden;
            Process.Start(info);
            return 0;
        }
        catch (Exception ex)
        {
            try
            {
                File.AppendAllText(
                    Path.Combine(root, "launcher-error.log"),
                    DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + ex.ToString() + Environment.NewLine,
                    Encoding.UTF8);
            }
            catch { }
            return 1;
        }
    }
}
