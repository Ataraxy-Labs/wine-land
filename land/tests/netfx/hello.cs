// A .NET Framework 4.x console program: says which runtime it is on, does a little real work, exits with 42.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Text;
using System.Text.RegularExpressions;

class Hello
{
    static int Main(string[] args)
    {
        Console.WriteLine("CLR=" + Environment.Version);
        Console.WriteLine("OS=" + Environment.OSVersion);
        Console.WriteLine("BITS=" + IntPtr.Size * 8);
        string rt = "not mono";
        Type mono = Type.GetType("Mono.Runtime");
        if (mono != null)
        {
            MethodInfo m = mono.GetMethod("GetDisplayName", BindingFlags.NonPublic | BindingFlags.Static);
            rt = "Mono " + (m != null ? m.Invoke(null, null) : "?");
        }
        Console.WriteLine("RUNTIME=" + rt);
        Console.WriteLine("ARGS=" + string.Join("|", args));

        Console.WriteLine("FORMAT=" + string.Format(CultureInfo.InvariantCulture, "{0:N2}|{1:X4}|{2,6}|{3:yyyy-MM-dd}",
            1234567.891, 48879, "pad", new DateTime(2026, 12, 25)));

        var squares = new List<int>();
        for (int i = 1; i <= 10; i++) squares.Add(i * i);
        int sum = 0;
        squares.ForEach(x => sum += x);
        squares.Sort((a, b) => b.CompareTo(a));
        Console.WriteLine("LIST=count={0} sum={1} evens={2} first={3}", squares.Count, sum, squares.FindAll(x => x % 2 == 0).Count, squares[0]);

        string dir = Path.GetTempPath();
        string path = Path.Combine(dir, "land-netfx-" + Guid.NewGuid().ToString("N") + ".txt");
        File.WriteAllText(path, "line1\nline2\nh\u00e9llo\n", new UTF8Encoding(false));
        long bytes = new FileInfo(path).Length;
        string[] lines = File.ReadAllLines(path, Encoding.UTF8);
        File.Delete(path);
        Console.WriteLine("TEMP=" + dir);
        Console.WriteLine("FILE=bytes={0} lines={1} last_len={2} deleted={3}", bytes, lines.Length, lines[lines.Length - 1].Length, !File.Exists(path));

        Match mt = Regex.Match("wine-mono-11.3.0-x86.msi", @"(\d+)\.(\d+)\.(\d+)-(\w+)\.msi$");
        Console.WriteLine("REGEX={0}|{1}|{2}|{3}|{4}", mt.Groups[1].Value, mt.Groups[2].Value, mt.Groups[3].Value, mt.Groups[4].Value,
            Regex.Replace("a1b22c333", @"\d+", x => "<" + x.Length + ">"));
        return 42;
    }
}
