import Foundation

struct WorkspaceAliases {
    private let defaults: UserDefaults
    private let key = "untitledWorkspaceAliases"
    private var saved: [String: String]
    private var temporary: [UUID: String] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        saved = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    func name(file: URL?, id: UUID) -> String? {
        temporary[id] ?? file.flatMap { saved[$0.path] }
    }

    mutating func set(_ name: String?, file: URL?, id: UUID) {
        if let file {
            temporary[id] = nil
            saved[file.path] = name
            defaults.set(saved, forKey: key)
        } else {
            temporary[id] = name
        }
    }

    mutating func retainWindows(_ ids: Set<UUID>) {
        temporary = temporary.filter { ids.contains($0.key) }
    }
}
