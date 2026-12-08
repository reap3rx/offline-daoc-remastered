using System;
using System.Collections.Generic;
using System.Linq;

namespace DOL.GS
{
    /// <summary>
    /// Zone props (owner 2026-12-02, the quest and event quality pass: "The quest will tell me that I need to look for
    /// something like the 'Fools court' but it's just out in trees ... a Villainous Youth camp, having things like some
    /// campfires and tents nearby would make it higher quality"). A zone build's site can be dressed: "dress" names one of
    /// the sets below, laid out round the site's centre within its radius, and "props" adds pieces by hand
    /// ([model, dx, dy] or [model, dx, dy, heading] in zone units from the centre). A "scene" site is props only - a place
    /// a story names (a fairy fort, a skinners' camp, a granary) with nobody in it.
    /// The models are the client's own world objects: the festival tents and carts, the prop crates and sacks, the garden
    /// stones, the campfire ring (camp_objects.gd 32011) - every one drawn by WeaponModels / Housing / CampObjects.
    /// </summary>
    public static class ZoneProps
    {
        public readonly record struct Prop(ushort Model, string Name, int Dx, int Dy, ushort Heading);

        public const ushort TentRound = 3408, TentRefugee = 3401, TentDark = 2898, TentTravel = 1600;
        public const ushort Campfire = 32011, CookPot = 32021;
        public const ushort Cart = 3406, CartPlain = 3405, Crate = 3473, Chest = 3474, Sack = 3470, Haystack = 3480;
        public const ushort Barrel = 1542, Keg = 1560, KegStack = 1559, Rug = 1563, RugDark = 1565, Banner = 4276;
        public const ushort BrokenFence = 4222, HideRack = 479, Target = 1539, Torch = 1561, WhiteThorn = 4210;
        public const ushort StoneA = 1468, StoneB = 1469, StoneC = 1470, StoneD = 1471;

        /// <summary>Every model a set can use (the unit test checks the client draws each).</summary>
        public static readonly HashSet<ushort> Models = new()
        {
            TentRound, TentRefugee, TentDark, TentTravel, Campfire, CookPot, Cart, CartPlain, Crate, Chest, Sack, Haystack,
            Barrel, Keg, KegStack, Rug, RugDark, Banner, BrokenFence, HideRack, Target, Torch, WhiteThorn, 1468, 1469, 1470, 1471,
        };

        static readonly Dictionary<ushort, string> Names = new()
        {
            [TentRound] = "tent", [TentRefugee] = "tent", [TentDark] = "tent", [TentTravel] = "tent", [Campfire] = "campfire",
            [CookPot] = "cooking pot", [Cart] = "cart", [CartPlain] = "cart", [Crate] = "crate", [Chest] = "chest",
            [Sack] = "sack", [Haystack] = "haystack", [Barrel] = "barrel", [Keg] = "keg", [KegStack] = "kegs",
            [Rug] = "bedroll", [RugDark] = "hides", [Banner] = "war banner", [BrokenFence] = "broken fence",
            [HideRack] = "stretched hide", [Target] = "practice target", [Torch] = "torch", [WhiteThorn] = "blackthorn",
            [1468] = "standing stone", [1469] = "standing stone", [1470] = "standing stone", [1471] = "standing stone",
        };

        public static string NameOf(ushort model) => Names.TryGetValue(model, out string n) ? n : "something";

