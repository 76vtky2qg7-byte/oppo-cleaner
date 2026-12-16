$ErrorActionPreference='Stop'
$path=Join-Path $PSScriptRoot '..\payload\wizard.ps1'
$tokens=$null; $parseErrors=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$parseErrors)
if($parseErrors.Count){throw ($parseErrors | Out-String)}
function Require($condition,[string]$message){if(-not $condition){throw $message}}
$source=Get-Content -LiteralPath $path -Raw -Encoding UTF8
$rows=@($source -split '\r?\n' | Where-Object {$_ -match '^\d{2} .+\t[\w.]+\t'})
$packages=@($rows | ForEach-Object {($_ -split '\t')[1]})
Require ($rows.Count -eq 117) 'Unexpected catalog size'
Require (@($packages | Select-Object -Unique).Count -eq 117) 'Duplicate package'
Require (@($rows | ForEach-Object {($_ -split '\t')[0]} | Select-Object -Unique).Count -eq 13) 'Unexpected group count'
foreach($p in @('com.coloros.childrenspace','com.google.android.accessibility.switchaccess','com.qualcomm.location','com.qualcomm.qti.ims','com.oplus.locationproxy','com.qti.confuridialer','com.coloros.ocs.opencapabilityservice','com.oplus.engineercamera','com.heytap.mcs','com.oplus.securitykeyboard')){
    $line=@($rows | Where-Object {($_ -split '\t')[1] -eq $p})
    Require ($line.Count -eq 1 -and ($line[0] -split '\t')[4] -eq 'keep' -and ($line[0] -split '\t')[5] -eq 'true') ('Missing safety lock: '+$p)
}
Require ($source -notmatch '\$script:home\b') 'Read-only HOME conflict'
Require (@($rows | Where-Object {($_ -split "`t")[4] -eq 'uninstall'}).Count -eq 0) 'Automatic profile must be reversible'
foreach($name in @('Read-UadDatabase','Apply-Plan','Record-Failure','Log','Save-Journal')){
    $fn=$ast.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name},$true)
    Require ($null -ne $fn) ('Function missing: '+$name)
    Invoke-Expression $fn.Extent.Text
}
function Assert-Device {}
function Read-Inventory {}
function Status([string]$s){}
function Action-Allowed([string]$pkg,[string]$action){return $action -ne 'Оставить'}
function User-State([string]$pkg){return [pscustomobject]@{Installed=$true;Enabled=$script:states[$pkg]}}
function Phone([string[]]$Tokens){
    $p=$Tokens[-1];$script:called+= $p
    if($p -eq 'com.test.bad'){return [pscustomobject]@{Code=1;Out='Failure [TEST]';Err='mock failure'}}
    $script:states[$p]=3
    return [pscustomobject]@{Code=0;Out='new state: disabled-user';Err=''}
}
$script:store=Join-Path ([IO.Path]::GetTempPath()) ('oppo-cleaner-test-'+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($script:store)
try{
    $fixture=Join-Path $script:store 'uad-fixture.json'
    '{"com.qualcomm.qti.uceShimService":{"removal":"Upper","description":"first"},"com.qualcomm.qti.uceshimservice":{"removal":"Lower","description":"second"}}' | Set-Content -LiteralPath $fixture -Encoding UTF8
    $index=Read-UadDatabase $fixture
    Require ($index.Count -eq 2) 'UAD package names must retain case'
    Require ($index['com.qualcomm.qti.uceShimService'].removal -eq 'Upper') 'Uppercase UAD entry lost'
    Require ($index['com.qualcomm.qti.uceshimservice'].removal -eq 'Lower') 'Lowercase UAD entry lost'
    Write-Host 'PASS: UAD case-sensitive JSON fixture'
    $script:log=Join-Path $script:store 'wizard.log'
    $script:errorLog=Join-Path $script:store 'errors.jsonl'
    $script:info=[pscustomobject]@{Model='CPH2159';Android='13';ROM='13.0.0'}
    $script:serial='TEST-DEVICE';$script:step=16;$script:errors=@();$script:lastAdb=$null
    $script:catalog=@([pscustomobject]@{Package='com.test.bad';Description='mock bad'},[pscustomobject]@{Package='com.test.good';Description='mock good'})
    $script:lookup=@{};foreach($c in $script:catalog){$script:lookup[$c.Package]=$c}
    $script:actions=@{'com.test.bad'='Отключить';'com.test.good'='Отключить'}
    $script:states=@{'com.test.bad'=0;'com.test.good'=0};$script:called=@()
    Apply-Plan
    Require ($script:called.Count -eq 2) 'Batch stopped after package failure'
    Require ($script:states['com.test.good'] -eq 3) 'Second package not processed'
    Require ($script:batchErrors.Count -eq 1) 'Incorrect error count'
    Require ($script:actions['com.test.bad'] -eq 'Отключить') 'Failed operation missing from retry plan'
    Require ($script:actions['com.test.good'] -eq 'Оставить') 'Success remained in retry plan'
    $j=Get-Content -LiteralPath $script:journal -Raw -Encoding UTF8 | ConvertFrom-Json
    Require ($j.Entries.Count -eq 2) 'Missing rollback records'
    Require ($j.Entries[0].Status -eq 'failed' -and $j.Entries[1].Status -eq 'ok') 'Incorrect journal statuses'
    $err=Get-Content -LiteralPath $script:errorLog -Encoding UTF8 | ConvertFrom-Json
    Require ($err.Package -eq 'com.test.bad' -and $err.ExitCode -eq 1 -and $err.Description -eq 'mock bad') 'Incorrect error log'
    # Simulate a journal failure before a mutation.
    $script:actions['com.test.bad']='Оставить';$script:actions['com.test.good']='Отключить'
    $script:states['com.test.good']=0;$script:called=@();$script:saves=0
    function Save-Journal($j,[string]$file){$script:saves++;if($script:saves -ge 2){throw 'mock journal failure'}}
    $threw=$false
    try {Apply-Plan} catch {$threw=$true}
    Require ($threw -and $script:called.Count -eq 0) 'Mutation occurred without rollback record'
    Write-Host 'PASS: parse, catalog, safety locks, continue-on-error, logs, journal failure protection'
} finally {Remove-Item -LiteralPath $script:store -Recurse -Force}
