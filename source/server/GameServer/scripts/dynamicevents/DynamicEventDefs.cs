using System.Collections.Generic;
using Newtonsoft.Json;

namespace DOL.GS.DynamicEvents
{
    // Dynamic events (owner 2026-11-01: "emulate or take from GW2's dynamic events ... a system that is easy to duplicate
    // in other zones and realms"). A zone's events are data: scripts/dynamicevents/zones/zoneNNN_*.json (built into the
    // server) or runtime\server\dynamic-events\*.json (read at start-up, replaces a built-in file for the same zone).
    // A zone holds chains; a chain is a run of stages, each a reusable type (cull, defend, boss, escort) given its own
    // lore, monsters and places; a stage's outcome picks the next stage. A chain either wakes on its own (its time comes:
    // a "disturbance" shows on the map, and it starts when a player or a bot comes near) or is started by talking to its
    // giver (an NPC who then leads the way with a party of guards). Points are zone metres as the new client shows them
    // ([x, y] or [x, y, z]; 1 m = 40 server units), z filled in by tools/claude-version/dynamic_events_fill_z.py.
    // See README.md.

    public class ZoneEventsDef
    {
        public int Zone;
        public ushort Region;
        public string Name;
        public string Lore;
        public int Realm;                          // the realm whose people live here (allies, givers); 0 = by region
        public List<ChainDef> Chains = new();
        public SiegeDef Siege;                     // the zone's big objective (an island, a fort): ZoneSiege.cs
    }

    public class ChainDef
    {
        public string Id;
        public string Title;
        public int[] Levels;                       // what it is meant for; its monsters scale up to whoever takes part
        public string Hint = "There is a disturbance in this area...";   // the map, while it waits for someone to come
        [JsonProperty("first_delay_s")] public int[] FirstDelayS = { 300, 900 };
        [JsonProperty("interval_s")] public int[] IntervalS = { 1800, 2700 };
        [JsonProperty("rest_s")] public int RestS = 30;                  // between stages: time to sit and recover
        [JsonProperty("wake_m")] public double WakeM;                    // how near wakes it (0: its first stage's radius + 60 m)
        public string Time;                        // "night" or "day": only then does it stir (a flare-up of the dark hours)
        [JsonProperty("auto_fail_s")] public int AutoFailS;              // a disturbance nobody answers in this long is lost
                                                                          // (its first stage's on_fail starts: a tower falls)
        public MerchantDef Merchant;               // stands at the place while it is held (not while an occupation runs)
        public bool Manual;                        // started only by the zone's siege (ZoneSiege), never by the clock
        public int Bots;                           // how many autonomous bots may join it (0: the usual six)
        [JsonProperty("bot_min_level")] public int BotMinLevel;          // no bot below this joins (an elite island)
        [JsonProperty("keep_residents")] public bool KeepResidents;      // the place's own monsters stay while it runs
                                                   // (ChainRuntime.HoldResidents: by default they are held off its ground)
        [JsonProperty("min_people")] public int MinPeople;               // a giver sets out only with this many (players
                                                                          // and bots) at hand, a player among them
        public string Start;
        // (claude 2026-12-18, the events quality pass - owner: "variance in the same events can make them even more
        // exciting ... not variance for variance sake, but where it makes sense for the event's own story/gameplay"):
        // one of these is the first stage, picked at each start (weighted by repeats), in place of Start
        [JsonProperty("start_any")] public List<string> StartAny = new();
        // a season's or a weather's event (owner: "Seasonal events are a great idea"): it only stirs while this holds
        public WhenDef When;
        public GiverDef Giver;                     // set: started by talking to this NPC, not by the timer
        public List<NpcDef> Guards = new();        // the giver's party (with a giver): they follow and fight with them
        public List<StageDef> Stages = new();
        [JsonIgnore] public ZoneEventsDef ZoneDef;
        [JsonIgnore] public sbyte? BossTier;       // a story quest's set-piece: its boss's con, fixed (EventCons.StoryBoss)
        [JsonIgnore] public sbyte? HostileTier;    // and its ordinary monsters' (otherwise both by the zone's rating)
    }

    public class GiverDef : NpcDef
    {
        public string Greet;                       // said on a click; the accept keyword is offered in brackets
        public string Accept = "ready";
        public string Reply;                       // said when they set off
        public string Busy = "Not now - we've only just come back. Find me again a little later.";
        [JsonProperty("cooldown_s")] public int CooldownS = 600;
        public string Occupied;                    // said on a click while the chain's monsters occupy the land
        public string Thanks;                      // said when the chain is won (default: a word of thanks)
        public string Regret;                      // said when it is lost
    }

