using System.Linq;
using DOL.GS;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>Midgard's two new classes (2026-12-25): the Hammer-Heir (68) and the Warlock made over (59).</summary>
[TestFixture]
public class UT_MidgardNew
{
    [Test]
    public void NoTwoSpellsOfALineShareALevel()
    {
        foreach (var line in Chambers.Hexes.GroupBy(h => h.Line))
        {
            var at = line.SelectMany(h => h.At).ToList();
            Assert.That(at.Distinct().Count(), Is.EqualTo(at.Count), line.Key);
        }
        var songs = Chambers.Omens.Select(o => o.At).Concat(new[] { 1, 4, 12, 21, 30, 41 }).ToList();
        Assert.That(songs.Distinct().Count(), Is.EqualTo(songs.Count));
        Assert.That(Hammers.Deeds.Select(d => d.At).Distinct().Count(), Is.EqualTo(Hammers.Deeds.Length));
    }

    [Test]
    public void AHexIsKnownByItsId()
    {
        for (int x = 0; x < Chambers.Hexes.Length; x++)
            for (int r = 0; r < Chambers.Hexes[x].At.Length; r++)
            {
                Assert.That(Chambers.Read(Chambers.IdOf((Hex) x, r)), Is.EqualTo(((Hex) x, r)));
                Assert.That(Chambers.Read(Chambers.IdOf((Hex) x, r) + Chambers.BotTwin), Is.EqualTo(((Hex) x, r)));
            }
        Assert.That(Chambers.IdOf(Hex.Dread, 19), Is.LessThan(Chambers.LooseId));
    }

    [Test]
    public void AnOmenComeTrueIsWorthWaitingFor()
    {
        Assert.That(Chambers.TrueFactor(1), Is.GreaterThanOrEqualTo(1.5));
        Assert.That(Chambers.TrueFactor(50), Is.EqualTo(2.2).Within(0.001));
        Assert.That(Chambers.ChambersFor(1), Is.EqualTo(1));
        Assert.That(Chambers.ChambersFor(10), Is.EqualTo(2));
        Assert.That(Chambers.ChambersFor(22), Is.EqualTo(3));
        Assert.That(Chambers.IsTrue(Omen.Strikes, null), Is.False);
        foreach (Hex x in System.Enum.GetValues<Hex>())
            Assert.That(Chambers.DamageAt(x, 40), Is.GreaterThan(Chambers.DamageAt(x, 20)));
    }

    [Test]
    public void TheHammerGrowsWithItsHeatAndItsCraft()
    {
        Assert.That(Hammers.Hot(0), Is.EqualTo(1));
        Assert.That(Hammers.Hot(9), Is.EqualTo(Hammers.Hot(Hammers.HeatMax)));
        foreach (var f in new System.Func<int, double>[] { Hammers.ThrowShare, Hammers.RecallShare, Hammers.LeapShare, Hammers.RingShare, Hammers.LongShare })
            Assert.That(f(50), Is.GreaterThan(f(1)));
        Assert.That(Hammers.HandFactor(null), Is.EqualTo(1));
        Assert.That(Hammers.IsOut(null), Is.False);
    }

    [Test]
    public void BothAreMidgardClassesForPlayersAndBots()
    {
        Assert.That(new DOL.GS.PlayerClass.ClassWarlock().EligibleRaces.Count, Is.EqualTo(3));
        Assert.That(new DOL.GS.PlayerClass.ClassHammerHeir().EligibleRaces.Count, Is.EqualTo(3));
        Assert.That(BotSpec.GetSpec(eCharacterClass.HammerHeir), Is.InstanceOf<HammerHeirBotSpec>());
        Assert.That(BotSpec.GetSpec(eCharacterClass.Warlock), Is.InstanceOf<WarlockBotSpec>());
        Assert.That(GlobalConstants.STARTING_CLASSES_DICT[eRealm.Midgard], Does.Contain(eCharacterClass.HammerHeir));
        Assert.That(GlobalConstants.STARTING_CLASSES_DICT[eRealm.Midgard], Does.Contain(eCharacterClass.Warlock));
    }
}
