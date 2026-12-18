using System;
using System.Collections.Generic;
using DOL.Database;

namespace DOL.GS
{
    /// <summary>
    /// Is an armour piece what it says it is? (claude 2026-12-11, bug doc: loot looks - owner: "Sometimes I get drops that
    /// can't be equipped ... It calls itself sleeves, has the icon of pants" and "leather leggings with a reinforced legging
    /// icon and model".) The new client finds where a piece is worn, and its icon, from its MODEL alone (server.gd
    /// item_slot / item_icon: content/items/model_slots.json, built from the server's own items), so a sleeve that wears a
    /// leggings model goes to the legs, where the server refuses it. Here:
    ///  - Agrees: the item database's own say on a model - the armour slot and armour type most of its plain templates
    ///    wear it as (the same data the client's model_slots.json comes from);
    ///  - ArmorLookProblem: a piece's slot, model and name checked against that and the generator's tables
    ///    (GeneratedUniqueItem.ArmorModelFitsKind);
    ///  - NameFits: the noun of its name (Sleeves, Leggings ...) for its slot and the armour word for its type.
    /// Used by the generator (GeneratedUniqueItem.EnsureArmorLook), the better looks of the loot overhaul
    /// (SpecialLoot.BetterLook) and the style unlocks (CharacterStyle.Unlock).
    /// </summary>
    public static class LootLookCheck
    {
        private static readonly int[] ArmorSlots = [21, 22, 23, 25, 27, 28];
        private static readonly object Gate = new();
        private static Dictionary<int, (Dictionary<int, int> Slots, Dictionary<int, int> Types)> _byModel;

        /// <summary>Every armour template's model, counted by the slot and the armour type it is worn as (once).</summary>
        private static Dictionary<int, (Dictionary<int, int> Slots, Dictionary<int, int> Types)> Index()
        {
            if (_byModel != null)
                return _byModel;
            if (GameServer.Instance == null)
                return null;                       // (no server, no database: nothing to judge by)
            lock (Gate)
            {
                if (_byModel != null)
                    return _byModel;
                var index = new Dictionary<int, (Dictionary<int, int>, Dictionary<int, int>)>();
                try
                {
                    WhereClause w = DB.Column("Item_Type").IsGreaterOrEqualTo(21).And(DB.Column("Item_Type").IsLessOrEqualTo(28))
                        .And(DB.Column("Model").IsGreaterThan(0));
                    IList<DbItemTemplate> rows = GameServer.Database.SelectObjects<DbItemTemplate>(w);
                    if (rows != null)
                        foreach (DbItemTemplate t in rows)
                        {
                            if (Array.IndexOf(ArmorSlots, t.Item_Type) < 0 ||
                                t.Object_Type < (int) eObjectType.Cloth || t.Object_Type > (int) eObjectType._LastArmor)
                                continue;
                            if (!index.TryGetValue(t.Model, out var c))
                                index[t.Model] = c = (new Dictionary<int, int>(), new Dictionary<int, int>());
                            c.Item1[t.Item_Type] = c.Item1.GetValueOrDefault(t.Item_Type) + 1;
                            c.Item2[t.Object_Type] = c.Item2.GetValueOrDefault(t.Object_Type) + 1;
                        }
                }
                catch (Exception e)
                {
                    DOL.Logging.LoggerManager.Create(typeof(LootLookCheck)).Warn("LootLookCheck index: " + e.Message);
                    return null;                   // (tried again next time)
                }
                _byModel = index;
                return _byModel;
            }
        }

        private static int Max(Dictionary<int, int> d)
        {
            int m = 0;
            foreach (int v in d.Values)
                m = Math.Max(m, v);
            return m;
        }

        /// <summary>True unless the item database wears this model mostly in another slot, or mostly as another armour type
        /// (half as often as the commonest type is enough: a model two types share is fine). A model no template wears is
        /// not judged.</summary>
        public static bool Agrees(int model, int slot, int objectType)
        {
            var index = Index();
            if (index == null || !index.TryGetValue(model, out var c))
                return true;
            if (c.Slots.GetValueOrDefault(slot) < Max(c.Slots))
                return false;
            return c.Types.GetValueOrDefault(objectType) * 2 >= Max(c.Types);
        }

        private static readonly Dictionary<string, int> NounSlots = new(StringComparer.OrdinalIgnoreCase)
        {
            ["Sleeves"] = 28, ["Arms"] = 28,
            ["Leggings"] = 27, ["Pants"] = 27, ["Legs"] = 27,
            ["Boots"] = 23,
            ["Gloves"] = 22, ["Gauntlets"] = 22,
            ["Helm"] = 21, ["Cap"] = 21, ["Coif"] = 21,
            ["Vest"] = 25, ["Jerkin"] = 25, ["Hauberk"] = 25, ["Breastplate"] = 25, ["Robe"] = 25,
        };

        private static readonly Dictionary<string, int> TypeWords = new(StringComparer.OrdinalIgnoreCase)
        {
            ["Cloth"] = 32, ["Leather"] = 33, ["Studded"] = 34, ["Chain"] = 35, ["Plate"] = 36, ["Reinforced"] = 37, ["Scale"] = 38,
        };

        /// <summary>False when the name names another piece ("Sleeves" on the legs) or another armour type only ("Reinforced
        /// Leggings" made of leather). A name with neither (a Legendary's own name) fits.</summary>
        public static bool NameFits(string name, int objectType, int slot)
        {
            if (string.IsNullOrEmpty(name))
                return false;
            bool typeNamed = false, ownType = false;
            foreach (string raw in name.Split(' ', StringSplitOptions.RemoveEmptyEntries))
            {
                string w = raw.Trim(',', '.', '\'', '"', '(', ')');
                if (NounSlots.TryGetValue(w, out int s) && s != slot)
                    return false;
                if (TypeWords.TryGetValue(w, out int t))
                {
                    typeNamed = true;
                    ownType |= t == objectType;
                }
            }
            return !typeNamed || ownType;
        }

        /// <summary>What is wrong with an armour piece (null when nothing is, or it is not armour): a slot armour isn't worn
        /// in, no model, a model another armour type or slot owns, and with <paramref name="checkName"/> a name that says
        /// otherwise.</summary>
        public static string ArmorLookProblem(DbItemTemplate t, bool checkName = true) =>
            t == null ? null : ArmorLookProblem(t.Object_Type, t.Item_Type, t.Model, checkName ? t.Name : null);

        public static string ArmorLookProblem(int objectType, int slot, int model, string name = null)
        {
            if (objectType < (int) eObjectType.Cloth || objectType > (int) eObjectType._LastArmor)
                return null;
            if (Array.IndexOf(ArmorSlots, slot) < 0)
                return $"slot {slot} is not an armour slot";
            if (model <= 0 || model == 488)
                return $"model {model} is no armour";
            if (!GeneratedUniqueItem.ArmorModelFitsKind(objectType, slot, model))
                return $"model {model} is another armour type's or slot's";
            if (!Agrees(model, slot, objectType))
                return $"model {model} is worn in another slot or as another armour type";
            if (name != null && !NameFits(name, objectType, slot))
                return $"its name \"{name}\" says another piece or armour type";
            return null;
        }
    }
}
