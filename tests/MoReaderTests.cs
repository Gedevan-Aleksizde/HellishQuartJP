using System;
using System.IO;
using HellishQuartJP;
public static class MoReaderTests
{
    public static int Main(string[] args)
    {
        var catalog = MoCatalog.Load(args[0]);
        if (catalog.Translate("menu", "Open") != "開く" || catalog.Translate("status", "Open") != "開放") return 1;
        if (catalog.Translate("text", "Unknown") != null) return 2;
        bool invalid = false;
        try { MoCatalog.Load(args[1]); } catch (InvalidDataException) { invalid = true; }
        if (!invalid) return 3;
        Console.WriteLine("C# MO reader: contexts and malformed input passed.");
        return 0;
    }
}
