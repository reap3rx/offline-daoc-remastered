using System.Collections.Generic;
using System.Linq;
using DOL.GS;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>The Caliburn's brands (2026-12-24).</summary>
[TestFixture]
public class UT_Brands
{
    private static readonly List<(Brand, int)> Bare = new();

    [Test]
    public void NoTwoSpellsShareALevel()
    {
        // (the client calls a spell by its line and level)
        var at = Brands.Book.SelectMany(b => b.At).Append(Brands.DischargeAt).ToList();
        Assert.That(at.Distinct().Count(), Is.EqualTo(at.Count));
        Assert.That(at.Max(), Is.LessThanOrEqualTo(50));
        var ids = Brands.Book.SelectMany(b => Enumerable.Range(0, b.At.Length).Select(r => Brands.IdOf(b.Magic, r))).ToList();
        Assert.That(ids.Distinct().Count(), Is.EqualTo(ids.Count));
        Assert.That(ids.Max(), Is.LessThan(Brands.DischargeId));
    }

    [Test]
    public void OneMagicThenTwo()
    {
        var one = Brands.With(Bare, Brand.Flame, 3, 29);
        Assert.That(Brands.With(one, Brand.Stone, 3, 29).Select(h => h.Magic), Is.EqualTo(new[] { Brand.Stone }));
        var two = Brands.With(one, Brand.Stone, 3, 30);
        Assert.That(two.Select(h => h.Magic), Is.EqualTo(new[] { Brand.Flame, Brand.Stone }));
        Assert.That(Brands.With(two, Brand.Frost, 3, 30).Select(h => h.Magic), Is.EqualTo(new[] { Brand.Stone, Brand.Frost }), "the older gives way");
    }

    [Test]
    public void TheSameAgainIsRenewedNotPiledUp()
    {
        var one = Brands.With(Bare, Brand.Flame, 4, 50);
        Assert.That(Brands.With(one, Brand.Flame, 4, 50), Is.EqualTo(new[] { (Brand.Flame, 4) }));
        Assert.That(Brands.With(one, Brand.Flame, 2, 50), Is.EqualTo(new[] { (Brand.Flame, 4) }), "a shorter one takes nothing away");
    }

    [Test]
    public void ItIsAnAlbionClassForThreeRacesAndBots()
    {
        Assert.That(new DOL.GS.PlayerClass.ClassCaliburn().EligibleRaces.Count, Is.EqualTo(3));
        Assert.That(BotSpec.GetSpec(eCharacterClass.Caliburn), Is.InstanceOf<CaliburnBotSpec>());
        Assert.That(GlobalConstants.STARTING_CLASSES_DICT[eRealm.Albion], Does.Contain(eCharacterClass.Caliburn));
        Assert.That(Brands.IsOn(null), Is.False);
    }
}
