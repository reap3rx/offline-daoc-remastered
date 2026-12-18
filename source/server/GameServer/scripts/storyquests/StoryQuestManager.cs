using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Numerics;
using System.Reflection;
using System.Text;
using DOL.AI.Brain;
using DOL.Database;
using DOL.Events;
using DOL.GS.Commands;
using DOL.GS.DynamicEvents;
using DOL.GS.PacketHandler;
using Newtonsoft.Json;

namespace DOL.GS.StoryQuests
{
    /// <summary>
    /// Story quests: the files, their people, and every player's progress (README.md). Once a second it looks at each
    /// player with a story quest: a place reached, monsters to spawn for a kill step, an encounter to start (a dynamic-event
    /// chain of their own, ChainRuntime with Allow = them and their group), the map marker of the step. Their people are
    /// StoryNpcs: a click talks (the step's words, or the quest's offer), a [keyword] answers.
    /// </summary>
    public static partial class StoryQuestManager
    {
        static readonly Logging.Logger log = Logging.LoggerManager.Create(MethodBase.GetCurrentMethod().DeclaringType);
        public const uint MarkerBase = 0xFFFF0000;

        static readonly Dictionary<string, StoryQuestDef> _quests = new(StringComparer.OrdinalIgnoreCase);
        static readonly Dictionary<string, StoryNpcDef> _npcDefs = new(StringComparer.OrdinalIgnoreCase);
        static readonly ConcurrentDictionary<string, StoryNpc> _npcs = new(StringComparer.OrdinalIgnoreCase);
        static readonly ConcurrentDictionary<string, long> _npcWanted = new(StringComparer.OrdinalIgnoreCase);   // a During npc: last wanted at
        static readonly ConcurrentDictionary<string, List<StoryMob>> _mobs = new();     // "<player>|<quest>|<step>" -> its monsters
        static readonly ConcurrentDictionary<string, ChainRuntime> _encounters = new(); // the same key -> its chain
        static readonly ConcurrentDictionary<string, long> _encounterRetry = new();
        static readonly ConcurrentDictionary<GamePlayer, string> _markers = new();
        static readonly object _lock = new();

        public static IEnumerable<StoryQuestDef> Quests => _quests.Values;
        /// <summary>An answer picked on a choice step (before the quest moves on): the companion quest records them.</summary>
        public static event Action<GamePlayer, StoryQuest, StepDef, OptionDef> ChoiceMade;
        /// <summary>A quest finished (its ending's id) - after its rewards.</summary>
        public static event Action<GamePlayer, StoryQuest, string> Finished;
        public static StoryQuestDef Quest(string id) => id != null && _quests.TryGetValue(id, out var q) ? q : null;
        static long Now => Environment.TickCount64;   // (the dynamic events' clock: encounters share it)

        // ---------------------------------------------------------------- start-up

        [GameServerStartedEvent]
        public static void OnServerStart(DOLEvent e, object sender, EventArgs args)
        {
            Load();
            GameEventMgr.AddHandler(GameLivingEvent.Dying, new DOLEventHandler(OnDying));
            GameEventMgr.AddHandler(GamePlayerEvent.Quit, new DOLEventHandler(OnQuit));
            GameEventMgr.AddHandler(GamePlayerEvent.GameEntered, new DOLEventHandler(OnEntered));
            _ = new ECSGameTimer(null, Tick, 5000);
        }

        public static void Load()
        {
            var files = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            Assembly asm = typeof(StoryQuestManager).Assembly;
            foreach (string res in asm.GetManifestResourceNames().Where(n => n.StartsWith("StoryQuests.") && n.EndsWith(".json")))
            {
                using var s = new StreamReader(asm.GetManifestResourceStream(res)!, Encoding.UTF8);
                files[res["StoryQuests.".Length..]] = s.ReadToEnd();
            }
            string dir = Path.Combine(GameServer.Instance.Configuration.RootDirectory, "story-quests");
            if (Directory.Exists(dir))
                foreach (string f in Directory.GetFiles(dir, "*.json"))
                    files[Path.GetFileName(f)] = File.ReadAllText(f, Encoding.UTF8);
            _quests.Clear();
            _medianLevel.Clear();
            _npcDefs.Clear();
            foreach (var (name, json) in files.OrderBy(kv => kv.Key))
            {
                try
                {
                    var file = JsonConvert.DeserializeObject<StoryFileDef>(json);
                    if (file == null)
                        continue;
                    file.Name ??= name;
                    foreach (StoryNpcDef n in file.Npcs)
                        _npcDefs[n.Id] = n;
                    foreach (StoryQuestDef q in file.Quests)
                    {
                        q.File = file;
                        // (a quest's level is the level you can take it from - Gate; owner 2026-12-03, replacing
                        // 2026-11-22's recommendation)
                        if (q.MinLevel <= 0)
                            q.MinLevel = 1;
                        _quests[q.Id] = q;
                    }
                }
                catch (Exception ex)
                {
                    log.Error($"Story quests: can't read {name}", ex);
                }
            }
            log.Info($"Story quests: {_quests.Count} quests, {_npcDefs.Count} people in {files.Count} files");
            foreach (StoryNpcDef d in _npcDefs.Values.Where(d => d.During.Count == 0))
                Spawn(d);
        }

        // ---------------------------------------------------------------- people

        static Zone ZoneOf(int zone) => WorldMgr.GetZone((ushort) zone);

        /// <summary>Zone metres to region units (z from the place, else the zone's ground).</summary>
        public static Vector3 ToWorld(int zoneId, double[] p)
        {
            Zone z = ZoneOf(zoneId);
            if (z == null || p == null || p.Length < 2)
                return Vector3.Zero;
            var v = new Vector3((float) (z.XOffset + p[0] * 40), (float) (z.YOffset + p[1] * 40), p.Length > 2 ? (float) (p[2] * 40) : 0f);
            var nav = PathfindingProvider.Instance;
            if (nav != null && nav.IsAvailable && nav.HasNavmesh(z))
            {
                Vector3? floor = nav.GetClosestPoint(z, v, 96, 96, 2048, nav.DefaultFilters);
                // (no height given and high ground out of the search's reach from z 0: from higher up - owner 2026-11-30)
                for (int i = 1; !floor.HasValue && p.Length <= 2 && i <= 4; i++)
                    floor = nav.GetClosestPoint(z, new Vector3(v.X, v.Y, 4000f * i), 96, 96, 2048, nav.DefaultFilters);
                // (an upper floor the navmesh doesn't have - Mag Mell's town hall: the place's height, not the ground under it)
                // (owner 2026-11-30: the hall's floor is only 2.3 m over the ground - a metre is enough to tell)
                if (floor.HasValue && !(p.Length > 2 && floor.Value.Z < v.Z - 40))
                    return floor.Value;
            }
            return v;
        }

        static StoryNpc Spawn(StoryNpcDef d)
        {
            Zone z = ZoneOf(d.Zone);
            if (z == null || d.Pos == null)
            {
                log.Warn($"Story quests: {d.Id} has no place (zone {d.Zone})");
                return null;
            }
            Vector3 at = ToWorld(d.Zone, d.Pos);
            var npc = new StoryNpc { Def = d };
            if (d.Template > 0 && NpcTemplateMgr.GetTemplate(d.Template) is NpcTemplate tpl)
                npc.LoadTemplate(tpl);
            npc.Name = d.Name ?? npc.Name;
            npc.GuildName = d.Guild ?? "";
            npc.Level = (byte) Math.Clamp(d.Level > 0 ? d.Level : 20, 1, 255);
            if (d.Model > 0) npc.Model = d.Model;
            if (d.Size > 0) npc.Size = d.Size;
            if (!string.IsNullOrEmpty(d.Equipment))
                npc.LoadEquipmentTemplateFromDatabase(d.Equipment);
            npc.X = (int) at.X;
            npc.Y = (int) at.Y;
            npc.Z = (int) at.Z;
            npc.Heading = d.Pos.Length > 3 ? (ushort) d.Pos[3] : (ushort) 0;
            if (d.Pos.Length <= 3 && d.Face is { Length: >= 2 })
            {
                npc.Heading = npc.GetHeading(new Point2D((int) (z.XOffset + d.Face[0] * 40), (int) (z.YOffset + d.Face[1] * 40)));
            }
            npc.CurrentRegion = z.ZoneRegion;
            npc.RespawnInterval = -1;
            npc.RoamingRange = 0;
            npc.LoadedFromScript = true;
            if (d.Hostile)
            {
                npc.Realm = eRealm.None;
                npc.SetOwnBrain(new StandardMobBrain { AggroLevel = 100, AggroRange = 500 });
            }
            else
            {
                npc.Realm = d.Realm is >= 1 and <= 3 ? (eRealm) d.Realm : RealmOf(z.ZoneRegion.ID);
                npc.Flags |= GameNPC.eFlags.PEACE;
                npc.SetOwnBrain(new BlankBrain());
            }
            if (!npc.AddToWorld())
                return null;
            npc.Health = npc.MaxHealth;
            _npcs[d.Id] = npc;
            if (d.Replaces)
                StepAside(d, z);
            return npc;
        }

        /// <summary>(claude 2026-12-08: not an encounter's own boss of the same name - EventNpc - review BMS 4)
        /// <summary>The zone's old NPC of a story person's name (an old quest's giver, now in a story arc) leaves the world
        /// until the next start, so there aren't two of them. Run again now and then (StoryQuestManager.Tick), in case
        /// the world's NPCs came in after the story's.</summary>
        static void StepAside(StoryNpcDef d, Zone z)
        {
            GameObject[] objects = z?.ZoneRegion?.Objects;
            if (objects == null)
                return;
            foreach (GameObject o in objects)
                if (o is GameNPC n && n is not StoryNpc && n is not StoryMob && n is not EventNpc && n.CurrentZone == z && Same(n.Name, d.Name) &&
                    n.ObjectState == GameObject.eObjectState.Active && !n.InCombat)
                {
                    n.RemoveFromWorld();
                    ZoneBuilds.SteppedAside[n] = true;          // (and the zone's night timer doesn't put it back)
                    log.Info($"Story quests: {d.Id} replaces the old {n.Name} ({n.InternalID})");
                }
        }

        static long _nextAside;

        static eRealm RealmOf(ushort region) =>
            region >= 200 && region < 300 ? eRealm.Hibernia : region >= 100 && region < 200 ? eRealm.Midgard : eRealm.Albion;

        public static StoryNpcDef NpcDef(string id) => id != null && _npcDefs.TryGetValue(id, out var d) ? d : null;

        public static StoryNpc Npc(string id) => id != null && _npcs.TryGetValue(id, out var n) && n.ObjectState == GameObject.eObjectState.Active ? n : null;

