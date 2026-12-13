#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Version = '0.1.0'
$DefaultApiUrl = 'https://api.pushover.net/1/messages.json'
$DefaultConfigFile = Join-Path (Join-Path $env:USERPROFILE '.config') 'pushover.conf'

function Show-Usage {
  param([switch]$ToStdErr)
  $text = @"
Usage: pushover [options] <message>

Send a notification via the Pushover API using curl.exe.

Options:
  -t, --title <text>          Notification title
  -d, --device <name>         Target device (repeatable or comma-separated)
  -p, --priority <-2..2>      Message priority (-2 lowest to 2 emergency)
  -r, --retry <seconds>       Retry interval for priority 2 (min 30)
  -e, --expire <seconds>      Expiration time for priority 2 (max 10800)
  -c, --callback <url>        Callback URL for priority 2
  -s, --sound <name>          Notification sound name
  -u, --url <url>             Supplementary URL
  -a, --url-title <text>      Title for supplementary URL
  -D, --timestamp <unix>      Unix timestamp
  -m, --message-file <path>   Read message from file ('-' for stdin)
  -A, --attachment <path>     Attach an image file (max 5 MB)
      --html                  Enable HTML formatting
      --monospace             Enable monospace font
      --ttl <seconds>         Auto-delete message after N seconds
  -T, --token <token>         Application API token (overrides config/env)
  -U, --user <key>            User or group key (overrides config/env)
  -f, --config <path>         Config file path (default: $DefaultConfigFile)
  -v, --verbose               Print Pushover JSON response on success
  -V, --version               Print version and exit
  -h, --help                  Print this help and exit

Precedence: CLI flags > PUSHOVER_* env vars > config file.
Reads message from stdin automatically when piped and no message is given.
"@
  if ($ToStdErr) {
    [Console]::Error.WriteLine($text)
  } else {
    [Console]::Out.WriteLine($text)
  }
}

function Fail {
  param([string]$Message)
  [Console]::Error.WriteLine("pushover: $Message")
  exit 1
}

function Strip-Quotes {
  param([string]$Value)
  if ($Value.Length -ge 2) {
    $first = $Value[0]
    $last = $Value[$Value.Length - 1]
    if (($first -eq '"' -and $last -eq '"') -or ($first -eq "'" -and $last -eq "'")) {
      return $Value.Substring(1, $Value.Length - 2)
    }
  }
  return $Value
}

