// Reads the registry through Microsoft.Win32, then writes a key and reads it back. Leaves HKCU\Software\LandNetfx
// behind so the test can look at it with reg.exe.
using System;
using Microsoft.Win32;

class Reg
{
    static int Main()
    {
        try
        {
            using (RegistryKey k = Registry.LocalMachine.OpenSubKey(@"Software\Microsoft\Windows NT\CurrentVersion"))
            {
                Console.WriteLine("REG_PRODUCT=" + k.GetValue("ProductName"));
                Console.WriteLine("REG_BUILD=" + k.GetValue("CurrentBuildNumber"));
            }
            using (RegistryKey k = Registry.LocalMachine.OpenSubKey(@"Software\Microsoft\NET Framework Setup\NDP\v4\Full"))
                Console.WriteLine("REG_NDP=" + (k == null ? "no key" : "Version=" + k.GetValue("Version") + " Release=" + k.GetValue("Release")));
            using (RegistryKey k = Registry.CurrentUser.CreateSubKey(@"Software\LandNetfx"))
            {
                k.SetValue("answer", 42, RegistryValueKind.DWord);
                k.SetValue("name", "wine-mono", RegistryValueKind.String);
            }
            using (RegistryKey k = Registry.CurrentUser.OpenSubKey(@"Software\LandNetfx"))
                Console.WriteLine("REG_RW={0}|{1}|{2}", k.GetValue("answer"), k.GetValue("name"), k.GetValueKind("answer"));
            return 0;
        }
        catch (Exception ex)
        {
            Console.WriteLine("REG exception " + ex);
            return 1;
        }
    }
}
