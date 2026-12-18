using System.Collections.Generic;
using DOL.GS.DynamicEvents;
using Newtonsoft.Json;

namespace DOL.GS.StoryQuests
{
    // Story quests (owner 2026-11-05: "more quests ... engaging gameplay and story wise, that you can find in towns and
    // throughout the corners of every realm (to encourage exploration) ... quality of quests over quantity"). A file of
    // them is data, like the dynamic events: scripts/storyquests/quests/*.json (built into the server) or
    // runtime\server\story-quests\*.json (read at start-up; replaces a built-in file of the same name). Places are zone
    // metres as the new client's map shows them ([x, y] or [x, y, z]; 1 m = 40 units), each with its zone. See README.md.

    public class StoryFileDef
    {
        public string Name;
        public List<StoryNpcDef> Npcs = new();
        public List<StoryQuestDef> Quests = new();
    }

    /// <summary>Someone a quest needs: always there (a giver, a townsman) or only while someone is on one of the steps
    /// named in <see cref="During"/> (a ghost, a captive, a body).</summary>
    public class StoryNpcDef : NpcDef
    {
        public string Id;
        public int Zone;
        public int Realm;                              // 1-3 (0: the zone's realm); a hostile one is set by Hostile
        public bool Hostile;                           // a monster (it can be a kill step's target)
        public string Idle;                            // said on a click when it has nothing for you
        /// <summary>What they say instead once something's happened (an ending's mark on someone who still gives quests):
        /// the first whose If the player meets (AltSay: "quest", "quest:ending", ...), else Idle.</summary>
        public List<AltSay> Idles = new();
        public List<string> During = new();            // "<quest>/<step>": there only then (empty: always)
        [JsonProperty("brain")] public string Brain;   // "peace" (default for friendly), "wander"
        public bool Replaces;                          // the zone's old NPC of this name (an old quest's giver) steps aside
        /// <summary>How it holds itself (owner 2026-12-04, The Roane Wife retold): "dead" (a body - still clickable),
        /// "mez" (spellbound: the sleeping Z's over its head), "sit"; Poses: on a step of a quest, for whoever is on it
        /// ("quest/step" -> pose).</summary>
        public string Pose;
        public Dictionary<string, string> Poses = new();
        /// <summary>Where it looks: [x, y] in the zone's metres (claude 2026-12-09: the builds wrote "face" and nothing read
        /// it, so Camelot Hills' and Mularn's people all faced north). A heading in Pos (its fourth number) comes first.</summary>
        public double[] Face;
        /// <summary>Who sees it (owner 2026-12-04: "Muirne should only appear once the correct quest completion flags
        /// have been met"; endings that leave a mark on the world): a list of terms, any one will do - "quest" (done),
        /// "quest:ending" (done that way), "quest/step" (on that step). ShownIf: only those; HiddenIf: not them.</summary>
        [JsonProperty("shown_if")] public string ShownIf;
        [JsonProperty("hidden_if")] public string HiddenIf;
        /// <summary>A ferryman: says Greet, and on its keyword rows you across (a fade to black) to To.</summary>
        public FerryDef Ferry;
    }

    public class FerryDef
    {
        public double[] To;                            // zone metres [x, y] (or [x, y, z]) on the far side
        public string Greet = "Across the water? Just say [take me across].";
        public string Word = "take me across";
        public string Crossing = "You are rowed across the water...";   // the words on the black
    }

    /// <summary>A line of a scripted moment (a talk step's Script): who says what, or walks where, or leaves.</summary>
    public class ScriptLine
    {
        public string Npc;
        public string Say;
        public double[] Walk;                          // zone metres [x, y, z]: walks there (into the water, say)
        public bool Gone;                              // leaves the world (back at its post later for everyone else)
        public double Wait = 3;                        // seconds before the next line
    }

