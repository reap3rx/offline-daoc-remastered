using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;
using DOL.Database;
using DOL.GS.PacketHandler;
using DOL.GS.Quests;
using Newtonsoft.Json;

namespace DOL.GS.StoryQuests
{
    /// <summary>
    /// The Quest Journal as a book (owner 2026-12-01: "a book ... the left side being kind of like a menu, defaulting to
    /// open to Active Quests and Bounties/tasks underneath that ... Active Quests, Completed Quests, Zone Quests, Realm
    /// Quests, Companion Quests, Epic Quests ... If there isn't any active quests under those categories, there would be
    /// like breadcrumbs ... '&lt;Quest Giver&gt; is looking for new &lt;class&gt; to meet them in &lt;location&gt;' ... The right side of
    /// the book would produce the quest window that you see when you talk to the quest giver ... a short summary of
    /// what you've already done in that quest chain").
    /// "/journal list" sends "#JBOOK|{json}": your quests (active, finished) and the leads - each with its key, its
    /// category, title, level and zone. "/journal page key" sends "#JPAGE|{json}": that one's page - the giver's words,
    /// what to do now, the rewards, its chain (each quest's recap) and, finished, how it ended.
    /// Categories: zone, realm, class, epic, companion, bounty (bounties and tasks).
    /// A story quest's recap and its chain's name are the quest file's "recap" / "chain" (still to be written: the client
    /// shows a placeholder where they're missing).
    /// </summary>
    public static class JournalBook
    {
        public const string ListPrefix = "#JBOOK|";
        public const string PagePrefix = "#JPAGE|";
        public const int LeadsPerCategory = 14;

        static bool Same(string a, string b) => string.Equals(a, b, StringComparison.OrdinalIgnoreCase);

        // ---------------------------------------------------------------- what kind of quest

        /// <summary>A story quest's category: the companion files, an epic, a class's own, else its zone's.</summary>
        public static string CategoryOf(StoryQuestDef d)
        {
            if (d == null)
                return "zone";
            if ((d.File?.Name ?? "").Contains("companion", StringComparison.OrdinalIgnoreCase))
                return "companion";
            if (Same(d.Kind, "epic"))
                return "epic";
            return d.Classes.Count > 0 ? "class" : "zone";
        }

        public static string CategoryOf(AbstractQuest q)
        {
            switch (q)
            {
                case StoryQuest s:
                    return CategoryOf(s.Def);
                case DataQuest dq:
                    return string.IsNullOrWhiteSpace(dq.DBDataQuest?.AllowedClasses) ? "zone" : "class";
            }
            string n = q.GetType().Name;
            if (n == "BountyQuest")
                return "bounty";
            if (n == "FactionReputationQuest")
                return "realm";
            if (n.EndsWith("_50") || n.StartsWith("SluaghbinderEpic"))
                return "epic";
            for (Type t = q.GetType(); t != null; t = t.BaseType)
                if (t.Name is "DailyQuest" or "WeeklyQuest" or "MonthlyQuest")
                    return "bounty";
            return "zone";
        }

        // ---------------------------------------------------------------- chains

        /// <summary>The chain a story quest is part of, in order: from the first (no Requires) through each that requires
        /// one before it (a branch's quests after their parent). One quest alone is a chain of one.</summary>
        public static List<StoryQuestDef> ChainOf(IEnumerable<StoryQuestDef> all, StoryQuestDef q)
        {
            var list = all.Where(x => x.File == q.File || q.File == null).ToList();
            var byId = list.GroupBy(x => x.Id, StringComparer.OrdinalIgnoreCase).ToDictionary(g => g.Key, g => g.First(), StringComparer.OrdinalIgnoreCase);
            StoryQuestDef head = q;
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { q.Id };
            while (!string.IsNullOrEmpty(head.Requires) && byId.TryGetValue(head.Requires, out StoryQuestDef r) && seen.Add(r.Id))
                head = r;
            var chain = new List<StoryQuestDef> { head };
            for (int i = 0; i < chain.Count; i++)
                foreach (StoryQuestDef n in list.Where(x => Same(x.Requires, chain[i].Id)))
                    if (!chain.Contains(n))
                        chain.Add(n);
            return chain;
        }

