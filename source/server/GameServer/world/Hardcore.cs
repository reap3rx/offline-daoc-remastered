using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using DOL.AI.Brain;
using DOL.Database;
using DOL.Database.Attributes;
using DOL.Events;
using DOL.GS.Commands;
using DOL.GS.PacketHandler;
using DOL.GS.Spells;
using OfflineDaoc.Population;

namespace DOL.GS;

/// <summary>
/// The Hardcore world (owner 2026-11-30): a world of its own (the launcher's WORLD switch makes it, with its own save and
/// roster - DbServerProperty "hardcore_world" = True marks it), where everyone is mortal, players and bots alike.
///   - A death isn't the end at once: the spirit lingers for two minutes (WindowSeconds) - it can't speak or act; anyone
///     who can raise the dead may bring it back (bots that can come to raise the fallen when it's safe: BotBrain); the
///     player can let go sooner (the death panel's Release my spirit, /hc release). Brought back: resurrection sickness
///     (the Draught of Restoration cures it) and Death's Shadow for an hour (nothing cures it) - a second death in that
///     hour is final at once.
///   - The spirit gone, the character is fallen: a grave (level 10 and up: gravestone, monument, tomb or mausoleum by
///     level and achievements) or a plaque on the memorial wall (Graveyard). A fallen player walks the graveyard as a
///     ghost - unseen, slow, silent, reading graves, never leaving it - until the character is deleted. A fallen bot
///     is gone; a newcomer of its class arrives at level 1 in its place. A companion falls too (a new one can be found).
///   - /bs death [companion]: undoes a death the game's fault caused; twice in seven days ends that character's
///     Hardcore achievements. A crash or lost connection never kills: an unfinished death resumes when you're back.
/// Nothing here runs in the Standard world.
/// </summary>
public static class Hardcore
{
    public const string Key = "hardcore_world";
    public const int WindowSeconds = 120;
    public const int ShadowMinutes = 60;
    public const int BsPeriodDays = 7;
    public const int IllnessSpell = 2435;

    public static volatile bool On;
    public static DateTime WorldBorn = DateTime.UtcNow;

    private static readonly DOL.Logging.Logger Log = DOL.Logging.LoggerManager.Create(typeof(Hardcore));

    // ---------------------------------------------------------------- start

    [ScriptLoadedEvent]
    public static void OnScriptLoaded(DOLEvent e, object sender, EventArgs args)
    {
        GameServer.Database.RegisterDataObject(typeof(DbHardcoreLife));
        GameServer.Database.RegisterDataObject(typeof(DbHardcoreFallen));
    }