    public class StageDef
    {
        public string Id;
        public string Type;                        // cull | defend | boss | escort | occupy | gather | intercept | clash | lead (+ the mark types)
        public string Name;
        public string Objective;
        public string Announce;
        public double[] Center;
        public double Radius = 80;
        [JsonProperty("duration_s")] public int DurationS = 180;   // defend: hold this long
        [JsonProperty("time_s")] public int TimeS = 1200;          // cull, boss, escort: the time limit
        public int Kill = 10;                      // cull: how many to defeat
        public int Alive = 6;                      // cull: how many about at once
        public List<MobDef> Mobs = new();          // cull: what to spawn
        public NpcDef Protect;                     // defend: who to keep alive
        [JsonProperty("protect_leader")] public bool ProtectLeader;  // defend: keep the chain's giver alive instead
        public WavesDef Waves;                     // defend: who comes for them
        public NpcDef Boss;                        // boss
        public WavesDef Adds;                      // boss: help it calls
        public List<double[]> Path = new();        // escort: the giver's way, point by point
        public List<AmbushDef> Ambushes = new();   // escort: who waits along it
        public int Count = 10;                     // occupy: the garrison
        [JsonProperty("reinforce_s")] public int ReinforceS = 90;      // occupy: a fallen one replaced this often - only
                                                                        // while nobody is near (a siege has to be pressed)
        [JsonProperty("displace_m")] public double DisplaceM;          // occupy: the realm's NPCs this near are driven off
                                                                        // until the chain is won (a captured tower's guards)
        [JsonProperty("health_mult")] public double HealthMult = 1;     // the stage's monsters (an elite garrison)
        public int Flag;                           // defend (protect_leader): the leader plants a banner (item model: 464 Albion, 465 Midgard, 466 Hibernian pennant) at center
        [JsonProperty("flag_name")] public string FlagName;
        public string Thanks;                      // defend: what the one you kept alive says when it's over
        public string Success;
        public string Fail;
        // won, one of these comes next instead of OnSuccess (a run's own shape: two steps one night, four the next);
        // "end" among them ends it there
        [JsonProperty("next_any")] public List<string> NextAny = new();
        [JsonProperty("on_success")] public string OnSuccess = "end";
        [JsonProperty("on_fail")] public string OnFail = "end";
        public RewardDef Reward;
        // gather: the things to pick up (nodes) - Count of them out at once, Kill of them wanted - and Mobs guarding the
        // place (Alive of them about); a node picked has an AmbushChance % of a guardian jumping out
        public List<MobDef> Nodes = new();
        [JsonProperty("node_count")] public int NodeCount = 8;
        [JsonProperty("ambush_chance")] public int AmbushChance = 20;
        public string Gathered;                    // the words when a node is picked ("You gather a glowcap.")
        // gather + deliver (owner 2026-11-23, Mushrooms for Mardagh: "Make the players deliver the mushrooms to the Alchemist ...
        // Update doesn't happen until the mushrooms are delivered (see GW2's gather/deliver dynamic events)"): what you pick
        // you carry, and it counts when you bring it to the event's giver
        public bool Deliver;
        // intercept: Boss is the convoy's leader, walking Path at Speed with Alive of Mobs about it; stop it before the end.
        // boss: with a Path, the boss roams it while nobody fights it (a hunt)
        public int Speed = 130;
        // intercept with stops (a ride - Lough Gur's Earl, owner 2026-11-24: "I loved your idea of a moving boss"): at each of
        // these path points the rider halts StopS seconds and StopCount of Mobs come down off their horses round him (StopSays
        // the words at each); he rides on when the halt is over. Beaten anywhere wins; the ride's end is lost.
        public List<int> Stops = new();
        [JsonProperty("stop_s")] public int StopS = 75;
        [JsonProperty("stop_count")] public int StopCount = 4;
        [JsonProperty("stop_says")] public List<string> StopSays = new();
        // intercept (claude 2026-12-09, review_ch_late_2: "the run never happens" - the first blow stopped him for good): at
        // each of these health percents he breaks off and runs on, taking blows as he goes, till the next of Stops
        [JsonProperty("break_at")] public List<int> BreakAt = new();
        [JsonProperty("break_says")] public List<string> BreakSays = new();
        [JsonProperty("yield_at")] public int YieldAt;            // boss: at this health %, it yields instead of dying - out of the fight, its yield_says, and it walks off (a recurring person the stories need alive)
        [JsonProperty("yield_says")] public string YieldSays;
        [JsonProperty("yield_to")] public double[] YieldTo;       // boss: where it walks when it yields (zone metres; default: away from the fight)
        // wards: Wards are the places to take (Boss: each one's keeper, Alive of Mobs guarding it); a ward is taken when
        // none of its guards stand within WardRadius and one of you does, lost again when they return and none of you
        // is there; all of them taken at once for HoldS wins. While a ward is held they push back every ReinforceS.
        public List<double[]> Wards = new();
        [JsonProperty("ward_names")] public List<string> WardNames = new();
        [JsonProperty("ward_radius")] public double WardRadius = 22;
        [JsonProperty("hold_s")] public int HoldS = 25;
        // the stage's own words for a ward taken, lost, and all held (claude 2026-12-09): {name}, {n} held, {count}, {hold} s;
        // and Flag -1: no banner on a taken ward (a stone that falls silent needn't sprout a pennant)
        [JsonProperty("ward_says")] public List<string> WardSays = new();
        // defend with repairs (owner 2026-11-30, the Curmudgeon Harvest's Set It Right: "Place overturned carts when the
        // event starts; he moves to each while you defend him as he fixes them"): the one kept alive walks to each of
        // these spots in turn and works there RepairS seconds; every one mended wins (DurationS is then only the limit)
        public List<double[]> Repairs = new();
        [JsonProperty("repair_s")] public int RepairS = 20;
        [JsonProperty("repair_model")] public ushort RepairModel = 32033;      // (the client's own: camp_objects.gd - a cart on its side)
        [JsonProperty("repaired_model")] public ushort RepairedModel = 32034;  // (and the cart back on its wheels)
        [JsonProperty("repair_name")] public string RepairName = "overturned cart";
        [JsonProperty("repaired_name")] public string RepairedName = "righted cart";
        [JsonProperty("repair_says")] public List<string> RepairSays = new();

