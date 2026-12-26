/*
 * Action Combat: an opt-in, player-only way to fight in melee (the owner's design, 2026-10-26).
 *
 * Classic DAoC rules stay for everyone else - mobs, gamebots, companions, and any player who leaves it off.
 * With it on (/ac on, the Godot client's F9):
 *   - No auto-attack, and nothing queues (owner 2026-11-01): a click does something only if it can right now.
 *     A plain swing (/ac swing) can come as soon as QuickMinMs after the last one - 0.75 s for the quickest weapons
 *     to 1.75 s for the slowest - and lands for the share of its damage the weapon has recovered: full damage once
 *     its whole classic swing time has passed, less before (damage per second is the classic game's either way).
 *   - Styles want the whole swing time since the last blow (a reactive excepted: it answers its opening at once).
 *     Their lights (and the held attack's glow) come on only when a press would fire one; a press while dark does
 *     nothing. Holding the attack button and letting go fires the best anytime style (/ac style anytime); the
 *     Position, Reactive and Chain buttons fire the best usable style of that kind.
 *   - Your swings never miss in range (no miss, no level fumble) and always whiff out of range. Monsters still
 *     evade, parry and block at random; if they turn aside one of your STYLES it costs you endurance (no stumble).
 *   - Your own defense is timing, not dice (owner 2026-10-28): a parry press (/ac parry) opens a short window -
 *     0.2 s untrained, wider with Parry spec and Mastery of Parrying. A blow landing in it is Parried (unlocking
 *     parry reactives) and you take only part of it - less the more Parry you have. With a shield the press is a
 *     block: a narrower window (0.15 s, wider with Shields / Mastery of Blocking) that saves more of the blow.
 *     A dodge (/ac dodge) is the narrowest (0.1 s, wider with Evade / Dodger) and avoids the whole blow. A press
 *     that catches something is free; in combat one that catches nothing costs endurance - a reactive style's for
 *     a parry, half again for a block, twice for a dodge. Holding guard (/ac guard on) softens every blow at an
 *     endurance cost.
 *   - Monsters fighting you wind up for WindupMs before their blow lands, and your client is told (a cue to
 *     time the parry on).
 *   - Swinging early tires you (owner 2026-11-09): in combat, a plain swing before the weapon's whole swing time costs
 *     endurance - QuickSwingMaxEnduranceShare (5%) of your maximum at its soonest, nothing at the whole swing time;
 *     with none left you still swing. Dual wielders' plain swings come round faster with Dual Wield / Celtic Dual /
 *     Left Axe spec (PlainSwingMs).
 *   - Fighting several at once (owner 2026-11-09): a timed dodge / parry / block that catches a blow starts a chain -
 *     for a short window after it, blows from OTHER monsters are turned aside the same way, one per monster, as many
 *     monsters as the chain has charges: Evade I-VII 1-7 charges over 0.5-2 s; Riposte 1-7 (Parry 7, 14, 21, 29,
 *     36, 43, 50) over 0.75-3 s; Shields 1-50 0-7 charges plus 1 / 2 / 3 for a small / medium / large shield over
 *     1-4 s. A parry chain and a small shield cover your front, a medium shield 270 degrees, a large one all round;
 *     a dodge chain any side. Every parry (timed or chained) by someone with Riposte 1+ strikes back: half an
 *     off-hand swing dual wielding, else 15% of a main-hand swing.
 *   - What a parry / block saves depends on spec and on the armor the blow lands on (owner 2026-11-09): its armor
 *     rating (AF with your buffs, raised by its absorb) against a buffed plate wearer's of your level. At spec 50,
 *     a block saves 85% (cloth) to 95% (buffed plate), a parry 70% to 85%; never all of it.
 * The client and server talk through "#AC|..." system lines the Godot client takes out of the chat.
 */
using System;
using System.Collections.Generic;
using System.Text;
using DOL.Database;
using DOL.GS.PacketHandler;
using DOL.GS.Styles;

namespace DOL.GS
{
	public enum eActionDefense : byte
	{
		None = 0,
		Parry = 1,
		Block = 2,
		Dodge = 3,
		Guard = 4,
		Ward = 5       // a caster's mana shield (ManaShield.cs)
	}

	public sealed class ActionCombatState
	{
		public bool Enabled;
		public bool SwingQueued;
		public long ParryPressedAt = -100000;
		public long ParryReadyAt;
		public bool ParryOnly;                 // the press was "parry, not block" (a shield carried: Shift + right mouse)
		public bool ParryAnswered;             // the press caught a blow (else, in combat, it costs endurance)
		public int ParryWindowMs = 200;        // this press's window (parry or block, by skill)
		public long DodgeAt = -100000;
		public int DodgeWindowMs;
		public long DodgeReadyAt;
		public bool DodgeAnswered;
		public long CounterAt = -100000;       // a caster's staff counter released (CasterCounter)
		public bool CounterAnswered;
		public string LastWindows = "";
		public bool Guarding;
		public bool Warding;                   // the Mana Shield is up (ManaShield.cs)
		public long WardRaisedAt = -100000;
		public bool WardPerfectUsed;
		public bool FumblePending;
		// The multi-foe chain started by a timed defense that caught a blow (ActionCombat.StartChain).
		public eActionDefense ChainKind;
		public long ChainUntil;
		public int ChainLeft;
		public GameLiving ChainFrom;
		public HashSet<GameLiving> ChainUsed = new();
		// A reaction answers one opening: the blow you parried / blocked / dodged (the enemy's attack), or your own
		// blow it turned aside. Once a reactive style is used on it, it is spent until a new one comes.
		public AttackData SpentEnemyOpening;
		public AttackData SpentOwnOpening;
		// The last style's blow (WeaponAction): chains follow it, plain swings don't count (owner 2026-11-10).
		public AttackData LastStyleData;
		public long LastStyleAt = -100000;      // when it went
		public int LastStyleFullMs = 1;         // the weapon's whole swing time then
		public long LastPositionalAt = -100000; // when your last positional style went (its own reuse clock)
		public long FumbledUntil;
		public long LastSwingAt = -100000;     // when your last blow (or whiff) went
		public int LastSwingFullMs = 1;         // that weapon's whole swing time then (full damage, styles ready)
		public string LastReady = "";
		public ECSGameTimer SheathTimer;       // the positional's light while the weapon is away (SheathTick)
		public long NextReadyCheck;
		// Archery: a drawn shot (normal or critical), held until it is loosed.
		public bool Drawing;
		public bool DrawCrit;                  // (the Critical stage is in reach: Critical Shot known, a standing draw)
		public string DrawKind = "archer";     // archer / basic (no bow spec: a pulling shot) / move (shooting on the move)
		public int DrawQuickMs, DrawCritMs, DrawOverMs;
		public long DrawStart;
		public int DrawFullMs;
		public bool Overdrawing;
		public ECSGameTimer DrawTimer;
		public long NextShotAt;                // shots are at least ShotDelayMs apart
		// The player's own style picks per slot (ActionCombat.StyleSlots): style ID; a slot not here is "best usable".
		public Dictionary<string, int> StylePicks;
	}

	public static class ActionCombat
	{
		public const string ParamKey = "ActionCombat";
		public const string Prefix = "#AC|";

		public const int WindupMs = 600;           // a monster's telegraphed wind-up before its blow lands
		// The timed windows (owner 2026-10-28: "very small at low skill, and get easier with levels"): the base, what
		// each point of spec (Evade level for a dodge) adds, and what each level of the matching realm ability adds.
		public const int ParryWindowBaseMs = 200;
		public const int BlockWindowBaseMs = 150;
		public const int DodgeWindowBaseMs = 100;
		public const int WindowPerSpecMs = 3;      // Parry / Shields: spec 50 = +147 ms
		public const int WindowPerEvadeMs = 30;    // Evade VII = +210 ms
		public const int WindowPerRealmAbilityMs = 20;
		public const int ParryCooldownMs = 500;    // after the window closes, no new press before this (owner 2026-10-27: no spam)
		public const int MissedDefenseRating = 7;  // a missed press with no reactive style known: a typical reactive's cost
		public const double MissedBlockCost = 1.5; // a missed block / dodge costs this many missed parries (owner 2026-10-28)
		public const double MissedDodgeCost = 2.0;
		public const int IdlePollMs = 50;          // how often an idle attack action checks for a click
		public const double GuardFactor = 0.75;    // damage taken while holding guard
		public const double GuardShieldFactor = 0.6;

		// ------------------------------------------------------------------ early swings tire you (owner 2026-11-09)

		public const double QuickSwingMaxEnduranceShare = 0.05;   // (owner 2026-11-09: 15% was too much)

		/// <summary>The share of maximum endurance a plain swing this long after the last blow costs: the most at its
		/// soonest, falling evenly to nothing at the weapon's whole swing time.</summary>
		public static double QuickSwingEnduranceShare(long elapsedMs, int fullMs)
		{
			if (fullMs <= 0 || elapsedMs >= fullMs)
				return 0.0;

			int soonest = Math.Min(QuickMinMs(fullMs), fullMs - 1);

			if (elapsedMs <= soonest)
				return QuickSwingMaxEnduranceShare;

			return QuickSwingMaxEnduranceShare * (fullMs - elapsedMs) / (double) (fullMs - soonest);
		}

		/// <summary>What a plain swing now costs this player (0 out of combat or at the whole swing time). Never a reason
		/// not to swing (owner 2026-11-09: "still able to do a basic swing even if their stamina is gone") - it takes
		/// what endurance there is.</summary>
		public static int QuickSwingCost(GamePlayer player)
		{
			if (!player.InCombat)
				return 0;

			double share = QuickSwingEnduranceShare(SinceLastSwing(player), PlainSwingMs(player));
			return share <= 0 ? 0 : (int) Math.Ceiling(player.MaxEndurance * share);
		}

		// ------------------------------------------------------------------ fighting several at once (owner 2026-11-09)

		public static readonly int[] RiposteSpecs = { 7, 14, 21, 29, 36, 43, 50 };

		public static int RiposteRank(int parrySpec)
		{
			int rank = 0;

			foreach (int at in RiposteSpecs)
			{
				if (parrySpec >= at)
					rank++;
			}

			return rank;
		}

		/// <summary>Evade I-VII: 1-7 other monsters within 0.5-2 s of the dodge.</summary>
		public static (int Charges, int WindowMs) EvadeChainFor(int evade)
		{
			int e = Math.Clamp(evade, 0, 7);
			return e == 0 ? (0, 0) : (e, 500 + (e - 1) * 250);
		}

		/// <summary>Riposte 1-7: 1-7 other monsters within 0.75-3 s of the parry.</summary>
		public static (int Charges, int WindowMs) ParryChainFor(int parrySpec) => ParryChainForRank(RiposteRank(parrySpec));

		public static (int Charges, int WindowMs) ParryChainForRank(int rank)
		{
			int r = Math.Clamp(rank, 0, 7);
			return r == 0 ? (0, 0) : (r, 750 + (r - 1) * 375);
		}

		/// <summary>The Riposte ability's level (I-VII): trained with Parry at 7, 14, 21, 29, 36, 43 and 50 - the database's
		/// SpecXAbility rows (db-changes 2026-11-09-riposte-ability.sql), so it shows in the trainer's preview and the
		/// abilities list like any other (owner 2026-11-09).</summary>
		public const string RiposteAbility = "Riposte";

		public static int RiposteLevel(GamePlayer player) => player.GetAbilityLevel(RiposteAbility);

