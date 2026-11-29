[CmdletBinding()]
param(
 [ValidateSet('Diagnose','Install','Test','Rollback')][string]$Action='Diagnose',
 [string]$ProxyUrl='http://127.0.0.1:7897',
 [string]$InstallDir=(Join-Path $env:LOCALAPPDATA 'CodexBrowserProxyFix'),
 [switch]$ReplaceExisting
)
$ErrorActionPreference='Stop'
$InstallDir=[IO.Path]::GetFullPath($InstallDir)
$marker=Join-Path $InstallDir 'install-state.json'
$launcher=Join-Path $InstallDir 'proxy-node-repl.exe'
function Notify-Environment {
 if(-not ('CodexFixNotify' -as [type])) {
  Add-Type 'using System; using System.Runtime.InteropServices; public static class CodexFixNotify { [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h,uint m,UIntPtr w,string l,uint f,uint t,out UIntPtr r); }'
 }
 $r=[UIntPtr]::Zero
 [void][CodexFixNotify]::SendMessageTimeout([IntPtr]65535,26,[UIntPtr]::Zero,'Environment',2,3000,[ref]$r)
}
function Get-OfficialRuntime {
 $packages=@(Get-AppxPackage -Name OpenAI.Codex | Sort-Object Version -Descending)
 foreach($package in $packages) {
  $candidate=Join-Path $package.InstallLocation 'app\resources\cua_node\bin\node_repl.exe'
  if(Test-Path -LiteralPath $candidate){return $candidate}
 }
 throw 'Supported Store/MSIX Codex runtime not found. Do not guess paths; this release supports packaged Windows x64 only.'
}
function Test-Launcher {
 if(-not (Test-Path -LiteralPath $marker)){throw 'No managed installation found.'}
 $state=Get-Content -LiteralPath $marker -Raw | ConvertFrom-Json
 if($state.tool -ne 'codex-browser-proxy-fix'){throw 'Unknown installation marker.'}
 if(($env:NO_PROXY -split ',') -contains '*'){Write-Warning 'Inherited NO_PROXY=* bypasses proxies. Review this existing setting before browser testing.'}
 & $launcher --proxy-launcher-self-test
 if($LASTEXITCODE -ne 0){throw 'Child proxy self-test failed.'}
 $start=New-Object Diagnostics.ProcessStartInfo
 $start.FileName=$launcher; $start.Arguments='--require-browser-access'
 $start.UseShellExecute=$false; $start.CreateNoWindow=$true
 $start.RedirectStandardInput=$true; $start.RedirectStandardOutput=$true; $start.RedirectStandardError=$true
 $process=New-Object Diagnostics.Process
 $process.StartInfo=$start
 try {
  [void]$process.Start()
  $stderr=$process.StandardError.ReadToEndAsync()
  $messages=@(
   @{jsonrpc='2.0';id=1;method='initialize';params=@{protocolVersion='2024-11-05';capabilities=@{};clientInfo=@{name='codex-proxy-transport-test';version='1.0'}}},
   @{jsonrpc='2.0';method='notifications/initialized'},
   @{jsonrpc='2.0';id=2;method='tools/list';params=@{}}
  )
  foreach($message in $messages) {
   $process.StandardInput.WriteLine(($message | ConvertTo-Json -Depth 8 -Compress));$process.StandardInput.Flush()
   if(-not $message.ContainsKey('id')){continue}
   $deadline=[DateTime]::UtcNow.AddSeconds(10)
   do {
    $line=$process.StandardOutput.ReadLineAsync()
    $remaining=[Math]::Max(1,[int]($deadline-[DateTime]::UtcNow).TotalMilliseconds)
    if(-not $line.Wait($remaining)){throw 'MCP handshake timed out; launcher was not enabled.'}
    if($null -eq $line.Result){throw 'Runtime closed its output before handshake completed.'}
    $response=$line.Result | ConvertFrom-Json
   } until($response.id -eq $message.id -or [DateTime]::UtcNow -ge $deadline)
   if($response.id -ne $message.id -or $response.error){throw 'MCP protocol verification failed.'}
   if($message.id -eq 2){Write-Output ('MCP initialize and tools/list passed. Tool count: '+@($response.result.tools).Count)}
  }
 } finally {
  if($process.Id -and -not $process.HasExited) {
   $process.StandardInput.Close()
   if(-not $process.WaitForExit(2000)){& taskkill.exe /PID $process.Id /T /F 2>$null | Out-Null}
  }
  $process.Dispose()
 }
 Write-Output 'Transport checks only. Actual Browser read/click/readback still required after restart.'
}
switch($Action) {
 'Diagnose' {
  $runtime=Get-OfficialRuntime
  $uri=[uri]$ProxyUrl
  $tcp=New-Object Net.Sockets.TcpClient
  try {$connect=$tcp.ConnectAsync($uri.Host,$uri.Port);$reachable=$connect.Wait(3000) -and $tcp.Connected} catch {$reachable=$false} finally {$tcp.Dispose()}
  [pscustomobject]@{OfficialRuntimeFound=Test-Path -LiteralPath $runtime;ProxyPortReachable=$reachable;Installed=Test-Path -LiteralPath $marker;UserOverrideConfigured=[bool][Environment]::GetEnvironmentVariable('CODEX_NODE_REPL_PATH','User')}
 }
 'Install' {
  $uri=[uri]$ProxyUrl
  if($uri.Scheme -ne 'http' -or -not $uri.IsLoopback -or $uri.UserInfo -or $uri.Query -or $uri.Fragment -or $uri.AbsolutePath -ne '/') {throw 'Use a credential-free loopback HTTP/mixed proxy URL, e.g. http://127.0.0.1:7897'}
  $runtime=Get-OfficialRuntime
  $parent=Split-Path -Parent $runtime
  if(-not [Environment]::Is64BitProcess){throw 'Run in 64-bit PowerShell.'}
  $compiler=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  if(-not (Test-Path -LiteralPath $compiler)){throw '.NET Framework C# compiler missing.'}
  if(Test-Path -LiteralPath $marker){throw 'Already installed. Run Test or Rollback first; the original backup will not be overwritten.'}
  if((Test-Path -LiteralPath $InstallDir) -and @(Get-ChildItem -LiteralPath $InstallDir -Force).Count){throw 'Installation directory is not empty; choose a new directory.'}
  $previous=[Environment]::GetEnvironmentVariable('CODEX_NODE_REPL_PATH','User')
  if($previous -and -not $ReplaceExisting){throw 'An existing launcher override is present. Review it first, then use -ReplaceExisting to explicitly replace and back it up.'}
  New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'src\ProxyNodeRepl.cs') -Destination (Join-Path $InstallDir 'ProxyNodeRepl.cs')
  @($ProxyUrl,$runtime) | Set-Content -LiteralPath (Join-Path $InstallDir 'launcher-settings.txt') -Encoding UTF8
  & $compiler /nologo /target:exe (('/out:')+$launcher) (Join-Path $InstallDir 'ProxyNodeRepl.cs')
  if($LASTEXITCODE -ne 0){throw 'Compilation failed; override not changed.'}
  $record=@{tool='codex-browser-proxy-fix';version='1.0';status='staged';previousOverride=$previous;launcher=$launcher;installedAt=[DateTime]::UtcNow.ToString('o')}
  $record | ConvertTo-Json | Set-Content -LiteralPath $marker -Encoding UTF8
  try {Test-Launcher} catch {Write-Warning 'Installation remains staged; existing override was not changed. Use Test to diagnose, or select a fresh InstallDir to retry.';throw}
  try {
   [Environment]::SetEnvironmentVariable('CODEX_NODE_REPL_PATH',$launcher,'User')
   Notify-Environment
  } catch {
   if([Environment]::GetEnvironmentVariable('CODEX_NODE_REPL_PATH','User') -eq $launcher){[Environment]::SetEnvironmentVariable('CODEX_NODE_REPL_PATH',$previous,'User')}
   throw
  }
  $record.status='enabled'
  $record | ConvertTo-Json | Set-Content -LiteralPath $marker -Encoding UTF8
  Write-Output 'Installed. Fully restart Codex from Start menu. No browser repair is claimed until actual page operations pass.'
 }
 'Test' {Test-Launcher}
 'Rollback' {
  $state=Get-Content -LiteralPath $marker -Raw | ConvertFrom-Json
  if($state.tool -ne 'codex-browser-proxy-fix'){throw 'Unknown installation marker.'}
  $current=[Environment]::GetEnvironmentVariable('CODEX_NODE_REPL_PATH','User')
  if($current -eq $state.previousOverride){Write-Output 'Previous override already active; no environment changes made.';return}
  if($current -ne $state.launcher){throw 'Override changed or removed by another tool; refusing to overwrite it.'}
  [Environment]::SetEnvironmentVariable('CODEX_NODE_REPL_PATH',$state.previousOverride,'User')
  Notify-Environment
  $state.status='rolledBack'
  $state | ConvertTo-Json | Set-Content -LiteralPath $marker -Encoding UTF8
  Write-Output 'Previous user override restored. Files retained for audit. Fully restart Codex.'
 }
}
