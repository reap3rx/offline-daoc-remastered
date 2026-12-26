using System;
using System.Collections.Generic;
using System.Linq;
using System.Runtime.CompilerServices;
using DOL.Database;
using DOL.Events;
using DOL.GS.PacketHandler;
using DOL.GS.Spells;
using DOL.GS.Styles;

namespace DOL.GS
{
    /// <summary>
    /// The weapon lines' class versions (owner 2026-11-19: "Champions ... would have their own special version of Large
    /// Weapons, same with Heroes, and then there would be a basic version of it ... the uniqueness is baked into the skill
    /// lines"). Every class's styles are its own rows already (style.ClassId); here each class's version of a line is
    /// reshaped at start-up - never written to the database, so it changes with the build. The same styles at the same
    /// levels and openings for everyone (what you learn on one carries over); what a style does when it lands is the
    /// class's: the Hero hits harder and controls (stuns, roots, bleeds), the Champion infuses Valor (its debuffs, around
    /// the target or in a cone). Positionals catch something turned away (often running at your healer): roots, deep
    /// snares, the big stun; front and reactive styles answer what is hitting you.
    ///
    /// Large Weapons (agreed 19 Nov), the taunt and detaunt gone (taunts are shouts now - TauntShouts):
    ///   lvl  style (opening)                 Hero                                Champion
    ///    4   Celtic Rage (after you parry)   endurance back                      drains the target's endurance to you
    ///    6   Celtic Sweep (anytime, cleave)  heavier on each it hits             Submission (DEX/QUI) on all it hits
    ///    8   Hamstring (behind)              root 4 s (breaks on damage)         Languor: deep snare that holds
    ///   10   Hibernian Force (side)          a deep bleed                        Debility pulses around the target
    ///   12   Hibernian Vigor (chain)         3 s stun                            Blast of Courage
    ///   18   Obliteration (chain)            heavier, the slow kept              the slow spreads around the target
    ///   21   Frontal Assault (a sweep, 2026-12-08: no front positionals)  a stagger on all it hits   a cone of Demoralization ahead of you
    ///   25   Gigantic Blow (chain)           more growth, surer to hit           the blow and a Valor blast
    ///   29   Ultimate Recovery (after parry) 6 s stun                            Submission on what parried you
    ///   34   Demolish (chain)                armour sundered                     Atony pulses around the target
    ///   39   Shatter (after block)           bleed, its block broken a while     endurance drained around the target
    ///   44   Devastate (chain)               4 s stun                            Ultimate Demoralization around it
    ///   50   Annihilation (behind)           9 s stun and a grievous bleed       Blast of the Champion around it, Crawl
    /// Others (2, 15) as they were. Basic (a class learning the line later - not yet) keeps the line as it was.
    /// Proc spells: ids 30801-30899, hidden line "Style Rework Effects".
    /// </summary>
    public static partial class StyleRework
    {
        public const string HiddenLine = "Style Rework Effects";
        public const int Hero = 44, Champion = 45, Blademaster = 43;
        public const string LargeWeapons = "Large Weapons";

        // Large Weapons' style ids
        const int Rage = 291, Sweep = 292, Hamstring = 293, Force = 294, Vigor = 295, Obliteration = 297, Frontal = 298,
            Gigantic = 299, Recovery = 300, Demolish = 301, Shatter = 302, Devastate = 303, Annihilation = 304;

        // the proc spells
        // (ids 30801-30899: free in the database and in the scripts - the first try, 64101+, were the King's pets' summons)
        const int HamSnare = 30801, HamRoot = 30802, HamLanguor = 30803, DeepBleed = 30804, DebilityPulse = 30805,
            Stun3 = 30806, BlastCourage = 30807, LethargySpread = 30808, Stagger = 30809, DemoralizeCone = 30810,
            BlastBravery = 30811, Submission = 30812, Sunder = 30813, AtonyPulse = 30814, DrainAround = 30815,
            Stun4 = 30816, UltDemoralize = 30817, GrievousBleed = 30818, BlastChampion = 30819, Crawl = 30820,
            RageDrain = 30821,
            // (the other weapon lines)
            Debility1 = 30822, Root3 = 30823, Stun5 = 30824, SubmissionPulse = 30825, HasteSelf = 30826, ParrySelf = 30827,
            EvadeSelf = 30828, Dazed = 30829, Dent = 30830, Root6 = 30831, SmallBleed = 30832, TailBleed = 30833, BleedB1 = 30834,
            BleedB2 = 30835, BleedB3 = 30836, HeavySnare = 30837,
            // (shields)
            Bulwark = 30838, BulwarkGroup = 30839, ShieldWallGroup = 30840,
            // (the Nightshade, the Ranger and the Valewalker)
            Exposed = 30841, DisengageRush = 30842;

        /// <summary>Cleaving styles: (class, style id) -> its arc, how many more it reaches, its share of the blow, extra reach.</summary>
        static readonly Dictionary<(int, int), (int Arc, int Extra, double Factor, int Reach)> Cleaves = new();
        public const int CleaveArc = 120, CleaveExtra = 2;
        public const double CleaveFactor = 0.7, HeroCleaveFactor = 0.9;

        /// <summary>A style that buffs you when it lands: (class, style id) -> spell ids cast on yourself (the Blademaster's
        /// bursts of speed, parry and evade).</summary>
        static readonly Dictionary<(int, int), int[]> SelfProcs = new();

        /// <summary>A style whose off-hand strikes again: (class, style id) -> its share of the blow.</summary>
        static readonly Dictionary<(int, int), double> OffhandStrikes = new();
        public const double OffhandShare = 0.4;
        public const ushort SweepFx = 474, SweepHitFx = 2143;   // (Blasting Gale's swirl; a rending slash)

        [GameServerStartedEvent]
        public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
        {
            try
            {
                Register();
            }
            catch (Exception ex)
            {
                Console.WriteLine("[StyleRework] " + ex);
            }
        }

        public static void Register()
        {
            // ---- the proc spells
            Hidden(Db(HamSnare, "Hamstrung", "StyleSpeedDecrease", value: 40, duration: 8, effect: 2135, msg1: "Your leg is cut and you slow!"));
            Hidden(Db(HamRoot, "Hamstrung", "SpeedDecrease", value: 99, duration: 4, effect: 11310, icon: 11361, msg1: "Your hamstring is cut - you can't move!"));
            Hidden(Db(HamLanguor, "Languor", "UnbreakableSpeedDecrease", value: 50, duration: 8, effect: 5437, icon: 5437, msg1: "Your legs grow heavy!"));
            Hidden(Db(DeepBleed, "Deep Bleeding", "StyleBleeding", damage: 8, duration: 32, frequency: 40, damageType: 10, effect: 2130));
            Hidden(Db(DebilityPulse, "Debility", "StrengthConstitutionDebuff", value: 20, duration: 20, radius: 300, effect: 5401, icon: 5401));
            Hidden(Db(Stun3, "Stunned", "StyleStun", duration: 3, effect: 2132));
            Hidden(Db(BlastCourage, "Blast of Courage", "DirectDamage", damage: 40, damageType: 12, effect: 5428));
            Hidden(Db(LethargySpread, "Lethargy", "CombatSpeedDebuff", value: 15, duration: 20, radius: 300, effect: 5421, icon: 5421));
            Hidden(Db(Stagger, "Staggered", "StyleStun", duration: 2, effect: 2132));
            Hidden(Db(DemoralizeCone, "Demoralization", "CombatSpeedDebuff", value: 15, duration: 15, range: 400, radius: 90,
                target: "Cone", effect: 5423, icon: 5423));
            Hidden(Db(BlastBravery, "Blast of Bravery", "DirectDamage", damage: 70, damageType: 12, effect: 5429));
            Hidden(Db(Submission, "Submission", "DexterityQuicknessDebuff", value: 25, duration: 30, effect: 5411, icon: 5411));
            Hidden(Db(Sunder, "Sundered Armor", "ArmorAbsorptionDebuff", value: 15, duration: 20, effect: 2140, icon: 2140,
                msg1: "Your armor is sundered!"));
            Hidden(Db(AtonyPulse, "Atony", "StrengthConstitutionDebuff", value: 30, duration: 20, radius: 300, effect: 5403, icon: 5403));
            Hidden(Db(DrainAround, "Draining Valor", "EnduranceDrain", damage: 12, radius: 300, effect: 5436));
            Hidden(Db(Stun4, "Stunned", "StyleStun", duration: 4, effect: 2132));
            Hidden(Db(UltDemoralize, "Ultimate Demoralization", "CombatSpeedDebuff", value: 19, duration: 20, radius: 300, effect: 5427, icon: 5427));
            Hidden(Db(GrievousBleed, "Grievous Bleeding", "StyleBleeding", damage: 12, duration: 40, frequency: 40, damageType: 10, effect: 2130));
            Hidden(Db(BlastChampion, "Blast of the Champion", "DirectDamage", damage: 150, damageType: 12, radius: 300, effect: 5435));
            Hidden(Db(Crawl, "Crawl", "UnbreakableSpeedDecrease", value: 60, duration: 10, effect: 5440, icon: 5440, msg1: "You can barely move!"));
            Hidden(Db(RageDrain, "Valor's Thirst", "EnduranceDrain", damage: 8, effect: 5436));

            // ---- no styles from the front but the stealth opener (before the class lines, whose words name the opening)
            Console.WriteLine($"[StyleRework] from the front no more: {NoFrontStyles()} styles moved");

            // ---- Large Weapons: the Hero's and the Champion's versions
            int changed = 0;
            foreach (int cls in new[] { Hero, Champion })
            {
                bool hero = cls == Hero;
                // the taunt and detaunt become the cleave and the early back positional
                changed += Reshape(cls, Sweep, "Celtic Sweep", open: 0, value: 0, result: 0, growth: 0.55, hit: 5, def: 0, end: 15,
                    procs: hero ? new int[0] : new[] { Submission });
                changed += Reshape(cls, Hamstring, "Hamstring", open: 2, value: 0, result: 0, growth: 0.6, hit: 10, def: 0, end: 10,
                    procs: new[] { hero ? HamRoot : HamLanguor });
                changed += Procs(cls, Rage, hero ? new int[0] : new[] { RageDrain });
                changed += Procs(cls, Force, hero ? new[] { DeepBleed } : new[] { DebilityPulse });
                changed += Procs(cls, Vigor, hero ? new[] { Stun3 } : new[] { BlastCourage });
                if (hero)
                    changed += Grow(cls, Obliteration, 0.2);
                else
                    changed += Procs(cls, Obliteration, new[] { LethargySpread });
                changed += Procs(cls, Frontal, hero ? new[] { Stagger } : new[] { DemoralizeCone });
                if (hero)
                    changed += Grow(cls, Gigantic, 0.15, hit: 10);
                else
                    changed += Procs(cls, Gigantic, new[] { BlastBravery });
                if (!hero)
                    changed += Procs(cls, Recovery, new[] { Submission });
                changed += hero ? Procs(cls, Demolish, new[] { Sunder }) : Procs(cls, Demolish, new[] { AtonyPulse });
                if (!hero)
                    changed += Procs(cls, Shatter, new[] { DrainAround });
                changed += Procs(cls, Devastate, hero ? new[] { Stun4 } : new[] { UltDemoralize });
                changed += hero ? AddProcs(cls, Annihilation, new[] { GrievousBleed }) : Procs(cls, Annihilation, new[] { BlastChampion, Crawl });
                Cleaves[(cls, Sweep)] = (CleaveArc, CleaveExtra, hero ? HeroCleaveFactor : CleaveFactor, 0);
            }
            Console.WriteLine($"[StyleRework] Large Weapons: {changed} style changes for the Hero and Champion");
            Console.WriteLine($"[StyleRework] the other Hibernian lines: {OtherLines()} style changes");
            Console.WriteLine($"[StyleRework] shields: {ShieldLine()} style changes");
            Console.WriteLine($"[StyleRework] Warden and Bard: {NatureLines()} style changes");
            Console.WriteLine($"[StyleRework] Nightshade, Ranger and Valewalker: {WildLines()} style changes");
            Console.WriteLine($"[StyleRework] Veilblade: {VeilLine()} style changes");
            Console.WriteLine($"[StyleRework] Geisbound: {GeisLine()} style changes");
            Console.WriteLine($"[StyleRework] Caliburn: {CaliburnLine()} style changes");
            Console.WriteLine($"[StyleRework] Banneret: {BanneretLine()} style changes");
            Console.WriteLine($"[StyleRework] Hammer-Heir: {HammerHeirLine()} style changes");
            Console.WriteLine($"[StyleRework] Albion: {AlbionLines()} style changes");
            Console.WriteLine($"[StyleRework] Midgard: {MidgardLines()} style changes");
            Dump();
        }

