using System;
using System.Collections.Generic;
using System.Linq;
using DOL.Database;
using DOL.GS.GameEvents;

namespace DOL.GS.DatabaseUpdate
{
    /// <summary>
    /// The Veilblade's rows (class 65): its career, its lines, its Piercing styles, where it starts, what it starts with and
    /// its trainers. Written into any world that doesn't have them when the server starts, so both worlds - and everyone who
    /// updates - get the class without a database change of their own. What its styles and abilities do is in code
    /// (StyleRework, ClassKits, Echoes).
    /// </summary>
    [DatabaseUpdate]
    public class VeilbladeUpdate : IDatabaseUpdater
    {
        private const int Id = (int) eCharacterClass.Veilblade;
        private static readonly Logging.Logger log = Logging.LoggerManager.Create(typeof(VeilbladeUpdate));

        public void Update()
        {
            int n = 0;
            if (DOLDB<DbSpecialization>.SelectObject(DB.Column("KeyName").IsEqualTo("Veilcraft")) == null)
            {
                n += Add(new DbSpecialization { KeyName = "VeilbladeCareer", Name = "Veilblade Career", Icon = 0, Description = "Veilblade class career.", Implementation = "DOL.GS.LiveCareerSpecialization" });
                n += Add(new DbSpecialization { KeyName = "Veilcraft", Name = "Veilcraft", Icon = 0, Description = "The mist and the echoes you leave in it.", Implementation = "DOL.GS.LiveSpellHybridSpecialization" });
            }
            // trained, not given by your level (at first it was: Ryan, 24 Dec, "I don't see any spells in the list when I train it")
            if (DOLDB<DbSpellLine>.SelectObject(DB.Column("KeyName").IsEqualTo("Veilcraft")) is DbSpellLine { IsBaseLine: true } line)
            {
                line.IsBaseLine = false;
                GameServer.Database.SaveObject(line);
                n++;
            }
            if (DOLDB<DbSpellLine>.SelectObject(DB.Column("KeyName").IsEqualTo("Veilcraft")) == null)
                n += Add(new DbSpellLine { KeyName = "Veilcraft", Name = "Veilcraft", Spec = "Veilcraft", IsBaseLine = false, ClassIDHint = Id });
            if (DOLDB<DbClassXSpecialization>.SelectObject(DB.Column("ClassID").IsEqualTo(Id)) == null)
            {
                foreach (var (spec, at) in new[] { ("VeilbladeCareer", -1000), ("CharacterStyleUserCareer", -100), ("Piercing", -9), ("Veilcraft", -8), ("Parry", -5) })
                    n += Add(new DbClassXSpecialization { ClassID = Id, SpecKeyName = spec, LevelAcquired = at });
            }
            if (DOLDB<DbSpecXAbility>.SelectObject(DB.Column("Spec").IsEqualTo("VeilbladeCareer")) == null)
            {
                foreach (var (level, key, rank) in new[]
                {
                    (1, "HibArmor", 2), (1, "Weaponry: Piercing", 0), (1, "Weaponry: Shortbows", 0),
                    (1, "Evade", 1), (5, "Evade", 2), (10, "Evade", 3), (20, "Evade", 4), (30, "Evade", 5), (40, "Evade", 6), (50, "Evade", 7),
                })
                    n += Add(new DbSpecXAbility { Spec = "VeilbladeCareer", SpecLevel = level, AbilityKey = key, AbilityLevel = rank, ClassId = 0 });
            }
            if (DOLDB<DbStyle>.SelectObject(DB.Column("ClassId").IsEqualTo(Id)) == null)
            {
                foreach (DbStyle s in DOLDB<DbStyle>.SelectObjects(DB.Column("ClassId").IsEqualTo((int) eCharacterClass.Blademaster).And(DB.Column("SpecKeyName").IsEqualTo("Piercing"))).OrderBy(s => s.ID))
                    n += Add(new DbStyle
                    {
                        ID = s.ID, ClassId = Id, Name = s.Name, SpecKeyName = s.SpecKeyName, SpecLevelRequirement = s.SpecLevelRequirement,
                        Icon = s.Icon, EnduranceCost = s.EnduranceCost, StealthRequirement = s.StealthRequirement, OpeningRequirementType = s.OpeningRequirementType,
                        OpeningRequirementValue = s.OpeningRequirementValue, AttackResultRequirement = s.AttackResultRequirement,
                        WeaponTypeRequirement = s.WeaponTypeRequirement, GrowthOffset = s.GrowthOffset, GrowthRate = s.GrowthRate, BonusToHit = s.BonusToHit,
                        BonusToDefense = s.BonusToDefense, TwoHandAnimation = s.TwoHandAnimation, RandomProc = s.RandomProc, ArmorHitLocation = s.ArmorHitLocation,
                    });
            }
            // (Ryan, 26 Dec 2026: a positional style earlier in Piercing - Glancing Veil, from the side, at 3; Silver Needle at 10 for it)
            foreach (var (style, from, to) in new[] { (279, 10, 3), (280, 12, 10) })
                foreach (DbStyle s in DOLDB<DbStyle>.SelectObjects(DB.Column("ClassId").IsEqualTo(Id).And(DB.Column("ID").IsEqualTo(style))))
                    if (s.SpecLevelRequirement == from)
                    {
                        s.SpecLevelRequirement = to;
                        GameServer.Database.SaveObject(s);
                        n++;
                    }
            if (DOLDB<DbClassXRealmAbility>.SelectObject(DB.Column("CharClass").IsEqualTo(Id)) == null)
                foreach (string key in DOLDB<DbClassXRealmAbility>.SelectObjects(DB.Column("CharClass").IsEqualTo((int) eCharacterClass.Blademaster)).Select(r => r.AbilityKey).Distinct().ToList())
                    n += Add(new DbClassXRealmAbility { CharClass = Id, AbilityKey = key });
            if (DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo(Id)) == null)
                foreach (int race in new[] { (int) eRace.Celt, (int) eRace.Elf, (int) eRace.Lurikeen })
                {
                    // where a Ranger of that race starts
                    StartupLocation from = DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo((int) eCharacterClass.Ranger).And(DB.Column("RaceID").IsEqualTo(race)));
                    if (from != null)
                        n += Add(new StartupLocation
                        {
                            XPos = from.XPos, YPos = from.YPos, ZPos = from.ZPos, Heading = from.Heading, Region = from.Region, MinVersion = from.MinVersion,
                            RealmID = from.RealmID, RaceID = race, ClassID = Id, ClientRegionID = from.ClientRegionID,
                        });
                }
            if (DOLDB<StarterEquipment>.SelectObject(DB.Column("Class").IsEqualTo(Id + ";")) == null)
                foreach (string item in new[] { "training_dirk", "rawhide_brea_helm", "rawhide_brea_jerkin", "rawhide_brea_leggings", "rawhide_brea_sleeves", "rawhide_brea_gloves", "rawhide_brea_boots" })
                    n += Add(new StarterEquipment { Class = Id + ";", TemplateID = item });
            n += Trainers();
            if (n > 0)
                log.Info($"The Veilblade: {n} rows written");
        }

        /// <summary>One beside each of the Nightshade trainers of the mainland and Tir na Nog.</summary>
        private static int Trainers()
        {
            int n = 0;
            foreach (var (beside, id, name, dx, dy, dz, model) in new[]
            {
                ("a1:Leachlainn", "veilblade_trainer_mag_mell", "Fionnuala", -176, 248, 0, 376),       // Mag Mell
                ("a1:Rooney", "veilblade_trainer_ardagh", "Ciaran", 250, -265, -61, 353),            // (Rooney is at the top of the steps: this one on the grass by the Druids' trainer)
                ("a1:Yseult", "veilblade_trainer_druim_ligen", "Sorcha", -90, 70, 0, 349),
                ("a1:Blathnaid", "veilblade_trainer_tir_na_nog", "Eimhir", 130, 0, 0, 376),
            })
            {
                if (GameServer.Database.FindObjectByKey<DbMob>(id) is DbMob there)
                {
                    if (there is { Name: "Fionnuala", X: 352101, Y: 552562 })   // (she stood on a merchant's toes at first)
                    {
                        there.X = 351965;
                        there.Y = 552680;
                        there.Heading = 2606;
                        GameServer.Database.SaveObject(there);
                        n++;
                    }
                    continue;
                }
                string who = beside.Substring(3);
                DbMob m = DOLDB<DbMob>.SelectObjects(DB.Column("Name").IsEqualTo(who).And(DB.Column("Guild").IsEqualTo("Nightshade Trainer"))).FirstOrDefault(x => x.Region is 200 or 201);
                if (m == null)
                    continue;
                var t = new DbMob
                {
                    ObjectId = id, ClassType = "DOL.GS.Trainer.VeilbladeTrainer", Name = name, Guild = "Veilblade Trainer", X = m.X + dx, Y = m.Y + dy, Z = m.Z + dz,
                    Speed = m.Speed, Heading = name == "Fionnuala" ? (ushort) 2606 : m.Heading, Region = m.Region, Model = (ushort) model, Size = 50, Level = m.Level, Realm = m.Realm,
                    EquipmentTemplateID = m.EquipmentTemplateID, NPCTemplateID = -1, Flags = m.Flags, RespawnInterval = m.RespawnInterval,
                    MeleeDamageType = m.MeleeDamageType, VisibleWeaponSlots = m.VisibleWeaponSlots, PackageID = "Veilblade",
                    Strength = m.Strength, Constitution = m.Constitution, Dexterity = m.Dexterity, Quickness = m.Quickness, Intelligence = m.Intelligence,
                    Piety = m.Piety, Empathy = m.Empathy, Charisma = m.Charisma, Brain = "", ItemsListTemplateID = "", PathID = "", OwnerID = "",
                };
                n += Add(t);
            }
            return n;
        }

        private static int Add(DataObject o)
        {
            o.AllowAdd = true;   // (the tables of skills refuse new rows otherwise)
            return GameServer.Database.AddObject(o) ? 1 : 0;
        }
    }
}
