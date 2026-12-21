using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Numerics;
using DOL.AI.Brain;
using DOL.GS.PacketHandler;

namespace DOL.GS.DynamicEvents
{
    /// <summary>
    /// The events quality pass (claude 2026-12-18 - owner: "more combined, interesting gameplay, and maybe some new event
    /// types ... Carry I'd make like a capture the flag sort of game, where you need to steal and gather 2 or 3 things from
    /// a stronghold and bring them back to a safe point"). Stages done AT places - marks - by standing there:
    ///   rescue   open the cages (a captive steps out and makes for Safe; keep them alive) - Need of them safe
    ///   beacons  light the beacons before the time is out; their raiders put out the ones left alone
    ///   carry    take the things out of their stronghold (the carrier is slowed, unhorsed, hunted) and bring them to Safe;
    ///            a fallen carrier drops it where they fell
    ///   track    follow the trail mark to mark (one shows at a time); at its end its Boss, if it has one
    ///   disrupt  casters at their spots work a rite (CastS); kill every one before any finishes
    ///   burn     fire the tents / boats / stores; each fire brings its defenders running
    /// and twists on the old types: a cull's fallen drop things to pick up (Drops: Need of them as well as the kills), a
    /// boss that breaks and runs at FleeAt % to FleeTo, wards won with HoldNeed of them (control points).
    /// Standing is the whole of it, so the bots do it as players do: DynamicEventManager.BotEventFocus sends them to
    /// BotGoal - the mark to work, the carrier's Safe.
    /// </summary>
    public partial class StageRuntime
    {
        public static readonly string[] MarkTypes = { "rescue", "beacons", "carry", "track", "disrupt", "burn" };
        public static bool IsMarkType(string t) => Array.IndexOf(MarkTypes, t) >= 0;

        public const int MarkReach = 300;            // units (7.5 m): standing this near works a mark
        public const int MarkFoeReach = 400;         // an enemy this near stops the work
        public const int SafeReach = 400;            // a captive or a carrier this near Safe is home

        public sealed class Mark
        {
            public int Index;
            public Vector3 At;
            public string Name;
            public bool Done;                        // opened, lit, picked up, followed, burned
            public bool Shown = true;                // a trail shows one mark at a time
            public double Work;                      // seconds worked
            public double Undo;                      // beacons: seconds an enemy stood at it alone
            public GameStaticItem Item;
            public EventNpc Caster;                  // disrupt
            public long CastFrom;
            public int CastSaid;
            public GameLiving Worker;
        }

        readonly List<Mark> _marks = new();
        long _lastMarkTick;
        int _saved, _lost, _delivered, _dropsPicked;
        readonly Dictionary<GameLiving, Mark> _carriers = new();
        readonly Dictionary<EventNpc, long> _captiveWalk = new();

        /// <summary>A carrier's pace (MaxSpeedCalculator): two thirds while they carry something off.</summary>
        public static readonly ConcurrentDictionary<GameLiving, double> CarrySlow = new();
        public static double CarrySpeed(GameLiving l) => l != null && CarrySlow.TryGetValue(l, out double m) ? m : 1.0;

        Vector3? SafeAt => Def.Safe != null && Def.Safe.Length >= 2 ? Chain.ToWorld(Def.Safe) : null;
        int NeedOf(int total) => Def.Need > 0 ? Math.Min(Def.Need, total) : Def.Type == "rescue" ? Math.Max(1, (int) Math.Ceiling(total * 0.6)) : total;

        /// <summary>What stands at a mark, before and after (the client's camp_objects.gd 32091-32099).</summary>
        public static ushort ModelFor(string type, bool done) => type switch
        {
            "rescue" => done ? (ushort) 32092 : (ushort) 32091,      // a cage, shut / open
            "beacons" => done ? (ushort) 32094 : (ushort) 32093,     // a beacon pyre, dark / burning
            "carry" => 32095,                                       // a bundle to carry (a chest, a sack, a banner)
            "track" => 32031,                                       // a glint on the ground (the story quests' clue)
            "burn" => done ? (ushort) 32097 : (ushort) 32096,        // a tent, standing / burned
            _ => 0
        };

