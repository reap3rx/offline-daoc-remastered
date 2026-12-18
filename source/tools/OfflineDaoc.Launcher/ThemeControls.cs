using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.ComponentModel;
using System.Reflection;

namespace OfflineDaoc.Launcher;

internal static class DaocTheme
{
    // Remastered (owner 2026-11-11: "similar, but different"): the old launcher's warm brown stone turned to a cool slate;
    // the gold, the parchment and the realm colours stay
    internal static readonly Color Void = Color.FromArgb(13, 14, 17);
    internal static readonly Color Stone = Color.FromArgb(39, 42, 49);
    internal static readonly Color StoneDark = Color.FromArgb(21, 23, 27);
    internal static readonly Color StoneLight = Color.FromArgb(66, 71, 82);
    internal static readonly Color Iron = Color.FromArgb(102, 100, 90);
    internal static readonly Color Gold = Color.FromArgb(194, 157, 77);
    internal static readonly Color GoldLight = Color.FromArgb(232, 205, 135);
    internal static readonly Color Parchment = Color.FromArgb(215, 199, 157);
    internal static readonly Color Ink = Color.FromArgb(43, 32, 22);
    internal static readonly Color Panel = Color.FromArgb(28, 30, 36);
    internal static readonly Color PanelAlt = Color.FromArgb(35, 38, 45);
    internal static readonly Color Text = Color.FromArgb(224, 215, 190);
    internal static readonly Color Muted = Color.FromArgb(166, 154, 128);
    internal static readonly Color Success = Color.FromArgb(139, 191, 104);
    internal static readonly Color Danger = Color.FromArgb(232, 95, 83);
    internal static readonly Color Crimson = Color.FromArgb(150, 24, 28);
    internal static readonly Color CrimsonLight = Color.FromArgb(236, 112, 96);
    internal static readonly Color Albion = Color.FromArgb(171, 64, 58);
    internal static readonly Color Midgard = Color.FromArgb(62, 94, 144);
    internal static readonly Color Hibernia = Color.FromArgb(57, 117, 66);

    // One serif family throughout: Georgia for headings and body (the launcher has always used it).
    internal const string Serif = "Georgia";

    /// <summary>A realm's name coloured for dark backgrounds (grid cells, counts).</summary>
    internal static Color RealmText(string realm) => realm switch
    {
        "Albion" => Color.FromArgb(225, 116, 105),
        "Midgard" => Color.FromArgb(124, 161, 215),
        "Hibernia" => Color.FromArgb(112, 178, 112),
        _ => Text,
    };
}

/// <summary>
/// Launcher art: an embedded resource (Assets\name, built in when the file exists) or, failing that, the same file in an
/// Assets folder beside the launcher (so new art can be tried without a rebuild). Missing art is simply null.
/// </summary>
internal static class ThemeArt
{
    private static readonly Dictionary<string, Image?> Cache = new(StringComparer.OrdinalIgnoreCase);

    internal static Image? Load(string fileName)
    {
        lock (Cache)
        {
            if (Cache.TryGetValue(fileName, out Image? cached))
                return cached;
            Image? image = null;
            try
            {
                using Stream? stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("OfflineDaoc.Launcher.Assets." + fileName);
                if (stream != null)
                {
                    using var loaded = new Bitmap(stream);
                    image = new Bitmap(loaded);
                }
                else
                {
                    string path = Path.Combine(AppContext.BaseDirectory, "Assets", fileName);
                    if (File.Exists(path))
                    {
                        using var loaded = new Bitmap(path);
                        image = new Bitmap(loaded);
                    }
                }
            }
            catch (Exception)
            {
                image = null;                            // (unreadable art: draw without it)
            }
            Cache[fileName] = image;
            return image;
        }
    }

    /// <summary>Draws the image cropped to fill the target (like CSS background-size: cover), at the given opacity.</summary>
    internal static void DrawCover(Graphics graphics, Image image, Rectangle target, float opacity = 1f)
    {
        if (target.Width <= 0 || target.Height <= 0 || image.Width <= 0 || image.Height <= 0)
            return;
        float scale = Math.Max(target.Width / (float)image.Width, target.Height / (float)image.Height);
        float sourceWidth = target.Width / scale;
        float sourceHeight = target.Height / scale;
        float sourceX = Math.Max(0, (image.Width - sourceWidth) / 2f);
        float sourceY = Math.Max(0, (image.Height - sourceHeight) / 2f);
        using var attributes = new ImageAttributes();
        if (opacity < 0.999f)
            attributes.SetColorMatrix(new ColorMatrix { Matrix33 = Math.Clamp(opacity, 0f, 1f) });
        InterpolationMode previous = graphics.InterpolationMode;
        graphics.InterpolationMode = InterpolationMode.HighQualityBicubic;
        graphics.DrawImage(image, target, sourceX, sourceY, sourceWidth, sourceHeight, GraphicsUnit.Pixel, attributes);
        graphics.InterpolationMode = previous;
    }
}

internal sealed class StoneSurface : Panel
{
    public StoneSurface()
    {
        DoubleBuffered = true;
        ResizeRedraw = true;
        Padding = new Padding(14);
    }

