using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Numerics;
using DOL.Database;
using DOL.Events;
using DOL.GS.PacketHandler;
using DOL.GS.DynamicEvents;
using DOL.Logging;

namespace DOL.GS;

/// <summary>
/// Treasure chests (owner 2026-11-11): 30 to a zone in the outdoor PvE zones, out of towns. Open one (use it) for loot at
/// your level, coin (ten times a monster's drop of that level) and some experience (about half a bubble). One chest in a
/// hundred is trapped: a burst of fire that kills everyone close by (never in the Hardcore world). An opened chest is
/// gone; its place fills again somewhere else in the zone after 1 to 4 hours. Bots open the chests they come across.
/// Chests appear zone by zone over the first minutes after a start (the spots are found on the navigation mesh).
///
/// Where (owner 2026-12-03: "weigh spawning in monster camps highest, and if not there (or if one is already there)
/// spawn in other places on the map, maybe near other features (like groves, standing stones, structures, etc) just
/// never in towns or cities"): a chest goes first to one of the zone's built camps that has none (ZoneBuilds.Camps -
/// among its tents, a few steps from its centre), then to a feature (a ruin, a standing stone, a tower, a hut, a
/// story's scene: feature_spots.json and ZoneBuilds.Scenes), then anywhere near the zone's monsters as before (a ridge,
/// a coast). Never two in a camp, never two within 1,500 units, never in a town.
///
/// What (owner 2026-12-03: "chests have fine quality or greater, never anything shoddy"): a piece for your class -
/// armour 45%, a weapon 25%, jewellery 20%, a cloak 10% - made over by the loot overhaul (LootOverhaul.Apply: its tier's
/// word, look and dye) with Fine as the floor; a harder area (the monsters round it, Danger) rolls the tier again and
/// may hold a second piece; a potion of any kind (PotionDrops) and now and then a dye.
///
/// An event won (owner 2026-12-03: "when an event completes successfully, a chest spawns, so the player can loot it for
/// the reward, rather than just putting it in the inventory"): PlaceReward sets a reward chest where the last stage was
/// won; each who earned a medal opens it once for their share - a piece of gear (a gold medal rolls its tier twice more,
/// silver once), a potion now and then, and the event's own items they won.
/// </summary>
public static class TreasureChests
{
    private static readonly Logger Log = LoggerManager.Create(typeof(TreasureChests));

    public const int PerZone = 30;
    public const ushort Model = 1596;                         // objects.csv: Treasure Chest
    public const int TrapOneIn = 100;
    public const ushort TrapRadius = 350;
    public const ushort TrapEffect = 11116;                   // a ring of fire (the client's spell effect)
    public const ushort OpenRange = 300;
    public const ushort BotReach = 450;                       // a bot passing this close opens it
    public const float TownMargin = 1500;
    public const int Apart = 1500;                            // never two chests this close
    public static readonly TimeSpan RespawnMin = TimeSpan.FromHours(1);
    public static readonly TimeSpan RespawnMax = TimeSpan.FromHours(4);

    /// <summary>How often a chest goes to a camp, a feature or anywhere else (each of those that has room).</summary>
    public const int CampWeight = 60, FeatureWeight = 25, ElsewhereWeight = 15;

    private sealed class Place
    {
        public string Id;
        public Vector3 At;
        public int R;
        public sbyte Danger;
    }

    private sealed class ZoneState
    {
        public Zone Zone;
        public List<WorldFeatureSpots.Spot> Pool = [];
        public List<sbyte> Danger = [];                        // each pool spot's area: its monsters' usual con
        public List<Place> Camps = [];                         // the zone's built camps
        public List<Place> Features = [];                      // its landmarks and scenes
        public int Level;                                      // the zone's typical monster level
        public readonly List<TreasureChest> Live = [];
        public readonly List<long> Pending = [];               // ticks when an opened chest's place fills again
    }

    private static readonly List<ZoneState> Zones = [];
    private static readonly Queue<Zone> ToPrepare = new();
    private static readonly ConcurrentQueue<ZoneState> Ready = new();      // pools found on a worker, to stock
    private static readonly List<RewardChest> Rewards = [];
    private static int _slice;
    private static long _startedAt;
    private static readonly object Sync = new();
    private static readonly Random Rng = new();

    [GameServerStartedEvent]
    public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
    {
        try
        {
            foreach (Zone zone in WorldFeatureSpots.OutdoorPveZones())
                ToPrepare.Enqueue(zone);
            Log.Info($"TREASURE chests: {ToPrepare.Count} zones to stock ({PerZone} each): " +
                     string.Join(", ", ToPrepare.Select(z => z.Description)));
            _startedAt = GameLoop.GameLoopTime;
            _ = new ECSGameTimer(null, Tick, 2_000);
        }
        catch (Exception exception)
        {
            Log.Error("Treasure chests failed to start", exception);
        }
    }

