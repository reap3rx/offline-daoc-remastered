using DOL.Database;
using DOL.GS;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>(claude 2026-12-11, bug doc: quickcast toggle; turret ground target) Quickcast is a toggle: no expiry, 1.5x the cast speed after
/// every other modifier, double the power - a channelled spell's too (it goes off with no cast time of its own).</summary>
[TestFixture]
public class UT_CombatBugs1211
{
    [Test]
    public void QuickcastIsAToggle_WithNoExpiry()
    {
        Assert.That(QuickCastECSGameEffect.DURATION, Is.EqualTo(0), "duration 0: on until used again");
        Assert.That(QuickCastECSGameEffect.IsOn(null), Is.False);
    }

    [Test]
    public void QuickcastCastsOneAndAHalfTimesAsFast()
    {
        Assert.That(QuickCastECSGameEffect.Faster(3000), Is.EqualTo(2000));
        Assert.That(QuickCastECSGameEffect.Faster(2400), Is.EqualTo(1600), "after dexterity and casting speed (3.0 s -> 2.4 s)");
        Assert.That(QuickCastECSGameEffect.Faster(0), Is.EqualTo(0), "an instant stays instant");
    }

    [Test]
    public void OnlyAChannelGatheredUnderQuickcastIsMarkedForDoublePower()
    {
        var bolt = new Spell(new DbSpell { Type = eSpellType.Bolt.ToString(), Target = "Enemy", Damage = 50, CastTime = 0 }, 10);
        Assert.That(ChannelCasting.QuickChannelled(bolt), Is.False);
        Assert.That(ChannelCasting.QuickChannelled(null), Is.False);
    }

    [Test]
    public void EveryTurretKindIsPlacedAtTheGroundTarget()
    {
        foreach (eSpellType t in new[] { eSpellType.SummonAnimistPet, eSpellType.SummonAnimistFnF, eSpellType.SummonAnimistFnFCustom,
                     eSpellType.SummonAnimistAmbusher, eSpellType.SummonTheurgistPet })
            Assert.That(ChannelCasting.IsPlaced(new Spell(new DbSpell { Type = t.ToString(), Target = "Self", Range = 1000, CastTime = 2.5 }, 20)), Is.True, t.ToString());
        Assert.That(ChannelCasting.IsPlaced(new Spell(new DbSpell { Type = eSpellType.Bolt.ToString(), Target = "Enemy", Range = 1500 }, 20)), Is.False);
    }
}
