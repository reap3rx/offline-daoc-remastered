using System.Linq;
using DOL.GS;
using NUnit.Framework;

namespace DOL.GS.Tests;

/// <summary>The Veilblade's echoes (2026-12-24; made over 2026-12-26): one of its bodies holds each foe, and striking the wrong one costs.</summary>
[TestFixture]
public class UT_Echoes
{
    [Test]
    public void VeilcraftGrowsIt()
    {
        Assert.That(new[] { 1, 14, 15, 29, 30, 50 }.Select(Echoes.EchoesFor), Is.EqualTo(new[] { 1, 1, 2, 2, 3, 3 }));
        Assert.That(Echoes.ShatterFor(50), Is.GreaterThan(Echoes.ShatterFor(1)));
        Assert.That(Echoes.MirrorFor(50), Is.EqualTo(Echoes.MirrorShare).Within(1e-9));
        Assert.That(Echoes.ShatterAt, Is.LessThanOrEqualTo(5), "it carries the class from the start");
    }

    [Test]
    public void RageIsBounded()
    {
        Assert.That(Echoes.RageFactor(0, 100, 1000), Is.EqualTo(1));
        Assert.That(Echoes.RageFactor(1, 100, 1000), Is.EqualTo(1 + Echoes.RageStep).Within(1e-9));
        Assert.That(Echoes.RageFactor(9, 100, 1000), Is.EqualTo(Echoes.RageFactor(Echoes.RageMost, 100, 1000)));
        Assert.That(1000 * (Echoes.RageFactor(3, 1000, 500) - 1), Is.EqualTo(500 * Echoes.RageOfHealth).Within(1e-6), "never more than a fifth of your health on top");
        Assert.That(Echoes.RageFactor(3, 0, 500), Is.EqualTo(1));
    }

    [Test]
    public void GreatOnesAreBewilderedForLess()
    {
        Assert.That(Echoes.BewilderFor(MonsterTiers.Yellow, true, 50), Is.EqualTo(Echoes.GreatMs));
        Assert.That(Echoes.BewilderFor(MonsterTiers.Purple, false, 50), Is.EqualTo(Echoes.GreatMs));
        Assert.That(Echoes.BewilderFor(MonsterTiers.Yellow, false, 50), Is.GreaterThan(Echoes.BewilderFor(MonsterTiers.Red, false, 50)));
    }

    [Test]
    public void ItsOwnArmIsTheWeakest()
    {
        static int Ws(CharacterClassBase c) => c.WeaponSkillBase;
        int mine = Ws(new DOL.GS.PlayerClass.ClassVeilblade());
        foreach (CharacterClassBase c in new CharacterClassBase[] { new DOL.GS.PlayerClass.ClassBlademaster(), new DOL.GS.PlayerClass.ClassChampion(), new DOL.GS.PlayerClass.ClassHammerHeir(), new DOL.GS.PlayerClass.ClassBanneret() })
            Assert.That(mine, Is.LessThan(Ws(c)), c.GetType().Name);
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
        Assert.That(Echoes.StingFor(200, 50), Is.LessThan(300), "its maker's blow is a light one: never much more than that");
        Assert.That(Echoes.StingFor(200, 50, 3), Is.GreaterThan(Echoes.StingFor(200, 50)), "in a rage, the harder");
        Assert.That(Echoes.StingFor(200, 50, 9), Is.EqualTo(Echoes.StingFor(200, 50, 3)));
    }
}
