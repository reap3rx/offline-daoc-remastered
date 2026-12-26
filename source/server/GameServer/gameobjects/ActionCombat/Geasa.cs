using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using DOL.AI.Brain;
using DOL.GS.PacketHandler;

namespace DOL.GS
{
    /// <summary>A vow a Geisbound can swear. They are flags: from Geasa 35 two may be held together.</summary>
    [Flags]
    public enum Geis { None = 0, Ford = 1, Foe = 2, Face = 4, Hand = 8 }

    /// <summary>
    /// The Geisbound (Ryan's second Hibernian class; designed 2026-12-24): a spear fighter whose strength is a geis, the sacred
    /// vow that heroes like Cu Chulainn drew their power from and were ruined by. A sworn vow stands until it is broken or
    /// another is sworn. While you keep it in a fight a stroke of ogham is cut every few seconds, up to five; every stroke is
    /// strength, and each vow gives its own besides:
    ///   the Ford   never leave the ground where the fight began           - blows on you weaken
    ///   the Foe    harm only the one you struck first                     - your blows on it are heavier
    ///   the Face   never strike a foe from behind                         - your blows heal you
    ///   the Hand   never parry, never dodge                               - what strikes you is struck back; blows cut strokes too
    /// Strokes can be spent (Gae Bulg: the barbed spear; Riastrad: the warp spasm, at five) or thrown away with the vow
    /// (Forswear: everything about you is struck, and the ruin falls on you). A vow broken any other way is only the ruin:
    /// strokes gone, weaker and easier to hurt for a while, and nothing to be sworn until it has passed. A fight ended with
    /// three strokes or more is a vow fulfilled: some health and endurance back.
    /// Strong in long single fights - where the Veilblade is weak - and undone by a fight that won't hold still.
    /// </summary>
    public static class Geasa
    {
        public const string Spec = "Geasa";
        public const int MaxStrokes = 5, TwoVowsAt = 35;
        public const int FordRadius = 350, FordGraceMs = 1000;
        public const int FightMs = 7000;                       // no blow given or taken for this long: the fight is over
        public const int RuinMs = 8000, RiastradMs = 10000, HandGapMs = 1500;
        public const double PerStroke = 0.025;                 // your blows, for each stroke, whatever the vow
        public const double FordPer = 0.03, FoePer = 0.03, FacePer = 0.02, HandPer = 0.07;
        public const double RuinDealt = 0.85, RuinTaken = 1.15, RiastradDealt = 1.2, RiastradTaken = 0.9;
        public const double BulgBase = 0.3, BulgPer = 0.25, ForswearPer = 0.3;
        public const int BulgRange = 400, ForswearRadius = 350, ForswearMost = 6;
        public const double FulfilledPer = 0.04;

        private static readonly (Geis Vow, string Name)[] Names =
        {
            (Geis.Ford, "Geis of the Ford"), (Geis.Foe, "Geis of the Single Foe"), (Geis.Face, "Geis of the Open Face"), (Geis.Hand, "Geis of the Bared Hand"),
        };

        public static string NameOf(Geis g) => string.Join(" and the ", Names.Where(n => (g & n.Vow) != 0).Select(n => n.Name));

        /// <summary>A stroke is cut this often while the vow is kept: 5 s at Geasa 1, 3.5 s at 50.</summary>
        public static int StrokeMs(int spec) => (int) (5000 - 1500 * Math.Clamp(spec, 0, 50) / 50.0);

        public static double Dealt(Geis vows, int strokes, bool onTheFoe, bool ruined, bool riastrad) =>
            (1 + strokes * (PerStroke + ((vows & Geis.Foe) != 0 && onTheFoe ? FoePer : 0))) * (ruined ? RuinDealt : 1) * (riastrad ? RiastradDealt : 1);

        public static double Taken(Geis vows, int strokes, bool ruined, bool riastrad) =>
            (1 - ((vows & Geis.Ford) != 0 ? strokes * FordPer : 0)) * (ruined ? RuinTaken : 1) * (riastrad ? RiastradTaken : 1);

