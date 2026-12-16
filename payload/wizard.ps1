$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
if($env:OPPO_CLEANER_SMOKE_TEST -eq '1'){[Windows.Forms.Application]::SetUnhandledExceptionMode('ThrowException')}
[System.Windows.Forms.Application]::EnableVisualStyles()
$script:base = if($env:OPPO_CLEANER_HOME){$env:OPPO_CLEANER_HOME}elseif($env:RENO5_WIZARD){Split-Path -Parent $env:RENO5_WIZARD}else{$PSScriptRoot}
$script:store = if($env:OPPO_CLEANER_SMOKE_TEST -eq '1'){Join-Path ([IO.Path]::GetTempPath()) ('OPPOCleaner-smoke-'+[guid]::NewGuid().ToString('N'))}else{Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Reno5Wizard'}
[void][IO.Directory]::CreateDirectory($script:store)
$script:adb = $null; $script:serial = $null; $script:info = $null; $script:eligible = $false
$script:installed = @(); $script:disabled = @(); $script:system = @(); $script:third = @(); $script:launcherPackage = ''
$script:step = 0; $script:busy = $false; $script:grid = $null; $script:search = $null; $script:result = ''; $script:journal = $null
$script:sessionId = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$script:log = Join-Path $script:store ('wizard-' + $script:sessionId + '.log')
$script:errorLog = Join-Path $script:store ('errors-' + $script:sessionId + '.jsonl')
$script:lastAdb=$null; $script:lastFailure=$null; $script:errors=@(); $script:batchErrors=@()

$catalogText = @'
Group	Package	Description	Previous	Recommendation	Warn	Detail
01 Предустановленные приложения	com.facebook.appmanager	Менеджер приложений Facebook	uninstall	disable	false	Управляет установкой и обновлением приложений Meta в предустановленном наборе. Без него эти механизмы могут перестать работать; не нужен обычным звонкам.
01 Предустановленные приложения	com.facebook.services	Фоновые службы Facebook	uninstall	disable	false	Фоновые компоненты интеграции Meta. Отключение может убрать часть интеграции Facebook, но не гарантирует отсутствие всех сетевых запросов Meta.
01 Предустановленные приложения	com.facebook.system	Компонент установки Facebook	uninstall	disable	false	Предустановленный компонент распространения приложений Meta. Удаление для пользователя не стирает системный образ и может отключить автоматическое развёртывание этих приложений.
01 Предустановленные приложения	com.netflix.mediaclient	Netflix	uninstall	keep	false	Клиент просмотра фильмов и сериалов. Удаление убирает приложение, его уведомления и фоновые процессы; просмотр через него станет недоступен.
01 Предустановленные приложения	com.netflix.partner.activation	Партнёрская активация Netflix	uninstall	disable	false	Компонент партнёрской предустановки Netflix. Без него может не работать предложение активации Netflix от производителя.
01 Предустановленные приложения	com.google.android.youtube	YouTube	uninstall	keep	false	Клиент YouTube. После удаления просмотр возможен через браузер, но не через это приложение; локальные загрузки могут быть потеряны.
01 Предустановленные приложения	com.google.android.gm	Gmail	uninstall	keep	false	Почтовый клиент Google. Прекратятся его уведомления и синхронизация; учётная запись Google целиком не удаляется.
01 Предустановленные приложения	com.google.android.keep	Google Keep	uninstall	keep	false	Заметки и списки Google. Прекратится локальный доступ и синхронизация через Keep; несинхронизированные заметки следует сохранить заранее.
01 Предустановленные приложения	com.google.android.calendar	Календарь Google	uninstall	keep	false	Клиент календаря Google. Не будут доступны его интерфейс и напоминания; системный поставщик календаря является отдельным пакетом.
01 Предустановленные приложения	com.heytap.music	Музыка OPPO	uninstall	keep	false	Музыкальный проигрыватель OPPO. Удаление убирает этот способ воспроизведения и его уведомления; обычные аудиофайлы остаются отдельными файлами.
01 Предустановленные приложения	com.coloros.video	Видеоплеер OPPO	uninstall	keep	false	Штатный видеоплеер ColorOS. Может исчезнуть обработчик видео в галерее и проводнике; нужен альтернативный проигрыватель.
01 Предустановленные приложения	com.caf.fmradio	FM-радио	uninstall	keep	false	Приложение FM-радио для совместимого оборудования. Радиоприём через него станет недоступным; это не модем мобильной связи.
02 Магазины и автоустановка	android.autoinstalls.config.oppo	Конфигурация автоустановки приложений OPPO	uninstall	disable	false	Конфигурация OEM для автоматической установки приложений при первоначальной настройке. Удаление не убирает уже установленные игры и рекламные ярлыки.
02 Магазины и автоустановка	com.heytap.market	Магазин OPPO; ранее удаление не прошло, отключение удалось	uninstall	disable	false	Магазин приложений HeyTap. Отключение прекращает его обычный запуск и автообновления через этот магазин; Google Play остаётся отдельным. Ранее удаление было запрещено, а отключение удалось.
02 Магазины и автоустановка	com.nearme.instant.platform	Платформа мгновенных приложений; ранее ColorOS отказала в изменении	uninstall	keep	true	Платформа запуска приложений без установки. Мгновенный запуск может перестать работать. Ранее ColorOS отклоняла изменение этого пакета.
02 Магазины и автоустановка	com.oppo.quicksearchbox	Поисковый сервис OPPO	uninstall	keep	false	Поисковая интеграция рабочего стола OPPO. Может исчезнуть поиск свайпом или часть подсказок; это не пакет системного лаунчера.
02 Магазины и автоустановка	com.android.providers.partnerbookmarks	Предустановленные закладки	uninstall	disable	false	Поставщик партнёрских закладок браузера. Отключение может убрать предустановленные ссылки; обычные пользовательские закладки зависят от браузера.
02 Магазины и автоустановка	com.android.email.partnerprovider	Партнёрская конфигурация почты	uninstall	keep	false	Компонент предустановленной конфигурации почты. Может повлиять на автоматическую настройку некоторых почтовых клиентов, если они используют этот поставщик.
02 Магазины и автоустановка	com.oplus.vip	Сервис привилегий OPPO	uninstall	keep	false	Предположительно сервис предложений или привилегий OPPO. Точные зависимости неизвестны; экономия батареи не доказана.
03 Дополнительные функции ColorOS	com.android.egg	Пасхалка Android	uninstall	keep	false	Скрытая демонстрационная функция Android в сведениях о версии. Её удаление не должно влиять на обычные приложения; это не основной интерфейс системы.
03 Дополнительные функции ColorOS	com.coloros.calculator	Калькулятор	keep	keep	false	Штатный калькулятор. Полезен для вычислений; сохранён по выбранному профилю. Постоянная фоновая нагрузка не установлена.
03 Дополнительные функции ColorOS	com.coloros.childrenspace	Детский режим и ограничения доступа	keep	keep	true	Детский режим ColorOS. Могут перестать работать ограничения доступа и управление детским пространством.
03 Дополнительные функции ColorOS	com.coloros.floatassistant	Плавающий помощник	uninstall	keep	true	Плавающие элементы и быстрые действия ColorOS. Можно потерять быстрый доступ к навигации и инструментам.
03 Дополнительные функции ColorOS	com.coloros.healthcheck	Диагностика устройства; зависимости не подтверждены	uninstall	keep	false	Предположительно проверка состояния устройства. Могут пропасть встроенные диагностические проверки; назначение всех служб не подтверждено.
03 Дополнительные функции ColorOS	com.coloros.karaoke	Караоке	uninstall	keep	false	Караоке и связанные аудиоэффекты производителя. После удаления эти дополнительные функции могут исчезнуть; основная аудиосистема отдельная.
03 Дополнительные функции ColorOS	com.coloros.operationManual	Руководство пользователя	uninstall	keep	false	Встроенное руководство по эксплуатации. После удаления подсказки и документация OPPO могут стать недоступными.
03 Дополнительные функции ColorOS	com.coloros.scenemode	Сценарии использования; зависимости не подтверждены	uninstall	keep	false	Контекстные режимы и сценарии использования. Удаление может нарушить автоматизацию сценариев; полный набор зависимостей не подтверждён.
03 Дополнительные функции ColorOS	com.coloros.smartdrive	Режим вождения	uninstall	keep	false	Дополнительные функции режима вождения OPPO. Могут исчезнуть автоматические сценарии поездки; это не навигатор, но интеграция с другими службами возможна.
03 Дополнительные функции ColorOS	com.coloros.smartsidebar	Боковая панель	uninstall	keep	false	Боковая панель быстрого доступа к приложениям и инструментам. После удаления исчезнет соответствующий интерфейс; системный рабочий стол отдельный.
03 Дополнительные функции ColorOS	com.oplus.healthservice	Служба состояния устройства; точная роль неизвестна	uninstall	keep	false	Предположительно служба состояния устройства. Не доказано, что это только телеметрия; после изменения возможны сбои связанных функций.
03 Дополнительные функции ColorOS	com.google.android.accessibility.switchaccess	Специальные возможности управления	uninstall	keep	true	Управление телефоном с помощью переключателей. Если это основной способ управления, можно потерять доступ к интерфейсу.
04 Оформление и экран	com.android.theme.font.notoserifsource	Дополнительный системный шрифт	disable	keep	false	Дополнительный шрифт семейства Noto Serif. Отключение может изменить вид текста или резервный шрифт; прирост автономности не установлен.
04 Оформление и экран	com.heytap.colorfulengine	Компонент оформления; точная роль зависит от прошивки	disable	keep	false	Предположительно визуальный движок тем и эффектов. Могут измениться оформление и анимации; точная реализация зависит от прошивки.
04 Оформление и экран	com.heytap.pictorial	Карусель обоев	disable	disable	false	Карусель изображений экрана блокировки. Отключение убирает её обновления и может остановить загрузку новых обоев этим сервисом.
04 Оформление и экран	com.oplus.aod	Always On Display	disable	keep	false	Отображение информации на выключенном экране AMOLED. Отключение убирает AOD; эффект на батарею зависит от прежних настроек.
04 Оформление и экран	com.oplus.eyeprotect	Режим комфорта для глаз	disable	keep	false	Режим уменьшения синего света и комфортной цветовой температуры. После отключения соответствующие настройки могут исчезнуть; это не телеметрия.
04 Оформление и экран	com.oplus.omoji	Анимированные аватары	disable	keep	false	Анимированные аватары OPPO. Могут исчезнуть аватары и связанные эффекты в интерфейсе; расход батареи не измерен.
05 Диагностика и телеметрия	com.android.traceur	Трассировка Android	uninstall	keep	false	Штатный интерфейс записи системных трасс Android. Без него отладка производительности через этот интерфейс может стать недоступна; сам по себе пакет не доказывает сетевой сбор.
05 Диагностика и телеметрия	com.google.android.feedback	Отправка отзывов Google	uninstall	disable	false	Интерфейс отправки отзывов и отчётов Google. Удаление лишает возможности отправить отзыв через него, но не отключает всю диагностику Google.
05 Диагностика и телеметрия	com.google.android.gms.location.history	История местоположений Google, не основной GPS	uninstall	keep	true	История местоположений Google. Возможны пропуски в хронологии перемещений.
05 Диагностика и телеметрия	com.oplus.crashbox	Журналы сбоев	uninstall	keep	false	Предположительно сбор сведений о сбоях OPPO. Удаление может затруднить диагностику; конкретные получатели и объём данных не подтверждены.
05 Диагностика и телеметрия	com.oplus.interconnectcollectkit	Предположительно сбор диагностики	uninstall	keep	false	Предположительно сбор данных о взаимодействии устройств. Возможны зависимости функций соединения; сетевое назначение не подтверждено.
05 Диагностика и телеметрия	com.oplus.logkit	Системное журналирование	uninstall	keep	false	Средство системных журналов производителя. Удаление может лишить встроенные инструменты диагностических отчётов; наличие сетевой передачи не доказано.
05 Диагностика и телеметрия	com.oplus.obrain	Предположительно диагностика; точные зависимости неизвестны	uninstall	keep	false	Закрытый компонент OPPO, предположительно связанный с диагностикой. Неизвестно, какие другие функции его используют; улучшение автономности не гарантировано.
05 Диагностика и телеметрия	com.oplus.olc	Журналирование OPPO	uninstall	keep	false	Компонент журналирования OPPO. Удаление может нарушить формирование некоторых диагностических отчётов; это не доказательство передачи всех логов наружу.
05 Диагностика и телеметрия	com.oplus.onetrace	Системная трассировка	uninstall	keep	false	Предположительно средство записи системных трасс производителя. Может исчезнуть часть диагностики; точные зависимости неизвестны.
05 Диагностика и телеметрия	com.oplus.qualityprotect	Контроль качества и диагностика; зависимости неизвестны	uninstall	keep	false	Компонент контроля качества и диагностики. Назначение закрыто; удаление может затронуть и другие сервисы. Не считать его исключительно рекламным.
05 Диагностика и телеметрия	com.oplus.statistics.rom	Статистика ColorOS	uninstall	keep	false	Компонент статистики ColorOS. Удаление может ограничить один канал сбора статистики; другие системные компоненты могут продолжать работать.
05 Диагностика и телеметрия	com.qualcomm.qti.devicestatisticsservice	Статистика устройства Qualcomm	uninstall	keep	false	Предположительно статистика платформы Qualcomm. Возможности диагностики могут сократиться; назначение и сетевые обращения конкретной сборки не измерены.
06 Реклама и персонализация Google	com.google.android.adservices.api	Рекламные API Android	uninstall	keep	false	Системные интерфейсы рекламной персонализации Android. Их удаление может изменить работу приложений, использующих эти API; это не универсальный блокировщик рекламы.
06 Реклама и персонализация Google	com.google.mainline.adservices	Модуль рекламных сервисов Android	uninstall	keep	false	Системный модуль рекламных сервисов Android. Его обновления и зависимости могут управляться системой; удаление не гарантирует исчезновение рекламы.
06 Реклама и персонализация Google	com.google.android.federatedcompute	Федеративные вычисления	uninstall	keep	false	Компонент федеративных вычислений на устройстве. Может использоваться для улучшения моделей; его наличие не означает отправку всей пользовательской информации.
06 Реклама и персонализация Google	com.google.android.ondevicepersonalization.services	Персонализация на устройстве	uninstall	keep	false	Сервисы персонализации Android. После удаления отдельные персонализированные функции могут перестать работать; объём фоновой активности не измерен.
07 Прочие службы	com.google.android.apps.restore	Восстановление из резервной копии Google	uninstall	keep	true	Восстановление из резервных копий Google. Возврат приложений и настроек при настройке устройства может стать недоступен.
07 Прочие службы	com.google.ar.core	Дополненная реальность ARCore	uninstall	keep	false	Службы Google для дополненной реальности. После удаления приложения с AR могут не работать; обычная камера и навигация — отдельные функции.
07 Прочие службы	com.oplus.bttestmode	Тестирование Bluetooth	disable	keep	false	Предположительно инженерные тесты Bluetooth. Отключение может убрать тестовый интерфейс; обычное сопряжение зависит от других компонентов, но проверка обязательна.
07 Прочие службы	com.oplus.games	Игровой центр OPPO	keep	keep	false	Игровой центр и игровые инструменты OPPO. Оставлен по выбранному профилю; при наличии рекомендаций можно управлять ими в настройках самого приложения.
07 Прочие службы	com.oplus.ocloud	Облако OPPO; проверь данные и аккаунт перед изменением	uninstall	keep	false	Клиент облачной синхронизации OPPO. Удаление может прекратить резервирование и доступ к облачным функциям; сначала сохранить несинхронизированные данные.
07 Прочие службы	com.oplus.pay	Платежи OPPO; ранее ColorOS отказала в изменении	uninstall	keep	true	Платёжная интеграция OPPO. Платежи могут перестать работать. Ранее ColorOS отклоняла изменение этого пакета.
07 Прочие службы	com.oplus.wifitest	Тестирование Wi-Fi	disable	keep	false	Предположительно инженерные тесты Wi-Fi. Отключение может убрать тестовый интерфейс; стабильность обычного Wi-Fi после изменения не подтверждена.
07 Прочие службы	com.ted.number	Предположительно определитель номера	keep	keep	true	Вероятно, определитель номера или связанный справочник. При звонке могут исчезнуть сведения об абоненте.
08 GPS и навигация	com.oplus.location	Геолокация OPPO	keep	keep	true	Провайдер геолокации OPPO. Навигатор и приложения доставки могут перестать получать координаты.
08 GPS и навигация	com.oplus.locationproxy	Дополнительный компонент местоположения; возможна телеметрия, зависимости неизвестны	disable	keep	true	Служба геолокации OPPO. Зависимости точно не известны. Возможны ошибки позиционирования и фоновой передачи координат.
08 GPS и навигация	com.qualcomm.location	Геолокация Qualcomm, может участвовать в экстренном позиционировании	keep	keep	true	Служба местоположения Qualcomm. Возможны сбои навигации и определения местоположения при экстренных вызовах.
08 GPS и навигация	com.google.android.apps.maps	Google Карты, запасной навигатор	keep	keep	false	Навигатор Google. Сохранён как запасной вариант; при помехах GPS смена приложения не гарантирует исправление определения координат.
09 Qualcomm и оборудование	com.qti.confuridialer	Конференц-связь; точные зависимости неизвестны	disable	keep	true	Конференц-связь Qualcomm. Возможны сбои групповых звонков и связанных функций IMS.
09 Qualcomm и оборудование	com.qti.qcc	Диагностика Qualcomm	uninstall	keep	false	Предположительно служба диагностики Qualcomm. Точные зависимости от оборудования не установлены; удаление может уменьшить возможности диагностики.
09 Qualcomm и оборудование	com.qti.service.colorservice	Управление цветопередачей	keep	keep	true	Настройка цветов дисплея Qualcomm. Может нарушиться работа цветовых профилей экрана.
09 Qualcomm и оборудование	com.qti.snapdragon.qdcm_ff	Калибровка дисплея	keep	keep	true	Калибровка дисплея Qualcomm. Возможны искажение цветов и сбои аппаратной коррекции изображения.
09 Qualcomm и оборудование	com.qti.xdivert	Переадресация вызовов между SIM	keep	keep	true	Переадресация вызовов между SIM. Возможны пропущенные звонки при работе с двумя SIM-картами.
09 Qualcomm и оборудование	com.qualcomm.atfwd	Обработка AT-команд	keep	keep	true	Служба взаимодействия с модемом через AT-команды. Изменение может нарушить связь системы с оборудованием.
09 Qualcomm и оборудование	com.qualcomm.embms	Службы широковещательной LTE	keep	keep	true	Компонент LTE broadcast. Могут стать недоступны службы широковещательной передачи данных в сети LTE.
09 Qualcomm и оборудование	com.qualcomm.qti.ims	IMS, VoLTE и Wi-Fi Calling	keep	keep	true	Платформа IMS. Могут перестать работать звонки через VoLTE и Wi-Fi, а также часть функций обмена сообщениями.
09 Qualcomm и оборудование	com.qualcomm.qti.modemtestmode	Тестирование модема	disable	keep	true	Вероятно, тестовый интерфейс модема. Возможна потеря диагностики модема. Влияние на обычную связь не проверено.
09 Qualcomm и оборудование	com.qualcomm.qti.performancemode	Управление производительностью	keep	keep	true	Управление производительностью. Возможны замедление интерфейса, нагрев или повышенный расход заряда.
09 Qualcomm и оборудование	com.qualcomm.qti.powersavemode	Управление энергосбережением	keep	keep	true	Управление энергосбережением. Возможны изменения фоновой работы приложений и задержки уведомлений.
09 Qualcomm и оборудование	com.qualcomm.qti.qcolor	Цветопередача	keep	keep	true	Управление цветопередачей Qualcomm. Могут перестать работать настройки цвета экрана.
09 Qualcomm и оборудование	com.qualcomm.qti.remoteSimlockAuth	Авторизация блокировки SIM	keep	keep	true	Служба авторизации SIM. Возможны проблемы с регистрацией в сети и использованием SIM-карты.
09 Qualcomm и оборудование	com.qualcomm.qti.ridemodeaudio	Аудиофункции режима поездки	keep	keep	true	Аудиокомпонент режима поездки. Возможны сбои звука и вызовов в этом режиме.
09 Qualcomm и оборудование	com.qualcomm.qti.seccamservice	Компонент камеры Qualcomm	keep	keep	true	Защищённая камера Qualcomm. Возможны сбои съёмки и приложений, использующих защищённый доступ к камере.
09 Qualcomm и оборудование	com.qualcomm.qti.simcontacts	Контакты SIM	keep	keep	true	Доступ к контактам SIM. Номера с SIM-карты могут исчезнуть из телефонной книги.
09 Qualcomm и оборудование	com.qualcomm.qti.uim	Работа SIM/UIM	keep	keep	true	Управление SIM/UIM. Телефон может перестать распознавать SIM-карту или регистрироваться в мобильной сети.
09 Qualcomm и оборудование	com.qualcomm.qti.uimGbaApp	Авторизация через SIM	keep	keep	true	Аутентификация GBA через SIM. Возможны сбои авторизации в сервисах оператора и IMS.
09 Qualcomm и оборудование	com.qualcomm.qti.xrcb	Компонент XR; точная роль неизвестна	disable	keep	false	Предположительно вспомогательный XR-компонент. Полное назначение не подтверждено; отключение может затронуть приложения виртуальной или дополненной реальности.
09 Qualcomm и оборудование	com.qualcomm.qti.xrvd.service	Компонент виртуального дисплея XR	disable	keep	false	Предположительно сервис виртуального дисплея XR. Точные зависимости неизвестны.
09 Qualcomm и оборудование	com.qualcomm.uimremoteclient	Удалённый доступ к SIM	keep	keep	true	Клиент удалённого взаимодействия с SIM. Возможны сбои функций SIM и связанных сетевых сервисов.
09 Qualcomm и оборудование	com.qualcomm.uimremoteserver	Служба удалённого доступа к SIM	keep	keep	true	Сервер удалённого взаимодействия с SIM. Возможны сбои услуг оператора и функций SIM.
10 Уведомления и системные службы	com.heytap.mcs	Push-уведомления OPPO	keep	keep	true	Push-служба HeyTap. Уведомления совместимых приложений, в том числе о новых заказах, могут приходить с задержкой или исчезнуть.
10 Уведомления и системные службы	com.coloros.ocs.opencapabilityservice	Платформа OPPO; отключение может повлиять на дополнительные уведомления	disable	keep	true	Дополнительные функции ColorOS. Возможны сбои интерактивных уведомлений и Live Alerts.
10 Уведомления и системные службы	com.coloros.phonemanager	Диспетчер телефона и безопасности	keep	keep	true	Диспетчер телефона и безопасности. Могут перестать работать управление разрешениями и проверка приложений.
10 Уведомления и системные службы	com.coloros.sceneservice	Контекстные сценарии и рекомендации; зависимости неизвестны	uninstall	keep	false	Закрытая служба контекстных сценариев OPPO. Может обслуживать предложения и автоматические сценарии; точные зависимости не подтверждены.
10 Уведомления и системные службы	com.oplus.postmanservice	Внутренняя служба OPPO; точная роль неизвестна	keep	keep	true	Внутренняя служба OPPO. Назначение подтверждено частично. Возможны сбои обмена сообщениями между системными компонентами.
10 Уведомления и системные службы	com.oplus.powermonitor	Мониторинг энергопотребления и температуры	disable	keep	true	Мониторинг питания и температуры. Система может потерять часть диагностики энергопотребления и нагрева.
10 Уведомления и системные службы	com.oplus.sauhelper	Вспомогательная служба обновлений	keep	keep	true	Помощник обновлений OPPO. Возможны проблемы с установкой обновлений системы и безопасности.
10 Уведомления и системные службы	com.oplus.onet	Внутренний компонент OPPO; точная роль неизвестна	keep	keep	true	Внутренний компонент OPPO. Точное назначение неизвестно. Последствия для зависимых системных служб не проверены.
10 Уведомления и системные службы	com.oplus.stdsp	Служба безопасности/диагностики; точная роль неизвестна	keep	keep	true	Закрытая служба диагностики или безопасности. Изменение может ослабить защиту устройства.
10 Уведомления и системные службы	com.oplus.lfeh	Предположительно системное журналирование	uninstall	keep	false	Предположительно системное журналирование. Не доказано, что пакет только собирает статистику; при удалении возможна потеря диагностики или связанных функций.
10 Уведомления и системные службы	com.daemon.shelper	Предположительно мониторинг и журналирование	uninstall	keep	false	Предположительно вспомогательный мониторинг и сбор журналов. Точные зависимости не подтверждены; удаление не гарантирует отсутствие телеметрии.
10 Уведомления и системные службы	com.wapi.wapicertmanage	Сертификаты WAPI	keep	keep	true	Управление сертификатами WAPI. Возможны ошибки подключения к беспроводным сетям, использующим WAPI.
11 Безопасность и визуальные компоненты	com.oplus.encryption	Компонент шифрования OPPO	keep	keep	true	Компонент шифрования OPPO. Есть риск потерять доступ к защищённым данным.
11 Безопасность и визуальные компоненты	com.oplus.securitykeyboard	Защищённая клавиатура	keep	keep	true	Защищённая клавиатура ColorOS. При вводе паролей и платёжных данных защищённый режим может стать недоступен.
11 Безопасность и визуальные компоненты	com.oplus.engineercamera	Инженерное тестирование камеры	disable	keep	true	Инженерная диагностика камеры. Тесты камеры могут перестать работать. Влияние на обычную съёмку не проверено.
11 Безопасность и визуальные компоненты	com.oplus.engineermode	Инженерный режим	keep	keep	true	Инженерное меню OPPO. Возможна потеря аппаратной диагностики. Зависимости от других компонентов неизвестны.
11 Безопасность и визуальные компоненты	com.oplus.engineernetwork	Инженерная диагностика сети	keep	keep	true	Инженерная диагностика сети. Могут стать недоступны тесты связи и сетевого оборудования.
11 Безопасность и визуальные компоненты	com.oplus.portrait	Оформление Always On Display (Canvas)	disable	keep	false	Предположительно оформление Canvas для Always On Display. Отключение может убрать портретный эффект; расход батареи не измерен.
11 Безопасность и визуальные компоненты	com.coloros.securepay	Защита платежей	keep	keep	true	Защита платежей ColorOS. Возможны ослабление защиты и сбои банковских приложений.
11 Безопасность и визуальные компоненты	com.tencent.soter.soterserver	Биометрическая авторизация	keep	keep	true	Биометрическая авторизация Tencent Soter. Вход по отпечатку и подтверждение платежей могут стать недоступны.
11 Безопасность и визуальные компоненты	com.android.systemui.overlay.fingerprint.anim.ccyh	Анимация отпечатка пальца	disable	keep	true	Ресурсы анимации отпечатка. Возможны сбои отображения сканера на экране блокировки.
11 Безопасность и визуальные компоненты	com.android.systemui.overlay.fingerprint.anim.jslz	Анимация отпечатка пальца	disable	keep	true	Вариант анимации сканера. Может исчезнуть выбранный эффект распознавания отпечатка.
11 Безопасность и визуальные компоненты	com.android.systemui.overlay.fingerprint.anim.xklc	Анимация отпечатка пальца	disable	keep	true	Эффект сканера отпечатка. Возможны ошибки интерфейса при разблокировке.
12 Файлы, браузер и Google	com.oplus.android.overlay.modules.documentsui	Надстройка системного выбора файлов	keep	keep	true	Надстройка системного выбора документов. Возможны ошибки открытия и прикрепления файлов.
12 Файлы, браузер и Google	com.google.android.apps.nbu.files	Файловый менеджер Google; нужен другой менеджер	uninstall	keep	false	Отдельный файловый менеджер Files by Google. Удаление убирает его интерфейс, очистку и управление файлами; штатный менеджер ColorOS должен оставаться доступным.
12 Файлы, браузер и Google	com.google.android.onetimeinitializer	Первоначальная настройка Google	keep	keep	true	Первоначальная настройка приложений Google. Возможны сбои при настройке аккаунта и восстановлении приложений.
12 Файлы, браузер и Google	com.google.android.as	Android System Intelligence; умные функции	disable	keep	false	Android System Intelligence. Может обслуживать умные подсказки, распознавание и другие контекстные функции; отключение может убрать часть этих возможностей.
12 Файлы, браузер и Google	com.google.android.as.oss	Private Compute Services	disable	keep	false	Private Compute Services — вспомогательные сервисы для вычислений Android. Отключение может изменить связанные интеллектуальные функции; это не обычный рекламный модуль.
12 Файлы, браузер и Google	com.heytap.browser	Браузер OPPO; нужен другой браузер	uninstall	keep	false	Браузер OPPO. Удаление убирает его интерфейс и локальные данные могут стать недоступны; для ссылок нужен другой браузер, WebView не удаляется.
13 Рабочий стол и Google Discover	com.google.android.googlequicksearchbox	Google Discover, поиск и Ассистент; отключение убирает эти функции, может влиять на голосовой поиск	disable	keep	false	Приложение Google: лента Discover, голосовой и обычный поиск, Ассистент. Отключение может убрать ленту и голосовой поиск; Google Play и Карты — отдельные пакеты. Ранее отключение удалось.
'@
$script:catalog = @($catalogText | ConvertFrom-Csv -Delimiter "`t")
function Read-UadDatabase([string]$path) {
    # Android package IDs are case-sensitive. Windows PowerShell ConvertFrom-Json
    # cannot represent object keys that differ only in case.
    Add-Type -AssemblyName System.Web.Extensions
    $parser=New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $parser.MaxJsonLength=[int]::MaxValue
    $data=$parser.DeserializeObject([IO.File]::ReadAllText($path,[Text.Encoding]::UTF8))
    if($data -isnot [System.Collections.IDictionary]){throw 'Invalid UAD database root'}
    $index=New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    foreach($key in $data.Keys){$index.Add([string]$key,$data[$key])}
    return ,$index
}
$uadPath=Join-Path $script:base 'uad_lists.json'
$script:uad=Read-UadDatabase $uadPath
if($script:uad.Count -lt 100){throw 'Incomplete UAD reference database'}
$script:lookup = [hashtable]::new([StringComparer]::Ordinal)
$script:actions = [hashtable]::new([StringComparer]::Ordinal)
foreach ($c in $script:catalog) { $script:lookup[$c.Package] = $c; $script:actions[$c.Package] = 'Оставить' }
$script:groups = @($script:catalog | Select-Object -ExpandProperty Group -Unique)
$script:inventoryStep = 2 + $script:groups.Count
$script:reviewStep = $script:inventoryStep + 1
$script:desktopStep = $script:reviewStep + 1
$script:finishStep = $script:desktopStep + 1
$script:labels = @{'uninstall'='Удалить'; 'disable'='Отключить'; 'keep'='Оставить'}
function Log([string]$s) {
    try { Add-Content -LiteralPath $script:log -Value ('{0} {1}' -f (Get-Date -Format s),$s) -Encoding UTF8 -ErrorAction Stop }
    catch { $script:logWarning='Часть диагностического журнала недоступна. '+$_.Exception.Message }
}
function Record-Failure([string]$package,[string]$action,[string]$command,$r,$before,$after,[string]$message) {
    $f=[pscustomobject]@{Time=(Get-Date -Format o); Stage=($script:step+1); Model=if($script:info){$script:info.Model}else{'Unknown'}; Android=if($script:info){$script:info.Android}else{''}; ROM=if($script:info){$script:info.ROM}else{''}; Package=$package; Action=$action; Command=$command; ExitCode=if($null -ne $r){$r.Code}else{$null}; Stdout=if($null -ne $r){$r.Out}else{''}; Stderr=if($null -ne $r){$r.Err}else{''}; Before=$before; After=$after; DiagnosticCommand=if($script:lastAdb -and $script:lastAdb.Command -ne $command){$script:lastAdb.Command}else{''}; DiagnosticStderr=if($script:lastAdb -and $script:lastAdb.Command -ne $command){$script:lastAdb.Err}else{''}; Error=$message}
    $f | Add-Member -NotePropertyName Description -NotePropertyValue $(if($script:lookup.ContainsKey($package)){$script:lookup[$package].Description}else{''})
    $attempt=1+@($script:errors | Where-Object {$_.Package -ceq $package -and $_.Action -eq $action}).Count
    $f | Add-Member -NotePropertyName Attempt -NotePropertyValue $attempt
    $script:lastFailure=$f; $script:errors+= $f
    try {
        $f | ConvertTo-Json -Depth 6 -Compress | Add-Content -LiteralPath $script:errorLog -Encoding UTF8 -ErrorAction Stop
    } catch { $script:logWarning='Не удалось записать JSONL. '+$_.Exception.Message }
    Log ('FAILURE '+($f | ConvertTo-Json -Depth 6 -Compress))
}
function Msg([string]$s,[string]$title='Reno5 • Мастер очистки') { [void][System.Windows.Forms.MessageBox]::Show($script:form,$s,$title,'OK','Information') }
function Confirm([string]$s) { return ([System.Windows.Forms.MessageBox]::Show($script:form,$s,'Подтверждение','YesNo','Warning',[System.Windows.Forms.MessageBoxDefaultButton]::Button2) -eq 'Yes') }
function Find-Adb {
    $path=Join-Path $script:base 'adb.exe'
    if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    return $null
}
$script:adb = Find-Adb
function Invoke-Adb([string[]]$Tokens) {
    if($env:OPPO_CLEANER_SMOKE_TEST -eq '1'){throw 'Device access forbidden in GUI self-test'}
    if($script:busy){[Windows.Forms.Application]::DoEvents()}
    if (-not $script:adb -or -not (Test-Path -LiteralPath $script:adb -PathType Leaf)) { throw 'Встроенный adb.exe недоступен. Закройте и заново откройте мастер.' }
    foreach ($t in $Tokens) { if ($t -notmatch '^[A-Za-z0-9_./:=@-]+$') { throw 'Недопустимый аргумент ADB.' } }
    $publicTokens=@($Tokens); if($publicTokens.Count -ge 2 -and $publicTokens[0] -eq '-s'){$publicTokens=@($publicTokens | Select-Object -Skip 2)}
    $script:lastAdb=[pscustomobject]@{Command=('adb '+($publicTokens -join ' ')); Code=$null; Out=''; Err=''}
    $pi = New-Object System.Diagnostics.ProcessStartInfo
    $pi.FileName = $script:adb; $pi.Arguments = ($Tokens -join ' '); $pi.UseShellExecute = $false; $pi.CreateNoWindow = $true
    $pi.RedirectStandardOutput = $true; $pi.RedirectStandardError = $true
    $pi.StandardOutputEncoding = [Text.Encoding]::UTF8; $pi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $p = New-Object System.Diagnostics.Process; $p.StartInfo = $pi
    try {
        [void]$p.Start(); $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
        $clock=[Diagnostics.Stopwatch]::StartNew()
        # Keep painting during USB waits. Busy disables all commands and closing.
        while(-not ($p.WaitForExit(40) -and $o.IsCompleted -and $e.IsCompleted)){
            if($clock.ElapsedMilliseconds -ge 25000){
                if(-not $p.HasExited){try { $p.Kill() } catch { Log $_.Exception.Message }}
                throw 'ADB не ответил за 25 секунд. Операция могла выполниться частично.'
            }
            if($script:busy){[System.Windows.Forms.Application]::DoEvents()}
        }
        $script:lastAdb.Code=$p.ExitCode; $script:lastAdb.Out=$o.Result.Trim(); $script:lastAdb.Err=$e.Result.Trim()
        if($p.ExitCode -ne 0 -or $script:lastAdb.Out -match '(?im)^(Error:|Failure|Exception occurred|java\.lang\.)' -or $script:lastAdb.Err){Log ('ADB RESULT '+$script:lastAdb.Command+' code='+$p.ExitCode+' stdout='+$script:lastAdb.Out+' stderr='+$script:lastAdb.Err)}
        return [pscustomobject]@{Code=$p.ExitCode; Out=$script:lastAdb.Out; Err=$script:lastAdb.Err}
    } catch { $script:lastAdb.Err=$_.Exception.Message; throw } finally { $p.Dispose() }
}
function Phone([string[]]$Tokens) {
    if (-not $script:serial -or $script:serial -notmatch '^[A-Za-z0-9_.:-]+$') { throw 'Нет выбранного устройства.' }
    return (Invoke-Adb (@('-s',$script:serial) + $Tokens))
}
function Adb-Failed($r) {
    return ($null -eq $r -or $r.Code -ne 0 -or ($r.Out+"`n"+$r.Err) -match '(?im)^\s*(?:adb(?:\.exe)?:|error\b|failure\b|failed\b|exception occurred|securityexception|java\.lang\.|permission denial)')
}
function Read-Phone([string[]]$Tokens) {
    $r = Phone $Tokens
    if (Adb-Failed $r) { throw ('ADB: '+$r.Out+' '+$r.Err) }
    return $r.Out
}
function Packages([string[]]$Flags) {
    $raw = Read-Phone (@('shell','pm','list','packages','--user','0') + $Flags)
    return @($raw -split '\r?\n' | ForEach-Object { if ($_ -match '^package:([A-Za-z0-9_.]+)\s*$') { $Matches[1] } })
}
function Get-Home {
    $r = Phone @('shell','cmd','package','resolve-activity','--brief','--user','0','-a','android.intent.action.MAIN','-c','android.intent.category.HOME')
    if ($r.Code -eq 0) { foreach ($line in ($r.Out -split '\r?\n')) { if ($line.Trim() -match '^([A-Za-z0-9_.]+)/[A-Za-z0-9_.$]+$') { return $Matches[1] } } }
    return ''
}
function Read-Inventory {
    $script:installed = @(Packages @()); $script:disabled = @(Packages @('-d')); $script:system = @(Packages @('-s')); $script:third = @(Packages @('-3'))
    if ($script:installed.Count -lt 10) { throw 'Список пакетов неполный. Изменения не разрешены.' }
    $script:launcherPackage = Get-Home
    try {
    $inv = @($script:installed | Sort-Object | ForEach-Object { [pscustomobject]@{Package=$_; System=($script:system -ccontains $_); Disabled=($script:disabled -ccontains $_)} })
    $inv | Export-Csv -LiteralPath (Join-Path $script:store 'inventory.csv') -NoTypeInformation -Encoding UTF8
    } catch { $script:logWarning='Ошибка экспорта списка. '+$_.Exception.Message }
}
function Connected-Serial {
    $r=Invoke-Adb @('devices')
    if($r.Code -ne 0){throw ('Ошибка ADB. '+$r.Err)}
    $lines=@($r.Out -split '\r?\n' | Where-Object {$_ -and $_ -notmatch '^List of devices attached\s*$'})
    if($lines.Count -ne 1){throw 'Нужен ровно один телефон. Проверьте кабель данных, USB-драйвер и отключите другие устройства и эмуляторы.'}
    if($lines[0] -match '\sunauthorized\s*$'){throw 'unauthorized. Разблокируйте экран и подтвердите отладку USB для этого компьютера.'}
    if($lines[0] -match '\soffline\s*$'){throw 'offline. Переподключите USB-кабель и дождитесь полной загрузки телефона.'}
    if($lines[0] -cnotmatch '^([A-Za-z0-9_.:-]+)\s+device\s*$'){throw 'Устройство не готово для обычного подключения ADB.'}
    return $Matches[1]
}
function Scan {
    $script:eligible=$false; $script:serial=$null; $script:info=$null
    $script:serial=Connected-Serial
    if($script:planSerial -cne $script:serial){
        foreach($c in $script:catalog){$script:actions[$c.Package]='Оставить'}
        $script:batchErrors=@(); $script:result=''; $script:journal=$null
        $script:backupPath=$null; $script:planSerial=$script:serial
    }
    $model=Read-Phone @('shell','getprop','ro.product.model'); $android=Read-Phone @('shell','getprop','ro.build.version.release')
    $rom=Read-Phone @('shell','getprop','ro.build.version.oplusrom'); if (-not $rom) {$rom=Read-Phone @('shell','getprop','ro.build.version.opporom')}
    $user=Read-Phone @('shell','am','get-current-user'); $boot=Read-Phone @('shell','getprop','sys.boot_completed')
    if ($boot -ne '1') { throw 'Телефон ещё загружается. Разблокируйте экран и повторите обнаружение.' }
    $script:info=[pscustomobject]@{Model=$model; Android=$android; ROM=$rom; User=$user}
    if ($user -ne '0') { throw 'Поддерживается только основной пользователь Android (0). Изменений нет.' }
    Read-Inventory
    $script:eligible=($model -eq 'CPH2159' -and $android -eq '13' -and $rom -match '^V?13(\.|$)')
    Log ('SCAN '+$model+' Android '+$android+' ColorOS '+$rom+' packages '+$script:installed.Count+' profile allowed '+$script:eligible)
}
function Assert-Device {
    if (-not $script:eligible) { throw 'Профиль очистки доступен только для CPH2159 / Android 13 / ColorOS 13, пользователь 0.' }
    if ((Connected-Serial) -cne $script:serial -or (Read-Phone @('shell','getprop','sys.boot_completed')) -ne '1'){throw 'Устройство изменилось или перезапускается. Повторите диагностику.'}
    if ((Read-Phone @('shell','getprop','ro.product.model')) -ne $script:info.Model -or (Read-Phone @('shell','am','get-current-user')) -ne '0' -or (Read-Phone @('shell','getprop','ro.build.version.release')) -ne '13') { throw 'Устройство или активный пользователь изменились. Выполните диагностику снова.' }
    $rom=Read-Phone @('shell','getprop','ro.build.version.oplusrom'); if (-not $rom) {$rom=Read-Phone @('shell','getprop','ro.build.version.opporom')}
    if ($rom -ne $script:info.ROM) { throw 'Версия прошивки изменилась. Повторите диагностику.' }
}
function User-State([string]$pkg) {
    $s=Read-Phone @('shell','dumpsys','package',$pkg)
    $block=[regex]::Match($s,'(?ms)^[ \t]*Package \['+[regex]::Escape($pkg)+'\].*?(?=^[ \t]*Package \[|\z)')
    $m=[regex]::Match($block.Value,'(?m)^[ \t]*User 0:[ \t]*([^\r\n]+)')
    if (-not $m.Success) { throw ('Не удалось определить исходное состояние '+$pkg) }
    $line=$m.Groups[1].Value; $im=[regex]::Match($line,'\binstalled=(true|false)\b'); $en=[regex]::Match($line,'\benabled=([0-4])\b')
    if (-not $im.Success -or -not $en.Success) { throw ('Не удалось прочитать installed/enabled: '+$pkg) }
    return [pscustomobject]@{Installed=($im.Groups[1].Value -eq 'true'); Enabled=[int]$en.Groups[1].Value}
}
function Save-Journal($j,[string]$file) {
    $temp=$file+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    try {
        $bytes=[Text.Encoding]::UTF8.GetBytes(($j | ConvertTo-Json -Depth 7))
        $stream=[IO.File]::Open($temp,'CreateNew','Write','None')
        try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
        if([IO.File]::Exists($file)){[IO.File]::Replace($temp,$file,$file+'.bak',$true)}
        else{[IO.File]::Move($temp,$file)}
    } catch { throw ('Запись журнала восстановления невозможна. '+$_.Exception.Message) }
    finally { if([IO.File]::Exists($temp)){[IO.File]::Delete($temp)} }
}
function State-Label([string]$p) { if ($script:installed -cnotcontains $p) { return 'Нет у user 0' }; if ($script:disabled -ccontains $p) { return 'Отключён' }; return 'Установлен' }
function Action-Allowed([string]$pkg,[string]$action) {
    if (-not $script:lookup.ContainsKey($pkg)) { return $false }
    if (-not $script:eligible -or $action -notin @('Удалить','Отключить') -or $script:installed -cnotcontains $pkg -or $pkg -eq $script:launcherPackage) { return $false }
    if ($action -eq 'Удалить' -and $script:system -cnotcontains $pkg) { return $false }
    return $true
}
function Apply-Plan([switch]$RetryFailed) {
    Assert-Device; Read-Inventory
    $todo=@($script:catalog | Where-Object { Action-Allowed $_.Package $script:actions[$_.Package] } | Sort-Object @{Expression={if($script:actions[$_.Package] -eq 'Отключить'){0}else{1}}}, @{Expression={$_.Package}})
    if($RetryFailed){
        $retry=@{}
        foreach($f in $script:batchErrors){$retry[$f.Package]=$f.Action}
        $todo=@($todo | Where-Object {$retry[$_.Package] -eq $script:actions[$_.Package]})
    }
    $script:batchErrors=@(); $script:result=''
    if ($todo.Count -eq 0) { $script:result='Нет выбранных доступных операций.'; return }
    $script:journal=Join-Path $script:store ('restore-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N').Substring(0,6)+'.json')
    $script:result='Очистка не завершена. Путь журнала восстановления — '+$script:journal
    $j=[pscustomobject]@{Version=1; Model=$script:info.Model; ROM=$script:info.ROM; Serial=$script:serial; User=0; Entries=@()}
    Save-Journal $j $script:journal
    $removed=0; $disabledCount=0; $skip=0; $fail=0; $done=0
    foreach ($c in $todo) {
        Assert-Device
        $pkg=$c.Package; $act=$script:actions[$pkg]; $done++
        Status ('Обработка '+$done+'/'+$todo.Count+': '+$pkg)
        $entry=$null; $r=$null; $before=$null; $after=$null
        $tokens=if($act -eq 'Удалить'){@('shell','pm','uninstall','-k','--user','0',$pkg)}else{@('shell','pm','disable-user','--user','0',$pkg)}
        $command='adb '+($tokens -join ' ')
        try { $before=User-State $pkg } catch {
            $fail++
            Record-Failure $pkg $act $command $script:lastAdb $null $null $_.Exception.Message
            $script:batchErrors+= $script:lastFailure
            Assert-Device
            continue
        }
        if (-not $before.Installed -or ($act -eq 'Отключить' -and $before.Enabled -in @(2,3,4))) {
            $skip++; Log ('SKIP '+$pkg); $script:actions[$pkg]='Оставить'; continue
        }
        $entry=[pscustomobject]@{Package=$pkg; Action=$act; BeforeInstalled=$before.Installed; BeforeEnabled=$before.Enabled; Status='pending'; Output=''}
        $j.Entries += $entry
        # Write rollback before changing the device. Journal failures are critical.
        Save-Journal $j $script:journal
        Log ('BEGIN '+$command+' before='+($before | ConvertTo-Json -Compress))
        try {
            $r=Phone $tokens
            $entry.Output=($r.Out+' '+$r.Err).Trim()
            $after=User-State $pkg
            $verified= if ($act -eq 'Удалить') { -not $after.Installed } else { $after.Installed -and $after.Enabled -eq 3 }
            if (-not $verified -or (Adb-Failed $r)) { throw ('ADB не подтвердил операцию: '+$entry.Output) }
            $entry.Status='ok'
        } catch {
            $why=$_.Exception.Message; $fail++
            if(-not $r -and $script:lastAdb -and $script:lastAdb.Command -eq $command){$r=$script:lastAdb}
            if(-not $after){
                try { $after=User-State $pkg } catch { $why+=' '+$_.Exception.Message }
            }
            $entry.Status=if($after){'failed'}else{'uncertain'}
            if($after -and (($act -eq 'Удалить' -and -not $after.Installed) -or ($act -eq 'Отключить' -and $after.Installed -and $after.Enabled -eq 3))){
                $entry | Add-Member -NotePropertyName VerifiedChange -NotePropertyValue $true
            }
            $entry.Output=($entry.Output+' '+$why).Trim()
            Save-Journal $j $script:journal
            Record-Failure $pkg $act $command $r $before $after $why
            $script:batchErrors+= $script:lastFailure
            Assert-Device
            continue
        }
        Save-Journal $j $script:journal
        Log ('OK '+$act+' '+$pkg+' after='+($after | ConvertTo-Json -Compress))
        if($act -eq 'Удалить'){$removed++}else{$disabledCount++}
        $script:actions[$pkg]='Оставить'
    }
    $script:result="Очистка завершена. Проверено: $done. Удалено: $removed; отключено: $disabledCount; пропущено: $skip; ошибок: $fail."
    $script:result+="  Журнал отката: "+$script:journal
    Log $script:result
    Read-Inventory
}

