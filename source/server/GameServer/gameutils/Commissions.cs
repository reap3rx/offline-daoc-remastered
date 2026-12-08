using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Reflection;
using System.Text.Json;
using DOL.Database;
using DOL.Events;
using DOL.GS.Commands;
using DOL.GS.PacketHandler;
using DOL.Logging;

namespace DOL.GS;

/// <summary>
/// Crafting commissions (owner 2026-12-03: "instead of those alchemists, enchanters, teaching the player how to craft, they
/// instead craft things for you, for a fee" - player crafting is closed; the town's crafters take orders, paid in gold, done
/// at once, on the parchment page):
///  - weaponsmiths, armoursmiths, tailors and fletchers make a piece to order - its kind and level (up to yours) and the care
///    taken: Standard (Fine 80 / Superior 18 / Legendary 2 in a hundred), Careful (55 / 38 / 7, two and a half times the
///    price), Masterwork (30 / 55 / 15, six times); never Shoddy or Plain; made without enchantments;
///  - spellcrafters enchant a piece in your pack: Fine holds one stat line and no proc, Superior two lines and a proc,
///    Legendary three lines and a proc; a gambler can overcharge it - one line over: Fine 50%, Superior 75%, Legendary 80%;
///    two over: 10%, 25%, 40% - and a failure destroys the piece;
///  - enchanters clear a piece's enchantments (its enchanted lines and its proc) so it can be enchanted again;
///  - smiths raise a piece's quality a tier (Shoddy to Plain to Fine to Superior), never to Legendary;
///  - alchemists sell potions, poisons and dyes, and brew a potion of your own: any of the brews' effects together, one
///    grade (Minor to Grand, as high as your level allows), a duration and charges - each more of anything costing more.
/// The page is the client's (parchment_page.gd): "#CRAFT|svc|oid|key|label|name|guild" puts an order on the NPC's page,
/// "#CRAFT|form|{json}" opens the order, "#CRAFT|quote|{json}" prices the choices, "#CRAFT|done|{json}" tells how it went;
/// the client asks with "/commission open|quote|order oid key k=v;k=v".
/// </summary>
public static class Commissions
{
    private static readonly Logger log = LoggerManager.Create(MethodBase.GetCurrentMethod().DeclaringType);

    // ---------------------------------------------------------------- who does what

    public const string Improve = "improve", Clear = "clear", Weapon = "weapon", Armour = "armour", Tailor = "tailor",
        Ranged = "ranged", Enchant = "enchant", Wares = "wares", Brew = "brew", Venom = "venom";

    /// <summary>The orders an NPC takes (its class or its guild): key and the words on its page.</summary>
    public static List<(string Key, string Label)> ServicesOf(GameNPC npc)
    {
        var list = new List<(string, string)>();
        if (npc == null || npc is GamePlayer)
            return list;
        string cls = npc.GetType().Name;
        string g = (npc.GuildName ?? "").ToLowerInvariant();
        if (cls == "WeaponCraftingMaster" || g.Contains("weaponsmith") || g.Contains("weapon smith"))
            list.Add((Weapon, "Commission a weapon"));
        else if (cls == "ArmorCraftingMaster" || g.Contains("armorsmith") || g.Contains("armoursmith") || g.Contains("armor smith"))
            list.Add((Armour, "Commission armour"));
        else if (cls == "TailoringMaster" || g.Contains("tailor"))
            list.Add((Tailor, "Commission a cloak or garment"));
        else if (cls == "FletchingMaster" || g.Contains("fletcher"))
            list.Add((Ranged, "Commission a bow or staff"));
        else if (cls == "SpellCraftingMaster" || g.Contains("spellcraft"))
            list.Add((Enchant, "Enchant an item"));
        else if (cls == "AlchemistsMaster" || g.Contains("alchemist"))
        {
            list.Add((Wares, "Buy potions, poisons and dyes"));
            list.Add((Brew, "Order a custom brew"));
            list.Add((Venom, "Order a custom poison"));
        }
        else if (npc is Enchanter || g == "enchanter" || g.Contains("enchanters"))
            list.Add((Clear, "Clear an item's enchantments"));
        else if (npc is Blacksmith || cls == "BasicCraftingMaster" || g == "smith" || g.Contains("basic craft"))
            list.Add((Improve, "Improve an item's quality"));
        return list;
    }

    /// <summary>What a crafter says first now that it takes orders and no apprentices.</summary>
    public static string Greeting(GameNPC npc)
    {
        var s = ServicesOf(npc);
        if (s.Count == 0)
            return null;
        return s[0].Key switch
        {
            Weapon => "I take no apprentices these days - but I'll forge you a weapon to order. Name the kind and the level, and pay for the care you want taken.",
            Armour => "No apprentices, I'm afraid. I make armour to order, though - fitted to you, as fine as you'll pay for.",
            Tailor => "I don't teach the needle any more, but I'll make you a cloak or a garment to order.",
            Ranged => "No apprentices. I'll make you a bow or a staff to order, if you've the coin.",
            Enchant => "Bring me a well-made piece and I'll set enchantments in it. The better the work, the more it holds - and if you push it past that, you may lose it.",
            Wares or Brew => "Potions, poisons, dyes - or tell me what you want a draught to do, and I'll brew it.",
            Clear => "I can draw the enchantments out of a piece, so a spellcrafter can start afresh.",
            Improve => "Give me a piece that's not all it could be and I'll rework it - one grade better, as far as Superior.",
            _ => null,
        };
    }

    [ScriptLoadedEvent]
    public static void OnScriptLoaded(DOLEvent e, object sender, EventArgs args)
    {
        GameEventMgr.AddHandler(GameObjectEvent.Interact, OnInteract);
    }

    private static void OnInteract(DOLEvent e, object sender, EventArgs args)
    {
        try
        {
            if (sender is not GameNPC npc || npc is GamePlayer || args is not InteractEventArgs ia || ia.Source is not GamePlayer p)
                return;
            var services = ServicesOf(npc);
            if (services.Count == 0)
                return;
            // the crafters with words of their own (a craft master, a smith, an enchanter) say them; the rest say this
            if (npc is not CraftNPC && npc is not Blacksmith && npc is not Enchanter && Greeting(npc) is string hello)
                npc.SayTo(p, eChatLoc.CL_PopupWindow, hello);
            foreach (var (key, label) in services)
                NewClient.Send(p, $"#CRAFT|svc|{npc.ObjectID}|{key}|{label}|{Clean(npc.Name)}|{Clean(npc.GuildName)}");
        }
        catch (Exception ex)
        {
            log.Error("Commissions.OnInteract", ex);
        }
    }