    public class StoryQuestDef
    {
        public string Id;
        public string Title;
        public int Level = 1;                          // what it is meant for (the journal shows it)
        [JsonProperty("min_level")] public int MinLevel;   // can be taken from (default: Level - 3)
        public bool Group;                             // tuned for a group: GROUP in the log, and the giver says so
        public string Kind = "story";                  // "story" / "epic"
        public string Requires;                        // another quest's id that must be done first
        public string Unless;                          // not offered to anyone these Meets terms fit (claude 2026-12-06: a
                                                       // town crier's word about someone - "eithne_word" unless
                                                       // "changeling,changeling/*" - goes once you've found them yourself)
        public List<int> Classes = new();              // only these classes (empty: anyone)
        public int Realm;                              // only this realm (0: the giver's)
        public string Giver;                           // the NPC id who offers it
        public string Offer;                           // what they say, with [keywords]; Accept is the one that takes it
        public string Accept = "help";
        public string Decline;                         // said for any other bracketed word in Offer that isn't a topic
        public Dictionary<string, string> Topics = new();  // other [keywords] in Offer: what they answer
        public string Summary;                         // the journal's line under the name
        public string Recap;                           // the journal: what you did, once it's done (owner 2026-12-01)
        public string Chain;                           // the first quest of a chain: the chain's name in the journal
        /// <summary>The offer as a conversation (owner 2026-12-04, see <see cref="TalkNode"/>): its first node is what
        /// the giver says on a click; a reply with Accept takes the quest. Empty: the old Offer with [keywords].</summary>
        public List<TalkNode> Talk = new();
        public string Waiting;                         // the giver, clicked while you're on it and they've nothing new
        public List<StepDef> Steps = new();
        public Dictionary<string, EndingDef> Endings = new();
        public RewardsDef Rewards;                     // the default ending's rewards
        [JsonIgnore] public StoryFileDef File;
    }

    public class StepDef
    {
        public string Id;
        public string Type;                            // talk | reach | search | kill | encounter | choice
        public string Goal;                            // the journal's goal line
        public int Zone;                               // where (with At): the map marker
        public double[] At;
        public double Radius = 15;                     // reach / search / kill spawns: metres
        public string Npc;                             // talk / choice: who
        public string Say;                             // talk / choice: what they say ([keywords] ok)
        public string Keyword;                         // talk: the [word] that moves on (empty: the click does)
        public string Text;                            // reach / search / kill / encounter done: what you find / see
        public ClueDef Clue;                           // search: the thing to click
        public QuestItemDef Give;                      // an item handed to you as the step ends (a letter, a locket)
        public string Take;                            // an item taken from you as the step ends (by its name)
        public NpcDef Mob;                             // kill: who (spawned for you near At)
        public string Target;                          // kill: or monsters of this name already there (several: "a,b" -
                                                       // owner 2026-12-06: any lucradan round town will do)
        public int Count = 1;                          // kill: how many
        public List<StageDef> Stages = new();          // encounter: a dynamic-event chain of your own (boss, defend ...)
        public string Start;                           // encounter: its first stage (default the first)
        [JsonProperty("wake_m")] public double WakeM = 40; // encounter: how near starts it
        [JsonProperty("boss_tier")] public string BossTier; // encounter: its bosses' con, as written (default EventCons.StoryBoss)
        public List<OptionDef> Options = new();        // choice: the answers
        public string Next;                            // the step after this one (default: the next in the list)
        public string Ending;                          // this step ends the quest (an Endings key, or "default")
        /// <summary>talk / choice: the conversation (see <see cref="TalkNode"/>); its first node opens on a click.
        /// Empty: the old Say with a [keyword].</summary>
        public List<TalkNode> Talk = new();
        /// <summary>reach / search / kill / encounter: what you find, shown as a page of the story as the step ends -
        /// the moment that says what happened and what to do next (Text still goes to the chat as before).</summary>
        public string Scene;
        /// <summary>scene: the page's button (a scene step is a page of the story that waits for you: "I hear someone
        /// approaching...", "Turn to fight!").</summary>
        public string Button;
        /// <summary>kill: where its monsters come from (default At) - an ambush comes down from the camp.</summary>
        public double[] From;
        public bool Ambush;                            // kill: they come straight for you
        [JsonProperty("last_words")] public string LastWords;   // kill: the last one says this as it dies
        public List<NpcDef> With = new();              // kill: others that come with it (not counted)
        /// <summary>talk: instead of a conversation, a moment you watch (lines over their heads, walking away); the step
        /// is done when it ends, and its Scene (if any) is the page after.</summary>
        public List<ScriptLine> Script = new();
        /// <summary>What your companion says as the step begins, if you have one with you (owner 2026-12-04: "companions
        /// making some sort of comment on certain quest stages ... on whatever choice you made, or incoming ambush").</summary>
        public string Companion;
    }