    private static int Tick(ECSGameTimer timer)
    {
        try
        {
            long now = GameLoop.GameLoopTime;
            // a zone a tick, once the zone builds stand (their camps are where chests go first; three minutes at most):
            // its monsters read here, its spots found on a worker, its chests placed when they are ready
            if (ToPrepare.Count > 0 && (ZoneBuilds.Done || now - _startedAt > 180_000))
                Prepare(ToPrepare.Dequeue());
            if (Ready.TryDequeue(out ZoneState ready))
            {
                lock (Sync)
                    Zones.Add(ready);
                for (int i = 0; i < PerZone; i++)
                    SpawnOne(ready);
                Log.Info($"TREASURE {ready.Zone.Description}: {ready.Live.Count(c => c.Where?.StartsWith("camp") == true)} in camps, " +
                         $"{ready.Live.Count(c => c.Where?.StartsWith("feature") == true)} by features, " +
                         $"{ready.Live.Count(c => c.Where == "elsewhere")} elsewhere ({ready.Camps.Count} camps, {ready.Features.Count} features)");
            }
            ZoneState[] zones;
            lock (Sync)
                zones = Zones.ToArray();
            // a fifth of the zones a tick (each every 10 s): refills, and bots passing a chest
            _slice = (_slice + 1) % 5;
            lock (Sync)
            for (int zi = _slice; zi < zones.Length; zi += 5)
            {
                ZoneState z = zones[zi];
                z.Live.RemoveAll(c => c.ObjectState != GameObject.eObjectState.Active && !c.Opened);
                for (int k = z.Pending.Count - 1; k >= 0; k--)
                {
                    if (now < z.Pending[k])
                        continue;
                    z.Pending.RemoveAt(k);
                    SpawnOne(z);
                }
                foreach (TreasureChest chest in z.Live.ToArray())
                {
                    if (chest.Opened || chest.ObjectState != GameObject.eObjectState.Active)
                        continue;
                    foreach (GameNPC n in chest.GetNPCsInRadius(BotReach))
                    {
                        if (n is GameBot bot && bot.IsAutonomousWorldBot && !bot.IsTemporaryGroupHelper && bot.IsAlive &&
                            !bot.InCombat && bot.ObjectState == GameObject.eObjectState.Active)
                        {
                            Open(chest, bot);
                            break;
                        }
                    }
                }
            }
            // the events' reward chests: gone when everyone has had their share, or after a while
            lock (Sync)
                foreach (RewardChest r in Rewards.ToArray())
                    if (r.ObjectState != GameObject.eObjectState.Active || now >= r.Until || r.AllTaken)
                    {
                        if (r.ObjectState == GameObject.eObjectState.Active)
                            r.RemoveFromWorld();
                        Rewards.Remove(r);
                    }
        }
        catch (Exception exception)
        {
            Log.Error("Treasure chest tick failed", exception);
        }
        return 2_000;
    }

    private static void Prepare(Zone zone)
    {
        var z = new ZoneState { Zone = zone };
        GameNPC[] mobs = zone.GetNPCsOfZone(eRealm.None).Where(n => n != null && n.Level > 0 && n is not GameBot).ToArray();
        z.Level = mobs.Length == 0 ? 10 : (int)Math.Round(mobs.Select(n => (double)n.Level).OrderBy(l => l).ElementAt(mobs.Length / 2));
        System.Numerics.Vector3[] camps = WorldFeatureSpots.CampsOf(zone);
        // the monsters' cons where they stand (read here, on the game loop): a spot's danger is its neighbours'
        (Vector3 Pos, sbyte Tier)[] tiers = zone.GetNPCsOfZone(eRealm.None)
            .Where(n => n != null && n.Level > 0 && n is not GameBot && (n.Flags & GameNPC.eFlags.PEACE) == 0 && !MonsterTiers.IsNamed(n.Name))
            .Select(n => (new Vector3(n.SpawnPoint.X, n.SpawnPoint.Y, n.SpawnPoint.Z), MonsterTiers.Tier(n)))
            .Where(t => t.Item2 != MonsterTiers.None && t.Item2 != MonsterTiers.Unset).ToArray();
        Region region = zone.ZoneRegion;
        // its built camps, and its features: the landmarks of the client's map (feature_spots.json) and the builds' scenes
        foreach (ZoneBuilds.BuiltPlace c in ZoneBuilds.Camps(zone.ID))
            if (region != null && !WorldFeatureSpots.NearTown(region, c.At.X, c.At.Y, 1000))
                z.Camps.Add(new Place { Id = "camp " + c.Id, At = c.At, R = c.R, Danger = Danger(c.At, tiers) });
        foreach (ZoneBuilds.BuiltPlace sc in ZoneBuilds.Scenes(zone.ID))
            if (region != null && !WorldFeatureSpots.NearTown(region, sc.At.X, sc.At.Y, TownMargin))
                z.Features.Add(new Place { Id = "feature " + sc.Id, At = sc.At, R = sc.R, Danger = Danger(sc.At, tiers) });
        foreach (var (x, y, h, name) in FeatureSpots(zone.ID))
        {
            var at = new Vector3(zone.XOffset + x * 40, zone.YOffset + y * 40, h * 40);
            if (region == null || WorldFeatureSpots.NearTown(region, at.X, at.Y, TownMargin))
                continue;
            if (zone.Waterlevel > 0 && at.Z < zone.Waterlevel + 10)
                continue;
            z.Features.Add(new Place { Id = "feature " + name, At = at, R = 300, Danger = Danger(at, tiers) });
        }
        int seed = Rng.Next();
        System.Threading.Tasks.Task.Run(() =>
        {
            try
            {
                // the rest: near monster spawns (owner 2026-11-22) - a ridge or a coast now and then, the wild only when
                // the zone has too few camps to fill
                List<WorldFeatureSpots.Spot> spots = WorldFeatureSpots.Sample(zone, 160, TownMargin, new Random(seed), camps);
                int campSpots = spots.Count(s => s.Kind == WorldFeatureSpots.Kind.Camp);
                foreach (WorldFeatureSpots.Spot s in spots)
                {
                    int copies = Copies(s.Kind, campSpots);
                    sbyte danger = Danger(s.Pos, tiers);
                    for (int c = 0; c < copies; c++)
                    {
                        z.Pool.Add(s);
                        z.Danger.Add(danger);
                    }
                }
                if (z.Pool.Count == 0 && z.Camps.Count == 0 && z.Features.Count == 0)
                    return;
                Ready.Enqueue(z);
            }
            catch (Exception exception)
            {
                Log.Warn($"Treasure spots for {zone.Description}: {exception.Message}");
            }
        });
    }