        /// <summary>A chain's name: its first quest's "chain", else that quest's title (until they're named).</summary>
        public static string ChainName(List<StoryQuestDef> chain) =>
            chain.Count == 0 ? "" : !string.IsNullOrWhiteSpace(chain[0].Chain) ? chain[0].Chain : chain[0].Title;

        /// <summary>The chain for a page: its name and the quests you've finished in it (each with its recap), then this
        /// one ("now" when it's under way or offered, "this" when it's the finished one shown). Null for a quest alone.</summary>
        public static object ChainInfo(GamePlayer p, StoryQuestDef q, bool finished)
        {
            if (q == null)
                return null;
            var chain = ChainOf(StoryQuestManager.Quests, q);
            if (chain.Count < 2)
                return null;
            var quests = new List<object>();
            foreach (StoryQuestDef x in chain)
            {
                if (Same(x.Id, q.Id))
                {
                    quests.Add(new { title = x.Title, recap = finished ? RecapFor(p, x) : "", state = finished ? "this" : "now" });
                    break;
                }
                if (p != null && StoryQuestManager.Done(p, x.Id))
                    quests.Add(new { title = x.Title, recap = RecapFor(p, x), state = "done" });
            }
            return new { name = ChainName(chain), count = chain.Count, quests };
        }

        /// <summary>What you did in a story quest you finished: the recap of the ending you came to, else the quest's.</summary>
        public static string RecapFor(GamePlayer p, StoryQuestDef x)
        {
            StoryQuest f = p?.GetFinishedQuests().OfType<StoryQuest>().FirstOrDefault(s => Same(s.QuestId, x.Id));
            string end = string.IsNullOrEmpty(f?.EndingTaken) ? "default" : f.EndingTaken;
            return x.Endings.TryGetValue(end, out EndingDef e) && !string.IsNullOrWhiteSpace(e.Recap) ? e.Recap : x.Recap ?? "";
        }

        // ---------------------------------------------------------------- the classic quests (DataQuest rows)

        static List<DbDataQuest> _classic;
        static readonly ConcurrentDictionary<int, DataQuest> _probe = new();
        static readonly ConcurrentDictionary<string, string> _giverZone = new();   // "id|realm" -> zone ("" none)

        static List<DbDataQuest> Classic()
        {
            if (_classic == null)
            {
                try { _classic = DOLDB<DbDataQuest>.SelectAllObjects().ToList(); }
                catch (Exception) { _classic = new List<DbDataQuest>(); }
            }
            return _classic;
        }

        /// <summary>Where a classic quest's giver stands, for a realm ("" when none of that realm gives it).</summary>
        static string GiverZone(DbDataQuest d, eRealm realm)
        {
            return _giverZone.GetOrAdd($"{d.ID}|{(int) realm}", _ =>
            {
                try
                {
                    GameNPC n = WorldMgr.GetNPCsByNameFromRegion(d.StartName ?? "", d.StartRegionID, realm)?.FirstOrDefault();
                    return n?.CurrentZone?.Description ?? "";
                }
                catch (Exception) { return ""; }
            });
        }

        static string ZoneAt(GameObject o) => o?.CurrentZone?.Description ?? "";

        static string ClassNames(string allowed)
        {
            var names = new List<string>();
            foreach (string s in (allowed ?? "").Split('|', StringSplitOptions.RemoveEmptyEntries))
                if (int.TryParse(s, out int id) && ScriptMgr.FindCharacterClass(id) is ICharacterClass c)
                    names.Add(c.Name);
            return string.Join(", ", names);
        }