        // ---------------------------------------------------------------- who can take what

        /// <summary>The level a quest can be taken from (owner 2026-12-03: "Quests that are above your level are showing up
        /// as takeable ... They should still be doable after you pass that level, and still reward you at your level, but
        /// should not be able to be taken until you get to the appropriate level"): its level - capped at 50, so the
        /// post-50 stories stay open to a level 50.</summary>
        public static int Gate(StoryQuestDef q) => q == null ? 1 : Math.Min(50, Math.Max(1, Math.Max(q.MinLevel, q.Level)));

        public static bool CanTake(GamePlayer p, StoryQuestDef q)
        {
            if (p == null || q == null || p.Level < Gate(q))
                return false;
            if (q.Classes.Count > 0 && !q.Classes.Contains(p.CharacterClass.ID))
                return false;
            StoryNpcDef giver = q.Giver != null && _npcDefs.TryGetValue(q.Giver, out var g) ? g : null;
            int realm = q.Realm > 0 ? q.Realm : giver?.Realm > 0 ? giver.Realm : giver != null && ZoneOf(giver.Zone) is Zone z ? (int) RealmOf(z.ZoneRegion.ID) : 0;
            if (realm > 0 && (int) p.Realm != realm)
                return false;
            // (round 2: a quest can follow either of two - "a,b" - or one ending of one - "a:farm"; Meets reads both, and
            // a plain quest id as before)
            if (!string.IsNullOrEmpty(q.Requires) && !Meets(p, q.Requires))
                return false;
            if (!string.IsNullOrWhiteSpace(q.Unless) && Meets(p, q.Unless))
                return false;
            return !Done(p, q.Id) && Doing(p, q.Id) == null;
        }

        public static bool Done(GamePlayer p, string id) =>
            p.GetFinishedQuests().OfType<StoryQuest>().Any(s => string.Equals(s.QuestId, id, StringComparison.OrdinalIgnoreCase));

        public static StoryQuest Doing(GamePlayer p, string id) =>
            p.QuestList.Keys.OfType<StoryQuest>().FirstOrDefault(s => string.Equals(s.QuestId, id, StringComparison.OrdinalIgnoreCase) && s.Step > 0);

        public static IEnumerable<StoryQuest> Active(GamePlayer p) => p.QuestList.Keys.OfType<StoryQuest>().Where(s => s.Step > 0 && s.Def != null);

        public static eQuestIndicator Indicator(GamePlayer p, StoryNpc npc)
        {
            if (p == null || npc?.Def == null)
                return eQuestIndicator.None;
            foreach (StoryQuest s in Active(p))
                if (s.Step_ is StepDef st && st.Type is "talk" or "choice" && Same(st.Npc, npc.Def.Id))
                    return eQuestIndicator.Finish;
            if (_quests.Values.Any(q => Same(q.Giver, npc.Def.Id) && CanTake(p, q)))
                return eQuestIndicator.Available;
            // (a story person who replaced an old giver also gives that giver's classic quests that are still on - the
            // DataQuests load by name - so their marks show too: Alomali's Klippa's Claw, Sveck's Cape of the Mother Wolf)
            eQuestIndicator classic = npc.ClassicIndicator(p);
            if (classic != eQuestIndicator.None)
                return classic;
            if (Active(p).Any(s => Same(s.Def.Giver, npc.Def.Id)))
                return eQuestIndicator.Pending;
            return eQuestIndicator.None;
        }

        static bool Same(string a, string b) => string.Equals(a, b, StringComparison.OrdinalIgnoreCase);

        static void RefreshIndicators(GamePlayer p)
        {
            foreach (StoryNpc n in _npcs.Values)
                if (n.ObjectState == GameObject.eObjectState.Active && n.CurrentRegion == p.CurrentRegion && n.IsWithinRadius(p, 6000))
                    p.Out.SendNPCsQuestEffect(n, n.GetQuestIndicator(p));
            // a story changed: the next Sight tick checks every conditional person afresh, as if the client had them -
            // one shown and hidden again between two ticks (a quest dropped and retaken) was sent by the world update but
            // never seen by Sight, and stayed beside the version that replaced it (claude 2026-12-10: the photo tour's two
            // Fire-Keeper Grottas). A remove for a person the client never had does nothing.
            RecheckSight(p);
            BuildLocks.Tell(p);                 // (a story taken or done: the build-tool doors it shuts - the grain store)
        }

        // ---------------------------------------------------------------- talking

