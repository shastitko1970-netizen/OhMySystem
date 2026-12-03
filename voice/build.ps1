#requires -Version 7.0
[CmdletBinding()]
param([switch]$Offline)
$ErrorActionPreference = 'Stop'
$revision = '074a32767c4e9a1088355399156372b38ee09354'
$work = Join-Path $PSScriptRoot '../.tools/voice59'
$source = Join-Path $work 'source'
$dist = Join-Path $work 'dist'
$target = Join-Path $work 'build'
New-Item -ItemType Directory -Force $source, $dist | Out-Null
Get-Content (Join-Path $PSScriptRoot 'upstream.lock') | ForEach-Object -Parallel {
    $ErrorActionPreference = 'Stop'
    $digest, $name = $_.Split(' ')
    $file = Join-Path $using:source $name
    if ((Test-Path -LiteralPath $file) -and (Get-FileHash -LiteralPath $file).Hash -eq $digest) { return }
    if ($using:Offline) { throw "Missing or damaged cached file $name" }
    New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
    $url = "https://raw.githubusercontent.com/dkaraush/tinyasr/$using:revision/$name"
    curl.exe --max-time 150 --retry 3 -fsSL $url -o "$file.part"
    if ($LASTEXITCODE -or (Get-FileHash -LiteralPath "$file.part").Hash -ne $digest) {
        throw "Could not verify $name"
    }
    Move-Item -LiteralPath "$file.part" -Destination $file -Force
} -ThrottleLimit 5
# Parallel errors must never let an old, unverified cache enter the build.
foreach ($line in Get-Content (Join-Path $PSScriptRoot 'upstream.lock')) {
    $digest, $name = $line.Split(' ')
    if ((Get-FileHash -LiteralPath (Join-Path $source $name)).Hash -ne $digest) { throw "Invalid $name" }
}
foreach ($name in 'en-ru-uk.tzf','silero_vad.onnx') {
    $inputFile = [IO.File]::OpenRead((Join-Path $source "models/$name.gz"))
    try {
        $gzip = [IO.Compression.GZipStream]::new($inputFile, [IO.Compression.CompressionMode]::Decompress)
        try {
            $output = [IO.File]::Create((Join-Path $dist $name))
            try { $gzip.CopyTo($output) } finally { $output.Dispose() }
        } finally { $gzip.Dispose() }
    } finally { $inputFile.Dispose() }
}
cargo build --release --manifest-path (Join-Path $PSScriptRoot 'Cargo.toml') --offline --locked --target-dir $target
if ($LASTEXITCODE) { throw 'Could not build island_voice.dll' }
Copy-Item (Join-Path $target 'release/island_voice.dll') $dist -Force
Copy-Item (Join-Path $PSScriptRoot 'TinyASR.txt') $dist -Force
Get-ChildItem $dist | Select-Object Name, Length