        // ---------------------------------------------------------------- where each quest is

        static string ZoneOf(GamePlayer p, AbstractQuest q)
        {
            switch (q)
            {
                case StoryQuest s when s.Def != null:
                    return StoryZone(s.Def);
                case DataQuest dq when dq.DBDataQuest != null:
                    string z = GiverZone(dq.DBDataQuest, p.Realm);
                    return z != "" ? z : dq.StartObject != null ? ZoneAt(dq.StartObject) : "";
                case RewardQuest rq when rq.QuestGiver != null:
                    return ZoneAt(rq.QuestGiver);
            }
            return "";
        }

        static string StoryZone(StoryQuestDef d)
        {
            StoryNpcDef g = StoryQuestManager.NpcDef(d.Giver);
            return g != null && WorldMgr.GetZone((ushort) g.Zone) is Zone z ? z.Description : "";
        }

        static string GiverName(AbstractQuest q) => q switch
        {
            StoryQuest s => StoryQuestManager.NpcDef(s.Def?.Giver)?.Name ?? "",
            DataQuest dq => dq.DBDataQuest?.StartName ?? "",
            RewardQuest rq => rq.QuestGiver?.Name ?? "",
            _ => "",
        };

        static string Goal(AbstractQuest q)
        {
            try
            {
                if (q is StoryQuest s)
                    return s.Goals.FirstOrDefault()?.Description ?? s.Step_?.Goal ?? "";
                if (q is RewardQuest rq && rq.Goals.Count > 0)
                    return string.Join("\n", rq.Goals.Select(g => g.Description));
                return q.Description ?? "";
            }
            catch (Exception) { return ""; }
        }

        static string Offer(GamePlayer p, AbstractQuest q)
        {
            try
            {
                return q switch
                {
                    StoryQuest s => StoryQuestManager.Fill(p, s.Def?.Offer ?? ""),
                    DataQuest dq => Behaviour.BehaviourUtils.GetPersonalizedMessage(dq.Story ?? "", p),
                    RewardQuest rq => rq.Story ?? "",
                    _ => q.Description ?? "",
                };
            }
            catch (Exception) { return ""; }
        }

        static string Key(AbstractQuest q) => q switch
        {
            StoryQuest s => "s:" + s.QuestId,
            DataQuest dq => "q:" + dq.ID,
            _ => "t:" + q.GetType().Name,
        };

        // ---------------------------------------------------------------- the list

        public static void SendList(GamePlayer p)
        {
            if (!NewClient.Is(p))
                return;
            var active = new List<object>();
            foreach (var (q, idx) in p.QuestList.ToList())
            {
                if (q is StoryQuest st && st.Step <= 0)
                    continue;
                active.Add(new
                {
                    k = "a:" + idx, cat = CategoryOf(q), title = q.Name, lvl = q.Level, zone = ZoneOf(p, q), goal = Goal(q),
                    group = q is StoryQuest sg && sg.Def?.Group == true,
                });
            }
            if (p.GameTask is AbstractTask task && task.TaskActive)
                active.Add(new { k = "task", cat = "bounty", title = task.Name, lvl = (int) p.Level, zone = "", goal = task.Description, group = false });
            var done = new List<object>();
            var seen = new HashSet<string>();
            foreach (AbstractQuest q in p.GetFinishedQuests())
            {
                string k = Key(q);
                if (!seen.Add(k))
                    continue;
                bool sad = q is StoryQuest s && s.Def != null && s.Def.Endings.TryGetValue(s.EndingTaken ?? "", out EndingDef e) && e.Tragic;
                done.Add(new { k, cat = CategoryOf(q), title = q.Name, lvl = q.Level, zone = ZoneOf(p, q), sad });
            }
            NewClient.Send(p, ListPrefix + JsonConvert.SerializeObject(new
            {
                here = ZoneAt(p), cls = p.CharacterClass?.Name ?? "", lvl = (int) p.Level, active, done, leads = Leads(p),
            }));
        }