        // ------------------------------------------------------------------ no front positionals (owner 2026-12-08)
        // "get rid of all 'in front of target' styles aside from the stealth opener Perforate Artery" - a front positional
        // took the STYLE button over a lit reaction whenever you stood face to face with what you fight. Agreed the same day:
        // Havoc from the side, Dual Shadows from behind, Frontal Assault an anytime sweep, the Armsman's Brace after a parry
        // (a polearm is two-handed: no block).

        /// <summary>(class, style id) -> its new opening: type (0 offensive, 1 defensive, 2 positional), value (positional: 0
        /// back, 1 side), attack result (0 any, 3 parry).</summary>
        public static readonly Dictionary<(int Class, int Id), (int Open, int Value, int Result)> FrontMoves = new()
        {
            [((int) eCharacterClass.Thane, 186)] = (2, 1, 0),
            [((int) eCharacterClass.Warrior, 186)] = (2, 1, 0),
            [((int) eCharacterClass.Shadowblade, 186)] = (2, 1, 0),
            [((int) eCharacterClass.Skald, 186)] = (2, 1, 0),
            [((int) eCharacterClass.Berserker, 186)] = (2, 1, 0),
            [((int) eCharacterClass.Savage, 186)] = (2, 1, 0),
            [((int) eCharacterClass.Infiltrator, 130)] = (2, 0, 0),
            [((int) eCharacterClass.Mercenary, 130)] = (2, 0, 0),
            [((int) eCharacterClass.Hero, 298)] = (0, 0, 0),
            [((int) eCharacterClass.Champion, 298)] = (0, 0, 0),
            [((int) eCharacterClass.Armsman, 88)] = (1, 0, 3),
        };

        static int NoFrontStyles()
        {
            int n = 0;
            foreach (var kv in FrontMoves)
                if (Ref(kv.Key.Class, kv.Key.Id) is Style st)
                {
                    DbStyle d = st.Db;
                    d.OpeningRequirementType = kv.Value.Open;
                    d.OpeningRequirementValue = kv.Value.Value;
                    d.AttackResultRequirement = kv.Value.Result;
                    n++;
                }
            // Frontal Assault: a sweep now, its stagger / Demoralization on all it catches
            CleaveAt(Hero, Frontal, CleaveArc, CleaveExtra, HeroCleaveFactor);
            CleaveAt(Champion, Frontal, CleaveArc, CleaveExtra, CleaveFactor);
            return n;
        }

        // ------------------------------------------------------------------ the other Hibernian lines (agreed 20 Nov)
        //   Hero: stuns, roots, bleeds, heavier chains.  Champion: Valor's debuffs around the target, blasts, drains.
        //   Blademaster (the dual-wield duelist): bursts of attack speed, parry / evade up after a good opening, an off-hand
        //   strike, bleeds that stack. Every class: the taunt / detaunt slots become a cleave and a new style.

