using System;
using System.Collections.Generic;
using DOL.Database;
using DOL.Events;

namespace DOL.GS
{
    /// <summary>
    /// The casters' new spells (owner 2026-11-19: "Look at each caster and think of cool unique spells ... Go ahead with
    /// ... all Hibernian casters"), added to their spec lines at start-up - never written to the database, so they can be
    /// tuned here and change with the build. Each is learned as its spec line reaches the level given (a level where its line
    /// has no other spell: the client calls a spell by its line and level); a spell with more
    /// than one rank upgrades in place (SpellFamilies: one family, by its group). The proc and snare spells they cast are
    /// kept in their own hidden line. Spell ids 97000-97099, groups 97000-97099.
    ///
    /// Hibernia:
    ///   Eldritch   Void Step (Void Mastery 10)        blink forward, the darkness left behind snares
    ///              Umbral Ward (Shadow Control 20)    buff: whatever strikes you may be slowed (its blows)
    ///   Enchanter  Glamour Ward (Empowering 10)       buff: whatever strikes you may be snared
    ///              Mirror Image (Bedazzling 15)       two images take your attackers' attention
    ///   Mentalist  Mind Spike (Mind Mastery 7+)       instant ranged interrupt; castable behind the Mana Shield
    ///              Thought Bulwark (Holism 19+)       a groupmate's blows half absorbed, to a limit
    ///   Animist    Rootbind Ward (Arboreal 10)        buff: whatever strikes you may be rooted, briefly
    ///              Thorn Wall (Creeping 13)           a line of brambles at the ground target snares what crosses it
    ///   Druid      Verdant Pulse (Regrowth 9)        healing shoots at your feet for your side
    ///              Bear's Hide (Nature 14+)           instant: half of the blows on you absorbed, to a limit
    ///   Bard       Discordant Note (Music 6+)         instant ranged interrupt; castable behind the Mana Shield
    ///              Lullaby Wave (Music 22)            a frontal cone mesmerize
    /// </summary>
    public static class ClassKits
    {
        public const string HiddenLine = "Class Kit Effects";

        // the sub-spells (procs, snares)
        public const int VoidSnare = 97050, UmbralSlow = 97051, GlamourSnare = 97052, RootbindRoot = 97053, ThornSnare = 97054;

        public static readonly HashSet<int> Interrupts = new();

        [GameServerStartedEvent]
        public static void OnServerStarted(DOLEvent e, object sender, EventArgs args)
        {
            try
            {
                Register();
            }
            catch (Exception ex)
            {
                Console.WriteLine("[ClassKits] " + ex);
            }
        }

        static int _added;