    /// <summary>Crafting is closed to players (owner 2026-12-03: "completely disable crafting for players"); tells them so.</summary>
    public static bool CraftingClosed(GamePlayer p)
    {
        if (p?.Client?.Account == null || p.Client.Account.PrivLevel > 1)
            return false;
        p.Out.SendMessage("Crafting isn't for adventurers here - the crafters in town take commissions instead.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
        return true;
    }

    internal static string Clean(string s) => (s ?? "").Replace('|', '/').Replace('\n', ' ');

    // ---------------------------------------------------------------- prices and odds

    /// <summary>The price unit: a monster's average coin at this level (TreasureChests.CoinFor's mob, without its luck).</summary>
    public static double Unit(int level, double moneyDrop)
    {
        int lvl = Math.Clamp(level, 1, 50) + 1;
        return (2 + lvl * lvl * lvl / 8.0) * 1.25 * Math.Max(0.01, moneyDrop);
    }

    public static double Unit(int level) => Unit(level, ServerProperties.Properties.MONEY_DROP);

    public enum Care { Standard, Careful, Masterwork }

    public static readonly string[] CareKeys = ["std", "care", "master"];
    public static readonly string[] CareNames = ["Standard", "Careful", "Masterwork"];

    /// <summary>A care's odds in a hundred: Fine, Superior, Legendary.</summary>
    public static (int Fine, int Superior, int Legendary) CareOdds(Care c) => c switch
    {
        Care.Careful => (55, 38, 7),
        Care.Masterwork => (30, 55, 15),
        _ => (80, 18, 2),
    };

    public static double CareMult(Care c) => c switch { Care.Careful => 2.5, Care.Masterwork => 6, _ => 1 };

    public const double GearUnits = 30;

    public static long GearPrice(int level, Care c, double moneyDrop) => Coins(Unit(level, moneyDrop) * GearUnits * CareMult(c));

    public static LootOverhaul.Tier RollCare(Care c, int roll)
    {
        var (fine, sup, _) = CareOdds(c);
        return roll < fine ? LootOverhaul.Tier.Fine : roll < fine + sup ? LootOverhaul.Tier.Superior : LootOverhaul.Tier.Legendary;
    }

    /// <summary>How many enchanted stat lines a piece holds: Fine 1, Superior 2, Legendary 3; rougher ones none.</summary>
    public static int Capacity(LootOverhaul.Tier t) => t switch
    {
        LootOverhaul.Tier.Fine => 1, LootOverhaul.Tier.Superior => 2, LootOverhaul.Tier.Legendary => 3, _ => 0,
    };

    public static bool HoldsProc(LootOverhaul.Tier t) => t >= LootOverhaul.Tier.Superior;

    /// <summary>The chance in a hundred that an enchanting holds, with this many lines over the piece's capacity (owner
    /// 2026-12-03): none over always; one over Fine 50, Superior 75, Legendary 80; two over 10, 25, 40; more never.</summary>
    public static int HoldChance(LootOverhaul.Tier t, int over)
    {
        if (over <= 0)
            return 100;
        if (over > 2)
            return 0;
        return t switch
        {
            LootOverhaul.Tier.Fine => over == 1 ? 50 : 10,
            LootOverhaul.Tier.Superior => over == 1 ? 75 : 25,
            LootOverhaul.Tier.Legendary => over == 1 ? 80 : 40,
            _ => 0,
        };
    }

    public static double TierMult(LootOverhaul.Tier t) => t switch
    {
        LootOverhaul.Tier.Legendary => 2, LootOverhaul.Tier.Superior => 1.5, _ => 1,
    };

    public const double LineUnits = 12, ProcUnits = 40, ClearUnits = 5;

    /// <summary>An enchanting's price: each line's weight (a stat 1, a skill line 1.5, every melee / magic / archery /
    /// dual-wield line 3, every skill 5) times the line unit, and a proc.</summary>
    public static long EnchantPrice(int level, LootOverhaul.Tier t, double lineWeight, bool proc, double moneyDrop) =>
        Coins(Unit(level, moneyDrop) * TierMult(t) * (lineWeight * LineUnits + (proc ? ProcUnits : 0)));

    public const double SkillCost = 1.5, GroupCost = 3, AllSkillsCost = 5;

    /// <summary>A smith's price to raise a piece one tier: Shoddy to Plain 8 units, Plain to Fine 20, Fine to Superior 60.</summary>
    public static long ImprovePrice(int level, LootOverhaul.Tier from, double moneyDrop) =>
        from switch
        {
            LootOverhaul.Tier.Shoddy => Coins(Unit(level, moneyDrop) * 8),
            LootOverhaul.Tier.Plain => Coins(Unit(level, moneyDrop) * 20),
            LootOverhaul.Tier.Fine => Coins(Unit(level, moneyDrop) * 60),
            _ => 0,
        };

    static long Coins(double copper) => Math.Max(1, (long) Math.Ceiling(copper));

    // ---------------------------------------------------------------- brews

    public readonly record struct BrewKind(string Key, string Name, string Type, int Group, int Icon, double[] Values, bool Damage, int From);

    /// <summary>What a brew can do: the potions' own buff kinds, effect groups and looks, five grades each.</summary>
    public static readonly BrewKind[] BrewKinds =
    [
        new("str", "Strength", "StrengthBuff", 4, 8090, [8, 14, 20, 26, 32], false, 8090),
        new("con", "Constitution", "ConstitutionBuff", 201, 8091, [8, 14, 20, 26, 32], false, 8091),
        new("dex", "Dexterity", "DexterityBuff", 202, 8092, [8, 14, 20, 26, 32], false, 8092),
        new("deft", "Deftness", "DexterityQuicknessBuff", 203, 8095, [14, 24, 35, 45, 55], false, 8095),
        new("might", "Might", "StrengthConstitutionBuff", 204, 8094, [14, 24, 35, 45, 55], false, 8094),
        new("acu", "Acuity", "AcuityBuff", 200, 8093, [14, 24, 35, 45, 55], false, 8093),
        new("haste", "Haste", "CombatSpeedBuff", 100, 8071, [4, 6, 8, 11, 14], false, 31020),
        new("armor", "Warding", "SpecArmorFactorBuff", 2, 1505, [20, 35, 50, 62, 75], false, 31131),
        new("mend", "Mending", "HealthRegenBuff", 70, 8075, [1, 2, 4, 6, 8], false, 8075),
        new("clar", "Clarity", "PowerRegenBuff", 60, 8083, [1, 2, 2, 3, 4], false, 8083),
        new("vigor", "Vigor", "EnduranceRegenBuff", 0, 8081, [1, 2, 2, 3, 4], false, 31030),
        new("shard", "Shard Skin", "DamageShield", 5, 11024, [1.2, 2, 2.8, 3.6, 4.5], true, 31016),
        new("rune", "Runes", "DamageAdd", 40, 2557, [3, 5, 7, 9, 11], true, 2557),
    ];

    public static string BrewWhat(BrewKind k, int grade) => k.Key switch
    {
        "str" or "con" or "dex" => $"+{k.Values[grade]:0} {k.Name.ToLower()}",
        "deft" => $"+{k.Values[grade]:0} dexterity and quickness",
        "might" => $"+{k.Values[grade]:0} strength and constitution",
        "acu" => $"+{k.Values[grade]:0} acuity",
        "haste" => $"{k.Values[grade]:0}% faster attacks",
        "armor" => $"+{k.Values[grade]:0} armour factor",
        "mend" => $"+{k.Values[grade]:0} health regeneration",
        "clar" => $"+{k.Values[grade]:0} power regeneration",
        "vigor" => $"+{k.Values[grade]:0} endurance regeneration",
        "shard" => $"a {k.Values[grade]:0.#} damage shield",
        "rune" => $"+{k.Values[grade]:0.#} damage per second",
        _ => k.Name,
    };

    public static readonly string[] Grades = ["Minor", "Lesser", "Standard", "Greater", "Grand"];
    public static readonly int[] BrewMinutes = [10, 20, 30, 60];
    static readonly double[] BrewDurMult = [1, 1.7, 2.3, 4];
    public const int BrewBase = 38000, BrewSpell = 30857, MaxCharges = 10;

    /// <summary>The highest grade a brewer makes for your level: Minor under 12, Lesser under 24, Standard under 36,
    /// Greater under 48, Grand from 48.</summary>
    public static int MaxGrade(int level) => Math.Clamp(level / 12, 0, 4);

    public static int BrewSpellId(int kind, int grade, int dur) => BrewBase + kind * 20 + grade * 4 + dur;

    /// <summary>A brew's price: each effect weighs its grade to the power 1.5, the effects together a quarter more for each
    /// beyond the first, times the duration's weight and the charges.</summary>
    public static long BrewPrice(int level, int effects, int grade, int dur, int charges, double moneyDrop)
    {
        if (effects <= 0)
            return 0;
        double weight = effects * Math.Pow(grade + 1, 1.5) * (1 + 0.25 * (effects - 1));
        return Coins(Unit(level, moneyDrop) * 0.8 * weight * BrewDurMult[Math.Clamp(dur, 0, 3)] * Math.Clamp(charges, 1, MaxCharges));
    }

    /// <summary>The brew's own spells, from its item's package ("brew:38001,38044").</summary>
    public static List<int> BrewSpells(string package)
    {
        var ids = new List<int>();
        if (string.IsNullOrEmpty(package) || !package.StartsWith("brew:", StringComparison.Ordinal))
            return ids;
        foreach (string s in package.Substring(5).Split(',', StringSplitOptions.RemoveEmptyEntries))
            if (int.TryParse(s, out int id) && id >= BrewBase && id < BrewBase + BrewKinds.Length * 20)
                ids.Add(id);
        return ids;
    }

    [GameServerStartedEvent]
    public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
    {
        try
        {
            int made = 0;
            for (int k = 0; k < BrewKinds.Length; k++)
            {
                BrewKind kind = BrewKinds[k];
                DbSpell from = null;
                try { from = DOLDB<DbSpell>.SelectObjects(DB.Column("SpellID").IsEqualTo(kind.From)).FirstOrDefault(); } catch { }
                for (int g = 0; g < Grades.Length; g++)
                    for (int d = 0; d < BrewMinutes.Length; d++)
                    {
                        int id = BrewSpellId(k, g, d);
                        if (SkillBase.GetSpellByID(id) is Spell had)
                        {
                            log.Warn($"Commissions: brew spell {id} is already {had.Name}");
                            continue;
                        }
                        var s = new DbSpell
                        {
                            SpellID = id, Name = $"{Grades[g]} {kind.Name}", Type = kind.Type, Target = "Self", Range = 0, CastTime = 0,
                            Duration = BrewMinutes[d] * 60, EffectGroup = kind.Group, ClientEffect = kind.Icon, Icon = kind.Icon,
                            DamageType = from?.DamageType ?? (kind.Damage ? 10 : 0),
                            Message1 = from?.Message1 ?? "", Message2 = from?.Message2 ?? "", Message3 = from?.Message3 ?? "", Message4 = from?.Message4 ?? "",
                            Description = $"{BrewWhat(kind, g)} for {BrewMinutes[d]} minutes.",
                        };
                        if (kind.Damage)
                            s.Damage = kind.Values[g];
                        else
                            s.Value = kind.Values[g];
                        SkillBase.AddScriptedSpell(BrewLine, new Spell(s, 1));   // (a line of their own: Item_Effects' list stays short)
                        made++;
                    }
            }
            if (SkillBase.GetSpellByID(BrewSpell) is Spell taken)
                log.Warn($"Commissions: spell {BrewSpell} is already {taken.Name}");
            else
                SkillBase.AddScriptedSpell(GlobalSpellsLines.Item_Effects, new Spell(new DbSpell
                {
                    SpellID = BrewSpell, Name = "Custom Brew", Type = "CommissionBrew", Target = "Self", ClientEffect = 8090, Icon = 8090,
                    SpellGroup = BrewSpell, SharedTimerGroup = BrewSpell, Description = "An alchemist's brew of several effects at once.",
                }, 1));
            log.Info($"COMMISSIONS: {made} brew effects, {RegisterVenoms()} poison effects and blends");
        }
        catch (Exception ex)
        {
            log.Error("Commissions: brews", ex);
        }
    }

    // ---------------------------------------------------------------- enchantments on a piece

    public readonly record struct Line(string Key, eProperty Prop, int Top, string Name, double Cost = 1);

    static readonly Line[] StatLines =
    [
        new("str", eProperty.Strength, 15, "Strength"), new("con", eProperty.Constitution, 15, "Constitution"),
        new("dex", eProperty.Dexterity, 15, "Dexterity"), new("qui", eProperty.Quickness, 15, "Quickness"),
        new("hits", eProperty.MaxHealth, 40, "Hits"), new("pow", eProperty.MaxMana, 10, "Power"),
        new("rcrush", eProperty.Resist_Crush, 8, "Crush resist"), new("rslash", eProperty.Resist_Slash, 8, "Slash resist"),
        new("rthrust", eProperty.Resist_Thrust, 8, "Thrust resist"), new("rheat", eProperty.Resist_Heat, 8, "Heat resist"),
        new("rcold", eProperty.Resist_Cold, 8, "Cold resist"), new("rmatter", eProperty.Resist_Matter, 8, "Matter resist"),
        new("rbody", eProperty.Resist_Body, 8, "Body resist"), new("rspirit", eProperty.Resist_Spirit, 8, "Spirit resist"),
        new("renergy", eProperty.Resist_Energy, 8, "Energy resist"),
    ];

    static readonly Line[] MeleeLines =
    [
        new("mdmg", eProperty.MeleeDamage, 5, "Melee damage %"), new("mspd", eProperty.MeleeSpeed, 5, "Melee speed %"),
        new("sdmg", eProperty.StyleDamage, 5, "Style damage %"),
    ];

    static readonly Line[] CasterLines =
    [
        new("spdmg", eProperty.SpellDamage, 5, "Spell damage %"), new("cast", eProperty.CastingSpeed, 5, "Casting speed %"),
        new("pool", eProperty.PowerPool, 10, "Power pool %"),
    ];

    static readonly Line[] HealerLines =
    [
        new("heal", eProperty.HealingEffectiveness, 10, "Healing %"), new("buff", eProperty.BuffEffectiveness, 8, "Buff effectiveness %"),
        new("cast", eProperty.CastingSpeed, 5, "Casting speed %"),
    ];

    static readonly Line[] ArcherLines =
    [
        new("aspd", eProperty.ArcherySpeed, 5, "Archery speed %"), new("admg", eProperty.RangedDamage, 5, "Archery damage %"),
    ];

    static readonly HashSet<eCharacterClass> Healers =
    [
        eCharacterClass.Cleric, eCharacterClass.Friar, eCharacterClass.Healer, eCharacterClass.Shaman, eCharacterClass.Druid,
        eCharacterClass.Bard, eCharacterClass.Warden,
    ];

    static readonly HashSet<eCharacterClass> Archers = [eCharacterClass.Scout, eCharacterClass.Hunter, eCharacterClass.Ranger];

    /// <summary>The lines a spellcrafter offers this player: the stats, hits, power and resists, their acuity, and the
    /// Trials of Atlantis lines of their kind of class.</summary>
    public static List<Line> LinesFor(GamePlayer p)
    {
        var lines = new List<Line>(StatLines);
        if (p?.CharacterClass == null)
            return lines;
        eProperty? acu = p.CharacterClass.ManaStat switch
        {
            eStat.INT => eProperty.Intelligence, eStat.PIE => eProperty.Piety, eStat.EMP => eProperty.Empathy, eStat.CHR => eProperty.Charisma,
            _ => null,
        };
        if (acu is eProperty a)
            lines.Insert(4, new Line("acu", a, 15, a.ToString()));
        var cls = (eCharacterClass) p.CharacterClass.ID;
        bool caster = p.CharacterClass.ClassType == eClassType.ListCaster;
        bool hybridCaster = p.CharacterClass.ClassType == eClassType.Hybrid && p.CharacterClass.ManaStat != eStat.UNDEFINED;
        if (Archers.Contains(cls))
            lines.AddRange(ArcherLines);
        if (Healers.Contains(cls))
            lines.AddRange(HealerLines);
        else if (caster || hybridCaster)
            lines.AddRange(CasterLines);
        if (!caster)
            lines.AddRange(MeleeLines);
        // (owner 2026-12-03: "bonuses to skills as well ... stealth, critical strike, ALL spell lines, individual spell
        // lines"; all spell lines costing more than one) - each line of the class's own, then the all-lines bonuses
        // its lines fall under (the server's skill calculator adds them: SkillLevelCalculator), then every skill
        bool magic = false, melee = false, archery = false, dual = false;
        try
        {
            foreach (Specialization sp in p.GetSpecList())
            {
                eProperty prop = SkillBase.SpecToSkill(sp.KeyName);
                if (prop == eProperty.Undefined)
                    continue;
                lines.Add(new Line("sk" + (int) prop, prop, 4, sp.Name + " skill", SkillCost));
                magic |= SkillBase.CheckPropertyType(prop, ePropertyType.SkillMagical);
                melee |= SkillBase.CheckPropertyType(prop, ePropertyType.SkillMeleeWeapon);
                archery |= SkillBase.CheckPropertyType(prop, ePropertyType.SkillArchery);
                dual |= SkillBase.CheckPropertyType(prop, ePropertyType.SkillDualWield);
            }
        }
        catch (Exception ex)
        {
            log.Warn($"Commissions: {p.Name}'s skill lines: {ex.Message}");
        }
        if (magic) lines.Add(new Line("allmagic", eProperty.AllMagicSkills, 3, "All spell lines", GroupCost));
        if (melee) lines.Add(new Line("allmelee", eProperty.AllMeleeWeaponSkills, 3, "All melee weapon skills", GroupCost));
        if (archery) lines.Add(new Line("allarch", eProperty.AllArcherySkills, 3, "All archery skills", GroupCost));
        if (dual) lines.Add(new Line("alldual", eProperty.AllDualWieldingSkills, 3, "All dual-wield skills", GroupCost));
        lines.Add(new Line("allskills", eProperty.AllSkills, 2, "All skills", AllSkillsCost));
        return lines.GroupBy(l => l.Key).Select(g => g.First()).ToList();
    }

    public static double LineMult(LootOverhaul.Tier t) => t switch
    {
        LootOverhaul.Tier.Legendary => 1.0, LootOverhaul.Tier.Superior => 0.9, _ => 0.8,
    };

    /// <summary>How much of a line a piece of this level and tier takes.</summary>
    public static int LineValue(Line l, int level, LootOverhaul.Tier t) =>
        Math.Max(1, (int) Math.Round(l.Top * SpecialLoot.Factor(Math.Clamp(level, 1, 50)) * LineMult(t)));

    /// <summary>Which bonus lines (bits 0-9: Bonus1-10) are enchantments: the package's "ench:&lt;mask&gt;"; a piece made
    /// before commissions - a Superior or Legendary drop's one extra line, its last.</summary>
    public static int EnchantMask(DbItemTemplate t)
    {
        if (t == null)
            return 0;
        string pk = t.PackageID ?? "";
        if (pk.StartsWith("ench:", StringComparison.Ordinal))
            return int.TryParse(pk.AsSpan(5), out int m) ? m & 0x3FF : 0;
        if (t is DbItemUnique && LootOverhaul.TierOf(t.Quality) >= LootOverhaul.Tier.Superior)
        {
            int[] b = BonusValues(t);
            for (int i = b.Length - 1; i >= 0; i--)
                if (b[i] != 0)
                    return 1 << i;
        }
        return 0;
    }

    public static int Bits(int mask)
    {
        int n = 0;
        for (; mask != 0; mask &= mask - 1)
            n++;
        return n;
    }

    static int[] BonusValues(DbItemTemplate t) =>
        [t.Bonus1, t.Bonus2, t.Bonus3, t.Bonus4, t.Bonus5, t.Bonus6, t.Bonus7, t.Bonus8, t.Bonus9, t.Bonus10];

    static int[] BonusTypes(DbItemTemplate t) =>
        [t.Bonus1Type, t.Bonus2Type, t.Bonus3Type, t.Bonus4Type, t.Bonus5Type, t.Bonus6Type, t.Bonus7Type, t.Bonus8Type, t.Bonus9Type, t.Bonus10Type];

    static bool HasProp(DbItemTemplate t, eProperty p)
    {
        int[] v = BonusValues(t), ty = BonusTypes(t);
        for (int i = 0; i < 10; i++)
            if (v[i] != 0 && ty[i] == (int) p)
                return true;
        return false;
    }

    static int FreeLines(DbItemTemplate t) => BonusValues(t).Count(v => v == 0);

    static void SetLine(DbItemTemplate t, int i, int value, int type)
    {
        switch (i)
        {
            case 0: t.Bonus1 = value; t.Bonus1Type = type; break;
            case 1: t.Bonus2 = value; t.Bonus2Type = type; break;
            case 2: t.Bonus3 = value; t.Bonus3Type = type; break;
            case 3: t.Bonus4 = value; t.Bonus4Type = type; break;
            case 4: t.Bonus5 = value; t.Bonus5Type = type; break;
            case 5: t.Bonus6 = value; t.Bonus6Type = type; break;
            case 6: t.Bonus7 = value; t.Bonus7Type = type; break;
            case 7: t.Bonus8 = value; t.Bonus8Type = type; break;
            case 8: t.Bonus9 = value; t.Bonus9Type = type; break;
            case 9: t.Bonus10 = value; t.Bonus10Type = type; break;
        }
    }

    /// <summary>Lines written into the piece's free bonus slots, marked as enchantments. False when it hadn't the room.</summary>
    public static bool AddLines(DbItemTemplate t, IEnumerable<(eProperty Prop, int Value)> lines)
    {
        var list = lines.ToList();
        if (FreeLines(t) < list.Count)
            return false;
        int mask = EnchantMask(t);
        int[] v = BonusValues(t);
        int at = 0;
        foreach (var (prop, value) in list)
        {
            while (v[at] != 0)
                at++;
            SetLine(t, at, value, (int) prop);
            v[at] = value;
            mask |= 1 << at;
        }
        t.PackageID = "ench:" + mask;
        return true;
    }

    /// <summary>The piece's enchantments drawn out: its enchanted lines and its proc (and a weapon's glow, which is its
    /// proc's). Returns how many lines went.</summary>
    public static int ClearEnchantments(DbItemTemplate t)
    {
        int mask = EnchantMask(t), n = 0;
        for (int i = 0; i < 10; i++)
            if ((mask & (1 << i)) != 0)
            {
                SetLine(t, i, 0, 0);
                n++;
            }
        if (t.ProcSpellID != 0)
        {
            t.ProcSpellID = 0;
            t.ProcChance = 0;
            if (LootOverhaul.IsWeapon(t))
                t.Effect = 0;
        }
        t.PackageID = "ench:0";
        return n;
    }

    public static readonly (string Key, string Name, char Glow)[] WeaponProcs =
        [("flame", "Flame", 'F'), ("frost", "Frost", 'C'), ("spark", "Spark", 'E'), ("blood", "Blood (life drain)", 'B'), ("rune", "Rune (snare)", 'R')];

    public static readonly (string Key, string Name)[] ArmourProcs = [("heal", "Healing"), ("ablative", "Ablative ward")];

    public static bool TakesProc(DbItemTemplate t) =>
        LootOverhaul.IsWeapon(t) || t.Item_Type == Slot.TORSO && LootOverhaul.IsArmor(t) && t.Object_Type != (int) eObjectType.Shield;

    /// <summary>A chosen proc set in the piece (and a weapon's glow to go with it).</summary>
    public static void SetProc(DbItemTemplate t, string key)
    {
        int band = LootOverhaul.Band(Math.Clamp(t.Level, 1, 50));
        char glow = '\0';
        switch (key)
        {
            case "flame": t.ProcSpellID = LootOverhaul.ProcHeat + band; glow = 'F'; break;
            case "frost": t.ProcSpellID = LootOverhaul.ProcCold + band; glow = 'C'; break;
            case "spark": t.ProcSpellID = LootOverhaul.ProcEnergy + band; glow = 'E'; break;
            case "blood": t.ProcSpellID = LootOverhaul.ProcLifetap + band; glow = 'B'; break;
            case "rune": t.ProcSpellID = LootOverhaul.ProcSnare + band; glow = 'R'; break;
            case "heal": t.ProcSpellID = LootOverhaul.ProcHeal + band; break;
            case "ablative": t.ProcSpellID = LootOverhaul.ProcAblative + band; break;
            default: return;
        }
        t.ProcChance = 10;
        t.LevelRequirement = Math.Max(t.LevelRequirement, LootOverhaul.BandLevel[band]);
        if (glow != '\0' && LootOverhaul.IsWeapon(t))
            t.Effect = LootOverhaul.GlowFor(t, glow);
    }

    // ---------------------------------------------------------------- quality

    static readonly HashSet<string> ForgedWords = new(["Spell-forged", "Blood-forged", "Rune-forged", "Blessed"], StringComparer.OrdinalIgnoreCase);

    /// <summary>The piece's name with its tier word changed: "Notched Broadsword" to "Broadsword" to "Keen Broadsword".</summary>
    public static string Renamed(string name, LootOverhaul.Tier to, DbItemTemplate t)
    {
        var words = (name ?? "").Split(' ', StringSplitOptions.RemoveEmptyEntries).ToList();
        if (words.Count > 1 && LootOverhaul.AllWords.Contains(words[0]) && !ForgedWords.Contains(words[0]))
            words.RemoveAt(0);
        string w = to == LootOverhaul.Tier.Plain ? null : LootOverhaul.Word(to, t);
        if (!string.IsNullOrEmpty(w))
            words.Insert(0, w);
        return string.Join(" ", words);
    }

    public static (int Lo, int Hi) QualityRange(LootOverhaul.Tier t) => t switch
    {
        LootOverhaul.Tier.Shoddy => (85, 88), LootOverhaul.Tier.Plain => (89, 92), LootOverhaul.Tier.Fine => (93, 95),
        LootOverhaul.Tier.Superior => (96, 98), _ => (99, 100),
    };

    // ---------------------------------------------------------------- what can be worked

    static readonly HashSet<int> JewelSlots = [24, 26, 29, 32, 33, 34, 35, 36];

    public static bool IsPiece(DbItemTemplate t) =>
        t != null && !t.IsStackable && t.MaxCount <= 1 &&
        (LootOverhaul.IsWeapon(t) || LootOverhaul.IsArmor(t) || t.Object_Type == (int) eObjectType.Magical && JewelSlots.Contains(t.Item_Type));

    static IEnumerable<DbInventoryItem> Pack(GamePlayer p) =>
        p.Inventory.GetItemRange(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack)
            .Where(i => i != null && i.Count == 1 && IsPiece(i.Template))
            .OrderBy(i => i.SlotPosition);

    static string TierName(LootOverhaul.Tier t) => t.ToString();

    /// <summary>The piece as a one-off of its own (a shared template copied into a unique), so changing it changes no other.</summary>
    static DbItemTemplate OwnTemplate(DbInventoryItem item)
    {
        if (!string.IsNullOrEmpty(item.UTemplate_Id) && item.Template is DbItemUnique u)
            return u;
        var copy = new DbItemUnique(item.Template) { AllowAdd = true };
        GameServer.Database.AddObject(copy);
        item.Template = copy;
        item.ITemplate_Id = null;
        item.UTemplate_Id = copy.Id_nb;
        return copy;
    }

    static void Saved(GamePlayer p, DbInventoryItem item)
    {
        try
        {
            if (item.Template is DbItemUnique u)
            {
                u.AllowAdd = true;
                if (u.IsPersisted)
                    GameServer.Database.SaveObject(u);
                else
                    GameServer.Database.AddObject(u);
            }
            if (item.IsPersisted)
                GameServer.Database.SaveObject(item);
        }
        catch (Exception ex)
        {
            log.Error($"Commissions: saving {item.Name}", ex);
        }
        p.Out.SendInventoryItemsUpdate(new[] { item });
    }

    // ---------------------------------------------------------------- an order: what's chosen, its form and price

    public sealed class Field
    {
        public string id { get; set; }
        public string label { get; set; }
        public string kind { get; set; }           // one, many, num
        public bool refresh { get; set; }
        public int max { get; set; }
        public int min { get; set; }
        public List<Dictionary<string, string>> opts { get; set; } = new();
    }

    public sealed class Plan
    {
        public string Head = "";
        public string Intro = "";
        public List<Field> Fields = new();
        public Dictionary<string, string> Sel = new();
        public bool Ok;
        public long Price;
        public List<string> Lines = new();
        public string Why = "";
        public string Button = "Place the order";
        public string Warn = "";
        public Func<string> Execute;               // the order carried out: what to tell the player (null: nothing done)
    }

    public static Dictionary<string, string> ParseSel(string s)
    {
        var d = new Dictionary<string, string>();
        if (string.IsNullOrEmpty(s))
            return d;
        foreach (string part in s.Split(';', StringSplitOptions.RemoveEmptyEntries))
        {
            int eq = part.IndexOf('=');
            if (eq > 0)
                d[part[..eq]] = part[(eq + 1)..];
        }
        return d;
    }

    static string EncodeSel(Dictionary<string, string> d) => string.Join(";", d.Select(kv => kv.Key + "=" + kv.Value));

    static Dictionary<string, string> Opt(string v, string t, string n = "") => new() { ["v"] = v, ["t"] = t, ["n"] = n };

    static string Pick(Field f, Dictionary<string, string> sel, string fallback = null)
    {
        if (sel.TryGetValue(f.id, out string v) && f.opts.Any(o => o["v"] == v))
            return v;
        string first = fallback ?? (f.opts.Count > 0 ? f.opts[0]["v"] : "");
        sel[f.id] = first;
        return first;
    }

    static int Number(Field f, Dictionary<string, string> sel, int fallback)
    {
        int n = sel.TryGetValue(f.id, out string v) && int.TryParse(v, out int x) ? x : fallback;
        n = Math.Clamp(n, f.min, f.max);
        sel[f.id] = n.ToString();
        return n;
    }

    static List<string> Many(Field f, Dictionary<string, string> sel)
    {
        var have = f.opts.Select(o => o["v"]).ToHashSet();
        var list = (sel.TryGetValue(f.id, out string v) ? v : "").Split(',', StringSplitOptions.RemoveEmptyEntries)
            .Where(have.Contains).Distinct().Take(Math.Max(0, f.max)).ToList();
        sel[f.id] = string.Join(",", list);
        return list;
    }

    public static Plan Make(GamePlayer p, GameNPC npc, string key, Dictionary<string, string> sel)
    {
        var plan = new Plan { Sel = sel ?? new() };
        switch (key)
        {
            case Weapon: case Armour: case Tailor: case Ranged: GearPlan(p, npc, key, plan); break;
            case Enchant: EnchantPlan(p, npc, plan); break;
            case Clear: ClearPlan(p, npc, plan); break;
            case Improve: ImprovePlan(p, npc, plan); break;
            case Wares: WaresPlan(p, npc, plan); break;
            case Brew: BrewPlan(p, npc, plan); break;
            case Venom: VenomPlan(p, npc, plan); break;
        }
        if (plan.Ok && plan.Price > 0 && p.GetCurrentMoney() < plan.Price)
        {
            plan.Ok = false;
            plan.Why = "You haven't the coin for that.";
        }
        return plan;
    }

    // ---- gear

    static readonly ConcurrentDictionary<(eRealm, eCharacterClass), List<eObjectType>> _weapons = new();

    /// <summary>The weapon kinds a class of a realm can use (the random generator's own choices for it).</summary>
    public static List<eObjectType> WeaponTypes(eRealm realm, eCharacterClass cls) =>
        _weapons.GetOrAdd((realm, cls), _ =>
        {
            var set = new HashSet<eObjectType>();
            for (int i = 0; i < 400; i++)
            {
                try
                {
                    set.Add(realm switch
                    {
                        eRealm.Midgard => GeneratedUniqueItem.GetMidgardWeapon(cls),
                        eRealm.Hibernia => GeneratedUniqueItem.GetHiberniaWeapon(cls),
                        _ => GeneratedUniqueItem.GetAlbionWeapon(cls),
                    });
                }
                catch
                {
                    break;
                }
            }
            return set.OrderBy(t => (int) t).ToList();
        });

    static readonly HashSet<eObjectType> RangedTypes =
        [eObjectType.Longbow, eObjectType.CompositeBow, eObjectType.RecurvedBow, eObjectType.Crossbow, eObjectType.Fired, eObjectType.Instrument];

    static readonly HashSet<eObjectType> EitherHand = [eObjectType.Sword, eObjectType.Axe, eObjectType.Hammer];

    public static string TypeName(eObjectType t, bool twoHand = false) => t switch
    {
        eObjectType.SlashingWeapon => "Slashing weapon", eObjectType.CrushingWeapon => "Crushing weapon",
        eObjectType.ThrustWeapon => "Thrusting weapon", eObjectType.TwoHandedWeapon => "Two-handed weapon",
        eObjectType.PolearmWeapon => "Polearm", eObjectType.Flexible => "Flexible weapon", eObjectType.Staff => "Staff",
        eObjectType.FistWraps => "Fist wraps", eObjectType.MaulerStaff => "Mauler staff", eObjectType.Longbow => "Longbow",
        eObjectType.Crossbow => "Crossbow", eObjectType.Instrument => "Instrument", eObjectType.Fired => "Short bow",
        eObjectType.Sword => twoHand ? "Two-handed sword" : "Sword", eObjectType.Axe => twoHand ? "Two-handed axe" : "Axe",
        eObjectType.Hammer => twoHand ? "Two-handed hammer" : "Hammer", eObjectType.LeftAxe => "Left-hand axe",
        eObjectType.HandToHand => "Hand-to-hand weapon", eObjectType.Spear => "Spear", eObjectType.CompositeBow => "Composite bow",
        eObjectType.Blades => "Blade", eObjectType.Blunt => "Blunt weapon", eObjectType.Piercing => "Piercing weapon",
        eObjectType.LargeWeapons => "Large weapon", eObjectType.CelticSpear => "Celtic spear", eObjectType.Scythe => "Scythe",
        eObjectType.RecurvedBow => "Recurve bow", eObjectType.Shield => "Shield",
        _ => t.ToString(),
    };

    static readonly (string Key, eInventorySlot Slot, string Name)[] ArmourSlots =
    [
        ("head", eInventorySlot.HeadArmor, "Helm"), ("torso", eInventorySlot.TorsoArmor, "Chest"), ("arms", eInventorySlot.ArmsArmor, "Sleeves"),
        ("hands", eInventorySlot.HandsArmor, "Gloves"), ("legs", eInventorySlot.LegsArmor, "Leggings"), ("feet", eInventorySlot.FeetArmor, "Boots"),
    ];

    static eObjectType ArmourType(GamePlayer p, int level)
    {
        var cls = (eCharacterClass) p.CharacterClass.ID;
        return p.Realm switch
        {
            eRealm.Midgard => GeneratedUniqueItem.GetMidgardArmorType(cls, (byte) level),
            eRealm.Hibernia => GeneratedUniqueItem.GetHiberniaArmorType(cls, (byte) level),
            _ => GeneratedUniqueItem.GetAlbionArmorType(cls, (byte) level),
        };
    }

    static void GearPlan(GamePlayer p, GameNPC npc, string key, Plan plan)
    {
        var cls = (eCharacterClass) p.CharacterClass.ID;
        eRealm realm = p.Realm is eRealm.Albion or eRealm.Midgard or eRealm.Hibernia ? p.Realm : eRealm.Albion;
        int top = Math.Clamp((int) p.Level, 1, 50);
        var piece = new Field { id = "piece", label = "What to make", kind = "one", refresh = true };
        var weapons = WeaponTypes(realm, cls);
        void AddWeapon(eObjectType t)
        {
            if (EitherHand.Contains(t))
            {
                piece.opts.Add(Opt($"w{(int) t}", TypeName(t)));
                piece.opts.Add(Opt($"w{(int) t}t", TypeName(t, true)));
            }
            else
                piece.opts.Add(Opt($"w{(int) t}", TypeName(t)));
        }
        switch (key)
        {
            case Weapon:
                plan.Head = "A Weapon to Order";
                foreach (var t in weapons.Where(t => !RangedTypes.Contains(t) && t != eObjectType.Shield))
                    AddWeapon(t);
                break;
            case Ranged:
                plan.Head = "A Bow or Staff to Order";
                foreach (var t in weapons.Where(t => RangedTypes.Contains(t) || t is eObjectType.Staff or eObjectType.MaulerStaff))
                    AddWeapon(t);
                break;
            case Armour:
                plan.Head = "Armour to Order";
                foreach (var a in ArmourSlots)
                    piece.opts.Add(Opt("a" + a.Key, a.Name));
                if (weapons.Contains(eObjectType.Shield))
                    piece.opts.Add(Opt("shield", "Shield"));
                break;
            case Tailor:
                plan.Head = "A Garment to Order";
                piece.opts.Add(Opt("cloak", "Cloak"));
                if (ArmourType(p, top) is eObjectType.Cloth or eObjectType.Leather)
                    foreach (var a in ArmourSlots)
                        piece.opts.Add(Opt("a" + a.Key, a.Name));
                break;
        }
        plan.Intro = $"Fitted to you and your calling. The more care you pay for, the better the odds of a finer piece - Superior holds more enchantment than Fine, Legendary more again.";
        if (piece.opts.Count == 0)
        {
            plan.Intro = "I'm afraid I make nothing you could use.";
            plan.Why = "Nothing here for your calling.";
            return;
        }
        var level = new Field { id = "level", label = "Level", kind = "num", min = 1, max = top };
        var care = new Field { id = "care", label = "The care taken", kind = "one" };
        for (int i = 0; i < 3; i++)
        {
            var (f, s, l) = CareOdds((Care) i);
            care.opts.Add(Opt(CareKeys[i], CareNames[i], $"Fine {f}% · Superior {s}% · Legendary {l}%"));
        }
        plan.Fields.Add(piece);
        string what = Pick(piece, plan.Sel);
        // the kind within a weapon's line (owner 2026-12-07, Bugs & Fixes: "for crafting things like large weapons, you
        // should be able to choose between greatswords, great hammers, shillelaghs, etc. Same with other weapons that have
        // different types, like flexables, polearms")
        List<(string Family, int Damage)> families = new();
        if (what.StartsWith('w') && WeaponOf(what) is { } ww)
            families = SpecialLoot.WeaponFamilies(ww.Item1, ww.Item2, realm);
        Field make = null;
        if (families.Count > 1)
        {
            make = new Field { id = "make", label = "Its make", kind = "one" };
            for (int i = 0; i < families.Count; i++)
                make.opts.Add(Opt($"m{i}", FamilyName(families[i])));
            plan.Fields.Add(make);
        }
        plan.Fields.AddRange([level, care]);
        int mk = make != null ? int.Parse(Pick(make, plan.Sel).AsSpan(1)) : -1;
        (string Family, int Damage)? choice = mk >= 0 && mk < families.Count ? families[mk] : null;
        string kindText = choice is { } kd ? " (" + FamilyName(kd) + ")" : "";
        int lvl = Number(level, plan.Sel, top);
        Care c = (Care) Math.Max(0, Array.IndexOf(CareKeys, Pick(care, plan.Sel)));
        plan.Price = GearPrice(lvl, c, ServerProperties.Properties.MONEY_DROP);
        string name = piece.opts.First(o => o["v"] == what)["t"];
        var (pf, ps, pl) = CareOdds(c);
        plan.Lines.Add($"{name}{kindText}, level {lvl}, {CareNames[(int) c].ToLower()} work.");
        plan.Lines.Add($"Fine {pf}% · Superior {ps}% · Legendary {pl}%.");
        plan.Ok = true;
        plan.Execute = () =>
        {
            GeneratedUniqueItem g = MakePiece(p, realm, cls, (byte) lvl, what, choice?.Damage ?? 0);
            if (g == null)
                return null;
            LootOverhaul.Tier tier = RollCare(c, Util.Random(0, 99));
            LootOverhaul.ApplyTier(g, p, tier, false, choice?.Family);
            g.PackageID = "ench:0";
            g.Condition = g.MaxCondition;
            g.Description = $"Made to order by {npc.Name}.";
            g.AllowAdd = true;
            GameServer.Database.AddObject(g);
            if (!Give(p, g, 1))
                return null;
            return $"{npc.Name} hands you {g.Name} - {TierName(tier).ToLower()} work.";
        };
    }

    /// <summary>A weapon order's line and slot ("w&lt;type&gt;", "t" on the end for two hands), as MakePiece makes it.</summary>
    static (eObjectType, eInventorySlot)? WeaponOf(string what)
    {
        bool two = what.EndsWith('t');
        if (!int.TryParse(what.AsSpan(1, what.Length - (two ? 2 : 1)), out int n))
            return null;
        var type = (eObjectType) n;
        return (type, EitherHand.Contains(type) ? (two ? eInventorySlot.TwoHandWeapon : eInventorySlot.RightHandWeapon)
            : GeneratedUniqueItem.GenerateItemType(type));
    }

    static string FamilyName((string Family, int Damage) f)
    {
        string dmg = f.Damage switch { 1 => "crushing", 2 => "slashing", 3 => "thrusting", _ => "" };
        if (f.Family == dmg)
            return char.ToUpper(dmg[0]) + dmg[1..];
        return $"{f.Family} ({dmg})";
    }

    static GeneratedUniqueItem MakePiece(GamePlayer p, eRealm realm, eCharacterClass cls, byte level, string what, int damage = 0)
    {
        try
        {
            if (what == "cloak")
                return new GeneratedUniqueItem(realm, cls, level, eObjectType.Magical, eInventorySlot.Cloak, 40);
            if (what == "shield")
                return new GeneratedUniqueItem(false, realm, cls, level, eObjectType.Shield, eInventorySlot.LeftHandWeapon);
            if (what.StartsWith('a'))
            {
                var slot = ArmourSlots.First(a => "a" + a.Key == what).Slot;
                return new GeneratedUniqueItem(false, realm, cls, level, ArmourType(p, level), slot);
            }
            if (what.StartsWith('w'))
            {
                bool two = what.EndsWith('t');
                var type = (eObjectType) int.Parse(what.Substring(1, what.Length - (two ? 2 : 1)));
                eInventorySlot slot = EitherHand.Contains(type)
                    ? (two ? eInventorySlot.TwoHandWeapon : eInventorySlot.RightHandWeapon)
                    : GeneratedUniqueItem.GenerateItemType(type);
                return damage is >= 1 and <= 3
                    ? new GeneratedUniqueItem(false, realm, cls, level, type, slot, (eDamageType) damage)
                    : new GeneratedUniqueItem(false, realm, cls, level, type, slot);
            }
        }
        catch (Exception ex)
        {
            log.Error($"Commissions: making {what} for {p.Name}", ex);
        }
        return null;
    }

    static bool Give(GamePlayer p, DbItemTemplate t, int count)
    {
        if (!p.Inventory.AddTemplate(GameInventoryItem.Create(t), count, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack))
        {
            p.Out.SendMessage("Your backpack is full.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return false;
        }
        return true;
    }

    static bool Room(GamePlayer p) =>
        p.Inventory.FindFirstEmptySlot(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack) != eInventorySlot.Invalid;

    // ---- the pieces in your pack

    static Field ItemField(GamePlayer p, string label, Func<DbInventoryItem, string> note, Func<DbInventoryItem, bool> takes)
    {
        var f = new Field { id = "item", label = label, kind = "one", refresh = true };
        foreach (var i in Pack(p).Where(takes))
            f.opts.Add(Opt($"s{i.SlotPosition}", i.Name, note(i)));
        return f;
    }

    static DbInventoryItem Chosen(GamePlayer p, string v)
    {
        if (string.IsNullOrEmpty(v) || v[0] != 's' || !int.TryParse(v.AsSpan(1), out int slot))
            return null;
        var i = p.Inventory.GetItem((eInventorySlot) slot);
        return i != null && i.Count == 1 && IsPiece(i.Template) && Backpack.IsBackpack(slot) ? i : null;
    }

    static string Enchanted(DbItemTemplate t)
    {
        int n = Bits(EnchantMask(t));
        string s = n == 0 ? "" : $"{n} enchanted line{(n > 1 ? "s" : "")}";
        if (t.ProcSpellID != 0)
            s = s == "" ? "a proc" : s + ", a proc";
        return s;
    }

    static void EnchantPlan(GamePlayer p, GameNPC npc, Plan plan)
    {
        plan.Head = "An Enchantment";
        plan.Intro = "Choose a piece from your pack (not one you're wearing). Fine work holds one line and no proc; Superior two lines and a proc; Legendary three and a proc. Ask for more than it holds and it may not survive.";
        var item = ItemField(p, "The piece", i =>
        {
            var t = LootOverhaul.TierOf(i.Quality);
            int cap = Capacity(t), used = Bits(EnchantMask(i.Template));
            return $"{TierName(t)} · {used}/{cap} lines{(i.ProcSpellID != 0 ? " · proc" : "")}";
        }, i => Capacity(LootOverhaul.TierOf(i.Quality)) > 0);
        if (item.opts.Count == 0)
        {
            plan.Intro = "You've nothing in your pack I could work - it takes a piece of Fine quality or better (a smith can improve a rougher one).";
            plan.Why = "Nothing in your pack to enchant.";
            return;
        }
        plan.Fields.Add(item);
        DbInventoryItem it = Chosen(p, Pick(item, plan.Sel));
        if (it == null)
            return;
        DbItemTemplate tp = it.Template;
        LootOverhaul.Tier tier = LootOverhaul.TierOf(it.Quality);
        int capacity = Capacity(tier), used = Bits(EnchantMask(tp));
        int level = Math.Clamp(it.Level, 1, 50);
        var lines = new Field { id = "lines", label = "Lines to set", kind = "many", max = Math.Max(0, Math.Min(capacity + 2 - used, FreeLines(tp))) };
        var all = LinesFor(p);
        foreach (var l in all.Where(l => !HasProp(tp, l.Prop)))
            lines.opts.Add(Opt(l.Key, l.Name, $"+{LineValue(l, level, tier)}" + (l.Cost > 1 ? $" · {l.Cost:0.#}× price" : "")));
        plan.Fields.Add(lines);
        var proc = new Field { id = "proc", label = "A proc", kind = "one" };
        bool procOk = HoldsProc(tier) && TakesProc(tp) && tp.ProcSpellID == 0;
        if (procOk)
        {
            proc.opts.Add(Opt("none", "None"));
            if (LootOverhaul.IsWeapon(tp))
                foreach (var w in WeaponProcs)
                    proc.opts.Add(Opt(w.Key, w.Name, "with its glow"));
            else
                foreach (var a in ArmourProcs)
                    proc.opts.Add(Opt(a.Key, a.Name));
            plan.Fields.Add(proc);
        }
        List<string> chosen = Many(lines, plan.Sel);
        string procKey = procOk ? Pick(proc, plan.Sel) : "none";
        bool withProc = procKey != "none";
        int over = Math.Max(0, used + chosen.Count - capacity);
        int hold = HoldChance(tier, over);
        plan.Lines.Add($"{it.Name}: {TierName(tier)}, holds {capacity} line{(capacity > 1 ? "s" : "")}{(HoldsProc(tier) ? " and a proc" : "")}; {used} set already.");
        if (tp.ProcSpellID != 0 && HoldsProc(tier))
            plan.Lines.Add("It has a proc already - an enchanter can draw it out.");
        else if (!HoldsProc(tier) && TakesProc(tp))
            plan.Lines.Add("Fine work won't hold a proc.");
        if (chosen.Count == 0 && !withProc)
        {
            plan.Why = "Choose a line or a proc.";
            return;
        }
        double weight = chosen.Sum(k => all.First(l => l.Key == k).Cost);
        plan.Price = EnchantPrice(level, tier, weight, withProc, ServerProperties.Properties.MONEY_DROP);
        if (over > 0)
            plan.Warn = $"{over} line{(over > 1 ? "s" : "")} past what it holds: a {hold}% chance it takes - otherwise the piece is destroyed.";
        else
            plan.Lines.Add("Within what it holds: it will take.");
        plan.Ok = true;
        plan.Button = over > 0 ? "Risk it" : "Enchant it";
        plan.Execute = () =>
        {
            DbItemTemplate t = OwnTemplate(it);
            if (Util.Random(1, 100) > hold)
            {
                string gone = it.Name;
                p.Inventory.RemoveItem(it);
                return $"!The magic tears through it - {gone} is destroyed.";
            }
            var add = chosen.Select(k => all.First(l => l.Key == k)).Select(l => (l.Prop, LineValue(l, level, tier))).ToList();
            if (!AddLines(t, add))
                return null;
            if (withProc)
                SetProc(t, procKey);
            Saved(p, it);
            return $"{npc.Name} sets {(chosen.Count > 0 ? string.Join(", ", add.Select(a => all.First(l => l.Prop == a.Item1).Name + " +" + a.Item2)) : "")}{(withProc ? (chosen.Count > 0 ? " and " : "") + "a proc" : "")} into {it.Name}.";
        };
    }

    static void ClearPlan(GamePlayer p, GameNPC npc, Plan plan)
    {
        plan.Head = "Draw Out the Enchantments";
        plan.Intro = "Choose a piece from your pack. Its enchanted lines and its proc come out; what it was made with stays.";
        var item = ItemField(p, "The piece", i => Enchanted(i.Template), i => EnchantMask(i.Template) != 0 || i.ProcSpellID != 0);
        if (item.opts.Count == 0)
        {
            plan.Intro = "Nothing in your pack carries an enchantment I could draw out.";
            plan.Why = "Nothing to clear.";
            return;
        }
        plan.Fields.Add(item);
        DbInventoryItem it = Chosen(p, Pick(item, plan.Sel));
        if (it == null)
            return;
        int level = Math.Clamp(it.Level, 1, 50);
        plan.Price = Coins(Unit(level) * ClearUnits);
        plan.Lines.Add($"{it.Name}: {Enchanted(it.Template)} to come out.");
        plan.Ok = true;
        plan.Button = "Clear it";
        plan.Execute = () =>
        {
            DbItemTemplate t = OwnTemplate(it);
            int n = ClearEnchantments(t);
            Saved(p, it);
            return $"{npc.Name} draws the enchantments out of {it.Name}{(n > 0 ? $" ({n} line{(n > 1 ? "s" : "")})" : "")}.";
        };
    }

    static void ImprovePlan(GamePlayer p, GameNPC npc, Plan plan)
    {
        plan.Head = "Rework a Piece";
        plan.Intro = "Choose a piece from your pack: I'll rework it one grade better - Shoddy to Plain, Plain to Fine, Fine to Superior. Nobody makes a Legendary piece by reworking it.";
        var item = ItemField(p, "The piece", i => TierName(LootOverhaul.TierOf(i.Quality)) + $" ({i.Quality}%)",
            i => LootOverhaul.TierOf(i.Quality) <= LootOverhaul.Tier.Fine);
        if (item.opts.Count == 0)
        {
            plan.Intro = "Everything in your pack is as good as I can make it.";
            plan.Why = "Nothing to improve.";
            return;
        }
        plan.Fields.Add(item);
        DbInventoryItem it = Chosen(p, Pick(item, plan.Sel));
        if (it == null)
            return;
        LootOverhaul.Tier from = LootOverhaul.TierOf(it.Quality), to = from + 1;
        int level = Math.Clamp(it.Level, 1, 50);
        plan.Price = ImprovePrice(level, from, ServerProperties.Properties.MONEY_DROP);
        var (lo, hi) = QualityRange(to);
        plan.Lines.Add($"{it.Name}: {TierName(from)} to {TierName(to)} ({lo}-{hi}% quality).");
        plan.Ok = true;
        plan.Button = "Rework it";
        plan.Execute = () =>
        {
            DbItemTemplate t = OwnTemplate(it);
            t.Quality = Util.Random(lo, hi);
            t.Price = Money.SetAutoPrice(t.Level, t.Quality);
            t.Name = Renamed(t.Name, to, t);
            Saved(p, it);
            return $"{npc.Name} reworks it: {t.Name}, {TierName(to).ToLower()} work.";
        };
    }

    // ---- the alchemist

    static readonly Dictionary<string, List<DbItemTemplate>> _draughts = new();

    static DbItemTemplate Draught(int level, string what)
    {
        lock (_draughts)
        {
            if (!_draughts.TryGetValue(what, out var pool))
            {
                pool = GameServer.Database.SelectObjects<DbItemTemplate>(DB.Column("Object_Type").IsEqualTo((int) eObjectType.Magical)
                        .And(DB.Column("Name").IsLike($"%Draught of {what}%")))
                    .Where(t => t.SpellID > 0 && !t.Id_nb.Contains('#') && !t.Id_nb.StartsWith("tw_")).OrderBy(t => t.Level).ToList();
                _draughts[what] = pool;
            }
            return pool.LastOrDefault(t => t.Level <= level) ?? pool.FirstOrDefault();
        }
    }

    static List<DbItemTemplate> _poisons;

    static readonly string[] PoisonGrades = ["minor", "lesser", "major", "greater", "insidious"];

    /// <summary>The best poison of each family (lethal poison, weakening poison, ...) at or under your level, of your realm.</summary>
    static List<DbItemTemplate> Poisons(GamePlayer p)
    {
        _poisons ??= GameServer.Database.SelectObjects<DbItemTemplate>(DB.Column("Object_Type").IsEqualTo(46))
            .Where(t => t.MaxCharges > 0 && !t.Id_nb.StartsWith("newpoison") && !t.Name.Contains("snake", StringComparison.OrdinalIgnoreCase)).ToList();
        string Family(string n)
        {
            var w = n.ToLowerInvariant().Split(' ', StringSplitOptions.RemoveEmptyEntries).ToList();
            if (w.Count > 1 && PoisonGrades.Contains(w[0]))
                w.RemoveAt(0);
            return string.Join(" ", w);
        }
        return _poisons.Where(t => t.Realm == 0 || t.Realm == (int) p.Realm)
            .Where(t => t.Level <= Math.Max((int) p.Level, 1))
            .GroupBy(t => Family(t.Name))
            .Select(g => g.OrderByDescending(t => t.Level).First())
            .OrderBy(t => t.Name).ToList();
    }

    static string Cap(string s) => string.IsNullOrEmpty(s) ? s : char.ToUpper(s[0]) + s[1..];

    static void WaresPlan(GamePlayer p, GameNPC npc, Plan plan)
    {
        plan.Head = "The Alchemist's Shelves";
        plan.Intro = "Potions, poisons and dyes, made fresh.";
        var shelf = new Field { id = "shelf", label = "The shelf", kind = "one", refresh = true };
        shelf.opts.Add(Opt("potions", "Potions"));
        shelf.opts.Add(Opt("poisons", "Poisons"));
        shelf.opts.Add(Opt("dyes", "Dyes"));
        plan.Fields.Add(shelf);
        string which = Pick(shelf, plan.Sel);
        var what = new Field { id = "what", label = "What to buy", kind = "one" };
        var made = new Dictionary<string, (DbItemTemplate T, long Each, int Pack)>();
        double u = Unit(p.Level);
        void Add(string v, DbItemTemplate t, long each, int pack, string note = "")
        {
            if (t == null || made.ContainsKey(v))
                return;
            made[v] = (t, each, pack);
            what.opts.Add(Opt(v, Cap(t.Name) + (pack > 1 ? $" ({pack})" : ""), (note != "" ? note + " · " : "") + Money.GetString(each)));
        }
        switch (which)
        {
            case "potions":
                foreach (string kind in new[] { "Healing", "Power" })
                    if (Draught(p.Level, kind) is DbItemTemplate d)
                        Add("h" + kind[0], d, Math.Max(d.Price * 2, Coins(u)), 1);
                foreach (var (id, _) in PotionDrops.Pool())
                    if (GameServer.Database.FindObjectByKey<DbItemTemplate>(id) is DbItemTemplate t)
                        Add("p:" + id, t, Coins(u * (NoveltyPotions.Is(id) ? 1 : 3)), 1);
                break;
            case "poisons":
                foreach (var t in Poisons(p))
                    Add("x:" + t.Id_nb, t, Math.Max(1, t.Price) * 2 * Math.Max(1, t.PackSize), Math.Max(1, t.PackSize), $"level {t.Level}");
                break;
            default:
                foreach (var t in LootOverhaul.Dyes().OrderBy(d => d.Price).ThenBy(d => d.Name))
                    Add("d:" + t.Id_nb, t, t.Price * 2, 1, t.Price <= 1_375 ? "Common" : t.Price <= 6_875 ? "Uncommon" : "Rare");
                break;
        }
        if (what.opts.Count == 0)
        {
            plan.Why = "Nothing on that shelf for you.";
            return;
        }
        var count = new Field { id = "count", label = which == "poisons" ? "Packs" : "How many", kind = "num", min = 1, max = 10 };
        plan.Fields.AddRange([what, count]);
        string v = Pick(what, plan.Sel);
        int n = Number(count, plan.Sel, 1);
        var m = made[v];
        plan.Price = m.Each * n;
        plan.Lines.Add($"{n} × {Cap(m.T.Name)}{(m.Pack > 1 ? $" ({m.Pack} to a pack)" : "")}.");
        plan.Ok = true;
        plan.Button = "Buy";
        plan.Execute = () => Give(p, m.T, n * m.Pack) ? $"{npc.Name} hands you {(n * m.Pack > 1 ? n * m.Pack + " " : "")}{m.T.Name}." : null;
    }

    static void BrewPlan(GamePlayer p, GameNPC npc, Plan plan)
    {
        plan.Head = "A Brew of Your Own";
        plan.Intro = "Name what it should do - as many effects as you like, all at one grade, for as long as you like, as many draughts as you like. Each more of anything costs more.";
        int top = MaxGrade(p.Level);
        var effects = new Field { id = "fx", label = "Its effects", kind = "many", max = BrewKinds.Length };
        var grade = new Field { id = "grade", label = "Its grade", kind = "one", refresh = true };
        var dur = new Field { id = "dur", label = "How long it lasts", kind = "one" };
        var charges = new Field { id = "charges", label = "Draughts (charges)", kind = "num", min = 1, max = MaxCharges };
        for (int g = 0; g <= top; g++)
            grade.opts.Add(Opt(g.ToString(), Grades[g]));
        int gsel = int.TryParse(plan.Sel.GetValueOrDefault("grade"), out int gs) ? Math.Clamp(gs, 0, top) : top;
        foreach (var k in BrewKinds)
            effects.opts.Add(Opt(k.Key, k.Name, BrewWhat(k, gsel)));
        for (int d = 0; d < BrewMinutes.Length; d++)
            dur.opts.Add(Opt(d.ToString(), $"{BrewMinutes[d]} minutes"));
        plan.Fields.AddRange([effects, grade, dur, charges]);
        var fx = Many(effects, plan.Sel);
        int gr = int.Parse(Pick(grade, plan.Sel, top.ToString()));
        int du = int.Parse(Pick(dur, plan.Sel));
        int ch = Number(charges, plan.Sel, 1);
        if (top < 4)
            plan.Lines.Add($"At your level I can brew it as strong as {Grades[top]}.");
        if (fx.Count == 0)
        {
            plan.Why = "Choose what it should do.";
            return;
        }
        plan.Price = BrewPrice(p.Level, fx.Count, gr, du, ch, ServerProperties.Properties.MONEY_DROP);
        var kinds = fx.Select(k => Array.FindIndex(BrewKinds, b => b.Key == k)).Where(i => i >= 0).ToList();
        plan.Lines.Add($"{Grades[gr]}, {BrewMinutes[du]} minutes, {ch} draught{(ch > 1 ? "s" : "")}: " +
                       string.Join(", ", kinds.Select(i => BrewWhat(BrewKinds[i], gr))) + ".");
        plan.Ok = true;
        plan.Button = "Brew it";
        plan.Execute = () =>
        {
            var basis = GameServer.Database.FindObjectByKey<DbItemTemplate>("Elixir_of_Healing");
            string name = kinds.Count == 1 ? $"{Grades[gr]} Brew of {BrewKinds[kinds[0]].Name}"
                : kinds.Count == 2 ? $"{Grades[gr]} Brew of {BrewKinds[kinds[0]].Name} and {BrewKinds[kinds[1]].Name}"
                : $"{Grades[gr]} Brew of Many Virtues";
            var t = new DbItemUnique
            {
                Name = name, Model = 2548, Object_Type = basis?.Object_Type ?? (int) eObjectType.Magical, Item_Type = basis?.Item_Type ?? 40,
                SpellID = BrewSpell, Charges = ch, MaxCharges = ch, CanUseEvery = 5, Level = Math.Clamp((int) p.Level, 1, 50),
                LevelRequirement = 1, Price = 1, Weight = 1, Quality = 100, Condition = 50_000, MaxCondition = 50_000,
                Durability = 50_000, MaxDurability = 50_000, PackSize = 1, MaxCount = 1, IsDropable = true, IsPickable = true, IsTradable = true,
                PackageID = "brew:" + string.Join(",", kinds.Select(i => BrewSpellId(i, gr, du))),
                Description = $"Brewed by {npc.Name}: for {BrewMinutes[du]} minutes, " + string.Join(", ", kinds.Select(i => BrewWhat(BrewKinds[i], gr))) + ".",
                AllowAdd = true,
            };
            GameServer.Database.AddObject(t);
            return Give(p, t, 1) ? $"{npc.Name} stoppers the flask and hands you a {name}." : null;
        };
    }

    // ---------------------------------------------------------------- poisons of your own

    public const string BrewLine = "Commission_Brews", VenomLine = "Commission_Venoms";

    public readonly record struct VenomKind(string Key, string Name, string Adj, string Type, int Icon, double[] Values, bool Damage,
        int[] Seconds, int From);

    /// <summary>What a blended poison can do (owner 2026-12-03: "you can choose the debuffs out of a list of debuffs, so not
    /// just from the poison tree"; two at most): the poisons' own kinds and the debuffs beside them, five grades each,
    /// three lengths each (a damage-over-time ticks for 20 / 30 / 45 s, a snare holds 15 / 25 / 35 s).</summary>
    public static readonly VenomKind[] VenomKinds =
    [
        new("lethal", "Lethal poison (damage over time)", "Lethal", "DamageOverTime", 4094, [8, 15, 24, 38, 55], true, [20, 30, 45], 30019),
        new("weaken", "Weakening (strength)", "Weakening", "StrengthDebuff", 4083, [15, 24, 33, 44, 55], false, [30, 60, 90], 30016),
        new("enervate", "Enervating (strength and constitution)", "Enervating", "StrengthConstitutionDebuff", 4085, [40, 55, 71, 91, 118], false, [30, 60, 90], 300461),
        new("inhibit", "Inhibiting (dexterity and constitution)", "Inhibiting", "DexterityConstitutionDebuff", 4099, [35, 50, 66, 85, 108], false, [30, 60, 90], 0),
        new("unsteady", "Unsteadying (dexterity and quickness)", "Unsteadying", "DexterityQuicknessDebuff", 4087, [35, 50, 66, 85, 108], false, [30, 60, 90], 0),
        new("dull", "Dulling (acuity)", "Dulling", "AcuityDebuff", 4084, [15, 24, 33, 44, 55], false, [30, 60, 90], 0),
        new("cripple", "Crippling (slows movement)", "Crippling", "UnbreakableSpeedDecrease", 4091, [20, 25, 30, 35, 40], false, [15, 25, 35], 30041),
        new("infect", "Infectious (disease)", "Infectious", "Disease", 4089, [0, 0, 0, 0, 0], false, [60, 90, 120], 30047),
        new("weary", "Wearying (endurance costs more)", "Wearying", "FatigueConsumptionDebuff", 8097, [-10, -15, -20, -25, -30], false, [30, 60, 90], 0),
        new("sluggish", "Sluggish (slower attacks)", "Sluggish", "CombatSpeedDebuff", 4086, [5, 8, 11, 14, 17], false, [30, 60, 90], 0),
        new("sunder", "Sundering (armour factor)", "Sundering", "ArmorFactorDebuff", 4092, [10, 20, 30, 40, 50], false, [30, 60, 90], 0),
        new("expose", "Exposing (crush, slash and thrust resists)", "Exposing", "CrushSlashThrustDebuff", 4098, [3, 5, 7, 9, 12], false, [30, 60, 90], 0),
        new("feeble", "Enfeebling (melee damage)", "Enfeebling", "MeleeDamageDebuff", 4097, [3, 5, 7, 9, 12], false, [30, 60, 90], 0),
        new("muddle", "Muddling (casting speed)", "Muddling", "CastingSpeedDebuff", 4096, [5, 8, 11, 14, 17], false, [30, 60, 90], 0),
    ];

    public const int VenomSubBase = 719000, VenomBase = 720000, MaxVenomCharges = 10, MaxVenomEffects = 2;
    public static readonly string[] VenomLengths = ["Short", "Medium", "Long"];

    public static int VenomSubId(int kind, int grade, int len) => VenomSubBase + kind * 20 + grade * 4 + len;

    /// <summary>A blend's own spell: its two kinds (the second -1 for none), grade and length in one number.</summary>
    public static int VenomId(int a, int b, int grade, int len) => VenomBase + ((a * (VenomKinds.Length + 1) + (b + 1)) * 5 + grade) * 3 + len;

    public static (int A, int B, int Grade, int Len)? VenomOf(int id)
    {
        int n = id - VenomBase;
        if (n < 0 || n >= VenomKinds.Length * (VenomKinds.Length + 1) * 15)
            return null;
        int len = n % 3; n /= 3;
        int grade = n % 5; n /= 5;
        int b = n % (VenomKinds.Length + 1) - 1, a = n / (VenomKinds.Length + 1);
        return (a, b, grade, len);
    }

    /// <summary>The Envenom a blend needs (owner 2026-12-03: "calculated based on the effect strength and duration"): ten a
    /// grade from 4, three more for each longer length, four more for a second effect; 1 to 50.</summary>
    public static int VenomLevel(int grade, int len, int effects) =>
        Math.Clamp(4 + grade * 10 + len * 3 + (effects > 1 ? 4 : 0), 1, 50);

    static readonly double[] VenomLenMult = [1, 1.6, 2.2];

    /// <summary>A blend's price: like a brew's - its grade to the power 1.5, half again for the second effect, its length
    /// and its charges (each charge a hit that carries it).</summary>
    public static long VenomPrice(int level, int effects, int grade, int len, int charges, double moneyDrop)
    {
        if (effects <= 0)
            return 0;
        double weight = effects * Math.Pow(grade + 1, 1.5) * (1 + 0.5 * (effects - 1));
        return Coins(Unit(level, moneyDrop) * 0.5 * weight * VenomLenMult[Math.Clamp(len, 0, 2)] * Math.Clamp(charges, 1, MaxVenomCharges));
    }

    public static string VenomWhat(VenomKind k, int grade, int len)
    {
        double v = k.Values[grade];
        int sec = k.Seconds[len];
        return k.Key switch
        {
            "lethal" => $"{v:0} damage every 4 s for {sec} s",
            "weaken" => $"-{v:0} strength for {sec} s",
            "enervate" => $"-{v:0} strength and constitution for {sec} s",
            "inhibit" => $"-{v:0} dexterity and constitution for {sec} s",
            "unsteady" => $"-{v:0} dexterity and quickness for {sec} s",
            "dull" => $"-{v:0} acuity for {sec} s",
            "cripple" => $"{v:0}% slower movement for {sec} s",
            "infect" => $"disease for {sec} s",
            "weary" => $"styles cost {-v:0}% more endurance for {sec} s",
            "sluggish" => $"{v:0}% slower attacks for {sec} s",
            "sunder" => $"-{v:0} armour factor for {sec} s",
            "expose" => $"-{v:0}% crush, slash and thrust resists for {sec} s",
            "feeble" => $"-{v:0}% melee damage for {sec} s",
            "muddle" => $"{v:0}% slower casting for {sec} s",
            _ => k.Name,
        };
    }

    static int RegisterVenoms()
    {
        int made = 0;
        for (int k = 0; k < VenomKinds.Length; k++)
        {
            VenomKind kind = VenomKinds[k];
            DbSpell from = null;
            if (kind.From > 0)
                try { from = DOLDB<DbSpell>.SelectObjects(DB.Column("SpellID").IsEqualTo(kind.From)).FirstOrDefault(); } catch { }
            for (int g = 0; g < 5; g++)
                for (int l = 0; l < 3; l++)
                {
                    int id = VenomSubId(k, g, l);
                    if (SkillBase.GetSpellByID(id) != null)
                        continue;
                    var s = new DbSpell
                    {
                        SpellID = id, Name = $"{Grades[g]} {kind.Adj} Poison", Type = kind.Type, Target = "Enemy", Range = 0, CastTime = 0,
                        Duration = kind.Seconds[l], ClientEffect = kind.Icon, Icon = kind.Icon, DamageType = from?.DamageType ?? 10,
                        Frequency = kind.Key == "lethal" ? 40 : 0,
                        Message1 = from?.Message1 ?? "", Message2 = from?.Message2 ?? "{0} is poisoned!",
                        Message3 = from?.Message3 ?? "", Message4 = from?.Message4 ?? "{0} recovers.",
                        Description = VenomWhat(kind, g, l) + ".",
                    };
                    if (kind.Damage)
                        s.Damage = kind.Values[g];
                    else
                        s.Value = kind.Values[g];
                    SkillBase.AddScriptedSpell(VenomLine, new Spell(s, 1));
                    made++;
                }
        }
        for (int a = 0; a < VenomKinds.Length; a++)
            for (int b = -1; b < VenomKinds.Length; b++)
            {
                if (b != -1 && b <= a)
                    continue;
                for (int g = 0; g < 5; g++)
                    for (int l = 0; l < 3; l++)
                    {
                        int id = VenomId(a, b, g, l);
                        if (SkillBase.GetSpellByID(id) != null)
                            continue;
                        SkillBase.AddScriptedSpell(VenomLine, new Spell(new DbSpell
                        {
                            SpellID = id, Name = "Blended Poison", Type = "CommissionVenom", Target = "Enemy", Range = 0,
                            ClientEffect = VenomKinds[a].Icon, Icon = VenomKinds[a].Icon,
                            Description = VenomWhat(VenomKinds[a], g, l) + (b >= 0 ? "; " + VenomWhat(VenomKinds[b], g, l) : "") + ".",
                        }, 1));
                        made++;
                    }
            }
        return made;
    }

    static void VenomPlan(GamePlayer p, GameNPC npc, Plan plan)
    {
        plan.Head = "A Poison of Your Own";
        plan.Intro = "Pick up to two things it should do to whoever your blade cuts, how strong and how long, and how many cuts a coat lasts. The stronger and longer the blend, the more Envenom it takes to use it.";
        var fx = new Field { id = "fx", label = "Its effects (two at most)", kind = "many", max = MaxVenomEffects };
        var grade = new Field { id = "grade", label = "Its strength", kind = "one", refresh = true };
        var len = new Field { id = "len", label = "How long it lasts", kind = "one", refresh = true };
        var charges = new Field { id = "charges", label = "Charges (hits a coat lasts)", kind = "num", min = 1, max = MaxVenomCharges };
        for (int g = 0; g < 5; g++)
            grade.opts.Add(Opt(g.ToString(), Grades[g], $"Envenom {VenomLevel(g, 0, 1)}+"));
        for (int l = 0; l < 3; l++)
            len.opts.Add(Opt(l.ToString(), VenomLengths[l], l == 0 ? "" : $"+{l * 3} Envenom"));
        int gsel = int.TryParse(plan.Sel.GetValueOrDefault("grade"), out int gs) ? Math.Clamp(gs, 0, 4) : 0;
        int lsel = int.TryParse(plan.Sel.GetValueOrDefault("len"), out int ls) ? Math.Clamp(ls, 0, 2) : 0;
        foreach (var k in VenomKinds)
            fx.opts.Add(Opt(k.Key, k.Name, VenomWhat(k, gsel, lsel)));
        plan.Fields.AddRange([fx, grade, len, charges]);
        var chosen = Many(fx, plan.Sel);
        int gr = int.Parse(Pick(grade, plan.Sel, "0"));
        int ln = int.Parse(Pick(len, plan.Sel, "0"));
        int ch = Number(charges, plan.Sel, 1);
        int envenom = p.GetModifiedSpecLevel(Specs.Envenom);
        if (chosen.Count == 0)
        {
            plan.Lines.Add(envenom > 0 ? $"Your Envenom is {envenom}." : "You've no Envenom - you couldn't coat a blade with it yourself.");
            plan.Why = "Choose what it should do.";
            return;
        }
        var kinds = chosen.Select(k => Array.FindIndex(VenomKinds, v => v.Key == k)).Where(i => i >= 0).OrderBy(i => i).ToList();
        int need = VenomLevel(gr, ln, kinds.Count);
        plan.Price = VenomPrice(p.Level, kinds.Count, gr, ln, ch, ServerProperties.Properties.MONEY_DROP);
        plan.Lines.Add($"{Grades[gr]}, {VenomLengths[ln].ToLower()}, {ch} charge{(ch > 1 ? "s" : "")}: " + string.Join("; ", kinds.Select(i => VenomWhat(VenomKinds[i], gr, ln))) + ".");
        plan.Lines.Add($"Needs Envenom {need} and level {need} to apply (your Envenom: {envenom}).");
        if (envenom < need || p.Level < need)
            plan.Warn = envenom < 1 ? "You've no Envenom: you couldn't apply this yourself." : $"You couldn't apply this yet - it needs Envenom {need}.";
        plan.Ok = true;
        plan.Button = "Brew the poison";
        plan.Execute = () =>
        {
            var basis = GameServer.Database.FindObjectByKey<DbItemTemplate>("greater_lethal_poison");
            var a = VenomKinds[kinds[0]];
            string name = kinds.Count == 1 ? $"{Grades[gr]} {a.Adj} Venom" : $"{Grades[gr]} {a.Adj} and {VenomKinds[kinds[1]].Adj} Venom";
            int id = VenomId(kinds[0], kinds.Count > 1 ? kinds[1] : -1, gr, ln);
            var t = new DbItemUnique
            {
                Name = name, Model = basis?.Model ?? 2538, Object_Type = (int) eObjectType.Poison, Item_Type = basis?.Item_Type ?? 40,
                Level = need, PoisonSpellID = id, PoisonCharges = ch, PoisonMaxCharges = ch, Charges = 1, MaxCharges = 1,
                Price = 1, Weight = 1, Quality = 100, Condition = 50_000, MaxCondition = 50_000, Durability = 50_000, MaxDurability = 50_000,
                PackSize = 1, MaxCount = 1, IsDropable = true, IsPickable = true, IsTradable = true,
                Description = $"Blended by {npc.Name} (Envenom {need}): " + string.Join("; ", kinds.Select(i => VenomWhat(VenomKinds[i], gr, ln))) + $". {ch} charge{(ch > 1 ? "s" : "")} a coat.",
                AllowAdd = true,
            };
            GameServer.Database.AddObject(t);
            return Give(p, t, 1) ? $"{npc.Name} corks a vial and hands you {name}." : null;
        };
    }

    // ---------------------------------------------------------------- talking to the client

    static object FormJson(GameNPC npc, string key, Plan plan) => new Dictionary<string, object>
    {
        ["oid"] = npc.ObjectID, ["key"] = key, ["name"] = npc.Name ?? "", ["guild"] = npc.GuildName ?? "", ["head"] = plan.Head,
        ["intro"] = plan.Intro, ["fields"] = plan.Fields, ["sel"] = EncodeSel(plan.Sel), ["quote"] = QuoteJson(plan),
    };

    static Dictionary<string, object> QuoteJson(Plan plan) => new()
    {
        ["ok"] = plan.Ok, ["price"] = plan.Price > 0 ? Money.GetString(plan.Price) : "", ["lines"] = plan.Lines, ["why"] = plan.Why,
        ["warn"] = plan.Warn, ["button"] = plan.Button,
    };

    static GameNPC Crafter(GamePlayer p, string oid, string key)
    {
        if (!int.TryParse(oid, out int id) || p.CurrentRegion == null)
            return null;
        if (p.CurrentRegion.GetObject((ushort) id) is not GameNPC npc || !npc.IsAlive || !p.IsWithinRadius(npc, 700))
            return null;
        return ServicesOf(npc).Any(s => s.Key == key) ? npc : null;
    }

    public static void Command(GamePlayer p, string[] args)
    {
        if (p == null || args.Length < 4)
            return;
        string verb = args[1].ToLowerInvariant(), key = args[3];
        GameNPC npc = Crafter(p, args[2], key);
        if (npc == null)
        {
            p.Out.SendMessage("There's no crafter here to take that order.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return;
        }
        var sel = ParseSel(args.Length > 4 ? string.Join(" ", args.Skip(4)) : "");
        try
        {
            lock (p.Inventory.Lock)
            {
                Plan plan = Make(p, npc, key, sel);
                switch (verb)
                {
                    case "open":
                        NewClient.Send(p, "#CRAFT|form|" + JsonSerializer.Serialize(FormJson(npc, key, plan)));
                        return;
                    case "quote":
                        NewClient.Send(p, "#CRAFT|quote|" + JsonSerializer.Serialize(QuoteJson(plan)));
                        return;
                    case "order":
                        Order(p, npc, key, plan);
                        return;
                }
            }
        }
        catch (Exception ex)
        {
            log.Error($"Commissions: {p.Name} {string.Join(" ", args)}", ex);
        }
    }

    static void Order(GamePlayer p, GameNPC npc, string key, Plan plan)
    {
        void Done(bool ok, string head, string text) => NewClient.Send(p, "#CRAFT|done|" + JsonSerializer.Serialize(new Dictionary<string, object>
        {
            ["oid"] = npc.ObjectID, ["key"] = key, ["ok"] = ok, ["head"] = head, ["text"] = text, ["name"] = npc.Name ?? "", ["guild"] = npc.GuildName ?? "",
        }));
        if (!plan.Ok || plan.Execute == null)
        {
            Done(false, "Not Done", plan.Why != "" ? plan.Why : "That can't be done.");
            return;
        }
        if (key is Weapon or Armour or Tailor or Ranged or Brew or Wares or Venom && !Room(p))
        {
            Done(false, "Not Done", "Your backpack is full.");
            return;
        }
        if (plan.Price > 0 && !p.RemoveMoney(plan.Price))
        {
            Done(false, "Not Done", "You haven't the coin for that.");
            return;
        }
        string said = plan.Execute();
        if (said == null)
        {
            if (plan.Price > 0)
                p.AddMoney(plan.Price);
            Done(false, "Not Done", "It couldn't be done - you've your money back.");
            return;
        }
        bool lost = said.StartsWith('!');
        if (lost)
            said = said[1..];
        p.Out.SendMessage($"{said} ({Money.GetString(plan.Price)})", eChatType.CT_Merchant, eChatLoc.CL_SystemWindow);
        Done(!lost, lost ? "Destroyed" : "Done", said + (plan.Price > 0 ? $" You paid {Money.GetString(plan.Price)}." : ""));
    }
}

[CmdAttribute("&commission", ePrivLevel.Player, "An order with a crafter in town (the parchment page sends it)",
    "/commission open|quote|order <npc> <service> [choices]")]
public class CommissionCommandHandler : AbstractCommandHandler, ICommandHandler
{
    public void OnCommand(GameClient client, string[] args) => Commissions.Command(client?.Player, args);
}