		/// <summary>Shields 1-50: one more attacker for every 15 Shields (Shield Mastery I-III at 15, 30, 45), plus the
		/// shield's size (1 small, 2 medium, 3 large), within 1-4 s - a large shield at 45 covers 6 (owner 2026-11-20: "+1
		/// targets for every 15 levels of shield, plus shield size ... 10 attackers might be too overpowered").</summary>
		public static (int Charges, int WindowMs) BlockChainFor(int shieldSpec, int shieldSize)
		{
			if (shieldSpec <= 0)
				return (0, 0);

			int s = Math.Clamp(shieldSpec, 1, 50);
			return (s / ShieldBoost.MasteryStep + Math.Clamp(shieldSize, 1, 3), 1000 + (s - 1) * 3000 / 49);
		}

		/// <summary>How far round a chained block reaches: small shield the front, medium 270 degrees, large all round.</summary>
		public static int BlockChainArc(int shieldSize) => shieldSize >= 3 ? 360 : shieldSize == 2 ? 270 : 180;

		private static int ShieldSize(GamePlayer player)
		{
			DbInventoryItem left = player.ActiveLeftWeapon;
			return left == null ? 1 : Math.Clamp(left.Type_Damage, 1, 3);
		}

		/// <summary>A timed defense caught a blow from `from`: a new chain for the others (replacing any running).</summary>
		private static void StartChain(GamePlayer player, ActionCombatState state, eActionDefense kind, GameLiving from, long now)
		{
			(int charges, int window) = kind switch
			{
				eActionDefense.Dodge => EvadeChainFor(player.GetAbilityLevel(Abilities.Evade)),
				eActionDefense.Block => BlockChainFor(player.GetModifiedSpecLevel(Specs.Shields), ShieldSize(player)),
				eActionDefense.Parry => ParryChainForRank(RiposteLevel(player)),
				_ => (0, 0)
			};

			state.ChainKind = kind;
			state.ChainLeft = charges;
			state.ChainUntil = charges > 0 ? now + window : 0;
			state.ChainFrom = from;
			state.ChainUsed.Clear();
		}

		/// <summary>A blow the running chain turns aside: a different monster from the one that started it, one not yet
		/// turned aside in this chain, inside the window, on the side the chain covers.</summary>
		private static eActionDefense ChainFor(GamePlayer player, ActionCombatState state, AttackData ad, long now)
		{
			if (state.ChainLeft <= 0 || now > state.ChainUntil || ad.Attacker == state.ChainFrom || state.ChainUsed.Contains(ad.Attacker))
				return eActionDefense.None;

			switch (state.ChainKind)
			{
				case eActionDefense.Dodge:
					return eActionDefense.Dodge;
				case eActionDefense.Parry:
					return ad.IsMeleeAttack && player.IsObjectInFront(ad.Attacker, 180) && player.ActiveWeapon != null
						? eActionDefense.Parry : eActionDefense.None;
				case eActionDefense.Block:
				{
					if (!HasShield(player))
						return eActionDefense.None;

					int arc = BlockChainArc(ShieldSize(player));
					return arc >= 360 || player.IsObjectInFront(ad.Attacker, arc) ? eActionDefense.Block : eActionDefense.None;
				}
			}

			return eActionDefense.None;
		}

		/// <summary>The riposte: every parry by someone with Riposte 1+ strikes the parried monster back a moment later.
		/// Dual wielding, half an off-hand swing; else 15% of a main-hand swing. No styles, procs or damage adds.</summary>
		public const double RiposteDualWieldShare = 0.5;
		public const double RiposteShare = 0.15;
		public const int RiposteDelayMs = 250;

		private static void Riposte(GamePlayer player, GameLiving attacker)
		{
			if (attacker == null || RiposteLevel(player) <= 0)
				return;

			new ECSGameTimer(player, _ =>
			{
				if (!player.IsAlive || !attacker.IsAlive || player.IsIncapacitated || !player.attackComponent.AttackState ||
					!player.IsWithinRadius(attacker, player.attackComponent.AttackRange + 50))
					return 0;

				DbInventoryItem main = player.ActiveWeapon;
				DbInventoryItem left = player.ActiveLeftWeapon;
				bool dual = left != null && (eObjectType) left.Object_Type is not eObjectType.Shield && main != null &&
					player.attackComponent.CanUseLefthandedWeapon;
				DbInventoryItem weapon = dual ? left : main;

				if (weapon == null)
					return 0;

				double share = dual ? RiposteDualWieldShare : RiposteShare;
				int speed = player.attackComponent.AttackSpeed(weapon);
				WeaponAction action = new(player, attacker, weapon, null, share, speed, null);
				AttackData counter = player.attackComponent.LivingMakeAttack(action, attacker, weapon, null, share, speed, false, true);

				if (counter.AttackResult is eAttackResult.HitUnstyled or eAttackResult.HitStyle)
				{
					player.DealDamage(counter);
					player.Out.SendMessage($"You riposte {attacker.GetName(0, false)} for {counter.Damage + counter.CriticalDamage} damage!", eChatType.CT_YouHit, eChatLoc.CL_SystemWindow);
					Send(player, $"riposte|{attacker.ObjectID}|{counter.Damage + counter.CriticalDamage}");
				}

				return 0;
			}, RiposteDelayMs);
		}
		// A plain swing's soonest (owner 2026-11-01): 0.75 s for the quickest weapons (a 2.0 s swing time or less) to
		// 1.75 s for the slowest (5.5 s and up), in between by the weapon's swing time now (quickness, haste in it).
		public const int QuickMinFastMs = 750;
		public const int QuickMinSlowMs = 1750;

		// The power attack (an anytime style) about 1 s after the last blow (owner 2026-11-01: holding the button is the
		// wait), never sooner than a plain swing could go; its damage grows over the swing time like a plain swing's.
		public const int AnytimeMinMs = 1000;

		public static int AnytimeSoonestMs(int fullMs) => Math.Max(AnytimeMinMs, QuickMinMs(fullMs));

		public static int QuickMinMs(int fullMs) =>
			Math.Clamp(QuickMinFastMs + (int) ((fullMs - 2000) * (QuickMinSlowMs - QuickMinFastMs) / 3500.0), QuickMinFastMs, QuickMinSlowMs);

		/// <summary>The share of a plain swing's damage after this long since the last blow (full at the whole swing time).</summary>
		public static double QuickDamageFor(long elapsedMs, int fullMs) =>
			fullMs <= 0 ? 1.0 : Math.Clamp(elapsedMs / (double) fullMs, 0.0, 1.0);

		/// <summary>The weapon's whole swing time now (ms).</summary>
		public static int FullSwingMs(GamePlayer player) =>
			Math.Max(1, player.attackComponent.AttackSpeed(player.ActiveWeapon, player.ActiveLeftWeapon));

		/// <summary>
		/// A plain swing's whole time (full damage) with two weapons (owner 2026-11-09: "if you're trained high in any of
		/// the dual wield skill lines, that basic swing timer should be faster and faster"): Dual Wield, Celtic Dual or
		/// Left Axe at 50 bring it in by DualWieldQuickestShare. The off-hand still joins a share of swings by the classic
		/// left-hand chance. Styles keep the whole swing time.
		/// </summary>
		public const double DualWieldQuickestShare = 0.25;

		public static double DualWieldSwingFactor(int dualSpec) =>
			1.0 - DualWieldQuickestShare * Math.Clamp(dualSpec, 0, 50) / 50.0;

		public static int DualWieldSpec(GamePlayer player)
		{
			DbInventoryItem left = player.ActiveLeftWeapon;

			if (left == null || (eObjectType) left.Object_Type is eObjectType.Shield || player.ActiveWeapon == null ||
				!player.attackComponent.CanUseLefthandedWeapon || player.ActiveWeaponSlot is not eActiveWeaponSlot.Standard)
				return 0;

			return Math.Max(player.GetModifiedSpecLevel(Specs.Dual_Wield),
				Math.Max(player.GetModifiedSpecLevel(Specs.Celtic_Dual), player.GetModifiedSpecLevel(Specs.Left_Axe)));
		}

		public static int PlainSwingMs(GamePlayer player) =>
			Math.Max(1, (int) (FullSwingMs(player) * DualWieldSwingFactor(DualWieldSpec(player))));

		public static long SinceLastSwing(GamePlayer player) => GameLoop.GameLoopTime - Get(player).LastSwingAt;

		/// <summary>A plain swing could go now (its soonest time past, not stumbling).</summary>
		public static bool SwingReady(GamePlayer player)
		{
			ActionCombatState state = Get(player);
			return GameLoop.GameLoopTime >= state.FumbledUntil && SinceLastSwing(player) >= QuickMinMs(PlainSwingMs(player));
		}

		/// <summary>The weapon has recovered fully: a style could go now (not stumbling).</summary>
		public static bool Recovered(GamePlayer player)
		{
			ActionCombatState state = Get(player);
			return GameLoop.GameLoopTime >= state.FumbledUntil && SinceLastSwing(player) >= Math.Min(state.LastSwingFullMs, FullSwingMs(player));
		}

		/// <summary>A blow (or a whiff) just went: the clocks for the next swing and the next style start now.</summary>
		public static void MarkSwing(GamePlayer player, int fullMs)
		{
			ActionCombatState state = Get(player);
			state.LastSwingAt = GameLoop.GameLoopTime;
			state.LastSwingFullMs = Math.Max(1, fullMs);
			int plain = Math.Max(1, (int) (state.LastSwingFullMs * DualWieldSwingFactor(DualWieldSpec(player))));   // (the plain swing's arc)
			Send(player, $"timer|{plain}|{QuickMinMs(plain)}|{AnytimeSoonestMs(state.LastSwingFullMs)}");
		}

		public static bool IsActive(GameLiving living)
		{
			return living is GamePlayer player && player.ActionCombat is { Enabled: true };
		}

		public static ActionCombatState Get(GamePlayer player)
		{
			if (player.ActionCombat != null)
				return player.ActionCombat;

			player.ActionCombat = new ActionCombatState { Enabled = LoadEnabled(player) };
			EnsureSheathPoll(player);
			return player.ActionCombat;
		}

		public static void Send(GamePlayer player, string line)
		{
			NewClient.Send(player, Prefix + line);

			if (player.ActionCombat?.SheathTimer == null)
				EnsureSheathPoll(player);        // (whatever reaches the client first after login starts the sheath poll)
		}

		// ------------------------------------------------------------------ the toggle (kept on the character)

		private static bool LoadEnabled(GamePlayer player)
		{
			DbCoreCharacterXCustomParam record = DOLDB<DbCoreCharacterXCustomParam>.SelectObject(
				DB.Column("DOLCharactersObjectId").IsEqualTo(player.ObjectId).And(DB.Column("KeyName").IsEqualTo(ParamKey)));
			return record != null && record.Value == "1";
		}

		public static void SetEnabled(GamePlayer player, bool on)
		{
			ActionCombatState state = Get(player);
			state.Enabled = on;
			state.SwingQueued = false;
			state.Guarding = false;
			state.Warding = false;
			state.FumblePending = false;
			state.LastReady = "";

			DbCoreCharacterXCustomParam record = DOLDB<DbCoreCharacterXCustomParam>.SelectObject(
				DB.Column("DOLCharactersObjectId").IsEqualTo(player.ObjectId).And(DB.Column("KeyName").IsEqualTo(ParamKey)));

			if (record == null)
				GameServer.Database.AddObject(new DbCoreCharacterXCustomParam(player.ObjectId, ParamKey, on ? "1" : "0"));
			else
			{
				record.Value = on ? "1" : "0";
				GameServer.Database.SaveObject(record);
			}

			Send(player, "mode|" + (on ? "1" : "0"));
			SendWindows(player, true);
			EnsureSheathPoll(player);
		}

