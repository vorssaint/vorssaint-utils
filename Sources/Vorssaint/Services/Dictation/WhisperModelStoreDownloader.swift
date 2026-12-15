// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// How a model download ended without a file.
struct WhisperModelDownloadFailure: Error, Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        /// The task running the download was cancelled.
        case cancelled
        case httpStatus(Int)
        /// More bytes arrived than the catalog says the file has.
        case unexpectedSize
        /// Carries a diagnostic description for logs.
        case transport(String)
    }

    var reason: Reason
    /// What URLSession needs to continue where the transfer stopped, when the
    /// server allows it. Never set for a cancellation: a cancelled download
    /// keeps nothing.
    var resumeData: Data?
}

/// Fetches one model file. Injected into `WhisperModelStore` so its file
/// handling is tested without a network.
protocol WhisperModelDownloading: Sendable {
    /// Downloads `url` to `destination`, which does not exist yet. `progress`
    /// is called on any thread with the bytes received so far and the bytes
    /// expected. Cancelling the calling task cancels the transfer. Throws
    /// `WhisperModelDownloadFailure`.
    func download(from url: URL,
                  to destination: URL,
                  expectedBytes: Int64,
                  resumeData: Data?,
                  progress: @escaping @Sendable (Int64, Int64) -> Void) async throws
}

/// The real downloader: a URLSession download task with its own session, so
/// its delegate sees only this file. The transfer is abandoned once it passes
/// the catalog size, so a wrong or endless response cannot fill the disk.
struct URLSessionWhisperModelDownloader: WhisperModelDownloading {
    func download(from url: URL,
                  to destination: URL,
                  expectedBytes: Int64,
                  resumeData: Data?,
                  progress: @escaping @Sendable (Int64, Int64) -> Void) async throws {
        let delegate = WhisperModelDownloadDelegate(destination: destination,
                                                    expectedBytes: expectedBytes,
                                                    progress: progress)
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 60
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        // Nothing but the file: no cookies kept or sent.
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        // The session retains its delegate until it is invalidated.
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                delegate.start(in: session, url: url, resumeData: resumeData, continuation: continuation)
            }
        } onCancel: {
            delegate.cancel()
        }
    }
}

/// One transfer's URLSession callbacks. Its state is guarded by a lock: the
/// cancellation handler and the session's delegate queue both reach it.
private final class WhisperModelDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let expectedBytes: Int64
    private let progress: @Sendable (Int64, Int64) -> Void
    private let lock = NSLock()
    private var task: URLSessionDownloadTask?
    private var continuation: CheckedContinuation<Void, Error>?
    private var cancelled = false
    private var oversized = false
    private var finishFailure: WhisperModelDownloadFailure.Reason?
    private var delivered = false

    init(destination: URL, expectedBytes: Int64, progress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.destination = destination
        self.expectedBytes = expectedBytes
        self.progress = progress
    }

    func start(in session: URLSession, url: URL, resumeData: Data?,
               continuation: CheckedContinuation<Void, Error>) {
        let task = resumeData.map { session.downloadTask(withResumeData: $0) }
            ?? session.downloadTask(with: url)
        let alreadyCancelled = lock.withLock { () -> Bool in
            self.continuation = continuation
            self.task = task
            return cancelled
        }
        if alreadyCancelled {
            finish(.failure(WhisperModelDownloadFailure(reason: .cancelled, resumeData: nil)))
            return
        }
        task.resume()
    }

    func cancel() {
        let task = lock.withLock { () -> URLSessionDownloadTask? in
            cancelled = true
            return self.task
        }
        // A plain cancel: the partial file goes with the task.
        task?.cancel()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > expectedBytes {
            lock.withLock { oversized = true }
            downloadTask.cancel()
            return
        }
        progress(totalBytesWritten, expectedBytes)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didResumeAtOffset fileOffset: Int64, expectedTotalBytes: Int64) {
        progress(fileOffset, expectedBytes)
    }

    /// The file at `location` is deleted when this returns, so it is moved
    /// to the staging path here or not at all.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        var failure: WhisperModelDownloadFailure.Reason?
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            failure = .httpStatus(http.statusCode)
        } else if (WhisperModelFiles.regularFileSize(at: location) ?? 0) > expectedBytes {
            failure = .unexpectedSize
        } else {
            do {
                try FileManager.default.moveItem(at: location, to: destination)
            } catch {
                failure = .transport(error.localizedDescription)
            }
        }
        lock.withLock { finishFailure = failure }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (wasCancelled, wasOversized, failure) = lock.withLock { (cancelled, oversized, finishFailure) }
        if wasCancelled {
            finish(.failure(WhisperModelDownloadFailure(reason: .cancelled, resumeData: nil)))
        } else if wasOversized {
            finish(.failure(WhisperModelDownloadFailure(reason: .unexpectedSize, resumeData: nil)))
        } else if let failure {
            finish(.failure(WhisperModelDownloadFailure(reason: failure, resumeData: nil)))
        } else if let error {
            let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
            finish(.failure(WhisperModelDownloadFailure(reason: .transport(error.localizedDescription),
                                                        resumeData: resumeData)))
        } else {
            finish(.success(()))
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        let continuation = lock.withLock { () -> CheckedContinuation<Void, Error>? in
            guard !delivered else { return nil }
            delivered = true
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.resume(with: result)
    }
}
