/*
 * ECHOES - the Veilblade's mist copies (designed with the owner 2026-12-24; playerclasses/hibernia/ClassVeilblade.cs).
 *
 * An echo is left by an evade, and by a side, back or chain style that lands: one at a time, two from Veilcraft 15, three
 * from 30, EchoLifeMs each. It is solid, dressed and named as you are; it swings when you swing, the same swing, hit or miss.
 *
 * Which of you is it? (Ryan, 26 Dec 2026: "each of the Veilblade's clones and the Veilblade themselves will detaunt the mob,
 * except for one at random, who will taunt".) What a monster holds against you is one pool; one body of you - an echo, or
 * you - holds all of it, drawn by lot. It is drawn again every DrawMs, when an echo appears and when the one who held it
 * goes. The pool itself is your threat on the monster's own list, so a tank who holds more keeps it, and nobody else in the
 * group is ever given a monster by it. Enemy players' bots draw the same lot, each for itself.
 * Striking an echo hurts, wrings the head and enrages: its next blow at you is harder (RageStep a time, three times at
 * most) - or, if that lands on another echo, or on nothing because you evaded, it is the harder for the one who struck it.
 * Nobody but you and your echoes ever feels the rage.
 *   Shatter     every echo rushes your target and bursts on it
 *   Mist-step   you and an echo change places (the one behind your foe first), and it takes what you held
 *   Bewilder    every echo cries out: the foes about them strike at each other; the great ones only turn on the echoes
 *   Feth Fiada  every echo spent: unseen for a moment, longer with more
 * Its own arm is among the weakest of all who fight hand to hand: the echoes are its damage.
 * Bots play it too (BotTurn): from their own blows and evades, with the same echoes and the same waits.
 */
using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using DOL.AI.Brain;
using DOL.Database;
using DOL.GS.PacketHandler;

namespace DOL.GS
{
    /// <summary>A copy of someone that monsters may strike (AbstractServerRules.IsAllowedToAttack).</summary>
    public interface IDecoy { }

    /// <summary>An Enchanter's Mirror Image.</summary>
    public sealed class MirrorImage : GameNPC, IDecoy { }

    public sealed class EchoNpc : GameNPC, IDecoy
    {
        public GameLiving Of;
        public long Until;
        public bool Rushing;
        private bool _going;

        /// <summary>As hurt as the one it copies: nothing about it tells which is which.</summary>
        public override byte HealthPercent => Of != null && Of.IsAlive ? Of.HealthPercent : base.HealthPercent;

        // nothing hurts it: whatever strikes it, it is gone
        public override void TakeDamage(GameObject source, eDamageType damageType, int damageAmount, int criticalAmount) => Struck(source as GameLiving);

        public override void OnAttackedByEnemy(AttackData ad)
        {
            if (ad?.Attacker != null && ad.Attacker != Of)
                Struck(ad.Attacker);
        }

        private void Struck(GameLiving by)
        {
            if (_going || Rushing)
                return;
            _going = true;
            Echoes.OnStruck(this, by);
            new ECSGameTimer(this, _ => { Echoes.Fade(this); return 0; }, 150);      // (the blow is seen to land first)
        }

        public override void SaveIntoDatabase() { }
    }

    public static class Echoes
    {
        public const string Spec = "Veilcraft";
        public const int MaxEchoes = 3;
        public const int EchoLifeMs = 12000;
        public const int VanishPerEchoMs = 1500;
        public const double MirrorShare = 0.28;         // each echo's copy of your blow, at Veilcraft 50 (CraftFloor of it at 1)
        public const double ShatterShare = 1.65;        // each echo's burst, of your usual blow, at Veilcraft 50
        public const double StingShare = 1.2;           // what an echo struck does to the one who struck it, of the same
        public const double CraftFloor = 0.65;          // (how much of all three is there at Veilcraft 1)
        public const int RushSpeed = 700, RushMaxMs = 900, RushReach = 110, StandOff = 95;
        public const int SwapChance = 50, SwapAgainMs = 2500, SwapAfterMs = 250, SwapReach = 450, SwapFall = 120;   // (% a time, with every echo out)
        public const int DrawMs = 5000, DrawAgainMs = 1200, DrawReach = 900;
        public const int RageMost = 3, RageMs = 10000;
        public const double RageStep = 0.25, SelfRageStep = 0.35, RageOfHealth = 0.2;   // (never more than a fifth of your health on top)
        public const int BewilderMs = 3000, GreatMs = 2000, BewilderReach = 400, VictimReach = 700;
        public const int ShatterAt = 3, StepAt = 8, BewilderAt = 20, VanishAt = 25;     // Veilcraft

