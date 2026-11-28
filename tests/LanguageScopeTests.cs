// Runs the production Plugin hooks without loading Unity or touching game saves.
using System;
using System.Collections;
using System.Reflection;
using HellishQuartJP;

public static class LanguageScopeTests
{
    public static string CurrentLanguageCode { get; set; }
    public sealed class Language { public string Code = "en"; }
    public sealed class TermData
    {
        public string TermType = "Text", Term = "sample";
        public string[] Languages = { "Original" };
    }
    public sealed class Source
    {
        public IList mLanguages = new ArrayList { new Language() };
        public TermData term = new TermData();
        public TermData GetTermData(string key, bool allowCategory) { return term; }
        public void LoadLanguage(int index, bool unload, bool fallback, bool special, bool force)
        { if (unload || special || !force) throw new Exception("Unsafe language load"); term.Languages[index] = "Original"; }
    }
    public sealed class Text { public string text { get; set; } }

    static void Check(string actual, string expected)
    {
        if (actual != expected) throw new Exception("Expected " + expected + ", got " + actual);
    }
    static void CheckTerm(string language, bool translate)
    {
        string text = "Original";
        bool result = false;
        Plugin.TranslateTerm(new Source(), "sample", ref text, language, ref result);
        Check(text, translate ? "TranslatedTerm" : "Original");
        if (result != translate) throw new Exception("Unexpected translation result");
    }
    public static void Main(string[] args)
    {
        Plugin.Catalog = MoCatalog.Load(args[0]);
        Plugin.Instance = new Plugin();
        typeof(Plugin).GetField("manager", BindingFlags.Instance | BindingFlags.NonPublic)
            .SetValue(Plugin.Instance, typeof(LanguageScopeTests));
        foreach (string language in new[] { "en", "en-US", "English", "pl", "de", "", null, "ja", "ja-JP", "JA", "Japanese", "日本語" })
        {
            CurrentLanguageCode = language;
            bool japanese = language == "ja" || language == "ja-JP" || language == "JA" || language == "Japanese" || language == "日本語";
            CheckTerm(null, japanese);
            // An explicit I2 request takes precedence over the selected language.
            CheckTerm("English", false);
            CheckTerm("Japanese", true);
            string text = "Original";
            Plugin.TextSetter(new Text(), ref text);
            Check(text, japanese ? "TranslatedFallback" : "Original");
            var ui = new Text { text = "Original" };
            Plugin.TextEnabled(ui);
            Check(ui.text, japanese ? "TranslatedFallback" : "Original");
        }
        foreach (var pair in new[] { new[] { "targetLanguageCode", "fr" }, new[] { "targetLanguageName", "French" }, new[] { "languageAliases", "Français" } })
            typeof(Plugin).GetField(pair[0], BindingFlags.Instance | BindingFlags.NonPublic).SetValue(Plugin.Instance, pair[1]);
        foreach (var language in new[] { "en", "English", "Japanese", "日本語", "ja", "de", "fr", "fr-CA", "FR", "French", "Français" })
        {
            CurrentLanguageCode = language;
            bool french = language == "fr" || language == "fr-CA" || language == "FR" || language == "French" || language == "Français";
            CheckTerm(null, french);
            CheckTerm("French", true);
            CheckTerm("Japanese", false);
            string value = "Original";
            Plugin.TextSetter(new Text(), ref value);
            Check(value, french ? "TranslatedFallback" : "Original");
            var ui = new Text { text = "Original" };
            Plugin.TextEnabled(ui);
            Check(ui.text, french ? "TranslatedFallback" : "Original");
        }
        CurrentLanguageCode = "fr";
        var unloaded = new Source();
        unloaded.term.Languages[0] = "";
        string recovered = "";
        bool recoveredResult = false;
        Plugin.TranslateTerm(unloaded, "sample", ref recovered, null, ref recoveredResult);
        Check(recovered, "TranslatedTerm");
        if (!recoveredResult) throw new Exception("Unloaded English was not recovered");
        Check(Plugin.Catalog.TranslateText("Only I2"), "I2 fallback");
        Check(Plugin.Catalog.TranslateText("Only I2\r\n"), "I2 fallback");
        Check(Plugin.Catalog.TranslateText("Ambiguous"), null);
        Check(Plugin.Catalog.TranslateText("  SMALLSWORD:\r\n"), "スモールソード：");
        var render = new Text { text = "Only I2" };
        Plugin.TextEnabled(render);
        Check(render.text, "I2 fallback");
        CurrentLanguageCode = "en";
        render.text = "Only I2";
        Plugin.TextEnabled(render);
        Check(render.text, "Only I2");
        typeof(Plugin).GetField("manager", BindingFlags.Instance | BindingFlags.NonPublic).SetValue(Plugin.Instance, null);
        CheckTerm(null, false);
        Console.WriteLine("PASS: I2, text setter and OnEnable respect Japanese/French target settings and explicit language overrides.");
    }
}

// Minimal host APIs for exercising the actual production hooks in a console process.
namespace UnityEngine
{
    public class Object { public string name; }
    public class MonoBehaviour : Object
    {
        protected void Invoke(string method, float delay) { }
        protected void InvokeRepeating(string method, float delay, float repeat) { }
        protected static void DontDestroyOnLoad(Object value) { }
    }
}
namespace BepInEx.Logging
{
    public class ManualLogSource
    {
        public void LogInfo(object value) { }
        public void LogWarning(object value) { }
        public void LogError(object value) { throw new Exception(value.ToString()); }
    }
}
namespace BepInEx
{
    public class BepInPlugin : Attribute { public BepInPlugin(string id, string name, string version) { } }
    public class BaseUnityPlugin : UnityEngine.MonoBehaviour
    {
        public BepInEx.Logging.ManualLogSource Logger = new BepInEx.Logging.ManualLogSource();
        public ConfigFile Config = new ConfigFile();
    }
    public class ConfigEntry<T> { public T Value; }
    public class ConfigFile
    {
        public ConfigEntry<T> Bind<T>(string section, string key, T value, string description)
        { return new ConfigEntry<T> { Value = value }; }
    }
    public static class Paths { public static string BepInExRootPath = "."; }
}
namespace HarmonyLib
{
    public class HarmonyMethod { public HarmonyMethod(MethodInfo method) { } }
    public class Harmony
    {
        public Harmony(string id) { }
        public void Patch(MethodBase original, HarmonyMethod prefix = null, HarmonyMethod postfix = null) { }
        public void UnpatchSelf() { }
    }
}
