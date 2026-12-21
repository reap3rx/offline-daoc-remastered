using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Numerics;
using System.Reflection;
using System.Text;
using DOL.Events;
using DOL.GS.PacketHandler;
using Newtonsoft.Json;

namespace DOL.GS.DynamicEvents
{
    /// <summary>
    /// Loads the zones' dynamic events, runs them on a one-second timer and tells the players' clients about them:
    /// "#EV|" system lines (the new client takes them out of the chat, as it does Action Combat's "#AC|") carrying the
    /// zone's events as JSON every two seconds - the tracker shows the ones you are near, the map all of them.
    /// </summary>
    public static class DynamicEventManager
    {
        public const string Prefix = "#EV|";
        static readonly Logging.Logger log = Logging.LoggerManager.Create(MethodBase.GetCurrentMethod().DeclaringType);
        public static readonly List<ChainRuntime> Chains = new();
        static ECSGameTimer _timer;
        static long _ticks;
        static readonly HashSet<GamePlayer> _told = new();

        static long Now => Environment.TickCount64;
        public static long StartedAt;

        // ---------------------------------------------------------------- what outlasts a restart: occupations

        static string StatePath => Path.Combine(GameServer.Instance.Configuration.RootDirectory, "dynamic-events-state.json");
        static bool _loading;

        /// <summary>The occupations running (a captured tower, a road the siog hold - or a tower being retaken): written
        /// whenever a stage starts or a chain ends, read at start-up - an occupation is still there when the server
        /// comes back.</summary>
        public static void SaveState()
        {
            if (_loading)
                return;
            try
            {
                var held = Chains.Where(c => c.Occupied || c.Displaced.Count > 0 || c.ResumeStage != null)
                    .ToDictionary(c => c.Def.Id, c => c.ResumeStage ?? c.Stage?.Def.Id ?? c.PendingId);
                File.WriteAllText(StatePath, JsonConvert.SerializeObject(held, Formatting.Indented));
            }
            catch (Exception ex)
            {
                log.Warn("Dynamic events: can't save the occupations", ex);
            }
        }

        static void LoadState()
        {
            try
            {
                if (!File.Exists(StatePath))
                    return;
                var held = JsonConvert.DeserializeObject<Dictionary<string, string>>(File.ReadAllText(StatePath));
                foreach (var (id, stage) in held ?? new())
                    if (Chains.FirstOrDefault(c => c.Def.Id == id) is ChainRuntime c && c.Def.Stages.Any(s => s.Id == stage))
                    {
                        c.ResumeStage = stage;
                        Trace($"{c.Def.Title}: still occupied ({stage})");
                    }
            }
            catch (Exception ex)
            {
                log.Warn("Dynamic events: can't read the occupations", ex);
            }
        }

        public static void Trace(string line) => log.Info("Dynamic events: " + line);

        // ---------------------------------------------------------------- what other systems hear (a zone's siege)

        public static event Action<ChainRuntime, StageDef> StageBeginning;
        public static event Action<ChainRuntime, StageDef, bool> StageEnded;
        public static event Action<ChainRuntime, string> ChainEnded;

        internal static void OnStageBeginning(ChainRuntime c, StageDef s) => Hear(() => StageBeginning?.Invoke(c, s));
        internal static void OnStageEnded(ChainRuntime c, StageDef s, bool won) => Hear(() => StageEnded?.Invoke(c, s, won));
        internal static void OnChainEnded(ChainRuntime c, string outcome) => Hear(() => ChainEnded?.Invoke(c, outcome));

        static void Hear(Action a)
        {
            try { a(); }
            catch (Exception ex) { log.Error("Dynamic events: a listener failed", ex); }
        }

        [GameServerStartedEvent]
        public static void OnServerStart(DOLEvent e, object sender, EventArgs args)
        {
            try
            {
                StartedAt = Now;
                _loading = true;
                Load();
                LoadState();
                _loading = false;
                _timer = new ECSGameTimer(null, Tick, 1000);
            }
            catch (Exception ex)
            {
                log.Error("Dynamic events didn't start", ex);
            }
        }

