using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Numerics;
using DOL.Database;
using DOL.Events;
using DOL.GS.Commands;
using DOL.GS.PacketHandler;
using DOL.GS.Spells;

namespace DOL.GS;

/// <summary>
/// Realm phenomena (owner 2026-11-30: "Unique realm phenomena ... Some with interesting effects, like a chance that the
/// faeries will swirl around the player or bot and buff them with a random buff. One of the Norse gods calling down
/// lightning in Midgard and randomly buffing a player or bot. An Angel appearing in Albion, doing the same thing. Not
/// frequent, so it's a pleasant surprise when it happens"; "it can tie in to our calendar/days/weather"). Agreed:
///   - Each belongs to a realm (or the whole world) and to a moment: the hour (dawn, day, dusk, night), the weather, the
///     moon, the season, sometimes a place. When the moment is right it comes now and then - about once an hour or two
///     of play across a realm's wonders, never twice within a few minutes for the same person or place.
///   - A realm's own happen in its home lands and in its own frontier, and only for its own people ("only Hibs would have
///     the chance in the Hibernian frontier"); the world's (eclipses, blood moons, falling stars) for anyone outdoors.
///   - Everyone of that realm nearby sees it ("#PHEN|..." - the client's phenomena.gd draws it), and it counts for the
///     Wonders achievements; those close by - players and bots - get its blessing, one that fits it ("Thor would buff in
///     a way that makes sense for his lore"; the faeries are tricksters: any buff at all). A bot nearby says something.
///   - Some leave something to find (owner: "Finding a star fragment in Breath of the Wild was awesome"): the wisps lead
///     to a cache, a rainbow ends at a pot of gold, a falling star lands as a Star Fragment.
///   - Three are on the calendar ahead of time, the same here and in the client (world_clock.gd): the northern lights
///     (Midgard's winter nights), eclipses of the sun (some new moons, at midday) and blood moons (some full moons, when
///     the dead are stronger).
/// </summary>
public static class RealmPhenomena
{
    public const int TickMs = 30_000;
    public const int WitnessRange = 4000;                 // who sees it (same region)
    public const int BlessRange = 1500;                   // who is blessed
    public const int BlessSeconds = 900;
    public const double PersonCooldownMin = 15;           // after one, none for this long for the same person
    public const double AreaCooldownMin = 8;              // nor within AreaRange of where one was
    public const int AreaRange = 5000;
    private static readonly Random Rng = new();

    // ---------------------------------------------------------------- the moment

    /// <summary>Where someone stands and what the world is like there now.</summary>
    public sealed class Ctx
    {
        public GamePlayer P;
        public Zone Zone;
        public int ZoneRealm;                             // 1 Albion, 2 Midgard, 3 Hibernia, 4 elsewhere (WeatherModel)
        public WeatherModel.Weather W;
        public WorldCalendar.Date D;
        public double Unix, Rise, Set, Phase;

        public double Hour => D.Hour;
        public bool Day => Hour >= Rise + 0.5 && Hour < Set - 0.5;
        public bool Night => Hour < Rise - 0.75 || Hour >= Set + 0.75;
        public bool Dawn => Hour >= Rise - 0.75 && Hour < Rise + 2.5;
        public bool Dusk => Hour >= Set - 1.0 && Hour < Set + 1.0;
        public bool FullMoon => Math.Abs(Phase - 0.5) < 0.06;
        public WeatherModel.Kind Kind => W.Kind;
        public bool Stormy => Kind is WeatherModel.Kind.Thunder or WeatherModel.Kind.Gale or WeatherModel.Kind.SevereStorm
            or WeatherModel.Kind.StormGale or WeatherModel.Kind.Blizzard || W.Severe;
        public bool Wet => WeatherModel.IsWet(Kind) || WeatherModel.IsSnowy(Kind);
        public bool ClearSky => Kind is WeatherModel.Kind.Clear or WeatherModel.Kind.Fair;
    }

    public static Ctx ContextOf(GamePlayer p)
    {
        if (p?.CurrentZone == null || p.CurrentZone.IsDungeon || p.CurrentRegion == null || p.CurrentRegion.IsHousing ||
            p.CurrentRegion.IsInstance)
            return null;
        WeatherModel.Weather? w = WeatherModel.Here(p);
        if (w == null)
            return null;
        double unix = WorldCalendar.UnixNow;
        WorldCalendar.Date d = WorldCalendar.DateOf(unix);
        (double rise, double set) = WorldCalendar.Daylight(WorldCalendar.Latitude(p.CurrentZone.ID), d.Doy + d.Hour / 24.0);
        return new Ctx
        {
            P = p, Zone = p.CurrentZone, ZoneRealm = WeatherModel.WeatherRegion(p.CurrentZone.ID), W = w.Value, D = d, Unix = unix,
            Rise = rise, Set = set, Phase = WorldCalendar.MoonPhase(unix),
        };
    }

    // ---------------------------------------------------------------- the calendar's (world_clock.gd has the same)

    /// <summary>The night a moment belongs to: from one noon to the next (the day whose evening it is).</summary>
    public static long NightNo(double unix) => (long)Math.Floor(WorldCalendar.GameS(unix) / 86400.0 - 0.5);

    public static bool FullNight(long night) =>
        Math.Abs(WorldCalendar.MoonPhase(WorldCalendar.UnixAt(night + 1, 0.0)) - 0.5) <= 0.5 / WorldCalendar.Synodic;

    public static bool NewMoonDay(long day)
    {
        double ph = WorldCalendar.MoonPhase(WorldCalendar.UnixAt(day, 12.0));
        return Math.Min(ph, 1.0 - ph) <= 0.5 / WorldCalendar.Synodic;
    }

    public static bool BloodMoon(long night) => FullNight(night) && WeatherModel.U01(night, 901, 7) < 0.25;

    public static bool EclipseDay(long day) => NewMoonDay(day) && WeatherModel.U01(day, 902, 7) < 0.3;

    private static readonly int[] MonthDays = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    public static readonly double[] AuroraChance = [0.45, 0.4, 0.3, 0.15, 0, 0, 0, 0.05, 0.2, 0.3, 0.4, 0.45];

