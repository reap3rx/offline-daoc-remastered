using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using DOL.AI.Brain;
using DOL.GS.PacketHandler;
using DOL.GS.Styles;

namespace DOL.GS
{
    /// <summary>What a Banneret decrees; one stands at a time.</summary>
    public enum Decree { None = 0, War = 1, Mercy = 2, Wall = 3 }

    /// <summary>Whom a Banneret calls.</summary>
    public enum CourtCall { None = 0, Archers = 1, Shields = 2, Chaplain = 3, Vanguard = 4 }

    /// <summary>
    /// The Banneret (class 64: Ryan's King, made over, 2026-12-25). In history a knight banneret led troops under a banner of his
    /// own. One sworn knight stays at his side and grows from Squire to Knight (SummonRoyalCommander). The rest of the court comes
    /// when it is called: a blast of the horn, an order shouted, the sword brought down on the spot (Ryan: "if the Banneret used
    /// some sort of warhorn or shouting or something to direct the attacks") -
    ///   Archers    four at his sides loose three flights on the spot
    ///   Shields    five shut a wall before him: whoever stands by it takes less from every blow
    ///   Chaplain   one steps in and prays over the whole group, three times
    ///   Vanguard   four charge through everything between him and the spot, and past it
    /// - and is gone again. His decrees give the full of themselves to whoever fights beside him, players, bots and pets, and only
    /// half to himself: alone he is an average fighter, at the head of a group he is worth more than his sword. A chain or an answer
    /// to a parry that lands brings every call nearer.
    /// </summary>
    public static class Banneret
    {
        public const string Court = "Fealty", Command = "Majesty";        // (the lines' keys, from when he was a King)
        public const string CourtLine = "Banneret Court", CommandLine = "Banneret Command";
        public const string CourtWheel = "Court Wheel", DecreeWheel = "Decree Wheel";
        public const int DecreeRange = 1800, PulseMs = 2000, OwnHalf = 50;
        public const int Archers = 4, Flights = 3, FlightMs = 750, FlightRadius = 260, MostStruck = 6;
        public const int Shields = 5, ShieldsMs = 7000, ShieldsReach = 400;
        public const int Prayers = 3, PrayerMs = 1500;
        public const int Vanguard = 4, ChargeSpeed = 620, ChargePast = 260, ChargeReach = 130, MostTrampled = 6;
        public const int ArriveMs = 650, SooneMs = 2000, FarSpot = 1500;
        public const int DecreeId = 64150, CallId = 64160, KnightId = 64170;

        public static readonly (Decree What, string Name, int At, ushort Icon)[] Decrees =
        {
            (Decree.War, "Decree of War", 1, 1849), (Decree.Mercy, "Decree of Mercy", 8, 3074), (Decree.Wall, "Decree of the Wall", 14, 3979),
        };

        public static readonly (CourtCall Who, string Name, int At, int RecastS, int Power, ushort Icon)[] Calls =
        {
            (CourtCall.Archers, "Archers, Loose!", 3, 18, 8, 7084), (CourtCall.Shields, "Shields, to Me!", 10, 40, 10, 7093),
            (CourtCall.Chaplain, "Call the Chaplain", 18, 60, 12, 7112), (CourtCall.Vanguard, "Vanguard, Charge!", 28, 45, 12, 7082),
        };

        /// <summary>The knight's ranks (NPC templates 64001 .. 64005) and the Fealty level each comes at.</summary>
        public static readonly (string Name, int At)[] Knight = { ("Squire", 5), ("Shieldbearer", 15), ("Sergeant-at-Arms", 25), ("Knight-Errant", 35), ("Knight", 45) };

        private static readonly Dictionary<CourtCall, string[]> Orders = new()
        {
            [CourtCall.Archers] = new[] { "Archers! Loose!", "Archers! Darken the sky!", "Bows up - loose!" },
            [CourtCall.Shields] = new[] { "Shields! To me!", "Shield wall! Hold!", "Lock shields!" },
            [CourtCall.Chaplain] = new[] { "Chaplain! We have wounded!", "Pray for us, brother!", "Chaplain! To the line!" },
            [CourtCall.Vanguard] = new[] { "Vanguard! Charge!", "Ride them down!", "Forward! For Camelot!" },
        };
        private static readonly Dictionary<Decree, string> Words = new()
        {
            [Decree.War] = "Give no ground! Strike!", [Decree.Mercy] = "No one falls today!", [Decree.Wall] = "Stand together!",
        };

