using System;
using System.Linq;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>The Hardcore world (Hardcore.cs, Graveyard.cs - 2026-11-30): how grand a grave is, where a section's graves
/// stand (2026-12-01's ground plan), the grounds of each realm, and the Hardcore achievements (only there).</summary>
[TestFixture]
public class UT_Hardcore
{
    private static DbHardcoreFallen F(int level, bool player, int ach = 0, int rr = 1) =>
        new() { Level = level, IsPlayer = player, AchPoints = ach, RealmRank = rr };

    [Test]
    public void Tiers_ByLevelAndAchievement()
    {
        Assert.That(Graveyard.TierFor(F(9, true, 500)), Is.EqualTo(0), "under 10: the wall");
        Assert.That(Graveyard.TierFor(F(10, true)), Is.EqualTo(1), "the ordinary grave: the realm's gravestone");
        Assert.That(Graveyard.TierFor(F(35, false)), Is.EqualTo(1));
        Assert.That(Graveyard.TierFor(F(40, true, 20)), Is.EqualTo(2), "a monument");
        Assert.That(Graveyard.TierFor(F(50, true, 100)), Is.EqualTo(3), "a tomb");
        Assert.That(Graveyard.TierFor(F(50, true, 250)), Is.EqualTo(4), "a mausoleum");
        Assert.That(Graveyard.TierFor(F(50, false, 0, 1)), Is.EqualTo(2), "a level 50 bot: a monument");
        Assert.That(Graveyard.TierFor(F(50, false, 0, 6)), Is.EqualTo(3), "a decorated one: a tomb");
    }

    private static Graveyard.Section Sec(ushort h)
    {
        var (ac, ar, _, _) = Graveyard.Grid(h, false);
        var (bc, br, _, _) = Graveyard.Grid(h, true);
        var s = new Graveyard.Section { Zone = 261, Index = 0, CX = 500000, CY = 600000, Z = 4000, H = h, A = new short[ac * ar], B = new short[bc * br] };
        s.UsedA = new bool[s.A.Length];
        s.UsedB = new bool[s.B.Length];
        s.M = new byte[(s.B.Length + 7) / 8];
        for (int i = 0; i < s.B.Length; i++)
            if (i / bc % 2 == 0 && i % bc % 2 == 0 && i % bc + 1 < bc && i / bc + 1 < br)
                s.M[i >> 3] |= (byte) (1 << (i & 7));
        return s;
    }

    [TestCase((ushort) 0)]
    [TestCase((ushort) 1024)]
    [TestCase((ushort) 2048)]
    [TestCase((ushort) 3072)]
    public void Places_InTheirSection_ApartAndInRows(ushort h)
    {
        var s = Sec(h);
        var (fx, fy, _, _) = Graveyard.Facing(h);
        foreach (bool tomb in new[] { false, true })
        {
            var (cols, rows, dx, dy) = Graveyard.Grid(h, tomb);
            var pos = Enumerable.Range(0, cols * rows).Select(i => Graveyard.PlacePos(s, tomb, i)).ToList();
            for (int i = 0; i < pos.Count; i++)
            {
                Assert.That(Math.Abs(pos[i].X - s.CX), Is.LessThanOrEqualTo(12 * Graveyard.U), $"place {i} off its section");
                Assert.That(Math.Abs(pos[i].Y - s.CY), Is.LessThanOrEqualTo(12 * Graveyard.U), $"place {i} off its section");
                for (int j = i + 1; j < pos.Count; j++)
                    Assert.That(Math.Sqrt(Math.Pow(pos[i].X - pos[j].X, 2) + Math.Pow(pos[i].Y - pos[j].Y, 2)), Is.GreaterThan(Math.Min(dx, dy) * Graveyard.U - 2), $"places {i} and {j}");
            }
            // the first row is the one nearest the walk the graves face (the timeline starts there)
            double Along((int X, int Y) p) => (p.X - s.CX) * fx + (p.Y - s.CY) * fy;
            Assert.That(Along(pos[0]), Is.GreaterThan(Along(pos[^1])));
            Assert.That(Along(pos[0]), Is.EqualTo(Along(pos[cols - 1])).Within(1), "a row runs across the facing");
        }
        // a mausoleum stands in the middle of its 2 x 2 block
        var m = Graveyard.PlotPos(s, Graveyard.MausoleumAt);
        int c = Graveyard.Grid(h, true).Cols;
        var four = new[] { 0, 1, c, c + 1 }.Select(i => Graveyard.PlacePos(s, true, i)).ToList();
        Assert.That(m.X, Is.EqualTo(four.Average(p => p.X)).Within(1));
        Assert.That(m.Y, Is.EqualTo(four.Average(p => p.Y)).Within(1));
    }

