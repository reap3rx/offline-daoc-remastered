using System;
using System.Collections.Generic;
using System.Linq;
using System.Numerics;
using DOL.AI.Brain;
using DOL.Database;
using DOL.Events;
using DOL.GS.PacketHandler;

namespace DOL.GS.DynamicEvents
{
    public enum EventRole { Hostile, Protect, Boss, Ally, Giver, Node }

    /// <summary>A monster or NPC of an event: credits damage to its stage, tells it when it dies; a giver talks.</summary>
    public class EventNpc : GameNPC
    {
        public ChainRuntime Chain;
        public StageRuntime Stage;
        public EventRole Role;
        public double HealthMult = 1;
        public double ConHealth = 1;                 // a boss's health within its con, by head count (EventCons)
        public bool ConLocked;                       // its con settled as its fight started
        public bool Swarmling;                       // one of a swarm wave: many, weak (StageRuntime.SpawnSwarm)
        public bool Untouchable;                     // a captive behind bars (a rescue with keys): nobody's blows reach them

        public bool IsEnemy => Role is EventRole.Hostile or EventRole.Boss;
        public override int MaxHealth => (int) Math.Max(1, base.MaxHealth * HealthMult);
        public override bool CanDropLoot => Role == EventRole.Boss;

        public override void Notify(DOLEvent e, object sender, EventArgs args)
        {
            base.Notify(e, sender, args);
            if (e == GameLivingEvent.EnemyHealed && args is EnemyHealedEventArgs h && IsEnemy && Stage != null)
                Stage.OnHealed(h.Enemy, h.HealSource, h.HealAmount);
        }

        public override void TakeDamage(GameObject source, eDamageType damageType, int damageAmount, int criticalAmount)
        {
            if (Untouchable)
                return;
            base.TakeDamage(source, damageType, damageAmount, criticalAmount);
            Stage?.OnDamaged(this, source, damageAmount + criticalAmount);
        }

        /// <summary>Healing an event's people draws its monsters (owner 2026-11-23, Bugs & Fixes: "Event enemies should also
        /// start to gain aggression to anyone who heals the event NPCs"): the chain's monsters near the one healed take
        /// the healer on, by what was healed - the way a monster turns on whoever heals the one it's fighting.</summary>
        public override int ChangeHealth(GameObject changeSource, eHealthChangeType healthChangeType, int changeAmount)
        {
            int done = base.ChangeHealth(changeSource, healthChangeType, changeAmount);
            if (done > 0 && Chain != null && !IsEnemy && changeSource is GameLiving healer && healer != this && healer.IsAlive)
                foreach (EventNpc foe in Chain.EnemiesNear(this, 1600))
                    if (foe.Brain is StandardMobBrain b)
                        b.AddToAggroList(healer, Math.Max(1, done / 2));
            return done;
        }

        /// <summary>The worst-hurt of an event's own people near <paramref name="who"/> (the one being kept alive, a giver,
        /// their guards), under <paramref name="belowPct"/> - for a healer bot (BotBrain).</summary>
        public static GameLiving WoundedNear(GameLiving who, int radius, int belowPct)
        {
            if (who?.CurrentRegion == null)
                return null;
            EventNpc best = null;
            foreach (GameNPC n in who.GetNPCsInRadius((ushort) Math.Min(65000, radius)))
                if (n is EventNpc e && !e.IsEnemy && e.Role != EventRole.Node && e.IsAlive && e.Realm == who.Realm &&
                    e.ObjectState == eObjectState.Active && e.HealthPercent < belowPct && (best == null || e.HealthPercent < best.HealthPercent))
                    best = e;
            return best;
        }

        public override void ProcessDeath(GameObject killer)
        {
            Stage?.OnDied(this, killer);
            base.ProcessDeath(killer);
        }

        public override bool Interact(GamePlayer player)
        {
            if (Role == EventRole.Node && Stage != null)
            {
                if (!base.Interact(player))
                    return false;
                if (!Stage.OnDropUsed(this, player))
                    Stage.OnGathered(this, player);
                return true;
            }
            if (Role != EventRole.Giver || Chain == null)
                return base.Interact(player);
            if (!base.Interact(player))
                return false;
            Chain.Greet(player);
            return true;
        }

        public override bool WhisperReceive(GameLiving source, string text)
        {
            if (Role != EventRole.Giver || Chain == null || source is not GamePlayer player)
                return base.WhisperReceive(source, text);
            if (!base.WhisperReceive(source, text))
                return false;
            if (string.Equals(text?.Trim(), Chain.Def.Giver.Accept, StringComparison.OrdinalIgnoreCase))
                Chain.Accept(player);
            return true;
        }
    }

    /// <summary>An event monster's mind: an ordinary monster's, except that it has somewhere to be. Sent after someone
    /// (the NPC a defend stage protects, the giver on the road, the players at a boss) it runs there and attacks; it never
    /// walks back to where it appeared (its spawn point follows it - an event monster has no home to return to).</summary>
    public class EventMobBrain : StandardMobBrain
    {
        public GameLiving Goal;
        public Point3D Post;                         // an occupation's garrison: they go back to their post after a fight
        public GameLiving Escort;                    // an intercept's convoy guards: they keep with its leader

        public override void Think()
        {
            if (Body == null || !Body.IsAlive)
            {
                base.Think();
                return;
            }
            Body.SpawnPoint = Post ?? new Point3D(Body.X, Body.Y, Body.Z);
            if (Goal != null && (!Goal.IsAlive || Goal.ObjectState != GameObject.eObjectState.Active || Goal.CurrentRegion != Body.CurrentRegion))
                Goal = null;
            if (Escort != null && (!Escort.IsAlive || Escort.ObjectState != GameObject.eObjectState.Active))
                Escort = null;
            if (Goal == null && Escort != null && !HasAggro && !Body.IsWithinRadius(Escort, 260) && !Body.IsMoving)
                Body.PathTo(EventFollowSlots.Of(Body, Escort), (short) Math.Max(Body.MaxSpeed, Escort.MaxSpeed));
            if (Goal != null && !HasAggro)
            {
                if (Body.IsWithinRadius(Goal, 500))
                {
                    AddToAggroList(Goal, GoalAggro);
                    FSM.SetCurrentState(eFSMStateType.AGGRO);
                }
                else if (!Body.IsMoving)
                    Body.PathTo(new Vector3(Goal.X, Goal.Y, Goal.Z), Body.MaxSpeed);
            }
            base.Think();
        }

        /// <summary>The aggro a monster starts with on the one it was sent after: a light mark, so whoever hits it next is
        /// the bigger threat (owner 2026-12-03: "the mobs stay locked in on the NPC you're supposed to defend and you can't
        /// pull aggro off of them").</summary>
        public const int GoalAggro = 1;

        /// <summary>A defender's blow on a monster that is on the one they protect takes it off them, there and then: the
        /// blow counts as at least the one they protect's threat and a little more (owner 2026-12-03: "I will hit a mob
        /// many times and they will never turn their attention to me").</summary>
        public override void OnAttackedByEnemy(AttackData ad)
        {
            base.OnAttackedByEnemy(ad);
            if (Goal == null || ad?.Attacker is not GameLiving a || a == Goal || !a.IsAlive || !Body.IsAlive || !ad.GeneratesAggro)
                return;
            long onGoal = GetBaseAggroAmount(Goal), onThem = GetBaseAggroAmount(a);
            if (onThem <= onGoal)
                AddToAggroList(a, onGoal - onThem + 25);
        }
    }

    /// <summary>A giver's and their guards' mind: fight the chain's monsters that come near, otherwise keep up with
    /// whoever they follow; a giver whose chain has ended walks back to their post.</summary>
    public class EventAllyBrain : StandardMobBrain
    {
        public GameLiving Follow;
        public Point3D Home;
        public bool Steered;                         // a stage is walking them: no following, no going home

        public override void Think()
        {
            if (Body is not EventNpc me || !me.IsAlive)
            {
                base.Think();
                return;
            }
            Body.SpawnPoint = new Point3D(Body.X, Body.Y, Body.Z);
            if (me.Role == EventRole.Protect)
            {
                // the one a defend stage protects doesn't join the fight (owner 2026-12-03: her blows held every monster
                // on her): she gets on with what she came to do, and her defenders hold them off her
                if (HasAggro)
                {
                    ClearAggroList();
                    Body.StopAttack();
                }
                base.Think();
                return;
            }
            if (!HasAggro && me.Chain != null)
            {
                // the chain's monsters near them, or near the one they follow (a guard runs to the giver's aid)
                GameLiving foe = me.Chain.EnemiesNear(me, 1600).OrderBy(n => n.GetDistanceTo(me)).FirstOrDefault()
                    ?? (Follow != null && Follow.IsAlive ? me.Chain.EnemiesNear(Follow, 1200).OrderBy(n => n.GetDistanceTo(Follow)).FirstOrDefault() : null)
                    ?? HelpFoe(me);
                if (foe != null)
                {
                    AddToAggroList(foe, 100);
                    FSM.SetCurrentState(eFSMStateType.AGGRO);
                }
                else if (!Steered && Follow != null && Follow.IsAlive && !Body.IsWithinRadius(Follow, 260))
                {
                    if (!Body.IsMoving)
                        Body.PathTo(EventFollowSlots.Of(Body, Follow), Body.MaxSpeed);
                }
                else if (!Steered && Follow == null && Home != null)
                {
                    if (Body.IsWithinRadius(Home, 60))
                    {
                        Home = null;
                        Body.TurnTo(me.Chain.GiverHeading);
                    }
                    else if (!Body.IsMoving)
                        Body.PathTo(new Vector3(Home.X, Home.Y, Home.Z), (short) Math.Max(100, Body.MaxSpeed / 2));
                }
            }
            base.Think();
        }

        /// <summary>(owner 2026-11-23, Bugs & Fixes: "Event NPCs should help you if you end up in a fight with non
        /// event-related NPCs if they're close by") - a monster fighting one of the people near them (a player or a bot
        /// in combat with it targeted): they go to help.</summary>
        /// <summary>The one a defend stage protects takes the blows and doesn't answer them (see Think).</summary>
        public override void OnAttackedByEnemy(AttackData ad)
        {
            if (Body is EventNpc { Role: EventRole.Protect })
                return;
            base.OnAttackedByEnemy(ad);
        }

        static GameLiving HelpFoe(EventNpc me)
        {
            static bool Foe(GameObject o, EventNpc me) => o is GameNPC t && t.IsAlive && t.Realm == eRealm.None && t is not GameBot &&
                (t.Flags & GameNPC.eFlags.PEACE) == 0 && t.ObjectState == GameObject.eObjectState.Active && t.InCombat &&
                (t is not EventNpc e || e.IsEnemy) && me.IsWithinRadius(t, 1600);
            foreach (GameLiving p in me.Chain.PeopleNear(new Point3D(me.X, me.Y, me.Z), 1400).OrderBy(p => p.GetDistanceTo(me)))
                if (p.InCombat && Foe(p.TargetObject, me))
                    return (GameLiving) p.TargetObject;
            return null;
        }
    }

    /// <summary>Where a follower stands round the one it follows (owner 2026-11-16: event NPCs "tend to crowd on the same
    /// exact spot that the lead NPC is ... so everyone is stacked on each other. If they could have some sort of formation
    /// it would look better and more natural"): its own place on a loose ring behind the leader - the angle from its
    /// object id, 120 to 200 units out - so a giver's guards walk as an escort, not in a heap.</summary>
    public static class EventFollowSlots
    {
        public static Vector3 Of(GameObject follower, GameObject leader)
        {
            double heading = leader.Heading * Math.PI * 2 / 4096.0;
            double spread = ((follower.ObjectID * 2.399963) % (Math.PI * 1.4)) - Math.PI * 0.7;   // within 126 degrees of behind
            double a = heading + Math.PI + spread;
            double r = 120 + follower.ObjectID % 5 * 20;
            var want = new Vector3(leader.X - (float)(Math.Sin(a) * r), leader.Y + (float)(Math.Cos(a) * r), leader.Z);
            if (leader.CurrentZone == null)
                return want;
            return PathfindingProvider.Instance.GetMoveAlongSurface(leader.CurrentZone, new(leader.X, leader.Y, leader.Z), want,
                PathfindingProvider.Instance.DefaultFilters) ?? new Vector3(leader.X, leader.Y, leader.Z);
        }
    }

    /// <summary>One chain of a zone. A timed chain: quiet until its time, then a disturbance (shown on the map) that
    /// wakes when a player or a bot comes near; a giver's chain: started by talking to its giver. Then its stages in
    /// turn, a rest between them.</summary>
    public class ChainRuntime
    {
        public readonly ChainDef Def;
        public readonly Region Region;
        public readonly Zone Zone;
        public StageRuntime Stage;
        public long NextStart;
        public bool Dormant;
        public string PendingId;                     // the next stage, after the rest
        public long PendingAt;
        public const int RestCapS = 15;                  // the breather between stages, at most
        public string LastOutcome = "";              // shown on the map a little while after it ends
        public readonly System.Collections.Concurrent.ConcurrentDictionary<GamePlayer, long> NearAt = new();   // a player last at a stage of it
        public long LastOutcomeUntil;
        public EventNpc Giver;
        public readonly List<EventNpc> Guards = new();
        public readonly List<EventNpc> Handed = new();
        public readonly HashSet<GameLiving> Contributors = new();   // did something in an earlier stage of this run     // a won stage's people going on into the next (StageDef.HandOn)
        public long GiverReadyAt;
        public ushort GiverHeading;
        bool _running;
        public readonly List<(GameObject obj, long until)> Lingering = new();   // gone after a while (a thank-you, a banner)
        public readonly List<GameNPC> Displaced = new();   // the realm's NPCs an occupation drove off (back when it's won)
        public readonly List<GameNPC> Held = new();        // the place's own monsters, off the event's ground while it runs
        /// <summary>Who has a share of the reward chest (owner 2026-12-03: "when an event completes successfully, a chest
        /// spawns, so the player can loot it for the reward"): their best medal and the event items they won, gathered stage
        /// by stage and set out in a chest where the last stage was won (TreasureChests.PlaceReward).</summary>
        public readonly Dictionary<GameLiving, TreasureChests.Share> Shares = new();
        public Vector3? SpoilsAt;
        public EventTokenMerchant Merchant;
        public string ResumeStage;                   // an occupation that was running when the server stopped
        public long DormantSince;
        /// <summary>A private chain (a story quest's set-piece, StoryQuests): only these take part - the quester and
        /// their group. It isn't in DynamicEventManager.Chains (no bots, no map, no tracker); its owner ticks it.</summary>
        public Func<GameLiving, bool> Allow;
        public Action<string> OnEnded;               // "success" / "fail", when it ends
        public bool Private => Allow != null;
        public bool Quiet;                           // (a private chain called off: no more words)
        // a siege's chains (ZoneSiege): its monsters tougher by this, its giver there only while Available says so, and
        // Gate (a reason, or null) before it sets out; IntervalMult shortens a chain's quiet time (the enemy grows bolder)
        public double Toughness = 1;
        public Func<bool> Available;
        public Func<string> Gate;
        public double IntervalMult = 1;
        public bool Occupied => Stage?.Def.Type == "occupy" ||
            (PendingId != null && Def.Stages.FirstOrDefault(s => s.Id == PendingId)?.Type == "occupy");                               // between Begin and End (stages and rests)

        public ChainRuntime(ChainDef def, Region region, Zone zone, long now)
        {
            Def = def;
            Region = region;
            Zone = zone;
            NextStart = now + 1000L * Util.Random(def.FirstDelayS[0], def.FirstDelayS[Math.Min(1, def.FirstDelayS.Length - 1)]);
        }

