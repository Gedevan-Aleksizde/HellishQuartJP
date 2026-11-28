using System;
using System.Linq;
using System.Reflection;
using BepInEx;
using BepInEx.Logging;
using HarmonyLib;
using UnityEngine;
using UnityEngine.SceneManagement;

[BepInPlugin("hqjp.test.save", "HQJP Save Diagnostics", "1.0.0")]
public class HQJPSaveDiagnostics : BaseUnityPlugin
{
    private static ManualLogSource output;
    private static int errors;
    private bool readSucceeded;
    private bool roundtripSucceeded;

    private void Awake()
    {
        output = Logger;
        var game = Assembly.Load("Assembly-CSharp-firstpass");
        var handler = game.GetType("ES3PlayMaker.ActionBase").GetMethod("HandleError",
            BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance);
        new Harmony("hqjp.test.save").Patch(handler,
            prefix: new HarmonyMethod(typeof(HQJPSaveDiagnostics).GetMethod("OnSaveError")));
    }

    public static void OnSaveError(string __0)
    {
        errors++;
        output.LogError("SAVE ACTION ERROR: " + __0);
    }

    private void Start() { Invoke("CheckSave", 8f); }

    private void CheckSave()
    {
        try
        {
            var game = Assembly.Load("Assembly-CSharp-firstpass");
            var es3 = game.GetType("ES3");
            var getKeys = es3.GetMethod("GetKeys", new[] { typeof(string) });
            var path = System.IO.Path.Combine(Application.persistentDataPath, "HQuart.es3");
            var keys = (string[])getKeys.Invoke(null, new object[] { path });
            Logger.LogInfo("SAVE READ: " + keys.Length + " keys");
            var load = es3.GetMethods().Single(m => m.Name == "Load" && m.IsGenericMethodDefinition &&
                m.GetParameters().Length == 2 && m.GetParameters()[0].ParameterType == typeof(string) &&
                m.GetParameters()[1].ParameterType == typeof(string));
            var loadObject = load.MakeGenericMethod(typeof(object));
            var values = keys.Select(key => loadObject.Invoke(null, new object[] { key, path })).ToArray();
            readSucceeded = true;
            Logger.LogInfo("SAVE DESERIALIZE: all keys succeeded");
            var saveObject = es3.GetMethods().Single(m => m.Name == "Save" && m.IsGenericMethodDefinition &&
                m.GetParameters().Length == 3 && m.GetParameters()[2].ParameterType == typeof(string))
                .MakeGenericMethod(typeof(object));
            var roundtrip = System.IO.Path.Combine(Application.persistentDataPath, "diagnostics-roundtrip.es3");
            if (System.IO.File.Exists(roundtrip)) System.IO.File.Delete(roundtrip);
            for (int i = 0; i < keys.Length; i++)
                saveObject.Invoke(null, new object[] { keys[i], values[i], roundtrip });
            var writtenKeys = (string[])getKeys.Invoke(null, new object[] { roundtrip });
            if (writtenKeys.Length != keys.Length) throw new Exception("Roundtrip key count mismatch");
            int scalars = 0;
            for (int i = 0; i < keys.Length; i++)
            {
                var value = loadObject.Invoke(null, new object[] { keys[i], roundtrip });
                if ((value == null) != (values[i] == null) ||
                    (value != null && value.GetType() != values[i].GetType()))
                    throw new Exception("Roundtrip type mismatch");
                if (value != null && (value.GetType().IsValueType || value is string))
                {
                    if (!value.Equals(values[i])) throw new Exception("Roundtrip scalar mismatch");
                    scalars++;
                }
            }
            roundtripSucceeded = true;
            Logger.LogInfo("SAVE ROUNDTRIP: " + keys.Length + " keys; " + scalars + " scalar values match");
        }
        catch (Exception error) { Logger.LogError("SAVE READ FAILED: " + error); }
        try { SceneManager.LoadScene("TempMenu", LoadSceneMode.Single); }
        catch (Exception error) { Logger.LogError("MENU LOAD FAILED: " + error); }
        Invoke("Finish", 10f);
    }

    private void Finish()
    {
        var textType = Assembly.Load("UnityEngine.UI").GetType("UnityEngine.UI.Text");
        int warnings = 0;
        foreach (var text in UnityEngine.Object.FindObjectsOfType(textType))
        {
            var value = (string)textType.GetProperty("text").GetValue(text, null);
            if (value != null && (value.IndexOf("might be corrupted", StringComparison.OrdinalIgnoreCase) >= 0 ||
                value.IndexOf("problem with loading your save", StringComparison.OrdinalIgnoreCase) >= 0)) warnings++;
        }
        Logger.LogInfo("SAVE RESULT: read=" + readSucceeded + "; roundtrip=" + roundtripSucceeded + "; actionErrors=" + errors +
            "; warningTexts=" + warnings + "; scene=" + SceneManager.GetActiveScene().name);
        Invoke("QuitGame", 3f);
    }

    private void QuitGame() { Application.Quit(); }
}