    [GameServerStartedEvent]
    public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
    {
        try
        {
            DbServerProperty row = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo(Key));
            On = row != null && bool.TryParse(row.Value?.Trim(), out bool v) && v;
            if (!On)
                return;
            DbServerProperty born = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo("hardcore_born"));
            if (born == null)
                GameServer.Database.AddObject(new DbServerProperty { Category = "world", Key = "hardcore_born", DefaultValue = "",
                    Value = DateTime.UtcNow.ToString("O"), Description = "When the Hardcore world was first started." });
            else if (DateTime.TryParse(born.Value, null, System.Globalization.DateTimeStyles.RoundtripKind, out DateTime b))
                WorldBorn = b;
        }
        catch (Exception ex)
        {
            Log.Warn("hardcore: " + ex.Message);
            On = false;
        }
        if (!On)
            return;
        GameEventMgr.AddHandler(GamePlayerEvent.GameEntered, OnEntered);
        GameEventMgr.AddHandler(GamePlayerEvent.Quit, OnQuit);
        Graveyard.Start();
        Gravekeeper.PlaceAll();
        _ = new ECSGameTimer(null, Tick, 1000);
        Log.Info("HARDCORE world: everyone is mortal.");
    }

    // ---------------------------------------------------------------- lives

    private static readonly ConcurrentDictionary<string, DbHardcoreLife> Lives = new();

    public static string KeyOf(GamePlayer p) => "p:" + p.InternalID;
    public static string KeyOf(GameBot b) => b.IsPersonalCompanion && b.Owner != null ? "c:" + b.Owner.InternalID + ":" + b.Name : "b:" + b.DatabaseID;

    public static DbHardcoreLife LifeOf(string key, string name)
    {
        if (Lives.TryGetValue(key, out DbHardcoreLife l))
            return l;
        l = DOLDB<DbHardcoreLife>.SelectObject(DB.Column("LifeKey").IsEqualTo(key));
        if (l == null)
        {
            l = new DbHardcoreLife { LifeKey = key, Name = name ?? "", Born = DateTime.UtcNow };
            GameServer.Database.AddObject(l);
        }
        return Lives.GetOrAdd(key, l);
    }

    public static DbHardcoreLife LifeOf(GamePlayer p) => LifeOf(KeyOf(p), p.Name);
    public static DbHardcoreLife LifeOf(GameBot b) => LifeOf(KeyOf(b), b.Name);

    public static void Save(DbHardcoreLife l)
    {
        try
        {
            l.Dirty = true;
            GameServer.Database.SaveObject(l);
        }
        catch (Exception ex)
        {
            Log.Warn("hardcore life not saved: " + ex.Message);
        }
    }

    /// <summary>Times this character has died (raised or not) - the survival achievements need none.</summary>
    public static int Deaths(GamePlayer p) => On && p != null ? LifeOf(p).Deaths : 0;

    public static bool AchievementsOff(GamePlayer p) => On && p != null && LifeOf(p).AchOff;

    public static bool Shadowed(GameLiving l) =>
        On && l != null && (l is GamePlayer p ? LifeOf(p) : l is GameBot b ? LifeOf(b) : null)?.ShadowUntil > DateTime.UtcNow;

    // ---------------------------------------------------------------- dying

    public sealed class Dying
    {
        public long Start;
        public int Seconds;
        public bool Final, Resumed;
        public string Cause = "", Place = "";
        public bool Rvr;
        public ushort Region, Heading;
        public int X, Y, Z;
        public int Warned = int.MaxValue;
    }

    private static readonly ConcurrentDictionary<GameLiving, Dying> DyingNow = new();
    private static readonly ConcurrentDictionary<GamePlayer, byte> Resuming = new();
    private static readonly ConcurrentDictionary<GamePlayer, byte> Passing = new();

    public static bool IsDying(GameLiving l) => DyingNow.ContainsKey(l);

    private static readonly ConcurrentDictionary<GameLiving, (string Cause, long At)> Harms = new();

    /// <summary>GamePlayer: harm with no one behind it (a fall @fall, drowning @drown, lava @lava), just before it lands -
    /// a death from it is told by it.</summary>
    public static void Harmed(GameLiving l, string cause)
    {
        if (On && l != null)
            Harms[l] = (cause, GameLoop.GameLoopTime);
    }

    private static Dying Capture(GameLiving l, GameObject killer)
    {
        // (owner 2026-12-01: a fall or any death by their own doing reads "felled by their own hands" on the memorial)
        string cause = killer == l ? "@self"
            : killer == null ? (Harms.TryGetValue(l, out var h) && GameLoop.GameLoopTime - h.At < 5000 ? h.Cause : "unknown causes")
            : killer is GameLiving k ? k.GetName(0, false) : killer.Name;
        if (cause.StartsWith("the the ", StringComparison.OrdinalIgnoreCase))
            cause = cause[4..];                              // (a name that has its article already: "the the Summoner")
        bool enemy = killer is GameLiving kl && kl.Realm != eRealm.None && kl.Realm != l.Realm;
        bool frontier = l.CurrentRegion != null && (l.CurrentRegion.IsRvR || GameServer.KeepManager?.GetBattleground(l.CurrentRegionID) != null);
        return new Dying
        {
            Start = GameLoop.GameLoopTime,
            Cause = cause,
            Place = l.CurrentZone?.Description ?? l.CurrentRegion?.Description ?? "somewhere",
            Rvr = enemy || frontier,
            Region = l.CurrentRegionID, X = l.X, Y = l.Y, Z = l.Z, Heading = l.Heading,
        };
    }

    /// <summary>GamePlayer.ProcessDeath: the two minutes begin (or the end, under Death's Shadow).</summary>
    public static void PlayerDied(GamePlayer p, GameObject killer)
    {
        if (!On || p == null)
            return;
        if (Ghosts.ContainsKey(p))
            return;
        DbHardcoreLife life = LifeOf(p);
        bool resumed = Resuming.TryRemove(p, out _);
        Dying d = Capture(p, killer);
        if (resumed)
        {
            d.Resumed = true;
            d.Cause = string.IsNullOrEmpty(life.LingerCause) ? d.Cause : life.LingerCause;
            d.Place = string.IsNullOrEmpty(life.LingerPlace) ? d.Place : life.LingerPlace;
            d.Rvr = life.LingerRvr;
            d.Seconds = Math.Clamp(life.LingerLeft, 30, WindowSeconds);
        }
        else
        {
            life.Deaths++;
            d.Final = life.ShadowUntil > DateTime.UtcNow;
            d.Seconds = d.Final ? 5 : WindowSeconds;
        }
        life.LingerLeft = d.Seconds;
        life.LingerCause = d.Cause;
        life.LingerPlace = d.Place;
        life.LingerRvr = d.Rvr;
        life.LingerRegion = d.Region;
        life.LingerX = d.X;
        life.LingerY = d.Y;
        life.LingerZ = d.Z;
        Save(life);
        DyingNow[p] = d;
        p.StopReleaseTimer();
        p.IsMuted = true;
        NewClient.Send(p, $"#HCDEATH|{d.Seconds}|{(d.Final ? 1 : 0)}|{Clean(d.Cause)}");
        p.Out.SendMessage(d.Final
                ? "Death's Shadow was still on you. There is no coming back this time."
                : $"Your spirit lingers by your body. For {d.Seconds / 60} minutes anyone who can raise the dead may bring you back - " +
                  "or you may let go (Release my spirit). You cannot speak.",
            eChatType.CT_YouDied, eChatLoc.CL_SystemWindow);
    }

    /// <summary>GameBot.ProcessDeath: its two minutes begin.</summary>
    public static void BotDied(GameBot b, GameObject killer)
    {
        if (!On || b == null || !(b.IsAutonomousWorldBot || b.IsPersonalCompanion))
            return;
        DbHardcoreLife life = LifeOf(b);
        life.Deaths++;
        Dying d = Capture(b, killer);
        d.Final = life.ShadowUntil > DateTime.UtcNow;
        d.Seconds = d.Final ? 5 : WindowSeconds;
        Save(life);
        DyingNow[b] = d;
        if (b.IsPersonalCompanion && b.Owner is GamePlayer owner)
            owner.Out.SendMessage(d.Final
                    ? $"{b.Name} has fallen under Death's Shadow - there is no bringing them back."
                    : $"{b.Name} has fallen! Help them up or raise them within two minutes, or they are gone for good.",
                eChatType.CT_Important, eChatLoc.CL_SystemWindow);
    }

    /// <summary>GameBot.HandleDeathRecovery in the Hardcore world: the corpse waits for a raise (3000: ask again) until
    /// its spirit passes (0: the timer is done).</summary>
    public static int BotCorpse(GameBot b)
    {
        if (b.IsAlive)
            return 0;
        if (!(b.IsAutonomousWorldBot || b.IsPersonalCompanion))
            return -1;                                  // (a passing helper: its own ways)
        if (DyingNow.ContainsKey(b))
            return 3000;
        if (LifeOf(b).Fallen)
            return 0;                                   // (its spirit has passed: it is being taken away)
        BotDied(b, null);
        return 3000;
    }

    /// <summary>GamePlayer.Release: a lingering spirit isn't released the old way.</summary>
    public static bool BlocksRelease(GamePlayer p)
    {
        if (!On || p == null || Passing.ContainsKey(p))
            return false;
        if (DyingNow.ContainsKey(p))
        {
            p.Out.SendMessage("Your spirit lingers. Wait to be raised - or let go: Release my spirit (/hc release).", eChatType.CT_System, eChatLoc.CL_SystemWindow);
            return true;
        }
        return Ghosts.ContainsKey(p);
    }

    /// <summary>Raised (GamePlayer.OnRevive, GameBot.OnResurrectedBy): sickness and Death's Shadow.</summary>
    public static void Revived(GameLiving l, GameLiving by = null)
    {
        if (!On || l == null || !DyingNow.TryRemove(l, out Dying d))
            return;
        bool bs = BsRevive.TryRemove(l, out _);
        DbHardcoreLife life = l is GamePlayer p0 ? LifeOf(p0) : l is GameBot b0 ? LifeOf(b0) : null;
        if (life != null)
        {
            life.LingerLeft = 0;
            if (!bs)
                life.ShadowUntil = DateTime.UtcNow.AddMinutes(ShadowMinutes);
            Save(life);
        }
        if (l is GamePlayer p)
        {
            p.IsMuted = p.Client?.Account?.IsMuted ?? false;
            NewClient.Send(p, "#HCDEATH|0");
            if (!bs)
            {
                ShowShadow(p, life);
                Sicken(p);
                Achievements.Count(p, "hc_raised");
                p.Out.SendMessage($"You are back among the living - but Death has your scent. For an hour, another death is final.",
                    eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            }
        }
        else if (l is GameBot b && b.IsPersonalCompanion && b.Owner is GamePlayer owner && !bs)
            owner.Out.SendMessage($"{b.Name} is back - but under Death's Shadow for an hour: another fall would be the last.",
                eChatType.CT_Important, eChatLoc.CL_SystemWindow);
        if (by is GamePlayer rezzer && rezzer != l)
            Achievements.Count(rezzer, "hc_raise");
    }

    private static void Sicken(GamePlayer p)
    {
        try
        {
            if (EffectListService.GetEffectOnTarget(p, eEffect.ResurrectionIllness) != null)
                return;
            SpellLine line = SkillBase.GetSpellLine(GlobalSpellsLines.Realm_Spells);
            Spell s = line == null ? null : SkillBase.FindSpell(IllnessSpell, line);
            if (s != null)
                ScriptMgr.CreateSpellHandler(p, s, line)?.StartSpell(p);
        }
        catch (Exception ex)
        {
            Log.Warn("hardcore sickness: " + ex.Message);
        }
    }

    /// <summary>Death's Shadow on the effects bar (the client's own icon: #FX).</summary>
    public static void ShowShadow(GamePlayer p, DbHardcoreLife life = null)
    {
        life ??= LifeOf(p);
        int left = (int) Math.Max(0, (life.ShadowUntil - DateTime.UtcNow).TotalSeconds);
        NewClient.Send(p, $"#FX|deathshadow|0|{left}|Death's Shadow");
    }

    /// <summary>The Draught of Restoration (LootUses.Restore) cures the sickness here - not Death's Shadow.</summary>
    public static bool CureSickness(GamePlayer p, DbInventoryItem item)
    {
        if (!On)
            return false;
        ECSGameEffect ill = EffectListService.GetEffectOnTarget(p, eEffect.ResurrectionIllness) ??
                            EffectListService.GetEffectOnTarget(p, eEffect.RvrResurrectionIllness);
        if (ill == null)
            return false;
        ill.End();
        p.Inventory.RemoveCountFromStack(item, 1);
        p.Emote(eEmote.Drink);
        p.Out.SendMessage("Warmth runs through you and the sickness lifts. Death's Shadow stays - nothing lifts that but time.",
            eChatType.CT_Spell, eChatLoc.CL_SystemWindow);
        return true;
    }

    // ---------------------------------------------------------------- healers

    private static readonly ConcurrentDictionary<GameLiving, (GameBot Healer, long Until)> Claims = new();

    /// <summary>BotBrain.TryResurrectHardcoreFallen: a corpse of the healer's realm near it whose spirit still lingers, and
    /// safe to reach - no monster about it in a fight or looking for one, no enemy of the realm near. One healer each.</summary>
    public static GameLiving CorpseToRaise(GameBot healer)
    {
        long now = GameLoop.GameLoopTime;
        GameLiving best = null;
        double bestD = double.MaxValue;
        foreach (var (l, d) in DyingNow)
        {
            if (d.Final || l == healer || l.Realm != healer.Realm || l.CurrentRegionID != healer.CurrentRegionID || l.IsAlive)
                continue;
            double dist = healer.GetDistanceTo(l);
            if (dist > 2500 || dist >= bestD)
                continue;
            if (Claims.TryGetValue(l, out var c) && c.Healer != healer && c.Until > now && c.Healer.IsAlive)
                continue;
            if (!SafeAround(l))
                continue;
            best = l;
            bestD = dist;
        }
        if (best != null)
            Claims[best] = (healer, now + 20_000);
        return best;
    }

    private static bool SafeAround(GameLiving corpse)
    {
        foreach (GameNPC n in corpse.GetNPCsInRadius(900))
        {
            if (n == null || !n.IsAlive || n is GameBot || n.Realm == corpse.Realm)
                continue;
            if (n.Realm != eRealm.None || n.InCombat)
                return false;
            if (n.Brain is StandardMobBrain mb && mb.AggroLevel > 0 && corpse.IsWithinRadius(n, mb.AggroRange + 250))
                return false;
        }
        foreach (GamePlayer o in corpse.GetPlayersInRadius(1500))
            if (o.IsAlive && o.Realm != corpse.Realm)
                return false;
        return true;
    }

    // ---------------------------------------------------------------- the tick

    private static long _nextGhostCheck;

    private static int Tick(ECSGameTimer t)
    {
        try
        {
            long now = GameLoop.GameLoopTime;
            foreach (var (l, d) in DyingNow.ToArray())
            {
                if (l.ObjectState != GameObject.eObjectState.Active)
                {
                    DyingNow.TryRemove(l, out _);
                    continue;
                }
                if (l.IsAlive)
                {
                    Revived(l);
                    continue;
                }
                int left = d.Seconds - (int) ((now - d.Start) / 1000);
                if (l is GamePlayer p)
                {
                    foreach (int mark in new[] { 60, 30, 10 })
                        if (left <= mark && d.Warned > mark && d.Seconds > mark)
                        {
                            d.Warned = mark;
                            p.Out.SendMessage($"Your spirit grows faint: {mark} seconds.", eChatType.CT_YouDied, eChatLoc.CL_SystemWindow);
                        }
                    if (left % 10 == 0)
                    {
                        DbHardcoreLife life = LifeOf(p);
                        life.LingerLeft = Math.Max(1, left);
                        Save(life);
                    }
                }
                if (left <= 0)
                    PassOn(l);
            }
            if (now >= _nextGhostCheck)
            {
                _nextGhostCheck = now + 2000;
                foreach (var (p, rec) in Ghosts.ToArray())
                    KeepGhost(p, rec);
            }
        }
        catch (Exception ex)
        {
            Log.Error("hardcore tick", ex);
        }
        return 1000;
    }

    // ---------------------------------------------------------------- passing on

    /// <summary>The spirit goes: a grave (or a plaque), and the fallen's fate.</summary>
    public static void PassOn(GameLiving l)
    {
        if (!DyingNow.TryRemove(l, out Dying d))
            return;
        try
        {
            if (l is GamePlayer p)
                PlayerPasses(p, d);
            else if (l is GameBot b)
                BotPasses(b, d);
        }
        catch (Exception ex)
        {
            Log.Error($"hardcore: {l.Name} passing on", ex);
        }
    }

    private static void PlayerPasses(GamePlayer p, Dying d)
    {
        DbHardcoreLife life = LifeOf(p);
        DbCoreCharacter ch = p.DBCharacter;
        var rec = new DbHardcoreFallen
        {
            Name = p.Name, RaceName = p.RaceName, ClassName = p.CharacterClass?.Name ?? "", Level = p.Level, Realm = (int) p.Realm,
            IsPlayer = true, CharacterId = p.InternalID, Owner = "",
            Created = ch?.CreationDate ?? WorldBorn, Died = DateTime.UtcNow,
            Title = TitleOf(p), AchPoints = (int) Achievements.Points(p), AchCount = Achievements.EarnedCount(p),
            RealmRank = p.RealmLevel / 10 + 1, Cause = d.Cause, Place = d.Place, Rvr = d.Rvr,
            DeathRegion = d.Region, DeathX = d.X, DeathY = d.Y, DeathZ = d.Z,
        };
        Graveyard.Bury(rec);
        life.Fallen = true;
        life.FallenId = rec.FallenId;
        life.LingerLeft = 0;
        Save(life);
        NewClient.Send(p, "#HCDEATH|0");
        string where = rec.Tier == 0 ? "on the memorial wall" : $"in the {Graveyard.GroundName(rec)}";
        foreach (GamePlayer o in ClientService.Instance.GetPlayers())
            if (o != p && o.Realm == p.Realm)
                o.Out.SendMessage($"{p.Name} the level {p.Level} {rec.ClassName} has passed beyond. They are remembered {where}.",
                    eChatType.CT_Important, eChatLoc.CL_SystemWindow);
        p.Out.SendMessage($"Your spirit passes beyond. You are remembered {where}.", eChatType.CT_YouDied, eChatLoc.CL_SystemWindow);
        Ghost(p, rec);
    }

    private static void BotPasses(GameBot b, Dying d)
    {
        DbHardcoreLife life = LifeOf(b);
        GamePlayer owner = b.IsPersonalCompanion ? b.Owner as GamePlayer : null;
        var rec = new DbHardcoreFallen
        {
            Name = b.Name, RaceName = RaceName(b.RaceId), ClassName = b.ClassName ?? "", Level = b.Level, Realm = (int) b.Realm,
            IsPlayer = false, CharacterId = b.IsPersonalCompanion ? "" : b.DatabaseID.ToString(), Owner = owner?.Name ?? "",
            Created = life.Born < WorldBorn ? WorldBorn : life.Born, Died = DateTime.UtcNow,
            Title = SafeBotTitle(b), RealmRank = b.PersistentRecord != null ? (int) (b.PersistentRecord.RealmPoints > 0 ? RankOf(b.PersistentRecord.RealmPoints) : 1) : 1,
            Cause = d.Cause, Place = d.Place, Rvr = d.Rvr, DeathRegion = d.Region, DeathX = d.X, DeathY = d.Y, DeathZ = d.Z,
        };
        Graveyard.Bury(rec);
        life.Fallen = true;
        life.FallenId = rec.FallenId;
        Save(life);
        foreach (GamePlayer o in b.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
            o.Out.SendMessage($"{b.Name}'s spirit passes beyond.", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
        if (owner != null)
        {
            string line = PersonalCompanions.Fall(owner);
            DbHardcoreLife ol = LifeOf(owner);
            ol.CompanionLine = line ?? "";
            ol.CompanionFallenId = rec.FallenId;
            Save(ol);
            owner.Out.SendMessage($"{b.Name} is gone. They are remembered {(rec.Tier == 0 ? "on the memorial wall" : "in the " + Graveyard.GroundName(rec))}. " +
                "In time, someone in your starting town may find you a new companion.", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            return;
        }
        long id = b.DatabaseID;
        OfflineWorldBotRecord old = b.PersistentRecord;
        _ = new ECSGameTimer(null, _ =>
        {
            try
            {
                AutonomousPopulationController.DeleteFallen(id);
            }
            catch (Exception ex)
            {
                Log.Error($"hardcore: removing {b.Name}", ex);
            }
            System.Threading.Tasks.Task.Run(() =>        // (the newcomer's name checks and its row: not on the game loop)
            {
                try
                {
                    Newcomer(old, b);
                }
                catch (Exception ex)
                {
                    Log.Error($"hardcore: replacing {b.Name}", ex);
                }
            });
            return 0;
        }, 200);
    }

    private static double RankOf(long rps)
    {
        // realm rank from realm points (the classic table's shape: rank 1 at 0, rank 10 at ~ 9.1 million)
        double r = 1 + Math.Pow(rps / 25000.0, 1 / 1.75);
        return Math.Clamp(r, 1, 13);
    }

    private static string RaceName(int race)
    {
        try
        {
            return ((eRace) race).ToString();
        }
        catch
        {
            return "";
        }
    }

    private static string TitleOf(GamePlayer p)
    {
        try
        {
            return p.CurrentTitle?.GetValue(p, p) ?? "";
        }
        catch
        {
            return "";
        }
    }

    private static string SafeBotTitle(GameBot b)
    {
        try
        {
            return Achievements.BotTitle(b) ?? "";
        }
        catch
        {
            return "";
        }
    }

    /// <summary>A fallen bot's place taken: a newcomer of its class (the roster keeps its mix), a new name and race, level 1,
    /// arriving as the roster's newcomers do.</summary>
    public static void Newcomer(OfflineWorldBotRecord old, GameBot b)
    {
        var realm = (eRealm) (old?.Realm ?? (int) b.Realm);
        var cls = (eCharacterClass) (old?.ClassId ?? 0);
        if (old == null || !AutonomousBotIdentityGenerator.IsClassAvailable(cls))
            cls = 0;
        eGender g = Random.Shared.Next(2) == 0 ? eGender.Male : eGender.Female;
        AutonomousBotIdentityGenerator.Identity id = null;
        for (int i = 0; i < 12 && id == null; i++)
        {
            var c = cls != 0 ? AutonomousBotIdentityGenerator.GenerateForClass(realm, g, cls, null) : AutonomousBotIdentityGenerator.Generate(realm, g);
            if (c != null && DOLDB<OfflineWorldBotRecord>.SelectObject(DB.Column("Name").IsEqualTo(c.Name)) == null &&
                DOLDB<DbCoreCharacter>.SelectObject(DB.Column("Name").IsEqualTo(c.Name)) == null &&
                DOLDB<DbHardcoreFallen>.SelectObject(DB.Column("Name").IsEqualTo(c.Name)) == null)
                id = c;
        }
        if (id == null)
        {
            Log.Warn($"hardcore: no name for {b.Name}'s newcomer");
            return;
        }
        string now = DateTime.UtcNow.ToString("O");
        var rec = new OfflineWorldBotRecord
        {
            Name = id.Name, Realm = (int) id.Realm, ClassId = (int) id.CharacterClass, ClassName = id.CharacterClass.ToString(),
            RaceId = (int) id.Race, RaceName = id.Race.ToString(), Gender = (int) id.Gender, Level = 1,
            ZoneName = "", Activity = "Not yet arrived", IsOnline = false, IsAlive = true, LastUpdateUtc = now, Health = 1,
            CurrentGoal = "Not yet arrived", ObjectiveProgress = "Arrives when the starting zones have room",
            LastMeaningfulProgressUtc = now, PersonaJson = BotPersona.Roll(Random.Shared, (int) id.CharacterClass).ToJson(),
            HasArrived = false,
        };
        GameServer.Database.AddObject(rec);
        DbHardcoreLife life = LifeOf("b:" + rec.BotId, rec.Name);
        life.Born = DateTime.UtcNow;
        Save(life);
        Log.Info($"HARDCORE newcomer {rec.Name} ({id.Race} {id.CharacterClass}) takes {b.Name}'s place");
    }

    // ---------------------------------------------------------------- ghosts

    private static readonly ConcurrentDictionary<GamePlayer, DbHardcoreFallen> Ghosts = new();

    public static bool IsGhost(GamePlayer p) => p != null && Ghosts.ContainsKey(p);

    private static readonly ConcurrentDictionary<GamePlayer, long> Told = new();

    /// <summary>A ghost does nothing but walk and read (Ryan, 25 Dec 2026: "I awoke in the graveyard but it seemed that I could
    /// still act"): no spell, skill, style, swing, bow, ward, item or thing picked up. Asked wherever one of those begins; true:
    /// it doesn't. A game master's ghost is no different here.</summary>
    public static bool GhostStops(GameLiving l, bool tell = true)
    {
        if (!On || l is not GamePlayer p || !Ghosts.ContainsKey(p))
            return false;
        long now = GameLoop.GameLoopTime;
        if (tell && (!Told.TryGetValue(p, out long at) || now - at > 3000))
        {
            Told[p] = now;
            p.Out.SendMessage("The dead can only read the graves.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
        }
        return true;
    }

    /// <summary>What a class was in the middle of when it died doesn't go into the grave with it.</summary>
    private static void LetGo(GamePlayer p)
    {
        try
        {
            p.StopCurrentSpellcast();
            p.attackComponent.StopAttack();
            ActionCombat.SetGuard(p, false);
            ManaShield.Set(p, false);
            Brands.Rest(p);
            Echoes.Rest(p);
            Geasa.Rest(p);
            Banneret.Rest(p);
            Hammers.Rest(p);
            Chambers.Rest(p);
        }
        catch (Exception ex)
        {
            Log.Warn("hardcore, letting go: " + ex.Message);
        }
    }

    /// <summary>Fallen for good (a ghost now, or will be at its next log-in) - not just lingering.</summary>
    public static bool HasFallen(GamePlayer p) => On && p != null && (Ghosts.ContainsKey(p) || LifeOf(p).Fallen);

    /// <summary>The character list's place line for a Hardcore character (PacketLib1104.SendCharacterOverview): "@fallen"
    /// for one whose spirit has passed, "@dying" for one whose spirit still lingers, else null (owner 2026-12-02: "there
    /// needs to be something on the character select screen that indicates the character is dead").</summary>
    public static string OverviewMark(string characterId)
    {
        if (!On || string.IsNullOrEmpty(characterId))
            return null;
        try
        {
            DbHardcoreLife l = Lives.TryGetValue("p:" + characterId, out DbHardcoreLife have) ? have
                : DOLDB<DbHardcoreLife>.SelectObject(DB.Column("LifeKey").IsEqualTo("p:" + characterId));
            if (l == null)
                return null;
            if (l.Fallen)
            {
                DbHardcoreFallen rec = DOLDB<DbHardcoreFallen>.SelectObject(DB.Column("FallenId").IsEqualTo(l.FallenId));
                if (rec != null && !rec.Undone)
                    return "@fallen";
            }
            return l.LingerLeft > 0 ? "@dying" : null;
        }
        catch (Exception ex)
        {
            Log.Warn("hardcore overview: " + ex.Message);
            return null;
        }
    }

    /// <summary>A fallen player rises as a ghost at their grave (or the memorial wall).</summary>
    public static void Ghost(GamePlayer p, DbHardcoreFallen rec)
    {
        Ghosts[p] = rec;
        LetGo(p);
        PersonalCompanions.SendAway(p, true);          // (owner 2026-12-02: the dead walk alone)
        (ushort region, int x, int y, int z, ushort h) = Graveyard.GhostSpot(rec);
        Passing[p] = 0;
        try
        {
            p.StopReleaseTimer();
            if (!p.IsAlive)
            {
                p.TempProperties.SetProperty(GamePlayer.RESURRECT_REZ_SICK_EFFECTIVENESS, 0.0);
                p.Health = p.MaxHealth;
                p.Endurance = p.MaxEndurance;
                p.Mana = p.MaxMana;
                p.UpdatePlayerStatus();
            }
            bool other = p.CurrentRegionID != region;
            if (other)
                p.TempProperties.SetProperty(GamePlayer.RELEASING_PROPERTY, true);
            p.MoveTo(region, x, y, z, h);
            p.Out.SendPlayerRevive(p);
            if (!other)
                p.Notify(GamePlayerEvent.Revive, p);
        }
        finally
        {
            Passing.TryRemove(p, out _);
        }
        p.IsMuted = true;
        _ = new ECSGameTimer(p, _ =>
        {
            if (p.ObjectState != GameObject.eObjectState.Active || !Ghosts.ContainsKey(p))
                return 0;
            p.Stealth(true);
            // everything a death changed on the player's side, told again (owner 2026-12-02: "when you release it still
            // does not let you move around in action camera or with the controller. It does when you log back in"):
            // alive, the death window gone, the speed, the action mode
            NewClient.Send(p, "#HCDEATH|0");
            p.Out.SendPlayerRevive(p);
            p.Out.SendStatusUpdate();
            p.Out.SendUpdateMaxSpeed();
            if (ActionCombat.IsActive(p))
                ActionCombat.Send(p, "mode|1");
            NewClient.Send(p, $"#HCGHOST|1|{rec.FallenId}|{Clean(rec.Name)}");
            p.Out.SendMessage("You walk among the dead now: unseen and unheard. Read the graves; you cannot leave this place.",
                eChatType.CT_YouDied, eChatLoc.CL_SystemWindow);
            return 0;
        }, 2500);
    }

    private static void KeepGhost(GamePlayer p, DbHardcoreFallen rec)
    {
        if (p.ObjectState != GameObject.eObjectState.Active)
        {
            Ghosts.TryRemove(p, out _);
            return;
        }
        p.IsMuted = true;
        if (!Graveyard.Within(rec, p))
        {
            (ushort region, int x, int y, int z, ushort h) = Graveyard.GhostSpot(rec);
            p.MoveTo(region, x, y, z, h);
            p.Out.SendMessage("Something holds you here. You cannot leave the resting place of the dead.", eChatType.CT_YouDied, eChatLoc.CL_SystemWindow);
            return;
        }
        if (p.attackComponent.AttackState)
            p.attackComponent.StopAttack();
        if (p.IsCasting)
            p.StopCurrentSpellcast();
        if (!p.IsStealthed && p.IsAlive)
            p.Stealth(true);
        if (p.TargetObject is GameLiving)
            p.TargetObject = null;
    }

    /// <summary>ScriptMgr.HandleCommand: a lingering spirit or a ghost can do very little.</summary>
    public static bool Refuses(GamePlayer p, string cmd)
    {
        if (!On || p == null || p.Client?.Account?.PrivLevel > (uint) ePrivLevel.Player)
            return false;
        bool ghost = Ghosts.ContainsKey(p);
        if (!ghost && !DyingNow.ContainsKey(p))
            return false;
        cmd = (cmd ?? "").TrimStart('&', '/').ToLowerInvariant();
        if (cmd is "hc" or "bs" or "quit" or "q" or "logout" or "achievements" or "ach" or "played" or "time" or "difficulty" or
            "phenomena" or "rep" or "help" or "commands" or "anon" or "stuck")
            return false;
        p.Out.SendMessage(ghost ? "The dead can only read the graves." : "Your spirit can't do that.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
        return true;
    }

    // ---------------------------------------------------------------- comings and goings

    private static void OnEntered(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is not GamePlayer p)
            return;
        NewClient.Send(p, "#HCWORLD|1");
        DbHardcoreLife life;
        try
        {
            Lives.TryRemove(KeyOf(p), out _);
            life = LifeOf(p);
        }
        catch (Exception ex)
        {
            Log.Warn("hardcore login: " + ex.Message);
            return;
        }
        _ = new ECSGameTimer(p, _ =>
        {
            if (p.ObjectState != GameObject.eObjectState.Active)
                return 0;
            if (life.Fallen)
            {
                DbHardcoreFallen rec = DOLDB<DbHardcoreFallen>.SelectObject(DB.Column("FallenId").IsEqualTo(life.FallenId));
                if (rec != null && !rec.Undone)
                {
                    Ghost(p, rec);
                    return 0;
                }
                life.Fallen = false;
                Save(life);
            }
            if (life.LingerLeft > 0)
            {
                // a death the world went dark in the middle of (a crash, a lost connection): it goes on where it stopped
                Resuming[p] = 0;
                p.MoveTo((ushort) life.LingerRegion, life.LingerX, life.LingerY, life.LingerZ, p.Heading);
                p.Out.SendMessage("You return to the moment of your death. Your spirit still lingers.", eChatType.CT_YouDied, eChatLoc.CL_SystemWindow);
                _ = new ECSGameTimer(p, _ =>
                {
                    if (p.ObjectState == GameObject.eObjectState.Active && p.IsAlive)
                    {
                        p.Health = 0;
                        p.Die(null);
                    }
                    return 0;
                }, 2500);
                return 0;
            }
            if (life.ShadowUntil > DateTime.UtcNow)
                ShowShadow(p, life);
            return 0;
        }, 3000);
    }

    private static void OnQuit(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is not GamePlayer p)
            return;
        if (DyingNow.TryRemove(p, out Dying d))
        {
            // the spirit waits for you to come back (LingerLeft kept): no one dies of a closed window
            DbHardcoreLife life = LifeOf(p);
            life.LingerLeft = Math.Max(30, d.Seconds - (int) ((GameLoop.GameLoopTime - d.Start) / 1000));
            Save(life);
        }
        Ghosts.TryRemove(p, out _);
        Told.TryRemove(p, out _);
        Resuming.TryRemove(p, out _);
        Lives.TryRemove(KeyOf(p), out _);
    }

    // ---------------------------------------------------------------- /bs death

    private static readonly ConcurrentDictionary<GameLiving, byte> BsRevive = new();

    /// <summary>/bs death [companion] [confirm]: a death the game's fault caused, undone.</summary>
    public static string Bs(GamePlayer p, string[] args)
    {
        if (!On)
            return "Only the Hardcore world keeps deaths.";
        bool companion = args.Any(a => a.Equals("companion", StringComparison.OrdinalIgnoreCase));
        bool confirm = args.Any(a => a.Equals("confirm", StringComparison.OrdinalIgnoreCase));
        if (!args.Any(a => a.Equals("death", StringComparison.OrdinalIgnoreCase)))
            return "Usage: /bs death  or  /bs death companion  - undoes a death a bug caused (your own, or your companion's).";
        DbHardcoreLife life = LifeOf(p);
        var uses = Uses(life);
        bool recent = uses.Any(u => u > DateTime.UtcNow.AddDays(-BsPeriodDays));
        if (recent && !life.AchOff && !confirm)
            return $"You already used /bs death in the last {BsPeriodDays} days. Using it again turns off this character's Hardcore achievements for good. " +
                   $"To go ahead anyway: /bs death{(companion ? " companion" : "")} confirm";
        string done = companion ? BsCompanion(p, life) : BsSelf(p, life);
        if (done != null)
            return done;
        uses.Add(DateTime.UtcNow);
        life.BsUses = string.Join(",", uses.Where(u => u > DateTime.UtcNow.AddDays(-60)).Select(u => u.ToString("O")));
        if (recent)
            life.AchOff = true;
        Save(life);
        Log.Info($"HARDCORE /bs death{(companion ? " companion" : "")} by {p.Name}{(recent ? " (achievements off)" : "")}");
        return (companion ? "Your companion's death is undone." : "Your death is undone.") +
               (recent ? " This character's Hardcore achievements are now off." : "");
    }

    private static List<DateTime> Uses(DbHardcoreLife life) =>
        (life.BsUses ?? "").Split(',', StringSplitOptions.RemoveEmptyEntries)
            .Select(s => DateTime.TryParse(s, null, System.Globalization.DateTimeStyles.RoundtripKind, out DateTime t) ? t : DateTime.MinValue)
            .Where(t => t > DateTime.MinValue).ToList();

    private static string BsSelf(GamePlayer p, DbHardcoreLife life)
    {
        if (DyingNow.TryGetValue(p, out Dying d))
        {
            BsRevive[p] = 0;
            life.Deaths = Math.Max(0, life.Deaths - 1);
            Save(life);
            DyingNow.TryRemove(p, out _);
            RiseAt(p, d.Region, d.X, d.Y, d.Z, d.Heading);
            p.IsMuted = p.Client?.Account?.IsMuted ?? false;
            NewClient.Send(p, "#HCDEATH|0");
            BsRevive.TryRemove(p, out _);
            return null;
        }
        if (Ghosts.TryRemove(p, out DbHardcoreFallen rec) || life.Fallen)
        {
            rec ??= DOLDB<DbHardcoreFallen>.SelectObject(DB.Column("FallenId").IsEqualTo(life.FallenId));
            if (rec != null && rec.Died < DateTime.UtcNow.AddDays(-BsPeriodDays))
                return $"That death is more than {BsPeriodDays} days old - it stands.";
            if (rec != null)
                Graveyard.Unbury(rec);
            life.Fallen = false;
            life.FallenId = 0;
            life.Deaths = Math.Max(0, life.Deaths - 1);
            life.ShadowUntil = DateTime.MinValue;
            Save(life);
            p.Stealth(false);
            p.IsMuted = p.Client?.Account?.IsMuted ?? false;
            NewClient.Send(p, "#HCGHOST|0");
            if (rec != null)
                p.MoveTo((ushort) rec.DeathRegion, rec.DeathX, rec.DeathY, rec.DeathZ, p.Heading);
            NewClient.Send(p, "#FX|deathshadow|0|0|Death's Shadow");
            return null;
        }
        if (life.ShadowUntil > DateTime.UtcNow && life.Deaths > 0)
        {
            life.ShadowUntil = DateTime.MinValue;
            life.Deaths--;
            Save(life);
            NewClient.Send(p, "#FX|deathshadow|0|0|Death's Shadow");
            (EffectListService.GetEffectOnTarget(p, eEffect.ResurrectionIllness) ??
             EffectListService.GetEffectOnTarget(p, eEffect.RvrResurrectionIllness))?.End();
            return null;
        }
        return "You have no death to undo.";
    }

    private static string BsCompanion(GamePlayer p, DbHardcoreLife life)
    {
        GameBot bot = PersonalCompanions.Of(p);
        if (bot != null && DyingNow.ContainsKey(bot))
        {
            BsRevive[bot] = 0;
            DbHardcoreLife bl = LifeOf(bot);
            bl.Deaths = Math.Max(0, bl.Deaths - 1);
            Save(bl);
            string why = PersonalCompanions.HelpUp(p, force: true);
            return why;
        }
        if (bot != null && bot.IsAlive && LifeOf(bot).ShadowUntil > DateTime.UtcNow)
        {
            DbHardcoreLife bl = LifeOf(bot);
            bl.ShadowUntil = DateTime.MinValue;
            bl.Deaths = Math.Max(0, bl.Deaths - 1);
            Save(bl);
            return null;
        }
        if (!string.IsNullOrEmpty(life.CompanionLine))
        {
            DbHardcoreFallen rec = DOLDB<DbHardcoreFallen>.SelectObject(DB.Column("FallenId").IsEqualTo(life.CompanionFallenId));
            if (rec != null && rec.Died < DateTime.UtcNow.AddDays(-BsPeriodDays))
                return $"That death is more than {BsPeriodDays} days old - it stands.";
            if (PersonalCompanions.Load(p) != null)
                return "You already have a new companion - the old one can't come back now.";
            if (rec != null)
                Graveyard.Unbury(rec);
            string line = life.CompanionLine;
            life.CompanionLine = "";
            life.CompanionFallenId = 0;
            Save(life);
            DbHardcoreLife cl = LifeOf("c:" + p.InternalID + ":" + (rec?.Name ?? ""), rec?.Name);
            cl.Fallen = false;
            cl.Deaths = Math.Max(0, cl.Deaths - 1);
            cl.ShadowUntil = DateTime.MinValue;
            Save(cl);
            return PersonalCompanions.Restore(p, line);
        }
        return "Your companion has no death to undo.";
    }

    private static void RiseAt(GamePlayer p, ushort region, int x, int y, int z, ushort h)
    {
        Passing[p] = 0;
        try
        {
            p.StopReleaseTimer();
            p.TempProperties.SetProperty(GamePlayer.RESURRECT_REZ_SICK_EFFECTIVENESS, 0.0);
            p.Health = p.MaxHealth;
            p.Endurance = p.MaxEndurance;
            p.Mana = p.MaxMana;
            p.UpdatePlayerStatus();
            bool other = p.CurrentRegionID != region;
            if (other)
                p.TempProperties.SetProperty(GamePlayer.RELEASING_PROPERTY, true);
            p.MoveTo(region, x, y, z, h);
            p.Out.SendPlayerRevive(p);
            if (!other)
                p.Notify(GamePlayerEvent.Revive, p);
        }
        finally
        {
            Passing.TryRemove(p, out _);
        }
    }

    // ---------------------------------------------------------------- /hc

    public static string Command(GamePlayer p, string[] args)
    {
        if (!On)
            return "This is the Standard world. (The Hardcore world is chosen on the launcher.)";
        string sub = args.Length > 1 ? args[1].ToLowerInvariant() : "";
        bool gm = p.Client.Account.PrivLevel >= (uint) ePrivLevel.GM;
        switch (sub)
        {
            case "":
            {
                DbHardcoreLife life = LifeOf(p);
                string shadow = life.ShadowUntil > DateTime.UtcNow ? $" Death's Shadow: {(int) (life.ShadowUntil - DateTime.UtcNow).TotalMinutes + 1} more minutes." : "";
                return $"The Hardcore world: everyone is mortal. Your deaths: {life.Deaths}.{shadow}" +
                       (life.AchOff ? " Your Hardcore achievements are off." : "") +
                       " /hc release lets a lingering spirit go; /bs death undoes a death a bug caused.";
            }
            case "release":
                if (!DyingNow.ContainsKey(p))
                    return "Your spirit is not lingering.";
                PassOn(p);
                return null;
            case "grave":
                if (args.Length > 2 && long.TryParse(args[2], out long id))
                    Graveyard.Read(p, id);
                return null;
            case "wall":
            case "book":
                Graveyard.SendBook(p, args.Skip(2).ToArray(), sub == "book");
                return null;
            case "find":
                Graveyard.Find(p, string.Join(" ", args.Skip(2)));
                return null;
            case "registry":
                Graveyard.SendRegistry(p, []);
                return null;
            case "reg":                                      // (the registry window's pages: /hc reg ground graves day page [name])
                Graveyard.SendRegistry(p, args.Skip(2).ToArray());
                return null;
            case "findp":                                    // (the memorial window's pages: /hc findp period page text)
                if (args.Length > 4)
                    Graveyard.Find(p, string.Join(" ", args.Skip(4)), args[2], int.TryParse(args[3], out int fp) ? fp : 0);
                return null;
            case "visit":
            {
                if (Ghosts.ContainsKey(p) || !p.IsAlive)
                    return "Not now.";
                if (!gm && !Gravekeeper.Near(p))
                    return "A Gravekeeper takes you there - one stands in each capital, and one at each graveyard's gate.";
                if (p.InCombat)
                    return "Not in the middle of a fight.";
                string where = args.Length > 2 ? args[2].ToLowerInvariant() : "";
                return Graveyard.Visit(p, where);
            }
            case "keeper" when gm:
                return Gravekeeper.MoveHere(p);
            case "kill" when gm:
                if (p.TargetObject is GameLiving t && t.IsAlive)
                {
                    t.TakeDamage(p, eDamageType.Natural, t.Health + 1, 0);
                    return $"{t.Name} is struck down.";
                }
                return "Target someone.";
            case "die" when gm:
                if (!p.IsAlive)
                    return "You are already dead.";
                p.Health = 0;
                p.Die(null);
                return null;
            case "raise" when gm:
            {
                GameLiving who = p.TargetObject as GameLiving ?? p;
                if (who.IsAlive)
                    return $"{who.Name} is alive.";
                if (who is GamePlayer tp)
                {
                    tp.Health = Math.Max(1, tp.MaxHealth / 2);
                    tp.StopReleaseTimer();
                    tp.UpdatePlayerStatus();
                    tp.Out.SendPlayerRevive(tp);
                    tp.Notify(GamePlayerEvent.Revive, tp);
                    Revived(tp, p == tp ? null : p);
                }
                else if (who is GameBot tb)
                {
                    tb.Health = Math.Max(1, tb.MaxHealth / 2);
                    tb.MoveTo(tb.CurrentRegionID, tb.X, tb.Y, tb.Z, tb.Heading);
                    tb.OnResurrectedBy(p);
                }
                return $"{who.Name} is raised.";
            }
            case "killbot" when gm:
            {
                GameBot near = null;
                foreach (GameNPC n in p.GetNPCsInRadius(6000))
                    if (n is GameBot gb && gb.IsAlive && gb.IsAutonomousWorldBot && (near == null || p.GetDistanceTo(gb) < p.GetDistanceTo(near)))
                        near = gb;
                if (near == null)
                    return "No bot near.";
                near.TakeDamage(p, eDamageType.Natural, near.Health + 1, 0);
                return $"{near.Name} (level {near.Level} {near.ClassName}) is struck down.";
            }
            case "passall" when gm:
            {
                int n = 0;
                foreach (GameLiving l in DyingNow.Keys.ToArray())
                    if (l != p)
                    {
                        PassOn(l);
                        n++;
                    }
                return $"{n} spirit{(n == 1 ? "" : "s")} pass.";
            }
            case "pass" when gm:
                if (p.TargetObject is GameLiving dead && DyingNow.ContainsKey(dead))
                {
                    PassOn(dead);
                    return $"{dead.Name}'s spirit passes.";
                }
                return "Target a lingering corpse.";
            case "bury" when gm:
                return Graveyard.TestBury(p, args.Skip(2).ToArray());
        }
        return "Usage: /hc  |  /hc release";
    }

    public static string Clean(string s) => (s ?? "").Replace("|", "/").Replace(";", ",").Replace("~", "-").Replace("\n", " ");
}

[CmdAttribute("&hc", ePrivLevel.Player, "The Hardcore world: your deaths, letting your spirit go", "/hc  |  /hc release")]
public class HardcoreCommandHandler : AbstractCommandHandler, ICommandHandler
{
    public void OnCommand(GameClient client, string[] args)
    {
        GamePlayer p = client?.Player;
        if (p == null)
            return;
        string said = Hardcore.Command(p, args);
        if (!string.IsNullOrEmpty(said))
            p.Out.SendMessage(said, eChatType.CT_System, eChatLoc.CL_SystemWindow);
    }
}

[CmdAttribute("&bs", ePrivLevel.Player, "Hardcore: undo a death a bug caused", "/bs death  |  /bs death companion")]
public class BsDeathCommandHandler : AbstractCommandHandler, ICommandHandler
{
    public void OnCommand(GameClient client, string[] args)
    {
        GamePlayer p = client?.Player;
        if (p == null)
            return;
        string said = Hardcore.Bs(p, args);
        if (!string.IsNullOrEmpty(said))
            p.Out.SendMessage(said, eChatType.CT_Important, eChatLoc.CL_SystemWindow);
    }
}

/// <summary>Someone's life in the Hardcore world: their deaths, Death's Shadow, a death not yet over, their fall.</summary>
[DataTable(TableName = "hardcore_lives")]
public class DbHardcoreLife : DataObject
{
    [DataElement(AllowDbNull = false, Index = true, Varchar = 120)] public string LifeKey { get; set; } = "";
    [DataElement(AllowDbNull = false)] public string Name { get; set; } = "";
    [DataElement(AllowDbNull = false)] public DateTime Born { get; set; } = DateTime.UtcNow;
    [DataElement(AllowDbNull = false)] public int Deaths { get; set; }
    [DataElement(AllowDbNull = false)] public DateTime ShadowUntil { get; set; } = DateTime.MinValue;
    [DataElement(AllowDbNull = false)] public bool Fallen { get; set; }
    [DataElement(AllowDbNull = false)] public long FallenId { get; set; }
    [DataElement(AllowDbNull = false)] public string BsUses { get; set; } = "";
    [DataElement(AllowDbNull = false)] public bool AchOff { get; set; }
    [DataElement(AllowDbNull = false)] public string CompanionLine { get; set; } = "";
    [DataElement(AllowDbNull = false)] public long CompanionFallenId { get; set; }
    [DataElement(AllowDbNull = false)] public int LingerLeft { get; set; }
    [DataElement(AllowDbNull = false)] public string LingerCause { get; set; } = "";
    [DataElement(AllowDbNull = false)] public string LingerPlace { get; set; } = "";
    [DataElement(AllowDbNull = false)] public bool LingerRvr { get; set; }
    [DataElement(AllowDbNull = false)] public int LingerRegion { get; set; }
    [DataElement(AllowDbNull = false)] public int LingerX { get; set; }
    [DataElement(AllowDbNull = false)] public int LingerY { get; set; }
    [DataElement(AllowDbNull = false)] public int LingerZ { get; set; }
}

/// <summary>One of the fallen, as the graveyard remembers them: who, how, where they rest.</summary>
[DataTable(TableName = "hardcore_fallen")]
public class DbHardcoreFallen : DataObject
{
    [PrimaryKey(AutoIncrement = true)] public long FallenId { get; set; }
    [DataElement(AllowDbNull = false, Index = true, Varchar = 64)] public string Name { get; set; } = "";
    [DataElement(AllowDbNull = false)] public string RaceName { get; set; } = "";
    [DataElement(AllowDbNull = false)] public string ClassName { get; set; } = "";
    [DataElement(AllowDbNull = false)] public int Level { get; set; }
    [DataElement(AllowDbNull = false)] public int Realm { get; set; }
    [DataElement(AllowDbNull = false)] public bool IsPlayer { get; set; }
    [DataElement(AllowDbNull = false)] public string CharacterId { get; set; } = "";
    [DataElement(AllowDbNull = false)] public string Owner { get; set; } = "";
    [DataElement(AllowDbNull = false)] public DateTime Created { get; set; }
    [DataElement(AllowDbNull = false)] public DateTime Died { get; set; }
    [DataElement(AllowDbNull = false)] public string Title { get; set; } = "";
    [DataElement(AllowDbNull = false)] public int AchPoints { get; set; }
    [DataElement(AllowDbNull = false)] public int AchCount { get; set; }
    [DataElement(AllowDbNull = false)] public int RealmRank { get; set; }
    [DataElement(AllowDbNull = false)] public string Cause { get; set; } = "";
    [DataElement(AllowDbNull = false)] public string Place { get; set; } = "";
    [DataElement(AllowDbNull = false)] public bool Rvr { get; set; }
    [DataElement(AllowDbNull = false)] public int Tier { get; set; }            // 0 a plaque, 1 gravestone, 2 monument, 3 tomb, 4 mausoleum
    [DataElement(AllowDbNull = false)] public int Ground { get; set; }          // 0 the Field of the Fallen, 1 the Veterans' Ground
    [DataElement(AllowDbNull = false)] public int Plot { get; set; } = -1;      // house number * 100 + slot (99: a whole lot); -1 the wall
    [DataElement(AllowDbNull = false)] public int Zone { get; set; }
    [DataElement(AllowDbNull = false)] public bool Ossuary { get; set; }        // gathered to the ossuary (its stone lifted)
    [DataElement(AllowDbNull = false)] public bool Undone { get; set; }         // /bs death
    [DataElement(AllowDbNull = false)] public int DeathRegion { get; set; }
    [DataElement(AllowDbNull = false)] public int DeathX { get; set; }
    [DataElement(AllowDbNull = false)] public int DeathY { get; set; }
    [DataElement(AllowDbNull = false)] public int DeathZ { get; set; }
}