    /// <summary>
    /// One thing someone says in a conversation, and what you can say back (owner 2026-12-04: "the dialogue options you
    /// get to choose from should come from your character (as if they're talking or asking questions)" - in a neutral
    /// voice that fits any character - and "If there isn't any further dialogue for clicking on an option, it shouldn't
    /// be there"). A conversation is a list of these; the first is where it opens.
    /// </summary>
    public class TalkNode
    {
        public string Id;
        public string Say;                             // their words ({name}, {class}, {race} filled in)
        /// <summary>Other words for some players (owner 2026-12-05: who you are can matter): the first whose If they
        /// meet is said instead of Say.</summary>
        public List<AltSay> Says = new();
        public List<ReplyDef> Replies = new();
    }

    public class AltSay
    {
        public string If;                              // terms, as ReplyDef.If
        public string Say;
    }

    /// <summary>What you say, and what it does - one of: Go (they answer: another node), Done (the step is done and the
    /// quest moves on as the step says), Next / Ending (a decision: that step or that ending), Accept (an offer: you take
    /// the quest), Leave (you end the talk; nothing changes). Say: their answer, shown when nothing else of theirs follows
    /// (a decision's reply, a "thank you" as you take the quest).</summary>
    public class ReplyDef
    {
        public string Text;
        public string Go;
        public bool Done;
        public string Next;
        public string Ending;
        public bool Accept;
        public bool Leave;
        public string Say;
        /// <summary>Only for some players (owner 2026-12-05: "a Necromancer can let the acolyte son go"): terms, any one
        /// will do (a term's parts joined by &amp; must all hold; ! before a part negates it) - "class=Necromancer",
        /// "race=Troll", "realm=2", "quest" (done), "quest:ending", "quest/step" (on it), "quest#mark" (a mark set by an
        /// earlier reply of that quest). Unless: not for those.</summary>
        public string If;
        public string Unless;
        /// <summary>Remembered on the quest when picked (a choice the story answers later: "quest#mark").</summary>
        public string Mark;

        [JsonIgnore] public string Role => Accept ? "accept" : Leave ? "leave" : !string.IsNullOrEmpty(Go) ? "go"
            : !string.IsNullOrEmpty(Next) || !string.IsNullOrEmpty(Ending) ? "choose" : Done ? "done" : "leave";
    }

    public class ClueDef
    {
        public string Name;
        public ushort Model;
        /// <summary>The search spot goes on the nearest of the zone's objects of this model within 40 m of At (a hide
        /// rack in a camp the zone build laid out), not on At itself.</summary>
        public ushort Near;
    }

    public class QuestItemDef
    {
        public string Name;
        public ushort Model = 488;                     // (a scroll)
        public string Id;                              // an ItemTemplate instead of a made-up quest item
    }

    public class OptionDef
    {
        public string Keyword;
        public string Say;                             // their answer
        public string Next;                            // the step it leads to
        public string Ending;                          // or the ending it gives
    }

    public class EndingDef
    {
        public string Text;                            // said / shown at the end
        public RewardsDef Rewards;                     // (default: the quest's)
        public bool Tragic;                            // the journal says so
        public string Recap;                           // the journal: what you did, told for this ending
        [JsonProperty("wake_event")] public string WakeEvent;   // a dynamic event this ending sets off (a disturbance)
        public string Companion;                       // what your companion says about how it ended
    }

    public class RewardsDef
    {
        [JsonProperty("xp_pct")] public double XpPct;          // of a level's experience at your level
        [JsonProperty("copper_per_level")] public int CopperPerLevel;
        public int Marks;                              // Marks of Valor
        public List<string> Items = new();             // item ids (their level version for you, when they have them)
        public List<string> Choice = new();            // pick one of these (by [name] at the end)
        public string Title;                           // a title earned
    }
}