        // a set's pieces: (model, where) - "c" at the centre, "n" near the centre, "r" round the edge of the camp,
        // "o" a ring of evenly spaced pieces at the radius (stones, torches, thorn trees)
        static readonly Dictionary<string, (ushort Model, char Where)[]> Sets = new(StringComparer.OrdinalIgnoreCase)
        {
            ["bandits"] = new[] { (Campfire, 'c'), (Rug, 'n'), (Rug, 'n'), (TentRefugee, 'r'), (TentRefugee, 'r'), (Crate, 'r'), (Sack, 'r'), (Barrel, 'r') },
            ["outlaws"] = new[] { (Campfire, 'c'), (CookPot, 'n'), (Rug, 'n'), (Rug, 'n'), (TentRefugee, 'r'), (TentRefugee, 'r'), (TentTravel, 'r'), (CartPlain, 'r'), (Crate, 'r'), (Crate, 'r'), (Keg, 'r'), (Sack, 'r') },
            ["lookouts"] = new[] { (Campfire, 'c'), (Rug, 'n'), (Sack, 'r') },
            ["pests"] = new[] { (Campfire, 'c'), (Sack, 'n'), (Sack, 'r'), (Haystack, 'r'), (BrokenFence, 'r'), (Crate, 'r') },
            ["curmudgeons"] = new[] { (Campfire, 'c'), (Cart, 'r'), (Cart, 'r'), (Sack, 'n'), (Sack, 'n'), (Sack, 'r'), (Haystack, 'r'), (Barrel, 'r'), (KegStack, 'r'), (Crate, 'r') },
            ["trappers"] = new[] { (Campfire, 'c'), (HideRack, 'n'), (HideRack, 'r'), (HideRack, 'r'), (RugDark, 'n'), (Cart, 'r'), (Sack, 'r'), (Barrel, 'r') },
            ["dergans"] = new[] { (Campfire, 'c'), (Banner, 'n'), (TentDark, 'r'), (TentDark, 'r'), (Crate, 'r'), (Crate, 'r'), (Keg, 'r'), (RugDark, 'n') },
            ["war_squad"] = new[] { (Campfire, 'c'), (Banner, 'n'), (TentDark, 'r') },
            ["drill_ground"] = new[] { (Campfire, 'c'), (Banner, 'n'), (Banner, 'r'), (TentDark, 'r'), (TentDark, 'r'), (TentDark, 'r'), (Target, 'r'), (Target, 'r'), (Target, 'r'), (Crate, 'r'), (KegStack, 'r') },
            ["druids"] = new[] { (Campfire, 'c'), (StoneA, 'o'), (StoneB, 'o'), (StoneC, 'o'), (StoneD, 'o'), (StoneA, 'o'), (StoneC, 'o') },
            ["fairy_fort"] = new[] { (StoneA, 'o'), (WhiteThorn, 'o'), (StoneC, 'o'), (WhiteThorn, 'o'), (StoneB, 'o'), (WhiteThorn, 'o'), (StoneD, 'o'), (WhiteThorn, 'o') },
            ["skinners"] = new[] { (Campfire, 'c'), (HideRack, 'n'), (HideRack, 'n'), (RugDark, 'n'), (RugDark, 'r'), (TentDark, 'r'), (Sack, 'r'), (Crate, 'r') },
            ["granary"] = new[] { (Sack, 'c'), (Sack, 'n'), (Sack, 'n'), (Sack, 'n'), (Haystack, 'r'), (CartPlain, 'r'), (Crate, 'r'), (Barrel, 'r') },
            ["torch_ring"] = new[] { (Torch, 'o'), (Torch, 'o'), (Torch, 'o'), (Torch, 'o'), (Torch, 'o'), (Torch, 'o'), (Torch, 'o') },
            ["farmyard"] = new[] { (Haystack, 'c'), (Haystack, 'n'), (CartPlain, 'r'), (Sack, 'r'), (Barrel, 'r') },
            // Connacht and Silvermine (the zone quality pass, 2026-12-04) - tents listed first, so they have the room they need
            ["stone_ring"] = new[] { (StoneA, 'o'), (StoneC, 'o'), (StoneB, 'o'), (StoneD, 'o'), (StoneA, 'o'), (StoneC, 'o'), (StoneB, 'o') },
            ["wicker_circle"] = new[] { (Campfire, 'c'), (StoneB, 'n'), (Torch, 'o'), (Torch, 'o'), (Torch, 'o'), (Torch, 'o'), (Torch, 'o'), (Torch, 'o') },
            ["order_camp"] = new[] { (Campfire, 'c'), (TentRound, 'r'), (TentRound, 'r'), (TentTravel, 'r'), (Banner, 'n'), (Rug, 'n'), (Rug, 'n'), (Chest, 'n'), (Crate, 'r') },
            ["woodcutter"] = new[] { (Campfire, 'c'), (TentTravel, 'r'), (CartPlain, 'r'), (Sack, 'n'), (Sack, 'r'), (Crate, 'r'), (Barrel, 'r') },
            ["thorn_court"] = new[] { (Campfire, 'c'), (KegStack, 'n'), (Rug, 'n'), (Rug, 'n'), (WhiteThorn, 'o'), (WhiteThorn, 'o'), (WhiteThorn, 'o'), (WhiteThorn, 'o'), (WhiteThorn, 'o'), (WhiteThorn, 'o') },
            ["sheepfold"] = new[] { (Haystack, 'c'), (Sack, 'n'), (BrokenFence, 'o'), (BrokenFence, 'o'), (BrokenFence, 'o'), (BrokenFence, 'o'), (BrokenFence, 'o'), (BrokenFence, 'o') },
            ["withy_cutting"] = new[] { (CartPlain, 'c'), (Sack, 'n'), (Sack, 'n'), (Sack, 'n') },
            ["miners"] = new[] { (Campfire, 'c'), (TentRefugee, 'r'), (TentRefugee, 'r'), (TentRefugee, 'r'), (Sack, 'n'), (Chest, 'n'), (CartPlain, 'r'), (Crate, 'r'), (Barrel, 'r') },
            ["sheevra_camp"] = new[] { (Campfire, 'c'), (TentDark, 'r'), (TentDark, 'r'), (Banner, 'n'), (Sack, 'n'), (Crate, 'r'), (Barrel, 'r') },
            ["diggings"] = new[] { (Campfire, 'c'), (Sack, 'n'), (Sack, 'n'), (Chest, 'n'), (CartPlain, 'r'), (Cart, 'r'), (Crate, 'r'), (Barrel, 'r') },
            ["caravan"] = new[] { (Campfire, 'c'), (TentTravel, 'r'), (Cart, 'r'), (CartPlain, 'r'), (Sack, 'n'), (Crate, 'r'), (Crate, 'r'), (Barrel, 'r') },
            ["hermit"] = new[] { (Campfire, 'c'), (TentTravel, 'r'), (HideRack, 'n'), (RugDark, 'n'), (HideRack, 'r'), (Sack, 'r') },
            ["cairn"] = new[] { (StoneD, 'c'), (StoneB, 'n'), (StoneC, 'n'), (Torch, 'n') },
            // Shannon Estuary and Cliffs of Moher (2026-12-04)
            ["wreckage"] = new[] { (Chest, 'c'), (BrokenFence, 'n'), (BrokenFence, 'n'), (Barrel, 'n'), (Crate, 'r'), (BrokenFence, 'r'), (Sack, 'r'), (Barrel, 'r') },
            ["stone_group"] = new[] { (StoneB, 'c'), (StoneA, 'n'), (StoneD, 'n') },
            ["totem_stones"] = new[] { (StoneC, 'c'), (StoneA, 'n'), (StoneB, 'n') },
        };

