using DOL.Database;
using DOL.GS;
using DOL.GS.DynamicEvents;
using DOL.GS.PacketHandler.Client.v168;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>The Bugs and Fixes doc's open list, worked through on 2026-12-07 (night): a weapon's name kept true to its
/// look, the line under a piece's name, unique emblems in looks, a gathering among the place's own monsters.</summary>
[TestFixture]
public class UT_NightFixes
{
    [Test]
    public void AShillelaghIsCalledOne_AModelWithNoNameIsNotGuessed()
    {
        Assert.That(GeneratedUniqueItem.WeaponNoun(474), Is.EqualTo("Big Shillelagh"));
        Assert.That(GeneratedUniqueItem.WeaponNoun(912), Is.EqualTo("Big Shillelagh"));
        Assert.That(GeneratedUniqueItem.WeaponNoun(30001), Is.Null, "no name of its own: never 'Staff'");
    }

    [Test]
    public void TheLineUnderTheName()
    {
        var sword = GameInventoryItem.Create(new DbItemTemplate { Name = "Speedy Great Sword", Level = 14,
            Object_Type = (int) eObjectType.LargeWeapons, Item_Type = (int) eInventorySlot.TwoHandWeapon, Type_Damage = (int) eDamageType.Slash });
        Assert.That(DetailDisplayHandler.ItemSubtitle(sword), Is.EqualTo("A level 14 Slashing Large Weapon"));
        var rapier = GameInventoryItem.Create(new DbItemTemplate { Name = "Venomous Rapier", Level = 36,
            Object_Type = (int) eObjectType.Piercing, Item_Type = (int) eInventorySlot.RightHandWeapon, Type_Damage = (int) eDamageType.Thrust });
        Assert.That(DetailDisplayHandler.ItemSubtitle(rapier), Is.EqualTo("A level 36 Thrusting Piercing Weapon"));
        var helm = GameInventoryItem.Create(new DbItemTemplate { Name = "Cap", Level = 20, Object_Type = (int) eObjectType.Leather,
            Item_Type = (int) eInventorySlot.HeadArmor });
        Assert.That(DetailDisplayHandler.ItemSubtitle(helm), Is.EqualTo("A level 20 Leather Helm"));
        var potion = GameInventoryItem.Create(new DbItemTemplate { Name = "Potion", Level = 5, Object_Type = (int) eObjectType.GenericItem });
        Assert.That(DetailDisplayHandler.ItemSubtitle(potion), Is.Null);
    }

    [Test]
    public void AnEmblemMakesItsOwnLook()
    {
        string plain = CharacterStyle.LookId(26, 41, 57, 0);
        string taken = CharacterStyle.LookId(26, 41, 57, 0, 53632);
        Assert.That(taken, Is.Not.EqualTo(plain));
        Assert.That(CharacterStyle.EmblemSlot(26, 41), Is.True);
        Assert.That(CharacterStyle.EmblemSlot(25, 35), Is.False);
        var u = new DbStyleUnlock { Kind = "look", Slot = 26, ObjectType = 41, Model = 57, Value = 53632 };
        Assert.That(CharacterStyle.EmblemOf(u), Is.EqualTo(53632));
        var torso = new DbStyleUnlock { Kind = "look", Slot = 25, ObjectType = 35, Model = 57, Value = 7 };
        Assert.That(CharacterStyle.EmblemOf(torso), Is.EqualTo(0));
    }

    [Test]
    public void ALookThatIsABagIsNeverTaken()
    {
        Assert.That(SpecialLoot.Shapeless(499, (int) eObjectType.Shield), Is.True, "the quest stone on a shield");
        Assert.That(SpecialLoot.Shapeless(510, (int) eObjectType.CrushingWeapon), Is.True);
        Assert.That(SpecialLoot.Shapeless(104, (int) eObjectType.Blades), Is.True);
        Assert.That(SpecialLoot.Shapeless(104, (int) eObjectType.Magical), Is.False, "a totem may still be a totem");
        Assert.That(SpecialLoot.Shapeless(474, (int) eObjectType.LargeWeapons), Is.False);
    }

    [Test]
    public void AGatheringKeepsThePlacesOwn()
    {
        System.Func<double[], System.Numerics.Vector3> w = p => new System.Numerics.Vector3((float) p[0] * 40, (float) p[1] * 40, 0);
        Assert.That(StageRuntime.HoldAreas(new StageDef { Type = "gather", Radius = 60 }, new System.Numerics.Vector3(1, 1, 0), w), Is.Empty);
        Assert.That(StageRuntime.HoldAreas(new StageDef { Type = "boss", Radius = 60 }, new System.Numerics.Vector3(1, 1, 0), w), Is.Not.Empty);
    }
}
