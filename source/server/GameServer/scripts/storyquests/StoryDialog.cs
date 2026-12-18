using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;
using DOL.Database;
using DOL.GS.DynamicEvents;
using DOL.GS.PacketHandler;
using DOL.GS.PacketHandler.Client.v168;
using Newtonsoft.Json;

namespace DOL.GS.StoryQuests
{
    /// <summary>
    /// The story quests' people talking to the new client (owner 2026-11-06: "a much more readable dialogue UI ... tied
    /// into making a quest window (kind of like WoW) where you can see the quest lore and possible rewards ... More use of
    /// the chat bubbles"). What a story NPC says goes to the new client as "#DLG|{json}" (NewClient's channel): the
    /// dialogue window shows the words with each [keyword] as a button, and for a quest offer the quest window's parts -
    /// its title, level, GROUP, what it asks, and every reward it can give (items with their bonuses and lore); for a
    /// reward choice, the items to pick from. The first sentence also floats over the speaker's head (NpcSpeech).
    /// "#QLOG|{json}" tells the journal a story quest's lore and rewards. The [keyword] answer stays a whisper.
    /// </summary>
    public static class StoryDialog
    {
        public const string Prefix = "#DLG|";
        public const string LogPrefix = "#QLOG|";

        static readonly Regex Brackets = new(@"\[([^\]]+)\]");
        static readonly Regex StageDirections = new(@"\([^()]*\)");

        /// <param name="kind">talk / offer / choice / reward / end / idle</param>
        public static void Say(GamePlayer p, GameNPC npc, string text, string kind = "talk", StoryQuestDef q = null,
            StoryQuest s = null, string ending = null, bool bubble = true)
        {
            if (p == null || npc == null || string.IsNullOrEmpty(text))
                return;
            if (!NewClient.Is(p))
            {
                npc.SayTo(p, text);
                return;
            }
            npc.TurnTo(p, 10000);
            var options = new List<object>();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (Match m in Brackets.Matches(text))
            {
                string kw = m.Groups[1].Value;
                string role = "ask";
                if (q != null && kind == "offer" && Same(kw, q.Accept))
                    role = "accept";
                else if (kind == "choice")
                    role = "choice";
                else if (kind == "reward")
                    role = "reward";
                else if (s?.Step_ is StepDef st && st.Type == "talk" && Same(st.Keyword, kw))
                    role = "next";
                if (seen.Add(kw))
                    options.Add(new { kw, role });
            }
            StoryQuestDef def = q ?? s?.Def;
            var msg = new Dictionary<string, object>
            {
                ["oid"] = npc.ObjectID,
                ["name"] = npc.Name,
                ["kind"] = kind,
                ["text"] = text,
                ["options"] = options,
            };
            if (def != null)
                msg["quest"] = new { id = def.Id, title = def.Title, level = def.Level, group = def.Group, summary = def.Summary,
                    goal = s?.Step_?.Goal };
            if (kind == "offer" && def != null)
            {
                msg["rewards"] = Rewards(p, def, null);
                if (JournalBook.ChainInfo(p, def, false) is object chain)
                    msg["chain"] = chain;                   // (owner 2026-12-01: what you've done in the chain so far)
            }
            if (kind == "reward" && s != null)
                msg["rewards"] = Rewards(p, def, ending, choiceOnly: true);
            if (kind == "end" && s != null && def != null && ending != null && def.Endings.TryGetValue(ending, out EndingDef e))
                msg["tragic"] = e.Tragic;
            NewClient.Send(p, Prefix + JsonConvert.SerializeObject(msg));
            if (bubble && Bubble(text) is { Length: > 0 } said)
                NpcSpeech.SayTo(npc, p, said);
        }