        public static IEnumerable<string> SetNames => Sets.Keys;

        public static bool IsSet(string name) => name != null && Sets.ContainsKey(name);

        /// <summary>A stable number for a site (string.GetHashCode differs run to run): the same site, the same layout.</summary>
        public static int Seed(string id)
        {
            unchecked
            {
                int h = 17;
                foreach (char ch in id ?? "")
                    h = h * 31 + ch;
                return h & 0x7fffffff;
            }
        }

        /// <summary>A set laid out round a site's centre. Tents and carts go round the edge of where its people stand -
        /// within the radius, but never more than 22 m out (a big camp's members spread far; its camp stays a camp); the
        /// ring sets stand at the radius, evenly round. Everything faces the centre.</summary>
        public static List<Prop> Layout(string set, int r, int seed)
        {
            var list = new List<Prop>();
            if (!Sets.TryGetValue(set ?? "", out var pieces))
                return list;
            var rng = new Random(seed);
            double edge = Math.Clamp(r * 0.6, 220, 880);               // zone units: 5.5 .. 22 m
            double near = Math.Clamp(r * 0.25, 90, 200);
            int rings = pieces.Count(p => p.Where == 'o'), ri = 0;
            double ringR = Math.Clamp(r, 240, 1000);
            double start = rng.NextDouble() * Math.PI * 2;
            var taken = new List<(double X, double Y)>();
            foreach (var (model, where) in pieces)
            {
                double x, y;
                if (where == 'c')
                {
                    x = 0;
                    y = 0;
                }
                else if (where == 'o')
                {
                    double a = start + Math.PI * 2 * ri++ / Math.Max(1, rings);
                    x = Math.Cos(a) * ringR;
                    y = Math.Sin(a) * ringR;
                }
                else
                {
                    double lo = where == 'n' ? near * 0.7 : edge * 0.75, hi = where == 'n' ? near : edge;
                    (x, y) = (0, 0);
                    for (int tries = 0; tries < 16; tries++)
                    {
                        double a = rng.NextDouble() * Math.PI * 2, d = lo + rng.NextDouble() * (hi - lo);
                        (x, y) = (Math.Cos(a) * d, Math.Sin(a) * d);
                        double gap = Gap(model);
                        if (taken.All(t => (t.X - x) * (t.X - x) + (t.Y - y) * (t.Y - y) >= gap * gap))
                            break;
                    }
                }
                taken.Add((x, y));
                list.Add(new Prop(model, NameOf(model), (int) Math.Round(x), (int) Math.Round(y), Facing(x, y, rng)));
            }
            return list;
        }

