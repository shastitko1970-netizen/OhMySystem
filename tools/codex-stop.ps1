# Compatible with Windows PowerShell 5.1. All three hooks accept {}.
$ErrorActionPreference = 'Stop'
function Get-CanonicalPath([string] $path) {
    $path = $path.Replace('/', '\')
    if ($path.StartsWith('\\?\UNC\', [StringComparison]::OrdinalIgnoreCase)) {
        $path = '\\' + $path.Substring(8)
    } elseif ($path.StartsWith('\\?\')) {
        $path = $path.Substring(4)
    }
    return [IO.Path]::GetFullPath($path).TrimEnd('\')
}
try {
    $utf8 = [Text.UTF8Encoding]::new($false)
    [Console]::InputEncoding = $utf8
    $payload = [Console]::In.ReadToEnd() | ConvertFrom-Json
    if ($payload.agent_id -or $payload.agent_type -or $payload.subagent_id -or !$payload.cwd -or
        !$payload.session_id -or !$payload.turn_id -or !$env:LOCALAPPDATA) { return }

    $extension = switch ($payload.hook_event_name) {
        'UserPromptSubmit' { 'start' }
        'Stop' { 'reply' }
        'Interrupt' { 'cancel' }
        default { return }
    }
    $project = Get-CanonicalPath (Split-Path -Parent $PSScriptRoot)
    $cwd = Get-CanonicalPath $payload.cwd
    if ($cwd -ne $project) { return }

    $pending = Join-Path $env:LOCALAPPDATA 'IslandBot\pending'
    # Only a running reader holds this byte-range lock. A stale file after
    # a crash must never cause new messages to be spooled to disk.
    $marker = [IO.File]::Open((Join-Path $pending 'reader.lock'), 'Open', 'ReadWrite', 'ReadWrite')
    try {
        try {
            $marker.Lock(0, 1)
            $marker.Unlock(0, 1)
            return
        } catch [IO.IOException] {
            if (($_.Exception.HResult -band 0xffff) -ne 33) { return }
        }
    } finally { $marker.Dispose() }

    $key = "$($payload.session_id)/$($payload.turn_id)"
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $digest = [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($key))).Replace('-', '')
    } finally { $sha.Dispose() }

    $message = if ($extension -eq 'reply' -and $payload.last_assistant_message -is [string]) {
        $payload.last_assistant_message
    } else { '' }
    $temp = Join-Path $pending ("$digest-" + [Guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($temp, $message, $utf8)
        [IO.File]::Move($temp, (Join-Path $pending "$digest.$extension"))
    } finally { [IO.File]::Delete($temp) }
} catch {
    # Never include private payloads in logs or interrupt the Codex turn.
} finally {
    [Console]::Out.WriteLine('{}')
}
