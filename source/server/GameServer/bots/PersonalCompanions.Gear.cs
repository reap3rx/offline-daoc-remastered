using System;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using DOL.Database;
using DOL.GS.PacketHandler;

namespace DOL.GS
{
    /// <summary>
    /// What your companion wears (owner 2026-11-11: "Finds and uses its own drops unless the player hands it something
    /// better (gear window via Interact)"). It comes dressed for its level; on the way it finds a better piece now and
    /// then and puts it on ("found"); and you can hand it something from your bags ("yours") through the gear menu - its
    /// Interact menu's GEAR, or /companion gear - and take it back the same way. What it was given or found is kept as
    /// inventory rows owned by "companion-&lt;your character id&gt;" (the item itself, moved out of your bags - the same move
    /// a trade makes), so it is still there after a restart; it wears a copy of each.
    /// Its own kit is kept the same way (owner 2026-11-18 bugs doc: "I would like them to have consistent gear and only get
    /// new gear through drops or rewards, or what the player gives them"): what it came dressed in the first time is
    /// written down ("kit") and it wears exactly that every time it comes back, at every level. A slot shows, best first:
    /// what you gave it, what it found, its kit. Taking back what you gave puts its own piece on again.
    /// </summary>
    public static partial class PersonalCompanions
    {
        const string FoundBy = "companion-find";
        const string KitBy = "companion-kit";

        /// <summary>What you gave it (not a find, not its own kit).</summary>
        static bool Given(DbInventoryItem x) => x.Creator != FoundBy && x.Creator != KitBy;

        /// <summary>Which kept piece a slot shows: what you gave, then what it found, then its own kit.</summary>
        static int Rank(DbInventoryItem x) => Given(x) ? 0 : x.Creator == FoundBy ? 1 : 2;
        static readonly Dictionary<GamePlayer, long> _lastFind = new();

        static readonly (eInventorySlot Slot, string Label)[] GearSlots =
        [
            (eInventorySlot.HeadArmor, "Head"), (eInventorySlot.TorsoArmor, "Chest"), (eInventorySlot.ArmsArmor, "Arms"),
            (eInventorySlot.HandsArmor, "Hands"), (eInventorySlot.LegsArmor, "Legs"), (eInventorySlot.FeetArmor, "Feet"),
            (eInventorySlot.Cloak, "Cloak"), (eInventorySlot.Neck, "Neck"), (eInventorySlot.Jewelry, "Gem"),
            (eInventorySlot.Waist, "Belt"), (eInventorySlot.LeftBracer, "Left wrist"), (eInventorySlot.RightBracer, "Right wrist"),
            (eInventorySlot.LeftRing, "Left ring"), (eInventorySlot.RightRing, "Right ring"),
            (eInventorySlot.RightHandWeapon, "Main hand"), (eInventorySlot.LeftHandWeapon, "Off hand / shield"),
            (eInventorySlot.TwoHandWeapon, "Two-handed"), (eInventorySlot.DistanceWeapon, "Ranged"),
        ];

        static string GearOwner(GamePlayer p) => "companion-" + p.InternalID;

        static IList<DbInventoryItem> Kept(GamePlayer p) =>
            DOLDB<DbInventoryItem>.SelectObjects(DB.Column("OwnerID").IsEqualTo(GearOwner(p)));

        static string SlotLabel(eInventorySlot slot) => GearSlots.FirstOrDefault(g => g.Slot == slot).Label ?? slot.ToString();

        static bool Fits(DbInventoryItem item, eInventorySlot slot)
        {
            int t = item.Item_Type;
            return slot switch
            {
                eInventorySlot.LeftRing or eInventorySlot.RightRing => t is (int) eInventorySlot.LeftRing or (int) eInventorySlot.RightRing,
                eInventorySlot.LeftBracer or eInventorySlot.RightBracer => t is (int) eInventorySlot.LeftBracer or (int) eInventorySlot.RightBracer,
                _ => t == (int) slot,
            };
        }

        static int ArmorLevelOf(int objectType) => (eObjectType) objectType switch
        {
            eObjectType.Cloth => 1,
            eObjectType.Leather => 2,
            eObjectType.Studded or eObjectType.Reinforced => 3,
            eObjectType.Chain or eObjectType.Scale => 4,
            eObjectType.Plate => 5,
            _ => 0,
        };

