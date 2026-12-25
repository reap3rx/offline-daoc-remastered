using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using DOL.AI.Brain;
using DOL.GS.PacketHandler;
using DOL.GS.Styles;

namespace DOL.GS
{
    /// <summary>The magics of Albion a Caliburn lays on the blade.</summary>
    public enum Brand { None = 0, Stone = 1, Flame = 2, Frost = 3, Gale = 4, Blood = 5, Dreams = 6 }

    /// <summary>
    /// The Caliburn (Ryan's battlemage, his idea, 2026-12-24): a two-handed sword with the magic of Albion cast through it. A
    /// short spell brands the blade for a few blows - held longer it holds more (ChannelCasting: the rank before, the rank,
    /// the rank after). Every blow that lands spends one and gives its magic to what it hit; a style from the side gives it to
    /// everything in a cone before you, a chain or an answer to a parry to everything about you. Steel alone, the blade is
    /// weaker than a Paladin's or an Armsman's: the magic makes it up, and then some against many.
    ///   Stone   a rock elemental rises on each foe struck and beats on it     (a Theurgist's)
    ///   Flame   it burns                                                      (a Wizard's fire)
    ///   Frost   slowed; struck again while chilled, rooted                    (ice)
    ///   Gale    thrown back, its spell broken                                 (air)
    ///   Blood   its life comes to you                                         (a Sorcerer's body magic)
    ///   Dreams  staggered, then dazed                                         (mind magic)
    /// From Spellbrand 30 the blade holds two magics at once and every blow gives both. Discharge lets go of all that is left.
    /// </summary>
    public static class Brands
    {
        public const string Spec = "Spellbrand", WheelKey = "Brand Wheel";
        public const int TwinAt = 30, MostAround = 5, MostRocks = 4;
        public const int ConeReach = 350, ConeArc = 130, AroundReach = 275, DischargeReach = 325;
        public const double HitShare = 0.14, AreaShare = 0.30, BurnShare = 0.36, RockShare = 0.09, DrainShare = 0.12, DrainBack = 0.8, DischargeShare = 0.16;
        public const int BurnTicks = 4, BurnMs = 1500, RockLifeMs = 7000, RockMs = 1700;
        public const int ChillMs = 6000, RootAgainMs = 12000, ThrowAgainMs = 5000, StaggerAgainMs = 15000;
        public const int FirstId = 97920, DischargeId = 97950, DischargeAt = 10;

        /// <summary>Each magic's ranks: the Spellbrand level each comes at. A rank holds one blow more: 2, 3, 4, 5.</summary>
        public static readonly (Brand Magic, string Name, int[] At, ushort Fx, ushort Icon, eDamageType Type)[] Book =
        {
            (Brand.Stone, "Brand of Stone", new[] { 1, 13, 25, 37 }, 18, 18, eDamageType.Matter),
            (Brand.Flame, "Brand of Flame", new[] { 3, 15, 27, 39 }, 310, 310, eDamageType.Heat),
            (Brand.Frost, "Brand of Frost", new[] { 6, 17, 29, 41 }, 161, 161, eDamageType.Cold),
            (Brand.Gale, "Brand of the Gale", new[] { 9, 19, 31, 43 }, 407, 407, eDamageType.Energy),
            (Brand.Blood, "Brand of Blood", new[] { 11, 21, 33, 45 }, 662, 662, eDamageType.Body),
            (Brand.Dreams, "Brand of Dreams", new[] { 14, 23, 35, 47 }, 908, 908, eDamageType.Spirit),
        };

        public static int IdOf(Brand b, int rank) => FirstId + ((int) b - 1) * 4 + rank;
        public static int BlowsOf(int rank) => rank + 2;

        /// <summary>What a blade that holds these holds after another is laid on it: one magic, from Spellbrand 30 two - the
        /// older gives way. The same one again is only renewed, never piled up.</summary>
        public static List<(Brand Magic, int Blows)> With(IReadOnlyList<(Brand Magic, int Blows)> held, Brand b, int blows, int spec)
        {
            var now = held.Where(h => h.Magic != b && h.Blows > 0).ToList();
            int keep = spec >= TwinAt ? 1 : 0;
            while (now.Count > keep)
                now.RemoveAt(0);
            now.Add((b, Math.Max(blows, held.Where(h => h.Magic == b).Select(h => h.Blows).DefaultIfEmpty(0).Max())));
            return now;
        }