        /// <summary>Veilcraft, 0 .. 1 (50 and more).</summary>
        public static double Craft(int spec) => Math.Clamp(spec, 0, 50) / 50.0;
        private static double Grown(int spec) => CraftFloor + (1 - CraftFloor) * Craft(spec);
        public static int EchoesFor(int spec) => spec >= 30 ? 3 : spec >= 15 ? 2 : 1;
        public static double MirrorFor(int spec) => MirrorShare * Grown(spec);
        public static double ShatterFor(int spec) => ShatterShare * Grown(spec);
        public static int StingFor(double blow, int spec, int rage = 0) => Math.Max(2, (int) Math.Round(blow * StingShare * Grown(spec) * (1 + SelfRageStep * Math.Clamp(rage, 0, RageMost))));
        /// <summary>How much harder an enraged blow falls on a Veilblade.</summary>
        public static double RageFactor(int rage, int amount, int maxHealth) => amount <= 0 || rage <= 0 ? 1
            : 1 + Math.Min(amount * RageStep * Math.Min(rage, RageMost), maxHealth * RageOfHealth) / amount;

        private static int SpecOf(GameLiving l) => Math.Max(1, l?.GetModifiedSpecLevel(Spec) ?? 1);

        /// <summary>How long Bewilder holds a monster of this con (grey .. purple), ms.</summary>
        public static int BewilderFor(sbyte tier, bool great, int spec)
        {
            int ms = BewilderMs + (int) (1500 * Craft(spec));
            return great || tier >= MonsterTiers.Purple ? GreatMs : tier >= MonsterTiers.Red ? Math.Min(ms, 2500) : ms;
        }

        private sealed class Veil
        {
            public readonly List<EchoNpc> List = new();
            public double Blow;                                   // your usual blow (a running mean)
            public bool Ready;                                    // the client's figures made once (Warm)
            public long NextStep, NextShatter, NextBewilder, NextVanish;   // (a bot's waits: a player's are its spells')
            public long NextSwap;
            public int Side, Gen;                                 // (Gen: one more with each new echo, and everyone draws again)
            public string Lit;
            public int Made, Wasted, Mirrored, Burst, Own, Stung, Drawn, Away, Raged, Swapped;        // (the prototype's tally: /veil tally)
        }

        /// <summary>What one foe is taken in by: whom of the Veilblade it holds to be the one, its rage, its bewilderment.</summary>
        private sealed class Mark
        {
            public GameLiving Of, Holder;                        // whose lot, and who drew it
            public long Next, Quiet;
            public int Gen;
            public GameLiving AngryAt;
            public int Rage;
            public long RageUntil, StungAt;
            public GameLiving By, Victim;                        // bewildered: by whom, and at whom it strikes
            public long BewilderedUntil;
            public bool Great;
        }

        private static readonly ConditionalWeakTable<GameLiving, Veil> _veils = new();
        private static readonly ConditionalWeakTable<GameLiving, Mark> _marks = new();

        /// <summary>Every echo told in the console (test servers: an empty file "veil-log" beside the server).</summary>
        private static readonly bool Logged = System.IO.File.Exists("veil-log");
        private static void Log(string s) { if (Logged) Console.WriteLine("[Veil] " + s); }

        private static long Now => GameLoop.GameLoopTime;
        public static bool IsOn(GameLiving l) => l is GamePlayer or GameBot && HibernianKits.ClassOf(l) == (int) eCharacterClass.Veilblade;

        /// <summary>The first figures take a client a moment to build: three made and let go out of a fight, so none is in one
        /// (as its first poll in the world comes: ActionCombat.PollReady).</summary>
        public static void Warm(GamePlayer l)
        {
            if (!IsOn(l))
                return;
            Veil v = _veils.GetOrCreateValue(l);
            if (v.Ready || l.InCombat || l.IsStealthed || l.IsOnHorse || !l.IsAlive)
                return;
            v.Ready = true;
            for (int i = 0; i < MaxEchoes; i++)
            {
                int n = i;
                new ECSGameTimer(l, _ =>
                {
                    if (!l.InCombat && l.ObjectState == GameObject.eObjectState.Active)
                        Make(l, new Point3D(l.X, l.Y, l.Z), null, Now + 1000 * (MaxEchoes - n) + 1500);
                    return 0;
                }, 1500 + 1000 * i);
            }
        }

