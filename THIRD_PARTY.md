# Сторонние компоненты ObsidianX 1.0

Исходная база Play — [AngelAuraMC/Amethyst-iOS](https://github.com/AngelAuraMC/Amethyst-iOS/tree/f98c4133c72d39e06ceac42b57cc4477c52105fc), ревизия `f98c4133c72d39e06ceac42b57cc4477c52105fc`, [GNU GPL v3](LICENSE). Авторы Amethyst, PojavLauncher, Boardwalk и библиотек сохраняют свои права. Изменения ObsidianX распространяются под GNU GPL v3. Они описаны в [Play](Play/README.md), а даты и авторство правок сохранены в истории Git. Использование названия Minecraft не означает одобрения со стороны Mojang или Microsoft.

## Воспроизведение

В [play.yml](.github/workflows/play.yml) закреплён исходный репозиторий с рекурсивными подмодулями. Для получения исходников движка выполните команды в корне этого репозитория в чистом каталоге сборки.

```sh
git clone https://github.com/AngelAuraMC/Amethyst-iOS.git engine
cd engine
git checkout --detach f98c4133c72d39e06ceac42b57cc4477c52105fc
git submodule update --init --recursive
python3 -B ../Play/prepare.py
```

Файл [prepare.py](Play/prepare.py) проверяет исходную ревизию и [контрольные суммы](Native/stack.lock.json), затем применяет [базовые изменения](Play/customize.py) и [правки 1.0](Play/release.py). Для сборки используйте остальные шаги workflow. Модификации включают локальные профили, интерфейс, каталог, разрешение версий Java, ожидание GLFW, очередь ввода и HUD. При распространении сохраняйте лицензии и предоставляйте соответствующий исходный код в объёме, требуемом каждой лицензией.

## Компоненты

- [Полный перечень и лицензии исходной платформы](https://github.com/AngelAuraMC/Amethyst-iOS/blob/f98c4133c72d39e06ceac42b57cc4477c52105fc/README.md#third-party-components-and-their-licenses) включает LWJGL, Caciocavallo, GL4ES, ANGLE, OpenAL и другие библиотеки.
- [MobileGlues](https://github.com/MobileGL-Dev/MobileGlues/tree/f0fb4d32794a130f4021342605a751ef2d0f84d8) собирается из закреплённого подмодуля. Остальные подмодули — [AFNetworking](https://github.com/AFNetworking/AFNetworking/tree/d9f589cc2c1fe9d55eb5eea00558010afea7a41e), [DBNumberedSlider](https://github.com/khanhduytran0/DBNumberedSlider/tree/4eddc68b5f92247f8afc0f6114d1b92b338749f4) и [fishhook](https://github.com/khanhduytran0/fishhook/tree/ab23646149fd8594545668754a1b7ded56a1b9af).
- [OpenJDK](https://openjdk.org/legal/gplv2+ce.html) — сборки iOS ARM64 с assets.angelauramc.dev. Версии архивов, URL и SHA-256 приведены в [runtimes.py](Play/runtimes.py).
- [JNA 5.13.0](https://github.com/java-native-access/jna/tree/5.13.0) и [ASM 5.0.4](https://asm.ow2.io/license.html) — в [compat.py](Play/compat.py). Артефакты проверяются перед упаковкой.
- [Fabric Meta](https://meta.fabricmc.net/) и [Modrinth](https://docs.modrinth.com/) — сетевые сервисы. Моды, загрузчик Fabric и файлы Minecraft загружаются отдельно и не входят в IPA.
- [SideInstaller](https://sideinstaller.net/) и [StikDebug](https://github.com/StikDebug/StikDebug) устанавливаются отдельно.
