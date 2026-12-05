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
using System.Collections;
using System.Reflection;
using DOL.GS.PacketHandler;
using DOL.Language;

namespace DOL.GS
{
	public abstract class CraftNPC : GameNPC
	{
		public abstract string GUILD_ORDER { get; }

		public abstract string ACCEPTED_BY_ORDER_NAME { get; }

		public abstract eCraftingSkill[] TrainedSkills { get; }

		public abstract eCraftingSkill TheCraftingSkill { get; }

		public abstract string InitialEntersentence { get; }

		public override bool Interact(GamePlayer player)
		{
			if (!base.Interact(player))
				return false;
			if (player.CharacterClass == null)
				return false;

			TurnTo(player, 5000);

			// (owner 2026-12-03: "instead of ... teaching the player how to craft, they instead craft things for you, for a
			// fee") - no apprentices; the order is on the NPC's page (Commissions.cs)
			string hello = Commissions.Greeting(this);
			if (hello != null)
				SayTo(player, eChatLoc.CL_PopupWindow, hello);
			return true;
		}

		public override bool WhisperReceive(GameLiving source, string text)
		{
			if (!base.WhisperReceive(source, text))
				return false;
			if (source is GamePlayer == false)
				return true;

			GamePlayer player = (GamePlayer) source;
			if (text == GUILD_ORDER)
				SayTo(player, eChatLoc.CL_PopupWindow, "We take no apprentices now - but we take commissions.");
			return true;
		}

		protected virtual void CraftNpcDialogResponse(GamePlayer player, byte response)
		{
			if (response != 0x01)
				return; //declined
			if (Commissions.CraftingClosed(player))
				return;

			player.CraftingPrimarySkill = TheCraftingSkill;

			player.Out.SendMessage(LanguageMgr.GetTranslation(player.Client.Account.Language, "CraftNPC.CraftNpcDialogResponse.Accepted", ACCEPTED_BY_ORDER_NAME), eChatType.CT_Important, eChatLoc.CL_SystemWindow);
				
			foreach (eCraftingSkill skill in TrainedSkills)
			{
				player.AddCraftingSkill(skill, 1);
			}
			player.Out.SendUpdatePlayer();
			player.Out.SendUpdateCraftingSkills();
			
		}
	}
}