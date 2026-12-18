using System.Collections;
using System.Drawing.Imaging;
using System.Reflection;
using System.Text.Json;

/// <summary>
/// Renders the redesigned launcher offscreen and checks it for clipped buttons and text - without showing the form
/// (its Shown handler reads the live database) and without opening any database: the values are filled in by
/// reflection. Cases: 1100x760 and 1440x900, UI scale 100% and 150%, the Standard and Hardcore worlds, every tab
/// (Home, Population with fake rows, Options, Deaths with fake rows in Hardcore). PNGs are saved next to the exe.
/// Reflection names used: MainForm fields _tabs, _homePage, _populationPage, _optionsPage, _deathsPage, _serverState,
/// _performanceValue, _albionValue, _midgardValue, _hiberniaValue, _onlineValue, _homeCloudValue, _homeCloudDetail,
/// _bots, _fallen, _refreshing, _readingDeaths; methods ShowWorld(bool), ApplyFilter(), RenderDeaths(), ShowRealmCounts(bots); nested records BotRow, FallenRow;
/// UiScale.TextFactor (static property, private setter).
/// </summary>
internal static class Program
{
    private const BindingFlags Hidden = BindingFlags.Instance | BindingFlags.NonPublic;
    private static int _failures;
    private static int _checks;

    [STAThread]
    private static int Main()
    {
        Application.SetHighDpiMode(HighDpiMode.DpiUnaware);
        Application.EnableVisualStyles();
        Assembly launcher = Assembly.Load("OfflineDAoC");
        Type type = launcher.GetType("OfflineDaoc.Launcher.MainForm", true)!;
        Type uiScale = launcher.GetType("OfflineDaoc.Launcher.UiScale", true)!;
        PropertyInfo textFactor = uiScale.GetProperty("TextFactor", BindingFlags.Static | BindingFlags.NonPublic)!;

        foreach (float scale in new[] { 1f, 1.5f })
            foreach ((int width, int height) in new[] { (1100, 760), (1440, 900) })
                foreach (bool hardcore in new[] { false, true })
                    RenderCase(type, textFactor, scale, width, height, hardcore);

        Console.WriteLine();
        Console.WriteLine(_failures == 0 ? $"ALL PASS ({_checks} checks)" : $"{_failures} FAIL of {_checks} checks");
        return _failures == 0 ? 0 : 1;
    }

    private static void RenderCase(Type type, PropertyInfo textFactor, float scale, int width, int height, bool hardcore)
    {
        // UiScale.Apply (in the constructor) caps the factor to what fits this screen; it is set again for each case.
        textFactor.SetValue(null, scale);
        using var form = (Form)Activator.CreateInstance(type, true)!;
        float applied = (float)textFactor.GetValue(null)!;
        string world = hardcore ? "hardcore" : "standard";
        string label = $"{width}x{height} @{applied * 100:0}% {world}";
        if (Math.Abs(applied - scale) > 0.01f)
            Console.WriteLine($"NOTE {label}: asked for {scale * 100:0}%, this screen allows {applied * 100:0}% (UiScale caps to the screen).");

        // Selecting a tab normally reads the world: mark both reads as already running so they return at once and the
        // fake rows below stay (the harness folder has no database anyway).
        type.GetField("_refreshing", Hidden)!.SetValue(form, true);
        type.GetField("_readingDeaths", Hidden)!.SetValue(form, true);
        type.GetMethod("ShowWorld", Hidden, null, new[] { typeof(bool) }, null)!.Invoke(form, new object[] { hardcore });
        Set<Label>(form, "_serverState", "RUNNING");
        Set<Label>(form, "_performanceValue", "Bot AI delay 3.2 ms  ·  Memory 812 MB");
        Set<Label>(form, "_homeCloudValue", "ON");
        Set<Label>(form, "_homeCloudDetail", "Last save from DESKTOP-7Q2, 12/14/2026 6:42 PM.");
        FillPopulation(type, form);
        // the realm tiles from the fake rows (their counts, roster lines and share bars)
        type.GetMethod("ShowRealmCounts", Hidden)!.Invoke(form, new[] { Field(type, form, "_bots") });
        if (hardcore)
            FillDeaths(type, form);

        // The form is never shown: its one child (the stone frame and everything in it) is lifted out and drawn alone,
        // at the window's client size, with the form's inherited font and colours. The minimum size goes, as UiScale
        // does on a screen too small for the scaled minimum.
        form.MinimumSize = Size.Empty;
        Control root = form.Controls[0];
        root.Font = form.Font;
        root.ForeColor = form.ForeColor;
        root.BackColor = form.BackColor;
        form.Controls.Remove(root);
        root.Dock = DockStyle.None;
        root.Size = new Size(width, height);
        // Lifted out of the form the grids lose the form's BindingContext, and with it their rows: give the frame its
        // own and bind again.
        root.BindingContext = new BindingContext();
        root.CreateControl();
        type.GetMethod("ApplyFilter", Hidden)!.Invoke(form, null);
        if (hardcore)
            type.GetMethod("RenderDeaths", Hidden)!.Invoke(form, null);

        var tabs = (TabControl)Field(type, form, "_tabs");
        var pages = new List<(string Name, TabPage Page)>
        {
            ("home", (TabPage)Field(type, form, "_homePage")),
            ("population", (TabPage)Field(type, form, "_populationPage")),
            ("options", (TabPage)Field(type, form, "_optionsPage")),
        };
        if (hardcore)
            pages.Add(("deaths", (TabPage)Field(type, form, "_deathsPage")));
        bool deathsShown = tabs.TabPages.Contains((TabPage)Field(type, form, "_deathsPage"));
        Check(deathsShown == hardcore, $"{label}: Deaths tab {(hardcore ? "shown" : "hidden")}");

        foreach ((string name, TabPage page) in pages)
        {
            tabs.SelectedTab = page;
            LayoutAll(root);
            Application.DoEvents();
            LayoutAll(root);
            int before = _failures;
            CheckTree(root, $"{label} {name}");
            foreach (DataGridView grid in Descendants(page).OfType<DataGridView>())
                Console.WriteLine($"  rows {label} {name}: {grid.Rows.Count} bound, {grid.Columns.Count} columns");
            using var bitmap = new Bitmap(root.Width, root.Height);
            root.DrawToBitmap(bitmap, new Rectangle(Point.Empty, bitmap.Size));
            string file = $"launcher-{width}x{height}-{applied * 100:0}-{world}-{name}.png";
            bitmap.Save(Path.Combine(AppContext.BaseDirectory, file), ImageFormat.Png);
            Console.WriteLine($"{(_failures == before ? "PASS" : "FAIL")} {label} {name}: rendered {file}");
        }
        root.Dispose();
    }

