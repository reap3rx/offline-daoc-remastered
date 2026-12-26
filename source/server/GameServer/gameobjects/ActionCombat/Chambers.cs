using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using DOL.Database;
using DOL.GS.PacketHandler;
using DOL.GS.Spells;

namespace DOL.GS
{
    /// <summary>What a Warlock foretells of its foe.</summary>
    public enum Omen { None = 0, Strikes = 1, Casts = 2, Flees = 3 }

    /// <summary>What a chamber holds.</summary>
    public enum Hex { Bite = 0, Worms = 1, Breath = 2, Debt = 3, Fetter = 4, Dread = 5 }

    /// <summary>
    /// The Warlock (class 59, reimagined with Ryan 24 Dec 2026). The word is said to come from the Norse vardlokkur, the ward-songs
    /// a seeress had sung to call the spirits to her and hold them. Eirik the Red's saga tells of one such singing in Greenland.
    /// This Warlock keeps what it calls: up to three spirits, each in its chamber with a hex on its tongue and an omen it waits for -
    /// it strikes, it casts, it flees. Loosed at any time a chamber is a fair spell. Loosed as its omen comes true it is a
    /// terrible one. The skill is to know the foe: what will it do next?
    ///   Load      a hex spell (two seconds); the omen last named goes in with it. In or out of a fight; a chamber keeps.
    ///   Loose     at once, whatever strikes you: the chamber whose omen is true just then, else the oldest. A breath between two.
    ///   The Calling of the Dead   every chamber at once, each as if its omen had come true.
    /// </summary>
    public static class Chambers
    {
        public const string Cursing = "Cursing", Hexing = "Hexing", Witchcraft = "Witchcraft", Songs = "Ward-Songs", CursingLine = "Hel's Curses";
        public const string OmenWheel = "Omen Wheel";
        public const int FirstId = 98000, PerHex = 20, BotTwin = 200, Loosed = 400, True = 600;
        public const int LooseId = 98130, OmenId = 98130, CallingId = 98135, WardId = 98140;      // (OmenId + omen: 98131 .. 98133)
        public const int Range = 1500, GapMs = 1400, StruckGraceMs = 450, CastGraceMs = 350, CallingGapMs = 380, FlySpeed = 1900;

        public static readonly (string Name, string Line, int[] At, ushort Icon, string About)[] Hexes =
        {
            ("Hel's Bite", Cursing, new[] { 1, 6, 11, 17, 24, 32, 41, 49 }, 4311, "Grave-cold in the bones: cold damage."),
            ("Gnawing Worms", CursingLine, new[] { 4, 14, 25, 37, 48 }, 5061, "What waits for the dead gnaws the living: body damage every 3 seconds for 15 seconds. When its omen comes true they are in a hurry: half as much again, all at once, on top."),
            ("Nidhogg's Breath", CursingLine, new[] { 9, 20, 31, 43 }, 1711, "The dragon under the roots breathes out: matter damage to your foe and all about it."),
            ("Blood Debt", Hexing, new[] { 3, 12, 22, 33, 44 }, 653, "What it owes is taken: body damage, and half of it heals you. When its omen comes true, all of it does."),
            ("Gleipnir's Thread", Hexing, new[] { 7, 19, 35 }, 2061, "The thread that holds the wolf: cold damage, and it is slowed for 8 seconds. When its omen comes true it is held fast."),
            ("Dread", Hexing, new[] { 15, 28, 46 }, 3401, "It sees its own death: spirit damage, and it swings slower for 8 seconds. When its omen comes true it can't move or act for 3 seconds."),
        };
        public static readonly (Omen What, string Name, int At, ushort Icon, string About)[] Omens =
        {
            (Omen.Flees, "Omen: It Flees", 2, 2921, "The next hex you chamber waits for a foe on the move: coming at you from afar, or running."),
            (Omen.Strikes, "Omen: It Strikes", 3, 2132, "The next hex you chamber waits for a foe winding up its blow, or landing it."),
            (Omen.Casts, "Omen: It Casts", 5, 3451, "The next hex you chamber waits for a foe casting a spell."),
        };

        private static double Of(int spec) => Math.Clamp(spec, 1, 50) / 50.0;
        public static int ChambersFor(int level) => level >= 22 ? 3 : level >= 10 ? 2 : 1;
        /// <summary>How much harder a hex is whose omen came true.</summary>
        public static double TrueFactor(int witchcraft) => 1.5 + 0.7 * Of(witchcraft);