        [GameServerStoppedEvent]
        public static void OnServerStop(DOLEvent e, object sender, EventArgs args)
        {
            _timer?.Stop();
            try { ZoneSiege.Save(); } catch (Exception ex) { log.Warn("Zone sieges: can't save", ex); }
            foreach (ChainRuntime c in Chains)
                c.Stage?.Finish(false);
            Chains.Clear();
        }

        /// <summary>The built-in zone files, then runtime\server\dynamic-events\*.json (a file there replaces the
        /// built-in one for its zone).</summary>
        public static void Load()
        {
            var byZone = new Dictionary<int, ZoneEventsDef>();
            Assembly asm = typeof(DynamicEventManager).Assembly;
            foreach (string res in asm.GetManifestResourceNames().Where(n => n.StartsWith("DynamicEvents.") && n.EndsWith(".json")))
            {
                using var s = new StreamReader(asm.GetManifestResourceStream(res)!, Encoding.UTF8);
                Add(byZone, s.ReadToEnd(), res);
            }
            string dir = Path.Combine(GameServer.Instance.Configuration.RootDirectory, "dynamic-events");
            if (Directory.Exists(dir))
                foreach (string f in Directory.GetFiles(dir, "*.json").OrderBy(f => f))
                    Add(byZone, File.ReadAllText(f, Encoding.UTF8), f);
            Chains.Clear();
            foreach (ZoneEventsDef z in byZone.Values)
            {
                Region region = WorldMgr.GetRegion(z.Region);
                Zone zone = WorldMgr.GetZone((ushort) z.Zone);
                if (region == null || zone == null)
                {
                    log.Warn($"Dynamic events: zone {z.Zone} (region {z.Region}) isn't loaded - its events are off");
                    continue;
                }
                foreach (ChainDef c in z.Chains)
                {
                    c.ZoneDef = z;
                    if (c.Stages.Count == 0)
                        continue;
                    LevelBands.RemapChain(c, (ushort) z.Region, zone);   // the zone level bands
                    c.Start ??= c.Stages[0].Id;
                    Chains.Add(new ChainRuntime(c, region, zone, Now));
                }
            }
            log.Info($"Dynamic events: {Chains.Count} chains in {byZone.Count} zones");
            ZoneSiege.Load(byZone.Values);
        }

        static void Add(Dictionary<int, ZoneEventsDef> byZone, string json, string from)
        {
            try
            {
                var z = JsonConvert.DeserializeObject<ZoneEventsDef>(json);
                if (z != null && z.Zone >= 0 && z.Chains.Count > 0)      // (zone 0 is Camelot Hills)
                    byZone[z.Zone] = z;
            }
            catch (Exception ex)
            {
                log.Error($"Dynamic events: can't read {from}", ex);
            }
        }

        static readonly HashSet<string> _logged = new();

        static void LogOnce(string what, Exception ex)
        {
            if (_logged.Add(what + ex.GetType().Name + ex.TargetSite?.Name))
                log.Error($"Dynamic events: {what} failed (the events carry on)", ex);
        }

        static int Tick(ECSGameTimer timer)
        {
            long now = Now;
            foreach (ChainRuntime c in Chains)
            {
                try
                {
                    c.Tick(now);
                }
                catch (Exception ex)
                {
                    log.Error($"Dynamic event {c.Def.Id} failed - ended", ex);
                    try { c.End("fail", now); } catch { }
                }
            }
            try { ZoneSiege.Tick(now); }
            catch (Exception ex) { log.Error("Zone sieges: tick failed", ex); }
            try { Hostages.Refresh(now); }             // (claude 2026-12-11, bug doc: captured towns) their seat, again
            catch (Exception ex) { LogOnce("captives' poses", ex); }
            // nothing here may throw out of the timer: an exception out of a timer's callback stops it, and every event with
            // it (2026-11-22: a path-only start's wake point threw in the broadcast; no event ran again until a restart)
            try
            {
                if (++_ticks % 2 == 0)
                    Broadcast(now);
            }
            catch (Exception ex) { LogOnce("broadcast", ex); }
            try
            {
                if (_ticks % 5 == 0)
                    BotsAtGivers();
            }
            catch (Exception ex) { LogOnce("bots at givers", ex); }
            return 1000;
        }

