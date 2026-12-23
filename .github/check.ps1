$ErrorActionPreference = 'Stop'
$python = if (Get-Command python3 -EA Ignore) { 'python3' } else { 'python' }
$server = Start-Process $python -ArgumentList "$PSScriptRoot/stand.py", '8123' -PassThru -NoNewWindow
Start-Sleep 3
$file = Join-Path (Get-Location) 'Posh-ACME/Plugins/ArabyHost.ps1'
$text = [IO.File]::ReadAllText($file)
[IO.File]::WriteAllText($file, $text.Replace('https://panel.arabyhost.com', 'http://127.0.0.1:8123'))
$env:POSHACME_HOME = Join-Path ([IO.Path]::GetTempPath()) 'posh-check'
New-Item -ItemType Directory $env:POSHACME_HOME -Force | Out-Null
Import-Module ./Posh-ACME/Posh-ACME.psd1 -Force
"PowerShell $($PSVersionTable.PSVersion)"

function State { Invoke-RestMethod 'http://127.0.0.1:8123/log' -UseBasicParsing }
function Values($zone, $name) { @((State).zones.$zone | Where-Object { $_.type -eq 'TXT' -and $_.host -eq $name } | ForEach-Object { $_.value }) -join ',' }
function Check($what, $good, $seen) { if ($good) { "ok   $what" } else { "FAIL $what"; $seen | Out-String; Stop-Process $server.Id; exit 1 } }

$plugin = Get-PAPlugin ArabyHost
Check 'the module knows the plugin' ($plugin.ChallengeType -eq 'dns-01') $plugin
$help = Get-PAPlugin ArabyHost -Help | Out-String
Check 'its help reads well' ($help -match 'domain API') $help
$params = Get-PAPlugin ArabyHost -Params | Out-String
Check 'it asks for the key only' ($params -match 'ArabyHostKey' -and $params -match 'SecureString') $params

$module = Get-Module Posh-ACME
$run = {
    param($file, $function, $record, $value, $key)
    . $file
    & $function $record $value -ArabyHostKey (ConvertTo-SecureString $key -AsPlainText -Force) -SomethingElse 1 -Verbose
}
$global:DebugPreference = 'Continue'; $global:VerbosePreference = 'Continue'
function Run($function, $record, $value, $key = 'ahdp_test') {
    try { $script:out = & $module $run $file $function $record $value $key *>&1 | Out-String; $script:bad = '' } catch { $script:bad = "$_" }
    $script:all += $script:out + $script:bad
}
Run Add-DnsTxt '_acme-challenge.example.com' 'value-one'
Check 'a second value is added beside the first' ((Values 'example.com' '_acme-challenge') -ceq 'VALUE-ONE,value-one') (State | ConvertTo-Json -Depth 9), $bad, $out
Run Add-DnsTxt '_acme-challenge.example.com' 'value-one'
Check 'the same value is not added twice' ((Values 'example.com' '_acme-challenge') -ceq 'VALUE-ONE,value-one' -and -not $bad) $bad
Run Add-DnsTxt '_acme-challenge.site1.sub1.example.com' 'deep'
Check 'the deepest domain that holds the record is used' ((Values 'sub1.example.com' '_acme-challenge.site1') -ceq 'deep') $bad, $out
Run Add-DnsTxt 'sub1.example.com' 'apex'
Check 'a record on the domain itself' ((Values 'sub1.example.com' '@') -ceq 'apex') $bad, $out
Run Remove-DnsTxt '_acme-challenge.example.com' 'value-one'
Check 'only that value is removed' ((Values 'example.com' '_acme-challenge') -ceq 'VALUE-ONE') $bad, $out
Run Remove-DnsTxt '_acme-challenge.example.com' 'value-one'
Check 'removing it again changes nothing' ((Values 'example.com' '_acme-challenge') -ceq 'VALUE-ONE' -and -not $bad) $bad
Run Add-DnsTxt '_acme-challenge.not-ours.org' 'x'
Check 'a domain of someone else' ($bad -match 'No domain in this ArabyHost account contains _acme-challenge.not-ours.org') $bad
Run Add-DnsTxt '_acme-challenge.elsewhere.com' 'x'
Check 'a domain on other nameservers gives the reason' ($bad -match 'dns_not_active') $bad
$before = (State).log.Count
Run Add-DnsTxt '_acme-challenge.www.example.com' 'x' 'ahdp_wrong'
Check 'a wrong key stops at once, with the reason' ($bad -match 'wrong or revoked' -and (State).log.Count -eq $before + 1) $bad
Check 'the key is never shown' ($all -match 'domains/example.com/dns' -and $all -notmatch 'ahdp_') $all
$global:DebugPreference = 'SilentlyContinue'; $global:VerbosePreference = 'SilentlyContinue'
$all
Stop-Process $server.Id
'all good'