    protected override void OnPaintBackground(PaintEventArgs e)
    {
        using var background = new LinearGradientBrush(ClientRectangle, Color.FromArgb(54, 50, 42), Color.FromArgb(25, 23, 20), 90f);
        e.Graphics.FillRectangle(background, ClientRectangle);

        // Subtle deterministic banding gives the surface the compressed stone texture
        // common to small fan launchers without shipping a large modern art asset.
        for (var y = 5; y < Height; y += 7)
        {
            var shade = 33 + ((y * 17) % 13);
            using var texture = new Pen(Color.FromArgb(65, shade + 12, shade + 8, shade));
            e.Graphics.DrawLine(texture, 2, y, Width - 3, y);
        }

        using var outer = new Pen(Color.FromArgb(12, 10, 8), 2f);
        using var middle = new Pen(DaocTheme.StoneLight);
        using var inner = new Pen(Color.FromArgb(112, 91, 61));
        e.Graphics.DrawRectangle(outer, 1, 1, Math.Max(0, Width - 3), Math.Max(0, Height - 3));
        e.Graphics.DrawRectangle(middle, 3, 3, Math.Max(0, Width - 7), Math.Max(0, Height - 7));
        e.Graphics.DrawRectangle(inner, 6, 6, Math.Max(0, Width - 13), Math.Max(0, Height - 13));
    }
}

internal sealed class InsetPanel : Panel
{
    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public Color Accent { get; set; } = DaocTheme.Gold;

    public InsetPanel()
    {
        DoubleBuffered = true;
        ResizeRedraw = true;
        BackColor = DaocTheme.Panel;
        Padding = new Padding(2);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        using var shadow = new Pen(Color.FromArgb(10, 9, 7), 2f);
        using var edge = new Pen(DaocTheme.StoneLight);
        using var accent = new Pen(Accent);
        e.Graphics.DrawRectangle(shadow, 1, 1, Math.Max(0, Width - 3), Math.Max(0, Height - 3));
        e.Graphics.DrawLine(edge, 3, 3, Width - 4, 3);
        e.Graphics.DrawLine(accent, 3, Height - 4, Width - 4, Height - 4);
    }
}

/// <summary>
/// The launcher's button: a dark gradient plate with a gold border and the label, and optionally a piece of game art
/// behind it (ArtName, e.g. "button-start.png": drawn at about 25% opacity, cropped to fill, under the gradient).
/// Everything is measured from the control's size and font, so it scales with UiScale and the layout.
/// </summary>
internal class RuneButton : Button
{
    private bool _hovered;
    private bool _pressed;
    private string? _artName;
    private Image? _art;

    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public bool ShowOrnaments { get; set; } = true;

    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public Color Accent { get; set; } = DaocTheme.Gold;

    /// <summary>Art file behind the label (Assets\button-*.png); drawn only when the file exists.</summary>
    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public string? ArtName
    {
        get => _artName;
        set
        {
            _artName = value;
            _art = string.IsNullOrWhiteSpace(value) ? null : ThemeArt.Load(value);
            Invalidate();
        }
    }

    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public float ArtOpacity { get; set; } = 0.6f;

