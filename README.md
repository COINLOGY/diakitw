# diakitw 1.1.1 (build 111) — предварительный релиз

[Скачать v1.1.1](https://github.com/COINLOGY/diakitw/releases/tag/v1.1.1) · [Сайт / Website](https://coinlogy.github.io/diakitw/) · [Примечания](release/1.1.1.md) · [MIT](LICENSE) · [Build](BUILDING.md)

## Сборки / Downloads

- [diakitw-1.1.1-macos-unsigned-arm64.dmg](https://github.com/COINLOGY/diakitw/releases/download/v1.1.1/diakitw-1.1.1-macos-unsigned-arm64.dmg) — 2021041 байт; SHA-256 `6bb4dd97e86bbbd769b175aa11480c50ab98150a54412731bda8be2bd13aea31`
- [diakitw-1.1.1-macos-unsigned-x86_64.dmg](https://github.com/COINLOGY/diakitw/releases/download/v1.1.1/diakitw-1.1.1-macos-unsigned-x86_64.dmg) — 2159977 байт; SHA-256 `a9fe4ca77531b3aae3d8816fa206fbc385e32e97e9c914ec73c757d02bb1a851`
- [diakitw-android-1.1.1.apk](https://github.com/COINLOGY/diakitw/releases/download/v1.1.1/diakitw-android-1.1.1.apk) — 135951 байт; SHA-256 `1234032383eaf32d32710c33252ed39ec826149ff4e81507144a4fb3fc80df61`
- [diakitw-1.1.1-windows-x64.zip](https://github.com/COINLOGY/diakitw/releases/download/v1.1.1/diakitw-1.1.1-windows-x64.zip) — 158460395 байт; SHA-256 `4e747b7a97fff55d3fe6bf9c7c141faeed3e9b0af386afbdfd79ce0589cda75c`
- [diakitw-1.1.1-linux-x64.tar.gz](https://github.com/COINLOGY/diakitw/releases/download/v1.1.1/diakitw-1.1.1-linux-x64.tar.gz) — 124397789 байт; SHA-256 `d2fb4f7060669e81006824cd1688ee8f509bd6476dabc14d7d3a40558d505d07`
- [diakitw-1.1.1-linux-x64.AppImage](https://github.com/COINLOGY/diakitw/releases/download/v1.1.1/diakitw-1.1.1-linux-x64.AppImage) — 116505080 байт; SHA-256 `df64059c65aff008cbaf198993256ce576cd5c8c4fd66cda0cfbd61f80165d0f` — один файл, запуск двойным кликом после `chmod +x`

[SHA256SUMS-1.1.1.txt](https://github.com/COINLOGY/diakitw/releases/download/v1.1.1/SHA256SUMS-1.1.1.txt) — сверьте скачанные байты.

## Что нового

macOS показывает измеренную историю парка серверов за час: графики не обрываются при
перезапуске, оси подписаны, под курсором видно время замера и значение с единицами,
оповещения приходят только на переходах состояния, ведутся история диска и аптайма,
есть экспорт CSV, адрес выхода рядом со страной в меню-баре, интервал опроса 5–60 с
с переиспользованием SSH-соединения. Android и desktop сохранили прежние возможности;
проверка обновления по-прежнему отделена от установки. Полный список — в
[примечаниях к выпуску](release/1.1.1.md).

## Подпись и установка

**Android:** подписан релизным ключом, сертификат SHA-256 `d9298271dcb4e32856abdc2111b35ae43b7770b1c9fbfefa66100e899a58abc8` — тот же, что у линии 1.0.x, поэтому обновление поверх 1.0.x проходит. С 0.5.x установка поверх невозможна: сохраните данные и переустановите. Android получает обновления из v2 feed.

**macOS:** DMG ad-hoc без Developer ID и нотариализации; Gatekeeper может отклонить обычную установку. Не отключайте защиту ради запуска.

**Windows:** portable ZIP без Authenticode; SmartScreen может предупредить или заблокировать. Не отключайте защиту.

**Linux:** portable tar.gz; нужны графическая сессия и GTK/NSS/ALSA; исполняемый бит сохранён.

**iOS 1.1.1 только компилируется и тестируется: установочного файла в выпуске нет.**

Проверка версии и скачивание не равны автоматической установке: desktop/macOS устанавливаются вручную, Android передаёт проверенный APK системному установщику. Реальные циклы обновления на физических устройствах не подтверждены.

Исходный commit выпуска: `1e91b51ba2e941655da44748e5e47091fd757477`. [Все выпуски](https://github.com/COINLOGY/diakitw/releases).
