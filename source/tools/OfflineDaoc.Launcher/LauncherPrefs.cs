using System.Text.Json;
using System.Text.Json.Nodes;

namespace OfflineDaoc.Launcher;

/// <summary>
/// The launcher's own preferences (not the game's): data\launcher-options.json in the server root. Kept out of the
/// game database on purpose - the database is per world (switching worlds moves it), a new Hardcore world clears its
/// offline_local_options table, and the cloud save carries the database to other computers. A preference such as
/// "do not explain the worlds again" belongs to this install, whichever world is in play.
/// </summary>
internal sealed class LauncherPrefs
{
    private readonly string _path;

    public LauncherPrefs(string path) => _path = path;

    /// <summary>Skip the explanation shown before switching between the Standard and Hardcore worlds.</summary>
    public bool SkipWorldExplain
    {
        get => ReadBool("skip_world_explain");
        set => WriteBool("skip_world_explain", value);
    }

    private bool ReadBool(string key)
    {
        try
        {
            if (!File.Exists(_path))
                return false;
            JsonNode? node = JsonNode.Parse(File.ReadAllText(_path));
            return node?[key] is JsonValue value && value.TryGetValue(out bool result) && result;
        }
        catch (Exception)
        {
            return false;                                // (an unreadable file: the defaults)
        }
    }

    private void WriteBool(string key, bool value)
    {
        try
        {
            JsonObject root = new();
            if (File.Exists(_path))
            {
                try { root = JsonNode.Parse(File.ReadAllText(_path)) as JsonObject ?? new JsonObject(); }
                catch (JsonException) { root = new JsonObject(); }
            }
            root[key] = value;
            Directory.CreateDirectory(Path.GetDirectoryName(_path)!);
            string temporary = _path + ".tmp";
            File.WriteAllText(temporary, root.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));
            File.Move(temporary, _path, true);
        }
        catch (Exception)
        {
            // (a read-only folder: the choice is not remembered - nothing else depends on it)
        }
    }
}
