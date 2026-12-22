import AppKit
import Foundation
import SwiftUI

struct GitResult {
    let stdout: String
    let stderr: String
    let code: Int32
    let duration: TimeInterval
}

enum GitFailure: LocalizedError {
    case unavailable
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: return "Git was not found. Install Xcode Command Line Tools or Git."
        case .failed(let message): return message
        }
    }
}

private final class GitOutputPublisher {
    private let lock = NSLock()
    private let callback: (@Sendable (String) -> Void)?
    private var pending = ""
    private var lastDelivery = Date.distantPast
    private var deliveryScheduled = false

    init(_ callback: (@Sendable (String) -> Void)?) { self.callback = callback }

    func append(_ data: Data) {
        guard callback != nil else { return }
        lock.lock()
        pending += String(decoding: data, as: UTF8.self)
        let elapsed = Date().timeIntervalSince(lastDelivery)
        let due = elapsed >= 0.15
        let delivery = due ? pending : ""
        if due {
            pending = ""
            lastDelivery = Date()
        } else if !deliveryScheduled {
            deliveryScheduled = true
            DispatchQueue.global().asyncAfter(deadline: .now() + max(0.01, 0.15 - elapsed)) { self.flush() }
        }
        lock.unlock()
        if !delivery.isEmpty { callback?(delivery) }
    }

    func flush() {
        lock.lock()
        let delivery = pending
        pending = ""
        deliveryScheduled = false
        lastDelivery = Date()
        lock.unlock()
        if !delivery.isEmpty { callback?(delivery) }
    }
}

enum GitProcess {
    static func executable() -> URL? {
        // /usr/bin/git is an xcrun shim and can refuse to run until the Xcode
        // license is accepted. A directly installed Git does not have that gate.
        let paths = ["/opt/homebrew/bin/git", "/usr/local/bin/git",
                     "/Library/Developer/CommandLineTools/usr/bin/git",
                     "/Applications/Xcode.app/Contents/Developer/usr/bin/git", "/usr/bin/git"]
        return paths.first(where: FileManager.default.isExecutableFile(atPath:)) .map(URL.init(fileURLWithPath:))
    }

    static func run(_ arguments: [String], in directory: URL?, executable override: URL? = nil,
                    environment: [String: String]? = nil, lowPriority: Bool = false,
                    onOutput: (@Sendable (String) -> Void)? = nil) async throws -> GitResult {
        guard let git = override ?? executable() else { throw GitFailure.unavailable }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = git
                process.arguments = arguments
                if lowPriority { process.qualityOfService = .utility }
                process.currentDirectoryURL = directory
                if let environment { process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new } }
                let output = Pipe()
                let error = Pipe()
                let publisher = GitOutputPublisher(onOutput)
                process.standardOutput = output
                process.standardError = error
                let started = Date()
                do {
                    try process.run()
                    let group = DispatchGroup()
                    var out = Data()
                    var err = Data()
                    group.enter()
                    DispatchQueue.global().async {
                        while true {
                            let chunk = output.fileHandleForReading.availableData
                            if chunk.isEmpty { break }
                            out.append(chunk)
                            publisher.append(chunk)
                        }
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global().async {
                        while true {
                            let chunk = error.fileHandleForReading.availableData
                            if chunk.isEmpty { break }
                            err.append(chunk)
                            publisher.append(chunk)
                        }
                        group.leave()
                    }
                    process.waitUntilExit()
                    group.wait()
                    publisher.flush()
                    continuation.resume(returning: GitResult(
                        stdout: String(decoding: out, as: UTF8.self),
                        stderr: String(decoding: err, as: UTF8.self),
                        code: process.terminationStatus,
                        duration: Date().timeIntervalSince(started)
                    ))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