function Escape-CurlConfig {
  param([string]$Value)
  $s = $Value.Replace('\', '\\')
  $s = $s.Replace('"', '\"')
  $s = $s.Replace("`r", '\r')
  $s = $s.Replace("`n", '\n')
  $s = $s.Replace("`t", '\t')
  return $s
}

function Append-Device {
  param([string]$Current, [string]$Added)
  if ([string]::IsNullOrEmpty($Added)) { return $Current }
  if ([string]::IsNullOrEmpty($Current)) { return $Added }
  return "$Current,$Added"
}

function First-NonEmpty {
  param([string[]]$Values)
  foreach ($v in $Values) {
    if (-not [string]::IsNullOrEmpty($v)) { return $v }
  }
  return ''
}

$cliConfig = ''
$cliToken = ''
$cliUser = ''
$cliTitle = ''
$cliDevice = ''
$cliPriority = ''
$cliRetry = ''
$cliExpire = ''
$cliCallback = ''
$cliSound = ''
$cliUrl = ''
$cliUrlTitle = ''
$cliTimestamp = ''
$cliMessageFile = ''
$cliAttachment = ''
$cliTtl = ''
$cliHtml = ''
$cliMonospace = ''
$verbose = $false
$positional = New-Object System.Collections.Generic.List[string]

$argv = @($args)
$i = 0
while ($i -lt $argv.Count) {
  $arg = [string]$argv[$i]
  $eqIdx = $arg.IndexOf('=')
  $optName = $arg
  $inlineVal = $null
  if ($arg.StartsWith('--') -and $eqIdx -gt 2) {
    $optName = $arg.Substring(0, $eqIdx)
    $inlineVal = $arg.Substring($eqIdx + 1)
  }

  $needVal = {
    param([string]$Flag)
    if ($null -ne $inlineVal) { return $inlineVal }
    if ($i + 1 -ge $argv.Count) { Fail "option $Flag requires an argument" }
    $script:i++
    return [string]$argv[$script:i]
  }

  switch -CaseSensitive ($optName) {
    { $_ -cin @('-h', '--help', '/?') } { Show-Usage; exit 0 }
    { $_ -cin @('-V', '--version') }    { [Console]::Out.WriteLine("pushover $Version"); exit 0 }
    { $_ -cin @('-v', '--verbose') }    { $verbose = $true; break }
    '--html'                            { $cliHtml = '1'; break }
    '--monospace'                       { $cliMonospace = '1'; break }
    { $_ -cin @('-f', '--config') }     { $cliConfig = & $needVal $optName; break }
    { $_ -cin @('-T', '--token') }      { $cliToken = & $needVal $optName; break }
    { $_ -cin @('-U', '--user') }       { $cliUser = & $needVal $optName; break }
    { $_ -cin @('-t', '--title') }      { $cliTitle = & $needVal $optName; break }
    { $_ -cin @('-d', '--device') }     { $cliDevice = Append-Device $cliDevice (& $needVal $optName); break }
    { $_ -cin @('-p', '--priority') }   { $cliPriority = & $needVal $optName; break }
    { $_ -cin @('-r', '--retry') }      { $cliRetry = & $needVal $optName; break }
    { $_ -cin @('-e', '--expire') }     { $cliExpire = & $needVal $optName; break }
    { $_ -cin @('-c', '--callback') }   { $cliCallback = & $needVal $optName; break }
    { $_ -cin @('-s', '--sound') }      { $cliSound = & $needVal $optName; break }
    { $_ -cin @('-u', '--url') }        { $cliUrl = & $needVal $optName; break }
    { $_ -cin @('-a', '--url-title') }  { $cliUrlTitle = & $needVal $optName; break }
    { $_ -cin @('-D', '--timestamp') }  { $cliTimestamp = & $needVal $optName; break }
    { $_ -cin @('-m', '--message-file') } { $cliMessageFile = & $needVal $optName; break }
    { $_ -cin @('-A', '--attachment') } { $cliAttachment = & $needVal $optName; break }
    '--ttl'                             { $cliTtl = & $needVal $optName; break }
    '--' {
      $i++
      while ($i -lt $argv.Count) {
        $positional.Add([string]$argv[$i])
        $i++
      }
      break
    }
    default {
      if ($arg.StartsWith('-')) {
        Fail "unknown option: $arg (try --help)"
      }
      $positional.Add($arg)
      break
    }
  }
  $i++
}

$cfg = @{
  token = ''; user = ''; title = ''; device = ''; priority = '';
  retry = ''; expire = ''; callback = ''; sound = ''; url = '';
  url_title = ''; ttl = ''; html = ''; monospace = ''
}

$configFile = First-NonEmpty @($cliConfig, $env:PUSHOVER_CONFIG, $DefaultConfigFile)
if (-not [string]::IsNullOrEmpty($cliConfig) -and -not (Test-Path -LiteralPath $configFile -PathType Leaf)) {
  Fail "cannot read config file at $configFile"
}

if (Test-Path -LiteralPath $configFile -PathType Leaf) {
  $resolvedConfig = (Resolve-Path -LiteralPath $configFile).Path
  $lineNo = 0
  foreach ($rawLine in [System.IO.File]::ReadLines($resolvedConfig)) {
    $lineNo++
    $line = $rawLine.Trim()
    if ([string]::IsNullOrEmpty($line) -or $line.StartsWith('#')) { continue }
    $eq = $line.IndexOf('=')
    if ($eq -lt 1) {
      [Console]::Error.WriteLine("pushover: ignoring malformed line $lineNo in $configFile")
      continue
    }
    $key = $line.Substring(0, $eq).Trim().ToLowerInvariant()
    $val = Strip-Quotes ($line.Substring($eq + 1).Trim())
    if ($key -eq 'device') {
      $cfg['device'] = Append-Device $cfg['device'] $val
    } elseif ($cfg.ContainsKey($key)) {
      $cfg[$key] = $val
    } else {
      [Console]::Error.WriteLine("pushover: ignoring unknown config key `"$key`" in ${configFile}:${lineNo}")
    }
  }
}

$token = First-NonEmpty @($cliToken, $env:PUSHOVER_TOKEN, $cfg['token'])
$user = First-NonEmpty @($cliUser, $env:PUSHOVER_USER, $cfg['user'])
$title = First-NonEmpty @($cliTitle, $env:PUSHOVER_TITLE, $cfg['title'])
$device = First-NonEmpty @($cliDevice, $env:PUSHOVER_DEVICE, $cfg['device'])
$priority = First-NonEmpty @($cliPriority, $env:PUSHOVER_PRIORITY, $cfg['priority'])
$retry = First-NonEmpty @($cliRetry, $cfg['retry'])
$expire = First-NonEmpty @($cliExpire, $cfg['expire'])
$callback = First-NonEmpty @($cliCallback, $cfg['callback'])
$sound = First-NonEmpty @($cliSound, $env:PUSHOVER_SOUND, $cfg['sound'])
$url = First-NonEmpty @($cliUrl, $cfg['url'])
$urlTitle = First-NonEmpty @($cliUrlTitle, $cfg['url_title'])
$timestamp = $cliTimestamp
$ttl = First-NonEmpty @($cliTtl, $cfg['ttl'])
$html = First-NonEmpty @($cliHtml, $cfg['html'])
$monospace = First-NonEmpty @($cliMonospace, $cfg['monospace'])
$attachment = $cliAttachment
$apiUrl = First-NonEmpty @($env:PUSHOVER_API_URL, $DefaultApiUrl)

$message = ''
if (-not [string]::IsNullOrEmpty($cliMessageFile) -and $positional.Count -gt 0) {
  Fail 'cannot use both -m/--message-file and a positional message'
} elseif (-not [string]::IsNullOrEmpty($cliMessageFile)) {
  if ($cliMessageFile -eq '-') {
    $message = [Console]::In.ReadToEnd().TrimEnd("`r", "`n")
  } else {
    if (-not (Test-Path -LiteralPath $cliMessageFile -PathType Leaf)) {
      Fail "cannot read message file: $cliMessageFile"
    }
    $resolvedMsgFile = (Resolve-Path -LiteralPath $cliMessageFile).Path
    $message = [System.IO.File]::ReadAllText($resolvedMsgFile).TrimEnd("`r", "`n")
  }
} elseif ($positional.Count -gt 0) {
  $message = ($positional -join ' ')
} elseif ([Console]::IsInputRedirected) {
  $message = [Console]::In.ReadToEnd().TrimEnd("`r", "`n")
}

if ([string]::IsNullOrEmpty($message)) {
  Show-Usage -ToStdErr
  exit 1
}

if ([string]::IsNullOrEmpty($token) -or [string]::IsNullOrEmpty($user)) {
  [Console]::Error.WriteLine('pushover: missing required credentials (token and user)')
  [Console]::Error.WriteLine('')
  [Console]::Error.WriteLine("Create $configFile with:")
  [Console]::Error.WriteLine('```')
  [Console]::Error.WriteLine('token = YOUR_APP_TOKEN')
  [Console]::Error.WriteLine('user = YOUR_USER_KEY')
  [Console]::Error.WriteLine('```')
  [Console]::Error.WriteLine('')
  [Console]::Error.WriteLine('Restrict permissions with:')
  [Console]::Error.WriteLine("icacls `"$configFile`" /inheritance:r /grant:r `"$($env:USERNAME):F`"")
  exit 1
}

if ($token.Contains("`n") -or $token.Contains("`r") -or $user.Contains("`n") -or $user.Contains("`r")) {
  Fail 'token and user must not contain newlines'
}

if ($html -eq '1' -and $monospace -eq '1') {
  Fail '--html and --monospace cannot be used together'
}

if (-not [string]::IsNullOrEmpty($attachment)) {
  if (-not (Test-Path -LiteralPath $attachment -PathType Leaf)) {
    Fail "cannot read attachment file: $attachment"
  }
  $attachment = (Resolve-Path -LiteralPath $attachment).Path
}

$curlCmd = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
if ($null -eq $curlCmd) {
  Fail 'curl.exe is required but was not found on PATH'
}

$configLines = New-Object System.Collections.Generic.List[string]
$addField = {
  param([string]$Name, [string]$Value)
  if (-not [string]::IsNullOrEmpty($Value)) {
    $escaped = Escape-CurlConfig "${Name}=${Value}"
    $configLines.Add("form-string = `"$escaped`"")
  }
}

& $addField 'token' $token
& $addField 'user' $user
& $addField 'message' $message
& $addField 'title' $title
& $addField 'device' $device
& $addField 'priority' $priority
& $addField 'retry' $retry
& $addField 'expire' $expire
& $addField 'callback' $callback
& $addField 'sound' $sound
& $addField 'url' $url
& $addField 'url_title' $urlTitle
& $addField 'timestamp' $timestamp
& $addField 'ttl' $ttl
if ($html -eq '1') { & $addField 'html' '1' }
if ($monospace -eq '1') { & $addField 'monospace' '1' }
if (-not [string]::IsNullOrEmpty($attachment)) {
  $escapedAttach = Escape-CurlConfig "attachment=@$attachment"
  $configLines.Add("form = `"$escapedAttach`"")
}
$configLines.Add("url = `"$(Escape-CurlConfig $apiUrl)`"")

$utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
$configBytes = $utf8NoBom.GetBytes(($configLines -join "`n") + "`n")
$tmpConfig = Join-Path ([System.IO.Path]::GetTempPath()) ("pushover-" + [System.Guid]::NewGuid().ToString('N') + '.curl')

try {
  [System.IO.File]::WriteAllBytes($tmpConfig, $configBytes)

  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $curlCmd.Source
  $psi.Arguments = "--silent --show-error --connect-timeout 10 --max-time 20 --write-out `"\n%{http_code}`" --config `"$tmpConfig`""
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.StandardOutputEncoding = $utf8NoBom
  $psi.StandardErrorEncoding = $utf8NoBom

  $proc = New-Object System.Diagnostics.Process
  $proc.StartInfo = $psi
  [void]$proc.Start()

  $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
  $stderrTask = $proc.StandardError.ReadToEndAsync()
  $proc.WaitForExit()
  $rawOutput = $stdoutTask.Result
  $stderrOutput = $stderrTask.Result
  $exitCode = $proc.ExitCode
} finally {
  if (Test-Path -LiteralPath $tmpConfig) {
    Remove-Item -LiteralPath $tmpConfig -Force -ErrorAction SilentlyContinue
  }
}

if (-not [string]::IsNullOrEmpty($stderrOutput)) {
  [Console]::Error.Write($stderrOutput)
}

if ($exitCode -ne 0) {
  exit $exitCode
}

$lastNl = $rawOutput.LastIndexOf("`n")
if ($lastNl -ge 0) {
  $body = $rawOutput.Substring(0, $lastNl).TrimEnd("`r")
  $httpCode = $rawOutput.Substring($lastNl + 1).Trim()
} else {
  $body = ''
  $httpCode = $rawOutput.Trim()
}

if ($httpCode -match '^2\d\d$') {
  if ($verbose -and -not [string]::IsNullOrEmpty($body)) {
    [Console]::Out.WriteLine($body)
  }
  exit 0
}

[Console]::Error.WriteLine("pushover: HTTP $httpCode")
if (-not [string]::IsNullOrEmpty($body)) {
  [Console]::Error.WriteLine($body)
}
exit 1
