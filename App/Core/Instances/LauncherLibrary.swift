import Foundation

// Own one library per application container. All disk mutations go through its actors.
struct LauncherLibrary: Sendable {
    let accounts: ProfileStore
    let instances: InstanceStore
    let versions: VersionManager
    let runtimes: JavaRuntimeStore
    let microsoft: (any MicrosoftOAuthProvider)?

    init(root: URL, runtimes: JavaRuntimeStore = JavaRuntimeStore(),
         microsoft: (any MicrosoftOAuthProvider)? = nil) throws {
        accounts = try ProfileStore(root: root.appendingPathComponent("Accounts"))
        instances = try InstanceStore(root: root.appendingPathComponent("Instances"))
        versions = try VersionManager(root: root.appendingPathComponent("Catalog"))
        self.runtimes = runtimes
        self.microsoft = microsoft
    }

    static func open() throws -> Self {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                 appropriateFor: nil, create: true)
        return try Self(root: support.appendingPathComponent("ObsidianX"))
    }

    func create(name: String, versionID: String, loader: Loader = .vanilla,
                loaderVersion: String? = nil) async throws -> GameInstance {
        let document = try await versions.download(versionID)
        return try await instances.create(name: name, version: document, loader: loader,
                                          loaderVersion: loaderVersion)
    }

    // Resolves a previously imported version without touching the network by default.
    func runtime(for id: UUID, allowDownload: Bool = false) async throws -> RuntimeSelection {
        let metadata = try await instances.metadata(id)
        return try await runtimes.select(for: metadata, allowDownload: allowDownload)
    }
}