        static int OtherLines()
        {
            Hidden(Db(Debility1, "Debility", "StrengthConstitutionDebuff", value: 20, duration: 20, effect: 5401, icon: 5401));
            Hidden(Db(Root3, "Rooted", "SpeedDecrease", value: 99, duration: 3, effect: 11310, icon: 11361, msg1: "You can't move!"));
            Hidden(Db(Stun5, "Stunned", "StyleStun", duration: 5, effect: 2132));
            Hidden(Db(SubmissionPulse, "Submission", "DexterityQuicknessDebuff", value: 25, duration: 20, radius: 300, effect: 5411, icon: 5411));
            Hidden(Db(HasteSelf, "Blade Rush", "CombatSpeedBuff", value: 15, duration: 8, target: "Self", effect: 413, icon: 413,
                msg1: "Your blades quicken!"));
            Hidden(Db(ParrySelf, "Riposte Stance", "ParryBuff", value: 15, duration: 8, target: "Self", effect: 412, icon: 412,
                msg1: "You fall into a riposte stance."));
            Hidden(Db(EvadeSelf, "Light Feet", "EvadeBuff", value: 15, duration: 6, target: "Self", effect: 411, icon: 411,
                msg1: "Your feet grow light."));
            Hidden(Db(Dazed, "Dazed", "CombatSpeedDebuff", value: 20, duration: 6, effect: 2140, icon: 2140, msg1: "You are dazed!"));
            Hidden(Db(Dent, "Dented Armor", "ArmorAbsorptionDebuff", value: 8, duration: 15, effect: 2140, icon: 2140));
            Hidden(Db(Root6, "Rooted", "SpeedDecrease", value: 99, duration: 6, effect: 11310, icon: 11361, msg1: "You can't move!"));
            Hidden(Db(SmallBleed, "Bleeding", "StyleBleeding", damage: 3, duration: 12, frequency: 40, damageType: 10, effect: 2130));
            Hidden(Db(TailBleed, "Bleeding", "StyleBleeding", damage: 5, duration: 20, frequency: 40, damageType: 10, effect: 2130));
            Hidden(Db(BleedB1, "Open Wound", "StyleBleeding", damage: 4, duration: 20, frequency: 40, damageType: 10, effect: 2130));
            Hidden(Db(BleedB2, "Twin Wounds", "StyleBleeding", damage: 6, duration: 30, frequency: 40, damageType: 10, effect: 2130));
            Hidden(Db(BleedB3, "Third Wound", "StyleBleeding", damage: 6, duration: 30, frequency: 40, damageType: 10, effect: 2130));
            Hidden(Db(HeavySnare, "Pinned", "UnbreakableSpeedDecrease", value: 60, duration: 10, effect: 2135, icon: 2135,
                msg1: "A spear pins your leg!"));

            int n = 0;
            const int H = Hero, C = Champion, B = Blademaster;
            int[] none = new int[0];

            // ---- Blades (Hero, Champion, Blademaster)
            n += Procs(H, 246, new[] { Stagger }); About(H, 246, "After you parry: staggers it for 2 seconds.");
            n += Procs(C, 246, new[] { RageDrain }); About(C, 246, "After you parry: you drain your foe's endurance into your own.");
            n += AddProcs(B, 246, none); Self(B, 246, ParrySelf); About(B, 246, "After you parry: slows its attacks, and you fall into a riposte stance (parry up for 8 seconds).");
            foreach (int c in new[] { H, C, B })
            {
                n += Reshape(c, 247, "Arcing Blade", 0, 0, 0, growth: 0.55, hit: 5, def: 0, end: 15, procs: c == C ? new[] { Debility1 } : none);
                CleaveAt(c, 247, c == B ? 180 : CleaveArc, CleaveExtra, c == H ? HeroCleaveFactor : CleaveFactor);
                n += Reshape(c, 248, "Guarded Strike", 0, 0, 0, growth: 0.45, hit: 0, def: 15, end: 10, procs: none);
                About(c, 248, "A careful blow: your defense is raised until your next swing.");
            }
            About(H, 247, "A wide slash: also hits up to two more enemies in front of you, hard (90% of the blow).");
            About(C, 247, "A wide slash: also hits up to two more enemies in front of you (70% of the blow) and saps their strength and constitution.");
            About(B, 247, "A wide slash: also hits up to two more enemies around your front (70% of the blow).");
            n += Procs(H, 249, new[] { Root3 }); About(H, 249, "From the side: roots it for 3 seconds (damage frees it).");
            n += Procs(C, 249, new[] { LethargySpread }); About(C, 249, "From the side: lethargy spreads from your foe - everything around it attacks slower.");
            n += AddProcs(B, 249, none); Self(B, 249, HasteSelf); About(B, 249, "From the side: snares it, and your blades quicken for 8 seconds.");
            n += Procs(H, 256, new[] { Stun5, DeepBleed }); About(H, 256, "From behind: stuns for 5 seconds and leaves a deep bleed.");
            n += Procs(C, 256, new[] { SubmissionPulse }); About(C, 256, "From behind: Submission spreads from your foe - all around it lose dexterity and quickness.");
            n += Procs(B, 256, new[] { GrievousBleed }); Strike(B, 256); About(B, 256, "From behind: a grievous bleed, and your off-hand strikes again.");
            n += Grow(H, 259, 0.2); n += Procs(H, 259, new[] { Stun4 }); About(H, 259, "After Revenging Blade: a heavy blow that stuns for 4 seconds.");
            n += Procs(C, 259, new[] { BlastChampion }); About(C, 259, "After Revenging Blade: Blast of the Champion bursts around your foe.");
            n += AddProcs(B, 259, none); Strike(B, 259); Self(B, 259, HasteSelf); About(B, 259, "After Revenging Blade: your off-hand strikes again and your blades quicken.");

            // ---- Blunt (Hero, Champion, Blademaster)
            foreach (int c in new[] { H, C, B })
            {
                n += Reshape(c, 262, "Shockwave", 0, 0, 0, growth: 0.55, hit: 5, def: 0, end: 15, procs: new[] { Dazed });
                CleaveAt(c, 262, CleaveArc, CleaveExtra, c == H ? HeroCleaveFactor : CleaveFactor);
                About(c, 262, $"A crushing sweep: also hits up to two more enemies in front of you ({(c == H ? 90 : 70)}% of the blow), and dazes all it hits (slower attacks).");
                n += Reshape(c, 263, "Rattle", 0, 0, 0, growth: 0.5, hit: 5, def: 0, end: 10, procs: new[] { Dent });
                About(c, 263, "A ringing blow that dents its armour: your blows bite a little deeper for 15 seconds.");
            }
            n += Procs(H, 264, new[] { Stun3 }); About(H, 264, "From the side: stuns for 3 seconds.");
            n += Procs(C, 264, new[] { DebilityPulse }); About(C, 264, "From the side: Debility pulses from your foe, sapping the strength and constitution of all around it.");
            n += AddProcs(B, 264, none); Self(B, 264, EvadeSelf); About(B, 264, "From the side: slows its attacks, and your feet grow light (evade up for 6 seconds).");
            n += Procs(H, 269, new[] { Root6 }); About(H, 269, "From behind: roots it for 6 seconds (damage frees it). Stop one running at your healer.");
            n += Procs(C, 269, new[] { Crawl }); About(C, 269, "From behind: Crawl - it can barely move, through damage.");
            n += Grow(B, 269, 0.15); Strike(B, 269); About(B, 269, "From behind: a heavy blow, and your off-hand strikes again.");
            n += Procs(H, 272, new[] { Stun3 }); About(H, 272, "After you parry: stuns for 3 seconds.");
            n += Procs(C, 272, new[] { AtonyPulse }); About(C, 272, "After you parry: Atony pulses from your foe, sapping the strength and constitution of all around it.");
            n += AddProcs(B, 272, none); Self(B, 272, HasteSelf); About(B, 272, "After you parry: slows its attacks, and your blades quicken.");
            n += AddProcs(H, 274, new[] { Sunder }); About(H, 274, "After Stunning Blow: a long stun, and its armour is sundered.");
            n += Procs(C, 274, new[] { BlastChampion, UltDemoralize }); About(C, 274, "After Stunning Blow: Blast of the Champion and Ultimate Demoralization burst around your foe.");
            n += AddProcs(B, 274, none); Strike(B, 274); About(B, 274, "After Stunning Blow: a long stun, and your off-hand strikes again.");

            // ---- Piercing (Hero, Champion, Blademaster)
            n += Procs(H, 276, new[] { Root3 }); About(H, 276, "From behind: roots it for 3 seconds (damage frees it).");
            n += Procs(C, 276, new[] { Submission }); About(C, 276, "From behind: Submission - its dexterity and quickness fall.");
            n += AddProcs(B, 276, new[] { BleedB1 }); About(B, 276, "From behind: two wounds that bleed together.");
            foreach (int c in new[] { H, C, B })
            {
                n += Reshape(c, 277, "Wasp Swarm", 0, 0, 0, growth: 0.5, hit: 10, def: 0, end: 15, procs: new[] { SmallBleed });
                CleaveAt(c, 277, CleaveArc, CleaveExtra, c == H ? HeroCleaveFactor : CleaveFactor);
                About(c, 277, $"A flurry of jabs: also hits up to two more enemies in front of you ({(c == H ? 90 : 70)}% of the blow), and each of them bleeds.");
                n += Reshape(c, 279, "Scorpion's Tail", 2, 1, 0, growth: 0.6, hit: 10, def: 0, end: 10, procs: new[] { TailBleed });
                About(c, 279, "From the side: a stinging thrust that leaves a bleed.");
            }
            n += AddProcs(H, 283, new[] { Stun3 }); About(H, 283, "From the side: snares it and stuns for 3 seconds.");
            n += Procs(C, 283, new[] { LethargySpread }); About(C, 283, "From the side: lethargy spreads from your foe - everything around it attacks slower.");
            n += AddProcs(B, 283, none); Self(B, 283, HasteSelf); About(B, 283, "From the side: snares it, and your blades quicken.");
            About(H, 284, "After you evade: stuns for 5 seconds.");
            n += Procs(C, 284, new[] { DrainAround }); About(C, 284, "After you evade: Valor drains the endurance of everything around your foe.");
            n += AddProcs(B, 284, none); Self(B, 284, EvadeSelf); About(B, 284, "After you evade: stuns for 5 seconds, and your feet grow light (evade up).");
            n += Procs(H, 289, new[] { GrievousBleed }); About(H, 289, "After Dragonspider: a grievous bleed.");
            n += Procs(C, 289, new[] { BlastChampion }); About(C, 289, "After Dragonspider: Blast of the Champion bursts around your foe.");
            n += AddProcs(B, 289, new[] { BleedB2, BleedB3 }); About(B, 289, "After Dragonspider: three wounds that bleed together.");

            // ---- Celtic Spear (Hero)
            n += Procs(H, 307, new[] { HeavySnare }); About(H, 307, "From behind: pins its leg - a heavy snare that holds through damage.");
            n += Reshape(H, 308, "Flanking Spear", 2, 1, 0, growth: 0.6, hit: 10, def: 0, end: 10, procs: new[] { Root3 });
            About(H, 308, "From the side: roots it for 3 seconds (damage frees it).");
            n += Reshape(H, 309, "Sweeping Spear", 0, 0, 0, growth: 0.55, hit: 5, def: 0, end: 15, procs: none);
            CleaveAt(H, 309, 150, CleaveExtra, HeroCleaveFactor, 75);
            About(H, 309, "A long sweep of the spear: also hits up to two more enemies in a wide arc in front of you, further out than other sweeps (90% of the blow).");
            n += Procs(H, 318, new[] { Stun4 }); About(H, 318, "From the side: stuns for 4 seconds.");

            // ---- Celtic Dual (Blademaster)
            n += Reshape(B, 322, "Gale Spin", 0, 0, 0, growth: 0.5, hit: 5, def: 0, end: 20, procs: none);
            CleaveAt(B, 322, 360, 3, CleaveFactor);
            About(B, 322, "Spin with both blades: also hits up to three more enemies all around you (70% of the blow).");
            n += Reshape(B, 326, "Thunderclap", 0, 323, 7, growth: 0.8, hit: 10, def: 0, end: 10, procs: new[] { Stun3 });
            About(B, 326, "After Snow Shower: both blades crash down - stuns for 3 seconds.");
            n += AddProcs(B, 323, none); Self(B, 323, HasteSelf); About(B, 323, "From behind: snares it, and your blades quicken.");
            n += AddProcs(B, 327, none); Self(B, 327, HasteSelf); About(B, 327, "From the side: stuns for 4 seconds, and your blades quicken.");
            n += AddProcs(B, 333, none); Strike(B, 333); About(B, 333, "After Meteor Shower: a great bleed, and your off-hand strikes again.");
            n += AddProcs(B, 334, none); Strike(B, 334); About(B, 334, "After Tempest: slows its attacks, and your off-hand strikes again.");
            return n;
        }

        /// <summary>What each class's version of the reshaped lines does, written to style-rework.txt beside the server (a check).</summary>
        static void Dump()
        {
            try
            {
                var sb = new System.Text.StringBuilder();
                foreach (var cls in new[] { Hero, Champion, Blademaster, HibernianKits.Warden, HibernianKits.Bard,
                    HibernianHybrids.Nightshade, HibernianHybrids.Ranger, HibernianHybrids.Valewalker,
                    AlbionKits.Paladin, AlbionKits.Armsman, AlbionKits.Scout, AlbionKits.Minstrel, AlbionKits.Infiltrator,
                    AlbionKits.Friar, AlbionKits.Mercenary, AlbionKits.Reaver, MidgardKits.Thane, MidgardKits.Warrior, MidgardKits.Shadowblade,
                    MidgardKits.Skald, MidgardKits.Hunter, MidgardKits.Berserker, MidgardKits.Savage })
                    foreach (string spec in new[] { "Large Weapons", "Blades", "Blunt", "Piercing", "Celtic Spear", "Celtic Dual", "Critical Strike", "Scythe",
                        "Slash", "Crush", "Thrust", "Polearm", "Two Handed", "Dual Wield", "Flexible", "Staff",
                        "Sword", "Axe", "Hammer", "Left Axe", "Hand to Hand", "Spear" })
                        foreach (Style st in SkillBase.GetStyleList(spec, cls))
                        {
                            Style r = Ref(cls, st.ID) ?? st;
                            string procs = string.Join(", ", r.Procs.Select(p => $"{p.Spell.Name}[{p.Spell.ID}]{(p.ClassId != 0 ? "" : "*")}"));
                            string self = SelfProcs.TryGetValue((cls, r.ID), out int[] sp) ? " self:" + string.Join("/", sp) : "";
                            string strike = OffhandStrikes.ContainsKey((cls, r.ID)) ? " +offhand" : "";
                            string cleave = Cleaves.TryGetValue((cls, r.ID), out var c) ? $" cleave {c.Arc}deg x{c.Extra} {c.Factor}" : "";
                            sb.AppendLine($"{cls} {spec} {r.SpecLevelRequirement,2} {r.Name} ({r.OpeningRequirementType} {r.OpeningRequirementValue} {r.AttackResultRequirement}) | {procs}{self}{strike}{cleave} | {Describe(r)}");
                        }
                System.IO.File.WriteAllText("style-rework.txt", sb.ToString());
            }
            catch (Exception e)
            {
                Console.WriteLine("[StyleRework] dump: " + e.Message);
            }
        }