function Assert-Journal($j) {
    if($j -isnot [pscustomobject] -or $j.Version -ne 1 -or $j.Serial -isnot [string] -or
       $j.Serial -cne $script:serial -or $j.Model -cne $script:info.Model -or
       $null -eq $j.User -or $j.User -ne 0 -or $j.ROM -cne $script:info.ROM){
        throw 'Файл относится к другому телефону, пользователю или версии ColorOS.'
    }
    if($j.Entries -isnot [array] -or $j.Entries.Count -gt 117){throw 'Неверный список служб.'}
    $seen=[hashtable]::new([StringComparer]::Ordinal)
    foreach($e in $j.Entries){
        $pkg=[string]$e.Package
        if($e.Package -isnot [string] -or -not $script:lookup.ContainsKey($pkg) -or $seen.ContainsKey($pkg) -or
           ($e.BeforeEnabled -isnot [int] -and $e.BeforeEnabled -isnot [long]) -or $e.BeforeEnabled -notin @(0,1,2,3,4) -or
           $e.BeforeInstalled -isnot [bool] -or -not $e.BeforeInstalled -or $e.Action -notin @('Удалить','Отключить') -or
           $e.Status -notin @('pending','uncertain','failed','ok','restoring','restored')){throw 'Некорректная запись или неизвестный пакет.'}
        $seen[$pkg]=$true
    }
}
function Read-Journal([string]$path){
    if((Get-Item -LiteralPath $path -ErrorAction Stop).Length -gt 8MB){throw 'Слишком большой журнал восстановления.'}
    $j=[IO.File]::ReadAllText($path,[Text.Encoding]::UTF8) | ConvertFrom-Json -ErrorAction Stop
    Assert-Journal $j
    return $j
}
function Get-RecoveryPlan([string]$sourceFile=''){
    $byPackage=[hashtable]::new([StringComparer]::Ordinal)
    $skipped=0
    $files=if($sourceFile){Get-Item -LiteralPath $sourceFile -ErrorAction Stop}else{
        Get-ChildItem -LiteralPath $script:store -Filter 'restore-*.json' -File | Sort-Object Name
    }
    foreach($file in $files){
        try{$j=Read-Journal $file.FullName}
        catch{
            if($sourceFile){throw}
            $skipped++
            Log ('SKIPPED JOURNAL '+$file.Name+' '+$_.Exception.Message)
            continue
        }
        foreach($e in $j.Entries){
            $pkg=$e.Package
            if($e.Status -eq 'restored'){$byPackage.Remove($pkg); continue}
            if($e.Status -eq 'failed' -and $e.VerifiedChange -ne $true){continue}
            $original=[int]$e.BeforeEnabled
            # A disable followed by a removal needs just one row and the original enabled state.
            if($e.Action -eq 'Удалить' -and $original -eq 3 -and $byPackage.ContainsKey($pkg) -and $byPackage[$pkg].Action -eq 'Отключить'){
                $original=$byPackage[$pkg].BeforeEnabled
            }
            $byPackage[$pkg]=[pscustomobject]@{
                Package=$pkg; Description=$script:lookup[$pkg].Description; Action=$e.Action
                BeforeInstalled=$true; BeforeEnabled=$original
                Status=if($e.Status -eq 'failed'){'ok'}else{$e.Status}
            }
        }
    }
    $entries=@(foreach($item in $script:catalog){
        $pkg=$item.Package
        if(-not $byPackage.ContainsKey($pkg) -or $pkg -ceq $script:launcherPackage){continue}
        $entry=$byPackage[$pkg]
        if($entry.Status -eq 'restoring'){$entry;continue}
        if($entry.Action -eq 'Отключить' -and $script:installed -ccontains $pkg -and $script:disabled -ccontains $pkg){$entry}
        if($entry.Action -eq 'Удалить' -and $script:installed -cnotcontains $pkg){$entry}
    })
    return [pscustomobject]@{Version=1; Model=$script:info.Model; ROM=$script:info.ROM; Serial=$script:serial; User=0; Entries=$entries; SkippedFiles=$skipped}
}
function Save-RecoveryBackup($plan){
    Assert-Journal $plan
    if(!$plan.Entries.Count){return ''}
    $folder=Join-Path $script:store 'Backups'
    [void][IO.Directory]::CreateDirectory($folder)
    $json=$plan | ConvertTo-Json -Depth 7
    if($script:backupPath -and [IO.File]::Exists($script:backupPath) -and [IO.File]::ReadAllText($script:backupPath) -ceq $json){return $script:backupPath}
    $path=Join-Path $folder ('OPPO-Services-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N').Substring(0,6)+'.json')
    Save-Journal $plan $path
    if([IO.File]::ReadAllText($path) -cne $json){throw 'Проверка резервной копии не прошла.'}
    return $path
}
function Restore-Journal([string]$path){
    $plan=Read-Journal $path
    Restore-Entries $plan @($plan.Entries | ForEach-Object {$_.Package})
}
function Restore-Entries($plan,[string[]]$selected) {
    Assert-Device
    Assert-Journal $plan
    if(-not $selected.Count){throw 'Отметьте службы для восстановления.'}
    $entries=@($plan.Entries | Where-Object {$selected -ccontains $_.Package -and $_.Status -ne 'restored'})
    if($entries.Count -ne $selected.Count){throw 'Список выбранных служб не совпадает с журналом.'}
    $ok=0; $failed=0
    $receipt=[pscustomobject]@{Version=1; Model=$plan.Model; ROM=$plan.ROM; Serial=$plan.Serial; User=0; Entries=@()}
    $receiptPath=Join-Path $script:store ('restore-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'-'+[guid]::NewGuid().ToString('N').Substring(0,6)+'-returned.json')
    $script:result='Восстановление не завершено.'
    $script:batchErrors=@()
    for($i=$entries.Count-1;$i -ge 0;$i--) {
        $e=$entries[$i]; $pkg=[string]$e.Package
        Assert-Device
        Status ('Восстановление: '+$pkg)
        $before=$null; $s=$null; $critical=$false
        try {
            $before=User-State $pkg; $s=$before
            if($pkg -ceq $script:launcherPackage){throw 'Активный лаунчер пропущен.'}
            if($e.Status -ne 'restoring' -and $e.Action -eq 'Удалить' -and $before.Installed -and $before.Enabled -ne [int]$e.BeforeEnabled){
                throw 'Пакет уже установлен и его состояние отличается от сохранённого. Изменение пропущено.'
            }
            if(-not $s.Installed -and $e.Action -ne 'Удалить'){throw 'Пакет удалён вне этого плана. Переустановка пропущена.'}
            if($e.Action -eq 'Отключить' -and $s.Enabled -ne 3 -and $s.Enabled -ne [int]$e.BeforeEnabled){
                throw 'Состояние изменено вне плана. Проверьте приложение вручную.'
            }
            # Persist the target before install-existing: a later enable may fail or the cable may disconnect.
            $progressEntry=[pscustomobject]@{Package=$pkg; Action=$e.Action; BeforeInstalled=$true; BeforeEnabled=[int]$e.BeforeEnabled; Status='restoring'}
            $receipt.Entries+=$progressEntry
            try {Save-Journal $receipt $receiptPath} catch {$critical=$true; throw}
            if (-not $s.Installed) {
                $null=Read-Phone @('shell','cmd','package','install-existing','--user','0',$pkg)
                $s=User-State $pkg
                if(-not $s.Installed){throw 'Установка для пользователя 0 не подтверждена.'}
            }
            if ($s.Enabled -ne [int]$e.BeforeEnabled) {
                $verb=@('default-state','enable','disable','disable-user','disable-until-used')[[int]$e.BeforeEnabled]
                try { Assert-Device } catch { $critical=$true; throw }
                $null=Read-Phone @('shell','pm',$verb,'--user','0',$pkg)
            }
            $s=User-State $pkg
            if (-not $s.Installed -or $s.Enabled -ne [int]$e.BeforeEnabled) { throw 'Исходное состояние не подтверждено.' }
            $progressEntry.Status='restored'
            try {Save-Journal $receipt $receiptPath} catch {$critical=$true; throw}
            $script:actions[$pkg]='Оставить'
            $ok++; Log ('RESTORED '+$pkg+' enabled='+$s.Enabled)
        } catch {
            if($critical){throw}
            $failed++; $why=$_.Exception.Message
            $last=$script:lastAdb; $cmd=if($last){$last.Command}else{'Восстановление состояния'}
            Record-Failure $pkg 'Восстановление' $cmd $last $before $s $why
            Assert-Device
        }
    }
    $script:result="Восстановлено/уже в исходном состоянии: $ok. Ошибок: $failed. Данные приложений не гарантируются."
    if($failed){$script:result+=' Для повтора откройте «Восстановить службы».'}
    Log $script:result
    Read-Inventory
}
# -------------------------- UI --------------------------
$script:form=New-Object System.Windows.Forms.Form
$script:form.Text='OPPO Cleaner • Мастер очистки ColorOS v1.4'; $screen=[Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$script:form.AutoScaleMode='Dpi'; $script:form.AutoScaleDimensions=[Drawing.SizeF]::new(96,96)
$script:form.MinimumSize=[Drawing.Size]::new([Math]::Min(850,$screen.Width),[Math]::Min(590,$screen.Height))
$script:form.Size=[Drawing.Size]::new([Math]::Min(1380,$screen.Width),[Math]::Min(820,$screen.Height))
$script:form.StartPosition='CenterScreen'; $script:form.Font=New-Object System.Drawing.Font('Segoe UI',10); $script:form.BackColor=[System.Drawing.Color]::FromArgb(245,247,250)
$layout=New-Object System.Windows.Forms.TableLayoutPanel; $layout.Dock='Fill'; $layout.ColumnCount=1; $layout.RowCount=4
[void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',96)))
[void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Percent',100)))
[void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute',30)))
[void]$layout.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('AutoSize')))
$script:form.Controls.Add($layout)
$head=New-Object System.Windows.Forms.Panel; $head.Dock='Fill'; $head.BackColor=[System.Drawing.Color]::FromArgb(25,43,65); $layout.Controls.Add($head,0,0)
$script:kicker=New-Object System.Windows.Forms.Label; $script:kicker.Location=New-Object System.Drawing.Point(20,10); $script:kicker.Size=New-Object System.Drawing.Size(1050,24); $script:kicker.ForeColor=[System.Drawing.Color]::FromArgb(180,203,224); $head.Controls.Add($script:kicker)
$script:title=New-Object System.Windows.Forms.Label; $script:title.Location=New-Object System.Drawing.Point(20,36); $script:title.Size=New-Object System.Drawing.Size(1050,44); $script:title.Font=New-Object System.Drawing.Font('Segoe UI',20,[System.Drawing.FontStyle]::Bold); $script:title.ForeColor=[System.Drawing.Color]::White; $head.Controls.Add($script:title)
$script:body=New-Object System.Windows.Forms.Panel; $script:body.Dock='Fill'; $script:body.Padding=New-Object System.Windows.Forms.Padding(16,10,16,10); $layout.Controls.Add($script:body,0,1)
$script:status=New-Object System.Windows.Forms.Label; $script:status.Dock='Fill'; $script:status.Padding=New-Object System.Windows.Forms.Padding(16,4,0,0); $script:status.ForeColor=[System.Drawing.Color]::FromArgb(60,79,97); $layout.Controls.Add($script:status,0,2)
$script:nav=New-Object System.Windows.Forms.FlowLayoutPanel; $nav=$script:nav; $nav.Dock='Fill'; $nav.Padding=New-Object System.Windows.Forms.Padding(10,8,8,5); $nav.WrapContents=$true; $nav.AutoSize=$true; $nav.AutoSizeMode='GrowAndShrink'; $layout.Controls.Add($nav,0,3)
function Button([string]$text,[scriptblock]$onClick,[int]$width=150) {
    $b=New-Object System.Windows.Forms.Button; $b.Text=$text; $b.MinimumSize=[Drawing.Size]::new($width,36); $b.AutoSize=$true; $b.AutoSizeMode='GrowAndShrink'; $b.Margin=New-Object System.Windows.Forms.Padding(5,3,5,3); $b.FlatStyle='System'; $b.Add_Click($onClick); return $b
}
function Status([string]$s) { $script:status.Text=$s; $script:status.Refresh() }
function Busy([scriptblock]$work) {
    if ($script:busy) { return }; $script:busy=$true; $script:form.UseWaitCursor=$true; $script:body.Enabled=$false; $script:nav.Enabled=$false
    $script:lastFailure=$null; $script:lastAdb=$null
    try { & $work } catch {
        $why=$_.Exception.Message
        try { $last=$script:lastAdb; $cmd=if($last){$last.Command}else{''}; Record-Failure '' 'Диагностика / критическая ошибка этапа' $cmd $last $null $null $why } catch { Msg ('Не удалось сохранить ошибку: '+$_.Exception.Message) }
        Show-ErrorHelp $why
        if($script:step -eq $script:reviewStep){Show-Page}
        Status 'Операция остановлена. Ошибка записана; см. «Ошибки / ChatGPT».'
    }
    finally {
        $script:busy=$false; $script:form.UseWaitCursor=$false; $script:body.Enabled=$true; $script:nav.Enabled=$true
        if($script:logWarning){Msg $script:logWarning; $script:logWarning=$null}
    }
}
function Add-Text([string]$text,[int]$height=110) {
    $l=New-Object System.Windows.Forms.Label; $l.Text=$text; $l.Dock='Top'; $l.Height=$height; $l.AutoEllipsis=$true; $l.Padding=New-Object System.Windows.Forms.Padding(4,5,4,4); $l.ForeColor=[System.Drawing.Color]::FromArgb(30,45,62); $script:body.Controls.Add($l); $l.SendToBack(); return $l
}
function Add-TopBar {
    $f=New-Object System.Windows.Forms.FlowLayoutPanel; $f.Dock='Top'; $f.AutoSize=$true; $f.AutoSizeMode='GrowAndShrink'; $f.WrapContents=$true; $script:body.Controls.Add($f); $f.SendToBack(); return $f
}
function Add-Readout([string]$text) {
    $t=New-Object System.Windows.Forms.TextBox; $t.Multiline=$true; $t.ReadOnly=$true; $t.ScrollBars='Both'; $t.WordWrap=$true; $t.Dock='Fill'; $t.BackColor=[System.Drawing.Color]::White; $t.Font=New-Object System.Drawing.Font('Segoe UI',11); $t.Text=$text; $script:body.Controls.Add($t); $t.BringToFront(); return $t
}
function New-Grid($parent=$script:body) {
    $g=New-Object System.Windows.Forms.DataGridView; $g.Dock='Fill'; $g.AllowUserToAddRows=$false; $g.AllowUserToDeleteRows=$false; $g.AllowUserToResizeRows=$false; $g.MultiSelect=$false; $g.RowHeadersVisible=$false; $g.SelectionMode='FullRowSelect'; $g.BackgroundColor=[System.Drawing.Color]::White; $g.BorderStyle='FixedSingle'; $g.AutoSizeRowsMode='DisplayedCells'; $g.DefaultCellStyle.WrapMode='True'; $g.ColumnHeadersHeight=38; $g.AlternatingRowsDefaultCellStyle.BackColor=[System.Drawing.Color]::FromArgb(241,245,249)
    $g.Add_DataError({param($sender,$e)
        $script:gridError='Ошибка таблицы. '+$e.Exception.Message
        Log $script:gridError; Status $script:gridError
        $e.ThrowException=($env:OPPO_CLEANER_SMOKE_TEST -eq '1')
    })
    $g.Add_CurrentCellDirtyStateChanged({param($sender,$e) if($sender.IsCurrentCellDirty){[void]$sender.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit)}})
    $parent.Controls.Add($g); $g.BringToFront(); return $g
}
function Column($g,[string]$name,[string]$header,[int]$width,[bool]$fill=$false) {
    $c=New-Object System.Windows.Forms.DataGridViewTextBoxColumn; $c.Name=$name; $c.HeaderText=$header; $c.Width=$width; $c.ReadOnly=$true
    if ($fill) {$c.AutoSizeMode='Fill'; $c.MinimumWidth=160}; [void]$g.Columns.Add($c)
}
function Confirm-Package($item,[string]$action) {
    $dialog=[Windows.Forms.Form]::new()
    try {
        $dialog.Text='Предупреждение о риске'
        $dialog.StartPosition='CenterParent'
        $dialog.Font=$script:form.Font
        $dialog.MinimizeBox=$false; $dialog.MaximizeBox=$false
        $dialog.ClientSize=[Drawing.Size]::new(560,270)
        $dialog.MinimumSize=[Drawing.Size]::new(440,270)
        $dialog.Padding=[Windows.Forms.Padding]::new(14)
        $notice=[Windows.Forms.TextBox]::new()
        $notice.Multiline=$true; $notice.ReadOnly=$true; $notice.ScrollBars='Vertical'
        $notice.BorderStyle='None'; $notice.Dock='Fill'; $notice.TabStop=$false
        $notice.Text="$action — $($item.Package)`r`n`r`n$($item.Detail)`r`n`r`nВосстановление может потребовать сброса телефона. Добавить действие в план?"
        $buttons=[Windows.Forms.FlowLayoutPanel]::new()
        $buttons.Dock='Bottom'; $buttons.AutoSize=$true; $buttons.FlowDirection='RightToLeft'
        $no=Button 'Нет, оставить' {} 150
        $yes=Button 'Да, добавить' {} 150
        $no.DialogResult='No'; $yes.DialogResult='Yes'
        $buttons.Controls.Add($no); $buttons.Controls.Add($yes)
        $dialog.Controls.Add($notice); $dialog.Controls.Add($buttons)
        $dialog.AcceptButton=$no; $dialog.CancelButton=$no; $dialog.ActiveControl=$no
        if($env:OPPO_CLEANER_SMOKE_TEST -eq '1'){
            $dialog.Add_Shown({
                $script:warningCount++
                if($script:warningAnswer){$yes.PerformClick()}else{$no.PerformClick()}
            })
        }
        return ($dialog.ShowDialog($script:form) -eq 'Yes')
    } finally {$dialog.Dispose()}
}
function Set-PlanAction([string]$pkg,[string]$action) {
    if(-not $script:lookup.ContainsKey($pkg)){return}
    if($action -eq $script:actions[$pkg]){return}
    if(-not (Action-Allowed $pkg $action)){$action='Оставить'}
    $item=$script:lookup[$pkg]
    if($action -ne 'Оставить' -and $item.Warn -eq 'true'){
        if(-not (Confirm-Package $item $action)){$action='Оставить'}
    }
    $script:actions[$pkg]=$action
}
function Sync-ActionCell($row) {
    $pkg=[string]$row.Cells['Package'].Value
    $cell=$row.Cells['Action']
    Set-PlanAction $pkg ([string]$cell.Value)
    if($cell.Value -ne $script:actions[$pkg]){$cell.Value=$script:actions[$pkg]}
}
function Commit-Grid {
    if ($script:grid -and $script:grid.Columns.Contains('Action')) {
        [void]$script:grid.EndEdit()
        foreach($row in $script:grid.Rows){Sync-ActionCell $row}
    }
}
function Recommend([string]$group='') {
    foreach ($c in $script:catalog) {
        if ($group -and $c.Group -ne $group) { continue }
        if($c.Warn -eq 'true'){$script:actions[$c.Package]='Оставить'; continue}
        $a=$script:labels[$c.Recommendation]
        if ($a -eq 'Удалить' -and $script:system -cnotcontains $c.Package) { $a='Оставить' }
        if (Action-Allowed $c.Package $a) { $script:actions[$c.Package]=$a } else { $script:actions[$c.Package]='Оставить' }
    }
}
function Fill-Inventory {
    if (-not $script:grid -or -not $script:search) { return }
    $script:grid.SuspendLayout()
    try {
    $script:grid.Rows.Clear()
    foreach ($p in ($script:installed | Sort-Object)) {
        if ($script:search.Text -and $p.IndexOf($script:search.Text,[StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
        $type=if($script:system -ccontains $p){'Системный'}else{'Сторонний'}
        if($script:lookup.ContainsKey($p)){$type+=' / профиль'}
        $uadText=if($script:uad.ContainsKey($p)){[string]$script:uad[$p].removal+' — '+[string]$script:uad[$p].description}else{'Нет сведений UAD'}
        [void]$script:grid.Rows.Add([object[]]@($p,$type,(State-Label $p),$uadText))
    }
    } finally {$script:grid.ResumeLayout($true)}
}
function Show-RecoveryPicker($plan,[string]$origin){
    $window=[Windows.Forms.Form]::new()
    try{
        $window.Text='Восстановить службы'
        $window.Font=$script:form.Font; $window.StartPosition='CenterParent'
        $window.MinimumSize=[Drawing.Size]::new(810,460)
        $window.Size=[Drawing.Size]::new([Math]::Min(1100,$script:form.Width),[Math]::Min(690,$script:form.Height))
        $window.Padding=[Windows.Forms.Padding]::new(12)
        $caption=[Windows.Forms.Label]::new()
        $caption.Dock='Top'; $caption.Height=72; $caption.AutoEllipsis=$true
        $caption.Text="$origin  •  Служб в списке — $($plan.Entries.Count)`r`nОтметьте только те службы, которые хотите вернуть. Остальные останутся без изменений."
        if(!$plan.Entries.Count){$caption.Text="$origin`r`nНет подходящих изменений. Если журналы потеряны, откройте сохранённый файл."}
        if($plan.SkippedFiles){$caption.Text+="`r`nПропущено чужих или повреждённых журналов — $($plan.SkippedFiles)."}
        $table=New-Grid $window
        $check=[Windows.Forms.DataGridViewCheckBoxColumn]::new()
        $check.Name='Pick'; $check.HeaderText='Вернуть'; $check.Width=78
        [void]$table.Columns.Add($check)
        Column $table 'Package' 'Пакет' 245
        Column $table 'Description' 'Описание службы' 300 $true
        Column $table 'Change' 'Изменение' 135
        Column $table 'Target' 'После восстановления' 175
        $table.ColumnHeadersHeightSizeMode='AutoSize'
        foreach($entry in $plan.Entries){
            $pkg=$entry.Package
            $change=if($entry.Action -eq 'Удалить'){'Удалена'}else{'Отключена'}
            if($entry.Status -eq 'restoring'){$change='Возврат не завершён'}elseif($entry.Status -ne 'ok'){$change+=' (проверить)'}
            $target=@('Системный режим','Включена','Отключена системой','Отключена пользователем','До первого запуска')[[int]$entry.BeforeEnabled]
            $idx=$table.Rows.Add([object[]]@($false,$pkg,$script:lookup[$pkg].Description,$change,$target))
            $table.Rows[$idx].Cells['Description'].ToolTipText=$script:lookup[$pkg].Detail
        }
        $buttons=[Windows.Forms.FlowLayoutPanel]::new()
        $buttons.Dock='Bottom'; $buttons.AutoSize=$true; $buttons.WrapContents=$true
        $apply=Button 'Восстановить выбранные' {} 220
        $apply.Enabled=$false; $apply.DialogResult='OK'
        $open=Button 'Открыть файл…' {} 150
        $open.DialogResult='Retry'
        $local=Button 'Журналы на ПК' {} 165
        $local.DialogResult='Ignore'
        $cancel=Button 'Отмена' {} 92
        $cancel.DialogResult='Cancel'; $window.CancelButton=$cancel
        $all=Button 'Выбрать все' {
            $pick=($all.Text -eq 'Выбрать все')
            foreach($row in $table.Rows){$row.Cells['Pick'].Value=$pick}
            $all.Text=if($pick){'Снять выбор'}else{'Выбрать все'}
        } 122
        $all.Enabled=($table.Rows.Count -gt 0)
        foreach($b in @($apply,$all,$open,$local,$cancel)){$buttons.Controls.Add($b)}
        $table.Add_CellValueChanged({param($sender,$ev)
            if($ev.RowIndex -lt 0 -or $ev.ColumnIndex -ne 0){return}
            $any=$false
            foreach($row in $sender.Rows){if($row.Cells['Pick'].Value){$any=$true; break}}
            $apply.Enabled=$any
        })
        $window.Controls.Add($caption); $window.Controls.Add($buttons); $table.BringToFront()
        if($env:OPPO_CLEANER_SMOKE_TEST -eq '1'){
            $window.Add_Shown({
                if($apply.Enabled -or $table.Rows.Count -ne 2 -or $table.Rows[0].Cells['Description'].Value -eq ''){throw 'Invalid recovery picker'}
                if($script:testRestoreCancel){$cancel.PerformClick();return}
                $table.Rows[1].Cells['Pick'].Value=$true
                if(!$apply.Enabled){throw 'Recovery selection did not enable confirmation'}
                $apply.PerformClick()
            })
        }
        $choice=$window.ShowDialog($script:form)
        [void]$table.EndEdit()
        $selected=@(foreach($row in $table.Rows){if($row.Cells['Pick'].Value){[string]$row.Cells['Package'].Value}})
        return [pscustomobject]@{Choice=$choice.ToString(); Selected=$selected}
    } finally {$window.Dispose()}
}
function Restore-Dialog([string]$sourceFile=''){
    Commit-Grid
    if(-not $script:eligible){Msg 'Сначала найдите телефон на странице диагностики.'; return}
    $errorCount=$script:errors.Count
    Busy {
        Assert-Device; Read-Inventory
        $file=$sourceFile
        while($true){
            try{$plan=Get-RecoveryPlan $file}
            catch{
                if(!$file){throw}
                Msg ('Не удалось открыть файл. '+$_.Exception.Message)
                $file=''; continue
            }
            $origin=if($file){[IO.Path]::GetFileName($file)}else{'Журналы этого телефона на компьютере'}
            $script:form.UseWaitCursor=$false
            $answer=Show-RecoveryPicker $plan $origin
            if($answer.Choice -eq 'Ignore'){$file='';continue}
            if($answer.Choice -eq 'Retry'){
                $d=[Windows.Forms.OpenFileDialog]::new()
                try{
                    $d.InitialDirectory=$script:store
                    $d.Filter='Резервные копии и журналы OPPO Cleaner (*.json)|*.json'
                    $d.Title='Откройте сохранённую копию или журнал сеанса'
                    if($d.ShowDialog($script:form) -eq 'OK'){$file=$d.FileName}
                } finally {$d.Dispose()}
                continue
            }
            if($answer.Choice -ne 'OK' -or !$answer.Selected.Count){break}
            if(!(Confirm ("Вернуть выбранные службы в исходное состояние?`r`nКоличество — "+$answer.Selected.Count+". Данные приложений могут не восстановиться."))){break}
            $script:form.UseWaitCursor=$true
            Restore-Entries $plan $answer.Selected
            Show-Page
            Msg $script:result
            break
        }
    }
    if($script:errors.Count -gt $errorCount){Open-ErrorList}
}
function Copy-RecoveryBackup([string]$path,[string]$destination){
    $plan=Read-Journal $path
    if(!$plan.Entries.Count){throw 'В файле нет записей для восстановления.'}
    if([IO.File]::Exists($destination)){throw 'Выберите новое имя файла, чтобы сохранить существующую копию.'}
    [IO.File]::Copy($path,$destination,$false)
    if((Get-FileHash -LiteralPath $path).Hash -ne (Get-FileHash -LiteralPath $destination).Hash){throw 'Контрольная сумма копии не совпадает.'}
}
function Save-BackupAs {
    $d=[Windows.Forms.SaveFileDialog]::new()
    try{
        $d.Title='Сохраните файл на компьютере или внешнем носителе'
        $d.FileName=[IO.Path]::GetFileName($script:backupPath)
        $d.InitialDirectory=[Environment]::GetFolderPath('MyDocuments')
        $d.Filter='Файл восстановления OPPO Cleaner (*.json)|*.json'
        $d.DefaultExt='json'; $d.OverwritePrompt=$false
        if($d.ShowDialog($script:form) -eq 'OK'){
            Copy-RecoveryBackup $script:backupPath $d.FileName
            Msg ("Файл сохранён и проверен.`r`n"+$d.FileName+"`r`nОткройте его через «Восстановить службы» → «Открыть файл…».")
        }
    }catch{Msg ('Не удалось сохранить копию. '+$_.Exception.Message)}
    finally{$d.Dispose()}
}
function Show-Finish {
    $script:title.Text='Завершение и восстановление'; $script:next.Text='Закрыть'
    try{
        $plan=Get-RecoveryPlan
        $script:backupPath=Save-RecoveryBackup $plan
        if($script:backupPath){
            $backup="Создан файл восстановления. Служб в файле — $($plan.Entries.Count).`r`n$script:backupPath`r`n`r`nВ нём записано, что вы изменили и как службы работали до очистки. Нажмите «Сохранить копию…» и сохраните файл в надёжном месте. Файл содержит серийный номер телефона. Не публикуйте его."
        }else{$backup='Нет изменений служб, требующих восстановления по локальным журналам. Новый файл не создан.'}
        if($plan.SkippedFiles){$backup+="`r`nПропущено журналов другого устройства, версии системы или повреждённых файлов — $($plan.SkippedFiles)."}
    }catch{
        $script:backupPath=$null
        $backup='Не удалось создать файл восстановления. Сохраните журналы из папки «Журналы». '+$_.Exception.Message
        Log $backup
    }
    $text=@"
Если хотите вернуть отдельные службы, нажмите «Восстановить службы», отметьте нужные строки и подтвердите выбор.

$backup

Если копия потерялась, мастер может прочитать журналы на этом компьютере. Файл и журналы сохраняют состояния пакетов. Они не содержат фотографии, данные приложений или раскладку рабочего стола.

Если потеряны и копия, и журналы, полный сброс до заводских настроек обычно возвращает системные службы из текущей прошивки. После настройки телефона очистку можно провести заново. Сброс удалит личные данные и приложения. Сначала сохраните важные файлы и убедитесь, что сможете войти в аккаунт Google.

$script:result

После очистки проверьте звонки, мобильную сеть, Wi-Fi, GPS, камеру и уведомления. После отключения кабеля выключите USB-отладку.
"@
    $null=Add-Readout ($text -replace '\r?\n',"`r`n")
    $bar=Add-TopBar
    $bar.Controls.Add((Button 'Восстановить службы' {Restore-Dialog} 200))
    $save=Button 'Сохранить копию…' {Save-BackupAs} 170
    $save.Enabled=[bool]$script:backupPath; $bar.Controls.Add($save)
    $bar.Controls.Add((Button 'Журналы' {Open-Logs} 120))
    $bar.Controls.Add((Button 'Перезагрузить' {if(Confirm 'Перезагрузить подключённый телефон?'){Busy {Assert-Device; $r=Phone @('reboot'); if($r.Code -ne 0){throw ($r.Out+' '+$r.Err)}; Status 'Команда перезагрузки отправлена. Загрузка телефона ещё не проверена.'}}} 155))
}
function Open-Logs { Start-Process explorer.exe -ArgumentList ('"'+$script:store+'"') }
function Public-Failure($failure) {
    # Never copy raw ADB output, paths, device properties or exception text.
    $pkg=if($failure.Package -and $script:lookup.ContainsKey($failure.Package)){$failure.Package}else{''}
    $action=if($failure.Action -in @('Удалить','Отключить','Восстановление')){$failure.Action}else{'Диагностика'}
    $raw=$failure.Error+' '+$failure.Stdout+' '+$failure.Stderr
    $reason=switch -Regex ($raw){
        'unauthorized' {'unauthorized';break}
        'offline|no devices|device .*not found' {'offline';break}
        'SecurityException|permission denial|not allowed' {'действие запрещено системой';break}
        'DELETE_FAILED_INTERNAL_ERROR' {'DELETE_FAILED_INTERNAL_ERROR';break}
        'DELETE_FAILED_USER_RESTRICTED' {'DELETE_FAILED_USER_RESTRICTED';break}
        'timeout|не ответил' {'тайм-аут';break}
        'журнал' {'ошибка журнала';break}
        'не подтвержд|не подтвердил' {'результат не подтверждён';break}
        default {'требуется диагностика'}
    }
    $safe=[ordered]@{Stage=[int]$failure.Stage; Package=$pkg; Action=$action; Attempt=[int]$failure.Attempt; Reason=$reason}
    if($null -ne $failure.ExitCode){$safe.ExitCode=[int]$failure.ExitCode}
    foreach($key in @('Before','After')){
        $state=$failure.$key
        if($state){$safe[$key]=@{Installed=[bool]$state.Installed; Enabled=[int]$state.Enabled}}
    }
    return [pscustomobject]$safe
}
function Send-HelpPrompt([string]$prompt) {
    if($script:serial -and $script:serial.Length -ge 5){$prompt=$prompt.Replace($script:serial,'[скрыто]')}
    [System.Windows.Forms.Clipboard]::SetDataObject($prompt,$true,10,100)
    $url='https://chatgpt.com/'
    if($env:OPPO_CLEANER_SMOKE_TEST -eq '1'){
        if([Windows.Forms.Clipboard]::GetText() -cne $prompt){throw 'Clipboard mismatch'}
        $script:testUrl=$url
        return
    }
    Start-Process $url
    Status 'Промпт скопирован. Вставьте его в новый чат через Ctrl+V и проверьте перед отправкой.'
}
function Open-ErrorHelp($failure) {
    if(-not $failure){Msg 'Ошибок в текущем сеансе пока нет.';return}
    $json=Public-Failure $failure | ConvertTo-Json -Depth 4 -Compress
    Send-HelpPrompt ("Помоги диагностировать ошибку OPPO Cleaner на Windows через ADB. Целевой профиль OPPO CPH2159, Android 13, ColorOS 13. Объясни возможную причину и предложи одну проверку без изменений. Не обходи защиту системы. Обезличенные сведения`r`n"+$json)
}
function Show-ErrorHelp([string]$message) {
    $f=$script:lastFailure
    $summary="Операция остановлена. Ошибка записана в локальный журнал.`r`n`r`n$message`r`n`r`nСкопировать обезличенную сводку и открыть новый чат ChatGPT? Вставьте запрос через Ctrl+V после проверки."
    if([System.Windows.Forms.MessageBox]::Show($script:form,$summary,'Ошибка ADB / Помощь ChatGPT','YesNo','Warning') -eq 'Yes'){
        try{Open-ErrorHelp $f}catch{Msg ('Не удалось открыть браузер или скопировать промпт: '+$_.Exception.Message)}
    }
}
function Open-AllErrorHelp {
    if($script:errors.Count -eq 0){Msg 'Ошибок нет.';return}
    $items=@($script:errors | ForEach-Object {Public-Failure $_})
    $json=ConvertTo-Json -InputObject $items -Depth 4 -Compress
    Send-HelpPrompt ("Разбери все ошибки OPPO Cleaner на Windows через ADB. Профиль OPPO CPH2159, Android 13, ColorOS 13. Сгруппируй по причинам и предложи безопасные обратимые решения. Не обходи ограничения ColorOS и защиту системы. Не повторяй неудачные команды без обоснования.`r`n"+$json)
}
function Open-ErrorList {
    if($script:errors.Count -eq 0){Msg 'Ошибок в текущем сеансе пока нет. Предыдущие журналы доступны по кнопке «Журналы».';return}
    $d=New-Object System.Windows.Forms.Form; $d.Text=('Итог / ошибки: '+$script:errors.Count); $d.Size=New-Object System.Drawing.Size(1000,650); $d.StartPosition='CenterParent'; $d.Font=$script:form.Font
    $script:errorDialog=$d
    $lst=New-Object System.Windows.Forms.ListBox; $lst.Dock='Top'; $lst.Height=150; $script:errorList=$lst
    foreach($e in $script:errors){[void]$lst.Items.Add(($e.Time+' | '+$e.Action+' | '+$e.Package+' | '+$e.Error))}
    $detail=New-Object System.Windows.Forms.TextBox; $detail.Dock='Fill'; $detail.Multiline=$true; $detail.ReadOnly=$true; $detail.ScrollBars='Both'; $detail.WordWrap=$false; $script:errorDetail=$detail
    $bar=New-Object System.Windows.Forms.FlowLayoutPanel; $bar.Dock='Bottom'; $bar.Height=56
    $help=Button 'Все ошибки в ChatGPT' {try{Open-AllErrorHelp}catch{Msg $_.Exception.Message}} 205
    $retry=Button 'Повторить неудачные' {$script:errorDialog.DialogResult='Retry'} 205
    $retry.Enabled=($script:eligible -and $script:batchErrors.Count -gt 0 -and -not $script:busy)
    $bar.Controls.Add($help); $bar.Controls.Add($retry); $bar.Controls.Add((Button 'Открыть журналы' {Open-Logs} 170)); $bar.Controls.Add((Button 'Закрыть' {$script:errorDialog.Close()} 110))
    $d.Controls.Add($detail); $d.Controls.Add($lst); $d.Controls.Add($bar)
    $lst.Add_SelectedIndexChanged({if($script:errorList.SelectedIndex -ge 0){$script:errorDetail.Text=($script:errors[$script:errorList.SelectedIndex] | ConvertTo-Json -Depth 6)}})
    $lst.SelectedIndex=$script:errors.Count-1
    $choice=$d.ShowDialog($script:form); $d.Dispose()
    if($choice -eq 'Retry'){
        Commit-Grid
        $script:step=$script:reviewStep; Show-Page
        $list=@($script:batchErrors | Where-Object {$script:actions[$_.Package] -eq $_.Action} | ForEach-Object {$_.Action+' '+$_.Package})
        if(-not $list.Count){Msg 'Не осталось совпадающих действий для повтора.'; return}
        if(Confirm ("Повторить только неудачные операции последнего плана?`r`n"+($list -join "`r`n"))){Run-Plan -RetryFailed}
    }
}
function Run-Plan([switch]$RetryFailed){
    Busy {Apply-Plan -RetryFailed:$RetryFailed; Msg $script:result; Show-Page}
    if($script:batchErrors.Count -gt 0){Open-ErrorList}
}
function Open-Help {
    Commit-Grid
    $ctx='Телефон OPPO Reno5 4G CPH2159, профиль Android 13 / ColorOS 13. Работаю на Windows через ADB. Нужны стабильные GPS, связь, камера, уведомления и системная безопасность. Не предлагай root, разблокировку загрузчика, отключение защиты или массовое удаление неизвестных пакетов.'
    if($script:info){$ctx+=' Совпадение с профилем подтверждено: '+$script:eligible+'.'}
    $ask=''
    if($script:step -eq 0){$ask='Объясни по одному шагу, как включить отладку USB, подключить кабель и разрешить ADB. Не предлагай скачивать другие программы.'}
    elseif($script:step -eq 1){$ask='Помоги разобраться с обнаружением ADB: device, unauthorized, offline, проверкой модели и версии. Дай одну диагностическую команду за раз, без изменения системы.'}
    elseif($script:step -ge 2 -and $script:step -lt $script:inventoryStep){$ask='Разбери блок '+$script:groups[$script:step-2]+'. Объясни назначение пакетов и зависимости, предложи обратимые действия. Не называй неизвестные пакеты телеметрией без источника.'; if($script:grid -and $script:grid.CurrentRow){$p=[string]$script:grid.CurrentRow.Cells['Package'].Value; if($script:lookup.ContainsKey($p)){$ask+=' Выбранный пакет: '+$p+'. Описание: '+$script:lookup[$p].Description+'. Подробности: '+$script:lookup[$p].Detail+' Выбранное действие: '+$script:actions[$p]+'.'}}}
    elseif($script:step -eq $script:inventoryStep){$ask='Помоги идентифицировать лишнее приложение по имени пакета. Объясни, как отличить установленный пакет от серого рекламного ярлыка. Не удаляй неизвестные системные службы.'; if($script:grid -and $script:grid.CurrentRow){$p=[string]$script:grid.CurrentRow.Cells['Package'].Value; if($script:lookup.ContainsKey($p)){$ask+=' Пакет: '+$p+'.'}else{$ask+=' Неизвестный идентификатор скрыт.'}}}
    elseif($script:step -eq $script:reviewStep){$ask='Помоги понять ошибки pm uninstall / disable-user и проверку результата через dumpsys package User 0. Учитывай, что ColorOS может запретить операции. Не обходи защиту.'}
    elseif($script:step -eq $script:desktopStep){$ask='Как убрать серые заглушки, рекомендации, Google Discover и ненужные виджеты с рабочего стола ColorOS 13? Лаунчер не удалять. Объясни безопасные настройки и ограничения сброса лаунчера.'}
    else{$ask='Составь безопасную проверку после очистки: GPS, мобильная сеть, звонки, камера, уведомления, батарея. Объясни выборочное восстановление служб из журналов или файла OPPO Cleaner. Предупреди о потере данных при полном сбросе.'}
    $prompt=$ctx+"`n`n"+$ask
    Send-HelpPrompt $prompt
}
$script:back=Button 'Назад' {if($script:step -gt 0){Commit-Grid; $script:step--; Show-Page}} 100
$script:next=Button 'Далее' {Commit-Grid; if($script:step -lt $script:finishStep){$script:step++; Show-Page}else{$script:form.Close()}} 120
$nav.Controls.Add($script:back); $nav.Controls.Add($script:next)
$nav.Controls.Add((Button 'Помощь ChatGPT' {try{Open-Help}catch{Msg $_.Exception.Message}} 170))
$nav.Controls.Add((Button 'Восстановить службы' {Restore-Dialog} 190))
$nav.Controls.Add((Button 'Журналы' {Open-Logs} 110))
$nav.Controls.Add((Button 'Ошибки / ChatGPT' {Open-ErrorList} 175))
$script:form.KeyPreview=$true
$script:form.Add_KeyDown({param($sender,$e)
    if($script:busy){return}
    if($e.KeyCode -eq 'F1'){$e.SuppressKeyPress=$true; try{Open-Help}catch{Msg $_.Exception.Message}}
    if($e.Alt -and $e.KeyCode -eq 'Left'){$e.SuppressKeyPress=$true; $script:back.PerformClick()}
    if($e.Alt -and $e.KeyCode -eq 'Right' -and $script:step -lt $script:finishStep){$e.SuppressKeyPress=$true; $script:next.PerformClick()}
})
$script:form.Add_FormClosing({param($sender,$e) if($script:busy){$e.Cancel=$true}})
function Show-Page {
    $script:gridError=$null
    $script:form.SuspendLayout(); $script:body.SuspendLayout()
    try {
        $script:grid=$null; $script:search=$null; while($script:body.Controls.Count -gt 0){$ctl=$script:body.Controls[0];$script:body.Controls.RemoveAt(0);$ctl.Dispose()}
        $script:kicker.Text=('ADB WIZARD  /  ЭТАП {0} ИЗ {1}' -f ($script:step+1),($script:finishStep+1)); $script:back.Enabled=($script:step -gt 0); $script:next.Text='Далее'; $script:next.Enabled=$true
        if($script:step -eq 0){
            $script:title.Text='Подготовка телефона'
            $t="1. Сохраните нужные файлы и убедитесь, что знаете пароли аккаунтов.`r`n2. На телефоне: Настройки → Об устройстве → Версия → 7 раз нажмите «Номер сборки».`r`n3. Настройки → Дополнительные (или системные) настройки → Для разработчиков → Отладка по USB.`r`n4. Подключите кабель с передачей данных. Разблокируйте экран. При запросе разрешите отладку только своему ПК.`r`n5. Оставьте OEM-разблокировку выключенной. Root и перепрошивка не нужны.`r`n`r`nВ мастере не требуется заводской сброс и ничего не скачивается. Не отключаем системную безопасность, связь и GPS. Изменения выполняются только после отдельного подтверждения."
            $null=Add-Readout $t; $bar=Add-TopBar; $bar.Controls.Add((Button 'Лицензии' {Start-Process explorer.exe -ArgumentList ('"'+(Join-Path $script:base 'third-party')+'"')} 150)); $a=if($script:adb){'встроен, отдельная установка не нужна'}else{'повреждён комплект, перезапустите мастер'}; $null=Add-Text ('ADB: '+$a) 50
        } elseif($script:step -eq 1){
            $script:title.Text='Обнаружение и диагностика'
            $s=if($script:info){"Модель: $($script:info.Model)`r`nAndroid: $($script:info.Android)`r`nColorOS: $($script:info.ROM)`r`nПользователь: $($script:info.User)`r`nУстановлено: $($script:installed.Count)`r`nОтключено: $($script:disabled.Count)`r`nСистемных: $($script:system.Count)`r`nСторонних: $($script:third.Count)`r`nЛаунчер: $script:launcherPackage`r`nПрофиль разрешён: $script:eligible"}else{'Подключите телефон и нажмите «Найти телефон». До диагностики изменения недоступны.'}
            $null=Add-Readout $s; $bar=Add-TopBar; $bar.Controls.Add((Button 'Найти телефон' {Busy {try {Scan} finally {Show-Page}; Status 'Диагностика завершена. Изменений нет.'}} 160)); $bar.Controls.Add((Button 'Наш профиль' {if($script:eligible){Recommend; Msg 'Рекомендации выставлены во всех блоках. Ничего ещё не изменено.'}} 150)); $null=Add-Text 'Проверяется CPH2159, Android 13, ColorOS 13, основной пользователь 0. Другие модели не изменяются. «Наш профиль» заполняет выбор рекомендациями; можно пройти каждый блок самостоятельно.' 70
            $script:next.Enabled=($null -ne $script:info -and $script:eligible)
        } elseif($script:step -ge 2 -and $script:step -lt $script:inventoryStep){
            $group=$script:groups[$script:step-2]; $script:title.Text=$group.Substring(3)
            $g=New-Grid; $script:grid=$g; Column $g 'Package' 'Пакет' 265; Column $g 'Description' 'Описание' 175; Column $g 'Detail' 'Подробное описание / последствия' 350 $true; Column $g 'State' 'Состояние' 102
            $c=New-Object System.Windows.Forms.DataGridViewComboBoxColumn; $c.Name='Action'; $c.HeaderText='Действие'; $c.Width=130; [void]$c.Items.AddRange([object[]]@('Оставить','Отключить','Удалить')); [void]$g.Columns.Add($c)
            Column $g 'Rec' 'Рекомендация' 145
            foreach($item in @($script:catalog | Where-Object {$_.Group -eq $group})){
                $p=$item.Package; $locked=($script:installed -cnotcontains $p -or $p -eq $script:launcherPackage)
                $rec=$script:labels[$item.Recommendation]; if($item.Warn -eq 'true'){$rec+=' (риск)'}; if($script:uad.ContainsKey($p)){$rec+=' / UAD: '+[string]$script:uad[$p].removal}
                if($item.Recommendation -eq 'uninstall' -and $script:system -cnotcontains $p -and $script:installed -ccontains $p){$rec='Оставить (не системный)'}
                if($locked){$script:actions[$p]='Оставить'}
                $idx=$g.Rows.Add([object[]]@($p,$item.Description,$item.Detail,(State-Label $p),$script:actions[$p],$rec)); $row=$g.Rows[$idx]
                if($locked){$row.Cells['Action'].ReadOnly=$true;$row.DefaultCellStyle.ForeColor=[System.Drawing.Color]::DimGray}
                elseif($script:system -cnotcontains $p){$cell=$row.Cells['Action']; if($cell.Value -eq 'Удалить'){$cell.Value='Оставить'}; $cell.Items.Clear(); [void]$cell.Items.AddRange([object[]]@('Оставить','Отключить'))}
            }
            # Attach after population so rebuilding a page never prompts again.
            $g.Add_CellValueChanged({param($sender,$eventArgs)
                if($eventArgs.RowIndex -lt 0 -or $eventArgs.ColumnIndex -ne $sender.Columns['Action'].Index){return}
                Sync-ActionCell $sender.Rows[$eventArgs.RowIndex]
            })
            $bar=Add-TopBar; $bar.Controls.Add((Button 'По рекомендациям' {Commit-Grid; Recommend ($script:groups[$script:step-2]); Show-Page} 185)); $bar.Controls.Add((Button 'Оставить весь блок' {Commit-Grid; $gr=$script:groups[$script:step-2]; foreach($x in $script:catalog){if($x.Group -eq $gr){$script:actions[$x.Package]='Оставить'}}; Show-Page} 190)); $null=Add-Text 'Выбери действие в выпадающем списке. Для пакетов с пометкой «риск» появится предупреждение. «Далее» сохраняет выбор, но не меняет телефон. Назначение закрытых служб может зависеть от прошивки.' 64
        } elseif($script:step -eq $script:inventoryStep){
            $script:title.Text='Оставшиеся приложения'
            $g=New-Grid; $script:grid=$g; Column $g 'Package' 'Идентификатор пакета' 320; Column $g 'Type' 'Тип' 150; Column $g 'State' 'Состояние' 130; Column $g 'UAD' 'База UAD-NG (справочно)' 450 $true
            $search=New-Object System.Windows.Forms.TextBox; $search.Width=290; $search.Margin=New-Object System.Windows.Forms.Padding(5,10,5,0)
            $script:search=$search; Fill-Inventory
            $search.Add_TextChanged({Fill-Inventory}); $bar=Add-TopBar; $bar.Controls.Add($search); $bar.Controls.Add((Button 'Инфо на телефоне' {if($script:grid.CurrentRow){$p=[string]$script:grid.CurrentRow.Cells['Package'].Value; if($p -match '^[A-Za-z0-9_.]+$'){Busy {Assert-Device; $null=Read-Phone @('shell','am','start','-a','android.settings.APPLICATION_DETAILS_SETTINGS','-d',('package:'+$p))}}}} 190)); $bar.Controls.Add((Button 'Экспорт / журналы' {Open-Logs} 180)); $null=Add-Text 'Поиск по идентификатору. Неизвестные пакеты мастер не удаляет автоматически. Для сторонних игр и приложений открой сведения на телефоне и используй штатное удаление. Серый ярлык может вообще не иметь установленного пакета.' 74
        } elseif($script:step -eq $script:reviewStep){
            $script:title.Text='Проверка плана и применение'; $g=New-Grid; Column $g 'Package' 'Пакет' 330 $true; Column $g 'Action' 'Действие' 150; Column $g 'State' 'Состояние' 160
            $rem=0;$dis=0
            foreach($c in $script:catalog){$a=$script:actions[$c.Package];if(Action-Allowed $c.Package $a){[void]$g.Rows.Add([object[]]@($c.Package,$a,(State-Label $c.Package)));if($a -eq 'Удалить'){$rem++}else{$dis++}}}
            $bar=Add-TopBar; $bar.Controls.Add((Button 'Применить план' {if(Confirm 'Выполнить выбранные операции для user 0? Удаление системных пакетов может нарушить работу ColorOS; сохранение данных не гарантировано. Журнал будет записан до каждой операции.'){Run-Plan}} 180)); $bar.Controls.Add((Button 'Выгрузить план' {$out=@($script:catalog | ForEach-Object {[pscustomobject]@{Package=$_.Package; Action=$script:actions[$_.Package]; Recommendation=$script:labels[$_.Recommendation]}}); $out | Export-Csv -LiteralPath (Join-Path $script:store 'plan.csv') -NoTypeInformation -Encoding UTF8; Open-Logs} 165)); $null=Add-Text ("Удалить: $rem  |  Отключить: $dis. Остальные не изменяются. `r`nУдаление только для user 0, с -k (попытка сохранить данные). Необратимые последствия и потеря функций возможны. Нажатие «Далее» без применения пропускает очистку.`r`n"+$script:result) 100
        } elseif($script:step -eq $script:desktopStep){
            $script:title.Text='Очистка рабочего стола'
            $t="1. В блоке 02 можно отключить магазин OPPO. Для Discover сначала отключите ленту в настройках Google. Действие в блоке 13 затронет также поиск и Ассистента.`r`n2. Зажмите пустое место на рабочем столе → настройки главного экрана. Отключите рекомендации, добавление новых значков и поиск свайпом, если эти переключатели доступны.`r`n3. Если серые значки остались, попробуйте убрать ярлыки через меню рабочего стола. Удаление папки может лишь разложить значки по страницам.`r`n4. В настройках приложений откройте системный лаунчер → память → очистить кеш. Не путайте с очисткой данных.`r`n5. Крайний вариант — сброс данных лаунчера. Он удалит раскладку, папки, виджеты и настройки главного экрана. Установленные приложения не удалятся. Серые значки могут вернуться из шаблона ColorOS. Результат на конкретной прошивке не гарантирован.`r`n`r`nОпределённый HOME: $script:launcherPackage. Не отключайте и не удаляйте лаунчер."
            $null=Add-Readout $t; $bar=Add-TopBar
            $bar.Controls.Add((Button 'Настройки HOME' {Busy {Assert-Device; $null=Read-Phone @('shell','am','start','-a','android.settings.HOME_SETTINGS')}} 165))
            $bar.Controls.Add((Button 'Сведения лаунчера' {Busy {Assert-Device; $p=Get-Home; if($p -notmatch '^[A-Za-z0-9_.]+$'){throw 'Лаунчер не определён.'}; $null=Read-Phone @('shell','am','start','-a','android.settings.APPLICATION_DETAILS_SETTINGS','-d',('package:'+$p))}} 185))
            $bar.Controls.Add((Button 'Сбросить раскладку' {if(Confirm 'Сбросить ВСЕ данные системного лаунчера? Раскладка, папки и виджеты будут потеряны. Этот шаг не входит в журнал отката.'){Busy {Assert-Device; $p=Get-Home; if($p -cne $script:launcherPackage -or $p -cnotin @('com.android.launcher','com.oplus.launcher','com.coloros.launcher') -or $script:system -cnotcontains $p){throw 'Не подтверждён штатный лаунчер OPPO. Сброс не выполнен.'}; Log ('CONFIRMED LAUNCHER RESET '+$p); $r=Read-Phone @('shell','pm','clear','--user','0',$p); Log ('LAUNCHER CLEAR '+$p+' '+$r); if($r -notmatch '(?m)^Success\s*$' -or (Get-Home) -cne $p -or -not (User-State $p).Installed){throw ('Сброс не подтверждён: '+$r)}; Msg 'Данные лаунчера сброшены. Исчезновение рекламных значков не гарантируется.'}}} 190))
        } else {
            Show-Finish
        }
        if(-not $script:busy -and -not $script:gridError){Status 'Готово. Изменения только после подтверждения.'}
    } finally {$script:body.ResumeLayout($true);$script:form.ResumeLayout($true)}
}
Log 'START OPPO Cleaner v1.4'; Show-Page
if($env:OPPO_CLEANER_SMOKE_TEST -eq '1'){
    # Render every page with synthetic inventory only; never run device commands.
    try {
        if($env:GITHUB_ACTIONS -ne 'true'){$previousClip=[Windows.Forms.Clipboard]::GetDataObject()}
        if(-not $script:adb -or $script:uad.Count -lt 100){throw 'Missing embedded resources'}
        $script:info=[pscustomobject]@{Model='CPH2159';Android='13';ROM='V13.0.0';User='0'}
        $script:eligible=$true
        $script:installed=@($script:catalog | ForEach-Object {$_.Package})
        $script:system=@($script:installed); $script:third=@(); $script:disabled=@()
        $script:launcherPackage='com.android.launcher'
        Recommend
        if(@($script:actions.Values | Where-Object {$_ -eq 'Отключить'}).Count -ne 9){throw 'Unexpected automatic profile'}
        if($env:GITHUB_ACTIONS -eq 'true'){$script:form.Show()}
        else{$script:form.Opacity=0; $script:form.ShowInTaskbar=$false; $script:form.Show()}
        $seen=0; $warned=0; $script:warningCount=0
        foreach($size in @([Drawing.Size]::new(1380,820),[Drawing.Size]::new(900,620))){
            $script:form.Size=$size
            for($i=0;$i -le $script:finishStep;$i++){
                $script:step=$i
                Show-Page
                $script:form.PerformLayout()
                [Windows.Forms.Application]::DoEvents()
                if($script:gridError){throw $script:gridError}
                if(-not $script:title.Text -or -not $script:next.Visible -or $script:nav.Controls[2].Text -ne 'Помощь ChatGPT'){throw "Missing navigation $i"}
                $fill=@($script:body.Controls | Where-Object {$_.Dock -eq 'Fill'})
                if($fill.Count -ne 1 -or $fill[0].Height -lt 70){throw "No usable content on page $i"}
                foreach($control in $script:body.Controls){
                    if($control.Dock -eq 'Top' -and $fill[0].Top -lt $control.Bottom){throw "Overlapping controls on page $i"}
                }
                if($script:step -ge 2 -and $script:step -lt $script:inventoryStep){
                    if(-not $script:grid -or $script:grid.Rows.Count -eq 0 -or -not $script:grid.Columns.Contains('Detail')){throw ('Invalid package page '+$i)}
                    foreach($col in @('Package','Description','Detail','State','Action','Rec')){
                        if(-not $script:grid.Columns.Contains($col)){throw "Missing column $col"}
                    }
                    foreach($row in $script:grid.Rows){
                        $pkg=$row.Cells['Package'].Value
                        if($script:lookup[$pkg].Warn -eq 'true'){
                            $cell=$row.Cells['Action']
                            if($cell.ReadOnly -or $cell.Value -ne 'Оставить' -or -not $cell.Items.Contains('Удалить') -or -not $cell.Items.Contains('Отключить')){throw "Manual choice unavailable for $pkg"}
                            $warned++
                        }
                        $seen++
                    }
                    Commit-Grid
                }
                Open-Help
                if($script:testUrl -cne 'https://chatgpt.com/' -or [Windows.Forms.Clipboard]::GetText().Length -lt 100){throw "Help failed on page $i"}
            }
        }
        if($seen -ne 234){throw 'Incomplete package coverage'}
        if($warned -ne 102 -or $script:warningCount){throw 'Expected 51 manual-only warnings at each size and no automatic prompts'}
        $script:step=2+[array]::IndexOf($script:groups,$script:lookup['com.oplus.locationproxy'].Group)
        Show-Page
        $testRow=$script:grid.Rows | Where-Object {$_.Cells['Package'].Value -ceq 'com.oplus.locationproxy'}
        $testCell=$testRow.Cells['Action']
        $script:warningAnswer=$false; $testCell.Value='Отключить'
        if($script:warningCount -ne 1 -or $testCell.Value -ne 'Оставить' -or $script:actions['com.oplus.locationproxy'] -ne 'Оставить'){throw 'Warning cancellation failed'}
        $script:warningAnswer=$true; $testCell.Value='Отключить'
        if($script:warningCount -ne 2 -or $script:actions['com.oplus.locationproxy'] -ne 'Отключить'){throw 'Warning confirmation failed'}
        $testCell.Value='Удалить'
        $script:next.PerformClick(); $script:back.PerformClick()
        if($script:warningCount -ne 3 -or $script:actions['com.oplus.locationproxy'] -ne 'Удалить'){throw 'Changed action or page navigation failed'}
        Recommend
        if($script:actions['com.oplus.locationproxy'] -ne 'Оставить'){throw 'High-risk action entered recommended plan'}
        Write-Output 'PASS: 51 editable warning rows, actual No/Yes dialog clicks, disable, uninstall, navigation and profile reset'
        $script:step=2; Show-Page
        $script:grid.Rows[0].Cells['Action'].Value='Оставить'
        $script:next.PerformClick(); $script:back.PerformClick()
        if($script:step -ne 2 -or $script:grid.Rows[0].Cells['Action'].Value -ne 'Оставить' -or $script:actions['com.facebook.appmanager'] -ne 'Оставить'){throw 'Lost selection on navigation'}
        $script:step=$script:inventoryStep; Show-Page
        $script:search.Text='com.facebook.appmanager'
        if($script:grid.Rows.Count -ne 1){throw 'Inventory filter failed'}
        Write-Output 'PASS: visible layout 1380x820 + 900x620, 117 packages, six columns, warnings, navigation, search and contextual help'
        $script:serial='SMOKE-DEVICE'
        $script:disabled=@('com.facebook.appmanager')
        $script:installed=@($script:installed | Where-Object {$_ -ne 'com.netflix.mediaclient'})
        $sample=[pscustomobject]@{Version=1; Model=$script:info.Model; ROM=$script:info.ROM; Serial=$script:serial; User=0; Entries=@(
            [pscustomobject]@{Package='com.facebook.appmanager'; Action='Отключить'; BeforeInstalled=$true; BeforeEnabled=0; Status='ok'}
            [pscustomobject]@{Package='com.netflix.mediaclient'; Action='Удалить'; BeforeInstalled=$true; BeforeEnabled=1; Status='ok'}
        )}
        Save-Journal $sample (Join-Path $script:store 'restore-test.json')
        $script:step=$script:finishStep; Show-Page
        if(!$script:backupPath -or !(Test-Path -LiteralPath $script:backupPath)){throw 'Finish did not create the backup'}
        $buttons=@($script:body.Controls | ForEach-Object {$_.Controls} | ForEach-Object {$_.Text})
        if($buttons -notcontains 'Восстановить службы' -or $buttons -notcontains 'Сохранить копию…'){throw 'Missing finish controls'}
        $demo=Get-RecoveryPlan $script:backupPath
        $script:testRestoreCancel=$true
        $pick=Show-RecoveryPicker $demo 'Журналы на ПК'
        if($pick.Choice -ne 'Cancel' -or $pick.Selected.Count){throw 'Restore cancellation failed'}
        $script:testRestoreCancel=$false
        $pick=Show-RecoveryPicker $demo 'Проверка копии'
        if($pick.Choice -ne 'OK' -or $pick.Selected.Count -ne 1 -or $pick.Selected[0] -cne 'com.netflix.mediaclient'){throw 'Incorrect picker selection'}
        Write-Output 'PASS: finish backup creation, readback, recovery grid descriptions, cancel and single checked service'
        $script:errors=@(1..117 | ForEach-Object {
            [pscustomobject]@{Package='com.facebook.appmanager';Action='Отключить';Attempt=$_;Stage=17;ExitCode=1;Stdout='SECRET DEVICE';Stderr='SecurityException C:\Users\SECRET\log';Error='SECRET@example.org';Command='adb -s SECRET';Before=@{Installed=$true;Enabled=1}}
        })
        Open-ErrorHelp $script:errors[0]
        if([Windows.Forms.Clipboard]::GetText() -match 'SECRET'){throw 'Single prompt leaked data'}
        Open-AllErrorHelp
        $copied=[Windows.Forms.Clipboard]::GetText()
        if($copied.Length -lt 10000 -or $copied -match 'SECRET' -or $copied -notmatch '"Attempt":117' -or $script:testUrl -cne 'https://chatgpt.com/'){throw 'Invalid aggregate clipboard content'}
        Write-Output ('PASS: private clipboard, '+$copied.Length+' characters, 117 errors, clean ChatGPT URL')
        Write-Output ('PASS: GUI construction, '+($script:finishStep+1)+' pages, UAD records '+$script:uad.Count)
    } finally {
        $script:form.Dispose()
        if($env:GITHUB_ACTIONS -ne 'true'){
            if($previousClip){[Windows.Forms.Clipboard]::SetDataObject($previousClip,$true,10,100)}else{[Windows.Forms.Clipboard]::Clear()}
        }
        Remove-Item -LiteralPath $script:store -Recurse -Force
    }
    return
}
[void]$script:form.ShowDialog(); Log 'END'; $script:form.Dispose()
