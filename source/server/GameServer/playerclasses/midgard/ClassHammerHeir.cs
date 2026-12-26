/*
 * Hammer-Heir - Ryan's Midgard thrower (Offline DAoC Remastered, 2026-12-25).
 *
 * An heir of Brokk and Eitri, who forged Mjolnir: throws the hammer, fights on with bare fists while it lies among his foes,
 * and calls it home or leaps to it (gameobjects/ActionCombat/Hammers.cs). Hammers only, no shield; studded, then chain.
 *
 * Skill lines: Hammer, Hammercraft, Parry.
 */
using System.Collections.Generic;
using DOL.GS.Realm;

namespace DOL.GS.PlayerClass
{
	[CharacterClass((int)eCharacterClass.HammerHeir, "Hammer-Heir", "Viking")]
	public class ClassHammerHeir : ClassViking
	{
		private static readonly string[] Titles =
		{
			"Bellows Boy", "Iron Thrower", "Spark of the Forge", "Heir of Eitri", "Heir of Brokk", "Anvil's Voice", "Breaker of Shields",
			"Bane of Giants", "Thunder's Smith", "Hand of Mjolnir",
		};

		public ClassHammerHeir()
			: base()
		{
			m_profession = "PlayerClass.Profession.HouseofThor";
			m_specializationMultiplier = 20;
			m_primaryStat = eStat.STR;
			m_secondaryStat = eStat.CON;
			m_tertiaryStat = eStat.DEX;
			m_manaStat = eStat.UNDEFINED;
			m_wsbase = 338;
			m_baseHP = 820;
		}

		public override eClassType ClassType => eClassType.Hybrid;
		public override bool CanUseLefthandedWeapon => false;
		public override bool HasAdvancedFromBaseClass() => true;

		public override string GetTitle(GamePlayer player, int level) =>
			level < 5 ? base.GetTitle(player, level) : Titles[System.Math.Min(level / 5, Titles.Length) - 1];

		public override List<PlayerRace> EligibleRaces => new List<PlayerRace>()
		{
			PlayerRace.Dwarf, PlayerRace.Norseman, PlayerRace.Troll,
		};
	}
}