    private static Dictionary<int, List<(float X, float Y, float H, string Name)>> _features;

    /// <summary>The landmarks a zone's chests may stand by (gameutils/data/feature_spots.json, built from the client's
    /// zone fixtures: ruins, standing stones, towers, huts, camps of tents ...; metres in the zone).</summary>
    public static List<(float X, float Y, float H, string Name)> FeatureSpots(int zone)
    {
        if (_features == null)
        {
            var all = new Dictionary<int, List<(float, float, float, string)>>();
            try
            {
                using var s = typeof(TreasureChests).Assembly.GetManifestResourceStream("FeatureSpots.json");
                if (s != null)
                {
                    using var doc = System.Text.Json.JsonDocument.Parse(s);
                    foreach (var zp in doc.RootElement.GetProperty("zones").EnumerateObject())
                    {
                        var list = new List<(float, float, float, string)>();
                        foreach (var p in zp.Value.EnumerateArray())
                            list.Add((p[0].GetSingle(), p[1].GetSingle(), p[2].GetSingle(), p[3].GetString()));
                        all[int.Parse(zp.Name)] = list;
                    }
                }
            }
            catch (Exception exception)
            {
                Log.Warn($"Treasure feature spots: {exception.Message}");
            }
            _features = all;
        }
        return _features.TryGetValue(zone, out var l) ? l : [];
    }

    /// <summary>How many times a spot goes in the pool: camps (near monster spawns) eight times, ridges and coasts once,
    /// the wild only in a zone with fewer camp spots than chests.</summary>
    public static int Copies(WorldFeatureSpots.Kind kind, int campSpots) => kind switch
    {
        WorldFeatureSpots.Kind.Camp => 8,
        WorldFeatureSpots.Kind.Wild => campSpots >= PerZone ? 0 : 1,
        _ => 1,
    };

    public const float DangerRadius = 2000;                   // the monsters within 50 m make an area's danger

    /// <summary>A spot's danger: the usual con (the median) of the monsters spawning within DangerRadius of it, named ones
    /// aside; blue when there are none.</summary>
    public static sbyte Danger(Vector3 at, (Vector3 Pos, sbyte Tier)[] tiers)
    {
        var near = tiers.Where(t => (t.Pos.X - at.X) * (t.Pos.X - at.X) + (t.Pos.Y - at.Y) * (t.Pos.Y - at.Y) < DangerRadius * DangerRadius)
            .Select(t => t.Tier).OrderBy(t => t).ToList();
        return near.Count == 0 ? MonsterTiers.Blue : near[near.Count / 2];
    }

    /// <summary>What a chest's area adds (owner 2026-11-22: "harder areas get a better chance at better loot"): coin and
    /// experience times Coin, a second piece ExtraPct times in a hundred, the tier rolled ExtraRolls more times (the best
    /// kept) and never below Floor. Blue and below: Fine at least, one roll.</summary>
    public static (double Coin, int ExtraPct, int ExtraRolls, LootOverhaul.Tier Floor) Bonus(sbyte danger) => danger switch
    {
        >= MonsterTiers.Red => (1.75, 50, 2, LootOverhaul.Tier.Superior),
        MonsterTiers.Orange => (1.45, 30, 2, LootOverhaul.Tier.Fine),
        MonsterTiers.Yellow => (1.2, 15, 1, LootOverhaul.Tier.Fine),
        _ => (1.0, 0, 0, LootOverhaul.Tier.Fine),
    };