    public RuneButton()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        FlatStyle = FlatStyle.Flat;
        FlatAppearance.BorderSize = 0;
        Cursor = Cursors.Hand;
        Font = new Font(DaocTheme.Serif, 9f, FontStyle.Bold);
        ForeColor = DaocTheme.GoldLight;
        BackColor = DaocTheme.StoneDark;
        Width = 140;
        Height = 34;
        Margin = new Padding(4);
        UseMnemonic = false;
    }

    protected override void OnMouseEnter(EventArgs e) { _hovered = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { _hovered = false; _pressed = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { _pressed = true; Invalidate(); base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { _pressed = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); Invalidate(); }

    private int OrnamentSpace => Math.Max(10, Height / 2);

    /// <summary>AutoSize: the label plus room for the border and ornaments.</summary>
    public override Size GetPreferredSize(Size proposedSize)
    {
        Size text = TextRenderer.MeasureText(string.IsNullOrEmpty(Text) ? "M" : Text, Font, Size.Empty, TextFormatFlags.SingleLine | TextFormatFlags.NoPadding);
        int height = Math.Max(MinimumSize.Height, (int)Math.Ceiling(text.Height * 2.1));
        int width = Math.Max(MinimumSize.Width, text.Width + 2 * Math.Max(10, height / 2) + 16);
        return new Size(width, height);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        var bounds = new Rectangle(0, 0, Width - 1, Height - 1);
        if (Width <= 2 || Height <= 2)
            return;

        // base plate, the art (faint), then the dark gradient over it so the label always reads
        using (var plate = new SolidBrush(Color.FromArgb(20, 18, 16)))
            g.FillRectangle(plate, ClientRectangle);
        if (_art != null)
            ThemeArt.DrawCover(g, _art, ClientRectangle, Enabled ? ArtOpacity : ArtOpacity * 0.5f);
        int overlay = _art != null ? 125 : 255;
        Color top = _pressed ? Color.FromArgb(overlay, 30, 27, 23) : _hovered ? Color.FromArgb(overlay, 82, 71, 52) : Color.FromArgb(overlay, 58, 52, 42);
        Color bottom = _pressed ? Color.FromArgb(overlay, 51, 45, 36) : Color.FromArgb(overlay, 24, 22, 19);
        using (var fill = new LinearGradientBrush(ClientRectangle, top, bottom, 90f))
            g.FillRectangle(fill, ClientRectangle);

        Color accent = Enabled ? Accent : Color.FromArgb(86, 82, 72);
        using var outer = new Pen(Color.FromArgb(12, 10, 8));
        using var inner = new Pen(accent, _hovered && Enabled ? 2f : 1f);
        using var shine = new Pen(Color.FromArgb(90, 255, 240, 200));
        g.SmoothingMode = SmoothingMode.None;
        g.DrawRectangle(outer, bounds);
        g.DrawRectangle(inner, 2, 2, Math.Max(0, Width - 5), Math.Max(0, Height - 5));
        g.DrawLine(shine, 3, 3, Width - 4, 3);
        if (Focused && ShowFocusCues)
        {
            using var focus = new Pen(Color.FromArgb(140, DaocTheme.GoldLight)) { DashStyle = DashStyle.Dot };
            g.DrawRectangle(focus, 4, 4, Math.Max(0, Width - 9), Math.Max(0, Height - 9));
        }

        Size textSize = TextRenderer.MeasureText(Text, Font, Size.Empty, TextFormatFlags.SingleLine | TextFormatFlags.NoPadding);
        int ornament = Math.Max(3, Height / 10);
        bool roomForOrnaments = ShowOrnaments && textSize.Width + 4 * OrnamentSpace <= Width;
        if (roomForOrnaments)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using var brush = new SolidBrush(accent);
            int cy = Height / 2;
            int lx = Math.Max(8, OrnamentSpace / 2 + 2), rx = Width - lx;
            g.FillPolygon(brush, new Point[] { new(lx - ornament, cy), new(lx, cy - ornament), new(lx + ornament, cy), new(lx, cy + ornament) });
            g.FillPolygon(brush, new Point[] { new(rx - ornament, cy), new(rx, cy - ornament), new(rx + ornament, cy), new(rx, cy + ornament) });
        }

        int offset = _pressed ? 1 : 0;
        int side = roomForOrnaments ? OrnamentSpace : 6;
        var textArea = new Rectangle(side + offset, offset, Math.Max(1, Width - 2 * side), Height);
        const TextFormatFlags flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine |
                                      TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix;
        if (Enabled)
            TextRenderer.DrawText(g, Text, Font, new Rectangle(textArea.X + 1, textArea.Y + 1, textArea.Width, textArea.Height), Color.FromArgb(10, 8, 6), flags);
        TextRenderer.DrawText(g, Text, Font, textArea, Enabled ? ForeColor : Color.FromArgb(111, 106, 94), flags);
    }
}

/// <summary>
/// The header across the top: the art (Assets\header-standard.png / header-hardcore.png, cropped to fill; the old
/// offline-daoc-header.png when they are missing), the realm crest and the title, all drawn to the control's size.
/// </summary>
internal sealed class FantasyBanner : Panel
{
    private bool _hardcore;

    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public bool Hardcore
    {
        get => _hardcore;
        set { _hardcore = value; Invalidate(); }
    }

    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public string Title { get; set; } = "Dark Age of Camelot Offline";

    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public string Subtitle { get; set; } = "Remastered";

