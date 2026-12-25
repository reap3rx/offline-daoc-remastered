using DOL.GS.PacketHandler;

namespace DOL.GS.Trainer
{
	[NPCGuildScript("Veilblade Trainer", eRealm.Hibernia)]
	public class VeilbladeTrainer : GameTrainer
	{
		public override eCharacterClass TrainedClass => eCharacterClass.Veilblade;

		public override bool Interact(GamePlayer player)
		{
			if (!base.Interact(player))
				return false;

			if (player.CharacterClass.ID == (int) TrainedClass)
			{
				player.Out.SendMessage(Name + " says, \"Is it you, " + player.Name + ", or what you left behind? Come. Piercing is the blade, Veilcraft is the lie.\"",
					eChatType.CT_Say, eChatLoc.CL_ChatWindow);
				OfferTraining(player);
			}
			else
			{
				player.Out.SendMessage(Name + " says, \"The mist hides only its own. Look for your teacher elsewhere.\"", eChatType.CT_Say, eChatLoc.CL_ChatWindow);
				CheckChampionTraining(player);
			}

			return true;
		}
	}
}
