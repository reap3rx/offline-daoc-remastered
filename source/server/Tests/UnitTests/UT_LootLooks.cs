using System;
using System.Collections.Generic;
using System.Linq;
using System.Reflection;
using System.Runtime.CompilerServices;
using DOL.Database;
using DOL.GS;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>
/// Generated armour is what it says it is (claude 2026-12-11, bug doc: loot looks - owner: "Sometimes I get drops that
/// can't be equipped ... It calls itself sleeves, has the icon of pants" and "leather leggings with a reinforced legging
/// icon and model"): the name's noun, the slot, the armour type and the model are one choice, for every class, realm and
/// level the generator serves (GeneratedUniqueItem.EnsureArmorLook, LootLookCheck).
/// </summary>
[TestFixture, NonParallelizable]
public sealed class UT_LootLooks
{
    private static readonly IObjectDatabase EmptyDatabase =
        DispatchProxy.Create<IObjectDatabase, UT_UnobservedConcentration.EmptyReads>();
    private GameServer _previousServer;
    private static bool _tables;

    private sealed class InertServer : GameServer
    {
        protected override IObjectDatabase DataBaseImpl => EmptyDatabase;
    }

    [SetUp]
    public void SetUp()
    {
        _previousServer = GameServer.Instance;
        GameServer.LoadTestDouble((InertServer) RuntimeHelpers.GetUninitializedObject(typeof(InertServer)));
        if (!_tables)
        {
            try { GeneratedUniqueItem.InitializeHashtables(); } catch (ArgumentException) { }
            _tables = true;
        }
    }

    [TearDown]
    public void TearDown() => GameServer.LoadTestDouble(_previousServer);

    private static readonly (eRealm Realm, eCharacterClass[] Classes)[] Realms =
    [
        (eRealm.Albion, [eCharacterClass.Armsman, eCharacterClass.Cabalist, eCharacterClass.Cleric, eCharacterClass.Friar,
            eCharacterClass.Infiltrator, eCharacterClass.Mercenary, eCharacterClass.Minstrel, eCharacterClass.Necromancer,
            eCharacterClass.Paladin, eCharacterClass.Reaver, eCharacterClass.Scout, eCharacterClass.Sorcerer,
            eCharacterClass.Theurgist, eCharacterClass.Wizard]),
        (eRealm.Midgard, [eCharacterClass.Berserker, eCharacterClass.Bonedancer, eCharacterClass.Healer, eCharacterClass.Hunter,
            eCharacterClass.Runemaster, eCharacterClass.Savage, eCharacterClass.Shadowblade, eCharacterClass.Shaman,
            eCharacterClass.Skald, eCharacterClass.Spiritmaster, eCharacterClass.Thane, eCharacterClass.Warrior]),
        (eRealm.Hibernia, [eCharacterClass.Animist, eCharacterClass.Bard, eCharacterClass.Blademaster, eCharacterClass.Champion,
            eCharacterClass.Druid, eCharacterClass.Eldritch, eCharacterClass.Enchanter, eCharacterClass.Hero,
            eCharacterClass.Mentalist, eCharacterClass.Nightshade, eCharacterClass.Ranger, eCharacterClass.Valewalker,
            eCharacterClass.Warden, eCharacterClass.Sluaghbinder]),
    ];

    private static readonly eInventorySlot[] Pieces =
    [
        eInventorySlot.HeadArmor, eInventorySlot.HandsArmor, eInventorySlot.FeetArmor, eInventorySlot.TorsoArmor,
        eInventorySlot.LegsArmor, eInventorySlot.ArmsArmor,
    ];

    private static readonly byte[] Levels = [1, 5, 9, 10, 14, 15, 19, 20, 25, 30, 35, 40, 41, 45, 46, 50, 51];

    private static eObjectType ArmourFor(eRealm realm, eCharacterClass cls, byte level) => realm switch
    {
        eRealm.Albion => GeneratedUniqueItem.GetAlbionArmorType(cls, level),
        eRealm.Midgard => GeneratedUniqueItem.GetMidgardArmorType(cls, level),
        _ => GeneratedUniqueItem.GetHiberniaArmorType(cls, level),
    };

    private static void AssertConsistent(GeneratedUniqueItem g, eRealm realm, string why)
    {
        Assert.That(LootLookCheck.ArmorLookProblem(g), Is.Null, why);
        Assert.That(GeneratedUniqueItem.ArmorModelChoices((eObjectType) g.Object_Type, (eInventorySlot) g.Item_Type, realm)
            .Concat(GeneratedUniqueItem.ArmorModelChoices((eObjectType) g.Object_Type, (eInventorySlot) g.Item_Type, eRealm.Albion))
            .Concat(GeneratedUniqueItem.ArmorModelChoices((eObjectType) g.Object_Type, (eInventorySlot) g.Item_Type, eRealm.Hibernia)),
            Does.Contain(g.Model), why + ": its model is its type's for that slot");
    }

    [Test]
    public void ArmourTables_ShareNoModelAcrossTypesOrSlots()
    {
        // (Hibernian leather leggings, gloves and boots had the reinforced 1257 / 1259 / 1260 from level 40; Midgard's
        // studded vest had a Hibernian reinforced one, 3012)
        Assert.That(GeneratedUniqueItem.ArmorTableConflicts(), Is.Empty);
    }

