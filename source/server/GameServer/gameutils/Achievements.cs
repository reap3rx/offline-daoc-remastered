using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Text;
using DOL.AI.Brain;
using DOL.Database;
using DOL.Database.Attributes;
using DOL.Events;
using DOL.GS.Commands;
using DOL.GS.PacketHandler;

namespace DOL.GS;

/// <summary>
/// Achievements (owner 2026-11-30: "achievements ... events, quests, killing certain named monsters, RvR/PvP achievements
/// ... Not all have to be dye rewards. Some will just give points ... Better dyes should be reserved for harder
/// achievements"; per character, like the rest of Style - "I want each character to feel like a journey").
///   - Each has a category, points, a goal and what it counts: either something the game keeps already (your level, your
///     finished quests, realm rank, keeps taken, reputation, looks and dyes unlocked - so what you did before this
///     existed counts: "Past progress auto-completes on existing characters where easily trackable") or a count kept here
///     (monsters and named monsters slain, event stages won and Gold contributions, the events and zones you've been to).
///   - Rewards: points always; some a dye for good (CharacterStyle.UnlockDye - Common to Rare for the easier ones,
///     Legendary only for the hardest), some a title (worn like a reputation title: ReputationService.TitlesEarned has
///     them, /achievements title or /rep title puts one on).
///   - The Hero panel's ACHIEVEMENTS page asks with /achievements and gets "#ACH|..." lines (see Send); one earned while
///     playing is announced (#UNLOCK|ach) and said in the chat.
///   - World bots wear an achievement title now and then (BotTitle: from the bot's name and level, the same every time).
/// Kept in the "achievement" table: Kind "c" a count (AchKey the counter), "s" one of a set (zone:ID, event:Title),
/// "d" an achievement earned (AchKey its id, EarnedAt the time).
/// </summary>
public static class Achievements
{
    public sealed class Def
    {
        public string Id, Name, Desc, Cat, Title;
        public int Points, Goal, Dye;                  // Dye: a colour given for good (0: none)
        public Func<GamePlayer, long> Stat;            // what the game keeps (null: the counter Counter)
        public string Counter;
        public int BotLevel;                           // a world bot of this level and up may wear its title
        public int Realm;                              // only this realm's characters can earn it (0: anyone)
        public bool HC;                                // the Hardcore world's only (Hardcore.cs) - and not after /bs death twice
    }

    /// <summary>Whether a character can earn it at all (a realm's own wonders are only seen by that realm).</summary>
    public static bool For(Def d, GamePlayer p) => (d.Realm == 0 || d.Realm == (int) p.Realm) &&
        (!d.HC || Hardcore.On && !Hardcore.AchievementsOff(p));

    public static readonly string[] Categories = ["Progress", "Story", "Events", "Hunts", "Exploration", "Wonders", "RvR", "Reputation", "Collections", "Hardcore"];

    public static readonly List<Def> All = [];
    static readonly Dictionary<string, Def> ById = new(StringComparer.OrdinalIgnoreCase);

    static void Add(string id, string cat, string name, string desc, int points, int goal, Func<GamePlayer, long> stat,
        string counter = null, int dye = 0, string title = null, int botLevel = 0, int realm = 0, bool hc = false)
    {
        var d = new Def { Id = id, Cat = cat, Name = name, Desc = desc, Points = points, Goal = goal, Stat = stat, Counter = counter,
            Dye = dye, Title = title, BotLevel = botLevel, Realm = realm, HC = hc };
        All.Add(d);
        ById[id] = d;
    }