        // ---------------------------------------------------------------- the clients

        static void Broadcast(long now)
        {
            var seen = new HashSet<GamePlayer>();
            foreach (GamePlayer p in ClientService.Instance.GetPlayers())
            {
                if (p?.CurrentZone == null || p.ObjectState != GameObject.eObjectState.Active)
                    continue;
                var list = new List<object>();
                foreach (ChainRuntime c in Chains)
                {
                    if (c.Zone != p.CurrentZone || c.Region != p.CurrentRegion)
                        continue;
                    object d;
                    try { d = Describe(c, p, now); }
                    catch (Exception ex) { LogOnce("describing " + c.Def.Id, ex); continue; }
                    if (d != null)
                        list.Add(d);
                }
                if (list.Count == 0 && !_told.Contains(p))
                    continue;
                seen.Add(p);
                if (list.Count > 0)
                    _told.Add(p);
                else
                    _told.Remove(p);
                NewClient.Send(p, Prefix + JsonConvert.SerializeObject(list));
            }
            _told.RemoveWhere(p => !seen.Contains(p) && p.ObjectState != GameObject.eObjectState.Active);
        }

        /// <summary>One chain for one player's client: running (its stage), resting before the next stage, a disturbance
        /// waiting for someone, a giver who would lead you, or how it ended (a little while). Nothing when quiet.</summary>
        static object Describe(ChainRuntime c, GamePlayer p, long now)
        {
            int zone = c.Zone.ID;
            if (c.Stage != null)
            {
                StageRuntime s = c.Stage;
                double dx = p.X - s.Center.X, dy = p.Y - s.Center.Y;
                bool carrying = s.IsCarrying(p), keyed = s.HoldsKey(p);
                // within 60 m of its edge - or still part of it (owner 2026-12-19: "if you're out of range of where the
                // event spawns, that element disappears"): carrying its thing, holding its key, at it in the last 3 minutes
                bool near = Math.Sqrt(dx * dx + dy * dy) <= s.RadiusUnits + 2400 || carrying || keyed
                    || (s.Contributed(p) && c.NearAt.TryGetValue(p, out long at) && now - at < 180_000);
                // carrying a gather-and-deliver stage's things: the marker points to the giver to hand them to
                int carried = s.Carried(p);
                Vector3 mark = carried > 0 && c.Leader != null ? new Vector3(c.Leader.X, c.Leader.Y, c.Leader.Z) : s.Center;
                // where it wants you to go (DynamicEventLead.cs: Safe, the next trail mark, the next broken thing)
                // shown only to those it is for (owner 2026-12-19: "the drop off locations for events should only show up if
                // you've A) Got an item that needs to be dropped off on your person now, or B) for escort events, you're
                // actively participating in it"): a carry's drop-off to the one carrying, the rest to those taking part
                var goal = s.Def.Type == "carry" ? (carrying ? s.Goal() : null) : s.Contributed(p) ? s.Goal() : null;
                string objective = carried > 0 ? $"Bring what you carry ({carried}) to {c.Leader.Name}"
                    : carrying && goal is { } cg ? $"Bring it to {cg.label}!"
                    : keyed ? "You have a cage key - unlock a cage with it!" : s.Def.Objective;
                return new
                {
                    id = c.Def.Id, title = c.Def.Title, stage = s.Def.Name, kind = s.Def.Type, objective,
                    line = s.ProgressLine, progress = Math.Round(s.Progress, 3), time_left = s.TimeLeft,
                    x = Math.Round(c.ZoneMetresX(mark.X), 1), y = Math.Round(c.ZoneMetresY(mark.Y), 1),
                    r = s.Def.Radius, zone, levels = c.Def.Levels, near, state = s.Def.Type == "occupy" ? "occupied" : "active",
                    goal = goal is { } g && near ? new
                    {
                        x = Math.Round(c.ZoneMetresX(g.at.X), 1), y = Math.Round(c.ZoneMetresY(g.at.Y), 1), z = Math.Round(g.at.Z / 40.0, 1),
                        label = g.label, mine = carrying
                    } : null
                };
            }
            if (c.PendingId != null)
            {
                StageDef next = c.Def.Stages.First(st => st.Id == c.PendingId);
                Vector3 at = next.Center != null ? c.ToWorld(next.Center, false)
                    : c.Leader != null ? new Vector3(c.Leader.X, c.Leader.Y, c.Leader.Z) : c.WakePoint;
                double dx = p.X - at.X, dy = p.Y - at.Y;
                return new
                {
                    id = c.Def.Id, title = c.Def.Title, stage = next.Name, objective = next.Objective, line = "Catch your breath",
                    time_left = (int) Math.Max(0, (c.PendingAt - now) / 1000), x = Math.Round(c.ZoneMetresX(at.X), 1),
                    y = Math.Round(c.ZoneMetresY(at.Y), 1), r = next.Radius, zone, levels = c.Def.Levels,
                    near = Math.Sqrt(dx * dx + dy * dy) <= next.Radius * 40 + 4000, state = "next"
                };
            }
            if (c.Dormant)
            {
                Vector3 w = c.WakePoint;
                return new
                {
                    id = c.Def.Id, title = c.Def.Title, hint = c.Def.When?.Hint ?? c.Def.Hint, x = Math.Round(c.ZoneMetresX(w.X), 1),
                    y = Math.Round(c.ZoneMetresY(w.Y), 1), r = c.WakeUnits / 40, zone, levels = c.Def.Levels, state = "dormant"
                };
            }
            if (c.Def.Giver != null && c.Leader != null && now >= c.GiverReadyAt)
                return new
                {
                    id = c.Def.Id, title = c.Def.Title, giver = c.Giver.Name, hint = $"{c.Giver.Name} is looking for help",
                    x = Math.Round(c.ZoneMetresX(c.Giver.X), 1), y = Math.Round(c.ZoneMetresY(c.Giver.Y), 1), r = 0,
                    zone, levels = c.Def.Levels, state = "giver"
                };
            if (now < c.LastOutcomeUntil)
                return new { id = c.Def.Id, title = c.Def.Title, state = c.LastOutcome, zone };
            return null;
        }

