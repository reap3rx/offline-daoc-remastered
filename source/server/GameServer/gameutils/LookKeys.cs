using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using Newtonsoft.Json.Linq;

namespace DOL.GS;

/// <summary>
/// What an item model really looks like (claude 2026-12-02, owner: "two different tacuil vests that have the same
/// appearance will unlock because they have different names ... ensure only separate tacuil looks get unlocked"). Many
/// model numbers draw exactly the same thing in the client; gameutils/data/look_keys.json (tools/claude-version/
/// make_look_keys.py, from the client's armor.json and weapons.json) maps each to the lowest-numbered model that looks
/// the same. A torso's extension picks its mesh (mesh = the extension, at least 1; a robe always the long robe), so a
/// torso's look is its model and that mesh; every other piece's look is its model alone.
/// </summary>
public static class LookKeys
{
    private static Dictionary<int, int> _armor, _weapon;
    private static HashSet<int> _robes;
    private static readonly object Gate = new();

    private static void Load()
    {
        if (_armor != null)
            return;
        lock (Gate)
        {
            if (_armor != null)
                return;
            var armor = new Dictionary<int, int>();
            var weapon = new Dictionary<int, int>();
            var robes = new HashSet<int>();
            try
            {
                Assembly asm = typeof(LookKeys).Assembly;
                string res = asm.GetManifestResourceNames().FirstOrDefault(n => n.EndsWith("LookKeys.json", StringComparison.OrdinalIgnoreCase));
                if (res != null)
                {
                    using var s = new StreamReader(asm.GetManifestResourceStream(res)!, Encoding.UTF8);
                    JObject o = JObject.Parse(s.ReadToEnd());
                    foreach (var kv in (JObject) o["armor"] ?? new JObject())
                        armor[int.Parse(kv.Key)] = (int) kv.Value;
                    foreach (var kv in (JObject) o["weapon"] ?? new JObject())
                        weapon[int.Parse(kv.Key)] = (int) kv.Value;
                    foreach (JToken t in (JArray) o["robes"] ?? new JArray())
                        robes.Add((int) t);
                }
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(LookKeys)).Warn("look keys: " + ex.Message);
            }
            _weapon = weapon;
            _robes = robes;
            _armor = armor;
        }
    }

    public static bool IsWeaponSlot(int itemType) => itemType is >= 10 and <= 13;

    /// <summary>The lowest-numbered model that looks the same as <paramref name="model"/> in this kind of slot.</summary>
    public static int Canon(int itemType, int model)
    {
        Load();
        return (IsWeaponSlot(itemType) ? _weapon : _armor).TryGetValue(model, out int c) ? c : model;
    }

    /// <summary>The look: the same key, the same thing drawn.</summary>
    public static string Key(int itemType, int model, int extension)
    {
        int c = Canon(itemType, model);
        if (itemType == 25)
            return c + ":" + (_robes.Contains(model) || _robes.Contains(c) ? 7 : Math.Max(1, extension));
        return c.ToString();
    }

    public static bool Same(int itemTypeA, int modelA, int extA, int itemTypeB, int modelB, int extB) =>
        Key(itemTypeA, modelA, extA) == Key(itemTypeB, modelB, extB);
}
