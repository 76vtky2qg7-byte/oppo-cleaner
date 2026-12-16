function Safe-Field([string]$value,[string]$pattern){
    if($value -cmatch $pattern -and $value -notmatch '\s'){return $value}
    return 'unknown'
}
function Feedback-Device {
    $build=(Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue).CurrentBuildNumber
    $win=if([int]$build -ge 22000){'11-'}else{'10-'}
    $model=if($script:vendor -and $script:info){$script:info.Model}
    return [ordered]@{
        app='1.6'; windows=Safe-Field ($win+$build) '^1[01]-[0-9]{5}$'
        model=Safe-Field $model '^[A-Z]{2,5}[0-9]{2,5}[A-Z]?$'
        android=Safe-Field $script:info.Android '^[0-9]{1,2}$'
        coloros=Safe-Field $script:info.ROM '^[vV]?[0-9]{1,2}(\.[0-9]{1,3}){0,3}$'
        region=Safe-Field $script:info.Region '^[A-Z]{2,6}$'
    }
}
function Feedback-Length([string]$value){
    return ($value -replace '[\uD800-\uDBFF][\uDC00-\uDFFF]','x').Length
}
function Feedback-Json($device,$result,$stages,[string]$comment,[bool]$includeErrors){
    if($script:feedback.results -cnotcontains $result){throw 'Выберите результат.'}
    if((Feedback-Length $comment) -gt 10000){throw 'Сократите комментарий до 10 000 символов.'}
    if($comment.Normalize([Text.NormalizationForm]::FormKC) -match $script:feedback.private -or
       ($script:serial -and $script:serial.Length -ge 5 -and $comment.IndexOf($script:serial,[StringComparison]::OrdinalIgnoreCase) -ge 0)){
        throw 'Уберите из текста контакты, идентификаторы, ссылки, длинные коды и пути к файлам.'
    }
    $summary=@()
    if($includeErrors){
        $summary=@($script:errors | ForEach-Object {(Public-Failure $_).Reason} | Group-Object | ForEach-Object {
            if($script:feedback.reasons -ccontains $_.Name){[ordered]@{reason=$_.Name;count=[Math]::Min(9999,$_.Count)}}
        })
    }
    $record=$device + [ordered]@{result=$result;stages=@($stages);comment=$comment;errors=$summary}
    return ($record | ConvertTo-Json -Depth 5)
}
function Wait-Feedback($task){
    while(!$task.IsCompleted){[Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 35}
    return $task.GetAwaiter().GetResult()
}
function Send-Feedback([string]$json){
    if($env:OPPO_CLEANER_SMOKE_TEST -eq '1'){throw 'Network disabled in tests'}
    Add-Type -AssemblyName System.Net.Http
    $handler=[Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect=$false; $handler.UseCookies=$false
    return Invoke-FeedbackRequest $handler $json
}
function Invoke-FeedbackRequest($handler,[string]$json){
    $client=[Net.Http.HttpClient]::new($handler)
    $client.Timeout=[timespan]::FromSeconds(20); $client.MaxResponseContentBufferSize=4096
    try{
        $config=Wait-Feedback ($client.GetAsync('https://raw.githubusercontent.com/76vtky2qg7-byte/oppo-cleaner/main/worker/endpoint.txt'))
        if(!$config.IsSuccessStatusCode){throw 'Сервис отзывов недоступен. Данные не отправлены.'}
        $url=(Wait-Feedback ($config.Content.ReadAsStringAsync())).Trim()
        if($url -cnotmatch '^https://oppo-cleaner-feedback\.[a-z0-9-]+\.workers\.dev/v1/feedback$'){throw 'Адрес сервиса не прошёл проверку.'}
        $body=[Net.Http.StringContent]::new($json,[Text.Encoding]::UTF8,'application/json')
        try{$response=Wait-Feedback ($client.PostAsync($url,$body))}
        catch{throw 'Нет подтверждения отправки. Чтобы избежать повтора, не отправляйте отзыв снова сразу.'}
        switch([int]$response.StatusCode){
            429 {throw 'Лимит отзывов исчерпан. Попробуйте через час.'}
            400 {throw 'Сервис отклонил данные. Проверьте текст и длину комментария.'}
            503 {throw 'Сервис временно недоступен.'}
        }
        if([int]$response.StatusCode -in @(200,201)){
            $reply=(Wait-Feedback ($response.Content.ReadAsStringAsync())) | ConvertFrom-Json
            if(($reply.issue -is [int] -or $reply.issue -is [long]) -and [string]$reply.issue -match '^[1-9][0-9]{0,9}$'){return $reply.issue}
        }
        throw 'Публикация не подтверждена. Повторная отправка ограничена на 24 часа.'
    }finally{$client.Dispose()}
}
function Show-Feedback {
    $script:feedback=[IO.File]::ReadAllText((Join-Path $script:base 'feedback.json')) | ConvertFrom-Json
    $device=Feedback-Device
    $dialog=[Windows.Forms.Form]::new()
    $dialog.Text='Обратная связь'; $dialog.StartPosition='CenterParent'; $dialog.Font=$script:form.Font
    $dialog.Size=[Drawing.Size]::new(740,[Math]::Min(710,[Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height))
    $dialog.MinimumSize=[Drawing.Size]::new(540,480)
    $table=[Windows.Forms.TableLayoutPanel]::new(); $table.Dock='Fill'; $table.Padding=[Windows.Forms.Padding]::new(10)
    $table.ColumnCount=1; $table.RowCount=8; $dialog.Controls.Add($table)
    $meta=[Windows.Forms.Label]::new(); $meta.AutoSize=$true
    $meta.Text="Модель $($device.model)  ·  Android $($device.android)  ·  ColorOS $($device.coloros)  ·  Регион $($device.region)`r`nOPPO Cleaner $($device.app)  ·  Windows $($device.windows)  ·  unknown — нет данных"
    $resultBox=[Windows.Forms.ComboBox]::new(); $resultBox.DropDownStyle='DropDownList'
    $resultBox.Items.AddRange([object[]]$script:feedback.results)
    $hint=[Windows.Forms.Label]::new(); $hint.AutoSize=$true; $hint.Text='Выберите результат выше и отметьте проблемные этапы, если они были.'
    $stagesBox=[Windows.Forms.CheckedListBox]::new(); $stagesBox.CheckOnClick=$true; $stagesBox.IntegralHeight=$false
    $stagesBox.Items.AddRange([object[]]$script:feedback.stages)
    $count=[Windows.Forms.Label]::new(); $count.AutoSize=$true; $count.Text='Комментарий  0 / 10 000'
    $commentBox=[Windows.Forms.TextBox]::new(); $commentBox.Multiline=$true; $commentBox.ScrollBars='Vertical'; $commentBox.MaxLength=20000
    $include=[Windows.Forms.CheckBox]::new(); $include.AutoSize=$true
    $include.Text='Добавить только категории и количество ошибок без журналов'
    $include.Enabled=$script:errors.Count -gt 0
    $controls=[Windows.Forms.FlowLayoutPanel]::new(); $controls.AutoSize=$true
    $preview=Button 'Предпросмотр' {
        try{
            $json=Feedback-Json $device $resultBox.SelectedItem @($stagesBox.CheckedItems) $commentBox.Text $include.Checked
            Show-FeedbackPreview $dialog $json
        }catch{if($env:OPPO_CLEANER_SMOKE_TEST -eq '1'){throw};Msg $_.Exception.Message}
    }
    $commentBox.Add_TextChanged({
        $n=Feedback-Length $commentBox.Text; $count.Text="Комментарий  $n / 10 000"
        $preview.Enabled=$n -le 10000
    })
    $controls.Controls.Add($preview); $controls.Controls.Add((Button 'Закрыть' {$dialog.Close()}))
    $i=0
    foreach($ctl in @($meta,$resultBox,$hint,$stagesBox,$count,$commentBox,$include,$controls)){
        $ctl.Dock='Fill'; $table.Controls.Add($ctl,0,$i)
        $style=if($i -in @(3,5)){[Windows.Forms.RowStyle]::new('Percent',50)}else{[Windows.Forms.RowStyle]::new('AutoSize')}
        [void]$table.RowStyles.Add($style); $i++
    }
    if($env:OPPO_CLEANER_SMOKE_TEST -eq '1'){
        $script:previewTested=$false
        $dialog.Add_Shown({
            $resultBox.SelectedIndex=1; $stagesBox.SetItemChecked(1,$true); $stagesBox.SetItemChecked(4,$true)
            $commentBox.Text='я'*10001
            if($preview.Enabled){throw 'Feedback limit'}
            $commentBox.Text='я'*10000; $preview.PerformClick()
            if(!$script:previewTested){throw 'Preview missing'}
            $dialog.Close()
        })
    }
    try{[void]$dialog.ShowDialog($script:form)}finally{$dialog.Dispose()}
}
function Show-FeedbackPreview($owner,[string]$json){
    $popup=[Windows.Forms.Form]::new(); $popup.Text='Проверка перед публикацией'; $popup.StartPosition='CenterParent'
    $popup.Font=$owner.Font; $popup.Size=$owner.Size
    $data=[Windows.Forms.TextBox]::new(); $data.Multiline=$true; $data.ReadOnly=$true; $data.ScrollBars='Vertical'; $data.Dock='Fill'; $data.Text=$json
    $notice=[Windows.Forms.Label]::new(); $notice.AutoSize=$true; $notice.Dock='Top'
    $notice.Text="Отзыв станет публичным на GitHub. Удалите личные сведения.`r`nАдрес сервиса запрашивается у GitHub. Отзыв отправляется через Cloudflare."
    $buttons=[Windows.Forms.FlowLayoutPanel]::new(); $buttons.AutoSize=$true; $buttons.Dock='Bottom'
    $send=Button 'Опубликовать отзыв' {
        $buttons.Enabled=$false
        try{
            $number=Send-Feedback $json
            [void][Windows.Forms.MessageBox]::Show($popup,"Отзыв опубликован. Обращение №$number.")
            $buttons.Enabled=$true; $popup.DialogResult='OK'
        }catch{[void][Windows.Forms.MessageBox]::Show($popup,$_.Exception.Message)}
        finally{$buttons.Enabled=$true}
    } 195
    $popup.Add_FormClosing({param($sender,$e) if(!$buttons.Enabled){$e.Cancel=$true}})
    $buttons.Controls.Add((Button 'Исправить' {$popup.Close()})); $buttons.Controls.Add($send)
    $popup.Controls.Add($data); $popup.Controls.Add($notice); $popup.Controls.Add($buttons)
    if($env:OPPO_CLEANER_SMOKE_TEST -eq '1'){
        $popup.Add_Shown({
            $parsed=$data.Text|ConvertFrom-Json
            if($parsed.comment.Length -ne 10000 -or $parsed.stages.Count -ne 2 -or !$data.ReadOnly){throw 'Invalid preview'}
            $script:previewTested=$true; $popup.Close()
        })
    }
    try{if($popup.ShowDialog($owner) -eq 'OK'){$owner.Close()}}finally{$popup.Dispose()}
}