        // ---- the events quality pass (claude 2026-12-18): new stage types and twists, DynamicEventMarks.cs ----
        // Marks: the places a stage is done AT - a cage to open (rescue), a beacon to light (beacons), a thing to carry off
        // (carry), a track to follow (track), a caster's spot (disrupt), a tent or a boat to fire (burn). Anyone - a
        // player, a bot - who stands at a mark with no enemy at it works it (ChannelS seconds); enemies at it undo it.
        public List<MarkDef> Marks = new();
        [JsonProperty("channel_s")] public int ChannelS = 4;
        public double[] Safe;                      // rescue, carry: where the freed / the carried are brought
        public int Need;                           // rescue, carry, beacons, burn: how many make it (0: all - rescue 60%)
        public NpcDef Captive;                     // rescue: who is in each cage
        [JsonProperty("cast_s")] public int CastS = 120;   // disrupt: a caster's rite, start to finish
        public bool Order;                         // beacons, track: one after another, in the file's order
        public DropsDef Drops;                     // cull: the fallen drop things to pick up, Need of them to win too
        [JsonProperty("flee_at")] public int FleeAt;       // boss: at this health % it breaks away and runs to FleeTo
        [JsonProperty("flee_to")] public double[] FleeTo;
        [JsonProperty("flee_says")] public string FleeSays;
        [JsonProperty("hold_need")] public int HoldNeed;   // wards: this many held at once is enough (0: all) - control points
        [JsonProperty("ward_model")] public ushort WardModel;   // wards: an object standing at each (a faerie ring: 32098)

        // ---- round 2 (claude 2026-12-19, the owner's Camelot Hills playtest: "who has the flag and where does it go",
        // "does this step make sense to follow the previous one", "is the world telling the story or just the text boxes")
        public bool Keys;                          // rescue: the captives stand caged from the start; a cage opens only with
                                                   // a key, and a key is taken off one of the keybearers (Keeper, one a cage)
        public MobDef Keeper;
        [JsonProperty("goal_name")] public string GoalName;   // Safe in words ("the guard tower"): the tracker and the marker
        public List<MarkDef> Props = new();        // things that stand while the stage runs (the gang's roadblocks)
        [JsonProperty("hand_on")] public bool HandOn;          // won: the one kept alive, or the freed, go on into the next stage
        [JsonProperty("repair_guards")] public int RepairGuards;   // defend with repairs: Mobs posted at each broken thing
        [JsonProperty("repair_wave")] public int RepairWave;       // and this many more come as the work on each begins
        [JsonProperty("repair_wave_says")] public string RepairWaveSays;
        [JsonProperty("boss_after_s")] public int BossAfterS = 10;  // defend with a Boss: it comes this long in, for the one kept alive
        [JsonProperty("follow_m")] public double FollowM = 24;     // lead: the freed walk on only while one of you is this near
    }