    /// <summary>A potion's chance in a hundred in a chest of this danger (any kind: PotionDrops).</summary>
    public static int PotionPct(sbyte danger) => 30 + 5 * Math.Max(0, (int) danger);

    public const int DyePct = 8;

    private static bool FarFromOthers(ZoneState z, float x, float y) =>
        !z.Live.Any(c => c.ObjectState == GameObject.eObjectState.Active &&
                         (long)(c.X - x) * (c.X - x) + (long)(c.Y - y) * (c.Y - y) < (long) Apart * Apart);

    /// <summary>A walkable spot `from`..`to` units round a place (the navigation mesh), out of the water.</summary>
    private static Vector3? Around(Zone zone, Vector3 c, int from, int to)
    {
        IPathfindingMgr nav = PathfindingProvider.Instance;
        for (int i = 0; i < 6; i++)
        {
            Vector3? p = null;
            if (nav.IsAvailable && nav.HasNavmesh(zone))
            {
                Vector3? floor = nav.GetClosestPoint(zone, c, 400, 400, 800, nav.DefaultFilters);
                if (floor.HasValue)
                    p = nav.GetRandomPoint(zone, floor.Value, to, nav.DefaultFilters);
            }
            if (!p.HasValue)
                continue;
            float d = Vector2.Distance(new Vector2(p.Value.X, p.Value.Y), new Vector2(c.X, c.Y));
            if (d < from || d > to + 50)
                continue;
            if (zone.Waterlevel > 0 && p.Value.Z < zone.Waterlevel + 10)
                continue;
            return p;
        }
        return null;
    }

    private static void SpawnOne(ZoneState z)
    {
        for (int attempt = 0; attempt < 12; attempt++)
        {
            // which kind of place: a camp with no chest first, then a feature, then anywhere near the monsters
            var freeCamps = z.Camps.Where(c => !z.Live.Any(l => l.ObjectState == GameObject.eObjectState.Active &&
                Vector2.Distance(new Vector2(l.X, l.Y), new Vector2(c.At.X, c.At.Y)) < c.R + 800) && FarFromOthers(z, c.At.X, c.At.Y)).ToList();
            var freeFeatures = z.Features.Where(f => FarFromOthers(z, f.At.X, f.At.Y)).ToList();
            int wc = freeCamps.Count > 0 ? CampWeight : 0, wf = freeFeatures.Count > 0 ? FeatureWeight : 0, we = z.Pool.Count > 0 ? ElsewhereWeight : 0;
            if (wc + wf + we == 0)
                break;
            int r = Rng.Next(wc + wf + we);
            Vector3? at = null;
            sbyte danger = MonsterTiers.Blue;
            string where;
            if (r < wc)
            {
                Place c = freeCamps[Rng.Next(freeCamps.Count)];
                at = Around(z.Zone, c.At, 80, Math.Clamp(c.R / 2, 200, 450));      // among its tents
                danger = c.Danger;
                where = c.Id;
            }
            else if (r < wc + wf)
            {
                Place f = freeFeatures[Rng.Next(freeFeatures.Count)];
                at = Around(z.Zone, f.At, 120, 400);                              // beside it, not inside it
                danger = f.Danger;
                where = f.Id;
            }
            else
            {
                int i = Rng.Next(z.Pool.Count);
                at = z.Pool[i].Pos;
                danger = i < z.Danger.Count ? z.Danger[i] : MonsterTiers.Blue;
                where = "elsewhere";
            }
            if (at is not Vector3 v || !FarFromOthers(z, v.X, v.Y) ||
                z.Zone.ZoneRegion != null && WorldFeatureSpots.NearTown(z.Zone.ZoneRegion, v.X, v.Y, 1000))
                continue;
            var chest = new TreasureChest(z.Level, Rng.Next(TrapOneIn) == 0)
            {
                Danger = danger, Where = where,
                X = (int)v.X, Y = (int)v.Y, Z = (int)v.Z, Heading = (ushort)Rng.Next(4096),
                CurrentRegionID = z.Zone.ZoneRegion.ID,
            };
            if (!chest.AddToWorld())
                continue;
            chest.State = z;
            z.Live.Add(chest);
            return;
        }
        z.Pending.Add(GameLoop.GameLoopTime + 10 * 60_000);         // (no room just now: try again in a while)
    }