    // ------------------------------------------------------------------ fake data (no database)

    private static void FillPopulation(Type type, Form form)
    {
        Type rowType = type.GetNestedType("BotRow", BindingFlags.NonPublic)!;
        string json = """
            [{"Name":"Aelwyn","Realm":"Albion","RaceName":"Briton","ClassName":"Armsman","Level":50,"ZoneName":"Camelot","Activity":"Selling at the market","IsOnline":true,"IsCompanion":false},
             {"Name":"Brokkrsson","Realm":"Midgard","RaceName":"Dwarf","ClassName":"Healer","Level":34,"ZoneName":"Vale of Mularn","Activity":"Hunting: Wild Wolf — 4 of 10","IsOnline":true,"IsCompanion":false},
             {"Name":"Caoimhe","Realm":"Hibernia","RaceName":"Celt","ClassName":"Druid","Level":12,"ZoneName":"Lough Derg","Activity":"Parked — resumes Travelling to Ardee","IsOnline":false,"IsCompanion":false},
             {"Name":"Doran","Realm":"Albion","RaceName":"—","ClassName":"Cleric","Level":40,"ZoneName":"With owner","Activity":"Companion","IsOnline":true,"IsCompanion":true}]
            """;
        var rows = (IList)JsonSerializer.Deserialize(json, typeof(List<>).MakeGenericType(rowType))!;
        var bots = (IList)Field(type, form, "_bots");
        foreach (object row in rows)
            bots.Add(row);
        type.GetMethod("ApplyFilter", Hidden)!.Invoke(form, null);
    }

    private static void FillDeaths(Type type, Form form)
    {
        Type rowType = type.GetNestedType("FallenRow", BindingFlags.NonPublic)!;
        string json = """
            [{"DiedUtc":"2026-12-14T18:02:00Z","CreatedUtc":"2026-12-10T12:00:00Z","Name":"Sirwen","Realm":"Albion","RaceName":"Avalonian","ClassName":"Wizard","Level":38,"RealmRank":2,"Title":"the Unlucky","Cause":"slain by a giant spider","Place":"Lyonesse","IsPlayer":true,"Owner":"","CharacterId":"abc","Rvr":false},
             {"DiedUtc":"2026-12-14T16:40:00Z","CreatedUtc":"2026-12-01T08:00:00Z","Name":"Hrothgar","Realm":"Midgard","RaceName":"Norseman","ClassName":"Berserker","Level":50,"RealmRank":5,"Title":"Warlord","Cause":"slain by Albion's raiders at the walls of Bledmeer Faste","Place":"Odin's Gate","IsPlayer":false,"Owner":"","CharacterId":"912","Rvr":true},
             {"DiedUtc":"2026-12-13T09:15:00Z","CreatedUtc":"2026-12-13T08:50:00Z","Name":"Fiadh","Realm":"Hibernia","RaceName":"Elf","ClassName":"Enchanter","Level":4,"RealmRank":1,"Title":"","Cause":"drowned","Place":"Lough Gur","IsPlayer":false,"Owner":"Sirwen","CharacterId":"","Rvr":false}]
            """;
        object rows = JsonSerializer.Deserialize(json, typeof(List<>).MakeGenericType(rowType))!;
        type.GetField("_fallen", Hidden)!.SetValue(form, rows);
        type.GetMethod("RenderDeaths", Hidden)!.Invoke(form, null);
    }

