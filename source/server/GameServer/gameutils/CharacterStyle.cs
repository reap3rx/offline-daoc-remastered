using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using DOL.Database;
using DOL.Database.Attributes;
using DOL.Events;
using DOL.GS.Commands;
using DOL.GS.PacketHandler;

namespace DOL.GS;

/// <summary>
/// Style: looks (transmog) and the toggles that go with them (owner 2026-11-30: "very similarly to GW2's system. Once you
/// get an armor piece with a certain look in your inventory, it becomes unlocked as a style that you can choose from";
/// per character - "I want each character to feel like a journey").
///   - Every armour piece, cloak, weapon and shield that comes into your bags (and what you own when this first runs)
///     unlocks its look for that slot, once (style_unlock, Kind "look"): its model, extension, name, object type, realm.
///   - A look goes on a worn item for free and stays with the item (item_look, by the item's id): the same slot, your own
///     realm, an armour type you can wear; a weapon takes only the look of the same weapon kind (one-handed or two). The
///     item keeps its stats; what is shown is the look's model and extension (DbInventoryItem.LookOf - the packets send
///     Model and ShownExtension).
///   - Toggles: the helm hidden, the cloak hidden, its hood up (the character's own flags, as /helm /cloak /hood), and
///     each weapon hidden while sheathed (Kind "flags": a mask of the weapon slots, sent to the client).
///   - The client's STYLE page asks with /style and gets the state as "#STYLE|..." lines (see SendState).
///   - Glows (owner 2026-12-03: "keep it so it unlocks the glow for the family that it's in ... Let's restrict it to proc
///     weapons, and not allow the glow to disable"): a weapon that comes into your bags with a glow unlocks that glow
///     for its family (the client's weapon effects are drawn for a family's shape - SpecialLoot.EffectRange: the
///     one-handed blades, the two-handers, the hammers ...; style_unlock Kind "glow", Slot the family's first effect).
///     A weapon with a proc can wear any glow of its own family (Kind "glowon": the item's id and the glow,
///     DbInventoryItem.GlowOf); a weapon without one never glows, and a glow can't be taken off - only changed back to
///     the weapon's own.
/// </summary>
public static class CharacterStyle
{
    public static readonly int[] LookSlots = [21, 25, 28, 22, 27, 23, 26, 10, 11, 12, 13];   // helm torso arms hands legs feet cloak, weapons
    private static readonly ConcurrentDictionary<string, (int Model, int Extension)> Looks = new();
    private static readonly ConcurrentDictionary<string, List<DbStyleUnlock>> Unlocks = new();
    private static readonly ConcurrentDictionary<string, int> Glows = new();          // item id -> the glow worn on it
    private static readonly ConcurrentDictionary<string, int> LookEmblems = new();    // item id -> the emblem its look carries

    [ScriptLoadedEvent]
    public static void OnScriptLoaded(DOLEvent e, object sender, EventArgs args)
    {
        GameServer.Database.RegisterDataObject(typeof(DbStyleUnlock));
        GameServer.Database.RegisterDataObject(typeof(DbItemLook));
    }

    [GameServerStartedEvent]
    public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
    {
        try
        {
            foreach (DbItemLook l in GameServer.Database.SelectAllObjects<DbItemLook>())
            {
                Looks[l.ItemId] = (l.Model, l.Extension);
                if (l.Emblem != 0)
                    LookEmblems[l.ItemId] = l.Emblem;
            }
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("item looks: " + ex.Message);
        }
        DbInventoryItem.LookOf = id => id != null && Looks.TryGetValue(id, out var l) ? l : (0, 0);
        try
        {
            foreach (DbStyleUnlock g in DOLDB<DbStyleUnlock>.SelectObjects(DB.Column("Kind").IsEqualTo("glowon")))
                if (!string.IsNullOrEmpty(g.Name) && g.Model > 0)
                    Glows[g.Name] = g.Model;
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("item glows: " + ex.Message);
        }
        DbInventoryItem.GlowOf = id => id != null && Glows.TryGetValue(id, out int g) ? g : 0;
        LootOverhaul.Dyes();                                    // (the dye items, one a colour, made once)
        GameEventMgr.AddHandler(GamePlayerEvent.GameEntered, OnEntered);
    }

