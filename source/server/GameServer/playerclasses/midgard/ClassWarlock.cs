/*
 * Warlock - reimagined for Offline DAoC Remastered (2026-12-25). The old one kept spells in chambers; so does this one, each with
 * an omen on it: loosed as the omen comes true, a hex is a terrible thing (gameobjects/ActionCombat/Chambers.cs).
 *
 * Skill lines: Cursing (harm), Hexing (what binds and drains), Witchcraft (the omens and the ward-songs). Cloth and staff.
 */
using System.Collections.Generic;
using DOL.GS.Realm;

namespace DOL.GS.PlayerClass
{
	[CharacterClass((int)eCharacterClass.Warlock, "Warlock", "Mystic")]
	public class ClassWarlock : ClassMystic
	{
		private static readonly string[] Titles =
		{
			"Listener", "Spirit-Caller", "Singer of Wards", "Keeper of Whispers", "Reader of Omens", "Chamberlain of Hel", "Raven's Confidant",
			"Voice at the Threshold", "Daughter of Hel", "The Last Omen",
		};

		public ClassWarlock()
			: base()
		{
			m_profession = "PlayerClass.Profession.HouseofHel";
			m_specializationMultiplier = 10;
			m_primaryStat = eStat.PIE;
			m_secondaryStat = eStat.DEX;
			m_tertiaryStat = eStat.QUI;
			m_manaStat = eStat.PIE;
		}

		public override bool HasAdvancedFromBaseClass() => true;

		public override string GetTitle(GamePlayer player, int level)
		{
			string t = level < 5 ? base.GetTitle(player, level) : Titles[System.Math.Min(level / 5, Titles.Length) - 1];
			return t == "Daughter of Hel" && player?.Gender == eGender.Male ? "Son of Hel" : t;
		}

		public override List<PlayerRace> EligibleRaces => new List<PlayerRace>()
		{
			PlayerRace.Dwarf, PlayerRace.Kobold, PlayerRace.Norseman,
		};
	}
}
