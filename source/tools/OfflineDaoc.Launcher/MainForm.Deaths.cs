using System.Data.SQLite;
using System.Globalization;

namespace OfflineDaoc.Launcher;

/// <summary>
/// The Deaths page (owner 2026-12-14), shown in the Hardcore world only: the fallen, newest first, read from the active
/// database's hardcore_fallen table (the server's DbHardcoreFallen: world\Hardcore.cs). Read-only; read when the page is
/// shown and with every refresh while the Hardcore world is in play. A world without the table (not yet started, or an
/// older server) just says nobody has fallen yet.
/// </summary>
internal sealed partial class MainForm
{
    private readonly DataGridView _deathsGrid = new();
    private readonly BindingSource _deathsSource = new();
    private readonly ComboBox _deathsKind = new DarkComboBox { Width = 130 };
    private readonly ComboBox _deathsRealm = new DarkComboBox { Width = 130 };
    private readonly TextBox _deathsSearch = new() { PlaceholderText = "Search name, class, cause or place", Width = 280 };
    private readonly Label _deathsSummary = new()
    {
        AutoSize = true,
        Dock = DockStyle.Fill,
        ForeColor = DaocTheme.Parchment,
        Font = new Font(DaocTheme.Serif, 9f, FontStyle.Italic),
        Margin = new Padding(0, 0, 0, 8),
        Text = "The fallen of the Hardcore world.",
    };
    private List<FallenRow> _fallen = [];
    private bool _readingDeaths;
    private string _deathsNote = string.Empty;