        public static void Register()
        {
            // ---- the hidden effects
            Hidden(Db(VoidSnare, "Void Grasp", "SpeedDecrease", "Enemy", value: 50, duration: 2, effect: 4561, icon: 4551, group: 97050,
                msg1: "The void clutches at your legs!"));
            Hidden(Db(UmbralSlow, "Umbral Haze", "CombatSpeedDebuff", "Enemy", value: 25, duration: 5, effect: 4251, icon: 4251, group: 97051,
                msg1: "Darkness slows your blows!"));
            Hidden(Db(GlamourSnare, "Glamoured", "SpeedDecrease", "Enemy", value: 40, duration: 5, effect: 5281, icon: 5281, group: 97052,
                msg1: "A glamour tangles your feet!"));
            Hidden(Db(RootbindRoot, "Rootbound", "SpeedDecrease", "Enemy", value: 99, duration: 3, effect: 11310, icon: 11361, group: 97053,
                msg1: "Roots burst from the ground and hold you!"));
            Hidden(Db(ThornSnare, "Thorns", "SpeedDecrease", "Enemy", value: 60, duration: 2, effect: 5281, icon: 5281, group: 97054,
                msg1: "Thorns tear at your legs!"));

            // ---- Eldritch
            Add("Void Mastery", 10, Db(97000, "Void Step", "VoidStep", "Self", value: 700, radius: 220, duration: 6, sub: VoidSnare,
                power: -6, recast: 15, effect: 4561, icon: 4551, group: 97000,
                desc: "Step through the void a short way ahead; the darkness you leave snares enemies in it."));
            Add("Shadow Control", 20, Db(97001, "Umbral Ward", "DefensiveProc", "Self", value: UmbralSlow, frequency: 30, duration: 600,
                power: -8, cast: 3, effect: 4161, icon: 4161, group: 97001, msg1: "Shadows gather about you.", msg2: "Shadows gather about {0}.",
                desc: "Shadows guard you: whatever strikes you may find its blows slowed."));
            // ---- Enchanter
            Add("Empowering", 10, Db(97002, "Glamour Ward", "DefensiveProc", "Self", value: GlamourSnare, frequency: 30, duration: 600,
                power: -8, cast: 3, effect: 4451, icon: 4451, group: 97002, msg1: "A shimmering glamour surrounds you.",
                msg2: "A shimmering glamour surrounds {0}.", desc: "A glamour guards you: whatever strikes you may be snared."));
            Add("Bedazzling", 15, Db(97003, "Mirror Image", "MirrorImage", "Self", value: 25, duration: 8, power: -10, recast: 30,
                effect: 4221, icon: 4221, group: 97003, desc: "Two images of you step out and draw your enemies' attacks."));
            // ---- Mentalist
            Rank("Mind Mastery", new[] { 7, 20, 34, 44 }, new[] { "Mind Spike", "Mind Lance", "Mind Pike", "Mind Spear" },
                (i, n) => Db(97004, n, "DirectDamage", "Enemy", damage: new[] { 25, 60, 95, 130 }[i], damageType: 12,
                    range: 1500, power: -4, recast: 12, effect: 4421, icon: 4421, group: 97004,
                    desc: "An instant spike of thought that interrupts the target's casting."), true);
            Rank("Holism", new[] { 19, 37 }, new[] { "Thought Bulwark", "Thought Bastion" },
                (i, n) => Db(97010 + i, n, "AblativeArmor", "Realm", value: new[] { 200, 450 }[i], damage: 50, range: 1500, duration: 15,
                    power: -8, recast: 30, effect: 4301, icon: 4301, group: 97010, msg1: "A wall of thought shields you.",
                    msg2: "A wall of thought shields {0}.", desc: "Your thought shields a friend: half of each blow on them is absorbed, to a limit."), false);
            // ---- Animist
            Add("Arboreal Mastery", 10, Db(97012, "Rootbind Ward", "DefensiveProc", "Self", value: RootbindRoot, frequency: 25, duration: 600,
                power: -8, cast: 3, effect: 11237, icon: 11237, group: 97012, msg1: "Roots wind up around your legs.",
                msg2: "Roots wind up around {0}'s legs.", desc: "Roots guard you: whatever strikes you may be held for a moment."));
            Add("Creeping Path Spec", 13, Db(97013, "Thorn Wall", "ThornWall", "Area", radius: 120, range: 1500, duration: 10, sub: ThornSnare,
                power: -8, cast: 1, recast: 25, effect: 5281, icon: 5281, group: 97013,
                desc: "A line of brambles grows across your ground target and snares enemies that cross it."));
            // ---- Druid
            Add("Regrowth Druid Spec", 9, Db(97014, "Verdant Pulse", "VerdantPulse", "Self", value: 60, radius: 350, duration: 12,
                power: -10, cast: 2, recast: 30, effect: 4851, icon: 4851, group: 97014,
                desc: "Healing shoots spring up at your feet and heal your side among them every 2 seconds."));
            Rank("Druid Nature Spec", new[] { 14, 31, 45 }, new[] { "Bear's Hide", "Bear's Bulwark", "Ursine Bulwark" },
                (i, n) => Db(97015 + i, n, "AblativeArmor", "Self", value: new[] { 150, 350, 600 }[i], damage: 50, duration: 15,
                    power: -6, recast: 45, effect: 5271, icon: 11238, group: 97015, msg1: "Your skin hardens like a bear's hide.",
                    msg2: "{0}'s skin hardens like a bear's hide.", desc: "Instant: half of each blow on you is absorbed, to a limit."), false);
            // ---- Bard
            Rank("Bard Music Spec", new[] { 6, 17, 31, 42 }, new[] { "Discordant Note", "Discordant Chord", "Discordant Peal", "Discordant Clangor" },
                (i, n) => Db(97020 + i, n, "DirectDamage", "Enemy", damage: new[] { 20, 50, 85, 120 }[i], damageType: 10, range: 1500,
                    power: -4, recast: 12, effect: 5361, icon: 5361, group: 97020,
                    desc: "An instant jarring note that interrupts the target's casting."), true);
            Add("Bard Music Spec", 22, Db(97025, "Lullaby Wave", "Mesmerize", "Cone", range: 600, radius: 60, duration: 12, power: -10,
                cast: 2.5, recast: 30, effect: 5371, icon: 5371, group: 97025, desc: "A wave of lullaby that mesmerizes what stands in front of you."));

            // ---- Veilblade (Echoes.cs): free of power, paid in echoes
            Add(Echoes.Spec, Echoes.StepAt, Db(97900, "Mist-step", "MistStep", "Self", recast: 8, icon: 4551, group: 97900,
                desc: "Change places with an echo - the one behind your foe first. It takes on whoever was after you. With none, a short step through the mist."));
            Add(Echoes.Spec, Echoes.ShatterAt, Db(97901, "Shatter", "EchoShatter", "Self", recast: 10, icon: 4221, group: 97901,
                desc: "Every echo rushes your target and bursts on it. It grows with Veilcraft."));
            Add(Echoes.Spec, Echoes.BewilderAt, Db(97902, "Bewilder", "EchoBewilder", "Self", recast: 25, icon: 4421, group: 97902,
                desc: "Every echo cries out: the foes around them strike at each other for a few seconds, whoever they were after. Bosses turn on the echoes instead."));
            Add(Echoes.Spec, Echoes.VanishAt, Db(97903, "Feth Fiada", "FethFiada", "Self", recast: 60, icon: 4161, group: 97903,
                desc: "The mist takes you: every echo is spent, and nothing can find you for a moment, longer for each."));

            // ---- Geisbound (Geasa.cs): free of power, bound by vows
            void Vow(int at, int id, Geis g, int icon) => Add(Geasa.Spec, at, Db(id, Geasa.NameOf(g), "SwearGeis", "Self", value: (int) g, recast: 3, icon: icon, group: id,
                desc: "A vow: strokes of ogham are cut while you keep it in a fight."));
            Vow(Geasa.FordAt, Geasa.FordId, Geis.Ford, 4301);
            Vow(Geasa.FoeAt, Geasa.FoeId, Geis.Foe, 4931);
            Vow(Geasa.FaceAt, Geasa.FaceId, Geis.Face, 5311);
            Vow(Geasa.HandAt, Geasa.HandId, Geis.Hand, 974);
            Add(Geasa.Spec, Geasa.BulgAt, Db(Geasa.BulgId, "Gae Bulg", "GaeBulg", "Self", recast: 12, icon: 2132, group: Geasa.BulgId,
                desc: "Every stroke spent on one barbed thrust."));
            Add(Geasa.Spec, Geasa.ForswearAt, Db(Geasa.ForswearId, "Forswear", "Forswear", "Self", recast: 30, icon: 4551, group: Geasa.ForswearId,
                desc: "Break your vow on purpose, upon everyone about you."));
            Add(Geasa.Spec, Geasa.RiastradAt, Db(Geasa.RiastradId, "Riastrad", "Riastrad", "Self", recast: 90, icon: 5104, group: Geasa.RiastradId,
                desc: "The warp spasm: ten seconds of fury at five strokes."));
            SkillBase.AddScriptedAbility(new DbAbility
            {
                KeyName = Geasa.WheelKey, Name = Geasa.WheelKey, IconID = 228, InternalID = 3990, AbilityID = 3990,
                Description = "Put it on your bar. Hold it: a wheel of your vows - point at one and let go to swear it. Tap it: the vow that fits the moment.",
            }, "GeisboundCareer", 1);

            // ---- Caliburn (Brands.cs): the magics of Albion, laid on the blade
            Hidden(Db(Brands.FrostSnare, "Chilled", "SpeedDecrease", "Enemy", value: 35, duration: 6, effect: 175, icon: 175, group: Brands.FrostSnare, msg1: "The cold slows your legs!"));
            Hidden(Db(Brands.FrostRoot, "Frozen", "SpeedDecrease", "Enemy", value: 99, duration: 3, effect: 177, icon: 177, group: Brands.FrostRoot, msg1: "Ice locks your legs!"));
            foreach (var b in Brands.Book)
                for (int rank = 0; rank < b.At.Length; rank++)
                    Add(Brands.Spec, b.At[rank], Db(Brands.IdOf(b.Magic, rank), b.Name, "SpellBrand", "Self", value: (int) b.Magic * 10 + rank,
                        damageType: (int) b.Type, power: -Brands.PowerPercent, recast: Brands.RecastS, icon: b.Icon, group: Brands.IdOf(b.Magic, 0),
                        desc: "Lay this magic on a slot of your blade for two blows."));
            for (int rank = 0; rank < Brands.MantleAt.Length; rank++)
            {
                DbSpell mantle = Db(Brands.MantleId + rank, "Merlin's Mantle", "BrandMantle", "Self", value: Brands.MantleArmor[rank], duration: 1200,
                    power: -Brands.MantlePower, cast: 3, effect: 113 + Math.Min(rank, 2), icon: 113 + Math.Min(rank, 2), group: Brands.MantleId,
                    msg1: "A mantle of Merlin's making settles on you.", msg2: "A mantle of light settles on {0}.",
                    msg3: "Merlin's Mantle lifts from you.", desc: "A little armor, and the magic next up on your blade guards you.");
                mantle.EffectGroup = Brands.MantleId;            // (it stands beside anyone else's armor buff)
                Add(Brands.Spec, Brands.MantleAt[rank], mantle);
            }
            Add(Brands.Spec, Brands.DischargeAt, Db(Brands.DischargeId, "Discharge", "BrandDischarge", "Self", recast: 30, icon: 307, group: Brands.DischargeId,
                desc: "All the magic left on your blade, at once, on everyone about you."));
            SkillBase.AddScriptedAbility(new DbAbility
            {
                KeyName = Brands.WheelKey, Name = Brands.WheelKey, IconID = 228, InternalID = 3991, AbilityID = 3991,
                Description = "Put it on your bar. Hold it: a wheel of your brands - point at one and let go to cast it. Tap it: the brand that fits the moment.",
            }, "CaliburnCareer", 1);

            // ---- Banneret (Banneret.cs): the knight, the court, the decrees
            for (int rank = 0; rank < Banneret.Knight.Length; rank++)
                Add(Banneret.CourtLine, Banneret.Knight[rank].At, new DbSpell
                {
                    SpellID = Banneret.KnightId + rank, Name = "Summon " + Banneret.Knight[rank].Name, Type = "SummonRoyalCommander", Target = "Self", Value = 50, Damage = -95,
                    Duration = 65535, CastTime = 5, Power = -20, ClientEffect = 107, Icon = 801 + rank, LifeDrainReturn = 64001 + rank, SpellGroup = Banneret.KnightId,
                    Message1 = "", Message2 = "", Description = "The knight sworn to you: one name and one face from Squire to Knight.",
                });
            foreach (var c in Banneret.Calls)
                Add(Banneret.CourtLine, c.At, Db(Banneret.CallId + (int) c.Who, c.Name, "CourtCall", "Self", value: (int) c.Who, power: -c.Power, recast: c.RecastS, icon: c.Icon,
                    group: Banneret.CallId + (int) c.Who, desc: "An order to the court: they come, they do it, and they are gone."));
            foreach (var d in Banneret.Decrees)
                Add(Banneret.CommandLine, d.At, Db(Banneret.DecreeId + (int) d.What, d.Name, "CourtDecree", "Self", value: (int) d.What, recast: 3, icon: d.Icon,
                    group: Banneret.DecreeId + (int) d.What, desc: "A decree: the full of it for everyone who fights beside you, half for yourself."));
            foreach (var (id, at, name) in new[] { (64058, 4, "Marching Order"), (64059, 16, "March of the Company"), (64060, 24, "Forced March"), (64061, 34, "March of the Host"), (64062, 44, "March on Camelot") })
                if (DOLDB<DbSpell>.SelectObject(DB.Column("SpellID").IsEqualTo(id)) is DbSpell march)
                {
                    march.Name = name;                             // (the King's own speed chant, by its new name; the row itself isn't saved)
                    Add(Banneret.CommandLine, at, march);
                }
            foreach (var (key, id, about) in new[]
            {
                (Banneret.CourtWheel, 3992, "Put it on your bar. Hold it: a wheel of your calls - point at one and let go to sound it. Tap it: whoever the moment needs."),
                (Banneret.DecreeWheel, 3993, "Put it on your bar. Hold it: a wheel of your decrees - point at one and let go to give it. Tap it: the one that fits."),
            })
                SkillBase.AddScriptedAbility(new DbAbility { KeyName = key, Name = key, IconID = 228, InternalID = id, AbilityID = id, Description = about }, "KingCareer", 1);

            // ---- Hammer-Heir (Hammers.cs)
            Hidden(Db(Hammers.RingSnare, "Ringing Iron", "SpeedDecrease", "Enemy", value: 40, duration: 5, effect: 0, icon: 2061, msg1: "The iron rings in your bones!"));
            foreach (var d in Hammers.Deeds)
                Add(Hammers.Craft, d.At, Db(Hammers.FirstId + (int) d.What, d.Name, "HammerDeed", "Self", value: (int) d.What, recast: d.RecastS, icon: d.Icon,
                    group: Hammers.FirstId + (int) d.What, desc: d.About));
            // ---- Warlock (Chambers.cs): the hexes, the omens, the ward-songs. (A bot's twin of each is a spell at its foe: Chambers.BotBook)
            for (int x = 0; x < Chambers.Hexes.Length; x++)
            {
                var hex = Chambers.Hexes[x];
                for (int r = 0; r < hex.At.Length; r++)
                {
                    int id = Chambers.IdOf((Hex) x, r), at = hex.At[r], cost = Math.Max(2, (int) Math.Round(at * 0.43 + 1.5));
                    string name = r == 0 ? hex.Name : $"{hex.Name} {Roman[r]}";
                    Add(hex.Line, at, Db(id, name, "HexChamber", "Self", power: cost, cast: 2, icon: hex.Icon, effect: 5061, group: Chambers.IdOf((Hex) x, 0), desc: hex.About));
                    Hidden(Db(id + Chambers.BotTwin, name, "HexChamber", "Enemy", damage: Chambers.DamageAt((Hex) x, at) * 1.3, range: Chambers.Range, power: cost, cast: 2,
                        icon: hex.Icon, effect: 5061, group: Chambers.IdOf((Hex) x, 0) + Chambers.BotTwin, desc: hex.About));
                }
            }
            Add(Chambers.Songs, 1, Db(Chambers.LooseId, "Loose a Chamber", "HexSong", "Self", value: 0, icon: 3426, group: Chambers.LooseId, desc: "Loose a spirit you hold at your foe."));
            foreach (var o in Chambers.Omens)
                Add(Chambers.Songs, o.At, Db(Chambers.OmenId + (int) o.What, o.Name, "HexSong", "Self", value: (int) o.What, icon: o.Icon, group: Chambers.OmenId + (int) o.What, desc: o.About));
            int[] wardAt = { 4, 12, 21, 30, 41 }, wardAf = { 14, 26, 38, 50, 64 };
            for (int r = 0; r < wardAt.Length; r++)
                Add(Chambers.Songs, wardAt[r], Db(Chambers.WardId + r, r == 0 ? "Wyrd Ward" : "Wyrd Ward " + Roman[r], "BaseArmorFactorBuff", "Self", value: wardAf[r], duration: 1200, power: 3 + wardAt[r] / 3, cast: 3,
                    effect: 5011, icon: 5011, group: Chambers.WardId, msg1: "Something stands between you and harm.", desc: "What you called stands about you: your armor is better for 20 minutes."));
            Add(Chambers.Witchcraft, 25, Db(Chambers.CallingId, "The Calling of the Dead", "HexSong", "Self", value: 9, recast: 90, icon: 4200, group: Chambers.CallingId,
                desc: "Every spirit you hold is loosed at once, each as if its omen had come true."));
            SkillBase.AddScriptedAbility(new DbAbility { KeyName = Chambers.OmenWheel, Name = Chambers.OmenWheel, IconID = 228, InternalID = 3994, AbilityID = 3994,
                Description = "Put it on your bar. Hold it: a wheel of the omens - point at one and let go to name it. Tap it: the likeliest of your foe." }, "WarlockCareer", 1);

            foreach (int id in Interrupts)
                ManaShield.AllowedIds.Add(id);
            Console.WriteLine($"[ClassKits] {_added} class kit spells added");
        }