        public static List<EchoNpc> Living(GameLiving l)
        {
            if (l == null || !_veils.TryGetValue(l, out Veil v))
                return new List<EchoNpc>();
            lock (v.List)
                return v.List.Where(e => e.ObjectState == GameObject.eObjectState.Active && !e.Rushing).ToList();
        }

        public const int AllOfUs = 289;                 // the last Piercing style: the echoes strike twice as hard with it

        // ------------------------------------------------------------------ made

        /// <summary>A timed evade: where you stood, an echo.</summary>
        public static void OnEvade(GameLiving l, GameLiving from)
        {
            if (IsOn(l))
            {
                if (from != null && _marks.TryGetValue(from, out Mark m) && m.Rage > 0 && m.AngryAt == l && Now < m.RageUntil)
                    Sting(l, from, true);                        // (all that rage, and nothing there: its own)
                Leave(l, from, new Point3D(l.X, l.Y, l.Z), "evade");
            }
        }

        /// <summary>A blow of yours landed: the echoes strike with you; a side / back or chain style leaves one more.</summary>
        public static void OnBlow(GameLiving l, AttackData ad)
        {
            if (!IsOn(l) || ad?.Target == null || !ad.IsMeleeAttack || ad.AttackResult is not (eAttackResult.HitUnstyled or eAttackResult.HitStyle))
                return;
            Veil v = _veils.GetOrCreateValue(l);
            int blow = ad.Damage + ad.CriticalDamage;
            v.Blow = v.Blow <= 0 ? blow : v.Blow * 0.7 + blow * 0.3;
            v.Own += blow;
            double share = MirrorFor(SpecOf(l)) * (ad.Style is { ID: AllOfUs } ? 2 : 1);
            foreach (EchoNpc e in Living(l))
                if (e.IsWithinRadius(ad.Target, 350))
                {
                    Near(ad.Target, $"#VEIL|cut|{ad.Target.ObjectID}|{e.ObjectID}");
                    v.Mirrored += Hurt(l, ad.Target, Math.Max(1, (int) Math.Round(blow * share)), ad.DamageType);
                }
            if (ad.Style != null && ad.Style.Spec == Specs.Piercing && ActionCombat.KindOf(ad.Style) is "position" or "chain")
                Leave(l, ad.Target, null, ActionCombat.KindOf(ad.Style));
            if (l is GameBot bot)
                BotTurn(bot, v, ad.Target);
        }

