# diakitw 1.1.4 (build 114) — релиз

[Скачать v1.1.4](https://github.com/COINLOGY/diakitw/releases/tag/v1.1.4) · [Сайт / Website](https://coinlogy.github.io/diakitw/) · [Примечания](release/1.1.4.md) · [MIT](LICENSE) · [Build](BUILDING.md)

## Сборки / Downloads

- [diakitw-1.1.4-macos-arm64.dmg](https://github.com/COINLOGY/diakitw/releases/download/v1.1.4/diakitw-1.1.4-macos-arm64.dmg) — 2410097 байт; SHA-256 `00cb18b46d5286df904d76aa41cefe6617c4df5e5cb42b5afddd9e8545e2c0f2`
- [diakitw-1.1.4-macos-x86_64.dmg](https://github.com/COINLOGY/diakitw/releases/download/v1.1.4/diakitw-1.1.4-macos-x86_64.dmg) — 2594170 байт; SHA-256 `19af8a145447ccc32e785708d4e7f29e0b40a236d3ca9660972b72d7c76d7e58`
- [diakitw-android-1.1.4.apk](https://github.com/COINLOGY/diakitw/releases/download/v1.1.4/diakitw-android-1.1.4.apk) — 135951 байт; SHA-256 `d6360b04be9cacc85226b74caa4deb491e27de71031d69ebb516fed08ba96eec`
- [diakitw-1.1.4-windows-x64.zip](https://github.com/COINLOGY/diakitw/releases/download/v1.1.4/diakitw-1.1.4-windows-x64.zip) — 158460394 байт; SHA-256 `e92380afebe6dd67c39fcea683f8b623716d46d17e042ab77a2c96a155101fab`
- [diakitw-1.1.4-linux-x64.tar.gz](https://github.com/COINLOGY/diakitw/releases/download/v1.1.4/diakitw-1.1.4-linux-x64.tar.gz) — 124397982 байт; SHA-256 `70be2c00e33ac242376683d9a0d83746e33352a5a4193f546bce6ccfeb896554`
- [diakitw-1.1.4-linux-x64.AppImage](https://github.com/COINLOGY/diakitw/releases/download/v1.1.4/diakitw-1.1.4-linux-x64.AppImage) — 116505080 байт; SHA-256 `df64059c65aff008cbaf198993256ce576cd5c8c4fd66cda0cfbd61f80165d0f` — один файл, запуск двойным кликом после `chmod +x`

[SHA256SUMS-1.1.4.txt](https://github.com/COINLOGY/diakitw/releases/download/v1.1.4/SHA256SUMS-1.1.4.txt) — сверьте скачанные байты.

## Что нового

Раздел «Устройства в сети» больше не зависит от таблицы ARP: поиск идёт
через Bonjour, тем же механизмом, которым macOS показывает принтеры и Apple TV.
Видны имена и тип аппарата — AirPlay, Chromecast, принтер, общий диск, SSH,
HomeKit, камера; адреса приводятся к обычному IPv4. Можно выбрать сеть
(конкретный интерфейс или все сразу) и порты для короткой пробы через запятую;
оба значения сохраняются. Под списком печатается диагностика: сколько адресов
опрошено, сколько записей нашлось в ARP и Bonjour и сколько это заняло.
Если доступ к локальной сети закрыт, раздел прямо говорит об этом и открывает
нужный пункт настроек.
Масштаб окна теперь запоминается: ручной процент переживает изменение размера
окна, переключение разделов и перезапуск, а «По размеру» снова включает
автоподбор. В панели обновлений показан ожидаемый размер и SHA-256 файла для
ручной сверки.
Подробности — в [примечаниях к выпуску](release/1.1.4.md).

## Подпись и установка

**Android:** подписан релизным ключом, сертификат SHA-256 `d9298271dcb4e32856abdc2111b35ae43b7770b1c9fbfefa66100e899a58abc8` — тот же, что у линии 1.0.x, поэтому обновление поверх 1.0.x проходит. С 0.5.x установка поверх невозможна: сохраните данные и переустановите. Android получает обновления из v2 feed.

**macOS:** DMG ad-hoc без Developer ID и нотариализации; Gatekeeper может отклонить обычную установку. Не отключайте защиту ради запуска.

**Windows:** portable ZIP без Authenticode; SmartScreen может предупредить или заблокировать. Не отключайте защиту.

**Linux:** portable tar.gz; нужны графическая сессия и GTK/NSS/ALSA; исполняемый бит сохранён.

**iOS 1.1.4 только компилируется и тестируется: установочного файла в выпуске нет.**

Проверка версии и скачивание не равны автоматической установке: desktop/macOS устанавливаются вручную, Android передаёт проверенный APK системному установщику. Реальные циклы обновления на физических устройствах не подтверждены.

Исходный commit выпуска: `9a414a65e93b16d6efa7b58f391b908a407fefbe`. [Все выпуски](https://github.com/COINLOGY/diakitw/releases).
