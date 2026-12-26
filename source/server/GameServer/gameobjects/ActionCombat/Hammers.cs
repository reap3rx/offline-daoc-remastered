using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using DOL.GS.PacketHandler;
using DOL.GS.Spells;
using DOL.GS.Styles;

namespace DOL.GS
{
    /// <summary>What a Hammer-Heir does with it.</summary>
    public enum HammerDeed { Throw = 0, Leap = 1, Ring = 2, WhiteHeat = 3, LongThrow = 4 }

    /// <summary>
    /// The Hammer-Heir (class 68; designed with Ryan 24 Dec 2026, built the day after). Brokk worked the bellows and Eitri the forge
    /// when Mjolnir was made; the hammer always comes back to the hand that threw it, and its handle is short because a fly bit
    /// Brokk at the wrong moment. Their heirs forge hammers of the same mind.
    ///   Throw     it flies at your foe, strikes, and lies where it fell: from then on you fight with your fists. Each fist that lands
    ///             heats the iron, five times at most. Throw again: it tears itself loose and flies home, through everything between.
    ///   Leap      or you go to it: a leap onto the spot, and everyone about it feels you land.
    ///   Ring      struck like an anvil where it lies (or at your feet), it rings three times: those near are hurt and slowed.
    ///   White Heat     the iron is at its hottest and stays so, and your fists with it.
    ///   The Long Throw from foe to foe, five of them, and home.
    /// Heat makes the way back, the leap and the ring harder; the first blow with a hot hammer in hand throws the rest off as sparks.
    /// </summary>
    public static class Hammers
    {
        public const string Craft = "Hammercraft";
        public const int FirstId = 97970;
        public const int Range = 1300, FarOff = 2200, LieMs = 25000, FlySpeed = 1500, HeatMax = 5, CatchReadyMs = 4000, LieSoonMs = 700;
        public const int PathWide = 120, LeapRange = 1600, LeapMs = 480, SlamRadius = 300, RingRadius = 350, Rings = 3, RingMs = 550, WhiteMs = 12000;
        public const int LongTargets = 5, LongHop = 600, SparksMs = 6000, MostStruck = 6;
        public const double Fists = 0.56, WhiteFists = 0.9, HeatStep = 0.13;

        public static readonly (HammerDeed What, string Name, int At, int RecastS, ushort Icon, string About)[] Deeds =
        {
            (HammerDeed.Throw, "Throw the Hammer", 1, 0, 164, "Throw it at your foe. Throw again to call it home."),
            (HammerDeed.Leap, "Leap to the Hammer", 8, 10, 174, "Leap to where your hammer lies."),
            (HammerDeed.Ring, "Ring the Anvil", 15, 20, 161, "The hammer rings like an anvil."),
            (HammerDeed.WhiteHeat, "White Heat", 25, 75, 172, "Iron and fists at their hottest."),
            (HammerDeed.LongThrow, "The Long Throw", 35, 40, 175, "From foe to foe, and home."),
        };

        private static double Of(int spec) => Math.Clamp(spec, 1, 50) / 50.0;
        public static double ThrowShare(int spec) => 0.41 + 0.27 * Of(spec);
        public static double RecallShare(int spec) => 0.22 + 0.17 * Of(spec);
        public static double LeapShare(int spec) => 0.32 + 0.23 * Of(spec);
        public static double RingShare(int spec) => 0.075 + 0.055 * Of(spec);
        public static double LongShare(int spec) => 0.29 + 0.2 * Of(spec);
        public static double Hot(int heat) => 1 + HeatStep * Math.Clamp(heat, 0, HeatMax);

        private sealed class Heir
        {
            public bool Out, Flying;                       // out of the hand; on its way (either way, or on the Long Throw)
            public Point3D At;
            public ushort Region;
            public long OutAt, ReadyAt, WhiteUntil, SparksUntil;
            public int Heat, Sparks, Throw;                // (Throw: which one this is - a timer of an older one does nothing)
            public double Blow;
            public string Sent;
            public ushort SentIn;
            public readonly long[] Again = new long[5];    // (a bot's waits)
            public int Steel, Fist, Thrown, Home, Slam, Rung, Long, Spark, Throws, Leaps;    // (/veil hammer)
        }

