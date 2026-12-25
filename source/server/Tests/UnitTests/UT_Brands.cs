using System.Collections.Generic;
using System.Linq;
using DOL.GS;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>The Caliburn's brands (2026-12-24; slots and turns 2026-12-25).</summary>
[TestFixture]
public class UT_Brands
{
    [Test]
    public void NoTwoSpellsShareALevel()
    {
        // (the client calls a spell by its line and level)
        var at = Brands.Book.SelectMany(b => b.At).Append(Brands.DischargeAt).Concat(Brands.MantleAt).ToList();
        Assert.That(at.Distinct().Count(), Is.EqualTo(at.Count));
        Assert.That(at.Max(), Is.LessThanOrEqualTo(50));
        var ids = Brands.Book.SelectMany(b => Enumerable.Range(0, b.At.Length).Select(r => Brands.IdOf(b.Magic, r)))
            .Concat(new[] { Brands.DischargeId, Brands.FrostSnare, Brands.FrostRoot }).Concat(Enumerable.Range(Brands.MantleId, 4)).ToList();
        Assert.That(ids.Distinct().Count(), Is.EqualTo(ids.Count));
    }

    [Test]
    public void SlotsComeAtFifteenThirtyAndFortyFive() =>
        Assert.That(new[] { 1, 14, 15, 29, 30, 44, 45, 50 }.Select(Brands.SlotsFor), Is.EqualTo(new[] { 1, 1, 2, 2, 3, 3, 4, 4 }));

    private static (List<Brand> Given, Brands.Slot[] Left) Play(int slots, params Brand[] laid)
    {
        var s = new Brands.Slot[slots];
        int next = 0;
        foreach (Brand b in laid)
        {
            bool bare = Brands.Up(s, next) < 0;
            int at = Brands.Place(s, next);
            s[at] = new Brands.Slot(b, 0, Brands.Blows);
            if (bare)
                next = at;
        }
        var given = new List<Brand>();
        for (int up; (up = Brands.Up(s, next)) >= 0; next = (up + 1) % slots)
        {
            given.Add(s[up].Magic);
            s[up].Left--;
        }
        return (given, s);
    }

    [Test]
    public void TheSlotsTakeTurns()
    {
        Assert.That(Play(2, Brand.Stone, Brand.Flame).Given, Is.EqualTo(new[] { Brand.Stone, Brand.Flame, Brand.Stone, Brand.Flame }));
        Assert.That(Play(2, Brand.Stone, Brand.Stone).Given, Is.EqualTo(Enumerable.Repeat(Brand.Stone, 4)));
        Assert.That(Play(4, Brand.Stone, Brand.Flame, Brand.Frost).Given,
            Is.EqualTo(new[] { Brand.Stone, Brand.Flame, Brand.Frost, Brand.Stone, Brand.Flame, Brand.Frost }), "an empty slot is passed over");
        Assert.That(Play(1, Brand.Stone, Brand.Flame).Given, Is.EqualTo(new[] { Brand.Flame, Brand.Flame }), "one slot: the new one takes it");
    }

    [Test]
    public void ANewBrandGoesToTheEmptyThenTheNearlySpentThenTheNextUp()
    {
        Brands.Slot S(Brand b, int left) => new(b, 0, left);
        Assert.That(Brands.Place(new[] { S(Brand.Stone, 1), S(Brand.Flame, 2), S(Brand.None, 0) }, 0), Is.EqualTo(2));
        Assert.That(Brands.Place(new[] { S(Brand.Stone, 2), S(Brand.Flame, 1), S(Brand.Frost, 2) }, 2), Is.EqualTo(1));
        Assert.That(Brands.Place(new[] { S(Brand.Stone, 2), S(Brand.Flame, 2), S(Brand.Frost, 2) }, 1), Is.EqualTo(1));
        Assert.That(Brands.Place(new Brands.Slot[3], 2), Is.EqualTo(0));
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
