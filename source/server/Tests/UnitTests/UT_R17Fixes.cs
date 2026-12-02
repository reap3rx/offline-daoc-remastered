using System;
using System.Linq;
using DOL.GS;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>Bugs-doc fixes of 2026-12-02: monsters keep their places around an action player (FreeBearing), and one
/// look is one look however many model numbers draw it (LookKeys).</summary>
[TestFixture]
public class UT_R17Fixes
{
    static double Deg(double r) => r * 180 / Math.PI;
    static double Rad(double d) => d * Math.PI / 180;

    [Test]
    public void FreeBearing_KeepsAwayFromTakenPlaces()
    {
        double step = Rad(60);
        Assert.That(ActionCombat.FreeBearing(Rad(20), Array.Empty<double>(), step), Is.EqualTo(Rad(20)).Within(1e-9), "alone: where it is");
        double b = ActionCombat.FreeBearing(Rad(20), new[] { 0.0 }, step);
        Assert.That(Deg(b), Is.EqualTo(60).Within(1e-6), "beside the one there, a step away, on its own side");
        double c = ActionCombat.FreeBearing(Rad(-15), new[] { 0.0 }, step);
        Assert.That(Deg(c), Is.EqualTo(-60).Within(1e-6));
        double d = ActionCombat.FreeBearing(Rad(170), new[] { Rad(180), Rad(-120) }, step);
        Assert.That(Math.Abs(Deg(d) - 120), Is.LessThan(1e-6), "across the back of the circle too");
    }

    [Test]
    public void FreeBearing_FullRing_TakesTheWidestGap()
    {
        double step = Rad(60);
        var taken = Enumerable.Range(0, 6).Select(i => Rad(i * 60)).ToArray();
        double b = ActionCombat.FreeBearing(Rad(10), taken.Take(5), step);
        Assert.That(Deg(b), Is.EqualTo(-60).Within(1e-6), "the one free place");
        double c = ActionCombat.FreeBearing(Rad(10), taken, Rad(51.4));
        Assert.That(double.IsNaN(c), Is.False);
    }

    [Test]
    public void LookKeys_AlikeModelsAreOneLook()
    {
        // armor.json: 134 draws exactly what 74 does (a studded vest), 135 what 75 does (leather legs)
        Assert.That(LookKeys.Canon(25, 134), Is.EqualTo(74));
        Assert.That(LookKeys.Same(25, 134, 0, 25, 74, 1), Is.True, "a torso's extension 0 is mesh 1");
        Assert.That(LookKeys.Same(25, 74, 4, 25, 74, 1), Is.False, "extension 4 is the torso with pauldrons");
        Assert.That(LookKeys.Same(27, 135, 3, 27, 75, 0), Is.True, "only a torso's extension counts");
        Assert.That(LookKeys.Canon(25, 999999), Is.EqualTo(999999), "a model the client doesn't know: itself");
    }
}
