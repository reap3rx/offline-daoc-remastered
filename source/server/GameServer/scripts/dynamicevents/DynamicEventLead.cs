using System;
using System.Collections.Generic;
using System.Linq;
using System.Numerics;
using DOL.AI.Brain;
using DOL.GS.PacketHandler;

namespace DOL.GS.DynamicEvents
{
    /// <summary>
    /// The events quality pass, round 2 (claude 2026-12-19 - the owner's Camelot Hills playtest: "If you have the cargo/flag
    /// (or a bot does) you should get a glow or flag UI icon ... there was no UI indication on where to take the cargo ...
    /// I didn't see any friendly NPCs in cages, I couldn't interact with the cages ... the treasure needs to make sure it
    /// spawns where the event ends"). What a stage tells the player and how its people go on from stage to stage:
    ///   keys     a rescue's captives stand caged from the start; keybearers carry the keys (one a cage); a key goes to
    ///            whoever takes it off its bearer and is lost if they leave, die or go - its bearer comes back for it
    ///   lead     the freed walk home with you: on while one of you is near, down in a cower while a fight is near them,
    ///            the takers coming after them at fair intervals; done when they are in at Safe
    ///   props    things that stand while a stage runs (an occupation's roadblocks)
    ///   hand on  the one kept alive, or the freed, go on into the next stage (the sawyer into the toll-keeper's attack)
    ///   carriers "#EVCARRY|oid:kind,..." - who carries a thing off (carry), who holds a key (key), who bears one (keyring)
    ///   goal     where a stage wants you to go (Safe, the next mark, the next broken thing) - the tracker's marker
    /// </summary>
    public partial class StageRuntime
    {
        // ---------------------------------------------------------------- props

        readonly List<GameStaticItem> _props = new();

        void PlaceProps()
        {
            foreach (MarkDef md in Def.Props)
            {
                if (md?.At == null || md.At.Length < 2 || md.Model == 0)
                    continue;
                Vector3 at = Chain.ToWorld(md.At);
                var it = new GameStaticItem
                {
                    Model = md.Model, Name = md.Name ?? "barricade", X = (int) at.X, Y = (int) at.Y, Z = (int) at.Z,
                    Heading = (ushort) (md.At.Length >= 4 ? (int) md.At[3] % 4096 : Util.Random(4095)), CurrentRegion = Chain.Region
                };
                if (it.AddToWorld())
                    _props.Add(it);
            }
        }

        /// <summary>Taken away - on a win, a breather later, so the next stage's own (the same roadblocks, to be sawn up)
        /// stand in their place without a gap.</summary>
        void ClearProps(bool won)
        {
            foreach (GameStaticItem it in _props)
                if (it.ObjectState == GameObject.eObjectState.Active)
                {
                    if (won)
                        Chain.Lingering.Add((it, _now + 1000L * (ChainRuntime.RestCapS + 3)));
                    else
                        it.RemoveFromWorld();
                }
            _props.Clear();
        }

        // ---------------------------------------------------------------- handing people on to the next stage

        /// <summary>Those the stage keeps on into the next (a won stage with HandOn): the one kept alive, the freed.</summary>
        List<EventNpc> HandedOn()
        {
            if (!Def.HandOn)
                return new List<EventNpc>();
            var list = new List<EventNpc>();
            if (Protect != null && Protect.IsAlive && Protect.Role == EventRole.Protect)
                list.Add(Protect);
            foreach (EventNpc f in _freed.Concat(_followers))
                if (f != null && f.IsAlive && f.ObjectState == GameObject.eObjectState.Active && !list.Contains(f))
                    list.Add(f);
            return list;
        }

        /// <summary>The people the stage before handed on, now this stage's.</summary>
        List<EventNpc> TakeHanded()
        {
            var list = Chain.Handed.Where(n => n != null && n.IsAlive && n.ObjectState == GameObject.eObjectState.Active).ToList();
            Chain.Handed.Clear();
            foreach (EventNpc n in list)
            {
                n.Stage = this;
                if (!Spawned.Contains(n))
                    Spawned.Add(n);
            }
            return list;
        }

        // ---------------------------------------------------------------- rescue with keys

        readonly Dictionary<GameLiving, long> _keys = new();          // who holds a cage key (since)
        readonly HashSet<EventNpc> _keybearers = new();
        readonly List<EventNpc> _freed = new();                       // out of their cages, waiting for the road home
        readonly Dictionary<Mark, EventNpc> _caged = new();
        long _nextKeeper, _nextKeyHint, _nextPlea;
        int _keepersOwed;