    /// <summary>A treasure map read (LootUses): a chest placed at one of the zone's spots 1,500 to 9,000 units from you
    /// (never trapped); null when the zone has no spots (a town, a dungeon, a zone not stocked yet).</summary>
    public static TreasureChest PlaceForMap(GamePlayer p)
    {
        ZoneState z;
        lock (Sync)
            z = Zones.FirstOrDefault(s => s.Zone == p.CurrentZone);
        if (z == null || z.Pool.Count == 0)
            return null;
        for (int attempt = 0; attempt < 40; attempt++)
        {
            int i = Rng.Next(z.Pool.Count);
            WorldFeatureSpots.Spot s = z.Pool[i];
            long d2 = (long)(s.Pos.X - p.X) * (long)(s.Pos.X - p.X) + (long)(s.Pos.Y - p.Y) * (long)(s.Pos.Y - p.Y);
            if (d2 < 1500L * 1500 || d2 > 9000L * 9000)
                continue;
            var chest = new TreasureChest(z.Level, false)
            {
                Danger = i < z.Danger.Count ? z.Danger[i] : MonsterTiers.Blue, Where = "map",
                X = (int)s.Pos.X, Y = (int)s.Pos.Y, Z = (int)s.Pos.Z, Heading = (ushort)Rng.Next(4096),
                CurrentRegionID = z.Zone.ZoneRegion.ID,
            };
            if (!chest.AddToWorld())
                continue;
            return chest;                                            // (yours: not the zone's thirty, and no refill once opened)
        }
        return null;
    }

    // ---------------------------------------------------------------- opening one

    /// <summary>`who` opens the chest: the trap, or the loot. True when it opened.</summary>
    public static bool Open(TreasureChest chest, GameLiving who)
    {
        lock (chest.OpenLock)
        {
            if (chest.Opened || chest.ObjectState != GameObject.eObjectState.Active)
                return false;
            chest.Opened = true;
        }
        chest.RemoveFromWorld();
        if (chest.State is ZoneState z)
        {
            lock (Sync)
            {
                z.Live.Remove(chest);
                long wait = (long)(RespawnMin.TotalMilliseconds + Rng.NextDouble() * (RespawnMax - RespawnMin).TotalMilliseconds);
                z.Pending.Add(GameLoop.GameLoopTime + wait);
            }
        }
        // (owner 2026-12-02: "while it's funny in the standard server, it's probably too unfair in hardcore to get killed
        // by a treasure chest" - the Hardcore world's chests are never trapped)
        if (chest.Trapped && !Hardcore.On)
        {
            Spring(chest, who);
            return true;
        }
        (int level, double scale) = LevelFor(who.Level, chest.ZoneLevel);
        var (coin, extraPct, extraRolls, floor) = Bonus(chest.Danger);
        Give(who, new Roll(level, scale * coin, floor, extraRolls, extraPct, PotionPct(chest.Danger), DyePct, true), "the chest");
        if (who is GameBot bot)
            Log.Info($"TREASURE opened by bot {bot.Name} level={bot.Level} chestLevel={level} at {chest.Where}");
        return true;
    }