        /// <summary>Whether your companion can use it (its armour, its weapons, a shield).</summary>
        static string CantUse(GameBot bot, DbInventoryItem item)
        {
            int ot = item.Object_Type;
            if (GlobalConstants.IsArmor(ot))
            {
                string ability = bot.Realm switch
                {
                    eRealm.Albion => Abilities.AlbArmor, eRealm.Midgard => Abilities.MidArmor, _ => Abilities.HibArmor,
                };
                int can = bot.GetAbilityLevel(ability);
                if (can > 0 && ArmorLevelOf(ot) > can)
                    return $"{bot.Name} can't wear armour that heavy.";
                return null;
            }
            if ((eObjectType) ot == eObjectType.Shield)
                return bot.HasAbility(Abilities.Shield) ? null : $"{bot.Name} doesn't use a shield.";
            if (item.Item_Type is (int) eInventorySlot.RightHandWeapon or (int) eInventorySlot.LeftHandWeapon or (int) eInventorySlot.TwoHandWeapon)
                return BotWeaponStats.CanUseMelee(bot, item) ? null : $"{bot.Name} hasn't the training for that weapon.";
            return null;
        }

        /// <summary>The companion dressed in what it was given and found (a copy of each, so its own coming and going
        /// never touches the kept items).</summary>
        static void Dress(GamePlayer p, GameBot bot, bool broadcast = false)
        {
            try
            {
                CharacterStyle.ApplyCompanionFlags(p, bot);        // (the Style page: its helm, cloak, hood - before it dresses)
                var kept = Kept(p).Where(k => k.Template != null).ToList();
                bool hasKit = kept.Any(k => k.Creator == KitBy);
                foreach (var (slot, _) in GearSlots)
                {
                    DbInventoryItem best = kept.Where(k => k.SlotPosition == (int) slot).OrderBy(Rank).FirstOrDefault();
                    if (best != null)
                        bot.WearCompanionItem(Copy(best), slot, broadcast);
                    else if (hasKit && bot.Inventory?.GetItem(slot) is DbInventoryItem made)
                        bot.TakeOffCompanionItem(made, broadcast);   // (its kit had nothing there: nothing new appears)
                }
                if (!hasKit)
                    KeepKit(p, bot, kept);
            }
            catch (Exception ex)
            {
                log.Error($"Companion: dressing {bot.Name}", ex);
            }
        }

        /// <summary>The first time: what it came dressed in becomes its own kit, kept like what you give it.</summary>
        static void KeepKit(GamePlayer p, GameBot bot, List<DbInventoryItem> kept)
        {
            foreach (var (slot, _) in GearSlots)
            {
                if (kept.Any(k => k.SlotPosition == (int) slot))
                    continue;
                DbInventoryItem worn = bot.Inventory?.GetItem(slot);
                if (worn?.Template == null)
                    continue;
                if (worn.Template is DbItemUnique unique && GameServer.Database.FindObjectByKey<DbItemUnique>(unique.Id_nb) == null)
                {
                    unique.AllowAdd = true;                         // (a generated piece: its template saved with it)
                    GameServer.Database.AddObject(unique);
                }
                GameInventoryItem row = GameInventoryItem.Create(worn.Template);
                row.OwnerID = GearOwner(p);
                row.SlotPosition = (int) slot;
                row.Creator = KitBy;
                row.Color = worn.Color;
                row.Emblem = worn.Emblem;
                GameServer.Database.AddObject(row);
            }
        }

        static DbInventoryItem Copy(DbInventoryItem kept)
        {
            GameInventoryItem c = GameInventoryItem.Create(kept.Template);
            c.Count = 1;
            c.Condition = kept.Condition;
            c.Durability = kept.Durability;
            c.Color = kept.Color;
            c.Emblem = kept.Emblem;
            CharacterStyle.CopyLook(kept, c);                  // (its look on the Style page goes with it)
            return c;
        }

        // ---------------------------------------------------------------- the Hero panel's companion pages (2026-11-30)

        /// <summary>The slots your companion wears things in, with their names.</summary>
        public static (eInventorySlot Slot, string Label)[] CompanionSlots => GearSlots;

        /// <summary>The kept piece a slot shows (what you gave, else what it found, else its kit) - the one a look or a dye
        /// goes on.</summary>
        public static DbInventoryItem ShownKept(GamePlayer p, eInventorySlot slot) =>
            Kept(p).Where(k => k.Template != null && k.SlotPosition == (int) slot).OrderBy(Rank).FirstOrDefault();

