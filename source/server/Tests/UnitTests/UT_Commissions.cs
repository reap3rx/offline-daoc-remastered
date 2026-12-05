using System.Linq;
using DOL.Database;
using DOL.GS;
using NUnit.Framework;

namespace DOL.UnitTests;

/// <summary>Crafting commissions (owner 2026-12-03): the crafters' odds, prices, enchantment capacity and its gamble.</summary>
[TestFixture]
public class UT_Commissions
{
    [Test]
    public void CareOddsAddUpAndNeverRough()
    {
        foreach (Commissions.Care c in new[] { Commissions.Care.Standard, Commissions.Care.Careful, Commissions.Care.Masterwork })
        {
            var (f, s, l) = Commissions.CareOdds(c);
            Assert.That(f + s + l, Is.EqualTo(100), c.ToString());
            for (int r = 0; r < 100; r++)
                Assert.That(Commissions.RollCare(c, r), Is.GreaterThanOrEqualTo(LootOverhaul.Tier.Fine), "never Shoddy or Plain");
        }
        Assert.That(Commissions.CareOdds(Commissions.Care.Standard), Is.EqualTo((80, 18, 2)));
        Assert.That(Commissions.CareOdds(Commissions.Care.Careful), Is.EqualTo((55, 38, 7)));
        Assert.That(Commissions.CareOdds(Commissions.Care.Masterwork), Is.EqualTo((30, 55, 15)));
        Assert.That(Commissions.RollCare(Commissions.Care.Standard, 79), Is.EqualTo(LootOverhaul.Tier.Fine));
        Assert.That(Commissions.RollCare(Commissions.Care.Standard, 80), Is.EqualTo(LootOverhaul.Tier.Superior));
        Assert.That(Commissions.RollCare(Commissions.Care.Standard, 98), Is.EqualTo(LootOverhaul.Tier.Legendary));
    }

    [Test]
    public void MoreCareAndHigherLevelsCostMore()
    {
        long a = Commissions.GearPrice(20, Commissions.Care.Standard, 1);
        long b = Commissions.GearPrice(20, Commissions.Care.Careful, 1);
        long c = Commissions.GearPrice(20, Commissions.Care.Masterwork, 1);
        long d = Commissions.GearPrice(40, Commissions.Care.Standard, 1);
        Assert.That(a, Is.LessThan(b));
        Assert.That(b, Is.LessThan(c));
        Assert.That(a, Is.LessThan(d));
    }

    [Test]
    public void CapacityAndTheOverchargeGamble()
    {
        Assert.That(Commissions.Capacity(LootOverhaul.Tier.Plain), Is.EqualTo(0));
        Assert.That(Commissions.Capacity(LootOverhaul.Tier.Fine), Is.EqualTo(1));
        Assert.That(Commissions.Capacity(LootOverhaul.Tier.Superior), Is.EqualTo(2));
        Assert.That(Commissions.Capacity(LootOverhaul.Tier.Legendary), Is.EqualTo(3));
        Assert.That(Commissions.HoldsProc(LootOverhaul.Tier.Fine), Is.False, "a Fine piece takes stats, no proc");
        Assert.That(Commissions.HoldsProc(LootOverhaul.Tier.Superior), Is.True);
        // (owner: Fine 1 line 100%, 2 lines 50%, 3 lines 10%; Superior +1 75%, +2 25%; Legendary +1 80%, +2 40%)
        Assert.That(Commissions.HoldChance(LootOverhaul.Tier.Fine, 0), Is.EqualTo(100));
        Assert.That(Commissions.HoldChance(LootOverhaul.Tier.Fine, 1), Is.EqualTo(50));
        Assert.That(Commissions.HoldChance(LootOverhaul.Tier.Fine, 2), Is.EqualTo(10));
        Assert.That(Commissions.HoldChance(LootOverhaul.Tier.Superior, 1), Is.EqualTo(75));
        Assert.That(Commissions.HoldChance(LootOverhaul.Tier.Superior, 2), Is.EqualTo(25));
        Assert.That(Commissions.HoldChance(LootOverhaul.Tier.Legendary, 1), Is.EqualTo(80));
        Assert.That(Commissions.HoldChance(LootOverhaul.Tier.Legendary, 2), Is.EqualTo(40));
        Assert.That(Commissions.HoldChance(LootOverhaul.Tier.Legendary, 3), Is.EqualTo(0));
    }