        /// <summary>A plain hex's damage at a rank's level (a caster's spell of the same cast, less a fifth: the omens make it up).</summary>
        public static double DamageAt(Hex x, int level)
        {
            double nuke = 3 + level * 2.45;
            return Math.Round(x switch { Hex.Bite => nuke, Hex.Breath => nuke * 0.62, Hex.Worms => nuke * 0.3, Hex.Debt => nuke * 0.8, Hex.Fetter => nuke * 0.5, _ => nuke * 0.55 }, 1);
        }

        private sealed record Held(Hex What, int Rank, Omen Omen, long At);

        private sealed class Lock
        {
            public readonly List<Held> In = new();
            public Omen Next = Omen.Strikes;
            public long LooseAt;
            public bool Watching;
            public string Sent, Seen;
            public ushort SentIn;
            public GameLiving Watched;
            public long CastEnd;
            public int Loosed, TrueOnes, Dealt, Loaded;           // (/veil hex)
            public long BotLoadAt, BotCallAt, BotFullAt;
        }

        private static readonly ConditionalWeakTable<GameLiving, Lock> _locks = new();
        private static long Now => GameLoop.GameLoopTime;
        public static bool IsOn(GameLiving l) => l is GamePlayer or GameBot && HibernianKits.ClassOf(l) == (int) eCharacterClass.Warlock;
        private static int SpecOf(GameLiving l, string spec) => Math.Max(1, l?.GetModifiedSpecLevel(spec) ?? 1);

        public static int IdOf(Hex x, int rank) => FirstId + (int) x * PerHex + rank;
        public static (Hex What, int Rank) Read(int id)
        {
            int n = (id - FirstId) % BotTwin;
            return ((Hex) (n / PerHex), n % PerHex);
        }

        // ------------------------------------------------------------------ is it true?

        /// <summary>Whether what was foretold is happening to it now (or was, a breath ago).</summary>
        public static bool IsTrue(Omen o, GameLiving foe)
        {
            if (foe == null || !foe.IsAlive)
                return false;
            switch (o)
            {
                case Omen.Strikes:
                    return foe is GameNPC n and not GameBot ? MonsterMoves.StrikingNow(n, StruckGraceMs) || n.attackComponent.AttackState && Now - n.LastAttackTick < StruckGraceMs
                        : foe.attackComponent.AttackState && foe.TargetObject is GameLiving t && foe.IsWithinRadius(t, 220);
                case Omen.Casts:
                    if (foe.IsCasting)
                    {
                        _cast.GetOrCreateValue(foe).At = Now;
                        return true;
                    }
                    return _cast.TryGetValue(foe, out Stamp s) && Now - s.At < CastGraceMs;
                case Omen.Flees:
                    return foe.IsMoving && !foe.IsCasting && (foe.TargetObject is not GameLiving after || !foe.IsWithinRadius(after, 260));
            }
            return false;
        }

        private sealed class Stamp { public long At; }
        private static readonly ConditionalWeakTable<GameLiving, Stamp> _cast = new();

        // ------------------------------------------------------------------ in

        public static string CannotLoad(GameLiving l)
        {
            Lock k = _locks.GetOrCreateValue(l);
            lock (k.In)
                return k.In.Count >= ChambersFor(l.Level) ? "Your chambers are full: loose one first." : null;
        }

        public static void Load(GameLiving l, Hex x, int rank)
        {
            Lock k = _locks.GetOrCreateValue(l);
            Omen o = l is GameBot b ? Foretell(b) : k.Next;
            lock (k.In)
            {
                if (k.In.Count >= ChambersFor(l.Level))
                    return;
                k.In.Add(new Held(x, rank, o, Now));
            }
            k.Loaded++;
            Near(l, $"#HEX|load|{l.ObjectID}|{(int) x}|{(int) o}");
            Tell(l, k);
            Watch(l, k);
        }

        public static void Name(GameLiving l, Omen o)
        {
            Lock k = _locks.GetOrCreateValue(l);
            k.Next = o;
            Near(l, $"#HEX|omen|{l.ObjectID}|{(int) o}");
            Tell(l, k);
        }

        // ------------------------------------------------------------------ out

        public static GameLiving Foe(GameLiving l) =>
            l.TargetObject is GameLiving f && f != l && f.IsAlive && f.CurrentRegionID == l.CurrentRegionID && l.IsWithinRadius(f, Range + 100) && GameServer.ServerRules.IsAllowedToAttack(l, f, true) ? f : null;

