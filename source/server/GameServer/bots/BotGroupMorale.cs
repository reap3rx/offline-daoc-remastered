using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Numerics;
using DOL.AI.Brain;

namespace DOL.GS
{
    /// <summary>
    /// A group of bots that knows when it is beaten (owner 2026-11-30, Bugs & Fixes: "Group bots should realise when a
    /// fight is a lost cause and run, yelling something like 'We have no chance! Run!', with some fear as they near
    /// death. In an event the Druid just stood there until it died.").
    ///   - Once a fight has gone on a few seconds, the group's standing is weighed against its foes': what health its
    ///     members have left (the fallen count as nothing) against the foes' health, each weighted by its con.
    ///   - Lost: the group is under half its strength and its foes outweigh what's left by half again, with a member
    ///     down or the group under a third. One of them yells to run, and every bot of the group runs (a good way off,
    ///     for longer than a lone bot's flight - AutonomousWorldTalk.StartFlee); a player leading them decides for
    ///     themselves.
    ///   - Fear: a bot near death in a fight going badly says so, once a fight.
    /// </summary>
    public static class BotGroupMorale
    {
        public const int FightGraceMs = 6_000;      // no judging the first seconds of a fight
        public const int RunDistance = 1_800;
        public const int RunMs = 14_000;

        private sealed class State
        {
            public long Tick, FightStart, RoutedAt;
            public bool Routed;
            public Vector3 FoesAt;
        }

        private static readonly ConcurrentDictionary<Group, State> Groups = new();
        private static readonly ConcurrentDictionary<long, long> FearSaid = new();     // bot -> the fight it spoke in
        private static readonly Random Rng = new();

        private static readonly string[] RunLines =
        [
            "We have no chance! Run!", "It's hopeless - fall back! RUN!", "We can't win this! Everyone, run!",
            "Too many of them! Get out of here!", "Retreat! RETREAT!",
        ];

        private static readonly string[] FearLines =
        [
            "I don't want to die here!", "Help me! Someone, help!", "I can't hold them much longer...",
            "Not like this... not here!", "Gods, I'm finished!",
        ];

        /// <summary>The weight of a foe by its con to the one judging (grey 0.3 .. yellow 1 .. purple 3.4).</summary>
        public static double ConWeight(int con) => Math.Pow(1.5, Math.Clamp(con, -3, 3));

        /// <summary>Whether a fight is lost: the group's strength left (the alive members' health shares, out of
        /// <paramref name="members"/>) against the foes' (their health shares, by con weight).</summary>
        public static bool Lost(double ours, int members, int down, double theirs) =>
            members > 0 && ours < members * 0.5 && theirs > ours * 1.5 && (down >= 1 || ours < members * 0.34);

        /// <summary>BotBrain asks this each think while it fights.</summary>
        public static void Check(GameBot bot, BotBrain brain)
        {
            try
            {
                Group g = bot?.Group;
                if (g == null || !bot.IsAlive || bot.ObjectState != GameObject.eObjectState.Active)
                    return;
                long now = GameLoop.GameLoopTime;
                State s = Groups.GetOrAdd(g, _ => new State());
                lock (s)
                {
                    if (s.Routed && now - s.RoutedAt < RunMs && bot.InCombat && !bot.IsCasting && !AutonomousWorldTalk.IsFleeing(bot))
                    {
                        AutonomousWorldTalk.StartFlee(bot, s.FoesAt, RunDistance, RunMs);   // (one who joined late runs too)
                        return;
                    }
                    if (now - s.Tick < 1_000)
                        return;
                    s.Tick = now;
                    Odds o = Weigh(g, bot);
                    if (!o.Fighting)
                    {
                        s.FightStart = 0;
                        if (now - s.RoutedAt > RunMs)
                            s.Routed = false;
                        return;
                    }
                    if (s.FightStart == 0)
                        s.FightStart = now;
                    if (o.Foes.Count == 0)
                        return;
                    List<GameLiving> members = o.Members;
                    List<GameLiving> foes = o.Foes;
                    double ours = o.Ours, theirs = o.Theirs;
                    int down = o.Down;
                    s.FoesAt = o.FoesAt;

                    // fear: near death in a fight going badly - once a fight
                    if (bot.HealthPercent < 25 && theirs > ours && (!FearSaid.TryGetValue(bot.ObjectID, out long said) || said != s.FightStart))
                    {
                        FearSaid[bot.ObjectID] = s.FightStart;
                        bot.Say(FearLines[Rng.Next(FearLines.Length)]);
                    }

                    if (s.Routed || now - s.FightStart < FightGraceMs || !Lost(ours, members.Count, down, theirs))
                        return;
                    s.Routed = true;
                    s.RoutedAt = now;
                    bot.Yell(RunLines[Rng.Next(RunLines.Length)]);
                    foreach (GameBot b in members.OfType<GameBot>().Where(b => b.IsAlive))
                        AutonomousWorldTalk.StartFlee(b, s.FoesAt, RunDistance, RunMs);
                    DOL.Logging.LoggerManager.Create(typeof(BotGroupMorale)).Info(
                        $"BOT_GROUP_ROUTED group={g.Name} ours={ours:0.00}/{members.Count} down={down} theirs={theirs:0.00} foes={foes.Count}");
                }
            }
            catch (Exception)
            {
                // (morale is never worth a broken think)
            }
        }

