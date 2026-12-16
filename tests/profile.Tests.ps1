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
. (Join-Path $PSScriptRoot '..\payload\compatibility.ps1')
Read-Profiles (Join-Path $PSScriptRoot '..\payload')
if($script:catalog.Count -ne 117){throw 'Incomplete profile'}
$script:maker='OPPO'; $script:brand='OPPO'; $script:region='RU'; $script:firmware='build1'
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
            '^shell getprop ro.product.manufacturer$' {$value=$script:maker;break}
            '^shell getprop ro.product.brand$' {$value=$script:brand;break}
            '^shell getprop ro.build.display.id$' {$value=$script:firmware;break}
            '^shell getprop ro.vendor.oplus.regionmark$' {$value=$script:region;break}
            '^shell getprop ro.product.model$' {$value=$script:model;break}
            '^shell getprop ro.build.version.release$' {$value=$script:androidVersion;break}
            '^shell getprop ro.build.version.oplusrom$' {$value=$script:romVersion;break}
            '^shell getprop sys.boot_completed$' {$value='1';break}
            '^shell am get-current-user$' {$value=$script:androidUser;break}
            '^shell cmd package resolve-activity ' {$value='com.android.launcher/.Launcher';break}
            '^shell pm list packages --user 0 com\.' {if($script:phoneState.ContainsKey($pkg)){$value='package:'+$pkg};break}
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
            '^shell pm enable --user 0 ' {
                if($script:failEnable){throw 'Simulated failure after install-existing'}
                $script:phoneState[$pkg]=1;break
            }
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
    Set-PlanAction 'com.nearme.instant.platform' 'Отключить'
    if($script:prompted.Count -ne 1 -or $script:actions['com.nearme.instant.platform'] -ne 'Оставить'){throw 'Declined action remained in plan'}
    $script:actions['com.extra.unknown']='Удалить'
    $original=$script:phoneState.Clone()
    Apply-Plan
    if($script:errors.Count -or $script:mutations -ne 10 -or $script:phoneState['com.netflix.mediaclient'] -ne -1 -or $script:phoneState['com.nearme.instant.platform'] -ne 0 -or $script:phoneState['com.extra.unknown'] -ne 0){throw "Incorrect plan. $script:result $($script:errors | ConvertTo-Json -Compress)"}
    Restore-Journal $script:journal
    if($script:errors.Count){throw ($script:errors | ConvertTo-Json -Compress)}
    foreach($key in $original.Keys){if($original[$key] -ne $script:phoneState[$key]){throw "Restore mismatch $key"}}
    $script:answer=$true
    Set-PlanAction 'com.nearme.instant.platform' 'Отключить'
    Set-PlanAction 'com.heytap.browser' 'Удалить'
    if(($script:prompted.Count -ne 2 -or $script:actions["com.heytap.browser"] -ne "Удалить") -or $script:mutations -ne 10){throw 'Warning or deferred application failed'}
    Apply-Plan
    if($script:errors.Count -or $script:mutations -ne 12 -or $script:phoneState['com.nearme.instant.platform'] -ne 3 -or $script:phoneState['com.heytap.browser'] -ne -1){throw 'Confirmed manual changes not applied'}
    # Restore just one service and verify that only the other survives in local history.
    $plan=Get-RecoveryPlan
    if($plan.Entries.Count -ne 2){throw "Unexpected active entries $($plan.Entries.Count)"}
    $script:backupPath=Save-RecoveryBackup $plan
    if($script:backupPath -cne (Save-RecoveryBackup $plan)){throw 'Repeated finish created a duplicate snapshot'}
    $copy=Join-Path $script:store 'saved-copy.json'
    Copy-RecoveryBackup $script:backupPath $copy
    if((Get-Content -LiteralPath $copy -Encoding UTF8 -Raw) -match '"Output"|stdout|stderr'){throw 'Backup contains raw diagnostic output'}
    $rejected=$false
    try{Restore-Entries $plan @()}catch{$rejected=$true}
    if(!$rejected){throw 'Empty selection accepted'}
    Restore-Entries $plan @('com.nearme.instant.platform')
    if($script:phoneState['com.nearme.instant.platform'] -ne 0 -or $script:phoneState['com.heytap.browser'] -ne -1){throw 'Selection was not isolated'}
    $remaining=Get-RecoveryPlan
    if($remaining.Entries.Count -ne 1 -or $remaining.Entries[0].Package -cne 'com.heytap.browser'){throw 'Incorrect remaining services'}
    $imported=Get-RecoveryPlan $copy
    if($imported.Entries.Count -ne 1){throw 'Restored service present in imported file'}
    $wrong=Read-Journal $copy
    $wrong.PSObject.Properties.Remove('Scope')
    Assert-Journal $wrong
    $wrong | Add-Member -NotePropertyName Scope -NotePropertyValue @()
    $rejected=$false
    try{Assert-Journal $wrong}catch{$rejected=$true}
    if(!$rejected){throw 'Invalid journal scope'}
    $wrong=Read-Journal $copy
    $wrong.Serial='OTHER'
    $badPath=Join-Path $script:store 'restore-foreign.json'
    Save-Journal $wrong $badPath
    $rejected=$false
    try{Get-RecoveryPlan $badPath}catch{$rejected=$true}
    if(!$rejected){throw 'Foreign backup accepted'}
    $corruptPath=Join-Path $script:store 'restore-invalid.json'
    Set-Content -LiteralPath $corruptPath -Value '{invalid' -Encoding UTF8
    $remaining=Get-RecoveryPlan
    if($remaining.Entries.Count -ne 1 -or $remaining.SkippedFiles -ne 2){throw 'Invalid local journal prevented recovery'}
    $baseStore=$script:store
    try{
        $script:store=Join-Path $baseStore 'new-install'
        [void][IO.Directory]::CreateDirectory($script:store)
        if((Get-RecoveryPlan).Entries.Count){throw 'Expected an empty local history'}
        $imported=Get-RecoveryPlan $copy
        Restore-Entries $imported @('com.heytap.browser')
        if($script:phoneState['com.heytap.browser'] -ne 0 -or (Get-RecoveryPlan $copy).Entries.Count){throw 'File-only recovery failed'}
    } finally {$script:store=$baseStore}
    Write-Host 'PASS: local history, selective restore, portable backup without local logs, missing selection, foreign and malformed journals'
    Restore-Journal $script:journal
    if($script:errors.Count){throw 'Manual rollback reported errors'}
    foreach($key in $original.Keys){if($original[$key] -ne $script:phoneState[$key]){throw "Manual rollback mismatch $key"}}
    Write-Host 'PASS: decline, confirm, apply and restore both types of manual changes on simulated packages'
    $chain='com.facebook.services'
    Set-PlanAction $chain 'Отключить'
    Apply-Plan
    Set-PlanAction $chain 'Удалить'
    Apply-Plan
    $chainPlan=Get-RecoveryPlan
    if($chainPlan.Entries.Count -ne 1 -or $chainPlan.Entries[0].BeforeEnabled -ne 1 -or $chainPlan.Entries[0].Action -ne 'Удалить'){throw 'Lost first state across sessions'}
    $script:failEnable=$true
    Restore-Entries $chainPlan @($chain)
    $script:failEnable=$false
    $pending=Get-RecoveryPlan
    if($script:phoneState[$chain] -ne 0 -or $pending.Entries.Count -ne 1 -or $pending.Entries[0].Status -ne 'restoring' -or $script:errors.Count -ne 1){throw 'Partial restore missing from retry list'}
    Restore-Entries $pending @($chain)
    Write-Host 'PASS: resume after install-existing succeeded but original enabled state failed'
    if($script:phoneState[$chain] -ne 1 -or (Get-RecoveryPlan).Entries.Count -ne 0){throw 'Incorrect multi-session rollback'}
    Write-Host 'PASS: merged disable and removal across sessions, original explicit enabled state restored'
    $script:actions['com.facebook.services']='Удалить'
    $script:deviceId='OPPO456'
    $rejected=$false
    try{Apply-Plan}catch{$rejected=$true}
    if(!$rejected -or $script:mutations -ne 14){throw 'Changed target accepted'}
    Scan
    if($script:actions['com.facebook.services'] -ne 'Оставить'){throw 'Plan followed changed device'}
    Write-Host 'PASS: simulated CPH2159 scan, unsupported profiles, 9 disables + 1 removal, disk journal, full rollback and device switch'
    foreach($phone in $script:vendors[0].models){
        $script:model=$phone.id; $script:androidVersion=$phone.android; $script:romVersion='V'+$phone.rom
        Scan
        if(!$script:eligible -or $script:level -ne 'Частичная' -or $script:info.Region -ne 'RU'){throw "Unexpected level $script:model"}
        foreach($pkg in @('com.extra.unknown','com.oplus.locationproxy','com.oplus.engineercamera')){
            if((Action-Allowed $pkg 'Отключить') -or (Profile-Allows $pkg 'Удалить' -restore)){throw "Unsafe operation $pkg"}
        }
        if($phone.policy -eq 'limited'){
            if(!(Action-Allowed $chain 'Отключить') -or (Action-Allowed $chain 'Удалить') -or $script:policy.reset){throw 'Limited policy escaped'}
        }
    }
    $script:installed+= 'com.facebook.katana'
    if(Action-Allowed $chain 'Отключить'){throw 'Missing dependency guard'}
    $script:installed=@($chain);Update-Pages
    if($script:groups.Count -ne 1){throw 'Expected one package group'}
    $script:installed=@('org.unknown');Update-Pages
    if($script:groups.Count -or $script:visible.Count){throw 'Unexpected packages'}
    foreach($field in @('firmware','region','brand','maker')){
        $old=Get-Variable $field -Scope Script -ValueOnly
        Set-Variable $field 'other' -Scope Script
        $rejected=$false
        try{Assert-Device}catch{$rejected=$true}
        if(!$rejected){throw "Changed $field accepted"}
        Set-Variable $field $old -Scope Script
    }
    Scan
    Set-PlanAction $chain 'Отключить'
    Apply-Plan
    if($script:phoneState[$chain] -ne 3){throw 'Limited disable failed'}
    Restore-Journal $script:journal
    if($script:phoneState[$chain] -ne 1){throw 'Limited restore failed'}
    $candidate=$script:deviceProfile
    $candidate | Add-Member -NotePropertyMembers @{verified=$true;regions=@('RU');builds=@('build1');evidence='synthetic test only'}
    Select-Profile $script:info
    if($script:level -ne 'Полная'){throw 'Exact tested firmware failed'}
    $script:info.Region='XX'
    Select-Profile $script:info
    if($script:eligible){throw 'Region mismatch'}
    $script:brand='other';Scan
    if($script:eligible -or $script:finishStep -ne 2){throw 'Unknown manufacturer allowed'}
    Write-Host 'PASS: multi-model policies, dynamic groups, critical packages, dependencies, limited rollback and changed firmware'
} finally {Remove-Item -LiteralPath $script:store -Recurse -Force}