        // ------------------------------------------------------------------ how much (0 .. 1 of the line at 50)

        private static double Of(int spec) => Math.Clamp(spec, 1, 50) / 50.0;
        public static double WarShare(int spec) => 0.05 + 0.08 * Of(spec);
        public static double WallShare(int spec) => 0.05 + 0.08 * Of(spec);
        public static double MercyShare(int spec) => 0.004 + 0.008 * Of(spec);           // (of all their health, every other second)
        public static double FlightShare(int spec) => 0.24 + 0.16 * Of(spec);           // (each flight, of his usual blow, on each struck)
        public static double ChargeShare(int spec) => 0.8 + 0.7 * Of(spec);
        public static double ShieldsShare(int spec) => 0.22 + 0.13 * Of(spec);
        public static double PrayerShare(int spec) => 0.06 + 0.05 * Of(spec);

        private sealed class Lord
        {
            public Decree Decree;
            public bool Pulsing;
            public double Blow;
            public int Beat;
            public bool Inside;
            public string Sent;
            public ushort SentIn;
            public readonly long[] Again = new long[5];            // (a bot's waits)
            public long NextKnight, NextDecree;
            public int Called, Steel, Shot, Trampled, Healed, Mercy, Kept;   // (/veil court)
        }

        private sealed class Under
        {
            public GameLiving Lord;
            public Decree Decree;
            public double Share;
            public long Until;
            public long WallUntil;
            public double WallShare;
            public GameLiving WallLord;
        }

        private static readonly ConditionalWeakTable<GameLiving, Lord> _lords = new();
        private static readonly ConditionalWeakTable<GameLiving, Under> _under = new();
        private static long Now => GameLoop.GameLoopTime;

        public static bool IsOn(GameLiving l) => l is GamePlayer or GameBot && HibernianKits.ClassOf(l) == (int) eCharacterClass.King;
        private static int SpecOf(GameLiving l, string line) => Math.Max(1, l?.GetModifiedSpecLevel(line) ?? 1);
        private static double Usual(GameLiving l, Lord o) => Math.Max(o.Blow, 4 + l.Level * 3);

        // ------------------------------------------------------------------ the decrees

        public static Decree Standing(GameLiving l) => l != null && _lords.TryGetValue(l, out Lord o) ? o.Decree : Decree.None;

        /// <summary>A decree given; the one that stands, given again, is lifted.</summary>
        public static void Give(GameLiving l, Decree d)
        {
            Lord o = _lords.GetOrCreateValue(l);
            bool lifted = o.Decree == d;
            o.Decree = lifted ? Decree.None : d;
            Near(l, $"#COURT|decree|{l.ObjectID}|{(int) o.Decree}");
            if (!lifted)
                Shout(l, Words[d]);
            Pulse(l, o);
            if (!o.Pulsing && o.Decree != Decree.None)
            {
                o.Pulsing = true;
                new ECSGameTimer(l, _ =>
                {
                    if (o.Decree == Decree.None || l.ObjectState != GameObject.eObjectState.Active || !IsOn(l))
                    {
                        o.Pulsing = false;
                        return 0;
                    }
                    Pulse(l, o);
                    return PulseMs;
                }, PulseMs);
            }
            Tell(l, o);
        }

        /// <summary>Whom he leads: his group, or he alone, and everyone's pets.</summary>
        private static IEnumerable<GameLiving> Led(GameLiving l, int range)
        {
            var all = new List<GameLiving>();
            if (l.Group != null)
                all.AddRange(l.Group.GetMembersInTheGroup());
            if (!all.Contains(l))
                all.Add(l);
            foreach (GameLiving m in all.ToList())
                if (m.ControlledBrain?.Body is GameNPC pet)
                    all.Add(pet);
            return all.Where(m => m is { IsAlive: true } && m.CurrentRegionID == l.CurrentRegionID && l.IsWithinRadius(m, range)).Distinct();
        }