        private static readonly ConditionalWeakTable<GameLiving, Heir> _heirs = new();
        private static long Now => GameLoop.GameLoopTime;
        public static bool IsOn(GameLiving l) => l is GamePlayer or GameBot && HibernianKits.ClassOf(l) == (int) eCharacterClass.HammerHeir;
        private static int SpecOf(GameLiving l) => Math.Max(1, l?.GetModifiedSpecLevel(Craft) ?? 1);
        private static double Usual(GameLiving l, Heir h) => Math.Max(h.Blow, 4 + l.Level * 3);
        public static bool IsOut(GameLiving l) => l != null && _heirs.TryGetValue(l, out Heir h) && h.Out;

        /// <summary>AttackComponent.WeaponDamage: with the hammer gone, a blow is a fist's.</summary>
        public static double HandFactor(GameLiving l) => l == null || !_heirs.TryGetValue(l, out Heir h) || !h.Out || !IsOn(l) ? 1 : Now < h.WhiteUntil ? WhiteFists : Fists;

        // ------------------------------------------------------------------ may he

        public static GameLiving Foe(GameLiving l, int range) =>
            l.TargetObject is GameLiving f && f != l && f.IsAlive && f.CurrentRegionID == l.CurrentRegionID && l.IsWithinRadius(f, range) && GameServer.ServerRules.IsAllowedToAttack(l, f, true) ? f : null;

        public static string Refused(GameLiving l, HammerDeed deed)
        {
            Heir h = _heirs.GetOrCreateValue(l);
            if (l.ActiveWeapon?.Object_Type != (int) eObjectType.Hammer)
                return "You need a hammer in your hand - or one that was, a moment ago.";
            if (h.Flying)
                return "Your hammer is in the air.";
            switch (deed)
            {
                case HammerDeed.Throw:
                    return h.Out ? Now - h.OutAt < LieSoonMs ? "It hasn't settled yet." : null
                        : Now < h.ReadyAt ? "Your arm isn't ready for another throw." : Foe(l, Range) == null ? "Throw it at whom? Your foe is too far off, or there is none." : null;
                case HammerDeed.Leap:
                    return !h.Out ? "Your hammer is in your hand: throw it first." : !l.IsWithinRadius(h.At, LeapRange) ? "It lies too far off to leap." : l.IsStunned || l.MaxSpeed <= 0 ? "You can't move!" : null;
                case HammerDeed.LongThrow:
                    return h.Out ? "Your hammer isn't in your hand." : Foe(l, Range) == null ? "Throw it at whom? Your foe is too far off, or there is none." : null;
                default:
                    return null;
            }
        }

        public static void Do(GameLiving l, HammerDeed deed)
        {
            Heir h = _heirs.GetOrCreateValue(l);
            switch (deed)
            {
                case HammerDeed.Throw when !h.Out: Hurl(l, h, Foe(l, Range)); break;
                case HammerDeed.Throw: Home(l, h); break;
                case HammerDeed.Leap: Leap(l, h); break;
                case HammerDeed.Ring: Ring(l, h); break;
                case HammerDeed.WhiteHeat: White(l, h); break;
                case HammerDeed.LongThrow: Long(l, h, Foe(l, Range)); break;
            }
        }

        // ------------------------------------------------------------------ out

        private static int Flight(IPoint3D a, IPoint3D b) => Math.Clamp((int) (new Point3D(a.X, a.Y, a.Z).GetDistanceTo(new Point3D(b.X, b.Y, b.Z)) * 1000L / FlySpeed), 160, 1400);

