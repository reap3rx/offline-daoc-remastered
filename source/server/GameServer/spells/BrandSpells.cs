using DOL.GS.PacketHandler;

namespace DOL.GS.Spells
{
    /// <summary>A Caliburn's brands: instant, each on its own wait, and a slot of the blade holds its magic (Brands.cs).</summary>
    [SpellHandler(eSpellType.SpellBrand)]
    public class SpellBrandSpellHandler : SpellHandler
    {
        public SpellBrandSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);

        public override string ShortDescription
        {
            get
            {
                (Brand b, _) = Brands.Read(Spell);
                string what = b switch
                {
                    Brand.Stone => "a rock elemental rises on each foe struck and beats on it for 8 seconds, four at most",
                    Brand.Flame => "whatever is struck burns for 6 seconds",
                    Brand.Frost => "whatever is struck is slowed, and struck again while chilled it is rooted",
                    Brand.Gale => "whatever is struck is thrown back and its spell broken; bosses stand",
                    Brand.Blood => "life is drawn from whatever is struck into you",
                    _ => "whatever is struck staggers, then swings slower; bosses don't stagger",
                };
                string ward = b switch
                {
                    Brand.Stone => "half of each blow is taken by stone, until it is spent",
                    Brand.Flame => "whoever strikes you is burned",
                    Brand.Frost => "whoever strikes you is slowed",
                    Brand.Gale => "a blow may be turned aside",
                    Brand.Blood => "being struck gives some health back",
                    _ => "whoever strikes you swings slower",
                };
                return $"Fills a slot of your blade for {Brands.Blows} blows: {what}. Your slots take turns, one a blow. "
                    + "Styles from the side give the magic to all in a cone before you, chains and answers to a parry to all about you. "
                    + $"Next up under Merlin's Mantle: {ward}.";
            }
        }

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (Caster.ActiveWeapon?.Object_Type != (int) eObjectType.TwoHandedWeapon)
            {
                MessageToCaster("Only a two-handed blade will hold a brand.", eChatType.CT_SpellResisted);
                return false;
            }
            return !Brands.TooSoon(Caster) && base.CheckBeginCast(selectedTarget);
        }

        public override void OnDirectEffect(GameLiving target)
        {
            (Brand b, int rank) = Brands.Read(Spell);
            Brands.Lay(Caster, b, rank);
        }
    }

    /// <summary>Merlin's Mantle: a little armor on top of anyone else's, and the ward of the magic next up (Brands.Warded).</summary>
    [SpellHandler(eSpellType.BrandMantle)]
    public class BrandMantleSpellHandler(GameLiving caster, Spell spell, SpellLine line) : ArmorFactorBuff(caster, spell, line)
    {
        public override bool BuffReceivesSpecBonus => false;
        public override eBuffBonusCategory BonusCategory1 => eBuffBonusCategory.OtherBuff;
        public override string ShortDescription => $"Armor factor +{Spell.Value} for 20 minutes, on top of anyone else's. The magic next up on your blade guards you too: "
            + "stone takes half of each blow until it is spent, flame burns whoever strikes you, frost slows them, a gale may turn the blow aside, blood heals you, dreams slow their swings.";

        public override ECSGameSpellEffect CreateECSEffect(in ECSGameEffectInitParams initParams) =>
            ECSGameEffectFactory.Create(initParams, static (in i) => new BrandMantleECSEffect(i));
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

namespace DOL.GS
{
    /// <summary>The mantle's effect: its bearer's client hears when it comes and goes (the ward shown by the blade's slots).</summary>
    public class BrandMantleECSEffect : StatBuffECSEffect
    {
        public BrandMantleECSEffect(in ECSGameEffectInitParams initParams) : base(initParams) { }

        public override void OnStartEffect()
        {
            base.OnStartEffect();
            Later();
        }

        public override void OnStopEffect()
        {
            base.OnStopEffect();
            Later();
        }

        // (once the effect lists agree)
        private void Later()
        {
            GameLiving who = Owner;
            if (who is GamePlayer { ObjectState: GameObject.eObjectState.Active })
                new ECSGameTimer(who, _ => { Brands.Changed(who); return 0; }, 100);
        }
    }
}