        private static void Pulse(GameLiving l, Lord o)
        {
            if (!l.IsAlive || o.Decree == Decree.None)
                return;
            int spec = SpecOf(l, Command);
            o.Beat++;
            foreach (GameLiving m in Led(l, DecreeRange))
            {
                double half = m == l ? OwnHalf / 100.0 : 1;
                Under u = _under.GetOrCreateValue(m);
                double share = half * (o.Decree switch { Decree.War => WarShare(spec), Decree.Wall => WallShare(spec), _ => MercyShare(spec) });
                // two Bannerets in one group: the better decree of a kind, never both
                if (u.Lord != l && Now < u.Until && u.Decree == o.Decree && u.Share > share)
                    continue;
                u.Lord = l;
                u.Decree = o.Decree;
                u.Share = share;
                u.Until = Now + PulseMs * 2;
                if (o.Decree == Decree.Mercy && m.Health < m.MaxHealth)
                    o.Mercy += m.ChangeHealth(l, eHealthChangeType.Spell, Math.Max(1, (int) (m.MaxHealth * share)));
            }
        }

        /// <summary>GameLiving.TakeDamage: a blow given under the Decree of War, taken under the Decree of the Wall, or taken by the
        /// shields.</summary>
        public static double Factor(GameLiving victim, GameObject source, int whole)
        {
            if (whole <= 0)
                return 1;
            double f = 1;
            if (source is GameLiving s && s != victim && _under.TryGetValue(s, out Under a) && a.Decree == Decree.War && Now < a.Until)
                f *= 1 + a.Share;
            if (victim != null && _under.TryGetValue(victim, out Under b))
            {
                if (b.Decree == Decree.Wall && Now < b.Until)
                    f *= 1 - b.Share;
                if (Now < b.WallUntil && source != victim)
                {
                    f *= 1 - b.WallShare;
                    if (b.WallLord != null && _lords.TryGetValue(b.WallLord, out Lord o))
                        o.Kept += (int) (whole * b.WallShare);
                }
            }
            return f;
        }

        // ------------------------------------------------------------------ the calls

        /// <summary>Where the sword points: his target, or a way ahead of him.</summary>
        public static Point3D Spot(GameLiving l, out GameLiving foe)
        {
            foe = l.TargetObject as GameLiving;
            if (foe is not { IsAlive: true } || foe == l || foe.CurrentRegionID != l.CurrentRegionID || !l.IsWithinRadius(foe, FarSpot) || !GameServer.ServerRules.IsAllowedToAttack(l, foe, true))
                foe = null;
            if (foe != null)
                return new Point3D(foe.X, foe.Y, foe.Z);
            Point2D ahead = l.GetPointFromHeading(l.Heading, 600);
            return new Point3D(ahead.X, ahead.Y, l.Z);
        }

        public static string Refused(GameLiving l, CourtCall who)
        {
            Spot(l, out GameLiving foe);
            return who is CourtCall.Archers or CourtCall.Vanguard && foe == null ? "Point your sword at a foe: the court needs someone to strike." : null;
        }

        public static void Call(GameLiving l, CourtCall who)
        {
            Lord o = _lords.GetOrCreateValue(l);
            Point3D spot = Spot(l, out GameLiving foe);
            int spec = SpecOf(l, Court);
            o.Called++;
            string[] lines = Orders[who];
            Shout(l, lines[Util.Random(lines.Length - 1)]);
            Near(l, $"#COURT|call|{l.ObjectID}|{(int) who}|{spot.X}|{spot.Y}|{spot.Z}");
            ushort to = l.GetHeading(spot);
            var from = new Point3D(l.X, l.Y, l.Z);
            // (the horn, the sword up, the sword down: then they are seen. They are made at once, for the client to have their figures
            // ready by then - ServerWorld's _court)
            switch (who)
            {
                case CourtCall.Archers: Loose(l, o, foe, spot, from, to, spec); break;
                case CourtCall.Shields: Wall(l, o, from, to, spec); break;
                case CourtCall.Chaplain: Pray(l, o, from, to, spec); break;
                case CourtCall.Vanguard: Charge(l, o, spot, from, to, spec); break;
            }
        }

