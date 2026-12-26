using DOL.GS.PacketHandler;

namespace DOL.GS.Spells
{
    /// <summary>A Banneret's order to the court (Banneret.cs): instant; the horn, the shout, and they are there.</summary>
    [SpellHandler(eSpellType.CourtCall)]
    public class CourtCallSpellHandler : SpellHandler
    {
        public CourtCallSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);
        private CourtCall Who => (CourtCall) (int) Spell.Value;

        public override string ShortDescription => Who switch
        {
            CourtCall.Archers => $"Four archers step out behind you and loose {Banneret.Flights} flights on your target and the foes about it.",
            CourtCall.Shields => $"Five shields shut a wall before you for {Banneret.ShieldsMs / 1000} seconds. Foes at it are thrown back, and your side takes a good deal less from every blow near it.",
            CourtCall.Chaplain => $"A chaplain steps in and prays over your whole group, {Banneret.Prayers} times.",
            _ => "Four guardsmen charge through everything between you and your target, and past it. What they strike staggers; bosses don't.",
        } + " It grows with Fealty. Chain styles and answers to a parry bring every call 2 seconds nearer.";

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (Banneret.Refused(Caster, Who) is string why)
            {
                MessageToCaster(why, eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }

        public override void OnDirectEffect(GameLiving target) => Banneret.Call(Caster, Who);
    }

    /// <summary>A Banneret's decree: free, one at a time, standing until another is given or the same one again.</summary>
    [SpellHandler(eSpellType.CourtDecree)]
    public class CourtDecreeSpellHandler : SpellHandler
    {
        public CourtDecreeSpellHandler(GameLiving caster, Spell spell, SpellLine line) : base(caster, spell, line) { }
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);

        public override string ShortDescription
        {
            get
            {
                int spec = System.Math.Max(1, Caster?.GetModifiedSpecLevel(Banneret.Command) ?? 1);
                return (Decree) (int) Spell.Value switch
                {
                    Decree.War => $"Your group and its pets strike {Banneret.WarShare(spec) * 100:0.#}% harder.",
                    Decree.Mercy => $"Your group and its pets get {Banneret.MercyShare(spec) * 100:0.#}% of their health back every 2 seconds, fighting or not.",
                    _ => $"Your group and its pets take {Banneret.WallShare(spec) * 100:0.#}% less from every blow.",
                } + " You get half of it yourself. One decree stands at a time; give it again to lift it. It grows with Command.";
            }
        }

        public override void OnDirectEffect(GameLiving target) => Banneret.Give(Caster, (Decree) (int) Spell.Value);
    }
}