        // ---------------------------------------------------------------- bots

        static readonly Dictionary<ChainRuntime, Dictionary<GameBot, long>> _botsAt = new();
        public const int BotsPerEvent = 6;

        /// <summary>Somewhere an autonomous bot can help (owner 2026-11-02: "bots should seek out events ... and want the
        /// rewards"): a running event, one resting between stages, a disturbance or a giver waiting, within about a zone
        /// (1.6 km) in the bot's region, that the bot is not too low for and that hasn't its fill of bots already. Gives
        /// where to go and what to fight there (its current monsters).</summary>
        public static bool TryBotTarget(GameBot bot, out BotEventTarget target)
        {
            target = null;
            if (bot?.CurrentRegion == null || Chains.Count == 0)
                return false;
            // Bots think on several threads at once and all of them count themselves in here: unlocked, two writing
            // together broke the dictionary, and every bot that looked for a camp near that event failed its goal
            // until the event was over (2026-11-15: 64 "Autonomous goal execution failed" in 13 minutes).
            lock (_botsAt)
                return TryBotTargetLocked(bot, out target);
        }

        static readonly System.Collections.Concurrent.ConcurrentDictionary<GameBot, long> _bossWait = new();

        /// <summary>A boss stage with fewer than three others (people there, and bots already sent) besides this bot.</summary>
        static bool BossShortHanded(ChainRuntime c, GameBot bot, int sent)
        {
            if (c.Stage?.Def.Type != "boss" || c.Stage.Boss is not { IsAlive: true } boss)
                return false;
            int there = c.PeopleNear(new Point3D(boss.X, boss.Y, boss.Z), Math.Max(1500, c.Stage.RadiusUnits * 1.5)).Count(p => p != bot);
            return there + sent < HardcoreBotPolicy.BossCrewOthers;
        }