        /// <summary>A group's fight weighed from one member's side: its members near (alive or not), the foes on any of
        /// them, what health the living have left and what the foes have, by con.</summary>
        public sealed class Odds
        {
            public List<GameLiving> Members = new(), Foes = new();
            public double Ours, Theirs;
            public int Down;
            public bool Fighting;
            public Vector3 FoesAt;
        }

        public static Odds Weigh(Group g, GameLiving from)
        {
            var o = new Odds();
            if (g == null || from == null)
                return o;
            o.Members = g.GetMembersInTheGroup()
                .Where(m => m != null && m.CurrentRegionID == from.CurrentRegionID && m.IsWithinRadius(from, 3_000)).ToList();
            o.Fighting = o.Members.Any(m => m.IsAlive && m.InCombat);
            var foes = new HashSet<GameLiving>();
            foreach (GameLiving m in o.Members.Where(m => m.IsAlive))
            {
                try
                {
                    foreach (GameLiving a in m.attackComponent.AttackerTracker.Attackers.ToList())
                        if (a != null && a.IsAlive && a.Realm != m.Realm && a.IsWithinRadius(from, 2_500))
                            foes.Add(a);
                }
                catch (InvalidOperationException) { }
                if (m.TargetObject is GameLiving t && t.IsAlive && t.InCombat && t.Realm != m.Realm && t.IsWithinRadius(from, 2_500))
                    foes.Add(t);
            }
            o.Foes = foes.ToList();
            o.Ours = o.Members.Where(m => m.IsAlive).Sum(m => m.HealthPercent / 100.0);
            o.Down = o.Members.Count(m => !m.IsAlive);
            o.Theirs = o.Foes.Sum(f => f.HealthPercent / 100.0 * ConWeight(from.GetConLevel(f)));
            if (o.Foes.Count > 0)
                o.FoesAt = new Vector3((float) o.Foes.Average(f => f.X), (float) o.Foes.Average(f => f.Y), (float) o.Foes.Average(f => f.Z));
            return o;
        }

        /// <summary>A fight the group is clearly winning: the foes' weight under a third of what the group has left.</summary>
        public static bool Winning(double ours, double theirs) => theirs < ours / 3.0;

        /// <summary>The Run! order (PlayerPartyOrders): the group counts as beaten for a while - a bot that joins the fight
        /// late runs too (Check).</summary>
        public static void Rout(Group g, Vector3 foesAt)
        {
            if (g == null)
                return;
            State s = Groups.GetOrAdd(g, _ => new State());
            lock (s)
            {
                s.Routed = true;
                s.RoutedAt = GameLoop.GameLoopTime;
                s.FoesAt = foesAt;
            }
        }

        /// <summary>Forget a disbanded group.</summary>
        public static void Forget(Group g) => Groups.TryRemove(g, out _);
    }
}
