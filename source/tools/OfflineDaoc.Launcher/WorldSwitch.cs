using System.Data.SQLite;

namespace OfflineDaoc.Launcher;

/// <summary>
/// The two worlds' files (owner 2026-11-30, the Hardcore server; the WORLD button: MainForm.Worlds.cs). The world in play
/// keeps its files where the server and the launcher always look - the game database (data\opendaoc.sqlite3.db) and
/// the server's running state in its folder; the other world waits in data\worlds\&lt;name&gt; (its database, and its
/// state under server\). A switch moves the one in play out and the other in, every move undone if a step fails; the
/// first switch to a world that has no files yet makes it fresh from the one put away (make_world_db.py's rules).
/// </summary>
internal static class WorldSwitch
{
    public const string Standard = "standard", Hardcore = "hardcore";
    public const string DbFile = "opendaoc.sqlite3.db";

    // the server's running state, per world (what build_release.py never ships: it belongs to one world's play)
    public static readonly string[] StateFiles =
    [
        "bot-world.json", "rvr-world.json", "dynamic-events-state.json", "realm-event-records.sqlite3", "zone-sieges-state.json",
    ];
    public const string CampaignStatePattern = "*-campaign-state.json";

    // whole tables of someone's progress (source/tools/release/make_world_db.py's CLEAR - keep the two alike)
    public static readonly string[] ProgressTables =
    [
        "Account", "AccountXCrafting", "AccountXCustomParam", "AccountXMoney",
        "DOLCharacters", "DOLCharactersXCustomParam", "DOLCharactersBackup", "DOLCharactersBackupXCustomParam",
        "CharacterXDataQuest", "CharacterXMasterLevel", "CharacterXOneTimeDrop", "PlayerXEffect", "PlayerInfo",
        "Inventory",
        "DBHouseCharsXPerms", "DBHousePermissions", "DBIndoorItem", "DBOutdoorItem", "HouseConsignmentMerchant",
        "househookpointitem",
        "Appeal", "AuditEntry", "BugReport", "Ban", "News", "serverstats", "KeepCaptureLog",
        "offline_world_bots", "offline_world_bot_guild", "offline_bot_commands", "bot_profiles",
        "offline_auction_listings", "offline_auction_escrow", "offline_auction_ledger", "realm_exchange_sales",
        "offline_runtime_status", "offline_local_options",
        "hardcore_lives", "hardcore_fallen", "achievement",
        "FactionAggroLevel", "Quest", "TimeXLevel", "style_unlock", "offline_reputation",
    ];

    /// <summary>The world in play: "standard" unless worlds\active.txt says "hardcore".</summary>
    public static string Active(string worldsDir)
    {
        try
        {
            string f = Path.Combine(worldsDir, "active.txt");
            return File.Exists(f) && string.Equals(File.ReadAllText(f).Trim(), Hardcore, StringComparison.OrdinalIgnoreCase) ? Hardcore : Standard;
        }
        catch
        {
            return Standard;
        }
    }

    public static string Cap(string world) => world == Hardcore ? "Hardcore" : "Standard";