        private static void Hurl(GameLiving l, Heir h, GameLiving foe)
        {
            if (foe == null)
                return;
            h.Out = h.Flying = true;
            h.OutAt = Now;
            h.Throws++;
            int mine = ++h.Throw, ms = Flight(l, foe);
            h.Region = l.CurrentRegionID;
            h.Heat = Now < h.WhiteUntil ? HeatMax : 0;
            // it falls a step past the one it struck
            ushort way = l.GetHeading(foe);
            Point2D past = foe.GetPointFromHeading(way, 45);
            h.At = new Point3D(past.X, past.Y, foe.Z);
            Near(l, $"#HAMMER|throw|{l.ObjectID}|{foe.ObjectID}|{h.At.X}|{h.At.Y}|{h.At.Z}|{ms}|{l.ActiveWeapon?.Model ?? 0}");
            Tell(l, h);
            int spec = SpecOf(l);
            new ECSGameTimer(l, _ =>
            {
                if (h.Throw != mine)
                    return 0;
                h.Flying = false;
                h.OutAt = Now;
                h.Thrown += Hurt(l, foe, (int) (Usual(l, h) * ThrowShare(spec)), eDamageType.Crush);
                foreach (GameLiving n in Foes(l, h.At, 170).Where(n => n != foe).Take(MostStruck))
                    h.Thrown += Hurt(l, n, (int) (Usual(l, h) * ThrowShare(spec) * 0.35), eDamageType.Crush);
                if (spec >= 20 && foe.IsAlive && (foe is not GameNPC n2 || MonsterTiers.Tier(n2) < MonsterTiers.Purple))
                    ClassKitSpellHelp.Sub(l, 30809, foe);                  // (StyleRework.Stagger)
                Watch(l, h, mine);
                return 0;
            }, ms);
        }

        /// <summary>While it lies there: it comes home by itself after a time, or when he is gone.</summary>
        private static void Watch(GameLiving l, Heir h, int mine) => new ECSGameTimer(l, _ =>
        {
            if (h.Throw != mine || !h.Out)
                return 0;
            if (!l.IsAlive || l.CurrentRegionID != h.Region || !l.IsWithinRadius(h.At, FarOff) || l.ActiveWeapon?.Object_Type != (int) eObjectType.Hammer)
            {
                Caught(l, h, false);
                Near(l, $"#HAMMER|hand|{l.ObjectID}");
                return 0;
            }
            if (!h.Flying && Now - h.OutAt > LieMs)
            {
                Home(l, h);
                return 0;
            }
            return 400;
        }, 400);

        // ------------------------------------------------------------------ and home

        private static void Home(GameLiving l, Heir h)
        {
            h.Flying = true;
            int ms = Flight(h.At, l), spec = SpecOf(l), mine = h.Throw, heat = h.Heat;
            Near(l, $"#HAMMER|home|{l.ObjectID}|{h.At.X}|{h.At.Y}|{h.At.Z}|{ms}|{heat}");
            Point3D from = h.At;
            var struck = new HashSet<GameLiving>();
            int gone = 0;
            new ECSGameTimer(l, _ =>
            {
                if (h.Throw != mine || !l.IsAlive)
                    return 0;
                gone += 80;
                double x = Math.Min(1, gone / (double) ms);
                var at = new Point3D((int) (from.X + (l.X - from.X) * x), (int) (from.Y + (l.Y - from.Y) * x), (int) (from.Z + (l.Z - from.Z) * x));
                foreach (GameLiving n in Foes(l, at, PathWide))
                    if (struck.Count < MostStruck && struck.Add(n))
                    {
                        Near(n, $"#HAMMER|hit|{n.ObjectID}|{heat}");
                        h.Home += Hurt(l, n, (int) (Usual(l, h) * RecallShare(spec) * Hot(heat)), heat >= 3 ? eDamageType.Heat : eDamageType.Crush);
                    }
                if (gone < ms)
                    return 80;
                Caught(l, h, true);
                return 0;
            }, 80);
        }

        private static void Caught(GameLiving l, Heir h, bool byHand)
        {
            h.Throw++;
            h.Out = h.Flying = false;
            h.ReadyAt = Now + CatchReadyMs;
            h.Sparks = byHand ? h.Heat : 0;
            h.SparksUntil = Now + SparksMs;
            h.Heat = 0;
            if (l is GamePlayer p && SkillBase.GetSpellByID(FirstId) is Spell s)
                p.DisableSkill(s, CatchReadyMs);
            Tell(l, h);
        }