        /// <summary>Whether what shows in a slot is something you gave it (so you can take it back).</summary>
        public static bool IsGiven(DbInventoryItem kept) => kept != null && Given(kept);

        /// <summary>Why your companion couldn't use an item, or null.</summary>
        public static string CompanionCantUse(GameBot bot, DbInventoryItem item) => bot == null ? null : CantUse(bot, item);

        public static bool CompanionFits(DbInventoryItem item, eInventorySlot slot) => Fits(item, slot);

        /// <summary>Dressed again where it stands (a look, a dye or a toggle changed).</summary>
        public static void Redress(GamePlayer p)
        {
            if (Of(p) is GameBot bot && bot.IsAlive)
                Dress(p, bot, true);
        }

        /// <summary>The companion's name, race and sex (for the Hero panel's figure of it), or null.</summary>
        public static (string Name, int Race, int Gender, int Realm)? Who(GamePlayer p)
        {
            Record r = Load(p);
            if (r == null)
                return null;
            GameBot bot = Of(p);
            return (r.Name, bot?.RaceId ?? 0, bot != null ? (int) bot.Gender : 0, (int) p.Realm);
        }

        static void Menu(GamePlayer p, string title, List<(string Label, string Action)> entries)
        {
            static string Clean(string s) => (s ?? "").Replace("|", "/").Replace("=", "-");
            var line = new StringBuilder("#SMENU|").Append(Clean(title));
            foreach (var (label, action) in entries)
                line.Append('|').Append(Clean(label)).Append('=').Append(Clean(action));
            NewClient.Send(p, line.ToString());
        }

        /// <summary>The gear menu: every slot and what is in it; a slot: what from your bags could go there, and taking
        /// back what you gave.</summary>
        public static string GearMenu(GamePlayer p, string slotArg)
        {
            Record r = Load(p);
            if (r == null)
                return "You have no companion.";
            GameBot bot = Of(p);
            var kept = Kept(p);
            if (!int.TryParse(slotArg, out int slotNo))
            {
                var entries = new List<(string, string)>();
                foreach (var (slot, label) in GearSlots)
                {
                    DbInventoryItem worn = bot?.Inventory?.GetItem(slot);
                    DbInventoryItem k = kept.FirstOrDefault(x => x.SlotPosition == (int) slot);
                    string what = k?.Template?.Name ?? worn?.Name ?? "-";
                    k = kept.Where(x => x.SlotPosition == (int) slot).OrderBy(Rank).FirstOrDefault();
                    what = k?.Template?.Name ?? worn?.Name ?? "-";
                    string whose = k == null || k.Creator == KitBy ? "" : k.Creator == FoundBy ? " (found)" : " (yours)";
                    entries.Add(($"{label}: {what}{whose}", "/companion gear " + (int) slot));
                }
                Menu(p, $"{r.Name}'s gear", entries);
                return null;
            }
            var at = (eInventorySlot) slotNo;
            if (GearSlots.All(g => g.Slot != at))
                return "That isn't a slot your companion uses.";
            var list = new List<(string, string)>();
            DbInventoryItem given = kept.FirstOrDefault(x => x.SlotPosition == slotNo && Given(x));
            if (given != null)
                list.Add(($"Take back {given.Template?.Name}", "/companion take " + slotNo));
            int offered = 0;
            foreach (eInventorySlot bag in Backpack.Slots(p))
            {
                if (offered >= 12)
                    break;
                DbInventoryItem it = p.Inventory.GetItem(bag);
                if (it == null || !Fits(it, at) || (bot != null && CantUse(bot, it) != null))
                    continue;
                list.Add(($"Give {it.Name}", $"/companion give {slotNo} {(int) bag}"));
                offered++;
            }
            if (offered == 0 && given == null)
                list.Add(("(nothing in your bags fits)", "/companion gear"));
            list.Add(("Back", "/companion gear"));
            Menu(p, $"{r.Name}: {SlotLabel(at)}", list);
            return null;
        }

        /// <summary>Hand your companion something from your bags for a slot (what you gave there before comes back).</summary>
        public static string Give(GamePlayer p, string slotArg, string bagArg) => Give(p, slotArg, bagArg, true);