    private static void OnEntered(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is not GamePlayer p)
            return;
        // what you own already counts (the first time this runs, and anything given while you were away)
        foreach (DbInventoryItem it in p.Inventory.AllItems.ToList())
            Unlock(p, it, announce: false);
        Fold(p);
    }

    /// <summary>Two unlocks of one look (the same slot, kind and drawing - LookKeys; owner 2026-12-02: two tacuil vests
    /// that look alike, unlocked twice for their names) become one: the first kept, the rest forgotten.</summary>
    public static void Fold(GamePlayer p)
    {
        List<DbStyleUnlock> list = UnlocksOf(p);
        List<DbStyleUnlock> gone = new();
        lock (list)
        {
            var seen = new HashSet<string>();
            foreach (DbStyleUnlock u in list.Where(u => u.Kind == "look").ToList())
            {
                if (seen.Add(LookId(u.Slot, u.ObjectType, u.Model, u.Extension, EmblemOf(u))))
                    continue;
                list.Remove(u);
                gone.Add(u);
            }
        }
        foreach (DbStyleUnlock u in gone)
        {
            try
            {
                GameServer.Database.DeleteObject(u);
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("style fold: " + ex.Message);
            }
        }
    }

    /// <summary>One look, once: its slot (either hand one), its kind (cloth / leather ..., a weapon's type) and what is drawn.</summary>
    public static string LookId(int slot, int objectType, int model, int extension, int emblem = 0) =>
        $"{(slot is 10 or 11 ? 10 : slot)}/{objectType}/{LookKeys.Key(slot, model, extension)}{(emblem != 0 ? "/e" + emblem : "")}";

    private static bool SameLook(DbStyleUnlock u, int slot, int model, int extension, int emblem) =>
        u != null && LookKeys.Same(u.Slot, u.Model, u.Extension, slot, model, extension) && EmblemOf(u) == emblem;

    /// <summary>A cloak or a shield: what can carry an emblem as part of its look (owner 2026-12-07, Bugs and Fixes: the
    /// Cloak of the Taken Isle "should not only stay, but also be a style that is unlocked so that you can apply it to
    /// other cloaks. It's a status symbol. Other unique cloaks need to behave the same way").</summary>
    public static bool EmblemSlot(int slot, int objectType) => slot == (int) eInventorySlot.Cloak || objectType == (int) eObjectType.Shield;

    /// <summary>The emblem a look unlock carries (a unique cloak's or shield's own - its template's; Value, 0 for none).</summary>
    public static int EmblemOf(DbStyleUnlock u) => u != null && u.Kind == "look" && EmblemSlot(u.Slot, u.ObjectType) ? u.Value : 0;

    /// <summary>The emblem to show on an item: its look's when it wears one (none if the look has none), else its own.</summary>
    public static int ShownEmblem(DbInventoryItem item)
    {
        if (item?.ObjectId != null && Looks.ContainsKey(item.ObjectId))
            return LookEmblems.TryGetValue(item.ObjectId, out int e) ? e : 0;
        return item?.Emblem ?? 0;
    }

    /// <summary>The emblem a piece is made with (a unique cloak's design), not one a guild put on it.</summary>
    private static int OwnEmblem(DbInventoryItem item) =>
        item?.Template != null && EmblemSlot(item.Item_Type, item.Object_Type) ? item.Template.Emblem : 0;

    // ---------------------------------------------------------------- unlocking

    public static bool IsLookSlot(int itemType) => Array.IndexOf(LookSlots, itemType) >= 0;

    public static List<DbStyleUnlock> UnlocksOf(GamePlayer p) => UnlocksOf(p.InternalID);

    public static List<DbStyleUnlock> UnlocksOf(string charId) =>
        Unlocks.GetOrAdd(charId, id =>
        {
            try
            {
                return DOLDB<DbStyleUnlock>.SelectObjects(DB.Column("CharacterId").IsEqualTo(id)).ToList();
            }
            catch
            {
                return new List<DbStyleUnlock>();
            }
        });

    /// <summary>An item came into <paramref name="p"/>'s bags (GameInventoryItem.OnReceive) or is theirs at log-in: its look
    /// unlocked, once - announced (#UNLOCK) unless <paramref name="announce"/> is false.</summary>
    public static void Unlock(GamePlayer p, DbInventoryItem item, bool announce = true)
    {
        if (p != null && item?.Template != null && item.Item_Type == (int) eInventorySlot.Horse)
        {
            UnlockMount(p, item, announce);
            return;
        }
        if (p == null || item?.Template == null || !IsLookSlot(item.Item_Type) || item.OwnModel <= 0)
            return;
        // a piece wearing another slot's or armour type's model unlocks no look (it would put that model on the slot)
        // (claude 2026-12-11, bug doc: loot looks)
        if (LootLookCheck.ArmorLookProblem(item.Object_Type, item.Item_Type, item.OwnModel) != null)
            return;
        UnlockGlow(p, item, announce);
        List<DbStyleUnlock> list = UnlocksOf(p);
        lock (list)
        {
            int emblem = OwnEmblem(item);
            string id = LookId(item.Item_Type, item.Object_Type, item.OwnModel, item.Extension, emblem);
            if (list.Any(u => u.Kind == "look" && LookId(u.Slot, u.ObjectType, u.Model, u.Extension, EmblemOf(u)) == id))
                return;
            var u = new DbStyleUnlock
            {
                CharacterId = p.InternalID, Kind = "look", Slot = item.Item_Type, ObjectType = item.Object_Type,
                Realm = item.Template.Realm, Model = item.OwnModel, Extension = item.Extension, Name = item.Name ?? "",
                Value = emblem,
            };
            try
            {
                GameServer.Database.AddObject(u);
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("style unlock: " + ex.Message);
            }
            list.Add(u);
        }
        if (announce)
            NewClient.Send(p, $"#UNLOCK|look|{item.OwnModel}|{Clean(item.Name)}");
    }

    // ---------------------------------------------------------------- glows

    /// <summary>A weapon's glow family: the first of the client's effect rows drawn for its shape (0: it has none).</summary>
    public static int GlowFamily(int objectType, int itemType, int hand)
    {
        if (itemType is < 10 or > 13)
            return 0;
        (int lo, int hi) = SpecialLoot.EffectRange((eObjectType) objectType, itemType == Slot.TWOHAND || hand == 1);
        return hi > 0 ? lo : 0;
    }

    /// <summary>Whether a glow belongs to a family (its rows: SpecialLoot.EffectRange).</summary>
    public static bool InFamily(int effect, int objectType, int itemType, int hand)
    {
        if (itemType is < 10 or > 13)
            return false;
        (int lo, int hi) = SpecialLoot.EffectRange((eObjectType) objectType, itemType == Slot.TWOHAND || hand == 1);
        return hi > 0 && effect >= lo && effect <= hi;
    }

    /// <summary>A weapon's own glow, unlocked for its family, once - announced unless not.</summary>
    public static void UnlockGlow(GamePlayer p, DbInventoryItem item, bool announce = true)
    {
        int effect = item?.Template == null ? 0 : item.OwnEffect;
        if (p == null || effect <= 0 || !InFamily(effect, item.Object_Type, item.Item_Type, item.Hand))
            return;
        int family = GlowFamily(item.Object_Type, item.Item_Type, item.Hand);
        List<DbStyleUnlock> list = UnlocksOf(p);
        string name = $"{LootOverhaul.GlowName(effect)} glow ({item.Name})";
        lock (list)
        {
            if (list.Any(u => u.Kind == "glow" && u.Slot == family && u.Model == effect))
                return;
            var u = new DbStyleUnlock
            {
                CharacterId = p.InternalID, Kind = "glow", Slot = family, ObjectType = item.Object_Type, Realm = 0,
                Model = effect, Extension = 0, Name = name,
            };
            try
            {
                GameServer.Database.AddObject(u);
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("glow unlock: " + ex.Message);
            }
            list.Add(u);
        }
        if (announce)
            NewClient.Send(p, $"#UNLOCK|glow|{item.OwnModel}|{Clean(name)}");
    }

    /// <summary>Whether a weapon may wear glows (it has a proc - "a proc weapon always glows, a glowing one always has a
    /// proc", the loot overhaul) and of which family (0: none).</summary>
    public static int GlowSlotFamily(DbInventoryItem worn) =>
        worn?.Template == null || worn.Template.ProcSpellID <= 0 && worn.Template.ProcSpellID1 <= 0 ? 0
            : GlowFamily(worn.Object_Type, worn.Item_Type, worn.Hand);

    /// <summary>Put a glow (an unlock's ObjectId; "0" the weapon's own) on the weapon <paramref name="p"/> wears in a slot.</summary>
    public static string ApplyGlow(GamePlayer p, int slot, string unlockId)
    {
        DbInventoryItem worn = p.Inventory.GetItem((eInventorySlot) slot);
        if (worn == null || slot is < 10 or > 13)
            return "You aren't holding a weapon there.";
        int family = GlowSlotFamily(worn);
        if (family == 0)
            return $"{worn.Name} has no proc - only a weapon with a proc glows.";
        if (unlockId == "0" || string.IsNullOrEmpty(unlockId))
            SetGlow(worn, p.InternalID, 0);
        else
        {
            DbStyleUnlock u = UnlocksOf(p).FirstOrDefault(x => x.ObjectId == unlockId && x.Kind == "glow");
            if (u == null)
                return "You haven't unlocked that glow.";
            if (u.Slot != family)
                return $"{u.Name} is for another kind of weapon.";
            SetGlow(worn, p.InternalID, u.Model == worn.OwnEffect ? 0 : u.Model);
        }
        p.Out.SendInventoryItemsUpdate(new[] { worn });
        p.UpdateEquipmentAppearance();
        SendState(p);
        return null;
    }

    public static void SetGlow(DbInventoryItem item, string charId, int effect)
    {
        if (item?.ObjectId == null)
            return;
        try
        {
            DbStyleUnlock row = DOLDB<DbStyleUnlock>.SelectObjects(DB.Column("Kind").IsEqualTo("glowon").And(DB.Column("Name").IsEqualTo(item.ObjectId))).FirstOrDefault();
            if (effect <= 0)
            {
                Glows.TryRemove(item.ObjectId, out _);
                if (row != null)
                    GameServer.Database.DeleteObject(row);
                return;
            }
            Glows[item.ObjectId] = effect;
            if (row == null)
                GameServer.Database.AddObject(new DbStyleUnlock { CharacterId = charId ?? "", Kind = "glowon", Name = item.ObjectId, Model = effect });
            else
            {
                row.Model = effect;
                GameServer.Database.SaveObject(row);
            }
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("item glow: " + ex.Message);
        }
    }

    // a one-handed weapon can be worn in either hand: its looks are one set
    private static bool SameSlot(int a, int b) => a == b || (a is 10 or 11 && b is 10 or 11);

    // ---------------------------------------------------------------- what fits

    /// <summary>Whether a look may go on what <paramref name="p"/> wears.</summary>
    public static bool Fits(GamePlayer p, DbInventoryItem worn, DbStyleUnlock u) => Fits(p, p.Realm, worn, u);

    public static bool Fits(GameLiving wearer, eRealm realm, DbInventoryItem worn, DbStyleUnlock u)
    {
        if (worn?.Template == null || u == null || u.Kind != "look")
            return false;
        if (u.Realm != 0 && u.Realm != (int) realm)
            return false;
        int slot = worn.Item_Type;
        if (slot is >= 10 and <= 13)
        {
            // the same weapon kind: the same object type, one-handed with one-handed, two with two
            if (u.ObjectType != worn.Object_Type)
                return false;
            return (u.Slot == 12) == (slot == 12) && (u.Slot == 13) == (slot == 13);
        }
        if (u.Slot != slot)
            return false;
        if (slot == (int) eInventorySlot.Cloak)
            return true;
        // armour: one you can wear
        var probe = new DbItemTemplate { Object_Type = u.ObjectType, Item_Type = u.Slot, Realm = u.Realm, Level = 1, Name = u.Name };
        try
        {
            return GameServer.ServerRules.CheckAbilityToUseItem(wearer, probe);
        }
        catch
        {
            return true;
        }
    }

    // ---------------------------------------------------------------- applying

    public static (int Model, int Extension) LookOn(DbInventoryItem item) =>
        item?.ObjectId != null && Looks.TryGetValue(item.ObjectId, out var l) ? l : (0, 0);

    /// <summary>Put a look (an unlock's ObjectId; "0" the item's own) on what <paramref name="p"/> wears in a slot.</summary>
    public static string ApplyLook(GamePlayer p, int slot, string unlockId)
    {
        DbInventoryItem worn = p.Inventory.GetItem((eInventorySlot) slot);
        if (worn == null)
            return "You aren't wearing anything there.";
        if (unlockId == "0" || string.IsNullOrEmpty(unlockId))
        {
            SetLook(worn, p.InternalID, 0, 0);
        }
        else
        {
            DbStyleUnlock u = UnlocksOf(p).FirstOrDefault(x => x.ObjectId == unlockId);
            if (u == null)
                return "You haven't unlocked that look.";
            if (!Fits(p, worn, u))
                return $"{u.Name} doesn't fit {worn.Name}.";
            if (SameLook(u, worn.Item_Type, worn.OwnModel, worn.Extension, worn.Emblem))
                SetLook(worn, p.InternalID, 0, 0);
            else
                SetLook(worn, p.InternalID, u.Model, u.Extension, EmblemOf(u));
        }
        p.Out.SendInventoryItemsUpdate(new[] { worn });
        p.UpdateEquipmentAppearance();
        SendState(p);
        return null;
    }

    public static void SetLook(DbInventoryItem item, string charId, int model, int ext, int emblem = 0)
    {
        if (item?.ObjectId == null)
            return;
        try
        {
            DbItemLook row = GameServer.Database.FindObjectByKey<DbItemLook>(item.ObjectId);
            if (model <= 0)
            {
                Looks.TryRemove(item.ObjectId, out _);
                LookEmblems.TryRemove(item.ObjectId, out _);
                if (row != null)
                    GameServer.Database.DeleteObject(row);
                return;
            }
            Looks[item.ObjectId] = (model, ext);
            if (emblem != 0)
                LookEmblems[item.ObjectId] = emblem;
            else
                LookEmblems.TryRemove(item.ObjectId, out _);
            if (row == null)
                GameServer.Database.AddObject(new DbItemLook { ItemId = item.ObjectId, CharacterId = charId ?? "", Model = model, Extension = ext, Emblem = emblem });
            else
            {
                row.Model = model;
                row.Extension = ext;
                row.Emblem = emblem;
                GameServer.Database.SaveObject(row);
            }
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("item look: " + ex.Message);
        }
    }


    // ---------------------------------------------------------------- dyes

    /// <summary>The dyes (owner 2026-11-30: "get rid of all of the different dye types, like weapon lusters, leather dye,
    /// cloth dye, etc and just make them colors"; tiers Common, Uncommon, Rare, Legendary - "Better dyes should be reserved
    /// for harder achievements"; Legendary only from the hardest achievements, never a drop): (colour, name, tier 0-3).
    /// Colours 144 and up are new (the client's content/rules/dye_tints.json has their tints).</summary>
    public static readonly (int Color, string Name, int Tier)[] DyeCatalog =
    [
        (51, "Light Blue", 0),
        (52, "Blue", 0),
        (58, "Light Teal", 0),
        (61, "Light Brown", 0),
        (62, "Brown", 0),
        (63, "Dark Brown", 0),
        (64, "Light Red", 0),
        (65, "Red", 0),
        (68, "Light Green", 0),
        (69, "Green", 0),
        (75, "Light Orange", 0),
        (76, "Orange", 0),
        (77, "Royal Orange", 0),
        (81, "Light Yellow", 0),
        (82, "Yellow", 0),
        (83, "Royal Yellow", 0),
        (34, "Teal", 1),
        (55, "Light Turquoise", 1),
        (70, "Royal Green", 1),
        (73, "Dark Gray", 1),
        (78, "Light Purple", 1),
        (119, "Silver Gray", 1),
        (128, "Tan", 1),
        (130, "Pale Green", 1),
        (132, "Pale Blue", 1),
        (133, "Stone Gray", 1),
        (136, "Sage Green", 1),
        (138, "Gray Teal", 1),
        (139, "Gray Blue", 1),
        (140, "Olive Gray", 1),
        (124, "Dusky Violet", 1),
        (135, "Dusky Rose", 1),
        (127, "Dusky Orange", 1),
        (129, "Earthen Brown", 1),
        (131, "Olive Green", 1),
        (43, "Charcoal", 2),
        (49, "Rust", 2),
        (56, "Turquoise", 2),
        (59, "Royal Teal", 2),
        (71, "Forest Green", 2),
        (79, "Purple", 2),
        (53, "Royal Blue", 2),
        (57, "Royal Turquoise", 2),
        (60, "Dark Teal", 2),
        (66, "Royal Red", 2),
        (67, "Crimson", 2),
        (80, "Royal Purple", 2),
        (84, "Violet", 2),
        (85, "Mauve", 2),
        (86, "Dark Blue", 2),
        (87, "Dark Purple", 2),
        (74, "Black", 2),
        (120, "Bright Red", 2),
        (121, "Plum", 2),
        (122, "Deep Violet", 2),
        (123, "Dark Violet", 2),
        (125, "Light Gold", 2),
        (126, "Dark Gold", 2),
        (134, "Rose", 2),
        (137, "Lime Green", 2),
        (144, "Obsidian", 3),
        (145, "Blood Crimson", 3),
        (146, "Royal Gold", 3),
        (147, "Emerald", 3),
        (148, "Sapphire", 3),
        (149, "Amethyst", 3),
        (150, "Silverfrost", 3),
        (151, "Pure White", 3)
    ];

    public static readonly string[] TierNames = ["Common", "Uncommon", "Rare", "Legendary"];

    /// <summary>Dyes no loot gives (never in DyeCatalog's pools): the Hardcore world's own (claude 2026-11-30).</summary>
    public static readonly (int Color, string Name, int Tier)[] SpecialDyes =
    [
        (152, "Grave Ash", 2),
        (153, "Deathless Ivory", 3),
    ];

    public static (int Color, string Name, int Tier) DyeInfo(int color)
    {
        foreach (var d in DyeCatalog)
            if (d.Color == color)
                return d;
        foreach (var d in SpecialDyes)
            if (d.Color == color)
                return d;
        return (color, "Colour " + color, 1);
    }

    /// <summary>A dye item used (LootUses.TryUse): one charge of its colour on the Style page's swatch (owner: "having used
    /// a dye in your inventory (which would give you one charge of that dye)").</summary>
    public static void UseDye(GamePlayer p, DbInventoryItem dye)
    {
        int color = dye.Color;
        if (color <= 0)
        {
            p.Out.SendMessage("That would only wash the colour out - Undyed is always free on the Style page.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return;
        }
        (int _, string name, int _) = DyeInfo(color);
        bool first = AddDyeCharges(p.InternalID, color, 1, out int now);
        p.Inventory.RemoveCountFromStack(dye, 1);
        p.Out.SendMessage(now < 0 ? $"You already have {name} for good - the dye is spent." :
            $"{name} added to your dyes ({now} charge{(now == 1 ? "" : "s")}). Use it on the Hero panel's Style page.",
            eChatType.CT_System, eChatLoc.CL_SystemWindow);
        if (first)
            NewClient.Send(p, $"#UNLOCK|dye|0|{Clean(name)}");
        SendState(p);
    }

    /// <summary>A dye unlocked for good (an achievement's reward).</summary>
    public static void UnlockDye(GamePlayer p, int color)
    {
        bool first = AddDyeCharges(p.InternalID, color, -1, out _);
        if (first)
            NewClient.Send(p, $"#UNLOCK|dye|0|{Clean(DyeInfo(color).Name)}");
        SendState(p);
    }

    /// <summary>Charges of a colour added (-1: for good). True when the swatch is new. <paramref name="now"/>: its
    /// charges after (-1 for good).</summary>
    public static bool AddDyeCharges(string charId, int color, int add, out int now)
    {
        List<DbStyleUnlock> list = UnlocksOf(charId);
        lock (list)
        {
            DbStyleUnlock row = list.FirstOrDefault(u => u.Kind == "dye" && u.Model == color);
            bool first = row == null;
            try
            {
                if (row == null)
                {
                    row = new DbStyleUnlock { CharacterId = charId, Kind = "dye", Model = color, Name = DyeInfo(color).Name, Value = add };
                    GameServer.Database.AddObject(row);
                    list.Add(row);
                }
                else if (row.Value >= 0)
                {
                    row.Value = add < 0 ? -1 : row.Value + add;
                    GameServer.Database.SaveObject(row);
                }
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("dye: " + ex.Message);
            }
            now = row.Value;
            return first;
        }
    }

    /// <summary>Dye what <paramref name="p"/> wears in a slot (colour 0: undyed, free); a charge spent unless the dye is
    /// theirs for good. The charges are shared with their companion (owner: "Dye charges would be shared between the
    /// player and their companion").</summary>
    public static string ApplyDye(GamePlayer p, DbInventoryItem worn, int color)
    {
        if (worn == null)
            return "You aren't wearing anything there.";
        if (!IsLookSlot(worn.Item_Type))
            return $"{worn.Name} can't be dyed.";
        if (worn.Color == color)
            return null;
        if (color > 0)
        {
            List<DbStyleUnlock> list = UnlocksOf(p);
            lock (list)
            {
                DbStyleUnlock row = list.FirstOrDefault(u => u.Kind == "dye" && u.Model == color);
                if (row == null || row.Value == 0)
                    return $"You have no {DyeInfo(color).Name} left.";
                if (row.Value > 0)
                {
                    row.Value--;
                    try
                    {
                        GameServer.Database.SaveObject(row);
                    }
                    catch (Exception ex)
                    {
                        DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("dye: " + ex.Message);
                    }
                }
            }
        }
        worn.Color = color;
        GameInventoryObjectExtensions.SaveItem(worn);
        return null;
    }


    // ---------------------------------------------------------------- your companion (owner 2026-11-30: "I want to be
    // able to edit companion's transmogs and items in the hero window the same way as I can the player character")

    /// <summary>A worn copy of a kept piece (PersonalCompanions.Copy) shows the kept piece's look.</summary>
    public static void CopyLook(DbInventoryItem kept, DbInventoryItem copy)
    {
        if (kept?.ObjectId != null && copy?.ObjectId != null && Looks.TryGetValue(kept.ObjectId, out var l))
        {
            Looks[copy.ObjectId] = l;
            if (LookEmblems.TryGetValue(kept.ObjectId, out int e))
                LookEmblems[copy.ObjectId] = e;
        }
    }

    private static string CompanionKey(string charId) => "companion:" + charId;

    /// <summary>The companion's toggles: 1 helm hidden, 2 cloak hidden, 4 hood up, the sheathed weapons' mask &lt;&lt; 8.</summary>
    public static int CompanionFlags(GamePlayer p) => SheathMask(CompanionKey(p.InternalID));

    public static void ApplyCompanionFlags(GamePlayer p, GameBot bot)
    {
        if (p == null || bot == null)
            return;
        int f = CompanionFlags(p);
        bot.IsHelmInvisible = (f & 1) != 0;
        bot.IsCloakInvisible = (f & 2) != 0;
        bot.IsCloakHoodUp = (f & 4) != 0;
    }

    public static string CompanionCommand(GamePlayer p, string[] args)
    {
        // args: style c <what> ...
        string what = args.Length > 2 ? args[2].ToLowerInvariant() : "";
        if (PersonalCompanions.Who(p) == null)
            return "You have no companion.";
        GameBot bot = PersonalCompanions.Of(p);
        int slot = args.Length > 3 && int.TryParse(args[3], out int s0) ? s0 : -1;
        DbInventoryItem kept = slot >= 0 ? PersonalCompanions.ShownKept(p, (eInventorySlot) slot) : null;
        string why = null;
        switch (what)
        {
            case "look" when args.Length > 4:
                if (kept == null)
                    return "Your companion isn't wearing anything there.";
                string id = args[4];
                if (id == "0")
                    SetLook(kept, p.InternalID, 0, 0);
                else
                {
                    DbStyleUnlock u = UnlocksOf(p).FirstOrDefault(x => x.ObjectId == id);
                    if (u == null)
                        return "You haven't unlocked that look.";
                    if (!FitsCompanion(p, bot, kept, u))
                        return $"{u.Name} doesn't fit {kept.Name}.";
                    if (SameLook(u, kept.Item_Type, kept.OwnModel, kept.Extension, kept.Emblem))
                        SetLook(kept, p.InternalID, 0, 0);
                    else
                        SetLook(kept, p.InternalID, u.Model, u.Extension, EmblemOf(u));
                }
                break;
            case "dye" when args.Length > 4 && int.TryParse(args[4], out int color):
                why = ApplyDye(p, kept, color);
                break;
            case "toggle" when args.Length > 3:
                int f = CompanionFlags(p);
                string t = args[3].ToLowerInvariant();
                int ws = args.Length > 4 && int.TryParse(args[4], out int w4) ? w4 : 0;
                f ^= t switch { "helm" => 1, "cloak" => 2, "hood" => 4, "sheath" when ws is >= 10 and <= 13 => 1 << (ws - 10 + 8), _ => 0 };
                SetSheathMask(CompanionKey(p.InternalID), f);
                break;
            case "give" when args.Length > 4:
                why = PersonalCompanions.Give(p, args[3], args[4], false);
                break;
            case "take" when args.Length > 3:
                why = PersonalCompanions.Take(p, args[3]);
                break;
        }
        if (why == null && what != "")
            PersonalCompanions.Redress(p);
        SendCompanionState(p);
        SendState(p);                                           // (the dye charges are shared)
        return why;
    }

    private static bool FitsCompanion(GamePlayer p, GameBot bot, DbInventoryItem worn, DbStyleUnlock u) =>
        bot != null ? Fits(bot, p.Realm, worn, u) : FitsRealmAndKind(p.Realm, worn, u);

    private static bool FitsRealmAndKind(eRealm realm, DbInventoryItem worn, DbStyleUnlock u)
    {
        if (u.Realm != 0 && u.Realm != (int) realm)
            return false;
        int slot = worn.Item_Type;
        if (slot is >= 10 and <= 13)
            return u.ObjectType == worn.Object_Type && (u.Slot == 12) == (slot == 12) && (u.Slot == 13) == (slot == 13);
        return u.Slot == slot && (slot == (int) eInventorySlot.Cloak || u.ObjectType == worn.Object_Type);
    }

    /// <summary>"#CSTYLE|state|name|race|gender|helm|cloak|hood|sheathmask", then for each slot that shows
    /// "#CSTYLE|slot|&lt;slot&gt;|&lt;current&gt;|looks|model~ext~color~name~objecttype~hand~itemtype~given", "#CSTYLE|end".</summary>
    public static void SendCompanionState(GamePlayer p)
    {
        if (p == null || !NewClient.Is(p))
            return;
        var who = PersonalCompanions.Who(p);
        if (who == null)
        {
            NewClient.Send(p, "#CSTYLE|none");
            return;
        }
        GameBot bot = PersonalCompanions.Of(p);
        int f = CompanionFlags(p);
        NewClient.Send(p, $"#CSTYLE|state|{Clean(who.Value.Name)}|{who.Value.Race}|{who.Value.Gender}|{f & 1}|{(f >> 1) & 1}|{(f >> 2) & 1}|{f >> 8}");
        List<DbStyleUnlock> list = UnlocksOf(p);
        List<DbStyleUnlock> looks;
        lock (list)
            looks = list.Where(u => u.Kind == "look").ToList();
        foreach (var (gslot, _) in PersonalCompanions.CompanionSlots)
        {
            int slot = (int) gslot;
            DbInventoryItem kept = PersonalCompanions.ShownKept(p, gslot);
            var sb = new StringBuilder($"#CSTYLE|slot|{slot}|");
            if (kept != null)
            {
                (int m, int x) = LookOn(kept);
                DbStyleUnlock cur = m > 0 ? looks.FirstOrDefault(u => SameLook(u, kept.Item_Type, m, x, ShownEmblem(kept))) : null;
                sb.Append(cur?.ObjectId ?? "0").Append('|');
                bool first = true;
                foreach (DbStyleUnlock u in looks.Where(u => IsLookSlot(slot) && FitsCompanion(p, bot, kept, u)).OrderBy(u => u.Name))
                {
                    if (!first)
                        sb.Append(';');
                    first = false;
                    sb.Append(u.ObjectId).Append('~').Append(u.Model).Append('~').Append(u.Extension).Append('~').Append(Clean(u.Name));
                }
                sb.Append('|').Append(kept.Model).Append('~').Append(kept.ShownExtension).Append('~').Append(kept.Color).Append('~')
                    .Append(Clean(kept.Name)).Append('~').Append(kept.Object_Type).Append('~').Append(kept.Hand).Append('~')
                    .Append(kept.Item_Type).Append('~').Append(PersonalCompanions.IsGiven(kept) ? 1 : 0);
            }
            else
                sb.Append("||");
            NewClient.Send(p, sb.ToString());
        }
        NewClient.Send(p, "#CSTYLE|end");
    }


    // ---------------------------------------------------------------- mounts (owner 2026-11-30: "add it as a selectable
    // mount for each type you purchase")

    /// <summary>A horse came into your bags: its look (the horse's SPD_ABS, horsemap.csv) unlocked (Kind "mount": Model the
    /// look, Extension the item's model for its icon).</summary>
    public static void UnlockMount(GamePlayer p, DbInventoryItem horse, bool announce)
    {
        int look = horse.SPD_ABS == 0 ? 1 : horse.SPD_ABS;
        List<DbStyleUnlock> list = UnlocksOf(p);
        lock (list)
        {
            if (list.Any(u => u.Kind == "mount" && u.Model == look))
                return;
            var u = new DbStyleUnlock { CharacterId = p.InternalID, Kind = "mount", Model = look, Extension = horse.OwnModel, Name = horse.Name ?? "Horse" };
            try
            {
                GameServer.Database.AddObject(u);
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("mount unlock: " + ex.Message);
            }
            list.Add(u);
        }
        if (announce)
            NewClient.Send(p, $"#UNLOCK|mount|{horse.OwnModel}|{Clean(horse.Name)}");
    }

    /// <summary>The look your horse shows: the one picked on the Style page (if unlocked), else its own.</summary>
    public static int MountLookFor(GamePlayer p, int own)
    {
        if (p == null)
            return own;
        List<DbStyleUnlock> list = UnlocksOf(p);
        lock (list)
        {
            int sel = list.FirstOrDefault(u => u.Kind == "mountsel")?.Value ?? 0;
            return sel > 0 && list.Any(u => u.Kind == "mount" && u.Model == sel) ? sel : own;
        }
    }

    public static string PickMount(GamePlayer p, int look)
    {
        List<DbStyleUnlock> list = UnlocksOf(p);
        DbStyleUnlock m;
        lock (list)
        {
            if (look > 0 && !list.Any(u => u.Kind == "mount" && u.Model == look))
                return "You haven't unlocked that mount.";
            m = list.FirstOrDefault(u => u.Kind == "mountsel");
            try
            {
                if (m == null)
                {
                    m = new DbStyleUnlock { CharacterId = p.InternalID, Kind = "mountsel", Name = "", Value = look };
                    GameServer.Database.AddObject(m);
                    list.Add(m);
                }
                else
                {
                    m.Value = look;
                    GameServer.Database.SaveObject(m);
                }
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("mount pick: " + ex.Message);
            }
        }
        DbInventoryItem horse = p.Inventory.GetItem(eInventorySlot.Horse);
        if (p.IsOnHorse && horse != null)
            p.ActiveHorse.ID = (byte) MountLookFor(p, horse.SPD_ABS == 0 ? 1 : horse.SPD_ABS);
        return null;
    }

    // ---------------------------------------------------------------- bots (owner 2026-11-30: "bots can choose to show ...
    // any dye/armor combo they have ... Same with hidden cloaks or helms")

    private static uint Fnv(string s)
    {
        uint h = 2166136261;
        foreach (char c in s ?? "")
            h = (h ^ c) * 16777619;
        return h;
    }

    /// <summary>A world bot's own style, the same every time it comes into the world (from its name): a helm hidden now
    /// and then, rarely its cloak, and its undyed armour and cloak in one colour or two - plainer at low level, richer
    /// higher up, never Legendary. Pieces already dyed (a dyed drop) keep their colour.</summary>
    public static void DressBot(GameBot bot)
    {
        try
        {
            if (bot?.Inventory == null)
                return;
            uint h = Fnv(bot.Name);
            bot.IsHelmInvisible = h % 100 < 22;
            bot.IsCloakInvisible = (h >> 7) % 100 < 6;
            int style = (int) ((h >> 13) % 100);                 // 0-34 undyed, 35-74 one colour, 75-99 two colours
            if (style < 35)
                return;
            int maxTier = bot.Level < 20 ? 0 : bot.Level < 40 ? 1 : 2;
            var pool = DyeCatalog.Where(d => d.Tier <= maxTier).ToArray();
            int a = pool[(int) ((h >> 17) % (uint) pool.Length)].Color;
            int b = pool[(int) ((h >> 23) % (uint) pool.Length)].Color;
            if (style < 75)
                b = a;
            foreach (int slot in new[] { 25, 26, 27, 28, 22, 23, 21 })
            {
                DbInventoryItem it = bot.Inventory.GetItem((eInventorySlot) slot);
                if (it == null || it.Color != 0)
                    continue;
                it.Color = slot is 25 or 26 or 21 ? a : b;
            }
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("bot style: " + ex.Message);
        }
    }

    // ---------------------------------------------------------------- toggles

    /// <summary>The weapon slots hidden while sheathed (bit 1 &lt;&lt; (slot - 10)).</summary>
    public static int SheathMask(string charId)
    {
        List<DbStyleUnlock> list = UnlocksOf(charId);
        lock (list)
            return list.FirstOrDefault(u => u.Kind == "flags")?.Value ?? 0;
    }

    public static void SetSheathMask(string charId, int mask)
    {
        List<DbStyleUnlock> list = UnlocksOf(charId);
        lock (list)
        {
            DbStyleUnlock row = list.FirstOrDefault(u => u.Kind == "flags");
            try
            {
                if (row == null)
                {
                    row = new DbStyleUnlock { CharacterId = charId, Kind = "flags", Name = "", Value = mask };
                    GameServer.Database.AddObject(row);
                    list.Add(row);
                }
                else
                {
                    row.Value = mask;
                    GameServer.Database.SaveObject(row);
                }
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(CharacterStyle)).Warn("style flags: " + ex.Message);
            }
        }
    }

    public static void Toggle(GamePlayer p, string what, int slot)
    {
        switch (what)
        {
            case "helm":
                p.IsHelmInvisible = !p.IsHelmInvisible;
                break;
            case "cloak":
                p.IsCloakInvisible = !p.IsCloakInvisible;
                break;
            case "hood":
                p.IsCloakHoodUp = !p.IsCloakHoodUp;
                break;
            case "sheath":
                if (slot is >= 10 and <= 13)
                    SetSheathMask(p.InternalID, SheathMask(p.InternalID) ^ (1 << (slot - 10)));
                break;
        }
        p.Out.SendInventoryItemsUpdate(null);
        p.UpdateEquipmentAppearance();
        SendState(p);
    }

    // ---------------------------------------------------------------- the client's STYLE page

    /// <summary>"#STYLE|state|helm|cloak|hood|sheathmask", then a "#STYLE|slot|&lt;slot&gt;|&lt;current&gt;|id~model~ext~name;..."
    /// line for each look slot (the looks that fit what is worn there; current: the look's id, "0" its own, "" nothing
    /// worn), then "#STYLE|end".</summary>
    public static void SendState(GamePlayer p)
    {
        if (p == null || !NewClient.Is(p))
            return;
        NewClient.Send(p, $"#STYLE|state|{(p.IsHelmInvisible ? 1 : 0)}|{(p.IsCloakInvisible ? 1 : 0)}|{(p.IsCloakHoodUp ? 1 : 0)}|{SheathMask(p.InternalID)}");
        List<DbStyleUnlock> list = UnlocksOf(p);
        List<DbStyleUnlock> looks;
        lock (list)
            looks = list.Where(u => u.Kind == "look").ToList();
        foreach (int slot in LookSlots)
        {
            DbInventoryItem worn = p.Inventory.GetItem((eInventorySlot) slot);
            var sb = new StringBuilder($"#STYLE|slot|{slot}|");
            if (worn != null)
            {
                (int m, int x) = LookOn(worn);
                DbStyleUnlock cur = m > 0 ? looks.FirstOrDefault(u => SameLook(u, worn.Item_Type, m, x, ShownEmblem(worn)) && Fits(p, worn, u)) : null;
                sb.Append(cur?.ObjectId ?? "0");
                sb.Append('|');
                bool first = true;
                foreach (DbStyleUnlock u in looks.Where(u => Fits(p, worn, u)).OrderBy(u => u.Name))
                {
                    if (!first)
                        sb.Append(';');
                    first = false;
                    sb.Append(u.ObjectId).Append('~').Append(u.Model).Append('~').Append(u.Extension).Append('~').Append(Clean(u.Name));
                }
            }
            else
                sb.Append('|');
            NewClient.Send(p, sb.ToString());
        }
        // the glows: for each weapon slot, "#STYLE|glow|<slot>|<current id, 0 its own>|<1 it can glow, 0 not>|id~effect~name;..."
        List<DbStyleUnlock> glows;
        lock (list)
            glows = list.Where(u => u.Kind == "glow").ToList();
        foreach (int slot in new[] { 10, 11, 12, 13 })
        {
            DbInventoryItem worn = p.Inventory.GetItem((eInventorySlot) slot);
            int family = GlowSlotFamily(worn);
            var gb = new StringBuilder($"#STYLE|glow|{slot}|");
            if (family != 0)
            {
                int on = Glows.TryGetValue(worn.ObjectId ?? "", out int g) ? g : 0;
                DbStyleUnlock cur = on > 0 ? glows.FirstOrDefault(u => u.Slot == family && u.Model == on) : null;
                gb.Append(cur?.ObjectId ?? "0").Append("|1|");
                gb.Append(string.Join(";", glows.Where(u => u.Slot == family).OrderBy(u => u.Name)
                    .Select(u => $"{u.ObjectId}~{u.Model}~{Clean(u.Name)}")));
            }
            else
                gb.Append("0|0|");
            NewClient.Send(p, gb.ToString());
        }
        // the dyes: every swatch there is (colour~name~tier~charges: -1 for good, 0 none or used up, n charges; "" never had)
        var dyes = new StringBuilder("#STYLE|dyes|");
        List<DbStyleUnlock> mine;
        lock (list)
            mine = list.Where(u => u.Kind == "dye").ToList();
        var colors = DyeCatalog.Select(d => d.Color).Concat(mine.Select(u => u.Model)).Distinct();
        bool firstDye = true;
        foreach (int c in colors)
        {
            (int _, string name, int tier) = DyeInfo(c);
            DbStyleUnlock own = mine.FirstOrDefault(u => u.Model == c);
            if (!firstDye)
                dyes.Append(';');
            firstDye = false;
            dyes.Append(c).Append('~').Append(Clean(name)).Append('~').Append(tier).Append('~').Append(own == null ? "" : own.Value.ToString());
        }
        NewClient.Send(p, dyes.ToString());
        // the mounts: the one picked (0: the horse's own), then each unlocked: look~icon model~name
        List<DbStyleUnlock> mounts;
        int sel;
        lock (list)
        {
            mounts = list.Where(u => u.Kind == "mount").OrderBy(u => u.Name).ToList();
            sel = list.FirstOrDefault(u => u.Kind == "mountsel")?.Value ?? 0;
        }
        NewClient.Send(p, $"#STYLE|mounts|{sel}|" + string.Join(";", mounts.Select(m => $"{m.Model}~{m.Extension}~{Clean(m.Name)}")));
        NewClient.Send(p, "#STYLE|end");
    }

    static string Clean(string s) => (s ?? "").Replace("|", "/").Replace(";", ",").Replace("~", "-");
}

