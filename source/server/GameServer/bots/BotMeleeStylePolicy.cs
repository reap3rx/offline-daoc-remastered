using System;
using System.Linq;
using DOL.AI.Brain;
using DOL.Database;
using DOL.GS.Styles;

namespace DOL.GS
{
    /// <summary>Shared companion/world-bot selection; native openings and costs remain authoritative.</summary>
    public static class BotMeleeStylePolicy
    {
        // (positionals too: StyleProcessor.CanUseStyle only lets one through from the right side or the back - owner
        // 2026-12-07, Bugs & Fixes: bots should "try to hit positionals when they can")
        public static bool IsEligible(Style style) => style != null && !style.StealthRequirement;

        public static bool Better(Style candidate, Style current) => current == null ||
            candidate.GrowthRate > current.GrowthRate ||
            candidate.GrowthRate == current.GrowthRate && candidate.Level > current.Level;

        public static DbInventoryItem Weapon(GameBot bot, Style style) =>
            style?.WeaponTypeRequirement == (int)eObjectType.Shield && bot.ActiveWeaponSlot == eActiveWeaponSlot.Standard
                ? bot.Inventory.GetItem(eInventorySlot.LeftHandWeapon) : bot.ActiveWeapon;

        public static bool Usable(GameBot bot, Style style, AttackData lastAttack) =>
            IsEligible(style) && style.Level <= bot.Level &&
            (style.OpeningRequirementType != Style.eOpening.Positional || Placed(bot)) &&
            MatchesWeapon(style, bot.ActiveWeapon, bot.Inventory.GetItem(eInventorySlot.LeftHandWeapon), bot.ActiveWeaponSlot) &&
            StyleProcessor.CheckEnduranceCost(bot, Weapon(bot, style), style) &&
            bot.CheckStyleStun(style) &&
            StyleProcessor.CanUseStyle(lastAttack, bot, style, Weapon(bot, style));

        /// <summary>The bot and its target both in the world (a positional is judged by where they stand).</summary>
        static bool Placed(GameBot bot) =>
            bot.TargetObject is GameLiving t && t.CurrentRegion != null && t.CurrentRegion == bot.CurrentRegion;

        public static bool MatchesWeapon(Style style, DbInventoryItem primary, DbInventoryItem left, eActiveWeaponSlot slot)
        {
            if (style == null || primary == null || slot == eActiveWeaponSlot.Distance) return false;
            if (style.WeaponTypeRequirement == Style.SpecialWeaponType.DualWield)
            {
                if (slot != eActiveWeaponSlot.Standard || left == null ||
                    primary.Item_Type is not Slot.RIGHTHAND and not Slot.LEFTHAND ||
                    left.Object_Type == (int)eObjectType.Shield) return false;
                if (style.Spec == Specs.HandToHand)
                    return primary.Object_Type == (int)eObjectType.HandToHand && left.Object_Type == (int)eObjectType.HandToHand;
                if (style.Spec == Specs.Left_Axe) return left.Object_Type is (int)eObjectType.LeftAxe or (int)eObjectType.Axe;
                return GlobalConstants.IsWeapon(left.Object_Type);
            }
            if (style.WeaponTypeRequirement == Style.SpecialWeaponType.AnyWeapon)
                return GlobalConstants.IsWeapon(primary.Object_Type) && primary.Object_Type != (int)eObjectType.Shield;
            if (style.WeaponTypeRequirement == (int)eObjectType.Shield)
                return slot == eActiveWeaponSlot.Standard && left?.Object_Type == (int)eObjectType.Shield;
            eObjectType type = primary.Object_Type == (int)eObjectType.LeftAxe ? eObjectType.Axe : (eObjectType)primary.Object_Type;
            return GameServer.ServerRules.IsObjectTypesEqual((eObjectType)style.WeaponTypeRequirement, type);
        }