    static Achievements()
    {
        // ---- Progress
        Add("lvl10", "Progress", "First Steps", "Reach level 10.", 5, 10, p => p.Level);
        Add("lvl20", "Progress", "Finding Your Feet", "Reach level 20.", 10, 20, p => p.Level);
        Add("lvl30", "Progress", "Tested", "Reach level 30.", 10, 30, p => p.Level, dye: 34);
        Add("lvl40", "Progress", "Hardened", "Reach level 40.", 15, 40, p => p.Level);
        Add("lvl50", "Progress", "Paragon of the Realm", "Reach level 50.", 25, 50, p => p.Level, dye: 53, title: "the Paragon", botLevel: 50);
        Add("gold1", "Progress", "Coin in the Purse", "Carry 1 gold.", 5, 1, p => p.GetCurrentMoney() / 10000);
        Add("gold100", "Progress", "Well Off", "Carry 100 gold.", 10, 100, p => p.GetCurrentMoney() / 10000);
        Add("plat1", "Progress", "Platinum Touch", "Carry 1 platinum.", 25, 1, p => p.GetCurrentMoney() / 10000000, dye: 125, title: "the Wealthy", botLevel: 45);
        Add("craft100", "Progress", "Apprentice Hands", "Reach 100 in a craft.", 5, 100, Craft);
        Add("craft500", "Progress", "Journeyman", "Reach 500 in a craft.", 10, 500, Craft, dye: 128);
        Add("craft1000", "Progress", "Master Crafter", "Reach 1000 in a craft.", 40, 1000, Craft, dye: 146, title: "Master Crafter");

        // ---- Story
        Add("quest1", "Story", "Lend a Hand", "Finish a quest.", 5, 1, Quests);
        Add("quest50", "Story", "Taskmaster", "Finish 50 quests.", 10, 50, Quests);
        Add("quest250", "Story", "Tireless", "Finish 250 quests.", 25, 250, Quests, dye: 59, title: "the Tireless", botLevel: 35);
        Add("story1", "Story", "A Tale Begins", "Finish a story quest.", 5, 1, Stories);
        Add("story10", "Story", "Storyteller", "Finish 10 story quests.", 10, 10, Stories, dye: 55);
        Add("story50", "Story", "The Storied", "Finish 50 story quests.", 20, 50, Stories, dye: 56, title: "the Storied", botLevel: 30);
        Add("story150", "Story", "Loremaster", "Finish 150 story quests.", 40, 150, Stories, dye: 149, title: "Loremaster");

        // ---- Events
        Add("stage1", "Events", "Answering the Call", "Help win a stage of a world event.", 5, 1, null, "stages");
        Add("stage25", "Events", "Stalwart", "Help win 25 event stages.", 15, 25, null, "stages", dye: 139);
        Add("stage100", "Events", "Bulwark of the Realm", "Help win 100 event stages.", 30, 100, null, "stages", dye: 66, title: "the Stalwart", botLevel: 30);
        Add("goldc1", "Events", "Gold Standard", "Earn a Gold contribution in an event.", 5, 1, null, "golds");
        Add("goldc25", "Events", "Gilded", "Earn 25 Gold contributions.", 15, 25, null, "golds", dye: 119);
        Add("goldc100", "Events", "Unbroken", "Earn 100 Gold contributions.", 50, 100, null, "golds", dye: 145, title: "the Unbroken");
        Add("events5", "Events", "Wherever Needed", "Take part in 5 different events.", 10, 5, null, "set:event");
        Add("events15", "Events", "Everywhere at Once", "Take part in 15 different events.", 20, 15, null, "set:event", dye: 71, title: "the Ever-Present", botLevel: 35);

        // ---- Hunts
        Add("kill100", "Hunts", "Monster Hunter", "Slay 100 monsters (not grey to you).", 5, 100, null, "kills");
        Add("kill1000", "Hunts", "Slayer", "Slay 1,000 monsters.", 15, 1000, null, "kills", dye: 127);
        Add("kill5000", "Hunts", "Scourge of the Wilds", "Slay 5,000 monsters.", 30, 5000, null, "kills", dye: 43, title: "the Relentless", botLevel: 40);
        Add("named1", "Hunts", "Big Game", "Slay a named monster.", 5, 1, null, "named");
        Add("named25", "Hunts", "Trophy Hunter", "Slay 25 named monsters.", 15, 25, null, "named", dye: 129);
        Add("named100", "Hunts", "Master of the Hunt", "Slay 100 named monsters.", 30, 100, null, "named", dye: 74, title: "the Huntsman", botLevel: 35);
        Add("named250", "Hunts", "Bane of Legends", "Slay 250 named monsters.", 50, 250, null, "named", dye: 144, title: "Bane of Legends");
        Add("epic1", "Hunts", "Giant Killer", "Help slay an epic monster.", 25, 1, p => p.KillsEpicBoss, dye: 126);
        Add("dragon1", "Hunts", "Dragonslayer", "Help slay a dragon.", 50, 1, p => p.KillsDragon, dye: 147, title: "Dragonslayer");

        // ---- Exploration
        Add("zone5", "Exploration", "Wanderer", "Visit 5 zones.", 5, 5, null, "set:zone");
        Add("zone15", "Exploration", "Traveller", "Visit 15 zones.", 10, 15, null, "set:zone", dye: 136);
        Add("zone30", "Exploration", "Pathfinder", "Visit 30 zones.", 20, 30, null, "set:zone", dye: 137, title: "the Pathfinder", botLevel: 25);
        Add("zone50", "Exploration", "Cartographer", "Visit 50 zones.", 40, 50, null, "set:zone", dye: 148, title: "the Cartographer");

        // ---- Wonders (RealmPhenomena.cs): each seen once - a realm's own only by its own people - and the lot
        Wonder("angel", "The Angel's Light", "See an angel descend in Albion.", 1);
        Wonder("lady", "The Lady of the Lake", "See the Lady rise from the mist of Llyn Barfog or Avalon Marsh.", 1);
        Wonder("wisps", "Will-o'-the-Wisps", "See the wisps in the misty Albion night.", 1);
        Wonder("knights", "The Ghost Knights", "See the ghost knights ride Salisbury Plains under a full moon.", 1);
        Wonder("thor", "Thor's Hammer", "Be beside one of Thor's lightning strikes.", 2);
        Wonder("aurora", "The Northern Lights", "See the northern lights over Midgard.", 2);
        Wonder("ravens", "Huginn and Muninn", "Be visited by Odin's ravens.", 2);
        Wonder("valkyries", "Ride of the Valkyries", "See the Valkyries ride across the evening sky.", 2);
        Wonder("faeries", "Faerie Mischief", "Be swirled about by Hibernia's faeries.", 3);
        Wonder("ring", "Inside the Ring", "Find a faerie ring under the full moon.", 3);
        Wonder("banshee", "The Banshee's Wail", "Hear the Banshee keen in the night.", 3);
        Wonder("gold", "At the Rainbow's End", "See a rainbow come down after the rain.", 3);
        Wonder("eclipse", "The Darkened Sun", "See an eclipse of the sun.", 0);
        Wonder("bloodmoon", "Blood Moon", "See a blood moon rise.", 0);
        Wonder("star", "Falling Star", "See a falling star come down.", 0);
        Add("wonders7", "Wonders", "Wonderstruck", "See all seven wonders of your realm and the world.", 30, 7, null, "set:wonder", dye: 57,
            title: "the Wonderstruck", botLevel: 30);
        Add("stars10", "Wonders", "Stargazer", "Find 10 star fragments.", 25, 10, null, "stars", dye: 123, title: "the Stargazer", botLevel: 35);

        // ---- RvR
        Add("pvp1", "RvR", "First Blood", "Defeat an enemy of another realm.", 10, 1, PvpKills);
        Add("pvp50", "RvR", "Skirmisher", "Defeat 50 enemies of other realms.", 15, 50, PvpKills, dye: 124);
        Add("pvp500", "RvR", "Warmonger", "Defeat 500 enemies of other realms.", 40, 500, PvpKills, dye: 67, title: "the Warmonger", botLevel: 40);
        Add("rr2", "RvR", "Realm Rank 2", "Reach realm rank 2.", 10, 2, RealmRank);
        Add("rr3", "RvR", "Realm Rank 3", "Reach realm rank 3.", 20, 3, RealmRank, dye: 140);
        Add("rr5", "RvR", "Realm Rank 5", "Reach realm rank 5.", 50, 5, RealmRank, dye: 150, title: "the Valiant");
        Add("tower1", "RvR", "Tower Taker", "Help capture a tower.", 10, 1, p => p.CapturedTowers);
        Add("keep1", "RvR", "Keepbreaker", "Help capture a keep.", 20, 1, p => p.CapturedKeeps, dye: 86, title: "Keepbreaker", botLevel: 45);
        Add("relic1", "RvR", "Relic Bearer", "Help capture a relic.", 50, 1, p => p.CapturedRelics, dye: 151, title: "the Relic Bearer");

        // ---- Reputation (scripts/reputation: Familiar, Trusted, Honoured, Legend)
        Add("rep1", "Reputation", "Familiar Face", "Become Familiar with a faction.", 5, 1, BestRank);
        Add("rep2", "Reputation", "Trusted Ally", "Become Trusted by a faction.", 10, 2, BestRank);
        Add("rep3", "Reputation", "Honoured Friend", "Become Honoured by a faction.", 20, 3, BestRank, dye: 134);
        Add("rep4", "Reputation", "A Legend Among Them", "Become a Legend to a faction.", 40, 4, BestRank, dye: 85);
        Add("repmany", "Reputation", "Friend to Many", "Be Trusted by 3 factions.", 15, 3, TrustedFactions, dye: 132, title: "Friend to Many", botLevel: 30);

        // ---- Collections (CharacterStyle)
        Add("look10", "Collections", "Wardrobe", "Unlock 10 looks.", 5, 10, p => Unlocked(p, "look"));
        Add("look50", "Collections", "Fashionable", "Unlock 50 looks.", 10, 50, p => Unlocked(p, "look"), dye: 78);
        Add("look150", "Collections", "Clotheshorse", "Unlock 150 looks.", 20, 150, p => Unlocked(p, "look"), dye: 84, title: "the Fashionable", botLevel: 20);
        Add("dye10", "Collections", "A Splash of Colour", "Collect 10 dyes.", 5, 10, p => Unlocked(p, "dye"));
        Add("dye30", "Collections", "Palette", "Collect 30 dyes.", 15, 30, p => Unlocked(p, "dye"), dye: 130);
        Add("dye50", "Collections", "Master Dyer", "Collect 50 dyes.", 25, 50, p => Unlocked(p, "dye"), dye: 122, title: "the Colourful", botLevel: 25);
        Add("mount2", "Collections", "Stable Hand", "Own 2 kinds of horse.", 5, 2, p => Unlocked(p, "mount"));
        Add("mount4", "Collections", "Horse Lord", "Own 4 kinds of horse.", 15, 4, p => Unlocked(p, "mount"), dye: 138, title: "the Horse Lord", botLevel: 30);

        // ---- Hardcore (the Hardcore world only: Hardcore.cs) - surviving, raising the fallen, remembering them
        Add("hc_live20", "Hardcore", "Still Breathing", "Reach level 20 without ever dying.", 15, 20, Unbroken, hc: true);
        Add("hc_live30", "Hardcore", "Death-Shy", "Reach level 30 without ever dying.", 20, 30, Unbroken, dye: 152, hc: true);
        Add("hc_live40", "Hardcore", "Unscathed", "Reach level 40 without ever dying.", 30, 40, Unbroken, title: "the Unscathed", hc: true);
        Add("hc_live50", "Hardcore", "Deathless", "Reach level 50 without ever dying.", 60, 50, Unbroken, dye: 153, title: "the Deathless", hc: true);
        Add("hc_raised", "Hardcore", "Back From the Brink", "Be raised before your spirit passes.", 10, 1, null, "hc_raised", hc: true);
        Add("hc_raise1", "Hardcore", "Not Today", "Raise one of the fallen before their spirit passes.", 10, 1, null, "hc_raise", hc: true);
        Add("hc_raise25", "Hardcore", "Lifebringer", "Raise 25 of the fallen before their spirits pass.", 30, 25, null, "hc_raise",
            title: "the Lifebringer", hc: true);
        Add("hc_graves25", "Hardcore", "Mourner", "Read 25 different graves.", 10, 25, null, "set:hcgrave", hc: true);
        Add("hc_graves100", "Hardcore", "Keeper of Names", "Read 100 different graves.", 25, 100, null, "set:hcgrave",
            title: "Keeper of Names", hc: true);

        // ---- the whole lot (worth no points of their own)
        Add("pts100", "Progress", "Accomplished", "Earn 100 achievement points.", 0, 100, Points, title: "the Accomplished", botLevel: 20);
        Add("pts300", "Progress", "Renowned", "Earn 300 achievement points.", 0, 300, Points, dye: 121, title: "the Renowned", botLevel: 40);
    }