        void StartMarks()
        {
            for (int i = 0; i < Def.Marks.Count; i++)
            {
                MarkDef md = Def.Marks[i];
                if (md?.At == null || md.At.Length < 2)
                    continue;
                var m = new Mark { Index = i, At = Chain.ToWorld(md.At), Name = md.Name ?? DefaultMarkName(i) };
                m.Shown = !(Def.Type == "track" || (Def.Type == "beacons" && Def.Order)) || i == 0;
                _marks.Add(m);
                if (Def.Type == "disrupt")
                {
                    m.Caster = SpawnNpc(Def.Boss, EventRole.Boss, m.At);
                    if (m.Caster != null)
                    {
                        m.Caster.Name = md.Name ?? m.Caster.Name;
                        if (m.Caster.Brain is EventMobBrain cb)
                            cb.Post = new Point3D((int) m.At.X, (int) m.At.Y, (int) m.At.Z);
                    }
                    m.CastFrom = _now;
                    if (Boss == null)
                        Boss = m.Caster;
                }
                else if (m.Shown)
                    ShowMark(m);
                // the place's keepers: Alive of Mobs at each mark (rescue's jailers, the stronghold's guards, a camp's)
                if (Def.Type is "rescue" or "carry" or "disrupt" or "burn")
                    for (int k = 0; k < Def.Alive; k++)
                    {
                        Vector3 at = Chain.Around(m.At, 500);
                        if (SpawnHostile(Pick(Def.Mobs), at, null)?.Brain is EventMobBrain gb)
                            gb.Post = new Point3D((int) at.X, (int) at.Y, (int) at.Z);
                    }
            }
            if (Def.Type is "beacons" or "track")
                for (int i = 0; i < Def.Alive && Def.Mobs.Count > 0; i++)
                    SpawnHostile(Pick(Def.Mobs), Chain.Around(Center, RadiusUnits * 0.8), null);
            _nextWave = _now + 1000L * Math.Max(15, Def.Waves?.EveryS ?? 40);
            _lastMarkTick = _now;
        }

        string DefaultMarkName(int i) => Def.Type switch
        {
            "rescue" => "cage", "beacons" => "beacon", "carry" => "bundle", "track" => "trail", "disrupt" => "caster", "burn" => "tent",
            _ => "mark"
        } + (i < 4 ? "" : $" {i + 1}");

        void ShowMark(Mark m)
        {
            HideMark(m);
            ushort model = MarkModel(m, m.Done);
            if (model == 0)
                return;
            m.Item = new GameStaticItem
            {
                Model = model, Name = m.Name, X = (int) m.At.X, Y = (int) m.At.Y, Z = (int) m.At.Z,
                Heading = (ushort) ((m.Index * 1291) % 4096), CurrentRegion = Chain.Region
            };
            if (!m.Item.AddToWorld())
                m.Item = null;
        }

        ushort MarkModel(Mark m, bool done)
        {
            MarkDef md = m.Index < Def.Marks.Count ? Def.Marks[m.Index] : null;
            ushort own = done ? md?.DoneModel ?? 0 : md?.Model ?? 0;
            return own > 0 ? own : ModelFor(Def.Type, done);
        }

        static void HideMark(Mark m)
        {
            if (m.Item?.ObjectState == GameObject.eObjectState.Active)
                m.Item.RemoveFromWorld();
            m.Item = null;
        }

        void ClearMarks()
        {
            foreach (Mark m in _marks)
            {
                if (Def.Type is "beacons" or "burn" && m.Done && m.Item != null && Outcome == StageOutcome.Success)
                {
                    Chain.Lingering.Add((m.Item, _now + 120_000));     // a lit beacon, a burned tent stay a while
                    m.Item = null;
                    continue;
                }
                HideMark(m);
            }
            foreach (GameLiving c in _carriers.Keys.ToList())
                DropCarry(c, false);
            _marks.Clear();
        }