        /// <summary>Where to begin: the quests you could take now and haven't, each as a line about its giver - nearest your
        /// level first, this zone's before others, a handful per category.</summary>
        public static List<object> Leads(GamePlayer p)
        {
            var found = new List<(string cat, string k, string text, int lvl, string zone)>();
            string here = ZoneAt(p);
            foreach (StoryQuestDef d in StoryQuestManager.Quests)
            {
                if (d.Level > p.Level + 4 || !StoryQuestManager.CanTake(p, d))
                    continue;
                string giver = StoryQuestManager.NpcDef(d.Giver)?.Name ?? "Someone";
                string zone = StoryZone(d);
                string cat = CategoryOf(d);
                string text = cat == "class" ? $"{giver} is looking for {Plural(p.CharacterClass?.Name)} to meet them in {Where(zone)}."
                    : cat == "companion" ? $"{giver} has word of a companion, in {Where(zone)}."
                    : $"{giver} is looking for help in {Where(zone)}.";
                found.Add((cat, "h:s:" + d.Id, text, d.Level, zone));
            }
            foreach (DbDataQuest db in Classic())
            {
                if (db.MinLevel > p.Level + 4 || db.MaxLevel < p.Level || string.IsNullOrEmpty(db.StartName))
                    continue;
                string zone = GiverZone(db, p.Realm);
                if (zone == "")
                    continue;                                   // (no one of your realm gives it)
                DataQuest dq = _probe.GetOrAdd(db.ID, _ => new DataQuest(db));
                bool ok;
                try { ok = dq.CheckQuestQualification(p) && ClassicQuests.RaceAllowed(db.ID, p); }
                catch (Exception) { ok = false; }
                if (!ok)
                    continue;
                bool cls = !string.IsNullOrWhiteSpace(db.AllowedClasses);
                string text = cls ? $"{db.StartName} is looking for new {Plural(p.CharacterClass?.Name)} to meet them in {Where(zone)}."
                    : $"{db.StartName} is looking for help in {Where(zone)}.";
                found.Add((cls ? "class" : "zone", "h:q:" + db.ID, text, db.MinLevel, zone));
            }
            return found.GroupBy(f => f.cat)
                .SelectMany(g => g.OrderBy(f => Same(f.zone, here) ? 0 : 1).ThenBy(f => Math.Abs(f.lvl - p.Level)).Take(LeadsPerCategory))
                .Select(f => (object) new { f.k, f.cat, title = f.text, f.lvl, f.zone }).ToList();
        }

        static string Where(string zone) => string.IsNullOrEmpty(zone) ? "the realm" : zone;

        public static string Plural(string cls)
        {
            if (string.IsNullOrEmpty(cls))
                return "adventurers";
            return cls.EndsWith("s") || cls.EndsWith("x") ? cls + "es" : cls.EndsWith("man") ? cls[..^3] + "men" : cls + "s";
        }

        // ---------------------------------------------------------------- a page

        public static void SendPage(GamePlayer p, string key)
        {
            if (!NewClient.Is(p) || string.IsNullOrEmpty(key))
                return;
            object page = Page(p, key);
            if (page != null)
                NewClient.Send(p, PagePrefix + JsonConvert.SerializeObject(page));
        }

