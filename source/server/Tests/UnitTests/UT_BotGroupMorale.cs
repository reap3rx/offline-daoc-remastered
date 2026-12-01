using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>A beaten group runs (BotGroupMorale, owner 2026-11-30): when a fight is lost, and when it isn't.</summary>
[TestFixture]
public class UT_BotGroupMorale
{
    [Test]
    public void ConWeight_GrowsWithTheCon()
    {
        Assert.That(BotGroupMorale.ConWeight(0), Is.EqualTo(1.0).Within(1e-9));
        Assert.That(BotGroupMorale.ConWeight(3), Is.GreaterThan(BotGroupMorale.ConWeight(1)));
        Assert.That(BotGroupMorale.ConWeight(-3), Is.LessThan(0.5));
        Assert.That(BotGroupMorale.ConWeight(9), Is.EqualTo(BotGroupMorale.ConWeight(3)));
    }

    [Test]
    public void Lost_OnlyWhenBeaten()
    {
        // a healthy group of five against two yellows: fight on
        Assert.That(BotGroupMorale.Lost(4.5, 5, 0, 2.0), Is.False);
        // two of five down, the rest hurt, two oranges barely scratched: run
        Assert.That(BotGroupMorale.Lost(1.2, 5, 2, 2 * 1.0 * BotGroupMorale.ConWeight(1)), Is.True);
        // hurt but the foe is nearly dead: finish it
        Assert.That(BotGroupMorale.Lost(1.2, 5, 2, 0.4), Is.False);
        // nobody down, under half, but the foes not much stronger: hold
        Assert.That(BotGroupMorale.Lost(2.0, 5, 0, 2.5), Is.False);
        // nobody down, under a third, the foes far stronger: run
        Assert.That(BotGroupMorale.Lost(1.5, 5, 0, 3.0), Is.True);
    }
}