    static void Wonder(string id, string name, string desc, int realm) =>
        Add("wonder_" + id, "Wonders", name, desc, 10, 1, null, "set:wonder:" + id, realm: realm);

    // ---------------------------------------------------------------- what the game keeps

    static long Craft(GamePlayer p)
    {
        int best = 0;
        foreach (eCraftingSkill s in Enum.GetValues(typeof(eCraftingSkill)))
        {
            if ((int) s <= 0 || s.ToString().StartsWith('_'))
                continue;
            try
            {
                best = Math.Max(best, p.GetCraftingSkillValue(s));
            }
            catch
            {
                // (not a craft this character has)
            }
        }
        return best;
    }

    static long Quests(GamePlayer p) => p.GetFinishedQuests()?.Count ?? 0;
    static long Unbroken(GamePlayer p) => Hardcore.Deaths(p) == 0 ? p.Level : 0;

    /// <summary>How many they have earned (the graveyard remembers it).</summary>
    public static int EarnedCount(GamePlayer p)
    {
        Rec r = RecOf(p.InternalID);
        lock (r)
            return r.Done.Count;
    }
    static long Stories(GamePlayer p) => p.GetFinishedQuests()?.Count(q => q is StoryQuests.StoryQuest) ?? 0;
    static long PvpKills(GamePlayer p) => (long) p.KillsAlbionPlayers + p.KillsMidgardPlayers + p.KillsHiberniaPlayers;
    static long RealmRank(GamePlayer p) => (p.RealmLevel + 10) / 10;