        public bool Active => Stage != null || PendingId != null;
        public EventNpc Leader => Giver != null && Giver.IsAlive && Giver.ObjectState == GameObject.eObjectState.Active ? Giver : null;
        public eRealm HomeRealm => Def.ZoneDef.Realm switch
        {
            1 => eRealm.Albion, 2 => eRealm.Midgard, 3 => eRealm.Hibernia,
            _ => Region.ID >= 200 && Region.ID < 300 ? eRealm.Hibernia : Region.ID >= 100 && Region.ID < 200 ? eRealm.Midgard : eRealm.Albion
        };

        /// <summary>The realm's word in the event sounds' file names (the client's upgradekeeportower_*.wav).</summary>
        public static string RealmWord(GamePlayer p) => p.Realm switch
        {
            eRealm.Albion => "albion",
            eRealm.Midgard => "midgard",
            _ => "hibernia",
        };

        public IEnumerable<GamePlayer> PlayersInZone() =>
            ClientService.Instance.GetPlayers().Where(p => p.CurrentRegion == Region && (p.CurrentZone == Zone || Private) && (Allow == null || Allow(p)));

        /// <summary>Players and bots (they take part as players do) within r units of p.</summary>
        public IEnumerable<GameLiving> PeopleNear(Point3D p, double r)
        {
            ushort ur = (ushort) Math.Min(65000, r);
            foreach (GamePlayer pl in Region.GetPlayersInRadius(p, ur))
                if (pl.IsAlive && pl.ObjectState == GameObject.eObjectState.Active && (Allow == null || Allow(pl)))
                    yield return pl;
            foreach (GameNPC n in Region.GetNPCsInRadius(p, ur))
                if (n is GameBot b && b.IsAlive && (Allow == null || Allow(b)))
                    yield return b;
        }

        bool AnyoneInZone()
        {
            if (PlayersInZone().Any())
                return true;
            var mid = new Point3D(Zone.XOffset + Zone.Width / 2, Zone.YOffset + Zone.Height / 2, 0);
            return Region.GetNPCsInRadius(mid, (ushort) Math.Min(65000, Math.Max(Zone.Width, Zone.Height) * 0.75))
                .Any(n => n is GameBot b && b.IsAlive && b.CurrentZone == Zone);
        }

        /// <summary>Where a waiting disturbance is, and how near wakes it.
        /// (An intercept or escort start has no centre: its path's first point. A start without either: the zone's middle -
        /// 2026-11-22, Connacht's night revel and Silvermine's convoy, path-only starts, threw here and the throw out of
        /// the broadcast stopped every event's timer.)</summary>
        public Vector3 WakePoint => StartPoint(Def.Stages.FirstOrDefault(s => s.Id == Def.Start));

        /// <summary>The stage it opens with this time (ChainDef.StartAny: picked at each start; else Start).</summary>
        public string FirstStage => Def.StartAny.Count > 0 ? Def.StartAny[Util.Random(Def.StartAny.Count - 1)] : Def.Start;

        /// <summary>A seasonal or weather chain's time (ChainDef.When; claude 2026-12-18): the date and the weather at its
        /// waking place now.</summary>
        public bool WhenHolds()
        {
            WhenDef w = Def.When;
            if (w == null)
                return true;
            try
            {
                var date = WorldCalendar.DateOf(WorldCalendar.UnixNow);
                if (w.Months.Count > 0 && !w.Months.Contains(date.Month + 1))
                    return false;
                if (w.Seasons.Count > 0 && !w.Seasons.Contains(WeatherModel.SeasonOf(date.Month).ToString().ToLowerInvariant()))
                    return false;
                if (!string.IsNullOrEmpty(w.Moon))
                {
                    double age = ((date.DayNo - WorldCalendar.NewMoonDay) % WorldCalendar.Synodic + WorldCalendar.Synodic) % WorldCalendar.Synodic;
                    bool full = Math.Abs(age - WorldCalendar.Synodic / 2) < 1.6, dark = age < 1.6 || age > WorldCalendar.Synodic - 1.6;
                    if (w.Moon == "full" ? !full : w.Moon == "new" && !dark)
                        return false;
                }
                if (w.Weather.Count > 0)
                {
                    Vector3 at = WakePoint;
                    var wx = WeatherModel.At(Zone.ID, at.X, at.Y, at.Z * 0.025, WorldCalendar.UnixNow);
                    if (!w.Weather.Any(k => WeatherIs(wx, k)))
                        return false;
                }
                return true;
            }
            catch (Exception)
            {
                return false;
            }
        }

        static bool WeatherIs(WeatherModel.Weather wx, string k) => k.ToLowerInvariant() switch
        {
            "wet" => WeatherModel.IsWet(wx.Kind),
            "snowy" => WeatherModel.IsSnowy(wx.Kind) || wx.SnowDepth > 0.05,
            "severe" => wx.Severe || wx.Kind is WeatherModel.Kind.SevereStorm or WeatherModel.Kind.StormGale or WeatherModel.Kind.Blizzard,
            "foggy" => wx.Kind == WeatherModel.Kind.Mist || wx.Fog > 0.5,
            "windy" => wx.Wind > 0.6 || wx.Kind is WeatherModel.Kind.Gale or WeatherModel.Kind.StormGale,
            "hot" => wx.Temp >= 27,
            "cold" => wx.Temp <= -5,
            "thunder" => wx.Kind == WeatherModel.Kind.Thunder || wx.CellThunder,
            var name => string.Equals(wx.Kind.ToString(), name, StringComparison.OrdinalIgnoreCase)
        };

        Vector3 StartPoint(StageDef s)
        {
            if (s?.Center != null && s.Center.Length >= 2)
                return ToWorld(s.Center, false);
            if (s?.Path != null && s.Path.Count > 0 && s.Path[0] != null && s.Path[0].Length >= 2)
                return ToWorld(s.Path[0], false);
            return new Vector3(Zone.XOffset + Zone.Width / 2f, Zone.YOffset + Zone.Height / 2f, 0f);
        }
        public double WakeUnits => (Def.WakeM > 0 ? Def.WakeM : (Def.Stages.FirstOrDefault(s => s.Id == Def.Start)?.Radius ?? 60) + 60) * 40;

        public IEnumerable<EventNpc> EnemiesNear(GameObject at, double r) =>
            (Stage?.Spawned ?? Enumerable.Empty<EventNpc>()).Where(n => n.IsEnemy && n.IsAlive && at.IsWithinRadius(n, (int) r)).ToList();

