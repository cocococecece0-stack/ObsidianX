# ObsidianX

[![ObsidianX IPA](https://github.com/cocococecece0-stack/ObsidianX/actions/workflows/build-ipa.yml/badge.svg?branch=main)](https://github.com/cocococecece0-stack/ObsidianX/actions/workflows/build-ipa.yml)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-191821)
![iPhone ARM64](https://img.shields.io/badge/iPhone-ARM64-7651BD)

Экспериментальный лаунчер Minecraft: Java Edition для iPhone. ObsidianX объединяет локальные профили, изолированные инстансы, установку модов и диагностику JVM в интерфейсе SwiftUI.

> **Состояние проекта · 0.5.1.** Игровой клиент пока не запускается. Можно проверить управление инстансами и отдельно протестировать Java 21, графику и ввод. Для запуска Minecraft ещё нужны клиентские файлы, адаптированный LWJGL и подключение игрового потока к графике и вводу. Совместимость с iOS 27.2 на устройстве пока не подтверждена.

[Сборки](https://github.com/cocococecece0-stack/ObsidianX/actions/workflows/build-ipa.yml) · [Интеграция клиента](Native/INTEGRATION.md) · [Тесты](Tests/main.swift) · [Сообщить об ошибке](https://github.com/cocococece0-stack/ObsidianX/issues)

## Что попробовать

1. **Библиотека.** Создайте локальный профиль и инстанс. У каждого инстанса свои каталоги модов, миров и настроек. Выбор загрузчика сохраняет его тип. Установщики загрузчиков пока не подключены.
2. **Моды.** Выберите инстанс с загрузчиком и найдите мод на Modrinth. Перед установкой проверяется SHA-512, а папки `saves` и `config` сохраняются в снимок. Для Fabric можно выбрать Sodium, Lithium и FerriteCore. Остальные зависимости и совместимость с iOS нужно проверять отдельно.
3. **Главная.** Выберите профиль питания и проверьте нагрев, память и состояние JIT. Crash Doctor анализирует локальные журналы. Отключение мода предлагается только при однозначном совпадении имени JAR.
4. **Настройки → Графика и управление.** Проверьте сенсорные кнопки, геймпад и выбранный рендерер на экране калибровки. Mini-HUD показывает частоту успешного обмена буферов этой поверхности и память процесса.
5. **Проверить JVM 21.** Диагностический класс записывает результат в `game/logs/obsidian-jvm.log`. Перед повторным запуском HotSpot перезапустите приложение. Установка отладчика сама по себе не подтверждает готовность JIT.

## Сборка без локального Mac

[Workflow ObsidianX IPA](.github/workflows/build-ipa.yml) запускается при пуше в `main`, при создании тега `v*` или вручную через **Actions → ObsidianX IPA → Run workflow**. Для ручного запуска нужны права записи в репозиторий.

| Задание | Что проверяет | Артефакт |
|---|---|---|
| `interface` | Навигацию и редактор HUD на симуляторах iPhone | `ObsidianX-simulator` с результатами XCTest |
| `package` | Тесты ядра, сборку приложения и расширения, архитектуру и целостность библиотек | `ObsidianX-arm64-unsigned` с IPA, SHA-256 и entitlements |

При успешной упаковке скачайте артефакт из раздела **Artifacts** нужного запуска. Распакуйте ZIP и проверьте контрольную сумму IPA в PowerShell.

```powershell
$expected = (Get-Content ./ObsidianX-unsigned.ipa.sha256 -Raw).Split(' ')[0]
(Get-FileHash ./ObsidianX-unsigned.ipa -Algorithm SHA256).Hash -eq $expected
```

Ожидаемый результат — `True`. IPA выпускается без подписи. Для установки на iPhone нужна корректная подпись приложения, нативных библиотек и расширения Live Activity. Доступность прав определяется итоговой подписью и профилем. Подробности приведены в [инструкции для устройства](Native/INTEGRATION.md).

## Из чего состоит проект

| Язык | Где используется |
|---|---|
| Swift | [Интерфейс](App/Features/), [сервисы](App/Core/), [управление](App/Controls/), [Live Activity](LiveActivity/), тесты |
| Objective-C | [Запуск OpenJDK](Native/JVM/JavaLauncher.m), [поверхность EGL и Metal](Native/Renderer/MetalSurface.m), [мост в Swift](Native/Bridges/ObsidianX-Bridging-Header.h) |
| Java | [Диагностический класс ObsidianProbe](Native/JVM/ObsidianProbe.java) |

[Статистика GitHub в байтах](https://api.github.com/repos/cocococecece0-stack/ObsidianX/languages) отражает файлы репозитория. Исходники MobileGlues на C++ загружаются в CI. OpenJDK, ANGLE и GL4ES также поставляются отдельно, поэтому их объём не входит в эти доли.

[XcodeGen](project.yml) создаёт три таргета — приложение `ObsidianX`, расширение `ObsidianLive` и UI-тесты `ObsidianUITests`. Минимальная версия iOS — 17.0. В IPA входит только OpenJDK 21. Архивы Java 8 и 17 загружаются по запросу с проверкой SHA-256. Установка этих JVM из кэша ещё не реализована.

## Что изменилось в 0.5.1

- В графическом мосте тип `Handle` переименован в `OXEGLHandle`, чтобы устранить конфликт с `MacTypes.h` из Apple SDK.
- Задания симулятора и упаковки используют разные пулы macOS. Целевая архитектура iPhone остаётся ARM64.
- Клиент Modrinth получает номер версии из приложения.

## Зависимости и отчёты об ошибках

Проект использует наработки [PojavLauncher iOS](https://github.com/PojavLauncherTeam/PojavLauncher_iOS), [Amethyst iOS](https://github.com/AngelAuraMC/Amethyst-iOS), [MobileGlues](https://github.com/MobileGL-Dev/MobileGlues), [ANGLE](https://github.com/google/angle) и [OpenJDK](https://openjdk.org/). Каталог модов работает через [Modrinth API](https://docs.modrinth.com/). Ревизии и контрольные суммы зависимостей указаны в [workflow](.github/workflows/build-ipa.yml).

В отчёте об ошибке укажите модель iPhone, версию iOS, коммит, рендерер и шаги воспроизведения. Удалите из журналов личные данные, токены и сведения о подписи.

ObsidianX — независимый проект. Он не связан с Mojang или Microsoft и не распространяет файлы Minecraft. Локальный профиль не подтверждает владение игрой.