        private static void Leap(GameLiving l, Heir h)
        {
            h.Flying = true;                               // (nothing else is done with it meanwhile)
            h.Leaps++;
            int spec = SpecOf(l), mine = h.Throw, heat = h.Heat;
            Point3D to = h.At;
            Near(l, $"#HAMMER|leap|{l.ObjectID}|{to.X}|{to.Y}|{to.Z}|{LeapMs}|{heat}");
            if (l is GameBot b)
                b.StopFollowing();
            new ECSGameTimer(l, _ =>
            {
                if (h.Throw != mine || !l.IsAlive)
                    return 0;
                if (l is GameBot || !l.IsWithinRadius(to, 220))      // (a player's own client has carried him there)
                    l.MoveTo(l.CurrentRegionID, to.X, to.Y, to.Z, l.Heading);
                foreach (GameLiving n in Foes(l, to, SlamRadius).Take(MostStruck + 2).ToList())
                {
                    h.Slam += Hurt(l, n, (int) (Usual(l, h) * LeapShare(spec) * Hot(heat)), heat >= 3 ? eDamageType.Heat : eDamageType.Crush);
                    if (heat >= 3 && n.IsAlive && (n is not GameNPC m || MonsterTiers.Tier(m) < MonsterTiers.Purple))
                        ClassKitSpellHelp.Sub(l, 30809, n);
                }
                Near(l, $"#HAMMER|slam|{l.ObjectID}|{to.X}|{to.Y}|{to.Z}|{heat}");
                Caught(l, h, true);
                return 0;
            }, LeapMs);
        }

        private static void Ring(GameLiving l, Heir h)
        {
            Point3D at = h.Out ? h.At : new Point3D(l.X, l.Y, l.Z);
            int spec = SpecOf(l), heat = h.Out ? h.Heat : h.Sparks, n = 0;
            Near(l, $"#HAMMER|ring|{l.ObjectID}|{at.X}|{at.Y}|{at.Z}|{heat}|{(h.Out ? 1 : 0)}");
            new ECSGameTimer(l, _ =>
            {
                if (!l.IsAlive)
                    return 0;
                foreach (GameLiving f in Foes(l, at, RingRadius).Take(MostStruck + 2).ToList())
                {
                    h.Rung += Hurt(l, f, (int) (Usual(l, h) * RingShare(spec) * Hot(heat)), eDamageType.Energy);
                    if (n == 0 && f.IsAlive)
                        ClassKitSpellHelp.Sub(l, RingSnare, f);
                }
                return ++n < Rings ? RingMs : 0;
            }, 250);
        }

        public const int RingSnare = 97976;

        private static void White(GameLiving l, Heir h)
        {
            h.WhiteUntil = Now + WhiteMs;
            if (h.Out)
                h.Heat = HeatMax;
            else
            {
                h.Sparks = HeatMax;
                h.SparksUntil = Now + SparksMs;
            }
            Near(l, $"#HAMMER|white|{l.ObjectID}|{WhiteMs}");
            Tell(l, h);
            new ECSGameTimer(l, _ => { Tell(l, h); return 0; }, WhiteMs + 50);
        }