    [Test]
    public void FreePlots_TombsAroundAMausoleum_AndHoles()
    {
        var s = Sec(0);
        Assert.That(Graveyard.FreePlot(s, 1), Is.EqualTo(0));
        Assert.That(Graveyard.FreePlot(s, 4), Is.EqualTo(Graveyard.MausoleumAt));
        s.UsedB[1] = true;                                   // (a tomb at place 1: the first block can't take a mausoleum)
        Assert.That(Graveyard.FreePlot(s, 4), Is.EqualTo(Graveyard.MausoleumAt + 2));
        Assert.That(Graveyard.FreePlot(s, 3), Is.EqualTo(Graveyard.TombAt));
        s.A[0] = Graveyard.NoPlace;                          // (a tree there: the next place)
        Assert.That(Graveyard.FreePlot(s, 2), Is.EqualTo(1));
    }

    [Test]
    public void Layout_ReadsTheFile()
    {
        short[] a = [0, 12, Graveyard.NoPlace];
        string b64 = Convert.ToBase64String(a.SelectMany(BitConverter.GetBytes).ToArray());
        string json = "{\"261\":{\"region\":2,\"plaza\":[400000,600000,4000,0],\"sections\":[{\"c\":[401000,600000],\"h\":2048,\"z\":4100," +
                      $"\"a\":\"{b64}\",\"b\":\"{b64}\",\"m\":\"AQ==\"}}]}}}}";
        var l = Graveyard.ParseLayout(json);
        var s = l[261].Sections[0];
        Assert.That(l[261].Region, Is.EqualTo(2));
        Assert.That(l[261].Plaza, Is.EqualTo(new[] { 400000, 600000, 4000, 0 }));
        Assert.That((s.CX, s.CY, s.H, s.Z), Is.EqualTo((401000, 600000, (ushort) 2048, 4100)));
        Assert.That(s.A, Is.EqualTo(a));
        Assert.That(s.CanMausoleum(0), Is.True);
        Assert.That(s.CanMausoleum(1), Is.False);
        Assert.That(Graveyard.PlotPos(s, 1).Z, Is.EqualTo(4112));
    }

    /// <summary>The shipped ground plan (runtime/data/graveyard_layout.json, when it's there): read whole, its places
    /// where grave_layout.py put them, every grave inside its zone, a plaza in each of the six grounds.</summary>
    [Test]
    public void Layout_TheShippedPlan()
    {
        string path = null;
        var dir = new System.IO.DirectoryInfo(AppContext.BaseDirectory);
        for (int i = 0; i < 9 && dir != null && path == null; i++, dir = dir.Parent)
        {
            string p = System.IO.Path.Combine(dir.FullName, "runtime", "data", "graveyard_layout.json");
            if (System.IO.File.Exists(p))
                path = p;
        }
        if (path == null)
            Assert.Ignore("no graveyard_layout.json beside the sources");
        var l = Graveyard.ParseLayout(System.IO.File.ReadAllText(path));
        foreach (var plan in Graveyard.Plans.Values)
            foreach (int z in plan.Grounds)
                Assert.That(l[z].Plaza, Is.Not.Null, $"zone {z}: its plaza");
        // grave_layout.place_xy for zone 261's sections 6 (facing west) and 7 (east): gravestone place 3, tomb place 5
        Assert.That(Graveyard.PlacePos(l[261].Sections[6], false, 3), Is.EqualTo((430256, 621116)));
        Assert.That(Graveyard.PlacePos(l[261].Sections[6], true, 5), Is.EqualTo((430556, 620736)));
        Assert.That(Graveyard.PlacePos(l[261].Sections[7], false, 3), Is.EqualTo((426576, 621116)));
        Assert.That(Graveyard.PlacePos(l[261].Sections[1], true, 5), Is.EqualTo((428816, 622676)));
        foreach (var (zone, zp) in l)
        {
            int x0 = zp.Sections.Min(s => s.CX) / 65536 * 65536, y0 = zp.Sections.Min(s => s.CY) / 65536 * 65536;
            foreach (var s in zp.Sections)
            {
                Assert.That(s.A.Length, Is.EqualTo(Graveyard.Grid(s.H, false).Cols * Graveyard.Grid(s.H, false).Rows), $"zone {zone} section {s.Index}");
                Assert.That(s.B.Length, Is.EqualTo(Graveyard.Grid(s.H, true).Cols * Graveyard.Grid(s.H, true).Rows), $"zone {zone} section {s.Index}");
                for (int i = 0; i < s.A.Length; i++)
                {
                    if (s.A[i] == Graveyard.NoPlace)
                        continue;
                    var (x, y) = Graveyard.PlacePos(s, false, i);
                    Assert.That(x - x0, Is.InRange(0, 65536), $"zone {zone} section {s.Index} place {i}");
                    Assert.That(y - y0, Is.InRange(0, 65536), $"zone {zone} section {s.Index} place {i}");
                }
            }
        }
    }