    /// <summary>The northern lights' strength on a night (0 none; 0.55 to 1): Midgard's winter nights, some of them.</summary>
    public static double Aurora(long night)
    {
        int doy = (int)(((night % 365) + 365) % 365);
        int m = 0, dd = doy;
        while (dd >= MonthDays[m])
        {
            dd -= MonthDays[m];
            m++;
        }
        return WeatherModel.U01(night, 903, 7) < AuroraChance[m] ? 0.55 + 0.45 * WeatherModel.U01(night, 904, 7) : 0;
    }

    /// <summary>How much of the sun the moon covers now (0 .. 1 at midday of an eclipse day).</summary>
    public static double Eclipse(double unix)
    {
        WorldCalendar.Date d = WorldCalendar.DateOf(unix);
        if (!EclipseDay(d.DayNo))
            return 0;
        return Math.Clamp(1.0 - Math.Abs(d.Hour - 12.0) / 1.1, 0, 1);
    }

    /// <summary>The meteor showers (world_clock.gd SHOWERS): doy of the peak, strength, days either side.</summary>
    private static readonly (int Peak, double Strength, double Width)[] Showers =
        [(2, 0.8, 0.7), (111, 0.3, 1.2), (125, 0.2, 2.5), (223, 1.0, 2.5), (293, 0.35, 2.0), (320, 0.25, 1.2), (347, 1.1, 1.6)];

    public static double ShowerAt(double doyF)
    {
        double best = 0;
        foreach (var s in Showers)
        {
            double dd = ((doyF - s.Peak + 182.5) % 365 + 365) % 365 - 182.5;
            best = Math.Max(best, s.Strength * Math.Exp(-Math.Pow(dd / s.Width, 2)));
        }
        return best;
    }

    // ---------------------------------------------------------------- what they are

    public sealed class Def
    {
        public string Id, Name;
        public int Realm;                                 // 1 Albion, 2 Midgard, 3 Hibernia, 0 the world
        public Func<Ctx, double> MeanMin;                 // how many minutes of the right moment, on average (<= 0: not now)
        public Action<Ctx> Run;
        public string[] BotLines = [];
    }

    public static readonly List<Def> All = [];
    private static readonly Dictionary<string, Def> ById = new(StringComparer.OrdinalIgnoreCase);

    private static void Add(string id, string name, int realm, Func<Ctx, double> mean, Action<Ctx> run, params string[] lines)
    {
        var d = new Def { Id = id, Name = name, Realm = realm, MeanMin = mean, Run = run, BotLines = lines };
        All.Add(d);
        ById[id] = d;
    }

    // Albion's lakes (the Lady), the plain of the ghost knights
    public static readonly int[] LadyZones = [7, 9];
    public const int KnightsZone = 1;

    static RealmPhenomena()
    {
        // ---- Albion
        Add("angel", "the Angel", 1, c => c.Day && !c.Stormy && !c.Wet ? 150 : 0, Angel,
            "Did you see that? Light, from the clouds - and wings!", "An angel. Here. I'll not doubt the priests again.",
            "I feel... lighter. Blessed, even.");
        Add("lady", "the Lady of the Lake", 1, c => LadyZones.Contains(c.Zone.ID) && !c.Stormy && (c.Dawn || c.Kind == WeatherModel.Kind.Mist) ? 30 : 0, Lady,
            "The Lady of the Lake... my grandmother swore she was real.", "Look at the water - she's rising from the mist!");
        Add("wisps", "the will-o'-the-wisps", 1, c => c.Night && c.Kind is WeatherModel.Kind.Mist or WeatherModel.Kind.Drizzle ? 15 : 0, Wisps,
            "Wisps. Don't follow them, they say. ...Shall we follow them?", "Pale lights in the mist. They want us to come.");
        Add("knights", "the ghost knights", 1, c => c.Zone.ID == KnightsZone && c.Night && c.FullMoon && !c.Stormy ? 10 : 0, Knights,
            "Knights of old Sarum, riding still. Stand aside!", "Did you hear hooves? There's no one there - there's NO ONE there.");
        // ---- Midgard
        Add("thor", "Thor's lightning", 2, c => c.Kind == WeatherModel.Kind.Thunder || (c.W.CellThunder && c.W.Cell > 0.3) ? 8 : 0, Thor,
            "THOR! Did you see that? Right beside us!", "The Thunderer is with us today. Feel it in your arms!", "Ha! Mjolnir's kiss - my ears are ringing.");
        Add("ravens", "Odin's ravens", 2, c => c.Day && !c.Stormy ? 150 : 0, Ravens,
            "Huginn and Muninn. The Allfather is watching.", "Two ravens... they looked right at me.");
        Add("valkyries", "the Valkyries", 2, c => c.Dusk && !c.Stormy && !c.Wet ? 25 : 0, Valkyries,
            "Valkyries! Riding for Valhalla!", "Not yet, shield-maidens. Not yet.", "They ride to choose the fallen. Fight well tonight.");
        // ---- Hibernia
        Add("faeries", "the faeries", 3, c => c.Night && !c.Stormy ? 120 : 0, Faeries,
            "Faeries! Hold on to your purse.", "They're laughing at us. I'm sure of it.", "Did they just... bless you? Or curse you?");
        Add("ring", "a faerie ring", 3, c => c.Night && c.FullMoon && !c.Stormy ? 10 : 0, Ring,
            "A faerie ring, under the full moon. Step in if you dare.", "Mushrooms in a circle - glowing. Mind your feet.");
        Add("banshee", "the Banshee", 3, c => c.Night && c.Kind is WeatherModel.Kind.Mist or WeatherModel.Kind.Drizzle
            or WeatherModel.Kind.Rain or WeatherModel.Kind.Overcast ? 30 : 0, Banshee,
            "The banshee... someone's doom is near. Not ours, I hope.", "Cover your ears!");
        Add("gold", "a rainbow's end", 3, c => c.Day && WeatherModel.IsWet(c.W.Prev) && !WeatherModel.IsWet(c.Kind) && c.Kind != WeatherModel.Kind.Mist ? 25 : 0, Gold,
            "The end of the rainbow! You know what that means.", "Gold! There's always gold at the end of one.");
        // ---- the world
        Add("star", "a falling star", 0, c => c.Night && c.ClearSky ? Math.Clamp(20 / (ShowerAt(c.D.Doy + c.Hour / 24.0) + 0.05), 20, 400) : 0, Star,
            "A falling star - it came down just over there!", "Make a wish! ...then let's go find it.");
        // the calendar's three (not by chance: Scheduled)
        Add("aurora", "the northern lights", 2, _ => 0, null, "The Bifrost burns tonight.", "Look up. The gods' bridge, bright as day.");
        Add("eclipse", "an eclipse of the sun", 0, _ => 0, null, "The sun... it's being eaten!", "Darkness at midday. Stay close.");
        Add("bloodmoon", "a blood moon", 0, _ => 0, null, "A blood moon. The dead will be restless.", "Red moon. Keep your blades out.");
    }