        Point3D P(Vector3 v) => new((int) v.X, (int) v.Y, (int) v.Z);

        /// <summary>Someone is working the mark: nobody's enemy at it, one of us standing at it.</summary>
        GameLiving WorkerAt(Mark m)
        {
            if (Spawned.Any(n => n.IsEnemy && n.IsAlive && n.IsWithinRadius(P(m.At), MarkFoeReach)))
                return null;
            return Chain.PeopleNear(P(m.At), MarkReach).FirstOrDefault(l => !_carriers.ContainsKey(l));
        }

        static string Verb(string type) => type switch
        {
            "rescue" => "open", "beacons" => "light", "carry" => "take up", "track" => "read", "burn" => "fire", _ => "work"
        };

        void TellNear(Vector3 at, string text, double units = 2400)
        {
            foreach (GameLiving l in Chain.PeopleNear(P(at), units))
                if (l is GamePlayer p)
                    p.Out.SendMessage(text, eChatType.CT_Important, eChatLoc.CL_SystemWindow);
        }

        void TickMarks()
        {
            double dt = Math.Clamp((_now - _lastMarkTick) / 1000.0, 0, 5);
            _lastMarkTick = _now;
            if (Elapsed >= Def.TimeS && Def.Type != "disrupt") { Outcome = StageOutcome.Fail; return; }
            switch (Def.Type)
            {
                case "disrupt":
                    TickDisrupt();
                    return;
                case "carry":
                    TickCarriers();
                    break;
                case "rescue":
                    TickCaptives();
                    if (KeysRescue)
                    {
                        TickKeys();                      // (DynamicEventLead.cs: keys, keybearers, the caged)
                        if (KeysOutcome())
                            return;
                    }
                    break;
            }
            if (Outcome != StageOutcome.None)
                return;
            foreach (Mark m in _marks.Where(x => x.Shown && !x.Done).ToList())
            {
                GameLiving w = KeysRescue ? KeyWorkerAt(m) : WorkerAt(m);
                if (w == null)
                {
                    m.Work = Math.Max(0, m.Work - dt * 0.5);  // left alone, the work slips back a little
                    m.Worker = null;
                    continue;
                }
                if (m.Worker != w && w is GamePlayer wp)
                    wp.Out.SendMessage($"You begin to {(KeysRescue ? "unlock" : Verb(Def.Type))} the {m.Name}...", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
                m.Worker = w;
                m.Work += dt;
                if (m.Work >= Math.Max(1, Def.ChannelS))
                {
                    if (KeysRescue)
                    {
                        m.Work = 0;
                        OpenWithKey(m, w);
                    }
                    else
                        CompleteMark(m, w);
                }
            }
            if (Def.Type == "beacons")
                TickBeaconRaiders(dt);
            PressMarks();
            if (Outcome != StageOutcome.None)
                return;
            int total = _marks.Count;
            switch (Def.Type)
            {
                case "beacons":
                case "burn":
                    if (_marks.Count(m => m.Done) >= NeedOf(total)) Outcome = StageOutcome.Success;
                    break;
                case "track":
                    if (_marks.All(m => m.Done) && (Boss == null || !Boss.IsAlive)) Outcome = StageOutcome.Success;
                    break;
                case "rescue":
                    if (KeysRescue && Def.HandOn) break;     // (KeysOutcome: every cage open, the freed on to the road home)
                    if (_saved >= NeedOf(total)) Outcome = StageOutcome.Success;
                    else if (total - _lost < NeedOf(total)) Outcome = StageOutcome.Fail;
                    break;
                case "carry":
                    if (_delivered >= NeedOf(total)) Outcome = StageOutcome.Success;
                    break;
            }
        }

        void CompleteMark(Mark m, GameLiving by)
        {
            m.Work = 0;
            switch (Def.Type)
            {
                case "rescue":
                {
                    m.Done = true;
                    ShowMark(m);
                    EventNpc c = SpawnNpc(Def.Captive, EventRole.Protect, Chain.Around(m.At, 80));
                    if (c != null)
                    {
                        if (c.Brain is EventAllyBrain ab)
                            ab.Steered = true;
                        _captiveWalk[c] = 0;
                        NpcSpeech.Say(c, Pick(new[] { "Free! Get me out of here!", "Bless you - which way?", "Quickly, before they come back!" }));
                    }
                    Announce($"{by.Name} opens the {m.Name}!", false);
                    break;
                }
                case "beacons":
                    m.Done = true;
                    ShowMark(m);
                    Announce($"The {m.Name} is lit! ({_marks.Count(x => x.Done)} of {_marks.Count})", false);
                    if (Def.Order && m.Index + 1 < _marks.Count)
                    {
                        Mark next = _marks[m.Index + 1];
                        next.Shown = true;
                        ShowMark(next);
                    }
                    break;
                case "burn":
                    m.Done = true;
                    ShowMark(m);
                    Announce($"The {m.Name} goes up in flames! ({_marks.Count(x => x.Done)} of {_marks.Count})", false);
                    if (Def.Waves != null)
                        for (int i = 0; i < WaveSize(Def.Waves.Count, PeopleHere, Spawned.Count(x => x.IsAlive && x.IsEnemy)); i++)
                            SpawnHostile(Pick(Def.Waves.Mobs), Chain.Around(m.At, 400), by);
                    break;
                case "track":
                    m.Done = true;
                    HideMark(m);
                    if (Def.Mobs.Count > 0 && Util.Chance(Def.AmbushChance))
                        for (int i = 0; i < 1 + AddsFor(PeopleHere) / 2 + 1; i++)
                            SpawnHostile(Pick(Def.Mobs), Chain.Around(m.At, 500), by);
                    if (m.Index + 1 < _marks.Count)
                    {
                        Mark next = _marks[m.Index + 1];
                        next.Shown = true;
                        ShowMark(next);
                        TellNear(m.At, $"The trail goes on - toward the {next.Name}.");
                    }
                    else if (Def.Boss != null)
                    {
                        Boss = SpawnNpc(Def.Boss, EventRole.Boss, m.At);
                        Announce(Def.Success != null && Boss != null ? $"{Boss.Name} - at the trail's end!" : "The trail ends here.", false);
                    }
                    break;
                case "carry":
                    m.Done = true;
                    HideMark(m);
                    _carriers[by] = m;
                    CarrySlow[by] = 0.67;
                    if (by is GamePlayer cp)
                    {
                        if (cp.IsOnHorse)
                            cp.IsOnHorse = false;
                        cp.Out.SendUpdateMaxSpeed();
                        cp.Out.SendMessage($"You take up the {m.Name} - it is heavy. Bring it to safety!", eChatType.CT_ScreenCenter, eChatLoc.CL_SystemWindow);
                    }
                    Announce($"{by.Name} has the {m.Name}! Get it out!", false);
                    // the stronghold turns out after them
                    foreach (EventNpc h in Spawned.Where(x => x.IsAlive && x.IsEnemy && x.IsWithinRadius(by, 1600)).Take(3))
                        if (h.Brain is EventMobBrain hb)
                            hb.Goal = by;
                    break;
            }
        }

        // ---------------------------------------------------------------- carry

        void TickCarriers()
        {
            Vector3? safe = SafeAt;
            foreach ((GameLiving c, Mark m) in _carriers.ToList())
            {
                if (c == null || !c.IsAlive || c.ObjectState != GameObject.eObjectState.Active || c.CurrentRegion != Chain.Region)
                {
                    DropCarry(c, true);
                    continue;
                }
                if (safe is Vector3 s && c.IsWithinRadius(P(s), SafeReach))
                {
                    _carriers.Remove(c);
                    CarrySlow.TryRemove(c, out _);
                    if (c is GamePlayer cp)
                        cp.Out.SendUpdateMaxSpeed();
                    _delivered++;
                    _credit[c] = (_credit.TryGetValue(c, out double cr) ? cr : 0) + 400;
                    Announce($"{c.Name} brings the {m.Name} home! ({_delivered} of {NeedOf(_marks.Count)})", false);
                }
            }
            // their hunters: every so often a few come after whoever carries
            if (Def.Waves != null && _carriers.Count > 0 && _now >= _nextWave)
            {
                _nextWave = _now + 1000L * Math.Max(15, Def.Waves.EveryS);
                GameLiving c = _carriers.Keys.ElementAt(Util.Random(_carriers.Count - 1));
                int n = WaveSize(Def.Waves.Count, PeopleHere, Spawned.Count(x => x.IsAlive && x.IsEnemy && !x.Swarmling));
                for (int i = 0; i < n; i++)
                    SpawnHostile(Pick(Def.Waves.Mobs), AroundAt(c, 1100), c);
            }
        }

        /// <summary>A carrier is down (or the stage is over): the thing lies where they fell, to be taken up again.</summary>
        void DropCarry(GameLiving c, bool fell)
        {
            if (c == null || !_carriers.TryGetValue(c, out Mark m))
                return;
            _carriers.Remove(c);
            CarrySlow.TryRemove(c, out _);
            if (c is GamePlayer cp && cp.ObjectState == GameObject.eObjectState.Active)
                cp.Out.SendUpdateMaxSpeed();
            if (!fell)
                return;
            m.At = new Vector3(c.X, c.Y, c.Z);
            m.Done = false;
            m.Work = 0;
            ShowMark(m);
            Announce($"The {m.Name} is dropped! Take it up again!", false);
        }

        // ---------------------------------------------------------------- rescue

        void TickCaptives()
        {
            Vector3? safe = SafeAt;
            foreach ((EventNpc c, long next) in _captiveWalk.ToList())
            {
                if (c == null || !c.IsAlive || c.ObjectState != GameObject.eObjectState.Active)
                {
                    _captiveWalk.Remove(c);
                    _lost++;
                    Announce($"A captive has fallen! ({_saved} safe, {_lost} lost)", false);
                    continue;
                }
                if (safe is not Vector3 s)
                {
                    _captiveWalk.Remove(c);       // nowhere to run: free is safe
                    _saved++;
                    continue;
                }
                if (c.IsWithinRadius(P(s), SafeReach))
                {
                    _captiveWalk.Remove(c);
                    _saved++;
                    NpcSpeech.Say(c, Def.Thanks ?? "Safe... thank you. Thank you.");
                    Chain.Lingering.Add((c, _now + 30_000));
                    Spawned.Remove(c);
                    c.Stage = null;
                    Announce($"{c.Name} is safe! ({_saved} of {NeedOf(_marks.Count)})", false);
                    continue;
                }
                // they go at a walk, and stop while they're being hit near nobody (their rescuers catch them up)
                if (_now >= next && !c.IsMoving)
                {
                    _captiveWalk[c] = _now + 3000;
                    c.PathTo(P(s), (short) Math.Max(110, (int) (c.MaxSpeedBase * 0.6)));
                }
            }
            // the jailers come back for them
            if (Def.Waves != null && _captiveWalk.Count > 0 && _now >= _nextWave)
            {
                _nextWave = _now + 1000L * Math.Max(15, Def.Waves.EveryS);
                EventNpc c = _captiveWalk.Keys.ElementAt(Util.Random(_captiveWalk.Count - 1));
                int n = WaveSize(Def.Waves.Count, PeopleHere, Spawned.Count(x => x.IsAlive && x.IsEnemy && !x.Swarmling));
                for (int i = 0; i < n; i++)
                    SpawnHostile(Pick(Def.Waves.Mobs), AroundAt(c, 900), c);
            }
        }

        // ---------------------------------------------------------------- beacons

        /// <summary>Raiders come on toward the beacons; one left alone with a lit beacon puts it out.</summary>
        void TickBeaconRaiders(double dt)
        {
            foreach (Mark m in _marks.Where(x => x.Done))
            {
                bool foe = Spawned.Any(n => n.IsEnemy && n.IsAlive && n.IsWithinRadius(P(m.At), MarkFoeReach));
                bool ours = Chain.PeopleNear(P(m.At), MarkReach * 2).Any();
                m.Undo = foe && !ours ? m.Undo + dt : Math.Max(0, m.Undo - dt);
                if (m.Undo >= 8)
                {
                    m.Undo = 0;
                    m.Done = false;
                    ShowMark(m);
                    Announce($"They have put out the {m.Name}!", false);
                }
            }
            if (Def.Waves != null && _now >= _nextWave)
            {
                _nextWave = _now + 1000L * Math.Max(15, Def.Waves.EveryS);
                var targets = _marks.Where(x => x.Shown).ToList();
                if (targets.Count == 0)
                    return;
                Mark t = targets.OrderByDescending(x => x.Done).ThenBy(_ => Util.Random(100)).First();
                Vector3 from = Def.Waves.From.Count > 0 ? Chain.ToWorld(Def.Waves.From[Util.Random(Def.Waves.From.Count - 1)]) : Chain.Around(t.At, 1600);
                int n = WaveSize(Def.Waves.Count, PeopleHere, Spawned.Count(x => x.IsAlive && x.IsEnemy && !x.Swarmling));
                for (int i = 0; i < n; i++)
                {
                    EventNpc r = SpawnHostile(Pick(Def.Waves.Mobs), Chain.Around(from, 300), Chain.PeopleNear(P(t.At), 1600).FirstOrDefault());
                    if (r?.Brain is EventMobBrain rb && rb.Goal == null)
                        rb.Post = P(t.At);
                }
            }
        }

        /// <summary>Keepers stay at their marks; nothing to add for the rest (a hook for the per-type pressure).</summary>
        void PressMarks() { }

        // ---------------------------------------------------------------- disrupt

        void TickDisrupt()
        {
            int up = 0;
            foreach (Mark m in _marks)
            {
                if (m.Caster == null || !m.Caster.IsAlive)
                {
                    if (!m.Done)
                    {
                        m.Done = true;
                        Announce($"{m.Name} is down! ({_marks.Count(x => x.Done)} of {_marks.Count})", false);
                    }
                    continue;
                }
                up++;
                // hitting a caster slows the rite (the attack-interrupt every caster knows): no progress while in a fight
                double pct = (_now - m.CastFrom) / (1000.0 * Math.Max(20, Def.CastS));
                if (m.Caster.InCombat)
                    m.CastFrom += Math.Min(1000, _now - _lastMarkTick + 500) / 2;
                int said = pct >= 0.9 ? 3 : pct >= 0.75 ? 2 : pct >= 0.5 ? 1 : 0;
                if (said > m.CastSaid)
                {
                    m.CastSaid = said;
                    Announce($"{m.Name}'s rite is {(said == 1 ? "half" : said == 2 ? "three quarters" : "nearly")} done!", false);
                }
                if (pct >= 1.0)
                {
                    Announce($"{m.Name} completes the rite!", false);
                    Outcome = StageOutcome.Fail;
                    return;
                }
            }
            _lastMarkTick = _now;
            if (up == 0)
                Outcome = StageOutcome.Success;
        }

        // ---------------------------------------------------------------- the twists

        /// <summary>A cull's fallen drop something now and then (Drops).</summary>
        void MaybeDrop(EventNpc npc)
        {
            if (Def.Drops?.Node == null || npc.Role != EventRole.Hostile || !Util.Chance(Def.Drops.Chance))
                return;
            MobDef d = Def.Drops.Node;
            var node = Chain.Make(d.Template, d.Name, 1, d.Model, d.Size, null, d.Guild ?? "", new Vector3(npc.X, npc.Y, npc.Z), EventRole.Node, this);
            if (node == null)
                return;
            node.Flags |= GameNPC.eFlags.PEACE;
            Spawned.Add(node);
        }

        /// <summary>A drop picked up (EventNpc.Interact for a node - or a bot standing on it).</summary>
        bool PickDrop(EventNpc node, GameLiving by)
        {
            if (Def.Drops == null || node.Role != EventRole.Node || !node.IsAlive)
                return false;
            _dropsPicked++;
            _credit[by] = (_credit.TryGetValue(by, out double c) ? c : 0) + 150;
            if (by is GamePlayer p)
                p.Out.SendMessage((Def.Drops.Picked ?? "You pick up {name}. ({n}/{need})").Replace("{name}", node.Name)
                    .Replace("{n}", _dropsPicked.ToString()).Replace("{need}", Math.Max(1, Def.Need).ToString()), eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            Spawned.Remove(node);
            node.RemoveFromWorld();
            return true;
        }

        /// <summary>A player used a node: a cull's drop (true), or not one (false: a gather stage's node).</summary>
        public bool OnDropUsed(EventNpc node, GamePlayer p) => Def.Drops != null && p != null && p.IsWithinRadius(node, 300) && PickDrop(node, p);

        /// <summary>Bots pick up the drops they stand on (players use them).</summary>
        void BotsPickDrops()
        {
            if (Def.Drops == null)
                return;
            foreach (EventNpc node in Spawned.Where(n => n.Role == EventRole.Node && n.IsAlive).ToList())
                if (Chain.PeopleNear(new Point3D(node.X, node.Y, node.Z), 200).FirstOrDefault(l => l is GameBot) is GameLiving b)
                    PickDrop(node, b);
        }

        bool DropsWanted => Def.Drops != null && _dropsPicked < Math.Max(1, Def.Need);

        bool _fled;

        /// <summary>A boss that breaks and runs (FleeAt): it goes to FleeTo, and the fight follows it there.</summary>
        void MaybeFlee()
        {
            if (_fled || Def.FleeAt <= 0 || Boss == null || !Boss.IsAlive || Boss.HealthPercent > Def.FleeAt || Def.FleeTo == null)
                return;
            _fled = true;
            Vector3 to = Chain.ToWorld(Def.FleeTo);
            Announce(Def.FleeSays ?? $"{Boss.Name} breaks away and runs!", false);
            (Boss.Brain as StandardMobBrain)?.ClearAggroList();
            Boss.StopAttack();
            if (Boss.Brain is EventMobBrain bb)
                bb.Post = P(to);
            Boss.PathTo(P(to), (short) Math.Max(200, (int) Boss.MaxSpeedBase));
            Center = to;                                  // the stage's ground goes with it (the tracker, the bots)
            if (Def.Adds != null)
                for (int i = 0; i < Math.Max(1, Def.Adds.Count); i++)
                    SpawnHostile(Pick(Def.Adds.Mobs), Chain.Around(to, 400), null);
        }

        // ---------------------------------------------------------------- for the bots, the tracker

        public bool IsCarrying(GameLiving l) => l != null && _carriers.ContainsKey(l);

        /// <summary>Where a bot should be for this stage when it has nobody to fight (null: the stage's centre).</summary>
        public Vector3? BotGoal(GameBot bot)
        {
            if (bot == null)
                return null;
            if (_carriers.ContainsKey(bot) && SafeAt is Vector3 safe)
                return safe;
            if (Def.Drops != null && DropsWanted)
            {
                EventNpc node = Spawned.Where(n => n.Role == EventRole.Node && n.IsAlive).OrderBy(n => n.GetDistanceTo(bot)).FirstOrDefault();
                if (node != null)
                    return new Vector3(node.X, node.Y, node.Z);
            }
            if (Def.Type == "lead" && _followers.Count > 0)
                return Centroid();                       // (with the freed on the road home)
            if (KeysRescue)
            {
                var me0 = new Vector3(bot.X, bot.Y, bot.Z);
                if (_keys.ContainsKey(bot))             // a key: to the nearest shut cage
                    return _marks.Where(m => !m.Done).OrderBy(m => Vector3.DistanceSquared(m.At, me0)).Select(m => (Vector3?) m.At).FirstOrDefault();
                EventNpc kb = _keybearers.Where(k => k.IsAlive).OrderBy(k => k.GetDistanceTo(bot)).FirstOrDefault();
                if (kb != null)                          // none: after a keybearer
                    return new Vector3(kb.X, kb.Y, kb.Z);
            }
            if (!IsMarkType(Def.Type))
                return null;
            if (Def.Type == "disrupt")
                return _marks.Where(m => m.Caster is { IsAlive: true }).OrderBy(m => Vector3.DistanceSquared(m.At, new Vector3(bot.X, bot.Y, bot.Z)))
                    .Select(m => (Vector3?) m.At).FirstOrDefault();
            if (Def.Type == "rescue" && _captiveWalk.Count > 0 && Util.Chance(50))
                return _captiveWalk.Keys.Select(c => (Vector3?) new Vector3(c.X, c.Y, c.Z)).FirstOrDefault();
            if (Def.Type == "carry" && _carriers.Count > 0 && Util.Chance(40))
            {
                GameLiving c = _carriers.Keys.First();
                return new Vector3(c.X, c.Y, c.Z);           // some guard the carrier home
            }
            // the nearest mark still to do - spread out: a mark another bot works already is taken
            var me = new Vector3(bot.X, bot.Y, bot.Z);
            return _marks.Where(m => m.Shown && !m.Done && (m.Worker == null || m.Worker == bot))
                .OrderBy(m => Vector3.DistanceSquared(m.At, me)).Select(m => (Vector3?) m.At).FirstOrDefault()
                ?? _marks.Where(m => m.Shown && !m.Done).Select(m => (Vector3?) m.At).FirstOrDefault();
        }

        double MarksProgress => Def.Type switch
        {
            "rescue" when Def.Keys && Def.HandOn => _marks.Count == 0 ? 0 : _marks.Count(m => m.Done) / (double) _marks.Count,
            "rescue" => Math.Min(1.0, _saved / (double) Math.Max(1, NeedOf(_marks.Count))),
            "carry" => Math.Min(1.0, _delivered / (double) Math.Max(1, NeedOf(_marks.Count))),
            "disrupt" or "track" => _marks.Count == 0 ? 0 : _marks.Count(m => m.Done) / (double) _marks.Count,
            _ => Math.Min(1.0, _marks.Count(m => m.Done) / (double) Math.Max(1, NeedOf(_marks.Count)))
        };

        string MarksLine => Def.Type switch
        {
            "rescue" when Def.Keys => $"{_marks.Count(m => m.Done)} / {_marks.Count} cages unlocked" + (_lost > 0 ? $" - {_lost} lost" : "") +
                (_keys.Count > 0 ? $" - key: {string.Join(", ", _keys.Keys.Select(k => k.Name))}" : ""),
            "rescue" => $"{_saved} / {NeedOf(_marks.Count)} brought to safety" + (_lost > 0 ? $" - {_lost} lost" : "") +
                $" - {_marks.Count(m => !m.Done)} still caged",
            "beacons" => $"{_marks.Count(m => m.Done)} / {NeedOf(_marks.Count)} beacons lit",
            "carry" => $"{_delivered} / {NeedOf(_marks.Count)} brought home" + (_carriers.Count > 0 ? $" - {string.Join(", ", _carriers.Keys.Select(c => c.Name))} carrying" : ""),
            "track" => _marks.All(m => m.Done) ? (Boss != null ? $"{Boss.Name}: {Boss.HealthPercent}% health" : "") : $"Trail: {_marks.Count(m => m.Done)} / {_marks.Count}",
            "disrupt" => $"{_marks.Count(m => m.Done)} / {_marks.Count} casters stopped",
            "burn" => $"{_marks.Count(m => m.Done)} / {NeedOf(_marks.Count)} burned",
            _ => ""
        };

        /// <summary>The mark spots, for the client's markers and the fight sim (where, done).</summary>
        public List<(Vector3 At, bool Done)> MarkSpots => _marks.Where(m => m.Shown).Select(m => (m.At, m.Done)).ToList();

        static string Pick(string[] a) => a[Util.Random(a.Length - 1)];
    }
}