        static bool TryBotTargetLocked(GameBot bot, out BotEventTarget target)
        {
            target = null;
            long now = Now;
            ChainRuntime best = null;
            double bestD = double.MaxValue;
            Vector3 bestAt = default;
            foreach (ChainRuntime c in Chains)
            {
                if (c.Region != bot.CurrentRegion || c.Def.Levels == null || bot.Level < c.Def.BotMinLevel ||
                    !HardcoreBotPolicy.EventLevelOk(bot.Level, c.Def.Levels[0], Hardcore.On))
                    continue;
                Vector3 at;
                if (c.Stage != null)
                    at = c.Stage.Center;
                else if (c.PendingId != null || c.Dormant)
                    at = c.Leader != null ? new Vector3(c.Leader.X, c.Leader.Y, c.Leader.Z) : c.WakePoint;
                else if (c.Def.Giver != null && c.Leader != null && now >= c.GiverReadyAt)
                    at = new Vector3(c.Giver.X, c.Giver.Y, c.Giver.Z);
                else
                    continue;
                var mine = _botsAt.TryGetValue(c, out var m) ? m : _botsAt[c] = new Dictionary<GameBot, long>();
                foreach (GameBot old in mine.Where(kv => kv.Value < now || !kv.Key.IsAlive).Select(kv => kv.Key).ToList())
                    mine.Remove(old);
                if (mine.Count >= (c.Def.Bots > 0 ? c.Def.Bots : BotsPerEvent) && !mine.ContainsKey(bot))
                    continue;
                // a mortal bot doesn't walk into a boss fight that hasn't enough hands - counting the bots already
                // on their way (owner 2026-12-02)
                if (Hardcore.On && !mine.ContainsKey(bot) && BossShortHanded(c, bot, mine.Count))
                    continue;
                // nor into any of it alone while still young for it: grouped, a few levels past its lowest, or with two
                // others there or on their way (claude 2026-12-20, HardcoreBotPolicy.EventCompanyOk)
                if (Hardcore.On && !mine.ContainsKey(bot) && bot.Level < c.Def.Levels[0] + 3)
                {
                    Vector3 here = c.Stage != null ? c.Stage.Center : at;
                    int others = c.PeopleNear(new Point3D((int) here.X, (int) here.Y, (int) here.Z), 3000).Count(p => p != bot) + mine.Count;
                    if (!HardcoreBotPolicy.EventCompanyOk(true, bot.Group?.MemberCount ?? 1, others))
                        continue;
                }
                double dx = bot.X - at.X, dy = bot.Y - at.Y, d = Math.Sqrt(dx * dx + dy * dy);
                // a siege's chains (an island assault, its raids) call from anywhere in the region, and come first
                // (owner's plan: "bots start heading for the staging camp")
                double eff = c.Def.Manual ? d / 4 : d;
                if ((!c.Def.Manual && d > 65000) || eff >= bestD)
                    continue;
                best = c;
                bestD = eff;
                bestAt = BotWaypoint?.Invoke(c, bot) ?? at;
            }
            if (best == null)
                return false;
            if (!_botsAt[best].ContainsKey(bot))
                Trace($"{bot.Name} (level {bot.Level}) sets out to help with {best.Def.Title}");
            _botsAt[best][bot] = now + 10 * 60_000;
            target = new BotEventTarget(best.Def.Id, best.Def.Title, CurrentMonster(best), best.Zone.Description,
                best.Region.ID, (int) bestAt.X, (int) bestAt.Y, (int) bestAt.Z, best);
            return true;
        }