        // ------------------------------------------------------------------ the Warden's and the Bard's Blades / Blunt (agreed 20 Nov)
        //   Warden: every style that lands heals the group around you (Verdant Strike - HibernianKits); the positionals pin
        //   what runs - a snare from the side, a root from behind.  Bard: every style that lands is a Crescendo stack; the
        //   positionals daze (slower attacks) and lull, the parry answers daze.  Both: the taunt slots a sweep and a new style.

        static int NatureLines()
        {
            const int W = HibernianKits.Warden, D = HibernianKits.Bard;
            int[] none = new int[0];
            int n = 0;
            foreach (int c in new[] { W, D })
            {
                n += Reshape(c, 247, "Arcing Blade", 0, 0, 0, growth: 0.5, hit: 5, def: 0, end: 15, procs: none);
                CleaveAt(c, 247, CleaveArc, CleaveExtra, CleaveFactor);
                n += Reshape(c, 248, "Guarded Strike", 0, 0, 0, growth: 0.45, hit: 0, def: 15, end: 10, procs: none);
                n += Reshape(c, 262, "Shockwave", 0, 0, 0, growth: 0.5, hit: 5, def: 0, end: 15, procs: new[] { Dazed });
                CleaveAt(c, 262, CleaveArc, CleaveExtra, CleaveFactor);
                n += Reshape(c, 263, "Rattle", 0, 0, 0, growth: 0.5, hit: 5, def: 0, end: 10, procs: new[] { Dent });
                About(c, 248, "A careful blow: your defense is raised until your next swing.");
                About(c, 263, "A ringing blow that dents its armour: your blows bite a little deeper for 15 seconds.");
            }
            string heal = " Verdant Strike: your group around you is healed (more the closer they stand).";
            string cresc = " A Crescendo stack (your next song pulse spends them).";
            About(W, 247, "A wide slash: also hits up to two more enemies in front of you (70% of the blow)." + heal);
            About(D, 247, "A wide slash: also hits up to two more enemies in front of you (70% of the blow)." + cresc);
            About(W, 262, "A crushing sweep: also hits up to two more enemies in front of you (70% of the blow), and dazes all it hits." + heal);
            About(D, 262, "A crushing sweep: also hits up to two more enemies in front of you (70% of the blow), and dazes all it hits." + cresc);
            // positionals: the Warden pins, the Bard dazes and lulls
            n += Procs(W, 249, new[] { HamSnare }); About(W, 249, "From the side: snares it for 8 seconds." + heal);
            n += Procs(W, 264, new[] { HamSnare }); About(W, 264, "From the side: snares it for 8 seconds." + heal);
            n += Procs(W, 256, new[] { Root6 }); About(W, 256, "From behind: roots it for 6 seconds (damage frees it). Stop one running at your healer." + heal);
            n += Procs(W, 269, new[] { Root6 }); About(W, 269, "From behind: roots it for 6 seconds (damage frees it). Stop one running at your healer." + heal);
            n += Procs(D, 249, new[] { Dazed }); About(D, 249, "From the side: dazes it - its attacks slow." + cresc);
            n += Procs(D, 264, new[] { Dazed }); About(D, 264, "From the side: dazes it - its attacks slow." + cresc);
            n += Procs(D, 256, new[] { HamSnare, Dazed }); About(D, 256, "From behind: snares and dazes it." + cresc);
            n += Procs(D, 269, new[] { HamSnare, Dazed }); About(D, 269, "From behind: snares and dazes it." + cresc);
            n += AddProcs(D, 246, new[] { Dazed }); About(D, 246, "After you parry: dazes it - its attacks slow." + cresc);
            n += AddProcs(D, 272, new[] { Dazed }); About(D, 272, "After you parry: dazes it, and a stun." + cresc);
            foreach (int id in new[] { 245, 246, 250, 251, 252, 253, 254, 255, 257, 258, 259, 260, 261, 265, 266, 267, 268, 270, 271, 272, 273, 274 })
                if (Ref(W, id) is Style ws && Describe(ws) == null)
                    About(W, id, "Verdant Strike: when it lands your group around you is healed (more the closer they stand).");
            foreach (int id in new[] { 245, 250, 251, 252, 253, 254, 255, 257, 258, 259, 260, 261, 265, 266, 267, 268, 270, 271, 273, 274 })
                if (Ref(D, id) is Style bs && Describe(bs) == null)
                    About(D, id, "Crescendo: when it lands you gain a stack (up to 5); your next song pulse spends them on your group's health, endurance and power.");
            return n;
        }

        // ------------------------------------------------------------------ the Nightshade, the Ranger, the Valewalker (agreed 21 Nov)
        //   Nightshade: the positionals bleed and leave it Exposed (a stealth opener on it always crits - HibernianHybrids);
        //   the taunts sweep, the detaunts stay as real threat drops; Celtic Dual's Fade. Ranger: the positionals snare and
        //   root to make room for the bow; Disengage. Valewalker: Reaping Arc, Bitter Harvest, Nature's Shield held 10 s.

        static int WildLines()
        {
            Hidden(Db(Exposed, "Exposed", "ArmorAbsorptionDebuff", value: 8, duration: 15, effect: 2140, icon: 2140, msg1: "Your guard is open!"));
            Hidden(Db(DisengageRush, "Disengage", "SpeedEnhancement", value: 150, duration: 4, target: "Self", effect: 5461, icon: 5461,
                msg1: "You spring away!"));
            const int N = HibernianHybrids.Nightshade, R = HibernianHybrids.Ranger, V = HibernianHybrids.Valewalker;
            int[] none = new int[0];
            int n = 0;
            string exposed = " It is left Exposed for 15 seconds: a stealth opener on it always crits.";
            // ---- the Nightshade: Blades and Piercing
            n += Reshape(N, 247, "Arcing Blade", 0, 0, 0, growth: 0.5, hit: 5, def: 0, end: 15, procs: none);
            CleaveAt(N, 247, CleaveArc, CleaveExtra, CleaveFactor);
            About(N, 247, "A wide slash: also hits up to two more enemies in front of you (70% of the blow).");
            n += Procs(N, 248, none); About(N, 248, "A slipping cut: your foe's anger at you falls to a quarter.");
            n += AddProcs(N, 249, new[] { SmallBleed, Exposed }); About(N, 249, "From the side: snares and cuts it." + exposed);
            n += Procs(N, 256, new[] { TailBleed, Exposed }); About(N, 256, "From behind: a bleeding wound." + exposed);
            n += AddProcs(N, 276, new[] { Exposed }); About(N, 276, "From behind: a bleeding sting." + exposed);
            n += Reshape(N, 277, "Wasp Swarm", 0, 0, 0, growth: 0.5, hit: 10, def: 0, end: 15, procs: new[] { SmallBleed });
            CleaveAt(N, 277, CleaveArc, CleaveExtra, CleaveFactor);
            About(N, 277, "A flurry of jabs: also hits up to two more enemies in front of you (70% of the blow), and each of them bleeds.");
            n += Procs(N, 279, none); About(N, 279, "A quick sting and a step away: your foe's anger at you falls to a quarter.");
            n += AddProcs(N, 283, new[] { SmallBleed, Exposed }); About(N, 283, "From the side: snares and cuts it." + exposed);
            // ---- the Nightshade: Celtic Dual
            n += Reshape(N, 322, "Shadow Flurry", 0, 0, 0, growth: 0.5, hit: 5, def: 0, end: 15, procs: none);
            CleaveAt(N, 322, 90, 1, CleaveFactor);
            About(N, 322, "Both blades in a narrow flurry: also hits one more enemy just in front of you (70% of the blow).");
            n += Reshape(N, 326, "Fade", 0, 0, 0, growth: 0.3, hit: 10, def: 10, end: 10, procs: none);
            Self(N, 326, EvadeSelf);
            About(N, 326, "A feint and a fade: your foe's anger at you falls to a quarter, and your feet grow light (evade up for 6 seconds).");
            // ---- the Nightshade: Critical Strike
            About(N, 342, "Snares it, and breaks the spell it is casting.");
            // ---- the Ranger: Blades and Piercing (make room for the bow)
            n += Reshape(R, 247, "Arcing Blade", 0, 0, 0, growth: 0.5, hit: 5, def: 0, end: 15, procs: none);
            CleaveAt(R, 247, CleaveArc, CleaveExtra, CleaveFactor);
            About(R, 247, "A wide slash: also hits up to two more enemies in front of you (70% of the blow).");
            n += Reshape(R, 248, "Guarded Strike", 0, 0, 0, growth: 0.45, hit: 0, def: 15, end: 10, procs: none);
            About(R, 248, "A careful blow: your defense is raised until your next swing.");
            n += Procs(R, 256, new[] { Root6 }); About(R, 256, "From behind: roots it for 6 seconds (damage frees it) - step back and draw.");
            n += Procs(R, 276, new[] { Root3 }); About(R, 276, "From behind: roots it for 3 seconds (damage frees it).");
            n += Reshape(R, 277, "Wasp Swarm", 0, 0, 0, growth: 0.5, hit: 10, def: 0, end: 15, procs: none);
            CleaveAt(R, 277, CleaveArc, CleaveExtra, CleaveFactor);
            About(R, 277, "A flurry of jabs: also hits up to two more enemies in front of you (70% of the blow).");
            n += Reshape(R, 279, "Scorpion's Tail", 2, 1, 0, growth: 0.6, hit: 10, def: 0, end: 10, procs: new[] { HamSnare });
            About(R, 279, "From the side: a thrust that snares it for 8 seconds.");
            // ---- the Ranger: Celtic Dual
            n += Reshape(R, 322, "Sweeping Gale", 0, 0, 0, growth: 0.5, hit: 5, def: 0, end: 15, procs: none);
            CleaveAt(R, 322, CleaveArc, CleaveExtra, CleaveFactor);
            About(R, 322, "Both blades in a wide sweep: also hits up to two more enemies in front of you (70% of the blow).");
            n += Reshape(R, 326, "Disengage", 0, 0, 0, growth: 0.3, hit: 10, def: 0, end: 10, procs: new[] { Stagger });
            Self(R, 326, DisengageRush);
            About(R, 326, "A kick and a leap away: staggers it for 2 seconds, you run 50% faster for 4 seconds, and its anger at you halves.");
            n += Procs(R, 323, new[] { Root6 }); About(R, 323, "From behind: roots it for 6 seconds (damage frees it) - step back and draw.");
            n += AddProcs(R, 329, none); Self(R, 329, EvadeSelf); About(R, 329, "After you evade: snares it, and your feet grow light (evade up).");
            // ---- the Valewalker: Scythe
            // Reaper, the anytime opener at 2, was a detaunt (growth 0.055, 15 endurance) - owner 2026-11-23: "Reaper's Scythe
            // anytime style does less damage than auto". Taunts and detaunts left the styles (agreed 2026-11-19): a plain
            // anytime blow now, a little over auto at any spec, cheaper.
            n += Reshape(V, 385, "Reaper", 0, 0, 0, growth: 0.55, hit: 5, def: 0, end: 8, procs: none);
            About(V, 385, "A clean reaping stroke: more than a plain swing, for a little endurance.");
            n += Reshape(V, 387, "Reaping Arc", 0, 0, 0, growth: 0.55, hit: 5, def: 0, end: 15, procs: none);
            CleaveAt(V, 387, 180, CleaveExtra, CleaveFactor, 50);
            About(V, 387, "A great reaping sweep: also hits up to two more enemies in a wide arc in front of you (70% of the blow).");
            n += Reshape(V, 396, "Bitter Harvest", 0, 0, 0, growth: 0.7, hit: 5, def: 0, end: 12, procs: none);
            About(V, 396, "A heavy reaping blow: 30% of its damage comes back to you as health.");
            About(V, 394, "Nature's Shield: for 10 seconds, arrows and bolts from in front of you are turned aside.");
            return n;
        }