    /// <summary>One place a stage is done at (see StageDef.Marks).</summary>
    public class MarkDef
    {
        public double[] At;
        public string Name;
        public ushort Model;                       // what stands there (0: the type's own - DynamicEventMarks.ModelFor)
        [JsonProperty("done_model")] public ushort DoneModel;   // and after (0: the type's own; burn: the fire)
        public string Who;                         // rescue with keys: the one caged there (else the stage's Captive's name)
    }

    /// <summary>A cull's fallen drop something (stolen grain, a hive's honeycomb) - picked up, it counts toward Need.</summary>
    public class DropsDef
    {
        public MobDef Node;                        // what lies there (a peaceful thing to use, like a gather node)
        public int Chance = 35;                    // % of the fallen
        public string Picked;                      // "You pick up {name}." ({n}/{need})
    }

    /// <summary>When a chain may stir (all given must hold): seasons, months (1-12), the weather where it starts, a moon.</summary>
    public class WhenDef
    {
        public List<string> Seasons = new();       // "spring" "summer" "autumn" "winter"
        public List<int> Months = new();
        public List<string> Weather = new();       // WeatherModel.Kind names, or "wet" "snowy" "severe" "foggy" "windy" "hot" "cold"
        public string Moon;                        // "full" or "new"
        public string Hint;                        // the disturbance's words while it waits (else the chain's Hint)
    }

    public class MobDef
    {
        public int Template;                       // NpcTemplate id: look, gear, spells, stats
        public string Name;
        public int[] Level;                        // [min, max]
        public byte Size;
        public ushort Model;
        public string Guild;                       // the line under the name (default: <the chain's title>)
        public string Equipment;                   // an equipment template (a monster with no NpcTemplate of its own)
        public int Side;                           // clash: which side (0 or 1); the two fight each other
    }

    public class NpcDef
    {
        public string Tier;                        // story quest monsters: their con tier ("green" .. "purple"), so they
                                                   // scale to whoever fights them like the zone's own (MonsterTiers)
        public int Template;
        public string Name;
        public int Level;
        public byte Size;
        public ushort Model;
        public string Equipment;
        public string Guild;
        public double[] Pos;
        [JsonProperty("health_mult")] public double HealthMult = 1;
        public int Count = 1;                      // guards: how many of this kind
    }

    /// <summary>A merchant at an event's place (a tower's quartermaster): sells for event marks (EventTokenMerchant).</summary>
    public class MerchantDef : NpcDef
    {
        public string Stock;                       // the MerchantItem list (ItemListID)
        public string Greet = "Marks of Valor buy what coin can't. Have a look.";
    }

    public class WavesDef
    {
        [JsonProperty("every_s")] public int EveryS = 30;
        public int Count = 3;
        public List<double[]> From = new();        // defend: where waves come from (boss adds: round the boss)
        [JsonProperty("near_m")] public double NearM;   // defend: or this far from the one kept alive, wherever they are now
        public List<MobDef> Mobs = new();
        public SwarmDef Swarm;                     // defend: every Nth wave a swarm of weak ones instead
    }

    /// <summary>A defend stage's swarm (owner 2026-12-03): every Nth wave is a crowd of weak ones instead - two for
    /// everyone in the fight, three in a siege; a con under the event's ordinary monsters, two fifths of the health, each
    /// after someone picked at random (StageRuntime.SpawnSwarm).</summary>
    public class SwarmDef
    {
        [JsonProperty("every_n")] public int EveryN = 3;
        [JsonProperty("every_s")] public int EveryS = 45;   // a boss's brood (adds.swarm): this long between broods
        public int Min = 4;                        // at least this many, however few are there
        public MobDef Mob;
        public string Say;                         // announced as it comes
    }

    public class AmbushDef
    {
        public int At;                             // escort: when the giver reaches this point of the path (0 = the first)
        public int Count = 3;
        public string Say;                         // the giver's warning
        public List<MobDef> Mobs = new();
    }

    public class RewardDef
    {
        [JsonProperty("xp_pct")] public double XpPct;            // of the level's experience, at gold
        [JsonProperty("copper_per_level")] public int CopperPerLevel;
        public int Tokens;                         // event marks at gold (silver 70%, bronze 40%); 0: xp_pct / 4
        public ItemRewardDef Item;
        public List<ItemRewardDef> Items = new();
    }

    public class ItemRewardDef
    {
        public string Id;                          // the item; at your level when it has level versions (<id>_lNN)
        [JsonProperty("gold_chance")] public int GoldChance;
        [JsonProperty("silver_chance")] public int SilverChance;
    }
}