        /// <summary>One of the court: nothing can touch it, and it is gone when its part is played.</summary>
        public sealed class CourtNpc : GameNPC
        {
            public override void TakeDamage(GameObject source, eDamageType damageType, int damageAmount, int criticalAmount) { }
        }

        private static readonly ushort[] Men = { 32, 39, 61, 32 }, Women = { 35, 43, 65, 35 };   // (Briton, Highlander, Avalonian)

        private static CourtNpc Bring(GameLiving l, string kit, Point2D at, int z, ushort heading, int n, string name, long ms, eActiveWeaponSlot hold)
        {
            bool woman = (n + l.ObjectID) % 3 == 0;
            var c = new CourtNpc
            {
                Name = $"{name} {(woman ? "Enid" : "Bors")}{n}", GuildName = l.Name + RoyalRetinue.GuildSuffix, Model = (woman ? Women : Men)[(n + l.ObjectID) % 4], Size = 50, Level = l.Level, Realm = l.Realm,
                X = at.X, Y = at.Y, Z = z, Heading = heading, CurrentRegion = l.CurrentRegion, Flags = GameNPC.eFlags.DONTSHOWNAME | GameNPC.eFlags.CANTTARGET | GameNPC.eFlags.PEACE,
                LoadedFromScript = true, RespawnInterval = -1, MaxSpeedBase = 250, Gender = woman ? eGender.Female : eGender.Male,
            };
            c.SetOwnBrain(new BlankBrain());
            c.LoadEquipmentTemplateFromDatabase(kit);
            if (c.Inventory != null)
                c.SwitchWeapon(hold);
            if (!c.AddToWorld())
                return null;
            new ECSGameTimer(c, _ =>
            {
                c.Delete();
                return 0;
            }, (int) ms + ArriveMs);
            return c;
        }

        /// <summary>A place in a line across the way he faces: so far ahead (behind: less than none), so far to the side.</summary>
        private static Point2D Place(Point3D from, ushort heading, int ahead, int side)
        {
            double a = heading * Math.PI / 2048;
            // (a heading's way: -sin, cos - Point2D.GetPointFromHeading)
            double fx = -Math.Sin(a), fy = Math.Cos(a);
            return new Point2D((int) (from.X + fx * ahead - fy * side), (int) (from.Y + fy * ahead + fx * side));
        }

        private static IEnumerable<GameNPC> Foes(GameLiving l, Point3D at, int radius, GameLiving mark)
        {
            var near = new List<GameNPC>();
            l.CurrentRegion?.GetInRadius(at, eGameObjectType.NPC, (ushort) radius, near);
            // (nobody is woken by it: those in the fight, and the one he pointed at)
            return near.Where(n => n.IsAlive && (n.InCombat || n == mark) && n is not CourtNpc and not Brands.RockNpc && GameServer.ServerRules.IsAllowedToAttack(l, n, true))
                .OrderBy(n => n == mark ? 0 : 1).ThenBy(n => n.GetDistanceTo(at));
        }