        /// <summary>A sweeping style (it hits more than its target): the held style button's (ActionCombat "aoe").</summary>
        public static bool IsCleave(Style st) => st != null && Cleaves.ContainsKey((st.ClassID, st.ID));

        static void About(int cls, int id, string text) => _about[(cls, id)] = text;
        static void Self(int cls, int id, params int[] spells) => SelfProcs[(cls, id)] = spells;
        static void Strike(int cls, int id, double share = OffhandShare) => OffhandStrikes[(cls, id)] = share;
        static void CleaveAt(int cls, int id, int arc, int extra, double factor, int reach = 0) => Cleaves[(cls, id)] = (arc, extra, factor, reach);

        // ------------------------------------------------------------------ the Veilblade (agreed 24 Dec 2026)
        //   Piercing: the side and back styles and the chains leave an echo when they land (Echoes.OnBlow); less damage than
        //   the Blademaster's or the Nightshade's, the echoes make up for it.

        static int VeilLine()
        {
            const int B = (int) eCharacterClass.Veilblade;
            const double Own = 0.75;                    // (Ryan, 26 Dec 2026: its damage is to come from the echoes)
            const string echo = " Leaves an echo.";
            int[] none = new int[0];
            int n = 0;
            n += Reshape(B, 275, "Quicksilver", 0, 0, 0, growth: 0.45 * Own, hit: 5, def: 0, end: 8, procs: none);
            About(B, 275, "A quick clean thrust.");
            n += Reshape(B, 276, "Whisper at the Back", 2, 0, 0, growth: 0.6 * Own, hit: 10, def: 0, end: 8, procs: new[] { SmallBleed });
            About(B, 276, "From behind: a bleeding sting." + echo);
            n += Reshape(B, 277, "Mist Flurry", 0, 0, 0, growth: 0.45 * Own, hit: 10, def: 0, end: 15, procs: none);
            CleaveAt(B, 277, CleaveArc, CleaveExtra, CleaveFactor);
            About(B, 277, "A flurry of thrusts: also hits up to two more enemies in front of you (70% of the blow).");
            n += Reshape(B, 278, "Second Shadow", 0, 276, 7, growth: 0.8 * Own, hit: 10, def: 0, end: 10, procs: none);
            About(B, 278, "Follows Whisper at the Back: a second blade out of nowhere." + echo);
            n += Reshape(B, 279, "Glancing Veil", 2, 1, 0, growth: 0.55 * Own, hit: 10, def: 10, end: 10, procs: new[] { HamSnare });
            About(B, 279, "From the side: a thrust that snares it for 8 seconds." + echo);
            n += Reshape(B, 280, "Silver Needle", 0, 0, 0, growth: 0.55 * Own, hit: 5, def: 0, end: 12, procs: none);
            About(B, 280, "A deep thrust.");
            n += Reshape(B, 281, "Where I Was", 1, 0, 4, growth: 0.8 * Own, hit: 15, def: 5, end: 5, procs: none);
            About(B, 281, "After you evade: it struck where you were; you strike where it is.");
            n += Reshape(B, 282, "Needle's Twin", 0, 280, 7, growth: 0.65 * Own, hit: 10, def: 0, end: 10, procs: none);
            About(B, 282, "Follows Silver Needle: the same thrust from two hands." + echo);
            n += Reshape(B, 283, "Shroud Cut", 2, 1, 0, growth: 0.65 * Own, hit: 10, def: 0, end: 10, procs: new[] { Stagger });
            About(B, 283, "From the side: staggers it for 2 seconds." + echo);
            n += Reshape(B, 284, "Empty Air", 1, 0, 4, growth: 0.85 * Own, hit: 15, def: 10, end: 5, procs: new[] { Dazed });
            About(B, 284, "After you evade: it is left dazed, striking at nothing.");
            n += Reshape(B, 285, "Laughter in the Mist", 0, 281, 7, growth: 0.88 * Own, hit: 10, def: 10, end: 10, procs: none);
            About(B, 285, "Follows Where I Was." + echo);
            n += Reshape(B, 286, "Three of Me", 0, 282, 7, growth: 0.8 * Own, hit: 20, def: 10, end: 8, procs: none);
            About(B, 286, "Follows Needle's Twin." + echo);
            n += Reshape(B, 287, "Torn Shroud", 0, 283, 7, growth: 0.88 * Own, hit: 15, def: 5, end: 8, procs: new[] { TailBleed });
            About(B, 287, "Follows Shroud Cut: a bleeding wound." + echo);
            n += Reshape(B, 288, "The Wrong One", 0, 284, 7, growth: 0.85 * Own, hit: 10, def: 0, end: 10, procs: none);
            About(B, 288, "Follows Empty Air." + echo);
            n += Reshape(B, 289, "All of Us", 0, 288, 7, growth: 0.95 * Own, hit: 15, def: 5, end: 12, procs: none);
            About(B, 289, "Follows The Wrong One: every echo you have strikes with it at twice its strength." + echo);
            return n;
        }

        // ------------------------------------------------------------------ the Geisbound (24 Dec 2026)
        //   Celtic Spear, made for the vows: front and side openings for the Open Face, one sweep that a Single Foe forbids, one
        //   from behind that the Open Face forbids, answers to a parry that the Bared Hand forbids.

        static int GeisLine()
        {
            const int G = (int) eCharacterClass.Geisbound;
            int[] none = new int[0];
            int n = 0;
            void St(int id, string name, int open, int value, int result, double growth, int hit, int def, int end, int[] procs, string about)
            {
                n += Reshape(G, id, name, open, value, result, growth: growth, hit: hit, def: def, end: end, procs: procs);
                About(G, id, about);
            }
            St(305, "Oath-Iron", 0, 0, 0, 0.43, 5, 0, 8, none, "A plain hard thrust.");
            St(306, "Ulster's Answer", 1, 0, 5, 0.73, 15, 0, 5, none, "After you parry: straight down the line it left open.");
            St(307, "Craven's Wound", 2, 0, 0, 0.65, 10, 0, 10, new[] { SmallBleed }, "From behind: a deep bleeding wound. The Geis of the Open Face forbids it.");
            St(308, "Laeg's Turn", 2, 1, 0, 0.52, 10, 0, 10, new[] { HamSnare }, "From the side: snares it for 8 seconds.");
            St(309, "Ford-Sweep", 0, 0, 0, 0.43, 5, 0, 15, none, "A long sweep: also hits up to two more enemies in a wide arc in front of you (80% of the blow). The Geis of the Single Foe forbids it when there are others.");
            CleaveAt(G, 309, 150, CleaveExtra, 0.8, 75);
            St(310, "Ulster's Reply", 0, 306, 7, 0.77, 10, 5, 10, none, "Follows Ulster's Answer.");
            St(311, "Salmon Leap", 2, 2, 0, 0.60, 10, 5, 12, new[] { Stagger }, "From the front: leaping over its guard, you stagger it for 2 seconds.");
            St(312, "Coward's End", 0, 307, 7, 0.77, 10, 0, 10, new[] { HeavySnare }, "Follows Craven's Wound: pins its leg, a heavy snare that holds through damage.");
            St(313, "The Ninth Wave", 1, 0, 5, 0.77, 15, 5, 5, new[] { Dazed }, "After you parry: it is left dazed.");
            St(314, "Laeg's Rein", 0, 308, 7, 0.73, 10, 0, 10, none, "Follows Laeg's Turn.");
            St(315, "Emer's Grief", 0, 313, 7, 0.82, 10, 5, 10, new[] { TailBleed }, "Follows the Ninth Wave: a bleeding wound.");
            St(316, "Scathach's Lesson", 0, 0, 0, 0.53, 5, 0, 12, none, "A heavy thrust from the hip.");
            St(317, "Aoife's Lesson", 0, 316, 7, 0.65, 10, 0, 10, none, "Follows Scathach's Lesson.");
            St(318, "Ferdia's Wound", 0, 311, 7, 0.82, 15, 0, 10, new[] { TailBleed }, "Follows the Salmon Leap: a bleeding wound.");
            St(319, "Death at the Pillar", 0, 318, 7, 0.90, 15, 10, 12, new[] { Stun3 }, "Follows Ferdia's Wound: on your feet to the last - stuns for 3 seconds.");
            return n;
        }

