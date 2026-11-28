// SPDX-License-Identifier: Apache-2.0
using System.Collections.Generic;
using Mono.Cecil;
using System.Reflection;

[assembly: AssemblyVersion("1.1.0.0")]
[assembly: AssemblyDescription("Preloads compatible Windows player modules without rewriting game files.")]

namespace HellishQuartJP
{
    // Preload full Windows modules before Unity loads stripped copies by path.
    // Director must accompany Core: its PlayableDirector implementation must
    // satisfy Core's full IExposedPropertyTable interface. Otherwise reflection
    // over the game assemblies fails and Easy Save cannot register its types.
    // TextRendering restores font APIs; IMGUI restores the translator's GUI.
    public static class RuntimePatcher
    {
        public static IEnumerable<string> TargetDLLs
        {
            get { return new[] { "UnityEngine.TextRenderingModule.dll", "UnityEngine.IMGUIModule.dll", "UnityEngine.DirectorModule.dll" }; }
        }

        public static void Patch(AssemblyDefinition assembly)
        {
            // Selecting the assembly is sufficient: BepInEx serializes and
            // preloads this module even when no IL changes are necessary.
        }
    }
}
