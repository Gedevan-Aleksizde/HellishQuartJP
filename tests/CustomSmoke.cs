using System;
using System.Collections;
using System.Reflection;
using BepInEx;
using UnityEngine;
using HellishQuartJP;

[BepInPlugin("hqjp.test.custom", "HQJP Custom Smoke", "1.0.0")]
public class CustomSmoke : BaseUnityPlugin
{
    object text, tmp;
    const BindingFlags Any = BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static;
    object Field(object o, string name) { return o.GetType().GetField(name, Any).GetValue(o); }
    void Start() { Invoke("Check", 5f); }
    void Check()
    {
        try
        {
            var manager = Assembly.Load("Assembly-CSharp").GetType("I2.Loc.LocalizationManager");
            manager.GetMethod("InitializeIfNeeded").Invoke(null, null);
            manager.GetProperty("CurrentLanguage").SetValue(null, "Japanese", null);
            bool matched = false;
            foreach (var source in (IList)manager.GetField("Sources").GetValue(null))
            {
                int en = -1;
                var languages = (IList)Field(source, "mLanguages");
                for (int i = 0; i < languages.Count; i++) if ((string)Field(languages[i], "Code") == "en") en = i;
                if (en < 0) continue;
                foreach (var term in (IList)Field(source, "mTerms"))
                {
                    var words = (string[])Field(term, "Languages");
                    var expected = Plugin.Catalog.Translate("i2:" + Field(term, "Term"), words[en]);
                    if (String.IsNullOrEmpty(expected) || expected == words[en]) continue;
                    object[] englishArgs = { (string)Field(term, "Term"), null, "English", null, false, false };
                    source.GetType().GetMethod("TryGetTranslation", Any).Invoke(source, englishArgs);
                    if ((string)englishArgs[1] != words[en]) throw new Exception("English translation was modified");
                    object[] args = { (string)Field(term, "Term"), null, "Japanese", null, false, false };
                    var success = (bool)source.GetType().GetMethod("TryGetTranslation", Any).Invoke(source, args);
                    matched = success && (string)args[1] == expected;
                    break;
                }
                if (matched) break;
            }
            Logger.LogInfo("CUSTOM I2: " + matched);
            var textType = Assembly.Load("UnityEngine.UI").GetType("UnityEngine.UI.Text");
            text = new GameObject("HQJP Text Smoke").AddComponent(textType);
            var fontType = Assembly.Load("UnityEngine.TextRenderingModule").GetType("UnityEngine.Font");
            textType.GetProperty("font").SetValue(text, Activator.CreateInstance(fontType, new object[] { "Arial" }), null);
            textType.GetProperty("text").SetValue(text, "Press any button to start!", null);
            var tmpType = Assembly.Load("Unity.TextMeshPro").GetType("TMPro.TextMeshProUGUI");
            tmp = new GameObject("HQJP TMP Smoke").AddComponent(tmpType);
            tmpType.GetProperty("text").SetValue(tmp, "Press any button to start!", null);
            Invoke("Finish", 3f);
        }
        catch (Exception e) { Logger.LogError("CUSTOM FAILED: " + e); }
    }
    void Finish()
    {
        try
        {
            var value = text.GetType().GetProperty("text").GetValue(text, null);
            var font = text.GetType().GetProperty("font").GetValue(text, null);
            Logger.LogInfo("CUSTOM UI: " + value);
            Logger.LogInfo("CUSTOM FONT: " + font.GetType().GetProperty("name").GetValue(font, null));
            Logger.LogInfo("CUSTOM GLYPH: " + font.GetType().GetMethod("HasCharacter", new[] { typeof(char) }).Invoke(font, new object[] { '開' }));
            Logger.LogInfo("CUSTOM TMP: " + tmp.GetType().GetProperty("text").GetValue(tmp, null));
            var asset = tmp.GetType().GetProperty("font").GetValue(tmp, null);
            Logger.LogInfo("CUSTOM TMP GLYPH: " + asset.GetType().GetMethod("HasCharacter", new[] { typeof(char), typeof(bool), typeof(bool) })
                .Invoke(asset, new object[] { '開', true, true }));
        }
        catch (Exception e) { Logger.LogError("CUSTOM FAILED: " + e); }
    }
}
