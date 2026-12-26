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
    /// The Caliburn (Ryan's battlemage, his idea, 2026-12-24; its blade made over by him on Christmas Day): a two-handed sword
    /// with the magic of Albion cast through it. A brand is instant, on its own five seconds, and fills a slot of the blade with
    /// two blows of its magic. One slot at first, another at Spellbrand 15, 30 and 45. Every blow that lands spends one from the
    /// slot whose turn it is and the turn passes on, so stone and flame laid together go stone, flame, stone, flame. A new
    /// brand goes to an empty slot, else to one with a single blow left, else to the one next up. A style from the side gives
    /// the magic to everything in a cone before you, a chain or an answer to a parry to everything about you. Steel alone, the
    /// blade is weaker than a Paladin's or an Armsman's: the magic makes it up, and then some against many.
    ///   Stone   a rock elemental rises on each foe struck and beats on it     (a Theurgist's)
    ///   Flame   it burns                                                      (a Wizard's fire)
    ///   Frost   slowed; struck again while chilled, rooted                    (ice)
    ///   Gale    thrown back, its spell broken                                 (air)
    ///   Blood   its life comes to you                                         (a Sorcerer's body magic)
    ///   Dreams  staggered, then dazed                                         (mind magic)
    /// Merlin's Mantle, twenty minutes: a little armor, and whatever magic is next up on the blade wards you too (Warded).
    /// Discharge lets go of all that is left.
    /// </summary>
    public static class Brands
    {
        public const string Spec = "Spellbrand", WheelKey = "Brand Wheel";
        public const int Blows = 2, MostSlots = 4, RecastS = 5, GapMs = 800;
        public const int MostAround = 5, MostRocks = 4, MostRocksOnOne = 2;
        public const int ConeReach = 350, ConeArc = 130, AroundReach = 275, DischargeReach = 325;
        public const double DrainShare = 0.14, DrainBack = 0.8, DischargeShare = 0.16, DischargeMost = 0.8;
        public const int BurnTicks = 4, BurnMs = 1500, RockLifeMs = 8000, RockMs = 1700, RockRiseMs = 520;
        public const int ChillMs = 6000, RootAgainMs = 12000, ThrowAgainMs = 5000, StaggerAgainMs = 15000;
        public const int FirstId = 97920, DischargeId = 97950, DischargeAt = 10, MantleId = 97957;
        public static readonly int[] MantleAt = { 5, 16, 28, 40 }, MantleArmor = { 8, 16, 26, 36 };

        // a rank: harder, and its effects bigger (never more blows)
        public static double HitShare(int rank) => 0.27 + 0.03 * rank;
        public static double AreaShare(int rank) => 0.33 + 0.04 * rank;
        public static double BurnShare(int rank) => 0.52 + 0.06 * rank;
        public static double RockShare(int rank) => 0.14 + 0.014 * rank;

        public static int SlotsFor(int spec) => spec >= 45 ? 4 : spec >= 30 ? 3 : spec >= 15 ? 2 : 1;

        /// <summary>Each magic's ranks: the Spellbrand level each comes at.</summary>
        public static readonly (Brand Magic, string Name, int[] At, ushort Icon, eDamageType Type)[] Book =
        {
            (Brand.Stone, "Brand of Stone", new[] { 1, 13, 25, 37 }, 18, eDamageType.Matter),
            (Brand.Flame, "Brand of Flame", new[] { 3, 15, 27, 39 }, 310, eDamageType.Heat),
            (Brand.Frost, "Brand of Frost", new[] { 6, 17, 29, 41 }, 161, eDamageType.Cold),
            (Brand.Gale, "Brand of the Gale", new[] { 9, 19, 31, 43 }, 407, eDamageType.Energy),
            (Brand.Blood, "Brand of Blood", new[] { 11, 21, 33, 45 }, 662, eDamageType.Body),
            (Brand.Dreams, "Brand of Dreams", new[] { 14, 23, 35, 47 }, 908, eDamageType.Spirit),
        };

        public static int IdOf(Brand b, int rank) => FirstId + ((int) b - 1) * 4 + rank;

        // ------------------------------------------------------------------ the slots

        public struct Slot
        {
            public Brand Magic;
            public int Rank, Left;
            public Slot(Brand magic, int rank, int left) { Magic = magic; Rank = rank; Left = left; }
        }

        /// <summary>The slot whose turn it is: the first that holds anything from here on, round and round. -1: a bare blade.</summary>
        public static int Up(IReadOnlyList<Slot> s, int from)
        {
            for (int i = 0; i < s.Count; i++)
                if (s[(from + i) % s.Count].Left > 0)
                    return (from + i) % s.Count;
            return -1;
        }

        /// <summary>Where a new brand goes: an empty slot, else one with a single blow left (the soonest up), else the next up.</summary>
        public static int Place(IReadOnlyList<Slot> s, int from)
        {
            int up = Up(s, from);
            if (up < 0)
                return 0;
            for (int want = 0; want < 2; want++)
                for (int i = 0; i < s.Count; i++)
                    if (s[(up + i) % s.Count].Left == want)
                        return (up + i) % s.Count;
            return up;
        }

        private sealed class Blade
        {
            public Slot[] Slots = new Slot[1];
            public int Next;
            public double Blow;
            public readonly List<GameNPC> Rocks = new();
            public string Sent;
            public ushort SentIn;
            public long NextLay, StoneAgain, FlameAgain, BloodAgain;
            public int Pool;                                      // (what stone still takes for you)
            public long NextDischarge, NextMantle;                // (a bot's waits)
            public readonly long[] Again = new long[7];
            public int Turn, Laid, Own, Magic, Struck, Healed, Raised, Warded;   // (/veil brand)
        }

        private sealed class Marks { public long ChilledUntil, NextRoot, NextThrow, NextStagger, BurnUntil, NextWard; public int Burn; }

        private static readonly ConditionalWeakTable<GameLiving, Blade> _blades = new();
        private static readonly ConditionalWeakTable<GameLiving, Marks> _marks = new();
        private static long Now => GameLoop.GameLoopTime;

        public static bool IsOn(GameLiving l) => l is GamePlayer or GameBot && HibernianKits.ClassOf(l) == (int) eCharacterClass.Caliburn;
        private static int SpecOf(GameLiving l) => Math.Max(1, l?.GetModifiedSpecLevel(Spec) ?? 1);
        public static bool IsBrand(Spell s) => s?.SpellType == eSpellType.SpellBrand;
        public static (Brand Magic, int Rank) Read(Spell s) => ((Brand) ((int) s.Value / 10), (int) s.Value % 10);
        public static bool Holds(GameLiving l) => l != null && _blades.TryGetValue(l, out Blade b) && Up(b.Slots, b.Next) >= 0;

        private static Slot[] SlotsOf(GameLiving l, Blade v)
        {
            int n = SlotsFor(l is GamePlayer p ? p.GetBaseSpecLevel(Spec) : SpecOf(l));
            if (v.Slots.Length != n)
            {
                Slot[] was = v.Slots;
                v.Slots = new Slot[n];
                Array.Copy(was, v.Slots, Math.Min(n, was.Length));
                v.Next = v.Next < n ? v.Next : 0;
            }
            return v.Slots;
        }

        // ------------------------------------------------------------------ laid on the blade

        /// <summary>Too soon after the last one (they are instant: a breath between two).</summary>
        public static bool TooSoon(GameLiving l) => _blades.TryGetValue(l, out Blade v) && Now < v.NextLay;

        public static void Lay(GameLiving l, Brand b, int rank)
        {
            Blade v = _blades.GetOrCreateValue(l);
            Slot[] s = SlotsOf(l, v);
            bool bare = Up(s, v.Next) < 0;
            int at = Place(s, v.Next);
            s[at] = new Slot(b, rank, Blows);
            if (bare)
                v.Next = at;
            v.NextLay = Now + GapMs;
            v.Laid++;
            Near(l, $"#LAY|{l.ObjectID}|{(int) b}|{rank}");
            Tell(l, v);
        }

        /// <summary>Its bearer is a ghost: a bare blade.</summary>
        public static void Rest(GameLiving l)
        {
            if (IsOn(l))
                Bare(l);
        }

        /// <summary>(/veil bare: tests)</summary>
        public static void Bare(GameLiving l)
        {
            Blade v = _blades.GetOrCreateValue(l);
            v.Slots = new Slot[v.Slots.Length];
            v.Next = 0;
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
            Slot[] s = SlotsOf(l, v);
            int up = Up(s, v.Next);
            if (up >= 0)
            {
                Slot now = s[up];
                List<GameLiving> also = Reached(l, ad);
                s[up].Left--;
                v.Next = (up + 1) % s.Length;
                Give(l, v, ad.Target, now.Magic, now.Rank, HitShare(now.Rank), true);
                foreach (GameLiving t in also)
                    Give(l, v, t, now.Magic, now.Rank, AreaShare(now.Rank), false);
                v.Struck += also.Count;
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

        /// <summary>"#BRANDHIT|struck|magic|size 2 its mark, 1 one of a crowd, 0 a ward's|rank|by": the spell's own hit on it.</summary>
        private static void ShowHit(GameLiving l, GameLiving t, Brand b, int rank, int size) =>
            Near(t, $"#BRANDHIT|{t.ObjectID}|{(int) b}|{size}|{rank}|{l.ObjectID}");

        private static void Give(GameLiving l, Blade v, GameLiving t, Brand b, int rank, double share, bool first)
        {
            var page = Book[(int) b - 1];
            double blow = Usual(l, v);
            Marks m = _marks.GetOrCreateValue(t);
            ShowHit(l, t, b, rank, first ? 2 : 1);
            int dealt = Hurt(l, v, t, (int) (blow * (share + (b == Brand.Blood ? DrainShare : 0))), page.Type);
            if (!t.IsAlive)
                return;
            switch (b)
            {
                case Brand.Stone:
                    Raise(l, v, t, (int) (blow * RockShare(rank)));
                    break;
                case Brand.Flame:
                    Burn(l, v, t, m, (int) (blow * BurnShare(rank) / BurnTicks));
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

        // ------------------------------------------------------------------ the mantle: the magic next up guards you

        public const int WardReach = 400, WardAgainMs = 5000, StoneAgainMs = 15000;
        public static double StonePool(int rank) => 0.06 + 0.012 * rank;
        public static int GaleChance(int rank) => 12 + 2 * rank;

        /// <summary>The mantle's rank, 0 .. 3; -1 without it.</summary>
        private static int MantleOn(GameLiving l) =>
            EffectListService.GetEffectOnTarget(l, eEffect.BrandMantle) is ECSGameSpellEffect e ? Math.Clamp(e.SpellHandler.Spell.ID - MantleId, 0, 3) : -1;

        /// <summary>GameLiving.TakeDamage: how much of a blow on a Caliburn lands, by what its blade holds next. Stone takes half
        /// of each blow until it is spent (it comes back in its own time, not each time stone comes round); a gale may turn
        /// a blow aside; flame, frost, blood and dreams answer it.</summary>
        public static double Warded(GameLiving l, GameObject source, int whole)
        {
            if (whole <= 0 || source is not GameLiving by || by == l || !_blades.TryGetValue(l, out Blade v) || !IsOn(l))
                return 1;
            int up = Up(v.Slots, v.Next);
            if (up < 0 || !l.IsWithinRadius(by, WardReach))
                return 1;
            int rank = MantleOn(l);
            if (rank < 0)
                return 1;
            Brand b = v.Slots[up].Magic;
            Marks m = _marks.GetOrCreateValue(by);
            switch (b)
            {
                case Brand.Stone:
                    if (Now >= v.StoneAgain)
                    {
                        v.StoneAgain = Now + StoneAgainMs;
                        v.Pool = (int) (l.MaxHealth * StonePool(rank));
                    }
                    int took = Math.Min(v.Pool, whole / 2);
                    if (took <= 0)
                        return 1;
                    v.Pool -= took;
                    v.Warded += took;
                    Near(l, $"#WARD|{l.ObjectID}|{(int) b}");
                    return 1 - took / (double) whole;
                case Brand.Gale:
                    if (!Util.Chance(GaleChance(rank)))
                        return 1;
                    v.Warded += whole;
                    Near(l, $"#WARD|{l.ObjectID}|{(int) b}");
                    (l as GamePlayer)?.Out.SendMessage("The gale about you turns the blow aside!", eChatType.CT_Spell, eChatLoc.CL_SystemWindow);
                    return 0;
                case Brand.Flame when Now >= v.FlameAgain:
                    v.FlameAgain = Now + 500;
                    Soon(l, by, () =>
                    {
                        ShowHit(l, by, b, rank, 0);
                        v.Warded += Hurt(l, v, by, (int) (3 + l.Level * (0.55 + 0.1 * rank)), eDamageType.Heat);
                    });
                    break;
                case Brand.Blood when Now >= v.BloodAgain:
                    v.BloodAgain = Now + 1500;
                    Soon(l, by, () =>
                    {
                        ShowHit(l, by, b, rank, 0);
                        v.Healed += l.ChangeHealth(l, eHealthChangeType.Spell, Math.Max(1, (int) (l.MaxHealth * (0.02 + 0.004 * rank))));
                    });
                    break;
                case Brand.Frost or Brand.Dreams when Now >= m.NextWard:
                    m.NextWard = Now + WardAgainMs * (b == Brand.Dreams ? 2 : 1);
                    Soon(l, by, () =>
                    {
                        ShowHit(l, by, b, rank, 0);
                        Spells.ClassKitSpellHelp.Sub(l, b == Brand.Frost ? FrostSnare : 30829, by);
                        if (b == Brand.Frost)
                            m.ChilledUntil = Now + ChillMs;
                    });
                    break;
            }
            return 1;
        }

        /// <summary>Once the blow has landed (never in the middle of it).</summary>
        private static void Soon(GameLiving l, GameLiving by, Action what) => new ECSGameTimer(l, _ =>
        {
            if (l.IsAlive && by.IsAlive && by.ObjectState == GameObject.eObjectState.Active && GameServer.ServerRules.IsAllowedToAttack(l, by, true))
                what();
            return 0;
        }, 1);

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

        /// <summary>A spark struck off the foe, the ground split where it falls, and the rock climbs out ("#ROCK": the client's
        /// show; the rock itself a half second after).</summary>
        private static void Raise(GameLiving l, Blade v, GameLiving t, int damage)
        {
            lock (v.Rocks)
            {
                v.Rocks.RemoveAll(r => r.ObjectState != GameObject.eObjectState.Active);
                if (v.Rocks.Count >= MostRocks || v.Rocks.Count(r => r.TargetObject == t) >= MostRocksOnOne || l.CurrentRegion == null)
                    return;
            }
            int side = (v.Turn++ % 4) switch { 0 => 1000, 1 => 3096, 2 => 620, _ => 3476 };
            Point2D at = t.GetPointFromHeading((ushort) ((t.GetHeading(l) + side) % 4096), 85);
            int z = t.Z;
            ushort region = l.CurrentRegionID;
            Near(t, $"#ROCK|{t.ObjectID}|{at.X}|{at.Y}|{z}");
            new ECSGameTimer(l, _ =>
            {
                if (l.IsAlive && t.IsAlive && t.ObjectState == GameObject.eObjectState.Active && l.CurrentRegionID == region)
                    Stand(l, v, t, damage, at, z);
                return 0;
            }, RockRiseMs);
        }

        private static void Stand(GameLiving l, Blade v, GameLiving t, int damage, Point2D at, int z)
        {
            lock (v.Rocks)
            {
                if (v.Rocks.Count >= MostRocks)
                    return;
                var rock = new RockNpc
                {
                    Name = "rock elemental", GuildName = "", Model = 124, Size = 28, Level = l.Level, Realm = l.Realm, X = at.X, Y = at.Y, Z = z,
                    CurrentRegion = l.CurrentRegion, Flags = GameNPC.eFlags.DONTSHOWNAME | GameNPC.eFlags.CANTTARGET | GameNPC.eFlags.PEACE,
                    LoadedFromScript = true, RespawnInterval = -1, MaxSpeedBase = 250, TargetObject = t,
                };
                rock.Heading = new Point3D(at.X, at.Y, z).GetHeading(t);
                rock.SetOwnBrain(new BlankBrain());
                if (!rock.AddToWorld())
                    return;
                v.Rocks.Add(rock);
                v.Raised++;
                long until = Now + RockLifeMs;
                new ECSGameTimer(rock, _ =>
                {
                    rock.Follow(t, 70, 1500);                      // (on its feet first)
                    return 0;
                }, 600);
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
                }, 900);
            }
        }

        // ------------------------------------------------------------------ let go

        /// <summary>Discharge: all that is left on the blade, at once, on everything about you. A full blade is eight blows: they
        /// count for five.</summary>
        public static int Discharge(GameLiving l)
        {
            Blade v = _blades.GetOrCreateValue(l);
            List<Slot> held = v.Slots.Where(s => s.Left > 0).ToList();
            if (held.Count == 0)
                return 0;
            v.Slots = new Slot[v.Slots.Length];
            v.Next = 0;
            double k = Math.Min(1, DischargeMost / (DischargeShare * held.Sum(s => s.Left)));
            List<GameLiving> foes = Foes(l, DischargeReach).Take(MostAround + 1).ToList();
            Near(l, $"#DISCHARGE|{l.ObjectID}|" + string.Join("|", held.Select(s => (int) s.Magic)));
            // each magic once, however many slots held it
            foreach (var g in held.GroupBy(s => s.Magic))
                foreach (GameLiving t in foes)
                    Give(l, v, t, g.Key, g.Max(s => s.Rank), DischargeShare * g.Sum(s => s.Left) * k, false);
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

        public const int PowerPercent = 8, MantlePower = 10;

        public static void BotThink(GameBot b)
        {
            if (b == null || !IsOn(b) || !b.IsAlive || b.IsStunned || b.IsMezzed || b.IsSilenced)
                return;
            Blade v = _blades.GetOrCreateValue(b);
            int spec = SpecOf(b);
            if (Now >= v.NextMantle && spec >= MantleAt[0])
            {
                v.NextMantle = Now + 10000;
                int m = MantleAt.Count(a => a <= spec) - 1;
                if (MantleOn(b) < 0 && b.ManaPercent > 30)
                {
                    b.Mana -= b.MaxMana * MantlePower / 100;
                    Spells.ClassKitSpellHelp.Sub(b, MantleId + m, b);
                }
            }
            if (!b.InCombat || Now < v.NextLay)
                return;
            Slot[] s = SlotsOf(b, v);
            int cost = Math.Max(1, b.MaxMana * PowerPercent / 100);
            if (s.All(x => x.Left > 0) || b.Mana < cost)
                return;
            Brand pick = Wanted(b, v, spec);
            if (pick == Brand.None)
                return;
            b.Mana -= cost;
            v.Again[(int) pick] = Now + RecastS * 1000;
            Lay(b, pick, RankAt(pick, spec));
            v.NextLay = Now + 1500;                                // (no quicker than hands)
        }

        public static int RankAt(Brand b, int spec) => Book[(int) b - 1].At.Count(a => a <= spec) - 1;

        /// <summary>What it lays: blood when hurt, a gale on a caster, and else flame, stone, frost, dreams - whichever its blade
        /// holds least of and is ready.</summary>
        private static Brand Wanted(GameBot b, Blade v, int spec)
        {
            var foe = b.TargetObject as GameLiving;
            var order = new List<Brand>();
            if (b.HealthPercent < 55)
                order.Add(Brand.Blood);
            if (foe is { IsCasting: true })
                order.Add(Brand.Gale);
            order.AddRange(new[] { Brand.Flame, Brand.Stone, Brand.Frost, Brand.Dreams });
            return order.Where(x => RankAt(x, spec) >= 0 && Now >= v.Again[(int) x])
                .OrderBy(x => v.Slots.Count(s => s.Left > 0 && s.Magic == x)).DefaultIfEmpty(Brand.None).First();
        }

        private static void BotTurn(GameBot b, Blade v, GameLiving foe)
        {
            if (SpecOf(b) < DischargeAt || Now < v.NextDischarge || v.Slots.Sum(s => s.Left) < 3 || Foes(b, DischargeReach).Count() < 3)
                return;
            v.NextDischarge = Now + 30000;
            Discharge(b);
        }

        // ------------------------------------------------------------------ told

        public static string Tally(GameLiving l) => l == null || !_blades.TryGetValue(l, out Blade v) ? "no brand"
            : $"{string.Join("+", v.Slots.Select(s => s.Left > 0 ? $"{s.Magic} {s.Left}" : "-"))} next {Up(v.Slots, v.Next)}, laid {v.Laid}, steel {v.Own}, magic {v.Magic}, others struck {v.Struck}, healed {v.Healed}, rocks {v.Raised}, mantle {MantleOn(l)} warded {v.Warded}, power {l.ManaPercent}%, usual blow {v.Blow:0}";

        private static void Near(GameLiving at, string s)
        {
            foreach (GamePlayer p in at.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                NewClient.Send(p, s);
        }

        /// <summary>You: "#BRAND|next slot|mantle|magic|blows|magic|blows ..." for each slot. Everyone near: "#BLADE|oid|magic" -
        /// what is next up, the blade's look.</summary>
        private static void Tell(GameLiving l, Blade v)
        {
            Slot[] held = SlotsOf(l, v);
            int up = Up(held, v.Next);
            if (l is GamePlayer me)
            {
                v.SentIn = me.CurrentRegionID;
                NewClient.Send(me, $"#BRAND|{up}|{(MantleOn(l) >= 0 ? 1 : 0)}|" + string.Join("|", held.Select(s => $"{(int) s.Magic}|{s.Left}")));
            }
            string t = $"#BLADE|{l.ObjectID}|{(up < 0 ? 0 : (int) held[up].Magic)}";
            if (t == v.Sent)
                return;
            v.Sent = t;
            Near(l, t);
        }

        /// <summary>The mantle came or went.</summary>
        public static void Changed(GameLiving l)
        {
            if (l != null && IsOn(l))
                Tell(l, _blades.GetOrCreateValue(l));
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

        /// <summary>The wheel tapped: Blood when you are hurt, else what is ready and the blade holds least of.</summary>
        public static int Fitting(GamePlayer p)
        {
            int spec = p.GetBaseSpecLevel(Spec);
            Blade v = _blades.GetOrCreateValue(p);
            var order = new List<Brand>();
            if (p.HealthPercent < 50)
                order.Add(Brand.Blood);
            order.AddRange(new[] { Brand.Flame, Brand.Stone, Brand.Frost, Brand.Dreams, Brand.Gale });
            Brand b = order.Where(x => RankAt(x, spec) >= 0 && SkillBase.GetSpellByID(IdOf(x, RankAt(x, spec))) is Spell sp && p.GetSkillDisabledDuration(sp) <= 0)
                .OrderBy(x => v.Slots.Count(s => s.Left > 0 && s.Magic == x)).DefaultIfEmpty(Brand.Stone).First();
            return IdOf(b, Math.Max(0, RankAt(b, spec)));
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
