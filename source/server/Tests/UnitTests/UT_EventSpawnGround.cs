using System;
using System.Numerics;
using DOL.GS.DynamicEvents;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>Event spawns round a centre (owner 2026-12-03: the Dergan Island landing's siabra marksmen "still spawned in
/// the air and not coming down"): on the ground, wherever the ground is - lower down a slope, or the shore by open water -
/// and on an upper floor only round a centre that is on one.</summary>
[TestFixture]
public class UT_EventSpawnGround
{
    static Func<double> Seq(params double[] v)
    {
        int i = 0;
        return () => v[i++ % v.Length];
    }

    // a beach: level at 4960 east of x 0, falling 1 unit per unit west of it - a navmesh floor everywhere on land,
    // none at all over the lake (x < -800)
    static Vector3 Beach(Vector3 p)
    {
        if (p.X < -800)
            return p;                                   // (no floor found: Snap hands the spot back)
        return new Vector3(p.X, p.Y, p.X >= 0 ? 4960 : 4960 + p.X);
    }

    [Test]
    public void DownASlope_OnTheGroundNotAtTheCentresHeight()
    {
        var c = new Vector3(0, 0, 4960);
        for (int k = 0; k < 50; k++)
        {
            var rnd = new Random(k);
            Vector3 s = ChainRuntime.AroundOn(c, 700, Beach, rnd.NextDouble, true);
            Assert.That(s.Z, Is.EqualTo(Beach(s).Z).Within(0.01), $"spot {s}: in the air");
        }
    }

    [Test]
    public void OverOpenWater_TriesAgain()
    {
        var c = new Vector3(-600, 0, 4360);
        // first pick: far west, over the lake (angle pi, full distance); then one on the shore
        Vector3 s = ChainRuntime.AroundOn(c, 700, Beach, Seq(0.5, 1.0, 0.0, 0.25), true);
        Assert.That(s.X, Is.GreaterThanOrEqualTo(-800), "not over the water");
        Assert.That(s.Z, Is.EqualTo(Beach(s).Z).Within(0.01));
    }

    [Test]
    public void NoGroundAnywhereNear_TheCentre()
    {
        var c = new Vector3(-600, 0, 4360);
        Vector3 s = ChainRuntime.AroundOn(c, 700, Beach, Seq(0.5, 1.0), true);
        Assert.That(s, Is.EqualTo(Beach(c)));
    }

    [Test]
    public void ARoofIsNotTheGround_TriesAgain()
    {
        // (owner 2026-12-03, the Dergan War Bands: curmudgeons "floating" over their camp - the navmesh's roofs of the
        // lean-to and the barracks were nearer the centre's height than the ground beside them)
        var c = new Vector3(0, 0, 5650);                // (the centre on the ground)
        Func<Vector3, Vector3> camp = p => new Vector3(p.X, p.Y, p.X > 0 ? 5880 : 5650);   // a roof east of x 0
        Func<Vector3, bool> perched = s => s.Z > 5700;
        for (int k = 0; k < 30; k++)
        {
            Vector3 s = ChainRuntime.AroundOn(c, 700, camp, new Random(k).NextDouble, true, perched);
            Assert.That(s.Z, Is.EqualTo(5650f).Within(0.01), $"spot {s}: on the roof");
        }
    }

    [Test]
    public void PerchedWhenTheGroundIsWellUnderItOrBesideIt()
    {
        Assert.That(ChainRuntime.IsPerched(5880, 5650, new float?[] { 5880, 5880, 5880, 5880 }), Is.True, "ground under the roof");
        Assert.That(ChainRuntime.IsPerched(5880, 5880, new float?[] { 5880, 5650, null, 5880 }), Is.True, "the roof's edge");
        Assert.That(ChainRuntime.IsPerched(5880, 5880, new float?[] { 5820, 5840, null, 5900 }), Is.False, "a slope");
        Assert.That(ChainRuntime.IsPerched(5880, null, new float?[] { null, null, null, null }), Is.False, "nothing found round it");
    }

    [Test]
    public void RoundAnUpperFloor_OnThatFloor()
    {
        // the town hall: its floor 92 units (2.3 m) over the ground the navmesh has
        Func<Vector3, Vector3> ground = p => new Vector3(p.X, p.Y, 4000);
        var c = new Vector3(0, 0, 4092);
        Vector3 s = ChainRuntime.AroundOn(c, 300, ground, new Random(3).NextDouble, true);
        Assert.That(s.Z, Is.EqualTo(4092f));
    }

    [Test]
    public void NoNavmesh_JustASpotRoundIt()
    {
        var c = new Vector3(100, 100, 3000);
        Vector3 s = ChainRuntime.AroundOn(c, 300, p => throw new InvalidOperationException("no navmesh to ask"), new Random(5).NextDouble, false);
        Assert.That(Vector2.Distance(new Vector2(s.X, s.Y), new Vector2(c.X, c.Y)), Is.LessThanOrEqualTo(300.5f));
        Assert.That(s.Z, Is.EqualTo(3000f));
    }
}
