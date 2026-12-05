using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Numerics;
using System.Runtime.CompilerServices;
using DOL.AI.Brain;
using DOL.Database;
using DOL.Events;
using DOL.GS.Commands;
using DOL.GS.PacketHandler;
using DOL.GS.Spells;

namespace DOL.GS;

/// <summary>
/// The world's difficulty (owner 2026-11-30: "a world difficulty slider that kind of effects everything. The current state
/// of the world would be the default/easiest setting"; "Switching difficulty maybe should come from an NPC rather than in
/// your options. That would make it a purposeful choice ... some sort of oracle in each capital city, near each's throne
/// room"). Four levels: Story (the world as it was), Veteran, Heroic, Legendary - one for the whole world, kept by the
/// server (DbServerProperty "world_difficulty") and read live:
///   - monsters (the tiered ones - MonsterTiers): how hard they hit (Bite) and how much they take to bring down
///     (Toughness), how far they notice you, how readily their neighbours join in, how fast they swing, their moves
///     (MonsterMoves: more of them, quicker wind-ups, humanoids' styles that snare, bleed or stun), reinforcements that
///     come running, quicker respawns; named monsters' tricks (an enrage, then help called, at Legendary the slam)
///   - your timed defences' windows tighten (ActionCombat)
///   - events and sieges come sooner and harder (DynamicEventRuntime)
///   - the bots: read monsters' wind-ups better (MonsterMoves.ReadChance) and group more in the frontiers
///   - rewards: more coin and better loot odds - never more experience (owner: "I do not want increased experience")
/// Changed only at an Oracle (one in each capital), never in a fight; a reinforcement or a summoned add pays nothing.
/// </summary>
public static class WorldDifficulty
{
    public const int Story = 0, Veteran = 1, Heroic = 2, Legendary = 3;
    public static readonly string[] Names = ["Story", "Veteran", "Heroic", "Legendary"];
    public static readonly string[] Blurbs =
    [
        "the world as it has always been",
        "monsters hit harder, last longer, notice you sooner and call their friends; their styles can snare and bleed",
        "bigger fights - reinforcements, named monsters with tricks, quicker blows and tighter defence windows; events press harder",
        "everything at full strength: no mercy for mistakes. Gold and loot are at their richest",
    ];
    public const string Key = "world_difficulty";

    public static volatile int Level;

    // ---------------------------------------------------------------- the numbers (Story .. Legendary)

    private static readonly double[] BiteBy = [1.0, 1.25, 1.5, 1.85];          // how hard monsters hit
    private static readonly double[] ToughBy = [1.0, 1.25, 1.55, 1.9];         // how much they take to bring down
    private static readonly double[] AggroBy = [1.0, 1.15, 1.3, 1.45];         // how far they notice you
    private static readonly double[] AssistBy = [1.0, 1.3, 1.65, 2.0];         // their neighbours joining in: chance and reach
    private static readonly double[] SwingBy = [1.0, 0.93, 0.86, 0.8];         // time between their blows
    private static readonly double[] WindupBy = [1.0, 0.92, 0.85, 0.78];       // their specials' wind-ups
    private static readonly int[] MoveBonusBy = [0, 0, 1, 1];                  // their moves as of a con higher
    private static readonly double[] SpecialBy = [1.0, 1.15, 1.3, 1.5];        // how often specials and procs come
    private static readonly double[] StyleProcBy = [0, 0.12, 0.2, 0.28];       // a humanoid's landed special snares, bleeds, stuns
    private static readonly double[] ReinforceBy = [0, 0, 0.15, 0.3];          // a monster's fight bringing another
    private static readonly double[] RespawnBy = [1.0, 0.9, 0.75, 0.6];
    private static readonly double[] WindowBy = [1.0, 0.9, 0.8, 0.7];          // your timed defences' windows
    private static readonly double[] EventSoonerBy = [1.0, 0.9, 0.75, 0.6];    // events' quiet time
    private static readonly double[] EventToughBy = [1.0, 1.2, 1.4, 1.7];      // events' monsters
    private static readonly double[] BotReadBy = [1.0, 1.1, 1.2, 1.3];         // bots reading wind-ups
    private static readonly double[] SoloReserveBy = [0.35, 0.3, 0.25, 0.2];   // bots kept solo in the frontiers
    private static readonly double[] GoldBy = [1.0, 1.15, 1.35, 1.6];
    private static readonly int[] LootRollsBy = [0, 0, 1, 2];                  // extra quality rolls, best kept

