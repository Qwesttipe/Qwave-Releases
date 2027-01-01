import Foundation

/// One initial search and a quieter second pass. Only the parent task writes results.
struct ImportBatch: Sendable {
    let catalog: any MusicCatalog
    typealias Answer = Result<Track, ImportFailure>

    func run(
        _ rows: [ImportedRow],
        progress: @escaping @MainActor @Sendable (_ done: Int, _ total: Int, _ retry: Bool) -> Void
    ) async throws -> [Answer] {
        try Task.checkCancellation()
        let finder = SongFinder(catalog: catalog)
        // If the service stays down, untouched rows remain available for manual retry.
        var answers = [Answer](repeating: .failure(.network), count: rows.count)
        var pending = Array(rows.indices)
        var limit = 4
        for retry in [false, true] {
            guard !pending.isEmpty else { break }
            await progress(0, pending.count, retry)
            if retry {
                limit = min(2, limit)
                try await Task.sleep(for: .milliseconds(750))
            }
            try await withThrowingTaskGroup(of: (Int, Answer).self) { group in
                var next = 0
                var done = 0
                var failures = 0
                while true {
                    try Task.checkCancellation()
                    // Drain outstanding requests after consecutive failures instead of
                    // sending hundreds of calls to an unavailable catalogue.
                    while next < pending.count, next - done < limit, failures < 4 {
                        let index = pending[next]
                        next += 1
                        let previous = retry ? answers[index] : nil
                        group.addTask {
                            do {
                                let result = try await finder.search(rows[index], previous: previous)
                                return (index, result)
                            } catch is CancellationError {
                                throw CancellationError()
                            } catch {
                                try Task.checkCancellation()
                                return (index, .failure(.network))
                            }
                        }
                    }
                    guard let (index, answer) = try await group.next() else { break }
                    try Task.checkCancellation()
                    answers[index] = answer
                    if case .failure(.network) = answer {
                        failures += 1
                        limit = max(1, limit / 2)
                    } else {
                        failures = 0
                    }
                    done += 1
                    await progress(done, pending.count, retry)
                }
                if done < pending.count { await progress(pending.count, pending.count, retry) }
            }
            try Task.checkCancellation()
            pending = pending.filter { index in
                if case .failure = answers[index] { return true }
                return false
            }
        }
        return answers
    }
}