    // ---------------------------------------------------------------- the blessings

    private enum B { Str, Con, Dex, Acu, Af, StrCon, DexQui, Haste, HpRegen, PowRegen, EndRegen, Dmg, Speed, BodyRes, SpiritRes, EnergyRes }

    private static readonly Dictionary<B, (eSpellType Type, int Icon)> Kinds = new()
    {
        [B.Str] = (eSpellType.StrengthBuff, 1451), [B.Con] = (eSpellType.ConstitutionBuff, 1481), [B.Dex] = (eSpellType.DexterityBuff, 831),
        [B.Acu] = (eSpellType.AcuityBuff, 1535), [B.Af] = (eSpellType.BaseArmorFactorBuff, 1461),
        [B.StrCon] = (eSpellType.StrengthConstitutionBuff, 10041), [B.DexQui] = (eSpellType.DexterityQuicknessBuff, 10191),
        [B.Haste] = (eSpellType.CombatSpeedBuff, 861), [B.HpRegen] = (eSpellType.HealthRegenBuff, 1111),
        [B.PowRegen] = (eSpellType.PowerRegenBuff, 8082), [B.EndRegen] = (eSpellType.EnduranceRegenBuff, 1081),
        [B.Dmg] = (eSpellType.DamageAdd, 3511), [B.Speed] = (eSpellType.SpeedEnhancement, 895),
        [B.BodyRes] = (eSpellType.BodyResistBuff, 1547), [B.SpiritRes] = (eSpellType.SpiritResistBuff, 1541),
        [B.EnergyRes] = (eSpellType.EnergyResistBuff, 1544),
    };

    private static SpellLine _line;
    private static SpellLine Line => _line ??= new SpellLine("RealmPhenomena", "Wonders", "unknown", true);
    private static readonly ConcurrentDictionary<(int, int), Spell> Spells = new();

    /// <summary>One blessing's spell at a level: its strength grows with the level (a level-50 stat blessing is about a
    /// middling buff), its own effect group so it stacks with a class's buffs.</summary>
    private static Spell SpellFor(int id, string name, B kind, int level, int seconds, int damageType = 0)
    {
        level = Math.Clamp(level, 1, 50);
        return Spells.GetOrAdd((id, level), _ =>
        {
            (eSpellType type, int icon) = Kinds[kind];
            double v = kind switch
            {
                B.Str or B.Con or B.Dex or B.Acu or B.Af or B.StrCon or B.DexQui => Math.Round(4 + level * 0.6),
                B.Haste => 5 + level / 10,
                B.HpRegen => 2 + level / 12,
                B.PowRegen or B.EndRegen => 1 + level / 20,
                B.Speed => 125,
                B.BodyRes or B.SpiritRes or B.EnergyRes => 5 + level / 10,
                _ => 0,
            };
            var s = new DbSpell
            {
                SpellID = id, Name = name, Type = type.ToString(), Value = v, Duration = seconds, Icon = icon, ClientEffect = icon,
                Target = eSpellTarget.SELF.ToString(), Range = 0, CastTime = 0, Concentration = 0, EffectGroup = id,
                Damage = kind == B.Dmg ? Math.Round(0.5 + level * 0.04, 1) : 0, DamageType = damageType,
                Description = name + ": a wonder's blessing.",
            };
            s.AllowAdd = false;
            return new Spell(s, 1);
        });
    }