        static object Page(GamePlayer p, string key)
        {
            if (key == "task" && p.GameTask is AbstractTask t)
                return new { k = key, state = "active", cat = "bounty", title = t.Name, lvl = (int) p.Level, zone = "", giver = "", offer = "",
                    goal = t.Description, summary = "" };
            if (key.StartsWith("h:s:") && StoryQuestManager.Quest(key[4..]) is StoryQuestDef hd)
                return Lead(StoryQuestManager.NpcDef(hd.Giver)?.Name ?? "", StoryZone(hd), hd.Level, CategoryOf(hd), key, ChainInfo(p, hd, false));
            if (key.StartsWith("h:q:") && int.TryParse(key[4..], out int hid) && Classic().FirstOrDefault(x => x.ID == hid) is DbDataQuest hdb)
                return Lead(hdb.StartName, GiverZone(hdb, p.Realm), hdb.MinLevel,
                    string.IsNullOrWhiteSpace(hdb.AllowedClasses) ? "zone" : "class", key, null, ClassNames(hdb.AllowedClasses));
            if (key.StartsWith("a:") && byte.TryParse(key[2..], out byte idx))
            {
                AbstractQuest q = p.QuestList.FirstOrDefault(kv => kv.Value == idx).Key;
                return q == null ? null : QuestPage(p, q, key, false, idx);
            }
            AbstractQuest f = p.GetFinishedQuests().FirstOrDefault(x => Key(x) == key);
            return f == null ? null : QuestPage(p, f, key, true, -1);
        }

        /// <summary>A lead's page: who and where, the level - their story is theirs to tell.</summary>
        static object Lead(string giver, string zone, int lvl, string cat, string key, object chain, string classes = "")
        {
            return new
            {
                k = key, state = "lead", cat, title = $"Seek out {giver}", lvl, zone, giver, classes,
                offer = $"{giver} is waiting in {Where(zone)}. Find them and hear what they have to ask.", goal = $"Speak with {giver} in {Where(zone)}.",
                summary = "", chain,
            };
        }

        static object QuestPage(GamePlayer p, AbstractQuest q, string key, bool finished, int idx)
        {
            var page = new Dictionary<string, object>
            {
                ["k"] = key, ["state"] = finished ? "done" : "active", ["cat"] = CategoryOf(q), ["title"] = q.Name, ["lvl"] = q.Level,
                ["zone"] = ZoneOf(p, q), ["giver"] = GiverName(q), ["offer"] = Offer(p, q), ["goal"] = finished ? "" : Goal(q), ["idx"] = idx,
            };
            switch (q)
            {
                case StoryQuest s when s.Def != null:
                {
                    page["summary"] = s.Def.Summary ?? "";
                    page["group"] = s.Def.Group;
                    page["carry"] = s.Items;
                    page["recap"] = finished ? RecapFor(p, s.Def) : "";
                    page["chain"] = ChainInfo(p, s.Def, finished);
                    if (finished)
                    {
                        string end = string.IsNullOrEmpty(s.EndingTaken) ? "default" : s.EndingTaken;
                        EndingDef e = s.Def.Endings.TryGetValue(end, out EndingDef ed) ? ed : null;
                        page["ending"] = new { text = StoryQuestManager.Fill(p, e?.Text ?? ""), sad = e?.Tragic ?? false };
                        page["rewards"] = StoryDialog.Rewards(p, s.Def, s.Def.Endings.Count > 0 ? end : null);
                        page["chosen"] = s.GetCustomProperty("c") ?? "";
                    }
                    else
                        page["rewards"] = StoryDialog.Rewards(p, s.Def, null);
                    break;
                }
                case DataQuest dq:
                {
                    page["summary"] = dq.DBDataQuest?.Description ?? "";
                    page["recap"] = "";
                    page["classes"] = ClassNames(dq.DBDataQuest?.AllowedClasses);
                    if (finished)
                        page["ending"] = new { text = Fill(p, dq.FinishText), sad = false };
                    long money = 0;
                    foreach (string m in (dq.DBDataQuest?.RewardMoney ?? "").Split('|'))
                        if (long.TryParse(m, out long v))
                            money += v;
                    page["rewards"] = new
                    {
                        xp = 0L, copper = money, marks = 0, endings = 1,
                        items = dq.FinalRewards.Select(t => StoryDialog.Card(p, t)).Where(x => x != null).ToList(),
                        choice = dq.OptionalRewards.Select(t => StoryDialog.Card(p, t)).Where(x => x != null).ToList(),
                    };
                    page["chain"] = ClassicChain(p, dq.DBDataQuest, finished);
                    break;
                }
                case RewardQuest rq:
                {
                    page["summary"] = rq.Summary ?? "";
                    page["recap"] = "";
                    if (finished)
                        page["ending"] = new { text = rq.Conclusion ?? "", sad = false };
                    try
                    {
                        page["rewards"] = new
                        {
                            xp = rq.Rewards.Experience, copper = rq.Rewards.Money, marks = 0, endings = 1,
                            items = rq.Rewards.BasicItems.Select(t => StoryDialog.Card(p, t)).Where(x => x != null).ToList(),
                            choice = rq.Rewards.OptionalItems.Select(t => StoryDialog.Card(p, t)).Where(x => x != null).ToList(),
                        };
                    }
                    catch (Exception) { }
                    break;
                }
                default:
                    page["summary"] = "";
                    page["recap"] = "";
                    break;
            }
            return page;
        }

