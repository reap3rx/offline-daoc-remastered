using System.Linq;
using DOL.GS;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>The Veilblade's echoes (prototype, 2026-12-24): the tougher the monster, the less it is taken in.</summary>
[TestFixture]
public class UT_Echoes
{
    [Test]
    public void TougherMonstersAreFooledLessAndForLess()
    {
        for (sbyte t = MonsterTiers.Green; t < MonsterTiers.Purple; t++)
        {
            Assert.That(Echoes.FooledMs((sbyte) (t + 1)), Is.LessThan(Echoes.FooledMs(t)), $"time, con {t + 1}");
            Assert.That(Echoes.FooledChance((sbyte) (t + 1), 1), Is.LessThan(Echoes.FooledChance(t, 1)), $"chance, con {t + 1}");
        }
        Assert.That(Echoes.FooledMs(MonsterTiers.Purple), Is.Zero, "bosses never");
        Assert.That(Echoes.FooledMs(MonsterTiers.Grey), Is.EqualTo(Echoes.FooledMs(MonsterTiers.Green)));
    }

    [Test]
    public void ThreeEchoesAddUnderAQuarterOfYourDamage() =>
        Assert.That(Echoes.MaxEchoes * Echoes.MirrorShare, Is.LessThan(0.25));

    [Test]
    public void VeilcraftGrowsIt()
    {
        Assert.That(new[] { 1, 14, 15, 29, 30, 50 }.Select(Echoes.EchoesFor), Is.EqualTo(new[] { 1, 1, 2, 2, 3, 3 }));
        Assert.That(Echoes.ShatterFor(50), Is.EqualTo(2 * Echoes.ShatterFor(0)).Within(1e-9));
        Assert.That(Echoes.FooledAgainMs(50), Is.LessThan(Echoes.FooledAgainMs(1)));
        Assert.That(Echoes.FooledChance(MonsterTiers.Purple, 50), Is.Zero, "bosses never");
    }

    [Test]
    public void ItIsAHibernianClassForThreeRacesAndBots()
    {
        var c = new DOL.GS.PlayerClass.ClassVeilblade();
        Assert.That(c.EligibleRaces.Count, Is.EqualTo(3));
        Assert.That(c.CanUseLefthandedWeapon, Is.False);
        Assert.That(BotSpec.GetSpec(eCharacterClass.Veilblade), Is.InstanceOf<VeilbladeBotSpec>());
        Assert.That(GlobalConstants.STARTING_CLASSES_DICT[eRealm.Hibernia], Does.Contain(eCharacterClass.Veilblade));
    }

    [Test]
    public void NobodyUnveiledIsTouched()
    {
        Assert.That(Echoes.IsOn(null), Is.False);
        Assert.That(Echoes.Living(null), Is.Empty);
        Assert.That(Echoes.Seen(null, null), Is.Null);
    }

    [Test]
    public void StrikingAnEchoHurts()
    {
        Assert.That(Echoes.StingFor(5, 1), Is.GreaterThanOrEqualTo(2), "felt from the first level");
        Assert.That(Echoes.StingFor(200, 50), Is.GreaterThan(Echoes.StingFor(200, 1)), "Veilcraft sharpens it");
        Assert.That(Echoes.StingFor(200, 50), Is.LessThan(200), "never a whole blow");
    }
}