    private static void Cast(GameLiving who, Spell spell)
    {
        try
        {
            ScriptMgr.CreateSpellHandler(who, spell, Line)?.StartSpell(who);
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(RealmPhenomena)).Warn("phenomenon blessing: " + ex.Message);
        }
    }

    /// <summary>Its blessing on everyone of the realm close to a spot (players, their companions, bots); its name in their
    /// chat.</summary>
    private static List<GameLiving> Bless(Ctx c, Vector3 at, int realm, string title, params (int Id, string Name, B Kind, int DamageType)[] parts)
    {
        var who = Near(c.P, at, BlessRange, realm);
        foreach (GameLiving l in who)
        {
            foreach (var part in parts)
                Cast(l, SpellFor(part.Id, part.Name, part.Kind, l.Level, BlessSeconds, part.DamageType));
            if (l is GamePlayer gp)
                gp.Out.SendMessage($"{title} ({string.Join(", ", parts.Select(x => x.Name))}, 15 minutes).", eChatType.CT_Spell, eChatLoc.CL_SystemWindow);
        }
        return who;
    }

    private static List<GameLiving> Near(GamePlayer p, Vector3 at, int range, int realm)
    {
        var list = new List<GameLiving>();
        if (p?.CurrentRegion == null)
            return list;
        foreach (GamePlayer o in p.GetPlayersInRadius((ushort)Math.Min(ushort.MaxValue, range + Dist(p, at))))
            if (o.IsAlive && Dist(o, at) <= range && (realm == 0 || (int)o.Realm == realm || o == ForcedFor))
                list.Add(o);
        foreach (GameNPC n in p.GetNPCsInRadius((ushort)Math.Min(ushort.MaxValue, range + Dist(p, at))))
            if (n is GameBot b && b.IsAlive && Dist(b, at) <= range && (realm == 0 || (int)b.Realm == realm))
                list.Add(b);
        return list;
    }

    private static int Dist(GameObject o, Vector3 at) => (int)Math.Sqrt((o.X - at.X) * (double)(o.X - at.X) + (o.Y - at.Y) * (double)(o.Y - at.Y));

    // ---------------------------------------------------------------- seeing it

    /// <summary>Everyone of the realm who can see a spot: drawn ("#PHEN|id|x|y|z|extra..."), counted (Wonders), told.</summary>
    private static void Show(Ctx c, Def d, Vector3 at, string extra, string told)
    {
        foreach (GamePlayer o in c.P.GetPlayersInRadius((ushort)WitnessRange))
        {
            if (d.Realm != 0 && (int)o.Realm != d.Realm && o != ForcedFor)
                continue;
            NewClient.Send(o, $"#PHEN|{d.Id}|{(int)at.X}|{(int)at.Y}|{(int)at.Z}|{extra}");
            Achievements.Mark(o, "wonder", d.Id);
            if (!string.IsNullOrEmpty(told))
                o.Out.SendMessage(told, eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            Last[o] = c.Unix;
        }
        lock (Areas)
            Areas.Add((c.P.CurrentRegionID, (int)at.X, (int)at.Y, c.Unix));
        BotSays(c.P, at, d);
        DOL.Logging.LoggerManager.Create(typeof(RealmPhenomena)).Info($"PHENOMENON {d.Id} for {c.P.Name} zone={c.Zone.ID} at {(int)at.X},{(int)at.Y}");
    }

    private static void BotSays(GamePlayer p, Vector3 at, Def d)
    {
        if (d.BotLines.Length == 0)
            return;
        GameBot speaker = p.GetNPCsInRadius(2500).OfType<GameBot>()
            .Where(b => b.IsAlive && !b.InCombat && (d.Realm == 0 || (int)b.Realm == d.Realm))
            .OrderBy(_ => Rng.Next()).FirstOrDefault();
        if (speaker == null)
            return;
        string line = d.BotLines[Rng.Next(d.BotLines.Length)];
        _ = new ECSGameTimer(speaker, _ =>
        {
            if (speaker.IsAlive && !speaker.InCombat)
                speaker.Say(line);
            return 0;
        }, 3000 + Rng.Next(3000));
    }

    /// <summary>A spot on the ground some way off (the navigation mesh), else beside them.</summary>
    private static Vector3 SpotNear(GamePlayer p, double minM, double maxM)
    {
        for (int i = 0; i < 4; i++)
        {
            double a = Rng.NextDouble() * Math.PI * 2;
            double r = (minM + Rng.NextDouble() * (maxM - minM)) * 40.0;      // (metres to units)
            var want = new Vector3((float)(p.X + Math.Cos(a) * r), (float)(p.Y + Math.Sin(a) * r), p.Z);
            Vector3? g = WorldFeatureSpots.Ground(p.CurrentZone, want, 300);
            if (g != null && Math.Abs(g.Value.Z - p.Z) < 600)
                return g.Value;
        }
        double b = Rng.NextDouble() * Math.PI * 2;
        double rr = minM * 40.0;
        return new Vector3((float)(p.X + Math.Cos(b) * rr), (float)(p.Y + Math.Sin(b) * rr), p.Z);
    }

    private static Vector3 Here(GameObject o) => new(o.X, o.Y, o.Z);

    private static void Later(GameObject owner, int ms, Action a) =>
        _ = new ECSGameTimer(owner, _ =>
        {
            try
            {
                a();
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(RealmPhenomena)).Warn("phenomenon: " + ex.Message);
            }
            return 0;
        }, ms);

    // ---------------------------------------------------------------- Albion

    private static void Angel(Ctx c)
    {
        Vector3 at = SpotNear(c.P, 8, 14);
        Show(c, ById["angel"], at, "", "A column of light breaks through the clouds, and something with great white wings descends...");
        Later(c.P, 5000, () => Bless(c, at, 1, "The Angel's blessing settles over you",
            (96910, "Angel's Ward", B.Af, 0), (96911, "Angel's Mercy", B.HpRegen, 0)));
    }

    private static void Lady(Ctx c)
    {
        Vector3 at = SpotNear(c.P, 10, 16);
        GameNPC lady = Spirit("the Lady of the Lake", 7, null, at, c.P, 26_000);
        Show(c, ById["lady"], at, lady?.ObjectID.ToString() ?? "0", "Mist gathers... and a pale lady rises from it, a sword of light held high.");
        if (lady != null)
            Later(lady, 3000, () => NpcSpeech.Say(lady, Pick("Take my gift, child of Albion. Use it well.",
                "The blade is not yours to keep - but its edge, for a while, is.", "Albion endures. Go with my blessing.")));
        Later(c.P, 6000, () => Bless(c, at, 1, "The Lady of the Lake's gift shines on your weapon",
            (96912, "Gift of the Lake", B.Dmg, (int)eDamageType.Spirit), (96913, "Waters of Avalon", B.PowRegen, 0)));
    }

    private static void Wisps(Ctx c)
    {
        Vector3 cache = SpotNear(c.P, 30, 45);
        PhenomenonFind f = PhenomenonFind.Make("cache", "a wisp-lit cache", 602, cache, c.P, 6 * 60);
        Vector3 from = Here(c.P);
        Show(c, ById["wisps"], from, $"{(int)cache.X}|{(int)cache.Y}|{(int)cache.Z}|{f?.ObjectID ?? 0}",
            "Pale lights bob in the mist nearby... drifting away, and waiting for you to follow.");
    }

    private static void Knights(Ctx c)
    {
        double a = Rng.NextDouble() * Math.PI * 2;
        var dir = new Vector2((float)Math.Cos(a), (float)Math.Sin(a));
        var side = new Vector2(-dir.Y, dir.X);
        var start = new Vector3(c.P.X - dir.X * 1600 + side.X * 500, c.P.Y - dir.Y * 1600 + side.Y * 500, c.P.Z);
        var end = new Vector3(c.P.X + dir.X * 2400 + side.X * 500, c.P.Y + dir.Y * 2400 + side.Y * 500, c.P.Z);
        ushort heading = (ushort)((Math.Atan2(-dir.X, dir.Y) * 4096 / (Math.PI * 2) + 4096) % 4096);
        var knights = new List<GameNPC>();
        for (int i = 0; i < 5; i++)
        {
            var off = new Vector3(side.X * (i - 2) * 140 - dir.X * Math.Abs(i - 2) * 120, side.Y * (i - 2) * 140 - dir.Y * Math.Abs(i - 2) * 120, 0);
            GameNPC k = Spirit(i == 2 ? "Sir Bedivere's shade" : "ghostly knight", 28, "317951e1-f643-48f1-a1fd-774ac0f9b8e4", start + off, c.P, 30_000, heading);
            if (k == null)
                continue;
            knights.Add(k);
            Vector3 to = end + off;
            Later(k, 1500, () => k.WalkTo(to, 420));
        }
        Show(c, ById["knights"], Here(c.P), "", "The ground trembles with hooves you cannot see - and pale knights charge out of the moonlight!");
        if (knights.Count > 0)
            Later(knights[0], 2500, () => NpcSpeech.Say(knights[0], Pick("For Albion! For the King!", "Ride on, brothers! The Saxons come!",
                "Hold the line... hold...")));
        Later(c.P, 9000, () => Bless(c, Here(c.P), 1, "The valour of the fallen stirs in you",
            (96914, "Valour of the Fallen", B.StrCon, 0)));
    }

    // ---------------------------------------------------------------- Midgard

    private static void Thor(Ctx c)
    {
        double a = Rng.NextDouble() * Math.PI * 2;
        var at = new Vector3((float)(c.P.X + Math.Cos(a) * 300), (float)(c.P.Y + Math.Sin(a) * 300), c.P.Z);
        Show(c, ById["thor"], at, "", "A bolt of lightning strikes the ground right beside you - and you feel Thor's strength course through you!");
        Bless(c, at, 2, "Thor's might fills you",
            (96915, "Thor's Might", B.Str, 0), (96916, "Thor's Hammer", B.Dmg, (int)eDamageType.Energy));
    }

    private static void Ravens(Ctx c)
    {
        Show(c, ById["ravens"], Here(c.P), "", "Two great ravens circle down and land beside you, black eyes bright...");
        Later(c.P, 6000, () =>
        {
            GameNPC named = c.P.CurrentZone?.GetNPCsOfZone(eRealm.None)
                .Where(n => n != null && n.IsAlive && LootUses.IsNamed(n) && n is not GameBot && (n.Flags & GameNPC.eFlags.PEACE) == 0 &&
                            n.IsWithinRadius(c.P, 12000))
                .OrderBy(n => n.GetDistanceTo(c.P)).FirstOrDefault();
            string said = named != null
                ? $"Huginn croaks in your ear: \"{named.Name}... to the {Compass(c.P, named)}.\" Muninn adds: \"Remember.\""
                : Pick("Huginn croaks: \"Thought before the blade.\" Muninn: \"Remember the fallen.\"",
                    "Huginn croaks: \"The Allfather sees.\" Muninn: \"And remembers.\"");
            c.P.Out.SendMessage(said, eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            Bless(c, Here(c.P), 2, "Odin's insight sharpens your thoughts",
                (96917, "Odin's Insight", B.Acu, 0), (96918, "Raven's Eye", B.Dex, 0));
        });
    }

    private static void Valkyries(Ctx c)
    {
        Show(c, ById["valkyries"], Here(c.P), "", "Three shining riders sweep across the evening sky - the Valkyries ride to Valhalla!");
        Later(c.P, 7000, () => Bless(c, Here(c.P), 2, "The Valkyries have marked you as worthy",
            (96919, "Chosen of Valhalla", B.Con, 0), (96920, "Valkyrie's Grace", B.HpRegen, 0)));
    }

    // ---------------------------------------------------------------- Hibernia

    private static readonly (string Name, B Kind, string Feel)[] Tricks =
    [
        ("Faerie Strength", B.Str, "strangely strong"), ("Faerie Hardiness", B.Con, "oddly sturdy"), ("Faerie Nimbleness", B.Dex, "light-fingered"),
        ("Faerie Wit", B.Acu, "oddly clever"), ("Faerie Bark", B.Af, "thick-skinned"), ("Faerie Haste", B.Haste, "jittery and quick"),
        ("Faerie Bloom", B.HpRegen, "warm all over"), ("Faerie Spark", B.PowRegen, "full of ideas"), ("Faerie Breath", B.EndRegen, "you could run all night"),
        ("Faerie Feet", B.Speed, "you could dance"), ("Faerie Sting", B.Dmg, "a little prickly"), ("Faerie Glamour", B.SpiritRes, "slightly see-through"),
    ];

    private static void Faeries(Ctx c)
    {
        Show(c, ById["faeries"], Here(c.P), c.P.ObjectID.ToString(), "Tiny lights swirl around you, giggling...");
        Later(c.P, 4500, () =>
        {
            foreach (GameLiving l in Near(c.P, Here(c.P), 600, 3))
            {
                var t = Tricks[Rng.Next(Tricks.Length)];
                Cast(l, SpellFor(96930 + Array.IndexOf(Tricks, t), t.Name, t.Kind, l.Level, BlessSeconds, t.Kind == B.Dmg ? (int)eDamageType.Body : 0));
                if (l is GamePlayer gp)
                    gp.Out.SendMessage($"The faeries dart away, laughing. You feel... {t.Feel}. ({t.Name}, 15 minutes)", eChatType.CT_Spell, eChatLoc.CL_SystemWindow);
            }
        });
    }

    private static void Ring(Ctx c)
    {
        Vector3 at = SpotNear(c.P, 8, 12);
        const int lifeS = 300;
        Show(c, ById["ring"], at, lifeS.ToString(), "Under the full moon, a ring of glowing mushrooms has sprung up nearby...");
        var blessed = new HashSet<GameLiving>();
        int left = lifeS / 2;
        GamePlayer p = c.P;
        _ = new ECSGameTimer(p, _ =>
        {
            if (--left <= 0 || p.ObjectState != GameObject.eObjectState.Active)
                return 0;
            foreach (GameLiving l in Near(p, at, 170, 3))
            {
                if (!blessed.Add(l))
                    continue;
                Cast(l, SpellFor(96921, "Moon-Touched", B.Speed, l.Level, 600));
                Cast(l, SpellFor(96922, "Faerie Dance", B.DexQui, l.Level, BlessSeconds));
                if (l is GamePlayer gp)
                    gp.Out.SendMessage("You step into the faerie ring - the moonlight lifts your feet and the music in your head won't stop! (Moon-Touched, Faerie Dance)",
                        eChatType.CT_Spell, eChatLoc.CL_SystemWindow);
            }
            return 2000;
        }, 2000);
    }

    private static void Banshee(Ctx c)
    {
        Vector3 at = SpotNear(c.P, 14, 20);
        GameNPC b = Spirit("the Banshee", 1885, "d3f7a84d-f150-4523-874d-a957ddb6a30d", at, c.P, 20_000);
        Show(c, ById["banshee"], at, b?.ObjectID.ToString() ?? "0", "A wail rises out of the dark - a pale woman keening in the mist. The hair on your neck stands up.");
        Later(c.P, 5000, () => Bless(c, at, 3, "The Banshee's warning steels you against what comes",
            (96923, "Banshee's Warning", B.SpiritRes, 0), (96924, "Keening Ward", B.BodyRes, 0)));
    }

    private static void Gold(Ctx c)
    {
        Vector3 pot = SpotNear(c.P, 40, 60);
        PhenomenonFind f = PhenomenonFind.Make("gold", "a pot of gold", 32032, pot, c.P, 6 * 60);   // (the client draws it: camp_objects.gd)
        Show(c, ById["gold"], pot, (f?.ObjectID ?? 0).ToString(), "A rainbow arcs down to the ground not far off... is that a glint of gold where it ends?");
    }

    // ---------------------------------------------------------------- the world

    private static void Star(Ctx c)
    {
        Vector3 at = SpotNear(c.P, 45, 70);
        PhenomenonFind f = PhenomenonFind.Make("star", "a star fragment", 117, at, c.P, 10 * 60);
        Show(c, ById["star"], at, (f?.ObjectID ?? 0).ToString(), "A falling star streaks down out of the night - and lands not far from here!");
    }

    // ---------------------------------------------------------------- the spirits

    private static GameNPC Spirit(string name, ushort model, string equip, Vector3 at, GamePlayer near, int lifeMs, ushort? heading = null)
    {
        try
        {
            var n = new GameNPC
            {
                Name = name, Model = model, Size = 50, Level = 1, Realm = eRealm.None, CurrentRegionID = near.CurrentRegionID,
                X = (int)at.X, Y = (int)at.Y, Z = (int)at.Z,
                Heading = heading ?? Facing(at, near),
                Flags = GameNPC.eFlags.GHOST | GameNPC.eFlags.PEACE,
                LoadedFromScript = true,
            };
            if (!string.IsNullOrEmpty(equip))
                n.LoadEquipmentTemplateFromDatabase(equip);
            if (!n.AddToWorld())
                return null;
            Later(n, lifeMs, () => n.Delete());
            return n;
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(RealmPhenomena)).Warn("phenomenon spirit: " + ex.Message);
            return null;
        }
    }

    // ---------------------------------------------------------------- the round of it

    private static readonly ConcurrentDictionary<GamePlayer, ECSGameTimer> Timers = new();
    private static readonly ConcurrentDictionary<GamePlayer, double> Last = new();
    private static readonly List<(ushort Region, int X, int Y, double When)> Areas = [];
    private static readonly ConcurrentDictionary<(GamePlayer, string), long> SeenScheduled = new();
    private static readonly ConcurrentDictionary<GameNPC, double> Emboldened = new();
    private static GamePlayer ForcedFor;                  // a GM bringing one on (any realm's) sees it and is blessed: tests

    [GameServerStartedEvent]
    public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
    {
        GameEventMgr.AddHandler(GamePlayerEvent.GameEntered, OnEntered);
        GameEventMgr.AddHandler(GamePlayerEvent.Quit, OnQuit);
        PhenomenonFind.StarTemplate();
    }

    private static void OnEntered(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is not GamePlayer p)
            return;
        if (Timers.TryRemove(p, out ECSGameTimer old))
            old.Stop();
        Timers[p] = new ECSGameTimer(p, _ =>
        {
            if (p.ObjectState == GameObject.eObjectState.Active && p.Client != null)
            {
                try
                {
                    Tick(p);
                }
                catch (Exception ex)
                {
                    DOL.Logging.LoggerManager.Create(typeof(RealmPhenomena)).Warn("phenomena tick: " + ex.Message);
                }
            }
            return TickMs;
        }, TickMs);
    }

    private static void OnQuit(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is not GamePlayer p)
            return;
        if (Timers.TryRemove(p, out ECSGameTimer t))
            t.Stop();
        Last.TryRemove(p, out _);
        foreach (var k in SeenScheduled.Keys.Where(k => k.Item1 == p).ToList())
            SeenScheduled.TryRemove(k, out _);
    }

    /// <summary>The ones that may come for someone now: by their realm, where they are and the moment.</summary>
    public static IEnumerable<(Def Def, double Mean)> Possible(Ctx c)
    {
        foreach (Def d in All)
        {
            if (d.Run == null || (d.Realm != 0 && (d.Realm != (int)c.P.Realm || d.Realm != c.ZoneRealm)))
                continue;
            double m = d.MeanMin(c);
            if (m > 0)
                yield return (d, m);
        }
    }

    private static void Tick(GamePlayer p)
    {
        Ctx c = ContextOf(p);
        if (c == null || !p.IsAlive)
            return;
        Scheduled(c);
        if (p.InCombat || (Last.TryGetValue(p, out double last) && c.Unix - last < PersonCooldownMin * 60))
            return;
        lock (Areas)
        {
            Areas.RemoveAll(a => c.Unix - a.When > AreaCooldownMin * 60);
            if (Areas.Any(a => a.Region == p.CurrentRegionID && Math.Abs(a.X - p.X) < AreaRange && Math.Abs(a.Y - p.Y) < AreaRange))
                return;
        }
        foreach (var (d, mean) in Possible(c).OrderBy(_ => Rng.Next()))
        {
            if (Rng.NextDouble() < TickMs / 1000.0 / (mean * 60.0))
            {
                d.Run(c);
                return;
            }
        }
    }

    /// <summary>The calendar's: the northern lights over Midgard, an eclipse, a blood moon - seen once each (a night, a
    /// day), blessed once, and the dead made bolder by the last two.</summary>
    private static void Scheduled(Ctx c)
    {
        GamePlayer p = c.P;
        long night = NightNo(c.Unix);
        if (c.ZoneRealm == 2 && p.Realm == eRealm.Midgard && c.Night && c.ClearSky && Aurora(night) > 0 && Once(p, "aurora", night))
        {
            Show(c, ById["aurora"], Here(p), "", "The northern lights ripple across the sky - the Bifrost burns bright tonight.");
            Bless(c, Here(p), 2, "The light of the Bifrost fills you",
                (96925, "Light of the Bifrost", B.PowRegen, 0), (96926, "Bifrost's Breath", B.EndRegen, 0));
        }
        double ecl = Eclipse(c.Unix);
        if (ecl > 0.6 && Once(p, "eclipse", c.D.DayNo))
        {
            Show(c, ById["eclipse"], Here(p), "", "The sun goes dark at midday - an eclipse! Shadows sharpen, and the dead stir.");
            Bless(c, Here(p), 0, "In the strange half-light you feel the world hold its breath",
                (96927, "Under the Dark Sun", B.DexQui, 0));
        }
        bool blood = BloodMoon(night) && c.Night;
        if (blood && Once(p, "bloodmoon", night))
            Show(c, ById["bloodmoon"], Here(p), "", "The moon rises red as blood. The dead are restless tonight - and stronger.");
        if (blood || ecl > 0.5)
            Embolden(p);
        else if (!Emboldened.IsEmpty && Rng.Next(20) == 0)
            foreach (GameNPC n in Emboldened.Keys.Where(n => n.ObjectState != GameObject.eObjectState.Active).ToList())
                Emboldened.TryRemove(n, out _);
    }

    private static bool Once(GamePlayer p, string what, long when)
    {
        var key = (p, what);
        if (SeenScheduled.TryGetValue(key, out long had) && had == when)
            return false;
        SeenScheduled[key] = when;
        return true;
    }

    /// <summary>The dead near someone, stronger under a blood moon or a darkened sun.</summary>
    private static void Embolden(GamePlayer p)
    {
        foreach (GameNPC n in p.GetNPCsInRadius(3500))
        {
            if (n is GameBot || !n.IsAlive || n.Realm != eRealm.None || (NpcTemplateMgr.eBodyType)n.BodyType != NpcTemplateMgr.eBodyType.Undead)
                continue;
            double now = WorldCalendar.RealNow;
            if (Emboldened.TryGetValue(n, out double at) && now - at < 540)
                continue;
            Emboldened[n] = now;
            Cast(n, SpellFor(96928, "Blood Moon Fury", B.Str, n.Level, 600));
            Cast(n, SpellFor(96929, "Grave Hunger", B.Dmg, n.Level, 600, (int)eDamageType.Body));
        }
    }

    // ---------------------------------------------------------------- helpers

    /// <summary>The heading (0-4095, DAoC's: 0 south... as GameObject.GetHeading) from a spot toward someone.</summary>
    private static ushort Facing(Vector3 from, GameObject to)
    {
        double a = Math.Atan2(-(to.X - from.X), to.Y - from.Y);
        return (ushort)(((int)Math.Round(a * 4096 / (Math.PI * 2)) % 4096 + 4096) % 4096);
    }

    private static string Pick(params string[] s) => s[Rng.Next(s.Length)];

    private static string Compass(GameObject from, GameObject to)
    {
        double ang = Math.Atan2(to.X - from.X, -(to.Y - from.Y)) * 180 / Math.PI;    // 0 north (-Y), clockwise
        string[] names = ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"];
        return names[(int)Math.Round(((ang % 360) + 360) % 360 / 45.0) % 8];
    }

    public static string Command(GamePlayer p, string[] args)
    {
        Ctx c = ContextOf(p);
        string sub = args.Length > 1 ? args[1].ToLowerInvariant() : "";
        if (sub == "" || sub == "now")
        {
            if (c == null)
                return "No sky here.";
            long night = NightNo(c.Unix);
            var poss = Possible(c).Select(x => $"{x.Def.Id} (~{x.Mean:0} min)").ToList();
            return $"Here (zone {c.Zone.ID}, realm {c.ZoneRealm}): {c.Kind}, {c.Hour:0.0}h (sun {c.Rise:0.0}-{c.Set:0.0}), moon {c.Phase:0.00}. " +
                   $"Possible: {(poss.Count == 0 ? "none" : string.Join(", ", poss))}. Aurora tonight {Aurora(night):0.00}, blood moon {BloodMoon(night)}, eclipse {Eclipse(c.Unix):0.00}.";
        }
        if (sub == "find" && p.Client.Account.PrivLevel >= (uint)ePrivLevel.GM)
        {
            // (tests) to the nearest wonder's find, and use it
            PhenomenonFind f = p.GetItemsInRadius(9000).OfType<PhenomenonFind>().OrderBy(x => x.GetDistanceTo(p)).FirstOrDefault();
            if (f == null)
                return "No find near.";
            p.MoveTo(f.CurrentRegionID, f.X + 60, f.Y, f.Z, p.Heading);
            Later(p, 1500, () => f.Interact(p));
            return $"To {f.Name}.";
        }
        if (sub == "next")
        {
            long day = WorldCalendar.DateOf(WorldCalendar.UnixNow).DayNo;
            long e = -1, b = -1, a = -1;
            for (long d = day; d < day + 400 && (e < 0 || b < 0 || a < 0); d++)
            {
                if (e < 0 && EclipseDay(d)) e = d;
                if (b < 0 && BloodMoon(d)) b = d;
                if (a < 0 && Aurora(d) > 0) a = d;
            }
            return $"Today is day {day}: next eclipse in {e - day} days, blood moon in {b - day}, northern lights in {a - day}.";
        }
        if (p.Client.Account.PrivLevel < (uint)ePrivLevel.GM)
            return "Usage: /phenomena [next]";
        if (!ById.TryGetValue(sub, out Def def))
            return "Usage: /phenomena [now | next | <" + string.Join(" | ", All.Select(d => d.Id)) + ">]";
        if (c == null)
            return "Not here (indoors).";
        ForcedFor = p;
        if (def.Run != null)
            def.Run(c);
        else
        {
            Show(c, def, Here(p), "", $"(GM) {def.Name}.");
            if (def.Id == "bloodmoon")
                Embolden(p);
        }
        return $"Brought on {def.Name}.";
    }
}

