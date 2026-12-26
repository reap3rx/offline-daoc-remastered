/*
 * ECHOES - the Veilblade's mist copies (designed with the owner 2026-12-24; playerclasses/hibernia/ClassVeilblade.cs).
 *
 * An echo is left by an evade, and by a side, back or chain style that lands: one at a time, two from Veilcraft 15, three
 * from 30, EchoLifeMs each. It stands round your foe, copies your swings for a small share of your blow, and is gone the
 * moment anything strikes it. A monster can take an echo for you: it turns on it until it has struck it (one swing wasted)
 * or for a few seconds, by its con and your Veilcraft - and then isn't fooled again for a while, so echoes buy blows, not
 * a whole fight. Bosses never are.
 *   Mist-step   you and an echo change places (the one behind your foe first)
 *   Shatter     every echo rushes your target and bursts on it
 *   Bewilder    every echo cries out: the foes about it turn on it
 *   Feth Fiada  every echo spent: unseen for a moment, longer with more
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
        public const int EchoLifeMs = 8000;
        public const int BewilderMs = 3000;
        public const int VanishPerEchoMs = 1500;
        public const double MirrorShare = 0.08;         // each echo's copy of your blow, at Veilcraft 50 (half of it at 1)
        public const double ShatterShare = 0.6;         // each echo's burst, of your usual blow, at Veilcraft 50 (half at 1)
        public const int RushSpeed = 700, RushMaxMs = 900, RushReach = 110, StandOff = 95;

        /// <summary>Veilcraft, 0 .. 1 (50 and more).</summary>
        public static double Craft(int spec) => Math.Clamp(spec, 0, 50) / 50.0;
        public static int EchoesFor(int spec) => spec >= 30 ? 3 : spec >= 15 ? 2 : 1;
        public static double MirrorFor(int spec) => MirrorShare * (0.5 + 0.5 * Craft(spec));
        public static double ShatterFor(int spec) => ShatterShare * (0.5 + 0.5 * Craft(spec));
        /// <summary>A monster fooled once isn't again before this, from when it was.</summary>
        public static int FooledAgainMs(int spec) => (int) (7000 - 2500 * Craft(spec));

        private static int SpecOf(GameLiving l) => Math.Max(1, l?.GetModifiedSpecLevel(Spec) ?? 1);

        /// <summary>How long a monster of this con is taken in (grey .. purple), ms; 0: never.</summary>
        public static int FooledMs(sbyte tier) => tier switch
        {
            <= MonsterTiers.Green => 4500,
            MonsterTiers.Blue => 4000,
            MonsterTiers.Yellow => 3000,
            MonsterTiers.Orange => 1500,
            MonsterTiers.Red => 800,
            _ => 0
        };

        /// <summary>... and how likely, in % (Veilcraft adds up to 25).</summary>
        public static int FooledChance(sbyte tier, int spec) => tier >= MonsterTiers.Purple ? 0
            : Math.Min(100, BaseChance(tier) + (int) Math.Round(25 * Craft(spec)));

        private static int BaseChance(sbyte tier) => tier switch
        {
            <= MonsterTiers.Green => 100,
            MonsterTiers.Blue => 80,
            MonsterTiers.Yellow => 60,
            MonsterTiers.Orange => 45,
            MonsterTiers.Red => 30,
            _ => 0
        };

        private sealed class Veil
        {
            public readonly List<EchoNpc> List = new();
            public double Blow;                                   // your usual blow (a running mean)
            public bool Ready;                                    // the client's figures made once (Warm)
            public long NextStep, NextShatter, NextBewilder, NextVanish;   // (a bot's waits: a player's are its spells')
            public int Side;
            public string Lit;
            public int Made, Wasted, Mirrored, Burst, Own, Stung;        // (the prototype's tally: /veil tally)
        }

        private sealed class Fooled { public EchoNpc By; public long Until, NotBefore; }

        private static readonly ConditionalWeakTable<GameLiving, Veil> _veils = new();
        private static readonly ConditionalWeakTable<GameNPC, Fooled> _fooled = new();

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
                Leave(l, from, new Point3D(l.X, l.Y, l.Z), "evade");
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
                    Mirror(l, v, e, ad, blow, share);
            if (ad.Style != null && ad.Style.Spec == Specs.Piercing && ActionCombat.KindOf(ad.Style) is "position" or "chain")
                Leave(l, ad.Target, null, ActionCombat.KindOf(ad.Style));
            if (l is GameBot bot)
                BotTurn(bot, v, ad.Target);
        }

        /// <summary>An echo of you by your foe (at: there; else round the foe, on the side you aren't).</summary>
        public static EchoNpc Leave(GameLiving l, GameLiving foe, Point3D at, string why)
        {
            if (l?.CurrentRegion == null || !l.IsAlive)
                return null;
            Veil v = _veils.GetOrCreateValue(l);
            List<EchoNpc> have = Living(l);
            if (have.Count >= EchoesFor(SpecOf(l)))
                Fade(have.OrderBy(e => e.Until).First());        // (the oldest makes room)
            if (at == null)
            {
                GameLiving about = foe ?? l;
                // round the foe: a third of a turn from you, one side and then the other
                int turn = (v.Side++ % 3) switch { 0 => 1365, 1 => 2731, _ => 2048 };
                ushort h = (ushort) (((foe != null ? foe.GetHeading(l) : l.Heading) + turn) % 4096);
                Point2D p = about.GetPointFromHeading(h, StandOff);
                at = new Point3D(p.X, p.Y, about.Z);
            }
            EchoNpc e = Make(l, at, foe, Now + EchoLifeMs);
            if (e == null)
                return null;
            v.Made++;
            Log($"echo {e.ObjectID} of {l.Name} ({why}) have {Living(l).Count}");
            if (foe is GameNPC n)
                TryFool(n, l, e);
            return e;
        }

        private static EchoNpc Make(GameLiving l, Point3D at, GameLiving foe, long until)
        {
            var e = new EchoNpc
            {
                Of = l, Until = until, Name = l.Name, GuildName = "", Model = l.Model, Size = l is GameNPC ln ? ln.Size : (byte) 50, Level = l.Level, Realm = l.Realm,
                X = at.X, Y = at.Y, Z = at.Z, Heading = foe != null ? at.GetHeading(foe) : l.Heading, CurrentRegion = l.CurrentRegion,
                Flags = GameNPC.eFlags.DONTSHOWNAME, LoadedFromScript = true, RespawnInterval = -1, MaxSpeedBase = 230,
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

        // ------------------------------------------------------------------ striking with you

        private static void Mirror(GameLiving l, Veil v, EchoNpc e, AttackData own, int blow, double share)
        {
            e.TurnTo(own.Target);
            foreach (GamePlayer p in e.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                p.Out.SendCombatAnimation(e, own.Target, (ushort) (l.ActiveWeapon?.Model ?? 0), 0, own.AnimationId, 0, 0x0A, own.Target.HealthPercent);
            Near(own.Target, $"#VEIL|cut|{own.Target.ObjectID}|{e.ObjectID}");
            v.Mirrored += Hurt(l, own.Target, Math.Max(1, (int) Math.Round(blow * share)), own.DamageType);
        }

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

        // ------------------------------------------------------------------ fooling

        private static sbyte ConOf(GameNPC n)
        {
            sbyte t = MonsterTiers.Tier(n);
            return t == MonsterTiers.None ? MonsterTiers.Yellow : t;
        }

        private static bool Mindless(GameNPC n) => n is EchoNpc || n.Brain is not StandardMobBrain || n.Brain is IControlledBrain;

        /// <summary>It may take the echo for you: only if it was after you, by its con, and not again too soon.</summary>
        public static bool TryFool(GameNPC n, GameLiving l, EchoNpc e, bool sure = false, int ms = 0)
        {
            if (n == null || Mindless(n) || (n.TargetObject != l && !sure))
                return false;
            sbyte con = ConOf(n);
            Fooled f = _fooled.GetOrCreateValue(n);
            int time = ms > 0 ? Math.Min(ms, FooledMs(con) * 2) : FooledMs(con);
            if (time <= 0 || (!sure && (Now < f.NotBefore || !Util.Chance(FooledChance(con, SpecOf(l))))))
                return false;
            f.By = e;
            f.Until = Now + time;
            f.NotBefore = Now + FooledAgainMs(SpecOf(l));
            n.Brain.NextThinkTick = Now;
            Log($"{n.Name} (con {con}) takes {e.ObjectID} for {l.Name}, {time} ms");
            return true;
        }

        /// <summary>The brain's own choice of target, unless an echo has it fooled (StandardMobBrain.AttackMostWanted).</summary>
        public static GameLiving Seen(GameNPC n, GameLiving wanted)
        {
            if (n == null || !_fooled.TryGetValue(n, out Fooled f) || f.By == null)
                return wanted;
            if (Now < f.Until && f.By.ObjectState == GameObject.eObjectState.Active && (wanted == f.By.Of || wanted == f.By))
                return f.By;
            f.By = null;
            return wanted;
        }

        /// <summary>To strike an echo is to strike at your own mind (Ryan, 24 Dec: "attacking them should damage the attacker ...
        /// with a spell effect that hurts their head"): a share of its maker's usual blow, and its head wrung.</summary>
        public const double StingShare = 0.45;
        public static int StingFor(double blow, int spec) => Math.Max(2, (int) Math.Round(blow * StingShare * (0.5 + 0.5 * Craft(spec))));

        private static void Sting(GameLiving l, GameLiving by)
        {
            if (by == null || !by.IsAlive || !l.IsAlive || by is EchoNpc || !GameServer.ServerRules.IsAllowedToAttack(l, by, true))
                return;
            Veil v = _veils.GetOrCreateValue(l);
            foreach (GamePlayer p in by.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                NewClient.Send(p, $"#STING|{by.ObjectID}");
            v.Stung += Hurt(l, by, StingFor(Math.Max(v.Blow, 4 + l.Level * 3), SpecOf(l)), eDamageType.Spirit);
        }

        public static void OnStruck(EchoNpc e, GameLiving by)
        {
            if (e.Of != null && _veils.TryGetValue(e.Of, out Veil v))
                v.Wasted++;
            Log($"echo {e.ObjectID} struck by {by?.Name}");
            if (e.Of != null)
                Sting(e.Of, by);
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
            if (left != null && foe is GameNPC n)
                TryFool(n, l, left);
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
            double blow = Math.Max(_veils.GetOrCreateValue(l).Blow, 4 + l.Level * 3);   // (a guess until your first blow lands)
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

        /// <summary>Bewilder: the foes about each echo turn on it, whatever they were after.</summary>
        public static int Bewilder(GameLiving l)
        {
            int fooled = 0;
            int ms = BewilderMs + (int) (1500 * Craft(SpecOf(l)));
            var done = new HashSet<GameNPC>();
            foreach (EchoNpc e in Living(l))
            {
                Near(e, $"#VEIL|cry|{e.ObjectID}");
                e.Until = Math.Max(e.Until, Now + ms);
                foreach (GameNPC n in e.GetNPCsInRadius(400))
                    if (done.Add(n) && !Mindless(n) && n.InCombat && GameServer.ServerRules.IsAllowedToAttack(l, n, true) && TryFool(n, l, e, true, ms))
                    {
                        Near(n, $"#VEIL|dazzle|{n.ObjectID}");
                        fooled++;
                    }
            }
            return fooled;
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
            if (have > 0 && spec >= 25 && b.HealthPercent < 25 && after > 0 && Now >= v.NextVanish)
            {
                v.NextVanish = Now + 60000;
                Vanish(b);
            }
            else if (have > 0 && spec >= 20 && (after > 1 || after > 0 && b.HealthPercent < 55) && Now >= v.NextBewilder)
            {
                v.NextBewilder = Now + 25000;
                Bewilder(b);
            }
            else if (have >= EchoesFor(spec) && spec >= 10 && foe.IsAlive && foe.HealthPercent > 15 && Now >= v.NextShatter)
            {
                v.NextShatter = Now + 12000;
                b.TargetObject = foe;
                Shatter(b);
            }
            else if (have > 0 && spec >= 5 && Now >= v.NextStep && foe.IsAlive && foe.IsObjectInFront(b, 180) && Living(b).Any(e => !foe.IsObjectInFront(e, 180)))
            {
                v.NextStep = Now + 10000;                // (behind it: its back styles open)
                b.TargetObject = foe;
                Step(b);
            }
        }

        public static string Tally(GameLiving l) => !_veils.TryGetValue(l, out Veil v) ? "no veil"
            : $"echoes {v.Made}, blows wasted on them {v.Wasted}, your damage {v.Own}, theirs {v.Mirrored}, bursts {v.Burst}, stung {v.Stung}";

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
            if (l is GamePlayer p)
                NewClient.Send(p, $"#ECHOES|{Living(p).Count}|{EchoesFor(SpecOf(p))}");
        }
    }
}
