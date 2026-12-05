using DOL.GS.DynamicEvents;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>Defend stages that can be won (owner 2026-12-03: the Hill War's water-bearer - "maybe 6 to 9 spraggons showed
/// up ... None of us were able to get any of the aggro off of the NPC and she just died so quickly").</summary>
[TestFixture]
public class UT_EventDefend
{
    [Test]
    public void AWaveNeverPilesUpPastAWaveAndAHalf()
    {
        // the Hill War: two a wave, three people there
        Assert.That(StageRuntime.WaveSize(2, 3, 0), Is.EqualTo(2), "a fresh wave");
        Assert.That(StageRuntime.WaveSize(2, 3, 2), Is.EqualTo(1), "two still up: one more, three at most");
        Assert.That(StageRuntime.WaveSize(2, 3, 3), Is.EqualTo(0), "three up: the wave waits");
        Assert.That(StageRuntime.WaveSize(2, 3, 9), Is.EqualTo(0), "leftovers count as standing");
        // a crowd: eight people bring three more a wave, still a wave and a half at most
        Assert.That(StageRuntime.WaveSize(2, 8, 0), Is.EqualTo(5));
        Assert.That(StageRuntime.WaveSize(2, 8, 5), Is.EqualTo(3));
        Assert.That(StageRuntime.WaveSize(2, 8, 8), Is.EqualTo(0));
        Assert.That(StageRuntime.WaveSize(0, 1, 0), Is.EqualTo(1), "a wave is at least one");
    }

    [Test]
    public void TheOneProtectedIsOnlyALightMark() =>
        Assert.That(EventMobBrain.GoalAggro, Is.LessThanOrEqualTo(5), "any defender's blow outweighs it");
}
