$ErrorActionPreference='Stop'
$base=Join-Path $PSScriptRoot '..\payload'
. (Join-Path $base 'feedback.ps1')
$script:feedback=[IO.File]::ReadAllText((Join-Path $base 'feedback.json'))|ConvertFrom-Json
$source=[IO.File]::ReadAllText((Join-Path $base 'wizard.ps1'))
$ast=[scriptblock]::Create($source).Ast
Invoke-Expression ($ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Public-Failure'},$true).Extent.Text)
$script:serial='OPPOSENSITIVE'
$script:vendor=$true
$script:info=[pscustomobject]@{Model='CPH2159';Android='13';ROM='V13.0.0';Region='RU';Build=$script:serial}
$script:errors=@([pscustomobject]@{Stage=5;Error='unauthorized SENSITIVE';Stdout='C:\Users\SENSITIVE';Stderr='private@example.com'})
$device=Feedback-Device
$emoji=[char]::ConvertFromUtf32(128077)
if((Feedback-Length ($emoji*10000)) -ne 10000){throw 'Emoji count'}
foreach($bad in @(('я'*10001),'a@b.ru','C:\Users\x','+7 999 123-45-67','password: abc','OPPOSENSITIVE')){
    $blocked=$false
    try{$null=Feedback-Json $device $feedback.results[2] @() $bad $false}catch{$blocked=$true}
    if(!$blocked){throw 'Unfiltered comment'}
}
$no=Feedback-Json $device $feedback.results[0] @() '' $false
if(($no|ConvertFrom-Json).errors.Count){throw 'Errors included by default'}
$json=Feedback-Json $device $feedback.results[4] @($feedback.stages[0],$feedback.stages[2]) ('я'*9999+$emoji) $true
if($json -match 'SENSITIVE|private|Users' -or ($json|ConvertFrom-Json).errors[0].reason -ne 'unauthorized'){throw 'Bad public summary'}
if($env:RUNNER_TEMP){[IO.File]::WriteAllText((Join-Path $env:RUNNER_TEMP 'client.json'),$json,[Text.UTF8Encoding]::new($false))}
Write-Host 'PASS: desktop UTF-8 payload, private data filters, explicit anonymized error opt-in'

Add-Type -AssemblyName System.Net.Http,System.Windows.Forms
Add-Type -ReferencedAssemblies System.Net.Http.dll -TypeDefinition @'
using System.Net.Http;
using System.Net;
using System.Threading;
using System.Threading.Tasks;
public class TestFeedbackHandler : HttpMessageHandler {
    public string endpoint="https://oppo-cleaner-feedback.test.workers.dev/v1/feedback";
    public int posts;
    public string payload;
    public int code=201;
    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage r, CancellationToken token) {
        await Task.Delay(25, token).ConfigureAwait(false);
        if(r.Method==HttpMethod.Get) return new HttpResponseMessage(HttpStatusCode.OK){Content=new StringContent(endpoint)};
        posts++;
        if(r.Method!=HttpMethod.Post || r.RequestUri.AbsoluteUri!=endpoint) throw new System.Exception("Invalid request");
        payload=await r.Content.ReadAsStringAsync().ConfigureAwait(false);
        return new HttpResponseMessage((HttpStatusCode)code){Content=new StringContent("{\"issue\":42}")};
    }
}
'@
$handler=[TestFeedbackHandler]::new()
if((Invoke-FeedbackRequest $handler $json) -ne 42 -or $handler.posts -ne 1 -or $handler.payload -cne $json){throw 'Preview and submitted payload mismatch'}
foreach($case in @('redirect','rate','unknown')){
    $handler=[TestFeedbackHandler]::new()
    if($case -eq 'redirect'){$handler.endpoint+='?invalid'}
    if($case -eq 'rate'){$handler.code=429}
    if($case -eq 'unknown'){$handler.code=502}
    $blocked=$false
    try{$null=Invoke-FeedbackRequest $handler $json}catch{
        $blocked=$true
        if($case -eq 'rate' -and $_.Exception.Message -notmatch 'Лимит'){throw}
        if($case -eq 'unknown' -and $_.Exception.Message -notmatch 'не подтверждена'){throw}
    }
    if(!$blocked -or $handler.posts -gt 1 -or ($case -eq 'redirect' -and $handler.posts)){throw "Failed to handle $case"}
}
Write-Host 'PASS: Windows HTTP client, exact preview, invalid address, 429 and unconfirmed publication without retry'
