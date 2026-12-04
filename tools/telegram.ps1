$ErrorActionPreference='Stop'
$dir = Join-Path $PSScriptRoot '../.tools/telegram'
New-Item -ItemType Directory -Force $dir | Out-Null
$zip = Join-Path $dir 'tdlib.zip'
if (!(Test-Path $zip)) {
  Invoke-WebRequest 'https://api.nuget.org/v3-flatcontainer/tdlib.native.win-x64/1.8.71/tdlib.native.win-x64.1.8.71.nupkg' -OutFile $zip
}
if ((Get-FileHash $zip).Hash -ne '4135DB43A402731A03316FCF3BEC24859B6CD41A9A91AD077762E847F7EF1F9C') { throw 'TDLib checksum mismatch' }
Expand-Archive -LiteralPath $zip -DestinationPath $dir -Force
Copy-Item "$dir/runtimes/win-x64/native/*.dll" $dir
@('TDLib 1.8.71, copyright 2018-2026 TDLib authors and tdlib.native contributors','https://github.com/ForNeVeR/tdlib.native',(Get-Content "$dir/LICENSE.txt" -Raw),'OpenSSL 3, Apache License 2.0, https://www.openssl.org/',(Invoke-RestMethod https://raw.githubusercontent.com/openssl/openssl/openssl-3.0/LICENSE.txt),'zlib, https://zlib.net/',(Invoke-RestMethod https://raw.githubusercontent.com/madler/zlib/v1.3.1/LICENSE)) | Set-Content "$dir/Telegram-LICENSE.txt" -Encoding utf8