    // ------------------------------------------------------------------ checks

    private static void CheckTree(Control root, string label)
    {
        foreach (Control control in Descendants(root))
        {
            if (!control.Visible || control.Parent == null)
                continue;
            Control parent = control.Parent;
            bool scrolledParent = parent is ScrollableControl { AutoScroll: true };
            string name = Describe(control);

            // inside its parent (a scrolling parent may hold more than it shows: that is what the scroll bars are for)
            if (!scrolledParent && control is Button or CheckBox or Label or ComboBox or TextBox)
            {
                Rectangle area = parent.ClientRectangle;
                Check(area.Contains(control.Bounds) || control.Bounds.Width == 0,
                    $"{label}: {name} {control.Bounds} inside its parent {area}");
            }

            // labels and captions fit
            switch (control)
            {
                case Button button when !string.IsNullOrEmpty(button.Text):
                {
                    Size measured = TextRenderer.MeasureText(button.Text, button.Font, Size.Empty, TextFormatFlags.SingleLine | TextFormatFlags.NoPadding);
                    Check(measured.Width <= button.Width - 12 && measured.Height <= button.Height - 4,
                        $"{label}: button text fits {name} (text {measured}, button {button.Size})");
                    break;
                }
                case CheckBox box when !string.IsNullOrEmpty(box.Text):
                {
                    // the text plus the glyph (about a line high) must fit the box
                    Size measured = TextRenderer.MeasureText(box.Text, box.Font);
                    Check(measured.Width + box.Font.Height <= box.Width + 2, $"{label}: check box text fits {name} (text {measured} + glyph, box {box.Size})");
                    break;
                }
                case Label shown when !string.IsNullOrEmpty(shown.Text) && shown.Width > 0:
                {
                    // one line that fits the width passes; otherwise wrapped to the width, it must fit the height
                    int roomWidth = Math.Max(1, shown.Width - shown.Padding.Horizontal);
                    int roomHeight = shown.Height - shown.Padding.Vertical + 2;
                    Size needed = TextRenderer.MeasureText(shown.Text, shown.Font, Size.Empty, TextFormatFlags.SingleLine | TextFormatFlags.NoPadding);
                    bool fits = !shown.Text.Contains('\n') && needed.Width <= roomWidth && needed.Height <= roomHeight;
                    if (!fits)
                    {
                        needed = TextRenderer.MeasureText(shown.Text, shown.Font, new Size(roomWidth, int.MaxValue), TextFormatFlags.WordBreak | TextFormatFlags.NoPadding);
                        fits = needed.Height <= roomHeight && needed.Width <= roomWidth + 2;
                    }
                    if (!fits && shown.AutoEllipsis)
                        Console.WriteLine($"  note {label}: {name} is shortened with … ({needed} in {shown.Size})");
                    else
                        Check(fits, $"{label}: label text fits {name} (needs {needed}, has {shown.Size})");
                    break;
                }
            }
        }

        // a page whose content is taller than it must be able to scroll
        foreach (ScrollableControl scroller in Descendants(root).OfType<ScrollableControl>().Where(s => s.Visible && s.AutoScroll))
        {
            int contentBottom = scroller.Controls.Cast<Control>().Where(c => c.Visible).Select(c => c.Bottom).DefaultIfEmpty(0).Max();
            if (contentBottom > scroller.ClientSize.Height)
                Console.WriteLine($"  note {label}: {Describe(scroller)} scrolls ({contentBottom} px of content in {scroller.ClientSize.Height})");
        }
    }

    private static void Check(bool ok, string what)
    {
        _checks++;
        if (ok)
            return;
        _failures++;
        Console.WriteLine("  FAIL " + what);
    }

    private static string Describe(Control control) =>
        $"{control.GetType().Name}{(string.IsNullOrEmpty(control.Name) ? "" : " " + control.Name)} \"{Shorten(control.Text)}\"";

    private static string Shorten(string text) => text.Length > 40 ? text[..40] + "…" : text.Replace('\n', ' ');

    // ------------------------------------------------------------------ helpers

    private static object Field(Type type, object form, string name) =>
        type.GetField(name, Hidden)?.GetValue(form) ?? throw new MissingFieldException(type.Name, name);

    private static void Set<T>(Form form, string name, string text) where T : Control =>
        ((T)Field(form.GetType(), form, name)).Text = text;

    private static IEnumerable<Control> Descendants(Control root)
    {
        foreach (Control child in root.Controls)
        {
            yield return child;
            foreach (Control nested in Descendants(child))
                yield return nested;
        }
    }

    private static void LayoutAll(Control root)
    {
        root.PerformLayout();
        foreach (Control child in root.Controls)
            LayoutAll(child);
    }
}
