using DOL.GS.PacketHandler;

namespace DOL.GS.Spells
{
    /// <summary>The Veilblade's four, instant and free of power: what they cost is echoes and time (Echoes.cs).</summary>
    public abstract class EchoSpellHandler : SpellHandler
    {
        protected EchoSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }

        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);
        protected virtual int EchoesNeeded => 1;

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (Echoes.Living(Caster).Count < EchoesNeeded)
            {
                MessageToCaster("You have no echo to spend: evade, or land a style from the side, from behind or in a chain.", eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }
    }

    [SpellHandler(eSpellType.MistStep)]
    public class MistStepSpellHandler : EchoSpellHandler
    {
        public MistStepSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        protected override int EchoesNeeded => 0;
        public override string ShortDescription => "Change places with an echo - the one behind your foe first. It takes on whoever was after you. With none, a short step through the mist.";

        public override void OnDirectEffect(GameLiving target)
        {
            if (!Echoes.Step(Caster))
                MessageToCaster("There's no room to step there.", eChatType.CT_SpellResisted);
        }
    }

    [SpellHandler(eSpellType.EchoShatter)]
    public class EchoShatterSpellHandler : EchoSpellHandler
    {
        public EchoShatterSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override string ShortDescription => "Every echo rushes your target and bursts on it. More echoes, a bigger burst; it grows with Veilcraft.";

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (Echoes.ShatterTarget(Caster) == null)
            {
                MessageToCaster("Your echoes need a foe to rush.", eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }

        public override void OnDirectEffect(GameLiving target) => Echoes.Shatter(Caster);
    }

    [SpellHandler(eSpellType.EchoBewilder)]
    public class EchoBewilderSpellHandler : EchoSpellHandler
    {
        public EchoBewilderSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override string ShortDescription => "Every echo cries out: the foes around them strike at each other for a few seconds, whoever they were after. Bosses turn on the echoes instead.";
        public override void OnDirectEffect(GameLiving target) => Echoes.Bewilder(Caster);
    }

    [SpellHandler(eSpellType.FethFiada)]
    public class FethFiadaSpellHandler : EchoSpellHandler
    {
        public FethFiadaSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override string ShortDescription => $"The mist takes you: every echo is spent, and for {Echoes.VanishPerEchoMs / 1000.0:0.#} seconds for each nothing can find you.";
        public override void OnDirectEffect(GameLiving target) => Echoes.Vanish(Caster);
    }
}