        static readonly string[] Roman = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X" };

        static void Rank(string line, int[] levels, string[] names, Func<int, string, DbSpell> make, bool interrupt)
        {
            for (int i = 0; i < levels.Length; i++)
            {
                DbSpell d = make(i, names[i]);
                d.SpellID = d.SpellGroup + i;
                Add(line, levels[i], d);
                if (interrupt)
                    Interrupts.Add(d.SpellID);
            }
        }

        static void Add(string line, int level, DbSpell d)
        {
            SkillBase.AddScriptedSpell(line, new Spell(d, level));
            _added++;
        }

        static void Hidden(DbSpell d) => SkillBase.AddScriptedSpell(HiddenLine, new Spell(d, 1));

        static DbSpell Db(int id, string name, string type, string target, double value = 0, double damage = 0, int damageType = 0,
            int range = 0, int radius = 0, int duration = 0, int frequency = 0, int sub = 0, int power = 0, double cast = 0,
            int recast = 0, int effect = 0, int icon = 0, int group = 0, string msg1 = "", string msg2 = "", string desc = "", string msg3 = "") =>
            new DbSpell
            {
                SpellID = id, Name = name, Type = type, Target = target, Value = value, Damage = damage, DamageType = damageType,
                Range = range, Radius = radius, Duration = duration, Frequency = frequency, SubSpellID = sub, Power = power,
                CastTime = cast, RecastDelay = recast, ClientEffect = effect, Icon = icon, SpellGroup = group,
                Message1 = msg1, Message2 = msg2, Message3 = msg3, Description = desc,
            };
    }
}