        bool KeysRescue => Def.Type == "rescue" && Def.Keys;

        void StartKeys()
        {
            foreach (Mark m in _marks)
            {
                MarkDef md = m.Index < Def.Marks.Count ? Def.Marks[m.Index] : null;
                EventNpc c = SpawnNpc(Def.Captive, EventRole.Protect, m.At);
                if (c != null)
                {
                    if (!string.IsNullOrEmpty(md?.Who))
                        c.Name = md.Who;
                    c.Flags |= GameNPC.eFlags.PEACE;           // behind bars: nobody's to hurt, nobody's to help
                    c.Untouchable = true;
                    if (c.Brain is EventAllyBrain ab)
                        ab.Steered = true;
                    _caged[m] = c;
                }
                SpawnKeeper(Chain.Around(m.At, 450));
            }
            _nextPlea = _now + 6000;
        }

        void SpawnKeeper(Vector3 at)
        {
            MobDef k = Def.Keeper ?? (Def.Mobs.Count > 0 ? Def.Mobs[0] : null);
            EventNpc n = SpawnHostile(k, at, null);
            if (n == null)
                return;
            _keybearers.Add(n);
            if (n.Brain is EventMobBrain b)
                b.Post = new Point3D((int) at.X, (int) at.Y, (int) at.Z);
        }

        /// <summary>A keybearer is down: its key to whoever took it off them (or the nearest of you there).</summary>
        void KeeperDied(EventNpc npc, GameObject killer)
        {
            if (!_keybearers.Remove(npc))
                return;
            GameLiving who = Credit(killer);
            if (who is not (GamePlayer or GameBot) || !who.IsAlive)
                who = Chain.PeopleNear(new Point3D(npc.X, npc.Y, npc.Z), 1500).Where(l => !_keys.ContainsKey(l))
                    .OrderBy(l => l.GetDistanceTo(npc)).FirstOrDefault();
            if (who == null || _keys.ContainsKey(who))
            {
                _keepersOwed++;                               // (nobody to take it: its bearer's like comes back with it)
                _nextKeeper = _now + 6000;
                return;
            }
            _keys[who] = _now;
            if (who is GamePlayer p)
                p.Out.SendMessage($"You take a cage key from {npc.Name}. Open one of the cages with it - stand at the cage!",
                    eChatType.CT_ScreenCenter, eChatLoc.CL_SystemWindow);
            Announce($"{who.Name} has a cage key!", false);
        }