        // ---------------------------------------------------------------- level, dry ground (owner 2026-12-03: "some of them
        // are on the sides of hill, which looks odd. Right at the top of that hill ... would be a better place for it. Is
        // there a way to automate to make sure placed objects like this are in logically correct places, like not on
        // hills, or other places that wouldn't make sense like water?")

        /// <summary>The ground's height at a zone-local point, or null where there is none to stand on: off the walkable
        /// ground (a cliff face, a rock), or under water (ZoneBuilds: the navmesh's floor and the zone's water).</summary>
        public delegate double? GroundAt(double x, double y);

        /// <summary>How steep the ground round a spot is: the greatest rise over run from the centre to eight points
        /// <paramref name="r"/> out (and between opposite points) - infinity when any of them has no ground at all.</summary>
        public static double Steepness(GroundAt g, double x, double y, double r)
        {
            double? c = g(x, y);
            if (c == null)
                return double.PositiveInfinity;
            double worst = 0;
            var ring = new double[8];
            for (int i = 0; i < 8; i++)
            {
                double a = Math.PI * 2 * i / 8;
                double? h = g(x + Math.Cos(a) * r, y + Math.Sin(a) * r);
                if (h == null)
                    return double.PositiveInfinity;
                ring[i] = h.Value;
                worst = Math.Max(worst, Math.Abs(h.Value - c.Value) / r);
            }
            for (int i = 0; i < 4; i++)
                worst = Math.Max(worst, Math.Abs(ring[i] - ring[i + 4]) / (2 * r));
            return worst;
        }

        /// <summary>The nearest spot to (x, y), within <paramref name="search"/>, whose ground is level enough over the
        /// piece's footprint: the spot itself when it will do; otherwise the flattest of the rings round it that will
        /// (a nearer one wins a near tie - a camp should not wander off for a degree). Null when nothing near will do.</summary>
        public static (double X, double Y)? LevelSpot(GroundAt g, double x, double y, double footprint, double maxSlope, double search, double step,
            Func<double, double, bool> clear = null)
        {
            double here = Steepness(g, x, y, footprint);
            if (here <= maxSlope && (clear == null || clear(x, y)))
                return (x, y);
            (double X, double Y)? best = null;
            double bestScore = double.PositiveInfinity;
            for (double d = step; d <= search + 0.5; d += step)
            {
                int n = Math.Max(8, (int) Math.Round(Math.PI * 2 * d / step));
                for (int i = 0; i < n; i++)
                {
                    double a = Math.PI * 2 * i / n;
                    double px = x + Math.Cos(a) * d, py = y + Math.Sin(a) * d;
                    if (clear != null && !clear(px, py))
                        continue;
                    double s = Steepness(g, px, py, footprint);
                    if (s > maxSlope)
                        continue;
                    double score = s + d / search * maxSlope * 0.5;     // (level first, then near)
                    if (score < bestScore)
                    {
                        bestScore = score;
                        best = (px, py);
                    }
                }
            }
            return best;
        }