        private static void Loose(GameLiving l, Lord o, GameLiving foe, Point3D spot, Point3D from, ushort to, int spec)
        {
            var bows = new List<CourtNpc>();
            for (int i = 0; i < Archers; i++)
                if (Bring(l, "king_ret_scout", Place(from, to, i is 1 or 2 ? -25 : -60, new[] { -165, -100, 100, 165 }[i]), l.Z, to, i, "archer", 900 + Flights * FlightMs + 1300, eActiveWeaponSlot.Distance) is CourtNpc c)
                    bows.Add(c);
            int flight = 0;
            new ECSGameTimer(l, _ =>
            {
                if (flight >= Flights || !l.IsAlive)
                    return 0;
                flight++;
                Point3D at = foe is { IsAlive: true } && foe.IsWithinRadius(spot, 500) ? new Point3D(foe.X, foe.Y, foe.Z) : spot;
                foreach (CourtNpc c in bows.Where(c => c.ObjectState == GameObject.eObjectState.Active))
                    foreach (GamePlayer p in c.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                        p.Out.SendCombatAnimation(c, null, 132, 0, p.Out.BowShoot, 0, 0, 0);
                Near(l, $"#COURT|flight|{l.ObjectID}|{at.X}|{at.Y}|{at.Z}|" + string.Join("|", bows.Select(c => c.ObjectID)));
                new ECSGameTimer(l, _ =>
                {
                    foreach (GameNPC n in Foes(l, at, FlightRadius, foe).Take(MostStruck).ToList())
                        o.Shot += Hurt(l, o, n, (int) (Usual(l, o) * FlightShare(spec)), eDamageType.Thrust);
                    return 0;
                }, 620);
                return FlightMs;
            }, ArriveMs + 800);
        }

        private static void Wall(GameLiving l, Lord o, Point3D from, ushort to, int spec)
        {
            int tier = Math.Clamp(Knight.Count(k => k.At <= Math.Max(15, spec)), 2, 5);
            for (int i = 0; i < Shields; i++)
            {
                int side = (i * 2 - Shields + 1) * 30;
                Bring(l, "king_cmd_" + tier, Place(from, to, 120 - Math.Abs(side) / 4, side), l.Z, to, i, "guard", ShieldsMs, eActiveWeaponSlot.Standard);
            }
            Point2D mid = Place(from, to, 110, 0);
            var centre = new Point3D(mid.X, mid.Y, l.Z);
            new ECSGameTimer(l, _ =>
            {
                if (l.IsAlive)
                    Shut(l, o, centre, to, spec);
                return 0;
            }, ArriveMs);
        }

        private static void Shut(GameLiving l, Lord o, Point3D centre, ushort to, int spec)
        {
            Near(l, $"#COURT|wall|{l.ObjectID}|{centre.X}|{centre.Y}|{centre.Z}|{to}|{ShieldsMs}");
            // those at the wall as it shuts are thrown off it
            foreach (GameNPC n in Foes(l, centre, 170, null).Take(MostStruck).ToList())
                if (MonsterTiers.Tier(n) < MonsterTiers.Purple && n.MaxSpeedBase > 0 && !n.IsStunned && !n.IsMezzed && n is not GameBot)
                {
                    Point2D off = Place(new Point3D(n.X, n.Y, n.Z), to, 150, 0);
                    n.StopFollowing();
                    n.PathTo(new Point3D(off.X, off.Y, n.Z), 600);
                    if (n.Brain != null)
                        n.Brain.NextThinkTick = Now + 700;
                }
            long until = Now + ShieldsMs;
            double share = ShieldsShare(spec);
            new ECSGameTimer(l, _ =>
            {
                if (Now >= until || !l.IsAlive)
                    return 0;
                foreach (GameLiving m in Led(l, FarSpot).Where(m => m.IsWithinRadius(centre, ShieldsReach)))
                {
                    Under u = _under.GetOrCreateValue(m);
                    u.WallUntil = Math.Min(until, Now + 700);
                    u.WallShare = share;
                    u.WallLord = l;
                }
                return 400;
            }, 1);
        }

        private static void Pray(GameLiving l, Lord o, Point3D from, ushort to, int spec)
        {
            CourtNpc c = Bring(l, "king_ret_cleric", Place(from, to, -20, 85), l.Z, to, 0, "chaplain", 700 + Prayers * PrayerMs + 900, eActiveWeaponSlot.Standard);
            int prayer = 0;
            new ECSGameTimer(l, _ =>
            {
                if (prayer >= Prayers || !l.IsAlive)
                    return 0;
                if (prayer == 0 && c != null)
                    foreach (GamePlayer p in c.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                        p.Out.SendSpellCastAnimation(c, 1353, (ushort) (Prayers * PrayerMs / 100));
                prayer++;
                new ECSGameTimer(l, _ =>
                {
                    foreach (GameLiving m in Led(l, FarSpot))
                    {
                        if (m.Health >= m.MaxHealth)
                            continue;
                        o.Healed += m.ChangeHealth(l, eHealthChangeType.Spell, Math.Max(1, (int) (m.MaxHealth * PrayerShare(spec) * (m == l ? 0.7 : 1))));
                        Near(m, $"#COURT|heal|{m.ObjectID}|{(c == null ? 0 : c.ObjectID)}");
                    }
                    return 0;
                }, PrayerMs - 250);
                return PrayerMs;
            }, ArriveMs + 350);
        }

        private static void Charge(GameLiving l, Lord o, Point3D spot, Point3D from, ushort to, int spec)
        {
            int far = (int) Math.Min(FarSpot, from.GetDistanceTo(spot)) + ChargePast;
            var struck = new HashSet<GameNPC>();
            for (int i = 0; i < Vanguard; i++)
            {
                int side = (i * 2 - Vanguard + 1) * 45;
                CourtNpc c = Bring(l, "king_ret_armsman", Place(from, to, -60, side), l.Z, to, i, "guardsman", 700 + (far + 120) * 1000L / ChargeSpeed + 500, eActiveWeaponSlot.TwoHanded);
                if (c == null)
                    continue;
                Point2D end = Place(from, to, far, side);
                c.MaxSpeedBase = ChargeSpeed;
                new ECSGameTimer(c, _ =>
                {
                    c.PathTo(new Point3D(end.X, end.Y, spot.Z), ChargeSpeed);
                    return 0;
                }, ArriveMs + 400);
                new ECSGameTimer(c, _ =>
                {
                    if (c.ObjectState != GameObject.eObjectState.Active || !l.IsAlive)
                        return 0;
                    foreach (GameNPC n in Foes(l, new Point3D(c.X, c.Y, c.Z), ChargeReach, l.TargetObject as GameLiving))
                    {
                        if (struck.Count >= MostTrampled || !struck.Add(n))
                            continue;
                        foreach (GamePlayer p in c.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                            p.Out.SendCombatAnimation(c, n, 68, 0, 0, 0, 0x0A, n.HealthPercent);
                        Near(n, $"#COURT|trample|{n.ObjectID}|{c.ObjectID}");
                        o.Trampled += Hurt(l, o, n, (int) (Usual(l, o) * ChargeShare(spec)), eDamageType.Slash);
                        if (n.IsAlive && MonsterTiers.Tier(n) < MonsterTiers.Purple)
                            Spells.ClassKitSpellHelp.Sub(l, 30809, n);       // (StyleRework.Stagger: 2 s)
                    }
                    return 100;
                }, ArriveMs + 500);
            }
        }

        private static int Hurt(GameLiving l, Lord o, GameLiving foe, int damage, eDamageType type)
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

        // ------------------------------------------------------------------ his own blows

        /// <summary>WeaponAction: a blow of its own weapon landed. A chain or an answer to a parry brings the court sooner.</summary>
        public static void OnBlow(GameLiving l, AttackData ad)
        {
            if (!IsOn(l) || ad?.Target == null || !ad.IsMeleeAttack || ad.AttackResult is not (eAttackResult.HitUnstyled or eAttackResult.HitStyle))
                return;
            Lord o = _lords.GetOrCreateValue(l);
            int blow = ad.Damage + ad.CriticalDamage;
            o.Blow = o.Blow <= 0 ? blow : o.Blow * 0.7 + blow * 0.3;
            o.Steel += blow;
            if (ad.Style == null || ad.Style.Spec != Specs.Slash || ActionCombat.KindOf(ad.Style) is not ("chain" or "reactive"))
                return;
            if (l is GamePlayer p)
            {
                foreach (var c in Calls)
                    if (SkillBase.GetSpellByID(CallId + (int) c.Who) is Spell sp && p.GetSkillDisabledDuration(sp) is int left && left > 0)
                        p.DisableSkill(sp, Math.Max(1, left - SooneMs));
            }
            else
                for (int i = 0; i < o.Again.Length; i++)
                    o.Again[i] -= SooneMs;
        }

        // ------------------------------------------------------------------ a bot's play

        public static void BotThink(GameBot b)
        {
            if (b == null || !IsOn(b) || !b.IsAlive || b.IsStunned || b.IsMezzed || b.IsSilenced)
                return;
            Lord o = _lords.GetOrCreateValue(b);
            int court = SpecOf(b, Court), command = SpecOf(b, Command);
            if (b.ControlledBrain == null && !b.InCombat && !b.IsCasting && !b.IsMoving && Now >= o.NextKnight && court >= Knight[0].At)
            {
                o.NextKnight = Now + 15000;
                int rank = Knight.Count(k => k.At <= court) - 1;
                if (SkillBase.GetSpellByID(KnightId + rank) is Spell knight)
                    b.CastSpell(knight, SkillBase.GetSpellLine(CourtLine));
                return;
            }
            List<GameLiving> led = Led(b, DecreeRange).ToList();
            int worst = led.Min(m => m.HealthPercent), hurt = led.Count(m => m.HealthPercent < 65);
            if (Now >= o.NextDecree)
            {
                Decree want = !b.InCombat ? worst < 90 && command >= Decrees[1].At ? Decree.Mercy : o.Decree == Decree.None ? Decree.War : o.Decree
                    : (worst < 45 || hurt > 1) && command >= Decrees[2].At ? Decree.Wall : Decree.War;
                if (want != o.Decree && want != Decree.None)
                {
                    o.NextDecree = Now + 8000;
                    Give(b, want);
                }
            }
            if (!b.InCombat || b.TargetObject is not GameLiving foe || !foe.IsAlive)
                return;
            bool Can(CourtCall c)
            {
                var row = Calls[(int) c - 1];
                return court >= row.At && Now >= o.Again[(int) c] && b.Mana >= b.MaxMana * row.Power / 100;
            }
            CourtCall pick = Can(CourtCall.Chaplain) && (worst < 45 || hurt > 1) ? CourtCall.Chaplain
                : Can(CourtCall.Shields) && worst < 65 ? CourtCall.Shields
                : foe.HealthPercent > 20 && Can(CourtCall.Vanguard) ? CourtCall.Vanguard
                : foe.HealthPercent > 20 && Can(CourtCall.Archers) ? CourtCall.Archers : CourtCall.None;
            if (pick == CourtCall.None || Refused(b, pick) != null)
                return;
            var call = Calls[(int) pick - 1];
            b.Mana -= b.MaxMana * call.Power / 100;
            o.Again[(int) pick] = Now + call.RecastS * 1000;
            for (int i = 1; i < o.Again.Length; i++)
                o.Again[i] = Math.Max(o.Again[i], Now + 3000);         // (one order at a time)
            Call(b, pick);
        }

        // ------------------------------------------------------------------ told

        public static string Tally(GameLiving l) => l == null || !_lords.TryGetValue(l, out Lord o) ? "no court"
            : $"decree {o.Decree}, called {o.Called}, steel {o.Steel}, shot {o.Shot}, trampled {o.Trampled}, prayed {o.Healed}, mercy {o.Mercy}, shields kept off {o.Kept}, knight {l.ControlledBrain?.Body?.Name} level {l.ControlledBrain?.Body?.Level} weapon {l.ControlledBrain?.Body?.ActiveWeapon?.Model}, power {l.ManaPercent}%, usual blow {o.Blow:0}";

        public static void Rest(GameLiving l)
        {
            if (!_lords.TryGetValue(l, out Lord o) || o.Decree == Decree.None)
                return;
            o.Decree = Decree.None;
            Near(l, $"#COURT|decree|{l.ObjectID}|0");
            Tell(l, o);
        }

        /// <summary>His knight steps out of the light (SummonRoyalCommander).</summary>
        public static void KnightCame(GameLiving l, GameNPC knight) => new ECSGameTimer(knight, _ =>
        {
            Near(l, $"#COURT|arrive|{knight.ObjectID}");
            return 0;
        }, 350);

        /// <summary>His order, for everyone near: over his head (their client draws it) and in their chat.</summary>
        private static void Shout(GameLiving l, string words)
        {
            Near(l, $"#COURT|shout|{l.ObjectID}|{words.Replace("|", "/")}");
            foreach (GamePlayer p in l.GetPlayersInRadius(WorldMgr.SAY_DISTANCE))
                p.Out.SendMessage(p == l ? $"You call out: \"{words}\"" : $"{l.Name} calls out: \"{words}\"", eChatType.CT_Say, eChatLoc.CL_ChatWindow);
        }

        private static void Near(GameLiving at, string s)
        {
            foreach (GamePlayer p in at.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                NewClient.Send(p, s);
        }

        private static void Tell(GameLiving l, Lord o)
        {
            if (l is not GamePlayer p)
                return;
            string s = $"#DECREE|{(int) o.Decree}";
            if (s == o.Sent && o.SentIn == p.CurrentRegionID)
                return;
            o.Sent = s;
            o.SentIn = p.CurrentRegionID;
            NewClient.Send(p, s);
        }

        /// <summary>The client is (back) in the world: it is told again.</summary>
        public static void Warm(GamePlayer p)
        {
            if (!IsOn(p) || !_lords.TryGetValue(p, out Lord o))
                return;
            if (o.SentIn != p.CurrentRegionID)
            {
                Tell(p, o);
                if (o.Decree != Decree.None && !o.Pulsing)            // (the old region's timer stopped with it)
                {
                    Decree d = o.Decree;
                    o.Decree = Decree.None;
                    Give(p, d);
                }
            }
        }

        /// <summary>The wheels: "court" his calls, else his decrees.</summary>
        public static IEnumerable<string> Wheel(GamePlayer p, string which) => which == "court"
            ? Calls.Where(c => p.GetBaseSpecLevel(Court) >= c.At).Select(c => c.Name)
            : Decrees.Where(d => p.GetBaseSpecLevel(Command) >= d.At).Select(d => d.Name);

        /// <summary>The Court Wheel tapped: whoever is needed and ready.</summary>
        public static int FittingCall(GamePlayer p)
        {
            int spec = p.GetBaseSpecLevel(Court);
            List<GameLiving> led = Led(p, FarSpot).ToList();
            int worst = led.Min(m => m.HealthPercent), hurt = led.Count(m => m.HealthPercent < 65);
            bool Ready(CourtCall c) => spec >= Calls[(int) c - 1].At && SkillBase.GetSpellByID(CallId + (int) c) is Spell sp && p.GetSkillDisabledDuration(sp) <= 0;
            CourtCall pick = Ready(CourtCall.Chaplain) && (worst < 40 || hurt > 1) ? CourtCall.Chaplain : Ready(CourtCall.Shields) && worst < 60 ? CourtCall.Shields
                : Ready(CourtCall.Vanguard) ? CourtCall.Vanguard : CourtCall.Archers;
            return CallId + (int) pick;
        }

        /// <summary>The Decree Wheel tapped: mercy for the hurt at rest, the wall when it goes badly, else war.</summary>
        public static int FittingDecree(GamePlayer p)
        {
            int spec = p.GetBaseSpecLevel(Command);
            int worst = Led(p, DecreeRange).Min(m => m.HealthPercent);
            Decree d = !p.InCombat && worst < 95 && spec >= Decrees[1].At ? Decree.Mercy : p.InCombat && worst < 45 && spec >= Decrees[2].At ? Decree.Wall : Decree.War;
            if (d == Standing(p))                                      // (the next one round, not the same one lifted)
                d = Decrees.Where(x => x.At <= spec && x.What != d).Select(x => x.What).DefaultIfEmpty(d).First();
            return DecreeId + (int) d;
        }
    }

    [SkillHandler(Banneret.CourtWheel)]
    public class CourtWheelAbilityHandler : IAbilityActionHandler
    {
        public void Execute(Ability ab, GamePlayer player)
        {
            if (player != null && player.IsAlive && SkillBase.GetSpellByID(Banneret.FittingCall(player)) is Spell sp)
                player.CastSpell(sp, SkillBase.GetSpellLine(Banneret.CourtLine));
        }
    }

    [SkillHandler(Banneret.DecreeWheel)]
    public class DecreeWheelAbilityHandler : IAbilityActionHandler
    {
        public void Execute(Ability ab, GamePlayer player)
        {
            if (player != null && player.IsAlive && SkillBase.GetSpellByID(Banneret.FittingDecree(player)) is Spell sp)
                player.CastSpell(sp, SkillBase.GetSpellLine(Banneret.CommandLine));
        }
    }
}