        /// <summary>Where a bot helping a chain should be now and what it should fight (owner 2026-11-02: a bot "left just
        /// before the last event ... during one of the resting period. They might need a bit more awareness that events
        /// have stages"). False when the chain is over: the bot may go. While it runs - a stage, the rest between
        /// stages, a march - the bot stays with it: the stage's spot (or the giver), the nearest of its monsters.</summary>
        public static bool BotEventFocus(string chainId, GameBot bot, out Vector3 at, out GameNPC foe, out string doing)
        {
            at = default;
            foe = null;
            doing = "";
            ChainRuntime c = Chains.FirstOrDefault(x => x.Def.Id == chainId);
            if (c == null || bot == null || c.Region != bot.CurrentRegion)
                return false;
            long now = Now;
            if (c.Stage != null)
            {
                at = c.Def.Giver != null && c.Leader != null && c.Stage.Def.Type is "escort" or "defend"
                    ? new Vector3(c.Leader.X, c.Leader.Y, c.Leader.Z) : c.Stage.Center;
                try
                {
                    foe = c.Stage.Spawned.ToArray().Where(n => n != null && n.IsEnemy && n.IsAlive &&
                            n.ObjectState == GameObject.eObjectState.Active && bot.IsWithinRadius(n, 3000))
                        .OrderBy(n => n.GetDistanceTo(bot)).FirstOrDefault();
                }
                catch (Exception e) when (e is IndexOutOfRangeException or ArgumentException or InvalidOperationException)
                {
                    foe = null;   // the stage's monsters changed under this bot's thread: it looks again next think
                }
                doing = $"{c.Def.Title}: {c.Stage.Def.Objective}";
                // (claude 2026-12-18, DynamicEventMarks.cs) a stage done at places: with nobody to fight near, go to the
                // place to work (a cage, a beacon, a drop); a carrier runs for home whatever is about
                if (c.Stage.BotGoal(bot) is Vector3 goal)
                {
                    bool carrying = c.Stage.IsCarrying(bot);
                    if (carrying || foe == null || !bot.IsWithinRadius(foe, 900))
                    {
                        at = goal;
                        if (carrying)
                            foe = null;
                    }
                }
            }
            else if (c.PendingId != null)
            {
                StageDef next = c.Def.Stages.First(st => st.Id == c.PendingId);
                at = c.Leader != null ? new Vector3(c.Leader.X, c.Leader.Y, c.Leader.Z)
                    : next.Center != null ? c.ToWorld(next.Center, false) : c.WakePoint;
                doing = $"{c.Def.Title}: resting before {next.Name}";
            }
            else if (c.Dormant)
            {
                at = c.WakePoint;
                doing = $"{c.Def.Title}: looking into the disturbance";
            }
            else if (c.Def.Giver != null && c.Leader != null && now >= c.GiverReadyAt)
            {
                at = new Vector3(c.Giver.X, c.Giver.Y, c.Giver.Z);
                doing = $"{c.Def.Title}: going to {c.Giver.Name}";
            }
            else
                return false;
            // a mortal bot waits back from a boss until three others are there with it, a while, then goes
            // (owner 2026-12-02: "Safer events")
            if (Hardcore.On && c.Stage?.Def.Type == "boss" && c.Stage.Boss is { IsAlive: true } boss)
            {
                if (BossShortHanded(c, bot, 0) && !(bot.InCombat && bot.TargetObject == boss))
                {
                    long since = _bossWait.GetOrAdd(bot, now);
                    if (now - since > HardcoreBotPolicy.BossWaitMs)
                    {
                        _bossWait.TryRemove(bot, out _);
                        lock (_botsAt)
                            if (_botsAt.TryGetValue(c, out var gone))
                                gone.Remove(bot);
                        return false;
                    }
                    Vector3 mid = c.Stage.Center;
                    Vector2 away = new(bot.X - mid.X, bot.Y - mid.Y);
                    if (away.LengthSquared() < 1f)
                        away = new Vector2(1, 0);
                    away = Vector2.Normalize(away) * (float)Math.Max(1200, c.Stage.RadiusUnits * 1.6);
                    at = new Vector3(mid.X + away.X, mid.Y + away.Y, mid.Z);
                    foe = null;
                    doing = $"{c.Def.Title}: waiting for more hands before {boss.Name}";
                }
                else
                    _bossWait.TryRemove(bot, out _);
            }
            if (BotWaypoint?.Invoke(c, bot) is Vector3 way)
            {
                // across the water first (a siege's island): to the roane at the shore, fighting only what's on the way
                at = way;
                if (foe != null && !bot.IsWithinRadius(foe, 1500))
                    foe = null;
                doing = $"{c.Def.Title}: going to the roane ferry";
            }
            if (_botsAt.TryGetValue(c, out var mine))
                mine[bot] = now + 10 * 60_000;                  // still with it
            return true;
        }

