using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using DOL.AI.Brain;
using DOL.Database;
using DOL.GS.Commands;
using DOL.GS.PacketHandler;
using DOL.GS.Spells;

namespace DOL.GS;

/// <summary>
/// Resting at a campfire (owner 2026-11-29: "select your campfire, the options menu would come up with "sleep" ... Sleep to
/// Dawn, Noon, Dusk, Midnight. If you are before noon, and choose dusk, it'll skip time to the next dusk time", "call it
/// "resting" instead"; "any fire that you can interact with"; "the lowest level health, power, and endurance regen buffs
/// for 10 minutes").
///   - Use a campfire (CampObject): its menu offers Rest; Rest offers dawn (sunrise), noon, dusk (sunset) and midnight,
///     each the next one to come, with its time.
///   - Not in a fight, and not with a monster that would attack you close by.
///   - The world's clock moves on to that time (WorldCalendar.Advance): the date, the sun and moon, the weather - your
///     client fades to black for five seconds while it does (#REST|offset|label). Everything else in the world keeps the
///     real clock (respawns, events, the bots' days, the exploration bonus), so resting skips no timers.
///   - You wake rested: the lowest health, power and endurance regeneration for 10 minutes - you, your companion and
///     whoever sits at the fire with you; someone there says something about the time.
/// </summary>
public static class WorldRest
{
    public const int FireReach = 600;                          // how close to the fire you rest (its sitting circle and a bit)
    public const int HostileReach = 1500;                      // no monster that would attack within this
    public const int RestSeconds = 600;
    private static readonly Random Rng = new();
    private static readonly Dictionary<GamePlayer, long> Last = new();

    public static readonly string[] Names = ["dawn", "noon", "dusk", "midnight"];

    /// <summary>The fire's menu (#SMENU, the client's interact menu): Rest, or not now.</summary>
    public static void OfferFire(GamePlayer p) =>
        NewClient.Send(p, "#SMENU|Campfire|Rest=/camp|Not now=");

    /// <summary>The times you can rest until, each the next to come, with its clock time.</summary>
    public static void OfferTimes(GamePlayer p)
    {
        string line = "#SMENU|Rest until";
        foreach (string n in Names)
        {
            double h = TargetHour(p, n, out _);
            string cap = char.ToUpper(n[0]) + n.Substring(1);
            line += $"|{cap} ({Clock12(h)})=/camp {n}";
        }
        NewClient.Send(p, line + "|Not now=");
    }

    /// <summary>The next dawn / noon / dusk / midnight from now where <paramref name="p"/> is: its clock hour, and how
    /// many real seconds away it is.</summary>
    public static double TargetHour(GamePlayer p, string which, out double realSeconds) =>
        NextHour(WorldCalendar.UnixNow, WorldCalendar.Latitude(p.CurrentRegionID), which, out realSeconds);

    /// <summary>The next dawn (sunrise) / noon / dusk (sunset) / midnight after <paramref name="now"/> at a latitude.</summary>
    public static double NextHour(double now, double lat, string which, out double realSeconds)
    {
        WorldCalendar.Date d = WorldCalendar.DateOf(now);
        for (long day = d.DayNo; day <= d.DayNo + 2; day++)
        {
            int doy = (int)(((day % 365) + 365) % 365);
            (double rise, double set) = WorldCalendar.Daylight(lat, doy + 0.5);
            double h = which switch
            {
                "dawn" => rise,
                "noon" => 12.0,
                "dusk" => set,
                _ => 0.0,
            };
            double at = WorldCalendar.UnixAt(day, h);
            if (at - now > 60.0 / WorldCalendar.Rate * 10)            // (at least ten game minutes ahead)
            {
                realSeconds = at - now;
                return h;
            }
        }
        realSeconds = 0;
        return 0;
    }

    public static string Clock12(double hour)
    {
        int h = (int)Math.Floor(hour) % 24;
        int m = (int)Math.Floor((hour - Math.Floor(hour)) * 60.0);
        int h12 = h % 12 == 0 ? 12 : h % 12;
        return $"{h12}:{m:00} {(h < 12 ? "AM" : "PM")}";
    }

    /// <summary>Why <paramref name="p"/> can't rest now, or null.</summary>
    public static string WhyNot(GamePlayer p, out CampObject fire)
    {
        fire = CampingSupplies.NearestFire(p, FireReach);
        if (!p.IsAlive)
            return "You can't rest now.";
        if (fire == null)
            return "You need to be at a campfire to rest.";
        if (p.InCombat)
            return "You can't rest while you're fighting.";
        foreach (GameNPC n in p.GetNPCsInRadius(HostileReach))
        {
            if (n is GameBot || !n.IsAlive || n.ObjectState != GameObject.eObjectState.Active)
                continue;
            if (n.Brain is StandardMobBrain mb && mb.AggroLevel > 0 && mb.AggroRange > 0 &&
                GameServer.ServerRules.IsAllowedToAttack(n, p, true))
                return "It isn't safe to rest here - there are monsters nearby.";
        }
        return null;
    }