[CmdAttribute("&style", ePrivLevel.Player, "Your looks: what your gear shows, and the helm, cloak, hood and sheathed weapons",
    "/style [look <slot> <id|0> | glow <slot> <id|0> | dye <slot> <colour|0> | toggle helm|cloak|hood | toggle sheath <slot>]")]
public class StyleCommandHandler : AbstractCommandHandler, ICommandHandler
{
    public void OnCommand(GameClient client, string[] args)
    {
        GamePlayer p = client?.Player;
        if (p == null)
            return;
        string what = args.Length > 1 ? args[1].ToLowerInvariant() : "";
        switch (what)
        {
            case "look" when args.Length > 3 && int.TryParse(args[2], out int slot):
                if (CharacterStyle.ApplyLook(p, slot, args[3]) is string why)
                    p.Out.SendMessage(why, eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return;
            case "glow" when args.Length > 3 && int.TryParse(args[2], out int gslot):
                if (CharacterStyle.ApplyGlow(p, gslot, args[3]) is string gwhy)
                    p.Out.SendMessage(gwhy, eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return;
            case "dye" when args.Length > 3 && int.TryParse(args[2], out int dslot) && int.TryParse(args[3], out int color):
                if (CharacterStyle.ApplyDye(p, p.Inventory.GetItem((eInventorySlot) dslot), color) is string dwhy)
                    p.Out.SendMessage(dwhy, eChatType.CT_System, eChatLoc.CL_SystemWindow);
                else
                {
                    p.Out.SendInventoryItemsUpdate(new[] { p.Inventory.GetItem((eInventorySlot) dslot) });
                    p.UpdateEquipmentAppearance();
                }
                CharacterStyle.SendState(p);
                return;
            case "mount" when args.Length > 2 && int.TryParse(args[2], out int look):
                if (CharacterStyle.PickMount(p, look) is string mwhy)
                    p.Out.SendMessage(mwhy, eChatType.CT_System, eChatLoc.CL_SystemWindow);
                CharacterStyle.SendState(p);
                return;
            case "c":
                if (CharacterStyle.CompanionCommand(p, args) is string cwhy)
                    p.Out.SendMessage(cwhy, eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return;
            case "grantdye" when args.Length > 2 && client.Account.PrivLevel > 1 && int.TryParse(args[2], out int gc):
                CharacterStyle.UnlockDye(p, gc);                // (GM: a dye for good, as an achievement gives it)
                return;
            case "toggle" when args.Length > 2:
                int s = args.Length > 3 && int.TryParse(args[3], out int ws) ? ws : 0;
                CharacterStyle.Toggle(p, args[2].ToLowerInvariant(), s);
                return;
            default:
                CharacterStyle.SendState(p);
                return;
        }
    }
}

/// <summary>A look unlocked by a character, or its style flags (Kind "look" / "flags"; later "dye", "mount").</summary>
[DataTable(TableName = "style_unlock")]
public class DbStyleUnlock : DataObject
{
    private string _characterId = "";
    private string _kind = "";
    private int _slot, _objectType, _realm, _model, _extension, _value;
    private string _name = "";

    [DataElement(AllowDbNull = false, Index = true)]
    public string CharacterId { get => _characterId; set { Dirty = true; _characterId = value; } }
    [DataElement(AllowDbNull = false)]
    public string Kind { get => _kind; set { Dirty = true; _kind = value; } }
    [DataElement(AllowDbNull = false)]
    public int Slot { get => _slot; set { Dirty = true; _slot = value; } }
    [DataElement(AllowDbNull = false)]
    public int ObjectType { get => _objectType; set { Dirty = true; _objectType = value; } }
    [DataElement(AllowDbNull = false)]
    public int Realm { get => _realm; set { Dirty = true; _realm = value; } }
    [DataElement(AllowDbNull = false)]
    public int Model { get => _model; set { Dirty = true; _model = value; } }
    [DataElement(AllowDbNull = false)]
    public int Extension { get => _extension; set { Dirty = true; _extension = value; } }
    [DataElement(AllowDbNull = false)]
    public string Name { get => _name; set { Dirty = true; _name = value; } }
    [DataElement(AllowDbNull = false)]
    public int Value { get => _value; set { Dirty = true; _value = value; } }
}

/// <summary>The look put on an item (by the item's id).</summary>
[DataTable(TableName = "item_look")]
public class DbItemLook : DataObject
{
    private string _itemId = "";
    private string _characterId = "";
    private int _model, _extension, _emblem;

    [PrimaryKey]
    public string ItemId { get => _itemId; set { Dirty = true; _itemId = value; } }
    /// <summary>The emblem the look carries (a unique cloak's or shield's - CharacterStyle.EmblemOf), 0 for none.</summary>
    [DataElement(AllowDbNull = false)]
    public int Emblem { get => _emblem; set { Dirty = true; _emblem = value; } }
    [DataElement(AllowDbNull = false, Index = true)]
    public string CharacterId { get => _characterId; set { Dirty = true; _characterId = value; } }
    [DataElement(AllowDbNull = false)]
    public int Model { get => _model; set { Dirty = true; _model = value; } }
    [DataElement(AllowDbNull = false)]
    public int Extension { get => _extension; set { Dirty = true; _extension = value; } }
}
