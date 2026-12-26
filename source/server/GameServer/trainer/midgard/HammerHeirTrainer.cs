using DOL.GS.PacketHandler;

namespace DOL.GS.Trainer
{
	[NPCGuildScript("Hammer-Heir Trainer", eRealm.Midgard)]
	public class HammerHeirTrainer : GameTrainer
	{
		public override eCharacterClass TrainedClass => eCharacterClass.HammerHeir;

		public override bool Interact(GamePlayer player)
		{
			if (!base.Interact(player))
				return false;

			if (player.CharacterClass.ID == (int) TrainedClass)
			{
				player.Out.SendMessage(Name + " says, \"Any fool can throw a hammer, " + player.Name + ". It is getting it to come back that takes a smith.\"",
					eChatType.CT_Say, eChatLoc.CL_ChatWindow);
				OfferTraining(player);
			}
			else
			{
				player.Out.SendMessage(Name + " says, \"Hold this. No - you see? It doesn't know you. Your teacher is someone else.\"", eChatType.CT_Say, eChatLoc.CL_ChatWindow);
				CheckChampionTraining(player);
			}

			return true;
		}
	}
}