        void TickKeys()
        {
            int cages = _marks.Count(m => !m.Done);
            foreach ((GameLiving h, long _) in _keys.ToList())
            {
                bool gone = h == null || !h.IsAlive || h.ObjectState != GameObject.eObjectState.Active || h.CurrentRegion != Chain.Region
                    || !h.IsWithinRadius(CenterPoint, (int) (RadiusUnits * 1.8));
                if (!gone)
                    continue;
                _keys.Remove(h);
                if (h is GamePlayer gp && gp.ObjectState == GameObject.eObjectState.Active)
                    gp.Out.SendMessage("You have lost the cage key.", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
                Announce($"A cage key is lost! Another of the {(Def.Keeper?.Name ?? "keybearers")}s comes for it.", false);
                _keepersOwed++;
                _nextKeeper = Math.Min(_nextKeeper == 0 ? long.MaxValue : _nextKeeper, _now + 5000);
            }
            // never fewer keys about than shut cages: a bearer comes back for each one lost
            int keysAbout = _keys.Count + _keybearers.Count(k => k.IsAlive && k.ObjectState == GameObject.eObjectState.Active);
            if (keysAbout + _keepersOwed < cages)
                _keepersOwed = cages - keysAbout;
            if (_keepersOwed > 0 && _now >= _nextKeeper)
            {
                _keepersOwed--;
                _nextKeeper = _now + 4000;
                Mark m = _marks.Where(x => !x.Done).OrderBy(_ => Util.Random(100)).FirstOrDefault();
                SpawnKeeper(Chain.Around(m?.At ?? Center, 600));
            }
            if (_now >= _nextPlea && _caged.Count > 0)
            {
                _nextPlea = _now + 20_000 + Util.Random(15_000);
                EventNpc c = _caged.Values.Where(x => x.IsAlive).OrderBy(_ => Util.Random(100)).FirstOrDefault();
                if (c != null && Chain.PeopleNear(new Point3D(c.X, c.Y, c.Z), 1600).Any())
                    NpcSpeech.Say(c, Pick(new[] { "Over here! The jailer has the key - get it off him!", "Please, get us out of here!",
                        "One of them has the key to this cage!", "They mean to sell us back to our own families!" }));
            }
        }

        /// <summary>One holding a key at the cage, nobody's enemy at it (or a word to one there without one).</summary>
        GameLiving KeyWorkerAt(Mark m)
        {
            if (Spawned.Any(n => n.IsEnemy && n.IsAlive && n.IsWithinRadius(P(m.At), MarkFoeReach)))
                return null;
            var here = Chain.PeopleNear(P(m.At), MarkReach).ToList();
            GameLiving w = here.FirstOrDefault(l => _keys.ContainsKey(l));
            if (w == null && _now >= _nextKeyHint)
                foreach (GamePlayer p in here.OfType<GamePlayer>())
                {
                    _nextKeyHint = _now + 8000;
                    p.Out.SendMessage($"The {m.Name} is locked. Take a key off one of the {(Def.Keeper?.Name ?? "keybearers")}s.",
                        eChatType.CT_Important, eChatLoc.CL_SystemWindow);
                }
            return w;
        }

        /// <summary>A key turned in a cage: the captive steps out (and waits for the road home, or makes for Safe).</summary>
        void OpenWithKey(Mark m, GameLiving by)
        {
            _keys.Remove(by);
            m.Done = true;
            ShowMark(m);
            Announce($"{by.Name} unlocks the {m.Name}! ({_marks.Count(x => x.Done)} of {_marks.Count})", false);
            if (!_caged.Remove(m, out EventNpc c) || c == null || !c.IsAlive)
                return;
            c.Flags &= ~GameNPC.eFlags.PEACE;
            c.Untouchable = false;
            Vector3 step = Chain.Around(m.At, 160);
            c.PathTo(P(step), (short) Math.Max(110, (int) (c.MaxSpeedBase * 0.6)));
            if (Def.HandOn)
            {
                _freed.Add(c);
                NpcSpeech.Say(c, Pick(new[] { "Free! I'll wait for the others - don't leave without us!", "Bless you! Get the others out, I'll stay close.",
                    "Thank the gods. Quickly - the others!" }));
            }
            else
            {
                _captiveWalk[c] = 0;
                NpcSpeech.Say(c, Pick(new[] { "Free! Get me out of here!", "Bless you - which way?", "Quickly, before they come back!" }));
            }
        }

        /// <summary>Every cage opened (or too many lost to win): done - the freed go on to the road home.</summary>
        bool KeysOutcome()
        {
            int dead = _freed.RemoveAll(f => f == null || !f.IsAlive);
            if (dead > 0)
            {
                _lost += dead;
                Announce($"A freed captive has fallen! ({_lost} lost)", false);
            }
            int need = NeedOf(_marks.Count);
            if (_marks.Count - _lost < need) { Outcome = StageOutcome.Fail; return true; }
            if (_caged.Count > 0 || _marks.Any(m => !m.Done))
                return false;
            Outcome = Def.HandOn ? (_freed.Count >= need ? StageOutcome.Success : StageOutcome.Fail)
                : StageOutcome.None;                         // (no road home of its own: the old rescue counts them in at Safe)
            return Outcome != StageOutcome.None;
        }

        // ---------------------------------------------------------------- lead: the freed walk home with you

        readonly List<EventNpc> _followers = new();
        readonly Dictionary<EventNpc, int> _leg = new();               // the next point of the road for each
        readonly Dictionary<EventNpc, long> _cowerUntil = new();
        long _nextLeadPath, _nextWait, _leadStartDist;
        int _leadWaves;
        List<Vector3> _road;

        void StartLead()
        {
            _followers.AddRange(TakeHanded());
            if (_followers.Count == 0 && Def.Captive != null)
                for (int i = 0; i < Math.Max(1, Def.Need); i++)
                {
                    EventNpc c = SpawnNpc(Def.Captive, EventRole.Protect, Chain.Around(Center, 300));
                    if (c != null)
                        _followers.Add(c);
                }
            _road = Def.Path.Where(p => p != null && p.Length >= 2).Select(p => Chain.ToWorld(p)).ToList();
            if (SafeAt is Vector3 safe)
                _road.Add(safe);
            foreach (EventNpc f in _followers)
            {
                f.Role = EventRole.Protect;
                f.Flags &= ~GameNPC.eFlags.PEACE;
                f.Untouchable = false;
                if (f.Brain is EventAllyBrain ab)
                    ab.Steered = true;
                if (f.MaxSpeedBase < 150)
                    f.MaxSpeedBase = 180;
                _leg[f] = NearestLeg(f);
            }
            if (_followers.Count > 0 && SafeAt is Vector3 s0)
                _leadStartDist = (long) Vector3.Distance(Centroid(), s0);
            _nextWave = _now + 1000L * Math.Max(20, Def.Waves?.EveryS ?? 45);
            if (_followers.FirstOrDefault() is EventNpc first)
                NpcSpeech.Say(first, Pick(new[] { "Lead on - we'll keep close behind you.", "Which way? We're with you.", "Stay near us, please. We'll follow." }));
        }

        int NearestLeg(EventNpc f)
        {
            if (_road == null || _road.Count == 0)
                return 0;
            var at = new Vector3(f.X, f.Y, f.Z);
            int best = 0;
            double bd = double.MaxValue;
            for (int i = 0; i < _road.Count; i++)
            {
                double d = Vector3.DistanceSquared(at, _road[i]);
                if (d < bd) { bd = d; best = i; }
            }
            // the nearest point already behind them on the way: on to the one after
            if (best + 1 < _road.Count && Vector3.Distance(at, _road[best + 1]) < Vector3.Distance(_road[best], _road[best + 1]))
                best++;
            return best;
        }

        Vector3 Centroid()
        {
            var alive = _followers.Where(f => f.IsAlive).ToList();
            if (alive.Count == 0)
                return Center;
            return new Vector3((float) alive.Average(f => f.X), (float) alive.Average(f => f.Y), (float) alive.Average(f => f.Z));
        }

        void TickLead()
        {
            if (Elapsed >= Def.TimeS) { Outcome = StageOutcome.Fail; return; }
            Vector3? safe = SafeAt;
            foreach (EventNpc f in _followers.ToList())
            {
                if (f == null || !f.IsAlive || f.ObjectState != GameObject.eObjectState.Active)
                {
                    _followers.Remove(f);
                    _lost++;
                    Announce($"{f?.Name ?? "One of them"} has fallen! ({_saved} safe, {_lost} lost)", false);
                    continue;
                }
                if (safe is Vector3 s && f.IsWithinRadius(P(s), SafeReach))
                {
                    _followers.Remove(f);
                    _saved++;
                    _credit.Keys.ToList().ForEach(k => _credit[k] += 150);
                    NpcSpeech.Say(f, Def.Thanks ?? "Safe... thank you. Thank you.");
                    f.StopMoving();
                    Chain.Lingering.Add((f, _now + 30_000));
                    Spawned.Remove(f);
                    f.Stage = null;
                    Announce($"{f.Name} is safe! ({_saved} of {NeedOf(_saved + _lost + _followers.Count)})", false);
                }
            }
            int total = _saved + _lost + _followers.Count;
            if (_followers.Count == 0)
            {
                Outcome = _saved >= NeedOf(total) && _saved > 0 ? StageOutcome.Success : StageOutcome.Fail;
                return;
            }
            if (_saved + _followers.Count < NeedOf(total)) { Outcome = StageOutcome.Fail; return; }
            Center = Centroid();
            bool walkSay = false;
            for (int i = 0; i < _followers.Count; i++)
            {
                EventNpc f = _followers[i];
                // a fight near them: down in a cower until it's over (not walking on into it, or off alone)
                bool danger = f.InCombat || Spawned.Any(n => n.IsEnemy && n.IsAlive && n.IsWithinRadius(f, 900))
                    || Chain.EnemiesNear(f, 900).Any();
                if (danger)
                {
                    if (f.IsMoving)
                        f.StopMoving();
                    if (!_cowerUntil.TryGetValue(f, out long cu) || _now >= cu)
                    {
                        _cowerUntil[f] = _now + 3500;
                        f.Emote(eEmote.Cower);
                    }
                    continue;
                }
                // on only while one of you is with them
                bool company = Chain.PeopleNear(new Point3D(f.X, f.Y, f.Z), Def.FollowM * 40).Any();
                if (!company)
                {
                    if (f.IsMoving)
                        f.StopMoving();
                    walkSay = true;
                    continue;
                }
                if (_road.Count == 0)
                    continue;
                int leg = Math.Min(_leg.TryGetValue(f, out int lg) ? lg : 0, _road.Count - 1);
                if (leg < _road.Count - 1 && f.IsWithinRadius(P(_road[leg]), 320))
                    _leg[f] = ++leg;
                if (!f.IsMoving || _now >= _nextLeadPath)
                {
                    // each their own place round the way, so they walk as a little band rather than in one heap
                    double a = i * 2.39996;
                    Vector3 to = _road[leg] + new Vector3((float) (Math.Cos(a) * 70 * Math.Min(1, i)), (float) (Math.Sin(a) * 70 * Math.Min(1, i)), 0);
                    f.PathTo(P(to), (short) Math.Max(150, (int) (f.MaxSpeedBase * 0.75)));
                }
            }
            if (_now >= _nextLeadPath)
                _nextLeadPath = _now + 4000;
            if (walkSay && _now >= _nextWait)
            {
                _nextWait = _now + 25_000;
                EventNpc f = _followers[Util.Random(_followers.Count - 1)];
                NpcSpeech.Say(f, Pick(new[] { "Don't leave us out here alone!", "Wait for us - we can't go on without you!", "Where did they go? We'll wait here..." }));
            }
            // the takers come after them - one band at a time, the last one beaten first, and not at the very door
            if (Def.Waves != null && _now >= _nextWave)
            {
                bool clear = !Spawned.Any(n => n.IsEnemy && n.IsAlive && !n.Swarmling);
                bool home = safe is Vector3 s2 && Vector3.Distance(Centroid(), s2) < 2000;
                if (clear && !home)
                {
                    _nextWave = _now + 1000L * Math.Max(20, Def.Waves.EveryS);
                    _leadWaves++;
                    EventNpc t = _followers[Util.Random(_followers.Count - 1)];
                    Vector3 from = Def.Waves.From.Count > 0
                        ? Def.Waves.From.Select(p => Chain.ToWorld(p)).OrderBy(p => Vector3.DistanceSquared(p, Centroid())).First()
                        : AroundAt(t, 1300);
                    int n = WaveSize(Def.Waves.Count, PeopleHere, 0);
                    for (int k = 0; k < n; k++)
                        SpawnHostile(Pick(Def.Waves.Mobs), Chain.Around(from, 300), _followers[Util.Random(_followers.Count - 1)]);
                    Announce(Def.RepairWaveSays ?? "They're coming after the freed - keep them off!", false);
                }
                else if (!clear)
                    _nextWave = _now + 5000;                 // (looked at again once the last band is down)
            }
        }

        double LeadProgress
        {
            get
            {
                int total = Math.Max(1, NeedOf(_saved + _lost + _followers.Count));
                double road = SafeAt is Vector3 s && _leadStartDist > 0 && _followers.Count > 0
                    ? Math.Clamp(1.0 - Vector3.Distance(Centroid(), s) / _leadStartDist, 0, 1) : 0;
                return Math.Min(1.0, Math.Max(_saved / (double) total, road * 0.95));
            }
        }

        string LeadLine => $"{_saved} / {NeedOf(_saved + _lost + _followers.Count)} brought to {Def.GoalName ?? "safety"}" +
            (_lost > 0 ? $" - {_lost} lost" : "") + (_followers.Count > 0 ? $" - {_followers.Count} on the way" : "");

        // ---------------------------------------------------------------- who carries what, for the clients

        /// <summary>"oid:kind" for everyone a client should mark: a carrier (carry), a key holder (key), a keybearer (keyring).</summary>
        public List<string> CarrierMarks()
        {
            var list = new List<string>();
            foreach (GameLiving c in _carriers.Keys)
                if (c != null && c.IsAlive)
                    list.Add($"{c.ObjectID}:carry");
            foreach (GameLiving k in _keys.Keys)
                if (k != null && k.IsAlive)
                    list.Add($"{k.ObjectID}:key");
            foreach (EventNpc b in _keybearers)
                if (b.IsAlive && b.ObjectState == GameObject.eObjectState.Active)
                    list.Add($"{b.ObjectID}:keyring");
            return list;
        }

        public bool HoldsKey(GameLiving l) => l != null && _keys.ContainsKey(l);

        /// <summary>Where the stage wants you to go now, and its name (null: nowhere in particular - its circle).</summary>
        public (Vector3 at, string label)? Goal()
        {
            Vector3? safe = SafeAt;
            switch (Def.Type)
            {
                case "carry":
                case "lead":
                    return safe is Vector3 s ? (s, Def.GoalName ?? "safety") : null;
                case "rescue":
                    return !Def.HandOn && safe is Vector3 rs && (_captiveWalk.Count > 0 || !Def.Keys) ? (rs, Def.GoalName ?? "safety") : null;
                case "track":
                    return _marks.FirstOrDefault(m => m.Shown && !m.Done) is Mark tm ? (tm.At, tm.Name) : null;
                case "escort":
                    return Def.Path.Count > 0 ? (Chain.ToWorld(Def.Path[^1]), Def.GoalName ?? "the end of the road") : null;
                case "defend":
                    return _repairs.Count > 0 && _repairAt < _repairs.Count
                        ? (new Vector3(_repairs[_repairAt].X, _repairs[_repairAt].Y, _repairs[_repairAt].Z), _repairs[_repairAt].Name) : null;
            }
            return null;
        }

        /// <summary>Where the reward chest is set out for this stage: where it ended (Safe for a carry or the road home).</summary>
        Vector3 SpoilsSpot()
        {
            if (Def.Type is "carry" or "lead" && SafeAt is Vector3 s)
                return Chain.Around(s, 250);
            if (Def.Type == "rescue" && !Def.HandOn && SafeAt is Vector3 rs)
                return Chain.Around(rs, 250);
            if (Def.Type == "defend" && Protect != null && Protect.IsAlive)
                return Chain.Around(new Vector3(Protect.X, Protect.Y, Protect.Z), 200);
            return Center;
        }

        // ---------------------------------------------------------------- defend: the works' guards, the toll-keeper

        long _bossDue;

        void PostRepairGuards()
        {
            if (Def.RepairGuards <= 0 || Def.Mobs.Count == 0)
                return;
            foreach (GameStaticItem thing in _repairs)
                for (int i = 0; i < Def.RepairGuards; i++)
                {
                    Vector3 at = Chain.Around(new Vector3(thing.X, thing.Y, thing.Z), 380);
                    if (SpawnHostile(Pick(Def.Mobs), at, null)?.Brain is EventMobBrain b)
                        b.Post = P(at);
                }
        }

        /// <summary>The work on one begins: those it belongs to come running to save it.</summary>
        void RepairBegun(GameStaticItem thing)
        {
            if (Def.RepairWave <= 0 || Protect == null)
                return;
            var mobs = Def.Waves?.Mobs.Count > 0 ? Def.Waves.Mobs : Def.Mobs;
            if (mobs.Count == 0)
                return;
            Vector3 from = Def.Waves?.From.Count > 0
                ? Def.Waves.From.Select(p => Chain.ToWorld(p)).OrderBy(p => Vector3.DistanceSquared(p, new Vector3(thing.X, thing.Y, thing.Z))).First()
                : AroundAt(Protect, 1300);
            int n = WaveSize(Def.RepairWave, PeopleHere, Spawned.Count(x => x.IsAlive && x.IsEnemy));
            for (int i = 0; i < n; i++)
                SpawnHostile(Pick(mobs), Chain.Around(from, 300), Protect);
            Announce((Def.RepairWaveSays ?? "They come running to stop the work on the {name}!").Replace("{name}", thing.Name), false);
        }

        /// <summary>Foes still at the broken thing: the worker won't walk into them (clear it first).</summary>
        bool FoesAt(GameStaticItem thing) =>
            Spawned.Any(n => n.IsEnemy && n.IsAlive && n.IsWithinRadius(thing, 650) && n.Brain is EventMobBrain { Post: not null });

        /// <summary>A defend stage with a Boss: it comes for the one kept alive a little way in; beaten, the stage is won.</summary>
        bool TickDefendBoss()
        {
            if (Def.Boss == null)
                return false;
            if (Boss == null)
            {
                if (_now < _bossDue || Protect == null)
                    return false;
                Vector3 from = Def.Waves?.From.Count > 0 ? Chain.ToWorld(Def.Waves.From[Util.Random(Def.Waves.From.Count - 1)]) : AroundAt(Protect, 1400);
                Boss = SpawnNpc(Def.Boss, EventRole.Boss, Chain.Around(from, 200));
                if (Boss?.Brain is EventMobBrain bb)
                    bb.Goal = Protect;
                if (Boss != null)
                    Announce($"{Boss.Name} is coming for {Protect.Name}!", false);
                return false;
            }
            if (!Boss.IsAlive)
            {
                Outcome = StageOutcome.Success;
                return true;
            }
            return false;
        }
    }
}