        public static string CannotLoose(GameLiving l, bool all)
        {
            Lock k = _locks.GetOrCreateValue(l);
            lock (k.In)
                if (k.In.Count == 0)
                    return "Your chambers are empty.";
            return Foe(l) == null ? "Loose it at whom? Your foe is too far off, or there is none." : !all && Now < k.LooseAt ? "A breath, first." : null;
        }

        public static void Loose(GameLiving l)
        {
            Lock k = _locks.GetOrCreateValue(l);
            GameLiving foe = Foe(l);
            if (foe == null)
                return;
            Held h;
            bool told;
            lock (k.In)
            {
                if (k.In.Count == 0)
                    return;
                h = k.In.FirstOrDefault(x => IsTrue(x.Omen, foe));
                told = h != null;
                h ??= k.In[0];
                k.In.Remove(h);
            }
            k.LooseAt = Now + GapMs;
            Send(l, k, h, foe, told);
            Tell(l, k);
        }

        /// <summary>The Calling of the Dead: all of them, and each foretold right.</summary>
        public static void Calling(GameLiving l)
        {
            Lock k = _locks.GetOrCreateValue(l);
            GameLiving foe = Foe(l);
            if (foe == null)
                return;
            List<Held> all;
            lock (k.In)
            {
                all = k.In.ToList();
                k.In.Clear();
            }
            Near(l, $"#HEX|calling|{l.ObjectID}|{foe.ObjectID}|{all.Count}");
            Tell(l, k);
            int i = 0;
            new ECSGameTimer(l, _ =>
            {
                if (i >= all.Count || !l.IsAlive || !foe.IsAlive)
                    return 0;
                Send(l, k, all[i++], foe, true);
                return CallingGapMs;
            }, 500);
        }

        private static void Send(GameLiving l, Lock k, Held h, GameLiving foe, bool told)
        {
            k.Loosed++;
            if (told)
                k.TrueOnes++;
            int ms = Math.Clamp(l.GetDistanceTo(foe) * 1000 / FlySpeed, 120, 900);
            Near(l, $"#HEX|loose|{l.ObjectID}|{foe.ObjectID}|{(int) h.What}|{h.Rank}|{(told ? 1 : 0)}|{(int) h.Omen}|{ms}");
            new ECSGameTimer(l, _ =>
            {
                if (!l.IsAlive || !foe.IsAlive || foe.CurrentRegionID != l.CurrentRegionID)
                    return 0;
                int was = foe.Health;
                Strike(l, h.What, h.Rank, foe, told);
                k.Dealt += Math.Max(0, was - foe.Health);
                return 0;
            }, ms);
        }

        private static readonly Dictionary<int, Spell> _spells = new();

        /// <summary>The hex itself, as the spell it is when it is loosed (made once for each strength).</summary>
        private static Spell Made(Hex x, int rank, bool told, int witchcraft, int part)
        {
            int strength = told ? witchcraft : 0;
            int key = (((int) x * 10 + rank) * 60 + strength) * 4 + part;
            lock (_spells)
            {
                if (_spells.TryGetValue(key, out Spell s))
                    return s;
                int level = Hexes[(int) x].At[rank];
                double damage = DamageAt(x, level) * (told ? TrueFactor(witchcraft) : 1);
                var d = new DbSpell
                {
                    SpellID = IdOf(x, rank) + (told ? True : Loosed) + (part > 0 ? 1000 * part : 0), Name = Hexes[(int) x].Name, Target = "Enemy", Range = Range + 400, Icon = Hexes[(int) x].Icon,
                    ClientEffect = 0, Damage = damage, SpellGroup = FirstId + 900 + (int) x * 4 + part, Message1 = "", Message2 = "", Description = "",
                };
                switch (x, part)
                {
                    case (Hex.Bite, _): d.Type = "DirectDamage"; d.DamageType = (int) eDamageType.Cold; break;
                    case (Hex.Worms, 0): d.Type = "DamageOverTime"; d.DamageType = (int) eDamageType.Body; d.Damage = DamageAt(x, level); d.Duration = 15; d.Frequency = 30; break;
                    case (Hex.Worms, _): d.Type = "DirectDamage"; d.DamageType = (int) eDamageType.Body; d.Damage = DamageAt(x, level) * 2.5 * TrueFactor(witchcraft) / 1.5; break;
                    case (Hex.Breath, _): d.Type = "DirectDamage"; d.DamageType = (int) eDamageType.Matter; d.Radius = told ? 400 : 300; break;
                    case (Hex.Debt, _): d.Type = "Lifedrain"; d.DamageType = (int) eDamageType.Body; d.LifeDrainReturn = told ? 100 : 50; d.Value = -d.LifeDrainReturn; break;
                    case (Hex.Fetter, 0): d.Type = "DirectDamage"; d.DamageType = (int) eDamageType.Cold; break;
                    case (Hex.Fetter, _): d.Type = "SpeedDecrease"; d.Damage = 0; d.Value = told ? 99 : 50; d.Duration = 8; break;
                    case (Hex.Dread, 0): d.Type = "DirectDamage"; d.DamageType = (int) eDamageType.Spirit; break;
                    default: d.Type = told ? "Stun" : "CombatSpeedDebuff"; d.Damage = 0; d.Value = told ? 0 : 20; d.Duration = told ? 3 : 8; break;
                }
                return _spells[key] = new Spell(d, level);
            }
        }

