// SPDX-License-Identifier: Apache-2.0
using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Text;
using BepInEx;
using BepInEx.Logging;
using HarmonyLib;
using UnityEngine;

namespace HellishQuartJP
{
    [BepInPlugin("hellishquartjp.localization", "Hellish Quart JP", "2.2.0")]
    public sealed class Plugin : BaseUnityPlugin
    {
        public static Plugin Instance;
        public static MoCatalog Catalog;
        private Harmony harmony;
        private Type manager;
        private string root;
        private string fontName;
        private string targetLanguageCode = "ja";
        private string targetLanguageName = "Japanese";
        private string languageAliases = "日本語";
        private object font, tmpFont, tmpSource;
        private bool fontWarning;
        private bool captureText;
        private StreamWriter observed;
        private readonly HashSet<string> observedTexts = new HashSet<string>(StringComparer.Ordinal);
        private readonly HashSet<MethodBase> enabledHooks = new HashSet<MethodBase>();
        [ThreadStatic] private static bool settingText;
        private const BindingFlags Any = BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static;

        private void Awake()
        {
            Instance = this;
            root = Path.GetDirectoryName(Paths.BepInExRootPath);
            targetLanguageCode = Config.Bind("Localization", "LanguageCode", "ja", "Target language code.").Value;
            targetLanguageName = Config.Bind("Localization", "LanguageName", "Japanese", "Game language name.").Value;
            languageAliases = Config.Bind("Localization", "LanguageAliases", "日本語", "Additional game language names, separated by |.").Value;
            fontName = Config.Bind("Display", "Font", "Yu Mincho", "Installed Windows font; empty keeps the game font.").Value;
            captureText = Config.Bind("Developer", "CaptureUntranslatedText", false,
                "Append missing displayed text to HQJP/Work/observed-strings.tsv for PO import.").Value;
            try { Catalog = MoCatalog.Load(Path.Combine(root, "Translations/" + targetLanguageCode + ".mo")); }
            catch (Exception error) { Catalog = null; Logger.LogWarning("Cannot load target MO catalog; export remains available: " + error.Message); }
            var game = Assembly.Load("Assembly-CSharp");
            manager = game.GetType("I2.Loc.LocalizationManager", true);
            harmony = new Harmony("hellishquartjp.localization");
            var source = game.GetType("I2.Loc.LanguageSourceData", true);
            harmony.Patch(source.GetMethod("TryGetTranslation", Any),
                postfix: new HarmonyMethod(typeof(Plugin).GetMethod("TranslateTerm")));
            HookText("UnityEngine.UI", "UnityEngine.UI.Text");
            HookText("Unity.TextMeshPro", "TMPro.TMP_Text");
            HookRender("UnityEngine.UI", "UnityEngine.UI.Text", "OnPopulateMesh");
            HookRender("Unity.TextMeshPro", "TMPro.TextMeshProUGUI", "GenerateTextMesh");
            HookRender("Unity.TextMeshPro", "TMPro.TextMeshPro", "GenerateTextMesh");
            if (Catalog != null) Logger.LogInfo("Loaded " + Catalog.Count + " " + targetLanguageCode + " MO translations. XUnity is not used.");
        }

        private void Start()
        {
            if (manager == null) return;
            InvokeRepeating("RefreshLegacyText", 1f, 0.5f);
            bool export = Config.Bind("Developer", "ExportOnStartup", false,
                "Export game English/target-language strings to HQJP/Work/game-strings.tsv. Disable after extraction.").Value;
            if (export || !String.IsNullOrEmpty(Environment.GetEnvironmentVariable("HQJP_EXPORT_DIRECTORY")))
                Invoke("ExportSources", 3f);
        }

        private void HookText(string assemblyName, string typeName)
        {
            try
            {
                var type = Assembly.Load(assemblyName).GetType(typeName, true);
                var property = type.GetProperty("text", Any);
                harmony.Patch(property.GetSetMethod(true), prefix: new HarmonyMethod(typeof(Plugin).GetMethod("TextSetter")));
                var enable = type.GetMethod("OnEnable", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic);
                if (enable != null)
                {
                    enable = enable.DeclaringType.GetMethod("OnEnable", Any | BindingFlags.DeclaredOnly);
                    if (enabledHooks.Add(enable)) harmony.Patch(enable, postfix: new HarmonyMethod(typeof(Plugin).GetMethod("TextEnabled")));
                }
            }
            catch (Exception error) { Logger.LogWarning("Text hook unavailable for " + typeName + ": " + error.Message); }
        }

        private void HookRender(string assemblyName, string typeName, string methodName)
        {
            try
            {
                var type = Assembly.Load(assemblyName).GetType(typeName, true);
                var method = type.GetMethod(methodName, Any | BindingFlags.DeclaredOnly);
                if (method == null) throw new MissingMethodException(typeName, methodName);
                harmony.Patch(method, prefix: new HarmonyMethod(typeof(Plugin).GetMethod("TextEnabled")));
                Logger.LogInfo("Text render hook: " + typeName + "." + methodName);
            }
            catch (Exception error) { Logger.LogWarning("Text render hook unavailable: " + error.Message); }
        }

