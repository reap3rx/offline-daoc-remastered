using System;
using System.Linq;
using DOL.Database;
using DOL.GS.GameEvents;

namespace DOL.GS.DatabaseUpdate
{
    /// <summary>
    /// The King / Queen (class 64) made over into the Banneret (Ryan, 25 Dec 2026: "I think it should replace the King"). A King
    /// of any level goes on as a Banneret with the same lines: Slash, Parry, Fealty (his knight and his court) and Majesty, now
    /// called Command (his decrees). The old spell lines are kept in the database but no class has them any more. Runs in every
    /// world at every start and changes only what is still the King's.
    /// </summary>
    [DatabaseUpdate]
    public class BanneretUpdate : IDatabaseUpdater
    {
        private const int Id = (int) eCharacterClass.King;
        private const string Retired = "Retired King";
        private static readonly Logging.Logger log = Logging.LoggerManager.Create(typeof(BanneretUpdate));

        public void Update()
        {
            int n = 0;
            foreach (string old in new[] { "Royal Bearing", "Royal Decrees", "Oaths of Fealty" })
                foreach (DbSpellLine l in DOLDB<DbSpellLine>.SelectObjects(DB.Column("KeyName").IsEqualTo(old)))
                    if (l.Spec != Retired)
                    {
                        l.Spec = Retired;                               // (a hint for no class would still show them)
                        n += Save(l);
                    }
            foreach (var (key, name, spec) in new[] { (Banneret.CourtLine, "Fealty", Banneret.Court), (Banneret.CommandLine, "Command", Banneret.Command) })
                if (DOLDB<DbSpellLine>.SelectObject(DB.Column("KeyName").IsEqualTo(key)) == null)
                    n += Add(new DbSpellLine { KeyName = key, Name = name, Spec = spec, IsBaseLine = false, ClassIDHint = Id });
            foreach (var (key, name, about) in new[]
            {
                ("KingCareer", "Banneret Career", "Banneret class career."),
                (Banneret.Court, "Fealty", "The knight sworn to you, and the court that comes when you call."),
                (Banneret.Command, "Command", "Decrees that strengthen everyone who fights beside you."),
            })
                if (DOLDB<DbSpecialization>.SelectObject(DB.Column("KeyName").IsEqualTo(key)) is DbSpecialization s && s.Name != name)
                {
                    s.Name = name;
                    s.Description = about;
                    n += Save(s);
                }
            // an average fighter alone: three ranks of evade, not seven, and none of a light tank's
            foreach (DbSpecXAbility a in DOLDB<DbSpecXAbility>.SelectObjects(DB.Column("Spec").IsEqualTo("KingCareer").And(DB.Column("AbilityKey").IsEqualTo("Evade"))).ToList())
            {
                if (a.AbilityLevel > 3)
                {
                    GameServer.Database.DeleteObject(a);
                    n++;
                }
                else if (a.SpecLevel != EvadeAt[a.AbilityLevel - 1])
                {
                    a.SpecLevel = EvadeAt[a.AbilityLevel - 1];
                    n += Save(a);
                }
            }
            foreach (DbClassXSpecialization x in DOLDB<DbClassXSpecialization>.SelectObjects(DB.Column("ClassID").IsEqualTo(Id).And(DB.Column("SpecKeyName").IsEqualTo("LightTankCareer"))).ToList())
            {
                GameServer.Database.DeleteObject(x);
                n++;
            }
            foreach (DbMob m in DOLDB<DbMob>.SelectObjects(DB.Column("ClassType").IsEqualTo("DOL.GS.Trainer.KingTrainer")))
                if (m.Guild != "Banneret Trainer")
                {
                    m.Guild = "Banneret Trainer";
                    if (m.Name == "Herald of the Crown")
                        m.Name = m.Region == 10 ? "Dame Lynette" : m.X > 520000 ? "Sir Lamorak" : "Sir Dinadan";
                    n += Save(m);
                }
            // a Highlander may lead too: where an Armsman of theirs starts
            if (DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo(Id).And(DB.Column("RaceID").IsEqualTo((int) eRace.Highlander))) == null &&
                DOLDB<StartupLocation>.SelectObject(DB.Column("ClassID").IsEqualTo((int) eCharacterClass.Armsman).And(DB.Column("RaceID").IsEqualTo((int) eRace.Highlander))) is StartupLocation from)
                n += Add(new StartupLocation
                {
                    XPos = from.XPos, YPos = from.YPos, ZPos = from.ZPos, Heading = from.Heading, Region = from.Region, MinVersion = from.MinVersion,
                    RealmID = from.RealmID, RaceID = (int) eRace.Highlander, ClassID = Id, ClientRegionID = from.ClientRegionID,
                });
            if (n > 0)
                log.Info($"The Banneret: {n} rows written");
        }

        private static readonly int[] EvadeAt = { 5, 18, 32 };

        private static int Save(DataObject o) => GameServer.Database.SaveObject(o) ? 1 : 0;

        private static int Add(DataObject o)
        {
            o.AllowAdd = true;   // (the tables of skills refuse new rows otherwise)
            return GameServer.Database.AddObject(o) ? 1 : 0;
        }
    }
}
