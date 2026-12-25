using DOL.GS.PacketHandler;

namespace DOL.GS.Spells
{
    /// <summary>The Geisbound's: instant and free of power. What they cost is the vow (Geasa.cs).</summary>
    [SpellHandler(eSpellType.SwearGeis)]
    public class SwearGeisSpellHandler : SpellHandler
    {
        public SwearGeisSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);

        private Geis Vow => (Geis) (int) Spell.Value;

        public override string ShortDescription => Vow switch
        {
            Geis.Ford => "You swear not to leave the ground where the fight begins. Each stroke of ogham: 3% less from every blow on you.",
            Geis.Foe => "You swear to harm no one but the first you strike, until it falls. Each stroke: 3% more on it.",
            Geis.Face => "You swear never to strike a foe from behind. Each stroke: 2% of your blows come back to you as health.",
            _ => "You swear not to parry or dodge. Each stroke: 7% of every blow on you is struck back, and being struck cuts strokes faster.",
        } + " All strokes: 2.5% more from your blows. A vow broken is ruin: weaker and easier to hurt for 8 seconds.";

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (Geasa.Refused(Caster, Vow) is string why)
            {
                MessageToCaster(why, eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }

        public override void OnDirectEffect(GameLiving target) => Geasa.Swear(Caster, Vow);
    }

    [SpellHandler(eSpellType.GaeBulg)]
    public class GaeBulgSpellHandler : SpellHandler
    {
        public GaeBulgSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);
        public override string ShortDescription => "Spends every stroke: the barbed spear is driven home and its barbs bleed for 6 seconds. More strokes, a deeper wound. The vow stands.";

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            string why = Geasa.StrokesOf(Caster) <= 0 ? "No stroke is cut: keep a vow in a fight first." : Geasa.Reach(Caster) == null ? "There is no foe in front of you within reach of the spear." : null;
            if (why != null)
            {
                MessageToCaster(why, eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }

        public override void OnDirectEffect(GameLiving target) => Geasa.Bulg(Caster);
    }

    [SpellHandler(eSpellType.Forswear)]
    public class ForswearSpellHandler : SpellHandler
    {
        public ForswearSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);
        public override string ShortDescription => "Break your vow on purpose: up to six foes about you are struck, harder for every stroke - and the ruin falls on you.";

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (Geasa.StrokesOf(Caster) <= 0)
            {
                MessageToCaster("You have nothing to forswear: keep a vow in a fight first.", eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }

        public override void OnDirectEffect(GameLiving target) => Geasa.Forswear(Caster);
    }

    [SpellHandler(eSpellType.Riastrad)]
    public class RiastradSpellHandler : SpellHandler
    {
        public RiastradSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);
        public override string ShortDescription => "At five strokes: for 10 seconds you strike 20% harder and take 10% less, and no vow can break. Then the strokes are gone.";

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (Geasa.StrokesOf(Caster) < Geasa.MaxStrokes)
            {
                MessageToCaster("The riastrad comes only at five strokes.", eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }

        public override void OnDirectEffect(GameLiving target) => Geasa.Riastrad(Caster);
    }
}
