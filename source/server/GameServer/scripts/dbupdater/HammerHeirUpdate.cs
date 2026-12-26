using System;
using System.Collections.Generic;
using System.Linq;
using DOL.Database;
using DOL.GS.GameEvents;

namespace DOL.GS.DatabaseUpdate
{
    /// <summary>
    /// The Hammer-Heir's rows (class 68), written into any world that doesn't have them when the server starts, as the
    /// Caliburn's are. What its styles and abilities do is in code (StyleRework, ClassKits, Hammers).
    /// </summary>
    [DatabaseUpdate]
    public class HammerHeirUpdate : IDatabaseUpdater
    {
        private const int Id = (int) eCharacterClass.HammerHeir;
        private static readonly Logging.Logger log = Logging.LoggerManager.Create(typeof(HammerHeirUpdate));

        public void Update()
        {
            int n = 0;
            if (DOLDB<DbSpecialization>.SelectObject(DB.Column("KeyName").IsEqualTo("Hammercraft")) == null)
            {
                n += Add(new DbSpecialization { KeyName = "HammerHeirCareer", Name = "Hammer-Heir Career", Icon = 0, Description = "Hammer-Heir class career.", Implementation = "DOL.GS.LiveCareerSpecialization" });
                n += Add(new DbSpecialization { KeyName = "Hammercraft", Name = "Hammercraft", Icon = 0, Description = "A hammer that comes back when it is called.", Implementation = "DOL.GS.LiveSpellHybridSpecialization" });
            }
            if (DOLDB<DbSpellLine>.SelectObject(DB.Column("KeyName").IsEqualTo("Hammercraft")) == null)
                n += Add(new DbSpellLine { KeyName = "Hammercraft", Name = "Hammercraft", Spec = "Hammercraft", IsBaseLine = false, ClassIDHint = Id });
            if (DOLDB<DbClassXSpecialization>.SelectObject(DB.Column("ClassID").IsEqualTo(Id)) == null)
            {
                foreach (var (spec, at) in new[] { ("HammerHeirCareer", -1000), ("CharacterStyleUserCareer", -100), ("Hammer", -9), ("Hammercraft", -8), ("Parry", -5) })
                    n += Add(new DbClassXSpecialization { ClassID = Id, SpecKeyName = spec, LevelAcquired = at });
            }
            if (DOLDB<DbSpecXAbility>.SelectObject(DB.Column("Spec").IsEqualTo("HammerHeirCareer")) == null)
            {
                foreach (var (level, key, rank) in new[]
                {
                    (1, "MidArmor", 3), (10, "MidArmor", 4), (1, "Weaponry: Hammers", 0),
                    (12, "Evade", 1),
                })
                    n += Add(new DbSpecXAbility { Spec = "HammerHeirCareer", SpecLevel = level, AbilityKey = key, AbilityLevel = rank, ClassId = 0 });
            }
            if (DOLDB<DbStyle>.SelectObject(DB.Column("ClassId").IsEqualTo(Id)) == null)
            {
                foreach (DbStyle s in DOLDB<DbStyle>.SelectObjects(DB.Column("ClassId").IsEqualTo((int) eCharacterClass.Warrior).And(DB.Column("SpecKeyName").IsEqualTo("Hammer"))).OrderBy(s => s.ID))
                    n += Add(new DbStyle
                    {
                        ID = s.ID, ClassId = Id, Name = s.Name, SpecKeyName = s.SpecKeyName, SpecLevelRequirement = s.SpecLevelRequirement,
                        Icon = s.Icon, EnduranceCost = s.EnduranceCost, StealthRequirement = s.StealthRequirement, OpeningRequirementType = s.OpeningRequirementType,
                        OpeningRequirementValue = s.OpeningRequirementValue, AttackResultRequirement = s.AttackResultRequirement,
                        WeaponTypeRequirement = s.WeaponTypeRequirement, GrowthOffset = s.GrowthOffset, GrowthRate = s.GrowthRate, BonusToHit = s.BonusToHit,
                        BonusToDefense = s.BonusToDefense, TwoHandAnimation = s.TwoHandAnimation, RandomProc = s.RandomProc, ArmorHitLocation = s.ArmorHitLocation,
                    });
            }
            if (DOLDB<DbClassXRealmAbility>.SelectObject(DB.Column("CharClass").IsEqualTo(Id)) == null)
                foreach (string key in DOLDB<DbClassXRealmAbility>.SelectObjects(DB.Column("CharClass").IsEqualTo((int) eCharacterClass.Warrior)).Select(r => r.AbilityKey).Distinct().ToList())
                    n += Add(new DbClassXRealmAbility { CharClass = Id, AbilityKey = key });
            if (DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo(Id)) == null)
                foreach (int race in new[] { (int) eRace.Dwarf, (int) eRace.Norseman, (int) eRace.Troll })
                {
                    // where a Warrior of that race starts
                    StartupLocation from = DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo((int) eCharacterClass.Warrior).And(DB.Column("RaceID").IsEqualTo(race)));
                    if (from != null)
                        n += Add(new StartupLocation
                        {
                            XPos = from.XPos, YPos = from.YPos, ZPos = from.ZPos, Heading = from.Heading, Region = from.Region, MinVersion = from.MinVersion,
                            RealmID = from.RealmID, RaceID = race, ClassID = Id, ClientRegionID = from.ClientRegionID,
                        });
                }
            if (DOLDB<StarterEquipment>.SelectObject(DB.Column("Class").IsEqualTo(Id + ";")) == null)
                foreach (string item in new[] { "training_hammer", "bronze_stelskodd_helm", "bronze_stelskodd_jerkin", "bronze_stelskodd_leggings", "bronze_stelskodd_sleeves", "bronze_stelskodd_gloves", "bronze_stelskodd_boots" })
                    n += Add(new StarterEquipment { Class = Id + ";", TemplateID = item });
            n += Trainers();
            if (n > 0)
                log.Info($"The Hammer-Heir: {n} rows written");
        }

        /// <summary>One near a Warrior trainer in three towns and in Jordheim.</summary>
        private static int Trainers()
        {
            int n = 0;
            foreach (var (who, id, name, region, model, turn, far) in new[]
            {
                ("Halker", "hammerheir_trainer_mularn", "Sindra", 100, 185, 620, 130),
                ("Rika", "hammerheir_trainer_vasudheim", "Alvis", 100, 503, 620, 130),
                ("Khelad", "hammerheir_trainer_fort", "Durin", 100, 185, 620, 130),
                ("Thordia", "hammerheir_trainer_jordheim", "Mjoll", 101, 507, 1024, 90),
            })
            {
                if (GameServer.Database.FindObjectByKey<DbMob>(id) != null)
                    continue;
                DbMob m = DOLDB<DbMob>.SelectObjects(DB.Column("Name").IsEqualTo(who)).FirstOrDefault(x => x.Region == region && x.Guild == "Warrior Trainer");
                if (m == null)
                    continue;
                // a step or two from the Warriors' trainer, where the floor is clear
                double way = (m.Heading + turn) % 4096 * Math.PI / 2048;
                var t = new DbMob
                {
                    ObjectId = id, ClassType = "DOL.GS.Trainer.HammerHeirTrainer", Name = name, Guild = "Hammer-Heir Trainer", X = m.X - (int) (Math.Sin(way) * far), Y = m.Y + (int) (Math.Cos(way) * far), Z = m.Z,
                    Speed = m.Speed, Heading = m.Heading, Region = m.Region, Model = (ushort) model, Size = 50, Level = m.Level, Realm = m.Realm,
                    EquipmentTemplateID = m.EquipmentTemplateID, NPCTemplateID = -1, Flags = m.Flags, RespawnInterval = m.RespawnInterval,
                    MeleeDamageType = m.MeleeDamageType, VisibleWeaponSlots = m.VisibleWeaponSlots, PackageID = "HammerHeir",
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