    static long BestRank(GamePlayer p)
    {
        Reputation.ReputationService.Standing s = Reputation.ReputationService.Of(p);
        if (s == null)
            return 0;
        double best = s.Points.Values.DefaultIfEmpty(0).Max();
        return (long) Reputation.ReputationService.RankOf(best);
    }

    static long TrustedFactions(GamePlayer p)
    {
        Reputation.ReputationService.Standing s = Reputation.ReputationService.Of(p);
        return s == null ? 0 : s.Points.Values.Count(v => Reputation.ReputationService.RankOf(v) >= Reputation.Rank.Trusted);
    }

    static long Unlocked(GamePlayer p, string kind)
    {
        List<DbStyleUnlock> list = CharacterStyle.UnlocksOf(p);
        lock (list)
            return list.Count(u => u.Kind == kind);
    }

    /// <summary>Their achievement points so far.</summary>
    public static long Points(GamePlayer p)
    {
        Rec r = RecOf(p.InternalID);
        lock (r)
            return r.Done.Keys.Sum(id => ById.TryGetValue(id, out Def d) ? d.Points : 0);
    }

    // ---------------------------------------------------------------- the records

    sealed class Rec
    {
        public readonly Dictionary<string, DbAchievement> Counters = new();
        public readonly HashSet<string> Sets = new(StringComparer.OrdinalIgnoreCase);
        public readonly Dictionary<string, DbAchievement> Done = new(StringComparer.OrdinalIgnoreCase);
        public readonly HashSet<DbAchievement> Dirty = new();
    }

