// SPDX-License-Identifier: GPL-3.0-only
package dev.obsidianx.mobile

import com.movtery.zalithlauncher.game.account.Account
import com.movtery.zalithlauncher.game.account.AccountType
import com.movtery.zalithlauncher.game.launch.GameLaunchFlow
import com.movtery.zalithlauncher.game.multirt.RuntimesManager
import com.movtery.zalithlauncher.game.plugin.PluginLoader
import com.movtery.zalithlauncher.game.renderer.Renderers
import com.movtery.zalithlauncher.game.version.installed.SettingState
import com.movtery.zalithlauncher.game.version.installed.VersionsManager
import com.movtery.zalithlauncher.notification.NotificationManager
import com.movtery.zalithlauncher.ui.toAndroidString
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first
import com.movtery.zalithlauncher.game.control.ControlManager
import com.movtery.zalithlauncher.ui.activities.startEditorActivity
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import org.json.JSONObject

class Session(private val host: Home) {
    private val scope = MainScope()
    private var current: GameLaunchFlow? = null

    fun close() {
        current?.cancel()
        scope.cancel()
    }

    private fun done(message: String) {
        scope.launch {
            current = null
            if (!host.isDestroyed) host.sessionStatus(message, true)
        }
    }

    init {
        ControlManager.checkDefaultAndRefresh(host.applicationContext)
    }

    private suspend fun layout() = withTimeoutOrNull(12000) {
        ControlManager.selectedLayout.first { it?.file?.isFile == true }?.file
    } ?: error("Не удалось загрузить раскладку управления")

    fun editLayout() {
        scope.launch {
            try {
                startEditorActivity(host, layout())
            } catch (e: Exception) {
                if (e !is CancellationException) done(e.message ?: "Нет раскладки")
            }
        }
    }

    fun play(id: String, nick: String, heap: Int, slot: String) {
        scope.launch {
            try {
                val user = Inventory.uuid(nick)
                val library = Inventory(host.filesDir)
                val base = library.dir(id)
                val controlFile = layout()
                val game = if (slot.isEmpty()) base else File(base, "profiles/"+java.util.UUID.fromString(slot))
                val version = withContext(Dispatchers.IO) {
                    library.client(id) { percent ->
                        scope.launch { host.sessionStatus("Клиент   /   $percent %", false) }
                    }
                    listOf("mods","config","saves","logs","resourcepacks").forEach {
                        Files.createDirectories(File(game,it).toPath())
                    }
                    val raw = File(base, "version.json").readBytes()
                    val required = JSONObject(String(raw, Charsets.UTF_8))
                        .optJSONObject("javaVersion")?.optInt("majorVersion", 8) ?: 8
                    val java = RuntimesManager.getExactJreName(required)
                        ?: RuntimesManager.getNearestJreName(required)
                        ?: error("Не найдена Java $required")
                    val home = File(host.filesDir, "runtime")
                    val dir = File(home, "versions/$id")
                    Inventory.save(File(dir, "$id.json"), raw)
                    // Keep one verified jar, even on the first install.
                    val original = File(base, "client.jar").toPath()
                    val linked = File(dir, "$id.jar").toPath()
                    if (!Files.exists(linked) || !Files.isSameFile(original, linked)) {
                        Files.deleteIfExists(linked)
                        try {
                            Files.createLink(linked, original)
                        } catch (e: java.io.IOException) {
                            Files.copy(original, linked, StandardCopyOption.REPLACE_EXISTING)
                        }
                    }
                    val loaded = VersionsManager.loadVersion(home.absolutePath, id)
                    check(loaded != null && loaded.isValid()) { "Ошибка разбора версии $id" }
                    loaded.getVersionConfig().apply {
                        isolationType = SettingState.DISABLE
                        customPath = game.absolutePath
                        control = controlFile.name
                        if (heap in 512..2048) ramAllocation = heap
                        javaRuntime = java
                        skipGameIntegrityCheck = SettingState.DISABLE
                    }
                    loaded
                }
                ensureActive()
                Renderers.init()
                PluginLoader.loadAllPlugins(host, false)
                NotificationManager.initManager(host)
                val account = Account(uniqueUUID=user, username=nick, profileId=user.replace("-", ""),
                    accountType=AccountType.LOCAL.tag)
                val flow = GameLaunchFlow(scope, account)
                current = flow
                host.sessionStatus("Проверка библиотек и ресурсов   /   $id", false)
                scope.launch {
                    var previous = ""
                    while (current === flow) {
                        val task = flow.tasksFlow.value.firstOrNull {
                            it.task.stage.value == com.movtery.zalithlauncher.coroutine.TaskStage.RUNNING
                        }
                        if (task != null) {
                            val p = task.task.progress.value
                            val percent = if (p in 0f..1f) "  ·  " + (p * 100).toInt() + "%" else ""
                            val label = task.task.message.value ?: task.title
                            val status = label.toAndroidString(host) + percent
                            if (status != previous) host.sessionStatus(status, false)
                            previous = status
                        }
                        delay(500)
                    }
                }
                flow.launch(context=host, version=version,
                    exitActivity={}, onComplete={ done("Сессия   /   $id") },
                    onError={ done(it.message.toAndroidString(host)) },
                    onRefreshFailed={ _, e -> done(e.message ?: "Ошибка профиля") },
                    onReloginRequired={ done("Проверьте профиль") })
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                done(e.message ?: "Не удалось запустить $id")
            }
        }
    }
}