    [Test]
    public void Fates_ReadWell()
    {
        Assert.That(Graveyard.Fate("@fall"), Is.EqualTo("Felled by their own hands"));
        Assert.That(Graveyard.Fate("@self"), Is.EqualTo("Felled by their own hands"));
        Assert.That(Graveyard.Fate("the small hill cat"), Is.EqualTo("Defeated by the small hill cat"));
        Assert.That(Graveyard.Fate("unknown causes"), Is.EqualTo("Taken by fate"));
        Assert.That(Graveyard.Ordinal(1) + Graveyard.Ordinal(2) + Graveyard.Ordinal(3) + Graveyard.Ordinal(11) + Graveyard.Ordinal(23),
            Is.EqualTo("1st2nd3rd11th23rd"));
        Assert.That(Graveyard.FacingMiddle(0, -17), Is.EqualTo(0), "north of the middle: faces south");
        Assert.That(Graveyard.FacingMiddle(0, 17), Is.EqualTo(2048));
        Assert.That(Graveyard.FacingMiddle(17, 0), Is.EqualTo(1024), "east of it: faces west");
    }

    [Test]
    public void Grounds_TwoPerRealm_NeverTheBigNeighbourhood()
    {
        int[] big = [13, 114, 213];
        Assert.That(Graveyard.Plans.Count, Is.EqualTo(3));
        foreach (var (realm, plan) in Graveyard.Plans)
        {
            var all = plan.Grounds.Concat(plan.Extensions).ToList();
            Assert.That(plan.Grounds.Length, Is.EqualTo(2), $"{realm}");
            Assert.That(all.Distinct().Count(), Is.EqualTo(all.Count), $"{realm}: a neighbourhood twice");
            Assert.That(all.Intersect(big), Is.Empty, $"{realm}: the big neighbourhood stays housing");
            Assert.That(all.Count, Is.LessThanOrEqualTo(6), $"{realm}: at least two more stay housing");
        }
        Assert.That(Graveyard.Plans[eRealm.Albion].Grounds, Is.EqualTo(new[] { 261, 262 }));
        Assert.That(Graveyard.Plans[eRealm.Midgard].Grounds, Is.EqualTo(new[] { 267, 268 }));
        Assert.That(Graveyard.Plans[eRealm.Hibernia].Grounds, Is.EqualTo(new[] { 273, 274 }));
    }

    [Test]
    public void Span_ReadsWell()
    {
        Assert.That(Graveyard.Span(TimeSpan.FromSeconds(20)), Is.EqualTo("less than a minute"));
        Assert.That(Graveyard.Span(TimeSpan.FromMinutes(1)), Is.EqualTo("1 minute"));
        Assert.That(Graveyard.Span(TimeSpan.FromMinutes(150)), Is.EqualTo("2 hours, 30 min"));
        Assert.That(Graveyard.Span(TimeSpan.FromHours(49)), Is.EqualTo("2 days, 1 hour"));
    }

    [Test]
    public void Clean_KeepsTheLinesWhole()
    {
        Assert.That(Hardcore.Clean("a|b;c~d\ne"), Is.EqualTo("a/b,c-d e"));
        Assert.That(Hardcore.Clean(null), Is.EqualTo(""));
    }

    [Test]
    public void Achievements_HardcoreOnly()
    {
        var hc = Achievements.All.Where(d => d.HC).ToList();
        Assert.That(hc.Count, Is.GreaterThanOrEqualTo(8));
        Assert.That(hc.All(d => d.Cat == "Hardcore"), Is.True);
        Assert.That(Achievements.Categories, Does.Contain("Hardcore"));
        Assert.That(hc.Any(d => d.Title == "the Deathless" && d.Dye == 153), Is.True);
        Assert.That(hc.All(d => d.BotLevel == 0), Is.True, "no bot wears a Hardcore title it didn't earn");
        Assert.That(CharacterStyle.DyeInfo(152).Name, Is.EqualTo("Grave Ash"));
        Assert.That(CharacterStyle.DyeCatalog.Any(d => d.Color is 152 or 153), Is.False, "never in loot");
    }
}