    public FantasyBanner()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw | ControlStyles.UserPaint, true);
        Padding = new Padding(4);
        Font = new Font(DaocTheme.Serif, 25f, FontStyle.Bold);
    }

    protected override void OnPaintBackground(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(Color.FromArgb(18, 19, 18));
        Image? dedicated = ThemeArt.Load(_hardcore ? "header-hardcore.png" : "header-standard.png");
        Image? artwork = dedicated ?? ThemeArt.Load("offline-daoc-header.png");
        if (artwork != null)
            ThemeArt.DrawCover(g, artwork, ClientRectangle);
        if (_hardcore && dedicated == null)
        {
            using var blood = new SolidBrush(Color.FromArgb(95, 110, 8, 12));   // (no Hardcore art yet: the Standard art, bled red)
            g.FillRectangle(blood, ClientRectangle);
        }

        using var shade = new LinearGradientBrush(ClientRectangle,
            Color.FromArgb(175, 10, 9, 8), Color.FromArgb(20, 10, 9, 8), 0f);   // (the title side darker, the art shows on the right)
        g.FillRectangle(shade, ClientRectangle);
        using var lowerShade = new LinearGradientBrush(ClientRectangle,
            Color.FromArgb(5, 0, 0, 0), Color.FromArgb(80, 0, 0, 0), 90f);
        g.FillRectangle(lowerShade, ClientRectangle);

        using var outer = new Pen(Color.FromArgb(8, 7, 5), 2f);
        using var gold = new Pen(_hardcore ? Color.FromArgb(130, 40, 36) : Color.FromArgb(113, 83, 43));
        g.DrawRectangle(outer, 1, 1, Math.Max(0, Width - 3), Math.Max(0, Height - 3));
        g.DrawRectangle(gold, 3, 3, Math.Max(0, Width - 7), Math.Max(0, Height - 7));
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        if (Width < 40 || Height < 30)
            return;
        Graphics g = e.Graphics;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;

        int pad = Math.Max(6, Height / 10);
        int crest = Math.Max(0, Height - 2 * pad);
        Image? emblem = ThemeArt.Load("offline-daoc-realm-emblem.png");
        int textLeft = pad + 6;
        if (emblem != null && crest > 20 && Width > crest * 4)
        {
            float ratio = emblem.Width / (float)Math.Max(1, emblem.Height);
            int w = (int)(crest * Math.Min(1f, ratio)), h = (int)(crest / Math.Max(1f, ratio));
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.DrawImage(emblem, new Rectangle(pad + 4, pad + (crest - h) / 2, w, h));
            textLeft = pad + 4 + w + pad;
        }

        float available = Math.Max(10, Width - textLeft - pad * 2);
        using var title = FitFont(g, Title, Font, available);
        using var subtitle = new Font(Font.FontFamily, Math.Max(7f, title.Size * 0.5f), FontStyle.Italic);
        SizeF titleSize = g.MeasureString(Title, title);
        SizeF subtitleSize = g.MeasureString(Subtitle, subtitle);
        float block = titleSize.Height + subtitleSize.Height * 0.9f;
        float y = Math.Max(2, (Height - block) / 2f);

        using var shadow = new SolidBrush(Color.FromArgb(200, 0, 0, 0));
        using var titleBrush = new SolidBrush(DaocTheme.GoldLight);
        using var subtitleBrush = new SolidBrush(_hardcore ? DaocTheme.CrimsonLight : DaocTheme.Parchment);
        g.DrawString(Title, title, shadow, textLeft + 2, y + 2);
        g.DrawString(Title, title, titleBrush, textLeft, y);
        float subY = y + titleSize.Height * 0.92f;
        float subX = textLeft + title.Size * 0.12f;
        g.DrawString(Subtitle, subtitle, shadow, subX + 1, subY + 1);
        g.DrawString(Subtitle, subtitle, subtitleBrush, subX, subY);
    }

    /// <summary>The title font, made smaller until the title fits the width.</summary>
    private static Font FitFont(Graphics g, string text, Font font, float width)
    {
        float size = font.Size;
        var candidate = new Font(font.FontFamily, size, font.Style);
        while (size > 8f && g.MeasureString(text, candidate).Width > width)
        {
            candidate.Dispose();
            size -= 1f;
            candidate = new Font(font.FontFamily, size, font.Style);
        }
        return candidate;
    }
}

/// <summary>
/// The Standard / Hardcore world switch: a full-width strip torn in two like a page. The world in play is lit (Standard:
/// warm gold parchment; Hardcore: deep crimson), the other dimmed; clicking the dim half asks to switch.
/// </summary>
internal sealed class WorldToggleStrip : Control
{
    private bool _hardcore;
    private int _hover = -1;                    // 0 Standard, 1 Hardcore, -1 none
    private string? _busyText;

    /// <summary>Raised with true for Hardcore, false for Standard, when the dimmed half is chosen.</summary>
    public event EventHandler<bool>? WorldRequested;

    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public bool Hardcore
    {
        get => _hardcore;
        set { _hardcore = value; AccessibleDescription = value ? "Hardcore world in play" : "Standard world in play"; Invalidate(); }
    }

    /// <summary>Shown across the strip while a switch runs (null: none).</summary>
    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public string? BusyText
    {
        get => _busyText;
        set { _busyText = value; Invalidate(); }
    }