    private static int L => Math.Clamp(Level, 0, 3);
    public static double AggroMult => AggroBy[L];
    public static double AssistMult => AssistBy[L];
    public static double WindupMult => WindupBy[L];
    public static int MoveBonus => MoveBonusBy[L];
    public static double SpecialMult => SpecialBy[L];
    public static double WindowMult => WindowBy[L];
    public static double EventSooner => EventSoonerBy[L];
    public static double EventTough => EventToughBy[L];
    public static double BotRead => BotReadBy[L];
    public static double SoloReserve => SoloReserveBy[L];
    public static int LootRolls => LootRollsBy[L];

    /// <summary>A monster's hits (an enraged named one harder still).</summary>
    public static double Bite(GameNPC n) => BiteBy[L] * (n != null && Tricks.TryGetValue(n, out Trick t) && t.Enraged ? 1.3 : 1.0);

    public static double Toughness(GameNPC n) => ToughBy[L];

    /// <summary>A tiered monster's time between blows.</summary>
    public static double Swing(GameLiving l) => l is GameNPC n && n is not GameBot && n.Realm == eRealm.None && MonsterTiers.IsTiered(n) ? SwingBy[L] : 1.0;

    public static double Respawn(GameNPC n) => n != null && n.Realm == eRealm.None && n is not GameBot ? RespawnBy[L] : 1.0;

    /// <summary>Coin from a monster: by the difficulty it was fought at.</summary>
    public static double Gold(GameNPC n) => GoldBy[Math.Clamp(FoughtAt(n), 0, 3)];

    // ---------------------------------------------------------------- keeping it