        public static void OnInteract(GamePlayer p, StoryNpc npc)
        {
            // something to look at (a body on the shore): a search step done by clicking them
            foreach (StoryQuest s in Active(p).ToList())
                if (s.Step_ is StepDef sst && sst.Type == "search" && Same(sst.Npc, npc.Def.Id) && string.IsNullOrEmpty(s.Choosing))
                {
                    if (p.IsWithinRadius(npc, 400))
                        StepDone(p, s);
                    else
                        p.Out.SendMessage("You need to be closer.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                    return;
                }
            // a ferryman with nothing else for you: the crossing
            if (npc.Def.Ferry != null && !Active(p).Any(s => s.Step_ is StepDef fs && fs.Type is "talk" or "choice" && Same(fs.Npc, npc.Def.Id)))
            {
                StoryDialog.Say(p, npc, Words(npc.Def.Ferry.Greet, p), "idle");
                return;
            }
            // a step here: its words (a talk step without a keyword is done by the click)
            foreach (StoryQuest s in Active(p).ToList())
            {
                if (!string.IsNullOrEmpty(s.Choosing) && Same(s.Step_?.Npc, npc.Def.Id))
                {
                    OfferChoice(p, npc, s, s.Choosing);
                    return;
                }
                StepDef st = s.Step_;
                if (st == null || st.Type is not ("talk" or "choice") || !Same(st.Npc, npc.Def.Id))
                    continue;
                if (st.Script.Count > 0)
                {
                    RunScript(p, s, st);
                    return;
                }
                if (st.Talk.Count > 0)
                {
                    ShowNode(p, npc, s.Def, s, st.Id, st.Talk[0], null);
                    return;
                }
                StoryDialog.Say(p, npc, Words(st.Say, p), st.Type == "choice" ? "choice" : "talk", null, s);
                if (st.Type == "talk" && string.IsNullOrEmpty(st.Keyword))
                    StepDone(p, s);
                return;
            }
            // a quest to give
            StoryQuestDef offer = _quests.Values.FirstOrDefault(q => Same(q.Giver, npc.Def.Id) && CanTake(p, q));
            if (offer != null && offer.Talk.Count > 0)
            {
                ShowNode(p, npc, offer, null, "offer", offer.Talk[0], null);
                return;
            }
            if (offer != null)
            {
                StoryDialog.Say(p, npc, Words(offer.Offer, p) + (offer.Group ? "\n\n(This is a task for a group - you may want help with it.)" : ""),
                    "offer", offer);
                return;
            }
            // one under way that they gave
            StoryQuest mine = Active(p).FirstOrDefault(s => Same(s.Def.Giver, npc.Def.Id));
            if (mine?.Step_ != null)
            {
                StoryDialog.Say(p, npc, !string.IsNullOrEmpty(mine.Def.Waiting) ? Words(mine.Def.Waiting, p)
                    : $"{mine.Step_.Goal}. I'm counting on you.", "talk", null, mine);
                return;
            }
            if (IdleOf(p, npc.Def) is string idle)
                StoryDialog.Say(p, npc, Words(idle, p), "idle");
        }

        /// <summary>What a story person says when they've nothing for you: their first Idles line whose If you meet, else
        /// Idle (null: nothing).</summary>
        public static string IdleOf(GamePlayer p, StoryNpcDef d)
        {
            if (d == null)
                return null;
            string alt = d.Idles?.FirstOrDefault(a => !string.IsNullOrWhiteSpace(a.If) && Meets(p, a.If))?.Say;
            return !string.IsNullOrEmpty(alt) ? alt : string.IsNullOrEmpty(d.Idle) ? null : d.Idle;
        }

        public static void OnWhisper(GamePlayer p, StoryNpc npc, string text)
        {
            text = (text ?? "").Trim();
            if (text.StartsWith("#r ", StringComparison.Ordinal))
            {
                OnReply(p, npc, text);
                return;
            }
            if (npc.Def.Ferry != null && Same(text, npc.Def.Ferry.Word))
            {
                Ferry(p, npc);
                return;
            }
            foreach (StoryQuest s in Active(p).ToList())
            {
                StepDef st = s.Step_;
                if (st == null || !Same(st.Npc, npc.Def.Id))
                    continue;
                if (!string.IsNullOrEmpty(s.Choosing))
                {
                    string pick = Choices(s, s.Choosing).FirstOrDefault(t => Same(t.Name, text))?.Id_nb;
                    if (pick != null)
                    {
                        string ended = s.Choosing;
                        s.Complete(ended, pick);
                        // (owner's list 2026-12-08: "Completed quest staying on the compass and keeping it's number" - a
                        // story ended by picking its reward kept its pin: only the plain ending cleared it)
                        ClearMarker(p);
                        CompanionSays(p, s.Def.Endings.TryGetValue(ended, out EndingDef ed) ? ed.Companion : null);
                    }
                    else
                        OfferChoice(p, npc, s, s.Choosing);
                    RefreshIndicators(p);
                    return;
                }
                if (st.Type == "talk" && Same(st.Keyword, text))
                {
                    StepDone(p, s);
                    return;
                }
                if (st.Type == "choice")
                {
                    OptionDef o = st.Options.FirstOrDefault(x => Same(x.Keyword, text));
                    if (o == null)
                        continue;
                    try { ChoiceMade?.Invoke(p, s, st, o); }
                    catch (Exception ex) { log.Error($"Story quests: {s.QuestId} choice {o.Keyword}", ex); }
                    if (!string.IsNullOrEmpty(o.Say))
                        StoryDialog.Say(p, npc, Words(o.Say, p), "talk", null, s);
                    Advance(p, s, o.Next, o.Ending);
                    return;
                }
            }
            foreach (StoryQuestDef q in _quests.Values.Where(q => Same(q.Giver, npc.Def.Id) && CanTake(p, q)))
            {
                if (Same(q.Accept, text))
                {
                    Take(p, npc, q);
                    return;
                }
                if (q.Topics.FirstOrDefault(kv => Same(kv.Key, text)) is var t && t.Value != null)
                {
                    StoryDialog.Say(p, npc, Words(t.Value, p), "topic", q);
                    return;
                }
            }
        }

        // ---------------------------------------------------------------- conversations (owner 2026-12-04)

        // what each player has heard of each conversation (by quest, step or "offer", and node): replies that lead back to
        // it are marked asked. Forgotten when the step moves on, or after a while.
        static readonly ConcurrentDictionary<string, HashSet<string>> _heard = new();

        static string HeardKey(GamePlayer p, string questId, string where) => $"{p.ObjectId}|{questId}|{where}";

        /// <summary>One node of a conversation shown: its words (with `said` before them - an answer you were just given
        /// by the same person) and your replies.</summary>
        static void ShowNode(GamePlayer p, StoryNpc npc, StoryQuestDef q, StoryQuest s, string where, TalkNode node, string said)
        {
            var heard = _heard.GetOrAdd(HeardKey(p, q.Id, where), _ => new HashSet<string>(StringComparer.OrdinalIgnoreCase));
            string text = Words(NodeSay(p, node), p);
            if (!string.IsNullOrEmpty(said))
                text = said + "\n\n" + text;
            lock (heard)
            {
                StoryDialog.Converse(p, npc, q, s, where, node, text, heard);
                heard.Add(node.Id);
            }
        }

        public static TalkNode Node(List<TalkNode> talk, string id) => talk?.FirstOrDefault(n => Same(n.Id, id));

        /// <summary>The quest after q (in the order they were loaded, round in a ring) that this person can give the
        /// player now, with words to offer it; null when q is the only one.</summary>
        public static StoryQuestDef NextOffer(GamePlayer p, StoryNpc npc, StoryQuestDef q)
        {
            var mine = _quests.Values.Where(x => Same(x.Giver, npc.Def.Id) && x.Talk.Count > 0 && CanTake(p, x)).ToList();
            int at = mine.FindIndex(x => Same(x.Id, q.Id));
            for (int k = 1; k < mine.Count; k++)
                if (!Same(mine[(at + k + mine.Count) % mine.Count].Id, q.Id))
                    return mine[(at + k + mine.Count) % mine.Count];
            return null;
        }

        /// <summary>"#r &lt;quest&gt; &lt;step|offer&gt; &lt;node&gt; &lt;n&gt;": a reply picked. Only a reply of the
        /// conversation that is open for you now - the step you're on, or an offer you can take - counts.</summary>
        static void OnReply(GamePlayer p, StoryNpc npc, string text)
        {
            string[] a = text.Split(' ', StringSplitOptions.RemoveEmptyEntries);
            if (a.Length < 5 || !int.TryParse(a[4], out int i) || Quest(a[1]) is not StoryQuestDef q)
                return;
            string where = a[2];
            if (where == "offer")
            {
                if (!Same(q.Giver, npc.Def.Id) || !CanTake(p, q) || Node(q.Talk, a[3]) is not TalkNode on || i < 0 || i >= on.Replies.Count)
                    return;
                ReplyDef r = on.Replies[i];
                if (!Offered(p, r))
                    return;
                if (Same(r.Go, "@more"))
                {
                    // (claude 2026-12-06) "Any other news?": the next quest this person can give you, round in a ring -
                    // a town crier has word of several people at once, and one offer must not hide the rest
                    if (NextOffer(p, npc, q) is StoryQuestDef more)
                        ShowNode(p, npc, more, null, "offer", more.Talk[0], null);
                    else
                        StoryDialog.Say(p, npc, "That's all the news there is today.", "talk");
                    return;
                }
                if (!string.IsNullOrEmpty(r.Go) && Node(q.Talk, r.Go) is TalkNode go)
                {
                    ShowNode(p, npc, q, null, "offer", go, null);
                    return;
                }
                if (!r.Accept)
                    return;                                 // (leave: the page closes)
                _heard.TryRemove(HeardKey(p, q.Id, "offer"), out _);
                StoryQuest sq = Take(p, npc, q);
                if (sq == null)
                    return;
                sq.SetMark(r.Mark);
                string thanks = Words(r.Say, p);
                // the first step is with them too: the talk goes on; else their thanks, the lead to where you go next
                if (sq.Step_ is StepDef first && first.Type is "talk" or "choice" && Same(first.Npc, npc.Def.Id) && first.Talk.Count > 0)
                    ShowNode(p, npc, q, sq, first.Id, first.Talk[0], thanks);
                else if (!string.IsNullOrEmpty(thanks))
                    StoryDialog.Say(p, npc, thanks, "talk", null, sq);
                return;
            }
            StoryQuest s = Doing(p, q.Id);
            StepDef st = s?.Step_;
            if (st == null || !Same(st.Id, where) || !Same(st.Npc, npc.Def.Id) || !string.IsNullOrEmpty(s.Choosing) ||
                Node(st.Talk, a[3]) is not TalkNode n || i < 0 || i >= n.Replies.Count)
                return;
            ReplyDef rp = n.Replies[i];
            if (!Offered(p, rp))
                return;
            s.SetMark(rp.Mark);
            switch (rp.Role)
            {
                case "go":
                    if (Node(st.Talk, rp.Go) is TalkNode next)
                        ShowNode(p, npc, q, s, st.Id, next, null);
                    return;
                case "choose":
                    try { ChoiceMade?.Invoke(p, s, st, new OptionDef { Keyword = rp.Text, Say = rp.Say, Next = rp.Next, Ending = rp.Ending }); }
                    catch (Exception ex) { log.Error($"Story quests: {s.QuestId} choice {rp.Text}", ex); }
                    _heard.TryRemove(HeardKey(p, q.Id, st.Id), out _);
                    Advance(p, s, rp.Next, rp.Ending, Words(rp.Say, p), npc);
                    return;
                case "done":
                    _heard.TryRemove(HeardKey(p, q.Id, st.Id), out _);
                    StepDone(p, s, Words(rp.Say, p), npc);
                    return;
            }
        }

        /// <summary>You take a quest: on your list, the journal told, its first step begun.</summary>
        static StoryQuest Take(GamePlayer p, StoryNpc npc, StoryQuestDef q)
        {
            var sq = new StoryQuest(p, q);
            if (!p.AddQuest(sq))
                return null;
            sq.QuestGiver = npc;
            sq.RebuildGoals();
            p.Out.SendQuestUpdate(sq);
            StoryDialog.Log(p, sq);
            RefreshIndicators(p);
            StepEntered(p, sq);
            return sq;
        }

        static string Words(string s, GamePlayer p)
        {
            string t = (s ?? "").Replace("{name}", p.Name).Replace("{class}", p.CharacterClass.Name).Replace("{race}", p.RaceName);
            return MoreWords != null && t.Contains('{') ? MoreWords(p, t) : t;
        }

        /// <summary>More of a quest's words filled in for someone (the companion quest: its name and he / she).</summary>
        public static Func<GamePlayer, string, string> MoreWords;
        /// <summary>A step began (after the quest moved on to it, or was taken).</summary>
        public static event Action<GamePlayer, StoryQuest> StepBegan;

        /// <summary>A quest's words filled in for someone ({name}, {class}, {race} and MoreWords').</summary>
        public static string Fill(GamePlayer p, string s) => Words(s, p);

        /// <summary>A step done from outside (the rescued companion's "yes"): its text, then on as the step says.</summary>
        public static void CompleteStep(GamePlayer p, StoryQuest s) => StepDone(p, s);

        // ---------------------------------------------------------------- steps

        static void StepDone(GamePlayer p, StoryQuest s) => StepDone(p, s, null, null);

        /// <param name="said">their answer to what ended the step (a conversation's reply), shown if they've nothing more</param>
        /// <param name="by">who said it</param>
        static void StepDone(GamePlayer p, StoryQuest s, string said, StoryNpc by)
        {
            StepDef st = s.Step_;
            if (st == null)
                return;
            bool world = st.Type is not ("talk" or "choice" or "scene") || st.Script.Count > 0;
            if (!string.IsNullOrEmpty(st.Text) && world && string.IsNullOrEmpty(st.Scene))   // (a scene says it as a page)
                p.Out.SendMessage(Words(st.Text, p), eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            string scene = world && !string.IsNullOrEmpty(st.Scene) ? Words(st.Scene, p) : null;
            Advance(p, s, st.Next, st.Ending, said, by);
            // the moment as a page of the story, with what to do now under it (not when the quest ended: its end says)
            if (scene != null)
                StoryDialog.Scene(p, s, scene, Doing(p, s.QuestId)?.Step_?.Goal);
        }

        static void Advance(GamePlayer p, StoryQuest s, string next, string ending) => Advance(p, s, next, ending, null, null);

        static void Advance(GamePlayer p, StoryQuest s, string next, string ending, string said, StoryNpc by)
        {
            StepDef st = s.Step_;
            if (st?.Give != null)
            {
                if (!string.IsNullOrEmpty(st.Give.Id) && GameServer.Database.FindObjectByKey<DbItemTemplate>(st.Give.Id) is DbItemTemplate tpl)
                {
                    if (!p.Inventory.AddTemplate(GameInventoryItem.Create(tpl), 1, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack))
                        p.CreateItemOnTheGround(GameInventoryItem.Create(tpl));
                }
                else if (!string.IsNullOrEmpty(st.Give.Name))
                    s.GiveStoryItem(st.Give.Name);
                p.Out.SendMessage($"You receive {st.Give.Name}.", eChatType.CT_Loot, eChatLoc.CL_SystemWindow);
            }
            if (!string.IsNullOrEmpty(st?.Take))
                s.TakeStoryItem(st.Take);
            ClearStepWorld(p, s);
            if (!string.IsNullOrEmpty(ending))
            {
                Finish(p, s, ending, said, by);
                return;
            }
            if (string.IsNullOrEmpty(next))
            {
                int i = s.Def.Steps.FindIndex(x => x.Id == s.StepId);
                next = i >= 0 && i + 1 < s.Def.Steps.Count ? s.Def.Steps[i + 1].Id : null;
            }
            if (next == null)
            {
                Finish(p, s, "default", said, by);
                return;
            }
            s.SetStep(next);
            p.Out.SendMessage($"{s.Name}: {s.Step_?.Goal}", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            StoryDialog.Log(p, s);
            RefreshIndicators(p);
            StepEntered(p, s);
            // one conversation in one sitting (owner 2026-12-04: "Closing out the window, and then interacting with her
            // again then gives me the next step, so that just doesn't flow well"): the next step is with the same person,
            // so they go straight on - their answer first
            if (by != null && s.Step_ is StepDef ns && ns.Type is "talk" or "choice" && Same(ns.Npc, by.Def.Id) &&
                by.ObjectState == GameObject.eObjectState.Active)
            {
                if (ns.Talk.Count > 0)
                    ShowNode(p, by, s.Def, s, ns.Id, ns.Talk[0], said);
                else
                {
                    StoryDialog.Say(p, by, (string.IsNullOrEmpty(said) ? "" : said + "\n\n") + Words(ns.Say, p),
                        ns.Type == "choice" ? "choice" : "talk", null, s);
                    if (ns.Type == "talk" && string.IsNullOrEmpty(ns.Keyword))
                        StepDone(p, s);
                }
                return;
            }
            if (by != null && !string.IsNullOrEmpty(said))
                StoryDialog.Say(p, by, said, "talk", null, s);
        }

        /// <summary>A step begun: a talk step whose npc isn't there yet comes; the marker moves.</summary>
        static void RecheckSight(GamePlayer p)
        {
            foreach (StoryNpc n in _npcs.Values)
                if ((n.Def.ShownIf != null || n.Def.HiddenIf != null) && n.CurrentRegion == p.CurrentRegion)
                    _sight[p.ObjectId + "|" + n.ObjectID] = true;
        }

        static void StepEntered(GamePlayer p, StoryQuest s)
        {
            RecheckSight(p);
            _markers.TryRemove(p, out _);
            Look(p, s);
            CompanionSays(p, s.Step_?.Companion);
            try { StepBegan?.Invoke(p, s); }
            catch (Exception ex) { log.Error($"Story quests: {s.QuestId} step {s.StepId}", ex); }
        }

        static void Finish(GamePlayer p, StoryQuest s, string ending) => Finish(p, s, ending, null, null);

        static void Finish(GamePlayer p, StoryQuest s, string ending, string said, StoryNpc saidBy)
        {
            EndingDef e = ending != null && s.Def.Endings.TryGetValue(ending, out var ed) ? ed : null;
            RewardsDef r = e?.Rewards ?? s.Def.Rewards;
            // (an answer just given by the one who ends it comes first, in the same page)
            string Lead(string t) => string.IsNullOrEmpty(said) ? t : string.IsNullOrEmpty(t) ? said : said + "\n\n" + t;
            if (r != null && r.Choice.Count > 1 && Npc(s.Step_?.Npc) is StoryNpc npc)
            {
                s.SetChoosing(ending);
                s.RebuildGoals();
                p.Out.SendQuestUpdate(s);
                OfferChoice(p, npc, s, ending, Lead(Words(e?.Text, p)));
                return;
            }
            string endText = Lead(Words(e?.Text, p));
            if (!string.IsNullOrEmpty(endText))
            {
                if ((saidBy ?? Npc(s.Step_?.Npc)) is StoryNpc by)
                    StoryDialog.Say(p, by, endText, "end", null, s, ending);
                else
                    p.Out.SendMessage(endText, eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            }
            s.Complete(ending, null);
            RefreshIndicators(p);
            ClearMarker(p);
            CompanionSays(p, e?.Companion);
            try { Finished?.Invoke(p, s, ending); }
            catch (Exception ex) { log.Error($"Story quests: {s.QuestId} finished", ex); }
        }

        /// <summary>Hand a quest to someone without its giver's offer (the companion quest at level 7): its first step
        /// begins and the map points the way. Null when they can't take it.</summary>
        public static StoryQuest StartFor(GamePlayer p, string id)
        {
            if (Quest(id) is not StoryQuestDef q || !CanTake(p, q))
                return null;
            var sq = new StoryQuest(p, q);
            if (!p.AddQuest(sq))
                return null;
            sq.QuestGiver = q.Giver != null ? Npc(q.Giver) : null;
            sq.RebuildGoals();
            p.Out.SendQuestUpdate(sq);
            StoryDialog.Log(p, sq);
            RefreshIndicators(p);
            StepEntered(p, sq);
            return sq;
        }

        static List<DbItemTemplate> Choices(StoryQuest s, string ending)
        {
            EndingDef e = ending != null && s.Def.Endings.TryGetValue(ending, out var ed) ? ed : null;
            RewardsDef r = e?.Rewards ?? s.Def.Rewards;
            var l = new List<DbItemTemplate>();
            foreach (string id in r?.Choice ?? new List<string>())
                if (StageRuntime.ItemAtLevel(id, s.QuestPlayer.Level) is DbItemTemplate t)
                    l.Add(t);
            return l;
        }

        static void OfferChoice(GamePlayer p, StoryNpc npc, StoryQuest s, string ending, string said = null)
        {
            var names = Choices(s, ending).Select(t => $"[{t.Name}]");
            // (the new client shows the items to pick from on the page itself; the old one answers by [name])
            string pick = NewClient.Is(p) ? "" : "Take what will serve you best: " + string.Join(", ", names) + ".";
            string words = string.IsNullOrEmpty(said) ? pick : string.IsNullOrEmpty(pick) ? said : said + "\n\n" + pick;
            StoryDialog.Say(p, npc, string.IsNullOrEmpty(words) ? "Take what will serve you best." : words, "reward", null, s, ending);
        }

        // ---------------------------------------------------------------- rewards

        /// <summary>An ending that sets off a dynamic event (the ringleader beaten, and Mog's highwaymen take the road): it
        /// comes as a disturbance at its next chance - a night-only event waits for the night.</summary>
        public static void WakeEvent(string id)
        {
            if (string.IsNullOrWhiteSpace(id))
                return;
            ChainRuntime c = DynamicEventManager.Chains.FirstOrDefault(x => Same(x.Def.Id, id));
            if (c == null)
                log.Warn($"Story quests: no event {id} to wake");
            else if (!c.Active && !c.Dormant && c.Def.Giver == null)
                c.NextStart = Math.Min(c.NextStart, Now);
        }

        /// <summary>One level's experience at this level (0 at 50).</summary>
        public static long XpAtLevel(int lvl) =>
            lvl < 50 ? GamePlayer.GetExperienceAmountForLevel(lvl) - GamePlayer.GetExperienceAmountForLevel(lvl - 1) : 0;

        public static void Reward(GamePlayer p, StoryQuest s, string ending, string chosen)
        {
            EndingDef e = ending != null && s.Def?.Endings != null && s.Def.Endings.TryGetValue(ending, out var ed) ? ed : null;
            RewardsDef r = e?.Rewards ?? s.Def?.Rewards;
            p.Out.SendMessage($"{s.Name} - {(e?.Tragic == true ? "a sad end" : "complete")}.", eChatType.CT_ScreenCenter, eChatLoc.CL_SystemWindow);
            WakeEvent(e?.WakeEvent);
            if (r == null)
                return;
            int lvl = p.Level;
            // a share of a level at YOUR level, whatever the quest's (owner 2026-11-22: "you can't 'outlevel' quests ...
            // you still get level appropriate rewards, since the goal is to make every zone relevant all the time")
            // ... and at least half again what the same time spent grinding would pay (ContentXp, owner 2026-12-03)
            // (claude 2026-12-11, bug doc: breadcrumb XP) a walk-and-talk quest pays one monster's worth (ContentXp.StoryQuest)
            long xp = (long) (ContentXp.StoryQuest(lvl, r.XpPct, s.Def?.Steps?.Select(st => st.Type)) * ContentXp.Rate);
            if (xp > 0 && lvl < 50)
                p.GainExperience(eXPSource.Quest, xp, false);
            long copper = (long) r.CopperPerLevel * lvl;
            if (copper > 0)
            {
                p.AddMoney(copper, "You are rewarded {0}.");
                LootFeed.Money(p, copper);
            }
            if (r.Marks > 0 && GameServer.Database.FindObjectByKey<DbItemTemplate>(EventTokenMerchant.MarkId) is DbItemTemplate mark &&
                p.Inventory.AddTemplate(GameInventoryItem.Create(mark), r.Marks, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack))
            {
                p.Out.SendMessage($"You receive {r.Marks} {mark.Name}{(r.Marks > 1 ? "s" : "")}.", eChatType.CT_Loot, eChatLoc.CL_SystemWindow);
                LootFeed.Item(p, mark, r.Marks);
            }
            var give = r.Items.ToList();
            if (!string.IsNullOrEmpty(chosen))
                give.Add(chosen);
            else if (r.Choice.Count == 1)
                give.Add(r.Choice[0]);                      // (one to choose from is no choice)
            foreach (string id in give)
            {
                if (StageRuntime.ItemAtLevel(id, lvl) is not DbItemTemplate tpl)
                {
                    log.Warn($"Story quests: {s.QuestId} reward {id} doesn't exist");
                    continue;
                }
                tpl = SpecialLoot.Enrich(tpl, p, s.Def?.Title ?? "a story");
                DbInventoryItem item = GameInventoryItem.Create(tpl);
                if (!p.Inventory.AddTemplate(item, 1, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack))
                    p.CreateItemOnTheGround(item);
                p.Out.SendMessage($"You receive {tpl.Name}!", eChatType.CT_Loot, eChatLoc.CL_SystemWindow);
                LootFeed.Item(p, tpl, 1);
            }
        }

        // ---------------------------------------------------------------- once a second

        static int Tick(ECSGameTimer timer)
        {
            try
            {
                long now = Now;
                var wanted = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (GamePlayer p in ClientService.Instance.GetPlayers())
                {
                    if (p.ObjectState != GameObject.eObjectState.Active || p.CurrentRegion == null)
                        continue;
                    Barks(p, now);
                    foreach (StoryQuest s in Active(p).ToList())
                    {
                        string here = s.QuestId + "/" + s.StepId;
                        foreach (StoryNpcDef d in _npcDefs.Values.Where(d => d.During.Any(x => Same(x, here))))
                            wanted.Add(d.Id);
                        Look(p, s);
                    }
                    // the people a finished story left behind (Muirne home, spellbound; Fergal alone on the dock)
                    foreach (StoryNpcDef d in _npcDefs.Values.Where(d => d.During.Count > 0 && d.ShownIf != null))
                        if (Meets(p, d.ShownIf))
                            wanted.Add(d.Id);
                    Sight(p);
                }
                if (now >= _nextAside)                      // (the old givers a story person replaces, still out of the way)
                {
                    _nextAside = now + 300_000;
                    foreach (StoryNpcDef d in _npcDefs.Values.Where(d => d.Replaces && Npc(d.Id) != null))
                        StepAside(d, ZoneOf(d.Zone));
                }
                // the people who are there only for a step: come, and go a while after nobody needs them
                foreach (string id in wanted)
                {
                    _npcWanted[id] = now;
                    if (Npc(id) == null && _npcDefs.TryGetValue(id, out var d) && !(_gone.TryGetValue(id, out long g) && now - g < 15_000))
                        Spawn(d);
                }
                foreach (var (id, npc) in _npcs.ToArray())
                    if (npc.Def.During.Count > 0 && (!_npcWanted.TryGetValue(id, out long at) || now - at > 120_000))
                    {
                        if (npc.ObjectState == GameObject.eObjectState.Active && !npc.InCombat)
                            npc.RemoveFromWorld();
                        _npcs.TryRemove(id, out _);
                    }
                foreach (var (key, chain) in _encounters.ToArray())
                {
                    chain.Tick(now);
                    // its people all gone (logged out, far away): it ends quietly
                    if (!chain.PlayersInZone().Any())
                        chain.End("fail", now);
                }
            }
            catch (Exception ex)
            {
                log.Error("Story quests: tick", ex);
            }
            return 1000;
        }

        static string Key(GamePlayer p, StoryQuest s) => $"{p.ObjectId}|{s.QuestId}|{s.StepId}";

        /// <summary>One quest's step for one player: arrived? spawn? start? and the marker.</summary>
        static void Look(GamePlayer p, StoryQuest s)
        {
            StepDef st = s.Step_;
            if (st == null || !string.IsNullOrEmpty(s.Choosing))
                return;
            Zone z = st.At != null ? ZoneOf(st.Zone) : null;
            Vector3 at = z != null ? ToWorld(st.Zone, st.At) : Vector3.Zero;
            bool sameRegion = z != null && z.ZoneRegion == p.CurrentRegion;
            double dist = sameRegion ? Vector3.Distance(new Vector3(p.X, p.Y, at.Z), new Vector3(at.X, at.Y, at.Z)) / 40.0 : double.MaxValue;
            switch (st.Type)
            {
                case "reach":
                    if (dist <= st.Radius)
                        StepDone(p, s);
                    break;
                case "search":
                    if (dist <= 150)
                        EnsureClue(p, s, st, at);
                    break;
                case "kill":
                    if (st.Mob != null && dist <= 120)
                        EnsureMobs(p, s, st, at);
                    break;
                case "encounter":
                    if (dist <= st.WakeM)
                        StartEncounter(p, s, st, z);
                    break;
                case "scene":
                    if (st.At == null || dist <= st.Radius)
                        ShowScene(p, s, st, false);
                    break;
            }
            Marker(p, s, st, z, at);
        }

        // ---------------------------------------------------------------- the map marker

        static void Marker(GamePlayer p, StoryQuest s, StepDef st, Zone z, Vector3 at)
        {
            ushort region = 0;
            int x = 0, y = 0, zz = 0;
            if (st.Type is "talk" or "choice" && Npc(st.Npc) is StoryNpc n)
            {
                region = n.CurrentRegionID; x = n.X; y = n.Y; zz = n.Z;
            }
            else if (z != null)
            {
                region = z.ZoneRegion.ID; x = (int) at.X; y = (int) at.Y; zz = (int) at.Z;
            }
            if (NewClient.Is(p))
            {
                // (claude 2026-12-06, owner: "I would like multiple tracked quests to appear on the map and minimap") -
                // the new client gets every quest's goal at once, by name ("#QMK|"), and numbers them as its tracker does
                var mine = _pins.GetOrAdd(p, _ => new ConcurrentDictionary<string, string>(StringComparer.OrdinalIgnoreCase));
                if (region == 0)
                    mine.TryRemove(s.QuestId, out _);
                else
                    mine[s.QuestId] = JsonConvert.SerializeObject(new
                    {
                        q = s.Def.Title, goal = st.Goal ?? "", region, x = x / 80 * 80, y = y / 80 * 80, z = zz / 80 * 80,
                        r = st.Type is "talk" or "choice" ? 0 : (int) Math.Round(st.Radius),
                    });
                PushPins(p);
                return;
            }
            if (region == 0)
                return;
            string sig = $"{s.QuestId}|{s.StepId}|{region}|{x / 200}|{y / 200}";
            if (_markers.TryGetValue(p, out string was) && was == sig)
                return;
            _markers[p] = sig;
            p.Out.SendMinotaurRelicMapUpdate(MarkerBase, region, x, y, zz);
        }

        static readonly ConcurrentDictionary<GamePlayer, ConcurrentDictionary<string, string>> _pins = new();
        static readonly ConcurrentDictionary<GamePlayer, string> _pinsSent = new();
        public const string PinsPrefix = "#QMK|";

        /// <summary>"#QMK|[{q: the quest's title, goal, region, x, y, z (region units), r (m; 0: a person)}, ...]" - every
        /// story quest under way's current goal, sent when one changes (rounded to 2 m, so a walking NPC doesn't flood).</summary>
        static void PushPins(GamePlayer p)
        {
            if (!_pins.TryGetValue(p, out var mine))
                return;
            var live = Active(p).Select(a => a.QuestId).ToHashSet(StringComparer.OrdinalIgnoreCase);
            foreach (string k in mine.Keys.Where(k => !live.Contains(k)).ToList())
                mine.TryRemove(k, out _);
            string line = "[" + string.Join(",", mine.OrderBy(kv => kv.Key, StringComparer.OrdinalIgnoreCase).Select(kv => kv.Value)) + "]";
            if (_pinsSent.TryGetValue(p, out string was) && was == line)
                return;
            _pinsSent[p] = line;
            NewClient.Send(p, PinsPrefix + line);
        }

        /// <summary>A story given up (the journal's Abandon, /quest abandon): its pin leaves the map and compass, and the
        /// people and doors it touched show as they now are.</summary>
        public static void GaveUp(GamePlayer p)
        {
            if (p?.Client == null)
                return;
            ClearMarker(p);
            RefreshIndicators(p);
        }

        static void ClearMarker(GamePlayer p)
        {
            _markers.TryRemove(p, out _);
            PushPins(p);
            p.Out.SendMinotaurRelicMapRemove(MarkerBase);
            if (Active(p).FirstOrDefault() is StoryQuest other)
                Look(p, other);
        }

        // ---------------------------------------------------------------- search: a thing to click

        static readonly ConcurrentDictionary<string, StoryClue> _clues = new();
        public const ushort ClueModel = 32031;

        static void EnsureClue(GamePlayer p, StoryQuest s, StepDef st, Vector3 at)
        {
            string key = Key(p, s);
            if (_clues.TryGetValue(key, out StoryClue c) && c.ObjectState == GameObject.eObjectState.Active)
                return;
            if (st.Clue?.Near > 0 && ZoneOf(st.Zone)?.ZoneRegion?.Objects is GameObject[] objs)
            {
                // (owner 2026-12-04: "The pillar of light should be on the tanner's rack, not the fire")
                double best = 1600.0 * 1600.0;
                foreach (GameObject o in objs)
                    if (o is GameStaticItem gi && gi is not StoryClue && gi.Model == st.Clue.Near && gi.ObjectState == GameObject.eObjectState.Active)
                    {
                        double d2 = (gi.X - at.X) * (gi.X - at.X) + (gi.Y - at.Y) * (gi.Y - at.Y);
                        if (d2 < best)
                        {
                            best = d2;
                            at = new Vector3(gi.X, gi.Y, gi.Z);
                        }
                    }
            }
            c = new StoryClue
            {
                Owner = p, QuestId = s.QuestId, StepId = s.StepId,
                Name = st.Clue?.Name ?? "something half-hidden",
                // the client's search spot, a golden glint (camp_objects.gd 32031) - not the clue's own model: a crate
                // drew as one of the zone's crates (and the client hides a server object on top of a baked one, so the
                // clue under Ardee's market stalls never showed at all - owner 2026-11-23)
                Model = ClueModel,
                X = (int) at.X, Y = (int) at.Y, Z = (int) at.Z, Heading = 0,
                CurrentRegion = ZoneOf(st.Zone).ZoneRegion,
            };
            if (c.AddToWorld())
                _clues[key] = c;
        }

        public static void OnClue(GamePlayer p, StoryClue c)
        {
            StoryQuest s = Doing(p, c.QuestId);
            if (s == null || s.StepId != c.StepId)
            {
                p.Out.SendMessage("There is nothing more to find here.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return;
            }
            if (!p.IsWithinRadius(c, 400))
            {
                p.Out.SendMessage("You need to be closer to search that.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return;
            }
            StepDone(p, s);
        }

        // ---------------------------------------------------------------- kill: monsters of your own

        static void EnsureMobs(GamePlayer p, StoryQuest s, StepDef st, Vector3 at)
        {
            string key = Key(p, s);
            var list = _mobs.GetOrAdd(key, _ => new List<StoryMob>());
            lock (list)
            {
                list.RemoveAll(m => m.ObjectState != GameObject.eObjectState.Active || !m.IsAlive);
                int left = Math.Max(0, st.Count - s.Count);
                int want = Math.Min(left, Math.Min(4, Crowd(p, st.Count)));
                Zone z = ZoneOf(st.Zone);
                // (an ambush comes from somewhere: down from the camp - owner 2026-12-04)
                Vector3 from = st.From != null ? ToWorld(st.Zone, st.From) : at;
                double r = st.From != null ? 4 : st.Radius;
                while (list.Count < want)
                {
                    StoryMob m = MakeMob(st.Mob, z, from, r, s.Def);
                    if (m == null)
                        break;
                    m.QuestKey = key;
                    list.Add(m);
                    if (st.Ambush)
                        Aggro(m, p);
                }
                // the ones that come with them, once (Maol's skinner)
                if (st.With.Count > 0 && _withSpawned.TryAdd(key, true))
                {
                    var with = _mobs.GetOrAdd(key + "|with", _ => new List<StoryMob>());
                    foreach (NpcDef w in st.With)
                        for (int i = 0; i < Math.Max(1, w.Count); i++)
                        {
                            StoryMob m = MakeMob(w, z, from, r + 2, s.Def);
                            if (m == null)
                                continue;
                            m.QuestKey = key;
                            lock (with)
                                with.Add(m);
                            if (st.Ambush)
                                Aggro(m, p);
                        }
                }
            }
        }

        static readonly ConcurrentDictionary<string, bool> _withSpawned = new();

        static void Aggro(StoryMob m, GamePlayer p)
        {
            if (m.Brain is StandardMobBrain b)
                b.AddToAggroList(p, 100);
        }

        /// <summary>A group quest grows with the group as events do: +15% a person, at most double.</summary>
        static int Crowd(GamePlayer p, int n)
        {
            int people = p.Group?.MemberCount ?? 1;
            return (int) Math.Ceiling(n * Math.Min(2.0, 1.0 + 0.15 * Math.Max(0, people - 1)));
        }

        static readonly string[] TierNames = { "grey", "green", "blue", "yellow", "orange", "red", "purple" };

        /// <summary>A tier's name as the zone builds write it, as MonsterTiers' value (null: none given).</summary>
        public static sbyte? TierOf(string name)
        {
            int i = string.IsNullOrWhiteSpace(name) ? -1 : Array.FindIndex(TierNames, t => Same(t, name.Trim()));
            return i < 0 ? null : (sbyte) (i - 3);
        }

        static StoryMob MakeMob(NpcDef d, Zone z, Vector3 c, double radiusM, StoryQuestDef q)
        {
            if (d == null || z == null)
                return null;
            double a = Util.RandomDouble() * Math.PI * 2, r = Math.Sqrt(Util.RandomDouble()) * radiusM * 40;
            var m = new StoryMob();
            if (d.Template > 0 && NpcTemplateMgr.GetTemplate(d.Template) is NpcTemplate tpl)
                m.LoadTemplate(tpl);
            if (!string.IsNullOrEmpty(d.Name)) m.Name = d.Name;
            m.GuildName = d.Guild ?? q.Title;
            m.Level = (byte) Math.Clamp(d.Level > 0 ? d.Level : q.Level, 1, 255);
            if (d.Model > 0) m.Model = d.Model;
            if (d.Size > 0) m.Size = d.Size;
            if (!string.IsNullOrEmpty(d.Equipment))
                m.LoadEquipmentTemplateFromDatabase(d.Equipment);
            m.X = (int) (c.X + Math.Cos(a) * r);
            m.Y = (int) (c.Y + Math.Sin(a) * r);
            m.Z = (int) c.Z;
            m.Heading = (ushort) Util.Random(4095);
            m.CurrentRegion = z.ZoneRegion;
            m.Realm = eRealm.None;
            m.RespawnInterval = -1;
            m.RoamingRange = 0;
            m.LoadedFromScript = true;
            m.SetOwnBrain(new StandardMobBrain { AggroLevel = 100, AggroRange = 450 });
            // its con: as written, or the zone's ordinary one (EventCons.Trash - a story's fights are solo-sized)
            sbyte tier = TierOf(d.Tier) ?? EventCons.StoryGrunt(q.Level);     // (owner 2026-12-09: by the quest's level)
            MonsterTiers.SetTier(m, tier);
            if (!m.AddToWorld())
                return null;
            m.HealthMult = Math.Max(1, d.HealthMult);
            m.Health = m.MaxHealth;
            return m;
        }

        static void OnDying(DOLEvent e, object sender, EventArgs args)
        {
            if (sender is not GameNPC dead)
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
                        if (g is GameBot bot && bot.Group != null)
                            foreach (GamePlayer m in bot.Group.GetPlayersInTheGroup())
                                credited.Add(m);
                    }
                }
                foreach (GamePlayer p in credited.ToList())
                    if (p.Group != null)
                        foreach (GamePlayer m in p.Group.GetPlayersInTheGroup())
                            if (m.IsWithinRadius(dead, 5000))
                                credited.Add(m);
                foreach (GamePlayer p in credited)
                    foreach (StoryQuest s in Active(p).ToList())
                    {
                        StepDef st = s.Step_;
                        if (st?.Type != "kill")
                            continue;
                        bool match = (st.Mob != null && Same(st.Mob.Name, dead.Name)) || (!string.IsNullOrEmpty(st.Target) && st.Target.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Any(t => Same(t, dead.Name)));
                        if (!match || (st.Zone > 0 && dead.CurrentZone?.ID != st.Zone && st.Mob == null))
                            continue;
                        int n = s.Count + 1;
                        if (n >= st.Count && !string.IsNullOrEmpty(st.LastWords))
                            NpcSpeech.Say(dead, Words(st.LastWords, p), 2400);
                        if (n >= st.Count)
                            StepDone(p, s);
                        else
                        {
                            s.SetCount(n);
                            p.Out.SendMessage($"{s.Name}: {st.Goal} ({n}/{st.Count})", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
                        }
                    }
            }
            catch (Exception ex)
            {
                log.Error("Story quests: a death", ex);
            }
        }

        // ---------------------------------------------------------------- encounter: a chain of your own

        /// <summary>The enemies of a step's encounter standing now; null when it hasn't begun (PersonalCompanions: the
        /// rescued one spars with them until you join in).</summary>
        public static List<GameNPC> EncounterEnemies(GamePlayer p, StoryQuest s)
        {
            if (p == null || s == null || !_encounters.TryGetValue(Key(p, s), out ChainRuntime c) || c.Stage == null)
                return null;
            lock (c.Stage.Spawned)
                return c.Stage.Spawned.Where(n => n != null && n.IsEnemy && n.IsAlive && n.ObjectState == GameObject.eObjectState.Active)
                    .Cast<GameNPC>().ToList();
        }

        static readonly ConcurrentDictionary<int, int> _medianLevel = new();

        /// <summary>Whether a quest sits in the upper half of its zone's story quests by level (its boss a con up).</summary>
        public static bool UpperHalf(StoryQuestDef q)
        {
            int zone = q?.Giver != null && _npcDefs.TryGetValue(q.Giver, out StoryNpcDef g) ? g.Zone : 0;
            int median = _medianLevel.GetOrAdd(zone, zid =>
            {
                var levels = _quests.Values.Where(x => x.Giver != null && _npcDefs.TryGetValue(x.Giver, out StoryNpcDef gd) && gd.Zone == zid)
                    .Select(x => x.Level).OrderBy(l => l).ToList();
                return levels.Count == 0 ? 0 : levels[levels.Count / 2];
            });
            return q != null && q.Level >= median && median > 0;
        }

        static void StartEncounter(GamePlayer p, StoryQuest s, StepDef st, Zone z)
        {
            string key = Key(p, s);
            if (_encounters.ContainsKey(key) || (_encounterRetry.TryGetValue(key, out long after) && Now < after) || st.Stages.Count == 0 || z == null)
                return;
            var zd = new ZoneEventsDef { Zone = z.ID, Region = z.ZoneRegion.ID, Name = z.Description, Realm = (int) p.Realm };
            var def = new ChainDef
            {
                Id = "story_" + s.QuestId + "_" + s.StepId,
                Title = s.Def.Title,
                Levels = new[] { s.Def.Level, s.Def.Level + 2 },
                RestS = 8,
                Start = st.Start ?? st.Stages[0].Id,
                Stages = st.Stages,
                ZoneDef = zd,
                // (owner 2026-11-22: story quests are solo or solo with a companion - their bosses by the zone's rating and
                // the quest's level among the zone's; a GROUP quest's two cons more)
                // (owner 2026-12-09: by the quest's level - EventCons.StoryBoss / StoryGrunt)
                BossTier = TierOf(st.BossTier) ?? EventCons.StoryBoss(s.Def.Level, s.Def.Group),
                HostileTier = EventCons.StoryGrunt(s.Def.Level),
            };
            GamePlayer owner = p;
            var chain = new ChainRuntime(def, z.ZoneRegion, z, Now)
            {
                Allow = l => l == owner || (owner.Group != null && owner.Group.IsInTheGroup(l)),
            };
            chain.OnEnded = outcome =>
            {
                _encounters.TryRemove(key, out _);
                StoryQuest still = Doing(owner, s.QuestId);
                if (still == null || still.StepId != st.Id)
                    return;
                if (outcome == "success")
                    StepDone(owner, still);
                else
                {
                    _encounterRetry[key] = Now + 20_000;
                    owner.Out.SendMessage($"{still.Name}: you were driven back. Gather yourself and try again.", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
                }
            };
            _encounters[key] = chain;
            chain.Begin(def.Start, Now);
        }

        // ---------------------------------------------------------------- tidying

        static void ClearStepWorld(GamePlayer p, StoryQuest s)
        {
            string key = Key(p, s);
            if (_clues.TryRemove(key, out StoryClue c) && c.ObjectState == GameObject.eObjectState.Active)
                c.RemoveFromWorld();
            foreach (string k in new[] { key, key + "|with" })
                if (_mobs.TryRemove(k, out var list))
                    lock (list)
                        foreach (StoryMob m in list)
                            if (m.ObjectState == GameObject.eObjectState.Active && m.IsAlive && !m.InCombat)
                                m.RemoveFromWorld();
            _withSpawned.TryRemove(key, out _);
            _sceneShown.TryRemove(key, out _);
            _encounterRetry.TryRemove(key, out _);
            if (_encounters.TryRemove(key, out ChainRuntime chain))
            {
                chain.Quiet = true;                         // (the step went on without it: called off, no words)
                chain.OnEnded = null;
                chain.End("fail", Now);
            }
        }

        static void OnEntered(DOLEvent e, object sender, EventArgs args)
        {
            if (sender is GamePlayer p)
                foreach (StoryQuest s in Active(p).ToList())
                    StoryDialog.Log(p, s);
        }

        // ---------------------------------------------------------------- barks (owner 2026-11-06: "More use of the
        // chat bubbles"): a story NPC you walk past speaks up, over its head - whoever has words for you (a step of
        // yours here: its first line; a quest for you: its hook) - once in a while each

        static readonly ConcurrentDictionary<string, long> _barked = new();
        const long BARK_EVERY_MS = 300_000;
        const int BARK_RANGE = 700;                     // 17.5 m

        static void Barks(GamePlayer p, long now)
        {
            if (!NewClient.Is(p))
                return;
            foreach (StoryNpc n in _npcs.Values)
            {
                if (n.ObjectState != GameObject.eObjectState.Active || n.CurrentRegion != p.CurrentRegion || n.InCombat ||
                    !n.IsWithinRadius(p, BARK_RANGE) || !n.IsVisibleTo(p))
                    continue;
                string key = p.ObjectId + "|" + n.Def.Id;
                if (_barked.TryGetValue(key, out long t) && now - t < BARK_EVERY_MS)
                    continue;
                string line = StoryDialog.Bubble(BarkFor(p, n));
                if (string.IsNullOrEmpty(line))
                    continue;                           // (nothing said: all stage direction)
                _barked[key] = now;
                NpcSpeech.SayTo(n, p, line);
            }
        }

        static string BarkFor(GamePlayer p, StoryNpc n)
        {
            foreach (StoryQuest s in Active(p))
                if (s.Step_ is StepDef st && st.Type is "talk" or "choice" && Same(st.Npc, n.Def.Id) && string.IsNullOrEmpty(s.Choosing))
                    return Words(st.Talk.Count > 0 ? st.Talk[0].Say : st.Say, p);
            if (_quests.Values.Any(q => Same(q.Giver, n.Def.Id) && CanTake(p, q)))
                return IdleOf(p, n.Def) is string idle ? Words(idle, p) : null;
            return null;
        }

        static void OnQuit(DOLEvent e, object sender, EventArgs args)
        {
            if (sender is not GamePlayer p)
                return;
            foreach (StoryQuest s in Active(p).ToList())
                ClearStepWorld(p, s);
            _markers.TryRemove(p, out _);
            _pins.TryRemove(p, out _);
            _pinsSent.TryRemove(p, out _);
            foreach (string k in _heard.Keys.Where(k => k.StartsWith(p.ObjectId + "|", StringComparison.Ordinal)).ToList())
                _heard.TryRemove(k, out _);
            foreach (string k in _sight.Keys.Where(k => k.StartsWith(p.ObjectId + "|", StringComparison.Ordinal)).ToList())
                _sight.TryRemove(k, out _);
            foreach (string k in _poseSent.Keys.Where(k => k.StartsWith(p.ObjectId + "|", StringComparison.Ordinal)).ToList())
                _poseSent.TryRemove(k, out _);
        }

        // ---------------------------------------------------------------- who sees whom, and how they stand (owner 2026-12-04)

        static bool OnStep(GamePlayer p, string questStep)
        {
            int slash = questStep.IndexOf('/');
            return slash > 0 && Doing(p, questStep[..slash]) is StoryQuest s && (questStep[(slash + 1)..] == "*" || Same(s.StepId, questStep[(slash + 1)..]));
        }

        /// <summary>Any of the terms true for them: "quest" (done), "quest:ending" (done that way), "quest/step" (on it).</summary>
        public static bool Meets(GamePlayer p, string terms)
        {
            if (p == null || string.IsNullOrWhiteSpace(terms))
                return false;
            foreach (string t in terms.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries))
                if (t.Split('&', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).All(a => a.StartsWith('!') ? !Atom(p, a[1..].Trim()) : Atom(p, a)))
                    return true;
            return false;
        }

        /// <summary>One term of Meets: "quest/step", "quest:ending", "quest#mark", "class=", "race=", "realm=", "quest".</summary>
        static bool Atom(GamePlayer p, string t)
        {
            if (t.IndexOf('=') is int eq and > 0)
            {
                string k = t[..eq].Trim().ToLowerInvariant(), v = t[(eq + 1)..].Trim();
                return k switch
                {
                    "class" => Same(p.CharacterClass?.Name, v) || Same(p.CharacterClass?.ID.ToString(), v)
                        || Same(p.CharacterClass?.BaseName, v),
                    "race" => Same(p.RaceName, v) || Same(p.Race.ToString(), v),
                    "realm" => Same(((int) p.Realm).ToString(), v) || Same(p.Realm.ToString(), v),
                    "level" => int.TryParse(v, out int lv) && p.Level >= lv,
                    _ => false,
                };
            }
            if (t.IndexOf('#') is int h and > 0)
            {
                string q = t[..h], m = t[(h + 1)..];
                return Doing(p, q)?.HasMark(m) == true
                    || p.GetFinishedQuests().OfType<StoryQuest>().Any(x => Same(x.QuestId, q) && x.HasMark(m));
            }
            if (t.Contains('/'))
                return OnStep(p, t);
            if (t.IndexOf(':') is int c and > 0)
            {
                string q = t[..c], e = t[(c + 1)..];
                return p.GetFinishedQuests().OfType<StoryQuest>().Any(x => Same(x.QuestId, q) && Same(x.EndingTaken, e));
            }
            return Done(p, t);
        }

        /// <summary>Whether a reply is offered to this player (ReplyDef.If / Unless).</summary>
        public static bool Offered(GamePlayer p, ReplyDef r) =>
            r != null && (string.IsNullOrWhiteSpace(r.If) || Meets(p, r.If)) && (string.IsNullOrWhiteSpace(r.Unless) || !Meets(p, r.Unless));

        /// <summary>A node's words for this player (TalkNode.Says: the first alternative they meet).</summary>
        public static string NodeSay(GamePlayer p, TalkNode n) =>
            n?.Says?.FirstOrDefault(a => !string.IsNullOrWhiteSpace(a.If) && Meets(p, a.If))?.Say ?? n?.Say;

        /// <summary>Whether this player sees a story person (StoryNpc.IsVisibleTo): HiddenIf hides; with ShownIf, only
        /// those it names - or anyone on one of its During steps.</summary>
        public static bool SeenBy(GamePlayer p, StoryNpcDef d)
        {
            if (p == null || d == null)
                return true;
            if (d.HiddenIf != null && Meets(p, d.HiddenIf))
                return false;
            if (d.ShownIf == null || Meets(p, d.ShownIf))
                return true;
            // a During step shows them - unless their ShownIf names that step with more to it ("q/s3&q2:man": one of two
            // versions of a person, by an earlier ending), which then decides (claude 2026-12-10: the photo tour found both
            // of West Svealand's Kolskeggs at the den at once)
            return d.During.Any(x => OnStep(p, x) && !GatedStep(d.ShownIf, x));
        }

        static bool GatedStep(string shownIf, string step) =>
            shownIf.Split(',').Any(t => t.Contains('&') && Same(t.Split('&')[0].Trim(), step));

        /// <summary>How a story person stands for this player: the first of its Poses whose key holds - a step
        /// ("quest/step": on it) or, without a "/", any condition Meets reads (review_ld_late_1: "quest:ending", so an
        /// earlier ending's pose stays with the person a later quest has to share) - else its Pose.</summary>
        public static string PoseFor(GamePlayer p, StoryNpcDef d)
        {
            foreach (var (step, pose) in d.Poses)
                if (step.Contains('/') ? OnStep(p, step) : Meets(p, step))
                    return pose ?? "";
            return d.Pose ?? "";
        }

        static readonly ConcurrentDictionary<string, bool> _sight = new();      // "<player>|<npc oid>": seen last tick
        static readonly ConcurrentDictionary<string, string> _poseSent = new(); // "<player>|<npc oid>": the pose sent
        static readonly ConcurrentDictionary<string, long> _poseAt = new();     // "<player>|<npc oid>": when it was sent

        /// <summary>Once a second: a story person who just went out of someone's sight leaves their screen (the world
        /// update only stops sending it), and how each one in sight stands is told to the new client ("#POSE|oid|pose").</summary>
        static void Sight(GamePlayer p)
        {
            long now = Now;
            foreach (StoryNpc n in _npcs.Values)
            {
                string key = p.ObjectId + "|" + n.ObjectID;
                if (n.ObjectState != GameObject.eObjectState.Active || n.CurrentRegion != p.CurrentRegion || !n.IsWithinRadius(p, 7000))
                {
                    _poseSent.TryRemove(key, out _);       // (out of reach: the client forgets them; tell it again on return)
                    continue;
                }
                bool seen = SeenBy(p, n.Def);
                if (n.Def.ShownIf != null || n.Def.HiddenIf != null)
                {
                    if (_sight.TryGetValue(key, out bool was) && was && !seen)
                    {
                        log.Info($"Story quests: {n.Def.Id} leaves {p.Name}'s sight");
                        p.Out.SendObjectRemove(n);
                        _poseSent.TryRemove(key, out _);
                    }
                    _sight[key] = seen;
                }
                if (!seen)
                    continue;
                string pose = PoseFor(p, n.Def);
                // sent when it changes - and a held pose again every few seconds, as the client makes a person afresh
                // whenever they come back into its view (a teleport, a ride past and back) and would have them stand
                // (claude 2026-12-10: the photo tour found seated people standing after the first visit)
                bool changed = (_poseSent.TryGetValue(key, out string sent) ? sent : "") != pose;
                if (changed || pose != "" && (!_poseAt.TryGetValue(key, out long at) || now - at > 5_000))
                {
                    NewClient.Send(p, $"#POSE|{n.ObjectID}|{pose}");
                    _poseSent[key] = pose;
                    _poseAt[key] = now;
                }
            }
        }

        // ---------------------------------------------------------------- scene pages, the ferry, scripted moments

        static readonly ConcurrentDictionary<string, long> _sceneShown = new();

        /// <summary>A scene step's page: the moment, and a button that moves the story on. Shown on arrival, and again
        /// a while later if it was closed without it.</summary>
        static void ShowScene(GamePlayer p, StoryQuest s, StepDef st, bool force)
        {
            string key = Key(p, s);
            if (!force && _sceneShown.TryGetValue(key, out long at) && Now - at < 45_000)
                return;
            _sceneShown[key] = Now;
            string text = Words(!string.IsNullOrEmpty(st.Scene) ? st.Scene : st.Text, p);
            if (!NewClient.Is(p))
            {
                p.Out.SendMessage(text, eChatType.CT_Important, eChatLoc.CL_SystemWindow);
                p.Out.SendMessage($"(/storyquest page {s.QuestId} {st.Id} to go on)", eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return;
            }
            StoryDialog.Scene(p, s, text, null, string.IsNullOrEmpty(st.Button) ? "Continue" : st.Button,
                $"/storyquest page {s.QuestId} {st.Id}");
        }

        /// <summary>A ferryman rows you across (owner 2026-12-04: "a nice fade to black and then reappearance at the other
        /// dock"): the new client fades to black with the crossing's words, and you're moved under the black.</summary>
        static void Ferry(GamePlayer p, StoryNpc npc)
        {
            FerryDef f = npc.Def.Ferry;
            Zone z = ZoneOf(npc.Def.Zone);
            if (f?.To == null || z == null)
                return;
            Vector3 to = ToWorld(npc.Def.Zone, f.To);
            ushort region = z.ZoneRegion.ID;
            string words = Words(f.Crossing, p);
            if (NewClient.Is(p))
                NewClient.Send(p, "#FADE|" + words);
            else
                p.Out.SendMessage(words, eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            _ = new ECSGameTimer(p, timer =>
            {
                if (p.ObjectState == GameObject.eObjectState.Active && p.IsAlive)
                    p.MoveTo(region, (int) to.X, (int) to.Y, (int) to.Z + 10, p.Heading);
                return 0;
            }, NewClient.Is(p) ? 1700 : 100);
        }

        /// <summary>Your companion's word on the moment (a step's or an ending's Companion), a breath after it - only with
        /// one at your side, up and not in a fight already.</summary>
        static void CompanionSays(GamePlayer p, string line)
        {
            if (p == null || string.IsNullOrWhiteSpace(line))
                return;
            string words = Words(line, p);
            _ = new ECSGameTimer(p, timer =>
            {
                GameBot c = PersonalCompanions.Of(p);
                if (c != null && c.IsAlive && c.IsWithinRadius(p, 2500))
                    c.Say(words);
                return 0;
            }, 2500);
        }

        static readonly ConcurrentDictionary<string, bool> _scripts = new();
        static readonly ConcurrentDictionary<string, long> _gone = new();      // a person who walked off: not back at once

        /// <summary>A talk step's scripted moment (owner 2026-12-04: "dialogue for you to witness ... in the text
        /// bubbles ... walking out into the Lough"): its lines one after another over the speakers' heads, walks, leavings;
        /// then the step is done.</summary>
        static void RunScript(GamePlayer p, StoryQuest s, StepDef st)
        {
            string key = Key(p, s);
            if (!_scripts.TryAdd(key, true))
                return;
            int i = 0;
            _ = new ECSGameTimer(p, timer =>
            {
                try
                {
                    StoryQuest still = Doing(p, s.QuestId);
                    if (still == null || still.StepId != st.Id || p.ObjectState != GameObject.eObjectState.Active)
                    {
                        _scripts.TryRemove(key, out _);
                        return 0;
                    }
                    if (i >= st.Script.Count)
                    {
                        _scripts.TryRemove(key, out _);
                        StepDone(p, still);
                        return 0;
                    }
                    ScriptLine l = st.Script[i++];
                    if (Npc(l.Npc) is StoryNpc n)
                    {
                        if (!string.IsNullOrEmpty(l.Say))
                            NpcSpeech.Say(n, Words(l.Say, p), 2400);
                        if (l.Walk != null)
                            n.WalkTo(ToWorld(n.Def.Zone, l.Walk), 110);
                        if (l.Gone)
                            Leave(n);
                    }
                    return (int) Math.Max(200, l.Wait * 1000);
                }
                catch (Exception ex)
                {
                    log.Error($"Story quests: {s.QuestId} script", ex);
                    _scripts.TryRemove(key, out _);
                    return 0;
                }
            }, 400);
        }

        /// <summary>Someone walks out of the story (into the lough): gone now; one who always stands somewhere is back at
        /// their post a little later (for everyone the story hasn't taken them from - HiddenIf).</summary>
        static void Leave(StoryNpc n)
        {
            StoryNpcDef d = n.Def;
            _gone[d.Id] = Now;
            n.RemoveFromWorld();
            _npcs.TryRemove(new KeyValuePair<string, StoryNpc>(d.Id, n));
            if (d.During.Count == 0)
                _ = new ECSGameTimer(null, timer =>
                {
                    if (Npc(d.Id) == null)
                        Spawn(d);
                    return 0;
                }, 16_000);
        }

        // ---------------------------------------------------------------- tests and the journal's abandon

        static bool Testing => File.Exists(Path.Combine(GameServer.Instance.Configuration.RootDirectory, "story-quests", ".testing"));

        public static string Command(GamePlayer p, string[] args)
        {
            string what = args.Length > 1 ? args[1].ToLowerInvariant() : "list";
            switch (what)
            {
                case "list":
                {
                    var sb = new StringBuilder();
                    foreach (StoryQuest s in Active(p))
                        sb.AppendLine($"{s.Name}: step {s.StepId} ({s.Step_?.Goal}) {s.Count}");
                    sb.AppendLine($"Done: {string.Join(", ", p.GetFinishedQuests().OfType<StoryQuest>().Select(q => q.QuestId + ":" + q.EndingTaken))}");
                    return sb.ToString();
                }
                case "start" when args.Length > 2 && Quest(args[2]) is StoryQuestDef q:
                {
                    if (Doing(p, q.Id) != null)
                        return "Already on it.";
                    var sq = new StoryQuest(p, q);
                    if (!p.AddQuest(sq))
                        return "Couldn't add it.";
                    if (args.Length > 3)
                        sq.SetStep(args[3]);
                    StepEntered(p, sq);
                    return $"Started {q.Id} at {sq.StepId}.";
                }
                case "step" when args.Length > 3 && Doing(p, args[2]) is StoryQuest s:
                    ClearStepWorld(p, s);
                    s.SetStep(args[3]);
                    StepEntered(p, s);
                    return $"{s.QuestId} now at {s.StepId}.";
                case "done" when args.Length > 2 && Doing(p, args[2]) is StoryQuest s2:
                    StepDone(p, s2);
                    return $"{s2.QuestId}: step done.";
                // (the photo tour: an earlier quest done, with an ending - so the people a later step needs are there)
                case "finish" when args.Length > 2 && Quest(args[2]) is StoryQuestDef fq:
                {
                    if (p.GetFinishedQuests().OfType<StoryQuest>().Any(x => Same(x.QuestId, fq.Id)))
                        return $"{fq.Id} already done.";
                    if (Doing(p, fq.Id) is not StoryQuest fs)
                    {
                        fs = new StoryQuest(p, fq);
                        if (!p.AddQuest(fs))
                            return "Couldn't add it.";
                    }
                    ClearStepWorld(p, fs);
                    fs.Complete(args.Length > 3 ? args[3] : "default", null);
                    RefreshIndicators(p);
                    return $"{fq.Id} finished ({(args.Length > 3 ? args[3] : "default")}).";
                }
                case "reset" when args.Length > 2:
                {
                    foreach (StoryQuest s3 in p.QuestList.Keys.OfType<StoryQuest>().Where(x => Same(x.QuestId, args[2])).ToList())
                    {
                        ClearStepWorld(p, s3);
                        s3.AbortQuest();
                    }
                    foreach (StoryQuest f in p.GetFinishedQuests().OfType<StoryQuest>().Where(x => Same(x.QuestId, args[2])).ToList())
                    {
                        p.RemoveFinishedQuest(f);
                        f.DeleteFromDatabase();
                    }
                    RefreshIndicators(p);
                    return $"{args[2]} forgotten.";
                }
                // a scene page's button (the client sends it): that page read, the story goes on
                case "page" when args.Length > 3:
                {
                    if (Doing(p, args[2]) is StoryQuest ps && Same(ps.StepId, args[3]) && ps.Step_?.Type == "scene")
                        StepDone(p, ps);
                    return "";
                }
                // testing only (runtime/server/story-quests/.testing present): move, click, answer as the probes need
                case "goto" or "talk" or "say" or "click" when !Testing:
                    return "Testing commands are off.";
                case "goto" when args.Length > 2:
                {
                    ushort region = 0; int x = 0, y = 0, z = 0;
                    if (Same(args[2], "npc") && args.Length > 3 && Npc(args[3]) is StoryNpc n)
                    {
                        region = n.CurrentRegionID; x = n.X + 120; y = n.Y; z = n.Z;
                    }
                    else if (Doing(p, args[2]) is StoryQuest gq && gq.Step_ is StepDef gs)
                    {
                        if (gs.At != null && ZoneOf(gs.Zone) is Zone gz)
                        {
                            Vector3 w = ToWorld(gs.Zone, gs.At);
                            region = gz.ZoneRegion.ID; x = (int) w.X; y = (int) w.Y; z = (int) w.Z;
                        }
                        else if (Npc(gs.Npc) is StoryNpc gn)
                        {
                            region = gn.CurrentRegionID; x = gn.X + 120; y = gn.Y; z = gn.Z;
                        }
                        else if (gs.Npc != null && _npcDefs.TryGetValue(gs.Npc, out StoryNpcDef gd) && ZoneOf(gd.Zone) is Zone gdz)
                        {
                            // (one there only for the step, not come yet - the tour asked the moment the step began)
                            Vector3 w = ToWorld(gd.Zone, gd.Pos);
                            region = gdz.ZoneRegion.ID; x = (int) w.X + 120; y = (int) w.Y; z = (int) w.Z;
                        }
                    }
                    if (region == 0)
                        return "Nowhere to go.";
                    p.MoveTo(region, x, y, z + 20, p.Heading);
                    return $"Moved to {region} {x} {y} {z}.";
                }
                case "talk" when args.Length > 2 && Npc(args[2]) is StoryNpc tn:
                    OnInteract(p, tn);
                    return $"(clicked {tn.Name})";
                case "say" when args.Length > 3 && Npc(args[2]) is StoryNpc sn:
                    OnWhisper(p, sn, string.Join(" ", args.Skip(3)));
                    return $"(said to {sn.Name})";
                case "click":
                {
                    StoryClue c = _clues.Values.Where(x => x.Owner == p && x.ObjectState == GameObject.eObjectState.Active).OrderBy(x => x.GetDistanceTo(p)).FirstOrDefault();
                    if (c == null)
                        return "No clue here.";
                    OnClue(p, c);
                    return $"(searched {c.Name})";
                }
                case "reload":
                    foreach (var n in _npcs.Values)
                        if (n.ObjectState == GameObject.eObjectState.Active)
                            n.RemoveFromWorld();
                    _npcs.Clear();
                    Load();
                    return $"{_quests.Count} quests.";
            }
            return "/storyquest list | start <id> [step] | step <id> <step> | done <id> | reset <id> | reload";
        }
    }

    /// <summary>A story quest's person: talks through StoryQuestManager, shows its quest marks to each player.</summary>
    public class StoryNpc : GameNPC
    {
        public StoryNpcDef Def;

        public override bool Interact(GamePlayer player)
        {
            if (Def.Hostile)
                return base.Interact(player);
            if (!base.Interact(player))
                return false;
            TurnTo(player, 10000);
            StoryQuestManager.OnInteract(player, this);
            return true;
        }

        public override bool WhisperReceive(GameLiving source, string text)
        {
            if (!base.WhisperReceive(source, text) || source is not GamePlayer p)
                return false;
            StoryQuestManager.OnWhisper(p, this, text);
            return true;
        }

        public override eQuestIndicator GetQuestIndicator(GamePlayer player) => StoryQuestManager.Indicator(player, this);

        /// <summary>The marks of the classic quests this person gives (an old giver's, by name), or None.</summary>
        public eQuestIndicator ClassicIndicator(GamePlayer player) => Def.Hostile ? eQuestIndicator.None : base.GetQuestIndicator(player);

        /// <summary>Some story people are only there for some players (StoryNpcDef.ShownIf / HiddenIf).</summary>
        public override bool IsVisibleTo(GameObject checkObject) =>
            base.IsVisibleTo(checkObject) && (checkObject is not GamePlayer gp || StoryQuestManager.SeenBy(gp, Def));
    }

    /// <summary>A monster a kill step spawned for one quester (and their group).</summary>
    public class StoryMob : GameNPC
    {
        public string QuestKey;
        public double HealthMult = 1;
        public override int MaxHealth => (int) Math.Max(1, base.MaxHealth * HealthMult);
    }

    /// <summary>Something a search step left for its quester to click.</summary>
    public class StoryClue : GameStaticItem
    {
        public GamePlayer Owner;
        public string QuestId;
        public string StepId;

        public override bool Interact(GamePlayer player)
        {
            if (!base.Interact(player))
                return false;
            StoryQuestManager.OnClue(player, this);
            return true;
        }
    }
}

namespace DOL.GS.Commands
{
    [CmdAttribute("&storyquest", ePrivLevel.Player, "Story quests: list yours; start / step / reset one (testing)",
        "/storyquest list | start <id> [step] | step <id> <step> | done <id> | reset <id> | reload")]
    public class StoryQuestCommandHandler : AbstractCommandHandler, ICommandHandler
    {
        public void OnCommand(GameClient client, string[] args)
        {
            if (client?.Player == null)
                return;
            foreach (string line in StoryQuests.StoryQuestManager.Command(client.Player, args).Split('\n', StringSplitOptions.RemoveEmptyEntries))
                client.Out.SendMessage(line.TrimEnd('\r'), eChatType.CT_System, eChatLoc.CL_SystemWindow);
        }
    }
}
