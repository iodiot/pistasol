import Foundation
import os

/// Downloads pack files in the system's background session, so a city keeps coming while the phone is locked or the
/// person is in another app.
final class PackDownloader: NSObject, URLSessionDownloadDelegate, Sendable {
    static let shared = PackDownloader()

    private struct Job {
        let dest: URL
        let progress: @Sendable (Int) -> Void
        let done: CheckedContinuation<Void, any Error>
        var error: (any Error)?
        var told = 0
    }

    private let jobs = OSAllocatedUnfairLock<[Int: Job]>(initialState: [:])
    private let session = OSAllocatedUnfairLock<URLSession?>(initialState: nil)

    /// The session, with what an earlier run of the app left in it called off: nobody waits for that any more.
    private func current() async -> URLSession {
        if let have = session.withLock({ $0 }) { return have }
        let config = URLSessionConfiguration.background(withIdentifier: "io.github.iodiot.pistasol.packs")
        config.sessionSendsLaunchEvents = false
        config.timeoutIntervalForResource = 3600
        let new = session.withLock { held -> URLSession in
            if let held { return held }
            let made = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            held = made
            return made
        }
        for task in await new.allTasks where jobs.withLock({ $0[task.taskIdentifier] == nil }) { task.cancel() }
        return new
    }

    /// Downloads to `dest`; `progress` is told the bytes that came, a few times a second at most.
    func download(_ request: URLRequest, to dest: URL, progress: @escaping @Sendable (Int) -> Void) async throws {
        let session = await current()
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            let task = session.downloadTask(with: request)
            jobs.withLock { $0[task.taskIdentifier] = Job(dest: dest, progress: progress, done: done) }
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask, didWriteData: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let so = Int(totalBytesWritten)
        let tell = jobs.withLock { held -> (@Sendable (Int) -> Void)? in
            guard let job = held[task.taskIdentifier], so - job.told >= 1 << 18 else { return nil }
            held[task.taskIdentifier]?.told = so
            return job.progress
        }
        tell?(so)
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let dest = jobs.withLock({ $0[task.taskIdentifier]?.dest }) else { return }
        do {
            if let http = task.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            // the file is gone once this returns
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            jobs.withLock { $0[task.taskIdentifier]?.error = error }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let job = jobs.withLock({ $0.removeValue(forKey: task.taskIdentifier) }) else { return }
        if let error = error ?? job.error { job.done.resume(throwing: error) } else { job.done.resume() }
    }
}
