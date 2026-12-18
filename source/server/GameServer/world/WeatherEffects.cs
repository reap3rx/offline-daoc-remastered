using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Runtime.CompilerServices;
using DOL.Database;
using DOL.Events;
using DOL.GS.PacketHandler;

namespace DOL.GS;

/// <summary>
/// The weather's small effects in play (owner 2026-12-18: "minor gameplay effects ... nothing overpowered ... reduced
/// movement speed during snow accumulation, slightly increased endurance usage when it's really hot ... Each weather
/// type could buff some things, debuff others ... varied across classes and balanced between melee, ranged and
/// support"). The same for players, their companions and the world's bots: what the sky is doing where each stands
/// (WeatherModel), read a few seconds stale. Players see each in their effects row (the icons 19500+, WX sheet).
///
///   Deep Snow       snow lying >= 40%: movement -6..-12% (Midgardians, used to it, half)
///   Bitter Cold     <= -4 C: cold spells +10%, heat spells -10%, cold resist -5% (not Midgardians)
///   Sweltering Heat >= 26 C: heat spells +10%, cold spells -10%, endurance costs +5% cloth .. +20% plate, heat resist -5%
///   Downpour        heavy rain: heat spells -15%, ranged damage -8%, archery range -10%
///   Charged Air     thunder about: energy spells +15%
///   Fogbound        thick fog: archery range -15%, spell range -10%
///   Gale            strong wind: ranged damage -10%, archery range -15%, movement -4%
///   Fine Weather    clear or fair, 10..22 C, light wind, by day: healing +5%, endurance costs -5%, endurance regen +1
///   Still Air       clear and calm, no fog: archery range +10%, ranged damage +5%
///   Gentle Rain     light rain, mild (not in a thunderstorm): healing +5%
/// </summary>
public static class WeatherEffects
{
    public const int DeepSnow = 0, BitterCold = 1, Heat = 2, Downpour = 3, Charged = 4, Fog = 5, Gale = 6, Fine = 7, Still = 8, GentleRain = 9, N = 10;
    public const ushort IconBase = 19500;

    public static readonly string[] Names = ["Deep Snow", "Bitter Cold", "Sweltering Heat", "Downpour", "Charged Air", "Fogbound", "Gale", "Fine Weather", "Still Air", "Gentle Rain"];

    public sealed class State
    {
        public int Mask;
        public double Speed = 1.0;                 // movement multiplier
        public int Fatigue;                        // endurance cost, percent (+ is more)
        public int EndRegen;                       // endurance regen per tick
        public double Cold = 1, HeatM = 1, Energy = 1; // spell damage multipliers by element
        public int Ranged;                         // ranged damage percent
        public int ArcheryRange, SpellRange;       // percent
        public double Heal = 1;
        public int ResCold, ResHeat;               // resist points (- is less)
        public long Until;                         // GameLoop time it's good to
        public string[] Lines = new string[N];
    }

    private static readonly State Empty = new();
    private static readonly ConditionalWeakTable<GameLiving, State> States = new();
    private static readonly ConcurrentDictionary<(int, int, int, int), (long Until, WeatherModel.Weather W)> Shared = new();
    private const int PlayerMs = 5000, NpcMs = 15000;

    private static bool Applies(GameLiving l) => l is GamePlayer || l is GameBot;

    /// <summary>The effects on someone now (none indoors, none for monsters).</summary>
    public static State Of(GameLiving l)
    {
        if (l == null || !Applies(l))
            return Empty;
        long now = GameLoop.GameLoopTime;
        if (States.TryGetValue(l, out State s) && s.Until > now)
            return s;
        State n;
        try
        {
            n = Work(l);
        }
        catch (Exception)
        {
            n = new State();
        }
        n.Until = now + (l is GamePlayer ? PlayerMs : NpcMs);
        States.AddOrUpdate(l, n);
        return n;
    }

    /// <summary>The weather where someone stands, shared by everyone in the same 2 km square and 25 m of height for 10 s.</summary>
    private static WeatherModel.Weather? WeatherFor(GameLiving l)
    {
        if (l.CurrentZone == null || l.CurrentZone.IsDungeon || l.CurrentRegion == null || l.CurrentRegion.IsDungeon)
            return null;
        var key = (l.CurrentZone.ID, l.X / 2000, l.Y / 2000, l.Z / 1000);
        long now = GameLoop.GameLoopTime;
        if (Shared.TryGetValue(key, out var got) && got.Until > now)
            return got.W;
        WeatherModel.Weather? w = WeatherModel.Here(l);
        if (w == null)
            return null;
        if (Shared.Count > 4000)
            Shared.Clear();
        Shared[key] = (now + 10000, w.Value);
        return w;
    }

    private static int ArmourHeat(GameLiving l)
    {
        DbInventoryItem chest = l.Inventory?.GetItem(eInventorySlot.TorsoArmor);
        return (eObjectType?)chest?.Object_Type switch
        {
            eObjectType.Plate => 20,
            eObjectType.Chain or eObjectType.Scale => 15,
            eObjectType.Studded or eObjectType.Reinforced => 10,
            eObjectType.Leather => 5,
            _ => 0,
        };
    }