        public static Style Select(GameBot bot, AttackData lastAttack, bool preserveQueued = true)
        {
            if (bot?.Styles == null || !BotWeaponStats.FitsConfiguredSlot(bot, bot.ActiveWeapon,
                    bot.ActiveWeaponSlot == eActiveWeaponSlot.TwoHanded ? eInventorySlot.TwoHandWeapon : eInventorySlot.RightHandWeapon) ||
                bot.ActiveWeaponSlot == eActiveWeaponSlot.Distance)
                return null;
            // Preserve a deliberate tank taunt, but revalidate at the actual swing.
            Style queued = bot.styleComponent.NextCombatStyle;
            if (preserveQueued && Usable(bot, queued, lastAttack)) return queued;
            Style best = null;
            double bestScore = double.MinValue;
            Style anytime = null;
            GameLiving target = bot.TargetObject as GameLiving;
            bool? cleaveOk = null, bystanders = null;
            foreach (Style style in bot.Styles)
            {
                if (!Usable(bot, style, lastAttack)) continue;
                bool cleave = StyleRework.IsCleave(style);
                if (cleave && !(cleaveOk ??= WantsCleave(bot, target))) continue;
                if (StyleRework.HasAreaBurst(style) && (bystanders ??= Bystanders(bot, target))) continue;
                double score = Score(style, target, cleave);
                if (score > bestScore || score == bestScore && Better(style, best))
                {
                    best = style;
                    bestScore = score;
                }
                if (!cleave && SavageBotCombatPolicy.IsReliableAnytimeStyle(style) && Better(style, anytime)) anytime = style;
            }
            bot.styleComponent.NextCombatBackupStyle = anytime;
            return best;
        }

        /// <summary>How much a style fits the moment (owner 2026-12-07, Bugs and Fixes: companions and bots used the cleave
        /// "all of the time, even when there's no reason to use it ... They should try to use styles that make sense, like
        /// snares when chasing someone, stuns when able and try to hit positionals when they can"): its growth, more for a
        /// positional it is placed for, a stun on a foe that isn't stunned, a snare on one getting away, a cleave when
        /// it may be swung.</summary>
        static double Score(Style style, GameLiving target, bool cleave)
        {
            double s = style.GrowthRate;
            if (style.OpeningRequirementType == Style.eOpening.Positional)
                s += 0.4;
            if (cleave)
                s += 0.3;
            if (target == null || style.Procs.Count == 0)
                return s;
            bool stun = style.Procs.Any(p => p.Spell?.SpellType is eSpellType.StyleStun or eSpellType.Stun);
            bool snare = style.Procs.Any(p => p.Spell?.SpellType is eSpellType.StyleSpeedDecrease or eSpellType.SpeedDecrease or eSpellType.UnbreakableSpeedDecrease);
            if (stun && !target.IsStunned && !target.effectListComponent.ContainsEffectForEffectType(eEffect.StunImmunity) &&
                !target.effectListComponent.ContainsEffectForEffectType(eEffect.NPCStunImmunity))
                s += 0.6;
            if (snare && target.IsMoving && !target.effectListComponent.ContainsEffectForEffectType(eEffect.Snare) &&
                !target.effectListComponent.ContainsEffectForEffectType(eEffect.MovementSpeedDebuff) &&
                !target.effectListComponent.ContainsEffectForEffectType(eEffect.SnareImmunity))
                s += 1.0;
            return s;
        }

        /// <summary>A monster that isn't in the fight stands where an area burst would wake it (owner 2026-12-21).</summary>
        public static bool Bystanders(GameLiving bot, GameLiving target) =>
            bot != null && bot.GetNPCsInRadius(500).Cast<GameNPC>().Any(n => n != null && n.IsAlive && n != target && n is not GameBot &&
                n.Realm == eRealm.None && n.Brain is not IControlledBrain && !StyleRework.InFight(n) &&
                GameServer.ServerRules.IsAllowedToAttack(bot, n, true));

        /// <summary>A cleave only into a crowd: two or more foes in front within reach, and the bot a tank - or the others
        /// held by someone else (a tank or a player), so its sweep doesn't pull them onto itself ("only tanks, or DPS
        /// when the tanks have good aggro on a group of mobs, should be using AoE styles frequently").</summary>
        public static bool WantsCleave(GameLiving bot, GameLiving target)
        {
            if (bot == null || target == null)
                return false;
            var near = bot.GetNPCsInRadius(350).Cast<GameNPC>()
                .Where(n => n != null && n.IsAlive && n != target && n is not GameBot && n.Brain is not IControlledBrain &&
                            n.InCombat && GameServer.ServerRules.IsAllowedToAttack(bot, n, true) && bot.IsObjectInFront(n, 180))
                .ToList();
            if (near.Count == 0)
                return false;
            if (bot is GameBot gb ? BotPartyRoles.IsTank(gb) :
                bot is GamePlayer gp && BotPartyRoles.For((eCharacterClass) gp.CharacterClass.ID) == BotPartyRole.Tank)
                return true;
            return near.All(n => n.TargetObject is GameLiving holder && holder != bot &&
                (holder is GamePlayer pl && BotPartyRoles.For((eCharacterClass) pl.CharacterClass.ID) == BotPartyRole.Tank ||
                 holder is GameBot hb && BotPartyRoles.IsTank(hb)));
        }
    }
}