        /// <summary>You swung, and hit or didn't: your echoes swing with you, the same swing (WeaponAction).</summary>
        public static void OnSwing(GameLiving l, AttackData ad)
        {
            if (!IsOn(l) || ad?.Target == null || !ad.IsMeleeAttack)
                return;
            byte result = ad.AttackResult switch
            {
                eAttackResult.Missed or eAttackResult.Fumbled or eAttackResult.Parried or eAttackResult.Blocked or eAttackResult.Evaded => 0,   // (it turned yours aside: theirs just miss)
                eAttackResult.HitUnstyled => 0x0A,
                eAttackResult.HitStyle => 0x0B,
                _ => 0xFF
            };
            if (result == 0xFF)
                return;
            foreach (EchoNpc e in Living(l))
            {
                e.TurnTo(ad.Target);
                foreach (GamePlayer p in e.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                    p.Out.SendCombatAnimation(e, ad.Target, (ushort) (l.ActiveWeapon?.Model ?? 0), 0, Math.Max(0, ad.AnimationId), 0, result, ad.Target.HealthPercent);
            }
        }

        /// <summary>The floor at that spot by them (a slope, a step): their own height where there is no telling.</summary>
        private static Point3D Floor(GameLiving about, Point2D p)
        {
            Zone zone = about.CurrentRegion?.GetZone(p.X, p.Y);
            var nav = PathfindingProvider.Instance;
            if (zone != null && nav.IsAvailable && nav.HasNavmesh(zone)
                && nav.GetClosestPoint(zone, new System.Numerics.Vector3(p.X, p.Y, about.Z), 48, 48, 200, nav.DefaultFilters) is { } g)
                return new Point3D((int) g.X, (int) g.Y, (int) g.Z);
            return new Point3D(p.X, p.Y, about.Z);
        }

        /// <summary>An echo of you by your foe (at: there; else round the foe, on the side you aren't).</summary>
        public static EchoNpc Leave(GameLiving l, GameLiving foe, Point3D at, string why)
        {
            if (l?.CurrentRegion == null || !l.IsAlive)
                return null;
            Veil v = _veils.GetOrCreateValue(l);
            List<EchoNpc> have = Living(l);
            if (have.Count >= EchoesFor(SpecOf(l)))
            {
                // all there are: none more, the oldest stays on as long as a new one would - and now and then you and one of
                // them have changed places when it is over (Ryan, 26 Dec 2026: "instead it having a chance to swap places")
                EchoNpc old = have.OrderBy(e => e.Until).First();
                old.Until = Math.Max(old.Until, Now + EchoLifeMs);
                if (Now >= v.NextSwap && Util.Chance(SwapChance))
                {
                    v.NextSwap = Now + SwapAgainMs;
                    new ECSGameTimer(l, _ => { Swap(l, foe); return 0; }, SwapAfterMs);     // (your blow, or your dodge, seen first)
                }
                return null;
            }
            if (at == null)
            {
                GameLiving about = foe ?? l;
                // round the foe: a third of a turn from you, one side and then the other
                int turn = (v.Side++ % 3) switch { 0 => 1365, 1 => 2731, _ => 2048 };
                ushort h = (ushort) (((foe != null ? foe.GetHeading(l) : l.Heading) + turn) % 4096);
                Point2D p = about.GetPointFromHeading(h, StandOff);
                at = Floor(about, p);
            }
            EchoNpc e = Make(l, at, foe, Now + EchoLifeMs);
            if (e == null)
                return null;
            v.Made++;
            Log($"echo {e.ObjectID} of {l.Name} ({why}) have {Living(l).Count}");
            v.Gen++;
            if (foe is GameNPC { Brain: not null } n)
                n.Brain.NextThinkTick = Now;
            return e;
        }

        /// <summary>You and one of your echoes have changed places: any of them within reach and on your level, facing your foe.
        /// Unlike Mist-step it hands nobody over - whoever is after you draws again.</summary>
        public static bool Swap(GameLiving l, GameLiving foe)
        {
            if (!IsOn(l) || !l.IsAlive || l.ObjectState != GameObject.eObjectState.Active || l.IsMezzed || l.IsStunned || l.IsCasting)
                return false;
            List<EchoNpc> have = Living(l).Where(e => e.IsWithinRadius(l, SwapReach) && !e.IsWithinRadius(l, 40) && Math.Abs(e.Z - l.Z) <= SwapFall).ToList();
            if (have.Count == 0)
                return false;
            EchoNpc e = have[Util.Random(0, have.Count - 1)];
            foe = There(foe) ? foe : null;
            var mine = new Point3D(l.X, l.Y, l.Z);
            var its = new Point3D(e.X, e.Y, e.Z);
            long until = e.Until;
            Fade(e);
            if (!l.MoveTo(l.CurrentRegionID, its.X, its.Y, its.Z, foe != null ? its.GetHeading(foe) : l.Heading))
                return false;
            Make(l, mine, foe, until);
            Veil v = _veils.GetOrCreateValue(l);
            v.Swapped++;
            v.Gen++;
            Log($"{l.Name} and an echo have changed places");
            return true;
        }

        private static EchoNpc Make(GameLiving l, Point3D at, GameLiving foe, long until)
        {
            var e = new EchoNpc
            {
                Of = l, Until = until, Name = l.Name, GuildName = l.GuildName ?? "", Model = l.Model, Size = l is GameNPC ln ? ln.Size : (byte) 50, Level = l.Level, Realm = l.Realm,
                X = at.X, Y = at.Y, Z = at.Z, Heading = foe != null ? at.GetHeading(foe) : l.Heading, CurrentRegion = l.CurrentRegion,
                LoadedFromScript = true, RespawnInterval = -1, MaxSpeedBase = 230,
            };
            e.SetOwnBrain(new BlankBrain());
            // your things in its hands and on its back
            var inv = new GameNpcInventoryTemplate();
            if (l.Inventory != null)
                foreach (DbInventoryItem i in l.Inventory.VisibleItems)
                    if (i != null)
                        inv.AddNPCEquipment((eInventorySlot) i.SlotPosition, i.Model, i.Color, i.Effect, i.Extension);
            e.Inventory = inv.CloseTemplate();
            e.SwitchWeapon(l.ActiveWeaponSlot);
            e.IsCloakHoodUp = l.IsCloakHoodUp;
            e.IsCloakInvisible = l.IsCloakInvisible;
            e.IsHelmInvisible = l.IsHelmInvisible;
            if (!e.AddToWorld())
                return null;
            foreach (GamePlayer p in l.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                p.Out.SendLivingEquipmentUpdate(e);
            Veil v = _veils.GetOrCreateValue(l);
            lock (v.List)
                v.List.Add(e);
            if (foe != null)
                e.Follow(foe, StandOff, 1500);
            new ECSGameTimer(e, _ =>
            {
                if (e.ObjectState != GameObject.eObjectState.Active)
                    return 0;
                if (!e.Rushing && (Now >= e.Until || !l.IsAlive || l.CurrentRegion != e.CurrentRegion || !l.IsWithinRadius(e, 2500)))
                {
                    Fade(e);
                    return 0;
                }
                return 250;
            }, 250);
            Pips(l);
            return e;
        }

        public static void Rest(GameLiving l)
        {
            foreach (EchoNpc e in Living(l))
                Fade(e);
        }

        public static void Fade(EchoNpc e)
        {
            if (e == null)
                return;
            if (e.Of != null && _veils.TryGetValue(e.Of, out Veil v))
                lock (v.List)
                    v.List.Remove(e);
            if (e.ObjectState == GameObject.eObjectState.Active)
                e.Delete();
            Pips(e.Of);
        }

        // ------------------------------------------------------------------ hurting

        /// <summary>Hurt a foe in its maker's name: no procs, no adds, no style.</summary>
        private static int Hurt(GameLiving l, GameLiving foe, int damage, eDamageType type)
        {
            if (damage <= 0 || foe == null || !foe.IsAlive)
                return 0;
            var ad = new AttackData
            {
                Attacker = l, Target = foe, Damage = damage, DamageType = type, AttackType = AttackData.eAttackType.MeleeOneHand,
                AttackResult = eAttackResult.HitUnstyled, CausesCombat = true,
            };
            foe.OnAttackedByEnemy(ad);
            l.DealDamage(ad);
            return damage;
        }

        // ------------------------------------------------------------------ which of you is it?

        private static bool Great(GameNPC n) => n is IGameEpicNpc || n is not GameBot && MonsterTiers.IsNamed(n.Name);

        private static sbyte ConOf(GameNPC n)
        {
            sbyte t = MonsterTiers.Tier(n);
            return t == MonsterTiers.None ? MonsterTiers.Yellow : t;
        }

        private static bool There(GameLiving l) => l is { IsAlive: true, ObjectState: GameObject.eObjectState.Active };

        /// <summary>Whom a monster - or an enemy's bot - goes for, when its own mind says "wanted" (StandardMobBrain and BotBrain
        /// AttackMostWanted): a Veilblade is any of its bodies.</summary>
        public static GameLiving Seen(GameNPC n, GameLiving wanted)
        {
            if (n == null || wanted == null)
                return wanted;
            _marks.TryGetValue(n, out Mark m);
            if (m != null && m.BewilderedUntil > Now && Bewildering(n, m) is GameLiving other)
                return other;
            if (wanted is EchoNpc { Of: not null } echo)
                wanted = echo.Of;
            if (!IsOn(wanted) || !_veils.TryGetValue(wanted, out Veil v))
                return wanted;
            m ??= _marks.GetOrCreateValue(n);
            bool gone = m.Of != wanted || !There(m.Holder) || m.Holder is EchoNpc { Rushing: true };
            if (!gone && Now < m.Next && (m.Gen == v.Gen || Now < m.Quiet))
                return m.Holder;
            List<EchoNpc> echoes = Living(wanted).Where(e => e.IsWithinRadius(n, DrawReach)).ToList();
            m.Of = wanted;
            m.Gen = v.Gen;
            m.Next = Now + DrawMs;
            m.Quiet = Now + DrawAgainMs;
            int lot = Util.Random(0, echoes.Count);                  // (0: you)
            m.Holder = lot == 0 ? wanted : echoes[lot - 1];
            if (echoes.Count > 0)
            {
                v.Drawn++;
                if (lot > 0)
                    v.Away++;
                Log($"{n.Name} takes {(lot == 0 ? "the Veilblade" : "echo " + m.Holder.ObjectID)} for {wanted.Name}, one of {echoes.Count + 1}");
            }
            return m.Holder;
        }

        // ------------------------------------------------------------------ pain and rage

        /// <summary>To strike an echo is to strike at your own mind (Ryan, 24 Dec: "attacking them should damage the attacker ...
        /// with a spell effect that hurts their head"; 26 Dec: it "will damage, confuse, and enrage the mob for the next hit").</summary>
        private static void Sting(GameLiving l, GameLiving by, bool spent)
        {
            if (by == null || !by.IsAlive || !l.IsAlive || by is EchoNpc || !GameServer.ServerRules.IsAllowedToAttack(l, by, true))
                return;
            Mark m = _marks.GetOrCreateValue(by);
            if (Now - m.StungAt < 400)
                return;                                              // (one blow that took several: felt once)
            m.StungAt = Now;
            int rage = m.AngryAt == l && Now < m.RageUntil ? m.Rage : 0;
            Veil v = _veils.GetOrCreateValue(l);
            Near(by, $"#STING|{by.ObjectID}");
            SetRage(m, by, l, spent ? 0 : Math.Min(RageMost, rage + 1));
            v.Stung += Hurt(l, by, StingFor(Math.Max(v.Blow, Guess(l)), SpecOf(l), rage), eDamageType.Spirit);
        }

        private static double Guess(GameLiving l) => 4 + l.Level * 2.5;      // (your usual blow, until one has landed)

        private static void SetRage(Mark m, GameLiving who, GameLiving at, int rage)
        {
            m.AngryAt = at;
            m.Rage = rage;
            m.RageUntil = Now + RageMs;
            Near(who, $"#RAGE|{who.ObjectID}|{rage}|{RageMs}");
        }

        /// <summary>An enraged blow lands on the Veilblade it is angry at (GameLiving.TakeDamage): so much harder, and the rage is out.</summary>
        public static double RageTaken(GameLiving l, GameObject source, int amount)
        {
            if (amount <= 0 || source is not GameLiving by || !_marks.TryGetValue(by, out Mark m) || m.Rage <= 0 || m.AngryAt != l || Now >= m.RageUntil)
                return 1;
            double f = RageFactor(m.Rage, amount, l.MaxHealth);
            SetRage(m, by, l, 0);
            if (_veils.TryGetValue(l, out Veil v))
                v.Raged += (int) (amount * (f - 1));
            return f;
        }

        public static void OnStruck(EchoNpc e, GameLiving by)
        {
            if (e.Of != null && _veils.TryGetValue(e.Of, out Veil v))
                v.Wasted++;
            Log($"echo {e.ObjectID} struck by {by?.Name}");
            if (e.Of != null)
                Sting(e.Of, by, false);
        }

        // ------------------------------------------------------------------ bewildered

        /// <summary>The one it strikes at while it is: another foe of its bewilderer's nearby; a great one, or one alone, an echo.</summary>
        private static GameLiving Bewildering(GameNPC n, Mark m)
        {
            if (There(m.Victim) && n.IsWithinRadius(m.Victim, VictimReach * 2))
                return m.Victim;
            m.Victim = null;
            if (!There(m.By))
                return null;
            if (!m.Great && n is not GameBot)
                m.Victim = n.GetNPCsInRadius(VictimReach).Where(o => o != n && There(o) && o is not (EchoNpc or GameBot) && o.Brain is StandardMobBrain and not IControlledBrain
                        && (o.Flags & (GameNPC.eFlags.PEACE | GameNPC.eFlags.CANTTARGET)) == 0 && o.InCombat && GameServer.ServerRules.IsAllowedToAttack(m.By, o, true))
                    .OrderBy(o => o.GetDistanceTo(n)).FirstOrDefault();
            return m.Victim ??= Living(m.By).OrderBy(e => e.GetDistanceTo(n)).FirstOrDefault();
        }

        /// <summary>A bewildered monster may strike the one it takes for its foe (the server's rules).</summary>
        public static bool Bewildered(GameLiving by, GameLiving at) =>
            by != null && at != null && _marks.TryGetValue(by, out Mark m) && m.BewilderedUntil > Now - 1500 && m.Victim == at;

        /// <summary>What a bewildered monster does to another is its bewilderer's doing: the experience and the spoils are.</summary>
        public static GameObject Doer(GameObject source, GameLiving hurt)
        {
            if (source is not GameNPC n || n is GameBot || hurt is not GameNPC || !_marks.TryGetValue(n, out Mark m) || m.Victim != hurt || !There(m.By))
                return source;
            Log($"{n.Name} {n.ObjectID} strikes {hurt.Name} {hurt.ObjectID}, bewildered");
            return m.By;
        }

        // ------------------------------------------------------------------ the four

        /// <summary>Mist-step: change places with an echo - the one farthest round your foe's back; with none, a short blink.</summary>
        public static bool Step(GameLiving l)
        {
            GameLiving foe = l.TargetObject as GameLiving;
            List<EchoNpc> have = Living(l);
            if (have.Count == 0)
            {
                Point3D to = Spells.VoidStepSpellHandler.BlinkSpot(l, 350);
                if (to != null)
                    Near(l, $"#VEIL|step|{l.ObjectID}|{l.X}|{l.Y}|{l.Z}|{to.X}|{to.Y}|{to.Z}");
                return to != null && l.MoveTo(l.CurrentRegionID, to.X, to.Y, to.Z, l.Heading);
            }
            EchoNpc e = foe == null ? have[0] : have.OrderBy(x => foe.IsObjectInFront(x, 180) ? 1 : 0).ThenByDescending(x => x.GetDistanceTo(l)).First();
            var mine = new Point3D(l.X, l.Y, l.Z);
            var its = new Point3D(e.X, e.Y, e.Z);
            long until = e.Until;
            Fade(e);
            Near(l, $"#VEIL|step|{l.ObjectID}|{mine.X}|{mine.Y}|{mine.Z}|{its.X}|{its.Y}|{its.Z}");
            if (!l.MoveTo(l.CurrentRegionID, its.X, its.Y, its.Z, foe != null ? its.GetHeading(foe) : l.Heading))
                return false;
            EchoNpc left = Make(l, mine, foe, until);
            if (left != null)
                foreach (GameNPC n in left.GetNPCsInRadius(DrawReach))         // (whoever was after you is after it now)
                    if (_marks.TryGetValue(n, out Mark m) && m.Of == l && m.Holder == l || n == foe)
                    {
                        m = _marks.GetOrCreateValue(n);
                        m.Of = l;
                        m.Holder = left;
                        m.Next = Now + DrawMs;
                        m.Gen = _veils.GetOrCreateValue(l).Gen;
                        if (n.Brain != null)
                            n.Brain.NextThinkTick = Now;
                    }
            Log($"{l.Name} steps {(int) Math.Sqrt(Math.Pow(mine.X - its.X, 2) + Math.Pow(mine.Y - its.Y, 2))} units, behind {(foe != null && !foe.IsObjectInFront(l, 180))}");
            return true;
        }

        /// <summary>Shatter: they rush your target, one just after another, and burst on it.</summary>
        public static GameLiving ShatterTarget(GameLiving l) =>
            l?.TargetObject is GameLiving foe && foe.IsAlive && GameServer.ServerRules.IsAllowedToAttack(l, foe, true) && l.IsWithinRadius(foe, 1500) ? foe : null;

        public static int Shatter(GameLiving l)
        {
            if (ShatterTarget(l) is not GameLiving foe)
                return 0;
            double blow = Math.Max(_veils.GetOrCreateValue(l).Blow, Guess(l));   // (a guess until your first blow lands)
            int burst = (int) (blow * ShatterFor(SpecOf(l)));
            Veil v = _veils.GetOrCreateValue(l);
            List<EchoNpc> have = Living(l);
            int i = 0;
            foreach (EchoNpc e in have)
            {
                e.Rushing = true;
                EchoNpc echo = e;
                long end = 0;
                new ECSGameTimer(echo, _ =>
                {
                    if (echo.ObjectState != GameObject.eObjectState.Active)
                        return 0;
                    if (end == 0)
                    {
                        end = Now + RushMaxMs;
                        echo.StopFollowing();
                        echo.MaxSpeedBase = RushSpeed;
                        echo.PathTo(new Point3D(foe.X, foe.Y, foe.Z), RushSpeed);
                        return 50;
                    }
                    if (Now < end && foe.IsAlive && !echo.IsWithinRadius(foe, RushReach))
                        return 50;
                    if (foe.IsAlive && echo.IsWithinRadius(foe, RushReach * 3))
                    {
                        Near(foe, $"#VEIL|burst|{foe.ObjectID}|{echo.ObjectID}");
                        v.Burst += Hurt(l, foe, burst, eDamageType.Spirit);
                    }
                    Fade(echo);
                    return 0;
                }, 1 + 120 * i++);
            }
            Pips(l);
            return have.Count;
        }

        /// <summary>Bewilder: the foes about each echo strike at one another, whomever they were after; the great ones turn on the echoes.</summary>
        public static int Bewilder(GameLiving l)
        {
            int spec = SpecOf(l);
            var done = new HashSet<GameNPC>();
            foreach (EchoNpc e in Living(l))
            {
                Near(e, $"#VEIL|cry|{e.ObjectID}");
                foreach (GameNPC n in e.GetNPCsInRadius(BewilderReach))
                {
                    if (n is EchoNpc || !n.InCombat || !There(n) || n.Brain == null || n is not GameBot && n.Brain is not StandardMobBrain || n is not GameBot && n.Brain is IControlledBrain
                        || !GameServer.ServerRules.IsAllowedToAttack(l, n, true) || !done.Add(n))
                        continue;
                    Mark m = _marks.GetOrCreateValue(n);
                    m.By = l;
                    m.Victim = null;
                    m.Great = Great(n) || ConOf(n) >= MonsterTiers.Purple;
                    m.BewilderedUntil = Now + BewilderFor(ConOf(n), m.Great, spec);
                    e.Until = Math.Max(e.Until, m.BewilderedUntil);
                    n.Brain.NextThinkTick = Now;
                    Near(n, $"#VEIL|dazzle|{n.ObjectID}");
                    Log($"{n.Name} bewildered{(m.Great ? ", a great one" : "")}");
                }
            }
            return done.Count;
        }

        /// <summary>Feth Fiada: the mist takes you - every echo spent, unseen a while for each.</summary>
        public static bool Vanish(GameLiving l)
        {
            List<EchoNpc> have = Living(l);
            if (have.Count == 0)
                return false;
            Near(l, $"#VEIL|mist|{l.ObjectID}|{have.Count}");
            foreach (EchoNpc e in have)
                Fade(e);
            HibernianHybrids.Voidstep(l, "Feth Fiada: the mist takes you.", have.Count * VanishPerEchoMs);
            return true;
        }

        // ------------------------------------------------------------------ a bot's play (after each blow it lands)

        private static void BotTurn(GameBot b, Veil v, GameLiving foe)
        {
            int spec = SpecOf(b), have = Living(b).Count;
            int after = b.attackComponent.AttackerTracker.Attackers.Count(a => a is GameNPC n && n.TargetObject == b);
            if (have > 0 && spec >= VanishAt && b.HealthPercent < 25 && after > 0 && Now >= v.NextVanish)
            {
                v.NextVanish = Now + 60000;
                Vanish(b);
            }
            else if (have > 0 && spec >= BewilderAt && (after > 1 || after > 0 && b.HealthPercent < 55) && Now >= v.NextBewilder)
            {
                v.NextBewilder = Now + 25000;
                Bewilder(b);
            }
            else if (have >= Math.Max(1, EchoesFor(spec) - 1) && spec >= ShatterAt && foe.IsAlive && foe.HealthPercent > 15 && Now >= v.NextShatter)
            {
                v.NextShatter = Now + 10000;
                b.TargetObject = foe;
                Shatter(b);
            }
            else if (have > 0 && spec >= StepAt && Now >= v.NextStep && foe.IsAlive && foe.IsObjectInFront(b, 180) && Living(b).Any(e => !foe.IsObjectInFront(e, 180)))
            {
                v.NextStep = Now + 10000;                // (behind it: its back styles open)
                b.TargetObject = foe;
                Step(b);
            }
        }

        public static string Tally(GameLiving l) => !_veils.TryGetValue(l, out Veil v) ? "no veil"
            : $"echoes {v.Made}, blows wasted on them {v.Wasted}, your damage {v.Own}, theirs {v.Mirrored}, bursts {v.Burst}, stung {v.Stung}, lots drawn {v.Drawn} of them away from you {v.Away}, rage taken {v.Raged}, places changed {v.Swapped}";

        private static void Near(GameLiving at, string s)
        {
            foreach (GamePlayer p in at.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                NewClient.Send(p, s);
        }

        /// <summary>The pips: how many, for the client - and with as many as it can have, the mist is on its maker's blade.</summary>
        private static void Pips(GameLiving l)
        {
            if (l == null)
                return;
            Veil v = _veils.GetOrCreateValue(l);
            string lit = $"#BLADE|{l.ObjectID}|{(l.InCombat && Living(l).Count >= EchoesFor(SpecOf(l)) ? 7 : 0)}";
            if (lit != v.Lit && l.ObjectState == GameObject.eObjectState.Active)
            {
                v.Lit = lit;
                Near(l, lit);
            }
            foreach (EchoNpc e in Living(l))                     // (and on theirs)
                Near(e, $"#BLADE|{e.ObjectID}|{lit.Substring(lit.LastIndexOf('|') + 1)}");
            if (l is GamePlayer p)
                NewClient.Send(p, $"#ECHOES|{Living(p).Count}|{EchoesFor(SpecOf(p))}");
        }
    }
}
