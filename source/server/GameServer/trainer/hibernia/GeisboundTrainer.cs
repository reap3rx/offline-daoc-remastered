using DOL.GS.PacketHandler;

namespace DOL.GS.Trainer
{
	[NPCGuildScript("Geisbound Trainer", eRealm.Hibernia)]
	public class GeisboundTrainer : GameTrainer
	{
		public override eCharacterClass TrainedClass => eCharacterClass.Geisbound;

		public override bool Interact(GamePlayer player)
		{
			if (!base.Interact(player))
				return false;

			if (player.CharacterClass.ID == (int) TrainedClass)
			{
				player.Out.SendMessage(Name + " says, \"Stand where I can see you, " + player.Name + ". A spear is wood and iron. A word given is harder than both.\"",
					eChatType.CT_Say, eChatLoc.CL_ChatWindow);
				OfferTraining(player);
			}
			else
			{
				player.Out.SendMessage(Name + " says, \"You have sworn nothing to me. Look for your teacher elsewhere.\"", eChatType.CT_Say, eChatLoc.CL_ChatWindow);
				CheckChampionTraining(player);
			}

			return true;
		}
	}
}