        // ------------------------------------------------------------------ the Caliburn (24 Dec 2026)
        //   Two Handed, light in steel and made to carry a brand: from the side the magic goes out in a cone, from a chain or
        //   an answer to a parry all about you (Brands.Reached). A blade without a brand is only these numbers.

        static int CaliburnLine()
        {
            const int C = (int) eCharacterClass.Caliburn;
            const string cone = " A branded blade gives its magic to all in a cone before you.", ring = " A branded blade gives its magic to all about you.";
            int[] none = new int[0];
            int n = 0;
            void St(int id, string name, int open, int value, int result, double growth, int hit, int def, int end, int[] procs, string about)
            {
                n += Reshape(C, id, name, open, value, result, growth: growth, hit: hit, def: def, end: end, procs: procs);
                About(C, id, about);
            }
            St(101, "Drawn from the Stone", 0, 0, 0, 0.42, 5, 0, 8, none, "A plain rising cut.");
            St(102, "Merlin's Jest", 2, 1, 0, 0.50, 10, 0, 9, none, "From the side." + cone);
            St(103, "Broad Arc", 0, 0, 0, 0.42, 5, 0, 14, none, "A wide cut: also hits up to two more enemies in front of you (70% of the blow).");
            CleaveAt(C, 103, CleaveArc, CleaveExtra, CleaveFactor);
            St(104, "The Lady's Answer", 1, 0, 5, 0.59, 15, 5, 5, none, "After you parry." + ring);
            St(105, "Merlin's Laughter", 0, 102, 7, 0.59, 10, 0, 10, none, "Follows Merlin's Jest." + ring);
            St(106, "Weight of the Crown", 0, 0, 0, 0.52, 5, 0, 11, none, "A heavy downward cut.");
            St(107, "Bedivere's Cast", 2, 1, 0, 0.54, 10, 0, 10, new[] { HamSnare }, "From the side: snares it for 8 seconds." + cone);
            St(108, "Moonlit Water", 1, 0, 5, 0.64, 15, 10, 5, new[] { Dazed }, "After you parry: it is left dazed." + ring);
            St(109, "Weight of the Realm", 0, 106, 7, 0.61, 10, 0, 10, none, "Follows Weight of the Crown." + ring);
            St(110, "The Lake Closes", 0, 108, 7, 0.68, 10, 5, 10, none, "Follows Moonlit Water." + ring);
            St(111, "Broken Crown", 0, 109, 7, 0.71, 10, 0, 10, new[] { Stagger }, "Follows Weight of the Realm: staggers it for 2 seconds." + ring);
            St(112, "Nimue's Snare", 0, 104, 7, 0.65, 10, 5, 10, new[] { HeavySnare }, "Follows the Lady's Answer: a heavy snare that holds through damage." + ring);
            St(113, "Camlann", 2, 0, 0, 0.66, 10, 0, 10, new[] { SmallBleed }, "From behind: a bleeding wound.");
            St(114, "Thrown to the Lake", 0, 107, 7, 0.71, 10, 0, 10, none, "Follows Bedivere's Cast." + ring);
            St(115, "The Sword Returned", 0, 113, 7, 0.80, 15, 5, 12, new[] { Stun3 }, "Follows Camlann: stuns for 3 seconds." + ring);
            return n;
        }

        // ------------------------------------------------------------------ the Banneret (25 Dec 2026)
        //   Slash, an average hand with it: his chains and his answers to a parry bring the court sooner (Banneret.OnBlow).

        static int BanneretLine()
        {
            const int B = (int) eCharacterClass.King;
            const string sooner = " Brings every call 2 seconds nearer.";
            int[] none = new int[0];
            int n = 0;
            void St(int id, string name, int open, int value, int result, double growth, int hit, int def, int end, int[] procs, string about)
            {
                n += Reshape(B, id, name, open, value, result, growth: growth, hit: hit, def: def, end: end, procs: procs);
                About(B, id, about);
            }
            St(56, "Levy's Cut", 0, 0, 0, 0.32, 5, 0, 7, none, "A plain cut.");
            St(63, "Hold the Line", 1, 0, 5, 0.46, 15, 10, 5, none, "After you parry." + sooner);
            St(64, "Flanking Cut", 2, 1, 0, 0.40, 10, 0, 8, new[] { HamSnare }, "From the side: snares it for 8 seconds.");
            St(68, "Rear Guard's Bane", 2, 0, 0, 0.45, 10, 0, 9, new[] { SmallBleed }, "From behind: a bleeding wound.");
            St(62, "Close Ranks", 0, 64, 7, 0.48, 10, 0, 9, none, "Follows Flanking Cut." + sooner);
            St(61, "Captain's Answer", 1, 0, 5, 0.51, 15, 10, 5, new[] { Dazed }, "After you parry: it is left dazed." + sooner);
            St(65, "Break the Rout", 0, 68, 7, 0.51, 10, 0, 9, none, "Follows Rear Guard's Bane." + sooner);
            St(57, "Pennon's Feint", 0, 0, 0, 0.37, 5, 5, 9, none, "A cut from behind a feint: a little harder to hit you back.");
            St(66, "Order of Battle", 0, 0, 0, 0.34, 5, 0, 13, none, "A wide cut: also hits up to two more enemies in front of you (70% of the blow).");
            CleaveAt(B, 66, CleaveArc, CleaveExtra, CleaveFactor);
            St(60, "Second Rank", 0, 63, 7, 0.53, 10, 5, 8, new[] { HeavySnare }, "Follows Hold the Line: a heavy snare that holds through damage." + sooner);
            St(67, "Press the Advantage", 0, 57, 7, 0.50, 10, 0, 9, none, "Follows Pennon's Feint." + sooner);
            St(58, "Turn Their Flank", 2, 1, 0, 0.50, 10, 0, 10, none, "From the side.");
            St(69, "Dead Man's Ground", 0, 61, 7, 0.58, 10, 5, 9, new[] { Stagger }, "Follows Captain's Answer: staggers it for 2 seconds." + sooner);
            St(59, "Cut the Standard", 2, 0, 0, 0.54, 10, 0, 10, new[] { SmallBleed }, "From behind: a bleeding wound.");
            St(70, "The Day Is Ours", 0, 58, 7, 0.64, 15, 5, 12, new[] { Stun3 }, "Follows Turn Their Flank: stuns for 3 seconds." + sooner);
            return n;
        }

        // ------------------------------------------------------------------ the Hammer-Heir (25 Dec 2026)
        //   Hammer, two-handed or one. Any of them lands with a fist too while the hammer lies elsewhere, and heats it twice.

        static int HammerHeirLine()
        {
            const int H = (int) eCharacterClass.HammerHeir;
            const string hot = " Thrown, your hammer is heated twice by it.";
            int[] none = new int[0];
            int n = 0;
            void St(int id, string name, int open, int value, int result, double growth, int hit, int def, int end, int[] procs, string about)
            {
                n += Reshape(H, id, name, open, value, result, growth: growth, hit: hit, def: def, end: end, procs: procs);
                About(H, id, about);
            }
            St(161, "Work the Bellows", 0, 0, 0, 0.42, 5, 0, 8, none, "A plain swing." + hot);
            St(162, "Quench", 1, 0, 5, 0.60, 15, 5, 5, none, "After you parry." + hot);
            St(163, "Wide Stroke", 0, 0, 0, 0.42, 5, 0, 14, none, "A wide swing: also hits up to two more enemies in front of you (70% of the blow)." + hot);
            CleaveAt(H, 163, CleaveArc, CleaveExtra, CleaveFactor);
            St(164, "Tempered", 0, 162, 7, 0.62, 10, 0, 9, none, "Follows Quench." + hot);
            St(165, "Brokk's Patience", 0, 0, 0, 0.50, 5, 0, 10, none, "A slow, heavy swing." + hot);
            St(166, "Off the Horn", 2, 1, 0, 0.54, 10, 0, 9, new[] { HamSnare }, "From the side: snares it for 8 seconds." + hot);
            St(167, "The Fly's Bite", 0, 0, 0, 0.48, 10, 5, 9, none, "A quick jab with the short handle." + hot);
            St(168, "Drawn Out", 0, 166, 7, 0.64, 10, 0, 10, none, "Follows Off the Horn." + hot);
            St(169, "Loki's Wager", 1, 0, 5, 0.66, 15, 10, 5, new[] { Dazed }, "After you parry: it is left dazed." + hot);
            St(170, "Eitri's Craft", 0, 165, 7, 0.66, 10, 0, 10, none, "Follows Brokk's Patience." + hot);
            St(171, "Split the Anvil", 2, 0, 0, 0.66, 10, 0, 10, new[] { SmallBleed }, "From behind: a bleeding wound." + hot);
            St(172, "Lips Sewn Shut", 0, 169, 7, 0.70, 10, 5, 10, new[] { HeavySnare }, "Follows Loki's Wager: a heavy snare that holds through damage." + hot);
            St(173, "Giant's Skull", 0, 167, 7, 0.68, 10, 0, 10, new[] { Stagger }, "Follows the Fly's Bite: staggers it for 2 seconds." + hot);
            St(174, "Hrungnir's Whetstone", 0, 171, 7, 0.76, 10, 0, 11, none, "Follows Split the Anvil." + hot);
            St(175, "Bane of the World Serpent", 0, 173, 7, 0.86, 15, 5, 12, new[] { Stun3 }, "Follows Giant's Skull: stuns for 3 seconds." + hot);
            return n;
        }