    static readonly ConcurrentDictionary<string, Rec> Recs = new();

    static Rec RecOf(string charId) =>
        Recs.GetOrAdd(charId, id =>
        {
            var r = new Rec();
            try
            {
                foreach (DbAchievement a in DOLDB<DbAchievement>.SelectObjects(DB.Column("CharacterId").IsEqualTo(id)))
                {
                    if (a.Kind == "c")
                        r.Counters[a.AchKey] = a;
                    else if (a.Kind == "s")
                        r.Sets.Add(a.AchKey);
                    else if (a.Kind == "d")
                        r.Done[a.AchKey] = a;
                }
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(Achievements)).Warn("achievements: " + ex.Message);
            }
            return r;
        });

    static long Value(GamePlayer p, Rec r, Def d)
    {
        if (d.Stat != null)
        {
            try
            {
                return d.Stat(p);
            }
            catch
            {
                return 0;
            }
        }
        lock (r)
        {
            if (d.Counter.StartsWith("set:"))
            {
                string key = d.Counter[4..];
                if (key.Contains(':'))
                    return r.Sets.Contains(key) ? 1 : 0;      // (one of the set: "set:wonder:thor")
                string pre = key + ":";
                return r.Sets.Count(s => s.StartsWith(pre, StringComparison.OrdinalIgnoreCase));
            }
            return r.Counters.TryGetValue(d.Counter, out DbAchievement c) ? c.Value : 0;
        }
    }

    /// <summary>A count goes up (kills, named, stages, golds).</summary>
    public static void Count(GamePlayer p, string counter, int by = 1)
    {
        if (p == null || string.IsNullOrEmpty(p.InternalID))
            return;
        Rec r = RecOf(p.InternalID);
        lock (r)
        {
            if (!r.Counters.TryGetValue(counter, out DbAchievement c))
            {
                c = new DbAchievement { CharacterId = p.InternalID, Kind = "c", AchKey = counter, EarnedAt = DateTime.Now };
                try
                {
                    GameServer.Database.AddObject(c);
                }
                catch (Exception ex)
                {
                    DOL.Logging.LoggerManager.Create(typeof(Achievements)).Warn("achievement count: " + ex.Message);
                }
                r.Counters[counter] = c;
            }
            c.Value += by;
            r.Dirty.Add(c);
        }
        Check(p, true, counter);
    }

    /// <summary>One of a set (zone:ID, event:Title) - once.</summary>
    public static void Mark(GamePlayer p, string set, string key)
    {
        if (p == null || string.IsNullOrEmpty(p.InternalID) || string.IsNullOrEmpty(key))
            return;
        string k = set + ":" + Clean(key);
        if (k.Length > 250)
            k = k[..250];
        Rec r = RecOf(p.InternalID);
        lock (r)
        {
            if (!r.Sets.Add(k))
                return;
            try
            {
                GameServer.Database.AddObject(new DbAchievement { CharacterId = p.InternalID, Kind = "s", AchKey = k, EarnedAt = DateTime.Now });
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(Achievements)).Warn("achievement mark: " + ex.Message);
            }
        }
        Check(p, true, "set:" + set);
    }

    static void Save(Rec r)
    {
        List<DbAchievement> dirty;
        lock (r)
        {
            if (r.Dirty.Count == 0)
                return;
            dirty = r.Dirty.ToList();
            r.Dirty.Clear();
        }
        foreach (DbAchievement a in dirty)
        {
            try
            {
                GameServer.Database.SaveObject(a);
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(Achievements)).Warn("achievement save: " + ex.Message);
            }
        }
    }

    // ---------------------------------------------------------------- earning them

    /// <summary>Any newly reached (only those of <paramref name="counter"/>, if given): earned, rewarded, and - with
    /// <paramref name="announce"/> - told. Returns those earned.</summary>
    public static List<Def> Check(GamePlayer p, bool announce, string counter = null)
    {
        var got = new List<Def>();
        if (p == null || string.IsNullOrEmpty(p.InternalID))
            return got;
        Rec r = RecOf(p.InternalID);
        for (int pass = 0; pass < 3; pass++)
        {
            bool more = false;
            foreach (Def d in All)
            {
                if (!For(d, p) || (counter != null && d.Counter != counter && !(d.Counter ?? "").StartsWith(counter + ":") &&
                    !d.Id.StartsWith("pts")))
                    continue;
                lock (r)
                    if (r.Done.ContainsKey(d.Id))
                        continue;
                if (Value(p, r, d) < d.Goal)
                    continue;
                if (Earn(p, r, d, announce))
                {
                    got.Add(d);
                    more = true;
                }
            }
            if (!more)
                break;
        }
        if (got.Count > 0)
        {
            if (got.Any(d => d.Dye > 0))
                CharacterStyle.SendState(p);
            if (got.Any(d => d.Title != null))
            {
                Reputation.ReputationService.WearTitle(p);
                Reputation.ReputationService.PushSoon(p);
            }
            Send(p);
        }
        return got;
    }

    static bool Earn(GamePlayer p, Rec r, Def d, bool announce)
    {
        var row = new DbAchievement { CharacterId = p.InternalID, Kind = "d", AchKey = d.Id, Value = d.Points, EarnedAt = DateTime.Now };
        lock (r)
        {
            if (r.Done.ContainsKey(d.Id))
                return false;
            r.Done[d.Id] = row;
        }
        try
        {
            GameServer.Database.AddObject(row);
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(Achievements)).Warn("achievement earned: " + ex.Message);
        }
        if (d.Dye > 0)
        {
            bool first = CharacterStyle.AddDyeCharges(p.InternalID, d.Dye, -1, out _);
            if (announce && first)
                NewClient.Send(p, $"#UNLOCK|dye|0|{Clean(CharacterStyle.DyeInfo(d.Dye).Name)}");
        }
        if (announce)
        {
            p.Out.SendMessage($"Achievement: {d.Name}{(d.Points > 0 ? $" (+{d.Points} points)" : "")} - {d.Desc}{Rewards(d, " Reward: ")}",
                eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            NewClient.Send(p, $"#UNLOCK|ach|0|{Clean(d.Name)}{(d.Points > 0 ? $" - {d.Points} points" : "")}");
        }
        return true;
    }

    static string Rewards(Def d, string lead)
    {
        var parts = new List<string>();
        if (d.Dye > 0)
        {
            var info = CharacterStyle.DyeInfo(d.Dye);
            parts.Add($"{info.Name} dye ({CharacterStyle.TierNames[Math.Clamp(info.Tier, 0, 3)]})");
        }
        if (d.Title != null)
            parts.Add($"the title \"{d.Title}\"");
        return parts.Count == 0 ? "" : lead + string.Join(", ", parts) + ".";
    }

    // ---------------------------------------------------------------- the hooks

    static readonly ConcurrentDictionary<GamePlayer, ECSGameTimer> Sweeps = new();

    [ScriptLoadedEvent]
    public static void OnScriptLoaded(DOLEvent e, object sender, EventArgs args)
    {
        GameServer.Database.RegisterDataObject(typeof(DbAchievement));
    }

    [GameServerStartedEvent]
    public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
    {
        GameEventMgr.AddHandler(GamePlayerEvent.GameEntered, OnEntered);
        GameEventMgr.AddHandler(GamePlayerEvent.Quit, OnQuit);
        GameEventMgr.AddHandler(GameLivingEvent.Dying, OnDying);
    }

    static void OnEntered(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is not GamePlayer p)
            return;
        try
        {
            if (p.CurrentZone != null)
                Mark(p, "zone", p.CurrentZone.ID.ToString());
            // what was done before (or while this didn't exist): earned quietly, told once
            List<Def> got = Check(p, false);
            if (got.Count > 0)
            {
                int pts = got.Sum(d => d.Points);
                p.Out.SendMessage($"{got.Count} achievement{(got.Count == 1 ? "" : "s")} earned from what you've already done ({pts} points) - " +
                    "see the Hero panel's ACHIEVEMENTS page.", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            }
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(Achievements)).Warn("achievements on entering: " + ex.Message);
        }
        if (Sweeps.TryRemove(p, out ECSGameTimer old))
            old.Stop();
        int tick = 0;
        Sweeps[p] = new ECSGameTimer(p, _ =>
        {
            if (p.ObjectState != GameObject.eObjectState.Active || p.Client == null)
                return 10000;
            try
            {
                if (p.CurrentZone != null)
                    Mark(p, "zone", p.CurrentZone.ID.ToString());
                if (++tick % 3 == 0)
                {
                    Check(p, true);
                    Save(RecOf(p.InternalID));
                }
            }
            catch (Exception ex)
            {
                DOL.Logging.LoggerManager.Create(typeof(Achievements)).Warn("achievement sweep: " + ex.Message);
            }
            return 10000;
        }, 10000);
    }

    static void OnQuit(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is not GamePlayer p)
            return;
        if (Sweeps.TryRemove(p, out ECSGameTimer t))
            t.Stop();
        if (!string.IsNullOrEmpty(p.InternalID) && Recs.TryGetValue(p.InternalID, out Rec r))
            Save(r);
    }

    /// <summary>A monster died: those who earned its experience (and their group nearby) count it.</summary>
    static void OnDying(DOLEvent e, object sender, EventArgs args)
    {
        if (sender is not GameNPC dead || dead is GameBot || dead.Realm != eRealm.None)
            return;
        try
        {
            var credited = new HashSet<GamePlayer>();
            lock (dead.XpGainersLock)
            {
                foreach (GameLiving g in dead.XPGainers.Keys)
                {
                    GamePlayer gp = g as GamePlayer;
                    if (gp == null && g is GameNPC pet && pet.Brain is IControlledBrain cb)
                        gp = cb.GetPlayerOwner();
                    if (gp != null)
                        credited.Add(gp);
                }
            }
            foreach (GamePlayer p in credited.ToList())
                if (p.Group != null)
                    foreach (GamePlayer m in p.Group.GetPlayersInTheGroup())
                        if (m.IsWithinRadius(dead, 5000))
                            credited.Add(m);
            bool named = LootUses.IsNamed(dead);
            foreach (GamePlayer p in credited)
            {
                if (!p.IsObjectGreyCon(dead))
                    Count(p, "kills");
                if (named)
                    Count(p, "named");
            }
        }
        catch (Exception ex)
        {
            DOL.Logging.LoggerManager.Create(typeof(Achievements)).Warn("achievement kill: " + ex.Message);
        }
    }

    /// <summary>A world event's stage won (DynamicEventRuntime.GiveRewards): its count, a Gold, the event itself.</summary>
    public static void EventStage(GamePlayer p, string eventTitle, int tier)
    {
        if (p == null)
            return;
        Mark(p, "event", eventTitle);
        Count(p, "stages");
        if (tier >= 3)
            Count(p, "golds");
    }

    // ---------------------------------------------------------------- titles

    /// <summary>The titles their achievements gave (a bot's: its own, see BotTitle).</summary>
    public static List<(string Title, bool Hard)> TitlesOf(GameLiving who)
    {
        var list = new List<(string, bool)>();
        if (who is GamePlayer p && !string.IsNullOrEmpty(p.InternalID))
        {
            Rec r = RecOf(p.InternalID);
            lock (r)
                foreach (Def d in All)
                    if (d.Title != null && r.Done.ContainsKey(d.Id))
                        list.Add((d.Title, d.BotLevel == 0));
        }
        else if (who is GameBot b && BotTitle(b) is string t)
            list.Add((t, false));
        return list;
    }

    /// <summary>A world bot's achievement title, the same every time (from its name): about a third of those level 20 and
    /// up wear one, out of those their level could have earned (never the hardest ones).</summary>
    public static string BotTitle(GameBot b)
    {
        if (b == null || b.Level < 20 || b.IsPersonalCompanion || string.IsNullOrEmpty(b.Name))
            return null;
        uint h = 2166136261;
        foreach (char c in b.Name + "#ach")
            h = (h ^ c) * 16777619;
        if (h % 100 >= 33)
            return null;
        var pool = All.Where(d => d.Title != null && d.BotLevel > 0 && d.BotLevel <= b.Level).ToList();
        return pool.Count == 0 ? null : pool[(int) ((h >> 8) % (uint) pool.Count)].Title;
    }

    // ---------------------------------------------------------------- the page

    /// <summary>The ACHIEVEMENTS page's state: "#ACH|sum|points|done|total", then each
    /// "#ACH|a|id|category|name|description|points|progress|goal|done|reward|title|dye tier", then "#ACH|end".</summary>
    public static void Send(GamePlayer p)
    {
        if (p == null || !NewClient.Is(p))
            return;
        Rec r = RecOf(p.InternalID);
        int done;
        lock (r)
            done = All.Count(d => For(d, p) && r.Done.ContainsKey(d.Id));
        NewClient.Send(p, $"#ACH|sum|{Points(p)}|{done}|{All.Count(d => For(d, p))}");
        foreach (Def d in All.Where(d => For(d, p)))
        {
            bool isDone;
            lock (r)
                isDone = r.Done.ContainsKey(d.Id);
            long v = Math.Min(Value(p, r, d), d.Goal);
            if (isDone)
                v = d.Goal;
            int tier = d.Dye > 0 ? CharacterStyle.DyeInfo(d.Dye).Tier : -1;
            NewClient.Send(p, $"#ACH|a|{d.Id}|{d.Cat}|{Clean(d.Name)}|{Clean(d.Desc)}|{d.Points}|{Math.Max(0, v)}|{d.Goal}|{(isDone ? 1 : 0)}|" +
                $"{Clean(Rewards(d, "").TrimEnd('.'))}|{Clean(d.Title ?? "")}|{tier}");
        }
        NewClient.Send(p, "#ACH|end");
    }

    public static string Command(GamePlayer p, string[] args)
    {
        string sub = args.Length > 1 ? args[1].ToLowerInvariant() : "";
        switch (sub)
        {
            case "":
                Check(p, true);
                if (NewClient.Is(p))
                {
                    Send(p);
                    return null;
                }
                return Summary(p);
            case "list":
                return Summary(p);
            case "title":
            {
                if (args.Length < 3 || !ById.TryGetValue(args[2], out Def d) || d.Title == null)
                    return "Usage: /achievements title <achievement id>";
                Rec r = RecOf(p.InternalID);
                lock (r)
                    if (!r.Done.ContainsKey(d.Id))
                        return $"You haven't earned {d.Name} yet.";
                return Reputation.ReputationService.LockTitle(p, d.Title);
            }
            case "bots":
            {
                if (p.Client.Account.PrivLevel < (uint) ePrivLevel.GM)
                    return "Only a GM can do that.";
                GameBot[] bots = AutonomousBotRegistry.Snapshot().Where(b => b != null).ToArray();
                var titled = bots.Select(b => (b, t: BotTitle(b))).Where(x => x.t != null).ToList();
                return $"World bots: {bots.Length}, level 20+: {bots.Count(b => b.Level >= 20)}, wearing an achievement title: {titled.Count}. " +
                    string.Join(", ", titled.Take(6).Select(x => $"{x.b.Name} ({x.b.Level}) {x.t} / worn: {Reputation.ReputationService.TitleFor(x.b)}"));
            }
            case "grant":
            case "count":
            {
                if (p.Client.Account.PrivLevel < (uint) ePrivLevel.GM)
                    return "Only a GM can do that.";
                if (sub == "grant")
                {
                    if (args.Length < 3 || !ById.TryGetValue(args[2], out Def d))
                        return "Usage: /achievements grant <id>";
                    Earn(p, RecOf(p.InternalID), d, true);
                    CharacterStyle.SendState(p);
                    Send(p);
                    return $"Granted {d.Name}.";
                }
                if (args.Length < 4 || !int.TryParse(args[3], out int n))
                    return "Usage: /achievements count <kills|named|stages|golds> <n>   or   count zone|event <name> 1";
                if (args[2] is "zone" or "event")
                    for (int k = 0; k < n; k++)
                        Mark(p, args[2], args.Length > 4 ? args[4] + k : "test" + k);
                else
                    Count(p, args[2], n);
                return $"Counted {n} {args[2]}.";
            }
        }
        return "Usage: /achievements [list | title <id>]";
    }

    static string Summary(GamePlayer p)
    {
        Rec r = RecOf(p.InternalID);
        var sb = new StringBuilder($"Achievements: {Points(p)} points.\n");
        foreach (string cat in Categories)
        {
            var defs = All.Where(d => d.Cat == cat && For(d, p)).ToList();
            int done;
            lock (r)
                done = defs.Count(d => r.Done.ContainsKey(d.Id));
            sb.Append($"{cat}: {done}/{defs.Count}\n");
        }
        return sb.ToString().TrimEnd();
    }

    static string Clean(string s) => (s ?? "").Replace("|", "/").Replace(";", ",").Replace("~", "-").Replace("\n", " ");
}

