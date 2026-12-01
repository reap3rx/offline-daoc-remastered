using System;
using System.Reflection;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>World difficulty (WorldDifficulty.cs - 2026-11-30): Story is the world as it always was (every multiplier
/// neutral), and each level up is at least as hard as the one below - and pays at least as much gold and loot.</summary>
[TestFixture]
public class UT_WorldDifficulty
{
    private int _saved;
    [SetUp] public void Save() => _saved = WorldDifficulty.Level;
    [TearDown] public void Restore() => WorldDifficulty.Level = _saved;

    private static Array Arr(string name) =>
        (Array) typeof(WorldDifficulty).GetField(name, BindingFlags.NonPublic | BindingFlags.Static)!.GetValue(null)!;

    private static double At(string name, int i) => Convert.ToDouble(Arr(name).GetValue(i));

    [Test]
    public void Story_IsTheWorldAsItWas()
    {
        WorldDifficulty.Level = WorldDifficulty.Story;
        Assert.That(WorldDifficulty.Bite(null), Is.EqualTo(1.0));
        Assert.That(WorldDifficulty.Toughness(null), Is.EqualTo(1.0));
        Assert.That(WorldDifficulty.AggroMult, Is.EqualTo(1.0));
        Assert.That(WorldDifficulty.AssistMult, Is.EqualTo(1.0));
        Assert.That(WorldDifficulty.WindupMult, Is.EqualTo(1.0));
        Assert.That(WorldDifficulty.MoveBonus, Is.EqualTo(0));
        Assert.That(WorldDifficulty.SpecialMult, Is.EqualTo(1.0));
        Assert.That(WorldDifficulty.WindowMult, Is.EqualTo(1.0));
        Assert.That(WorldDifficulty.EventSooner, Is.EqualTo(1.0));
        Assert.That(WorldDifficulty.EventTough, Is.EqualTo(1.0));
        Assert.That(WorldDifficulty.BotRead, Is.EqualTo(1.0));
        Assert.That(WorldDifficulty.LootRolls, Is.EqualTo(0));
        Assert.That(WorldDifficulty.Gold(null), Is.EqualTo(1.0));
        Assert.That(WorldDifficulty.Respawn(null), Is.EqualTo(1.0));
        Assert.That(At("StyleProcBy", 0), Is.EqualTo(0.0));
        Assert.That(At("ReinforceBy", 0), Is.EqualTo(0.0));
        Assert.That(At("SwingBy", 0), Is.EqualTo(1.0));
        Assert.That(At("RespawnBy", 0), Is.EqualTo(1.0));
    }

    [TestCase("BiteBy", true)] [TestCase("ToughBy", true)] [TestCase("AggroBy", true)] [TestCase("AssistBy", true)]
    [TestCase("MoveBonusBy", true)] [TestCase("SpecialBy", true)] [TestCase("StyleProcBy", true)] [TestCase("ReinforceBy", true)]
    [TestCase("EventToughBy", true)] [TestCase("BotReadBy", true)] [TestCase("GoldBy", true)] [TestCase("LootRollsBy", true)]
    [TestCase("SwingBy", false)] [TestCase("WindupBy", false)] [TestCase("RespawnBy", false)] [TestCase("WindowBy", false)]
    [TestCase("EventSoonerBy", false)] [TestCase("SoloReserveBy", false)]
    public void EachLevel_AtLeastAsHardAsTheLast(string field, bool rising)
    {
        Assert.That(Arr(field).Length, Is.EqualTo(4), field);
        for (int i = 1; i < 4; i++)
        {
            if (rising) Assert.That(At(field, i), Is.GreaterThanOrEqualTo(At(field, i - 1)), $"{field}[{i}]");
            else Assert.That(At(field, i), Is.LessThanOrEqualTo(At(field, i - 1)), $"{field}[{i}]");
        }
        Assert.That(At(field, 3), Is.Not.EqualTo(At(field, 0)), $"{field}: Legendary changes nothing");
    }

    [Test]
    public void Legendary_StaysFair()
    {
        WorldDifficulty.Level = WorldDifficulty.Legendary;
        Assert.That(WorldDifficulty.Bite(null), Is.LessThanOrEqualTo(2.0), "monsters no more than double damage");
        Assert.That(WorldDifficulty.WindowMult, Is.GreaterThanOrEqualTo(0.6), "defence windows stay usable");
        Assert.That(At("SwingBy", 3), Is.GreaterThanOrEqualTo(0.75));
        Assert.That(WorldDifficulty.SoloReserve, Is.GreaterThan(0.1), "some bots still roam solo");
    }

    [Test]
    public void OutOfRangeLevels_Clamp()
    {
        WorldDifficulty.Level = 9;
        Assert.That(WorldDifficulty.Bite(null), Is.EqualTo(At("BiteBy", 3)));
        WorldDifficulty.Level = -2;
        Assert.That(WorldDifficulty.Bite(null), Is.EqualTo(1.0));
    }

    [Test]
    public void NoExtraExperience()
    {
        // XP must not scale: the class exposes no XP multiplier at all.
        foreach (var m in typeof(WorldDifficulty).GetMembers(BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static))
            Assert.That(m.Name.IndexOf("Xp", StringComparison.OrdinalIgnoreCase) < 0 && m.Name.IndexOf("Experience", StringComparison.OrdinalIgnoreCase) < 0, Is.True, m.Name);
    }

    [Test]
    public void Names_FourLevels()
    {
        Assert.That(WorldDifficulty.Names, Is.EqualTo(new[] { "Story", "Veteran", "Heroic", "Legendary" }));
        Assert.That(WorldDifficulty.Blurbs.Length, Is.EqualTo(4));
    }
}
