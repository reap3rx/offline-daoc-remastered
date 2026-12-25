using DOL.GS.PacketHandler;

namespace DOL.GS.Trainer
{
	[NPCGuildScript("Caliburn Trainer", eRealm.Albion)]
	public class CaliburnTrainer : GameTrainer
	{
		public override eCharacterClass TrainedClass => eCharacterClass.Caliburn;

		public override bool Interact(GamePlayer player)
		{
			if (!base.Interact(player))
				return false;

			if (player.CharacterClass.ID == (int) TrainedClass)
			{
				player.Out.SendMessage(Name + " says, \"Hold it level, " + player.Name + ". The sword is only the candle. We are here about the flame.\"",
					eChatType.CT_Say, eChatLoc.CL_ChatWindow);
				OfferTraining(player);
			}
			else
			{
				player.Out.SendMessage(Name + " says, \"That blade of yours is only a blade. Look for your teacher elsewhere.\"", eChatType.CT_Say, eChatLoc.CL_ChatWindow);
				CheckChampionTraining(player);
			}

			return true;
		}
	}
}