        private static void Long(GameLiving l, Heir h, GameLiving first)
        {
            if (first == null)
                return;
            h.Out = h.Flying = true;
            h.OutAt = Now;
            h.Heat = 0;
            h.Region = l.CurrentRegionID;
            int mine = ++h.Throw, spec = SpecOf(l);
            var path = new List<GameLiving> { first };
            while (path.Count < LongTargets)
            {
                GameLiving last = path[^1];
                GameLiving next = Foes(l, new Point3D(last.X, last.Y, last.Z), LongHop).FirstOrDefault(n => !path.Contains(n));
                if (next == null)
                    break;
                path.Add(next);
            }
            // (too few of them: it goes round again)
            int some = path.Count;
            for (int i = 0; some > 1 && path.Count < LongTargets; i++)
                path.Add(path[i]);
            Tell(l, h);
            GameLiving from = l;
            int at = 0;
            int ms = Flight(l, first);
            Near(l, $"#HAMMER|long|{l.ObjectID}|{l.ObjectID}|{first.ObjectID}|{ms}|{l.ActiveWeapon?.Model ?? 0}");
            h.At = new Point3D(first.X, first.Y, first.Z);
            new ECSGameTimer(l, _ =>
            {
                if (h.Throw != mine || !l.IsAlive)
                    return 0;
                GameLiving n = path[at];
                h.At = new Point3D(n.X, n.Y, n.Z);
                if (n.IsAlive)
                {
                    Near(n, $"#HAMMER|hit|{n.ObjectID}|2");
                    h.Long += Hurt(l, n, (int) (Usual(l, h) * LongShare(spec)), eDamageType.Crush);
                }
                if (++at >= path.Count)
                {
                    Home(l, h);
                    return 0;
                }
                int hop = Flight(n, path[at]);
                Near(l, $"#HAMMER|long|{l.ObjectID}|{n.ObjectID}|{path[at].ObjectID}|{hop}|{l.ActiveWeapon?.Model ?? 0}");
                return hop;
            }, ms);
            Watch(l, h, mine);
        }

        // ------------------------------------------------------------------ his own blows

        /// <summary>WeaponAction: a blow of its own weapon landed - iron or fist.</summary>
        public static void OnBlow(GameLiving l, AttackData ad)
        {
            if (!IsOn(l) || ad?.Target == null || !ad.IsMeleeAttack || ad.AttackResult is not (eAttackResult.HitUnstyled or eAttackResult.HitStyle))
                return;
            Heir h = _heirs.GetOrCreateValue(l);
            int blow = ad.Damage + ad.CriticalDamage;
            if (h.Out)
            {
                h.Fist += blow;
                if (h.Heat < HeatMax && !h.Flying)
                {
                    h.Heat = Math.Min(HeatMax, h.Heat + (Now < h.WhiteUntil ? HeatMax : ad.Style != null ? 2 : 1));
                    Tell(l, h);
                }
                Near(ad.Target, $"#HAMMER|fist|{ad.Target.ObjectID}|{l.ObjectID}|{h.Heat}");
                return;
            }
            h.Blow = h.Blow <= 0 ? blow : h.Blow * 0.7 + blow * 0.3;
            h.Steel += blow;
            if (h.Sparks > 0 && Now < h.SparksUntil)
            {
                int heat = h.Sparks;
                h.Sparks = 0;
                Near(ad.Target, $"#HAMMER|sparks|{ad.Target.ObjectID}|{heat}");
                foreach (GameLiving n in Foes(l, new Point3D(ad.Target.X, ad.Target.Y, ad.Target.Z), 220).Take(MostStruck).ToList())
                    h.Spark += Hurt(l, n, (int) (Usual(l, h) * 0.04 * heat), eDamageType.Heat);
                Tell(l, h);
            }
        }

        private static List<GameLiving> Foes(GameLiving l, Point3D at, int radius) =>
            // (those in the fight; nobody is woken by it)
            ClassKitSpellHelp.FoesNear(l, at, radius).Where(n => (n.InCombat || n == l.TargetObject) && n is not Banneret.CourtNpc and not Brands.RockNpc)
                .OrderBy(n => n == l.TargetObject ? 0 : 1).ThenBy(n => n.GetDistanceTo(at)).ToList();

        private static int Hurt(GameLiving l, GameLiving foe, int damage, eDamageType type)
        {
            if (damage <= 0 || foe == null || !foe.IsAlive)
                return 0;
            var ad = new AttackData
            {
                Attacker = l, Target = foe, Damage = damage, DamageType = type, AttackType = AttackData.eAttackType.Spell,
                AttackResult = eAttackResult.HitUnstyled, CausesCombat = true,
            };
            foe.OnAttackedByEnemy(ad);
            l.DealDamage(ad);
            return damage;
        }

