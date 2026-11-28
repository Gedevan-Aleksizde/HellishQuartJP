// SPDX-License-Identifier: Apache-2.0
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace HellishQuartJP
{
    public sealed class MoCatalog
    {
        private readonly Dictionary<string, string> entries = new Dictionary<string, string>(StringComparer.Ordinal);
        public int Count { get { return entries.Count; } }
        public string Translate(string context, string english)
        {
            if (String.IsNullOrEmpty(english)) return null;
            string result;
            return entries.TryGetValue(context + "\u0004" + english, out result) ? result : null;
        }
        private readonly HashSet<string> translatedValues = new HashSet<string>(StringComparer.Ordinal);
        public bool IsTranslatedValue(string text) { return translatedValues.Contains(Normalize(text)); }
        private readonly Dictionary<string, string> normalized = new Dictionary<string, string>(StringComparer.Ordinal);
        private readonly Dictionary<string, string> textFallback = new Dictionary<string, string>(StringComparer.Ordinal);
        private static string Normalize(string text)
        { return (text ?? "").Replace("\r\n", "\n").Replace('\r', '\n').Trim(); }
        private static void Unique(Dictionary<string, string> index, string key, string value)
        {
            string previous;
            if (!index.TryGetValue(key, out previous)) index[key] = value;
            else if (previous != value) index[key] = null;
        }
        public string TranslateText(string text)
        {
            var exact = Translate("text", text);
            if (exact != null) return exact;
            string result;
            var key = Normalize(text);
            if (normalized.TryGetValue("text\u0004" + key, out result) && result != null) return result;
            return textFallback.TryGetValue(key, out result) ? result : null;
        }
        public static MoCatalog Load(string path)
        {
            var data = File.ReadAllBytes(path);
            if (data.Length < 28 || data.Length > 32 * 1024 * 1024) throw new InvalidDataException("Invalid MO size.");
            bool little = data[0] == 0xde && data[1] == 0x12 && data[2] == 0x04 && data[3] == 0x95;
            bool big = data[0] == 0x95 && data[1] == 0x04 && data[2] == 0x12 && data[3] == 0xde;
            if (!little && !big) throw new InvalidDataException("Invalid MO magic.");
            Func<int, uint> u32 = p => {
                if (p < 0 || p > data.Length - 4) throw new InvalidDataException("Truncated MO table.");
                return little ? (uint)(data[p] | data[p+1] << 8 | data[p+2] << 16 | data[p+3] << 24)
                    : (uint)(data[p] << 24 | data[p+1] << 16 | data[p+2] << 8 | data[p+3]);
            };
            if ((u32(4) >> 16) > 1) throw new InvalidDataException("Unsupported MO revision.");
            uint count = u32(8), originals = u32(12), translations = u32(16);
            if (count > 200000 || originals + (ulong)count * 8 > (ulong)data.Length ||
                translations + (ulong)count * 8 > (ulong)data.Length) throw new InvalidDataException("Invalid MO tables.");
            var utf8 = new UTF8Encoding(false, true);
            Func<uint, uint, string> read = (offset, length) => {
                if (offset + (ulong)length >= (ulong)data.Length || data[offset + length] != 0)
                    throw new InvalidDataException("Invalid MO string.");
                return utf8.GetString(data, checked((int)offset), checked((int)length));
            };
            var catalog = new MoCatalog();
            for (uint i = 0; i < count; i++)
            {
                int op = checked((int)(originals + i * 8)), tp = checked((int)(translations + i * 8));
                string key = read(u32(op+4), u32(op)), value = read(u32(tp+4), u32(tp));
                if (key.Length == 0 || value.Length == 0) continue;
                if (key.IndexOf('\0') >= 0 || value.IndexOf('\0') >= 0)
                    throw new InvalidDataException("This MO catalog must contain singular entries only.");
                if (catalog.entries.ContainsKey(key)) throw new InvalidDataException("Duplicate MO key.");
                catalog.entries.Add(key, value);
            }
            foreach (var pair in catalog.entries)
            {
                catalog.translatedValues.Add(Normalize(pair.Value));
                int split = pair.Key.IndexOf('\u0004');
                if (split < 0) continue;
                string context = pair.Key.Substring(0, split), text = Normalize(pair.Key.Substring(split + 1));
                Unique(catalog.normalized, context + "\u0004" + text, pair.Value);
                if (context.StartsWith("i2:", StringComparison.Ordinal)) Unique(catalog.textFallback, text, pair.Value);
            }
            return catalog;
        }
    }
}
