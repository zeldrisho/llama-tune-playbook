# Fixed synthetic patch tasks. The model supplies only a .NET regex, never executable code.
$qualityTasks = @(
    @{
        Id = 'inventory-sku'
        Prompt = @'
Fix the regex in IsSku(s) => Regex.IsMatch(s, @"[A-Z]+-\d+").
Accept only whole strings consisting of exactly two uppercase ASCII letters, a hyphen,
and four ASCII digits. Reject trailing newlines, spaces, and non-ASCII digits.
'@
        Checks = @(
            @{ Input = 'AB-0027'; Expected = $true }
            @{ Input = 'ZZ-9999'; Expected = $true }
            @{ Input = 'ABC-0027'; Expected = $false }
            @{ Input = ' AB-0027'; Expected = $false }
            @{ Input = 'Ab-0027'; Expected = $false }
            @{ Input = 'ÉB-0027'; Expected = $false }
            @{ Input = 'AB-027'; Expected = $false }
            @{ Input = 'AB-00271'; Expected = $false }
            @{ Input = "AB-0027`n"; Expected = $false }
            @{ Input = "AB-002$([char]0x0667)"; Expected = $false }
        )
    }
    @{
        Id = 'shipment-record'
        Prompt = @'
Fix the pattern used by Parse(s) => Regex.Match(s, @"(?<zone>.*):(?<count>.*)").
Match a whole shipment record: a zone of one or more lowercase ASCII letters, a colon,
and a count of one or more ASCII digits. Keep both named captures, zone and count.
Reject all other inputs (including a trailing newline).
'@
        Checks = @(
            @{ Input = 'west:004'; Expected = @{ zone = 'west'; count = '004' } }
            @{ Input = 'a:9'; Expected = @{ zone = 'a'; count = '9' } }
            @{ Input = 'west:4:5'; Expected = $false }
            @{ Input = 'West:4'; Expected = $false }
            @{ Input = 'w2:4'; Expected = $false }
            @{ Input = 'wést:4'; Expected = $false }
            @{ Input = "west:4$([char]0x0667)"; Expected = $false }
            @{ Input = ':4'; Expected = $false }
            @{ Input = 'west:'; Expected = $false }
            @{ Input = "west:4`n"; Expected = $false }
        )
    }
    @{
        Id = 'label-cleanup'
        Prompt = @'
Fix CleanLabel(s) => Regex.Replace(s, @" +", "-") by changing only the regex.
Replace each maximal run of ASCII spaces, tabs, or underscores with one hyphen,
anywhere in the string. Keep all other characters, even existing hyphens and newlines.
'@
        Replace = $true
        Checks = @(
            @{ Input = "red _`t blue"; Expected = 'red-blue' }
            @{ Input = '_red__blue_'; Expected = '-red-blue-' }
            @{ Input = 'red--blue'; Expected = 'red--blue' }
            @{ Input = "red`nblue"; Expected = "red`nblue" }
            @{ Input = "red$([char]0x00A0)blue"; Expected = "red$([char]0x00A0)blue" }
            @{ Input = "___ `t"; Expected = '-' }
            @{ Input = ''; Expected = '' }
        )
    }
)

function Test-CodingPatch($Task, [string] $Pattern) {
    # Accept a single pattern, including when the model wraps it in Markdown.
    $Pattern = $Pattern.Trim()
    if ($Pattern -cmatch '\A```(?:regex|regexp|text)?\r?\n([^\r\n]+)\r?\n```\z' -or
        $Pattern -cmatch '\A`([^`\r\n]+)`\z') { $Pattern = $Matches[1] }
    if ([string]::IsNullOrWhiteSpace($Pattern) -or $Pattern.Length -gt 256 -or $Pattern -match '[\r\n]') { return $false }
    try {
        $regex = [regex]::new($Pattern, 'CultureInvariant, NonBacktracking', [timespan]::FromMilliseconds(100))
        foreach ($check in $Task.Checks) {
            if ($Task.Replace) {
                if ($regex.Replace($check.Input, '-') -cne $check.Expected) { return $false }
            } else {
                $match = $regex.Match($check.Input)
                if ($check.Expected -is [bool]) {
                    if ($match.Success -ne $check.Expected) { return $false }
                } else {
                    if (!$match.Success) { return $false }
                    foreach ($group in $check.Expected.Keys) {
                        if ($match.Groups[$group].Value -cne $check.Expected[$group]) { return $false }
                    }
                }
            }
        }
        return $true
    } catch [ArgumentException], [NotSupportedException], [Text.RegularExpressions.RegexMatchTimeoutException] {
        return $false
    }
}
