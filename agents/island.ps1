# Passive event adapter. Never forward prompts, command lines, responses or file contents.
param(
 [ValidateSet('claude','cursor','gemini','antigravity')][string]$Agent,
 [ValidateSet('start','step','attention','done','cancel')][string]$Phase
)
$ErrorActionPreference='Stop'
# Only the prompt-submission hook in Cursor requires an explicit passthrough.
# No tool approval, decision, command or follow-up is returned by this adapter.
$cursorPrompt = $Agent -eq 'cursor' -and $Phase -eq 'start'
try {
 [Console]::InputEncoding=[Text.UTF8Encoding]::new($false)
 $inputJson=[Console]::In.ReadToEnd()
 if($inputJson.Length -gt 4194304){return}
 $data=$inputJson|ConvertFrom-Json
 $id=@($data.session_id,$data.conversation_id,$data.conversationId) | Where-Object {$_ -is [string] -and $_} | Select-Object -First 1
 if(!$id -or !$Agent -or !$Phase -or !$env:LOCALAPPDATA){return}
 if($data.status -in 'aborted','error','cancelled','canceled','failed'){$Phase='cancel'}
 $project=if($data.cwd){$data.cwd}elseif($data.workspace_roots){$data.workspace_roots[0]}elseif($data.workspacePaths){$data.workspacePaths[0]}
 if($project -isnot [string]){$project=''}
 $project=$project.TrimEnd([char[]]'\/').Split([char[]]'\/')[-1]
 if($project.Length -gt 96 -or $project -match '[\x00-\x1f:]'){$project=''}
 $tool=if($data.tool_name){$data.tool_name}else{$data.toolName}
 if($tool -isnot [string] -or $tool -cnotmatch '\A[a-zA-Z0-9_.:-]{1,64}\z'){$tool=''}
 $sha=[Security.Cryptography.SHA256]::Create()
 try{$session=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($id))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
 $folder=Join-Path $env:LOCALAPPDATA "IslandBot\signals\$Agent"
 $lease=Get-Item -LiteralPath (Join-Path $folder 'active')
 if(([DateTime]::UtcNow-$lease.LastWriteTimeUtc).TotalSeconds -gt 35){return}
 $file=Join-Path $folder ([Guid]::NewGuid().ToString('N'))
 $event=@{session=$session;phase=$Phase;project=$project;tool=$tool}|ConvertTo-Json -Compress
 [IO.File]::WriteAllText("$file.tmp",$event,[Text.UTF8Encoding]::new($false))
 [IO.File]::Move("$file.tmp","$file.json")
} catch { }
finally {
 if($cursorPrompt){'{"continue":true}'}else{'{}'}
}
