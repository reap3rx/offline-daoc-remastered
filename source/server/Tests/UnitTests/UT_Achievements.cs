using System.Linq;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>The achievements' list (Achievements.cs - 2026-11-30): sound ids and categories, real dyes, Legendary dyes only
/// for the hardest ones (owner: "Better dyes should be reserved for harder achievements"), and no bot wearing the title of
/// one of those.</summary>
[TestFixture]
public class UT_Achievements
{
    [Test]
    public void Ids_AreUnique_AndCategoriesKnown()
    {
        var ids = Achievements.All.Select(d => d.Id.ToLowerInvariant()).ToList();
        Assert.That(ids.Distinct().Count(), Is.EqualTo(ids.Count));
        foreach (var d in Achievements.All)
        {
            Assert.That(Achievements.Categories, Does.Contain(d.Cat), d.Id);
            Assert.That(d.Goal, Is.GreaterThan(0), d.Id);
            Assert.That(d.Stat != null || !string.IsNullOrEmpty(d.Counter), d.Id + " counts nothing");
            Assert.That(d.Name + d.Desc, Does.Not.Contain("|").And.Not.Contain("~").And.Not.Contain(";"), d.Id);
        }
    }

    [Test]
    public void Dyes_AreRealColours_LegendaryOnlyForTheHardest()
    {
        foreach (var d in Achievements.All.Where(d => d.Dye > 0))
        {
            Assert.That(CharacterStyle.DyeCatalog.Any(c => c.Color == d.Dye) || CharacterStyle.SpecialDyes.Any(c => c.Color == d.Dye),
                d.Id + " gives a dye that isn't in the catalogue");
            if (CharacterStyle.DyeInfo(d.Dye).Tier == 3)
                Assert.That(d.Points, Is.GreaterThanOrEqualTo(40), d.Id + " is too easy for a Legendary dye");
        }
        var legendary = CharacterStyle.DyeCatalog.Where(c => c.Tier == 3).Select(c => c.Color).ToList();
        foreach (int c in legendary)
            Assert.That(Achievements.All.Count(d => d.Dye == c), Is.EqualTo(1), $"Legendary colour {c} should come from one achievement");
    }

    [Test]
    public void Titles_AreUnique_BotsNeverWearTheHardest()
    {
        var titles = Achievements.All.Where(d => d.Title != null).Select(d => d.Title).ToList();
        Assert.That(titles.Distinct().Count(), Is.EqualTo(titles.Count));
        foreach (var d in Achievements.All.Where(d => d.BotLevel > 0))
        {
            Assert.That(d.Title, Is.Not.Null, d.Id);
            Assert.That(d.Dye == 0 || CharacterStyle.DyeInfo(d.Dye).Tier < 3, d.Id + ": a bot would wear a Legendary title");
            Assert.That(d.BotLevel, Is.InRange(20, 50), d.Id);
        }
    }

    [Test]
    public void Meta_IsWorthNoPoints()
    {
        foreach (var d in Achievements.All.Where(d => d.Id.StartsWith("pts")))
            Assert.That(d.Points, Is.EqualTo(0), d.Id);
        long total = Achievements.All.Sum(d => d.Points);
        Assert.That(Achievements.All.Where(d => d.Id.StartsWith("pts")).Max(d => d.Goal), Is.LessThan(total));
    }
}
