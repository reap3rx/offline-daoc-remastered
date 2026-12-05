using DOL.Database;
using DOL.GS.PacketHandler;

namespace DOL.GS.Spells
{
    /// <summary>A custom brew (Commissions.cs): its item's package names the brew's effects - each the potions' own kind
    /// of buff at the brewed grade and duration - and a draught starts them all on you.</summary>
    [SpellHandler(eSpellType.CommissionBrew)]
    public class CommissionBrewSpellHandler : SpellHandler
    {
        public CommissionBrewSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }

        public override string ShortDescription => "An alchemist's brew of several effects at once.";

        public override bool StartSpell(GameLiving target, DbInventoryItem item)
        {
            m_spellItem = item;
            var ids = Commissions.BrewSpells(item?.PackageID);
            if (ids.Count == 0)
            {
                MessageToCaster("The brew has gone flat.", eChatType.CT_SpellResisted);
                return false;
            }
            SpellLine line = SkillBase.GetSpellLine(GlobalSpellsLines.Item_Effects);
            bool any = false;
            foreach (int id in ids)
            {
                Spell s = SkillBase.GetSpellByID(id);
                if (s == null)
                    continue;
                ISpellHandler h = ScriptMgr.CreateSpellHandler(Caster, s, line);
                if (h != null && h.StartSpell(Caster, item))
                    any = true;
            }
            return any;
        }

        public override bool StartSpell(GameLiving target) => StartSpell(target, m_spellItem);
    }
}
