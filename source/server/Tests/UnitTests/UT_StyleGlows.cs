using DOL.GS;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>Glows on the Style page (owner 2026-12-03): unlocked for the weapon's family only, worn by proc weapons.</summary>
[TestFixture]
public class UT_StyleGlows
{
    [Test]
    public void AGlowBelongsToItsWeaponsFamily()
    {
        // a one-handed blade's glows are rows 1-20; a two-hander's 21-33; a staff's 90-94
        int blade = CharacterStyle.GlowFamily((int) eObjectType.Blades, 10, 0);
        int twoHand = CharacterStyle.GlowFamily((int) eObjectType.LargeWeapons, 12, 1);
        int staff = CharacterStyle.GlowFamily((int) eObjectType.Staff, 12, 1);
        Assert.That(blade, Is.EqualTo(1));
        Assert.That(twoHand, Is.EqualTo(21));
        Assert.That(staff, Is.EqualTo(90));
        Assert.That(CharacterStyle.InFamily(12, (int) eObjectType.Blades, 10, 0), Is.True);
        Assert.That(CharacterStyle.InFamily(12, (int) eObjectType.Staff, 12, 1), Is.False, "a dagger's glow doesn't fit a staff");
        Assert.That(CharacterStyle.GlowFamily((int) eObjectType.Cloth, 25, 0), Is.EqualTo(0), "armour has no glow family");
    }

    [Test]
    public void GlowsHaveNames()
    {
        foreach (int e in new[] { 1, 10, 25, 50, 94 })
            Assert.That(LootOverhaul.GlowName(e), Is.Not.EqualTo("Strange"), $"effect {e}");
    }
}
