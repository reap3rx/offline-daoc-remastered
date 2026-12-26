using System.Linq;
using DOL.GS;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>The Banneret, class 64: the King made over (2026-12-25).</summary>
[TestFixture]
public class UT_Banneret
{
    [Test]
    public void NoTwoSpellsOfALineShareALevel()
    {
        var court = Banneret.Calls.Select(c => c.At).Concat(Banneret.Knight.Select(k => k.At)).ToList();
        Assert.That(court.Distinct().Count(), Is.EqualTo(court.Count));
        var command = Banneret.Decrees.Select(d => d.At).Concat(new[] { 4, 16, 24, 34, 44 }).ToList();
        Assert.That(command.Distinct().Count(), Is.EqualTo(command.Count));
        Assert.That(court.Concat(command).Max(), Is.LessThanOrEqualTo(50));
    }

    [Test]
    public void EveryPartGrowsWithItsLine()
    {
        foreach (var f in new System.Func<int, double>[] { Banneret.WarShare, Banneret.WallShare, Banneret.MercyShare, Banneret.FlightShare, Banneret.ChargeShare, Banneret.ShieldsShare, Banneret.PrayerShare })
        {
            Assert.That(f(50), Is.GreaterThan(f(25)));
            Assert.That(f(25), Is.GreaterThan(f(1)));
        }
        Assert.That(Banneret.WallShare(50) + Banneret.ShieldsShare(50), Is.LessThan(0.5), "nobody stands behind him unhurt");
    }

    [Test]
    public void ItIsAnAlbionClassForThreeRacesAndBots()
    {
        Assert.That(new DOL.GS.PlayerClass.ClassBanneret().EligibleRaces.Count, Is.EqualTo(3));
        Assert.That(BotSpec.GetSpec(eCharacterClass.King), Is.InstanceOf<BanneretBotSpec>());
        Assert.That(GlobalConstants.STARTING_CLASSES_DICT[eRealm.Albion], Does.Contain(eCharacterClass.King));
        Assert.That(Banneret.IsOn(null), Is.False);
        Assert.That(Banneret.Factor(null, null, 100), Is.EqualTo(1));
    }

    [Test]
    public void ABotsKnightKeepsHisName() =>
        Assert.That(RoyalRetinue.NameFor("Edric", eGender.Male), Is.EqualTo(RoyalRetinue.NameFor("Edric", eGender.Male)));
}