    /// <summary>Players under a roof (their client tells: /shelter, owner 2026-12-18) - out of the rain, the wind and
    /// the snow underfoot: no Downpour, Gentle Rain, Gale or Deep Snow there.</summary>
    public static readonly ConcurrentDictionary<GameLiving, bool> Sheltered = new();

    /// <summary>Test and preview (GM /wxfx): effects held on someone whatever the weather.</summary>
    public static readonly ConcurrentDictionary<GameLiving, int> Forced = new();

    private static State Work(GameLiving l)
    {
        var s = new State();
        bool mid = l.Realm == eRealm.Midgard;
        WeatherModel.Weather? wn = WeatherFor(l);
        if (wn != null)
        {
            WeatherModel.Weather w = wn.Value;
            bool fairSky = w.Kind is WeatherModel.Kind.Clear or WeatherModel.Kind.Fair;
            bool cover = Sheltered.ContainsKey(l);
            if (w.SnowDepth >= 0.4 && !cover)
                Apply(s, l, DeepSnow, w.SnowDepth, mid);
            if (w.Temp <= -4)
                Apply(s, l, BitterCold, w.Temp, mid);
            if (w.Temp >= 26)
                Apply(s, l, Heat, w.Temp, mid);
            if (w.Rain >= 0.6 && !cover)
                Apply(s, l, Downpour, 0, mid);
            if (w.Bolt > 0.25 || w.CellThunder || w.Kind is WeatherModel.Kind.Thunder or WeatherModel.Kind.SevereStorm)
                Apply(s, l, Charged, 0, mid);
            if (w.Fog >= 0.6)
                Apply(s, l, Fog, 0, mid);
            if (w.Wind >= 2.5 && !cover)
                Apply(s, l, Gale, 0, mid);
            if (fairSky && w.Day && w.Temp >= 10 && w.Temp <= 22 && w.Wind < 1.5 && w.Rain + w.Snow < 0.05)
                Apply(s, l, Fine, 0, mid);
            if (fairSky && w.Wind < 0.6 && w.Fog < 0.3 && w.Rain + w.Snow < 0.05)
                Apply(s, l, Still, 0, mid);
            if (w.Rain >= 0.07 && w.Rain < 0.35 && w.Temp >= 8 && (s.Mask & (1 << Charged)) == 0 && !cover)
                Apply(s, l, GentleRain, 0, mid);
        }
        if (Forced.TryGetValue(l, out int fm))
            for (int i = 0; i < N; i++)
                if ((fm & (1 << i)) != 0 && (s.Mask & (1 << i)) == 0)
                    Apply(s, l, i, i switch { DeepSnow => 0.7, BitterCold => -8, Heat => 29, _ => 0 }, mid);
        return s;
    }

    /// <summary>One effect's sums (v: the snow's depth, or the temperature, where it matters).</summary>
    private static void Apply(State s, GameLiving l, int i, double v, bool mid)
    {
        switch (i)
        {
            case DeepSnow:
            {
                double slow = 0.06 + 0.06 * Math.Clamp((v - 0.4) / 0.6, 0, 1);
                if (mid)
                    slow *= 0.5;
                s.Speed *= 1 - slow;
                On(s, i, $"snow underfoot: movement -{Math.Round(slow * 100)}%");
                break;
            }
            case BitterCold:
                s.Cold *= 1.10;
                s.HeatM *= 0.90;
                if (!mid)
                    s.ResCold -= 5;
                On(s, i, $"{Math.Round(v)} C: cold spells +10%, heat spells -10%" + (mid ? "" : ", cold resist -5%"));
                break;
            case Heat:
            {
                s.HeatM *= 1.10;
                s.Cold *= 0.90;
                int sweat = 5 + ArmourHeat(l) * 3 / 4;
                s.Fatigue += sweat;
                s.ResHeat -= 5;
                On(s, i, $"{Math.Round(v)} C: heat spells +10%, cold spells -10%, endurance costs +{sweat}%, heat resist -5%");
                break;
            }
            case Downpour:
                s.HeatM *= 0.85;
                s.Ranged -= 8;
                s.ArcheryRange -= 10;
                On(s, i, "heat spells -15%, ranged damage -8%, archery range -10%");
                break;
            case Charged:
                s.Energy *= 1.15;
                On(s, i, "energy spells +15%");
                break;
            case Fog:
                s.ArcheryRange -= 15;
                s.SpellRange -= 10;
                On(s, i, "archery range -15%, spell range -10%");
                break;
            case Gale:
                s.Ranged -= 10;
                s.ArcheryRange -= 15;
                s.Speed *= 0.96;
                On(s, i, "ranged damage -10%, archery range -15%, movement -4%");
                break;
            case Fine:
                s.Heal *= 1.05;
                s.Fatigue -= 5;
                s.EndRegen += 1;
                On(s, i, "healing +5%, endurance costs -5%, endurance regeneration +1");
                break;
            case Still:
                s.ArcheryRange += 10;
                s.Ranged += 5;
                On(s, i, "archery range +10%, ranged damage +5%");
                break;
            case GentleRain:
                s.Heal *= 1.05;
                On(s, i, "healing +5%");
                break;
        }
    }