		// ------------------------------------------------------------------ attacking

		public static GameLiving AttackableTarget(GamePlayer player)
		{
			if (player.TargetObject is not GameLiving target || !target.IsAlive || target.ObjectState is not GameObject.eObjectState.Active)
				return null;

			return GameServer.ServerRules.IsAllowedToAttack(player, target, true) ? target : null;
		}

		/// <summary>Puts the player in attack mode on their target if needed. False (and a whiff) if there is nothing to hit.</summary>
		public static bool EnsureAttacking(GamePlayer player)
		{
			if (player.ActiveWeaponSlot is eActiveWeaponSlot.Distance)
			{
				player.Out.SendMessage("Action combat is melee only for now - switch to a melee weapon.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
				return false;
			}

			GameLiving target = AttackableTarget(player);

			if (target == null)
			{
				Send(player, "whiff");
				return false;
			}

			if (!player.attackComponent.AttackState)
				player.attackComponent.RequestStartAttack(target);

			return true;
		}

		public static void QueueSwing(GamePlayer player)
		{
			ActionCombatState state = Get(player);

			// Too soon after the last blow: nothing (no queue - press again when it can go).
			if (!SwingReady(player))
				return;

			if (!EnsureAttacking(player))
				return;

			state.Guarding = false;
			state.SwingQueued = true;
			player.styleComponent.NextCombatStyle = null;
			player.styleComponent.NextCombatBackupStyle = null;
			player.attackComponent.attackAction?.ExpediteMeleeTick();
		}

		/// <summary>"anytime", "position", "reactive", "chain" or "aoe" (the held style button: the best sweep you know -
		/// StyleRework's cleaves): queue the best usable style of that kind.</summary>
		public static void QueueStyle(GamePlayer player, string kind)
		{
			ActionCombatState state = Get(player);
			Style style = Resolve(player, kind);

			// Position / Reactive / Chain do nothing unless their condition is met (no swing, no air punch).
			if (style == null && kind != "anytime")
				return;

			// No anytime style ready (none known, or the weapon not recovered): the release is a plain swing if one
			// can go now (the client sends the style only while its glow is on; this covers a race with the lights).
			if (style == null || !StyleReady(player, kind))
			{
				if (kind == "anytime")
					QueueSwing(player);
				return;
			}

			if (!EnsureAttacking(player))
				return;

			state.Guarding = false;
			state.SwingQueued = true;
			player.styleComponent.NextCombatStyle = style;
			player.styleComponent.NextCombatBackupStyle = null;
			player.styleComponent.NextCombatStyleTime = GameLoop.GameLoopTime;
			player.attackComponent.attackAction?.ExpediteMeleeTick();   // it goes now - nothing waits
		}

		/// <summary>
		/// A style of this kind could go now (owner 2026-11-10: "light attacks should not interrupt or be tied into the
		/// style use timing at all"):
		///   reactive - at once when its opening comes;
		///   position - at once when you are in position; its reuse clock starts only when a positional goes (the
		///              weapon's whole swing time, quickness and haste in it);
		///   chain    - StyleGapMs after the style it chains from (1 s for the quickest to 3 s for the slowest);
		///   anytime  - as before, from the last blow.
		/// Light swings in between don't hold a style back, beyond StyleAfterSwingMs for the swing to finish.
		/// </summary>
		public const int StyleAfterSwingMs = 450;

		public static bool StyleReady(GamePlayer player, string kind)
		{
			ActionCombatState state = Get(player);
			long now = GameLoop.GameLoopTime;

			if (now < state.FumbledUntil)
				return false;

			if (kind == "anytime" || kind == "aoe")
				return SinceLastSwing(player) >= AnytimeSoonestMs(Math.Min(state.LastSwingFullMs, FullSwingMs(player)))
					&& now - state.LastStyleAt >= StyleGapMs(Math.Min(state.LastStyleFullMs, FullSwingMs(player)));

			return StyleClockReady(kind, now, state.LastSwingAt, state.LastStyleAt, state.LastPositionalAt,
				state.LastStyleFullMs, FullSwingMs(player));
		}

		/// <summary>A style picked by name (its hotbar button) could go now: the same conditions and clocks as the style
		/// buttons (QueueStyle). What the classic path explains to the player (no target, no weapon) is left to it.</summary>
		public static bool MayUseNamed(GamePlayer player, Style style)
		{
			if (style == null || !player.IsAlive || player.IsDisarmed || player.TargetObject == null ||
				player.ActiveWeaponSlot == eActiveWeaponSlot.Distance)
				return true;

			// One at a time: nothing queues behind a style already going.
			if (AttackableTarget(player) == null || player.styleComponent.NextCombatStyle != null)
				return false;

			DbInventoryItem weapon = (eObjectType) style.WeaponTypeRequirement is eObjectType.Shield ? player.ActiveLeftWeapon : player.ActiveWeapon;

			if (weapon == null)
				return true;

			return StyleReady(player, KindOf(style)) && !IsOpeningSpent(player, style) &&
				(ServerProperties.Properties.AUTO_SELECT_OPENING_STYLE ||
				StyleProcessor.CanUseStyle(player.attackComponent.attackAction?.LastAttackData, player, style, weapon));
		}

		/// <summary>The style clocks for a reactive, a positional or a chain (see StyleReady); fullMs the weapon's whole
		/// swing time now, lastStyleFullMs the one when the last style went.</summary>
		public static bool StyleClockReady(string kind, long now, long lastSwingAt, long lastStyleAt, long lastPositionalAt,
			int lastStyleFullMs, int fullMs) => kind switch
		{
			"reactive" => true,
			"position" => now - lastSwingAt >= StyleAfterSwingMs && now - lastPositionalAt >= fullMs
				&& now - lastStyleAt >= StyleGapMs(Math.Min(lastStyleFullMs, fullMs)),
			"chain" => now - lastSwingAt >= StyleAfterSwingMs && now - lastStyleAt >= StyleGapMs(Math.Min(lastStyleFullMs, fullMs)),
			_ => now - lastSwingAt >= fullMs
		};

		/// <summary>
		/// How soon a style may follow the last style (a chain, a positional, the power attack - not a reaction), by the
		/// weapon's swing time (its speed, quickness, haste): owner 2026-11-10, "the longest it should take for a chain
		/// skill to become active is about 3 seconds ... with 40 quickness and a slow weapon", and Arthur's 1.0 s (a 3.3
		/// scimitar at 116 quickness) about as quick as it should get - for top-end quickness and a fast weapon. A straight
		/// line from StyleGapFastMs at a StyleGapFastSwingMs swing to StyleGapSlowMs at StyleGapSlowSwingMs, held at both
		/// ends: a 2.9 s swing (Arthur) about 1.7 s.
		/// </summary>
		public const int StyleGapFastMs = 1000;
		public const int StyleGapSlowMs = 3000;
		public const int StyleGapFastSwingMs = 1400;    // a 2.2 dagger at about 250 quickness
		public const int StyleGapSlowSwingMs = 6000;    // a 5.8 two-hander at 40 quickness

		public static int StyleGapMs(int fullMs) =>
			Math.Clamp(StyleGapFastMs + (int) ((long) (fullMs - StyleGapFastSwingMs) * (StyleGapSlowMs - StyleGapFastMs)
				/ (StyleGapSlowSwingMs - StyleGapFastSwingMs)), StyleGapFastMs, StyleGapSlowMs);

		/// <summary>A style's blow went (WeaponAction): the chains follow it, a positional starts its reuse clock.</summary>
		public static void MarkStyle(GamePlayer player, AttackData attackData)
		{
			ActionCombatState state = Get(player);
			state.LastStyleData = attackData;
			state.LastStyleAt = GameLoop.GameLoopTime;
			state.LastStyleFullMs = FullSwingMs(player);

			if (attackData.Style != null && KindOf(attackData.Style) == "position")
				state.LastPositionalAt = GameLoop.GameLoopTime;
		}

		/// <summary>The style a chain on this target follows: none if the last style was on someone else (owner
		/// 2026-11-10: "sometimes the chain style will be available on the next mob without having done the first style").</summary>
		public static AttackData ChainOpening(GamePlayer player, GameLiving target)
		{
			AttackData last = Get(player).LastStyleData;
			return last != null && last.Target == target ? last : null;
		}

		public static Style Resolve(GamePlayer player, string kind)
		{
			if (AttackableTarget(player) == null)
				return null;

			AttackData last = player.attackComponent.attackAction?.LastAttackData;
			Style best = null;
			int bestScore = int.MinValue;
			bool aoe = kind == "aoe";

			foreach (Style style in player.styleComponent.GetStyleList())
			{
				if (KindOf(style) != (aoe ? "anytime" : kind))
					continue;

				// (owner 2026-11-20: the sweeps on a held style button - the tap / power attack keeps to the single-target ones)
				bool cleave = StyleRework.IsCleave(style);
				if (aoe && !cleave)
					continue;

				DbInventoryItem weapon = (eObjectType) style.WeaponTypeRequirement is eObjectType.Shield ? player.ActiveLeftWeapon : player.ActiveWeapon;

				if (weapon == null || !StyleProcessor.CanUseStyle(last, player, style, weapon) || !StyleProcessor.HasEnduranceFor(player, weapon, style))
					continue;

				if (IsOpeningSpent(player, style))
					continue;

				if (!aoe && !PickAllows(player, style, weapon))
					continue;

				int score = style.SpecLevelRequirement * 10;

				if (kind == "anytime" && cleave)
					score -= 5000;

				// A chain that follows the very style just landed beats a generic "after any hit" follow-up.
				if (kind == "chain" && style.OpeningRequirementValue != 0)
					score += 1000;

				// Reactions to what the enemy just did come before reactions to your own avoided blow.
				if (kind == "reactive" && style.OpeningRequirementType is Style.eOpening.Defensive)
					score += 1000;

				if (score > bestScore)
				{
					bestScore = score;
					best = style;
				}
			}

			return best;
		}

		/// <summary>The opening a reactive style answers (null for other styles).</summary>
		public static AttackData OpeningOf(GamePlayer player, Style style)
		{
			if (style == null || KindOf(style) != "reactive")
				return null;

			if (style.OpeningRequirementType is Style.eOpening.Defensive)
				return (player.TargetObject as GameLiving)?.attackComponent?.attackAction?.LastAttackData;

			return player.attackComponent.attackAction?.LastAttackData;
		}

		public static bool IsOpeningSpent(GamePlayer player, Style style)
		{
			AttackData opening = OpeningOf(player, style);

			if (opening == null)
				return false;

			ActionCombatState state = Get(player);
			return style.OpeningRequirementType is Style.eOpening.Defensive
				? ReferenceEquals(opening, state.SpentEnemyOpening)
				: ReferenceEquals(opening, state.SpentOwnOpening);
		}

		/// <summary>The reaction windows the enemy's blows opened are spent (your own last blow is the power attack now,
		/// so what it opens is new).</summary>
		public static void CloseReactions(GamePlayer player)
		{
			ActionCombatState state = Get(player);
			AttackData enemy = (player.TargetObject as GameLiving)?.attackComponent?.attackAction?.LastAttackData;

			if (enemy != null)
				state.SpentEnemyOpening = enemy;
		}

		public static void SpendOpening(GamePlayer player, Style style, AttackData opening)
		{
			if (opening == null)
				return;

			ActionCombatState state = Get(player);

			if (style.OpeningRequirementType is Style.eOpening.Defensive)
				state.SpentEnemyOpening = opening;
			else
				state.SpentOwnOpening = opening;
		}

		public static string KindOf(Style style)
		{
			switch (style.OpeningRequirementType)
			{
				case Style.eOpening.Positional:
					return "position";
				case Style.eOpening.Defensive:
					return "reactive";
			}

			if (style.OpeningRequirementValue != 0)
				return "chain";

			return style.AttackResultRequirement switch
			{
				Style.eAttackResultRequirement.Any => "anytime",
				Style.eAttackResultRequirement.Hit or Style.eAttackResultRequirement.Style => "chain",
				_ => "reactive" // after your blow was missed, parried, blocked, evaded or fumbled
			};
		}

		/// <summary>The ready lights: which buttons would fire a style right now. Sent when it changes.</summary>
		public static void PollReady(GamePlayer player, bool force = false)
		{
			ActionCombatState state = player.ActionCombat;

			if (state == null || !state.Enabled)
				return;

			long now = GameLoop.GameLoopTime;

			if (!force && now < state.NextReadyCheck)
				return;

			state.NextReadyCheck = now + 100;
			Echoes.Warm(player);
			Geasa.Warm(player);
			Brands.Warm(player);
			Banneret.Warm(player);
			Hammers.Warm(player);
			Chambers.Warm(player);
			StringBuilder sb = new("ready|");
			List<string> icons = new(4);

			// lit only when a press would fire it right now (owner 2026-11-01: no queue - the light is the go); then each
			// one's icon (claude 2026-12-06, owner: "when a style becomes usable, the button shows the style icon that you
			// will use" - the hotbar's style buttons), -1 when unlit: "ready|1010|icon,icon,icon,icon"
			foreach (string kind in new[] { "position", "reactive", "chain", "anytime" })
			{
				Style lit = StyleReady(player, kind) ? Resolve(player, kind) : null;
				sb.Append(lit != null ? '1' : '0');
				icons.Add(lit != null ? lit.Icon.ToString() : "-1");
			}

			sb.Append('|').Append(string.Join(",", icons));

			string ready = sb.ToString();
			SendWindows(player);                  // (spec / level / realm abilities change them)

			if (ready == state.LastReady)
				return;

			state.LastReady = ready;
			Send(player, ready);
		}

		public static void ClearReady(GamePlayer player)
		{
			ActionCombatState state = player.ActionCombat;
			EnsureSheathPoll(player);

			if (state == null || !state.Enabled || state.LastReady == "ready|0000|-1,-1,-1,-1")
				return;

			state.LastReady = "ready|0000|-1,-1,-1,-1";
			Send(player, state.LastReady);
		}

		/// <summary>
		/// The weapon away (owner 2026-12-06: "the positional isn't showing up if your weapons are sheathed even though
		/// you can use the ability (example, Perforate Artery in stealth in front of target ...)"): the attack round that
		/// polls the lights isn't running, so this does it for the positional - the one style a press fires from the
		/// sheath (QueueStyle draws the weapon if it goes). Every quarter second while Action Combat is on and you aren't
		/// attacking; the attack's own PollReady takes over once you are.
		/// </summary>
		public const int SheathPollMs = 250;

		public static void EnsureSheathPoll(GamePlayer player)
		{
			ActionCombatState state = player.ActionCombat;

			if (state == null || !state.Enabled || state.SheathTimer is { IsAlive: true }
				|| player.ObjectState != GameObject.eObjectState.Active)
				return;

			state.SheathTimer = new ECSGameTimer(player, SheathTick, SheathPollMs);
		}

		private static int SheathTick(ECSGameTimer timer)
		{
			if (timer.Owner is not GamePlayer player || player.ActionCombat is not { } state)
				return 0;

			if (!state.Enabled || player.ObjectState != GameObject.eObjectState.Active)
			{
				state.SheathTimer = null;
				return 0;
			}

			if (player.attackComponent.AttackState)
				return SheathPollMs;              // (attacking: PollReady sends the lights)

			string ready = "ready|0000|-1,-1,-1,-1";

			if (player.IsAlive && !player.IsIncapacitated && AttackableTarget(player) != null)
			{
				Style position = StyleReady(player, "position") ? Resolve(player, "position") : null;

				if (position != null)
					ready = $"ready|1000|{position.Icon},-1,-1,-1";
			}

			if (ready != state.LastReady)
			{
				state.LastReady = ready;
				Send(player, ready);
			}

			return SheathPollMs;
		}

		/// <summary>A monster evaded / parried / blocked one of your styles: it costs you endurance (owner 2026-11-19: "Remove
		/// the stumble mechanic, and just make stamina cost for getting your style parried more") - twice the style's
		/// cost again, at least 4% of your endurance. No lock-out.</summary>
		public static void OnStyleAvoided(GamePlayer player, AttackData ad)
		{
			int cost = 0;
			try
			{
				if (ad.Style != null && ad.Weapon != null)
					cost = 2 * StyleProcessor.EnduranceCostFor(player, ad.Style, ad.Weapon);
			}
			catch (Exception)
			{
			}
			cost = Math.Min(player.Endurance, Math.Max(cost, player.MaxEndurance * 4 / 100));
			if (cost > 0)
				player.ChangeEndurance(player, eEnduranceChangeType.Spell, -cost);
			string how = ad.AttackResult switch
			{
				eAttackResult.Evaded => "dodges",
				eAttackResult.Blocked => "blocks",
				_ => "parries"
			};
			player.Out.SendMessage($"{ad.Target.GetName(0, true)} {how} your {ad.Style.Name} - it costs you {cost} endurance!", eChatType.CT_Missed, eChatLoc.CL_SystemWindow);
		}

		// ------------------------------------------------------------------ defending

		public static void PressParry(GamePlayer player, bool parryOnly = false)
		{
			ActionCombatState state = Get(player);
			long now = GameLoop.GameLoopTime;

			if (now < state.ParryReadyAt || !player.attackComponent.AttackState || !player.IsAlive)
				return;                            // (a sheathed weapon parries nothing: the client draws it first)

			bool block = HasShield(player) && !parryOnly && CanDefend(player, eActionDefense.Block);
			eActionDefense kind = block ? eActionDefense.Block : eActionDefense.Parry;

			if (!CanDefend(player, kind))
			{
				state.ParryReadyAt = now + ParryCooldownMs;
				player.Out.SendMessage("You have not learned to parry.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
				return;
			}

			// In combat a press that catches nothing costs endurance (owner 2026-10-27) - so there has to be enough
			// for it up front. One that catches a blow costs nothing.
			int cost = player.InCombat ? MissedDefenseCost(player, kind) : 0;

			if (cost > 0 && player.Endurance < cost)
			{
				state.ParryReadyAt = now + ParryCooldownMs;
				player.Out.SendMessage(block ? "You are too tired to block!" : "You are too tired to parry!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
				Send(player, "def|tired|0");
				return;
			}

			int window = (int) (Window(player, kind) * WorldDifficulty.WindowMult);   // (the world's difficulty)
			state.ParryOnly = parryOnly;
			state.ParryPressedAt = now;
			state.ParryAnswered = false;
			state.ParryWindowMs = window;
			state.ParryReadyAt = now + window + ParryCooldownMs;   // half a second after the window closes
			Geasa.OnGuard(player);

			if (cost > 0)
				ChargeIfMissed(player, () => state.ParryPressedAt == now && !state.ParryAnswered, cost, window);
		}

		public static void PressDodge(GamePlayer player)
		{
			ActionCombatState state = Get(player);
			long now = GameLoop.GameLoopTime;

			if (now < state.DodgeReadyAt || !player.IsAlive || player.IsIncapacitated || !player.attackComponent.AttackState)
				return;

			if (!CanDefend(player, eActionDefense.Dodge))
			{
				state.DodgeReadyAt = now + ParryCooldownMs;
				player.Out.SendMessage("You have not learned to evade.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
				return;
			}

			int cost = player.InCombat ? MissedDefenseCost(player, eActionDefense.Dodge) : 0;

			if (cost > 0 && player.Endurance < cost)
			{
				state.DodgeReadyAt = now + ParryCooldownMs;
				player.Out.SendMessage("You are too tired to dodge!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
				Send(player, "def|tired|0");
				return;
			}

			int window = (int) (Window(player, eActionDefense.Dodge) * WorldDifficulty.WindowMult);
			state.DodgeAt = now;
			state.DodgeWindowMs = window;
			state.DodgeAnswered = false;
			state.DodgeReadyAt = now + window + ParryCooldownMs;
			state.Guarding = false;
			Geasa.OnGuard(player);

			if (cost > 0)
				ChargeIfMissed(player, () => state.DodgeAt == now && !state.DodgeAnswered, cost, window);

			// (owner 2026-11-23, Bugs & Fixes: Music of Evasion "should only be on successful evades" - not every dodge
			// pressed under attack: the music answers a blow the dodge actually avoided, HibernianKits' after-defense hook)
		}

		/// <summary>When the window has closed: if the press caught nothing, its endurance is paid.</summary>
		private static void ChargeIfMissed(GamePlayer player, Func<bool> missed, int cost, int window)
		{
			new ECSGameTimer(player, _ =>
			{
				if (missed() && player.IsAlive)
				{
					int paid = Math.Min(cost, player.Endurance);
					player.ChangeEndurance(player, eEnduranceChangeType.Spell, -paid);
					Send(player, $"def|miss|{paid}");
				}

				return 0;
			}, window + 20);
		}

		/// <summary>How long a parry / block / dodge press stays open for this player (ms).</summary>
		/// 0: this character can't do it at all (owner 2026-10-30: classes that never learn parry, evade or shields -
		/// casters - can't parry, dodge or block in action combat either).
		public static int Window(GamePlayer player, eActionDefense kind)
		{
			if (!CanDefend(player, kind))
				return 0;

			return kind switch
			{
				eActionDefense.Block => BlockWindowFor(player.GetModifiedSpecLevel(Specs.Shields), RealmAbilityLevel<RealmAbilities.MasteryOfBlocking>(player))
					+ ShieldBoost.WindowBonus(player),      // (Numb: a more forgiving block for a while)
				eActionDefense.Dodge => DodgeWindowFor(player.GetAbilityLevel(Abilities.Evade), RealmAbilityLevel<RealmAbilities.AtlasOF_Dodger>(player)),
				_ => ParryWindowFor(player.GetModifiedSpecLevel(Specs.Parry), RealmAbilityLevel<RealmAbilities.MasteryOfParrying>(player))
			};
		}

		/// <summary>Whether the character has the skill at all: Parry spec, Shields spec, the Evade ability.</summary>
		public static bool CanDefend(GamePlayer player, eActionDefense kind) => kind switch
		{
			eActionDefense.Block => player.GetBaseSpecLevel(Specs.Shields) > 0,
			eActionDefense.Dodge => player.GetAbilityLevel(Abilities.Evade) > 0,
			eActionDefense.Parry => player.GetBaseSpecLevel(Specs.Parry) > 0,
			_ => true
		};

		public static int ParryWindowFor(int spec, int realmAbility) =>
			ParryWindowBaseMs + WindowPerSpecMs * Math.Clamp(spec - 1, 0, 60) + WindowPerRealmAbilityMs * realmAbility;

		public static int BlockWindowFor(int spec, int realmAbility) =>
			BlockWindowBaseMs + WindowPerSpecMs * Math.Clamp(spec - 1, 0, 60) + WindowPerRealmAbilityMs * realmAbility;

		public static int DodgeWindowFor(int evade, int realmAbility) =>
			DodgeWindowBaseMs + WindowPerEvadeMs * Math.Clamp(evade, 0, 7) + WindowPerRealmAbilityMs * realmAbility;

		private static int RealmAbilityLevel<T>(GamePlayer player) where T : Ability
		{
			foreach (object a in player.GetAllAbilities())
			{
				if (a is T ability)
					return Math.Max(0, ability.Level);
			}

			return 0;
		}

		/// <summary>
		/// What a press that catches nothing costs (owner 2026-10-28: dodge the most, block moderate, parry the least):
		/// a parry costs the cheapest reactive style (after a parry / block / evade) you know for your weapon - or,
		/// knowing none, a typical reactive's cost at its speed; a block half again (at least the shield's own
		/// reactive); a dodge twice a parry.
		/// </summary>
		public static int MissedDefenseCost(GamePlayer player, eActionDefense kind)
		{
			int parry = ReactiveCost(player, player.ActiveWeapon);

			return kind switch
			{
				eActionDefense.Block => BlockCostFor(parry, ReactiveCost(player, player.ActiveLeftWeapon ?? player.ActiveWeapon)),
				eActionDefense.Dodge => DodgeCostFor(parry, BlockCostFor(parry, 0)),
				_ => parry
			};
		}

		public static int BlockCostFor(int parryCost, int shieldReactiveCost) =>
			Math.Max(shieldReactiveCost, (int) Math.Ceiling(parryCost * MissedBlockCost));

		public static int DodgeCostFor(int parryCost, int blockCost) =>
			Math.Max(blockCost + 1, (int) Math.Ceiling(parryCost * MissedDodgeCost));

		private static int ReactiveCost(GamePlayer player, DbInventoryItem weapon)
		{
			if (weapon == null)
				return StyleProcessor.EnduranceCostForRating(player, MissedDefenseRating, 30);   // (bare hands)

			int best = int.MaxValue;

			foreach (Style style in player.styleComponent.GetStyleList())
			{
				if (style.OpeningRequirementType is not Style.eOpening.Defensive || !StyleProcessor.IsStyleForWeapon(style, player, weapon))
					continue;

				best = Math.Min(best, StyleProcessor.EnduranceCostFor(player, style, weapon));
			}

			return best != int.MaxValue ? best : StyleProcessor.EnduranceCostForRating(player, MissedDefenseRating, weapon.SPD_ABS);
		}

		/// <summary>The client's timing (its press gating and the wind-up ring's "now"): sent when it changes.</summary>
		public static void SendWindows(GamePlayer player, bool force = false)
		{
			ActionCombatState state = player.ActionCombat;

			if (state == null)
				return;

			string line = $"windows|{Window(player, eActionDefense.Parry)}|{Window(player, eActionDefense.Block)}|{Window(player, eActionDefense.Dodge)}|{ParryCooldownMs}|{(CasterCounter.CanCounter(player) ? CasterCounter.Cost(player) : 0)}|{(ManaShield.CanWard(player) ? 1 : 0)}";

			if (!force && line == state.LastWindows)
				return;

			state.LastWindows = line;
			Send(player, line);
		}

		public static void SetGuard(GamePlayer player, bool on)
		{
			Get(player).Guarding = on && player.IsAlive;
		}

		/// <summary>The armor the blow lands on, 0..1: its rating (AF with your buffs, raised by its absorb as the
		/// classic damage formula does) against a buffed plate wearer's of your level (owner 2026-11-09: "base this on
		/// the Armor Factor stat versus the armor type ... since you can mix types of armor and there are AF buffs").</summary>
		public const double FullArmorRatingPerLevel = 3.6;

		public static double ArmorScore(GamePlayer player, eArmorSlot slot)
		{
			if (slot is eArmorSlot.NOTSET)
				return 0;

			return ArmorScoreFor(player.GetArmorAF(slot), player.GetArmorAbsorb(slot), player.Level);
		}

		public static double ArmorScoreFor(double af, double absorb, int level) =>
			Math.Clamp(af / Math.Max(0.05, 1 - absorb) / (FullArmorRatingPerLevel * Math.Max(1, level)), 0.0, 1.0);

		/// <summary>What a block saves at Shields 50: 85% on cloth to 95% on buffed plate (owner 2026-11-09).</summary>
		public static double BlockSavedAt50(double armor) => 0.737 + 0.213 * Math.Sqrt(Math.Clamp(armor, 0, 1));

		/// <summary>What a parry saves at Parry 50: 70% on cloth to 85% on buffed plate (a parry ripostes instead).</summary>
		public static double ParrySavedAt50(double armor) => 0.531 + 0.319 * Math.Sqrt(Math.Clamp(armor, 0, 1));

		/// <summary>The share of a parried blow still taken: Parry 1 saves half of what Parry 50 would; untrained 80% taken.</summary>
		public static double ParryFactorFor(int spec, double armor)
		{
			if (spec <= 0)
				return 0.8;

			double k = 0.5 + 0.5 * (Math.Clamp(spec, 1, 50) - 1) / 49.0;
			return 1.0 - ParrySavedAt50(armor) * k;
		}

		/// <summary>The share of a blocked blow still taken: Shields 1 saves two thirds of what Shields 50 would; untrained 50%.</summary>
		public static double BlockFactorFor(int spec, double armor)
		{
			if (spec <= 0)
				return 0.5;

			double k = 2.0 / 3.0 + (1.0 / 3.0) * (Math.Clamp(spec, 1, 50) - 1) / 49.0;
			return 1.0 - BlockSavedAt50(armor) * k;
		}

		public static double ParryFactor(GamePlayer player, AttackData ad) =>
			ParryFactorFor(player.GetModifiedSpecLevel(Specs.Parry), ArmorScore(player, ad.ArmorHitLocation));

		public static double BlockFactor(GamePlayer player, AttackData ad) =>
			BlockFactorFor(player.GetModifiedSpecLevel(Specs.Shields), ArmorScore(player, ad.ArmorHitLocation));

		private static bool HasShield(GamePlayer player)
		{
			DbInventoryItem left = player.ActiveLeftWeapon;
			return left != null && (eObjectType) left.Object_Type is eObjectType.Shield;
		}

		/// <summary>
		/// The defender's answer to a blow, in place of the evade / parry / block dice. Returns Evaded (a dodge),
		/// Parried / Blocked (timed - ad.ActionDamageFactor is the share still taken), or Any to go on to the hit
		/// (ad.ActionDamageFactor below 1 while guarding).
		/// </summary>
		public static eAttackResult ResolveDefense(GamePlayer player, AttackData ad, bool defenseDisabled)
		{
			ActionCombatState state = Get(player);
			ad.ActionDamageFactor = 1.0;

			if (defenseDisabled || player.IsIncapacitated || player.IsSitting || ad.Attacker == null)
				return eAttackResult.Any;

			long now = GameLoop.GameLoopTime;
			CasterCounter.OnBlow(player, state, ad, now);      // (a caster's staff counter: the blow still lands)

			if (ManaShield.Resolve(player, state, ad, now))      // a caster's mana shield takes its share (to power)
				return eAttackResult.Any;
			bool inFront = player.IsObjectInFront(ad.Attacker, 180);

			if (now - state.DodgeAt <= state.DodgeWindowMs)
			{
				state.DodgeAnswered = true;
				state.DodgeReadyAt = now;        // (a dodge that avoided a blow can be followed at once)
				StartChain(player, state, eActionDefense.Dodge, ad.Attacker, now);
				ad.ActionDefense = eActionDefense.Dodge;
				ad.EvadeChance = 100;
				return eAttackResult.Evaded;
			}

			if (inFront && now - state.ParryPressedAt <= state.ParryWindowMs)
			{
				ad.ArmorHitLocation = player.CalculateArmorHitLocation(ad);
				bool caught = HasShield(player) && (!state.ParryOnly || !ad.IsMeleeAttack) || ad.IsMeleeAttack;

				if (caught)
				{
					state.ParryAnswered = true;
					state.ParryReadyAt = now;    // a good parry can be followed by another right away
				}

				// With a shield the press blocks - unless it was a parry press (to open a parry reaction).
				if (HasShield(player) && (!state.ParryOnly || !ad.IsMeleeAttack))
				{
					StartChain(player, state, eActionDefense.Block, ad.Attacker, now);
					ad.ActionDefense = eActionDefense.Block;
					ad.ActionDamageFactor = Tired(player, BlockFactor(player, ad));
					ad.BlockChance = 100;
					return eAttackResult.Blocked;
				}

				if (ad.IsMeleeAttack)
				{
					StartChain(player, state, eActionDefense.Parry, ad.Attacker, now);
					ad.ActionDefense = eActionDefense.Parry;
					ad.ActionDamageFactor = Tired(player, ParryFactor(player, ad));
					ad.ParryChance = 100;
					return eAttackResult.Parried;
				}
			}

			// A shield style's held block (Incapacitate, Shield Wall: ShieldBoost) - the blow blocked for you.
			if (HasShield(player) && ShieldBoost.TakeAutoBlock(player, ad))
			{
				ad.ActionAuto = true;
				ad.ActionDefense = eActionDefense.Block;
				ad.ArmorHitLocation = player.CalculateArmorHitLocation(ad);
				ad.ActionDamageFactor = Tired(player, BlockFactor(player, ad));
				ad.BlockChance = 100;
				return eAttackResult.Blocked;
			}

			// The chain a timed defense started: other monsters' blows turned aside the same way, one each.
			eActionDefense chained = ChainFor(player, state, ad, now);

			if (chained is not eActionDefense.None)
			{
				state.ChainLeft--;
				state.ChainUsed.Add(ad.Attacker);
				ad.ActionAuto = true;
				ad.ActionDefense = chained;

				switch (chained)
				{
					case eActionDefense.Dodge:
						ad.EvadeChance = 100;
						return eAttackResult.Evaded;
					case eActionDefense.Block:
						ad.ArmorHitLocation = player.CalculateArmorHitLocation(ad);
						ad.ActionDamageFactor = Tired(player, BlockFactor(player, ad));
						ad.BlockChance = 100;
						return eAttackResult.Blocked;
					default:
						ad.ArmorHitLocation = player.CalculateArmorHitLocation(ad);
						ad.ActionDamageFactor = Tired(player, ParryFactor(player, ad));
						ad.ParryChance = 100;
						return eAttackResult.Parried;
				}
			}

			if (state.Guarding && inFront)
			{
				int cost = 3 + player.MaxEndurance * 2 / 100;

				if (player.Endurance >= cost)
				{
					player.ChangeEndurance(player, eEnduranceChangeType.Spell, -cost);
					ad.ActionDefense = eActionDefense.Guard;
					ad.ActionDamageFactor = HasShield(player) ? GuardShieldFactor : GuardFactor;
				}
				else
				{
					state.Guarding = false;
					player.Out.SendMessage("You are too tired to hold your guard!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
					Send(player, "def|tired|0");
				}
			}

			return eAttackResult.Any;
		}

		/// <summary>After the blow is worked out: tell the defender how it went.</summary>
		public static void OnDefended(GamePlayer player, AttackData ad)
		{
			OnDefendedInner(player, ad);
			if (ad.ActionDefense is eActionDefense.Parry or eActionDefense.Block or eActionDefense.Dodge)
				SwingRecovered(player);
		}

		/// <summary>A dodge, parry or block turned a blow aside (owner 2026-11-30, Bugs & Fixes: "Auto-attack timer:
		/// reset to full damage and no endurance cost after a successful dodge/block/parry"): your weapon is ready - the
		/// next swing lands for full damage and costs no endurance, and a style can go.</summary>
		public static void SwingRecovered(GamePlayer player)
		{
			ActionCombatState state = Get(player);
			long full = Math.Max(state.LastSwingFullMs, FullSwingMs(player));
			long at = GameLoop.GameLoopTime - full - 1;
			if (state.LastSwingAt <= at)
				return;
			state.LastSwingAt = at;
			Send(player, "timer|1|0|0");
		}

		private static void OnDefendedInner(GamePlayer player, AttackData ad)
		{
			switch (ad.ActionDefense)
			{
				case eActionDefense.Ward:
					if (ad.AttackResult is eAttackResult.HitUnstyled or eAttackResult.HitStyle)
						ManaShield.Pay(player, ad);
					break;
				case eActionDefense.Parry:
					player.Out.SendMessage(ad.ActionAuto
						? $"Riposte! You turn {ad.Attacker.GetName(0, false)}'s blow aside too: {ad.ActionMitigated} damage saved, {ad.Damage} taken."
						: $"Timed parry! You turn {ad.Attacker.GetName(0, false)}'s blow aside: {ad.ActionMitigated} damage saved, {ad.Damage} taken.", eChatType.CT_Missed, eChatLoc.CL_SystemWindow);
					Send(player, $"def|parry|{ad.Damage}|{ad.ActionMitigated}" + (ad.ActionAuto ? "|auto" : ""));
					Riposte(player, ad.Attacker);
					break;
				case eActionDefense.Block:
					player.Out.SendMessage(ad.ActionAuto
						? $"Your shield catches {ad.Attacker.GetName(0, false)}'s blow too: {ad.ActionMitigated} damage saved, {ad.Damage} taken."
						: $"Timed block! You catch {ad.Attacker.GetName(0, false)}'s blow on your shield: {ad.ActionMitigated} damage saved, {ad.Damage} taken.", eChatType.CT_Missed, eChatLoc.CL_SystemWindow);
					Send(player, $"def|block|{ad.Damage}|{ad.ActionMitigated}" + (ad.ActionAuto ? "|auto" : ""));
					break;
				case eActionDefense.Dodge:
					if (ad.ActionAuto)
						player.Out.SendMessage($"You slip {ad.Attacker.GetName(0, false)}'s blow too!", eChatType.CT_Missed, eChatLoc.CL_SystemWindow);

					Send(player, ad.ActionAuto ? "def|dodge|0|0|auto" : "def|dodge|0");
					break;
				case eActionDefense.Guard:
					if (ad.AttackResult is eAttackResult.HitUnstyled or eAttackResult.HitStyle)
						Send(player, "def|guard|" + ad.Damage);
					break;
			}
		}

		/// <summary>
		/// Floating combat text: every point of damage a player deals (or their pet deals) or takes, reported to
		/// them as "fct|target oid (0 = you)|amount|critical|out / pet / in". Called from GameLiving.TakeDamage.
		/// </summary>
		public static void ReportDamage(GameLiving target, GameObject source, int damage, int critical)
		{
			int amount = damage + critical;

			if (amount <= 0 || target == null)
				return;

			string crit = critical > 0 ? "1" : "0";

			if (target is GamePlayer hurt)
				Send(hurt, $"fct|0|{amount}|{crit}|in");

			if (source is GamePlayer attacker && attacker != target)
				Send(attacker, $"fct|{target.ObjectID}|{amount}|{crit}|out");
			else if (source is GameNPC pet && pet.Brain is AI.Brain.IControlledBrain brain &&
				brain.GetPlayerOwner() is GamePlayer owner && owner != target)
				Send(owner, $"fct|{target.ObjectID}|{amount}|{crit}|pet");
		}

		// ------------------------------------------------------------------ monsters spreading out

		public const int RingRadius = 100;          // where monsters stand around an action player (2.5 m)
		public const int RingScanRadius = 450;
		public const double RingMaxStepDegrees = 60;

		private static bool IsRingAttacker(GameNPC npc, GamePlayer player)
		{
			return npc.IsAlive && npc.IsAttacking && npc.TargetObject == player &&
				npc.ActiveWeaponSlot is not eActiveWeaponSlot.Distance &&
				npc.Brain is not AI.Brain.IControlledBrain && npc.MaxSpeedBase > 0;
		}

		/// <summary>
		/// Monsters meleeing an action player spread around them instead of stacking on one spot (owner 2026-10-26:
		/// stacked monsters were hard to target apart). Two or more take places on a ring around the player, at most
		/// RingMaxStepDegrees apart (two stand 60 degrees apart, six close the circle). A place, once taken, is kept: its
		/// compass bearing from the player stays the monster's while it fights there (owner 2026-12-02: "they dance back and
		/// forth, switching positions with each other, making it really difficult to continuously target one mob" - the
		/// ring used to be worked out again every quarter second from where everyone stood, so two monsters walking past
		/// each other swapped places, walked back, and swapped again). A newcomer takes the free bearing nearest where it
		/// comes from; one that leaves the fight gives its place up. False: follow as usual (one alone).
		/// </summary>
		public static bool TryGetRingSlot(GameNPC npc, GamePlayer player, out System.Numerics.Vector3 slot)
		{
			slot = default;

			if (!IsActive(player) || !IsRingAttacker(npc, player))
				return false;

			System.Collections.Generic.List<GameNPC> fighting = new();

			foreach (GameNPC other in player.GetNPCsInRadius(RingScanRadius))
			{
				if (other == npc || IsRingAttacker(other, player))
					fighting.Add(other);
			}

			if (!fighting.Contains(npc))
				return false;                       // (not near the player yet: run up as usual)

			RingPlaces places = _rings.GetValue(player, _ => new RingPlaces());
			double a;

			lock (places)
			{
				foreach (GameNPC gone in System.Linq.Enumerable.ToList(places.Bearing.Keys))
				{
					if (!fighting.Contains(gone))
						places.Bearing.Remove(gone);
				}

				if (fighting.Count < 2)
					return false;

				if (!places.Bearing.TryGetValue(npc, out a))
				{
					double step = Math.Min(2 * Math.PI / fighting.Count, RingMaxStepDegrees * Math.PI / 180.0);
					a = FreeBearing(Math.Atan2(npc.Y - player.Y, npc.X - player.X), places.Bearing.Values, step);
					places.Bearing[npc] = a;
				}
			}

			slot = new System.Numerics.Vector3((float) (player.X + Math.Cos(a) * RingRadius), (float) (player.Y + Math.Sin(a) * RingRadius), player.Z);
			return true;
		}

		/// <summary>Each action player's ring: who stands where (a compass bearing from the player, radians).</summary>
		private sealed class RingPlaces
		{
			public readonly System.Collections.Generic.Dictionary<GameNPC, double> Bearing = new();
		}

		private static readonly System.Runtime.CompilerServices.ConditionalWeakTable<GamePlayer, RingPlaces> _rings = new();

		private static double AngleApart(double a, double b)
		{
			double d = Math.Abs(a - b) % (2 * Math.PI);
			return d > Math.PI ? 2 * Math.PI - d : d;
		}

		/// <summary>The bearing nearest <paramref name="want"/> at least <paramref name="step"/> from every taken one; the
		/// middle of the widest gap when there is none.</summary>
		public static double FreeBearing(double want, System.Collections.Generic.IEnumerable<double> taken, double step)
		{
			System.Collections.Generic.List<double> t = System.Linq.Enumerable.ToList(taken);

			if (t.Count == 0)
				return want;

			System.Collections.Generic.List<double> tries = new() { want };

			foreach (double b in t)
			{
				tries.Add(b + step);
				tries.Add(b - step);
			}

			double best = double.NaN, bestD = double.MaxValue;

			foreach (double c in tries)
			{
				if (!System.Linq.Enumerable.All(t, b => AngleApart(b, c) >= step - 1e-6))
					continue;
				double d = AngleApart(c, want);
				if (d < bestD)
				{
					bestD = d;
					best = c;
				}
			}

			if (!double.IsNaN(best))
				return Math.Atan2(Math.Sin(best), Math.Cos(best));

			t.Sort((x, y) => Math.Atan2(Math.Sin(x), Math.Cos(x)).CompareTo(Math.Atan2(Math.Sin(y), Math.Cos(y))));
			double gapAt = 0, gap = -1;

			for (int i = 0; i < t.Count; i++)
			{
				double from = Math.Atan2(Math.Sin(t[i]), Math.Cos(t[i]));
				double to = i + 1 < t.Count ? Math.Atan2(Math.Sin(t[i + 1]), Math.Cos(t[i + 1])) : Math.Atan2(Math.Sin(t[0]), Math.Cos(t[0])) + 2 * Math.PI;
				if (to - from > gap)
				{
					gap = to - from;
					gapAt = from + gap / 2;
				}
			}

			return Math.Atan2(Math.Sin(gapAt), Math.Cos(gapAt));
		}

		// ------------------------------------------------------------------ archery (bows, crossbows, thrown)
		// Charged shots (owner 2026-11-20): one button, held - Quick shot -> Standard shot -> Critical shot -> Overdraw,
		// "like casters charge spells". Let go after the quick point for a quick shot (less damage, a little less sure,
		// shorter reach, sooner); at the full draw a standard shot; a little longer (Critical Shot known) a critical; held
		// on past that, the bow overdraws (far harder, often wide, endurance burning). The draw times come from the bow,
		// Quickness and Dexterity as before (AttackSpeed). Classes that can't train their bow (a Warden's or a Hero's
		// shortbow) have a basic pulling shot: ready at the quick point, never stronger. The second button shoots on the
		// move: you walk at half speed while drawing, up to a standard shot, for double the endurance.

		public const int ShotDelayMs = 1000;          // the least time between two shots (owner 2026-10-26: no arrow spam)
		public const int OverdrawGraceMs = 1200;      // held this long past the last stage, the bow starts to overdraw
		public const int DrawTickMs = 250;
		public const double OverdrawDamage = 1.6;     // an overdrawn shot that lands
		public const double OverdrawMiss = 0.40;
		public const double FullDrawMiss = 0.03;
		public const double QuickShare = 0.45;        // the quick point: this share of the full draw (at least ShotQuickMinMs)
		public const int ShotQuickMinMs = 400;
		public const double QuickReach = 0.75;        // a quick (and a basic) shot's reach: this share of the bow's
		public const double BasicDamage = 0.6;        // a basic pulling shot's damage, whatever the hold
		public const double CritShare = 0.35;         // the critical stage: this much again of the full draw (at least CritMinMs)
		public const int CritMinMs = 600;

		private static bool IsBow(DbInventoryItem weapon) => weapon != null && weapon.SlotPosition == Slot.RANGED;

		/// <summary>The bow's own line can be trained by this character (a Ranger's Recurve Bow, a Scout's Longbow...).</summary>
		public static bool CanSpecBow(GamePlayer player, DbInventoryItem weapon)
		{
			if (weapon == null)
				return false;
			string spec = SkillBase.ObjectTypeToSpec((eObjectType) weapon.Object_Type);
			return spec != null && player.HasSpecialization(spec);
		}

		/// <summary>The stages of a draw from the full draw's time: (quick, critical, overdraw) in ms from the start.</summary>
		public static (int Quick, int Crit, int Over) StagesFor(int fullMs, bool critKnown, string kind)
		{
			int quick = Math.Min(fullMs, Math.Max(ShotQuickMinMs, (int) (fullMs * QuickShare)));
			if (kind == "basic")
				return (quick, int.MaxValue, int.MaxValue);
			if (kind == "move")
				return (quick, int.MaxValue, int.MaxValue);
			int crit = critKnown ? fullMs + Math.Max(CritMinMs, (int) (fullMs * CritShare)) : int.MaxValue;
			int over = (critKnown ? crit : fullMs) + OverdrawGraceMs;
			return (quick, crit, over);
		}

		public readonly record struct Stage(string Name, double Effectiveness, double Miss, double Reach, bool Critical);

		/// <summary>
		/// A shot by how long it was held (ms) against its stages: null when let go before the quick point. Quick: 55%..90%
		/// damage, 10%..6% miss, 75% reach. Standard: 100%, 3%. Critical: always a critical (critMod), 3%. Overdrawn: 160%
		/// and 40% miss (a critical's x1.3 and 45% when it was a critical draw). Basic: 60% and 8% at 75% reach, always.
		/// </summary>
		public static Stage? StageFor(long held, int fullMs, (int Quick, int Crit, int Over) at, string kind, double critMod)
		{
			if (held < at.Quick)
				return null;
			if (kind == "basic")
				return new Stage("quick", BasicDamage, 0.08, QuickReach, false);
			if (held < fullMs)
			{
				double f = fullMs > at.Quick ? (held - at.Quick) / (double) (fullMs - at.Quick) : 1.0;
				return new Stage("quick", 0.55 + 0.35 * f, 0.10 - 0.04 * f, QuickReach, false);
			}
			if (held >= at.Over)
				return at.Crit != int.MaxValue
					? new Stage("overdrawn", critMod * 1.3, OverdrawMiss + 0.05, 1.0, true)
					: new Stage("overdrawn", OverdrawDamage, OverdrawMiss, 1.0, false);
			if (held >= at.Crit)
				return new Stage("critical", critMod, FullDrawMiss, 1.0, true);
			return new Stage("full", 1.0, FullDrawMiss, 1.0, false);
		}

		/// <summary>
		/// The shot button pressed (/ac draw normal | move): the bow is drawn. The client roots you while you draw (walks you at
		/// half speed for a moving shot) and shows the stages: "draw|full|grace|crit|reach|quick|critMs|overMs|kind".
		/// </summary>
		public static void StartDraw(GamePlayer player, bool move)
		{
			ActionCombatState state = Get(player);

			if (state.Drawing)
				return;

			if (GameLoop.GameLoopTime < state.NextShotAt - 100)
			{
				Send(player, "draw|0");                // still recovering from the last shot
				return;
			}

			DbInventoryItem weapon = player.ActiveWeapon;

			if (player.ActiveWeaponSlot is not eActiveWeaponSlot.Distance || !IsBow(weapon))
			{
				Send(player, "draw|0");
				return;
			}

			bool archer = CanSpecBow(player, weapon);
			string kind = !archer ? "basic" : move ? "move" : "archer";
			int cost = RangeAttackComponent.DEFAULT_ENDURANCE_COST * (kind == "move" ? 2 : 1);
			string refusal = null;

			if (!player.IsAlive || player.IsIncapacitated)
				refusal = "You can't draw your bow now.";
			else if (player.rangeAttackComponent.UpdateAmmo(weapon) == null)
				refusal = "You must select a quiver slot to draw from!";
			else if (!player.rangeAttackComponent.IsAmmoCompatible)
				refusal = "You can't use your selected quiver slot with this weapon!";
			else if (player.Endurance < cost)
				refusal = "You are too tired to draw your bow!";

			if (refusal != null)
			{
				player.Out.SendMessage(refusal, eChatType.CT_System, eChatLoc.CL_SystemWindow);
				Send(player, "draw|0");
				return;
			}

			// The full draw: the classic shot time (the bow, Quickness, archery speed).
			RangeAttackComponent ranged = player.rangeAttackComponent;
			eRangedAttackType before = ranged.RangedAttackType;
			ranged.RangedAttackType = eRangedAttackType.Normal;
			int full = Math.Max(500, player.attackComponent.AttackSpeed(weapon));
			ranged.RangedAttackType = before is eRangedAttackType.Critical ? eRangedAttackType.Normal : before;

			bool critKnown = kind == "archer" && player.GetAbilityLevel(Abilities.Critical_Shot) > 0;
			var stages = StagesFor(full, critKnown, kind);
			state.Drawing = true;
			state.DrawCrit = critKnown;
			state.DrawKind = kind;
			state.DrawStart = GameLoop.GameLoopTime;
			state.DrawFullMs = full;
			state.DrawQuickMs = stages.Quick;
			state.DrawCritMs = stages.Crit;
			state.DrawOverMs = stages.Over;
			state.Overdrawing = false;
			state.DrawTimer?.Stop();
			state.DrawTimer = new ECSGameTimer(player, DrawTick, DrawTickMs);
			// the bow's reach without the height bonus (the client adds that itself for the out-of-range warning)
			int reach = player.attackComponent.AttackRange;

			if (player.TargetObject is GameLiving aimed)
				reach -= (player.Z - aimed.Z) / 2;

			int crit = stages.Crit == int.MaxValue ? 0 : stages.Crit;
			int over = stages.Over == int.MaxValue ? 0 : stages.Over;
			Send(player, $"draw|{full}|{OverdrawGraceMs}|{(critKnown ? 1 : 0)}|{reach}|{stages.Quick}|{crit}|{over}|{kind}");
		}

		private static int DrawTick(ECSGameTimer timer)
		{
			if (timer.Owner is not GamePlayer player)
				return 0;

			ActionCombatState state = Get(player);

			if (!state.Drawing)
				return 0;

			if (!player.IsAlive || player.IsIncapacitated || player.ActiveWeaponSlot is not eActiveWeaponSlot.Distance)
			{
				CancelDraw(player, null);
				return 0;
			}

			if (player.IsBeingInterruptedByOther && !AlbionKits.SteadyDraw(player))   // (a Scout's Shield and Bow holds the draw)
			{
				CancelDraw(player, "Your shot is interrupted!");
				return 0;
			}

			long held = GameLoop.GameLoopTime - state.DrawStart;

			if (state.DrawOverMs != int.MaxValue && held > state.DrawOverMs)
			{
				// Overdrawn: the arms burn - endurance drains fast, and an empty pool ends it.
				int drain = Math.Max(2, player.MaxEndurance * 3 / 100);

				if (!state.Overdrawing)
				{
					state.Overdrawing = true;
					Send(player, "overdraw");
				}

				if (player.Endurance < drain + RangeAttackComponent.DEFAULT_ENDURANCE_COST)
				{
					CancelDraw(player, "Your arms give out and you lower your bow.");
					return 0;
				}

				player.ChangeEndurance(player, eEnduranceChangeType.Spell, -drain);
			}

			return DrawTickMs;
		}

		public static void CancelDraw(GamePlayer player, string why)
		{
			ActionCombatState state = Get(player);

			if (!state.Drawing)
				return;

			state.Drawing = false;
			state.Overdrawing = false;
			state.DrawTimer?.Stop();
			state.DrawTimer = null;

			if (why != null)
				player.Out.SendMessage(why, eChatType.CT_System, eChatLoc.CL_SystemWindow);

			Send(player, "draw|0");
		}

		/// <summary>The shot button let go (/ac loose): the arrow goes, as good as the draw (StageFor).</summary>
		public static void Loose(GamePlayer player)
		{
			ActionCombatState state = Get(player);

			if (!state.Drawing)
				return;

			long held = GameLoop.GameLoopTime - state.DrawStart;
			int full = state.DrawFullMs;
			string kind = state.DrawKind;
			var at = (state.DrawQuickMs, state.DrawCritMs, state.Overdrawing ? Math.Min(state.DrawOverMs, (int) held) : state.DrawOverMs);
			state.Drawing = false;
			state.Overdrawing = false;
			state.DrawTimer?.Stop();
			state.DrawTimer = null;

			DbInventoryItem weapon = player.ActiveWeapon;
			GameLiving target = AttackableTarget(player);
			double critMod = target != null ? Math.Clamp(2 + (player.EffectiveLevel - target.EffectiveLevel) * 0.075, 1.1, 2.0) : 2.0;
			Stage? stage = StageFor(held, full, at, kind, critMod);
			string refusal = null;

			if (player.ActiveWeaponSlot is not eActiveWeaponSlot.Distance || !IsBow(weapon))
				refusal = "";
			else if (stage == null)
				refusal = "You let go before the string was drawn back.";
			else if (target == null)
				refusal = "You need a target to shoot at.";
			else if (!player.IsWithinRadius(target, (int) (player.attackComponent.AttackRange * stage.Value.Reach)))
				refusal = stage.Value.Reach < 1.0 && player.IsWithinRadius(target, player.attackComponent.AttackRange)
					? $"{target.GetName(0, true)} is too far for a quick shot - draw it fully."
					: $"{target.GetName(0, true)} is too far away.";
			else if (!player.TargetInView)
				refusal = $"You can't see {target.GetName(0, false)}.";
			else if (!player.IsObjectInFront(target, 90))
				refusal = $"{target.GetName(0, true)} is not in front of you.";
			else if (player.rangeAttackComponent.UpdateAmmo(weapon) == null)
				refusal = "You are out of ammunition.";

			if (refusal != null)
			{
				if (refusal != "")
					player.Out.SendMessage(refusal + " You lower your bow.", eChatType.CT_System, eChatLoc.CL_SystemWindow);

				Send(player, "draw|0");
				return;
			}

			Stage s = stage.Value;
			bool critical = s.Critical;

			// The arrow: endurance and ammunition (twice the endurance on the move), the release, then the hit when it lands.
			RangeAttackComponent ranged = player.rangeAttackComponent;
			eRangedAttackType type = critical ? eRangedAttackType.Critical : eRangedAttackType.Normal;
			ranged.RangedAttackType = type;
			DbInventoryItem ammo = ranged.Ammo;
			ranged.RemoveEnduranceAndAmmoOnShot();
			ranged.RangedAttackType = eRangedAttackType.Normal;

			if (kind == "move")
				player.ChangeEndurance(player, eEnduranceChangeType.Spell, -RangeAttackComponent.DEFAULT_ENDURANCE_COST);

			int ticksToTarget = player.GetDistanceTo(target) * 1000 / RangeAttackComponent.PROJECTILE_FLIGHT_SPEED;
			byte flightDuration = (byte) (ticksToTarget > 350 ? 1 + (ticksToTarget - 350) / 75 : 1);
			bool thrown = weapon.Object_Type == (int) eObjectType.Thrown;

			foreach (GamePlayer viewer in player.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
			{
				if (thrown)
					viewer.Out.SendInterruptAnimation(player);

				viewer.Out.SendCombatAnimation(player, target, (ushort) weapon.Model, 0x00, viewer.Out.BowShoot, flightDuration, 0x00, target.HealthPercent);
			}

			WeaponAction shot = new(player, target, weapon, s.Effectiveness, full, type, ammo) { ActionMissChance = s.Miss };
			player.attackComponent.weaponAction = shot;

			if (!HibernianHybrids.CamouflageShot(player, target, ticksToTarget) && !AlbionKits.HiddenNestShot(player, target, ticksToTarget))
				player.Stealth(false);                                             // (a Ranger's Camouflage, a Scout's Hidden Nest keep you hidden)

			if (s.Critical || s.Name == "overdrawn")                               // (Penetrating Arrow: on through to those behind)
			{
				HibernianHybrids.PierceThrough(player, target, weapon, s.Effectiveness, full, type, ammo, s.Miss, ticksToTarget);
				AlbionKits.PinningShot(player, target, ticksToTarget);            // (a Scout's Pinning Shot)
				MidgardKits.MarkThePrey(player, target, ticksToTarget);           // (a Hunter's Mark the Prey)
			}

			if (ticksToTarget > 0)
				new ECSGameTimer(player, new ECSGameTimer.ECSTimerCallback(shot.Execute), ticksToTarget);
			else
				shot.Execute();

			state.NextShotAt = GameLoop.GameLoopTime + ShotDelayMs;
			Send(player, $"shot|{s.Name}|{(critical ? 1 : 0)}");
		}

		public readonly record struct ShotNumbers(double Effectiveness, double CritEffectiveness, double CritChance, double Miss);

		/// <summary>
		/// (The two-button draw before the charged shots - kept for its tests.) A shot by its draw: f = share of the full draw
		/// (0..1), over = overdrawn. Normal: early 35%..100% damage and 3%..53% miss, full 100% / 3%, overdrawn 160% / 40%.
		/// Critical: crit chance f^4 early (always when full or overdrawn), the critical shot's damage (critMod; x1.3
		/// overdrawn), miss 5%..65% early, 3% full, 45% overdrawn.
		/// </summary>
		public static ShotNumbers ShotFor(double f, bool over, bool crit, double critMod)
		{
			f = Math.Clamp(f, 0.0, 1.0);
			double early = 0.35 + 0.65 * f;

			if (crit)
			{
				double chance = over || f >= 1.0 ? 1.0 : Math.Pow(f, 4);
				double miss = over ? OverdrawMiss + 0.05 : f >= 1.0 ? FullDrawMiss : 0.05 + (1 - f) * 0.6;
				return new(over ? early * 1.3 : early, over ? critMod * 1.3 : critMod, chance, miss);
			}

			double eff = over ? OverdrawDamage : f >= 1.0 ? 1.0 : early;
			double normalMiss = over ? OverdrawMiss : f >= 1.0 ? FullDrawMiss : FullDrawMiss + (1 - f) * 0.5;
			return new(eff, eff, 0.0, normalMiss);
		}

		/// <summary>/ac quiver 1-4 | next | prev: the quiver slot your arrows come from (the quiver window, Shift + wheel).</summary>
		public static void SelectQuiver(GamePlayer player, string which)
		{
			eActiveQuiverSlot[] slots = [eActiveQuiverSlot.First, eActiveQuiverSlot.Second, eActiveQuiverSlot.Third, eActiveQuiverSlot.Fourth];
			eInventorySlot[] items = [eInventorySlot.FirstQuiver, eInventorySlot.SecondQuiver, eInventorySlot.ThirdQuiver, eInventorySlot.FourthQuiver];
			int current = Array.IndexOf(slots, player.rangeAttackComponent.ActiveQuiverSlot);

			if (which is "next" or "prev")
			{
				int dir = which == "next" ? 1 : -1;
				int from = current >= 0 ? current : (dir > 0 ? -1 : 4);

				for (int i = 1; i <= 4; i++)
				{
					int at = ((from + dir * i) % 4 + 4) % 4;

					if (player.Inventory.GetItem(items[at]) != null && at != current)
					{
						player.SwitchQuiver(slots[at], true);
						return;
					}
				}

				player.Out.SendMessage(current >= 0 ? "You have no other arrows in your quiver." : "Your quiver is empty.", eChatType.CT_System, eChatLoc.CL_SystemWindow);
				return;
			}

			if (int.TryParse(which, out int n) && n is >= 1 and <= 4)
			{
				if (player.Inventory.GetItem(items[n - 1]) == null)
					player.Out.SendMessage($"The quiver slot {n} is empty!", eChatType.CT_System, eChatLoc.CL_SystemWindow);
				else
					player.SwitchQuiver(slots[n - 1], true);
			}
		}

		public static void SendWindup(GamePlayer player, GameNPC attacker, int ms, string kind = "n")
		{
			Send(player, $"windup|{attacker.ObjectID}|{ms}|{kind}");   // kind: MonsterMoves.Code (n plain, s style, p positional, h heavy, c cone)
		}

		/// <summary>A dodge press is open right now (a cone or a slam rolls past it).</summary>
		public static bool Dodging(GamePlayer player)
		{
			ActionCombatState state = Get(player);
			if (GameLoop.GameLoopTime - state.DodgeAt > state.DodgeWindowMs)
				return false;
			state.DodgeAnswered = true;
			return true;
		}

		/// <summary>Out of breath (owner 2026-11-19, endurance as poise): below half your endurance a timed parry or
		/// block lets more through.</summary>
		public static double Tired(GamePlayer player, double factor)
		{
			double f = MonsterMoves.DefenseFactor(player);
			return f >= 1 ? factor : 1.0 - (1.0 - factor) * f;
		}

		// ------------------------------------------------------------------ style picks (owner 2026-10-30)
		// The Action Combat Styles window: which style each button / reaction fires. Unpicked slots fire the best
		// usable style of their kind, as before. A pick stands only while the weapon in hand can do it.

		public const string PicksKey = "ActionCombatStyles";
		public static readonly string[] StyleSlots = { "anytime", "parry", "block", "dodge", "front", "side", "back" };

		/// <summary>Which pick slot a style belongs to, or null (chains, reactions to your own avoided blows).</summary>
		public static string SlotOf(Style style)
		{
			if (style.OpeningRequirementType is Style.eOpening.Positional)
			{
				return (Style.eOpeningPosition) style.OpeningRequirementValue switch
				{
					Style.eOpeningPosition.Back => "back",
					Style.eOpeningPosition.Side => "side",
					_ => "front"
				};
			}

			if (style.OpeningRequirementType is Style.eOpening.Defensive)
			{
				return style.AttackResultRequirement switch
				{
					Style.eAttackResultRequirement.Parry => "parry",
					Style.eAttackResultRequirement.Block => "block",
					Style.eAttackResultRequirement.Evade => "dodge",
					_ => null
				};
			}

			return KindOf(style) == "anytime" ? "anytime" : null;
		}

		private static Dictionary<string, int> Picks(GamePlayer player)
		{
			ActionCombatState state = Get(player);

			if (state.StylePicks != null)
				return state.StylePicks;

			state.StylePicks = new Dictionary<string, int>();
			DbCoreCharacterXCustomParam record = DOLDB<DbCoreCharacterXCustomParam>.SelectObject(
				DB.Column("DOLCharactersObjectId").IsEqualTo(player.ObjectId).And(DB.Column("KeyName").IsEqualTo(PicksKey)));

			foreach (string pair in (record?.Value ?? "").Split(';', StringSplitOptions.RemoveEmptyEntries))
			{
				string[] kv = pair.Split('=');

				if (kv.Length == 2 && int.TryParse(kv[1], out int id) && id > 0)
					state.StylePicks[kv[0]] = id;
			}

			return state.StylePicks;
		}

		/// <summary>False when the player picked another style for this style's slot (and can use that one with this weapon).</summary>
		public static bool PickAllows(GamePlayer player, Style style, DbInventoryItem weapon)
		{
			string slot = SlotOf(style);

			if (slot == null || !Picks(player).TryGetValue(slot, out int id) || id == style.ID)
				return true;

			foreach (Style known in player.styleComponent.GetStyleList())
			{
				if (known.ID != id)
					continue;

				DbInventoryItem w = (eObjectType) known.WeaponTypeRequirement is eObjectType.Shield ? player.ActiveLeftWeapon : player.ActiveWeapon;
				return w == null || !StyleProcessor.IsStyleForWeapon(known, player, w);   // the pick can't be done now: any will do
			}

			return true;                                    // the picked style is no longer known
		}

		public static void SetPick(GamePlayer player, string slot, string value)
		{
			if (Array.IndexOf(StyleSlots, slot) < 0)
				return;

			Dictionary<string, int> picks = Picks(player);

			if (int.TryParse(value, out int id) && id > 0)
				picks[slot] = id;
			else
				picks.Remove(slot);

			StringBuilder sb = new();

			foreach (KeyValuePair<string, int> kv in picks)
				sb.Append(kv.Key).Append('=').Append(kv.Value).Append(';');

			DbCoreCharacterXCustomParam record = DOLDB<DbCoreCharacterXCustomParam>.SelectObject(
				DB.Column("DOLCharactersObjectId").IsEqualTo(player.ObjectId).And(DB.Column("KeyName").IsEqualTo(PicksKey)));

			if (record == null)
				GameServer.Database.AddObject(new DbCoreCharacterXCustomParam(player.ObjectId, PicksKey, sb.ToString()));
			else
			{
				record.Value = sb.ToString();
				GameServer.Database.SaveObject(record);
			}

			SendStyleSlot(player, slot);
		}

		/// <summary>The window's contents: per slot, the pick (0 = best usable) and the styles you know for it.</summary>
		public static void SendStyles(GamePlayer player)
		{
			foreach (string slot in StyleSlots)
				SendStyleSlot(player, slot);

			Send(player, "styles|end");
		}

		private static void SendStyleSlot(GamePlayer player, string slot)
		{
			Picks(player).TryGetValue(slot, out int picked);
			StringBuilder sb = new($"styles|{slot}|{picked}");

			foreach (Style style in player.styleComponent.GetStyleList())
			{
				if (SlotOf(style) == slot)
					sb.Append('|').Append(style.ID).Append('~').Append(style.Name.Replace("|", "/").Replace("~", "-"));
			}

			Send(player, sb.ToString());
		}

		public static string Describe(GamePlayer player)
		{
			ActionCombatState state = Get(player);
			StringBuilder sb = new();
			sb.AppendLine($"Action combat is {(state.Enabled ? "ON" : "OFF")}.");
			double chest = ArmorScore(player, eArmorSlot.TORSO);
			(int pc, int pw) = ParryChainForRank(RiposteLevel(player));
			sb.AppendLine($"Timed parry takes {ParryFactorFor(player.GetModifiedSpecLevel(Specs.Parry), chest) * 100:0}% of a blow on your chest (Parry {player.GetModifiedSpecLevel(Specs.Parry)}, armor {chest * 100:0}%); window {Window(player, eActionDefense.Parry)} ms; a miss in combat costs {MissedDefenseCost(player, eActionDefense.Parry)} endurance. Riposte {RiposteLevel(player)}: {pc} more for {pw} ms.");

			if (HasShield(player))
			{
				(int bc, int bw) = BlockChainFor(player.GetModifiedSpecLevel(Specs.Shields), ShieldSize(player));
				sb.AppendLine($"Timed block takes {BlockFactorFor(player.GetModifiedSpecLevel(Specs.Shields), chest) * 100:0}% (Shields {player.GetModifiedSpecLevel(Specs.Shields)}); window {Window(player, eActionDefense.Block)} ms; a miss costs {MissedDefenseCost(player, eActionDefense.Block)}. Then {bc} more for {bw} ms, {BlockChainArc(ShieldSize(player))} degrees round.");
			}

			(int ec, int ew) = EvadeChainFor(player.GetAbilityLevel(Abilities.Evade));
			sb.AppendLine($"Dodge avoids the whole blow (Evade {player.GetAbilityLevel(Abilities.Evade)}); window {Window(player, eActionDefense.Dodge)} ms; a miss costs {MissedDefenseCost(player, eActionDefense.Dodge)}. Then {ec} more for {ew} ms.");
			sb.Append($"After a press, {ParryCooldownMs} ms past its window before the next - at once after one that caught a blow.");
			return sb.ToString();
		}
	}
}