    [GameServerStartedEvent]
    public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
    {
        try
        {
            string v = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo(Key))?.Value;
            if (int.TryParse(v, out int l))
                Level = Math.Clamp(l, 0, 3);
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(WorldDifficulty)).Warn("world difficulty: " + ex.Message);
        }
        GameEventMgr.AddHandler(GamePlayerEvent.GameEntered, (_, s, _) =>
        {
            if (s is GamePlayer p)
                Tell(p);
        });
        Oracle.PlaceAll();
    }

    private static void Save()
    {
        try
        {
            DbServerProperty row = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo(Key));
            if (row == null)
                GameServer.Database.AddObject(new DbServerProperty
                {
                    Category = "world", Key = Key, DefaultValue = "0", Value = Level.ToString(),
                    Description = "The world's difficulty: 0 Story, 1 Veteran, 2 Heroic, 3 Legendary (changed at an Oracle).",
                });
            else
            {
                row.Value = Level.ToString();
                GameServer.Database.SaveObject(row);
            }
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(WorldDifficulty)).Warn("world difficulty not saved: " + ex.Message);
        }
    }

    public static void Tell(GamePlayer p) => NewClient.Send(p, $"#DIFF|{Level}|{Names[L]}");

    /// <summary>The world set to a level (an Oracle's, a GM's): saved, told to everyone; monsters already about take
    /// their new reach as they're next seen.</summary>
    public static string Set(GamePlayer by, int level)
    {
        level = Math.Clamp(level, 0, 3);
        if (by != null && by.InCombat)
            return "Not in the middle of a fight. The Oracle will wait.";
        if (level == Level)
            return $"The world is already {Names[level]}.";
        int was = Level;
        Level = level;
        Save();
        foreach (GamePlayer p in ClientService.Instance.GetPlayers())
        {
            p.Out.SendMessage(level > was
                    ? $"The air grows heavy. The world is now {Names[level]}: {Blurbs[level]}."
                    : $"The world eases. It is now {Names[level]}: {Blurbs[level]}.",
                eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            Tell(p);
            MonsterTiers.Forget(p);                             // (monsters' reach is set again as they're seen)
        }
        DOL.Logging.LoggerManager.Create(typeof(WorldDifficulty)).Info($"DIFFICULTY {Names[was]} -> {Names[level]} by {by?.Name ?? "?"}");
        return null;
    }

    // ---------------------------------------------------------------- fights

    private sealed class Fought
    {
        public int Level;
    }

    private static readonly ConditionalWeakTable<GameNPC, Fought> FoughtTable = new();

    public static int FoughtAt(GameNPC n) => n != null && FoughtTable.TryGetValue(n, out Fought f) ? f.Level : Level;

    private sealed class Trick
    {
        public bool Enraged, Called;
        public ECSGameTimer Timer;
    }

    private static readonly ConditionalWeakTable<GameNPC, Trick> Tricks = new();
    private static readonly Random Rng = new();

    /// <summary>A tiered monster's fight begins (MonsterTiers.Engage): the difficulty it's fought at; a named one's
    /// tricks start; an ordinary one may bring another.</summary>
    public static void OnEngage(GameNPC body, GameLiving side)
    {
        if (body == null || side == null || body is Reinforcement)
            return;
        // (one step: Remove then Add let two attackers' first blows on one monster land between each other - "An item with
        // the same key has already been added", 44 times on 2026-12-04, and whoever struck was taken out of the world
        // by the service's error handler: pets and companions vanishing mid-fight)
        FoughtTable.AddOrUpdate(body, new Fought { Level = Level });
        if (Level == Story)
            return;
        if (MonsterTiers.IsNamed(body.Name) && Level >= Veteran)
            StartTricks(body);
        else if (Rng.NextDouble() < ReinforceBy[L] && MonsterTiers.Tier(body) >= MonsterTiers.Green)
            Reinforce(body, body, side, 1, "comes running to help");
    }

    private static void StartTricks(GameNPC body)
    {
        Trick t = Tricks.GetValue(body, _ => new Trick());
        t.Timer?.Stop();
        t.Enraged = t.Called = false;
        t.Timer = new ECSGameTimer(body, _ =>
        {
            if (!body.IsAlive || body.ObjectState != GameObject.eObjectState.Active)
                return 0;
            if (!body.InCombat)
            {
                if (body.HealthPercent >= 100)
                {
                    t.Enraged = t.Called = false;               // (reset: the fight's over)
                    return 0;
                }
                return 1000;
            }
            if (!t.Called && Level >= Heroic && body.HealthPercent < 60)
            {
                t.Called = true;
                GameLiving foe = body.TargetObject as GameLiving;
                if (foe != null)
                {
                    GameNPC kin = body.GetNPCsInRadius(4000).FirstOrDefault(n => n != body && n.IsAlive && n.Realm == eRealm.None &&
                        n is not GameBot && n is not Reinforcement && !MonsterTiers.IsNamed(n.Name) && MonsterTiers.IsTiered(n));
                    Reinforce(kin ?? body, body, foe, Level == Legendary ? 3 : 2, "answers the call");
                    Shout(body, $"{body.Name} calls for help!");
                }
            }
            if (!t.Enraged && body.HealthPercent < 30)
            {
                t.Enraged = true;
                Shout(body, $"{body.Name} flies into a rage!");
            }
            return 1000;
        }, 1000);
    }

    private static void Shout(GameNPC n, string line)
    {
        foreach (GamePlayer p in n.GetPlayersInRadius(2500))
            p.Out.SendMessage(line, eChatType.CT_Important, eChatLoc.CL_SystemWindow);
    }

    /// <summary>Copies of a monster (or its kin) come running from a little way off and join the fight; they pay nothing
    /// and are gone a while after it ends.</summary>
    private static void Reinforce(GameNPC like, GameNPC near, GameLiving foe, int count, string verb)
    {
        for (int i = 0; i < count; i++)
        {
            try
            {
                double a = Rng.NextDouble() * Math.PI * 2;
                var want = new Vector3((float)(near.X + Math.Cos(a) * 700), (float)(near.Y + Math.Sin(a) * 700), near.Z);
                Vector3 at = WorldFeatureSpots.Ground(near.CurrentZone, want, 250) is Vector3 g && Math.Abs(g.Z - near.Z) < 400 ? g : new Vector3(near.X, near.Y, near.Z);
                var r = new Reinforcement
                {
                    Name = like.Name, GuildName = like.GuildName, Model = like.Model, Size = like.Size, Realm = eRealm.None,
                    Level = (byte)(like.TierBaseLevel > 0 ? like.TierBaseLevel : like.Level), CurrentRegionID = near.CurrentRegionID,
                    X = (int)at.X, Y = (int)at.Y, Z = (int)at.Z, Heading = near.Heading, BodyType = like.BodyType, Race = like.Race,
                    MaxSpeedBase = like.MaxSpeedBase, MeleeDamageType = like.MeleeDamageType, Flags = like.Flags & ~GameNPC.eFlags.PEACE,
                    ParryChance = like.ParryChance, EvadeChance = like.EvadeChance, BlockChance = like.BlockChance,
                    LeftHandSwingChance = like.LeftHandSwingChance, LoadedFromScript = true,
                };
                r.Strength = like.Strength;
                r.Constitution = like.Constitution;
                r.Dexterity = like.Dexterity;
                r.Quickness = like.Quickness;
                if (!string.IsNullOrEmpty(like.EquipmentTemplateID))
                    r.LoadEquipmentTemplateFromDatabase(like.EquipmentTemplateID);
                r.SetOwnBrain(new StandardMobBrain { AggroLevel = 100, AggroRange = 1500 });
                r.RespawnInterval = -1;
                if (!r.AddToWorld())
                    continue;
                MonsterTiers.SetTier(r, MonsterTiers.Tier(like) == MonsterTiers.None ? MonsterTiers.Tier(near) : MonsterTiers.Tier(like));
                if (r.Brain is StandardMobBrain b)
                    b.AddToAggroList(foe, 1);
                Shout(r, $"{r.GetName(0, true)} {verb}!");
                _ = new ECSGameTimer(r, _ =>
                {
                    if (r.ObjectState != GameObject.eObjectState.Active)
                        return 0;
                    if (r.IsAlive && r.InCombat)
                        return 15000;
                    r.Delete();
                    return 0;
                }, 30000);
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(WorldDifficulty)).Warn("reinforcement: " + ex.Message);
            }
        }
    }

    // ---------------------------------------------------------------- monsters' moves (MonsterMoves)

    private static Spell _stun;
    private static SpellLine _line;

    /// <summary>A humanoid's special landed on someone (Veteran and up): now and then it snares, bleeds or - from Heroic -
    /// stuns them for a moment.</summary>
    public static void HumanoidProc(GameNPC n, GameLiving target, int c)
    {
        if (target == null || !target.IsAlive || Rng.NextDouble() >= StyleProcBy[L])
            return;
        try
        {
            _line ??= SkillBase.GetSpellLine(GlobalSpellsLines.Mob_Spells);
            Spell spell;
            double roll = Rng.NextDouble();
            if (Level >= Heroic && roll < 0.25)
                spell = _stun ??= new Spell(new DbSpell
                {
                    SpellID = 96950, Name = "Staggering Blow", Type = eSpellType.Stun.ToString(), Duration = 2, Icon = 2132, ClientEffect = 2132,
                    Target = eSpellTarget.ENEMY.ToString(), Range = 400, CastTime = 0, Description = "Stunned by a heavy blow.",
                }, 1);
            else
                spell = SkillBase.GetSpellByID(roll < 0.6 ? MonsterMoves.SnareProc : MonsterMoves.BleedProcBase + Math.Clamp(c, 0, 5));
            if (spell != null && _line != null)
                ScriptMgr.CreateSpellHandler(n, spell, _line)?.StartSpell(target);
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(WorldDifficulty)).Warn("style effect: " + ex.Message);
        }
    }

    public static string Command(GamePlayer p, string[] args)
    {
        string sub = args.Length > 1 ? args[1].ToLowerInvariant() : "";
        bool gm = p.Client.Account.PrivLevel >= (uint)ePrivLevel.GM;
        switch (sub)
        {
            case "":
                return $"The world is {Names[L]}: {Blurbs[L]}. (An Oracle in each capital can change it.)";
            case "set":
            case "confirm":
            {
                if (args.Length < 3 || !int.TryParse(args[2], out int l) || l < 0 || l > 3)
                    return "Which? 0 Story, 1 Veteran, 2 Heroic, 3 Legendary.";
                if (!gm && !Oracle.Near(p))
                    return "Only an Oracle can change the world. There is one in each capital, near the throne.";
                if (sub == "set" && NewClient.Is(p) && l != Level)
                {
                    NewClient.Send(p, $"#SMENU|The Oracle: {Names[l]}?|Make it so - the world becomes {Names[l]}=/difficulty confirm {l}|Not yet=");
                    return null;
                }
                return Set(p, l) ?? $"It is done. The world is {Names[l]}.";
            }
            case "place":
                if (!gm)
                    return "Only a GM can move an Oracle.";
                return Oracle.MoveHere(p);
        }
        return "Usage: /difficulty  (the world's difficulty; an Oracle changes it)";
    }
}

