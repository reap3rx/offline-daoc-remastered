/*
 * The Bannerets' trainers (the class was the King / Queen at first: their mobs keep this ClassType).
 */
using DOL.GS.PacketHandler;

namespace DOL.GS.Trainer
{
	[NPCGuildScript("Banneret Trainer", eRealm.Albion)]
	public class KingTrainer : GameTrainer
	{
		public override eCharacterClass TrainedClass => eCharacterClass.King;

		public override bool Interact(GamePlayer player)
		{
			if (!base.Interact(player))
				return false;

			if (player.CharacterClass.ID == (int)TrainedClass)
			{
				player.Out.SendMessage(Name + " raises a hand. \"Captain. Slash and Parry keep you alive; Fealty brings you your knight, " +
					"and the court when your horn calls it; Command is for everyone who follows your banner.\"",
					eChatType.CT_Say, eChatLoc.CL_ChatWindow);
				OfferTraining(player);
			}
			else
			{
				player.Out.SendMessage(Name + " says, \"I teach those who would lead, traveler. You have your own road.\"", eChatType.CT_Say, eChatLoc.CL_ChatWindow);
				CheckChampionTraining(player);
			}

			return true;
		}
	}
}