        /// <summary>
        /// One node of a conversation (owner 2026-12-04: your character's own replies, every one doing something): their
        /// words and your replies, each sent back as "#r &lt;quest&gt; &lt;step or offer&gt; &lt;node&gt; &lt;n&gt;" (the
        /// whisper channel the [keywords] use). A reply that leads to something already heard is marked "asked".
        /// kind: offer (with the quest window's parts), talk, or choice (a reply decides).
        /// </summary>
        public static void Converse(GamePlayer p, GameNPC npc, StoryQuestDef q, StoryQuest s, string where, TalkNode node,
            string text, ISet<string> heard, bool bubble = true)
        {
            if (p == null || npc == null || node == null || q == null)
                return;
            // (a reply only for some players - ReplyDef.If - is left out for the rest; each keeps its own number)
            var offered = node.Replies.Select((r, i) => (r, i)).Where(x => StoryQuestManager.Offered(p, x.r)).ToList();
            string kind = where == "offer" ? "offer" : offered.Any(x => x.r.Role == "choose") ? "choice" : "talk";
            if (!NewClient.Is(p))
            {
                // (the old client: the words, and the replies as [keywords] it can whisper - its number)
                npc.SayTo(p, text + "\n" + string.Join("  ", offered.Select(x => $"[{x.i + 1}] {x.r.Text}")));
                return;
            }
            npc.TurnTo(p, 10000);
            var replies = offered.Select(x => new
            {
                x.i,
                text = StoryQuestManager.Fill(p, x.r.Text),
                role = x.r.Role,
                asked = x.r.Role == "go" && heard != null && heard.Contains(x.r.Go),
            }).ToList();
            var msg = new Dictionary<string, object>
            {
                ["oid"] = npc.ObjectID,
                ["name"] = npc.Name,
                ["kind"] = kind,
                ["text"] = text,
                ["options"] = new List<object>(),
                ["replies"] = replies,
                ["reply_to"] = $"#r {q.Id} {where} {node.Id}",
                ["quest"] = new { id = q.Id, title = q.Title, level = q.Level, group = q.Group, summary = q.Summary,
                    goal = s?.Step_?.Goal },
            };
            if (kind == "offer")
            {
                msg["rewards"] = Rewards(p, q, null);
                if (JournalBook.ChainInfo(p, q, false) is object chain)
                    msg["chain"] = chain;
            }
            NewClient.Send(p, Prefix + JsonConvert.SerializeObject(msg));
            if (bubble && Bubble(text) is { Length: > 0 } said)
                NpcSpeech.SayTo(npc, p, said);
        }

        /// <summary>A moment of the story as you arrive or a fight ends (StepDef.Scene): a page with what you find, and
        /// under it what to do now.</summary>
        public static void Scene(GamePlayer p, StoryQuest s, string text, string goal) => Scene(p, s, text, goal, null, null);

        /// <param name="button">the page's one button (a scene step's: "I hear someone approaching..."); null: Continue</param>
        /// <param name="cmd">what the button sends (a scene step's "/storyquest page quest step"); null: it just closes</param>
        public static void Scene(GamePlayer p, StoryQuest s, string text, string goal, string button, string cmd)
        {
            if (p == null || s?.Def == null || string.IsNullOrEmpty(text))
                return;
            if (!NewClient.Is(p))
            {
                p.Out.SendMessage(text, eChatType.CT_Important, eChatLoc.CL_SystemWindow);
                return;
            }
            NewClient.Send(p, Prefix + JsonConvert.SerializeObject(new Dictionary<string, object>
            {
                ["oid"] = 0,
                ["name"] = s.Def.Title,
                ["kind"] = "scene",
                ["text"] = text,
                ["options"] = new List<object>(),
                ["button"] = button ?? "",
                ["cmd"] = cmd ?? "",
                ["quest"] = new { id = s.Def.Id, title = s.Def.Title, level = s.Def.Level, group = s.Def.Group,
                    summary = s.Def.Summary, goal },
            }));
        }

        /// <summary>The words' first sentence or two, without the brackets: what floats over the speaker's head. Only
        /// what they say (owner 2026-12-05: the bubble read "(Eithne is standing by her door..." - "which is not what
        /// should be in speech bubbles"): the stage directions in (round brackets) are left out, and words that are
        /// all stage direction give no bubble at all ("").</summary>
        public static string Bubble(string text)
        {
            string t = StageDirections.Replace(text ?? "", " ");
            t = Brackets.Replace(t, "$1").Replace('\n', ' ').Trim();
            while (t.Contains("  "))
                t = t.Replace("  ", " ");
            if (t.Length <= 110)
                return t;
            int cut = -1;
            foreach (char c in ".!?")
            {
                int i = t.IndexOf(c, 30);
                if (i > 0 && i < 140 && (cut < 0 || i < cut))
                    cut = i;
            }
            return cut > 0 ? t[..(cut + 1)] : t[..107].TrimEnd() + "...";
        }