    public WorldToggleStrip()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw |
                 ControlStyles.UserPaint | ControlStyles.Selectable, true);
        TabStop = true;
        Font = new Font(DaocTheme.Serif, 12f, FontStyle.Bold);
        AccessibleRole = AccessibleRole.PushButton;
        AccessibleName = "World: Standard or Hardcore";
        Height = 48;
    }

    private float Slant => Math.Min(Height * 0.55f, Width * 0.05f);

    /// <summary>The tear's centre line at height y.</summary>
    private float TearX(float y) => Width / 2f + Slant - 2 * Slant * (y / Math.Max(1f, Height));

    private PointF[] TearPoints()
    {
        int steps = Math.Max(6, Height / 5);
        var random = new Random(1977);           // (the same tear every paint)
        var points = new PointF[steps + 1];
        float jag = Math.Max(2f, Height * 0.09f);
        for (int i = 0; i <= steps; i++)
        {
            float y = Height * i / (float)steps;
            float offset = i == 0 || i == steps ? 0 : (float)(random.NextDouble() * 2 - 1) * jag * (i % 2 == 0 ? 1f : 0.55f);
            points[i] = new PointF(TearX(y) + offset, y);
        }
        return points;
    }

    private int HitTest(Point p) => p.X < TearX(p.Y) ? 0 : 1;

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        int hit = HitTest(e.Location);
        if (hit != _hover)
        {
            _hover = hit;
            Cursor = Enabled && (hit == 1) != _hardcore ? Cursors.Hand : Cursors.Default;
            Invalidate();
        }
    }

    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hover = -1; Invalidate(); }
    protected override void OnEnabledChanged(EventArgs e) { base.OnEnabledChanged(e); Invalidate(); }
    protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
    protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); Invalidate(); }

    protected override void OnMouseClick(MouseEventArgs e)
    {
        base.OnMouseClick(e);
        if (!Enabled || e.Button != MouseButtons.Left)
            return;
        bool hardcore = HitTest(e.Location) == 1;
        if (hardcore != _hardcore)
            WorldRequested?.Invoke(this, hardcore);
    }

    protected override bool IsInputKey(Keys keyData) => keyData is Keys.Left or Keys.Right || base.IsInputKey(keyData);

    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (!Enabled)
            return;
        if (e.KeyCode is Keys.Space or Keys.Enter || (e.KeyCode == Keys.Right && !_hardcore) || (e.KeyCode == Keys.Left && _hardcore))
        {
            e.Handled = true;
            WorldRequested?.Invoke(this, !_hardcore);
        }
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.Clear(DaocTheme.StoneDark);
        if (Width < 20 || Height < 10)
            return;
        g.SmoothingMode = SmoothingMode.AntiAlias;
        PointF[] tear = TearPoints();

        var left = new List<PointF> { new(0, 0) };
        left.AddRange(tear);
        left.Add(new PointF(0, Height));
        var right = new List<PointF> { new(Width, 0) };
        right.AddRange(tear);
        right.Add(new PointF(Width, Height));

        bool standardLit = !_hardcore, hardcoreLit = _hardcore;
        PaintHalf(g, left.ToArray(), standardLit, _hover == 0, hardcore: false);
        PaintHalf(g, right.ToArray(), hardcoreLit, _hover == 1, hardcore: true);

        // the torn paper: a pale fibrous edge, a shadow under it
        using (var shadow = new Pen(Color.FromArgb(150, 0, 0, 0), Math.Max(2f, Height / 16f)))
            g.DrawLines(shadow, tear.Select(p => new PointF(p.X + 2, p.Y)).ToArray());
        using (var fibre = new Pen(Color.FromArgb(225, 244, 232, 204), Math.Max(1.5f, Height / 24f)))
            g.DrawLines(fibre, tear);

        float mid = Width / 2f;
        DrawLabel(g, new RectangleF(0, 0, mid - Slant, Height), "STANDARD", standardLit, _hover == 0, hardcore: false);
        DrawLabel(g, new RectangleF(mid + Slant, 0, Width - mid - Slant, Height), "HARDCORE", hardcoreLit, _hover == 1, hardcore: true);

        using (var frame = new Pen(Color.FromArgb(10, 9, 7), 2f))
            g.DrawRectangle(frame, 1, 1, Width - 2, Height - 2);
        if (Focused && ShowFocusCues)
        {
            using var focus = new Pen(Color.FromArgb(150, DaocTheme.GoldLight)) { DashStyle = DashStyle.Dot };
            g.DrawRectangle(focus, 4, 4, Width - 9, Height - 9);
        }

        if (!Enabled || _busyText != null)
        {
            using var veil = new SolidBrush(Color.FromArgb(150, 10, 10, 12));
            g.FillRectangle(veil, ClientRectangle);
            if (_busyText != null)
                TextRenderer.DrawText(g, _busyText, Font, ClientRectangle, DaocTheme.GoldLight,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);
        }
    }

    private void PaintHalf(Graphics g, PointF[] shape, bool lit, bool hovered, bool hardcore)
    {
        var area = new RectangleF(0, 0, Width, Height);
        Color top, bottom;
        if (lit)
            (top, bottom) = hardcore
                ? (Color.FromArgb(166, 28, 32), Color.FromArgb(72, 8, 12))
                : (Color.FromArgb(236, 212, 150), Color.FromArgb(176, 136, 70));
        else if (hovered && Enabled)
            (top, bottom) = hardcore
                ? (Color.FromArgb(78, 46, 46), Color.FromArgb(44, 28, 28))
                : (Color.FromArgb(82, 76, 62), Color.FromArgb(48, 45, 38));
        else
            (top, bottom) = (Color.FromArgb(52, 51, 49), Color.FromArgb(31, 31, 30));
        using var fill = new LinearGradientBrush(area, top, bottom, 90f);
        g.FillPolygon(fill, shape);
        if (lit && !hardcore)
        {
            // parchment grain
            using var grain = new Pen(Color.FromArgb(26, 90, 60, 20));
            for (int y = 3; y < Height; y += 4)
                g.DrawLine(grain, 0, y, Width, y + ((y * 7) % 3) - 1);
        }
        else if (!lit)
        {
            using var grey = new SolidBrush(Color.FromArgb(60, 0, 0, 0));
            g.FillPolygon(grey, shape);
        }
    }

    private void DrawLabel(Graphics g, RectangleF area, string title, bool lit, bool hovered, bool hardcore)
    {
        if (area.Width < 20)
            return;
        Color titleColor = lit ? hardcore ? Color.FromArgb(252, 226, 210) : DaocTheme.Ink
            : hovered && Enabled ? DaocTheme.Parchment : Color.FromArgb(125, 120, 108);
        Color noteColor = lit ? hardcore ? Color.FromArgb(240, 180, 165) : Color.FromArgb(92, 64, 30)
            : Color.FromArgb(118, 112, 100);
        string note = lit ? "Now playing" : "Click to switch";
        using var small = new Font(Font.FontFamily, Math.Max(6.5f, Font.Size * 0.62f), FontStyle.Italic);
        Size titleSize = TextRenderer.MeasureText(title, Font, Size.Empty, TextFormatFlags.SingleLine | TextFormatFlags.NoPadding);
        Size noteSize = TextRenderer.MeasureText(note, small, Size.Empty, TextFormatFlags.SingleLine | TextFormatFlags.NoPadding);
        bool both = titleSize.Height + noteSize.Height + 2 <= area.Height - 4;
        int blockHeight = both ? titleSize.Height + noteSize.Height + 2 : titleSize.Height;
        int y = (int)(area.Y + (area.Height - blockHeight) / 2f);
        var titleRect = new Rectangle((int)area.X, y, (int)area.Width, titleSize.Height);
        const TextFormatFlags flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding;
        TextRenderer.DrawText(g, title, Font, titleRect, titleColor, flags);
        if (both)
            TextRenderer.DrawText(g, note, small, new Rectangle((int)area.X, y + titleSize.Height + 2, (int)area.Width, noteSize.Height), noteColor, flags);
    }
}