        private sealed class Blade
        {
            public List<(Brand Magic, int Blows)> Held = new();
            public double Blow;
            public bool Inside;
            public readonly List<GameNPC> Rocks = new();
            public string Sent;
            public ushort SentIn;
            public long NextBrand, NextDischarge;                 // (a bot's waits)
            public int Turn, Laid, Own, Magic, Struck, Healed, Raised;   // (/veil brand)
        }

        private sealed class Marks { public long ChilledUntil, NextRoot, NextThrow, NextStagger, BurnUntil; public int Burn; }

        private static readonly ConditionalWeakTable<GameLiving, Blade> _blades = new();
        private static readonly ConditionalWeakTable<GameLiving, Marks> _marks = new();
        private static long Now => GameLoop.GameLoopTime;

        public static bool IsOn(GameLiving l) => l is GamePlayer or GameBot && HibernianKits.ClassOf(l) == (int) eCharacterClass.Caliburn;
        private static int SpecOf(GameLiving l) => Math.Max(1, l?.GetModifiedSpecLevel(Spec) ?? 1);
        public static bool IsBrand(Spell s) => s?.SpellType == eSpellType.SpellBrand;
        public static (Brand Magic, int Blows) Read(Spell s) => ((Brand) ((int) s.Value / 10), (int) s.Value % 10);
        public static bool Holds(GameLiving l) => l != null && _blades.TryGetValue(l, out Blade b) && b.Held.Count > 0;

        // ------------------------------------------------------------------ laid on the blade

        public static void Lay(GameLiving l, Brand b, int blows)
        {
            Blade v = _blades.GetOrCreateValue(l);
            v.Held = With(v.Held, b, blows, SpecOf(l));
            v.Laid++;
            Tell(l, v);
        }

        // ------------------------------------------------------------------ given by the blows

        /// <summary>WeaponAction: a blow of its own weapon landed.</summary>
        public static void OnBlow(GameLiving l, AttackData ad)
        {
            if (!IsOn(l) || ad?.Target == null || !ad.IsMeleeAttack || ad.AttackResult is not (eAttackResult.HitUnstyled or eAttackResult.HitStyle))
                return;
            Blade v = _blades.GetOrCreateValue(l);
            int blow = ad.Damage + ad.CriticalDamage;
            v.Blow = v.Blow <= 0 ? blow : v.Blow * 0.7 + blow * 0.3;
            v.Own += blow;
            if (v.Held.Count > 0)
            {
                List<GameLiving> also = Reached(l, ad);
                foreach ((Brand b, _) in v.Held.ToList())
                {
                    Give(l, v, ad.Target, b, HitShare, true);
                    foreach (GameLiving t in also)
                        Give(l, v, t, b, AreaShare, false);
                }
                v.Struck += also.Count;
                v.Held = v.Held.Select(h => (h.Magic, h.Blows - 1)).Where(h => h.Item2 > 0).ToList();
                Tell(l, v);
            }
            if (l is GameBot bot)
                BotTurn(bot, v, ad.Target);
        }

        /// <summary>Who else a style's magic reaches: from the side a cone, a chain or an answer everything about you.</summary>
        private static List<GameLiving> Reached(GameLiving l, AttackData ad)
        {
            string kind = ad.Style == null || ad.Style.Spec != Specs.Two_Handed ? "" : ActionCombat.KindOf(ad.Style);
            bool cone = kind == "position" && ad.Style.OpeningRequirementValue == (int) Style.eOpeningPosition.Side;
            if (!cone && kind is not ("chain" or "reactive"))
                return new List<GameLiving>();
            return Foes(l, cone ? ConeReach : AroundReach).Where(t => t != ad.Target && (!cone || l.IsObjectInFront(t, ConeArc))).Take(MostAround).ToList();
        }

        /// <summary>Those already in the fight, the nearest first (a sweep of magic wakes nobody).</summary>
        private static IEnumerable<GameLiving> Foes(GameLiving l, int reach) =>
            l.GetNPCsInRadius((ushort) reach).Where(n => n.IsAlive && n.InCombat && n is not RockNpc && GameServer.ServerRules.IsAllowedToAttack(l, n, true))
                .OrderBy(n => n.GetDistanceTo(l));

