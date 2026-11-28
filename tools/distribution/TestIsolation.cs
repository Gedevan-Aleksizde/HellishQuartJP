// Test fixture only. Never included in a release.
using System;
using System.Collections.Generic;
using Mono.Cecil;
using Mono.Cecil.Cil;
public static class HQJPTestIsolation
{
    public static IEnumerable<string> TargetDLLs { get { return new[] { "UnityEngine.CoreModule.dll" }; } }
    public static void Patch(AssemblyDefinition assembly)
    {
        var path = Environment.GetEnvironmentVariable("HQJP_TEST_SAVE_DIRECTORY");
        if (String.IsNullOrEmpty(path)) throw new InvalidOperationException("No isolated save path supplied.");
        foreach (var method in assembly.MainModule.GetType("UnityEngine.Application").Methods)
        {
            if (method.Name != "get_persistentDataPath") continue;
            method.ImplAttributes = MethodImplAttributes.IL;
            method.Body = new MethodBody(method);
            var il = method.Body.GetILProcessor();
            il.Append(il.Create(OpCodes.Ldstr, path)); il.Append(il.Create(OpCodes.Ret));
        }
    }
}