        // ------------------------------------------------------------------ shields (agreed 20 Nov)
        // Owner 2026-11-20: "Shield styles ... more defensive, with stuns only being on the side and back positionals, and the
        // rest being enhancement to block timings, auto blocks, AF buffs for the individual or group (reactionary) that last
        // like a minute ... Less damage overall, more utility" - and Slam "a root rather than an interrupt". Every class
        // that carries a shield gets the same line (the styles are shared). Guard and Engage leave Shields; the extra
        // attackers a timed block covers show as the Shield Mastery ability (ShieldBoost.Register).

        const int Numb = 221, StunSt = 222, Disable = 223, Incapacitate = 224, Paralyze = 225, Bash = 226, Mangle = 227,
            Slam = 228, Brutalize = 229;

        static int ShieldLine()
        {
            Hidden(Db(Bulwark, "Bulwark", "ArmorAbsorptionBuff", value: 10, duration: 60, target: "Self", effect: 4301, icon: 4301,
                msg1: "You brace behind your shield."));
            Hidden(Db(BulwarkGroup, "Shield Line", "ArmorAbsorptionBuff", value: 8, duration: 60, radius: 1500, target: "Group",
                effect: 4301, icon: 4301, msg1: "Your shield steadies your companions."));
            Hidden(Db(ShieldWallGroup, "Shield Wall", "ArmorAbsorptionBuff", value: 10, duration: 30, radius: 1500, target: "Group",
                effect: 4301, icon: 4301, msg1: "A wall of shields!"));
            int n = 0;
            for (int cls = 1; cls <= 70; cls++)
            {
                if (Ref(cls, Numb) == null)
                    continue;
                n += Reshape(cls, Numb, "Numb", 0, 0, 0, growth: 0.05, hit: 5, def: 10, end: 10, procs: new int[0]);
                n += Reshape(cls, StunSt, "Stun", 1, 0, 4, growth: 0.4, hit: 10, def: 10, end: 15, procs: new int[0]);
                n += Reshape(cls, Disable, "Disable", 2, 1, 0, growth: 0.45, hit: 10, def: 0, end: 15, procs: new[] { Stun3 });
                n += Reshape(cls, Incapacitate, "Incapacitate", 1, 0, 4, growth: 0.4, hit: 10, def: 15, end: 15, procs: new int[0]);
                n += Reshape(cls, Paralyze, "Paralyze", 2, 0, 0, growth: 0.45, hit: 10, def: 0, end: 15, procs: new[] { Stun4 });
                n += Reshape(cls, Bash, "Bash", 1, 0, 4, growth: 0.4, hit: 10, def: 10, end: 15, procs: new int[0]);
                n += Reshape(cls, Mangle, "Mangle", 2, 1, 0, growth: 0.5, hit: 10, def: 0, end: 15, procs: new[] { Stun5 });
                n += Reshape(cls, Slam, "Slam", 0, 0, 0, growth: 0.45, hit: 10, def: 0, end: 20, procs: new[] { Root6 });
                n += Reshape(cls, Brutalize, "Brutalize", 1, 0, 4, growth: 0.5, hit: 10, def: 20, end: 15, procs: new int[0]);
                Self(cls, StunSt, Bulwark);
                Self(cls, Bash, BulwarkGroup);
                Self(cls, Brutalize, ShieldWallGroup);
                About(cls, Numb, $"A light shield blow: for {ShieldBoost.WideBlockMs / 1000} seconds your block timing is {ShieldBoost.WideBlockBonusMs} ms more forgiving.");
                About(cls, StunSt, "After you block: Bulwark - your armor absorbs 10% more damage for 60 seconds.");
                About(cls, Disable, "From the side: stuns for 3 seconds.");
                About(cls, Incapacitate, $"After you block: the next {ShieldBoost.AutoBlockCharges} blows from in front of you within {ShieldBoost.AutoBlockMs / 1000} seconds are blocked for you.");
                About(cls, Paralyze, "From behind: stuns for 4 seconds.");
                About(cls, Bash, "After you block: Shield Line - your group's armor absorbs 8% more damage for 60 seconds.");
                About(cls, Mangle, "From the side: stuns for 5 seconds.");
                About(cls, Slam, "Slams your foe in place: roots it for 6 seconds (damage frees it).");
                About(cls, Brutalize, $"After you block: Shield Wall - every blow from in front of you is blocked for {ShieldBoost.ShieldWallMs / 1000} seconds, and your group's armor absorbs 10% more damage for 30 seconds.");
            }
            int gone = SkillBase.RemoveSpecAbility(Specs.Shields, Abilities.Guard) + SkillBase.RemoveSpecAbility(Specs.Shields, Abilities.Engage);
            Console.WriteLine($"[StyleRework] shields: Guard / Engage rows taken from Shields: {gone}");
            ShieldBoost.Register();
            return n;
        }

        // ------------------------------------------------------------------ the reshaping

        static Style Ref(int cls, int id) => SkillBase.GetStyleRef(id, cls);

        static int Reshape(int cls, int id, string name, int open, int value, int result, double growth, int hit, int def, int end, int[] procs)
        {
            Style st = Ref(cls, id);
            if (st == null)
                return 0;
            DbStyle d = st.Db;
            d.Name = name;
            st.Name = name;
            d.OpeningRequirementType = open;
            d.OpeningRequirementValue = value;
            d.AttackResultRequirement = result;
            d.GrowthRate = growth;
            d.BonusToHit = hit;
            d.BonusToDefense = def;
            d.EnduranceCost = end;
            SetProcs(st, cls, procs);
            return 1;
        }

        static int Procs(int cls, int id, int[] procs)
        {
            Style st = Ref(cls, id);
            if (st == null)
                return 0;
            SetProcs(st, cls, procs);
            return 1;
        }

        static int AddProcs(int cls, int id, int[] procs)
        {
            Style st = Ref(cls, id);
            if (st == null)
                return 0;
            // (the database's own procs go class-specific too - a class proc hides the all-class ones from players)
            var keep = st.Procs.Select(x => x.Spell).ToList();
            st.Procs.Clear();
            foreach (Spell k in keep)
                st.Procs.Add(new StyleProcInfo(k, cls, 100));
            foreach (int p in procs)
                if (SkillBase.GetSpellByID(p) is Spell s)
                    st.Procs.Add(new StyleProcInfo(s, cls, 100));
            return 1;
        }

        static int Grow(int cls, int id, double more, int hit = 0)
        {
            Style st = Ref(cls, id);
            if (st == null)
                return 0;
            st.Db.GrowthRate += more;
            st.Db.BonusToHit += hit;
            return 1;
        }

        /// <summary>The style's procs become these, for its class (the database's own ones go).</summary>
        static void SetProcs(Style st, int cls, int[] procs)
        {
            st.Procs.Clear();
            foreach (int p in procs)
                if (SkillBase.GetSpellByID(p) is Spell s)
                    st.Procs.Add(new StyleProcInfo(s, cls, 100));
        }

        static void Hidden(DbSpell d)
        {
            if (SkillBase.GetSpellByID(d.SpellID) is Spell taken)
            {
                Console.WriteLine($"[StyleRework] spell id {d.SpellID} is already {taken.Name} - {d.Name} not added");
                return;
            }
            SkillBase.AddScriptedSpell(HiddenLine, new Spell(d, 1));
        }

        static DbSpell Db(int id, string name, string type, double value = 0, double damage = 0, int damageType = 0, int duration = 0,
            int frequency = 0, int range = 0, int radius = 0, string target = "Enemy", int effect = 0, int icon = 0, string msg1 = "") =>
            new DbSpell
            {
                SpellID = id, Name = name, Type = type, Target = target, Value = value, Damage = damage, DamageType = damageType,
                Duration = duration, Frequency = frequency, Range = range, Radius = radius, ClientEffect = effect,
                Icon = icon != 0 ? icon : effect, Message1 = msg1, Description = name,
            };

        // ------------------------------------------------------------------ the tooltip's line

