using DOL.GS.PacketHandler;

namespace DOL.GS.Spells
{
    /// <summary>What a Hammer-Heir does with his hammer (Hammers.cs): all instant.</summary>
    [SpellHandler(eSpellType.HammerDeed)]
    public class HammerDeedSpellHandler(GameLiving caster, Spell spell, SpellLine line) : SpellHandler(caster, spell, line)
    {
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);
        private HammerDeed Deed => (HammerDeed) (int) Spell.Value;

        public override string ShortDescription => Deed switch
        {
            HammerDeed.Throw => $"Throw your hammer at your foe. It strikes, hurts those beside it, and lies where it fell while you fight with your fists. Each fist that lands heats it, a style twice, up to {Hammers.HeatMax}. Throw again and it flies home through everything in between, harder for its heat. From Hammercraft 20 it staggers what it strikes.",
            HammerDeed.Leap => "Leap to where your hammer lies and take it up. Everyone about it is struck as you land, harder for its heat; from 3 heat they are staggered too.",
            HammerDeed.Ring => $"Your hammer rings like an anvil where it lies, or at your feet if you hold it: {Hammers.Rings} waves that hurt everyone near and slow them.",
            HammerDeed.WhiteHeat => $"For {Hammers.WhiteMs / 1000} seconds your hammer is at its hottest at once, and your fists strike nearly as hard as the iron.",
            _ => $"The hammer flies from foe to foe, {Hammers.LongTargets} times, and home again.",
        } + (Deed == HammerDeed.Throw ? " The first blow with a hot hammer back in your hand throws its heat off in sparks." : "") + " Grows with Hammercraft.";

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (Hammers.Refused(Caster, Deed) is string why)
            {
                MessageToCaster(why, eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }

        public override void OnDirectEffect(GameLiving target) => Hammers.Do(Caster, Deed);
    }

    /// <summary>A Warlock's hex, sung into a chamber with the omen last named (Chambers.cs).</summary>
    [SpellHandler(eSpellType.HexChamber)]
    public class HexChamberSpellHandler(GameLiving caster, Spell spell, SpellLine line) : SpellHandler(caster, spell, line)
    {
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);

        public override string ShortDescription
        {
            get
            {
                (Hex x, int rank) = Chambers.Read(Spell.ID);
                int w = System.Math.Max(1, Caster?.GetModifiedSpecLevel(Chambers.Witchcraft) ?? 1);
                double d = Chambers.DamageAt(x, Chambers.Hexes[(int) x].At[rank]);
                return $"Kept in a chamber until you loose it. {Chambers.Hexes[(int) x].About} {d:0.#} damage{(x == Hex.Worms ? " each time" : "")}, {Chambers.TrueFactor(w) * 100:0}% of it when its omen comes true.";
            }
        }

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (Chambers.CannotLoad(Caster) is string why)
            {
                if (Caster is GamePlayer)
                    MessageToCaster(why, eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }

        public override void FinishSpellCast(GameLiving target)
        {
            m_caster.Mana -= PowerCost(target);
            base.FinishSpellCast(target);
        }

        public override void OnDirectEffect(GameLiving target)
        {
            (Hex x, int rank) = Chambers.Read(Spell.ID);
            Chambers.Load(Caster, x, rank);
        }
    }

    /// <summary>The ward-songs: an omen named (Value 1 .. 3), a chamber loosed (0), all of them (9).</summary>
    [SpellHandler(eSpellType.HexSong)]
    public class HexSongSpellHandler(GameLiving caster, Spell spell, SpellLine line) : SpellHandler(caster, spell, line)
    {
        public override void ApplyEffectOnTarget(GameLiving target) => OnDirectEffect(target);
        private int Song => (int) Spell.Value;

        public override string ShortDescription
        {
            get
            {
                int w = System.Math.Max(1, Caster?.GetModifiedSpecLevel(Chambers.Witchcraft) ?? 1);
                return Song switch
                {
                    0 => $"Loose a chamber at your foe: at once, and nothing can interrupt it. The one whose omen is true of it just now goes first, at {Chambers.TrueFactor(w) * 100:0}% strength; else the oldest. You have one chamber, a second from level 10 and a third from level 22.",
                    9 => "Every spirit you hold is loosed at once, one after another, each as if its omen had come true.",
                    _ => System.Array.Find(Chambers.Omens, o => (int) o.What == Song).About + $" True, a hex does {Chambers.TrueFactor(w) * 100:0}% of its damage.",
                };
            }
        }

        public override bool CheckBeginCast(GameLiving selectedTarget)
        {
            if (Song is 0 or 9 && Chambers.CannotLoose(Caster, Song == 9) is string why)
            {
                MessageToCaster(why, eChatType.CT_SpellResisted);
                return false;
            }
            return base.CheckBeginCast(selectedTarget);
        }

        public override void OnDirectEffect(GameLiving target)
        {
            if (Song == 0)
                Chambers.Loose(Caster);
            else if (Song == 9)
                Chambers.Calling(Caster);
            else
                Chambers.Name(Caster, (Omen) Song);
        }
    }
}
