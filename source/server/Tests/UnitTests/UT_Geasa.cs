using System.Linq;
using DOL.GS;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>The Geisbound's vows (2026-12-24).</summary>
[TestFixture]
public class UT_Geasa
{
    [Test]
    public void StrokesGrowItAndRuinUndoesIt()
    {
        for (int i = 0; i < Geasa.MaxStrokes; i++)
        {
            Assert.That(Geasa.Dealt(Geis.Ford, i + 1, false, false, false), Is.GreaterThan(Geasa.Dealt(Geis.Ford, i, false, false, false)));
            Assert.That(Geasa.Taken(Geis.Ford, i + 1, false, false), Is.LessThan(Geasa.Taken(Geis.Ford, i, false, false)));
            Assert.That(Geasa.BulgFor(i + 1), Is.GreaterThan(Geasa.BulgFor(i)));
        }
        Assert.That(Geasa.Dealt(Geis.None, 0, false, true, false), Is.LessThan(1));
        Assert.That(Geasa.Taken(Geis.None, 0, true, false), Is.GreaterThan(1));
        Assert.That(Geasa.Dealt(Geis.None, 0, false, false, false), Is.EqualTo(1));
    }

    [Test]
    public void TheSingleFoeCountsOnlyOnTheFoe()
    {
        Assert.That(Geasa.Dealt(Geis.Foe, 5, true, false, false), Is.GreaterThan(Geasa.Dealt(Geis.Foe, 5, false, false, false)));
        Assert.That(Geasa.Dealt(Geis.Foe, 5, true, false, false), Is.LessThan(1.3), "special by style, not by power");
        Assert.That(Geasa.Taken(Geis.Foe, 5, false, false), Is.EqualTo(1), "the ford's alone");
    }

    [Test]
    public void TwoVowsOnlyFromThirtyFive()
    {
        Assert.That(Geasa.With(Geis.None, Geis.None, Geis.Ford, 50), Is.EqualTo(Geis.Ford));
        Assert.That(Geasa.With(Geis.Ford, Geis.Ford, Geis.Foe, 34), Is.EqualTo(Geis.Foe));
        Assert.That(Geasa.With(Geis.Ford, Geis.Ford, Geis.Foe, 35), Is.EqualTo(Geis.Ford | Geis.Foe));
        Assert.That(Geasa.With(Geis.Ford | Geis.Foe, Geis.Foe, Geis.Hand, 50), Is.EqualTo(Geis.Foe | Geis.Hand), "the older gives way");
        Assert.That(Geasa.StrokeMs(50), Is.LessThan(Geasa.StrokeMs(1)));
    }

    [Test]
    public void ItIsAHibernianClassForThreeRacesAndBots()
    {
        Assert.That(new DOL.GS.PlayerClass.ClassGeisbound().EligibleRaces.Count, Is.EqualTo(3));
        Assert.That(BotSpec.GetSpec(eCharacterClass.Geisbound), Is.InstanceOf<GeisboundBotSpec>());
        Assert.That(GlobalConstants.STARTING_CLASSES_DICT[eRealm.Hibernia], Does.Contain(eCharacterClass.Geisbound));
    }

    [Test]
    public void NobodyUnswornIsTouched()
    {
        Assert.That(Geasa.IsOn(null), Is.False);
        Assert.That(Geasa.Factor(null, null), Is.EqualTo(1));
        Assert.That(Geasa.VowsOf(null), Is.EqualTo(Geis.None));
    }
}