        private static void Give(GameLiving l, Blade v, GameLiving t, Brand b, double share, bool first)
        {
            var page = Book[(int) b - 1];
            double blow = Usual(l, v);
            Marks m = _marks.GetOrCreateValue(t);
            foreach (GamePlayer p in t.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                NewClient.Send(p, $"#BRANDHIT|{t.ObjectID}|{(int) b}|{(first ? 1 : 0)}");   // (a burst in its colour: a whole spell on every blow hid the fight)
            int dealt = Hurt(l, v, t, (int) (blow * (share + (b == Brand.Blood ? DrainShare : 0))), page.Type);
            if (!t.IsAlive)
                return;
            switch (b)
            {
                case Brand.Stone:
                    Raise(l, v, t, (int) (blow * RockShare));
                    break;
                case Brand.Flame:
                    Burn(l, v, t, m, (int) (blow * BurnShare / BurnTicks));
                    break;
                case Brand.Frost:
                    if (Now < m.ChilledUntil && Now >= m.NextRoot)
                    {
                        m.NextRoot = Now + RootAgainMs;
                        Spells.ClassKitSpellHelp.Sub(l, FrostRoot, t);
                    }
                    else
                        Spells.ClassKitSpellHelp.Sub(l, FrostSnare, t);
                    m.ChilledUntil = Now + ChillMs;
                    break;
                case Brand.Gale:
                    HibernianHybrids.BreakSpell(l, t, "The gale");
                    if (Now >= m.NextThrow && Throw(l, t))
                        m.NextThrow = Now + ThrowAgainMs;
                    break;
                case Brand.Blood:
                    if (dealt > 0 && l.IsAlive && l.Health < l.MaxHealth)
                        v.Healed += l.ChangeHealth(l, eHealthChangeType.Spell, Math.Max(1, (int) (dealt * DrainBack * (first ? 1 : 0.5))));
                    break;
                case Brand.Dreams:
                    bool boss = t is GameNPC n && MonsterTiers.Tier(n) >= MonsterTiers.Purple;
                    if (first && !boss && Now >= m.NextStagger)
                    {
                        m.NextStagger = Now + StaggerAgainMs;
                        Spells.ClassKitSpellHelp.Sub(l, 30809, t);       // (StyleRework.Stagger: 2 s)
                    }
                    else
                        Spells.ClassKitSpellHelp.Sub(l, 30829, t);       // (Dazed: its blows slow)
                    break;
            }
        }

        public const int FrostSnare = 97955, FrostRoot = 97956;

        // ------------------------------------------------------------------ flame

        private static void Burn(GameLiving l, Blade v, GameLiving t, Marks m, int tick)
        {
            bool burning = Now < m.BurnUntil;
            m.Burn = Math.Max(tick, burning ? m.Burn : 0);
            m.BurnUntil = Now + BurnMs * BurnTicks + 100;              // (struck again it burns on, it doesn't burn twice)
            if (burning || tick <= 0)
                return;
            new ECSGameTimer(t, _ =>
            {
                if (!t.IsAlive || !l.IsAlive || t.ObjectState != GameObject.eObjectState.Active || Now >= m.BurnUntil)
                {
                    m.BurnUntil = 0;
                    return 0;
                }
                Hurt(l, v, t, m.Burn, eDamageType.Heat);
                return BurnMs;
            }, BurnMs);
        }

        // ------------------------------------------------------------------ gale

        private static bool Throw(GameLiving l, GameLiving t)
        {
            if (t is not GameNPC n || MonsterTiers.Tier(n) >= MonsterTiers.Purple || n.MaxSpeedBase <= 0 || n.IsStunned || n.IsMezzed || n is GameBot)
                return false;
            Point2D to = n.GetPointFromHeading(l.GetHeading(n), 190);
            n.StopFollowing();
            n.PathTo(new Point3D(to.X, to.Y, n.Z), 600);
            if (n.Brain != null)
                n.Brain.NextThinkTick = Now + 550;
            return true;
        }

        // ------------------------------------------------------------------ stone

        /// <summary>A rock elemental, risen where a foe was struck: it beats on that foe and is stone again in seconds.</summary>
        public sealed class RockNpc : GameNPC
        {
            public override void TakeDamage(GameObject source, eDamageType damageType, int damageAmount, int criticalAmount) { }
        }

        private static void Raise(GameLiving l, Blade v, GameLiving t, int damage)
        {
            lock (v.Rocks)
            {
                v.Rocks.RemoveAll(r => r.ObjectState != GameObject.eObjectState.Active);
                if (v.Rocks.Count >= MostRocks || v.Rocks.Any(r => r.TargetObject == t) || l.CurrentRegion == null)
                    return;
                Point2D at = t.GetPointFromHeading((ushort) ((t.GetHeading(l) + (v.Turn++ % 2 == 0 ? 1000 : 3096)) % 4096), 80);
                var rock = new RockNpc
                {
                    Name = "rock elemental", GuildName = "", Model = 124, Size = 28, Level = l.Level, Realm = l.Realm, X = at.X, Y = at.Y, Z = t.Z,
                    CurrentRegion = l.CurrentRegion, Flags = GameNPC.eFlags.DONTSHOWNAME | GameNPC.eFlags.CANTTARGET | GameNPC.eFlags.PEACE,
                    LoadedFromScript = true, RespawnInterval = -1, MaxSpeedBase = 250, TargetObject = t,
                };
                rock.Heading = new Point3D(at.X, at.Y, t.Z).GetHeading(t);
                rock.SetOwnBrain(new BlankBrain());
                if (!rock.AddToWorld())
                    return;
                v.Rocks.Add(rock);
                v.Raised++;
                long until = Now + RockLifeMs;
                rock.Follow(t, 70, 1500);
                new ECSGameTimer(rock, _ =>
                {
                    if (rock.ObjectState != GameObject.eObjectState.Active)
                        return 0;
                    if (Now >= until || !t.IsAlive || !l.IsAlive || t.ObjectState != GameObject.eObjectState.Active)
                    {
                        rock.Delete();
                        return 0;
                    }
                    if (rock.IsWithinRadius(t, 160))
                    {
                        rock.TurnTo(t);
                        foreach (GamePlayer p in rock.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                            p.Out.SendCombatAnimation(rock, t, 0, 0, 0, 0, 0x0A, t.HealthPercent);
                        Hurt(l, v, t, damage, eDamageType.Matter);
                    }
                    return RockMs;
                }, 700);
            }
        }

        // ------------------------------------------------------------------ let go

        /// <summary>Discharge: all that is left on the blade, at once, on everything about you.</summary>
        public static int Discharge(GameLiving l)
        {
            Blade v = _blades.GetOrCreateValue(l);
            if (v.Held.Count == 0)
                return 0;
            var held = v.Held;
            v.Held = new List<(Brand, int)>();
            List<GameLiving> foes = Foes(l, DischargeReach).Take(MostAround + 1).ToList();
            foreach ((Brand b, int blows) in held)
            {
                Fx(l, l, Book[(int) b - 1].Fx);
                foreach (GameLiving t in foes)
                    Give(l, v, t, b, DischargeShare * blows, false);
            }
            v.Struck += foes.Count;
            Tell(l, v);
            return foes.Count;
        }

        private static double Usual(GameLiving l, Blade v) => Math.Max(v.Blow, 4 + l.Level * 3);

        private static int Hurt(GameLiving l, Blade v, GameLiving foe, int damage, eDamageType type)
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
            v.Magic += damage;
            return damage;
        }

        // ------------------------------------------------------------------ a bot's play

        public static void BotThink(GameBot b)
        {
            if (b == null || !IsOn(b) || !b.IsAlive || !b.InCombat || b.IsStunned || b.IsMezzed || b.IsSilenced)
                return;
            Blade v = _blades.GetOrCreateValue(b);
            int spec = SpecOf(b), most = spec >= TwinAt ? 2 : 1;
            if (Now < v.NextBrand || v.Held.Count >= most)
                return;
            Brand pick = Wanted(b, v, spec);
            var page = Book[(int) pick - 1];
            int rank = page.At.Count(a => a <= spec) - 1;
            int cost = Math.Max(1, b.MaxMana * PowerPercent / 100);
            if (rank < 0 || b.Mana < cost)
                return;
            b.Mana -= cost;
            v.NextBrand = Now + 4000;                              // (its cast, and a breath)
            foreach (GamePlayer p in b.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                p.Out.SendSpellCastAnimation(b, page.Fx, 8);
            new ECSGameTimer(b, _ =>
            {
                if (b.IsAlive)
                    Lay(b, pick, BlowsOf(rank));
                return 0;
            }, 800);
        }

        private static Brand Wanted(GameBot b, Blade v, int spec)
        {
            var foe = b.TargetObject as GameLiving;
            var order = new List<Brand>();
            if (b.HealthPercent < 55)
                order.Add(Brand.Blood);
            if (foe is { IsCasting: true })
                order.Add(Brand.Gale);
            order.AddRange(new[] { Brand.Flame, Brand.Stone });
            return order.Where(x => Book[(int) x - 1].At[0] <= spec && v.Held.All(h => h.Magic != x)).DefaultIfEmpty(Brand.Stone).First();
        }

        private static void BotTurn(GameBot b, Blade v, GameLiving foe)
        {
            if (SpecOf(b) < DischargeAt || Now < v.NextDischarge || v.Held.Sum(h => h.Blows) < 3 || Foes(b, DischargeReach).Count() < 3)
                return;
            v.NextDischarge = Now + 20000;
            Discharge(b);
        }

        public const int PowerPercent = 5;

        // ------------------------------------------------------------------ told

        public static string Tally(GameLiving l) => l == null || !_blades.TryGetValue(l, out Blade v) ? "no brand"
            : $"{string.Join("+", v.Held.Select(h => $"{h.Magic} {h.Blows}"))}, laid {v.Laid}, steel {v.Own}, magic {v.Magic}, others struck {v.Struck}, healed {v.Healed}, rocks {v.Raised}, usual blow {v.Blow:0}";

        /// <summary>You: "#BRAND|magic|blows|magic|blows". Everyone near: "#BLADE|oid|magic|magic" - the blade's light.</summary>
        private static void Tell(GameLiving l, Blade v)
        {
            (Brand Magic, int Blows) a = v.Held.ElementAtOrDefault(0), b = v.Held.ElementAtOrDefault(1);
            if (l is GamePlayer me)
            {
                v.SentIn = me.CurrentRegionID;
                NewClient.Send(me, $"#BRAND|{(int) a.Magic}|{a.Blows}|{(int) b.Magic}|{b.Blows}");
            }
            string s = $"#BLADE|{l.ObjectID}|{(int) a.Magic}|{(int) b.Magic}";
            if (s == v.Sent)
                return;
            v.Sent = s;
            foreach (GamePlayer p in l.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                NewClient.Send(p, s);
        }

        /// <summary>Another region: its world is built anew, and told again.</summary>
        public static void Warm(GamePlayer p)
        {
            if (!IsOn(p) || !_blades.TryGetValue(p, out Blade v) || v.SentIn == p.CurrentRegionID)
                return;
            v.Sent = null;
            Tell(p, v);
        }

        public static IEnumerable<string> Wheel(GamePlayer p)
        {
            int spec = p.GetBaseSpecLevel(Spec);
            return Book.Where(b => spec >= b.At[0]).Select(b => b.Name);
        }

        /// <summary>The wheel tapped: Blood when you are hurt, else what the blade doesn't hold yet - Flame, then Stone.</summary>
        public static int Fitting(GamePlayer p)
        {
            int spec = p.GetBaseSpecLevel(Spec);
            Blade v = _blades.GetOrCreateValue(p);
            var order = new List<Brand>();
            if (p.HealthPercent < 50)
                order.Add(Brand.Blood);
            order.AddRange(new[] { Brand.Flame, Brand.Stone, Brand.Frost });
            Brand b = order.Where(x => Book[(int) x - 1].At[0] <= spec && v.Held.All(h => h.Magic != x)).DefaultIfEmpty(Brand.Stone).First();
            return IdOf(b, Math.Max(0, Book[(int) b - 1].At.Count(a => a <= spec) - 1));
        }

        private static void Fx(GameLiving from, GameLiving to, ushort fx)
        {
            foreach (GamePlayer v in to.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                v.Out.SendSpellEffectAnimation(from, to, fx, 0, false, 1);
        }
    }

    [SkillHandler(Brands.WheelKey)]
    public class BrandWheelAbilityHandler : IAbilityActionHandler
    {
        public void Execute(Ability ab, GamePlayer player)
        {
            if (player != null && player.IsAlive && SkillBase.GetSpellByID(Brands.Fitting(player)) is Spell sp)
                player.CastSpell(sp, SkillBase.GetSpellLine(Brands.Spec));
        }
    }
}