/// <summary>A small themed question with an optional "Do not show this again" box (in place of a MessageBox).</summary>
internal sealed class ThemedDialog : Form
{
    private readonly CheckBox? _doNotShow;

    public bool DoNotShowAgain => _doNotShow?.Checked == true;

    public ThemedDialog(string caption, string heading, string message, string confirmText, string cancelText,
        bool offerDoNotShowAgain, Color accent)
    {
        Text = caption;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        StartPosition = FormStartPosition.CenterParent;
        MaximizeBox = MinimizeBox = false;
        ShowInTaskbar = false;
        AutoScaleMode = AutoScaleMode.None;
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;
        BackColor = DaocTheme.Panel;
        ForeColor = DaocTheme.Text;
        Font = new Font(DaocTheme.Serif, 9.5f);
        Padding = new Padding(0);

        var layout = new TableLayoutPanel
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 1,
            Padding = new Padding(22, 18, 22, 16),
            BackColor = DaocTheme.Panel,
            Dock = DockStyle.Fill,
        };
        layout.Controls.Add(new Panel { Height = 3, Width = 460, BackColor = accent, Margin = new Padding(0, 0, 0, 12) });
        layout.Controls.Add(new Label
        {
            AutoSize = true,
            MaximumSize = new Size(460, 0),
            Text = heading,
            Font = new Font(DaocTheme.Serif, 13f, FontStyle.Bold),
            ForeColor = accent == DaocTheme.Crimson ? DaocTheme.CrimsonLight : DaocTheme.GoldLight,
            Margin = new Padding(0, 0, 0, 10),
        });
        layout.Controls.Add(new Label
        {
            AutoSize = true,
            MaximumSize = new Size(460, 0),
            Text = message,
            ForeColor = DaocTheme.Parchment,
            Margin = new Padding(0, 0, 0, 14),
            UseMnemonic = false,
        });
        if (offerDoNotShowAgain)
        {
            _doNotShow = new ThemeCheckBox
            {
                AutoSize = true,
                Text = "Do not show this again",
                ForeColor = DaocTheme.Muted,
                Font = new Font(DaocTheme.Serif, 8.75f),
                Margin = new Padding(0, 0, 0, 12),
            };
            layout.Controls.Add(_doNotShow);
        }
        var buttons = new FlowLayoutPanel
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            FlowDirection = FlowDirection.RightToLeft,
            WrapContents = false,
            Dock = DockStyle.Fill,
            Margin = new Padding(0),
            BackColor = DaocTheme.Panel,
        };
        var cancel = new RuneButton { Text = cancelText, AutoSize = true, MinimumSize = new Size(120, 34), DialogResult = DialogResult.Cancel, ShowOrnaments = false };
        var confirm = new RuneButton { Text = confirmText, AutoSize = true, MinimumSize = new Size(150, 34), DialogResult = DialogResult.OK, Accent = accent };
        buttons.Controls.Add(cancel);
        buttons.Controls.Add(confirm);
        layout.Controls.Add(buttons);
        Controls.Add(layout);
        AcceptButton = confirm;
        CancelButton = cancel;
        UiScale.Apply(this);
    }
}

/// <summary>
/// The tabs, painted entirely by the launcher (UserPaint): the native control drew a white strip beside the tab headers
/// and a white frame round the page. Headers are dark wood with gold text; the page sits in a thin gold-brown frame.
/// </summary>
internal sealed class DaocTabControl : TabControl
{
    private int _hot = -1;

