using System.Text.Json;
using System.Text.Json.Nodes;

namespace AgyPager.Core;

public sealed record HookConfigurationChange(bool Changed, string? BackupPath = null);

public sealed class AntigravityHookConfiguration
{
    public const string HookKey = "agypager";
    private static readonly JsonSerializerOptions PrettyOptions = new() { WriteIndented = true };

    public string HooksPath { get; }

    public AntigravityHookConfiguration(string? hooksPath = null)
    {
        HooksPath = hooksPath ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
            ".gemini", "config", "hooks.json");
    }

    public static AntigravityHookConfiguration ForWorkspace(string workspaceRoot) =>
        new(Path.Combine(workspaceRoot, ".agents", "hooks.json"));

    public bool IsInstalled()
    {
        if (!File.Exists(HooksPath)) return false;
        try
        {
            var root = JsonNode.Parse(File.ReadAllText(HooksPath)) as JsonObject;
            var entry = root?[HookKey] as JsonObject;
            if (entry is null) return false;
            return entry["enabled"]?.GetValue<bool>() ?? true;
        }
        catch
        {
            return false;
        }
    }

    public HookConfigurationChange Install(string command, bool gateToolApproval = true, DateTimeOffset? now = null)
    {
        var existing = File.Exists(HooksPath) ? File.ReadAllText(HooksPath) : null;
        var root = existing is not null ? (JsonNode.Parse(existing) as JsonObject ?? new JsonObject()) : new JsonObject();

        var spec = MakeHookSpec(command, gateToolApproval);
        if (root[HookKey] is JsonObject current && JsonNode.DeepEquals(current, spec))
        {
            return new HookConfigurationChange(false);
        }

        root[HookKey] = spec;
        var directory = Path.GetDirectoryName(HooksPath)!;
        Directory.CreateDirectory(directory);

        var backupPath = CreateBackup(existing, directory, now ?? DateTimeOffset.UtcNow);
        File.WriteAllText(HooksPath, root.ToJsonString(PrettyOptions));
        return new HookConfigurationChange(true, backupPath);
    }

    public HookConfigurationChange Uninstall(DateTimeOffset? now = null)
    {
        if (!File.Exists(HooksPath)) return new HookConfigurationChange(false);
        var existing = File.ReadAllText(HooksPath);
        var root = JsonNode.Parse(existing) as JsonObject;
        if (root is null || !root.Remove(HookKey))
        {
            return new HookConfigurationChange(false);
        }

        var directory = Path.GetDirectoryName(HooksPath)!;
        var backupPath = CreateBackup(existing, directory, now ?? DateTimeOffset.UtcNow);
        if (root.Count == 0)
        {
            File.Delete(HooksPath);
        }
        else
        {
            File.WriteAllText(HooksPath, root.ToJsonString(PrettyOptions));
        }
        return new HookConfigurationChange(true, backupPath);
    }

    private static string? CreateBackup(string? existing, string directory, DateTimeOffset now)
    {
        if (existing is null) return null;
        var backupPath = Path.Combine(directory, $"hooks.json.agypager-backup-{now.ToUnixTimeSeconds()}");
        File.WriteAllText(backupPath, existing);
        return backupPath;
    }

    private static JsonObject MakeHookSpec(string command, bool gateToolApproval)
    {
        var quoted = command.Contains(' ') ? $"\"{command}\"" : command;
        JsonArray FlatHandler() => new(new JsonObject
        {
            ["type"] = "command",
            ["command"] = quoted,
            ["timeout"] = 10
        });

        var preToolCmd = gateToolApproval ? $"{quoted} --gate" : quoted;
        var preToolTimeout = gateToolApproval ? 3600 : 10;

        return new JsonObject
        {
            ["enabled"] = true,
            ["SessionStart"] = FlatHandler(),
            ["PreInvocation"] = FlatHandler(),
            ["PostInvocation"] = FlatHandler(),
            ["Stop"] = FlatHandler(),
            ["PreToolUse"] = new JsonArray(new JsonObject
            {
                ["matcher"] = "*",
                ["hooks"] = new JsonArray(new JsonObject
                {
                    ["type"] = "command",
                    ["command"] = preToolCmd,
                    ["timeout"] = preToolTimeout
                })
            }),
            ["PostToolUse"] = new JsonArray(new JsonObject
            {
                ["matcher"] = "*",
                ["hooks"] = FlatHandler()
            })
        };
    }
}