    /// <summary>Forgets someone's worked-out effects (the next read works them out again).</summary>
    public static void Invalidate(GameLiving l) => States.Remove(l);

    private static void On(State s, int i, string line)
    {
        s.Mask |= 1 << i;
        s.Lines[i] = line;
    }

    // ------------------------------------------------------------ what the game's sums read

    public static double SpeedMult(GameLiving l) => Of(l).Speed;
    public static int FatiguePct(GameLiving l) => Of(l).Fatigue;
    public static int EndRegen(GameLiving l) => Of(l).EndRegen;
    public static int RangedPct(GameLiving l) => Of(l).Ranged;
    public static int ArcheryRangePct(GameLiving l) => Of(l).ArcheryRange;
    public static int SpellRangePct(GameLiving l) => Of(l).SpellRange;
    public static double HealMult(GameLiving l) => Of(l).Heal;

    public static double SpellMult(GameLiving caster, eDamageType t)
    {
        State s = Of(caster);
        return t switch
        {
            eDamageType.Cold => s.Cold,
            eDamageType.Heat => s.HeatM,
            eDamageType.Energy => s.Energy,
            _ => 1.0,
        };
    }

    public static int Resist(GameLiving l, eProperty p)
    {
        if (p != eProperty.Resist_Cold && p != eProperty.Resist_Heat)
            return 0;
        State s = Of(l);
        return p == eProperty.Resist_Cold ? s.ResCold : s.ResHeat;
    }

    // ------------------------------------------------------------ the players' icons

    private static readonly ConcurrentDictionary<GamePlayer, ECSGameTimer> Timers = new();
    private static readonly ConcurrentDictionary<GamePlayer, int> Shown = new();

    [GameServerStartedEvent]
    public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
    {
        GameEventMgr.AddHandler(GamePlayerEvent.GameEntered, OnEntered);
        GameEventMgr.AddHandler(GamePlayerEvent.Quit, OnQuit);
    }

    private static void OnEntered(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is not GamePlayer p)
            return;
        if (Timers.TryRemove(p, out ECSGameTimer old))
            old.Stop();
        Shown[p] = 0;
        Timers[p] = new ECSGameTimer(p, _ =>
        {
            if (p.ObjectState == GameObject.eObjectState.Active && p.Client != null)
            {
                try
                {
                    Sync(p);
                }
                catch (Exception ex)
                {
                    DOL.Logging.LoggerManager.Create(typeof(WeatherEffects)).Warn("weather effects: " + ex.Message);
                }
            }
            return PlayerMs;
        }, 3000);
    }

    private static void OnQuit(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is not GamePlayer p)
            return;
        if (Timers.TryRemove(p, out ECSGameTimer t))
            t.Stop();
        Shown.TryRemove(p, out _);
        Sheltered.TryRemove(p, out _);
    }

    /// <summary>Puts the effects row right: an icon for each in force, told as it comes and goes.</summary>
    private static void Sync(GamePlayer p)
    {
        State s = Of(p);
        int was = Shown.TryGetValue(p, out int v) ? v : 0;
        double speedWas = -1;
        for (int i = 0; i < N; i++)
        {
            bool on = (s.Mask & (1 << i)) != 0, had = (was & (1 << i)) != 0;
            ECSGameEffect cur = EffectListService.GetEffectOnTarget(p, eEffect.WeatherFirst + i);
            if (on && cur == null)
            {
                ECSGameEffectFactory.Create(new(p, 0, 1), i, s.Lines[i], static (in ECSGameEffectInitParams ip, int idx, string line) => new WeatherECSEffect(ip, idx, line));
                if (!had)
                    p.Out.SendMessage($"The weather: {Names[i]} - {s.Lines[i]}.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                speedWas = 0;
            }
            else if (on && cur is WeatherECSEffect we)
                we.Line = s.Lines[i];
            else if (!on && cur != null)
            {
                cur.End();
                speedWas = 0;
            }
        }
        Shown[p] = s.Mask;
        if (speedWas >= 0)
            p.Out.SendUpdateMaxSpeed();
    }
}

/// <summary>One of the weather's effects in a player's effects row (WeatherEffects does the sums; this is the icon).</summary>
public class WeatherECSEffect : ECSGameAbilityEffect
{
    public readonly int Index;
    public string Line;

    public WeatherECSEffect(in ECSGameEffectInitParams initParams, int index, string line) : base(initParams)
    {
        Index = index;
        Line = line;
        EffectType = eEffect.WeatherFirst + index;
    }

    public override ushort Icon => (ushort)(WeatherEffects.IconBase + Index);
    public override string Name => WeatherEffects.Names[Index];
    public override bool HasPositiveEffect => Index is WeatherEffects.Charged or WeatherEffects.Fine or WeatherEffects.Still or WeatherEffects.GentleRain;
    public override long GetRemainingTimeForClient() => 0;
}