    public DaocTabControl()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer |
                 ControlStyles.ResizeRedraw, true);
        SizeMode = TabSizeMode.Fixed;
        ItemSize = new Size(160, 30);
        Padding = new Point(8, 3);
        Font = new Font(DaocTheme.Serif, 9.5f, FontStyle.Bold);
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        int hot = -1;
        for (int i = 0; i < TabCount; i++)
            if (GetTabRect(i).Contains(e.Location)) hot = i;
        if (hot != _hot) { _hot = hot; Invalidate(); }
    }

    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); _hot = -1; Invalidate(); }
    protected override void OnSelectedIndexChanged(EventArgs e) { base.OnSelectedIndexChanged(e); Invalidate(); }

    protected override void OnPaintBackground(PaintEventArgs e)
    {
        using var back = new SolidBrush(DaocTheme.StoneDark);
        e.Graphics.FillRectangle(back, ClientRectangle);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        using (var back = new SolidBrush(DaocTheme.StoneDark))
            g.FillRectangle(back, ClientRectangle);
        if (TabCount == 0)
            return;

        // the page's frame
        Rectangle page = DisplayRectangle;
        page.Inflate(2, 2);
        using (var panel = new SolidBrush(DaocTheme.Panel))
            g.FillRectangle(panel, page);
        using (var frame = new Pen(Color.FromArgb(116, 88, 48)))
            g.DrawRectangle(frame, page.X, page.Y, Math.Max(0, page.Width - 1), Math.Max(0, page.Height - 1));

        for (int i = 0; i < TabCount; i++)
        {
            bool selected = i == SelectedIndex;
            Rectangle tab = GetTabRect(i);
            tab.Inflate(-1, 0);
            if (selected)
                tab.Height += 2;                             // (joins the page)
            Color top = selected ? Color.FromArgb(86, 70, 44) : i == _hot ? Color.FromArgb(62, 55, 43) : Color.FromArgb(47, 43, 36);
            Color bottom = selected ? DaocTheme.Panel : Color.FromArgb(25, 24, 21);
            using (var fill = new LinearGradientBrush(new Rectangle(tab.X, tab.Y, Math.Max(1, tab.Width), Math.Max(1, tab.Height)), top, bottom, 90f))
                g.FillRectangle(fill, tab);
            using (var border = new Pen(selected ? DaocTheme.Gold : DaocTheme.Iron))
            {
                g.DrawLine(border, tab.Left, tab.Bottom - 1, tab.Left, tab.Top);
                g.DrawLine(border, tab.Left, tab.Top, tab.Right - 1, tab.Top);
                g.DrawLine(border, tab.Right - 1, tab.Top, tab.Right - 1, tab.Bottom - 1);
            }
            TextRenderer.DrawText(g, TabPages[i].Text.ToUpperInvariant(), Font, tab,
                selected ? DaocTheme.GoldLight : i == _hot ? DaocTheme.Parchment : DaocTheme.Muted,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis);
        }
    }
}

/// <summary>A drop-down list in the launcher's colours, the closed box and its arrow included.</summary>
internal sealed class DarkComboBox : ComboBox
{
    public DarkComboBox()
    {
        DropDownStyle = ComboBoxStyle.DropDownList;
        FlatStyle = FlatStyle.Flat;
        DrawMode = DrawMode.OwnerDrawFixed;
        BackColor = DaocTheme.StoneDark;
        ForeColor = DaocTheme.Parchment;
        Font = new Font(DaocTheme.Serif, 9f);
        ItemHeight = Font.Height + 6;
    }

    protected override void OnFontChanged(EventArgs e)
    {
        base.OnFontChanged(e);
        ItemHeight = Font.Height + 6;                        // (UiScale enlarges the font: the rows follow)
    }

    protected override void OnDrawItem(DrawItemEventArgs e)
    {
        bool edit = (e.State & DrawItemState.ComboBoxEdit) != 0;
        bool selected = !edit && (e.State & DrawItemState.Selected) != 0;
        using (var back = new SolidBrush(selected ? Color.FromArgb(90, 72, 43) : DaocTheme.StoneDark))
            e.Graphics.FillRectangle(back, e.Bounds);
        if (e.Index >= 0 && e.Index < Items.Count)
        {
            var text = new Rectangle(e.Bounds.X + 4, e.Bounds.Y, Math.Max(1, e.Bounds.Width - 6), e.Bounds.Height);
            TextRenderer.DrawText(e.Graphics, GetItemText(Items[e.Index]), Font, text,
                selected ? DaocTheme.GoldLight : Enabled ? DaocTheme.Parchment : DaocTheme.Muted,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        }
    }

    protected override void WndProc(ref Message m)
    {
        base.WndProc(ref m);
        if (m.Msg != 0x000F || !IsHandleCreated || Width < 10)      // WM_PAINT: the arrow and border over the system's
            return;
        using var g = Graphics.FromHwnd(Handle);
        int arrow = Math.Max(14, SystemInformation.HorizontalScrollBarArrowWidth + 2);
        // (claude 2026-12-14) the whole closed box is ours: Windows paints the flat list's face white on some themes
        using (var face = new SolidBrush(DaocTheme.StoneDark))
            g.FillRectangle(face, 0, 0, Width, Height);
        if (SelectedIndex >= 0)
            TextRenderer.DrawText(g, GetItemText(SelectedItem), Font, new Rectangle(5, 0, Math.Max(1, Width - arrow - 8), Height),
                Enabled ? DaocTheme.Parchment : DaocTheme.Muted,
                TextFormatFlags.Left | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix);
        var button = new Rectangle(Width - arrow - 1, 1, arrow, Height - 2);
        using (var fill = new SolidBrush(Color.FromArgb(47, 43, 36)))
            g.FillRectangle(fill, button);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        float cx = button.X + button.Width / 2f, cy = Height / 2f, size = Math.Max(3f, Height / 8f);
        using (var chevron = new SolidBrush(Enabled ? DaocTheme.Gold : DaocTheme.Iron))
            g.FillPolygon(chevron, new[] { new PointF(cx - size, cy - size / 2), new PointF(cx + size, cy - size / 2), new PointF(cx, cy + size / 2 + 1) });
        g.SmoothingMode = SmoothingMode.None;
        using var border = new Pen(Focused ? DaocTheme.Gold : Color.FromArgb(96, 82, 60));
        g.DrawRectangle(border, 0, 0, Width - 1, Height - 1);
    }
}

/// <summary>A check box sized with room to spare for its glyph and bold serif text (the system's measure clipped ~3px).</summary>
internal sealed class ThemeCheckBox : CheckBox
{
    public ThemeCheckBox()
    {
        AutoSize = true;
        ForeColor = DaocTheme.Parchment;
        Cursor = Cursors.Hand;
    }