        /// <summary>A quest's rewards as the quest window shows them: per ending (or the one named), at your level.</summary>
        public static object Rewards(GamePlayer p, StoryQuestDef q, string onlyEnding, bool choiceOnly = false)
        {
            var endings = new List<(string key, RewardsDef r, EndingDef e)>();
            foreach (var (k, e) in q.Endings)
                if (onlyEnding == null || Same(k, onlyEnding))
                    endings.Add((k, e.Rewards ?? q.Rewards, e));
            if (endings.Count == 0 && q.Rewards != null)
                endings.Add(("default", q.Rewards, null));
            int lvl = p.Level;
            var fixedIds = new List<string>();
            var choiceIds = new List<string>();
            foreach (var (_, r, _) in endings)
            {
                if (r == null)
                    continue;
                if (!choiceOnly)
                    foreach (string id in r.Items)
                        if (!fixedIds.Contains(id))
                            fixedIds.Add(id);
                foreach (string id in r.Choice)
                    if (!choiceIds.Contains(id))
                        choiceIds.Add(id);
            }
            RewardsDef first = endings.Select(x => x.r).FirstOrDefault(r => r != null);
            long levelXp = StoryQuestManager.XpAtLevel(lvl);    // (paid at your level, whatever the quest's)
            // what the quest pays you now (ContentXp: a share of a level, or more than the time spent grinding would)
            // (claude 2026-12-11, bug doc: breadcrumb XP) a walk-and-talk quest shows what it pays (ContentXp.StoryQuest)
            long payXp = lvl < 50 && first != null ? (long) (ContentXp.StoryQuest(lvl, first.XpPct, q.Steps?.Select(st => st.Type)) * ContentXp.Rate) : 0;
            return new
            {
                xp_pct = levelXp > 0 && payXp > 0 ? Math.Round(payXp * 100.0 / levelXp) : first?.XpPct ?? 0,
                xp = payXp,
                copper = first != null ? (long) first.CopperPerLevel * lvl : 0,
                marks = first?.Marks ?? 0,
                endings = endings.Count,
                items = fixedIds.Select(id => Item(p, id)).Where(x => x != null).ToList(),
                choice = choiceIds.Select(id => Item(p, id)).Where(x => x != null).ToList(),
            };
        }

        static readonly Dictionary<int, string> Slots = new()
        {
            [24] = "Jewel", [26] = "Cloak", [29] = "Necklace", [32] = "Belt", [33] = "Bracer", [35] = "Ring", [21] = "Head",
            [22] = "Hands", [23] = "Feet", [25] = "Torso", [27] = "Legs", [28] = "Arms",
        };

        static object Item(GamePlayer p, string id) =>
            StageRuntime.ItemAtLevel(id, p.Level) is DbItemTemplate t ? Card(p, t) : null;

        /// <summary>An item as the quest window shows it: its name, level, slot, bonuses and lore.</summary>
        public static object Card(GamePlayer p, DbItemTemplate t)
        {
            if (t == null)
                return null;
            var lines = new List<string>();
            try
            {
                new DetailDisplayHandler().WriteMagicalBonuses(lines, t, p.Client, false);
            }
            catch (Exception)
            {
            }
            lines = lines.Where(l => !string.IsNullOrWhiteSpace(l) && !l.Contains("Magical Bonuses", StringComparison.OrdinalIgnoreCase)).ToList();
            return new
            {
                id = t.Id_nb,
                name = t.Name,
                level = t.Level,
                model = t.Model,
                slot = Slots.TryGetValue(t.Item_Type, out string sl) ? sl : "",
                lines,
                lore = t.Description ?? "",
            };
        }

        /// <summary>The journal's page for a story quest: its lore and what it can give.</summary>
        public static void Log(GamePlayer p, StoryQuest s)
        {
            if (!NewClient.Is(p) || s?.Def == null)
                return;
            StoryQuestDef q = s.Def;
            NewClient.Send(p, LogPrefix + JsonConvert.SerializeObject(new
            {
                title = s.Name, id = q.Id, level = q.Level, group = q.Group, summary = q.Summary,
                lore = Brackets.Replace(q.Offer ?? "", "$1"), goal = s.Step_?.Goal ?? "", rewards = Rewards(p, q, null),
            }));
        }

        static bool Same(string a, string b) => string.Equals(a, b, StringComparison.OrdinalIgnoreCase);
    }
}
