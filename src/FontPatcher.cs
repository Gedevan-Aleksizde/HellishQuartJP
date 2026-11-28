// SPDX-License-Identifier: Apache-2.0
using System.Collections.Generic;
using System.Linq;
using Mono.Cecil;
using Mono.Cecil.Cil;

namespace HellishQuartJP
{
    // Restore only the stripped dynamic-font factory. Keep the game's own
    // module, types and interfaces; no replacement UnityEngine DLL is shipped.
    public static class FontPatcher
    {
        public static IEnumerable<string> TargetDLLs { get { return new[] { "UnityEngine.TextRenderingModule.dll" }; } }
        public static void Patch(AssemblyDefinition assembly)
        {
            var module = assembly.MainModule;
            var font = module.GetType("UnityEngine.Font");
            if (font.Methods.Any(m => m.Name == "CreateDynamicFontFromOSFont" && m.Parameters.Count == 2 &&
                m.Parameters[0].ParameterType.FullName == "System.String")) return;
            var native = font.Methods.FirstOrDefault(m => m.Name == "Internal_CreateDynamicFont");
            if (native == null)
            {
                native = new MethodDefinition("Internal_CreateDynamicFont",
                    MethodAttributes.Private | MethodAttributes.Static | MethodAttributes.HideBySig, module.TypeSystem.Void);
                native.ImplAttributes = MethodImplAttributes.InternalCall;
                native.Parameters.Add(new ParameterDefinition("self", ParameterAttributes.None, font));
                native.Parameters.Add(new ParameterDefinition("names", ParameterAttributes.None, new ArrayType(module.TypeSystem.String)));
                native.Parameters.Add(new ParameterDefinition("size", ParameterAttributes.None, module.TypeSystem.Int32));
                font.Methods.Add(native);
            }
            var baseCtor = font.Methods.First(m => m.IsConstructor && m.HasBody).Body.Instructions
                .Where(i => i.OpCode == OpCodes.Call).Select(i => i.Operand as MethodReference)
                .First(m => m != null && m.Name == ".ctor" && m.DeclaringType.FullName == "UnityEngine.Object");
            var ctor = new MethodDefinition(".ctor", MethodAttributes.Private | MethodAttributes.HideBySig |
                MethodAttributes.SpecialName | MethodAttributes.RTSpecialName, module.TypeSystem.Void);
            ctor.Parameters.Add(new ParameterDefinition("names", ParameterAttributes.None, new ArrayType(module.TypeSystem.String)));
            ctor.Parameters.Add(new ParameterDefinition("size", ParameterAttributes.None, module.TypeSystem.Int32));
            var il = ctor.Body.GetILProcessor();
            il.Emit(OpCodes.Ldarg_0); il.Emit(OpCodes.Call, baseCtor);
            il.Emit(OpCodes.Ldarg_0); il.Emit(OpCodes.Ldarg_1); il.Emit(OpCodes.Ldarg_2);
            il.Emit(OpCodes.Call, native); il.Emit(OpCodes.Ret);
            font.Methods.Add(ctor);
            var factory = new MethodDefinition("CreateDynamicFontFromOSFont",
                MethodAttributes.Public | MethodAttributes.Static | MethodAttributes.HideBySig, font);
            factory.Parameters.Add(new ParameterDefinition("name", ParameterAttributes.None, module.TypeSystem.String));
            factory.Parameters.Add(new ParameterDefinition("size", ParameterAttributes.None, module.TypeSystem.Int32));
            il = factory.Body.GetILProcessor();
            il.Emit(OpCodes.Ldc_I4_1); il.Emit(OpCodes.Newarr, module.TypeSystem.String); il.Emit(OpCodes.Dup);
            il.Emit(OpCodes.Ldc_I4_0); il.Emit(OpCodes.Ldarg_0); il.Emit(OpCodes.Stelem_Ref);
            il.Emit(OpCodes.Ldarg_1); il.Emit(OpCodes.Newobj, ctor); il.Emit(OpCodes.Ret);
            font.Methods.Add(factory);
        }
    }
}