        private void ObserveText(string text, object component)
        {
            if (!captureText || (Catalog != null && Catalog.IsTranslatedValue(text)) || String.IsNullOrWhiteSpace(text) || !observedTexts.Add(text)) return;
            try
            {
                if (observed == null)
                {
                    var directory = Environment.GetEnvironmentVariable("HQJP_EXPORT_DIRECTORY");
                    if (String.IsNullOrEmpty(directory)) directory = Path.Combine(root, "Work");
                    Directory.CreateDirectory(directory);
                    var path = Path.Combine(directory, "observed-strings.tsv");
                    bool header = !File.Exists(path) || new FileInfo(path).Length == 0;
                    observed = new StreamWriter(path, true, new UTF8Encoding(false));
                    observed.AutoFlush = true;
                    if (header) observed.WriteLine("context\tenglish\ttranslation\tlanguage\tdescription");
                }
                observed.WriteLine(Encode("text") + "\t" + Encode(text) + "\t" + Encode("") + "\t" +
                    Encode(targetLanguageCode) + "\t" + Encode("Observed UI: " + component.GetType().FullName));
            }
            catch (Exception error) { captureText = false; Logger.LogWarning("UI capture failed: " + error.Message); }
        }

        private static object Field(object value, string name)
        { return value.GetType().GetField(name, Any).GetValue(value); }

        private static string NormalizeCode(string code)
        { return (code ?? "").Replace('_', '-'); }

        private static int LanguageIndex(object source, string code)
        {
            var languages = (IList)Field(source, "mLanguages");
            code = NormalizeCode(code);
            for (int i = 0; i < languages.Count; i++)
                if (String.Equals(NormalizeCode((string)Field(languages[i], "Code")), code, StringComparison.OrdinalIgnoreCase)) return i;
            for (int i = 0; i < languages.Count; i++)
                if (NormalizeCode((string)Field(languages[i], "Code")).StartsWith(code + "-", StringComparison.OrdinalIgnoreCase)) return i;
            return -1;
        }

        private bool Applies(string overrideLanguage)
        {
            var language = overrideLanguage;
            if (String.IsNullOrEmpty(language))
            {
                if (manager == null) return false;
                var property = manager.GetProperty("CurrentLanguageCode");
                if (property == null) return false;
                language = (string)property.GetValue(null, null);
            }
            if (String.IsNullOrEmpty(language)) return false;
            if (String.Equals(language, targetLanguageName, StringComparison.OrdinalIgnoreCase)) return true;
            foreach (var alias in (languageAliases ?? "").Split('|'))
                if (alias.Length > 0 && String.Equals(language, alias, StringComparison.OrdinalIgnoreCase)) return true;
            language = NormalizeCode(language);
            var code = NormalizeCode(targetLanguageCode);
            return code.Length > 0 && (String.Equals(language, code, StringComparison.OrdinalIgnoreCase) ||
                language.StartsWith(code + "-", StringComparison.OrdinalIgnoreCase));
        }

        public static void TranslateTerm(object __instance, string __0, ref string __1, string __2, ref bool __result)
        {
            if (Catalog == null || Instance == null || !Instance.Applies(__2)) return;
            try
            {
                var method = __instance.GetType().GetMethod("GetTermData", new[] { typeof(string), typeof(bool) });
                var term = method.Invoke(__instance, new object[] { __0, false });
                if (term == null || Field(term, "TermType").ToString() != "Text") return;
                int en = LanguageIndex(__instance, "en");
                var texts = (string[])Field(term, "Languages");
                if (en < 0 || en >= texts.Length) return;
                var english = texts[en];
                if (String.IsNullOrEmpty(english))
                {
                    var load = __instance.GetType().GetMethod("LoadLanguage", Any);
                    if (load != null) load.Invoke(__instance, new object[] { en, false, true, false, true });
                    texts = (string[])Field(term, "Languages");
                    english = texts[en];
                }
                var translated = Catalog.Translate("i2:" + (string)Field(term, "Term"), english) ?? Catalog.TranslateText(english);
                if (translated != null) { __1 = translated; __result = true; }
            }
            catch (Exception error) { Instance.Logger.LogError("I2 translation failed: " + error.Message); }
        }

        public static void TextSetter(object __instance, ref string __0)
        {
            if (Catalog == null || Instance == null || settingText || String.IsNullOrEmpty(__0) || !Instance.Applies(null)) return;
            var translation = Catalog.TranslateText(__0);
            if (translation == null) Instance.ObserveText(__0, __instance);
            if (translation != null) __0 = translation;
            if (ContainsNonAscii(__0)) Instance.ApplyFont(__instance);
        }