        private static void Strike(GameLiving l, Hex x, int rank, GameLiving foe, bool told)
        {
            int w = SpecOf(l, Witchcraft);
            SpellLine line = SkillBase.GetSpellLine(Hexes[(int) x].Line);
            void Cast(int part)
            {
                Spell s = Made(x, rank, told, w, part);
                ScriptMgr.CreateSpellHandler(l, s, line)?.StartSpell(foe);
            }
            Cast(0);
            if (x is Hex.Fetter or Hex.Dread && foe.IsAlive || x == Hex.Worms && told && foe.IsAlive)
                if (!(x == Hex.Dread && told && foe is GameNPC n && MonsterTiers.Tier(n) >= MonsterTiers.Purple))    // (bosses don't freeze)
                    Cast(1);
        }

        // ------------------------------------------------------------------ watched

        /// <summary>While anything is chambered: which omens are true of your foe just now - your client lights those chambers.</summary>
        private static void Watch(GameLiving l, Lock k)
        {
            if (k.Watching || l is not GamePlayer)
                return;
            k.Watching = true;
            new ECSGameTimer(l, _ =>
            {
                int n;
                lock (k.In)
                    n = k.In.Count;
                if (n == 0 || l.ObjectState != GameObject.eObjectState.Active)
                {
                    k.Watching = false;
                    return 0;
                }
                Tell(l, k);
                return 80;
            }, 80);
        }

        private static void Tell(GameLiving l, Lock k)
        {
            if (l.ObjectState != GameObject.eObjectState.Active)
                return;
            List<Held> held;
            lock (k.In)
                held = k.In.ToList();
            string seen = $"#HEX|kept|{l.ObjectID}" + string.Concat(held.Select(h => $"|{(int) h.What}|{(int) h.Omen}"));
            bool moved = k.SentIn != l.CurrentRegionID;
            k.SentIn = l.CurrentRegionID;
            if (seen != k.Seen || moved)
            {
                k.Seen = seen;
                Near(l, seen);
            }
            if (l is not GamePlayer p)
                return;
            GameLiving foe = Foe(l);
            int mask = 0;
            for (int i = 0; i < held.Count; i++)
                if (IsTrue(held[i].Omen, foe))
                    mask |= 1 << i;
            string s = $"#CHAMBERS|{ChambersFor(l.Level)}|{(int) k.Next}|{mask}" + string.Concat(held.Select(h => $"|{(int) h.What}|{(int) h.Omen}"));
            if (s == k.Sent && !moved)
                return;
            k.Sent = s;
            NewClient.Send(p, s);
        }

        public static void Rest(GameLiving l)
        {
            if (!_locks.TryGetValue(l, out Lock k))
                return;
            lock (k.In)
                k.In.Clear();
            Tell(l, k);
        }

        public static void Warm(GamePlayer p)
        {
            if (!IsOn(p))
                return;
            Lock k = _locks.GetOrCreateValue(p);
            if (k.SentIn != p.CurrentRegionID)
            {
                Tell(p, k);
                k.Watching = false;                        // (the old region's timer stopped with it)
                Watch(p, k);
            }
        }

        public static IEnumerable<string> Wheel(GamePlayer p) => Omens.Where(o => p.Level >= o.At).OrderBy(o => o.What).Select(o => o.Name);

        /// <summary>The Omen Wheel tapped: what your foe is likeliest to do.</summary>
        public static int Fitting(GamePlayer p)
        {
            Omen o = Likely(p, Foe(p));
            if (p.Level < Omens.First(x => x.What == o).At)
                o = Omen.Flees;
            return OmenId + (int) o;
        }