    public static void Rest(GamePlayer p, string which)
    {
        string why = WhyNot(p, out CampObject fire);
        if (why != null)
        {
            p.Out.SendMessage(why, eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return;
        }
        long now = GameLoop.GameLoopTime;
        lock (Last)
        {
            if (Last.TryGetValue(p, out long at) && now - at < 8000)
                return;                                          // (the fade is still running)
            Last[p] = now;
        }
        double hour = TargetHour(p, which, out double realSeconds);
        if (realSeconds <= 0)
            return;
        WorldCalendar.Advance(realSeconds, tellClients: false);
        string off = WorldCalendar.OffsetS.ToString("R", CultureInfo.InvariantCulture);
        NewClient.Send(p, $"#REST|{off}|{which}");
        // anyone else in the world (there is no one else in a single-player world, but a GM's second client): the new clock
        foreach (GamePlayer other in ClientService.Instance.GetPlayers<object>(Everyone))
            if (other != p)
                WorldCalendar.SendClock(other);

        // waking: after the fade
        _ = new ECSGameTimer(p, _ =>
        {
            Wake(p, fire, which, hour);
            return 0;
        }, 5000);

        static bool Everyone(GamePlayer player, object unused) => true;
    }

    private static void Wake(GamePlayer p, CampObject fire, string which, double hour)
    {
        if (p.ObjectState != GameObject.eObjectState.Active)
            return;
        p.Out.SendMessage($"You rest by the fire until {which} ({Clock12(hour)}) and wake refreshed.",
            eChatType.CT_System, eChatLoc.CL_SystemWindow);
        var rested = new HashSet<GameLiving> { p };
        GameBot companion = PersonalCompanions.Of(p);
        if (companion != null && companion.IsAlive && companion.IsWithinRadius(p, FireReach * 2))
            rested.Add(companion);
        var atFire = new List<GameBot>();
        if (fire != null && fire.ObjectState == GameObject.eObjectState.Active)
            foreach (GameNPC n in fire.GetNPCsInRadius(CampingSupplies.SitRadius))
                if (n is GameBot b && b.IsAlive && !b.InCombat)
                {
                    rested.Add(b);
                    atFire.Add(b);
                }
        foreach (GameLiving who in rested)
            foreach (Spell spell in Spells)
                Cast(who, spell);
        GameBot speaker = companion != null && rested.Contains(companion) ? companion
            : atFire.Count > 0 ? atFire[Rng.Next(atFire.Count)] : null;
        if (speaker != null)
        {
            string[] lines = WakeLines.TryGetValue(which, out string[] l) ? l : WakeLines["dawn"];
            string line = lines[Rng.Next(lines.Length)];
            _ = new ECSGameTimer(speaker, _ =>
            {
                if (speaker.IsAlive && !speaker.InCombat)
                    speaker.Say(line);
                return 0;
            }, 1500 + Rng.Next(2000));
        }
    }

    private static readonly Dictionary<string, string[]> WakeLines = new()
    {
        ["dawn"] = ["Morning already? Feels like I only just shut my eyes.", "Dawn. Best sleep I've had in weeks.",
            "Up with the sun, then. Let's get moving.", "Cold morning. Good thing the fire held."],
        ["noon"] = ["Half the day gone. Well, we needed that.", "Noon already? Don't tell anyone I slept that long.",
            "That was a proper rest. The sun's high - let's go."],
        ["dusk"] = ["Slept the day away. The night's ours now.", "Evening already. Keep your blade close in the dark.",
            "Sun's going down. Good time to be on the move, or so they say."],
        ["midnight"] = ["Dark as pitch. Couldn't sleep anyway.", "Midnight. Listen to that quiet.",
            "The stars are out. Bit of a chill, isn't there?"],
    };

    // ---------------------------------------------------------------- the rested buffs

    private static SpellLine _line;
    private static SpellLine Line => _line ??= new SpellLine("WorldRest", "Rested", "unknown", true);
    private static Spell[] _spells;
    private static Spell[] Spells => _spells ??=
    [
        Buff(96900, "Rested: Vitality", eSpellType.HealthRegenBuff, 8080),
        Buff(96901, "Rested: Clarity", eSpellType.PowerRegenBuff, 8082),
        Buff(96902, "Rested: Stamina", eSpellType.EnduranceRegenBuff, 8081),
    ];

    private static Spell Buff(int id, string name, eSpellType type, int icon)
    {
        var s = new DbSpell
        {
            SpellID = id,
            Name = name,
            Type = type.ToString(),
            Value = 1,                                          // (the lowest regeneration there is)
            Duration = RestSeconds,
            Icon = icon,
            ClientEffect = icon,
            Target = eSpellTarget.SELF.ToString(),
            Range = 0,
            CastTime = 0,
            Concentration = 0,
            EffectGroup = 0,
            Description = "Rested: a night by the fire.",
        };
        s.AllowAdd = false;
        return new Spell(s, 1);
    }

    private static void Cast(GameLiving who, Spell spell)
    {
        ISpellHandler handler = ScriptMgr.CreateSpellHandler(who, spell, Line);
        handler?.StartSpell(who);
    }
}

// (/camp, not /rest: /rest is the old name for /sit - stand.cs)
[CmdAttribute("&camp", ePrivLevel.Player, "Rest at a campfire until dawn, noon, dusk or midnight",
    "/camp [dawn | noon | dusk | midnight]")]
public class RestCommandHandler : AbstractCommandHandler, ICommandHandler
{
    public void OnCommand(GameClient client, string[] args)
    {
        GamePlayer p = client?.Player;
        if (p == null)
            return;
        string which = args.Length > 1 ? args[1].ToLowerInvariant() : "";
        if (!WorldRest.Names.Contains(which))
        {
            string why = WorldRest.WhyNot(p, out _);
            if (why != null)
                p.Out.SendMessage(why, eChatType.CT_System, eChatLoc.CL_SystemWindow);
            else
                WorldRest.OfferTimes(p);
            return;
        }
        WorldRest.Rest(p, which);
    }
}
