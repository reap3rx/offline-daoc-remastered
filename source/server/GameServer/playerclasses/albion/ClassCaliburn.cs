/*
 * Caliburn - Ryan's Albion battlemage (Offline DAoC Remastered, 2026-12-24).
 *
 * A two-handed sword in studded armor with the magic of Albion cast through it: brands laid on the blade for a few blows,
 * given to whole crowds by the right styles (gameobjects/ActionCombat/Brands.cs). Bare steel, a lesser blade than a
 * Paladin's or an Armsman's.
 *
 * Skill lines: Two Handed, Spellbrand (the magics, how many blows they last, two at once), Parry.
 */
using System.Collections.Generic;
using DOL.GS.Realm;

namespace DOL.GS.PlayerClass
{
	[CharacterClass((int)eCharacterClass.Caliburn, "Caliburn", "Fighter")]
	public class ClassCaliburn : CharacterClassBase
	{
		private static readonly string[] Titles =
		{
			"Hedge Blade", "Spark-Bearer", "Rune Squire", "Brand Bearer", "Knight of the Six Fires", "Blade of the Lake", "Stormbrand",
			"Master of Brands", "Merlin's Right Hand", "Keeper of Caliburn",
		};

		public ClassCaliburn()
			: base()
		{
			m_profession = "PlayerClass.Profession.HouseofPendragon";
			m_specializationMultiplier = 20;
			m_primaryStat = eStat.STR;
			m_secondaryStat = eStat.INT;
			m_tertiaryStat = eStat.CON;
			m_manaStat = eStat.INT;
			m_wsbase = 430;
			m_baseHP = 760;
		}

		public override eClassType ClassType => eClassType.Hybrid;
		public override bool CanUseLefthandedWeapon => false;
		public override bool HasAdvancedFromBaseClass() => true;
		public override GameTrainer.eChampionTrainerType ChampionTrainerType() => GameTrainer.eChampionTrainerType.Fighter;

		public override string GetTitle(GamePlayer player, int level) =>
			level < 5 ? base.GetTitle(player, level) : Titles[System.Math.Min(level / 5, Titles.Length) - 1];

		public override List<PlayerRace> EligibleRaces => new List<PlayerRace>()
		{
			PlayerRace.Briton, PlayerRace.Avalonian, PlayerRace.Saracen,
		};
	}
}