    [Test]
    public void EnchantmentsAreMarkedAndClearedAlone()
    {
        var t = new DbItemTemplate { Quality = 97, Bonus1 = 5, Bonus1Type = (int) eProperty.Strength, Object_Type = (int) eObjectType.Cloth, Item_Type = Slot.TORSO };
        t.PackageID = "ench:0";
        Assert.That(Commissions.AddLines(t, new[] { (eProperty.Dexterity, 9), (eProperty.MaxHealth, 30) }), Is.True);
        Assert.That(Commissions.Bits(Commissions.EnchantMask(t)), Is.EqualTo(2));
        Assert.That(t.Bonus2Type, Is.EqualTo((int) eProperty.Dexterity));
        Commissions.SetProc(t, "heal");
        Assert.That(t.ProcSpellID, Is.Not.EqualTo(0));
        Assert.That(Commissions.ClearEnchantments(t), Is.EqualTo(2));
        Assert.That(t.Bonus1, Is.EqualTo(5), "what it was made with stays");
        Assert.That(t.Bonus2, Is.EqualTo(0));
        Assert.That(t.Bonus3, Is.EqualTo(0));
        Assert.That(t.ProcSpellID, Is.EqualTo(0));
        Assert.That(Commissions.EnchantMask(t), Is.EqualTo(0));
    }

    [Test]
    public void AnOlderSuperiorDropsExtraLineCountsAsItsEnchantment()
    {
        var u = new DbItemUnique { Quality = 97, Bonus1 = 5, Bonus1Type = 1, Bonus2 = 3, Bonus2Type = 2 };
        Assert.That(Commissions.EnchantMask(u), Is.EqualTo(1 << 1));
        var fine = new DbItemUnique { Quality = 94, Bonus1 = 5, Bonus1Type = 1 };
        Assert.That(Commissions.EnchantMask(fine), Is.EqualTo(0));
    }

    [Test]
    public void ASmithRenamesTheTier()
    {
        var t = new DbItemTemplate { Object_Type = (int) eObjectType.SlashingWeapon, Item_Type = Slot.RIGHTHAND };
        Assert.That(Commissions.Renamed("Notched Broadsword", LootOverhaul.Tier.Plain, t), Is.EqualTo("Broadsword"));
        string fine = Commissions.Renamed("Broadsword", LootOverhaul.Tier.Fine, t);
        Assert.That(fine.EndsWith(" Broadsword") && fine.Split(' ').Length == 2, fine);
        string sup = Commissions.Renamed(fine, LootOverhaul.Tier.Superior, t);
        Assert.That(sup.Split(' ').Length, Is.EqualTo(2), sup);
        Assert.That(Commissions.Renamed("Spell-forged Broadsword", LootOverhaul.Tier.Plain, t), Is.EqualTo("Spell-forged Broadsword"));
    }

    [Test]
    public void BrewsCostMoreForEveryMore()
    {
        long one = Commissions.BrewPrice(50, 1, 4, 0, 1, 1);
        Assert.That(Commissions.BrewPrice(50, 2, 4, 0, 1, 1), Is.GreaterThan(one * 2), "more effects: more than in proportion");
        Assert.That(Commissions.BrewPrice(50, 1, 3, 0, 1, 1), Is.LessThan(one));
        Assert.That(Commissions.BrewPrice(50, 1, 4, 3, 1, 1), Is.GreaterThan(one));
        Assert.That(Commissions.BrewPrice(50, 1, 4, 0, 5, 1), Is.EqualTo(Commissions.BrewPrice(50, 1, 4, 0, 1, 1) * 5).Within(5));
        Assert.That(Commissions.MaxGrade(10), Is.EqualTo(0));
        Assert.That(Commissions.MaxGrade(50), Is.EqualTo(4));
        var ids = Commissions.BrewSpells("brew:" + Commissions.BrewSpellId(0, 4, 3) + "," + Commissions.BrewSpellId(12, 0, 0) + ",99");
        Assert.That(ids, Is.EqualTo(new[] { Commissions.BrewSpellId(0, 4, 3), Commissions.BrewSpellId(12, 0, 0) }));
        Assert.That(Commissions.BrewSpellId(Commissions.BrewKinds.Length - 1, 4, 3), Is.LessThan(Commissions.BrewBase + Commissions.BrewKinds.Length * 20));
    }