/// <summary>A monster that came to help (a reinforcement, a named monster's call): it fights, pays nothing - no
/// experience, no loot - and doesn't come back.</summary>
public class Reinforcement : GameNPC
{
    public override long ExperienceValue => 0;
    public override bool CanDropLoot => false;
}

/// <summary>The Oracle (one in each capital, near the throne room): she tells the world's difficulty and changes it.</summary>
public class Oracle : GameNPC
{
    private static readonly Dictionary<eRealm, Oracle> Placed = new();

    // Where each stands (a GM's /difficulty place moves one and keeps it): Camelot, Jordheim, Tir na Nog - by the
    // palaces' registrars until placed by hand
    private static readonly Dictionary<eRealm, (ushort Region, int X, int Y, int Z, ushort Heading)> Defaults = new()
    {
        [eRealm.Albion] = (10, 33400, 22620, 8480, 1024),
        [eRealm.Midgard] = (101, 31990, 28010, 8776, 2048),
        [eRealm.Hibernia] = (201, 32860, 31880, 8000, 2048),
    };

    public static void PlaceAll()
    {
        foreach (eRealm r in Defaults.Keys)
        {
            try
            {
                var at = Defaults[r];
                string saved = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo("oracle_" + r))?.Value;
                if (!string.IsNullOrEmpty(saved))
                {
                    int[] v = saved.Split(',').Select(s => int.Parse(s, CultureInfo.InvariantCulture)).ToArray();
                    if (v.Length == 5)
                        at = ((ushort)v[0], v[1], v[2], v[3], (ushort)v[4]);
                }
                Region region = WorldMgr.GetRegion(at.Region);
                if (region == null)
                    continue;
                // dressed as someone of the realm's own there (a healer), robed
                GameNPC like = region.Objects?.OfType<GameNPC>().FirstOrDefault(n => n != null && n.Realm == r && (n.GuildName ?? "").Contains("Healer"));
                var o = new Oracle
                {
                    Name = "the Oracle", GuildName = "Weaver of Fates", Realm = r, Level = 60, Model = like != null ? like.Model : (ushort)7, Size = like != null ? like.Size : (byte)50,
                    CurrentRegionID = at.Region, X = at.X, Y = at.Y, Z = at.Z, Heading = at.Heading,
                    Flags = GameNPC.eFlags.PEACE, LoadedFromScript = true,
                };
                if (like != null && !string.IsNullOrEmpty(like.EquipmentTemplateID))
                    o.LoadEquipmentTemplateFromDatabase(like.EquipmentTemplateID);
                if (o.AddToWorld())
                    Placed[r] = o;
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(Oracle)).Warn("oracle: " + ex.Message);
            }
        }
    }

    public static bool Near(GamePlayer p) => Placed.Values.Any(o => o.ObjectState == eObjectState.Active && o.CurrentRegionID == p.CurrentRegionID && o.IsWithinRadius(p, 600));

    public static string MoveHere(GamePlayer p)
    {
        if (!Placed.TryGetValue(p.Realm, out Oracle o))
            return "Your realm has no Oracle.";
        o.MoveTo(p.CurrentRegionID, p.X, p.Y, p.Z, p.Heading);
        string v = string.Join(",", p.CurrentRegionID, p.X, p.Y, p.Z, p.Heading);
        try
        {
            DbServerProperty row = DOLDB<DbServerProperty>.SelectObject(DB.Column("Key").IsEqualTo("oracle_" + p.Realm));
            if (row == null)
                GameServer.Database.AddObject(new DbServerProperty { Category = "world", Key = "oracle_" + p.Realm, DefaultValue = "", Value = v,
                    Description = "Where the realm's Oracle stands: region,x,y,z,heading." });
            else
            {
                row.Value = v;
                GameServer.Database.SaveObject(row);
            }
        }
        catch (Exception ex)
        {
            return "Moved, but not saved: " + ex.Message;
        }
        return "The Oracle stands here now.";
    }

    public override bool Interact(GamePlayer player)
    {
        if (!base.Interact(player))
            return false;
        int l = WorldDifficulty.Level;
        SayTo(player, $"I see the threads of the world, {player.Name}. They are woven {WorldDifficulty.Names[l]} now: {WorldDifficulty.Blurbs[l]}. " +
            "Would you have them [Story], [Veteran], [Heroic] or [Legendary]? The harder the weave, the richer the gold and the finer the spoils - " +
            "but no wiser in experience.");
        if (NewClient.Is(player))
        {
            string line = "#SMENU|The Oracle - the world is " + WorldDifficulty.Names[l];
            for (int i = 0; i < 4; i++)
                line += $"|{WorldDifficulty.Names[i]}{(i == l ? " (now)" : "")}=/difficulty set {i}";
            NewClient.Send(player, line + "|Leave it be=");
        }
        return true;
    }

    public override bool WhisperReceive(GameLiving source, string text)
    {
        if (!base.WhisperReceive(source, text) || source is not GamePlayer p)
            return false;
        int i = Array.FindIndex(WorldDifficulty.Names, n => n.Equals(text.Trim(), StringComparison.OrdinalIgnoreCase));
        if (i < 0)
            return true;
        string said = WorldDifficulty.Set(p, i);
        SayTo(p, said ?? $"So it is woven. The world is {WorldDifficulty.Names[i]}.");
        return true;
    }
}

[CmdAttribute("&difficulty", ePrivLevel.Player, "The world's difficulty (changed at an Oracle, in each capital)", "/difficulty")]
public class DifficultyCommandHandler : AbstractCommandHandler, ICommandHandler
{
    public void OnCommand(GameClient client, string[] args)
    {
        GamePlayer p = client?.Player;
        if (p == null)
            return;
        string said = WorldDifficulty.Command(p, args);
        if (!string.IsNullOrEmpty(said))
            p.Out.SendMessage(said, eChatType.CT_System, eChatLoc.CL_SystemWindow);
    }
}
