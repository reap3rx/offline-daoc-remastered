using DOL.GS.DynamicEvents;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>Hardcore bots staying alive, and event adds as a challenge rather than a flood (owner 2026-12-02).</summary>
[TestFixture]
public class UT_HardcoreBots
{
    [Test]
    public void EventAdds_OnePerPersonPastFour_CappedAtThree()
    {
        int[] want = { 0, 0, 0, 0, 0, 1, 2, 3, 3, 3, 3 };
        for (int people = 0; people < want.Length; people++)
            Assert.That(StageRuntime.AddsFor(people), Is.EqualTo(want[people]), $"{people} engaged");
        Assert.That(StageRuntime.AddsFor(40), Is.EqualTo(3));
    }

    [Test]
    public void SoloPulls_GreenOnly_BlueFromTenWhenRestedAndAlone()
    {
        Assert.That(HardcoreBotPolicy.SoloMayPull(1, 1, ConColor.YELLOW, 100, false), Is.True, "level 1: its own level (no greens exist)");
        Assert.That(HardcoreBotPolicy.SoloMayPull(1, 2, ConColor.ORANGE, 100, false), Is.False);
        Assert.That(HardcoreBotPolicy.SoloMayPull(3, 2, ConColor.BLUE, 100, false), Is.True, "young: below itself");
        Assert.That(HardcoreBotPolicy.SoloMayPull(3, 3, ConColor.YELLOW, 100, false), Is.False);
        Assert.That(HardcoreBotPolicy.SoloMayPull(7, 5, ConColor.GREEN, 50, true), Is.True, "a green, always");
        Assert.That(HardcoreBotPolicy.SoloMayPull(7, 6, ConColor.BLUE, 100, false), Is.False, "no blue under 10");
        Assert.That(HardcoreBotPolicy.SoloMayPull(12, 11, ConColor.BLUE, 100, false), Is.True);
        Assert.That(HardcoreBotPolicy.SoloMayPull(12, 11, ConColor.BLUE, 80, false), Is.False, "not rested");
        Assert.That(HardcoreBotPolicy.SoloMayPull(12, 11, ConColor.BLUE, 100, true), Is.False, "something else near");
        Assert.That(HardcoreBotPolicy.SoloMayPull(12, 12, ConColor.YELLOW, 100, false), Is.False);
        Assert.That(HardcoreBotPolicy.SoloCampCeiling(1), Is.EqualTo(ConColor.YELLOW));
        Assert.That(HardcoreBotPolicy.SoloCampCeiling(4), Is.EqualTo(ConColor.BLUE));
        Assert.That(HardcoreBotPolicy.SoloCampCeiling(20), Is.EqualTo(ConColor.GREEN));
    }

    [Test]
    public void Running_WhenLosing()
    {
        Assert.That(HardcoreBotPolicy.ShouldRun(90, 1, (int)ConColor.GREEN), Is.False);
        Assert.That(HardcoreBotPolicy.ShouldRun(25, 1, (int)ConColor.GREEN), Is.True, "very low");
        Assert.That(HardcoreBotPolicy.ShouldRun(50, 1, (int)ConColor.BLUE), Is.False, "one easy foe at half: fight on");
        Assert.That(HardcoreBotPolicy.ShouldRun(50, 2, (int)ConColor.GREEN), Is.True, "an add joined");
        Assert.That(HardcoreBotPolicy.ShouldRun(55, 1, (int)ConColor.YELLOW), Is.True, "a hard one");
        Assert.That(HardcoreBotPolicy.ShouldRun(80, 3, (int)ConColor.GREEN), Is.True, "three on it");
        Assert.That(HardcoreBotPolicy.ShouldRun(10, 0, (int)ConColor.GREEN), Is.False, "nothing on it");
    }

    [Test]
    public void EventLevels_HardcoreNeedsTheEventsOwnLowest()
    {
        Assert.That(HardcoreBotPolicy.EventLevelOk(1, 3, false), Is.True);
        Assert.That(HardcoreBotPolicy.EventLevelOk(1, 3, true), Is.False);
        Assert.That(HardcoreBotPolicy.EventLevelOk(3, 3, true), Is.True);
    }
}