        static string Fill(GamePlayer p, string s)
        {
            try { return Behaviour.BehaviourUtils.GetPersonalizedMessage(s ?? "", p); }
            catch (Exception) { return s ?? ""; }
        }

        /// <summary>A classic quest's chain, by its QuestDependency names: the ones before it you've finished, then it.</summary>
        static object ClassicChain(GamePlayer p, DbDataQuest d, bool finished)
        {
            if (d == null)
                return null;
            var byName = Classic().GroupBy(x => x.Name ?? "", StringComparer.OrdinalIgnoreCase).ToDictionary(g => g.Key, g => g.First(), StringComparer.OrdinalIgnoreCase);
            var before = new List<DbDataQuest>();
            var seen = new HashSet<int> { d.ID };
            DbDataQuest at = d;
            while (true)
            {
                string dep = (at.QuestDependency ?? "").Split('|', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
                if (dep == null || !byName.TryGetValue(dep, out DbDataQuest prev) || !seen.Add(prev.ID))
                    break;
                before.Insert(0, prev);
                at = prev;
            }
            if (before.Count == 0)
                return null;
            var doneNames = new HashSet<string>(p.GetFinishedQuests().Select(x => x.Name), StringComparer.OrdinalIgnoreCase);
            var quests = before.Where(x => doneNames.Contains(x.Name)).Select(x => (object) new { title = x.Name, recap = "", state = "done" }).ToList();
            quests.Add(new { title = d.Name, recap = "", state = finished ? "this" : "now" });
            return new { name = before[0].Name, count = before.Count + 1, quests };
        }

        // ---------------------------------------------------------------- giving one up

        public static void Abandon(GamePlayer p, byte idx)
        {
            AbstractQuest q = p.QuestList.FirstOrDefault(kv => kv.Value == idx).Key;
            if (q == null)
                return;
            q.AbortQuest();
            SendList(p);
        }
    }
}

namespace DOL.GS.Commands
{
    [CmdAttribute("&journal", ePrivLevel.Player, "The quest journal's book (the new client)", "/journal list | page <key> | abandon <index>")]
    public class JournalCommandHandler : AbstractCommandHandler, ICommandHandler
    {
        public void OnCommand(GameClient client, string[] args)
        {
            GamePlayer p = client?.Player;
            if (p == null)
                return;
            string what = args.Length > 1 ? args[1].ToLowerInvariant() : "list";
            switch (what)
            {
                case "page" when args.Length > 2:
                    StoryQuests.JournalBook.SendPage(p, args[2]);
                    break;
                case "abandon" when args.Length > 2 && byte.TryParse(args[2], out byte i):
                    StoryQuests.JournalBook.Abandon(p, i);
                    break;
                default:
                    StoryQuests.JournalBook.SendList(p);
                    break;
            }
        }
    }
}