    [Test]
    public void EveryClassRealmAndLevel_GetsArmourItCanWear_NamedAndDrawnAsItsSlot()
    {
        var seen = new Dictionary<int, (int Type, int Slot)>();
        foreach (var (realm, classes) in Realms)
            foreach (eCharacterClass cls in classes)
                foreach (byte level in Levels)
                {
                    eObjectType type = ArmourFor(realm, cls, level);
                    foreach (eInventorySlot slot in Pieces)
                        for (int i = 0; i < 2; i++)
                        {
                            var g = new GeneratedUniqueItem(false, realm, cls, level, type, slot);
                            string why = $"{realm} {cls} L{level} {type} {slot}: \"{g.Name}\" model {g.Model}";
                            Assert.That(g.Object_Type, Is.EqualTo((int) type), why + " - the class's own armour");
                            Assert.That(g.Item_Type, Is.EqualTo((int) slot), why);
                            Assert.That(g.Realm, Is.EqualTo((int) realm), why);
                            AssertConsistent(g, realm, why);
                            if (g.Model < 1278 || g.Model > 1289)          // (the novelty hats any helm can be)
                            {
                                if (seen.TryGetValue(g.Model, out var had))
                                    Assert.That(had, Is.EqualTo(((int) type, (int) slot)), why + " - one model, one kind of piece");
                                else
                                    seen[g.Model] = ((int) type, (int) slot);
                            }
                        }
                }
    }

    [Test]
    public void RandomDrops_ArmourIsConsistent()
    {
        int armour = 0;
        foreach (var (realm, classes) in Realms)
            for (int i = 0; i < 1500; i++)
            {
                eCharacterClass cls = classes[i % classes.Length];
                byte level = (byte) (1 + i % 51);
                var g = new GeneratedUniqueItem(realm, cls, level);
                if (g.Object_Type < (int) eObjectType.Cloth || g.Object_Type > (int) eObjectType._LastArmor)
                    continue;
                armour++;
                Assert.That(g.Object_Type, Is.EqualTo((int) ArmourFor(realm, cls, level)), $"{realm} {cls} L{level} \"{g.Name}\"");
                AssertConsistent(g, realm, $"{realm} {cls} L{level} \"{g.Name}\" model {g.Model}");
            }
        Assert.That(armour, Is.GreaterThan(500));
    }

    [Test]
    public void ArmourWithoutARealmTable_TakesItsTypesOwnLook()
    {
        // chain asked for in Hibernia (which has no chain table) came out a loot bag (488)
        var g = new GeneratedUniqueItem(false, eRealm.Hibernia, eCharacterClass.Hero, 30, eObjectType.Chain, eInventorySlot.ArmsArmor);
        Assert.That(LootLookCheck.ArmorLookProblem(g), Is.Null, $"\"{g.Name}\" model {g.Model}");
        Assert.That(GeneratedUniqueItem.ArmorModelChoices(eObjectType.Chain, eInventorySlot.ArmsArmor, eRealm.Albion), Does.Contain(g.Model));
    }

    [Test]
    public void Check_CatchesTheReportedPieces()
    {
        // leather leggings wearing the reinforced leggings model
        Assert.That(LootLookCheck.ArmorLookProblem((int) eObjectType.Leather, (int) eInventorySlot.LegsArmor, 1257), Is.Not.Null);
        // sleeves wearing a leggings model (Albion leather: 32 leggings, 33 sleeves)
        Assert.That(LootLookCheck.ArmorLookProblem((int) eObjectType.Leather, (int) eInventorySlot.ArmsArmor, 32), Is.Not.Null);
        Assert.That(LootLookCheck.ArmorLookProblem((int) eObjectType.Leather, (int) eInventorySlot.ArmsArmor, 33), Is.Null);
        // names
        Assert.That(LootLookCheck.NameFits("Leather Sleeves", (int) eObjectType.Leather, (int) eInventorySlot.LegsArmor), Is.False);
        Assert.That(LootLookCheck.NameFits("Reinforced Leggings", (int) eObjectType.Leather, (int) eInventorySlot.LegsArmor), Is.False);
        Assert.That(LootLookCheck.NameFits("Sturdy Leather Leggings", (int) eObjectType.Leather, (int) eInventorySlot.LegsArmor), Is.True);
        Assert.That(LootLookCheck.NameFits("Brannoc's Reaver", (int) eObjectType.Leather, (int) eInventorySlot.LegsArmor), Is.True);
        Assert.That(LootLookCheck.NameFits("Cloth Robe", (int) eObjectType.Cloth, (int) eInventorySlot.TorsoArmor), Is.True);
        Assert.That(LootLookCheck.NameFits("Plate Full Helm", (int) eObjectType.Plate, (int) eInventorySlot.HeadArmor), Is.True);
    }

    [Test]
    public void TierWords_NameNoArmourType()
    {
        foreach (string w in LootOverhaul.AllWords)
            Assert.That(new[] { "Cloth", "Leather", "Studded", "Chain", "Plate", "Reinforced", "Scale" }, Does.Not.Contain(w));
    }
}
