using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text;
using DOL.GS;
using DOL.GS.StoryQuests;
using Newtonsoft.Json.Linq;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>Zone props (the quest and event quality pass, 2026-12-02): the sets lay out the same way every time, stay in
/// their camp, use only the client's own world objects, and every zone file names sets that exist.</summary>
[TestFixture]
public class UT_ZoneProps
{
    [Test]
    public void EverySetLaysOutTheSameWayInsideItsCamp()
    {
        foreach (string set in ZoneProps.SetNames)
            foreach (int r in new[] { 150, 500, 1750 })
            {
                var a = ZoneProps.Layout(set, r, ZoneProps.Seed("camp"));
                var b = ZoneProps.Layout(set, r, ZoneProps.Seed("camp"));
                Assert.That(a, Is.Not.Empty, set);
                Assert.That(a, Is.EqualTo(b), set + ": the same site, the same layout");
                foreach (var p in a)
                {
                    Assert.That(ZoneProps.Models, Does.Contain(p.Model), $"{set}: model {p.Model}");
                    Assert.That(Math.Sqrt((double) p.Dx * p.Dx + (double) p.Dy * p.Dy), Is.LessThanOrEqualTo(1002), $"{set} r {r}: {p.Name} too far out");
                    Assert.That(p.Heading, Is.LessThan(4096));
                    Assert.That(p.Name, Is.Not.EqualTo("something"), $"{set}: model {p.Model} has no name");
                }
            }
    }

    [Test]
    public void TentsDontStandInEachOther()
    {
        foreach (string set in ZoneProps.SetNames)
        {
            var tents = ZoneProps.Layout(set, 600, 7).Where(p => p.Name == "tent").ToList();
            for (int i = 0; i < tents.Count; i++)
                for (int j = i + 1; j < tents.Count; j++)
                {
                    double d = Math.Sqrt(Math.Pow(tents[i].Dx - tents[j].Dx, 2) + Math.Pow(tents[i].Dy - tents[j].Dy, 2));
                    Assert.That(d, Is.GreaterThan(150), $"{set}: two tents {d:0} apart");
                }
        }
    }

    // level, dry ground (owner 2026-12-03: camps on hillsides, never in water)

    [Test]
    public void ACampOnAHillsideMovesUpOntoTheTop()
    {
        ZoneProps.GroundAt hill = (x, y) => y < 600 ? y * 0.4 : 240;          // a 22-degree slope up to a flat top
        var (cx, cy, moved, level) = ZoneProps.CampCentre(hill, 0, 0, 1200, "outlaws");
        Assert.That(moved && level, $"stayed at {cx:0},{cy:0}");
        Assert.That(ZoneProps.Steepness(hill, cx, cy, 300), Is.LessThanOrEqualTo(0.17));
        Assert.That(cy, Is.GreaterThan(600));
    }

    [Test]
    public void LevelGroundStaysPut()
    {
        ZoneProps.GroundAt flat = (_, _) => 100;
        Assert.That(ZoneProps.CampCentre(flat, 500, 700, 600, "bandits"), Is.EqualTo((500.0, 700.0, false, true)));
        Assert.That(ZoneProps.LevelSpot(flat, 10, 20, 130, 0.17, 240, 60), Is.EqualTo(((double, double)?) (10.0, 20.0)));
    }

    [Test]
    public void NothingStandsInWater()
    {
        ZoneProps.GroundAt shore = (x, _) => x < 0 ? null : 100;             // water to the west
        var spot = ZoneProps.LevelSpot(shore, -50, 0, 130, 0.17, 240, 60);
        Assert.That(spot, Is.Not.Null);
        Assert.That(spot!.Value.X, Is.GreaterThanOrEqualTo(130), "the whole tent on dry land");
        Assert.That(ZoneProps.LevelSpot((_, _) => null, 0, 0, 40, 0.3, 240, 60), Is.Null, "all water: left out");
    }

    [Test]
    public void TentsAreFussierThanStones()
    {
        var tent = ZoneProps.Fit(ZoneProps.TentRefugee);
        var stone = ZoneProps.Fit(ZoneProps.StoneA);
        Assert.That(tent.MaxSlope, Is.LessThan(stone.MaxSlope));
        Assert.That(tent.Footprint, Is.GreaterThan(stone.Footprint));
    }

    [Test]
    public void SeedsAreStable() =>
        Assert.That(ZoneProps.Seed("youth_camp_north"), Is.EqualTo(ZoneProps.Seed("youth_camp_north")).And.Not.EqualTo(ZoneProps.Seed("youth_camp_east")));

    [Test]
    public void ZoneFilesNameSetsThatExist()
    {
        Assembly asm = typeof(ZoneBuilds).Assembly;
        int dressed = 0;
        foreach (string res in asm.GetManifestResourceNames().Where(n => n.StartsWith("ZoneBuilds.") && n.EndsWith(".json")))
        {
            using var s = new StreamReader(asm.GetManifestResourceStream(res)!, Encoding.UTF8);
            var z = JObject.Parse(s.ReadToEnd());
            foreach (JObject site in z["sites"]!.Cast<JObject>())
            {
                string dress = (string) site["dress"];
                if (dress != null)
                {
                    Assert.That(ZoneProps.IsSet(dress), $"{res} {site["id"]}: no prop set '{dress}'");
                    dressed++;
                }
                if ((string) site["kind"] == "scene")
                    Assert.That(site["at"], Is.Not.Null, $"{res} {site["id"]}: a scene needs a place");
                foreach (JArray p in (site["props"] as JArray ?? new JArray()).Cast<JArray>())
                    Assert.That(ZoneProps.Models, Does.Contain((ushort) (int) p[0]), $"{res} {site["id"]}: prop model {p[0]}");
            }
        }
        Assert.That(dressed, Is.GreaterThanOrEqualTo(25), "Lough Derg's camps are dressed");
    }
}
