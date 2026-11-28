using System;
using System.Reflection;
using BepInEx;
using UnityEngine;

[BepInPlugin("hqjp.investigation.smoke", "HQJP Distribution Smoke", "1.0.0")]
public class HQJPDistributionSmoke : BaseUnityPlugin
{
    private object sample;

    private void Start() { Invoke("Check", 10f); }

    private void Check()
    {
        try
        {
            foreach (var assembly in AppDomain.CurrentDomain.GetAssemblies())
            {
                var name = assembly.GetName().Name;
                if (name == "MonoMod.Utils" || name == "XUnity.Common" ||
                    name == "UnityEngine.TextRenderingModule")
                    Logger.LogInfo("SMOKE ASSEMBLY: " + assembly.FullName + " => " + assembly.Location);
            }
            var core = Assembly.Load("XUnity.AutoTranslator.Plugin.Core");
            var api = core.GetType("XUnity.AutoTranslator.Plugin.Core.AutoTranslator")
                .GetProperty("Default").GetValue(null, null);
            var method = core.GetType("XUnity.AutoTranslator.Plugin.Core.ITranslator")
                .GetMethod("TryTranslate", new[] { typeof(string), typeof(string).MakeByRefType() });
            object[] args = { "Press any button to start!", null };
            Logger.LogInfo("SMOKE CACHE: " + method.Invoke(api, args) + " => " + args[1]);
            var textType = Assembly.Load("UnityEngine.UI").GetType("UnityEngine.UI.Text");
            sample = new GameObject("HQJP Smoke Text").AddComponent(textType);
            var fontType = Assembly.Load("UnityEngine.TextRenderingModule").GetType("UnityEngine.Font");
            var initialFont = fontType.GetMethod("CreateDynamicFontFromOSFont", new[] { typeof(string), typeof(int) })
                .Invoke(null, new object[] { "Arial", 12 });
            textType.GetProperty("font").SetValue(sample, initialFont, null);
            textType.GetProperty("text").SetValue(sample, "Press any button to start!", null);
            Invoke("Finish", 3f);
        }
        catch (Exception error)
        {
            Logger.LogError("SMOKE FAILED: " + error);
            Invoke("QuitGame", 2f);
        }
    }

    private void Finish()
    {
        try
        {
            Logger.LogInfo("SMOKE UI: " + sample.GetType().GetProperty("text").GetValue(sample, null));
            var font = sample.GetType().GetProperty("font").GetValue(sample, null);
            Logger.LogInfo("SMOKE FONT: " + font.GetType().GetProperty("name").GetValue(font, null));
            Logger.LogInfo("SMOKE GLYPH: " + font.GetType().GetMethod("HasCharacter", new[] { typeof(char) })
                .Invoke(font, new object[] { (char)0x958b }));
        }
        catch (Exception error) { Logger.LogError("SMOKE FAILED: " + error); }
        // Allow BepInEx's buffered disk logger to flush the final results.
        Invoke("QuitGame", 2f);
    }

    private void QuitGame() { Application.Quit(); }
}
