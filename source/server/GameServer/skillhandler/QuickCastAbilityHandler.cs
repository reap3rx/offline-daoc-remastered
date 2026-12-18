/*
 * DAWN OF LIGHT - The first free open source DAoC server emulator
 * 
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License
 * as published by the Free Software Foundation; either version 2
 * of the License, or (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA  02111-1307, USA.
 *
 */

using DOL.GS.PacketHandler;
using DOL.Language;

namespace DOL.GS.SkillHandler
{
	/// <summary>
	/// Handler for Quick Cast Ability clicks
	/// </summary>
	[SkillHandlerAttribute(Abilities.Quickcast)]
	public class QuickCastAbilityHandler : IAbilityActionHandler
	{
		/// <summary>
		/// The ability disable duration in milliseconds
		/// </summary>
		public const int DISABLE_DURATION = 30000;

		/// <summary>
		/// Executes the ability
		/// </summary>
		/// <param name="ab">The used ability</param>
		/// <param name="player">The player that used the ability</param>
		public void Execute(Ability ab, GamePlayer player)
		{									
			// (claude 2026-12-11, bug doc: quickcast toggle) A toggle: on until used again. It can be flipped at any time -
			// mid-cast, in melee, with no 30 s wait (a spell already started keeps the state it began with: SpellHandler).
			QuickCastECSGameEffect quickcast = (QuickCastECSGameEffect)EffectListService.GetAbilityEffectOnTarget(player, eEffect.QuickCast);
			if (quickcast!=null)
			{
				quickcast.Cancel(true);
				return;
			}			

			// Dead can't quick cast
			if(!player.IsAlive)
			{
                player.Out.SendMessage(LanguageMgr.GetTranslation(player.Client.Account.Language, "Skill.Ability.QuickCast.CannotUseDead"), eChatType.CT_System, eChatLoc.CL_SystemWindow);
                return;
			}

			// (the old melee and 30 s change-time checks are gone with the one-shot design - claude 2026-12-11, bug doc: quickcast toggle)
			player.RemoveDisabledSkill(ab);   // (a stale old-style 30 s lockout from before the change)

			ECSGameEffectFactory.Create(new(player, QuickCastECSGameEffect.DURATION, 1), static (in i) => new QuickCastECSGameEffect(i));
		}
	}
}
