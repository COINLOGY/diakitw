# diakitw 1.1.3 (build 113) — предварительный релиз

[Скачать v1.1.3](https://github.com/COINLOGY/diakitw/releases/tag/v1.1.3) · [Сайт / Website](https://coinlogy.github.io/diakitw/) · [Примечания](release/1.1.3.md) · [MIT](LICENSE) · [Build](BUILDING.md)

## Сборки / Downloads

- [diakitw-1.1.3-macos-unsigned-arm64.dmg](https://github.com/COINLOGY/diakitw/releases/download/v1.1.3/diakitw-1.1.3-macos-unsigned-arm64.dmg) — 2070734 байт; SHA-256 `ea64e80d9d11065761ad6954210ac4c57e09e00b2cfece0cf0a65483f7e65e60`
- [diakitw-1.1.3-macos-unsigned-x86_64.dmg](https://github.com/COINLOGY/diakitw/releases/download/v1.1.3/diakitw-1.1.3-macos-unsigned-x86_64.dmg) — 2221420 байт; SHA-256 `81c1fa9bf979a27b43d5744bb85a1bfaaeb1aa7b903d48d83cc7507e69745b65`
- [diakitw-android-1.1.3.apk](https://github.com/COINLOGY/diakitw/releases/download/v1.1.3/diakitw-android-1.1.3.apk) — 135951 байт; SHA-256 `f8c3cea437e80f4cd731425dd7514bb021676c266f4829bb27726d95b791bbd7`
- [diakitw-1.1.3-windows-x64.zip](https://github.com/COINLOGY/diakitw/releases/download/v1.1.3/diakitw-1.1.3-windows-x64.zip) — 158460387 байт; SHA-256 `bbe81f75447b295e8bce868730bcc55b59cc0c5a5c6d79c6933968a725f12c13`
- [diakitw-1.1.3-linux-x64.tar.gz](https://github.com/COINLOGY/diakitw/releases/download/v1.1.3/diakitw-1.1.3-linux-x64.tar.gz) — 124397702 байт; SHA-256 `91da10a789d8194eaf7c7a7573bc785aa92c50689b65f90eca33d4b36126a815`
- [diakitw-1.1.3-linux-x64.AppImage](https://github.com/COINLOGY/diakitw/releases/download/v1.1.3/diakitw-1.1.3-linux-x64.AppImage) — 116505080 байт; SHA-256 `df64059c65aff008cbaf198993256ce576cd5c8c4fd66cda0cfbd61f80165d0f` — один файл, запуск двойным кликом после `chmod +x`

[SHA256SUMS-1.1.3.txt](https://github.com/COINLOGY/diakitw/releases/download/v1.1.3/SHA256SUMS-1.1.3.txt) — сверьте скачанные байты.

## Что нового

Вкладка «Серверы»: график нагрузки показывает занятую память второй линией
на той же шкале 0–100 % — зелёная линия CPU и янтарная линия памяти, оба
значения в заголовке графика и в карточке парка, а в подсказке под курсором —
время замера, CPU и память этой точки. История памяти сохраняется вместе с
историей CPU и переживает перезапуск. Пропуск замера соединяется пунктиром,
а не провалом к половине пика.
Подробности — в [примечаниях к выпуску](release/1.1.3.md).

## Подпись и установка

**Android:** подписан релизным ключом, сертификат SHA-256 `d9298271dcb4e32856abdc2111b35ae43b7770b1c9fbfefa66100e899a58abc8` — тот же, что у линии 1.0.x, поэтому обновление поверх 1.0.x проходит. С 0.5.x установка поверх невозможна: сохраните данные и переустановите. Android получает обновления из v2 feed.

**macOS:** DMG ad-hoc без Developer ID и нотариализации; Gatekeeper может отклонить обычную установку. Не отключайте защиту ради запуска.

**Windows:** portable ZIP без Authenticode; SmartScreen может предупредить или заблокировать. Не отключайте защиту.

**Linux:** portable tar.gz; нужны графическая сессия и GTK/NSS/ALSA; исполняемый бит сохранён.

**iOS 1.1.3 только компилируется и тестируется: установочного файла в выпуске нет.**

Проверка версии и скачивание не равны автоматической установке: desktop/macOS устанавливаются вручную, Android передаёт проверенный APK системному установщику. Реальные циклы обновления на физических устройствах не подтверждены.

Исходный commit выпуска: `ad570c6bed066f458217455a695bb55b7b43fdd6`. [Все выпуски](https://github.com/COINLOGY/diakitw/releases).
