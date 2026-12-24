import Darwin
import Foundation
import Network
import OSLog

struct CompanionRequest: Decodable {
    let action: String
    let prompt: String?
    let autoSend: Bool?
    let id: UUID?
}

struct CompanionResponse: Encodable {
    struct Window: Encodable {
        let id: UUID
        let project: String
        let rootFolders: [String]
        let isActive: Bool
        let isMinimized: Bool
        let otherProfile: Bool
        let activityDetails: String?
        let codexStatus: String?
    }

    var handoff: String?
    var windows: [Window]?
    var error: String?
}

@MainActor
final class CompanionBridge {
    private let logger = Logger(subsystem: "local.vscode-project-switcher", category: "CompanionBridge")
    private let handler: @MainActor (CompanionRequest) async -> CompanionResponse
    private var listener: NWListener?
    private var lock: Int32 = -1
    private var socket: URL?

    init(handler: @escaping @MainActor (CompanionRequest) async -> CompanionResponse) {
        self.handler = handler
    }

    func start() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("code-project-overlay")
        let endpoint = directory.appendingPathComponent("bridge.sock")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
            guard attributes[.type] as? FileAttributeType == .typeDirectory,
                  attributes[.ownerAccountID] as? UInt32 == getuid(),
                  attributes[.posixPermissions] as? Int == 0o700 else {
                logger.error("The bridge directory is not private to this user.")
                return
            }
            lock = open(directory.appendingPathComponent("listener.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard lock >= 0 else { return }
            guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
                stop()
                return
            }
            socket = endpoint
            if FileManager.default.fileExists(atPath: endpoint.path) {
                try FileManager.default.removeItem(at: endpoint)
            }
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .unix(path: endpoint.path)
            let listener = try NWListener(using: parameters)
            self.listener = listener
            listener.stateUpdateHandler = { [weak self] state in
                if case .failed(let error) = state {
                    Task { @MainActor in
                        self?.logger.error("Could not start the local bridge: \(error.localizedDescription, privacy: .public)")
                        self?.stop()
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in
                    guard let self else { connection.cancel(); return }
                    connection.start(queue: .main)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { connection.cancel() }
                    self.receive(on: connection, pending: Data())
                }
            }
            listener.start(queue: .main)
        } catch {
            logger.error("Could not start the local bridge: \(error.localizedDescription, privacy: .public)")
            stop()
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        if let socket { try? FileManager.default.removeItem(at: socket) }
        socket = nil
        if lock >= 0 { close(lock); lock = -1 }
    }

    private func receive(on connection: NWConnection, pending: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, complete, error in
            Task { @MainActor in
                guard let self, error == nil else { connection.cancel(); return }
                let payload = pending + (data ?? Data())
                if payload.count > 256 * 1024 {
                    self.send(.init(error: "Request is too large."), on: connection)
                } else if let end = payload.firstIndex(of: 10) {
                    let request = try? JSONDecoder().decode(CompanionRequest.self, from: payload.prefix(upTo: end))
                    if let request {
                        self.send(await self.handler(request), on: connection)
                    } else {
                        self.send(.init(error: "Invalid request."), on: connection)
                    }
                } else if complete {
                    self.send(.init(error: "Incomplete request."), on: connection)
                } else {
                    self.receive(on: connection, pending: payload)
                }
            }
        }
    }

    private func send(_ response: CompanionResponse, on connection: NWConnection) {
        guard let payload = try? JSONEncoder().encode(response) else { connection.cancel(); return }
        connection.send(content: payload + Data([10]), contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
    }
}
