using DOL.GS.PacketHandler;

namespace DOL.GS.Spells
{
    /// <summary>A Caliburn's brands: a short cast that no blow breaks, and the blade holds its magic (Brands.cs).</summary>
    [SpellHandler(eSpellType.SpellBrand)]
    public class SpellBrandSpellHandler : SpellHandler
    {
        public SpellBrandSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);

        public override string ShortDescription
        {
            get
            {
                (Brand b, int blows) = Brands.Read(Spell);
                string what = b switch
                {
                    Brand.Stone => "a rock elemental rises on each foe struck and beats on it for 7 seconds, four at most",
                    Brand.Flame => "whatever is struck burns for 6 seconds",
                    Brand.Frost => "whatever is struck is slowed, and struck again while chilled it is rooted",
                    Brand.Gale => "whatever is struck is thrown back and its spell broken; bosses stand",
                    Brand.Blood => "life is drawn from whatever is struck into you",
                    _ => "whatever is struck staggers, then swings slower; bosses don't stagger",
                };
                return $"Your blade holds this magic for {blows} blows: {what}. Hold the key longer for more blows, less for fewer. "
                    + "Styles from the side give it to all in a cone before you, chains and answers to a parry to all about you.";
            }
        }

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (Caster.ActiveWeapon?.Object_Type != (int) eObjectType.TwoHandedWeapon)
            {
                MessageToCaster("Only a two-handed blade will hold a brand.", eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }

        public override void OnDirectEffect(GameLiving target)
        {
            (Brand b, int blows) = Brands.Read(Spell);
            Brands.Lay(Caster, b, blows);
        }
    }

    [SpellHandler(eSpellType.BrandDischarge)]
    public class BrandDischargeSpellHandler : SpellHandler
    {
        public BrandDischargeSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);
        public override string ShortDescription => "All the magic left on your blade is let go at once upon the foes about you. More blows left, a harder burst.";

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (!Brands.Holds(Caster))
            {
                MessageToCaster("Your blade holds no magic: brand it first.", eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }

        public override void OnDirectEffect(GameLiving target) => Brands.Discharge(Caster);
    }
}
