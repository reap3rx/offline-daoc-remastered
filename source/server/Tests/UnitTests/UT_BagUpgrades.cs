using System.Collections.Generic;
using System.Linq;
using DOL.Database;
using DOL.GS;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>
/// Bag upgrades (owner 2026-12-04): the backpack's bought places (Backpack.cs, eInventorySlot.FirstBackpackExtra and on)
/// come right after its 40th in every "search the backpack" range, and the inventory's searches, counts, adds and
/// removes all walk them through RangeSlots. The inventory here is a plain GameLivingInventory that walks the same
/// Backpack.Range the player's inventory does, with a set number of bought places.
/// </summary>
[TestFixture]
public class UT_BagUpgrades
{
    private sealed class Inv : GameLivingInventory
    {
        public int Extra;

        protected override IEnumerable<eInventorySlot> RangeSlots(eInventorySlot minSlot, eInventorySlot maxSlot) =>
            Backpack.Range(minSlot, maxSlot, Extra);

        protected override eInventorySlot GetValidInventorySlot(eInventorySlot slot) =>
            (slot >= eInventorySlot.FirstBackpack && slot <= eInventorySlot.LastBackpack) ||
            (Backpack.IsExtra(slot) && slot - eInventorySlot.FirstBackpackExtra < Extra)
                ? slot
                : base.GetValidInventorySlot(slot);

        public void Fill(IEnumerable<eInventorySlot> slots)
        {
            foreach (eInventorySlot s in slots)
                Assert.That(AddItem(s, Item("junk " + (int) s)), Is.True, $"slot {s}");
        }
    }

    private static DbInventoryItem Item(string id, int count = 1, int max = 1) =>
        new() { Id_nb = id, Name = id, Count = count, MaxCount = max, PackSize = 1 };

    private static IEnumerable<eInventorySlot> FirstForty()
    {
        for (eInventorySlot s = eInventorySlot.FirstBackpack; s <= eInventorySlot.LastBackpack; s++)
            yield return s;
    }

    [Test]
    public void Range_PutsTheBoughtPlacesRightAfterTheFortieth()
    {
        var r = Backpack.Range(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack, 3).ToList();
        Assert.That(r.Count, Is.EqualTo(43));
        Assert.That(r[39], Is.EqualTo(eInventorySlot.LastBackpack));
        Assert.That(r.Skip(40), Is.EqualTo(new[] { (eInventorySlot) 3000, (eInventorySlot) 3001, (eInventorySlot) 3002 }));

        var wide = Backpack.Range(eInventorySlot.Min_Inv, eInventorySlot.Max_Inv, 2).ToList();     // a quest's whole-inventory search
        Assert.That(wide.Count, Is.EqualTo(eInventorySlot.Max_Inv - eInventorySlot.Min_Inv + 1 + 2));
        Assert.That(wide.IndexOf((eInventorySlot) 3000), Is.EqualTo(wide.IndexOf(eInventorySlot.LastBackpack) + 1));
        Assert.That(wide.IndexOf(eInventorySlot.FirstBagHorse), Is.EqualTo(wide.IndexOf((eInventorySlot) 3001) + 1));

        Assert.That(Backpack.Range(eInventorySlot.FirstVault, eInventorySlot.LastVault, 5).Count(), Is.EqualTo(40), "not the vault");
        Assert.That(Backpack.Range(eInventorySlot.FirstBackpack, eInventorySlot.FirstBackpack + 7, 5).Count(), Is.EqualTo(8), "not a part of the backpack");
        Assert.That(Backpack.Range(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack, 999).Count(), Is.EqualTo(100), "at most 100 in all");
    }

    [Test]
    public void ShapeChecks()
    {
        Assert.That(Backpack.MaxExtra, Is.EqualTo(60));
        Assert.That(Backpack.Base + Backpack.MaxExtra, Is.EqualTo(100));
        Assert.That(Backpack.Price, Is.EqualTo(50));
        Assert.That(Backpack.IsBackpack(40) && Backpack.IsBackpack(79) && Backpack.IsBackpack(3000) && Backpack.IsBackpack(3059), Is.True);
        Assert.That(Backpack.IsBackpack(80) || Backpack.IsBackpack(39) || Backpack.IsBackpack(3060) || Backpack.IsBackpack(2999), Is.False);
        Assert.That(GameInventoryObjectExtensions.IsBackpackSlot((eInventorySlot) 3010), Is.True);
    }

    [Test]
    public void AFullFortyWithoutBoughtPlaces_IsFull()
    {
        var inv = new Inv();
        inv.Fill(FirstForty());
        Assert.That(inv.FindFirstEmptySlot(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.EqualTo(eInventorySlot.Invalid));
        Assert.That(inv.IsSlotsFree(1, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.False);
        Assert.That(inv.AddItem((eInventorySlot) 3000, Item("x")), Is.False, "a place not bought");
    }

    [Test]
    public void BoughtPlaces_AreFoundCountedFilledAndEmptied()
    {
        var inv = new Inv { Extra = 2 };
        inv.Fill(FirstForty());
        Assert.That(inv.CountSlots(false, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.EqualTo(2));
        Assert.That(inv.FindFirstEmptySlot(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.EqualTo((eInventorySlot) 3000));
        Assert.That(inv.FindLastEmptySlot(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.EqualTo((eInventorySlot) 3001));
        Assert.That(inv.IsSlotsFree(2, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.True);
        Assert.That(inv.IsSlotsFree(3, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.False);

        Assert.That(inv.AddItem((eInventorySlot) 3001, Item("gem", 3, 10)), Is.True);
        Assert.That(inv.CountItemTemplate("gem", eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.EqualTo(3));
        Assert.That(inv.GetFirstItemByID("gem", eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.Not.Null);
        Assert.That(inv.GetFirstItemByName("gem", eInventorySlot.Min_Inv, eInventorySlot.Max_Inv), Is.Not.Null, "a quest's whole-inventory search");
        Assert.That(inv.GetItemRange(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack).Count, Is.EqualTo(41));
        Assert.That(inv.FindFirstPartiallyFullSlot(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack, Item("gem", 1, 10)),
            Is.EqualTo((eInventorySlot) 3001));

        Assert.That(inv.RemoveTemplate("gem", 3, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.True);
        Assert.That(inv.GetItem((eInventorySlot) 3001), Is.Null);
        Assert.That(inv.CountSlots(false, eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.EqualTo(2));
    }

    [Test]
    public void TheFirstFortyStillComeFirst()
    {
        var inv = new Inv { Extra = 5 };
        Assert.That(inv.FindFirstEmptySlot(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.EqualTo(eInventorySlot.FirstBackpack));
        Assert.That(inv.FindLastEmptySlot(eInventorySlot.FirstBackpack, eInventorySlot.LastBackpack), Is.EqualTo((eInventorySlot) 3004));
    }
}
