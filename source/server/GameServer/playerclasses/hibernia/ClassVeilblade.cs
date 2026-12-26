/*
 * Veilblade - Ryan's Hibernian illusion duelist (Offline DAoC Remastered, designed with him 2026-12-24).
 *
 * A light fighter with one quick blade, wrapped in the feth fiada - the mist the Tuatha De Danann hid themselves in. Its
 * evades, its side and back styles and its chains leave echoes of it in the mist (gameobjects/ActionCombat/Echoes.cs):
 * they strike with it, monsters take them for it, and it spends them - to change places, to burst, to bewilder, to vanish.
 * Low health and no shield: hard to pin down, weak in a long fight against one great foe.
 *
 * Skill lines: Piercing, Veilcraft (how many echoes, how hard they strike and burst, the four abilities), Parry.
 */
using System.Collections.Generic;
using DOL.GS.Realm;

namespace DOL.GS.PlayerClass
{
	[CharacterClass((int)eCharacterClass.Veilblade, "Veilblade", "Stalker")]
	public class ClassVeilblade : CharacterClassBase
	{
		private static readonly string[] Titles =
		{
			"Wisp", "Mist Walker", "Veil Dancer", "Echo Weaver", "Shimmerblade", "Veil Adept", "Mist Duelist", "Phantom of the Sidhe",
			"Keeper of the Feth Fiada", "Master of Echoes",
		};

		public ClassVeilblade()
			: base()
		{
			m_profession = "PlayerClass.Profession.PathofEssence";
			m_specializationMultiplier = 22;
			m_primaryStat = eStat.DEX;
			m_secondaryStat = eStat.QUI;
			m_tertiaryStat = eStat.CON;
			m_manaStat = eStat.UNDEFINED;
			m_wsbase = 285;                          // (the weakest arm of all who fight hand to hand: the echoes are its damage)
			m_baseHP = 720;
		}

		public override eClassType ClassType => eClassType.Hybrid;
		public override bool CanUseLefthandedWeapon => false;
		public override bool HasAdvancedFromBaseClass() => true;
		public override GameTrainer.eChampionTrainerType ChampionTrainerType() => GameTrainer.eChampionTrainerType.Stalker;

		public override string GetTitle(GamePlayer player, int level) =>
			level < 5 ? base.GetTitle(player, level) : Titles[System.Math.Min(level / 5, Titles.Length) - 1];

		public override List<PlayerRace> EligibleRaces => new List<PlayerRace>()
		{
			PlayerRace.Celt, PlayerRace.Elf, PlayerRace.Lurikeen,
		};
	}
}