        private static Omen Likely(GameLiving l, GameLiving foe) => foe == null || !foe.InCombat && !l.InCombat ? Omen.Flees
            : foe.IsCasting || foe is GameNPC { CanCastHarmfulSpells: true } ? Omen.Casts
            : foe.IsMoving && !foe.IsWithinRadius(l, 500) ? Omen.Flees : Omen.Strikes;

        // ------------------------------------------------------------------ a bot's play

        /// <summary>GameBot.SortSpells: a bot's brain casts at its foe, and chambers are loaded at no one - so it learns each hex a second
        /// time as a spell at its target, from as far as it is loosed.</summary>
        public static void BotBook(GameBot b)
        {
            if (b?.Spells == null || !IsOn(b))
                return;
            foreach (Spell s in b.Spells.Where(s => s != null && s.SpellType == eSpellType.HexChamber && s.Target == eSpellTarget.SELF).ToList())
                if (SkillBase.GetSpellByID(s.ID + BotTwin) is Spell twin && !b.Spells.Contains(twin))
                    b.Spells.Add(twin);
        }

        private static Omen Foretell(GameBot b)
        {
            Omen o = Likely(b, b.TargetObject as GameLiving);
            return o == Omen.Flees && b.InCombat ? Omen.Strikes : o;
        }

        public static void BotThink(GameBot b)
        {
            if (b == null || !IsOn(b) || !b.IsAlive || b.IsStunned || b.IsMezzed)
                return;
            Lock k = _locks.GetOrCreateValue(b);
            int n, most = ChambersFor(b.Level);
            List<Held> held;
            lock (k.In)
            {
                n = k.In.Count;
                held = k.In.ToList();
            }
            // (it may be the first it does in a fight others began)
            if (!b.InCombat && Foe(b) is not { InCombat: true })
            {
                // between fights it fills them
                if (n < most && !b.IsCasting && !b.IsMoving && b.ManaPercent > 50 && Now >= k.BotLoadAt)
                {
                    k.BotLoadAt = Now + 2600;
                    Spell bite = b.Spells?.Where(s => s != null && s.SpellType == eSpellType.HexChamber && s.Target == eSpellTarget.SELF && Read(s.ID).What == Hex.Bite).OrderByDescending(s => s.Level).FirstOrDefault();
                    if (bite != null)
                        b.CastSpell(bite, SkillBase.GetSpellLine(Cursing));
                }
                return;
            }
            if (n == 0 || Foe(b) is not GameLiving foe)
                return;
            if (n >= most && most > 1 && SpecOf(b, Witchcraft) >= 25 && Now >= k.BotCallAt && foe.HealthPercent > 40)
            {
                k.BotCallAt = Now + 90000;
                Calling(b);
                return;
            }
            if (Now < k.LooseAt)
                return;
            bool told = held.Any(h => IsTrue(h.Omen, foe));
            if (told && Util.Chance(65) || n >= most && Now - held[^1].At > 1500 || foe.HealthPercent < 20)
                Loose(b);
        }

        // ------------------------------------------------------------------ told

        public static string Tally(GameLiving l) => l == null || !_locks.TryGetValue(l, out Lock k) ? "no chambers"
            : $"chambered {k.In.Count} of {ChambersFor(l.Level)}, next omen {k.Next}, loaded {k.Loaded}, loosed {k.Loosed}, foretold right {k.TrueOnes}, dealt {k.Dealt}, power {l.ManaPercent}%";

        public static void TestTrue(GameLiving l)          // (/veil calling: a hex foretold right, whatever the foe does)
        {
            Lock k = _locks.GetOrCreateValue(l);
            Held h;
            lock (k.In)
            {
                h = k.In.FirstOrDefault();
                if (h != null)
                    k.In.Remove(h);
            }
            if (h != null && Foe(l) is GameLiving foe)
                Send(l, k, h, foe, true);
            Tell(l, k);
        }

        private static void Near(GameLiving at, string s)
        {
            foreach (GamePlayer p in at.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                NewClient.Send(p, s);
        }
    }

    [SkillHandler(Chambers.OmenWheel)]
    public class OmenWheelAbilityHandler : IAbilityActionHandler
    {
        public void Execute(Ability ab, GamePlayer player)
        {
            if (player != null && player.IsAlive && SkillBase.GetSpellByID(Chambers.Fitting(player)) is Spell sp)
                player.CastSpell(sp, SkillBase.GetSpellLine(Chambers.Songs));
        }
    }
}
