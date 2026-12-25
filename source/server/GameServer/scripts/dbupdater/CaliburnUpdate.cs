using System;
using System.Collections.Generic;
using System.Linq;
using DOL.Database;
using DOL.GS.GameEvents;

namespace DOL.GS.DatabaseUpdate
{
    /// <summary>
    /// The Caliburn's rows (class 67): its career, its lines, its Two Handed styles, where it starts, what it starts with and
    /// its trainers. Written into any world that doesn't have them when the server starts, so both worlds - and everyone who
    /// updates - get the class without a database change of their own. What its styles and abilities do is in code
    /// (StyleRework, ClassKits, Brands).
    /// </summary>
    [DatabaseUpdate]
    public class CaliburnUpdate : IDatabaseUpdater
    {
        private const int Id = (int) eCharacterClass.Caliburn;
        private static readonly Logging.Logger log = Logging.LoggerManager.Create(typeof(CaliburnUpdate));

        public void Update()
        {
            int n = 0;
            if (DOLDB<DbSpecialization>.SelectObject(DB.Column("KeyName").IsEqualTo("Spellbrand")) == null)
            {
                n += Add(new DbSpecialization { KeyName = "CaliburnCareer", Name = "Caliburn Career", Icon = 0, Description = "Caliburn class career.", Implementation = "DOL.GS.LiveCareerSpecialization" });
                n += Add(new DbSpecialization { KeyName = "Spellbrand", Name = "Spellbrand", Icon = 0, Description = "The magics of Albion, laid on a blade.", Implementation = "DOL.GS.LiveSpellHybridSpecialization" });
            }
            // trained, not given by your level (at first it was: Ryan, 24 Dec, "I don't see any spells in the list when I train it")
            if (DOLDB<DbSpellLine>.SelectObject(DB.Column("KeyName").IsEqualTo("Spellbrand")) is DbSpellLine { IsBaseLine: true } line)
            {
                line.IsBaseLine = false;
                GameServer.Database.SaveObject(line);
                n++;
            }
            if (DOLDB<DbSpellLine>.SelectObject(DB.Column("KeyName").IsEqualTo("Spellbrand")) == null)
                n += Add(new DbSpellLine { KeyName = "Spellbrand", Name = "Spellbrand", Spec = "Spellbrand", IsBaseLine = false, ClassIDHint = Id });
            if (DOLDB<DbClassXSpecialization>.SelectObject(DB.Column("ClassID").IsEqualTo(Id)) == null)
            {
                foreach (var (spec, at) in new[] { ("CaliburnCareer", -1000), ("CharacterStyleUserCareer", -100), ("Two Handed", -9), ("Spellbrand", -8), ("Parry", -5) })
                    n += Add(new DbClassXSpecialization { ClassID = Id, SpecKeyName = spec, LevelAcquired = at });
            }
            if (DOLDB<DbSpecXAbility>.SelectObject(DB.Column("Spec").IsEqualTo("CaliburnCareer")) == null)
            {
                foreach (var (level, key, rank) in new[]
                {
                    (1, "AlbArmor", 3), (1, "Weaponry: Two Handed", 0),
                    (10, "Evade", 1),
                })
                    n += Add(new DbSpecXAbility { Spec = "CaliburnCareer", SpecLevel = level, AbilityKey = key, AbilityLevel = rank, ClassId = 0 });
            }
            if (DOLDB<DbStyle>.SelectObject(DB.Column("ClassId").IsEqualTo(Id)) == null)
            {
                foreach (DbStyle s in DOLDB<DbStyle>.SelectObjects(DB.Column("ClassId").IsEqualTo((int) eCharacterClass.Armsman).And(DB.Column("SpecKeyName").IsEqualTo("Two Handed"))).OrderBy(s => s.ID))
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
                foreach (string key in DOLDB<DbClassXRealmAbility>.SelectObjects(DB.Column("CharClass").IsEqualTo((int) eCharacterClass.Armsman)).Select(r => r.AbilityKey).Distinct().ToList())
                    n += Add(new DbClassXRealmAbility { CharClass = Id, AbilityKey = key });
            if (DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo(Id)) == null)
                foreach (int race in new[] { (int) eRace.Briton, (int) eRace.Avalonian, (int) eRace.Saracen })
                {
                    // where an Armsman of that race starts
                    StartupLocation from = DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo((int) eCharacterClass.Armsman).And(DB.Column("RaceID").IsEqualTo(race)));
                    if (from != null)
                        n += Add(new StartupLocation
                        {
                            XPos = from.XPos, YPos = from.YPos, ZPos = from.ZPos, Heading = from.Heading, Region = from.Region, MinVersion = from.MinVersion,
                            RealmID = from.RealmID, RaceID = race, ClassID = Id, ClientRegionID = from.ClientRegionID,
                        });
                }
            if (DOLDB<StarterEquipment>.SelectObject(DB.Column("Class").IsEqualTo(Id + ";")) == null)
                foreach (string item in new[] { "bronze_two_handed_sword", "bronze_studded_helm", "bronze_studded_vest", "bronze_studded_legs", "bronze_studded_arms", "bronze_studded_gauntlets", "bronze_studded_boots" })
                    n += Add(new StarterEquipment { Class = Id + ";", TemplateID = item });
            n += Trainers();
            if (n > 0)
                log.Info($"The Caliburn: {n} rows written");
        }

        /// <summary>One near a Paladin trainer in three towns and in Camelot.</summary>
        private static int Trainers()
        {
            int n = 0;
            foreach (var (who, id, name, region, model, turn, far) in new[]
            {
                ("Lord Adribard", "caliburn_trainer_prydwen", "Accolon", 1, 28, 620, 150),
                ("Sir Caewel", "caliburn_trainer_snowdonia", "Morwen", 1, 38, 620, 150),
                ("Lord Ulfwych", "caliburn_trainer_hadrian", "Pelleas", 1, 74, 3072, 90),
                ("Lord Prydwen", "caliburn_trainer_camelot", "Vivian", 10, 66, 1024, 80),
            })
            {
                if (GameServer.Database.FindObjectByKey<DbMob>(id) != null)
                    continue;
                DbMob m = DOLDB<DbMob>.SelectObjects(DB.Column("Name").IsEqualTo(who)).FirstOrDefault(x => x.Region == region && x.Guild == "Paladin Trainer");
                if (m == null)
                    continue;
                // a step or two from the Paladins' trainer, where the floor is clear
                double way = (m.Heading + turn) % 4096 * Math.PI / 2048;
                var t = new DbMob
                {
                    ObjectId = id, ClassType = "DOL.GS.Trainer.CaliburnTrainer", Name = name, Guild = "Caliburn Trainer", X = m.X - (int) (Math.Sin(way) * far), Y = m.Y + (int) (Math.Cos(way) * far), Z = m.Z,
                    Speed = m.Speed, Heading = m.Heading, Region = m.Region, Model = (ushort) model, Size = 50, Level = m.Level, Realm = m.Realm,
                    EquipmentTemplateID = m.EquipmentTemplateID, NPCTemplateID = -1, Flags = m.Flags, RespawnInterval = m.RespawnInterval,
                    MeleeDamageType = m.MeleeDamageType, VisibleWeaponSlots = m.VisibleWeaponSlots, PackageID = "Caliburn",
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