        /// <summary>A piece's footprint (zone units, its half-width) and the steepest ground it may stand on (rise over
        /// run): tents and carts want it nearly level, a sack or a torch can lean a little, standing stones stand on slopes.</summary>
        public static (double Footprint, double MaxSlope) Fit(ushort model) => model switch
        {
            TentRound or TentRefugee or TentDark or TentTravel => (130, 0.17),     // ~10 degrees
            Cart or CartPlain or Haystack => (100, 0.17),
            Campfire or CookPot or Banner or Target or HideRack => (60, 0.21),     // ~12 degrees
            StoneA or StoneB or StoneC or StoneD or WhiteThorn or Torch => (40, 0.47),   // ~25 degrees
            _ => (45, 0.27),                                                       // ~15 degrees
        };

        /// <summary>Where a dressed site's camp goes: the most level dry ground within the site that the whole camp fits
        /// on (a camp on a hillside moves up onto the hilltop or down onto the flat), else where the file put it.</summary>
        public static (double X, double Y, bool Moved, bool Level) CampCentre(GroundAt g, double x, double y, int r, string set)
        {
            double foot = Math.Clamp(r * 0.6, 220, 880) * 0.6;                  // (the ring the tents stand round)
            if (set != null && Sets.TryGetValue(set, out var pieces) && pieces.All(p => p.Where == 'o'))
                foot = Math.Clamp(r, 240, 1000) * 0.5;
            double search = Math.Clamp(r, 400, 1400);
            var spot = LevelSpot(g, x, y, foot, 0.17, search, 100);
            spot ??= LevelSpot(g, x, y, foot, 0.27, search, 100);              // (no level ground: the gentlest there is)
            if (spot == null)
                return (x, y, false, false);
            return (spot.Value.X, spot.Value.Y, Math.Abs(spot.Value.X - x) > 1 || Math.Abs(spot.Value.Y - y) > 1, true);
        }

        /// <summary>The big pieces - tents, carts, a haystack - that must not stand in one another or in the zone's own
        /// pieces (owner 2026-12-08: a cart "would clip into that tent" at the curmudgeons' store).</summary>
        public static bool Big(ushort model) => model is TentRound or TentRefugee or TentDark or TentTravel or Cart or CartPlain or Haystack;

        /// <summary>Room to leave round a piece already standing (zone units): one of ours by its footprint, any other world
        /// object (the old server's tents, banners, fires) a little more, as its size isn't known here.</summary>
        public static double Room(ushort model, bool ours) => Models.Contains(model) ? Fit(model).Footprint : ours ? 45 : 100;

        /// <summary>How far apart a piece wants to be from the others (zone units): tents and carts need room.</summary>
        static double Gap(ushort model) => model is TentRound or TentRefugee or TentDark or TentTravel ? 260 : model is Cart or CartPlain ? 200 : 90;

        /// <summary>The heading (0..4095, DAoC's) that turns a piece at (x, y) towards the centre - a tent's door to the
        /// fire; the centre piece any way at all.</summary>
        static ushort Facing(double x, double y, Random rng)
        {
            if (Math.Abs(x) < 1 && Math.Abs(y) < 1)
                return (ushort) rng.Next(4096);
            double a = Math.Atan2(-x, y);                             // DAoC: heading 0 faces south (+y), 1024 west
            int h = (int) Math.Round(a / (Math.PI * 2) * 4096) + 2048;
            return (ushort) (((h % 4096) + 4096) % 4096);
        }
    }
}