        // ------------------------------------------------------------------ a bot's play

        public static void BotThink(GameBot b)
        {
            if (b == null || !IsOn(b) || !b.IsAlive || b.IsStunned || b.IsMezzed || b.TargetObject is not GameLiving foe || !foe.IsAlive)
                return;
            Heir h = _heirs.GetOrCreateValue(b);
            if (h.Flying || !b.InCombat && !h.Out)
                return;
            int spec = SpecOf(b);
            bool Can(HammerDeed d) => spec >= Deeds[(int) d].At && Now >= h.Again[(int) d] && Refused(b, d) == null;
            void Play(HammerDeed d)
            {
                h.Again[(int) d] = Now + Deeds[(int) d].RecastS * 1000 + 600;
                Do(b, d);
            }
            if (!b.InCombat)
            {
                if (Can(HammerDeed.Throw))
                    Play(HammerDeed.Throw);                // (the fight is over: it comes home)
                return;
            }
            int about = Foes(b, new Point3D(foe.X, foe.Y, foe.Z), 350).Count;
            if (Can(HammerDeed.WhiteHeat) && foe.HealthPercent > 45)
                Play(HammerDeed.WhiteHeat);
            else if (Can(HammerDeed.LongThrow) && (about >= 2 || foe.HealthPercent > 60))
                Play(HammerDeed.LongThrow);
            else if (Can(HammerDeed.Ring) && (about >= 2 || foe.HealthPercent > 50))
                Play(HammerDeed.Ring);
            else if (h.Out && h.Heat >= HeatMax && Can(HammerDeed.Leap))
                Play(HammerDeed.Leap);
            else if (h.Out && (h.Heat >= HeatMax || foe.HealthPercent < 15) && Can(HammerDeed.Throw))
                Play(HammerDeed.Throw);
            else if (!h.Out && h.Sparks == 0 && foe.HealthPercent > 20 && Can(HammerDeed.Throw))
                Play(HammerDeed.Throw);
        }

        // ------------------------------------------------------------------ told

        public static string Tally(GameLiving l) => l == null || !_heirs.TryGetValue(l, out Heir h) ? "no hammer"
            : $"out {h.Out}, heat {h.Heat}, throws {h.Throws}, leaps {h.Leaps}; iron {h.Steel}, fists {h.Fist}, thrown {h.Thrown}, home {h.Home}, slam {h.Slam}, rung {h.Rung}, long {h.Long}, sparks {h.Spark}, usual blow {h.Blow:0}";

        private static void Near(GameLiving at, string s)
        {
            foreach (GamePlayer p in at.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                NewClient.Send(p, s);
        }

        /// <summary>His client: where it is and how hot. Everyone near: how hot it glows.</summary>
        private static void Tell(GameLiving l, Heir h)
        {
            if (l.ObjectState != GameObject.eObjectState.Active)
                return;
            string s = $"#HAMMER|state|{l.ObjectID}|{(h.Out ? 1 : 0)}|{(h.Out ? h.Heat : Now < h.SparksUntil ? h.Sparks : 0)}|{(Now < h.WhiteUntil ? 1 : 0)}";
            if (s == h.Sent && h.SentIn == l.CurrentRegionID)
                return;
            h.Sent = s;
            h.SentIn = l.CurrentRegionID;
            Near(l, s);
        }

        public static void Rest(GameLiving l)
        {
            if (!_heirs.TryGetValue(l, out Heir h))
                return;
            Caught(l, h, false);
            h.WhiteUntil = 0;
            Near(l, $"#HAMMER|hand|{l.ObjectID}");
            Tell(l, h);
        }

        /// <summary>The client is (back) in the world.</summary>
        public static void Warm(GamePlayer p)
        {
            if (IsOn(p) && _heirs.TryGetValue(p, out Heir h) && h.SentIn != p.CurrentRegionID)
                Tell(p, h);
        }
    }
}
