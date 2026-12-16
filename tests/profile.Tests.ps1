$ErrorActionPreference='Stop'
$source=Get-Content -LiteralPath (Join-Path $PSScriptRoot '..\payload\wizard.ps1') -Raw -Encoding UTF8
$tokens=$null; $errorsFound=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errorsFound)
if($errorsFound.Count){throw ($errorsFound | Out-String)}
# Use production functions up to the UI boundary. Replace only the ADB transport and progress display.
foreach($definition in $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$false)){
    if($definition.Name -notin @('Invoke-Adb','Status')){Invoke-Expression $definition.Extent.Text}
}
function Status($message){}
function Confirm-Package($item,[string]$action){
    $script:prompted+=($item.Package+' '+$action)
    return $script:answer
}
$script:prompted=@()
$script:catalog=@(($source -split '\r?\n' | Where-Object {$_ -match '^(Group\tPackage\t|\d\d .+\t)'}) | ConvertFrom-Csv -Delimiter ([char]9))
if($script:catalog.Count -ne 117){throw 'Incomplete profile'}
$script:labels=@{disable='Отключить';keep='Оставить';uninstall='Удалить'}
$script:lookup=[hashtable]::new([StringComparer]::Ordinal)
$script:actions=[hashtable]::new([StringComparer]::Ordinal)
$script:phoneState=[hashtable]::new([StringComparer]::Ordinal)
foreach($c in $script:catalog){$script:lookup[$c.Package]=$c; $script:phoneState[$c.Package]=0}
$script:phoneState['com.android.launcher']=0
$script:phoneState['com.extra.unknown']=0
$script:phoneState['com.facebook.services']=1
$script:phoneState['com.netflix.mediaclient']=2
$script:store=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($script:store)
$script:log=Join-Path $script:store 'log.txt'
$script:errorLog=Join-Path $script:store 'errors.jsonl'
$script:errors=@();$script:step=16;$script:mutations=0
$script:model='CPH2159';$script:androidVersion='13';$script:romVersion='V13.0';$script:deviceId='OPPO123';$script:androidUser='0'
function Invoke-Adb([string[]]$Tokens){
    $line=$Tokens -join ' '
    $value=''
    if($line -eq 'devices'){$value="List of devices attached`n$script:deviceId`tdevice"}
    else{
        if($Tokens[0] -ne '-s' -or $Tokens[1] -cne $script:deviceId){throw "Unbound command $line"}
        $cmd=$Tokens[2..($Tokens.Length-1)] -join ' '
        $pkg=$Tokens[-1]
        switch -Regex ($cmd){
            '^shell getprop ro.product.model$' {$value=$script:model;break}
            '^shell getprop ro.build.version.release$' {$value=$script:androidVersion;break}
            '^shell getprop ro.build.version.oplusrom$' {$value=$script:romVersion;break}
            '^shell getprop sys.boot_completed$' {$value='1';break}
            '^shell am get-current-user$' {$value=$script:androidUser;break}
            '^shell cmd package resolve-activity ' {$value='com.android.launcher/.Launcher';break}
            '^shell pm list packages --user 0( -[sd3])?$' {
                $value=($script:phoneState.Keys | Where-Object {
                    $script:phoneState[$_] -ge 0 -and $pkg -ne '-3' -and ($pkg -ne '-d' -or $script:phoneState[$_] -ge 2)
                } | ForEach-Object {"package:$_"}) -join "`n"
                break
            }
            '^shell dumpsys package ' {
                $enabled=$script:phoneState[$pkg];$installed=if($enabled -lt 0){$enabled=0;'false'}else{'true'}
                $value="  Package [$pkg] (123):`n    User 0: ceDataInode=123 installed=$installed hidden=false enabled=$enabled"
                break
            }
            '^shell pm (disable-user|uninstall -k) --user 0 ' {
                $record=Get-Content $script:journal -Encoding UTF8 -Raw | ConvertFrom-Json
                if($record.Entries[-1].Status -ne 'pending' -or $record.Entries[-1].Package -cne $pkg){throw 'Missing write-ahead record'}
                $script:mutations++
                $script:phoneState[$pkg]=if($cmd -match 'uninstall'){-1}else{3}
                $value='Success';break
            }
            '^shell cmd package install-existing --user 0 ' {$script:phoneState[$pkg]=0;break}
            '^shell pm default-state --user 0 ' {$script:phoneState[$pkg]=0;break}
            '^shell pm enable --user 0 ' {$script:phoneState[$pkg]=1;break}
            '^shell pm disable --user 0 ' {$script:phoneState[$pkg]=2;break}
            default {throw "Unexpected command $cmd"}
        }
    }
    return [pscustomobject]@{Code=0; Out=$value; Err=''}
}
try{
    foreach($field in @('model','androidVersion','romVersion','androidUser')){
        $old=Get-Variable $field -Scope Script -ValueOnly
        Set-Variable $field 'other' -Scope Script
        try{Scan}catch{if($field -ne 'androidUser'){throw}}
        if($script:eligible){throw "Accepted unsupported $field"}
        Set-Variable $field $old -Scope Script
    }
    Scan
    if(!$script:eligible -or $script:launcherPackage -ne 'com.android.launcher'){throw 'Target profile rejected'}
    Recommend
    $script:actions['com.netflix.mediaclient']='Удалить'
    $script:answer=$false
    Set-PlanAction 'com.oplus.locationproxy' 'Отключить'
    if($script:prompted.Count -ne 1 -or $script:actions['com.oplus.locationproxy'] -ne 'Оставить'){throw 'Declined action remained in plan'}
    $script:actions['com.extra.unknown']='Удалить'
    $original=$script:phoneState.Clone()
    Apply-Plan
    if($script:errors.Count -or $script:mutations -ne 10 -or $script:phoneState['com.netflix.mediaclient'] -ne -1 -or $script:phoneState['com.oplus.locationproxy'] -ne 0 -or $script:phoneState['com.extra.unknown'] -ne 0){throw "Incorrect plan. $script:result $($script:errors | ConvertTo-Json -Compress)"}
    Restore-Journal $script:journal
    if($script:errors.Count){throw ($script:errors | ConvertTo-Json -Compress)}
    foreach($key in $original.Keys){if($original[$key] -ne $script:phoneState[$key]){throw "Restore mismatch $key"}}
    $script:answer=$true
    Set-PlanAction 'com.oplus.locationproxy' 'Отключить'
    Set-PlanAction 'com.oplus.engineercamera' 'Удалить'
    if($script:prompted.Count -ne 3 -or $script:mutations -ne 10){throw 'Warning or deferred application failed'}
    Apply-Plan
    if($script:errors.Count -or $script:mutations -ne 12 -or $script:phoneState['com.oplus.locationproxy'] -ne 3 -or $script:phoneState['com.oplus.engineercamera'] -ne -1){throw 'Confirmed manual changes not applied'}
    Restore-Journal $script:journal
    if($script:errors.Count){throw 'Manual rollback reported errors'}
    foreach($key in $original.Keys){if($original[$key] -ne $script:phoneState[$key]){throw "Manual rollback mismatch $key"}}
    Write-Host 'PASS: decline, confirm, apply and restore both types of manual changes on simulated packages'
    $script:actions['com.facebook.services']='Удалить'
    $script:deviceId='OPPO456'
    $rejected=$false
    try{Apply-Plan}catch{$rejected=$true}
    if(!$rejected -or $script:mutations -ne 12){throw 'Changed target accepted'}
    Scan
    if($script:actions['com.facebook.services'] -ne 'Оставить'){throw 'Plan followed changed device'}
    Write-Host 'PASS: simulated CPH2159 scan, unsupported profiles, 9 disables + 1 removal, disk journal, full rollback and device switch'
} finally {Remove-Item -LiteralPath $script:store -Recurse -Force}
