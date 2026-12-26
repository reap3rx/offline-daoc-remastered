/*
 * Banneret - Ryan's Albion leader (Offline DAoC Remastered; class 64). First made as the King / Queen (October 2026), made over
 * on Christmas Day 2026.
 *
 * One sworn knight at his side, a court that comes when he calls it with horn and sword, and decrees that strengthen whoever
 * fights beside him (gameobjects/ActionCombat/Banneret.cs). Alone, an average fighter: one-handed slashing weapons, no shield,
 * studded leather and then chain.
 *
 * Skill lines: Slash, Fealty (the knight and the court), Majesty (shown as Command: the decrees), Parry. What was the King's
 * in the database is turned into this at the server's start (scripts/dbupdater/BanneretUpdate.cs).
 */
using System.Collections.Generic;
using DOL.GS.Realm;

namespace DOL.GS.PlayerClass
{
	[CharacterClass((int)eCharacterClass.King, "Banneret", "Fighter")]
	public class ClassBanneret : CharacterClassBase
	{
		private static readonly string[] Titles =
		{
			"Pennon Bearer", "Horn-Caller", "Captain of Pikes", "Master of Archers", "Field Captain", "Lord of the Muster", "Warden of the March",
			"Marshal of Camelot", "Lord Marshal", "Banner of Pendragon",
		};

		public ClassBanneret()
			: base()
		{
			m_profession = "PlayerClass.Profession.HouseofPendragon";
			m_specializationMultiplier = 22;
			m_primaryStat = eStat.STR;
			m_secondaryStat = eStat.DEX;
			m_tertiaryStat = eStat.QUI;
			// The court answers to presence.
			m_manaStat = eStat.CHR;
			m_wsbase = 345;                          // (his own blade is the least of what he brings)
			m_baseHP = 820;
		}

		public override eClassType ClassType => eClassType.Hybrid;
		public override ushort MaxPulsingSpells => 1;
		public override bool CanUseLefthandedWeapon => false;
		public override bool HasAdvancedFromBaseClass() => true;
		public override GameTrainer.eChampionTrainerType ChampionTrainerType() => GameTrainer.eChampionTrainerType.Fighter;

		public override string GetTitle(GamePlayer player, int level) =>
			level < 5 ? base.GetTitle(player, level) : Titles[System.Math.Min(level / 5, Titles.Length) - 1];

		public override List<PlayerRace> EligibleRaces => new List<PlayerRace>()
		{
			PlayerRace.Briton, PlayerRace.Avalonian, PlayerRace.Highlander,
		};
	}
}
