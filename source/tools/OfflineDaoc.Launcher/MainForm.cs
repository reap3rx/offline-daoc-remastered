using System.Data.SQLite;
using System.Diagnostics;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using System.Text.Json;
using DOL.GS;

namespace OfflineDaoc.Launcher;

/// <summary>
/// Dark Age of Camelot Offline - Remastered: the launcher (redesign 2026-12-14, owner: "as few buttons as possible").
///   Header art and title; under it the Standard / Hardcore world strip (MainForm.Worlds.cs); then the tabs:
///   Home (start / stop the server, Enter Realm, the server's state, version and update, cloud save, who is online per
///   realm), Population (one read-only list of who is in the world), Deaths (the Hardcore world's fallen:
///   MainForm.Deaths.cs) and Options (the active world's settings, cloud save and the world reset).
/// Layout is built from table and flow panels in 96-DPI pixels and scaled once by UiScale; pages scroll when the
/// window is smaller than their content.
/// </summary>
internal sealed partial class MainForm : Form
{
    internal const string DisplayVersion = "0.37";
    // Offline DAoC Remastered (owner 2026-11-03: "Let's call it Offline DAoC Remastered Beta v 0.1") - the new client's name
    internal const string BetaVersion = "Beta v0.1";
    // (owner 2026-12-14: the window and header say "Dark Age of Camelot Offline", subtitle "Remastered")
    internal const string GameTitle = "Dark Age of Camelot Offline";
    internal const string GameSubtitle = "Remastered";
    internal const int AutoRefreshMilliseconds = 5 * 60 * 1000;
    internal const int LiveBotSnapshotMaxAgeMilliseconds = 20_000;
    internal const int LiveBotSnapshotWaitMilliseconds = 3_000;
    internal const int ServerReadinessPollMilliseconds = 500;
    // The launcher's own folder. In the 0.36c install the new client's launcher lives in new-client\runtime and
    // runs the SAME server as the original client's launcher (named in server_root.txt), so both clients share one
    // account, one bot roster and one world.
    private readonly string _launcherRoot = AppContext.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar);
    private readonly string _root = ServerRoot();
    private readonly bool _newClient = IsNewClientLauncher();
    private readonly string _database;
    private readonly string _serverDirectory;
    private readonly string _serverExecutable;
    private readonly string _clientDirectory;
    private readonly string _clientConnector;
    private readonly string _logsDirectory;
    private readonly LauncherPrefs _prefs;
    private readonly BindingSource _botSource = new();
    private readonly List<BotRow> _bots = [];

    // Home: the server's state, who is online per realm
    private readonly Label _serverState = CardValue();
    private readonly Label _onlineValue = CardValue();
    private readonly Label _albionValue = CardValue();
    private readonly Label _midgardValue = CardValue();
    private readonly Label _hiberniaValue = CardValue();
    private readonly Label _performanceValue = CardDetail();
    private readonly Label _homeCloudValue = CardValue();
    private readonly Label _homeCloudDetail = CardDetail();
    private readonly Label _homeHint = new()
    {
        AutoSize = true,
        Dock = DockStyle.Fill,
        ForeColor = DaocTheme.Muted,
        Font = new Font(DaocTheme.Serif, 9f, FontStyle.Italic),
        Margin = new Padding(2, 10, 2, 0),
        Text = "Start the server, wait for Enter Realm to light, then step in. The world strip above picks Standard or Hardcore while the server is stopped.",
    };
    private readonly Label _footer = new()
    {
        Dock = DockStyle.Fill,
        ForeColor = DaocTheme.Muted,
        BackColor = DaocTheme.StoneDark,
        Font = new Font(DaocTheme.Serif, 8.25f),
        Padding = new Padding(8, 0, 0, 0),
        TextAlign = ContentAlignment.MiddleLeft,
        AutoEllipsis = true,
    };
    private readonly Label _autoRefreshCountdownCaption = new()
    {
        Dock = DockStyle.Fill,
        ForeColor = DaocTheme.Muted,
        BackColor = DaocTheme.StoneDark,
        Font = new Font(DaocTheme.Serif, 8f),
        Text = "Auto-refresh in",
        TextAlign = ContentAlignment.MiddleRight,
    };
    private readonly Label _autoRefreshCountdownValue = new()
    {
        Dock = DockStyle.Fill,
        ForeColor = DaocTheme.GoldLight,
        BackColor = DaocTheme.StoneDark,
        Font = new Font(DaocTheme.Serif, 8f, FontStyle.Bold),
        Text = "5:00",
        TextAlign = ContentAlignment.MiddleCenter,
    };

    // Population: one read-only list
    private readonly ComboBox _realmFilter = new DarkComboBox { Width = 130 };
    private readonly TextBox _search = new() { PlaceholderText = "Search name, class, zone or activity", Width = 290 };
    private readonly CheckBox _onlineOnly = new ThemeCheckBox
    {
        Text = "Online only",
        AutoSize = true,
        Checked = true,
        Margin = new Padding(6, 4, 6, 0),
        ForeColor = DaocTheme.GoldLight,
        Font = new Font(DaocTheme.Serif, 9f, FontStyle.Bold),
        Cursor = Cursors.Hand,
        AccessibleName = "Show online characters only",
    };
    private readonly Label _populationSummary = new()
    {
        AutoSize = true,
        ForeColor = DaocTheme.Muted,
        Font = new Font(DaocTheme.Serif, 8.75f, FontStyle.Italic),
        Margin = new Padding(10, 6, 0, 0),
    };
    private readonly DataGridView _grid = new();

    // Options: the active world's settings
    private readonly ComboBox _playerXpRate = new DarkComboBox { Width = 130 };
    private readonly ComboBox _botXpRate = new DarkComboBox { Width = 130 };
    private readonly CheckBox _makeMeGm = OptionCheck("Make Me a GM");
    private readonly CheckBox _rvrAnnouncements = OptionCheck("RvR and battleground announcements", true);
    private readonly CheckBox _pveAnnouncements = OptionCheck("PvE realm event announcements", true);
    private readonly CheckBox _explainWorlds = OptionCheck("Explain the worlds before switching", true);
    private readonly Label _optionsHeading = new()
    {
        AutoSize = true,
        Text = "STANDARD WORLD SETTINGS",
        Font = new Font(DaocTheme.Serif, 15f, FontStyle.Bold),
        ForeColor = DaocTheme.GoldLight,
        Margin = new Padding(0, 0, 0, 2),
    };
    private readonly Label _optionsWorldNote = new()
    {
        AutoSize = true,
        Dock = DockStyle.Fill,
        ForeColor = DaocTheme.Parchment,
        Font = new Font(DaocTheme.Serif, 9f, FontStyle.Italic),
        Margin = new Padding(0, 0, 0, 6),
    };
    private readonly Label _xpSettingsStatus = new()
    {
        AutoSize = true,
        Dock = DockStyle.Fill,
        ForeColor = DaocTheme.Muted,
        Font = new Font(DaocTheme.Serif, 9f, FontStyle.Bold | FontStyle.Italic),
        Margin = new Padding(0, 8, 0, 4),
        Text = "Settings are loaded from the saved server settings.",
    };
    private readonly RuneButton _resetServerButton = ActionButton("RESET STANDARD WORLD…", Color.FromArgb(170, 52, 44), "button-reset.png");

    private readonly System.Windows.Forms.Timer _displayClock = new() { Interval = 1000 };
    private readonly System.Windows.Forms.Timer _autoRefresh = new() { Interval = AutoRefreshMilliseconds };
    private readonly System.Windows.Forms.Timer _serverReadinessPoll = new() { Interval = ServerReadinessPollMilliseconds };
    private readonly ToolTip _helpTip = new()
    {
        AutomaticDelay = 250,
        AutoPopDelay = 12_000,
        ReshowDelay = 100,
        ShowAlways = true,
    };

    private readonly FantasyBanner _banner = new() { Dock = DockStyle.Fill, Margin = new Padding(0, 0, 0, 4), Title = GameTitle, Subtitle = GameSubtitle };
    private readonly DaocTabControl _tabs = new() { Dock = DockStyle.Fill, Margin = new Padding(0, 4, 0, 2) };
    private readonly TabPage _homePage = NewPage("Home");
    private readonly TabPage _populationPage = NewPage("Population");
    private readonly TabPage _deathsPage = NewPage("Deaths");
    private readonly TabPage _optionsPage = NewPage("Options");

    private readonly RuneButton _startButton;
    private readonly RuneButton _stopButton;
    private readonly RuneButton _playButton;
    private Process? _serverProcess;
    private RollingServerLog? _serverLog;
    private bool _stoppingServer;
    private bool _refreshing;
    private bool _loadingXpRates;
    private bool _savingXpRates;
    private DateTime _nextAutoRefreshUtc;
    private string _dashboardFooterSummary = string.Empty;
    private string _botSortProperty = "Name";
    private bool _botSortAscending = true;

    public MainForm()
    {
        _database = Path.Combine(_root, "data", "opendaoc.sqlite3.db");
        _serverDirectory = Path.Combine(_root, "server");
        _serverExecutable = Path.Combine(_serverDirectory, "CoreServer.exe");
        if (_newClient)
        {
            // 0.36c: the new client (new-client\godot, run by new-client\tools\godot_net) instead of game.dll
            _clientDirectory = Path.GetFullPath(Path.Combine(_launcherRoot, "..", "godot"));
            _clientConnector = Path.GetFullPath(Path.Combine(_launcherRoot, "..", "tools", "godot_net", NewClientExecutable));
        }
        else
        {
            string officialClientDirectory = Path.Combine(_root, "client-opendaoc", "app");
            _clientDirectory = File.Exists(Path.Combine(officialClientDirectory, "game.dll"))
                ? officialClientDirectory
                : Path.Combine(_root, "client");
            _clientConnector = Path.Combine(_clientDirectory, "connect.exe");
        }
        _logsDirectory = Path.Combine(_root, "logs");
        _prefs = new LauncherPrefs(Path.Combine(_root, "data", "launcher-options.json"));

        Text = $"{GameTitle} — {GameSubtitle}";
        MinimumSize = new Size(900, 640);
        Size = new Size(1100, 760);
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = DaocTheme.Void;
        ForeColor = DaocTheme.Text;
        Font = new Font(DaocTheme.Serif, 9f);
        KeyPreview = true;
        // Built in 96-DPI pixels and scaled once by UiScale (display scaling and text size).
        AutoScaleMode = AutoScaleMode.None;

        var stoneFrame = new StoneSurface { Dock = DockStyle.Fill, Padding = new Padding(9) };
        Controls.Add(stoneFrame);

        var rootLayout = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            RowCount = 4,
            ColumnCount = 1,
            Padding = new Padding(1),
            Margin = new Padding(0),
            BackColor = Color.Transparent,
        };
        rootLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        rootLayout.RowStyles.Add(new RowStyle(SizeType.Absolute, 120));    // the header art and title
        rootLayout.RowStyles.Add(new RowStyle(SizeType.Absolute, 50));     // the world strip
        rootLayout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));     // the tabs
        rootLayout.RowStyles.Add(new RowStyle(SizeType.Absolute, 28));     // the footer
        stoneFrame.Controls.Add(rootLayout);

        _startButton = ActionButton("START SERVER", Color.FromArgb(150, 172, 92), "button-start.png");
        _stopButton = ActionButton("STOP SERVER", Color.FromArgb(190, 84, 70), "button-stop.png");
        _playButton = ActionButton("ENTER REALM", DaocTheme.GoldLight, "button-enter.png");
        foreach (RuneButton hero in new[] { _startButton, _stopButton, _playButton })
            hero.Font = new Font(DaocTheme.Serif, 12.5f, FontStyle.Bold);
        _stopButton.Visible = false;                     // (one of START / STOP shows, as the server's state says)
        _startButton.Click += (_, _) => StartServer();
        _stopButton.Click += async (_, _) => await StopServerAsync();
        _playButton.Click += (_, _) => LaunchClient();
        _resetServerButton.Click += async (_, _) => await ResetServerAsync();
        _resetServerButton.Enabled = false;
        SetUpWorldStrip();                               // (the Standard / Hardcore world - MainForm.Worlds.cs)
        InitRemastered();
        RetireBotGoalsFile();

        rootLayout.Controls.Add(_banner, 0, 0);
        _worldStrip.Margin = new Padding(0, 0, 0, 2);
        rootLayout.Controls.Add(_worldStrip, 0, 1);
        rootLayout.Controls.Add(BuildTabs(), 0, 2);
        rootLayout.Controls.Add(BuildFooter(), 0, 3);

        _realmFilter.Items.AddRange(["All realms", "Albion", "Midgard", "Hibernia"]);
        _realmFilter.SelectedIndex = 0;
        _realmFilter.SelectedIndexChanged += (_, _) => ApplyFilter();
        _search.TextChanged += (_, _) => ApplyFilter();
        _search.KeyDown += (_, e) =>
        {
            if (e.KeyCode == Keys.Escape) { _search.Clear(); e.SuppressKeyPress = true; }
        };
        _onlineOnly.CheckedChanged += (_, _) => ApplyFilter();
        ConfigureXpRateSelector(_playerXpRate);
        ConfigureXpRateSelector(_botXpRate);
        _playerXpRate.SelectedIndexChanged += async (_, _) => await SaveXpRateAsync("xp_rate", _playerXpRate);
        _botXpRate.SelectedIndexChanged += async (_, _) => await SaveXpRateAsync("bot_xp_rate", _botXpRate);
        _makeMeGm.CheckedChanged += async (_, _) => await SaveGmSettingAsync();
        _rvrAnnouncements.CheckedChanged += async (_, _) => await SaveAnnouncementSettingAsync();
        _pveAnnouncements.CheckedChanged += async (_, _) => await SaveAnnouncementSettingAsync();
        _explainWorlds.Checked = !_prefs.SkipWorldExplain;
        _explainWorlds.CheckedChanged += (_, _) => _prefs.SkipWorldExplain = !_explainWorlds.Checked;

        _displayClock.Tick += (_, _) => UpdateAutoRefreshCountdown();
        _autoRefresh.Tick += async (_, _) =>
        {
            ScheduleNextAutoRefresh();
            await RefreshDashboardAsync();
        };
        _serverReadinessPoll.Tick += async (_, _) => await RefreshWhenServerReadyAsync();
        KeyDown += async (_, e) =>
        {
            if (e.KeyCode != Keys.F5)
                return;
            e.Handled = true;
            await RefreshDashboardAsync();               // (F5: read the world now, as the old REFRESH button did)
        };
        Shown += async (_, _) =>
        {
            await RemasteredShownAsync();
            await RefreshDashboardAsync();
            _displayClock.Start();
            ScheduleNextAutoRefresh();
            UpdateAutoRefreshCountdown();
            _autoRefresh.Start();
        };
        FormClosing += async (_, e) =>
        {
            // A world being switched or reset is half moved: closing now could leave it so (and must never let the
            // cloud save send up whatever database happens to sit in the Standard world's place).
            if (_switchingWorld && e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                MessageBox.Show(this, "The world is being changed. Wait until it has finished, then close the launcher.",
                    GameTitle, MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
            // Closing while this launcher's server runs (owner 2026-10-28: a launcher closed in a hurry left
            // CoreServer running with no window, and the next PLAY said the game was already running): offer to stop
            // it properly first - only the launcher can, it holds the server's console.
            if (!_closeAfterServerStop && _serverProcess is { HasExited: false })
            {
                DialogResult answer = MessageBox.Show(this,
                    "The server is still running.\n\nStop it properly before closing? Everyone is saved and the next PLAY starts clean.\n\nYes: stop the server, then close.\nNo: close and leave the server running in the background.\nCancel: keep the launcher open.",
                    "Close " + GameTitle, MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question, MessageBoxDefaultButton.Button1);
                if (answer == DialogResult.Cancel)
                {
                    e.Cancel = true;
                    return;
                }
                if (answer == DialogResult.Yes)
                {
                    e.Cancel = true;
                    await StopServerAsync();
                    if (_serverProcess is { HasExited: false })
                        return;                               // still shutting down: the launcher stays open
                    _closeAfterServerStop = true;
                    Close();
                    return;
                }
            }
            _serverReadinessPoll.Stop();
            _serverLog?.Dispose();
            CloudOnClose();
        };
        UiScale.Apply(this);
        // After scaling: every page was in the tree when UiScale ran; ShowWorld then takes Deaths away in the Standard world.
        ShowWorld();
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _displayClock.Dispose();
            _autoRefresh.Dispose();
            _serverReadinessPoll.Dispose();
            _helpTip.Dispose();
        }
        base.Dispose(disposing);
    }

    /// <summary>The Bot Playstyle settings are retired (owner 2026-12-14: bots use the server's built-in planner): a
    /// bot-goals.json left in the server folder is renamed bot-goals.json.retired, so the server never reads it again.</summary>
    private void RetireBotGoalsFile()
    {
        string path = Path.Combine(_serverDirectory, "bot-goals.json");
        try
        {
            if (File.Exists(path))
                File.Move(path, path + ".retired", true);
        }
        catch (Exception exception)
        {
            _footer.Text = "bot-goals.json could not be retired (" + exception.Message + ").";
        }
    }

    // ---------------------------------------------------------------- layout

    private Control BuildTabs()
    {
        _homePage.Controls.Add(BuildHomePanel());
        _populationPage.Controls.Add(BuildPopulationPanel());
        _deathsPage.Controls.Add(BuildDeathsPanel());          // (MainForm.Deaths.cs; shown in the Hardcore world only)
        _optionsPage.Controls.Add(BuildOptionsPanel());
        _tabs.TabPages.Add(_homePage);
        _tabs.TabPages.Add(_populationPage);
        _tabs.TabPages.Add(_deathsPage);
        _tabs.TabPages.Add(_optionsPage);
        _tabs.SelectedIndexChanged += async (_, _) =>
        {
            if (_tabs.SelectedTab == _populationPage)
                await RefreshDashboardAsync();
            else if (_tabs.SelectedTab == _deathsPage)
                await RefreshDeathsAsync();
        };
        return _tabs;
    }

    private static TabPage NewPage(string text) => new(text)
    {
        BackColor = DaocTheme.Panel,
        ForeColor = DaocTheme.Text,
        Padding = new Padding(0),
        UseVisualStyleBackColor = false,
    };

    /// <summary>A page's scrolling surface: scroll bars appear when the window is smaller than what it holds.</summary>
    private static Panel NewScroller() => new()
    {
        Dock = DockStyle.Fill,
        AutoScroll = true,
        BackColor = DaocTheme.Panel,
        Padding = new Padding(16, 14, 16, 14),
    };

    /// <summary>A one-column stack that grows with what it holds (inside a scroller).</summary>
    private static TableLayoutPanel NewStack(int columns = 1) => new()
    {
        Dock = DockStyle.Top,
        AutoSize = true,
        AutoSizeMode = AutoSizeMode.GrowAndShrink,
        ColumnCount = columns,
        RowCount = 0,
        BackColor = Color.Transparent,
        Margin = new Padding(0),
        Padding = new Padding(0),
    };

    /// <summary>Adds a row to a stack: a fixed height (96-DPI pixels, scaled with the rest) or, with -1, its own height.</summary>
    private static void AddRow(TableLayoutPanel stack, Control control, int height = -1, int column = 0, int span = 1)
    {
        int row = stack.RowCount;
        stack.RowCount = row + 1;
        stack.RowStyles.Add(height < 0 ? new RowStyle(SizeType.AutoSize) : new RowStyle(SizeType.Absolute, height));
        if (height >= 0)
            control.Dock = DockStyle.Fill;
        stack.Controls.Add(control, column, row);
        if (span > 1)
            stack.SetColumnSpan(control, span);
    }

    private Control BuildHomePanel()
    {
        Panel scroller = NewScroller();
        TableLayoutPanel stack = NewStack();
        stack.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));

        // the two big actions: START / STOP SERVER (one at a time) and ENTER REALM
        var actions = new TableLayoutPanel { ColumnCount = 2, RowCount = 1, BackColor = Color.Transparent, Margin = new Padding(0, 0, 0, 10) };
        actions.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50));
        actions.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50));
        actions.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        var serverSlot = new Panel { Dock = DockStyle.Fill, BackColor = Color.Transparent, Margin = new Padding(0, 0, 6, 0) };
        _startButton.Dock = _stopButton.Dock = DockStyle.Fill;
        _startButton.Margin = _stopButton.Margin = new Padding(0);
        serverSlot.Controls.Add(_stopButton);
        serverSlot.Controls.Add(_startButton);
        actions.Controls.Add(serverSlot, 0, 0);
        _playButton.Dock = DockStyle.Fill;
        _playButton.Margin = new Padding(6, 0, 0, 0);
        actions.Controls.Add(_playButton, 1, 0);
        AddRow(stack, actions, 72);

        // status: the server, the game's version, the cloud save
        var cards = new TableLayoutPanel { ColumnCount = 3, RowCount = 1, BackColor = Color.Transparent, Margin = new Padding(0, 0, 0, 10) };
        cards.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 34));
        cards.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33));
        cards.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 33));
        cards.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        _serverState.Text = "—";
        _versionLabel = CardValue();
        _versionLabel.Text = GameVersionText.ToUpperInvariant();     // (InitRemastered has read it; ShowVersion keeps it current)
        _updateButton.AutoSize = true;
        _updateButton.MinimumSize = new Size(150, 30);
        _updateButton.Font = new Font(DaocTheme.Serif, 8.75f, FontStyle.Bold);
        _updateButton.Anchor = AnchorStyles.Left | AnchorStyles.Top;
        _updateButton.Margin = new Padding(0, 2, 0, 0);
        cards.Controls.Add(StatusCard("SERVER", DaocTheme.Iron, _serverState, _performanceValue, new Padding(0, 0, 5, 0)), 0, 0);
        cards.Controls.Add(StatusCard("GAME VERSION", DaocTheme.Gold, _versionLabel, _updateButton, new Padding(5, 0, 5, 0)), 1, 0);
        cards.Controls.Add(StatusCard("CLOUD SAVE", DaocTheme.Gold, _homeCloudValue, _homeCloudDetail, new Padding(5, 0, 0, 0)), 2, 0);
        AddRow(stack, cards, 124);

        // who is online, per realm: the count, the roster, and a bar of each realm's share of everyone online
        AddRow(stack, SectionCaption("THE REALMS"));
        var tiles = new TableLayoutPanel { ColumnCount = 4, RowCount = 1, BackColor = Color.Transparent, Margin = new Padding(0) };
        for (int i = 0; i < 4; i++)
            tiles.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 25));
        tiles.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        tiles.Controls.Add(RealmTile("Albion", _albionValue, DaocTheme.Albion, new Padding(0, 0, 5, 0)), 0, 0);
        tiles.Controls.Add(RealmTile("Midgard", _midgardValue, DaocTheme.Midgard, new Padding(5, 0, 5, 0)), 1, 0);
        tiles.Controls.Add(RealmTile("Hibernia", _hiberniaValue, DaocTheme.Hibernia, new Padding(5, 0, 5, 0)), 2, 0);
        tiles.Controls.Add(RealmTile(AllRealms, _onlineValue, DaocTheme.Gold, new Padding(5, 0, 0, 0)), 3, 0);
        foreach (Label count in new[] { _albionValue, _midgardValue, _hiberniaValue, _onlineValue })
            count.Text = "—";
        AddRow(stack, tiles, 118);
        AddRow(stack, _homeHint);

        scroller.Controls.Add(stack);
        return scroller;
    }

    private static Label SectionCaption(string text) => new()
    {
        AutoSize = true,
        Text = text,
        ForeColor = DaocTheme.Gold,
        Font = new Font(DaocTheme.Serif, 9.5f, FontStyle.Bold),
        Margin = new Padding(0, 4, 0, 6),
    };

    private static Panel StatusCard(string caption, Color accent, Control value, Control detail, Padding margin)
    {
        var panel = new InsetPanel { Dock = DockStyle.Fill, Margin = margin, Padding = new Padding(14, 8, 10, 8), Accent = accent };
        var content = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 3, BackColor = Color.Transparent, Margin = new Padding(0) };
        content.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        content.RowStyles.Add(new RowStyle(SizeType.Absolute, 20));
        content.RowStyles.Add(new RowStyle(SizeType.Absolute, 36));
        content.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        content.Controls.Add(new Label
        {
            Dock = DockStyle.Fill,
            Text = caption,
            ForeColor = DaocTheme.Muted,
            Font = new Font(DaocTheme.Serif, 8.25f, FontStyle.Bold),
            TextAlign = ContentAlignment.MiddleLeft,
            Margin = new Padding(0),
        }, 0, 0);
        value.Dock = DockStyle.Fill;
        value.Margin = new Padding(0);
        content.Controls.Add(value, 0, 1);
        content.Controls.Add(detail, 0, 2);
        panel.Controls.Add(content);
        var accentBar = new Panel { Dock = DockStyle.Left, Width = 3, BackColor = accent };
        panel.Controls.Add(accentBar);
        accentBar.BringToFront();
        return panel;
    }

    private const string AllRealms = "All realms";
    // each realm tile's roster line and share bar (ShowRealmCounts)
    private readonly Dictionary<string, (Label Detail, ShareBar Bar)> _realmTiles = new(StringComparer.Ordinal);

    private Panel RealmTile(string realm, Label value, Color accent, Padding margin)
    {
        var panel = new InsetPanel { Dock = DockStyle.Fill, Margin = margin, Padding = new Padding(14, 8, 10, 8), Accent = accent };
        var content = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 4, BackColor = Color.Transparent, Margin = new Padding(0) };
        content.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        content.RowStyles.Add(new RowStyle(SizeType.Absolute, 20));
        content.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        content.RowStyles.Add(new RowStyle(SizeType.Absolute, 20));
        content.RowStyles.Add(new RowStyle(SizeType.Absolute, 10));
        content.Controls.Add(new Label
        {
            Dock = DockStyle.Fill,
            Text = realm.ToUpperInvariant(),
            ForeColor = realm == AllRealms ? DaocTheme.Muted : DaocTheme.RealmText(realm),
            Font = new Font(DaocTheme.Serif, 8.25f, FontStyle.Bold),
            TextAlign = ContentAlignment.MiddleLeft,
            Margin = new Padding(0),
        }, 0, 0);
        value.Dock = DockStyle.Fill;
        value.Margin = new Padding(0);
        value.Font = new Font(DaocTheme.Serif, 16f, FontStyle.Bold);
        content.Controls.Add(value, 0, 1);
        Label detail = CardDetail();
        detail.TextAlign = ContentAlignment.MiddleLeft;
        detail.Margin = new Padding(0);
        content.Controls.Add(detail, 0, 2);
        var bar = new ShareBar { Dock = DockStyle.Fill, Accent = realm == AllRealms ? DaocTheme.Gold : accent, Margin = new Padding(0, 3, 0, 1) };
        content.Controls.Add(bar, 0, 3);
        _realmTiles[realm] = (detail, bar);
        panel.Controls.Add(content);
        var accentBar = new Panel { Dock = DockStyle.Left, Width = 4, BackColor = accent };
        panel.Controls.Add(accentBar);
        accentBar.BringToFront();
        return panel;
    }

    private Control BuildPopulationPanel()
    {
        var layout = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 2, Padding = new Padding(10, 8, 10, 10), BackColor = DaocTheme.Panel };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        var toolbar = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            WrapContents = true,
            BackColor = Color.Transparent,
            Margin = new Padding(0, 0, 0, 8),
        };
        StyleInput(_realmFilter);
        StyleInput(_search);
        toolbar.Controls.Add(_realmFilter);
        toolbar.Controls.Add(_search);
        toolbar.Controls.Add(_onlineOnly);
        toolbar.Controls.Add(_populationSummary);
        _helpTip.SetToolTip(_onlineOnly, "Show only who is in the world now. Untick to see everyone, including bots who are away.");
        layout.Controls.Add(toolbar, 0, 0);

        ThemeGrid.Apply(_grid);
        _grid.DataSource = _botSource;
        _grid.Columns.Add(ThemeGrid.Column("Name", "Name", 140));
        _grid.Columns.Add(ThemeGrid.Column("Realm", "Realm", 80));
        _grid.Columns.Add(ThemeGrid.Column("Race", "RaceName", 95));
        _grid.Columns.Add(ThemeGrid.Column("Class", "ClassName", 115));
        _grid.Columns.Add(ThemeGrid.Column("Lvl", "Level", 48));
        _grid.Columns.Add(ThemeGrid.Column("Zone", "ZoneName", 150));
        _grid.Columns.Add(ThemeGrid.Column("Doing", "Activity", 220, DataGridViewAutoSizeColumnMode.Fill));
        _grid.Columns.Add(ThemeGrid.Column("Who", "Kind", 95));
        _grid.Columns.Add(ThemeGrid.Column("State", "State", 70));
        _grid.ColumnHeaderMouseClick += (_, eventArgs) => SortBotsByColumn(eventArgs.ColumnIndex);
        _grid.CellFormatting += (_, eventArgs) =>
        {
            if (eventArgs.RowIndex < 0 || eventArgs.ColumnIndex < 0 || eventArgs.CellStyle == null ||
                _grid.Rows[eventArgs.RowIndex].DataBoundItem is not BotRow bot)
                return;
            if (_grid.Columns[eventArgs.ColumnIndex].DataPropertyName == "Realm")
                eventArgs.CellStyle.ForeColor = DaocTheme.RealmText(bot.Realm);
            if (!bot.IsOnline)
            {
                eventArgs.CellStyle.ForeColor = Color.FromArgb(126, 120, 107);
                eventArgs.CellStyle.SelectionForeColor = Color.FromArgb(188, 178, 153);
            }
        };
        layout.Controls.Add(_grid, 0, 1);
        return layout;
    }

    private Control BuildOptionsPanel()
    {
        Panel scroller = NewScroller();
        TableLayoutPanel stack = NewStack(3);
        stack.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 240));
        stack.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 160));
        stack.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));

        AddRow(stack, _optionsHeading, span: 3);
        AddRow(stack, _optionsWorldNote, span: 3);

        AddRow(stack, SectionCaption("EXPERIENCE"), span: 3);
        AddSetting(stack, OptionLabel("Your player XP"), _playerXpRate, "Real player characters only.");
        AddSetting(stack, OptionLabel("Bot XP"), _botXpRate, "Persistent player bots only; companion helpers stay XP-neutral.");

        AddRow(stack, SectionCaption("GAME MASTER"), span: 3);
        AddSetting(stack, _makeMeGm, null, "GM commands and the developer tools (/spawn, /tele, /look, hair fit tuning) from the next server start and Enter Realm.");

        AddRow(stack, SectionCaption("ANNOUNCEMENTS"), span: 3);
        AddSetting(stack, _rvrAnnouncements, null, "Screen and chat announcements to every realm when frontier or battleground keeps and relics fall, or sieges start.");
        AddSetting(stack, _pveAnnouncements, null, "Screen announcements when realm raids form, and to every realm when a final boss (epic dungeons, Summoner's Hall, Darkness Falls) is defeated.");
        AddRow(stack, _xpSettingsStatus, span: 3);

        AddRow(stack, SectionCaption("CLOUD SAVE  ·  GOOGLE DRIVE"), span: 3);
        AddRow(stack, BuildCloudSaveSection(), span: 3);   // (MainForm.Remastered.cs)

        AddRow(stack, SectionCaption("LAUNCHER"), span: 3);
        AddSetting(stack, _explainWorlds, null, "Show what changes before switching between the Standard and Hardcore worlds. A new Hardcore world is always explained first.");

        AddRow(stack, SectionCaption("START THIS WORLD OVER"), span: 3);
        _resetServerButton.AutoSize = true;
        _resetServerButton.MinimumSize = new Size(240, 36);
        _resetServerButton.Anchor = AnchorStyles.Left | AnchorStyles.Top;
        _resetServerButton.Margin = new Padding(0, 2, 12, 4);
        _helpTip.SetToolTip(_resetServerButton, "Asks twice. A copy of the current save is kept in data\\backups.");
        AddRow(stack, _resetServerButton, span: 2);
        stack.Controls.Add(OptionDescription("Every character deleted, every bot back to level 1, the calendar to Year 1. Only the world in play; asks twice first and keeps a backup."),
            2, stack.RowCount - 1);

        scroller.Controls.Add(stack);
        return scroller;
    }

    /// <summary>One setting: a label or check box, its control (or nothing), and a wrapping description.</summary>
    private static void AddSetting(TableLayoutPanel stack, Control first, Control? second, string description)
    {
        int row = stack.RowCount;
        stack.RowCount = row + 1;
        stack.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        first.Anchor = AnchorStyles.Left;
        stack.Controls.Add(first, 0, row);
        if (second == null)
            stack.SetColumnSpan(first, 2);
        else
        {
            second.Anchor = AnchorStyles.Left;
            stack.Controls.Add(second, 1, row);
        }
        stack.Controls.Add(OptionDescription(description), 2, row);
    }

    private static Label OptionLabel(string text) => new()
    {
        AutoSize = true,
        Text = text,
        ForeColor = DaocTheme.Parchment,
        Font = new Font(DaocTheme.Serif, 9.5f, FontStyle.Bold),
        Margin = new Padding(0, 6, 8, 6),
    };

    private static Label OptionDescription(string text) => new()
    {
        AutoSize = true,
        Dock = DockStyle.Fill,                           // (in a table cell: wraps to the column's width)
        Text = text,
        ForeColor = DaocTheme.Muted,
        Font = new Font(DaocTheme.Serif, 9f),
        Margin = new Padding(0, 6, 0, 6),
        TextAlign = ContentAlignment.MiddleLeft,
    };

    private static CheckBox OptionCheck(string text, bool isChecked = false) => new ThemeCheckBox
    {
        Text = text,
        AutoSize = true,
        Checked = isChecked,
        ForeColor = DaocTheme.Parchment,
        Font = new Font(DaocTheme.Serif, 9.5f, FontStyle.Bold),
        Margin = new Padding(0, 6, 8, 6),
        Cursor = Cursors.Hand,
    };

    private static void ConfigureXpRateSelector(ComboBox selector)
    {
        StyleInput(selector);
        selector.Margin = new Padding(0, 4, 8, 4);
        selector.Items.AddRange(new object[]
        {
            new XpRateOption(1, "1×  Original"),
            new XpRateOption(2, "2×"),
            new XpRateOption(3, "3×"),
            new XpRateOption(5, "5×"),
            new XpRateOption(10, "10×"),
        });
    }

    private Control BuildFooter()
    {
        var panel = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            BackColor = DaocTheme.StoneDark,
            ColumnCount = 3,
            RowCount = 1,
            Margin = new Padding(0),
            Padding = new Padding(0),
        };
        panel.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        panel.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 112));
        panel.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 52));
        panel.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        panel.Controls.Add(_footer, 0, 0);
        panel.Controls.Add(_autoRefreshCountdownCaption, 1, 0);
        panel.Controls.Add(_autoRefreshCountdownValue, 2, 0);
        _helpTip.SetToolTip(_autoRefreshCountdownValue, "The launcher reads the world every five minutes. F5 reads it now.");
        return panel;
    }

    private void ScheduleNextAutoRefresh() =>
        _nextAutoRefreshUtc = DateTime.UtcNow.AddMilliseconds(AutoRefreshMilliseconds);

    private void UpdateAutoRefreshCountdown()
    {
        TimeSpan remaining = _nextAutoRefreshUtc == default
            ? TimeSpan.FromMilliseconds(AutoRefreshMilliseconds)
            : _nextAutoRefreshUtc - DateTime.UtcNow;
        string text = FormatAutoRefreshRemaining(remaining);
        if (!string.Equals(_autoRefreshCountdownValue.Text, text, StringComparison.Ordinal))
            _autoRefreshCountdownValue.Text = text;
    }

    internal static string FormatAutoRefreshRemaining(TimeSpan remaining)
    {
        int seconds = Math.Max(0, (int)Math.Ceiling(remaining.TotalSeconds));
        return $"{seconds / 60}:{seconds % 60:00}";
    }

    /// <summary>START SERVER while the server is stopped, STOP SERVER while it runs, starts or stops.</summary>
    private void ShowServerButtons(bool serverUp)
    {
        _startButton.Visible = !serverUp;
        _stopButton.Visible = serverUp;
    }

    // ---------------------------------------------------------------- the world read

    private async Task RefreshDashboardAsync()
    {
        if (_refreshing) return;
        _refreshing = true;
        Dictionary<Button, bool> buttonStates = CaptureAndDisableButtonsForSnapshot();
        bool buttonsRestored = false;
        _footer.Text = "Reading the world…";
        try
        {
            var snapshot = await Task.Run(ReadSnapshot);
            // Restore the pre-refresh baseline while still on the UI thread,
            // then apply the authoritative states from the completed snapshot.
            // No click can be processed between these operations.
            RestoreButtonsAfterSnapshot(buttonStates);
            buttonsRestored = true;
            _bots.Clear();
            _bots.AddRange(snapshot.Bots);
            bool running = snapshot.ServerState.Equals("Running", StringComparison.OrdinalIgnoreCase);
            bool snapshotStarting = snapshot.ServerState.Equals("Starting", StringComparison.OrdinalIgnoreCase);
            string displayedServerState = _stoppingServer
                ? "Stopping…"
                : snapshotStarting
                    ? "Starting…"
                    : snapshot.ServerState;
            _serverState.Text = displayedServerState.ToUpperInvariant();
            _serverState.ForeColor = _stoppingServer
                ? DaocTheme.Danger
                : snapshotStarting
                    ? DaocTheme.Gold
                : running
                    ? DaocTheme.Success
                    : DaocTheme.Muted;
            ShowRealmCounts(snapshot.Bots);
            _performanceValue.Text = running || snapshotStarting
                ? $"Bot AI delay {(snapshot.BotAiDelay is { } delay ? $"{delay.AverageMs:0.0} ms" : "—")}  ·  Memory {snapshot.ServerMemoryMb:0} MB"
                : "The world is resting.";
            _helpTip.SetToolTip(_performanceValue, snapshot.BotAiDelay is { } aiPeak
                ? $"{PerformanceHelp}{Environment.NewLine}Last minute: average {aiPeak.AverageMs:0.0} ms, slowest {aiPeak.PeakMs:N0} ms over {aiPeak.Samples:N0} ticks."
                : $"{PerformanceHelp}{Environment.NewLine}Shown about a minute after the server starts.");
            bool serverUp = _stoppingServer || snapshotStarting || running || _serverProcess is { HasExited: false };
            ShowServerButtons(serverUp);
            _startButton.Enabled = !_switchingWorld && !_savingXpRates && !_stoppingServer && !_cloudBusy && !_cloudBlocked && snapshot.ServerState == "Stopped" && File.Exists(_serverExecutable);
            _stopButton.Enabled = !_stoppingServer && snapshot.ServerState is "Running" or "Starting";
            _playButton.Enabled = !_stoppingServer && !_cloudBusy && running && File.Exists(_clientConnector);
            _resetServerButton.Enabled = snapshot.ServerState == "Stopped" && !_switchingWorld && !_cloudBusy && File.Exists(_database);
            UpdateXpRateControls(snapshot);
            ApplyFilter();
            _dashboardFooterSummary = running
                ? $"{snapshot.Bots.Count(bot => bot.IsOnline):N0} in the world  •  Memory {snapshot.ServerMemoryMb:0} MB  •  Updated {DateTime.Now:T}"
                : $"Server {displayedServerState.ToLowerInvariant()}  •  Updated {DateTime.Now:T}";
            _footer.Text = _dashboardFooterSummary;
            UpdateAutoRefreshCountdown();
        }
        catch (Exception exception)
        {
            _footer.Text = $"Reading the world failed: {exception.Message}";
        }
        finally
        {
            if (!buttonsRestored)
                RestoreButtonsAfterSnapshot(buttonStates);
            _refreshing = false;
        }
        if (HardcoreActive && _tabs.TabPages.Contains(_deathsPage))
            await RefreshDeathsAsync();
    }

    private const string PerformanceHelp = "Average time the server spends on bot and monster AI each game tick, over the last minute. Lower is better. ms means milliseconds; 1,000 ms equals one second.";

    /// <summary>Home's realm tiles: online now, the roster, and the bar - a realm's share of everyone online (the
    /// All realms tile: how much of the whole roster is in the world).</summary>
    private void ShowRealmCounts(IReadOnlyCollection<BotRow> bots)
    {
        int allOnline = bots.Count(bot => bot.IsOnline);
        foreach ((string realm, Label label) in new[] { ("Albion", _albionValue), ("Midgard", _midgardValue), ("Hibernia", _hiberniaValue), (AllRealms, _onlineValue) })
        {
            bool all = realm == AllRealms;
            int online = all ? allOnline : bots.Count(bot => bot.Realm == realm && bot.IsOnline);
            int roster = all ? bots.Count : bots.Count(bot => bot.Realm == realm);
            label.Text = all ? $"{online:N0}" : $"{online:N0} online";
            _helpTip.SetToolTip(label, $"{realm}: {online:N0} in the world now, {roster:N0} in the roster.");
            if (_realmTiles.TryGetValue(realm, out var tile))
            {
                tile.Detail.Text = all ? $"in the world, of {roster:N0}" : $"of {roster:N0} in the roster";
                tile.Bar.Share = all ? (roster == 0 ? 0f : online / (float)roster) : (allOnline == 0 ? 0f : online / (float)allOnline);
            }
        }
    }

    private void ApplyFilter()
    {
        var realm = _realmFilter.SelectedItem?.ToString() ?? "All realms";
        var search = _search.Text.Trim();
        List<BotRow> filtered = _bots.Where(bot =>
            (!_onlineOnly.Checked || bot.IsOnline) &&
            (realm == "All realms" || bot.Realm == realm) &&
            (search.Length == 0 || $"{bot.Name} {bot.Realm} {bot.RaceName} {bot.ClassName} {bot.ZoneName} {bot.Activity} {bot.Kind}".Contains(search, StringComparison.OrdinalIgnoreCase)))
            .ToList();
        _botSource.DataSource = SortBots(filtered).ToList();
        _botSource.ResetBindings(false);
        UpdateBotSortGlyph();
        int online = _bots.Count(bot => bot.IsOnline);
        _populationSummary.Text = $"{filtered.Count:N0} shown  ·  {online:N0} online of {_bots.Count:N0}";
    }

    private void SortBotsByColumn(int columnIndex)
    {
        if (columnIndex < 0 || columnIndex >= _grid.Columns.Count)
            return;

        string property = _grid.Columns[columnIndex].DataPropertyName;
        if (string.IsNullOrWhiteSpace(property))
            return;

        if (_botSortProperty.Equals(property, StringComparison.Ordinal))
            _botSortAscending = !_botSortAscending;
        else
        {
            _botSortProperty = property;
            _botSortAscending = true;
        }

        ApplyFilter();
    }

    private IEnumerable<BotRow> SortBots(IEnumerable<BotRow> bots)
    {
        if (_botSortProperty == "Level")
            return _botSortAscending
                ? bots.OrderBy(bot => bot.Level).ThenBy(bot => bot.Name, StringComparer.OrdinalIgnoreCase)
                : bots.OrderByDescending(bot => bot.Level).ThenBy(bot => bot.Name, StringComparer.OrdinalIgnoreCase);
        Func<BotRow, string> key = _botSortProperty switch
        {
            "Realm" => (BotRow bot) => bot.Realm,
            "RaceName" => (BotRow bot) => bot.RaceName,
            "ClassName" => (BotRow bot) => bot.ClassName,
            "ZoneName" => (BotRow bot) => bot.ZoneName,
            "Activity" => (BotRow bot) => bot.Activity,
            "Kind" => (BotRow bot) => bot.Kind,
            "State" => (BotRow bot) => bot.State,
            _ => (BotRow bot) => bot.Name,
        };
        return _botSortAscending
            ? bots.OrderBy(key, StringComparer.OrdinalIgnoreCase).ThenBy(bot => bot.Name, StringComparer.OrdinalIgnoreCase)
            : bots.OrderByDescending(key, StringComparer.OrdinalIgnoreCase).ThenBy(bot => bot.Name, StringComparer.OrdinalIgnoreCase);
    }

    private void UpdateBotSortGlyph()
    {
        foreach (DataGridViewColumn column in _grid.Columns)
        {
            column.HeaderCell.SortGlyphDirection = column.DataPropertyName.Equals(_botSortProperty, StringComparison.Ordinal)
                ? _botSortAscending ? SortOrder.Ascending : SortOrder.Descending
                : SortOrder.None;
        }
    }

    // ---------------------------------------------------------------- settings (each world's own save)

    private Dictionary<Button, bool> CaptureAndDisableButtonsForSnapshot()
    {
        var states = DescendantControls(this)
            .OfType<Button>()
            .ToDictionary(button => button, button => button.Enabled);
        foreach (Button button in states.Keys)
            button.Enabled = false;
        return states;
    }

    private static void RestoreButtonsAfterSnapshot(IReadOnlyDictionary<Button, bool> states)
    {
        foreach ((Button button, bool enabled) in states)
        {
            if (!button.IsDisposed)
                button.Enabled = enabled;
        }
    }

    private static IEnumerable<Control> DescendantControls(Control root)
    {
        foreach (Control child in root.Controls)
        {
            yield return child;
            foreach (Control descendant in DescendantControls(child))
                yield return descendant;
        }
    }

    private void UpdateXpRateControls(DashboardSnapshot snapshot)
    {
        _loadingXpRates = true;
        try
        {
            SelectXpRate(_playerXpRate, snapshot.PlayerXpRate);
            SelectXpRate(_botXpRate, snapshot.BotXpRate);
            bool editable = snapshot.ServerState == "Stopped" && !_savingXpRates;
            _playerXpRate.Enabled = editable;
            _botXpRate.Enabled = editable;
            _makeMeGm.Checked = snapshot.MakeMeGm;
            _makeMeGm.Enabled = editable;
            _rvrAnnouncements.Checked = snapshot.RvrAnnouncements;
            _rvrAnnouncements.Enabled = editable;
            _pveAnnouncements.Checked = snapshot.PveAnnouncements;
            _pveAnnouncements.Enabled = editable;
            if (_savingXpRates)
            {
                _xpSettingsStatus.ForeColor = DaocTheme.Success;
                return;
            }
            _xpSettingsStatus.Text = editable
                ? "Server stopped — changes are saved for the next startup."
                : "OPTIONS LOCKED — stop the server before changing these settings.";
            _xpSettingsStatus.ForeColor = editable ? DaocTheme.Success : DaocTheme.Muted;
        }
        finally
        {
            _loadingXpRates = false;
        }
    }

    private static void SelectXpRate(ComboBox selector, double rate)
    {
        XpRateOption? match = selector.Items.Cast<XpRateOption>()
            .FirstOrDefault(option => Math.Abs(option.Multiplier - rate) < 0.001);
        if (match == null)
        {
            match = new XpRateOption(rate, $"{rate:0.###}×  Custom");
            selector.Items.Add(match);
        }
        selector.SelectedItem = match;
    }

    private async Task SaveXpRateAsync(string key, ComboBox selector)
    {
        if (_loadingXpRates || _savingXpRates || selector.SelectedItem is not XpRateOption option)
            return;
        if (IsServerRunning() || FindExactServerProcess() is not null)
        {
            MessageBox.Show(this, "Experience rates can only be changed while the server is fully stopped.",
                "Server is running", MessageBoxButtons.OK, MessageBoxIcon.Information);
            await RefreshDashboardAsync();
            return;
        }

        _savingXpRates = true;
        ShowXpRateApplying(option.Label, key == "xp_rate");
        try
        {
            await Task.Run(() => PersistXpRate(key, option.Multiplier));
            _xpSettingsStatus.Text = $"APPLIED {option.Label}. It will be used on the next server startup.";
        }
        catch (Exception exception)
        {
            MessageBox.Show(this, exception.Message, "Unable to save XP rate", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally
        {
            _savingXpRates = false;
            await RefreshDashboardAsync();
        }
    }

    private async Task SaveAnnouncementSettingAsync()
    {
        if (_loadingXpRates || _savingXpRates) return;
        bool rvr = _rvrAnnouncements.Checked;
        bool pve = _pveAnnouncements.Checked;
        if (IsServerRunning() || FindExactServerProcess() is not null)
        {
            MessageBox.Show(this, "Stop the server before changing announcements.", "Server is running");
            await RefreshDashboardAsync();
            return;
        }
        _savingXpRates = true;
        _rvrAnnouncements.Enabled = _pveAnnouncements.Enabled = _makeMeGm.Enabled = _playerXpRate.Enabled = _botXpRate.Enabled = _startButton.Enabled = false;
        _xpSettingsStatus.Text = "APPLYING ANNOUNCEMENT SETTINGS…";
        _xpSettingsStatus.ForeColor = DaocTheme.Success;
        try { await Task.Run(() => PersistAnnouncementSettings(rvr, pve)); }
        catch (Exception ex) { MessageBox.Show(this, ex.Message, "Unable to save announcement setting"); }
        finally { _savingXpRates = false; await RefreshDashboardAsync(); }
    }

    // Two switches (owner 2026-10-07): RvR and battleground, and PvE realm events, both default on. The single
    // game_wide_announcements switch they replace is removed.
    private void PersistAnnouncementSettings(bool rvr, bool pve)
    {
        if (IsServerRunning() || FindExactServerProcess() is not null)
            throw new InvalidOperationException("The server must be fully stopped.");
        if (!File.Exists(_database))
            throw new InvalidOperationException("The prepared world database is missing.");
        using var connection = new SQLiteConnection($"Data Source={_database};Version=3;Pooling=False;Default Timeout=10");
        connection.Open();
        using var transaction = connection.BeginTransaction();
        using var command = connection.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = """
            INSERT INTO ServerProperty (Category, `Key`, Description, DefaultValue, Value, LastTimeRowUpdated, ServerProperty_ID)
            VALUES ('autonomous', @key, @description, 'True', @value, @updated, '')
            ON CONFLICT(`Key`) DO UPDATE SET
                Value=excluded.Value,
                LastTimeRowUpdated=excluded.LastTimeRowUpdated
            """;
        var key = command.Parameters.AddWithValue("@key", "");
        var description = command.Parameters.AddWithValue("@description", "");
        var value = command.Parameters.AddWithValue("@value", "");
        command.Parameters.AddWithValue("@updated", DateTime.UtcNow.ToString("O"));
        foreach (var (name, text, on) in new[]
        {
            ("rvr_battleground_announcements", "RvR and battleground announcements (keeps, relics, sieges), set in the Offline DAoC launcher.", rvr),
            ("pve_realm_event_announcements", "PvE realm event announcements (raids forming, raid final bosses), set in the Offline DAoC launcher.", pve),
        })
        {
            key.Value = name;
            description.Value = text;
            value.Value = on ? "True" : "False";
            command.ExecuteNonQuery();
        }
        using var retire = connection.CreateCommand();
        retire.Transaction = transaction;
        retire.CommandText = "DELETE FROM ServerProperty WHERE `Key`='game_wide_announcements'";
        retire.ExecuteNonQuery();
        transaction.Commit();
    }

    private async Task SaveGmSettingAsync()
    {
        if (_loadingXpRates || _savingXpRates) return;
        bool enabled = _makeMeGm.Checked;
        if (IsServerRunning() || FindExactServerProcess() is not null)
        {
            MessageBox.Show(this, "Stop the server before changing GM access.", "Server is running");
            await RefreshDashboardAsync();
            return;
        }
        _savingXpRates = true;
        _makeMeGm.Enabled = _playerXpRate.Enabled = _botXpRate.Enabled = _startButton.Enabled = false;
        _xpSettingsStatus.Text = "APPLYING GM SETTING…";
        _xpSettingsStatus.ForeColor = DaocTheme.Success;
        try { await Task.Run(() => PersistGmSetting(enabled)); }
        catch (Exception ex) { MessageBox.Show(this, ex.Message, "Unable to save GM setting"); }
        finally { _savingXpRates = false; await RefreshDashboardAsync(); }
    }

    private void PersistGmSetting(bool enabled)
    {
        if (IsServerRunning() || FindExactServerProcess() is not null)
            throw new InvalidOperationException("The server must be fully stopped.");
        string account = ReadCredentials().Account;
        using var connection = new SQLiteConnection($"Data Source={_database};Version=3;Pooling=False;Default Timeout=10");
        connection.Open();
        PersistGmSetting(connection, account, enabled);
    }

    private static void PersistGmSetting(SQLiteConnection connection, string account, bool enabled)
    {
        using var transaction = connection.BeginTransaction();
        using var command = connection.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = "CREATE TABLE IF NOT EXISTS offline_local_options (Key TEXT PRIMARY KEY,Value TEXT NOT NULL)";
        command.ExecuteNonQuery();
        command.CommandText = "INSERT INTO offline_local_options VALUES ('MakeMeGM',@value) ON CONFLICT(Key) DO UPDATE SET Value=excluded.Value";
        command.Parameters.AddWithValue("@value", enabled ? "true" : "false");
        command.ExecuteNonQuery();
        command.CommandText = "UPDATE Account SET PrivLevel=@privilege WHERE Name=@account";
        command.Parameters.AddWithValue("@privilege", enabled ? 2 : 1);
        command.Parameters.AddWithValue("@account", account);
        if (command.ExecuteNonQuery() != 1)
            throw new InvalidOperationException("Your local account must exist before changing GM access. Enter the game once, then stop the server and retry.");
        transaction.Commit();
    }

    private void ShowXpRateApplying(string label, bool playerRate)
    {
        _playerXpRate.Enabled = false;
        _botXpRate.Enabled = false;
        _makeMeGm.Enabled = false;
        _startButton.Enabled = false;
        _xpSettingsStatus.ForeColor = DaocTheme.Success;
        _xpSettingsStatus.Text = $"APPLYING {label} TO {(playerRate ? "YOUR PLAYER XP" : "AUTONOMOUS BOT XP")}…";
    }

    private void PersistXpRate(string key, double multiplier)
    {
        if (key is not ("xp_rate" or "bot_xp_rate") || multiplier is not (1 or 2 or 3 or 5 or 10))
            throw new InvalidOperationException("Unsupported experience-rate selection.");
        if (IsServerRunning() || FindExactServerProcess() is not null)
            throw new InvalidOperationException("The server started before the rate could be saved. Stop it and try again.");
        if (!File.Exists(_database))
            throw new InvalidOperationException("The prepared world database is missing.");

        string stored = multiplier.ToString("0.###", System.Globalization.CultureInfo.InvariantCulture);
        string description = key == "xp_rate"
            ? "Real player character experience rate selected in the Offline DAoC launcher."
            : "Autonomous player-bot experience rate selected in the Offline DAoC launcher.";
        using var connection = new SQLiteConnection($"Data Source={_database};Version=3;Pooling=False;Default Timeout=10");
        connection.Open();
        using var transaction = connection.BeginTransaction();
        using var command = connection.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = """
            INSERT INTO ServerProperty (Category, `Key`, Description, DefaultValue, Value, LastTimeRowUpdated, ServerProperty_ID)
            VALUES ('rates', @key, @description, '1', @value, @updated, '')
            ON CONFLICT(`Key`) DO UPDATE SET
                Value=excluded.Value,
                LastTimeRowUpdated=excluded.LastTimeRowUpdated
            """;
        command.Parameters.AddWithValue("@key", key);
        command.Parameters.AddWithValue("@description", description);
        command.Parameters.AddWithValue("@value", stored);
        command.Parameters.AddWithValue("@updated", DateTime.UtcNow.ToString("O"));
        command.ExecuteNonQuery();
        transaction.Commit();
    }

    private LiveBotSnapshot? RequestLiveBotSnapshot()
    {
        string requestId = Guid.NewGuid().ToString("N");
        string requestPath = Path.Combine(_serverDirectory, "bot-world.request");
        string temporaryPath = requestPath + $".{Environment.ProcessId}.tmp";
        try
        {
            File.WriteAllText(temporaryPath, requestId);
            File.Move(temporaryPath, requestPath, true);
        }
        catch (IOException)
        {
            return null;
        }
        catch (UnauthorizedAccessException)
        {
            return null;
        }
        finally
        {
            try
            {
                if (File.Exists(temporaryPath))
                    File.Delete(temporaryPath);
            }
            catch (IOException)
            {
                // One fixed PID-scoped temporary name is overwritten on the
                // next refresh, so an interrupted cleanup cannot accumulate.
            }
            catch (UnauthorizedAccessException)
            {
            }
        }

        DateTime deadline = DateTime.UtcNow.AddMilliseconds(LiveBotSnapshotWaitMilliseconds);
        do
        {
            LiveBotSnapshot? snapshot = TryReadLiveBotSnapshot();
            if (snapshot?.RequestId == requestId && IsLiveBotSnapshotFresh(snapshot, DateTime.UtcNow))
                return snapshot;
            Thread.Sleep(50);
        }
        while (DateTime.UtcNow < deadline);
        return null;
    }

    private LiveBotSnapshot? TryReadLiveBotSnapshot()
    {
        string path = Path.Combine(_serverDirectory, "bot-world.json");
        if (!File.Exists(path))
            return null;
        try
        {
            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read,
                FileShare.ReadWrite | FileShare.Delete);
            return JsonSerializer.Deserialize<LiveBotSnapshot>(stream,
                new JsonSerializerOptions { PropertyNameCaseInsensitive = true });
        }
        catch (IOException)
        {
            return null;
        }
        catch (JsonException)
        {
            return null;
        }
    }

    private static bool IsLiveBotSnapshotFresh(LiveBotSnapshot? snapshot, DateTime nowUtc)
    {
        if (snapshot?.Running != true || snapshot.Bots == null)
            return false;
        TimeSpan age = nowUtc - snapshot.UpdatedUtc.ToUniversalTime();
        return age >= TimeSpan.FromSeconds(-5) &&
               age <= TimeSpan.FromMilliseconds(LiveBotSnapshotMaxAgeMilliseconds);
    }

    private DashboardSnapshot ReadSnapshot()
    {
        if (!File.Exists(_database)) return new DashboardSnapshot("Not configured", [], 0, null, 1, 1);
        var bots = new List<BotRow>();
        var running = IsServerRunning();
        using var serverProcess = FindExactServerProcess();
        var serverProcessPresent = serverProcess is not null;
        LiveBotSnapshot? liveSnapshot = running ? RequestLiveBotSnapshot() : null;
        bool liveSnapshotIsAuthoritative = IsLiveBotSnapshotFresh(liveSnapshot, DateTime.UtcNow);
        Dictionary<long, LiveBotStatus> liveBots = liveSnapshotIsAuthoritative
            ? liveSnapshot!.Bots.ToDictionary(bot => bot.BotId)
            : [];
        var memoryMb = serverProcessPresent ? serverProcess!.WorkingSet64 / 1024d / 1024d : 0d;
        BotAiDelayReport? botAiDelay = running
            ? BotAiDelayReport.Read(Path.Combine(_serverDirectory, BotAiDelayReport.FileName), DateTime.UtcNow)
            : null;

        using var connection = new SQLiteConnection($"Data Source={_database};Version=3;Read Only=True;Pooling=False;Default Timeout=5");
        connection.Open();
        double playerXpRate = ReadServerRate(connection, "xp_rate", 1);
        double botXpRate = ReadServerRate(connection, "bot_xp_rate", 1);
        static string Str(SQLiteDataReader reader, int index) => reader.IsDBNull(index) ? string.Empty : Convert.ToString(reader.GetValue(index)) ?? string.Empty;
        if (TableExists(connection, "offline_world_bots"))
        {
            using var command = connection.CreateCommand();
            command.CommandText = "SELECT BotId, Name, Realm, RaceName, ClassName, Level, COALESCE(ZoneName, '—'), Activity, CurrentGoal, TargetName, TravelDestination, ObjectiveProgress, IsOnline, IsRetired FROM offline_world_bots ORDER BY Realm, Level DESC, Name";
            using var reader = command.ExecuteReader();
            while (reader.Read())
            {
                if (!reader.IsDBNull(13) && reader.GetBoolean(13))
                    continue;                            // (retired: on its way out of the world)
                long botId = reader.GetInt64(0);
                bool hasLiveStatus = liveBots.TryGetValue(botId, out LiveBotStatus? live);
                bool isOnline = running && (liveSnapshotIsAuthoritative ? hasLiveStatus : !reader.IsDBNull(12) && reader.GetBoolean(12));
                int level = hasLiveStatus ? live!.Level : reader.GetInt32(5);
                string zoneName = hasLiveStatus ? live!.ZoneName ?? string.Empty : Str(reader, 6);
                string rawActivity = hasLiveStatus ? live!.Activity ?? string.Empty : Str(reader, 7);
                string currentGoal = hasLiveStatus ? live!.CurrentGoal ?? string.Empty : Str(reader, 8);
                string targetName = hasLiveStatus ? live!.TargetName ?? string.Empty : Str(reader, 9);
                string destination = hasLiveStatus ? live!.TravelDestination ?? string.Empty : Str(reader, 10);
                string progress = hasLiveStatus ? live!.ObjectiveProgress ?? string.Empty : Str(reader, 11);
                bots.Add(new BotRow(Str(reader, 1), RealmName(reader.GetInt32(2)), Str(reader, 3), Str(reader, 4), level, zoneName,
                    FormatBotActivity(rawActivity, currentGoal, targetName, destination, progress, isOnline), isOnline, false));
            }
        }
        if (TableExists(connection, "bot_profiles"))
        {
            using var command = connection.CreateCommand();
            command.CommandText = "SELECT Name, ClassId, Level, IsActive FROM bot_profiles ORDER BY Name";
            using var reader = command.ExecuteReader();
            while (reader.Read())
            {
                var classInfo = ClassInfo(reader.GetInt32(1));
                bots.Add(new BotRow(reader.GetString(0), classInfo.Realm, "—", classInfo.Name, reader.GetInt32(2), "With owner", "Companion",
                    running && reader.GetBoolean(3), true));
            }
        }

        var serverState = running ? "Running" : serverProcessPresent ? "Starting" : "Stopped";
        bool makeMeGm = false;
        if (TableExists(connection, "offline_local_options"))
        {
            using var gm = connection.CreateCommand();
            gm.CommandText = "SELECT Value FROM offline_local_options WHERE Key='MakeMeGM'";
            makeMeGm = string.Equals(gm.ExecuteScalar()?.ToString(), "true", StringComparison.OrdinalIgnoreCase);
        }
        bool rvrAnnouncements = ReadSwitch(connection, "rvr_battleground_announcements");
        bool pveAnnouncements = ReadSwitch(connection, "pve_realm_event_announcements");
        return new DashboardSnapshot(serverState, bots, memoryMb, botAiDelay, playerXpRate, botXpRate, makeMeGm,
            rvrAnnouncements, pveAnnouncements);
    }

    // Anything but an explicit "false" (including a missing row) reads as on.
    private static bool ReadSwitch(SQLiteConnection connection, string key)
    {
        if (!TableExists(connection, "ServerProperty"))
            return true;
        using var command = connection.CreateCommand();
        command.CommandText = "SELECT Value FROM ServerProperty WHERE `Key`=@key LIMIT 1";
        command.Parameters.AddWithValue("@key", key);
        return !string.Equals(command.ExecuteScalar()?.ToString(), "false", StringComparison.OrdinalIgnoreCase);
    }

    private static double ReadServerRate(SQLiteConnection connection, string key, double fallback)
    {
        if (!TableExists(connection, "ServerProperty"))
            return fallback;
        using var command = connection.CreateCommand();
        command.CommandText = "SELECT Value FROM ServerProperty WHERE `Key`=@key LIMIT 1";
        command.Parameters.AddWithValue("@key", key);
        object? value = command.ExecuteScalar();
        return value != null && double.TryParse(Convert.ToString(value), System.Globalization.NumberStyles.Float,
            System.Globalization.CultureInfo.InvariantCulture, out double parsed) && parsed > 0
            ? parsed
            : fallback;
    }

    // "VERSION 0.35b" with the custom Sluaghbinder class (the default), "VERSION 0.35" in the
    // edition without it, so the label always names the edition that is installed.
    internal static string VersionLabel(bool customClass) =>
        customClass ? $"VERSION {DisplayVersion}b" : $"VERSION {DisplayVersion}";

    private static bool InstalledEditionHasCustomClass(string database)
    {
        if (!File.Exists(database))
            return true;
        try
        {
            using var connection = new SQLiteConnection($"Data Source={database};Version=3;Read Only=True;Pooling=False;Default Timeout=5");
            connection.Open();
            using var transaction = connection.BeginTransaction();
            return SluaghbinderEnabled(connection, transaction);
        }
        catch (SQLiteException)
        {
            return true;
        }
    }

    // Mirrors the server's classes/enable_sluaghbinder property; a missing row means enabled (the "b" edition default).
    private static bool SluaghbinderEnabled(SQLiteConnection connection, SQLiteTransaction transaction)
    {
        using var command = connection.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = "SELECT Value FROM ServerProperty WHERE `Key`='enable_sluaghbinder' LIMIT 1";
        object? value = command.ExecuteScalar();
        return value is not string text || !text.Trim().Equals("false", StringComparison.OrdinalIgnoreCase);
    }

    // ---------------------------------------------------------------- the server

    private void StartServer()
    {
        // The owned process check closes the small window between Process.Start
        // and the TCP listener coming online.  Without it, a second click can
        // start another CoreServer while the first one is still loading the
        // world, and both processes then contend for the same SQLite database.
        if (_switchingWorld || _savingXpRates || _cloudBusy || _cloudBlocked || _serverProcess is { HasExited: false } || IsServerRunning() || FindExactServerProcess() is not null) return;
        RetireBotGoalsFile();                            // (bots use the built-in planner: never a stale bot-goals.json)
        if (!File.Exists(_serverExecutable))
        {
            MessageBox.Show(this, "The compiled server package is missing.", "Cannot start", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }

        var availableGb = AvailableMemoryBytes() / 1024d / 1024d / 1024d;
        if (availableGb < 4 && MessageBox.Show(this,
                $"Only {availableGb:F1} GB of memory is currently available. Close some programs before running a large bot population. Start anyway?",
                "Low available memory", MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes)
        {
            return;
        }

        _startButton.Enabled = false;
        try
        {
            Directory.CreateDirectory(_logsDirectory);
            _serverLog?.Dispose();
            _serverLog = new RollingServerLog(Path.Combine(_logsDirectory, "server-console.log"));
            var startInfo = new ProcessStartInfo(_serverExecutable)
            {
                WorkingDirectory = _serverDirectory,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            UseBundledDotnet(startInfo);
            _serverProcess = new Process { StartInfo = startInfo, EnableRaisingEvents = true };
            _serverProcess.OutputDataReceived += (_, args) => { if (args.Data is not null) _serverLog?.WriteLine(args.Data); };
            _serverProcess.ErrorDataReceived += (_, args) => { if (args.Data is not null) _serverLog?.WriteLine("ERROR: " + args.Data); };
            _serverProcess.Exited += (_, _) => BeginInvoke(async () =>
            {
                _serverReadinessPoll.Stop();
                _stoppingServer = false;
                CloudPushAfterStop();
                await RefreshDashboardAsync();
            });
            _serverProcess.Start();
            ShowStartingState();
            _serverProcess.BeginOutputReadLine();
            _serverProcess.BeginErrorReadLine();

            // Runtime status is dashboard metadata, not a prerequisite for the
            // server.  During startup the server may briefly own SQLite schema
            // and world-load write locks, so a failed status update must never
            // crash the launcher and close CoreServer's redirected stdin.
            TryUpdateRuntimeState("Starting", _serverProcess.Id);
            BeginServerReadinessPolling();
        }
        catch (Exception exception)
        {
            _serverReadinessPoll.Stop();
            _serverProcess?.Dispose();
            _serverProcess = null;
            _startButton.Enabled = true;
            MessageBox.Show(this, exception.Message, "Unable to start server", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally
        {
            _ = RefreshDashboardAsync();
        }
    }

    private void ShowStartingState()
    {
        _serverState.Text = "STARTING…";
        _serverState.ForeColor = DaocTheme.Gold;
        _startButton.Enabled = false;
        _stopButton.Enabled = false;
        _playButton.Enabled = false;
        ShowServerButtons(serverUp: true);
        _footer.Text = "Server is starting — Enter Realm will unlock automatically when it is ready…";
    }

    private bool _closeAfterServerStop;

    private async Task StopServerAsync()
    {
        _serverReadinessPoll.Stop();
        Process? externalProcess = null;
        try
        {
            bool ownsRunningProcess = _serverProcess is { HasExited: false };
            if (!ownsRunningProcess)
                externalProcess = FindExactServerProcess();

            if (!ownsRunningProcess && externalProcess is not null &&
                MessageBox.Show(this, "Gracefully stopping is unavailable because this launcher did not start the process. Force-close this exact local CoreServer process?", "Stop server", MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes)
                return;

            if (!ownsRunningProcess && externalProcess is null)
            {
                _stoppingServer = false;
                TryUpdateRuntimeState("Stopped", null);
                return;
            }

            ShowStoppingState();
            TryUpdateRuntimeState("Stopping", ownsRunningProcess ? _serverProcess!.Id : externalProcess!.Id);

            if (ownsRunningProcess)
            {
                _serverProcess!.StandardInput.WriteLine("exit");
                _serverProcess.StandardInput.Flush();
                if (!await WaitForExitWithinAsync(_serverProcess, 10_000))
                {
                    MessageBox.Show(this, "The server is still shutting down. It has not been force-closed.", "Shutdown pending", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return;
                }
            }
            else
            {
                externalProcess!.Kill(true);
                if (!await WaitForExitWithinAsync(externalProcess, 5_000))
                {
                    MessageBox.Show(this, "The server process has not exited yet.", "Shutdown pending", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return;
                }
            }
            _stoppingServer = false;
            TryUpdateRuntimeState("Stopped", null);
        }
        catch (Exception exception)
        {
            _stoppingServer = false;
            MessageBox.Show(this, exception.Message, "Unable to stop server", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally
        {
            externalProcess?.Dispose();
            await RefreshDashboardAsync();
        }
    }

    private void ShowStoppingState()
    {
        _stoppingServer = true;
        _serverState.Text = "STOPPING…";
        _serverState.ForeColor = DaocTheme.Danger;
        _startButton.Enabled = false;
        _stopButton.Enabled = false;
        _playButton.Enabled = false;
        ShowServerButtons(serverUp: true);
        _footer.Text = "Server is shutting down safely…";
    }

    private static async Task<bool> WaitForExitWithinAsync(Process process, int timeoutMilliseconds)
    {
        if (process.HasExited)
            return true;
        using var timeout = new CancellationTokenSource(timeoutMilliseconds);
        try
        {
            await process.WaitForExitAsync(timeout.Token);
            return true;
        }
        catch (OperationCanceledException)
        {
            return process.HasExited;
        }
    }

    private void LaunchClient()
    {
        if (!IsServerRunning())
        {
            MessageBox.Show(this, "Start the local server first.", "Server stopped", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        if (_newClient)
        {
            LaunchNewClient();
            return;
        }
        if (!File.Exists(_clientConnector) || !File.Exists(Path.Combine(_clientDirectory, "game.dll")))
        {
            MessageBox.Show(this, "The isolated client or connection utility is missing.", "Client not ready", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }

        var credentials = ReadCredentials();
        EnsureBorderlessFullscreen();
        ClientSessionDiagnostics.Prepare(_logsDirectory);
        Process? client = Process.Start(new ProcessStartInfo(_clientConnector)
        {
            WorkingDirectory = _clientDirectory,
            UseShellExecute = false,
            ArgumentList = { "game.dll", "127.0.0.1", credentials.Account, credentials.Password },
        });
        if (client != null)
            ClientSessionDiagnostics.Start(client, _clientDirectory, _logsDirectory);
    }

    internal const string NewClientExecutable = "Godot_v4.7.2-stable_mono_win64.exe";

    // A launcher is the new client's when the new client (..\godot\project.godot) sits beside its folder.
    // A release install is the Remastered launcher even before its game is downloaded (owner 2026-11-11: the first start
    // showed the old "VERSION 0.37b"): update.json beside it says so.
    private static bool IsNewClientLauncher() => IsNewClientFolder(AppContext.BaseDirectory)
        || File.Exists(Path.Combine(AppContext.BaseDirectory, "update.json"));

    internal static bool IsNewClientFolder(string launcherFolder) =>
        File.Exists(Path.Combine(launcherFolder.TrimEnd(Path.DirectorySeparatorChar), "..", "godot", "project.godot"));

    // The server's runtime folder: server_root.txt beside the launcher (a path relative to it, or absolute), else the
    // launcher's own folder. The new client's launcher ships with "..\..\runtime": the original game's runtime.
    private static string ServerRoot() => ServerRootFor(AppContext.BaseDirectory);

    internal static string ServerRootFor(string launcherFolder)
    {
        string here = Path.GetFullPath(launcherFolder).TrimEnd(Path.DirectorySeparatorChar);
        string file = Path.Combine(here, "server_root.txt");
        if (File.Exists(file))
        {
            string line = File.ReadLines(file).Select(l => l.Trim()).FirstOrDefault(l => l.Length > 0 && !l.StartsWith('#')) ?? "";
            if (line.Length > 0)
            {
                string full = Path.GetFullPath(Path.IsPathRooted(line) ? line : Path.Combine(here, line));
                if (Directory.Exists(full))
                    return full.TrimEnd(Path.DirectorySeparatorChar);
            }
        }
        return here;
    }

    // The new client logs in to the shared server with the same local account as the original client.
    private void LaunchNewClient()
    {
        if (!File.Exists(_clientConnector) || !File.Exists(Path.Combine(_clientDirectory, "project.godot")))
        {
            MessageBox.Show(this, "The new client is missing (the new-client\\godot and new-client\\tools folders).", "Client not ready",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }
        var credentials = ReadCredentials();
        string top = Path.GetFullPath(Path.Combine(_launcherRoot, ".."));
        var start = new ProcessStartInfo(_clientConnector)
        {
            WorkingDirectory = top,
            UseShellExecute = false,
            ArgumentList = { "--path", _clientDirectory, "--", "--server=127.0.0.1", $"--account={credentials.Account}", $"--password={credentials.Password}" },
        };
        // Make Me a GM (owner 2026-11-11): the developer tools too - /look, /light, the hair fit tuning in character
        // creation, the Ctrl+F debug keys (the client's BootSettings.dev); /spawn and /tele are GM commands on the server
        if (_makeMeGm.Checked)
            start.ArgumentList.Add("--dev");
        start.ArgumentList.Add("--version=" + GameVersionText);          // (the login screen shows it)
        // On a 0.36 game (classes / enable_sluaghbinder = False) the new client offers the classic classes only.
        if (!InstalledEditionHasCustomClass(_database))
            start.ArgumentList.Add("--custom-class=off");
        // The new client's settings, keybinds, quickbars and logs stay in new-client\save.
        start.Environment["APPDATA"] = Path.Combine(top, "save");
        UseBundledDotnet(start);
        Process.Start(start);
    }

    // The .NET the game and the server run on: the game's bundled runtime (tools\dotnet beside the client folder), else
    // the client's own tools\dotnet - a player needs no .NET of their own (a machine without one: the release).
    private void UseBundledDotnet(ProcessStartInfo start)
    {
        string top = Path.GetFullPath(Path.Combine(_launcherRoot, ".."));
        foreach (string candidate in new[] { Path.Combine(top, "..", "tools", "dotnet"), Path.Combine(top, "tools", "dotnet") })
        {
            string dotnet = Path.GetFullPath(candidate);
            if (!File.Exists(Path.Combine(dotnet, "dotnet.exe")))
                continue;
            start.Environment["DOTNET_ROOT"] = dotnet;
            start.Environment["DOTNET_ROOT_X64"] = dotnet;
            start.Environment["DOTNET_MULTILEVEL_LOOKUP"] = "0";
            start.Environment["PATH"] = dotnet + ";" + Environment.GetEnvironmentVariable("PATH");
            return;
        }
    }

    private (string Account, string Password) ReadCredentials()
    {
        // Each installation gets its own local account on first use; the server
        // creates it on the first Enter Realm (AutoAccountCreation).
        return PortableCredentials.ReadOrCreate(_root);
    }

    // The server process last seen accepting connections on the game port.
    private volatile int _listeningServerPid;

    // Windows' TCP table is not a reliable "is it listening" signal on every PC: on Ryan's it reports the
    // server's live listener as CLOSED / FIN_WAIT_1 / missing for most of a session, so a table-only check
    // flickers between Running and Starting (Enter Realm then says the server is stopped). The table is still
    // the fast path; when it misses, a server process that once accepted a test connection counts as running
    // until it exits, and a server not yet confirmed gets one quick loopback connect.
    private bool IsServerRunning()
    {
        bool inTable = IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners().Any(endpoint => endpoint.Port == 10300);
        int? pid = CurrentServerPid();
        if (pid is null)
        {
            _listeningServerPid = 0;
            return inTable;
        }
        if (inTable || pid == _listeningServerPid)
        {
            _listeningServerPid = pid.Value;
            return true;
        }
        if (!GamePortAcceptsConnections())
            return false;
        _listeningServerPid = pid.Value;
        return true;
    }

    private int? CurrentServerPid()
    {
        try
        {
            if (_serverProcess is { HasExited: false } own)
                return own.Id;
        }
        catch (InvalidOperationException)
        {
        }
        using var external = FindExactServerProcess();
        return external?.Id;
    }

    private static bool GamePortAcceptsConnections()
    {
        try
        {
            using var probe = new System.Net.Sockets.TcpClient();
            var connect = probe.ConnectAsync(System.Net.IPAddress.Loopback, 10300);
            return connect.Wait(500) && probe.Connected;
        }
        catch
        {
            return false;
        }
    }

    private void BeginServerReadinessPolling()
    {
        _serverReadinessPoll.Stop();
        _serverReadinessPoll.Start();
    }

    private async Task RefreshWhenServerReadyAsync()
    {
        bool processExited = _serverProcess is { HasExited: true };
        bool serverReady = IsServerRunning();
        if (!serverReady && !processExited)
            return;

        // Do not stop the probe while another refresh owns the snapshot gate.
        // Its next lightweight tick will perform the one readiness refresh.
        if (_refreshing)
            return;

        await RefreshDashboardAsync();
        // A short SQLite startup lock may make the first snapshot fail. Keep
        // probing until the successful refresh actually enables Enter Realm.
        if (processExited || _playButton.Enabled || !File.Exists(_clientConnector))
            _serverReadinessPoll.Stop();
    }

    private void EnsureBorderlessFullscreen()
    {
        // Use this installation's own client profile (paths.dat settings=), never another copy's preferences.
        string profile = "OfflineDAoC036";
        string pathsFile = Path.Combine(_clientDirectory, "paths.dat");
        if (File.Exists(pathsFile))
        {
            string? value = File.ReadLines(pathsFile).FirstOrDefault(line => line.TrimStart().StartsWith("settings=", StringComparison.OrdinalIgnoreCase));
            if (value != null)
            {
                string candidate = value[(value.IndexOf('=') + 1)..].Trim();
                if (candidate.Length > 0 && candidate.All(c => char.IsLetterOrDigit(c) || c == '_' || c == '-')) profile = candidate;
            }
        }
        var profileDirectory = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "Electronic Arts", "Dark Age of Camelot", profile);
        Directory.CreateDirectory(profileDirectory);
        var path = Path.Combine(profileDirectory, "user.dat");
        var lines = File.Exists(path) ? File.ReadAllLines(path).ToList() : new List<string>();
        var mainIndex = lines.FindIndex(line => line.Trim().Equals("[main]", StringComparison.OrdinalIgnoreCase));
        if (mainIndex < 0)
        {
            if (lines.Count > 0 && lines[^1].Length != 0) lines.Add(string.Empty);
            lines.Add("[main]");
            lines.Add("fullscreen_windowed=1");
        }
        else
        {
            var sectionEnd = lines.FindIndex(mainIndex + 1, line => line.TrimStart().StartsWith('['));
            if (sectionEnd < 0) sectionEnd = lines.Count;
            var settingIndex = -1;
            for (var index = mainIndex + 1; index < sectionEnd; index++)
            {
                if (lines[index].TrimStart().StartsWith("fullscreen_windowed=", StringComparison.OrdinalIgnoreCase))
                {
                    settingIndex = index;
                    break;
                }
            }
            if (settingIndex >= 0) lines[settingIndex] = "fullscreen_windowed=1";
            else lines.Insert(sectionEnd, "fullscreen_windowed=1");
        }
        File.WriteAllLines(path, lines);
    }

    private Process? FindExactServerProcess()
    {
        foreach (var process in Process.GetProcessesByName("CoreServer"))
        {
            try
            {
                if (string.Equals(process.MainModule?.FileName, _serverExecutable, StringComparison.OrdinalIgnoreCase)) return process;
            }
            catch
            {
                process.Dispose();
            }
        }
        return null;
    }

    private bool TryUpdateRuntimeState(string state, int? pid)
    {
        try
        {
            using var connection = new SQLiteConnection($"Data Source={_database};Version=3;Pooling=False;Default Timeout=1");
            connection.Open();
            using var command = connection.CreateCommand();
            command.CommandText = "UPDATE offline_runtime_status SET ServerState=@state, ServerPid=@pid, LastHeartbeatUtc=@now WHERE Id=1";
            command.Parameters.AddWithValue("@state", state);
            command.Parameters.AddWithValue("@pid", pid is null ? DBNull.Value : pid.Value);
            command.Parameters.AddWithValue("@now", DateTime.UtcNow.ToString("O"));
            command.ExecuteNonQuery();
            return true;
        }
        catch (SQLiteException exception) when (exception.ResultCode is SQLiteErrorCode.Busy or SQLiteErrorCode.Locked)
        {
            _footer.Text = "Server state is changing; dashboard status will catch up on refresh.";
            return false;
        }
        catch (Exception exception)
        {
            _footer.Text = $"Server state metadata could not be updated: {exception.Message}";
            return false;
        }
    }

    private static bool TableExists(SQLiteConnection connection, string table)
    {
        using var command = connection.CreateCommand();
        command.CommandText = "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name=@name";
        command.Parameters.AddWithValue("@name", table);
        return Convert.ToInt32(command.ExecuteScalar()) > 0;
    }

    private static bool ColumnExists(SQLiteConnection connection, string table, string column)
    {
        using var command = connection.CreateCommand();
        command.CommandText = $"PRAGMA table_info([{table.Replace("]", "]]", StringComparison.Ordinal)}])";
        using var reader = command.ExecuteReader();
        while (reader.Read())
        {
            if (reader.GetString(1).Equals(column, StringComparison.OrdinalIgnoreCase))
                return true;
        }
        return false;
    }

    private static (string Realm, string Name) ClassInfo(int id) => id switch
    {
        1 => ("Albion", "Paladin"), 2 => ("Albion", "Armsman"), 3 => ("Albion", "Scout"), 4 => ("Albion", "Minstrel"),
        5 => ("Albion", "Theurgist"), 6 => ("Albion", "Cleric"), 7 => ("Albion", "Wizard"), 8 => ("Albion", "Sorcerer"),
        9 => ("Albion", "Infiltrator"), 10 => ("Albion", "Friar"), 11 => ("Albion", "Mercenary"), 12 => ("Albion", "Necromancer"),
        13 => ("Albion", "Cabalist"), 19 => ("Albion", "Reaver"),
        21 => ("Midgard", "Thane"), 22 => ("Midgard", "Warrior"), 23 => ("Midgard", "Shadowblade"), 24 => ("Midgard", "Skald"),
        25 => ("Midgard", "Hunter"), 26 => ("Midgard", "Healer"), 27 => ("Midgard", "Spiritmaster"), 28 => ("Midgard", "Shaman"),
        29 => ("Midgard", "Runemaster"), 30 => ("Midgard", "Bonedancer"), 31 => ("Midgard", "Berserker"), 32 => ("Midgard", "Savage"),
        40 => ("Hibernia", "Eldritch"), 41 => ("Hibernia", "Enchanter"), 42 => ("Hibernia", "Mentalist"), 43 => ("Hibernia", "Blademaster"),
        44 => ("Hibernia", "Hero"), 45 => ("Hibernia", "Champion"), 46 => ("Hibernia", "Warden"), 47 => ("Hibernia", "Druid"),
        48 => ("Hibernia", "Bard"), 49 => ("Hibernia", "Nightshade"), 50 => ("Hibernia", "Ranger"), 55 => ("Hibernia", "Animist"),
        56 => ("Hibernia", "Valewalker"), 63 => ("Hibernia", "Sluaghbinder"), 64 => ("Albion", "Banneret"), 65 => ("Hibernia", "Veilblade"), 66 => ("Hibernia", "Geisbound"), 67 => ("Albion", "Caliburn"), 59 => ("Midgard", "Warlock"), 68 => ("Midgard", "Hammer-Heir"),
        _ => ("Unknown", $"Class {id}"),
    };

    private static string RealmName(int value) => value switch { 1 => "Albion", 2 => "Midgard", 3 => "Hibernia", _ => "Unknown" };
    private static string GenderName(int value) => value switch { 1 => "Male", 2 => "Female", _ => "—" };

    private static string FormatBotActivity(string activity, string goal, string target, string destination, string progress, bool isOnline)
    {
        activity = activity?.Trim() ?? string.Empty;
        goal = goal?.Trim() ?? string.Empty;
        target = target?.Trim() ?? string.Empty;
        destination = destination?.Trim() ?? string.Empty;
        progress = progress?.Trim() ?? string.Empty;

        var details = new List<string>(3);
        if (goal.Length > 0) details.Add(goal);
        if (destination.Length > 0 && !goal.Contains(destination, StringComparison.OrdinalIgnoreCase)) details.Add(destination);
        if (target.Length > 0 && !goal.Contains(target, StringComparison.OrdinalIgnoreCase)) details.Add($"Target: {target}");
        if (progress.Length > 0) details.Add(progress);
        string live = details.Count > 0 ? string.Join(" — ", details) : activity.Length > 0 ? activity : "Choosing next activity";
        if (isOnline && activity.Length > 0 && !live.StartsWith(activity, StringComparison.OrdinalIgnoreCase))
            live = $"{activity}: {live}";
        return isOnline ? live : $"Parked — resumes {live}";
    }

    private static RuneButton ActionButton(string text, Color color, string? art = null) => new()
    {
        Text = text,
        Accent = color,
        ArtName = art,
    };

    private static Label CardValue() => new()
    {
        Text = "0",
        Dock = DockStyle.Fill,
        TextAlign = ContentAlignment.MiddleLeft,
        Font = new Font(DaocTheme.Serif, 15f, FontStyle.Bold),
        ForeColor = DaocTheme.GoldLight,
        AutoEllipsis = true,
        UseMnemonic = false,
    };

    private static Label CardDetail() => new()
    {
        Text = string.Empty,
        Dock = DockStyle.Fill,
        TextAlign = ContentAlignment.TopLeft,
        Font = new Font(DaocTheme.Serif, 8.5f),
        ForeColor = DaocTheme.Muted,
        AutoEllipsis = true,
        UseMnemonic = false,
        Margin = new Padding(0, 2, 0, 0),
    };

    private static void StyleInput(Control input)
    {
        // dark boxes, parchment text (combo boxes are DarkComboBox: owner-drawn, the closed box and arrow too)
        input.BackColor = DaocTheme.StoneDark;
        input.ForeColor = DaocTheme.Parchment;
        input.Font = new Font(DaocTheme.Serif, 9f);
        input.Margin = new Padding(0, 0, 8, 4);
        if (input is TextBox textBox) textBox.BorderStyle = BorderStyle.FixedSingle;
        if (input is ComboBox combo) combo.FlatStyle = FlatStyle.Flat;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    private struct MemoryStatus
    {
        public uint Length;
        public uint MemoryLoad;
        public ulong TotalPhysical;
        public ulong AvailablePhysical;
        public ulong TotalPageFile;
        public ulong AvailablePageFile;
        public ulong TotalVirtual;
        public ulong AvailableVirtual;
        public ulong AvailableExtendedVirtual;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GlobalMemoryStatusEx(ref MemoryStatus status);

    private static ulong AvailableMemoryBytes()
    {
        var status = new MemoryStatus { Length = (uint)Marshal.SizeOf<MemoryStatus>() };
        return GlobalMemoryStatusEx(ref status) ? status.AvailablePhysical : 0;
    }


    /// <summary>One line of the Population list: a player bot or a companion.</summary>
    private sealed record BotRow(string Name, string Realm, string RaceName, string ClassName, int Level, string ZoneName, string Activity,
        bool IsOnline, bool IsCompanion)
    {
        public string Kind => IsCompanion ? "Companion" : "Player bot";
        public string State => IsOnline ? "Online" : "Away";
    }

    private sealed record DashboardSnapshot(string ServerState, List<BotRow> Bots, double ServerMemoryMb, BotAiDelayReport? BotAiDelay,
        double PlayerXpRate, double BotXpRate, bool MakeMeGm = false, bool RvrAnnouncements = true, bool PveAnnouncements = true);

    // The server's bot-world.json (only the fields the Population list shows; the rest of each entry is ignored).
    private sealed record LiveBotStatus(long BotId, int Level, string ZoneName, string Activity,
        string CurrentGoal, string TargetName, string TravelDestination, string ObjectiveProgress);
    private sealed record LiveBotSnapshot(DateTime UpdatedUtc, bool Running, string RequestId, List<LiveBotStatus> Bots);

    private sealed record XpRateOption(double Multiplier, string Label)
    {
        public override string ToString() => Label;
    }
}
