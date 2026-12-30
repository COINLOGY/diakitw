# diakitw 1.1.8 (build 118) — релиз

[Скачать v1.1.8](https://github.com/COINLOGY/diakitw/releases/tag/v1.1.8) · [Сайт / Website](https://coinlogy.github.io/diakitw/) · [Примечания](release/1.1.8.md) · [MIT](LICENSE) · [Build](BUILDING.md)

## Сборки / Downloads

- [diakitw-1.1.8-macos-arm64.dmg](https://github.com/COINLOGY/diakitw/releases/download/v1.1.8/diakitw-1.1.8-macos-arm64.dmg) — 2492984 байт; SHA-256 `309f471be598141ab0c225273e610653f698dd0b5d0fed560c4572f162608740`
- [diakitw-1.1.8-macos-x86_64.dmg](https://github.com/COINLOGY/diakitw/releases/download/v1.1.8/diakitw-1.1.8-macos-x86_64.dmg) — 2683630 байт; SHA-256 `5eef708da3e312d7258b1518b5dd6a77ac7e0830f1c9698968f13e4f0441cc72`
- [diakitw-android-1.1.8.apk](https://github.com/COINLOGY/diakitw/releases/download/v1.1.8/diakitw-android-1.1.8.apk) — 135951 байт; SHA-256 `e7402202eab00a5c856edc83cb8254573316841afe917e9db680833398e4bb13`
- [diakitw-1.1.8-windows-x64.zip](https://github.com/COINLOGY/diakitw/releases/download/v1.1.8/diakitw-1.1.8-windows-x64.zip) — 158460385 байт; SHA-256 `4bfda1807facb35cce53f4b5f6bd9da2bd649d31d3530c431851067f01ca7a56`
- [diakitw-1.1.8-linux-x64.tar.gz](https://github.com/COINLOGY/diakitw/releases/download/v1.1.8/diakitw-1.1.8-linux-x64.tar.gz) — 124397847 байт; SHA-256 `0f687f3c4ff948634e1cabe76e1d5adc0b062d78904bdf75e70b6348bf7a506c`
- [diakitw-1.1.8-linux-x64.AppImage](https://github.com/COINLOGY/diakitw/releases/download/v1.1.8/diakitw-1.1.8-linux-x64.AppImage) — 116505080 байт; SHA-256 `1adbc29b088eb51e6fe54dca968088db3447e4daeb50ef3bb3b4dbf8ae078e2c`

[SHA256SUMS-1.1.8.txt](https://github.com/COINLOGY/diakitw/releases/download/v1.1.8/SHA256SUMS-1.1.8.txt) — сверьте скачанные байты.

## Что нового

DIAKITW 1.1.8. macOS показывает загрузку GPU и историю на серверах, сохраняет показания скорости сети и убирает фоновые запросы ServerAskpass. Исправлена версия Windows EXE. macOS без Developer ID, Windows без Authenticode. iOS только для тестов.

Подробности — в [примечаниях к выпуску](release/1.1.8.md).

## Подпись и установка

**Android:** подписан релизным ключом, сертификат SHA-256 `d9298271dcb4e32856abdc2111b35ae43b7770b1c9fbfefa66100e899a58abc8` — тот же, что у линии 1.0.x, поэтому обновление поверх 1.0.x проходит. С 0.5.x установка поверх невозможна: сохраните данные и переустановите. Android получает обновления из v2 feed.

**macOS:** DMG ad-hoc без Developer ID и нотариализации; Gatekeeper может отклонить обычную установку. Не отключайте защиту ради запуска.

**Windows:** portable ZIP без Authenticode; SmartScreen может предупредить или заблокировать. Не отключайте защиту.

**Linux:** portable tar.gz; нужны графическая сессия и GTK/NSS/ALSA; исполняемый бит сохранён.

**iOS 1.1.8 только компилируется и тестируется: установочного файла в выпуске нет.**

Проверка версии и скачивание не равны автоматической установке: desktop/macOS устанавливаются вручную, Android передаёт проверенный APK системному установщику. Реальные циклы обновления на физических устройствах не подтверждены.

Исходный commit выпуска: `9a414a65e93b16d6efa7b58f391b908a407fefbe`. [Все выпуски](https://github.com/COINLOGY/diakitw/releases).
