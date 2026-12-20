# ObsidianX Android runtime

The APK uses the native runtime and Java adapters from [PojavLauncher gladiolus](https://github.com/PojavLauncherTeam/PojavLauncher/releases/tag/gladiolus), copyright PojavLauncher contributors, LGPL-3.0. [Corresponding source and build scripts](https://github.com/PojavLauncherTeam/PojavLauncher/tree/6b0ff501cc5fc8fe79d29ecd2244192a2f66e6c7). See Pojav-LICENSE, bundled component notices and each JDK's legal directory. [Android OpenJDK build sources](https://github.com/PojavLauncherTeam/android-openjdk-build-multiarch).

Gradle runs prepare_runtime.py (Python 3, curl) to verify the release SHA-256, stage the original native libraries and repackage JRE 17/21 for arm64-v8a and x86_64. To relink a modified runtime, rebuild the upstream APK, replace URL and SHA in that script, then run ./gradlew clean assembleDebug. No Minecraft client is bundled. Use a licensed copy. The local profile does not authenticate to online-mode servers.

GL4ES and LTW require GLES. Zink needs Vulkan. ANGLE requires libEGL_angle.so and libGLESv2_angle.so for the active ABI under app/src/main/jniLibs/<abi>/ or the private renderers directory. Renderer selection never silently substitutes another backend.
