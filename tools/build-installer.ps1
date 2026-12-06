# Requires PowerShell 7 and Inno Setup 6.3 or later.
[CmdletBinding()]
param([switch] $SmokeTest, [string] $Compiler)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$payload = Join-Path $root 'dist'
$tools = Join-Path $root '.tools'
$null = New-Item -Type Directory -Path $tools -Force
if (!$Compiler) {
  $Compiler = @(
    (Get-Command ISCC.exe -ErrorAction SilentlyContinue).Source
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
    "$([Environment]::GetFolderPath('ProgramFilesX86'))\Inno Setup 6\ISCC.exe"
  ) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1
}
if (!$Compiler) { throw 'Install Inno Setup 6.3+ or provide -Compiler ...\ISCC.exe' }
$exe = Get-Item -LiteralPath (Join-Path $payload 'OhMySystem.exe')
$build = $exe.VersionInfo.ProductVersion
if ($build -cnotmatch '\A((0|[1-9]\d{0,4})\.(0|[1-9]\d{0,4})\.(0|[1-9]\d{0,4})(?:-(?:alpha|beta|rc)\.[1-9]\d{0,6})?)\+(\d{1,5})\z') { throw 'Invalid application version' }
$version = $Matches[1]
$fileVersion = @($Matches[2],$Matches[3],$Matches[4],$Matches[5])
if ($fileVersion | Where-Object { [int]$_ -gt 65535 }) { throw 'Windows version component out of range' }
$flags = @('/Q', "/DAppVersion=$version", "/DFileVersion=$($fileVersion -join '.')")
$artifact = Join-Path $tools "OhMySystem-$version-windows-x64-setup.exe"
if ($SmokeTest) {
  $flags += '/DSmokeTest'
  $artifact = Join-Path $tools 'OhMySystem-Smoke.exe'
} else {
  $manifest = Get-Content -LiteralPath "$root\pubspec.yaml"
  if ($manifest -notcontains "version: $build") { throw 'Version mismatch between dist and pubspec.yaml' }
  if (!(Select-String -SimpleMatch -Quiet -Path "$root\lib\updates.dart" -Pattern "const islandVersion = '$version';")) {
    throw 'Bump the update checker version in lib/updates.dart'
  }
  if (!(Select-String -SimpleMatch -Quiet -Path "$payload\SOURCE.txt" -Pattern "Oh My System $version ")) {
    throw 'Update the distribution source link before building setup'
  }
  # Verify the exact payload against the previously built, reviewed portable archive.
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [IO.Compression.ZipFile]::OpenRead("$root\OhMySystem-$version-windows-x64.zip")
  try {
    $files = @(Get-ChildItem -LiteralPath $payload -File -Force -Recurse)
    if ($zip.Entries.Count -ne $files.Count) { throw 'ZIP and dist counts differ' }
    foreach ($f in $files) {
      $relative = [IO.Path]::GetRelativePath($payload, $f.FullName).Replace('\','/')
      $entry = $zip.GetEntry($relative)
      if (!$entry) { throw "Unexpected file $relative" }
      $stream = $entry.Open()
      try { $hash = (Get-FileHash -InputStream $stream).Hash } finally { $stream.Dispose() }
      if ($hash -ne (Get-FileHash -LiteralPath $f.FullName).Hash) { throw "ZIP differs for $relative" }
    }
  } finally { $zip.Dispose() }
}
& $Compiler @flags "$root\installer\IslandBot.iss"
if ($LASTEXITCODE -ne 0) { throw "ISCC exit code $LASTEXITCODE" }
if ($SmokeTest) {
  # Suppress shortcuts, registration, uninstall data, app launch and closing an existing instance.
  $dest = Join-Path $tools ('setup-test-' + [guid]::NewGuid().ToString('N'))
  $argsList = @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-',"/DIR=""$dest""")
  $process = Start-Process -FilePath $artifact -ArgumentList $argsList -PassThru -WindowStyle Hidden -Wait
  if ($process.ExitCode -ne 0) { throw "Setup exit code $($process.ExitCode)" }
  $source = @(Get-ChildItem -LiteralPath $payload -File -Recurse)
  $installed = @(Get-ChildItem -LiteralPath $dest -File -Recurse)
  if ($source.Count -ne $installed.Count) { throw 'Unexpected installed file count' }
  foreach ($file in $source) {
    $target = Join-Path $dest ([IO.Path]::GetRelativePath($payload,$file.FullName))
    if ((Get-FileHash -LiteralPath $target).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) {
      throw "Mismatch in $target"
    }
  }
  "Verified $($installed.Count) files in $dest"
} else {
  $hash = (Get-FileHash -LiteralPath $artifact).Hash.ToLowerInvariant()
  $hash + '  ' + (Split-Path $artifact -Leaf) | Set-Content -LiteralPath "$artifact.sha256" -Encoding ascii
  "$artifact  $hash"
}