        public static double BulgFor(int strokes) => strokes <= 0 ? 0 : BulgBase + BulgPer * strokes;

        /// <summary>What a vow sworn now would make of the ones held: two together from Geasa 35 (the older gives way).</summary>
        public static Geis With(Geis held, Geis last, Geis sworn, int spec)
        {
            if (spec < TwoVowsAt || held == Geis.None || held == sworn)
                return sworn;
            return (last == sworn ? held & ~sworn : last) | sworn;
        }

        // ------------------------------------------------------------------ the state

        private sealed class Oath
        {
            public Geis Vows, Last;
            public int Strokes;
            public bool Fight;
            public long LastBlow, NextStroke, RuinUntil, RiastradUntil, OutSince, NextHand;
            public Point3D Ford;
            public ushort FordRegion;
            public GameLiving Foe;
            public double Blow;
            public bool Watching, Inside;                          // (Inside: a blow of its own making is landing)
            public string Sent;
            public ushort SentIn;
            public string Lit;
            public long NextBulg, NextRage;                        // (a bot's waits: a player's are its spells')
            public int Cut, Broken, Fulfilled, Bulg, Healed, Back;   // (/veil geis)
        }

        private static readonly ConditionalWeakTable<GameLiving, Oath> _oaths = new();
        private static readonly bool Logged = System.IO.File.Exists("veil-log");
        private static void Log(string s) { if (Logged) Console.WriteLine("[Geis] " + s); }
        private static long Now => GameLoop.GameLoopTime;

        public static bool IsOn(GameLiving l) => l is GamePlayer or GameBot && HibernianKits.ClassOf(l) == (int) eCharacterClass.Geisbound;
        private static int SpecOf(GameLiving l) => Math.Max(1, l?.GetModifiedSpecLevel(Spec) ?? 1);
        public static int StrokesOf(GameLiving l) => l != null && _oaths.TryGetValue(l, out Oath o) ? o.Strokes : 0;
        public static Geis VowsOf(GameLiving l) => l != null && _oaths.TryGetValue(l, out Oath o) ? o.Vows : Geis.None;

        // ------------------------------------------------------------------ sworn

        /// <summary>Why it can't be sworn now, or null.</summary>
        public static string Refused(GameLiving l, Geis g)
        {
            Oath o = _oaths.GetOrCreateValue(l);
            if (Now < o.RuinUntil)
                return "The ruin of your broken vow is still on you.";
            if ((o.Vows & g) != 0)
                return $"The {NameOf(g)} already binds you.";
            if (o.Fight && o.Strokes > 0 && !(SpecOf(l) >= TwoVowsAt && System.Numerics.BitOperations.PopCount((uint) o.Vows) == 1))
                return "You are bound: a vow isn't changed in the middle of a fight. Keep it, spend it or forswear it.";
            return null;
        }

        public static void Swear(GameLiving l, Geis g)
        {
            Oath o = _oaths.GetOrCreateValue(l);
            o.Vows = With(o.Vows, o.Last, g, SpecOf(l));
            o.Last = g;
            if (o.Fight)
                Begin(l, o, l.TargetObject as GameLiving);
            Say(l, $"You swear the {NameOf(g)}.");
            Near(l, $"#OATH|swear|{l.ObjectID}|{(int) g}");
            Watch(l, o);
            Tell(l, o);
        }

        private static void Begin(GameLiving l, Oath o, GameLiving foe)
        {
            if (!o.Fight)
                o.NextStroke = Now + StrokeMs(SpecOf(l));
            o.Fight = true;
            o.Ford = new Point3D(l.X, l.Y, l.Z);
            o.FordRegion = l.CurrentRegionID;
            o.OutSince = 0;
            if (foe != null && foe != l && GameServer.ServerRules.IsAllowedToAttack(l, foe, true))
                o.Foe = foe;
        }

        // ------------------------------------------------------------------ the fight

