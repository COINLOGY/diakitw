# diakitw 1.1.2 (build 112) — предварительный релиз

[Скачать v1.1.2](https://github.com/COINLOGY/diakitw/releases/tag/v1.1.2) · [Сайт / Website](https://coinlogy.github.io/diakitw/) · [Примечания](release/1.1.2.md) · [MIT](LICENSE) · [Build](BUILDING.md)

## Сборки / Downloads

- [diakitw-1.1.2-macos-unsigned-arm64.dmg](https://github.com/COINLOGY/diakitw/releases/download/v1.1.2/diakitw-1.1.2-macos-unsigned-arm64.dmg) — 2069754 байт; SHA-256 `853a0f16ef311747e1d5d8a108239353e1ad37ba65978e45443c103bf639a6a2`
- [diakitw-1.1.2-macos-unsigned-x86_64.dmg](https://github.com/COINLOGY/diakitw/releases/download/v1.1.2/diakitw-1.1.2-macos-unsigned-x86_64.dmg) — 2219086 байт; SHA-256 `e728ecf9112433fb89268d7f9cec298ad0aecf3448df1b3d67a5039bbd0d2d5c`
- [diakitw-android-1.1.2.apk](https://github.com/COINLOGY/diakitw/releases/download/v1.1.2/diakitw-android-1.1.2.apk) — 135951 байт; SHA-256 `d6aed4c71ee08d390805856d6fe94838000d3d63262c968ee1d41bf51923ce61`
- [diakitw-1.1.2-windows-x64.zip](https://github.com/COINLOGY/diakitw/releases/download/v1.1.2/diakitw-1.1.2-windows-x64.zip) — 158460401 байт; SHA-256 `d86e6f27c05774c9f5436c47867ad0133b2c15e99dc464c73f8222ad1c9bad62`
- [diakitw-1.1.2-linux-x64.tar.gz](https://github.com/COINLOGY/diakitw/releases/download/v1.1.2/diakitw-1.1.2-linux-x64.tar.gz) — 124397809 байт; SHA-256 `e6863995e33b77a5611f3712437cb2b74e9d22f111603d21071c99d0f51153e2`
- [diakitw-1.1.2-linux-x64.AppImage](https://github.com/COINLOGY/diakitw/releases/download/v1.1.2/diakitw-1.1.2-linux-x64.AppImage) — 116505080 байт; SHA-256 `df64059c65aff008cbaf198993256ce576cd5c8c4fd66cda0cfbd61f80165d0f` — один файл, запуск двойным кликом после `chmod +x`

[SHA256SUMS-1.1.2.txt](https://github.com/COINLOGY/diakitw/releases/download/v1.1.2/SHA256SUMS-1.1.2.txt) — сверьте скачанные байты.

## Что нового

Вкладка «Серверы»: рядом с адресом появились страна и флаг — в левом списке,
в строке парка и в шапке выбранного сервера. Приватные адреса не запрашиваются,
флаг берётся только из проверенного ISO-кода того же ответа, кэш 24 часа,
а поле «Страна вручную, ISO» в форме подключения перекрывает геосервис.
Подробности — в [примечаниях к выпуску](release/1.1.2.md).

## Подпись и установка

**Android:** подписан релизным ключом, сертификат SHA-256 `d9298271dcb4e32856abdc2111b35ae43b7770b1c9fbfefa66100e899a58abc8` — тот же, что у линии 1.0.x, поэтому обновление поверх 1.0.x проходит. С 0.5.x установка поверх невозможна: сохраните данные и переустановите. Android получает обновления из v2 feed.

**macOS:** DMG ad-hoc без Developer ID и нотариализации; Gatekeeper может отклонить обычную установку. Не отключайте защиту ради запуска.

**Windows:** portable ZIP без Authenticode; SmartScreen может предупредить или заблокировать. Не отключайте защиту.

**Linux:** portable tar.gz; нужны графическая сессия и GTK/NSS/ALSA; исполняемый бит сохранён.

**iOS 1.1.2 только компилируется и тестируется: установочного файла в выпуске нет.**

Проверка версии и скачивание не равны автоматической установке: desktop/macOS устанавливаются вручную, Android передаёт проверенный APK системному установщику. Реальные циклы обновления на физических устройствах не подтверждены.

Исходный commit выпуска: `7ecfca9dcfef9d4bed2f6580fb78bdf0212211ba`. [Все выпуски](https://github.com/COINLOGY/diakitw/releases).