    /// <summary>The world in play put away, the other brought in (or made fresh). True when it was made just now.</summary>
    public static bool Swap(string database, string serverDir, string worldsDir, string from, string to, Action<string> progress)
    {
        string away = Path.Combine(worldsDir, from), back = Path.Combine(worldsDir, to);
        if (File.Exists(Path.Combine(away, DbFile)))
            throw new IOException($"data\\worlds\\{from} already holds a save - it was not overwritten. Move it aside and try again.");
        if (!File.Exists(database))
            throw new IOException("There is no game database to put away.");
        var moves = new List<(string From, string To)>();
        void Move(string a, string b)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(b)!);
            File.Move(a, b);
            moves.Add((a, b));
        }
        bool making = false;
        try
        {
            Checkpoint(database);
            progress($"Putting the {Cap(from)} world away…");
            foreach (string s in new[] { "", "-wal", "-shm" })
                if (File.Exists(database + s))
                    Move(database + s, Path.Combine(away, DbFile + s));
            foreach (string f in StateFilesIn(serverDir))
                Move(f, Path.Combine(away, "server", Path.GetFileName(f)));

            if (File.Exists(Path.Combine(back, DbFile)))
            {
                progress($"Bringing the {Cap(to)} world back…");
                foreach (string s in new[] { "", "-wal", "-shm" })
                    if (File.Exists(Path.Combine(back, DbFile + s)))
                        Move(Path.Combine(back, DbFile + s), database + s);
                string bs = Path.Combine(back, "server");
                if (Directory.Exists(bs))
                    foreach (string f in StateFilesIn(bs))
                        Move(f, Path.Combine(serverDir, Path.GetFileName(f)));
            }
            else
            {
                progress($"Making the {Cap(to)} world: copying the world (a few minutes)…");
                making = true;
                MakeFresh(Path.Combine(away, DbFile), database, to == Hardcore, progress);
            }
            Directory.CreateDirectory(worldsDir);
            File.WriteAllText(Path.Combine(worldsDir, "active.txt"), to);
            return making;
        }
        catch
        {
            if (making)
                foreach (string s in new[] { "", "-wal", "-shm" })
                    try { if (File.Exists(database + s)) File.Delete(database + s); } catch { }
            for (int i = moves.Count - 1; i >= 0; i--)
                try { File.Move(moves[i].To, moves[i].From, true); } catch { /* the caller's message says the world in play */ }
            throw;
        }
    }

    public static IEnumerable<string> StateFilesIn(string dir) =>
        StateFiles.Select(f => Path.Combine(dir, f)).Where(File.Exists)
            .Concat(Directory.Exists(dir) ? Directory.GetFiles(dir, CampaignStatePattern) : []);

    /// <summary>The write-ahead log folded into the database, so the file stands alone.</summary>
    public static void Checkpoint(string db)
    {
        using var c = new SQLiteConnection($"Data Source={db};Version=3;Pooling=False;Default Timeout=30");
        c.Open();
        using var cmd = c.CreateCommand();
        cmd.CommandText = "PRAGMA wal_checkpoint(TRUNCATE);";
        cmd.ExecuteNonQuery();
    }

    /// <summary>A new player's world from this one (make_world_db.py's rules): the world as it is, no one's progress -
    /// no accounts, characters, items, bots, houses' owners, exchange; keeps and relics back with their realms. Marked
    /// Hardcore or not, at Story difficulty.</summary>
    public static void MakeFresh(string source, string target, bool hardcore, Action<string>? progress = null, bool keepOptions = false)
    {
        foreach (string s in new[] { "", "-wal", "-shm" })
            if (File.Exists(target + s))
                File.Delete(target + s);
        using (var s = new SQLiteConnection($"Data Source={source};Version=3;Read Only=True;Pooling=False;Default Timeout=30"))
        using (var d = new SQLiteConnection($"Data Source={target};Version=3;Pooling=False;Default Timeout=30"))
        {
            s.Open();
            d.Open();
            s.BackupDatabase(d, "main", "main", -1, null, 0);
        }
        progress?.Invoke($"Making the {(hardcore ? "Hardcore" : "new")} world: taking everyone's progress out…");
        using var c = new SQLiteConnection($"Data Source={target};Version=3;Pooling=False;Default Timeout=30");
        c.Open();
        var have = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        using (var q = c.CreateCommand())
        {
            q.CommandText = "SELECT name FROM sqlite_master WHERE type='table'";
            using var r = q.ExecuteReader();
            while (r.Read()) have.Add(r.GetString(0));
        }
        void Exec(string sql)
        {
            using var cmd = c.CreateCommand();
            cmd.CommandText = sql;
            cmd.ExecuteNonQuery();
        }
        using (var t = c.BeginTransaction())
        {
            foreach (string table in ProgressTables.Where(have.Contains).Where(t => !(keepOptions && t == "offline_local_options")))
                Exec($"DELETE FROM \"{table}\"");
            if (have.Contains("DBHouse"))
                Exec("UPDATE DBHouse SET OwnerID=NULL, Name=NULL, KeptMoney=0, LastPaid=NULL, GuildHouse=0, GuildName=NULL, HasConsignment=0 " +
                     "WHERE OwnerID IS NOT NULL AND OwnerID<>''");
            if (have.Contains("Keep"))
                Exec("UPDATE Keep SET Realm=OriginalRealm, ClaimedGuildName='' WHERE Realm<>OriginalRealm OR (ClaimedGuildName IS NOT NULL AND ClaimedGuildName<>'')");
            if (have.Contains("Relic"))
                Exec("UPDATE Relic SET Realm=OriginalRealm WHERE Realm<>OriginalRealm");
            if (have.Contains("Guild"))
                Exec("UPDATE Guild SET RealmPoints=0, BountyPoints=0, Bank=0, MeritPoints=0, GuildLevel=0, HaveGuildHouse=0, GuildHouseNumber=0");
            if (have.Contains("ServerProperty"))
                Exec("DELETE FROM ServerProperty WHERE `Key` IN ('hardcore_born') OR `Key` LIKE 'hc_ground_%'");
            t.Commit();
        }
        WriteProperty(c, "hardcore_world", hardcore ? "True" : "False",
            "This world is the Hardcore world: everyone is mortal (made by the launcher's WORLD switch).");
        WriteProperty(c, "world_difficulty", "0", "The world's difficulty: 0 Story, 1 Veteran, 2 Heroic, 3 Legendary (changed at an Oracle).");
        WriteProperty(c, "world_fresh", "1",
            "A brand new world: its first start sets the calendar to noon on the first day of spring, Year 1 (WorldCalendar; owner 2026-11-30).");
        progress?.Invoke($"Making the {(hardcore ? "Hardcore" : "new")} world: tidying the new save…");
        Exec("VACUUM");
        using var check = c.CreateCommand();
        check.CommandText = "PRAGMA quick_check";
        string ok = check.ExecuteScalar() as string ?? "";
        if (!string.Equals(ok, "ok", StringComparison.OrdinalIgnoreCase))
            throw new IOException("the new world's database failed its check (" + ok + ")");
    }

    // ---------------------------------------------------------------- RESET SERVER (MainForm.Worlds.ResetServerAsync)

    public sealed record ResetResult(int Bots, string Backup);

    private sealed record RosterBot(string Name, long Realm, long ClassId, string ClassName, long RaceId, string RaceName, long Gender, string Persona);

    /// <summary>The world in play made new, in place: a copy of the save kept in <paramref name="backupsDir"/> (with the
    /// server's state); then a fresh world from it (as MakeFresh: no one's progress) keeping the launcher's options and
    /// whether it is the Hardcore world, the same bots back at level 1 and not yet arrived, and the calendar at the first
    /// morning of Year 1. Nothing is replaced until the new world is whole.</summary>
    public static ResetResult Reset(string database, string serverDir, string backupsDir, Action<string> progress)
    {
        if (!File.Exists(database))
            throw new IOException("There is no game database to reset.");
        Checkpoint(database);
        Directory.CreateDirectory(backupsDir);
        string stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss");
        string backup = Path.Combine(backupsDir, $"before-reset-{stamp}.db");
        progress("Keeping a copy of the current save…");
        File.Copy(database, backup);
        List<RosterBot> roster = ReadRoster(backup);
        bool hardcore = string.Equals(ReadProperty(backup, "hardcore_world")?.Trim(), "True", StringComparison.OrdinalIgnoreCase);
        string fresh = database + ".fresh";
        try
        {
            MakeFresh(backup, fresh, hardcore, progress, keepOptions: true);
            progress("Bringing the bots back at level 1…");
            InsertRoster(fresh, roster);
            SetYearOne(fresh, serverDir);
        }
        catch
        {
            foreach (string s in new[] { "", "-wal", "-shm", "-journal" })
                try { if (File.Exists(fresh + s)) File.Delete(fresh + s); } catch { }
            throw;
        }
        progress("Putting the fresh world in place…");
        foreach (string s in new[] { "-wal", "-shm" })
            if (File.Exists(database + s))
                File.Delete(database + s);
        File.Move(fresh, database, true);
        string kept = Path.Combine(backupsDir, $"before-reset-{stamp}-server");
        foreach (string f in StateFilesIn(serverDir).ToList())
        {
            Directory.CreateDirectory(kept);
            File.Move(f, Path.Combine(kept, Path.GetFileName(f)), true);
        }
        Prune(backupsDir, 3);
        return new ResetResult(roster.Count, backup);
    }

    private static List<RosterBot> ReadRoster(string db)
    {
        var list = new List<RosterBot>();
        using var c = new SQLiteConnection($"Data Source={db};Version=3;Read Only=True;Pooling=False;Default Timeout=10");
        c.Open();
        using var q = c.CreateCommand();
        q.CommandText = "SELECT Name, Realm, ClassId, ClassName, RaceId, RaceName, Gender, PersonaJson FROM offline_world_bots WHERE IsRetired=0 ORDER BY BotId";
        using var r = q.ExecuteReader();
        while (r.Read())
            list.Add(new RosterBot(r.GetString(0), r.GetInt64(1), r.GetInt64(2), r.IsDBNull(3) ? "" : r.GetString(3), r.GetInt64(4),
                r.IsDBNull(5) ? "" : r.GetString(5), r.GetInt64(6), r.IsDBNull(7) ? "" : r.GetString(7)));
        return list;
    }

    private static string? ReadProperty(string db, string key)
    {
        using var c = new SQLiteConnection($"Data Source={db};Version=3;Read Only=True;Pooling=False;Default Timeout=10");
        c.Open();
        using var q = c.CreateCommand();
        q.CommandText = "SELECT Value FROM ServerProperty WHERE `Key`=@k";
        q.Parameters.AddWithValue("@k", key);
        return q.ExecuteScalar() as string;
    }

    /// <summary>The roster back as newcomers (PopulationRoster.InsertNotYetArrived's row): level 1, not yet arrived.</summary>
    private static void InsertRoster(string db, List<RosterBot> roster)
    {
        using var c = new SQLiteConnection($"Data Source={db};Version=3;Pooling=False;Default Timeout=30");
        c.Open();
        using var t = c.BeginTransaction();
        string now = DateTime.UtcNow.ToString("O");
        foreach (RosterBot b in roster)
        {
            using var insert = c.CreateCommand();
            insert.Transaction = t;
            insert.CommandText = """
                INSERT INTO offline_world_bots
                    (Name, Realm, ClassId, ClassName, RaceId, RaceName, Gender, Level, Experience, RealmPoints,
                     ZoneName, Activity, IsOnline, IsAlive, LastUpdateUtc, MoneyCopper, InventoryRevision,
                     ZoneId, X, Y, Z, RegionId, Health, Mana, Endurance, BindRegionId, BindX, BindY, BindZ,
                     CurrentGoal, ObjectiveProgress, LastMeaningfulProgressUtc, IsRetired,
                     PersonaJson, HasArrived, LastLogoutUtc, SessionEndsUtc, SessionCount)
                VALUES
                    (@name, @realm, @classId, @className, @raceId, @raceName, @gender, 1, 0, 0,
                     '', 'Not yet arrived', 0, 1, @now, 0, 0,
                     0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0,
                     'Not yet arrived', 'Arrives when the starting zones have room', @now, 0,
                     @persona, 0, '', '', 0)
                """;
            insert.Parameters.AddWithValue("@name", b.Name);
            insert.Parameters.AddWithValue("@realm", b.Realm);
            insert.Parameters.AddWithValue("@classId", b.ClassId);
            insert.Parameters.AddWithValue("@className", b.ClassName);
            insert.Parameters.AddWithValue("@raceId", b.RaceId);
            insert.Parameters.AddWithValue("@raceName", b.RaceName);
            insert.Parameters.AddWithValue("@gender", b.Gender);
            insert.Parameters.AddWithValue("@now", now);
            insert.Parameters.AddWithValue("@persona", b.Persona);
            insert.ExecuteNonQuery();
        }
        t.Commit();
    }

    /// <summary>The world's clock (WorldCalendar: ServerProperty world_clock_offset) at noon on the first day of spring,
    /// Year 1 - the calendar's day 78 (WorldCalendar.FirstDay, the equinox; the client shows its year 0 as Year 1).</summary>
    private static void SetYearOne(string db, string serverDir)
    {
        double epochUnix = 1796014800, epochGameS = 28792800, rate = 27;
        try
        {
            string json = Path.Combine(serverDir, "weather-climates.json");
            if (File.Exists(json))
            {
                using var doc = System.Text.Json.JsonDocument.Parse(File.ReadAllText(json));
                var clock = doc.RootElement.GetProperty("clock");
                epochUnix = clock.GetProperty("epoch_unix").GetDouble();
                epochGameS = clock.GetProperty("epoch_game_s").GetDouble();
                rate = clock.GetProperty("rate").GetDouble();
            }
        }
        catch
        {
            // (the calendar's own numbers, as shipped)
        }
        double now = (DateTime.UtcNow - DateTime.UnixEpoch).TotalSeconds;
        const int FirstDay = 78;                                                    // (WorldCalendar.FirstDay: owner 2026-12-02, spring)
        double offset = epochUnix + (FirstDay * 86400.0 + 12 * 3600.0 - epochGameS) / rate - now;   // (owner 2026-11-30: at noon)
        using var c = new SQLiteConnection($"Data Source={db};Version=3;Pooling=False;Default Timeout=30");
        c.Open();
        WriteProperty(c, "world_clock_offset", offset.ToString("R", System.Globalization.CultureInfo.InvariantCulture),
            "The world clock's offset from the real one, in seconds (WorldCalendar).");
    }

    private static void Prune(string dir, int keep)
    {
        try
        {
            var old = Directory.GetFiles(dir, "before-reset-*.db").OrderByDescending(File.GetCreationTimeUtc).Skip(keep).ToList();
            foreach (string f in old)
            {
                File.Delete(f);
                string server = Path.Combine(dir, Path.GetFileNameWithoutExtension(f) + "-server");
                if (Directory.Exists(server))
                    Directory.Delete(server, true);
            }
        }
        catch
        {
            // (old copies stay - nothing lost)
        }
    }

    private static void WriteProperty(SQLiteConnection c, string key, string value, string description)
    {
        using (var update = c.CreateCommand())
        {
            update.CommandText = "UPDATE ServerProperty SET Value=@v WHERE `Key`=@k";
            update.Parameters.AddWithValue("@k", key);
            update.Parameters.AddWithValue("@v", value);
            if (update.ExecuteNonQuery() > 0)
                return;
        }
        using var insert = c.CreateCommand();
        insert.CommandText = """
            INSERT INTO ServerProperty (Category, `Key`, Description, DefaultValue, Value, LastTimeRowUpdated, ServerProperty_ID)
            VALUES ('world', @k, @d, '', @v, @t, @id)
            """;
        insert.Parameters.AddWithValue("@k", key);
        insert.Parameters.AddWithValue("@d", description);
        insert.Parameters.AddWithValue("@v", value);
        insert.Parameters.AddWithValue("@t", DateTime.UtcNow.ToString("yyyy-MM-dd HH:mm:ss"));
        insert.Parameters.AddWithValue("@id", Guid.NewGuid().ToString());
        insert.ExecuteNonQuery();
    }

    /// <summary>How many bots per realm the given world had (a new one gets as many), or the fallback.</summary>
    public static int RosterSize(string db, int fallback)
    {
        try
        {
            using var c = new SQLiteConnection($"Data Source={db};Version=3;Read Only=True;Pooling=False;Default Timeout=10");
            c.Open();
            using var q = c.CreateCommand();
            q.CommandText = "SELECT MAX(n) FROM (SELECT COUNT(*) AS n FROM offline_world_bots WHERE IsRetired=0 GROUP BY Realm)";
            object? v = q.ExecuteScalar();
            int n = v is null or DBNull ? 0 : Convert.ToInt32(v);
            return n >= 100 ? n : fallback;
        }
        catch
        {
            return fallback;
        }
    }
}
