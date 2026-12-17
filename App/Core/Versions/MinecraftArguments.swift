import Foundation

extension MinecraftDownloader.Installation {
    func arguments(bundle: URL, username: String, uuid: UUID, width: Int, height: Int,
                   fps: Int, renderer: String, flags: [String]) throws -> [String] {
        typealias Failure = MinecraftDownloader.Failure
        let frameworks = bundle.appendingPathComponent("Frameworks")
        let stack = bundle.appendingPathComponent("Stack")
        let cp = classpath(stack: stack.appendingPathComponent("lwjgl-ios.jar"))
        let cacio = ["cacio-shared-1.18-SNAPSHOT.jar","cacio-tta-1.18-SNAPSHOT.jar"]
            .map { stack.appendingPathComponent($0).path }.joined(separator: ":")
        let gl = ["MobileGLUES":"libmobileglues.dylib","ANGLE-Metal":"libGLESv2.framework/libGLESv2",
                  "GL4ES":"libgl4es_114.dylib"]
        guard let backend = gl[renderer], let index = manifest.assetIndex.id,
              manifest.mainClass == "net.minecraft.client.main.Main" else { throw Failure.invalid("Main") }
        let values = ["auth_player_name": username, "auth_uuid": uuid.uuidString.lowercased(),
                      "auth_access_token": "0", "user_type": "legacy", "clientid": "", "auth_xuid": "",
                      "version_name": manifest.id, "version_type": manifest.type, "game_directory": game.path,
                      "assets_root": assets.path, "assets_index_name": index, "resolution_width": String(width),
                      "resolution_height": String(height)]
        var args = flags + ["-Djava.library.path=\(frameworks.path)", "-Dorg.lwjgl.librarypath=\(frameworks.path)",
            "-Dox.glfw=\(frameworks.path)/liboxglfw.dylib", "-Dorg.lwjgl.glfw.checkThread0=false",
            "-Dorg.lwjgl.system.allocator=system", "-Dorg.lwjgl.opengl.libname=\(frameworks.path)/\(backend)",
            "-Dorg.lwjgl.openal.libname=\(frameworks.path)/libopenal.dylib",
            "-Dorg.lwjgl.freetype.libname=\(frameworks.path)/libfreetype.dylib",
            "-Dglfw.windowSize=\(width)x\(height)", "-DUIScreen.maximumFramesPerSecond=\(fps)",
            "-Dminecraft.launcher.brand=ObsidianX", "-Dminecraft.launcher.version=0.6.0",
            "-Duser.home=\(game.path)", "-Djava.awt.headless=false", "-Xbootclasspath/a:\(cacio)",
            "-Dawt.toolkit=com.github.caciocavallosilano.cacio.ctc.CTCToolkit",
            "-Djava.awt.graphicsenv=com.github.caciocavallosilano.cacio.ctc.CTCGraphicsEnvironment",
            "-Dcacio.managed.screensize=\(width)x\(height)", "-Dcacio.font.fontmanager=sun.awt.X11FontManager",
            "-Dcacio.font.fontscaler=sun.font.FreetypeFontScaler"]
        for name in ["java.awt","java.awt.peer","sun.awt.image","sun.java2d","java.awt.dnd.peer",
                     "sun.awt","sun.awt.event","sun.awt.datatransfer","sun.font"] {
            args.append("--add-exports=java.desktop/\(name)=ALL-UNNAMED")
        }
        args.append("--add-exports=java.base/sun.security.action=ALL-UNNAMED")
        for name in ["java.base/java.util","java.base/java.lang.reflect","java.desktop/java.awt",
                     "java.desktop/sun.font","java.desktop/sun.java2d"] {
            args.append("--add-opens=\(name)=ALL-UNNAMED")
        }
        if let logConfig { args.append("-Dlog4j.configurationFile=\(logConfig.path)") }
        // Never pass arbitrary VM options from a cached document to JLI.
        args += ["-cp", cp, manifest.mainClass]
        for word in manifest.arguments.game.flatMap(\.words) {
            if word.hasPrefix("$"+"{") && word.hasSuffix("}") {
                guard let value = values[String(word.dropFirst(2).dropLast())] else { throw Failure.invalid(word) }
                args.append(value)
            } else { args.append(word) }
        }
        return args
    }
}
