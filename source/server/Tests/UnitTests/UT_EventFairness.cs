using System;
using System.IO;
using System.Linq;
using System.Numerics;
using System.Reflection;
using System.Text;
using DOL.GS.DynamicEvents;
using Newtonsoft.Json;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>Events challenging but fair (owner 2026-12-03, the Dergan Island hold: "There were so many that came along
/// with the island's usual spawns"): the place's own monsters held off the event's ground, swarm waves many and weak,
/// the one kept alive in a siege tougher.</summary>
[TestFixture]
public class UT_EventFairness
{
    [Test]
    public void TheOneKeptAlive_ThreeTimesFiveInASiege()
    {
        Assert.That(StageRuntime.ProtectHealth(10, false), Is.EqualTo(3.0));
        Assert.That(StageRuntime.ProtectHealth(10, true), Is.EqualTo(5.0));
        Assert.That(StageRuntime.ProtectHealth(4, true), Is.EqualTo(4.0));
        Assert.That(StageRuntime.ProtectHealth(0.5, false), Is.EqualTo(1.0));
    }

    [Test]
    public void SwarmsGrowWithTheFightButNeverEndless()
    {
        Assert.That(StageRuntime.SwarmSize(5, false, 4, 0), Is.EqualTo(10), "two for everyone in the fight");
        Assert.That(StageRuntime.SwarmSize(13, true, 4, 0), Is.EqualTo(39), "three in a siege");
        Assert.That(StageRuntime.SwarmSize(1, false, 4, 0), Is.EqualTo(4), "at least the minimum");
        Assert.That(StageRuntime.SwarmSize(20, true, 4, 0), Is.EqualTo(StageRuntime.SwarmCap), "never more than forty standing");
        Assert.That(StageRuntime.SwarmSize(20, true, 4, 30), Is.EqualTo(10));
        Assert.That(StageRuntime.SwarmSize(20, true, 4, 45), Is.EqualTo(0));
        Assert.That(StageRuntime.SwarmHealth, Is.EqualTo(0.1), "a tenth of a green's health (owner 2026-12-04)");
        Assert.That(StageRuntime.SwarmDamage, Is.EqualTo(0.1), "and a tenth of its blow");
    }

    [Test]
    public void EveryHoldThePointStageHasItsSwarm()
    {
        Assembly asm = typeof(StageRuntime).Assembly;
        int n = 0;
        foreach (string res in asm.GetManifestResourceNames().Where(x => x.StartsWith("DynamicEvents.") && x.EndsWith(".json")))
        {
            using var r = new StreamReader(asm.GetManifestResourceStream(res)!, Encoding.UTF8);
            var z = JsonConvert.DeserializeObject<ZoneEventsDef>(r.ReadToEnd());
            foreach (ChainDef c in z.Chains)
                foreach (StageDef s in c.Stages.Where(s => s.Type == "defend" && s.Waves?.Mobs.Count > 0 && s.DurationS >= 150))
                {
                    SwarmDef sw = s.Waves.Swarm;
                    Assert.That(sw, Is.Not.Null, $"{res} {c.Id}/{s.Id}: no swarm");
                    Assert.That(sw.Mob?.Name, Is.Not.Empty, $"{c.Id}/{s.Id}");
                    Assert.That(sw.Mob.Template > 0 || sw.Mob.Model > 0, $"{c.Id}/{s.Id}: a swarmling with no look");
                    Assert.That(sw.EveryN, Is.GreaterThanOrEqualTo(2), "not every wave: when it comes, it's a shock");
                    n++;
                }
        }
        Assert.That(n, Is.GreaterThanOrEqualTo(130));
    }

    [Test]
    public void TheGroundHeld_TheCircleTheWavesAndTheWards()
    {
        Func<double[], Vector3> w = p => new Vector3((float) p[0] * 40, (float) p[1] * 40, 0);
        var defend = new StageDef { Type = "defend", Radius = 70, Waves = new WavesDef { From = { new[] { 10.0, 20.0 }, new[] { 30.0, 40.0 } } } };
        var areas = StageRuntime.HoldAreas(defend, new Vector3(1000, 1000, 0), w);
        Assert.That(areas.Count, Is.EqualTo(3));
        Assert.That(areas[0].units, Is.EqualTo(70 * 40 + 600));
        Assert.That(areas.Skip(1).Select(a => a.at), Is.EqualTo(new[] { new Vector3(400, 800, 0), new Vector3(1200, 1600, 0) }));

        var wards = new StageDef { Type = "wards", Radius = 110, Wards = { new[] { 1.0, 1.0 }, new[] { 2.0, 2.0 }, new[] { 3.0, 3.0 } } };
        Assert.That(StageRuntime.HoldAreas(wards, new Vector3(1, 1, 0), w).Count, Is.EqualTo(4));

        foreach (string moving in new[] { "escort", "intercept", "occupy" })
            Assert.That(StageRuntime.HoldAreas(new StageDef { Type = moving }, new Vector3(1, 1, 0), w), Is.Empty, moving);
        // a gathering is picked among the place's own (owner 2026-12-07, Mushrooms for Mardagh)
        Assert.That(StageRuntime.HoldAreas(new StageDef { Type = "gather", Radius = 60 }, new Vector3(1, 1, 0), w), Is.Empty, "gather");
        var hunt = new StageDef { Type = "boss", Path = { new[] { 1.0, 1.0 }, new[] { 2.0, 2.0 } } };
        Assert.That(StageRuntime.HoldAreas(hunt, new Vector3(1, 1, 0), w), Is.Empty, "a hunt roams");
    }

    [Test]
    public void DerganIslandsHold_FiveTimesASwarmOfRecruitsWavesOffTheSouthCamp()
    {
        Assembly asm = typeof(StageRuntime).Assembly;
        string res = asm.GetManifestResourceNames().Single(n => n == "DynamicEvents.zone200_lough_derg.json");
        using var r = new StreamReader(asm.GetManifestResourceStream(res)!, Encoding.UTF8);
        var z = JsonConvert.DeserializeObject<ZoneEventsDef>(r.ReadToEnd());
        ChainDef c = z.Chains.Single(x => x.Id == "lough_derg_dergan_island_assault");
        StageDef a4 = c.Stages.Single(s => s.Id == "a4");
        Assert.That(c.Manual, Is.True);
        Assert.That(StageRuntime.ProtectHealth(a4.Protect.HealthMult, c.Manual), Is.EqualTo(5.0));
        Assert.That(a4.Waves.Swarm, Is.Not.Null);
        Assert.That(a4.Waves.Swarm.EveryN, Is.EqualTo(3));
        Assert.That(a4.Waves.Swarm.Mob.Name, Is.EqualTo("dergan recruit"));
        Assert.That(a4.Waves.From.Any(f => Math.Abs(f[0] - 1046) < 1 && Math.Abs(f[1] - 1470) < 1), Is.False, "no wave out of the south camp");
        Assert.That(c.KeepResidents, Is.False, "the island's own held off while it runs");
    }
}
