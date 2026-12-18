namespace OfflineDaoc.Launcher;

/// <summary>
/// Two worlds, one install (owner 2026-11-30, the Hardcore server): the Standard world and the Hardcore world, chosen
/// with the world strip under the header (owner 2026-12-14: a torn page, the world in play lit) while the server is
/// stopped. Each world has its own save - the game database, its bot roster, and the server's running state (events,
/// sieges, campaigns, RvR) - so nothing crosses between them. The active world's files sit where the server and this
/// launcher always look (data\opendaoc.sqlite3.db, the server folder); the other world waits in data\worlds\&lt;name&gt;.
/// Switching moves the active world out and the other in; the first switch to Hardcore makes a fresh world from this
/// install's (everyone's progress taken out, the same as a new install's) and rolls its own population. Cloud saves
/// follow the Standard world only.
/// </summary>
internal sealed partial class MainForm
{
    internal const string StandardWorld = WorldSwitch.Standard, HardcoreWorld = WorldSwitch.Hardcore;
    private readonly WorldToggleStrip _worldStrip = new() { Dock = DockStyle.Fill };
    private bool _switchingWorld;

    private string WorldsDirectory => Path.Combine(_root, "data", "worlds");
    private string ActiveWorldFile => Path.Combine(WorldsDirectory, "active.txt");

    /// <summary>The world in play: "standard" unless data\worlds\active.txt says "hardcore".</summary>
    internal string ActiveWorld
    {
        get
        {
            try
            {
                return File.Exists(ActiveWorldFile) &&
                       string.Equals(File.ReadAllText(ActiveWorldFile).Trim(), HardcoreWorld, StringComparison.OrdinalIgnoreCase)
                    ? HardcoreWorld
                    : StandardWorld;
            }
            catch
            {
                return StandardWorld;
            }
        }
    }

    internal bool HardcoreActive => ActiveWorld == HardcoreWorld;

    private void SetUpWorldStrip()
    {
        _worldStrip.WorldRequested += async (_, hardcore) => await SwitchWorldAsync(hardcore ? HardcoreWorld : StandardWorld);
        _helpTip.SetToolTip(_worldStrip, "The world in play is lit. Click the other half to switch (the server must be stopped).");
    }

    private void ShowWorld() => ShowWorld(HardcoreActive);

    /// <summary>Everything that says which world is in play: the strip, the header art, the Options heading, the reset
    /// button and the Deaths page (Hardcore only).</summary>
    private void ShowWorld(bool hardcore)
    {
        _worldStrip.Hardcore = hardcore;
        _banner.Hardcore = hardcore;
        string name = hardcore ? "HARDCORE" : "STANDARD";
        _optionsHeading.Text = $"{name} WORLD SETTINGS";
        _optionsHeading.ForeColor = hardcore ? DaocTheme.CrimsonLight : DaocTheme.GoldLight;
        _optionsWorldNote.Text = hardcore
            ? "These belong to the Hardcore world's own save. The Standard world keeps its own. Change them while the server is stopped."
            : "These belong to the Standard world's own save. The Hardcore world keeps its own. Change them while the server is stopped.";
        _resetServerButton.Text = $"RESET {name} WORLD…";
        _resetServerButton.Accent = hardcore ? DaocTheme.Crimson : Color.FromArgb(170, 52, 44);

        bool hasDeaths = _tabs.TabPages.Contains(_deathsPage);
        if (hardcore && !hasDeaths)
            _tabs.TabPages.Insert(Math.Min(2, _tabs.TabPages.Count), _deathsPage);
        else if (!hardcore && hasDeaths)
        {
            if (_tabs.SelectedTab == _deathsPage)
                _tabs.SelectedTab = _homePage;
            _tabs.TabPages.Remove(_deathsPage);
        }
    }

    private bool ServerBusy() =>
        _serverProcess is { HasExited: false } || IsServerRunning() || FindExactServerProcess() is not null || _stoppingServer;