    private Control BuildDeathsPanel()
    {
        var layout = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 3, Padding = new Padding(10, 8, 10, 10), BackColor = DaocTheme.Panel };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));

        var toolbar = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            WrapContents = true,
            BackColor = Color.Transparent,
            Margin = new Padding(0, 0, 0, 6),
        };
        _deathsKind.Items.AddRange(["Everyone", "Players", "Bots"]);
        _deathsKind.SelectedIndex = 0;
        _deathsRealm.Items.AddRange(["All realms", "Albion", "Midgard", "Hibernia"]);
        _deathsRealm.SelectedIndex = 0;
        StyleInput(_deathsKind);
        StyleInput(_deathsRealm);
        StyleInput(_deathsSearch);
        _deathsKind.SelectedIndexChanged += (_, _) => RenderDeaths();
        _deathsRealm.SelectedIndexChanged += (_, _) => RenderDeaths();
        _deathsSearch.TextChanged += (_, _) => RenderDeaths();
        _deathsSearch.KeyDown += (_, e) =>
        {
            if (e.KeyCode == Keys.Escape) { _deathsSearch.Clear(); e.SuppressKeyPress = true; }
        };
        toolbar.Controls.Add(_deathsKind);
        toolbar.Controls.Add(_deathsRealm);
        toolbar.Controls.Add(_deathsSearch);
        layout.Controls.Add(toolbar, 0, 0);
        layout.Controls.Add(_deathsSummary, 0, 1);

        ThemeGrid.Apply(_deathsGrid);
        _deathsGrid.DataSource = _deathsSource;
        _deathsGrid.Columns.Add(ThemeGrid.Column("Died", "Died", 135, DataGridViewAutoSizeColumnMode.Fill));
        _deathsGrid.Columns.Add(ThemeGrid.Column("Name", "Name", 120, DataGridViewAutoSizeColumnMode.Fill));
        _deathsGrid.Columns.Add(ThemeGrid.Column("Realm", "Realm", 72, DataGridViewAutoSizeColumnMode.Fill));
        _deathsGrid.Columns.Add(ThemeGrid.Column("Class", "Class", 130, DataGridViewAutoSizeColumnMode.Fill));
        _deathsGrid.Columns.Add(ThemeGrid.Column("Lvl", "Level", 40, DataGridViewAutoSizeColumnMode.Fill));
        _deathsGrid.Columns.Add(ThemeGrid.Column("RR", "Rank", 40, DataGridViewAutoSizeColumnMode.Fill));
        _deathsGrid.Columns.Add(ThemeGrid.Column("Title", "Title", 105, DataGridViewAutoSizeColumnMode.Fill));
        _deathsGrid.Columns.Add(ThemeGrid.Column("Cause", "Cause", 190, DataGridViewAutoSizeColumnMode.Fill));
        _deathsGrid.Columns.Add(ThemeGrid.Column("Place", "Place", 130, DataGridViewAutoSizeColumnMode.Fill));
        _deathsGrid.Columns.Add(ThemeGrid.Column("Lived", "Lived", 72, DataGridViewAutoSizeColumnMode.Fill));
        _deathsGrid.Columns.Add(ThemeGrid.Column("Who", "Kind", 120, DataGridViewAutoSizeColumnMode.Fill));
        foreach (DataGridViewColumn column in _deathsGrid.Columns)
            column.SortMode = DataGridViewColumnSortMode.NotSortable;      // (always newest first)
        _deathsGrid.CellFormatting += (_, e) =>
        {
            if (e.RowIndex < 0 || e.ColumnIndex < 0 || e.CellStyle == null || _deathsGrid.Rows[e.RowIndex].DataBoundItem is not FallenRow row)
                return;
            string property = _deathsGrid.Columns[e.ColumnIndex].DataPropertyName;
            if (property == "Realm")
                e.CellStyle.ForeColor = DaocTheme.RealmText(row.Realm);
            else if (property == "Name" && row.IsPlayer)
                e.CellStyle.ForeColor = DaocTheme.GoldLight;
            else if (property == "Cause" && row.Rvr)
                e.CellStyle.ForeColor = DaocTheme.CrimsonLight;
        };
        layout.Controls.Add(_deathsGrid, 0, 2);
        return layout;
    }

    private async Task RefreshDeathsAsync()
    {
        if (_readingDeaths || !HardcoreActive)
            return;
        _readingDeaths = true;
        try
        {
            string database = _database;
            (List<FallenRow> rows, string note) = await Task.Run(() => ReadFallen(database));
            _fallen = rows;
            _deathsNote = note;
            RenderDeaths();
        }
        catch (Exception exception)
        {
            _deathsNote = "The graveyard could not be read: " + exception.Message;
            RenderDeaths();
        }
        finally
        {
            _readingDeaths = false;
        }
    }

    /// <summary>The fallen, newest first (a death undone with /bs is left out). A missing table: none, with a note.</summary>
    private static (List<FallenRow> Rows, string Note) ReadFallen(string database)
    {
        var rows = new List<FallenRow>();
        if (!File.Exists(database))
            return (rows, "There is no game database yet.");
        using var connection = new SQLiteConnection($"Data Source={database};Version=3;Read Only=True;Pooling=False;Default Timeout=5");
        connection.Open();
        if (!TableExists(connection, "hardcore_fallen"))
            return (rows, "Nobody has fallen yet - the graveyard is made the first time the Hardcore world runs.");

        var columns = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        using (var info = connection.CreateCommand())
        {
            info.CommandText = "PRAGMA table_info(hardcore_fallen)";
            using var reader = info.ExecuteReader();
            while (reader.Read())
                columns.Add(reader.GetString(1));
        }
        string Column(string name, string fallback) => columns.Contains(name) ? $"\"{name}\"" : fallback;
        string undone = columns.Contains("Undone") ? "WHERE COALESCE(\"Undone\", 0) = 0" : string.Empty;
        string order = columns.Contains("Died") ? "ORDER BY \"Died\" DESC" : columns.Contains("FallenId") ? "ORDER BY \"FallenId\" DESC" : string.Empty;
        using var command = connection.CreateCommand();
        command.CommandText = $"""
            SELECT {Column("Died", "NULL")}, {Column("Created", "NULL")}, {Column("Name", "''")}, {Column("Realm", "0")},
                   {Column("RaceName", "''")}, {Column("ClassName", "''")}, {Column("Level", "0")}, {Column("RealmRank", "0")},
                   {Column("Title", "''")}, {Column("Cause", "''")}, {Column("Place", "''")}, {Column("IsPlayer", "0")},
                   {Column("Owner", "''")}, {Column("CharacterId", "''")}, {Column("Rvr", "0")}
            FROM hardcore_fallen {undone} {order} LIMIT 10000
            """;
        using (var reader = command.ExecuteReader())
        {
            while (reader.Read())
            {
                rows.Add(new FallenRow(
                    DateValue(reader.GetValue(0)), DateValue(reader.GetValue(1)), TextValue(reader.GetValue(2)),
                    RealmName((int)IntValue(reader.GetValue(3))), TextValue(reader.GetValue(4)), TextValue(reader.GetValue(5)),
                    (int)IntValue(reader.GetValue(6)), (int)IntValue(reader.GetValue(7)), TextValue(reader.GetValue(8)),
                    TextValue(reader.GetValue(9)), TextValue(reader.GetValue(10)), IntValue(reader.GetValue(11)) != 0,
                    TextValue(reader.GetValue(12)), TextValue(reader.GetValue(13)), IntValue(reader.GetValue(14)) != 0));
            }
        }
        return (rows, rows.Count == 0 ? "Nobody has fallen yet." : string.Empty);
    }

    private static string TextValue(object value) => value is null or DBNull ? string.Empty : Convert.ToString(value, CultureInfo.InvariantCulture) ?? string.Empty;

    private static long IntValue(object value)
    {
        switch (value)
        {
            case null or DBNull:
                return 0;
            case bool flag:
                return flag ? 1 : 0;
            case string text:
                if (bool.TryParse(text, out bool parsed)) return parsed ? 1 : 0;
                return long.TryParse(text, NumberStyles.Integer, CultureInfo.InvariantCulture, out long number) ? number : 0;
            default:
                try { return Convert.ToInt64(value, CultureInfo.InvariantCulture); }
                catch (Exception) { return 0; }
        }
    }

    /// <summary>The server writes these times in UTC (DateTime.UtcNow), as DATETIME text or a typed value.</summary>
    private static DateTime DateValue(object value)
    {
        DateTime result = value switch
        {
            DateTime time => time,
            string text when DateTime.TryParse(text, CultureInfo.InvariantCulture,
                DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal, out DateTime parsed) => parsed,
            _ => DateTime.MinValue,
        };
        return result == DateTime.MinValue ? result : DateTime.SpecifyKind(result, DateTimeKind.Utc);
    }

    private void RenderDeaths()
    {
        string kind = _deathsKind.SelectedItem?.ToString() ?? "Everyone";
        string realm = _deathsRealm.SelectedItem?.ToString() ?? "All realms";
        string search = _deathsSearch.Text.Trim();
        List<FallenRow> shown = _fallen
            .Where(row => kind == "Everyone" || (kind == "Players") == row.IsPlayer)
            .Where(row => realm == "All realms" || row.Realm == realm)
            .Where(row => search.Length == 0 ||
                $"{row.Name} {row.Class} {row.Title} {row.Cause} {row.Place} {row.Owner}".Contains(search, StringComparison.OrdinalIgnoreCase))
            .OrderByDescending(row => row.DiedUtc)
            .ToList();
        _deathsSource.DataSource = shown;
        _deathsSource.ResetBindings(false);

        if (_fallen.Count == 0)
        {
            _deathsSummary.Text = _deathsNote.Length > 0 ? _deathsNote : "Nobody has fallen yet.";
            return;
        }
        DateTime today = DateTime.Now.Date;
        int fallenToday = _fallen.Count(row => row.DiedUtc != DateTime.MinValue && row.DiedUtc.ToLocalTime().Date == today);
        int players = _fallen.Count(row => row.IsPlayer);
        string byRealm = string.Join("  ·  ", new[] { "Albion", "Midgard", "Hibernia" }
            .Select(name => $"{name} {_fallen.Count(row => row.Realm == name):N0}"));
        _deathsSummary.Text = $"{fallenToday:N0} fallen today  ·  {_fallen.Count:N0} in all ({players:N0} players)  ·  {byRealm}" +
                              (shown.Count != _fallen.Count ? $"  ·  {shown.Count:N0} shown" : string.Empty);
    }

    /// <summary>One of the fallen, as the graveyard remembers them.</summary>
    private sealed record FallenRow(DateTime DiedUtc, DateTime CreatedUtc, string Name, string Realm, string RaceName, string ClassName,
        int Level, int RealmRank, string Title, string Cause, string Place, bool IsPlayer, string Owner, string CharacterId, bool Rvr)
    {
        public string Died => DiedUtc == DateTime.MinValue ? "—" : DiedUtc.ToLocalTime().ToString("g", CultureInfo.CurrentCulture);
        public string Class => $"{RaceName} {ClassName}".Trim();
        public string Rank => RealmRank > 0 ? RealmRank.ToString(CultureInfo.CurrentCulture) : "—";

        /// <summary>How long they lived: days and hours (minutes when under an hour).</summary>
        public string Lived
        {
            get
            {
                if (DiedUtc == DateTime.MinValue || CreatedUtc == DateTime.MinValue)
                    return "—";
                TimeSpan life = DiedUtc - CreatedUtc;
                if (life < TimeSpan.Zero)
                    life = TimeSpan.Zero;
                return life.TotalDays >= 1 ? $"{(int)life.TotalDays}d {life.Hours}h"
                    : life.TotalHours >= 1 ? $"{(int)life.TotalHours}h {life.Minutes}m"
                    : $"{life.Minutes}m";
            }
        }

        public string Kind => IsPlayer ? "Player"
            : (Owner ?? string.Empty).Length > 0 ? $"Companion of {Owner}"
            : (CharacterId ?? string.Empty).Length == 0 ? "Companion"
            : "Bot";
    }
}
