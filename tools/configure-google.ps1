# Run with PowerShell 7 as the same Windows user who runs OMS.
param([Parameter(Mandatory)][string]$DesktopJson)
$ErrorActionPreference = 'Stop'
$bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $DesktopJson).Path)
$client = ([Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json).installed
if (!$client.client_secret -or $client.client_id -notmatch '^[a-z0-9-]+\.apps\.googleusercontent\.com$') {
  throw 'Expected a Google Desktop OAuth JSON download.'
}
$folder = Join-Path $env:LOCALAPPDATA 'IslandBot'
[IO.Directory]::CreateDirectory($folder) | Out-Null
if (Test-Path -LiteralPath "$folder\google-session.dpapi") {
  throw 'Disconnect the Google account inside OMS before replacing the client.'
}
$entropy = [Text.Encoding]::UTF8.GetBytes('IslandBot/vault/v1')
$encrypted = [Security.Cryptography.ProtectedData]::Protect($bytes,$entropy,'CurrentUser')
[IO.File]::WriteAllBytes("$folder\google-client.dpapi",$encrypted)
'Restart OMS and open Settings > Services to sign in. Keep your original JSON private.'
