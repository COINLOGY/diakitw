# Changelog

## 1.1.4 (114) — release

Раздел «Устройства в сети» больше не зависит от таблицы ARP, которую macOS не
отдаёт приложению: поиск идёт через Bonjour (mDNS) — 21 тип служб (AirPlay,
Chromecast, принтеры IPP/IPPS/USB/PDL, SMB/AFP, SSH/SFTP, HomeKit,
companion-link, рабочие станции, веб-интерфейсы, камеры). Видны имена и тип
аппарата, хвост `%en0` убран, для link-local адресов запрашивается IPv4 по имени
службы, сам Mac в списке не показывается. Можно выбрать сеть («Все сети» или
конкретный интерфейс) и порты для короткой пробы через запятую — оба значения
сохраняются; проба понимает IPv4 и IPv6. В строке статуса печатается диагностика:
опрошено адресов, записей ARP и Bonjour, всего в ARP, время. Если доступ к
локальной сети закрыт, раздел говорит об этом прямо и открывает нужный пункт
настроек; кнопка «Проверить доступ» делает одно подключение к шлюзу.
Масштаб окна запоминается: ручной процент переживает изменение размера окна,
переключение разделов и перезапуск, «По размеру» снова включает автоподбор.
В панели обновлений показаны ожидаемый размер и SHA-256 файла и команда
`shasum -a 256` для ручной сверки. Примечания и ограничения:
[release/1.1.4.md](release/1.1.4.md).

## 1.1.3 (113) — preview

График нагрузки на вкладке «Серверы» показывает занятую память второй линией на
той же шкале 0–100 %: янтарная линия памяти рядом с зелёной линией CPU, оба
значения в заголовке графика и в карточке парка (`CPU 3,2 % · Память 57,5 %`),
в подсказке под курсором — время замера, CPU и память точки. Процент считается
от объёма того же замера, поэтому вторая ось не нужна; история памяти пишется на
диск вместе с историей CPU, файлы прежних версий читаются без нового поля.
Пропуск замера теперь соединяется пунктиром, а не провалом к половине пика:
раньше разрыв выглядел как падение величины. Примечания и ограничения:
[release/1.1.3.md](release/1.1.3.md).

## 1.1.2 (112) — preview

Первая версия новой линии; всё из ветки 1.0.x включено сюда, прежние выпуски сняты
с публикации. macOS: измеренная история парка серверов за час с окном по времени
(121 точка на 30-секундном опросе, до 720 на 5-секундном), сохранение истории на диск
между запусками, подписи осей, подсказка под курсором с временем и единицами,
оповещения по переходам состояния (офлайн, CPU, диск с гистерезисом, восстановление),
история диска и аптайма, экспорт CSV, адрес выхода рядом со страной, интервал опроса
5–60 с с переиспользованием SSH-соединения, подсветка включённых режимов. Android:
карта и геолокация, корректные окна и User-Agent, сброс суточного лимита при смене
сети; подпись тем же ключом, что у 1.0.x. Desktop: тест интернета, диагностика, обзор
парка. iOS: только компиляция и XCTest. Ленты v1 и v2 предлагают 1.1.2 на канале
preview. Примечания и ограничения: [release/1.1.2.md](release/1.1.2.md).

## 1.0.6 (106) — preview

Geo API moved from the retired `aia.emcx.pro` host to `https://emcx.pro/diakitw-api/geo`
in every client. Android: informational dialogs are dismissed in `onPause`, the HTTP
User-Agent carries the real app version, and the 24h quota pause is cleared on network
change. Windows PE fixed version is `1.0.6.106`. macOS: endpoint-bound response decoder,
8 GiB update-asset bound, 22s speed-test resource timeout. iOS: battery monitoring is
disabled in background. Android CI verifies the pinned `json-20240303.jar` SHA-256.
Update feeds v1 (desktop/macOS) and v2 (Android) offer 1.0.6 on the preview channel.
Details and limitations: [release/1.0.6.md](release/1.0.6.md).

## 0.5.4 (54) — preview

Foreground/manual update discovery; preview default and explicit stable channel.
Browser-only downloads; no auto-install or downloaded-file verification.
Five installer platforms plus unsigned iOS development outputs/source.
Integrated source and limitations: [release/0.5.4.md](release/0.5.4.md).
Earlier clients need one manual bootstrap installation. Previous versions remain.

## 0.5.3 — previous candidate

Previous platform work and distributions are retained in Git history and releases;
see individual historical release notes, not 0.5.4 acceptance claims.

## 0.5.2 — preview

Public source release for macOS, Android, Windows/Linux and the isolated 2ip
proxy, with MIT for own code. Public source fixtures use documentation addresses;
workstation-specific build scratch paths have been made generic. Runtime code
is carried from the 0.5.2 candidate sources, not rebuilt during publication.
The supplied candidates include proxy geolocation/fallback integration and UI work.

Limitations: macOS ad-hoc/no notarization; Intel runtime unverified. Mac mutation
raster check timed out; final mounted-app self-check not confirmed. Windows/Linux
target runtime unverified; Windows no Authenticode. Android debug-signed using the
existing certificate; 0.5.2 GUI acceptance unverified. Earlier-version tests are
not proof of 0.5.2 device/runtime behavior. No iOS source or IPA in this release.

## 0.4.5

Previous distribution release remains available in GitHub releases/history.
