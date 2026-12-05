using DOL.Database;

namespace DOL.GS.Spells
{
    /// <summary>A blended poison (Commissions.cs): its spell number names its effects, grade and length; a hit that carries
    /// it starts each effect on the target as the poison line's own (so a Remedy, Viper and the rest treat it as poison).</summary>
    [SpellHandler(eSpellType.CommissionVenom)]
    public class CommissionVenomSpellHandler : SpellHandler
    {
        public CommissionVenomSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }

        public override string ShortDescription => Spell.Description;

        public override bool StartSpell(GameLiving target, DbInventoryItem item)
        {
            m_spellItem = item;
            return Start(target);
        }

        public override bool StartSpell(GameLiving target) => Start(target);

        bool Start(GameLiving target)
        {
            var blend = Commissions.VenomOf(Spell.ID);
            if (target == null || !target.IsAlive || blend == null)
                return false;
            var (a, b, grade, len) = blend.Value;
            SpellLine line = SpellLine ?? SkillBase.GetSpellLine(GlobalSpellsLines.Mundane_Poisons);
            bool any = false;
            foreach (int kind in new[] { a, b })
            {
                if (kind < 0)
                    continue;
                Spell s = SkillBase.GetSpellByID(Commissions.VenomSubId(kind, grade, len));
                if (s == null)
                    continue;
                ISpellHandler h = ScriptMgr.CreateSpellHandler(Caster, s, line);
                if (h != null && h.StartSpell(target, m_spellItem))
                    any = true;
            }
            return any;
        }
    }
}