        /// <summary>GameLiving.TakeDamage: how much more or less of a blow lands, for a Geisbound that gives it or takes it.</summary>
        public static double Factor(GameLiving victim, GameObject source)
        {
            double f = 1;
            if (source is GameLiving s && s != victim && _oaths.TryGetValue(s, out Oath a) && IsOn(s))
                f *= Dealt(a.Vows, a.Strokes, victim == a.Foe, Now < a.RuinUntil, Now < a.RiastradUntil);
            if (victim != null && _oaths.TryGetValue(victim, out Oath b) && IsOn(victim))
                f *= Taken(b.Vows, b.Strokes, Now < b.RuinUntil, Now < b.RiastradUntil);
            return f;
        }

        /// <summary>GameLiving.TakeDamage, once it is done.</summary>
        public static void AfterDamage(GameLiving victim, GameObject source, int damage)
        {
            if (damage <= 0 || source is not GameLiving s || s == victim)
                return;
            if (IsOn(s))
                Gave(s, victim, damage);
            if (IsOn(victim))
                Took(victim, s, damage);
        }

        private static void Gave(GameLiving l, GameLiving foe, int damage)
        {
            Oath o = _oaths.GetOrCreateValue(l);
            o.LastBlow = Now;
            if (!o.Fight)
                Begin(l, o, foe);
            Watch(l, o);
            if (o.Inside)
                return;
            if ((o.Vows & Geis.Foe) != 0 && o.Foe != foe)
            {
                if (o.Foe is { IsAlive: true, ObjectState: GameObject.eObjectState.Active })
                {
                    Break(l, $"You swore to harm no one but {o.Foe.GetName(0, false)}");
                    return;
                }
                o.Foe = foe;                                       // (the last one fell: the vow passes to the next)
            }
            if ((o.Vows & Geis.Face) != 0 && o.Strokes > 0 && l.IsAlive && l.Health < l.MaxHealth)
                o.Healed += l.ChangeHealth(l, eHealthChangeType.Spell, Math.Max(1, (int) (damage * FacePer * o.Strokes)));
        }

        private static void Took(GameLiving l, GameLiving by, int damage)
        {
            Oath o = _oaths.GetOrCreateValue(l);
            o.LastBlow = Now;
            if (!o.Fight)
                Begin(l, o, null);                                 // (the foe is the first you strike, not the first to strike you)
            Watch(l, o);
            if ((o.Vows & Geis.Hand) == 0 || !l.IsAlive || Now < o.RuinUntil)
                return;
            if (o.Strokes > 0 && by.IsAlive && l.IsWithinRadius(by, 500))
            {
                Near(by, $"#OATH|back|{by.ObjectID}|{l.ObjectID}");
                o.Back += Hurt(l, o, by, (int) (damage * HandPer * o.Strokes), eDamageType.Spirit);
            }
            if (Now >= o.NextHand)
            {
                o.NextHand = Now + HandGapMs;
                Cut(l, o);
            }
        }

        /// <summary>WeaponAction: a blow of its own weapon landed.</summary>
        public static void OnBlow(GameLiving l, AttackData ad)
        {
            if (!IsOn(l) || ad?.Target == null || !ad.IsMeleeAttack || ad.AttackResult is not (eAttackResult.HitUnstyled or eAttackResult.HitStyle))
                return;
            Oath o = _oaths.GetOrCreateValue(l);
            int blow = ad.Damage + ad.CriticalDamage;
            o.Blow = o.Blow <= 0 ? blow : o.Blow * 0.7 + blow * 0.3;
            if (o.Strokes > 0 || Now < o.RiastradUntil)            // (the vow's mark on what it strikes: brighter by its strokes)
                Near(ad.Target, $"#OATH|blow|{ad.Target.ObjectID}|{(Now < o.RiastradUntil ? 6 : o.Strokes)}|{(int) o.Vows}");
            if ((o.Vows & Geis.Face) != 0 && IsBehind(l, ad.Target))
                Break(l, "You struck from behind");
            if (l is GameBot b)
                BotTurn(b, o, ad.Target);
        }

        /// <summary>Where a back style would open.</summary>
        public static bool IsBehind(GameLiving l, GameLiving foe) => foe.GetAngle(l) is > 150 and < 210;

