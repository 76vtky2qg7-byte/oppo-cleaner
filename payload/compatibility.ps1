function Read-Profiles([string]$base){
    $dir=Join-Path $base 'profiles'
    $script:catalog=@(Import-Csv -LiteralPath (Join-Path $dir 'catalog.tsv') -Delimiter ([char]9) -Encoding UTF8)
    $script:vendors=@(Get-Content -LiteralPath (Join-Path $dir 'vendors.txt') -Encoding UTF8 | ForEach-Object {
        if($_ -cnotmatch '^[a-z0-9_-]+\.json$'){throw 'Неверное имя базы профилей.'}
        $v=[IO.File]::ReadAllText((Join-Path $dir $_)) | ConvertFrom-Json
        foreach($m in $v.models){
            $policy=$v.policies.($m.policy)
            if(!$policy -or !$m.id -or !$m.android -or !$m.rom){throw 'Неполная запись модели.'}
            foreach($id in @($policy.disable)+@($policy.restoreOnly | Where-Object {$_})){if($script:catalog.Package -cnotcontains $id){throw "Неизвестный пакет в профиле $id"}}
        }
        $v
    })
}
function Read-Property([string[]]$names){
    foreach($name in $names){
        $value=Read-Phone @('shell','getprop',$name)
        if($value){return $value.Trim()}
    }
    return ''
}
function Get-Identity {
    $maker=Read-Property 'ro.product.manufacturer'
    $brand=Read-Property 'ro.product.brand'
    $vendor=$script:vendors | Where-Object {$_.manufacturer -eq $maker -and $_.brand -eq $brand} | Select-Object -First 1
    $region=Read-Property $vendor.regionProps
    if($region -notmatch '^[A-Z]{2,6}$'){$region=''}
    return [pscustomobject]@{
        Manufacturer=$maker; Brand=$brand; Model=Read-Property 'ro.product.model'
        Android=Read-Property 'ro.build.version.release'; ROM=Read-Property $vendor.osProps
        Region=$region.ToUpperInvariant(); Build=Read-Property 'ro.build.display.id'
        User=Read-Phone @('shell','am','get-current-user')
    }
}
function Select-Profile($device){
    $script:vendor=$null; $script:deviceProfile=$null; $script:policy=$null
    $script:eligible=$false; $script:level='Диагностическая'
    $script:scope=$device | ConvertTo-Json -Compress
    $script:vendor=$script:vendors | Where-Object {$_.manufacturer -eq $device.Manufacturer -and $_.brand -eq $device.Brand} | Select-Object -First 1
    if(!$script:vendor -or $device.User -cne '0' -or !$device.Build -or $device.ROM -notmatch '^V?\d{1,2}(\.\d+){0,3}$'){return}
    $rom=$device.ROM -replace '^V',''
    $matchesFound=@($script:vendor.models | Where-Object {
        $_.id -ceq $device.Model -and $_.android -ceq $device.Android -and
        ($rom -ceq $_.rom -or $rom.StartsWith($_.rom+'.',[StringComparison]::Ordinal)) -and
        (!$_.regions -or $_.regions -ccontains $device.Region) -and (!$_.builds -or $_.builds -ccontains $device.Build)
    })
    if($matchesFound.Count -ne 1){return}
    $script:deviceProfile=$matchesFound[0]
    $script:policy=$script:vendor.policies.($script:deviceProfile.policy)
    $script:eligible=$true; $script:level='Частичная'
    if($script:deviceProfile.verified -is [bool] -and $script:deviceProfile.verified -and $script:deviceProfile.evidence -and $script:deviceProfile.builds -ccontains $device.Build -and $script:deviceProfile.regions -ccontains $device.Region){$script:level='Полная'}
}
function Profile-Allows([string]$pkg,[string]$action,[switch]$restore){
    if(!$script:eligible -or !$script:policy -or ($script:policy.disable -cnotcontains $pkg -and !($restore -and $script:policy.restoreOnly -ccontains $pkg)) -or
       $script:vendor.critical -ccontains $pkg -or $pkg -ceq $script:launcherPackage){return $false}
    if($action -eq 'Удалить' -and !$script:policy.remove){return $false}
    foreach($x in $script:vendor.exceptions){
        if($x.package -ceq $pkg -and (!$x.model -or $x.model -ceq $script:info.Model) -and
           (!$x.region -or !$script:info.Region -or $x.region -ceq $script:info.Region) -and (!$x.build -or $x.build -ceq $script:info.Build)){return $false}
    }
    if(!$restore){
        foreach($dependent in $script:vendor.dependencies.$pkg){
            if($script:installed -ccontains $dependent){return $false}
        }
    }
    return $true
}
function Update-Pages {
    $was=$script:inventoryStep
    $script:visible=@($script:catalog | Where-Object {$script:eligible -and $script:installed -ccontains $_.Package})
    $script:groups=@($script:visible | Select-Object -ExpandProperty Group -Unique)
    $script:inventoryStep=2+$script:groups.Count
    $script:reviewStep=$script:inventoryStep+1
    $script:desktopStep=$script:reviewStep+1
    $script:finishStep=if($script:eligible){$script:desktopStep+1}else{$script:inventoryStep}
    if($was -and $script:step -ge $was){$script:step=[Math]::Min([int]$script:finishStep,[int]($script:inventoryStep+$script:step-$was))}
}
function Scan {
    try{Read-DeviceProfile}
    catch{
        $script:eligible=$false; $script:info=$null; $script:planKey=$null
        $script:batchErrors=@(); $script:policy=$null; $script:vendor=$null
        foreach($c in $script:catalog){$script:actions[$c.Package]='Оставить'}
        Update-Pages
        throw
    }
}
function Read-DeviceProfile {
    $script:eligible=$false; $script:info=$null; $script:deviceProfile=$null; $script:level='Диагностическая'
    $script:installed=@();$script:system=@();$script:disabled=@();$script:third=@();$script:launcherPackage=''
    $script:serial=Connected-Serial
    if((Read-Property 'sys.boot_completed') -ne '1'){throw 'Телефон ещё загружается.'}
    $device=Get-Identity
    $key=$script:serial+'|'+($device | ConvertTo-Json -Compress)
    if($script:planKey -cne $key){
        foreach($c in $script:catalog){$script:actions[$c.Package]='Оставить'}
        $script:batchErrors=@();$script:result='';$script:journal=$null;$script:backupPath=$null
        if($script:planKey){$script:errors=@()}
        $script:planKey=$key
    }
    if($device.User -ne '0'){throw 'Переключитесь на основного пользователя телефона.'}
    Read-Inventory
    $script:info=$device
    Select-Profile $device
    Update-Pages
    Log ('SCAN '+$device.Model+' Android '+$device.Android+' '+$device.ROM+' '+$script:level)
}
function Assert-Device {
    if(!$script:eligible -or (Connected-Serial) -cne $script:serial -or (Read-Property 'sys.boot_completed') -ne '1' -or
       ((Get-Identity | ConvertTo-Json -Compress) -cne $script:scope)){
        throw 'Нет подходящего профиля или устройство изменилось. Повторите диагностику.'
    }
}