    private async Task SwitchWorldAsync(string to)
    {
        if (_switchingWorld || _updating)
            return;
        string from = ActiveWorld;
        if (from == to)
        {
            ShowWorld();
            return;
        }
        if (ServerBusy())
        {
            MessageBox.Show(this, "Stop the server first. The world can only be changed while it is stopped.", "World", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        if (_cloudBusy)
        {
            MessageBox.Show(this, "Your save is still going to or from Google Drive. Try again when it has finished.", "World", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        bool exists = File.Exists(Path.Combine(WorldsDirectory, to, WorldSwitch.DbFile));
        bool makingHardcore = to == HardcoreWorld && !exists;
        // The explanation, unless the player asked not to see it again - but a new Hardcore world is always explained.
        if (makingHardcore || !_prefs.SkipWorldExplain)
        {
            string cloudNote = _cloud?.Enabled == true ? "\n\nCloud saves cover the Standard world only. The Hardcore world stays on this computer." : "";
            (string heading, string message, string confirm) = to == HardcoreWorld
                ? exists
                    ? ("Switch to the Hardcore world?",
                       "Everyone there is mortal, players and bots alike: a character who dies and isn't brought back in time is gone, and leaves a grave.\n\n" +
                       "Your Standard world is put away just as it is and comes back when you switch again." + cloudNote,
                       "SWITCH TO HARDCORE")
                    : ("Make the Hardcore world?",
                       "It is a separate world with its own characters and its own bot population. Everyone there is mortal, players and bots alike: " +
                       "a character who dies and isn't brought back in time is gone, and leaves a grave.\n\n" +
                       "Your Standard world is put away just as it is and comes back when you switch again. Making the new world takes a few minutes." + cloudNote,
                       "MAKE THE HARDCORE WORLD")
                : ("Switch back to the Standard world?",
                   "The realms as you know them: death is a setback, not an ending. The Hardcore world is put away just as it is and comes back when you switch again.",
                   "SWITCH TO STANDARD");
            using var dialog = new ThemedDialog("World", heading, message, confirm, "CANCEL", offerDoNotShowAgain: true,
                to == HardcoreWorld ? DaocTheme.Crimson : DaocTheme.Gold);
            if (dialog.ShowDialog(this) != DialogResult.OK)
                return;
            if (dialog.DoNotShowAgain)
            {
                _prefs.SkipWorldExplain = true;
                _explainWorlds.Checked = false;
            }
        }

        // From here the switch owns the world: no second switch, no START, no reset, no cloud copy of the Standard
        // world's place until the files are where active.txt says.
        _switchingWorld = true;
        _startButton.Enabled = _resetServerButton.Enabled = false;
        _worldStrip.Enabled = false;
        _worldStrip.BusyText = makingHardcore ? "Making the Hardcore world…" : $"Switching to the {Cap(to)} world…";
        try
        {
            if (from == StandardWorld)
                await CloudReleaseForSwitchAsync();      // (owner 2026-12-02: the cloud save stayed "in use" after a switch)
            _footer.Text = exists || to == StandardWorld ? $"Switching to the {Cap(to)} world…" : "Making the Hardcore world: a fresh copy of the world…";
            bool made = await Task.Run(() => WorldSwitch.Swap(_database, _serverDirectory, WorldsDirectory, from, to, s => BeginInvoke(() => _footer.Text = s)));
            if (made)
            {
                int perRealm = WorldSwitch.RosterSize(Path.Combine(WorldsDirectory, from, WorldSwitch.DbFile), FirstRosterPerRealm);
                _footer.Text = "Rolling the Hardcore world's own population of player bots…";
                await Task.Run(() => PopulationRoster.Build(_database, _root, perRealm));
            }
            _footer.Text = $"The {Cap(to)} world is ready. START SERVER plays it.";
        }
        catch (Exception e)
        {
            MessageBox.Show(this, "The world could not be changed: " + e.Message + "\n\nThe " + Cap(ActiveWorld) + " world is the one in play.",
                "World", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        finally
        {
            _switchingWorld = false;
            _worldStrip.BusyText = null;
            _worldStrip.Enabled = true;
            if (HardcoreActive)
                _cloudBlocked = false;                   // (the cloud save's "wait for the other computer" is the Standard world's)
            else
                CloudUnparkAfterSwitch();                // (the Standard world back in place, untouched while it was away)
            ShowWorld();
            ShowCloudState();
            await RefreshDashboardAsync();
        }
        if (!HardcoreActive && _cloud?.Enabled == true)
            await CloudSyncInAsync();                     // (another computer may have played the Standard world meanwhile)
    }

    /// <summary>Leaving the Standard world (owner 2026-12-02: "switching from standard to hardcore ... leaves the cloud save
    /// marked as in use"): cloud saves are the Standard world's alone, so before it is put away its progress goes up (if
    /// the cloud hasn't had it yet) and this computer lets go of the save - another computer can play it at once. Switching
    /// back takes the cloud's save again and marks it in use (CloudSyncInAsync). When the cloud has everything, the save is
    /// marked parked: the switch's own file moves (and play in the other world) then don't count as new Standard progress.</summary>
    private async Task CloudReleaseForSwitchAsync()
    {
        CloudSave? cloud = _cloud;
        if (cloud == null || !cloud.Enabled || _cloudBusy)
            return;
        if (!cloud.Reachable)
        {
            _footer.Text = "Cloud save: Google Drive can't be reached - the Standard world's progress goes up the next time you play it.";
            return;
        }
        bool push, known;
        try { push = cloud.LocalChanged(); known = true; } catch { push = false; known = false; }
        if (push)
            BeginCloudWork(cloud, pulling: false);
        try
        {
            await Task.Run(() =>
            {
                if (push)
                    cloud.Push(CloudLog);
                if (known)
                    cloud.MarkParked();                  // (in step with the cloud: only now may the switch's moves be forgiven)
                cloud.ClearInUse();
            });
        }
        catch (Exception e)
        {
            MessageBox.Show(this, "The Standard world's progress could not be saved to Google Drive: " + e.Message +
                "\n\nIt is safe on this computer and goes up the next time you play the Standard world and stop the server.",
                "Cloud save", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        finally
        {
            if (push)
                EndCloudWork(cloud);
        }
    }

    /// <summary>The Standard world is back in place after a switch: if it left in step with the cloud (parked), the dates
    /// the switch's file moves gave it are not new progress (CloudSave.UnparkAfterSwitch).</summary>
    private void CloudUnparkAfterSwitch()
    {
        try
        {
            if (_cloud is { Enabled: true } cloud)
                cloud.UnparkAfterSwitch();
        }
        catch
        {
            // (no state to fix: the next sync compares as before)
        }
    }

    private static string Cap(string world) => world == HardcoreWorld ? "Hardcore" : "Standard";

    /// <summary>RESET SERVER (owner 2026-11-30, in place of DELETE ALL BOTS: "sets all of the bots back to level 1, deletes all
    /// achievements, all player characters and everything, setting the date and time to year 1, so basically a completely
    /// fresh copy of the game"): the world in play made new - the same bots back at level 1 and not yet arrived, no player
    /// characters, no achievements, no graves, houses and keeps back as they began, the calendar at noon on the first day of
    /// Year 1, events and campaigns from the start. Your launcher options (XP rates, Make Me a GM...) stay. The old save is
    /// kept in data\backups first.</summary>
    private async Task ResetServerAsync()
    {
        if (_switchingWorld || _updating)
            return;
        if (ServerBusy())
        {
            MessageBox.Show(this, "Stop the server first. The world can only be reset while it is stopped.", "Reset server", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        if (_cloudBusy)
        {
            MessageBox.Show(this, "Your save is still going to or from Google Drive. Try again when it has finished.", "Reset server", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        string world = Cap(ActiveWorld);
        string warn = $"Reset the {world.ToUpperInvariant()} world to a completely fresh start?\n\n" +
                      "  •  Every player character is deleted, with their items, coin, houses and achievements.\n" +
                      "  •  Every bot starts over at level 1 (the same bots, arriving again in waves).\n" +
                      (world == "Hardcore" ? "  •  The graveyards are emptied.\n" : "") +
                      "  •  The calendar goes back to noon on the first day of spring, Year 1, under a clear sky; events, sieges, campaigns, keeps and relics start over.\n" +
                      "  •  World difficulty goes back to Story.\n\n" +
                      "Your launcher options stay. A copy of the current save is kept in data\\backups." +
                      (world == "Standard" && _cloud?.Enabled == true ? "\n\nCloud save is on: the fresh world goes up to Google Drive the next time the server stops." : "") +
                      (world == "Hardcore" ? "" : "\n\nThe Hardcore world (if you have one) is not touched.");
        if (MessageBox.Show(this, warn, "Reset server", MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes)
            return;
        if (MessageBox.Show(this, $"Last check: everything in the {world} world starts over. Reset it now?", "Reset server",
                MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes)
            return;

        _switchingWorld = true;
        _startButton.Enabled = _resetServerButton.Enabled = false;
        _worldStrip.Enabled = false;
        _worldStrip.BusyText = $"Resetting the {world} world…";
        try
        {
            _footer.Text = $"Resetting the {world} world…";
            WorldSwitch.ResetResult r = await Task.Run(() => WorldSwitch.Reset(_database, _serverDirectory,
                Path.Combine(_root, "data", "backups"), s => BeginInvoke(() => _footer.Text = s)));
            _footer.Text = $"The {world} world is fresh: {r.Bots:N0} bots back at level 1, noon on the first day of spring, Year 1. (Old save: {Path.GetFileName(r.Backup)})";
            MessageBox.Show(this, $"The {world} world starts over.\n\n{r.Bots:N0} bots will arrive at level 1 as the starting zones have room. " +
                $"The world starts at noon on the first day of spring, Year 1, under a clear sky.\n\nThe old save is kept as data\\backups\\{Path.GetFileName(r.Backup)}.",
                "Reset server", MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
        catch (Exception e)
        {
            MessageBox.Show(this, "The world could not be reset: " + e.Message + "\n\nNothing was changed.", "Reset server", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        }
        finally
        {
            _switchingWorld = false;
            _worldStrip.BusyText = null;
            _worldStrip.Enabled = true;
            ShowWorld();
            await RefreshDashboardAsync();
        }
    }

}