        /// <summary>ActionCombat: the parry or the dodge was pressed (a bot's are its own reflexes and don't count).</summary>
        public static void OnGuard(GameLiving l)
        {
            if (l != null && _oaths.TryGetValue(l, out Oath o) && (o.Vows & Geis.Hand) != 0 && o.Fight)
                Break(l, "You raised a hand against the blow");
        }

        private static void Cut(GameLiving l, Oath o)
        {
            if (o.Vows == Geis.None || o.Strokes >= MaxStrokes || Now < o.RiastradUntil)
                return;
            o.Strokes++;
            o.Cut++;
            o.NextStroke = Now + StrokeMs(SpecOf(l));
            Near(l, $"#OATH|stroke|{l.ObjectID}|{o.Strokes}");
            Log($"{l.Name}: stroke {o.Strokes} ({o.Vows})");
            Tell(l, o);
        }

        // ------------------------------------------------------------------ the watch: a quarter second at a time

        private static void Watch(GameLiving l, Oath o)
        {
            if (o.Watching)
                return;
            o.Watching = true;
            new ECSGameTimer(l, _ =>
            {
                try
                {
                    if (Step(l, o))
                        return 250;
                }
                catch (Exception e)
                {
                    Console.WriteLine("[Geasa] " + e);
                }
                o.Watching = false;
                return 0;
            }, 250);
        }

        private static bool Step(GameLiving l, Oath o)
        {
            if (!l.IsAlive || l.ObjectState != GameObject.eObjectState.Active || !IsOn(l))
            {
                Quiet(o);                                          // (death ends the fight; the vow stands)
                Tell(l, o);
                return false;
            }
            if (o.Fight && Now - o.LastBlow > FightMs)
                Fulfil(l, o);
            if (o.Fight && o.Vows != Geis.None && Now >= o.RuinUntil)
            {
                if ((o.Vows & Geis.Ford) != 0 && Now >= o.RiastradUntil)
                {
                    bool within = l.CurrentRegionID == o.FordRegion && l.IsWithinRadius(o.Ford, FordRadius);
                    if (within)
                        o.OutSince = 0;
                    else if (o.OutSince == 0)
                    {
                        o.OutSince = Now;
                        Say(l, "Back to the ford, or your vow is broken!");
                    }
                    else if (Now - o.OutSince >= FordGraceMs)
                        Break(l, "You left the ford");
                }
                if (Now >= o.NextStroke)
                    Cut(l, o);
            }
            Tell(l, o);
            return o.Fight || Now < o.RuinUntil || Now < o.RiastradUntil;
        }

        private static void Quiet(Oath o)
        {
            o.Fight = false;
            o.Strokes = 0;
            o.Foe = null;
            o.OutSince = 0;
            o.RiastradUntil = 0;
        }

        private static void Fulfil(GameLiving l, Oath o)
        {
            int kept = o.Vows == Geis.None ? 0 : o.Strokes;
            Quiet(o);
            if (kept < 3)
                return;
            o.Fulfilled++;
            l.ChangeHealth(l, eHealthChangeType.Spell, (int) (l.MaxHealth * FulfilledPer * kept));
            l.ChangeEndurance(l, eEnduranceChangeType.Spell, (int) (l.MaxEndurance * FulfilledPer * 2 * kept));
            Say(l, "Your vow is fulfilled, and it gives back what it took.");
            Near(l, $"#OATH|kept|{l.ObjectID}");
        }

        /// <summary>A vow broken: the strokes go, and the ruin comes. In the Riastrad nothing holds you, not even a vow.</summary>
        public static void Break(GameLiving l, string why)
        {
            Oath o = _oaths.GetOrCreateValue(l);
            if (o.Vows == Geis.None || Now < o.RiastradUntil)
                return;
            o.Vows = Geis.None;
            o.Strokes = 0;
            o.Broken++;
            o.RuinUntil = Now + RuinMs;
            Say(l, $"{why} - your geis is broken, and its ruin is on you!", eChatType.CT_Important);
            Near(l, $"#OATH|ruin|{l.ObjectID}");
            Log($"{l.Name}: broken ({why})");
            Watch(l, o);
            Tell(l, o);
        }