        public void Tick(long now)
        {
            ReturnHeld(now);                            // (claude 2026-12-11, bug doc: respawn after events)
            for (int i = Lingering.Count - 1; i >= 0; i--)
                if (now >= Lingering[i].until)
                {
                    if (Lingering[i].obj.ObjectState == GameObject.eObjectState.Active)
                        Lingering[i].obj.RemoveFromWorld();
                    Lingering.RemoveAt(i);
                }
            if (ResumeStage != null && now - DynamicEventManager.StartedAt > 15_000)
            {
                string id = ResumeStage;
                ResumeStage = null;
                if (Def.Stages.Any(st => st.Id == id))
                    Begin(id, now);
            }
            if (Def.Giver != null)
                KeepGiver(now);
            if (Def.Merchant != null)
                KeepMerchant();
            if (Stage == null)
            {
                if (PendingId != null)
                {
                    if (now >= PendingAt)
                    {
                        string id = PendingId;
                        PendingId = null;
                        Begin(id, now);
                    }
                    return;
                }
                if (Def.Giver != null)
                    return;                                 // started by talking to the giver
                if (!Dormant)
                {
                    if (Def.Manual)
                        return;                             // (a siege's chain: the siege wakes it)
                    if (now < NextStart)
                        return;
                    if (Def.Time is "night" or "day" && Region.IsNightTime != (Def.Time == "night"))
                    {
                        NextStart = now + 60_000;           // not its hour: look again in a minute
                        return;
                    }
                    if (!WhenHolds())
                    {
                        NextStart = now + 120_000;          // not its season or its weather: look again in two
                        return;
                    }
                    if (!AnyoneInZone())
                    {
                        NextStart = now + 60_000;           // nobody about: look again in a minute
                        return;
                    }
                    Dormant = true;                         // a disturbance: it waits for someone to come
                    DormantSince = now;
                    return;
                }
                if (Def.AutoFailS > 0 && now - DormantSince > 1000L * Def.AutoFailS)
                {
                    // nobody answered: it goes the enemy's way (owner 2026-11-02: failure with "real world consequence")
                    StageDef first = Def.Stages.First(st => st.Id == Def.Start);
                    Dormant = false;
                    foreach (GamePlayer pl in PlayersInZone())
                        pl.Out.SendMessage($"{Def.Title}: no one answered the call. {first.Fail}", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
                    if (!string.IsNullOrEmpty(first.OnFail) && first.OnFail != "end" && Def.Stages.Any(st => st.Id == first.OnFail))
                    {
                        _running = true;
                        Begin(first.OnFail, now);
                    }
                    else
                        End("fail", now);
                    return;
                }
                Vector3 w = WakePoint;
                if (PeopleNear(new Point3D((int) w.X, (int) w.Y, (int) w.Z), WakeUnits).Any())
                    Begin(FirstStage, now);
                return;
            }
            Stage.Tick(now);
            if (Stage.Outcome == StageOutcome.None)
                return;
            bool won = Stage.Outcome == StageOutcome.Success;
            StageDef done = Stage.Def;
            List<GamePlayer> about = Quiet ? new List<GamePlayer>() : Stage.About();
            Stage.Finish(won);
            if (!Private)
                DynamicEventManager.OnStageEnded(this, done, won);
            Stage = null;
            string next = won ? (done.NextAny.Count > 0 ? done.NextAny[Util.Random(done.NextAny.Count - 1)] : done.OnSuccess) : done.OnFail;
            if (!string.IsNullOrEmpty(next) && next != "end" && Def.Stages.Any(s => s.Id == next))
            {
                PendingId = next;                           // a breather: sit, heal, gather up
                // (owner 2026-11-13: "Catch your breath portion of events shortened to 15 seconds")
                int rest = Math.Clamp(Def.RestS, 3, RestCapS);
                PendingAt = now + 1000L * rest;
                // said to those there (owner 2026-12-08: "for the catch your breath phase, make it say that as an
                // announcement for the event you're on"); the compass and tracker count it down
                StageDef coming = Def.Stages.First(s => s.Id == next);
                foreach (GamePlayer p in about)
                {
                    p.Out.SendMessage("Catch your breath", eChatType.CT_ScreenCenter, eChatLoc.CL_SystemWindow);
                    p.Out.SendMessage($"{Def.Title}: catch your breath. Next: {coming.Name}, in {rest} seconds.", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
                }
            }
            else
                End(won ? "success" : "fail", now);
        }

        public void Begin(string stageId, long now)
        {
            Dormant = false;
            if (!_running)
            {
                _running = true;
                Shares.Clear();
                SpoilsAt = null;
                if (Def.Giver != null)
                    SetOut();
            }
            StageDef sd = Def.Stages.First(s => s.Id == stageId);
            if (sd.Type == "occupy" && Def.Giver != null)
                PartyHome();                            // the march is over: the land is the enemy's until it's taken back
            Stage = new StageRuntime(this, sd, now);
            if (!Private)
                DynamicEventManager.OnStageBeginning(this, sd);
            Stage.Start();
            Stage.Horn();
            if (!Private)
                DynamicEventManager.SaveState();
        }

        public void End(string outcome, long now)
        {
            Stage?.Finish(false);
            Stage = null;
            PendingId = null;
            foreach (EventNpc h in Handed)                // (handed on to a stage that never came: home they go)
                if (h != null && h.ObjectState == GameObject.eObjectState.Active)
                {
                    if (outcome == "success" && h.IsAlive)
                        Lingering.Add((h, now + 20_000));
                    else
                        h.RemoveFromWorld();
                }
            Handed.Clear();
            Contributors.Clear();
            Hostages.Release(this);                     // (claude 2026-12-11, bug doc: captured towns) freed
            RestoreDisplaced();
            RestoreHeld();
            if (!Private)
                DynamicEventManager.SaveState();
            Dormant = false;
            _running = false;
            OnEnded?.Invoke(outcome);
            if (outcome == "success" && !Quiet)
            {
                // the victory fanfare for those who were in it (owner 2026-12-08: "the max one can be played at the
                // successful completion of an event you're participating in"): at one of its stages in the last two
                // minutes, or holding a share of its spoils
                var heard = new HashSet<GamePlayer>(NearAt.Where(kv => now - kv.Value < 120000).Select(kv => kv.Key));
                foreach (GameLiving l in Shares.Keys)
                    if (l is GamePlayer sp)
                        heard.Add(sp);
                foreach (GamePlayer p in heard)
                    if (p.ObjectState == GameObject.eObjectState.Active && p.CurrentRegion == Region)
                        NewClient.Send(p, "#EVSND|max|" + RealmWord(p));
            }
            if (outcome == "success" && Shares.Count > 0 && SpoilsAt is Vector3 spoils)
                TreasureChests.PlaceReward(Zone, spoils, Def.Title, Shares);
            Shares.Clear();
            SpoilsAt = null;
            LastOutcome = outcome;
            LastOutcomeUntil = now + 30_000;
            NextStart = now + (long) (1000L * Util.Random(Def.IntervalS[0], Def.IntervalS[Math.Min(1, Def.IntervalS.Length - 1)]) * Math.Clamp(IntervalMult, 0.2, 1.0) * WorldDifficulty.EventSooner);
            if (!Private)
                DynamicEventManager.OnChainEnded(this, outcome);
            if (Def.Giver != null)
            {
                if (Leader != null)
                    NpcSpeech.Say(Leader, outcome == "success"
                        ? Def.Giver.Thanks ?? $"We did it - well fought, all of you. {(string.IsNullOrEmpty(Leader.GuildName) ? "Everyone" : "The " + Leader.GuildName)} will hear what you did today."
                        : Def.Giver.Regret ?? "Fall back! We'll try again another day.");
                ComeHome(now);
            }
        }

        // ---------------------------------------------------------------- the giver and their party

        void KeepGiver(long now)
        {
            if (Available != null && !Active && !Available())
            {
                if (Giver != null && Giver.ObjectState == GameObject.eObjectState.Active)
                    Giver.RemoveFromWorld();        // (not now: the siege isn't ready for them)
                return;
            }
            if (Giver != null && Giver.ObjectState == GameObject.eObjectState.Active && Giver.IsAlive)
                return;
            if (Active || now < GiverReadyAt)
                return;
            if (Giver != null && Giver.ObjectState == GameObject.eObjectState.Active)
                Giver.RemoveFromWorld();
            Giver = MakeNpc(Def.Giver, EventRole.Giver, ToWorld(Def.Giver.Pos), Def.Giver.Level);
            if (Giver != null)
            {
                Giver.HealthMult = Math.Max(1, Def.Giver.HealthMult);
                Giver.Health = Giver.MaxHealth;
                GiverHeading = Giver.Heading;
            }
        }

        public void Greet(GamePlayer player)
        {
            if (Occupied)
            {
                StageDef occ = Stage?.Def ?? Def.Stages.First(s => s.Id == PendingId);
                NpcSpeech.SayTo(Giver, player, Def.Giver.Occupied ?? $"We lost that fight, and now they've dug in - {occ.Objective.ToLowerInvariant()}. Gather more swords and drive them out, then we'll talk.");
                return;
            }
            if (Active)
            {
                NpcSpeech.SayTo(Giver, player, "We're already on our way - keep up!");
                return;
            }
            if (Environment.TickCount64 < GiverReadyAt)
            {
                NpcSpeech.SayTo(Giver, player, Def.Giver.Busy);
                return;
            }
            string greet = Def.Giver.Greet ?? $"Will you come with us? Say when you're [{Def.Giver.Accept}].";
            Giver.SayTo(player, greet.Contains('[') ? greet : $"{greet} [{Def.Giver.Accept}]");
        }

        public void Accept(GamePlayer player)
        {
            long now = Environment.TickCount64;
            if (Active || Leader == null || now < GiverReadyAt)
            {
                Greet(player);
                return;
            }
            if (Gate?.Invoke() is string why)
            {
                NpcSpeech.SayTo(Giver, player, why);
                return;
            }
            if (!string.IsNullOrEmpty(Def.Giver.Reply))
                NpcSpeech.Say(Giver, Def.Giver.Reply);
            Begin(FirstStage, now);
        }

        /// <summary>A bot standing by the giver when the chain could start takes them up on it (bots answer the call too).</summary>
        public bool BotAccepts(GameBot bot)
        {
            long now = Environment.TickCount64;
            if (Def.Giver == null || Active || Leader == null || now < GiverReadyAt || !bot.IsWithinRadius(Giver, 600))
                return false;
            if (Gate?.Invoke() != null)
                return false;                       // (a siege's war band: they wait for enough people, and for you)
            Begin(FirstStage, now);
            return true;
        }

        /// <summary>The giver sets out: their guards fall in beside them.</summary>
        void SetOut()
        {
            if (Leader == null)
                return;
            foreach (EventNpc g in Guards)
                if (g.ObjectState == GameObject.eObjectState.Active)
                    g.RemoveFromWorld();
            Guards.Clear();
            foreach (NpcDef gd in Def.Guards)
                for (int i = 0; i < Math.Max(1, gd.Count); i++)
                {
                    var at = Around(new Vector3(Giver.X, Giver.Y, Giver.Z), 250);
                    EventNpc g = MakeNpc(gd, EventRole.Ally, at, gd.Level);
                    if (g == null)
                        continue;
                    g.HealthMult = Math.Max(1, gd.HealthMult);
                    g.Health = g.MaxHealth;
                    ((EventAllyBrain) g.Brain).Follow = Giver;
                    Guards.Add(g);
                }
            if (Giver.Brain is EventAllyBrain b)
                b.Home = null;
        }

        /// <summary>The chain is over: the guards go back to the garrison, the giver walks back to their post (or, fallen,
        /// is back there after the cooldown).</summary>
        /// <summary>The giver's party goes home (an occupation began): the guards back to the garrison, the giver to their
        /// post. The chain goes on (it isn't over until the land is taken back).</summary>
        void PartyHome()
        {
            foreach (EventNpc g in Guards)
                if (g.ObjectState == GameObject.eObjectState.Active)
                    g.RemoveFromWorld();
            Guards.Clear();
            if (Leader != null && Giver.Brain is EventAllyBrain b)
            {
                b.Steered = false;
                b.Follow = null;
                b.ClearAggroList();
                Vector3 home = ToWorld(Def.Giver.Pos);
                b.Home = new Point3D((int) home.X, (int) home.Y, (int) home.Z);
            }
        }

        /// <summary>The place's merchant stands there while the realm holds it.</summary>
        void KeepMerchant()
        {
            bool want = !Occupied && Displaced.Count == 0;
            bool there = Merchant != null && Merchant.ObjectState == GameObject.eObjectState.Active;
            if (want == there)
                return;
            if (!want)
            {
                Merchant.RemoveFromWorld();
                return;
            }
            MerchantDef d = Def.Merchant;
            Vector3 at = ToWorld(d.Pos);
            Merchant = new EventTokenMerchant { Greet = d.Greet };
            if (d.Template > 0 && NpcTemplateMgr.GetTemplate(d.Template) is NpcTemplate tpl)
                Merchant.LoadTemplate(tpl);
            Merchant.Name = d.Name;
            Merchant.GuildName = d.Guild ?? "Marks of Valor";
            Merchant.Level = (byte) Math.Max(1, d.Level);
            if (d.Model > 0) Merchant.Model = d.Model;
            if (!string.IsNullOrEmpty(d.Equipment))
                Merchant.LoadEquipmentTemplateFromDatabase(d.Equipment);
            Merchant.TradeItems = new MerchantTradeItems(d.Stock);
            Merchant.X = (int) at.X;
            Merchant.Y = (int) at.Y;
            Merchant.Z = (int) at.Z;
            Merchant.Heading = d.Pos != null && d.Pos.Length > 3 ? (ushort) d.Pos[3] : (ushort) 0;
            Merchant.CurrentRegion = Region;
            Merchant.Realm = HomeRealm;
            Merchant.Flags |= GameNPC.eFlags.PEACE;
            Merchant.RespawnInterval = -1;
            Merchant.LoadedFromScript = true;
            Merchant.AddToWorld();
        }

        /// <summary>An occupation drives off the realm's NPCs near its spot (a captured tower's guards and merchants).</summary>
        public void Displace(Vector3 center, double units)
        {
            foreach (GameNPC n in Region.GetNPCsInRadius(new Point3D((int) center.X, (int) center.Y, (int) center.Z), (ushort) Math.Min(65000, units)).ToList())
            {
                if (n is EventNpc || n is GameBot || n is EventTokenMerchant || n.Realm == eRealm.None || !n.IsAlive ||
                    n.Brain is IControlledBrain || Displaced.Contains(n))
                    continue;
                n.RemoveFromWorld();
                Displaced.Add(n);
            }
        }

        /// <summary>The place's own monsters off the event's ground while it runs (owner 2026-12-03: the Dergan Island
        /// assault's last stage "There were so many that came along with the island's usual spawns" - a camp of eight
        /// stood inside the circle being held, two more beside it and one wave came out of the middle of a third, all
        /// respawning every ten minutes; "make sure that each event ... pass the 'challenging but fair' for their event
        /// type and level, where we consider things like if the event happens in a place where non-event mobs spawn").
        /// Monsters of the world - not the event's, nobody's pet, not already fighting - within the stage's ground go,
        /// and come back where they were when the chain ends; one that respawns there meanwhile goes too.</summary>
        public void HoldResidents(IEnumerable<(Vector3 at, double units)> areas)
        {
            if (Def.KeepResidents || Private || Region == null)
                return;                                      // (a story quest's encounter: its camp is its scene)
            foreach (var (at, units) in areas)
                foreach (GameNPC n in Region.GetNPCsInRadius(new Point3D((int) at.X, (int) at.Y, (int) at.Z), (ushort) Math.Min(65000, units)).ToList())
                {
                    if (!Holdable(n))
                        continue;
                    n.RemoveFromWorld();
                    if (!Held.Contains(n))
                        Held.Add(n);
                    _heldWhere[n] = ((int) at.X, (int) at.Y, (int) at.Z, units);
                }
        }

        // (claude 2026-12-11, bug doc: respawn after events) "I would clear a hard event, and as soon as it was over an
        // entire camp of regular mobs would respawn and kill me": the place's own monsters come back only once nobody -
        // no player, no player's grouped bot - has been within the held ground and ReturnClearM more for ReturnQuietMs
        public const double ReturnClearM = 40;
        public const long ReturnQuietMs = 20_000;
        public static double ReturnUnits(double heldUnits) => heldUnits + ReturnClearM * 40;
        readonly Dictionary<GameNPC, (int x, int y, int z, double units)> _heldWhere = new();
        readonly List<(GameNPC npc, (int x, int y, int z, double units) area)> _returning = new();
        readonly Dictionary<(int x, int y, int z, double units), long> _quietSince = new();
        public int Returning => _returning.Count;

        /// <summary>A player, or a bot in a player's group, about the ground (an autonomous bot passing doesn't keep
        /// the camp away for ever).</summary>
        bool Watched(Point3D at, double units)
        {
            ushort ur = (ushort) Math.Min(65000, units);
            if (Region.GetPlayersInRadius(at, ur).Any(p => p.ObjectState == GameObject.eObjectState.Active))
                return true;
            return Region.GetNPCsInRadius(at, ur).Any(n => n is GameBot b && b.Group != null && b.Group.GetPlayersInTheGroup().Count > 0);
        }

        /// <summary>Held monsters whose ground has been left alone a while come back (ChainRuntime.Tick).</summary>
        void ReturnHeld(long now)
        {
            if (_returning.Count == 0 || Region == null)
                return;
            foreach (var area in _returning.Select(r => r.area).Distinct().ToList())
            {
                if (Watched(new Point3D(area.x, area.y, area.z), ReturnUnits(area.units)))
                {
                    _quietSince.Remove(area);
                    continue;
                }
                if (!_quietSince.TryGetValue(area, out long since))
                {
                    _quietSince[area] = now;
                    continue;
                }
                if (now - since < ReturnQuietMs)
                    continue;
                foreach (var r in _returning.Where(r => r.area == area).ToList())
                {
                    if (r.npc.ObjectState != GameObject.eObjectState.Active && r.npc.ObjectState != GameObject.eObjectState.Deleted)
                    {
                        r.npc.Health = r.npc.MaxHealth;
                        r.npc.AddToWorld();
                    }
                    _returning.Remove(r);
                }
                _quietSince.Remove(area);
            }
        }

        static bool Holdable(GameNPC n) =>
            n != null && n is not EventNpc && n is not DOL.GS.StoryQuests.StoryMob && n is not GameBot && n is not GameMovingObject && n.Realm == eRealm.None &&
            n.IsAlive && !n.InCombat && n.ObjectState == GameObject.eObjectState.Active && n.Brain is not IControlledBrain &&
            (n.Flags & GameNPC.eFlags.PEACE) == 0 && n.HouseNumber == 0;

        /// <summary>The chain is over: its held monsters wait to come back until their ground is left alone (ReturnHeld).
        /// (claude 2026-12-11, bug doc: respawn after events - they came back the moment it ended.)</summary>
        public void RestoreHeld()
        {
            foreach (GameNPC n in Held)
                if (n.ObjectState != GameObject.eObjectState.Active && !_returning.Any(r => r.npc == n))
                    _returning.Add((n, _heldWhere.TryGetValue(n, out var w) ? w : (n.SpawnPoint.X, n.SpawnPoint.Y, n.SpawnPoint.Z, 0.0)));
            Held.Clear();
            _heldWhere.Clear();
        }

        public void RestoreDisplaced()
        {
            foreach (GameNPC n in Displaced)
                if (n.ObjectState != GameObject.eObjectState.Active)
                {
                    n.Health = n.MaxHealth;
                    n.AddToWorld();
                }
            Displaced.Clear();
        }

        void ComeHome(long now)
        {
            foreach (var (obj, _) in Lingering.Where(l => l.obj is GameStaticItem).ToList())
            {
                if (obj.ObjectState == GameObject.eObjectState.Active)
                    obj.RemoveFromWorld();
                Lingering.RemoveAll(l => l.obj == obj);
            }
            foreach (EventNpc g in Guards)
                if (g.ObjectState == GameObject.eObjectState.Active)
                    g.RemoveFromWorld();
            Guards.Clear();
            GiverReadyAt = now + 1000L * Math.Max(0, Def.Giver.CooldownS);
            if (Leader != null && Giver.Brain is EventAllyBrain b)
            {
                b.Steered = false;
                b.Follow = null;
                Vector3 home = ToWorld(Def.Giver.Pos);
                b.Home = new Point3D((int) home.X, (int) home.Y, (int) home.Z);
                Giver.Level = (byte) Math.Max(1, Def.Giver.Level);
                Giver.Health = Giver.MaxHealth;
            }
        }

        // ---------------------------------------------------------------- making NPCs

        public EventNpc MakeNpc(NpcDef d, EventRole role, Vector3 at, int level, StageRuntime stage = null)
        {
            if (d == null)
                return null;
            return Make(d.Template, d.Name, level > 0 ? level : d.Level, d.Model, d.Size, d.Equipment, d.Guild, at, role, stage);
        }

        public EventNpc Make(int template, string name, int level, ushort model, byte size, string equipment, string guild,
            Vector3 at, EventRole role, StageRuntime stage)
        {
            var npc = new EventNpc { Chain = this, Stage = stage, Role = role };
            if (template > 0 && NpcTemplateMgr.GetTemplate(template) is NpcTemplate tpl)
                npc.LoadTemplate(tpl);
            if (!string.IsNullOrEmpty(name)) npc.Name = name;
            // the line under the name: an event's monsters carry its title, so you can tell them from the locals
            npc.GuildName = guild ?? (role is EventRole.Hostile or EventRole.Boss ? Def.Title : "");
            if (level > 0) npc.Level = (byte) Math.Clamp(level, 1, 255);
            if (model > 0) npc.Model = model;
            if (size > 0) npc.Size = size;
            if (!string.IsNullOrEmpty(equipment))
                npc.LoadEquipmentTemplateFromDatabase(equipment);
            npc.X = (int) at.X;
            npc.Y = (int) at.Y;
            npc.Z = (int) at.Z;
            npc.Heading = (ushort) Util.Random(4095);
            npc.CurrentRegion = Region;
            npc.RespawnInterval = -1;
            npc.RoamingRange = 0;
            npc.LoadedFromScript = true;
            if (role is EventRole.Hostile or EventRole.Boss)
            {
                npc.Realm = eRealm.None;
                npc.SetOwnBrain(new EventMobBrain { AggroLevel = 100, AggroRange = role == EventRole.Boss ? 900 : 650 });
            }
            else
            {
                npc.Realm = HomeRealm;
                npc.Flags = (GameNPC.eFlags) 0;     // (no peace flag: the chain's monsters may attack them)
                if (role is EventRole.Protect or EventRole.Node)
                    npc.SetOwnBrain(new BlankBrain());
                else
                    npc.SetOwnBrain(new EventAllyBrain { AggroLevel = 0, AggroRange = 0 });
            }
            if (role == EventRole.Giver && Def.Giver?.Pos != null && Def.Giver.Pos.Length > 3)
                npc.Heading = (ushort) Def.Giver.Pos[3];
            if (!npc.AddToWorld())
                return null;
            npc.SpawnPoint = new Point3D(npc.X, npc.Y, npc.Z);
            EventCons.Apply(this, npc, stage);           // its con: the zone's rating, and for a boss who is there
            npc.Health = npc.MaxHealth;
            return npc;
        }

        // ---------------------------------------------------------------- places

        /// <summary>Zone metres (the client's) to region units; z by the file's height, then the navmesh's floor.</summary>
        public Vector3 ToWorld(double[] p, bool snap = true)
        {
            var v = new Vector3((float) (Zone.XOffset + p[0] * 40), (float) (Zone.YOffset + p[1] * 40),
                p.Length > 2 ? (float) (p[2] * 40) : 0f);
            if (!snap)
                return v;
            Vector3 s = Snap(v);
            // a spot given without its height (a story quest's encounter, [x, y]): the ground is looked for from z 0, and
            // a high land's ground is out of the search's reach - the boss stood underground (owner 2026-11-30, Bugs &
            // Fixes: the Changeling's Blackthorn Warden "didn't spawn (map dot shown, nothing there)"): from higher up
            if (p.Length <= 2 && s == v)
                foreach (float z in new[] { 4000f, 8000f, 12000f, 16000f })
                {
                    var hi = new Vector3(v.X, v.Y, z);
                    Vector3 h = Snap(hi);
                    if (h != hi)
                        return h;
                }
            // an upper floor the navmesh doesn't have (Mag Mell's town hall): the place's own height, not the ground under it
            // (owner 2026-11-30, Bugs & Fixes: the hall's floor is only 2.3 m over the ground - a metre is enough to tell)
            if (p.Length > 2 && s.Z < v.Z - 40)
                return v;
            // a roof over the place (owner 2026-12-03: the curmudgeons stood in the air over their camp): the file's height
            // is the ground's, so the walkable floor at that height, not the roof the navmesh found nearer
            if (p.Length > 2 && s.Z > v.Z + PerchDrop && Lowest(v.X, v.Y, s.Z) is Vector3 low && Math.Abs(low.Z - v.Z) <= PerchDrop)
                return low;
            return s;
        }

        public Vector3 Snap(Vector3 v)
        {
            var nav = PathfindingProvider.Instance;
            if (nav != null && nav.IsAvailable && nav.HasNavmesh(Zone))
            {
                Vector3? floor = nav.GetClosestPoint(Zone, v, 96, 96, 2048, nav.DefaultFilters);
                if (floor.HasValue)
                    return floor.Value;
            }
            return v;
        }

        /// <summary>A spot on the ground within r units of c.</summary>
        public Vector3 Around(Vector3 c, double r)
        {
            var nav = PathfindingProvider.Instance;
            bool mesh = nav != null && nav.IsAvailable && nav.HasNavmesh(Zone);
            return AroundOn(c, r, Snap, Util.RandomDouble, mesh, Perched);
        }

        /// <summary>How far under a spot walkable ground may lie, in its own place or a step beside it, before the spot is
        /// a perch - a roof, a wall top, a rock - rather than the ground (2 m: the navmesh at the Bri Leith edge camp put
        /// the curmudgeons on the lean-to's and the barracks' roofs, 2.1 to 5.6 m over the ground; nowhere on the open
        /// ground round it did a step of 3 m fall more than 1.9 m).</summary>
        public const float PerchDrop = 80f;
        public const float PerchStep = 120f;

        /// <summary>Whether a spot found on the navmesh is a perch (owner 2026-12-03: event monsters "floating" - the
        /// Dergan War Bands' curmudgeons were put on the roofs of their own camp, nearer the centre's height than the
        /// ground under them, and the roofs aren't drawn): walkable ground more than PerchDrop under it, in its own
        /// column or a step to any side.</summary>
        public static bool IsPerched(float z, float? own, IEnumerable<float?> beside)
        {
            if (own is float o && o < z - PerchDrop)
                return true;
            foreach (float? b in beside)
                if (b is float f && f < z - PerchDrop)
                    return true;
            return false;
        }

        public bool Perched(Vector3 s)
        {
            var nav = PathfindingProvider.Instance;
            if (nav == null || !nav.IsAvailable || !nav.HasNavmesh(Zone))
                return false;
            float? own = Lowest(s.X, s.Y, s.Z)?.Z;
            var beside = new float?[4];
            for (int k = 0; k < 4; k++)
            {
                double a = k * Math.PI / 2;
                beside[k] = Lowest(s.X + (float) (Math.Cos(a) * PerchStep), s.Y + (float) (Math.Sin(a) * PerchStep), s.Z)?.Z;
            }
            return IsPerched(s.Z, own, beside);
        }

        /// <summary>The lowest walkable surface in a narrow column from 20 m under top up to just over it.</summary>
        Vector3? Lowest(float x, float y, float top)
        {
            var nav = PathfindingProvider.Instance;
            if (nav == null || !nav.IsAvailable || !nav.HasNavmesh(Zone))
                return null;
            return nav.GetClosestPointInBounds(Zone, new Vector3(x, y, top - 800), new Vector3(-16, -16, 0), new Vector3(16, 16, 840),
                nav.DefaultFilters);
        }

        /// <summary>A spot on the ground within r units of c (owner 2026-12-03: the Dergan Island landing's siabra
        /// marksmen "still spawned in the air and not coming down"; and the curmudgeons on their camp's roofs - a spot
        /// the navmesh finds on a perch is tried again). A spot round a centre on a floor the navmesh hasn't
        /// got (Mag Mell's town hall) stays on that floor - but only when the centre itself is on such a floor: round a
        /// centre on the ground, lower ground is just lower ground (a beach sloping down to the lake), and a spot over
        /// open water or off a cliff, with no ground under it at all, is tried again rather than left hanging in the air.</summary>
        public static Vector3 AroundOn(Vector3 c, double r, Func<Vector3, Vector3> snap, Func<double> random, bool mesh,
            Func<Vector3, bool> perched = null)
        {
            Vector3 Pick()
            {
                double a = random() * Math.PI * 2, d = Math.Sqrt(random()) * r;
                return new Vector3(c.X + (float) (Math.Cos(a) * d), c.Y + (float) (Math.Sin(a) * d), c.Z);
            }
            if (!mesh)
                return Pick();                              // (no navmesh: nothing to put it on)
            Vector3 cs = snap(c);
            bool upper = cs.Z < c.Z - 40 && cs.Z > c.Z - 400;   // the centre is on a floor over the navmesh's ground
            for (int i = 0; i < 8; i++)
            {
                Vector3 p = Pick();
                Vector3 s = snap(p);
                if (upper && s.Z < c.Z - 40 && s.Z > c.Z - 400)
                    return p;                               // on the upper floor with the centre
                if (s != p && (perched == null || !perched(s)))
                    return s;                               // on the ground found under (or over) it - not a roof's top
            }
            return upper ? c : cs;                          // nothing found round it: the centre's own spot
        }

        public double ZoneMetresX(float x) => (x - Zone.XOffset) / 40.0;
        public double ZoneMetresY(float y) => (y - Zone.YOffset) / 40.0;
    }

    public enum StageOutcome { None, Success, Fail }

    /// <summary>A stage running: its spawns, progress, contributions and rewards.</summary>
    public partial class StageRuntime
    {
        public readonly ChainRuntime Chain;
        public readonly StageDef Def;
        public readonly long Started;
        public StageOutcome Outcome;
        public Vector3 Center;
        public int Kills;
        public EventNpc Protect, Boss;
        public readonly List<EventNpc> Spawned = new();
        readonly Dictionary<GameLiving, double> _credit = new();
        readonly Dictionary<GamePlayer, int> _carried = new();      // gather + deliver: picked, not yet handed in
        public const int DeliverReach = 350;

        /// <summary>What this player carries for a gather-and-deliver stage (0 for anything else).</summary>
        public int Carried(GamePlayer p) => Def.Deliver && p != null && _carried.TryGetValue(p, out int n) ? n : 0;
        readonly Dictionary<GameLiving, int> _presence = new();
        long _nextWave, _nextAdds, _bossFightFrom, _nextBrood;
        long _nextHold;
        long _nextWardSay;
        int _waveNo;
        long _now;
        int _pathIndex;
        long _rideHoldUntil;                                 // intercept with stops: halted until then
        int _breakIndex;                                     // intercept: the next of break_at
        bool _breaking;                                      // intercept: broken away, running for the next stop
        long _yieldedAt;                                     // boss (yield_at): when it gave up the fight
        readonly HashSet<int> _ridesHalted = new();
        long _waitSaidAt;
        Vector3? _leadTo;                            // the giver's party is on its way to this stage's spot
        long _leadNext;
        public double Scale = 1;
        public static bool DEBUG_TRACE = false;      // (the defend stage logs its monsters every 10 s)

        public StageRuntime(ChainRuntime chain, StageDef def, long now)
        {
            Chain = chain;
            Def = def;
            Started = now;
            _now = now;
        }

        int Elapsed => (int) ((_now - Started) / 1000);
        public double RadiusUnits => Def.Radius * 40;
        Point3D CenterPoint => new((int) Center.X, (int) Center.Y, (int) Center.Z);
        Vector3 LeaderSpot => Chain.Leader is EventNpc l ? new Vector3(l.X, l.Y, l.Z) : Vector3.Zero;

        public void Start()
        {
            Center = Def.Type == "escort" && Chain.Leader != null ? LeaderSpot
                : Def.Center != null ? Chain.ToWorld(Def.Center)
                : Chain.Leader != null ? LeaderSpot : Vector3.Zero;
            Scale = ComputeScale();
            Chain.HoldResidents(HoldAreas(Def, Center, p => Chain.ToWorld(p)));
            _nextHold = _now + 5000;
            PlaceProps();                                // (DynamicEventLead.cs: what stands while it runs)
            switch (Def.Type)
            {
                case "cull":
                    for (int i = 0; i < Def.Alive; i++)
                        SpawnHostile(Pick(Def.Mobs), Chain.Around(Center, RadiusUnits * 0.85), null);
                    break;
                case "defend":
                    if (Def.ProtectLeader && Chain.Leader != null)
                    {
                        // (owner 2026-11-02: the ranger "stood still during the defend the flag portion ... no flag was
                        // placed": the walk was one order a fight could cancel) - kept walking to the spot, then the banner
                        Protect = Chain.Leader;
                        if (Protect.Brain is EventAllyBrain b)
                            b.Steered = true;
                        _leadTo = Center;
                        _leadNext = 0;
                    }
                    else
                        Protect = TakeHanded().FirstOrDefault() ?? SpawnNpc(Def.Protect, EventRole.Protect);
                    _nextWave = _now + 8000;
                    if (Def.Repairs.Count > 0)
                    {
                        PlaceRepairs();
                        PostRepairGuards();
                    }
                    if (Def.Boss != null)
                        _bossDue = _now + 1000L * Math.Max(0, Def.BossAfterS);
                    break;
                case "lead":
                    StartLead();                         // (DynamicEventLead.cs: the freed walk home with you)
                    break;
                case "boss":
                    Boss = SpawnNpc(Def.Boss, EventRole.Boss);
                    _nextAdds = _now + 1000L * (Def.Adds?.EveryS ?? 30);
                    break;
                case "escort":
                    if (Chain.Leader?.Brain is EventAllyBrain lb)
                        lb.Steered = true;
                    break;
                case "gather":
                    if (Def.Protect != null)
                        Protect = SpawnNpc(Def.Protect, EventRole.Protect);
                    for (int i = 0; i < Def.NodeCount; i++)
                        SpawnNode();
                    for (int i = 0; i < Def.Alive; i++)
                        SpawnHostile(Pick(Def.Mobs), Chain.Around(Center, RadiusUnits * 0.85), null);
                    break;
                case "intercept":
                {
                    Vector3 from = Def.Path.Count > 0 ? Chain.ToWorld(Def.Path[0]) : Center;
                    Boss = SpawnNpc(Def.Boss, EventRole.Boss, from);
                    if (Boss?.Brain is EventMobBrain cart)
                    {
                        cart.AggroLevel = 0;                 // the convoy keeps going: it fights back, it doesn't go looking
                        cart.AggroRange = 0;
                    }
                    _pathIndex = 1;
                    for (int i = 0; Boss != null && i < Def.Alive; i++)
                        if (SpawnHostile(Pick(Def.Mobs), Chain.Around(from, 250), null)?.Brain is EventMobBrain eb)
                            eb.Escort = Boss;
                    break;
                }
                case "clash":
                    MakeSides();
                    for (int i = 0; i < Def.Alive; i++)
                        SpawnSide(i % 2);
                    break;
                case "wards":
                    StartWards();
                    break;
                case "occupy":
                    // (owner 2026-11-02: failed events should have a "real world consequence" - like GW2's Queensdale
                    // bandits taking the pipes: they hold the place, and stay until they are driven out)
                    if (Def.DisplaceM > 0)
                        Chain.Displace(Center, Def.DisplaceM * 40);
                    // (claude 2026-12-11, bug doc: captured towns) the realm's people left in the place are captives
                    // till it's won back (Hostages): sitting, "Captured", no talk/trade/train/quests; its guards are gone
                    Hostages.Take(Chain, CenterPoint, RadiusUnits);
                    // the garrison: the full count for a group, three fifths of it for one or two people (they are
                    // dug in and fight at your pace, but all of them is still a wall to a pair)
                    for (int i = 0; i < GarrisonSize(); i++)
                        Garrison(Pick(Def.Mobs));
                    if (Def.Boss != null)
                    {
                        Boss = SpawnNpc(Def.Boss, EventRole.Boss);
                        if (Boss?.Brain is EventMobBrain bb)
                            bb.Post = new Point3D(Boss.X, Boss.Y, Boss.Z);
                    }
                    _nextWave = _now + 1000L * Math.Max(20, Def.ReinforceS);
                    break;
                default:
                    if (IsMarkType(Def.Type))
                    {
                        StartMarks();            // (DynamicEventMarks.cs: rescue, beacons, carry, track, disrupt, burn)
                        if (KeysRescue)
                            StartKeys();
                    }
                    break;
            }
            foreach (EventNpc h in Chain.Handed)         // (handed on to a stage with no use for them)
                if (h != null && h.ObjectState == GameObject.eObjectState.Active)
                    Chain.Lingering.Add((h, _now + 15_000));
            Chain.Handed.Clear();
            LeadPartyHere();
            Announce(Def.Announce, true);
            // the bots there say something - and call the zone when there are few hands (AutonomousWorldTalk)
            try { AutonomousWorldTalk.OnEventStage(Chain, this, null); }
            catch (Exception) { }
        }

        public void Tick(long now)
        {
            _now = now;
            if (now >= _nextWardSay)
            {
                _nextWardSay = now + 2000;
                SayWards();
            }
            if (Boss != null && !Boss.ConLocked && Boss.IsAlive && (Boss.InCombat || (Boss.Brain as StandardMobBrain)?.HasAggro == true))
                EventCons.Lock(Chain, this, Boss);           // its con by who is there as the fight starts
            if (Def.Type == "escort" && Chain.Leader != null)
                Center = LeaderSpot;
            Scale = ComputeScale();
            foreach (GameLiving p in Chain.PeopleNear(CenterPoint, RadiusUnits * 1.3))
            {
                _presence[p] = _presence.TryGetValue(p, out int s) ? s + 1 : 1;
                if (p is GamePlayer gp)
                    Chain.NearAt[gp] = now;
            }
            Spawned.RemoveAll(n => n == null || n.ObjectState == GameObject.eObjectState.Deleted);
            KeepLeading();
            if (now >= _nextHold)
            {
                _nextHold = now + 5000;                      // (one of the place's own come back meanwhile: off again)
                Chain.HoldResidents(HoldAreas(Def, Center, p => Chain.ToWorld(p)));
                if (Def.Type == "occupy")              // (claude 2026-12-11, bug doc: captured towns) one who came back meanwhile
                    Hostages.Take(Chain, CenterPoint, RadiusUnits);
            }
            switch (Def.Type)
            {
                case "cull":
                    BotsPickDrops();
                    if (Kills >= Def.Kill && !DropsWanted) { Outcome = StageOutcome.Success; return; }
                    if (Elapsed >= Def.TimeS) { Outcome = StageOutcome.Fail; return; }
                    int alive = Spawned.Count(n => n.IsAlive && n.Role == EventRole.Hostile);
                    // (a cull with drops wants its things too: while too few lie about, a couple more keep coming)
                    int dropsLying = Spawned.Count(n => n.IsAlive && n.Role == EventRole.Node);
                    int want = Math.Min(Def.Alive + AddsFor(PeopleHere),
                        Math.Max(Def.Kill - Kills, DropsWanted && dropsLying + _dropsPicked < Math.Max(1, Def.Need) ? 2 : 0));
                    for (int i = alive; i < want; i++)
                        SpawnHostile(Pick(Def.Mobs), Chain.Around(Center, RadiusUnits * 0.85), null);
                    if (alive <= 3)
                        BringStragglers(now);
                    break;
                case "defend":
                    if (DEBUG_TRACE && Elapsed % 10 == 0)
                        foreach (EventNpc h in Spawned.Where(n => n.Role == EventRole.Hostile))
                            DynamicEventManager.Trace($"{h.Name}: {h.GetDistanceTo(Protect) / 40:0} m from {Protect?.Name}, moving {h.IsMoving}, " +
                                $"{(h.Brain as StandardMobBrain)?.FSM?.GetCurrentState()?.StateType}, aggro {(h.Brain as StandardMobBrain)?.HasAggro}, target {h.TargetObject?.Name}");
                    if (Protect == null || !Protect.IsAlive) { Outcome = StageOutcome.Fail; return; }
                    if (Def.Boss != null)
                    {
                        if (TickDefendBoss()) return;        // (the toll-keeper comes for him: beaten, it's won)
                        if (Elapsed >= Def.DurationS) { Outcome = StageOutcome.Fail; return; }
                    }
                    else if (_repairs.Count > 0)
                    {
                        if (TickRepairs()) { Outcome = StageOutcome.Success; return; }
                        if (Elapsed >= Def.DurationS) { Outcome = StageOutcome.Fail; return; }
                    }
                    else if (Elapsed >= Def.DurationS) { Outcome = StageOutcome.Success; return; }
                    if (Def.Waves != null && now >= _nextWave && (_repairs.Count > 0 || Def.DurationS - Elapsed > 10))
                    {
                        _nextWave = now + 1000L * Def.Waves.EveryS;
                        var from = Def.Waves.NearM > 0 ? AroundAt(Protect, Def.Waves.NearM * 40)
                            : Def.Waves.From.Count > 0 ? Chain.ToWorld(Def.Waves.From[Util.Random(Def.Waves.From.Count - 1)]) : Center;
                        // a wave waits while the last two are still mostly up: they don't pile up on a group that is
                        // holding but not winning fast (owner 2026-11-02: the siege's second stage overwhelmed a full group;
                        // 2026-12-03: "way too many mobs show up ... maybe 6 to 9 spraggons" on one water-bearer)
                        int standing = Spawned.Count(x => x.IsAlive && x.Role == EventRole.Hostile && !x.Swarmling) +
                            Chain.EnemiesNear(Protect, 3000).Count(x => !Spawned.Contains(x)) +
                            ResidentsFighting(CenterPoint, RadiusUnits * 1.3);
                        _waveNo++;
                        if (Def.Waves.Swarm is SwarmDef sw && sw.Mob != null && _waveNo % Math.Max(2, sw.EveryN) == 0)
                            SpawnSwarm(sw, from);
                        else
                        {
                            int n = WaveSize(Def.Waves.Count, PeopleHere, standing);
                            for (int i = 0; i < n; i++)
                                SpawnHostile(Pick(Def.Waves.Mobs), Chain.Around(from, 300), Protect);
                        }
                    }
                    break;
                case "boss":
                    if (Boss == null || !Boss.IsAlive) { Outcome = StageOutcome.Success; return; }
                    MaybeFlee();                         // (DynamicEventMarks.cs: one that breaks and runs)
                    if (_yieldedAt > 0)
                    {
                        // (claude 2026-12-09, round 3: Bolster and Cormoran are in later stories - beaten, not killed) it
                        // walks off out of the fight; the stage is won a few seconds on, and the stage's end takes it away
                        if (now - _yieldedAt >= 8000) { Outcome = StageOutcome.Success; return; }
                        break;
                    }
                    if (Def.YieldAt > 0 && Boss.HealthPercent <= Def.YieldAt)
                    {
                        _yieldedAt = now;
                        Announce(Def.YieldSays ?? $"{Boss.Name} lowers his weapon and walks out of the fight.", false);
                        (Boss.Brain as StandardMobBrain)?.ClearAggroList();
                        if (Boss.IsAttacking)
                            Boss.StopAttack();
                        Boss.StopMoving();
                        Boss.Flags |= GameNPC.eFlags.PEACE;
                        foreach (var h in Spawned.Where(x => x.IsAlive && x.Role == EventRole.Hostile).ToList())
                            h.Flags |= GameNPC.eFlags.PEACE;
                        var away = Def.YieldTo != null && Def.YieldTo.Length >= 2
                            ? Chain.ToWorld(Def.YieldTo)
                            : new Vector3(Boss.X + (Boss.X - CenterPoint.X) * 4 + 1, Boss.Y + (Boss.Y - CenterPoint.Y) * 4 + 1, Boss.Z);
                        Boss.PathTo(new Point3D((int) away.X, (int) away.Y, (int) away.Z), (short) Math.Max(120, (int) Boss.MaxSpeedBase));
                        break;
                    }
                    if (Elapsed >= Def.TimeS) { Outcome = StageOutcome.Fail; return; }
                    if (Def.Path.Count > 1 && !Boss.InCombat && (Boss.Brain as StandardMobBrain)?.HasAggro != true)
                        Roam(Boss);                          // a hunt: it walks its range until someone finds it
                    // adds (owner 2026-12-02: "an interesting challenge, not overwhelming"): none until the boss is
                    // outnumbered - five engaged - then one per person past four, three at most; they go for the healers
                    // and casters. The first call a while into the fight, then every so often, only while fewer are up.
                    if (Def.Adds != null && Boss.InCombat)
                    {
                        if (_bossFightFrom == 0)
                        {
                            _bossFightFrom = now;
                            _nextAdds = now + 1000L * Math.Max(25, Def.Adds.EveryS / 2);
                        }
                        var engaged = Chain.PeopleNear(CenterPoint, RadiusUnits * 1.5).ToList();
                        // (owner 2026-12-09: a story quest's boss brings its written one or two even against one player -
                        // "we'd expect the player to have their companion" - and the crowd's extra on top)
                        int cap = (Chain.Private ? Math.Min(2, Math.Max(0, Def.Adds.Count)) : 0) + AddsFor(engaged.Count);
                        int up = Spawned.Count(x => x.IsAlive && x.Role == EventRole.Hostile && !x.Swarmling);
                        if (now >= _nextAdds && up < cap)
                        {
                            _nextAdds = now + 1000L * Math.Max(60, Def.Adds.EveryS);
                            var marks = Vulnerable(engaged, Boss);
                            var at = new Vector3(Boss.X, Boss.Y, Boss.Z);
                            for (int i = up; i < cap; i++)
                                SpawnHostile(Pick(Def.Adds.Mobs), Chain.Around(at, 350), marks.Count > 0 ? marks[(i - up) % marks.Count] : null);
                        }
                    }
                    // a brood (owner 2026-12-04: no swarms in boss fights in general - "but if you think any particular boss
                    // should have swarms because of what they are and it makes sense for them ... just where it makes
                    // sense"): the brood-mothers, hive queens and nest-keepers whose files give their adds a swarm call
                    // their young while they fight - weak, many, after anyone in the fight - every so often, from the start.
                    if (Def.Adds?.Swarm is SwarmDef brood && brood.Mob != null && Boss.InCombat)
                    {
                        if (_nextBrood == 0)
                            _nextBrood = now + 1000L * Math.Max(15, brood.EveryS / 2);
                        else if (now >= _nextBrood)
                        {
                            _nextBrood = now + 1000L * Math.Max(30, brood.EveryS);
                            SpawnSwarm(brood, new Vector3(Boss.X, Boss.Y, Boss.Z));
                        }
                    }
                    break;
                case "escort":
                    TickEscort();
                    break;
                case "lead":
                    TickLead();
                    break;
                case "gather":
                {
                    if (Def.Deliver)
                        HandIn();
                    if (Kills >= Def.Kill) { Outcome = StageOutcome.Success; return; }
                    if (Elapsed >= Def.TimeS) { Outcome = StageOutcome.Fail; return; }
                    if (Def.Protect != null && (Protect == null || !Protect.IsAlive)) { Outcome = StageOutcome.Fail; return; }
                    int nodes = Spawned.Count(n => n.IsAlive && n.Role == EventRole.Node);
                    if (nodes < Def.NodeCount && now >= _nextWave)
                    {
                        _nextWave = now + 4000;              // a picked one grows back elsewhere, a few seconds on
                        SpawnNode();
                    }
                    int guards = Spawned.Count(n => n.IsAlive && n.Role == EventRole.Hostile);
                    int wantGuards = Def.Alive + AddsFor(PeopleHere);
                    if (guards < wantGuards && now >= _nextAdds)
                    {
                        _nextAdds = now + 20_000;
                        SpawnHostile(Pick(Def.Mobs), Chain.Around(Center, RadiusUnits * 0.85), null);
                    }
                    break;
                }
                case "intercept":
                    TickIntercept();
                    break;
                case "clash":
                {
                    if (Kills >= Def.Kill) { Outcome = StageOutcome.Success; return; }
                    if (Elapsed >= Def.TimeS) { Outcome = StageOutcome.Fail; return; }
                    if (now >= _nextWave)
                    {
                        _nextWave = now + 6000;
                        int perSide = (int) Math.Round(Def.Alive * Math.Min(Scale, 2.0) / 2.0);
                        for (int side = 0; side < 2; side++)
                            if (Spawned.Count(n => n.IsAlive && n.Role == EventRole.Hostile && SideOf(n) == side) < perSide)
                                SpawnSide(side);
                    }
                    break;
                }
                case "wards":
                    TickWards();
                    break;
                case "occupy":
                    int holding = Spawned.Count(n => n.IsAlive && n.IsEnemy);
                    if (holding == 0) { Outcome = StageOutcome.Success; return; }
                    // they dig in: the fallen are replaced, but only while nobody is pressing them
                    if (now >= _nextWave)
                    {
                        _nextWave = now + 1000L * Math.Max(20, Def.ReinforceS);
                        int garrison = Spawned.Count(n => n.IsAlive && n.Role == EventRole.Hostile);
                        if (garrison < GarrisonSize() && !Chain.PeopleNear(CenterPoint, RadiusUnits * 2.5).Any())
                            Garrison(Pick(Def.Mobs));
                    }
                    break;
                default:
                    if (IsMarkType(Def.Type))
                        TickMarks();
                    break;
            }
        }

        int GarrisonSize() => Math.Max(1, (int) Math.Round(Math.Max(1, Def.Count) * Math.Clamp(0.6 + 0.06 * (PeopleHere - 1), 0.6, 1.0)));

        /// <summary>One of an occupation's garrison, at a post in the area that they keep.</summary>
        EventNpc Garrison(MobDef m)
        {
            Vector3 at = Chain.Around(Center, RadiusUnits * 0.8);
            EventNpc npc = SpawnHostile(m, at, null);
            if (npc?.Brain is EventMobBrain b)
                b.Post = new Point3D((int) at.X, (int) at.Y, (int) at.Z);
            return npc;
        }

        /// <summary>The giver walks the path, a point at a time - only while someone is with them, and never in the middle
        /// of a fight; at an ambush point the ambush springs.</summary>
        void TickEscort()
        {
            EventNpc lead = Chain.Leader;
            if (lead == null) { Outcome = StageOutcome.Fail; return; }
            if (Elapsed >= Def.TimeS) { Outcome = StageOutcome.Fail; return; }
            // never in the middle of a fight - and the road is not done until its ambushers are (owner 2026-11-02: the
            // last ambush "spawned and then was just gone instantly": the stage ended on reaching the last point)
            bool fighting = lead.InCombat || (lead.Brain as StandardMobBrain)?.HasAggro == true || Chain.EnemiesNear(lead, 1400).Any()
                || Spawned.Any(n => n.IsAlive && n.Role == EventRole.Hostile);
            if (fighting)
            {
                if (lead.IsMoving && !lead.InCombat)
                    lead.StopMoving();
                return;
            }
            if (_pathIndex >= Def.Path.Count) { Outcome = StageOutcome.Success; return; }
            Vector3 target = Chain.ToWorld(Def.Path[_pathIndex]);
            if (lead.IsWithinRadius(new Point3D((int) target.X, (int) target.Y, (int) target.Z), 200))
            {
                bool sprung = false;
                foreach (AmbushDef a in Def.Ambushes.Where(a => a.At == _pathIndex))
                {
                    sprung = true;
                    if (!string.IsNullOrEmpty(a.Say))
                        NpcSpeech.Say(lead, a.Say);
                    // the ambush as written, and an extra only per person past four, three at most - and those go
                    // for the healers and casters (owner 2026-12-02)
                    var here = Chain.PeopleNear(CenterPoint, RadiusUnits * 1.5).ToList();
                    int extra = AddsFor(here.Count);
                    var marks = Vulnerable(here, lead);
                    for (int i = 0; i < Math.Max(1, a.Count); i++)
                        SpawnHostile(Pick(a.Mobs), Chain.Around(target, 700), lead);
                    for (int i = 0; i < extra; i++)
                        SpawnHostile(Pick(a.Mobs), Chain.Around(target, 700), marks.Count > 0 ? marks[i % marks.Count] : lead);
                }
                _pathIndex++;
                if (sprung)
                {
                    lead.StopMoving();
                    return;
                }
                if (_pathIndex >= Def.Path.Count)
                    return;
                target = Chain.ToWorld(Def.Path[_pathIndex]);
                lead.PathTo(target, EscortSpeed(lead));     // straight on to the next point (no stop at each one)
                return;
            }
            bool company = Chain.PeopleNear(new Point3D(lead.X, lead.Y, lead.Z), 1400).Any();
            if (!company)
            {
                lead.StopMoving();
                if (_now >= _waitSaidAt)                // (once in a while, not every time someone lags a step)
                {
                    _waitSaidAt = _now + 45_000;
                    NpcSpeech.Say(lead, "Don't fall behind - I'll wait for you.", 6000);
                }
                return;
            }
            if (!lead.IsMoving)
                lead.PathTo(target, EscortSpeed(lead));
        }

        /// <summary>A brisk walk (owner 2026-11-02: "a little too slow"): about a player's run, never slower than 170.</summary>
        static short EscortSpeed(GameNPC lead) => (short) Math.Max(170, Math.Min((int) lead.MaxSpeed, 200));

        /// <summary>A giver's party goes where a stage is (a cull or a boss after the march): the giver walks there and
        /// the guards follow; they fight the chain's monsters on the way and at the spot (owner 2026-11-02: the rangers
        /// "did not move at all ... did not help us with the boss").</summary>
        void LeadPartyHere()
        {
            if (Chain.Leader is not EventNpc lead || Def.Type is "escort" or "gather" || (Def.Type == "defend" && Def.ProtectLeader))
                return;                                 // (a gather's giver waits at the edge for what you bring)
            if (lead.Brain is EventAllyBrain b)
                b.Steered = true;
            _leadTo = Chain.Around(Center, Math.Min(RadiusUnits * 0.4, 600));
            _leadNext = 0;
        }

        // ---------------------------------------------------------------- defend with repairs

        readonly List<GameStaticItem> _repairs = new();
        int _repairAt;                                   // the one being walked to / worked on
        long _repairDone;                                // working: done at this time (0 walking)
        long _repairNextPath;

        /// <summary>A spot this far from someone, on the ground (a wave comes from there).</summary>
        Vector3 AroundAt(GameLiving who, double dist)
        {
            double a = Util.RandomDouble() * Math.PI * 2;
            return Chain.Snap(new Vector3(who.X + (float) (Math.Cos(a) * dist), who.Y + (float) (Math.Sin(a) * dist), who.Z));
        }

        /// <summary>The broken things lie at their spots when the stage starts (an overturned cart).</summary>
        void PlaceRepairs()
        {
            foreach (double[] p in Def.Repairs)
            {
                Vector3 at = Chain.ToWorld(p);
                var thing = new GameStaticItem
                {
                    Model = Def.RepairModel, Name = Def.RepairName, X = (int) at.X, Y = (int) at.Y, Z = (int) at.Z,
                    // (a fourth number: its heading - a roadblock lies across its road)
                    Heading = (ushort) (p.Length >= 4 ? (int) p[3] % 4096 : Util.Random(0, 4095)), CurrentRegion = Chain.Region,
                };
                if (thing.AddToWorld())
                {
                    _repairs.Add(thing);
                    Chain.Lingering.Add((thing, _now + 1000L * (Def.DurationS + 120)));   // (left a while after, mended)
                }
            }
            _repairAt = 0;
            _repairDone = 0;
            if (Protect != null && Protect.MaxSpeedBase < 150)
                Protect.MaxSpeedBase = 190;                      // (one made without a template stands still otherwise)
        }

        double _repairLastDist = double.MaxValue;
        long _repairStuckSince;

        /// <summary>The one kept alive walks to the next broken thing and works on it; true once every one is mended.</summary>
        bool TickRepairs()
        {
            if (_repairAt >= _repairs.Count)
                return true;
            GameStaticItem thing = _repairs[_repairAt];
            if (_repairDone > 0)
            {
                if (_now < _repairDone)
                    return false;
                thing.Name = Def.RepairedName;
                thing.Model = Def.RepairedModel;
                if (thing.ObjectState == GameObject.eObjectState.Active)
                {
                    thing.RemoveFromWorld();                     // (put back up the right way: shown again under its new name)
                    thing.AddToWorld();
                }
                _repairAt++;
                _repairDone = 0;
                _repairLastDist = double.MaxValue;
                _repairStuckSince = 0;
                int left = _repairs.Count - _repairAt;
                NpcSpeech.Say(Protect, left > 0 ? $"That's one! {left} more to go - stay with me!" : "That's the last of them!");
                Announce($"{Protect.Name} has set {_repairAt} of {_repairs.Count} {Def.RepairName}s right.", false);
                return _repairAt >= _repairs.Count;
            }
            if (Protect.IsWithinRadius(thing, 140))
            {
                Protect.StopMoving();
                Protect.TurnTo(thing);
                _repairDone = _now + 1000L * Def.RepairS;
                RepairBegun(thing);                      // (DynamicEventLead.cs: its owners come running)
                string say = Def.RepairSays.Count > 0 ? Def.RepairSays[Util.Random(Def.RepairSays.Count - 1)]
                    : "Keep them off me while I get this one back on its wheels!";
                NpcSpeech.Say(Protect, say);
                return false;
            }
            // its guards still at it: he waits back from it until they're cleared off (owner 2026-12-19: blocks
            // "guarded by bandits, and you escort a Sawyer or someone in to destroy each road block")
            if (FoesAt(thing) && !Protect.IsWithinRadius(thing, 900))
            {
                if (Protect.IsMoving)
                    Protect.StopMoving();
                if (_now >= _repairNextPath)
                {
                    _repairNextPath = _now + 12_000;
                    NpcSpeech.Say(Protect, $"Clear them off the {thing.Name} and I'll get to work on it!");
                }
                _repairStuckSince = 0;
                return false;
            }
            double dist = Protect.GetDistanceTo(thing);
            if (dist < _repairLastDist - 20)
            {
                _repairLastDist = dist;
                _repairStuckSince = _now;
            }
            if (_now >= _repairNextPath || !Protect.IsMoving)
            {
                _repairNextPath = _now + 3000;
                var to = new Vector3(thing.X, thing.Y, thing.Z);
                // no nearer for a few seconds (a path the navmesh won't give): straight there
                if (_repairStuckSince > 0 && _now - _repairStuckSince > 6000)
                    Protect.WalkTo(to, EscortSpeed(Protect));
                else
                    Protect.PathTo(to, EscortSpeed(Protect));
                if (_repairStuckSince == 0)
                    _repairStuckSince = _now;
            }
            return false;
        }

        /// <summary>The leader plants the stage's banner where they stand: it stays until the party goes home.</summary>
        void PlantFlag(EventNpc lead)
        {
            var flag = new GameStaticItem
            {
                Model = (ushort) Def.Flag,
                Name = Def.FlagName ?? $"Banner of {lead.GuildName}",
                X = lead.X + 40, Y = lead.Y, Z = lead.Z, Heading = lead.Heading, CurrentRegion = lead.CurrentRegion
            };
            if (flag.AddToWorld())
                Chain.Lingering.Add((flag, long.MaxValue));
            NpcSpeech.Say(lead, "The banner stands! Hold here - don't let them reach it!");
        }

        void KeepLeading()
        {
            if (_leadTo is not Vector3 to || Chain.Leader is not EventNpc lead || _now < _leadNext)
                return;
            _leadNext = _now + 3000;
            if (lead.IsWithinRadius(new Point3D((int) to.X, (int) to.Y, (int) to.Z), 250))
            {
                _leadTo = null;                         // there: they stand and fight (the brain still takes on foes)
                if (Def.Flag > 0 && lead == Protect)
                    PlantFlag(lead);
                return;
            }
            if (!lead.InCombat && (lead.Brain as StandardMobBrain)?.HasAggro != true && !lead.IsMoving)
                lead.PathTo(to, EscortSpeed(lead));
        }

        /// <summary>The stage is over: rewards on a win, its text to the zone, its leftovers taken away.</summary>
        public void Finish(bool won)
        {
            if (Outcome == StageOutcome.None)
                Outcome = won ? StageOutcome.Success : StageOutcome.Fail;
            if (won && Def.Reward != null)
                GiveRewards();
            string text = won ? Def.Success : Def.Fail;
            if (!string.IsNullOrEmpty(text))
                Announce(text, false);
            try { AutonomousWorldTalk.OnEventStage(Chain, this, Outcome == StageOutcome.Success); }
            catch (Exception) { }
            foreach (var kv in _credit)
                if (kv.Value > 0)
                    Chain.Contributors.Add(kv.Key);
            var handed = won ? HandedOn() : new List<EventNpc>();
            foreach (EventNpc h in handed)
            {
                h.Stage = null;
                h.StopMoving();
                if (h.Brain is EventAllyBrain hb)
                {
                    hb.Steered = true;
                    hb.ClearAggroList();
                }
                Chain.Handed.Add(h);
                Spawned.Remove(h);
            }
            ClearProps(won);
            foreach (EventNpc n in Spawned.ToList())
            {
                n.Stage = null;
                if (won && n == Protect && n.IsAlive && n.Role == EventRole.Protect && !Chain.Quiet)
                {
                    NpcSpeech.Say(n, Def.Thanks ?? "Thank you - I'd never have lived through that on my own.");
                    Chain.Lingering.Add((n, _now + 20_000));
                    continue;
                }
                if (n.IsAlive && n.ObjectState == GameObject.eObjectState.Active)
                    n.RemoveFromWorld();
            }
            Spawned.Clear();
            ClearWards();
            ClearMarks();
            if (Chain.Leader?.Brain is EventAllyBrain lb)
                lb.Steered = false;
            foreach (EventNpc ally in Chain.Guards.Append(Chain.Leader).Where(a => a != null && a.IsAlive))
                if (ally.Brain is StandardMobBrain ab)
                {
                    ab.ClearAggroList();
                    ally.attackComponent?.StopAttack();
                    ab.FSM?.SetCurrentState(eFSMStateType.IDLE);
                }
        }

        // ---------------------------------------------------------------- progress (the tracker)

        public double Progress => Def.Type switch
        {
            "cull" => Math.Min(1.0, Kills / (double) Math.Max(1, Def.Kill)),
            "defend" when Def.Boss != null => Boss == null ? 0.0 : 1.0 - Boss.Health / (double) Math.Max(1, Boss.MaxHealth),
            "defend" => _repairs.Count > 0 ? _repairAt / (double) _repairs.Count : Math.Min(1.0, Elapsed / (double) Math.Max(1, Def.DurationS)),
            "boss" => Boss == null ? 1.0 : 1.0 - Boss.Health / (double) Math.Max(1, Boss.MaxHealth),
            "escort" => Math.Min(1.0, _pathIndex / (double) Math.Max(1, Def.Path.Count)),
            "lead" => LeadProgress,
            "occupy" => 1.0 - Math.Min(1.0, Spawned.Count(n => n.IsAlive && n.IsEnemy) / (double) Math.Max(1, Def.Count + (Def.Boss != null ? 1 : 0))),
            "gather" or "clash" => Math.Min(1.0, Kills / (double) Math.Max(1, Def.Kill)),
            "intercept" => Math.Min(1.0, _pathIndex / (double) Math.Max(1, Def.Path.Count)),
            var t when IsMarkType(t) => MarksProgress,
            "wards" => _wards.Count == 0 ? 0 : Math.Min(1.0, (_wards.Count(w => w.Held) +
                (_allHeldSince > 0 ? Math.Min(1.0, (_now - _allHeldSince) / (1000.0 * Math.Max(1, Def.HoldS))) : 0)) / (_wards.Count + 1.0)),
            _ => 0
        };

        public int TimeLeft => Def.Type == "occupy" ? 0 : Math.Max(0, (Def.Type == "defend" ? Def.DurationS : Def.TimeS) - Elapsed);

        public string ProgressLine => Def.Type switch
        {
            "cull" => $"{Kills} / {Def.Kill} defeated" + (Def.Drops != null ? $" - {_dropsPicked} / {Math.Max(1, Def.Need)} {Def.Drops.Node?.Name ?? "found"}" : ""),
            var t when IsMarkType(t) => MarksLine,
            "lead" => LeadLine,
            "defend" when Def.Boss != null && Boss != null => $"{Boss.Name}: {Boss.HealthPercent}% health" + (Protect != null ? $" - {Protect.Name}: {Protect.HealthPercent}%" : ""),
            "defend" => Protect != null ? $"{Protect.Name}: {Protect.HealthPercent}% health" +
                (_repairs.Count > 0 ? $" - {_repairAt} / {_repairs.Count} {Def.RepairName}s set right" : "") : "",
            "boss" => Boss != null ? $"{Boss.Name}: {Boss.HealthPercent}% health" : "",
            "escort" => Chain.Leader != null ? $"{Chain.Leader.Name}: {Chain.Leader.HealthPercent}% health" : "",
            "occupy" => $"{Spawned.Count(n => n.IsAlive && n.IsEnemy)} still hold it" + (Boss != null && Boss.IsAlive ? $" - {Boss.Name} among them" : ""),
            "gather" => $"{Kills} / {Def.Kill} {(Def.Deliver ? "delivered" : "gathered")}" + (Protect != null ? $" - {Protect.Name}: {Protect.HealthPercent}%" : ""),
            "clash" => $"{Kills} / {Def.Kill} defeated",
            "intercept" => Boss != null ? $"{Boss.Name}: {Boss.HealthPercent}% health - {Math.Max(0, Def.Path.Count - _pathIndex)} legs from safety" : "",
            "wards" => _allHeldSince > 0
                ? $"All {_wards.Count} wards held - {Math.Max(0, Def.HoldS - (int) ((_now - _allHeldSince) / 1000))} s more"
                : $"Wards held: {_wards.Count(w => w.Held)} / {_wards.Count}" + (_wards.Any(w => !w.Held) ? $" ({string.Join(", ", _wards.Where(w => !w.Held).Select(w => w.Name))} still theirs)" : ""),
            _ => ""
        };

        // ---------------------------------------------------------------- spawning (scaled to who is here)

        int MobLevel(int[] range)
        {
            int lo = range == null || range.Length == 0 ? 1 : range[0];
            int hi = range == null || range.Length < 2 ? lo : range[1];
            // the event's own level, always (owner 2026-11-02: an event "scaled up" to a level-42 bot was too hard for the
            // lower players there - higher people are scaled down instead: gameutils/LevelScaling.cs)
            return Util.Random(lo, hi);
        }

        static MobDef Pick(List<MobDef> mobs) => mobs[Util.Random(mobs.Count - 1)];

        readonly Dictionary<EventNpc, long> _quietSince = new();
        long _nextStraggler;

        /// <summary>The last few of a cull that nobody has fought for a minute - one that came up in a hole, under the
        /// ground or behind a wall - are brought out near the people fighting (owner 2026-11-23, Bugs & Fixes: the
        /// Spraggon Warren "only spawned 11 of the 12 spraggons ... Me or the bots couldn't find the last one").</summary>
        void BringStragglers(long now)
        {
            if (now < _nextStraggler)
                return;
            _nextStraggler = now + 5000;
            var people = Chain.PeopleNear(CenterPoint, RadiusUnits * 1.6).ToList();
            if (people.Count == 0)
                return;
            foreach (EventNpc n in Spawned.Where(n => n.IsAlive && n.Role == EventRole.Hostile).ToList())
            {
                if (n.InCombat || (n.Brain as StandardMobBrain)?.HasAggro == true || !_quietSince.TryGetValue(n, out long since))
                {
                    _quietSince[n] = now;
                    continue;
                }
                if (now - since < 60_000)
                    continue;
                GameLiving near = people.OrderBy(p => p.GetDistanceTo(n)).First();
                Vector3 at = Chain.Around(new Vector3(near.X, near.Y, near.Z), 500);
                n.MoveTo(n.CurrentRegionID, (int) at.X, (int) at.Y, (int) at.Z, n.Heading);
                n.SpawnPoint = new Point3D((int) at.X, (int) at.Y, (int) at.Z);
                _quietSince[n] = now;
            }
        }

        /// <summary>A swarm wave: a crowd of weak ones - green, in a siege or not, a tenth of an ordinary green's health and
        /// a tenth of its blow (owner 2026-12-04, the Dergan Island hold: "at least 30 to 40 blues showed up ... we did not
        /// stand a chance ... They need to be green only ... 10% the health of a normal green, and do 10% of the damage"),
        /// smaller, short sight - each sent after
        /// someone in the fight picked at random (owner 2026-12-03: "undisciplined and going for random targets in the
        /// event would be fun and chaotic ... which gives the taunters something to do"): for the classes that hit many
        /// at once, and the groups that keep their healers and casters covered.</summary>
        void SpawnSwarm(SwarmDef sw, Vector3 from)
        {
            List<GameLiving> targets = InTheFight();
            int standing = Spawned.Count(x => x.IsAlive && x.Swarmling);
            int n = SwarmSize(targets.Count, Chain.Def.Manual, sw.Min, standing);
            if (n <= 0)
                return;
            if (!string.IsNullOrEmpty(sw.Say))
                Announce(sw.Say, false);
            sbyte tier = MonsterTiers.Green;
            for (int i = 0; i < n; i++)
            {
                GameLiving goal = targets.Count > 0 ? targets[Util.Random(targets.Count - 1)] : Protect;
                EventNpc npc = SpawnHostile(sw.Mob, Chain.Around(from, 500), goal);
                if (npc == null)
                    continue;
                npc.Swarmling = true;
                MonsterTiers.SetTier(npc, tier);
                npc.HealthMult = SwarmHealth;            // (not the siege's toughness, nor the world's: a tenth of a green)
                npc.Health = npc.MaxHealth;
                npc.DamageFactor = SwarmDamage;
                npc.Size = (byte) Math.Max(10, Math.Round(npc.Size * SwarmSize3D));
                if (npc.Brain is EventMobBrain b)
                    b.AggroRange = SwarmAggro;
            }
        }

        /// <summary>Everyone in the fight: the players and bots there, and the event's own people (the one kept alive, the
        /// giver and their guards).</summary>
        List<GameLiving> InTheFight()
        {
            var list = Chain.PeopleNear(CenterPoint, RadiusUnits * 1.5).ToList();
            if (Protect != null && Protect.IsAlive && !list.Contains(Protect))
                list.Add(Protect);
            if (Chain.Leader is EventNpc l && !list.Contains(l))
                list.Add(l);
            foreach (EventNpc g in Chain.Guards)
                if (g.IsAlive && g.ObjectState == GameObject.eObjectState.Active && !list.Contains(g))
                    list.Add(g);
            return list;
        }

        /// <summary>The place's own monsters fighting on the event's ground (one that came in while the fight was on).</summary>
        int ResidentsFighting(Point3D at, double units) =>
            Chain.Region == null ? 0 : Chain.Region.GetNPCsInRadius(at, (ushort) Math.Min(65000, units))
                .Count(n => n is not EventNpc && n.Realm == eRealm.None && n.IsAlive && n.InCombat && n.Brain is not IControlledBrain);

        EventNpc SpawnHostile(MobDef m, Vector3 at, GameLiving target)
        {
            if (m == null)
                return null;
            var npc = Chain.Make(m.Template, m.Name, MobLevel(m.Level), m.Model, m.Size, m.Equipment, m.Guild, at, EventRole.Hostile, this);
            if (npc == null)
                return null;
            Spawned.Add(npc);
            if (Chain.Toughness > 1.001 || WorldDifficulty.EventTough > 1.001)
            {
                npc.HealthMult *= Chain.Toughness;       // (a siege's enemy grown bolder: ZoneSiege)
                npc.HealthMult *= WorldDifficulty.EventTough;   // (and the world's difficulty: WorldDifficulty.cs)
                npc.Health = npc.MaxHealth;
            }
            // (an elite garrison, health_mult over 1: a con up instead - EventCons.Apply)
            if (target != null && npc.Brain is EventMobBrain brain)
                brain.Goal = target;
            return npc;
        }

        EventNpc SpawnNpc(NpcDef d, EventRole role, Vector3? where = null)
        {
            if (d == null)
                return null;
            Vector3 at = where ?? (d.Pos != null ? Chain.ToWorld(d.Pos) : Center);
            int level = d.Level;
            var npc = Chain.MakeNpc(d, role, at, level, this);
            if (npc == null)
                return null;
            Spawned.Add(npc);
            // a boss's toughness is its con now, by head count (EventCons, owner 2026-11-22) - the file's health_mult
            // was tuned against the old levels, so it counts only for the people an event keeps alive
            npc.HealthMult = role == EventRole.Boss ? npc.ConHealth : ProtectHealth(d.HealthMult, Chain.Def.Manual);
            if (npc.IsEnemy && Chain.Toughness > 1.001)
                npc.HealthMult *= Chain.Toughness;
            npc.Health = npc.MaxHealth;
            return npc;
        }

        // ---------------------------------------------------------------- gather, intercept, clash, hunt

        /// <summary>A thing to pick up (a glowcap, a sheaf of stolen grain): peaceful, still, somewhere in the area.</summary>
        void SpawnNode()
        {
            if (Def.Nodes.Count == 0)
                return;
            MobDef m = Pick(Def.Nodes);
            var npc = Chain.Make(m.Template, m.Name, 1, m.Model, m.Size, null, m.Guild ?? "", Chain.Around(Center, RadiusUnits * 0.9),
                EventRole.Node, this);
            if (npc == null)
                return;
            npc.Flags |= GameNPC.eFlags.PEACE;
            Spawned.Add(npc);
        }

        /// <summary>A node picked: it counts for whoever picked it, it goes, and now and then a guardian jumps out.</summary>
        public void OnGathered(EventNpc node, GamePlayer player)
        {
            if (Outcome != StageOutcome.None || node.Role != EventRole.Node || !node.IsAlive || !player.IsWithinRadius(node, 300))
                return;
            if (Def.Deliver && Chain.Leader != null)
            {
                int carrying = _carried[player] = Carried(player) + 1;
                player.Out.SendMessage($"You pick {node.Name}. You carry {carrying} - bring them to {Chain.Leader.Name}.", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            }
            else
            {
                Kills++;
                _credit[player] = (_credit.TryGetValue(player, out double c) ? c : 0) + 200;
                player.Out.SendMessage(Def.Gathered ?? $"You gather {node.Name}. ({Kills}/{Def.Kill})", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            }
            Spawned.Remove(node);
            node.RemoveFromWorld();
            if (Def.Mobs.Count > 0 && Util.Chance(Def.AmbushChance))
                SpawnHostile(Pick(Def.Mobs), Chain.Around(new Vector3(player.X, player.Y, player.Z), 300), player);
        }

        /// <summary>Gather + deliver: whoever carries some and stands by the giver hands them in - they count now.</summary>
        void HandIn()
        {
            EventNpc giver = Chain.Leader;
            if (giver == null)
                return;
            foreach (GamePlayer p in _carried.Where(kv => kv.Value > 0).Select(kv => kv.Key).ToList())
            {
                if (p.ObjectState != GameObject.eObjectState.Active || p.CurrentRegion != giver.CurrentRegion || !p.IsWithinRadius(giver, DeliverReach))
                    continue;
                int n = _carried[p];
                _carried[p] = 0;
                Kills += n;
                _credit[p] = (_credit.TryGetValue(p, out double c) ? c : 0) + 200 * n;
                p.Out.SendMessage($"You hand {giver.Name} {n}. ({Math.Min(Kills, Def.Kill)}/{Def.Kill})", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
                NpcSpeech.SayTo(giver, p, Kills >= Def.Kill ? "That's the lot - wonderful!" : "Lovely. More, if you can find them!");
            }
        }

        /// <summary>The convoy walks its road, a point at a time, stopping only to fight; it wins if it gets there.</summary>
        void TickIntercept()
        {
            if (Boss == null || !Boss.IsAlive) { Outcome = StageOutcome.Success; return; }
            if (Elapsed >= Def.TimeS || _pathIndex >= Def.Path.Count && Boss.IsWithinRadius(new Point3D(
                    (int) Chain.ToWorld(Def.Path[^1]).X, (int) Chain.ToWorld(Def.Path[^1]).Y, (int) Chain.ToWorld(Def.Path[^1]).Z), 250))
            {
                Outcome = StageOutcome.Fail;
                return;
            }
            Center = new Vector3(Boss.X, Boss.Y, Boss.Z);
            if (Environment.TickCount64 < _rideHoldUntil)
                return;                                      // a ride's halt: his host is down off their horses
            // (break_at: hurt enough, he breaks off and runs on to the next stop, taking your blows as he goes)
            if (!_breaking && _breakIndex < Def.BreakAt.Count && Boss.HealthPercent <= Def.BreakAt[_breakIndex])
            {
                _breaking = true;
                Announce(_breakIndex < Def.BreakSays.Count ? Def.BreakSays[_breakIndex] : $"{Boss.Name} breaks away!", false);
                _breakIndex++;
                Boss.StopAttack();
                Boss.StopMoving();
            }
            if (_breaking)
            {
                (Boss.Brain as StandardMobBrain)?.ClearAggroList();
                if (Boss.IsAttacking)
                    Boss.StopAttack();
            }
            else if (Boss.InCombat || (Boss.Brain as StandardMobBrain)?.HasAggro == true)
                return;
            if (_pathIndex >= Def.Path.Count)
                _pathIndex = Def.Path.Count - 1;
            Vector3 to = Chain.ToWorld(Def.Path[_pathIndex]);
            if (Boss.IsWithinRadius(new Point3D((int) to.X, (int) to.Y, (int) to.Z), 200))
            {
                int stop = Def.Stops.IndexOf(_pathIndex);
                if (stop >= 0)
                    _breaking = false;                       // (at bay again)
                if (stop >= 0 && _ridesHalted.Add(_pathIndex))
                {
                    _rideHoldUntil = Environment.TickCount64 + Def.StopS * 1000L;
                    Boss.StopMoving();
                    Announce(stop < Def.StopSays.Count ? Def.StopSays[stop] : $"{Boss.Name} halts, and his host comes down round him!", false);
                    for (int i = 0; i < Def.StopCount && Def.Mobs.Count > 0; i++)
                        SpawnHostile(Pick(Def.Mobs), Chain.Around(new Vector3(Boss.X, Boss.Y, Boss.Z), 200), null);
                    return;
                }
                if (_pathIndex < Def.Path.Count - 1)
                    _pathIndex++;
                else
                    _pathIndex = Def.Path.Count;             // there: the next tick calls it lost
                return;
            }
            if (!Boss.IsMoving)
                Boss.PathTo(to, (short) Math.Max(60, Def.Speed));
        }

        /// <summary>A roaming boss walks its path round and round while nobody fights it.</summary>
        void Roam(EventNpc boss)
        {
            Vector3 to = Chain.ToWorld(Def.Path[_pathIndex % Def.Path.Count]);
            if (boss.IsWithinRadius(new Point3D((int) to.X, (int) to.Y, (int) to.Z), 200))
            {
                _pathIndex = (_pathIndex + 1) % Def.Path.Count;
                return;
            }
            if (!boss.IsMoving)
                boss.PathTo(to, (short) Math.Max(60, Def.Speed));
        }

        readonly Faction[] _sides = new Faction[2];

        /// <summary>Two sides that fight each other on sight (and anyone who comes in among them).</summary>
        void MakeSides()
        {
            for (int s = 0; s < 2; s++)
            {
                var f = new Faction();
                f.LoadFromDatabase(new DbFaction { ID = 9900 + s, Name = $"{Chain.Def.Id}:{s}", BaseAggroLevel = 100 });
                _sides[s] = f;
            }
            _sides[0].EnemyFactions.Add(_sides[1]);
            _sides[1].EnemyFactions.Add(_sides[0]);
        }

        int SideOf(EventNpc n) => n.Faction == _sides[1] ? 1 : 0;

        void SpawnSide(int side)
        {
            var mine = Def.Mobs.Where(m => m.Side == side).ToList();
            if (mine.Count == 0)
                return;
            // each side comes in from its own half of the area, and they meet in the middle
            double a = side == 0 ? Math.PI : 0;
            var from = new Vector3((float) (Center.X + Math.Cos(a) * RadiusUnits * 0.6), (float) (Center.Y + Math.Sin(a) * RadiusUnits * 0.6), Center.Z);
            EventNpc npc = SpawnHostile(Pick(mine), Chain.Around(from, RadiusUnits * 0.35), null);
            if (npc != null)
                npc.Faction = _sides[side];
        }

        // ---------------------------------------------------------------- wards (a siege's second stage)

        sealed class Ward
        {
            public Vector3 At;
            public string Name;
            public bool Held;
            public long NextPush;
            public GameStaticItem Banner;
            public GameStaticItem Marker;            // (ward_model: what shows where the ward is - a faerie ring)
        }

        readonly List<Ward> _wards = new();
        long _allHeldSince;

        /// <summary>The wards and whether each is held (the fight sim walks its party to the next one).</summary>
        public List<(Vector3 At, bool Held)> WardSpots => _wards.Select(w => (w.At, w.Held)).ToList();

        double WardUnits => Math.Max(8, Def.WardRadius) * 40;

        /// <summary>Each ward: its keeper (the stage's Boss) and Alive of its guards, round the stone.</summary>
        void StartWards()
        {
            for (int i = 0; i < Def.Wards.Count; i++)
            {
                var w = new Ward
                {
                    At = Chain.ToWorld(Def.Wards[i]),
                    Name = i < Def.WardNames.Count ? Def.WardNames[i] : (i == 0 ? "first" : i == 1 ? "second" : i == 2 ? "third" : $"ward {i + 1}")
                };
                _wards.Add(w);
                if (Def.WardModel > 0)
                {
                    w.Marker = new GameStaticItem
                    {
                        Model = Def.WardModel, Name = w.Name, X = (int) w.At.X, Y = (int) w.At.Y, Z = (int) w.At.Z, CurrentRegion = Chain.Region
                    };
                    if (!w.Marker.AddToWorld())
                        w.Marker = null;
                }
                if (Def.Boss != null)
                {
                    EventNpc keeper = SpawnNpc(Def.Boss, EventRole.Hostile, Chain.Around(w.At, WardUnits * 0.3));
                    if (keeper?.Brain is EventMobBrain kb)
                        kb.Post = new Point3D((int) w.At.X, (int) w.At.Y, (int) w.At.Z);
                }
                for (int k = 0; k < Def.Alive; k++)
                {
                    Vector3 at = Chain.Around(w.At, WardUnits * 0.8);
                    if (SpawnHostile(Pick(Def.Mobs), at, null)?.Brain is EventMobBrain gb)
                        gb.Post = new Point3D((int) at.X, (int) at.Y, (int) at.Z);
                }
            }
        }

        /// <summary>A ward is ours when none of its guards stand at it and one of us does; theirs again when they come
        /// back and none of us is there. Every ward held at once, for HoldS: won. While a ward is ours they push back
        /// at it (fewer while they still have people standing there).</summary>
        void TickWards()
        {
            if (Elapsed >= Def.TimeS) { Outcome = StageOutcome.Fail; return; }
            foreach (Ward w in _wards)
            {
                var spot = new Point3D((int) w.At.X, (int) w.At.Y, (int) w.At.Z);
                int foes = Spawned.Count(n => n.IsEnemy && n.IsAlive && n.IsWithinRadius(spot, (int) (WardUnits * 1.2)));
                bool ours = Chain.PeopleNear(spot, WardUnits).Any();
                if (!w.Held && foes == 0 && ours)
                {
                    w.Held = true;
                    w.NextPush = _now + 1000L * Math.Max(20, Def.ReinforceS);
                    if (Def.Flag >= 0)
                    {
                        w.Banner = new GameStaticItem
                        {
                            Model = (ushort) (Def.Flag > 0 ? Def.Flag : 466), Name = Def.FlagName ?? "Hibernian banner",
                            X = (int) w.At.X, Y = (int) w.At.Y, Z = (int) w.At.Z, CurrentRegion = Chain.Region
                        };
                        if (!w.Banner.AddToWorld())
                            w.Banner = null;
                    }
                    Announce(WardSay(0, w.Name) ?? $"The {w.Name} ward is ours! ({_wards.Count(x => x.Held)} of {_wards.Count})", false);
                }
                else if (w.Held && foes > 0 && !ours)
                {
                    w.Held = false;
                    if (w.Banner?.ObjectState == GameObject.eObjectState.Active)
                        w.Banner.RemoveFromWorld();
                    w.Banner = null;
                    Announce(WardSay(1, w.Name) ?? $"They have taken back the {w.Name} ward!", false);
                }
                if (w.Held && _now >= w.NextPush)
                {
                    w.NextPush = _now + 1000L * Math.Max(20, Def.ReinforceS);
                    int n = Math.Max(1, (int) Math.Round(2 * Math.Min(Scale, 2.0)));
                    if (foes < n * 2)
                    {
                        double a = Util.RandomDouble() * Math.PI * 2;
                        var from = new Vector3(w.At.X + (float) (Math.Cos(a) * WardUnits * 3), w.At.Y + (float) (Math.Sin(a) * WardUnits * 3), w.At.Z);
                        GameLiving at = Chain.PeopleNear(spot, WardUnits * 1.5).FirstOrDefault();
                        for (int i = 0; i < n; i++)
                            SpawnHostile(Pick(Def.Mobs), Chain.Around(from, 250), at);
                    }
                }
            }
            if (_wards.Count > 0 && _wards.Count(w => w.Held) >= (Def.HoldNeed > 0 ? Math.Min(Def.HoldNeed, _wards.Count) : _wards.Count))
            {
                if (_allHeldSince == 0)
                {
                    _allHeldSince = _now;
                    Announce(WardSay(2, "") ?? $"Every ward is ours - hold them for {Def.HoldS} seconds!", false);
                }
                else if (_now - _allHeldSince >= 1000L * Math.Max(1, Def.HoldS))
                    Outcome = StageOutcome.Success;
            }
            else
                _allHeldSince = 0;
        }

        /// <summary>The stage's own line for a ward taken (0), lost (1), all held (2) - or null for the usual one.</summary>
        string WardSay(int i, string name) => i < Def.WardSays.Count && !string.IsNullOrWhiteSpace(Def.WardSays[i])
            ? Def.WardSays[i].Replace("{name}", name).Replace("{n}", _wards.Count(x => x.Held).ToString())
                .Replace("{count}", _wards.Count.ToString()).Replace("{hold}", Def.HoldS.ToString())
            : null;

        void ClearWards()
        {
            foreach (Ward w in _wards)
            {
                if (w.Banner?.ObjectState == GameObject.eObjectState.Active)
                    w.Banner.RemoveFromWorld();
                if (w.Marker?.ObjectState == GameObject.eObjectState.Active)
                    w.Marker.RemoveFromWorld();
            }
            _wards.Clear();
        }

        // ---------------------------------------------------------------- who took part

        static GameLiving Credit(GameObject source)
        {
            if (source is GameNPC { Brain: IControlledBrain cb } && cb.GetLivingOwner() is GameLiving owner)
                return owner;
            return source as GameLiving;
        }

        public void OnDamaged(EventNpc npc, GameObject source, int amount)
        {
            if (!npc.IsEnemy || amount <= 0)
                return;
            GameLiving who = Credit(source);
            if (who is GamePlayer || who is GameBot)
                _credit[who] = (_credit.TryGetValue(who, out double c) ? c : 0) + amount;
        }

        /// <summary>One of the event's monsters' foes was healed (GameLivingEvent.EnemyHealed, EventNpc.Notify): the healer
        /// did their part if the one healed did theirs - or is one the event has you keep alive.</summary>
        public void OnHealed(GameLiving healed, GameObject source, int amount)
        {
            if (amount <= 0 || healed == null)
                return;
            GameLiving who = Credit(source);
            if (who is not (GamePlayer or GameBot))
                return;
            bool counts = healed is EventNpc { IsEnemy: false } || (_credit.TryGetValue(healed, out double hc) && hc > 0)
                || Chain.Contributors.Contains(healed);
            if (counts)
                _credit[who] = (_credit.TryGetValue(who, out double c) ? c : 0) + amount;
        }

        /// <summary>Has done their part in this run of the chain: this stage or an earlier one.</summary>
        public bool Contributed(GameLiving l) =>
            l != null && ((_credit.TryGetValue(l, out double c) && c > 0) || Chain.Contributors.Contains(l));

        public void OnDied(EventNpc npc, GameObject killer)
        {
            if (!npc.IsEnemy)
                return;
            GameLiving who = Credit(killer);
            if (npc.Role == EventRole.Hostile && (Def.Type != "clash" || who is GamePlayer || who is GameBot))
                Kills++;
            if (Def.Type == "cull")
                MaybeDrop(npc);
            if (KeysRescue)
                KeeperDied(npc, killer);
            if (who is GamePlayer || who is GameBot)
                _credit[who] = (_credit.TryGetValue(who, out double c) ? c : 0) + npc.MaxHealth * 0.1;
        }

        /// <summary>How many more come with more people (owner 2026-11-02, the Bri Leith tower siege with a full group:
        /// "way too many enemies spawned ... if one person tries to take it on, they will be overwhelmed. But a full group
        /// should be able to take care of it with only little difficulty, and a half group it would be a challenge but
        /// doable"): the base counts are for one or two; four people see about half as many again, eight twice as many,
        /// never more - a group's healing and crowd control grow faster than its head count.</summary>
        /// <summary>Extra monsters an event adds for its crowd (owner 2026-12-02: "only 1 extra spawn per person after 5 ...
        /// if there are 5 fighting the boss, he spawns 1 add. If there are 6, he spawns 2. 7, 3, and 3 is the cap").</summary>
        public static int AddsFor(int engaged) => Math.Clamp(engaged - 4, 0, 3);

        /// <summary>How many a defend stage's next wave brings (owner 2026-12-03: "make sure that parameters are fair and
        /// winnable, even if it's challenging"): the file's count and the crowd's adds, but never so many that more than a
        /// wave and a half stand at once - with the leftovers of the stage before counted as standing.</summary>
        /// <summary>Someone an event keeps alive: the file's health, up to three times - five for a siege's (a manual
        /// chain's), whose waves are a war band's (owner 2026-12-03: the Dergan Island hold).</summary>
        public static double ProtectHealth(double file, bool siege) => Math.Max(1, Math.Min(siege ? 5.0 : 3.0, file));

        /// <summary>Where a stage is fought: its circle and a margin, each wave's spot and the wards - the ground the
        /// place's own monsters are held off while it runs (ChainRuntime.HoldResidents). Not a moving fight (an escort,
        /// a convoy, a hunt) or an occupation, which hold a road for as long as nobody comes - nor a gathering (owner
        /// 2026-12-07, Bugs and Fixes, Mushrooms for Mardagh: "It's mainly the boss fights where you'd want to clear out mobs
        /// from and point holding, not events like this" - picking among the place's own monsters is the gathering).</summary>
        public static List<(Vector3 at, double units)> HoldAreas(StageDef def, Vector3 center, Func<double[], Vector3> toWorld)
        {
            var list = new List<(Vector3, double)>();
            if (def == null || def.Type is "escort" or "intercept" or "occupy" or "gather" || def.Path.Count > 1)
                return list;
            if (center != Vector3.Zero)
                list.Add((center, def.Radius * 40 + 600));
            foreach (double[] f in (def.Waves?.From ?? new()).Concat(def.Adds?.From ?? new()))
                list.Add((toWorld(f), 1400));
            foreach (double[] w in def.Wards)
                list.Add((toWorld(w), def.WardRadius * 40 + 600));
            foreach (MarkDef m in def.Marks.Where(m => m?.At != null))
                list.Add((toWorld(m.At), 900));
            return list;
        }

        /// <summary>How many a swarm wave brings (owner 2026-12-03: "'zerg' type spawns, where there are a lot of mobs that
        /// are meant to overwhelm due to numbers, but they have to be weak ... 2 per person/bot/npc seems fair to me, and
        /// maybe for the sieges, 3 per"): two for everyone in the fight - players, bots, the event's own people - three in a
        /// siege, at least the file's minimum; never more than forty of them standing at once.</summary>
        public static int SwarmSize(int heads, bool siege, int min, int standing)
        {
            int n = Math.Max(Math.Max(1, min), Math.Max(0, heads) * (siege ? 3 : 2));
            return Math.Clamp(Math.Min(n, SwarmCap) - standing, 0, n);
        }

        public const int SwarmCap = 40;              // swarmlings standing at once, at most
        public const double SwarmHealth = 0.1;       // a swarmling's health against an ordinary green (owner 2026-12-04)
        public const double SwarmDamage = 0.1;       // and its blows: a tenth of a green's
        public const double SwarmSize3D = 0.8;       // and its size: the young, the raw, the runts
        public const int SwarmAggro = 450;           // and how far it notices anyone (11 m): it goes where it is sent

        public static int WaveSize(int count, int people, int standing)
        {
            int n = Math.Max(1, count + AddsFor(people));
            int most = n + (n + 1) / 2;
            return Math.Clamp(most - standing, 0, n);
        }

        /// <summary>How exposed someone is to an add: healers first, then casters, then the rest.</summary>
        public static int Frailty(GameLiving l)
        {
            ICharacterClass cls = l is GamePlayer p ? p.CharacterClass : l is GameBot b ? b.CharacterClass : null;
            if (cls == null)
                return 2;
            var c = (eCharacterClass) cls.ID;
            return BotPartyRoles.IsHealingClass(c) ? 0 : CasterCounter.IsCasterClass(c) ? 1 : 2;
        }

        /// <summary>The ones the adds go for: the frailest first, the nearest to the fight among equals.</summary>
        static List<GameLiving> Vulnerable(IEnumerable<GameLiving> people, GameObject near) =>
            people.Where(p => p.IsAlive).OrderBy(Frailty).ThenBy(p => near == null ? 0 : p.GetDistanceTo(near)).ToList();

        double ComputeScale()
        {
            int people = Chain.PeopleNear(CenterPoint, RadiusUnits * 1.5).Count();
            return Math.Min(2.0, 1.0 + 0.15 * Math.Max(0, people - 1));
        }

        /// <summary>The people here, for the stages whose numbers go by head count rather than the scale.</summary>
        public int PeopleHere => Chain.PeopleNear(CenterPoint, RadiusUnits * 1.5).Count();
        public int PlayersHere => Math.Max(1, Chain.PeopleNear(CenterPoint, RadiusUnits * 1.5).Count(p => p is GamePlayer));

        /// <summary>Gold, silver or bronze by share of the work (damage dealt to the event's monsters, kills), bronze for
        /// being there; experience as a share of your level, money by your level, and the stage's items by chance - each
        /// at your level where it has level versions. Bots are paid as players are.</summary>
        void GiveRewards()
        {
            // only those who did something - hurt its monsters, healed one who did, carried, freed, lit (owner 2026-12-19:
            // "You shouldn't count as participating in an event at all unless you've contributed in some way ... This
            // should apply to getting participation experience as well") - standing about in its circle earns nothing
            var people = new HashSet<GameLiving>(_credit.Where(kv => kv.Value > 0).Select(kv => kv.Key));
            double best = _credit.Count > 0 ? _credit.Values.Max() : 0;
            RewardDef r = Def.Reward;
            var items = new List<ItemRewardDef>(r.Items ?? new List<ItemRewardDef>());
            if (r.Item != null)
                items.Add(r.Item);
            foreach (GameLiving who in people)
            {
                if (who.ObjectState != GameObject.eObjectState.Active || who.CurrentRegion != Chain.Region)
                    continue;
                double c = _credit.TryGetValue(who, out double v) ? v : 0;
                int tier = best > 0 && c >= best * 0.5 ? 3 : best > 0 && c >= best * 0.15 ? 2 : 1;
                double mult = tier == 3 ? 1.0 : tier == 2 ? 0.7 : 0.4;
                string medal = tier == 3 ? "Gold" : tier == 2 ? "Silver" : "Bronze";
                DOL.GS.Reputation.ReputationService.OnEventStage(who, Chain, tier);   // the event's faction (scripts/reputation)
                // a share of a level, and at least twice what the same time spent grinding would pay (ContentXp,
                // owner 2026-12-03: "the time spent doing events [should] reward you better than the time spent grinding")
                long xp = (long) (ContentXp.EventStage(who.Level, r.XpPct) * ContentXp.Rate * mult);
                xp = (long) (xp * ZoneRates.EventFactor(who, $"{Chain.Def.Title}/{Def.Name}"));   // first time today: 1.5x (ZoneRates)
                long copper = (long) (r.CopperPerLevel * who.Level * mult);
                // the reward chest's share: the best medal so far, and the items won (rolled here, handed over at the chest)
                if (!Chain.Shares.TryGetValue(who, out TreasureChests.Share share))
                    Chain.Shares[who] = share = new TreasureChests.Share();
                share.Tier = Math.Max(share.Tier, tier);
                if (who is GamePlayer)
                    foreach (ItemRewardDef it in items)
                    {
                        int chance = string.IsNullOrEmpty(it.Id) ? 0 : tier == 3 ? it.GoldChance : tier == 2 ? it.SilverChance : 0;
                        if (chance > 0 && Util.Chance(chance))
                            share.Items.Add(it.Id);
                    }
                Chain.SpoilsAt = SpoilsSpot();           // (where it ended: Safe for a carry or the road home)
                if (who is GameBot bot)
                {
                    if (xp > 0 && bot.Level < 50)
                        bot.GainExperience(new GainedExperienceEventArgs(xp, 0, 0, 0, 0, 0, false, false, eXPSource.Quest));
                    if (copper > 0)
                        AutonomousBotEconomy.AddMoney(bot.DatabaseID, copper);
                    continue;
                }
                if (who is not GamePlayer p)
                    continue;
                p.Out.SendMessage($"{Chain.Def.Title}: {Def.Name} complete - {medal} contribution.", eChatType.CT_Important, eChatLoc.CL_SystemWindow);
                if (!Chain.Private)
                    Achievements.EventStage(p, Chain.Def.Title, tier);   // (gameutils/Achievements.cs)
                int marks = (int) Math.Round((r.Tokens > 0 ? r.Tokens : Math.Max(1, r.XpPct / 4)) * mult);
                if (marks > 0 && GameServer.Database.FindObjectByKey<DbItemTemplate>(EventTokenMerchant.MarkId) is DbItemTemplate mark)
                {
                    DbInventoryItem m = GameInventoryItem.Create(mark);
                    if (p.Inventory.AddTemplate(m, marks, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack))
                    {
                        p.Out.SendMessage($"You receive {marks} {mark.Name}{(marks > 1 ? "s" : "")}.", eChatType.CT_Loot, eChatLoc.CL_SystemWindow);
                        LootFeed.Item(p, mark, marks);
                    }
                }
                if (xp > 0 && p.Level < 50)
                    p.GainExperience(eXPSource.Quest, xp, false);
                if (copper > 0)
                {
                    p.AddMoney(copper, "You are rewarded {0}.");
                    LootFeed.Money(p, copper);
                }
            }
        }

        /// <summary>An event item at the taker's level: its level version (<id>_lNN, in fives - named_uniques.py makes them)
        /// at or below your level, else the item itself.</summary>
        public static DbItemTemplate ItemAtLevel(string id, int level)
        {
            for (int l = Math.Min(50, level) / 5 * 5; l >= 5; l -= 5)
                if (GameServer.Database.FindObjectByKey<DbItemTemplate>($"{id}_l{l}") is DbItemTemplate v)
                    return v;
            return GameServer.Database.FindObjectByKey<DbItemTemplate>(id);
        }

        /// <summary>Who hears a stage's words (owner 2026-12-07, Bugs and Fixes: "the announcement only plays if you're in
        /// the area for that event. That way when a new event step happens, it's obvious it's for the event you're
        /// participating in"): those about its ground (two and a half times its circle, 100 m at least), and those who
        /// were at one of its stages in the last two minutes (a stage that moves on - an escort, the next stage's spot).
        /// The rest of the zone sees it on the map and the tracker.</summary>
        public bool InArea(GamePlayer p)
        {
            if (p == null)
                return false;
            if (Chain.NearAt.TryGetValue(p, out long at) && _now - at < 120000)
                return true;
            Vector3 c = Center != Vector3.Zero ? Center : LeaderSpot;
            if (c == Vector3.Zero && Boss != null && Boss.ObjectState == GameObject.eObjectState.Active)
                c = new Vector3(Boss.X, Boss.Y, Boss.Z);
            if (c == Vector3.Zero)
                return true;                                 // (nowhere to measure from: as before)
            double r = Math.Max(RadiusUnits * 2.5, 4000);
            return Vector3.DistanceSquared(new Vector3(p.X, p.Y, p.Z), c) <= r * r;
        }

        /// <summary>Who you keep alive here, for a shield over their heads (owner 2026-12-07, Bugs and Fixes: "for certain
        /// event steps, like guarding an NPC, put a shield icon over their head"): "#EVWARD|oid,oid" every few seconds to
        /// those about (the client lets a mark go when it stops hearing of it).</summary>
        void SayWards()
        {
            var oids = new List<int>();
            if (Protect != null && Protect.IsAlive && Protect.ObjectState == GameObject.eObjectState.Active)
                oids.Add(Protect.ObjectID);
            if (Def.Type == "escort" && Chain.Leader is EventNpc l && l != Protect && l.IsAlive && l.ObjectState == GameObject.eObjectState.Active)
                oids.Add(l.ObjectID);
            // and the stage's boss, a crest over its head (owner 2026-12-08: "a boss marker over the event boss' head for
            // those stages along with the guard icon you already made")
            int boss = Boss != null && Boss.IsAlive && Boss.ObjectState == GameObject.eObjectState.Active ? Boss.ObjectID : 0;
            foreach (EventNpc f in _followers.Concat(_freed))  // (the freed on the road home: a shield over each)
                if (f.IsAlive && f.ObjectState == GameObject.eObjectState.Active && !oids.Contains(f.ObjectID))
                    oids.Add(f.ObjectID);
            // who carries the stage's things off, holds a key, bears one (owner 2026-12-19: "you should get a glow or flag
            // UI icon or something to help identify who has the flag, so you know who to defend")
            var carriers = CarrierMarks();
            if (carriers.Count > 0)
                foreach (GamePlayer p in Chain.PlayersInZone().Where(p => InArea(p) || IsCarrying(p) || HoldsKey(p)))
                    NewClient.Send(p, "#EVCARRY|" + string.Join(",", carriers));
            if (oids.Count == 0 && boss == 0)
                return;
            foreach (GamePlayer p in Chain.PlayersInZone().Where(InArea))
            {
                if (oids.Count > 0)
                    NewClient.Send(p, "#EVWARD|" + string.Join(",", oids));
                if (boss != 0)
                    NewClient.Send(p, "#EVBOSS|" + boss);
            }
        }

        /// <summary>The event's horn for those about it (owner 2026-12-08): "#EVSND|stage|realm" as a stage begins, the
        /// keep-upgrade fanfare in their realm's version.</summary>
        public void Horn()
        {
            if (Chain.Quiet)
                return;
            foreach (GamePlayer p in Chain.PlayersInZone().Where(InArea))
                NewClient.Send(p, "#EVSND|stage|" + ChainRuntime.RealmWord(p));
        }

        /// <summary>Those about it now (InArea), for the breather's words before the stage is let go.</summary>
        public List<GamePlayer> About() => Chain.PlayersInZone().Where(InArea).ToList();

        void Announce(string text, bool start)
        {
            if (string.IsNullOrEmpty(text) || Chain.Quiet)
                return;
            foreach (GamePlayer p in Chain.PlayersInZone().Where(InArea))
            {
                if (start)
                    p.Out.SendMessage($"{Chain.Def.Title}: {Def.Name}", eChatType.CT_ScreenCenter, eChatLoc.CL_SystemWindow);
                p.Out.SendMessage(text, eChatType.CT_Important, eChatLoc.CL_SystemWindow);
            }
        }
    }
}
