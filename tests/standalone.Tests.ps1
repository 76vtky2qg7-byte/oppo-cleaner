param([Parameter(Mandatory)][string]$Engine)
$ErrorActionPreference='Stop'
if($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted'){throw 'Use a disposable GitHub-hosted Windows runner'}
$env:Path="$env:SystemRoot\System32;$env:SystemRoot"
$adb=Join-Path $Engine 'adb.exe'
$port='15039'
try {
    & $adb -P $port start-server
    if($LASTEXITCODE){throw 'Could not start embedded adb server'}
    $devices=& $adb -P $port devices -l
    if($LASTEXITCODE -or ($devices -join ' ') -notmatch '^List of devices attached'){throw 'Embedded device enumeration failed'}
    Write-Host 'PASS: isolated embedded ADB server and devices -l'
} finally {
    & $adb -P $port kill-server
    if($LASTEXITCODE){throw 'Failed to stop the test ADB server'}
}

# Normal startup exercises extraction into an existing cache, independent of --self-test.
$cached=Join-Path $Engine 'uad_lists.json'
$hash=(Get-FileHash $cached).Hash
Set-Content -LiteralPath $cached -Value 'invalid test database' -Encoding UTF8
$exe=Start-Process -FilePath (Resolve-Path 'dist\OPPO-Cleaner.exe').Path -PassThru
$watch=[Diagnostics.Stopwatch]::StartNew()
do {
    Start-Sleep -Milliseconds 250
    if($exe.HasExited){throw "EXE closed unexpectedly, exit code $($exe.ExitCode)"}
    $child=Get-CimInstance Win32_Process -Filter "ParentProcessId=$($exe.Id) AND Name='powershell.exe'"
    $ui=if($child){Get-Process -Id $child.ProcessId -ErrorAction Stop}
} until(($ui -and $ui.MainWindowTitle -like 'OPPO Cleaner *') -or $watch.Elapsed.TotalSeconds -gt 25)
if(!$ui -or $ui.MainWindowTitle -notlike 'OPPO Cleaner *'){throw 'Missing wizard window on normal startup'}
if((Get-FileHash $cached).Hash -ne $hash){throw 'Damaged payload was not repaired'}
Write-Host 'PASS: normal EXE launch, visible wizard, repaired database'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Windows.Forms
$root=[Windows.Automation.AutomationElement]::FromHandle($ui.MainWindowHandle)
function Find-Control([string]$label){
    $byName=[Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty,$label)
    return $root.FindFirst([Windows.Automation.TreeScope]::Descendants,$byName)
}
$help=Find-Control 'Помощь ChatGPT'
if(!$help){throw 'Missing ChatGPT button'}
# On non-interactive Windows desktops the native WinForms button does not
# always advertise InvokePattern. Send BM_CLICK to this button's own HWND.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class ButtonDriver {
    [DllImport("user32.dll", SetLastError=true)]
    public static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr wparam, IntPtr lparam);
}
'@
$handle=[IntPtr]$help.Current.NativeWindowHandle
if($handle -eq [IntPtr]::Zero -or ![ButtonDriver]::PostMessage($handle,0x00F5,[IntPtr]::Zero,[IntPtr]::Zero)){throw 'Failed to click the help button'}
$watch.Restart()
do {
    Start-Sleep -Milliseconds 250
    $ready=Find-Control 'Промпт скопирован. Вставьте его в новый чат через Ctrl+V и проверьте перед отправкой.'
} until($ready -or $watch.Elapsed.TotalSeconds -gt 20)
if(!$ready -or [Windows.Forms.Clipboard]::GetText() -notmatch 'отладку USB'){throw 'Help button did not complete URL handoff and clipboard copy'}
Write-Host 'PASS: actual help button, Windows HTTPS handoff, USB instructions on clipboard'
if(!$ui.CloseMainWindow() -or !$exe.WaitForExit(15000) -or $exe.ExitCode -ne 0){throw 'Normal wizard shutdown failed'}
Write-Host 'PASS: normal wizard shutdown'