        /// <summary>Where a bot must go first for a chain, if not to its place (a siege: the ferry on the shore while
        /// the fight is on an island the bot isn't on). Set by ZoneSiege.</summary>
        public static Func<ChainRuntime, GameBot, Vector3?> BotWaypoint;

        /// <summary>The bots helping a chain now.</summary>
        public static List<GameBot> BotsWith(ChainRuntime c)
        {
            lock (_botsAt)
            {
                long now = Now;
                return _botsAt.TryGetValue(c, out var mine)
                    ? mine.Where(kv => kv.Value >= now && kv.Key.IsAlive && kv.Key.ObjectState == GameObject.eObjectState.Active).Select(kv => kv.Key).ToList()
                    : new List<GameBot>();
            }
        }

        /// <summary>A bot sent to a waiting giver that has got there takes them up on it.</summary>
        static void BotsAtGivers()
        {
            foreach (ChainRuntime c in Chains)
            {
                if (c.Def.Giver == null || c.Active || c.Leader == null || !_botsAt.TryGetValue(c, out var mine))
                    continue;
                GameBot here = mine.Keys.FirstOrDefault(b => b.IsAlive && b.CurrentRegion == c.Region && b.IsWithinRadius(c.Giver, 600));
                if (here != null)
                    c.BotAccepts(here);
            }
        }

        /// <summary>What a bot should fight at a chain now: its stage's monsters (the boss, a wave, a cull's first kind),
        /// else its first stage's.</summary>
        static string CurrentMonster(ChainRuntime c)
        {
            StageDef s = c.Stage?.Def ?? c.Def.Stages.FirstOrDefault(st => st.Id == (c.PendingId ?? c.Def.Start));
            if (s == null)
                return "";
            return s.Type switch
            {
                "boss" => s.Boss?.Name ?? "",
                "defend" => s.Waves?.Mobs.FirstOrDefault()?.Name ?? "",
                "escort" => s.Ambushes.SelectMany(a => a.Mobs).FirstOrDefault()?.Name ?? "",
                _ => s.Mobs.FirstOrDefault()?.Name ?? ""
            };
        }
    }

    public sealed record BotEventTarget(string Id, string Title, string MonsterName, string ZoneName, ushort RegionId,
        int X, int Y, int Z, ChainRuntime Chain);