        /// <summary>(/veil strokes: tests)</summary>
        public static void Test(GameLiving l, int strokes)
        {
            Oath o = _oaths.GetOrCreateValue(l);
            Begin(l, o, l.TargetObject as GameLiving);
            o.LastBlow = Now;
            o.Strokes = Math.Clamp(strokes, 1, MaxStrokes) - 1;
            Watch(l, o);
            Cut(l, o);
        }

        // ------------------------------------------------------------------ strokes spent

        public static GameLiving Reach(GameLiving l) =>
            l?.TargetObject is GameLiving foe && foe.IsAlive && GameServer.ServerRules.IsAllowedToAttack(l, foe, true) && l.IsWithinRadius(foe, BulgRange) &&
            l.IsObjectInFront(foe, 180) ? foe : null;

        /// <summary>Gae Bulg: the barbed spear, driven home with every stroke you have; the barbs bleed.</summary>
        public static bool Bulg(GameLiving l)
        {
            Oath o = _oaths.GetOrCreateValue(l);
            if (o.Strokes <= 0 || Reach(l) is not GameLiving foe)
                return false;
            int n = o.Strokes, whole = (int) (Usual(l, o) * BulgFor(n));
            o.Strokes = 0;                                         // (spent first: they don't also strengthen it)
            o.NextStroke = Now + StrokeMs(SpecOf(l));
            foreach (GamePlayer p in l.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                p.Out.SendCombatAnimation(l, foe, (ushort) (l.ActiveWeapon?.Model ?? 0), 0, 0x0D, 0, 0x0B, foe.HealthPercent);
            Near(foe, $"#OATH|bulg|{foe.ObjectID}|{n}|{l.ObjectID}");
            int now = whole * 6 / 10, barb = (whole - now) / 4;
            o.Bulg += Hurt(l, o, foe, now, eDamageType.Thrust);
            int ticks = 4;
            if (barb > 0)
                new ECSGameTimer(foe, _ =>
                {
                    if (!foe.IsAlive || !l.IsAlive || foe.ObjectState != GameObject.eObjectState.Active)
                        return 0;
                    Near(foe, $"#OATH|barb|{foe.ObjectID}");
                    o.Bulg += Hurt(l, o, foe, barb, eDamageType.Body);
                    return --ticks > 0 ? 1500 : 0;
                }, 1500);
            Say(l, $"The barbs of the Gae Bulg open in {foe.GetName(0, false)}!");
            Log($"{l.Name}: Gae Bulg with {n}: {whole}");
            Tell(l, o);
            return true;
        }

        /// <summary>Forswear: the vow thrown away on purpose. All about you is struck, and the ruin is yours.</summary>
        public static int Forswear(GameLiving l)
        {
            Oath o = _oaths.GetOrCreateValue(l);
            if (o.Vows == Geis.None || o.Strokes <= 0)
                return 0;
            int each = (int) (Usual(l, o) * ForswearPer * o.Strokes);
            Near(l, $"#OATH|forswear|{l.ObjectID}|{o.Strokes}");
            o.RiastradUntil = 0;
            Break(l, "You forswear yourself");
            int n = 0;
            foreach (GameNPC foe in l.GetNPCsInRadius(ForswearRadius).Where(x => x.IsAlive && x.InCombat && GameServer.ServerRules.IsAllowedToAttack(l, x, true))
                         .OrderBy(x => x.GetDistanceTo(l)).Take(ForswearMost))
            {
                Near(foe, $"#OATH|struck|{foe.ObjectID}");
                Hurt(l, o, foe, each, eDamageType.Spirit);
                n++;
            }
            return n;
        }

        /// <summary>Riastrad: the warp spasm. Five strokes, held; no vow can break while it burns, and it burns them away.</summary>
        public static bool Riastrad(GameLiving l)
        {
            Oath o = _oaths.GetOrCreateValue(l);
            if (o.Strokes < MaxStrokes)
                return false;
            o.RiastradUntil = Now + RiastradMs;
            Say(l, "The riastrad takes you: your body twists in its skin, and the hero's light stands over your brow!", eChatType.CT_Important);
            Near(l, $"#OATH|riastrad|{l.ObjectID}|{RiastradMs}");
            new ECSGameTimer(l, _ =>
            {
                if (o.RiastradUntil == 0)
                    return 0;                                      // (forsworn, or dead, meanwhile)
                o.RiastradUntil = 0;
                o.Strokes = 0;
                o.NextStroke = Now + StrokeMs(SpecOf(l));
                if (o.Fight)
                    Begin(l, o, l.TargetObject as GameLiving);     // (where the fit left you is the ford now, and your foe your foe)
                Say(l, "The riastrad leaves you.");
                Tell(l, o);
                return 0;
            }, RiastradMs);
            Tell(l, o);
            return true;
        }

        private static double Usual(GameLiving l, Oath o) => Math.Max(o.Blow, 4 + l.Level * 3);

        private static int Hurt(GameLiving l, Oath o, GameLiving foe, int damage, eDamageType type)
        {
            if (damage <= 0 || foe == null || !foe.IsAlive)
                return 0;
            var ad = new AttackData
            {
                Attacker = l, Target = foe, Damage = damage, DamageType = type, AttackType = AttackData.eAttackType.Spell,
                AttackResult = eAttackResult.HitUnstyled, CausesCombat = true,
            };
            bool was = o.Inside;
            o.Inside = true;                                       // (its own making: no vow is judged by it)
            try
            {
                foe.OnAttackedByEnemy(ad);
                l.DealDamage(ad);
            }
            finally
            {
                o.Inside = was;
            }
            return damage;
        }

        // ------------------------------------------------------------------ a bot's play

        public static void BotThink(GameBot b)
        {
            if (b == null || !IsOn(b) || !b.IsAlive || !b.InCombat)
                return;
            Oath o = _oaths.GetOrCreateValue(b);
            if (o.Vows != Geis.None || Now < o.RuinUntil)
                return;
            int spec = SpecOf(b);
            int after = b.attackComponent.AttackerTracker.Attackers.Count(a => a is GameNPC n && n.TargetObject == b);
            // it stands its ground when they come to it, names its foe otherwise; two vows when it can bear them
            Geis first = after > 1 || spec < 8 ? Geis.Ford : Geis.Foe;
            Swear(b, first);
            if (spec >= TwoVowsAt && after > 0)
                Swear(b, first == Geis.Foe ? Geis.Ford : Geis.Hand);
        }

        private static void BotTurn(GameBot b, Oath o, GameLiving foe)
        {
            int spec = SpecOf(b);
            if (Now < o.RiastradUntil || !foe.IsAlive)
                return;
            if (spec >= 30 && o.Strokes >= MaxStrokes && foe.HealthPercent > 35 && Now >= o.NextRage)
            {
                o.NextRage = Now + 90000;
                Riastrad(b);
            }
            else if (spec >= 10 && o.Strokes >= (foe.HealthPercent < 25 ? 2 : 4) && Now >= o.NextBulg)
            {
                o.NextBulg = Now + 12000;
                b.TargetObject = foe;
                Bulg(b);
            }
        }

        // ------------------------------------------------------------------ told

        public static string Tally(GameLiving l) => l == null || !_oaths.TryGetValue(l, out Oath o) ? "no oath"
            : $"{o.Vows}, strokes {o.Strokes} (cut {o.Cut}), broken {o.Broken}, fulfilled {o.Fulfilled}, Gae Bulg {o.Bulg}, healed {o.Healed}, struck back {o.Back}, usual blow {o.Blow:0}";

        /// <summary>"#GEIS|vows|strokes|state|x|y|z|radius" - state: 0 at peace, 1 in a fight, 2 out of the ford, 3 ruined, 4 the Riastrad.</summary>
        public static void Rest(GameLiving l)
        {
            if (!IsOn(l) || !_oaths.TryGetValue(l, out Oath o))
                return;
            o.Vows = 0;
            o.Strokes = 0;
            o.Fight = false;
            o.RuinUntil = o.RiastradUntil = 0;
            o.Foe = null;
            Tell(l, o);
        }

        private static void Tell(GameLiving l, Oath o)
        {
            // the spear's own light, for everyone near: gold from three strokes, the riastrad's red
            string lit = $"#BLADE|{l.ObjectID}|{(Now < o.RiastradUntil ? 9 : o.Strokes >= 3 ? 8 : 0)}";
            if (lit != o.Lit)
            {
                o.Lit = lit;
                Near(l, lit);
            }
            if (l is not GamePlayer p)
                return;
            int state = Now < o.RiastradUntil ? 4 : Now < o.RuinUntil ? 3 : !o.Fight ? 0 : o.OutSince > 0 ? 2 : 1;
            bool ford = o.Fight && (o.Vows & Geis.Ford) != 0 && state != 4;
            string s = $"#GEIS|{(int) o.Vows}|{o.Strokes}|{state}|" + (ford ? $"{o.Ford.X}|{o.Ford.Y}|{o.Ford.Z}|{FordRadius}" : "0|0|0|0");
            if (s == o.Sent && p.CurrentRegionID == o.SentIn)
                return;
            o.Sent = s;
            o.SentIn = p.CurrentRegionID;
            NewClient.Send(p, s);
        }

        /// <summary>The client is (back) in the world: it is told again.</summary>
        public static void Warm(GamePlayer p)
        {
            if (!IsOn(p))
                return;
            Oath o = _oaths.GetOrCreateValue(p);
            if (o.Sent == null || o.SentIn != p.CurrentRegionID)   // (another region: its world is built anew)
                Tell(p, o);
        }

        /// <summary>The vows on the wheel (/songwheel list), as their spells are called.</summary>
        public static IEnumerable<string> Wheel(GamePlayer p)
        {
            int spec = p.GetBaseSpecLevel(Spec);
            return new[] { (FordAt, Geis.Ford), (FoeAt, Geis.Foe), (FaceAt, Geis.Face), (HandAt, Geis.Hand) }.Where(v => spec >= v.Item1).Select(v => NameOf(v.Item2));
        }

        /// <summary>The wheel tapped: the vow that fits.</summary>
        public static int Fitting(GamePlayer p)
        {
            int spec = p.GetBaseSpecLevel(Spec);
            int about = p.GetNPCsInRadius(600).Count(n => n.IsAlive && n.InCombat && n.TargetObject == p);
            Geis held = VowsOf(p);
            int id = spec >= FoeAt && about <= 1 && (held & Geis.Foe) == 0 ? FoeId : (held & Geis.Ford) == 0 ? FordId : spec >= FoeAt && (held & Geis.Foe) == 0 ? FoeId : FordId;
            return id;
        }

        public const int FordAt = 1, FoeAt = 8, FaceAt = 14, HandAt = 22, BulgAt = 10, ForswearAt = 18, RiastradAt = 30;
        public const int FordId = 97910, FoeId = 97911, FaceId = 97912, HandId = 97913, BulgId = 97914, ForswearId = 97915, RiastradId = 97916;
        public const string WheelKey = "Oath Wheel";

        private static void Say(GameLiving l, string text, eChatType type = eChatType.CT_Spell)
        {
            if (l is GamePlayer p)
                p.Out.SendMessage(text, type, eChatLoc.CL_SystemWindow);
        }

        /// <summary>"#OATH|what|whose|...": its show, on every client near (combat/class_fx.gd).</summary>
        private static void Near(GameLiving at, string s)
        {
            foreach (GamePlayer p in at.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                NewClient.Send(p, s);
        }
    }

    [SkillHandler(Geasa.WheelKey)]
    public class OathWheelAbilityHandler : IAbilityActionHandler
    {
        public void Execute(Ability ab, GamePlayer player)
        {
            if (player != null && player.IsAlive && SkillBase.GetSpellByID(Geasa.Fitting(player)) is Spell sp)
                player.CastSpell(sp, SkillBase.GetSpellLine(Geasa.Spec));
        }
    }
}