        public static void TextEnabled(object __instance)
        {
            if (Catalog == null || Instance == null || settingText || !Instance.Applies(null)) return;
            try
            {
                var property = __instance.GetType().GetProperty("text", Any);
                if (property == null || property.PropertyType != typeof(string)) return;
                var text = (string)property.GetValue(__instance, null);
                var translated = Catalog.TranslateText(text);
                if (translated == null) Instance.ObserveText(text, __instance);
                if (translated != null)
                {
                    settingText = true;
                    try { property.SetValue(__instance, translated, null); }
                    finally { settingText = false; }
                    text = translated;
                }
                if (ContainsNonAscii(text)) Instance.ApplyFont(__instance);
            }
            catch (Exception error) { Instance.Logger.LogWarning("Text refresh failed: " + error.Message); }
        }

        private void RefreshLegacyText()
        {
            if (Catalog == null || !Applies(null)) return;
            try
            {
                var type = Assembly.Load("UnityEngine.TextRenderingModule").GetType("UnityEngine.TextMesh", false);
                var find = typeof(UnityEngine.Object).GetMethod("FindObjectsOfType", new[] { typeof(Type) });
                if (type == null || find == null) return;
                foreach (var component in (IEnumerable)find.Invoke(null, new object[] { type })) TextEnabled(component);
            }
            catch (Exception error) { Logger.LogWarning("Legacy text refresh failed: " + error.Message); }
        }

        private static bool ContainsNonAscii(string text)
        {
            if (text == null) return false;
            foreach (char c in text) if (c >= '\u0080') return true;
            return false;
        }

        private void ApplyFont(object text)
        {
            if (String.IsNullOrEmpty(fontName)) return;
            try
            {
                if (font == null)
                {
                    var type = Assembly.Load("UnityEngine.TextRenderingModule").GetType("UnityEngine.Font", true);
                    var create = type.GetMethod("CreateDynamicFontFromOSFont", new[] { typeof(string), typeof(int) });
                    if (create == null) throw new MissingMethodException("HQJP.FontPatcher has not restored the dynamic font factory.");
                    font = create.Invoke(null, new object[] { fontName, 16 });
                    ((UnityEngine.Object)font).name = fontName;
                    DontDestroyOnLoad((UnityEngine.Object)font);
                }
                var property = text.GetType().GetProperty("font", Any);
                if (property.PropertyType.IsInstanceOfType(font)) property.SetValue(text, font, null);
                else
                {
                    if (tmpFont == null)
                    {
                        var fontType = font.GetType();
                        var file = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Fonts), "yumin.ttf");
                        tmpSource = Activator.CreateInstance(fontType, new object[] {
                            fontName == "Yu Mincho" && File.Exists(file) ? file : fontName });
                        DontDestroyOnLoad((UnityEngine.Object)tmpSource);
                        var creator = property.PropertyType.GetMethod("CreateFontAsset", new[] { fontType });
                        tmpFont = creator.Invoke(null, new[] { tmpSource });
                        if (tmpFont == null) throw new InvalidOperationException("TextMeshPro could not create an atlas from the installed font.");
                        DontDestroyOnLoad((UnityEngine.Object)tmpFont);
                    }
                    property.SetValue(text, tmpFont, null);
                }
            }
            catch (Exception error)
            {
                if (!fontWarning) { fontWarning = true; Logger.LogWarning("Target-language font unavailable: " + error); }
            }
        }

        private void ExportSources()
        {
            try
            {
                manager.GetMethod("InitializeIfNeeded").Invoke(null, null);
                var sources = (IList)manager.GetField("Sources").GetValue(null);
                var directory = Environment.GetEnvironmentVariable("HQJP_EXPORT_DIRECTORY");
                if (String.IsNullOrEmpty(directory)) directory = Path.Combine(root, "Work");
                Directory.CreateDirectory(directory);
                int count = 0;
                using (var writer = new StreamWriter(Path.Combine(directory, "game-strings.tsv"), false, new UTF8Encoding(false)))
                {
                    writer.WriteLine("context\tenglish\ttranslation\tlanguage\tdescription");
                    foreach (var source in sources)
                    {
                        source.GetType().GetMethod("LoadAllLanguages").Invoke(source, new object[] { true });
                        int en = LanguageIndex(source, "en"), target = LanguageIndex(source, targetLanguageCode);
                        foreach (var term in (IList)Field(source, "mTerms"))
                        {
                            if (Field(term, "TermType").ToString() != "Text") continue;
                            var texts = (string[])Field(term, "Languages");
                            string english = en >= 0 && en < texts.Length ? texts[en] : null;
                            if (String.IsNullOrEmpty(english)) continue;
                            string translated = target >= 0 && target < texts.Length ? texts[target] : "";
                            writer.WriteLine(Encode("i2:" + Field(term, "Term")) + "\t" + Encode(english) + "\t" +
                                Encode(translated) + "\t" + Encode(targetLanguageCode) + "\t" + Encode((string)Field(term, "Description")));
                            count++;
                        }
                    }
                }
                Logger.LogInfo("Exported " + count + " game text terms to " + directory);
            }
            catch (Exception error) { Logger.LogError("Game text export failed: " + error); }
        }

        private static string Encode(string value)
        { return Convert.ToBase64String(Encoding.UTF8.GetBytes(value ?? "")); }
        private void OnDestroy() { if (observed != null) observed.Dispose(); if (harmony != null) harmony.UnpatchSelf(); Instance = null; }
    }
}