    [CmdAttribute("&events", ePrivLevel.Player,
        "Dynamic events in your zone",
        "/events - the events window: this zone's events, to start, wake or stop (testing)",
        "/events list - what's happening in this zone, in the chat",
        "/events start <id> [stage] - start an event now, at a stage if given (testing)",
        "/events stop <id> - end an event now (testing)",
        "/events wake <id> - make it a disturbance now, waiting for someone to come near (testing)")]
    public class DynamicEventsCommandHandler : Commands.AbstractCommandHandler, Commands.ICommandHandler
    {
        public void OnCommand(GameClient client, string[] args)
        {
            GamePlayer p = client.Player;
            if (p == null)
                return;
            var here = DynamicEventManager.Chains.Where(c => c.Zone == p.CurrentZone).ToList();
            if (args.Length >= 3 && args[1] == "wake")
            {
                ChainRuntime w = DynamicEventManager.Chains.FirstOrDefault(x => x.Def.Id.Equals(args[2], StringComparison.OrdinalIgnoreCase));
                if (w == null || w.Active || w.Def.Giver != null) { DisplayMessage(client, $"Can't wake {args[2]} now."); return; }
                w.Dormant = true;
                DisplayMessage(client, $"{w.Def.Title}: waiting for someone to come near.");
                return;
            }
            if (args.Length >= 3 && (args[1] == "start" || args[1] == "stop"))
            {
                ChainRuntime c = DynamicEventManager.Chains.FirstOrDefault(x => x.Def.Id.Equals(args[2], StringComparison.OrdinalIgnoreCase));
                if (c == null) { DisplayMessage(client, $"No event called {args[2]}."); return; }
                long now = Environment.TickCount64;
                if (args[1] == "start")
                {
                    if (c.Active) { DisplayMessage(client, $"{c.Def.Title} is already running."); return; }
                    // (a stage id after the event's: start there - testing a chain's later stages)
                    string from = args.Length >= 4 && c.Def.Stages.Any(st => st.Id == args[3]) ? args[3] : c.Def.Start;
                    c.Begin(from, now);
                }
                else
                {
                    if (!c.Active && !c.Dormant) { DisplayMessage(client, $"{c.Def.Title} isn't running."); return; }
                    c.End("fail", now);
                }
                DisplayMessage(client, $"{c.Def.Title}: {(args[1] == "start" ? "started" : "stopped")}.");
                return;
            }
            if (args.Length < 2 || args[1] == "window")
            {
                // (owner 2026-11-02: "a window that comes up when I type /events where I can just click on an event and
                // spawn it in the region I'm in") - the new client opens it from this line (game/ui/events_window.gd)
                long t = Environment.TickCount64;
                var rows = here.Select(c => new
                {
                    id = c.Def.Id, title = c.Def.Title, levels = c.Def.Levels, giver = c.Def.Giver?.Name ?? "",
                    stages = c.Def.Stages.Count,
                    state = c.Stage != null ? "running: " + c.Stage.Def.Name
                        : c.PendingId != null ? "resting"
                        : c.Dormant ? "disturbance"
                        : c.Def.Giver != null ? (c.Leader != null && t >= c.GiverReadyAt ? "giver waiting" : "giver resting")
                        : $"quiet ({Math.Max(0, (c.NextStart - t) / 60000)} min)",
                    active = c.Active
                }).ToList();
                NewClient.Send(p, "#EVL|" + JsonConvert.SerializeObject(new { zone = p.CurrentZone?.Description ?? "", events = rows }));
                return;
            }
            if (here.Count == 0) { DisplayMessage(client, "No events in this zone."); return; }
            foreach (ChainRuntime c in here)
            {
                long now = Environment.TickCount64;
                string state = c.Stage != null ? $"{c.Stage.Def.Name} - {c.Stage.Def.Objective} ({c.Stage.ProgressLine}, {c.Stage.TimeLeft} s left)"
                    : c.PendingId != null ? $"resting before the next stage ({Math.Max(0, (c.PendingAt - now) / 1000)} s)"
                    : c.Dormant ? $"a disturbance - waiting for someone to come near"
                    : c.Def.Giver != null ? (c.Leader != null && now >= c.GiverReadyAt ? $"{c.Giver.Name} is looking for help" : "the giver is resting")
                    : $"quiet (next in about {Math.Max(0, (c.NextStart - now) / 60000)} min)";
                DisplayMessage(client, $"{c.Def.Title} [{c.Def.Id}]: {state}");
            }
        }
    }
}