    [Test]
    public void AllSpellLinesCostMoreThanOne()
    {
        long stat = Commissions.EnchantPrice(40, LootOverhaul.Tier.Superior, 1, false, 1);
        long skill = Commissions.EnchantPrice(40, LootOverhaul.Tier.Superior, Commissions.SkillCost, false, 1);
        long all = Commissions.EnchantPrice(40, LootOverhaul.Tier.Superior, Commissions.GroupCost, false, 1);
        long every = Commissions.EnchantPrice(40, LootOverhaul.Tier.Superior, Commissions.AllSkillsCost, false, 1);
        Assert.That(stat, Is.LessThan(skill));
        Assert.That(skill, Is.LessThan(all), "all spell lines cost more than one");
        Assert.That(all, Is.LessThan(every));
    }

    [Test]
    public void ABlendedPoisonReadsBackAndNeedsMoreEnvenomTheStrongerItIs()
    {
        for (int x = 0; x < Commissions.VenomKinds.Length; x++)
            for (int y = -1; y < Commissions.VenomKinds.Length; y++)
                foreach (int g in new[] { 0, 4 })
                    foreach (int l in new[] { 0, 2 })
                    {
                        var back = Commissions.VenomOf(Commissions.VenomId(x, y, g, l));
                        Assert.That(back, Is.EqualTo((x, y, g, l)));
                    }
        Assert.That(Commissions.VenomOf(Commissions.VenomBase - 1), Is.Null);
        Assert.That(Commissions.VenomId(Commissions.VenomKinds.Length - 1, Commissions.VenomKinds.Length - 1, 4, 2),
            Is.LessThan(Commissions.VenomBase + Commissions.VenomKinds.Length * (Commissions.VenomKinds.Length + 1) * 15));
        Assert.That(Commissions.VenomSubId(Commissions.VenomKinds.Length - 1, 4, 2), Is.LessThan(Commissions.VenomBase));
        Assert.That(Commissions.VenomLevel(0, 0, 1), Is.LessThan(Commissions.VenomLevel(1, 0, 1)));
        Assert.That(Commissions.VenomLevel(1, 0, 1), Is.LessThan(Commissions.VenomLevel(1, 2, 1)), "longer needs more");
        Assert.That(Commissions.VenomLevel(1, 0, 1), Is.LessThan(Commissions.VenomLevel(1, 0, 2)), "two effects need more");
        Assert.That(Commissions.VenomLevel(4, 2, 2), Is.EqualTo(50));
        Assert.That(Commissions.MaxVenomEffects, Is.EqualTo(2));
        Assert.That(Commissions.VenomPrice(40, 2, 2, 0, 1, 1), Is.GreaterThan(Commissions.VenomPrice(40, 1, 2, 0, 1, 1) * 2));
    }

    [Test]
    public void DyeMerchantsSellOnePlainDyeAColour()
    {
        DbItemTemplate Dye(string id, int model, int color) => new() { Id_nb = id, Object_Type = 0, Item_Type = 40, Model = model, Color = color };
        var teal = Dye("style_dye_34", 229, 34);
        var plain = new System.Collections.Generic.Dictionary<int, DbItemTemplate> { [34] = teal };
        var bread = new DbItemTemplate { Id_nb = "bread", Object_Type = 0, Item_Type = 40, Model = 1 };
        var wares = new[] { bread, Dye("teal_cloth_dye", 229, 34), Dye("teal_leather_dye", 494, 34), Dye("teal_enamel", 495, 34), Dye("odd_dye", 229, 999) };
        var swapped = DyeMerchants.Swapped(wares, plain);
        Assert.That(swapped, Is.EqualTo(new[] { bread, teal }), "the bread stays; one teal dye; a colour with no plain dye goes");
        Assert.That(DyeMerchants.Swapped(new[] { bread, teal }, plain), Is.Null, "nothing to swap");
    }

    [Test]
    public void ChoicesReadBack()
    {
        var d = Commissions.ParseSel("item=s45;lines=str,hits;proc=none");
        Assert.That(d["item"], Is.EqualTo("s45"));
        Assert.That(d["lines"], Is.EqualTo("str,hits"));
        Assert.That(d.Count, Is.EqualTo(3));
    }
}