    private static void Spring(TreasureChest chest, GameLiving opener)
    {
        Log.Info($"TREASURE trap sprung by {opener.Name} region={chest.CurrentRegionID} at {chest.X},{chest.Y}");
        var victims = new List<GameLiving> { opener };
        foreach (GamePlayer p in WorldMgr.GetPlayersCloseToSpot(chest.CurrentRegionID, chest.X, chest.Y, chest.Z, TrapRadius))
            if (!victims.Contains(p)) victims.Add(p);
        foreach (GameNPC n in WorldMgr.GetNPCsCloseToSpot(chest.CurrentRegionID, chest.X, chest.Y, chest.Z, TrapRadius))
            if (n is GameBot && !victims.Contains(n)) victims.Add(n);
        foreach (GameLiving v in victims.Where(v => v.IsAlive))
        {
            foreach (GamePlayer viewer in v.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                viewer.Out.SendSpellEffectAnimation(v, v, TrapEffect, 0, false, 1);
            if (v is GamePlayer vp)
                vp.Out.SendMessage("The chest was trapped! A burst of fire engulfs you!", eChatType.CT_YouWereHit, eChatLoc.CL_SystemWindow);
            v.TakeDamage(chest, eDamageType.Heat, v.Health + v.MaxHealth, 0);
        }
    }

    /// <summary>The chest's level for `who`: always just above theirs, wherever it is (owner 2026-11-20 bugs doc: "loot
    /// that drops for you should be at level no matter where you get it, not based on zone. Includes chests"). A chest
    /// in a zone harder than you still pays a quarter more coin and experience (risk vs reward). scale: what the coin
    /// and experience are worth against a chest of their own level.</summary>
    public static (int Level, double Scale) LevelFor(int playerLevel, int zoneLevel)
    {
        playerLevel = Math.Clamp(playerLevel, 1, 50);
        zoneLevel = Math.Clamp(zoneLevel, 1, 50);
        return (Math.Min(50, playerLevel + 1), playerLevel < zoneLevel - 2 ? 1.25 : 1.0);
    }

    public static long CoinFor(int level, double scale, Random rng)
    {
        int lvl = Math.Max(1, level + 1);
        double mob = (2 + lvl * lvl * lvl / 8.0) * 1.25 * ServerProperties.Properties.MONEY_DROP;   // a monster's average drop
        return Math.Max(1, (long)(mob * 10 * scale * (0.75 + rng.NextDouble() * 0.5)));
    }

    public static long ExperienceFor(long nextLevelXp, long thisLevelXp, double scale, Random rng)
    {
        double bubble = Math.Max(0, nextLevelXp - thisLevelXp) / 10.0;
        return (long)(bubble * (0.3 + rng.NextDouble() * 0.4) * scale);   // about half a bubble
    }

    /// <summary>What a chest holds for one opener: the level of its loot, coin and experience (Scale; none when CoinXp is
    /// off), the gear's tier Floor and ExtraRolls, a second piece SecondPct, a potion PotionPct and a dye DyePct times in
    /// a hundred.</summary>
    public readonly record struct Roll(int Level, double Scale, LootOverhaul.Tier Floor, int ExtraRolls, int SecondPct, int PotionPct,
        int DyePct, bool CoinXp);

    /// <summary>What kind of piece a chest holds (owner 2026-12-03, the chest changes: armour 45, weapon 25, jewellery 20,
    /// cloak 10 in a hundred).</summary>
    public enum Piece { Armour, Weapon, Jewel, Cloak }

    public static Piece PieceFor(int roll) => roll < 45 ? Piece.Armour : roll < 70 ? Piece.Weapon : roll < 90 ? Piece.Jewel : Piece.Cloak;

    private static readonly int[] ArmorSlots =
        [(int)eInventorySlot.HeadArmor, (int)eInventorySlot.HandsArmor, (int)eInventorySlot.FeetArmor,
         (int)eInventorySlot.TorsoArmor, (int)eInventorySlot.LegsArmor, (int)eInventorySlot.ArmsArmor];

    private static readonly int[] JewelSlots =
        [(int)eInventorySlot.Jewelry, (int)eInventorySlot.Neck, (int)eInventorySlot.Waist, (int)eInventorySlot.LeftBracer,
         (int)eInventorySlot.LeftRing];

    /// <summary>Opens a chest's share for `who`: gear, maybe a second piece, maybe a potion and a dye, any `extras` (an
    /// event's own items), and coin and experience when the roll has them. Players get it in their bags (on the ground
    /// when full), bots wear what's better.</summary>
    public static void Give(GameLiving who, Roll roll, string from, IEnumerable<DbItemTemplate> extras = null)
    {
        long coin = roll.CoinXp ? CoinFor(roll.Level, roll.Scale, Rng) : 0;
        var gear = new List<DbItemTemplate>();
        if (Gear(who, roll.Level, roll.Floor, roll.ExtraRolls) is DbItemTemplate g1)
            gear.Add(g1);
        if (Rng.Next(100) < roll.SecondPct && Gear(who, roll.Level, roll.Floor, roll.ExtraRolls) is DbItemTemplate g2)
            gear.Add(g2);
        if (who is GamePlayer player)
        {
            player.Out.SendMessage($"You open {from}!", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            foreach (DbItemTemplate t in gear.Concat(extras ?? Enumerable.Empty<DbItemTemplate>()))
                Hand(player, t, 1);
            if (Rng.Next(100) < roll.PotionPct && PotionDrops.Random() is DbItemTemplate potion)
                Hand(player, potion, 1);
            if (Rng.Next(100) < roll.DyePct && LootOverhaul.PickDye(0, roll.Level) is DbItemTemplate dye)
                Hand(player, dye, 1);
            if (coin > 0)
            {
                player.AddMoney(coin, "You find {0} in the chest.");
                LootFeed.Money(player, coin);
            }
            long xp = roll.CoinXp ? ExperienceFor(player.ExperienceForNextLevel, player.ExperienceForCurrentLevel, roll.Scale, Rng) : 0;
            if (xp > 0 && player.Level < 50)
                player.GainExperience(eXPSource.Other, xp);
            return;
        }
        if (who is GameBot bot && bot.IsAutonomousWorldBot)
        {
            if (coin > 0)
                AutonomousBotEconomy.AddMoney(bot.DatabaseID, coin);
            foreach (DbItemTemplate t in gear)
            {
                if (bot.Inventory == null)
                    break;
                DbInventoryItem item = GameInventoryItem.Create(t);
                if (bot.Inventory.AddItem(eInventorySlot.FirstEmptyBackpack, item))
                {
                    AutonomousBotEconomy.MarkInventoryChanged(bot);
                    try { AutonomousBotEconomy.TryEquipOwnedUpgrade(bot, item, "treasure"); }
                    catch (Exception) { /* kept in the backpack */ }
                }
            }
            long xp = roll.CoinXp ? ExperienceFor(GamePlayer.GetExperienceAmountForLevel(bot.Level), GamePlayer.GetExperienceAmountForLevel(bot.Level - 1), roll.Scale, Rng) : 0;
            if (xp > 0)
                bot.GainExperience(new GainedExperienceEventArgs(xp, 0, 0, 0, 0, 0, false, false, eXPSource.Other));
            bot.MarkAutonomousStateDirty();
            AutonomousBotStatusPersistence.Queue(bot, true);
            if (bot.PersistentRecord != null)
                bot.PersistentRecord.Activity = "Found a treasure chest";
            if (Rng.Next(3) == 0)
                bot.Say(Rng.Next(3) switch { 0 => "Ha! Treasure!", 1 => "Now what have we here...", _ => "A lucky find, this." });
        }
    }

    /// <summary>An item into the player's bags (a stack where it stacks), on the ground when they're full.</summary>
    private static void Hand(GamePlayer p, DbItemTemplate t, int count)
    {
        DbInventoryItem item = GameInventoryItem.Create(t);
        bool got = t.IsStackable || t.MaxCount > 1
            ? p.Inventory.AddTemplate(item, count, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack)
            : p.Inventory.AddItem(eInventorySlot.FirstEmptyBackpack, item);
        if (!got)
        {
            p.CreateItemOnTheGround(item);
            p.Out.SendMessage($"Your bags are full - {item.Name} is on the ground at your feet.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
        }
        else
            p.Out.SendMessage($"You find {item.Name}.", eChatType.CT_Loot, eChatLoc.CL_SystemWindow);
        LootFeed.Item(p, t, count);
    }

    /// <summary>A piece for `who`'s class at the chest's level - armour, a weapon, jewellery or a cloak (PieceFor) - made
    /// over by the loot overhaul from `floor` up (its word, its look, maybe a dye or a proc), a Legendary one its own name
    /// and its owner's extra lines.</summary>
    public static DbItemTemplate Gear(GameLiving who, int level, LootOverhaul.Tier floor, int extraRolls)
    {
        try
        {
            var cls = (eCharacterClass)(who is GamePlayer p ? p.CharacterClass.ID : who is GameBot b ? b.CharacterClass.ID : 0);
            eRealm realm = who.Realm is eRealm.Albion or eRealm.Midgard or eRealm.Hibernia ? who.Realm : eRealm.Albion;
            byte lvl = (byte)Math.Clamp(level, 1, 51);
            eObjectType type;
            eInventorySlot slot;
            switch (PieceFor(Rng.Next(100)))
            {
                case Piece.Weapon:
                    type = realm switch
                    {
                        eRealm.Midgard => GeneratedUniqueItem.GetMidgardWeapon(cls),
                        eRealm.Hibernia => GeneratedUniqueItem.GetHiberniaWeapon(cls),
                        _ => GeneratedUniqueItem.GetAlbionWeapon(cls),
                    };
                    slot = GeneratedUniqueItem.GenerateItemType(type);
                    break;
                case Piece.Jewel:
                    type = eObjectType.Magical;
                    slot = (eInventorySlot)JewelSlots[Rng.Next(JewelSlots.Length)];
                    break;
                case Piece.Cloak:
                    type = eObjectType.Magical;
                    slot = eInventorySlot.Cloak;
                    break;
                default:
                    type = realm switch
                    {
                        eRealm.Midgard => GeneratedUniqueItem.GetMidgardArmorType(cls, lvl),
                        eRealm.Hibernia => GeneratedUniqueItem.GetHiberniaArmorType(cls, lvl),
                        _ => GeneratedUniqueItem.GetAlbionArmorType(cls, lvl),
                    };
                    slot = (eInventorySlot)ArmorSlots[Rng.Next(ArmorSlots.Length)];
                    break;
            }
            var g = new GeneratedUniqueItem(false, realm, cls, lvl, type, slot);
            GamePlayer taker = who as GamePlayer;
            LootOverhaul.Tier tier = LootOverhaul.Apply(g, taker, floor, extraRolls);
            if (tier == LootOverhaul.Tier.Legendary)
                LootUses.MaybeHeirloom(g);
            g.Condition = g.MaxCondition;
            g.Durability = g.MaxDurability;
            g.AllowAdd = true;          // kept with the item (a rolled one-off is never written without it: the chests'
                                        // armour came back "(blank item)" after a restart - owner 2026-11-14)
            DbItemTemplate t = g;
            if (taker != null && SpecialLoot.IsSpecial(g))
                t = SpecialLoot.Enrich(g, taker, "Found in a treasure chest.", addProc: false);
            return t;
        }
        catch (Exception exception)
        {
            Log.Warn($"Treasure gear for {who.Name}: {exception.Message}");
            return null;
        }
    }

    // ---------------------------------------------------------------- an event's reward chest

    /// <summary>One person's share of an event's chest: their best medal (1 bronze .. 3 gold) and the event items they won.</summary>
    public sealed class Share
    {
        public int Tier;
        public readonly List<string> Items = [];
        public bool Taken;
    }

    public const int RewardMinutes = 10;

    /// <summary>An event's chest where its last stage was won, for everyone with a share: each opens it once. Bots take
    /// theirs as it appears; the players are told it's there. Gone once all have had theirs, or after RewardMinutes.</summary>
    public static RewardChest PlaceReward(Zone zone, Vector3 at, string title, Dictionary<GameLiving, Share> shares)
    {
        try
        {
            if (zone?.ZoneRegion == null || shares == null || shares.Count == 0)
                return null;
            Vector3 v = Around(zone, at, 0, 150) ?? at;
            var chest = new RewardChest(title, shares)
            {
                X = (int) v.X, Y = (int) v.Y, Z = (int) v.Z, Heading = (ushort) Rng.Next(4096), CurrentRegionID = zone.ZoneRegion.ID,
                Until = GameLoop.GameLoopTime + RewardMinutes * 60_000L,
            };
            if (!chest.AddToWorld())
                return null;
            lock (Sync)
                Rewards.Add(chest);
            // its column of light (owner 2026-12-07, Bugs & Fixes: "have it also have a large light pillar so it's easier
            // to see. Sometimes it spawns in an area you don't expect") - "#BEAM|oid|5", the client's tall gold pillar,
            // to whoever has a share and whoever is about
            var told = new HashSet<GamePlayer>(shares.Keys.OfType<GamePlayer>());
            foreach (GamePlayer near in chest.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                told.Add(near);
            foreach (GamePlayer p in told)
                NewClient.Send(p, $"#BEAM|{chest.ObjectID}|5");
            foreach (var (who, share) in shares)
            {
                if (who is GameBot bot)
                    chest.Take(bot);
                else if (who is GamePlayer p)
                    p.Out.SendMessage($"{title}: a reward chest stands where the fight was won - open it for your share ({RewardMinutes} minutes).",
                        eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            }
            return chest;
        }
        catch (Exception exception)
        {
            Log.Error($"Reward chest for {title}", exception);
            return null;
        }
    }

    /// <summary>What a medal's share holds: gear at your level, Fine at least, a gold medal's tier rolled twice more and
    /// silver's once, a gold medal's second piece one time in four, a potion and a dye now and then.</summary>
    public static Roll RewardRoll(int level, int tier) =>
        new(Math.Clamp(level, 1, 50), 1.0, LootOverhaul.Tier.Fine, tier >= 3 ? 2 : tier == 2 ? 1 : 0, tier >= 3 ? 25 : 0, 40, 10, false);
}

/// <summary>A treasure chest in the world: use it to open it (TreasureChests).</summary>
public class TreasureChest : GameStaticItem
{
    public int ZoneLevel { get; }
    public sbyte Danger { get; init; } = MonsterTiers.Blue;    // its area (TreasureChests.Danger): better loot when harder
    public bool Trapped { get; }
    public bool Opened { get; set; }
    public object State { get; set; }
    public string Where { get; init; }                          // "camp <id>", "feature <name>", "elsewhere", "map"
    public readonly object OpenLock = new();

    public TreasureChest(int zoneLevel, bool trapped)
    {
        ZoneLevel = zoneLevel;
        Trapped = trapped;
        Model = TreasureChests.Model;
        Name = "Treasure Chest";
        LoadedFromScript = true;
    }

    public override bool Interact(GamePlayer player)
    {
        if (!base.Interact(player))
            return false;
        if (!player.IsAlive)
            return false;
        if (!IsWithinRadius(player, TreasureChests.OpenRange))
        {
            player.Out.SendMessage("You are too far away to open the chest.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return false;
        }
        return TreasureChests.Open(this, player);
    }
}

/// <summary>An event's reward chest (TreasureChests.PlaceReward): each who earned a share opens it once.</summary>
public class RewardChest : GameStaticItem
{
    public string Title { get; }
    public long Until { get; init; }
    private readonly Dictionary<GameLiving, TreasureChests.Share> _shares;
    private readonly object _lock = new();

    public RewardChest(string title, Dictionary<GameLiving, TreasureChests.Share> shares)
    {
        Title = title;
        _shares = new Dictionary<GameLiving, TreasureChests.Share>(shares);
        Model = TreasureChests.Model;
        Name = "Reward Chest";
        LoadedFromScript = true;
    }

    public bool AllTaken
    {
        get { lock (_lock) return _shares.Values.All(s => s.Taken); }
    }

    public override bool Interact(GamePlayer player)
    {
        if (!base.Interact(player) || !player.IsAlive)
            return false;
        if (!IsWithinRadius(player, TreasureChests.OpenRange))
        {
            player.Out.SendMessage("You are too far away to open the chest.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return false;
        }
        return Take(player);
    }

    /// <summary>`who` takes their share: true when there was one.</summary>
    public bool Take(GameLiving who)
    {
        TreasureChests.Share share;
        lock (_lock)
        {
            if (!_shares.TryGetValue(who, out share) || share.Taken)
                share = null;
            else
                share.Taken = true;
        }
        if (share == null)
        {
            if (who is GamePlayer np)
                np.Out.SendMessage($"There is nothing in it for you - only those who fought for {Title} have a share.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return false;
        }
        var extras = new List<DbItemTemplate>();
        if (who is GamePlayer p)
            foreach (string id in share.Items)
                if (StageRuntime.ItemAtLevel(id, p.Level) is DbItemTemplate tpl)
                    extras.Add(SpecialLoot.Enrich(tpl, p, Title));   // ToA stats, a proc, a glow, for their class
        TreasureChests.Give(who, TreasureChests.RewardRoll(who.Level, share.Tier), $"the reward chest of {Title}", extras);
        return true;
    }
}
