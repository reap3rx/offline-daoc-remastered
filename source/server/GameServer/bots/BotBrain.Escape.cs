using System.Collections.Generic;
using System.Linq;
using DOL.GS;

namespace DOL.AI.Brain
{
    public partial class BotBrain
    {
        /// <summary>The Run! order (owner 2026-11-30: "everyone in the group tries to do what they can to escape an encounter
        /// and help others escape, like snare, root, etc."): a spell that holds or slows one of the foes on the group -
        /// a mesmerize, a stun, a root or a snare, an area one first, then the quickest to cast. The milliseconds until
        /// it goes off, or -1 when there's none to cast.</summary>
        public int TryEscapeSpell(IList<GameLiving> foes)
        {
            if (BotBody?.Spells == null || foes == null || foes.Count == 0 || Body.IsCasting || Body.IsIncapacitated)
                return -1;
            IEnumerable<Spell> spells = BotBody.Spells
                .Where(s => s != null && s.IsHarmful && s.Level <= Body.Level &&
                            s.SpellType is eSpellType.Mesmerize or eSpellType.Stun or eSpellType.SpeedDecrease &&
                            Body.GetSkillDisabledDuration(s) <= 0 && Body.Mana >= BotBody.PowerCost(s) &&
                            (s.CastTime <= 0 || s.Uninterruptible || !Body.IsCastLockedOut))
                .OrderByDescending(s => s.Radius).ThenBy(s => s.CastTime).ThenByDescending(s => s.Level);
            foreach (Spell spell in spells)
            {
                int range = spell.Target == eSpellTarget.SELF || spell.Range <= 0 ? spell.Radius : spell.CalculateEffectiveRange(Body);
                GameLiving foe = foes.Where(t => t != null && t.IsAlive && !t.IsMezzed && Body.IsWithinRadius(t, range) &&
                                                 !LivingHasEffect(t, spell))
                    .OrderBy(Body.GetDistanceTo).FirstOrDefault();
                if (foe == null)
                    continue;
                GameObject previous = Body.TargetObject;
                Body.TargetObject = foe;
                if (spell.CastTime > 0)
                {
                    Body.StopMovingOnPath();
                    Body.StopMoving();
                }
                if (CheckOffensiveSpells(spell))
                    return spell.CastTime;
                Body.TargetObject = previous;
            }
            return -1;
        }
    }
}