[CmdAttribute("&achievements", ePrivLevel.Player, "Your achievements: what you've done, their points and rewards",
    "/achievements [list | title <id>]")]
public class AchievementsCommandHandler : AbstractCommandHandler, ICommandHandler
{
    public void OnCommand(GameClient client, string[] args)
    {
        GamePlayer p = client?.Player;
        if (p == null)
            return;
        string said = Achievements.Command(p, args);
        if (!string.IsNullOrEmpty(said))
            foreach (string line in said.Split('\n'))
                p.Out.SendMessage(line, eChatType.CT_System, eChatLoc.CL_SystemWindow);
    }
}

/// <summary>A character's achievement record: a count, one of a set, or one earned.</summary>
[DataTable(TableName = "achievement")]
public class DbAchievement : DataObject
{
    private string _characterId = "";
    private string _kind = "";
    private string _key = "";
    private int _value;
    private DateTime _when = DateTime.Now;

    [DataElement(AllowDbNull = false, Index = true)]
    public string CharacterId { get => _characterId; set { Dirty = true; _characterId = value; } }
    [DataElement(AllowDbNull = false)]
    public string Kind { get => _kind; set { Dirty = true; _kind = value; } }
    [DataElement(AllowDbNull = false, Varchar = 255)]
    public string AchKey { get => _key; set { Dirty = true; _key = value; } }
    [DataElement(AllowDbNull = false)]
    public int Value { get => _value; set { Dirty = true; _value = value; } }
    [DataElement(AllowDbNull = false)]
    public DateTime EarnedAt { get => _when; set { Dirty = true; _when = value; } }
}
