namespace AgyPager.Core;

public static class ToolStepSanitizer
{
    public const int MaxLength = 120;

    public static string? SanitizedForTransport(string? raw)
    {
        if (string.IsNullOrEmpty(raw))
        {
            return null;
        }

        var singleLine = raw
            .Replace("\r\n", " ", StringComparison.Ordinal)
            .Replace("\n", " ", StringComparison.Ordinal)
            .Replace("\r", " ", StringComparison.Ordinal)
            .Trim();

        if (string.IsNullOrEmpty(singleLine))
        {
            return null;
        }

        return singleLine.Length <= MaxLength
            ? singleLine
            : string.Concat(singleLine.AsSpan(0, MaxLength - 1), "…");
    }
}
