/*
 * Geisbound - Ryan's second Hibernian class (Offline DAoC Remastered, 2026-12-24).
 *
 * A Celtic spear fighter in reinforced armor whose strength is a sworn vow: kept, it grows stroke by stroke; broken, it is
 * ruin (gameobjects/ActionCombat/Geasa.cs). Slow to start, strongest in a long fight that holds still.
 *
 * Skill lines: Celtic Spear, Geasa (how fast the strokes come, the vows and what they are spent on), Parry.
 */
using System.Collections.Generic;
using DOL.GS.Realm;

namespace DOL.GS.PlayerClass
{
	[CharacterClass((int)eCharacterClass.Geisbound, "Geisbound", "Guardian")]
	public class ClassGeisbound : CharacterClassBase
	{
		private static readonly string[] Titles =
		{
			"Oathling", "Ford Warden", "Spear of the Tuath", "Bound of Honor", "Hound of the Vow", "Cutter of Ogham", "Champion of the Ford",
			"Unforsworn", "Bearer of the Gae Bulg", "The Hound of Ulster",
		};

		public ClassGeisbound()
			: base()
		{
			m_profession = "PlayerClass.Profession.PathofFocus";
			m_specializationMultiplier = 20;
			m_primaryStat = eStat.STR;
			m_secondaryStat = eStat.CON;
			m_tertiaryStat = eStat.DEX;
			m_manaStat = eStat.UNDEFINED;
			m_wsbase = 400;
			m_baseHP = 860;
		}

		public override eClassType ClassType => eClassType.Hybrid;
		public override bool CanUseLefthandedWeapon => false;
		public override bool HasAdvancedFromBaseClass() => true;
		public override GameTrainer.eChampionTrainerType ChampionTrainerType() => GameTrainer.eChampionTrainerType.Guardian;

		public override string GetTitle(GamePlayer player, int level) =>
			level < 5 ? base.GetTitle(player, level) : Titles[System.Math.Min(level / 5, Titles.Length) - 1];

		public override List<PlayerRace> EligibleRaces => new List<PlayerRace>()
		{
			PlayerRace.Celt, PlayerRace.Firbolg, PlayerRace.Sylvan,
		};
	}
}