/// <summary>Something a wonder leaves to find (a wisp cache, a pot of gold, a star fragment): the first to use it has it;
/// it fades after a few minutes.</summary>
public class PhenomenonFind : GameStaticItem
{
    public string Kind = "";
    private bool _taken;

    public static PhenomenonFind Make(string kind, string name, ushort model, Vector3 at, GamePlayer near, int lifeS)
    {
        try
        {
            var f = new PhenomenonFind
            {
                Kind = kind, Name = name, Model = model, CurrentRegionID = near.CurrentRegionID, X = (int)at.X, Y = (int)at.Y, Z = (int)at.Z,
                Heading = (ushort)Util.Random(0, 4095), LoadedFromScript = true,
            };
            if (!f.AddToWorld())
                return null;
            _ = new ECSGameTimer(f, _ =>
            {
                if (f.ObjectState == eObjectState.Active)
                    f.Delete();
                return 0;
            }, lifeS * 1000);
            return f;
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(PhenomenonFind)).Warn("phenomenon find: " + ex.Message);
            return null;
        }
    }

    public override bool Interact(GamePlayer player)
    {
        if (!base.Interact(player) || _taken)
            return false;
        _taken = true;
        int lvl = Math.Max(1, (int)player.Level);
        switch (Kind)
        {
            case "cache":
            {
                long copper = 500 + 20L * lvl * lvl;
                player.AddMoney(copper, "You find {0} in the wisps' cache.", eChatType.CT_Loot, eChatLoc.CL_SystemWindow);
                LootFeed.Money(player, copper);
                if (Util.Chance(50) && LootOverhaul.PickDye(0, lvl) is DbItemTemplate dye)
                    Give(player, dye, "Tucked in beside the coins: ");
                break;
            }
            case "gold":
            {
                long copper = 1000 + 60L * lvl * lvl;
                // told on the screen and in the loot window (owner 2026-12-07, Bugs & Fixes: "There should be an
                // announcement message and a loot window message telling you how much gold you got for looting the rainbow")
                player.Out.SendMessage($"A pot of gold! You take {Money.GetString(copper)}.", eChatType.CT_ScreenCenter, eChatLoc.CL_SystemWindow);
                player.AddMoney(copper, "The pot is full of gold! You take {0}.", eChatType.CT_Loot, eChatLoc.CL_SystemWindow);
                LootFeed.Money(player, copper);
                player.Out.SendMessage("Somewhere, a small voice curses you in Gaelic.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                break;
            }
            case "star":
                if (StarTemplate() is DbItemTemplate t)
                    Give(player, t, "Still warm, it hums faintly in your hand: ");
                Achievements.Count(player, "stars");
                break;
        }
        Delete();
        return true;
    }

    private static void Give(GamePlayer p, DbItemTemplate t, string lead)
    {
        DbInventoryItem it = GameInventoryItem.Create(t);
        if (p.Inventory.AddTemplate(it, 1, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack))
        {
            p.Out.SendMessage(lead + t.Name + ".", eChatType.CT_Loot, eChatLoc.CL_SystemWindow);
            LootFeed.Item(p, t, 1);
        }
        else
            p.Out.SendMessage($"Your bags are full - the {t.Name} slips away.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
    }

    private static DbItemTemplate _star;

    /// <summary>The Star Fragment (made once, from a gem): worth a good deal to a merchant; the Stargazer achievement counts them.</summary>
    public static DbItemTemplate StarTemplate()
    {
        if (_star != null)
            return _star;
        try
        {
            _star = GameServer.Database.FindObjectByKey<DbItemTemplate>("star_fragment");
            if (_star == null && GameServer.Database.FindObjectByKey<DbItemTemplate>("Bright_Illuminated_Gem") is DbItemTemplate from)
            {
                var t = (DbItemTemplate)from.Clone();
                t.Id_nb = "star_fragment";
                t.Name = "Star Fragment";
                t.Model = 117;
                t.Price = 50_000;
                t.Weight = 1;
                t.Color = 0;
                t.Description = "A shard of a fallen star, still faintly warm. Merchants pay well for one.";
                t.AllowAdd = true;
                GameServer.Database.AddObject(t);
                _star = t;
            }
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(PhenomenonFind)).Warn("star fragment: " + ex.Message);
        }
        return _star;
    }
}

[CmdAttribute("&phenomena", ePrivLevel.Player, "Wonders of the realms: what may come here now, and when the calendar's next are",
    "/phenomena [now | next]")]
public class PhenomenaCommandHandler : AbstractCommandHandler, ICommandHandler
{
    public void OnCommand(GameClient client, string[] args)
    {
        GamePlayer p = client?.Player;
        if (p == null)
            return;
        string said = RealmPhenomena.Command(p, args);
        if (!string.IsNullOrEmpty(said))
            p.Out.SendMessage(said, eChatType.CT_System, eChatLoc.CL_SystemWindow);
    }
}