        public static string Give(GamePlayer p, string slotArg, string bagArg, bool menu)
        {
            Record r = Load(p);
            if (r == null)
                return "You have no companion.";
            if (!int.TryParse(slotArg, out int slotNo) || !int.TryParse(bagArg, out int bagNo) || GearSlots.All(g => (int) g.Slot != slotNo) ||
                !Backpack.IsSlot(p, bagNo))
                return "/companion gear picks what to give.";
            var slot = (eInventorySlot) slotNo;
            DbInventoryItem item = p.Inventory.GetItem((eInventorySlot) bagNo);
            if (item == null)
                return "There's nothing there.";
            if (!Fits(item, slot))
                return $"{item.Name} doesn't go there.";
            GameBot bot = Of(p);
            if (bot != null && CantUse(bot, item) is string no)
                return no;
            if (bot != null && bot.InCombat)
                return $"{r.Name} is a bit busy right now.";
            // what was given there before comes back first
            DbInventoryItem before = Kept(p).FirstOrDefault(x => x.SlotPosition == slotNo && Given(x));
            if (before != null && Take(p, slotArg) is string why)
                return why;
            // the vault's move: out of your inventory without deleting it, then the row is the companion's
            p.Inventory.BeginChanges();
            bool moved = p.Inventory.RemoveItemWithoutDbDeletion(item);
            p.Inventory.CommitChanges();
            if (!moved)
                return $"You can't part with {item.Name}.";
            item.OwnerID = GearOwner(p);
            item.SlotPosition = slotNo;
            GameInventoryObjectExtensions.SaveItem(item);
            // a find in that slot goes (yours wins)
            foreach (DbInventoryItem f in Kept(p).Where(x => x.SlotPosition == slotNo && x.Creator == FoundBy).ToList())
                GameServer.Database.DeleteObject(f);
            if (bot != null && bot.IsAlive)
            {
                bot.WearCompanionItem(Copy(item), slot, true);
                bot.TurnTo(p);
                bot.Say(Pick(GivenLines, p, bot).Replace("{item}", item.Name));
            }
            p.Out.SendMessage($"You give {item.Name} to {r.Name}.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            if (menu)
                GearMenu(p, "");
            return null;
        }

        /// <summary>Take back what you gave your companion for a slot (into your bags).</summary>
        public static string Take(GamePlayer p, string slotArg)
        {
            Record r = Load(p);
            if (r == null)
                return "You have no companion.";
            if (!int.TryParse(slotArg, out int slotNo))
                return "/companion gear picks what to take back.";
            DbInventoryItem kept = Kept(p).FirstOrDefault(x => x.SlotPosition == slotNo && Given(x));
            if (kept == null)
                return "You didn't give your companion anything there.";
            eInventorySlot free = p.Inventory.FindFirstEmptySlot(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack);
            if (free == eInventorySlot.Invalid)
                return "Your bags are full.";
            DbInventoryItem back = kept;
            p.Inventory.BeginChanges();
            bool ok = p.Inventory.AddItemWithoutDbAddition(free, back);
            p.Inventory.CommitChanges();
            if (!ok)
                return "You couldn't take it back just now.";
            back.OwnerID = p.InternalID;
            back.SlotPosition = (int) free;
            GameInventoryObjectExtensions.SaveItem(back);
            p.Out.SendMessage($"{r.Name} hands back {back.Name}.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            // its own piece (or a find) on again in that slot, where it stands
            if (Of(p) is GameBot bot && bot.IsAlive)
                Dress(p, bot, true);
            return null;
        }

        static readonly eInventorySlot[] FindArmor = { eInventorySlot.HeadArmor, eInventorySlot.TorsoArmor, eInventorySlot.ArmsArmor,
            eInventorySlot.HandsArmor, eInventorySlot.LegsArmor, eInventorySlot.FeetArmor };
        static readonly eInventorySlot[] FindWeapons = { eInventorySlot.RightHandWeapon, eInventorySlot.LeftHandWeapon,
            eInventorySlot.TwoHandWeapon, eInventorySlot.DistanceWeapon };
        // (owner 2026-12-08: "they find weapons gear, and the jewelry/cloaks as well")
        static readonly eInventorySlot[] FindTrinkets = { eInventorySlot.Cloak, eInventorySlot.Neck, eInventorySlot.Jewelry,
            eInventorySlot.Waist, eInventorySlot.LeftBracer, eInventorySlot.RightBracer, eInventorySlot.LeftRing, eInventorySlot.RightRing };

        /// <summary>The slots it can find something for: its armour, the weapons (and shield) it carries, and its cloak and
        /// jewellery (an empty one too).</summary>
        public static List<eInventorySlot> FindSlots(GameBot bot)
        {
            var slots = new List<eInventorySlot>(FindArmor);
            foreach (eInventorySlot w in FindWeapons)
                if (bot.Inventory?.GetItem(w) is DbInventoryItem held &&
                    (GlobalConstants.IsWeapon(held.Object_Type) || held.Object_Type == (int) eObjectType.Shield))
                    slots.Add(w);
            slots.AddRange(FindTrinkets);
            return slots;
        }

        /// <summary>Now and then, after a fight, it finds something better for itself and puts it on: armour, a weapon or
        /// shield of the kind it carries, a cloak or a piece of jewellery.</summary>
        static void MaybeFind(GamePlayer p, GameBot bot)
        {
            long now = GameLoop.GameLoopTime;
            var slots = bot.Inventory == null ? new List<eInventorySlot>() : FindSlots(bot);
            lock (_lastFind)
            {
                if (_lastFind.TryGetValue(p, out long last) && now - last < 600_000)
                    return;
                // (its kit no longer changes with its level: a find is likelier once something it wears is 5+ levels
                // behind, or a cloak / jewellery slot is empty)
                int behind = bot.Inventory == null ? 0 : bot.Level - slots
                    .Select(a => bot.Inventory.GetItem(a)?.Level ?? 0).DefaultIfEmpty(bot.Level).Min();
                if (Random.Shared.NextDouble() > (behind >= 5 ? 0.12 : 0.03))
                    return;
                _lastFind[p] = now;
            }
            var kept = Kept(p);
            // the piece furthest behind (an empty cloak or jewellery slot first; any while all are level) - never one
            // you gave it
            eInventorySlot slot = slots.Where(s => !kept.Any(x => x.SlotPosition == (int) s && Given(x)))
                .OrderBy(a => (bot.Inventory?.GetItem(a)?.Level ?? 0) + Random.Shared.NextDouble()).FirstOrDefault();
            if (slot == default)
                return;
            DbInventoryItem current = bot.Inventory?.GetItem(slot);
            eObjectType type;
            if (Array.IndexOf(FindTrinkets, slot) >= 0)
                type = eObjectType.Magical;                        // (a cloak, a necklace, a ring ...)
            else if (current != null && (GlobalConstants.IsArmor(current.Object_Type) || GlobalConstants.IsWeapon(current.Object_Type) ||
                     current.Object_Type == (int) eObjectType.Shield))
                type = (eObjectType) current.Object_Type;          // (the kind it already wears or carries)
            else
                return;
            var found = new GeneratedUniqueItem(false, bot.Realm, (eCharacterClass) bot.CharacterClass.ID,
                (byte) Math.Clamp((int) bot.Level, 1, 50), type, slot);
            if (current != null && Score(found) <= Score(current) + 2)
                return;
            if (CantUse(bot, GameInventoryItem.Create(found)) != null)
                return;
            found.AllowAdd = true;
            GameServer.Database.AddObject(found);
            GameInventoryItem item = GameInventoryItem.Create(found);
            item.OwnerID = GearOwner(p);
            item.SlotPosition = (int) slot;
            item.Creator = FoundBy;
            GameServer.Database.AddObject(item);
            foreach (DbInventoryItem old in kept.Where(x => x.SlotPosition == (int) slot && x.Creator == FoundBy).ToList())
                GameServer.Database.DeleteObject(old);
            bot.WearCompanionItem(Copy(item), slot, true);
            bot.Say(Pick(FoundLines, p, bot).Replace("{item}", found.Name));
        }

        static int Score(DbInventoryItem t) => t.Level * 4 + t.Bonus1 + t.Bonus2 + t.Bonus3 + t.Bonus4 + t.Bonus5 + t.Bonus6;

        static int Score(DbItemTemplate t) => t.Level * 4 + t.Bonus1 + t.Bonus2 + t.Bonus3 + t.Bonus4 + t.Bonus5 + t.Bonus6;

        static readonly string[] GivenLines =
        [
            "{item}? For me? I'll take good care of it.",
            "Oh, that's a fine thing. Thank you, {player}.",
            "{item}... I won't let you down in this.",
        ];
        static readonly string[] FoundLines =
        [
            "Look at this - {item}. Better than what I had. Mind if I keep it?",
            "Found {item} on that last one. It fits like it was made for me!",
            "Someone dropped {item}. Their loss.",
        ];
    }
}