    public override Size GetPreferredSize(Size proposedSize)
    {
        Size basic = base.GetPreferredSize(proposedSize);
        Size text = TextRenderer.MeasureText(string.IsNullOrEmpty(Text) ? " " : Text, Font);
        return new Size(Math.Max(basic.Width, text.Width + Font.Height + 10), Math.Max(basic.Height, text.Height + 2));
    }
}

/// <summary>A thin bar: a share of the whole (who is online, per realm), in the realm's colour.</summary>
internal sealed class ShareBar : Control
{
    private float _share;

    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public float Share
    {
        get => _share;
        set { _share = Math.Clamp(value, 0f, 1f); Invalidate(); }
    }

    [Browsable(false)]
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public Color Accent { get; set; } = DaocTheme.Gold;

    public ShareBar()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        Height = 6;
        TabStop = false;
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        using (var track = new SolidBrush(Color.FromArgb(18, 17, 15)))
            e.Graphics.FillRectangle(track, ClientRectangle);
        int width = (int)Math.Round(Width * _share);
        if (width > 0)
        {
            using var fill = new LinearGradientBrush(new Rectangle(0, 0, Math.Max(1, Width), Math.Max(1, Height)),
                ControlPaint.Light(Accent, 0.3f), Accent, 90f);
            e.Graphics.FillRectangle(fill, 0, 0, width, Height);
        }
        using var edge = new Pen(Color.FromArgb(70, 62, 48));
        e.Graphics.DrawRectangle(edge, 0, 0, Math.Max(0, Width - 1), Math.Max(0, Height - 1));
    }
}

/// <summary>The launcher's read-only grids, styled alike.</summary>
internal static class ThemeGrid
{
    internal static void Apply(DataGridView grid)
    {
        grid.Dock = DockStyle.Fill;
        grid.ReadOnly = true;
        grid.AllowUserToAddRows = false;
        grid.AllowUserToDeleteRows = false;
        grid.AllowUserToResizeRows = false;
        grid.AutoGenerateColumns = false;
        grid.RowHeadersVisible = false;
        grid.MultiSelect = false;
        grid.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
        grid.BackgroundColor = DaocTheme.StoneDark;
        grid.BorderStyle = BorderStyle.None;
        grid.CellBorderStyle = DataGridViewCellBorderStyle.SingleHorizontal;
        grid.GridColor = Color.FromArgb(58, 54, 46);
        grid.EnableHeadersVisualStyles = false;
        grid.ColumnHeadersBorderStyle = DataGridViewHeaderBorderStyle.Single;
        grid.ColumnHeadersDefaultCellStyle = new DataGridViewCellStyle
        {
            BackColor = Color.FromArgb(61, 54, 43),
            ForeColor = DaocTheme.GoldLight,
            SelectionBackColor = Color.FromArgb(61, 54, 43),
            SelectionForeColor = DaocTheme.GoldLight,
            Font = new Font(DaocTheme.Serif, 8.5f, FontStyle.Bold),
            Padding = new Padding(4, 2, 2, 2),
        };
        grid.DefaultCellStyle = new DataGridViewCellStyle
        {
            BackColor = Color.FromArgb(33, 31, 28),
            ForeColor = DaocTheme.Text,
            SelectionBackColor = Color.FromArgb(90, 72, 43),
            SelectionForeColor = DaocTheme.GoldLight,
            Padding = new Padding(4, 2, 2, 2),
            Font = new Font(DaocTheme.Serif, 8.5f),
        };
        grid.AlternatingRowsDefaultCellStyle = new DataGridViewCellStyle { BackColor = Color.FromArgb(40, 37, 32) };
        grid.ColumnHeadersHeight = 30;
        grid.RowTemplate.Height = 26;
    }

    internal static DataGridViewTextBoxColumn Column(string header, string property, int width,
        DataGridViewAutoSizeColumnMode mode = DataGridViewAutoSizeColumnMode.None) => new()
    {
        HeaderText = header,
        DataPropertyName = property,
        Width = width,
        MinimumWidth = Math.Min(width, 40),
        AutoSizeMode = mode,
        FillWeight = Math.Max(1, width),            // (Fill columns share the spare width in proportion to their width)
        SortMode = DataGridViewColumnSortMode.Programmatic,
    };
}