        static readonly Dictionary<(int, int), string> _about = new()
        {
            [(Hero, Rage)] = "Turn your parry into a counter: you get some endurance back.",
            [(Champion, Rage)] = "Turn your parry into a counter: you drain your foe's endurance into your own.",
            [(Hero, Sweep)] = "A wide sweep: also hits up to two more enemies in front of you, hard (90% of the blow).",
            [(Champion, Sweep)] = "A wide sweep: also hits up to two more enemies in front of you (70% of the blow) and saps their dexterity and quickness.",
            [(Hero, Hamstring)] = "From behind: cut its hamstring - it is rooted for a moment (any damage frees it). Stop one running at your healer.",
            [(Champion, Hamstring)] = "From behind: Valor's Languor - a heavy snare that holds through damage. Stop one running at your healer.",
            [(Hero, Force)] = "From the side: a deep bleed.",
            [(Champion, Force)] = "From the side: Debility pulses from your foe, sapping the strength and constitution of all around it.",
            [(Hero, Vigor)] = "After Celtic Rage: stuns for 3 seconds.",
            [(Champion, Vigor)] = "After Celtic Rage: a Blast of Courage strikes your foe.",
            [(Hero, Obliteration)] = "After Hibernian Force: a crushing blow that also slows its attacks.",
            [(Champion, Obliteration)] = "After Hibernian Force: lethargy spreads from your foe - everything around it attacks slower.",
            [(Hero, Frontal)] = "A crushing sweep: also hits up to two more enemies in front of you, hard (90% of the blow), and staggers all it hits, breaking the blows they are winding up.",
            [(Champion, Frontal)] = "A sweep: also hits up to two more enemies in front of you (70% of the blow), and a wave of Demoralization - everything in front of you attacks slower.",
            [(Hero, Gigantic)] = "After Hibernian Vigor: a huge blow, surer to land.",
            [(Champion, Gigantic)] = "After Hibernian Vigor: a huge blow and a Blast of Bravery.",
            [(Hero, Recovery)] = "After it parries you: stuns for 6 seconds.",
            [(Champion, Recovery)] = "After it parries you: Submission - its dexterity and quickness fall, so it parries less.",
            [(Hero, Demolish)] = "After Obliteration: sunders its armour - your blows bite deeper.",
            [(Champion, Demolish)] = "After Obliteration: Atony pulses from your foe, sapping the strength and constitution of all around it.",
            [(Hero, Shatter)] = "After it blocks you: a bleed, and its guard is broken - it blocks half as often for a while.",
            [(Champion, Shatter)] = "After it blocks you: Valor drains the endurance of everything around your foe.",
            [(Hero, Devastate)] = "After Ultimate Recovery: stuns for 4 seconds.",
            [(Champion, Devastate)] = "After Ultimate Recovery: Ultimate Demoralization - everything around your foe attacks much slower.",
            [(Hero, Annihilation)] = "From behind: a massive blow, a long stun and a grievous bleed.",
            [(Champion, Annihilation)] = "From behind: Blast of the Champion bursts around your foe, and Crawl all but stops it.",
        };

        /// <summary>The tooltip's first line for a style of a reshaped line, or null.</summary>
        public static string Describe(Style st) =>
            st != null && _about.TryGetValue((st.ClassID, st.ID), out string s) ? s : null;

        // ------------------------------------------------------------------ when a style lands (WeaponAction)

        static readonly ConditionalWeakTable<GameLiving, StrongBox<long>> _guardBroken = new();

        /// <summary>A styled blow landed: the cleave's extra targets, and the class versions' extras.</summary>
        public static void AfterStyle(GameLiving owner, AttackData ad)
        {
            Style st = ad?.Style;
            if (st == null || owner == null || ad.Target == null)
                return;
            try
            {
                if (Cleaves.TryGetValue((st.ClassID, st.ID), out var cl))
                    Cleave(owner, ad, st, cl);
                if (SelfProcs.TryGetValue((st.ClassID, st.ID), out int[] self))
                    foreach (int id in self)
                        if (SkillBase.GetSpellByID(id) is Spell sp)
                            ScriptMgr.CreateSpellHandler(owner, sp, SkillBase.GetSpellLine(GlobalSpellsLines.Combat_Styles_Effect))?.StartSpell(owner);
                if (OffhandStrikes.TryGetValue((st.ClassID, st.ID), out double share))
                    OffhandStrike(owner, ad, share);
                HibernianKits.AfterStyle(owner, ad);       // (a Warden's Verdant Strike, a Bard's Crescendo)
                HibernianHybrids.AfterStyle(owner, ad);    // (Exposed, Fade, Creeping Rot, Reap...)
                AlbionKits.AfterStyle(owner, ad);          // (Albion's: Sermon, Tempo, Soul Tether, chant surges, Marked...)
                MidgardKits.AfterStyle(owner, ad);         // (Midgard's: the grip, rage, Saga, Marked, Twin Ambush...)
                if (st.Spec == Specs.Shields)
                {
                    if (st.ID == Numb)
                        ShieldBoost.WidenBlock(owner);
                    else if (st.ID == Incapacitate)
                        ShieldBoost.AutoBlock(owner, ShieldBoost.AutoBlockCharges, ShieldBoost.AutoBlockMs);
                    else if (st.ID == Brutalize)
                        ShieldBoost.AutoBlock(owner, 99, ShieldBoost.ShieldWallMs);
                }
                if (st.Spec == LargeWeapons && st.ClassID == Hero)
                {
                    if (st.ID == Rage)                        // the parry flows into the counter: endurance back
                        owner.ChangeEndurance(owner, eEnduranceChangeType.Regenerate, Math.Max(1, owner.MaxEndurance * 8 / 100));
                    else if (st.ID == Shatter)                // its guard broken for a while
                        _guardBroken.AddOrUpdate(ad.Target, new StrongBox<long>(GameLoop.GameLoopTime + 12000));
                }
            }
            catch (Exception e)
            {
                Console.WriteLine($"[StyleRework] after {st.Name}: {e.Message}");
            }
        }

        /// <summary>The Blademaster's second weapon strikes the same foe again for a share of the blow.</summary>
        internal static void OffhandStrike(GameLiving owner, AttackData ad, double share)
        {
            GameLiving t = ad.Target;
            if (t == null || !t.IsAlive)
                return;
            int dmg = Math.Max(1, (int) ((ad.Damage + ad.CriticalDamage) * share));
            var extra = new AttackData
            {
                Attacker = owner, Target = t, Damage = dmg, DamageType = ad.DamageType, AttackType = ad.AttackType,
                AttackResult = eAttackResult.HitUnstyled, Weapon = ad.Weapon, CausesCombat = true,
            };
            t.OnAttackedByEnemy(extra);
            owner.DealDamage(extra);
            foreach (GamePlayer v in owner.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
            {
                v.Out.SendCombatAnimation(null, t, 0, 0, 0, 0, 0x0A, t.HealthPercent);
                v.Out.SendSpellEffectAnimation(owner, t, SweepHitFx, 0, false, 1);
            }
            if (owner is GamePlayer p)
                p.Out.SendMessage($"Your off-hand strikes {t.GetName(0, false)} again for {dmg} damage!", eChatType.CT_YouHit, eChatLoc.CL_SystemWindow);
        }

        /// <summary>MonsterMoves.Defense: a broken guard blocks half as often.</summary>
        public static double BlockFactor(GameLiving defender) =>
            defender != null && _guardBroken.TryGetValue(defender, out StrongBox<long> until) && until.Value > GameLoop.GameLoopTime ? 0.5 : 1.0;

        /// <summary>Already fighting (or on its way to someone).</summary>
        public static bool InFight(GameNPC n) => n != null && (n.InCombat || n.Brain is DOL.AI.Brain.StandardMobBrain { HasAggro: true });

        /// <summary>The style sets off a spell over an area (a debuff burst round you or the target): it reaches bystanders
        /// whether or not the blow does.</summary>
        public static bool HasAreaBurst(Style st)
        {
            if (st == null)
                return false;
            if (st.Procs != null && st.Procs.Any(p => Bursts(p.Spell)))
                return true;
            return SelfProcs.TryGetValue((st.ClassID, st.ID), out int[] self) && self.Any(id => Bursts(SkillBase.GetSpellByID(id)));
        }

        static bool Bursts(Spell sp) => sp is { Radius: > 0 } && sp.Target is eSpellTarget.ENEMY or eSpellTarget.AREA or eSpellTarget.CONE;

        /// <summary>The cleave: up to CleaveExtra more enemies in the arc in front of you take a share of the blow (and the
        /// style's procs - a Champion's Submission lands on all of them).</summary>
        static void Cleave(GameLiving owner, AttackData ad, Style st, (int Arc, int Extra, double Factor, int Reach) cl)
        {
            int reach = Math.Max(150, owner.attackComponent.AttackRange) + 50 + cl.Reach;
            double factor = cl.Factor;
            int dmg = Math.Max(1, (int) ((ad.Damage + ad.CriticalDamage) * factor));
            var hit = new List<GameLiving>();
            foreach (GameNPC n in owner.GetNPCsInRadius((ushort) reach))
            {
                if (hit.Count >= cl.Extra)
                    break;
                if (n == ad.Target || !n.IsAlive || n.ObjectState != GameObject.eObjectState.Active || (cl.Arc < 360 && !owner.IsObjectInFront(n, cl.Arc)))
                    continue;
                if (!GameServer.ServerRules.IsAllowedToAttack(owner, n, true) || MonsterTiers.Combatant(n) != null)
                    continue;
                // (owner 2026-12-21: bots "end up pulling in extra monsters they didn't necessarily mean to") - a bot or
                // companion's sweep passes over whatever isn't in the fight; a player's hits all it reaches, as before
                if (owner is GameBot && !InFight(n))
                    continue;
                hit.Add(n);
            }
            // the sweep: a gust of wind around you (Blasting Gale's swirl and whoosh), a slash on everything it catches
            foreach (GamePlayer v in owner.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                v.Out.SendSpellEffectAnimation(owner, owner, SweepFx, 0, false, 1);
            foreach (GameLiving t in hit)
            {
                MonsterTiers.Touch(owner, t);
                var extra = new AttackData
                {
                    Attacker = owner, Target = t, Damage = dmg, DamageType = ad.DamageType, AttackType = ad.AttackType,
                    AttackResult = eAttackResult.HitUnstyled, Weapon = ad.Weapon, CausesCombat = true,
                };
                t.OnAttackedByEnemy(extra);
                owner.DealDamage(extra);
                foreach (GamePlayer v in owner.GetPlayersInRadius(WorldMgr.VISIBILITY_DISTANCE))
                {
                    v.Out.SendCombatAnimation(null, t, 0, 0, 0, 0, 0x0A, t.HealthPercent);
                    v.Out.SendSpellEffectAnimation(owner, t, SweepHitFx, 0, false, 1);
                }
                if (owner is GamePlayer op)
                    op.Out.SendMessage($"Your sweep hits {t.GetName(0, false)} for {dmg} damage!", eChatType.CT_YouHit, eChatLoc.CL_SystemWindow);
                if (ad.StyleEffects != null)
                    foreach (ISpellHandler proc in ad.StyleEffects)
                        if (proc?.Spell != null && proc.Spell.Radius == 0)   // (an area proc already reached them)
                            ScriptMgr.CreateSpellHandler(owner, proc.Spell, proc.SpellLine)?.StartSpell(t);
            }
        }
    }
}
