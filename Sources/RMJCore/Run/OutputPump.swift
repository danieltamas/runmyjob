import Foundation

/// Carries a command's output, in order, to the screen (cleaned) and the log archive (as received).
final class OutputPump: @unchecked Sendable {
    private let continuation: AsyncStream<Data>.Continuation
    private let consumer: Task<Void, Never>
    private let writer: LogWriter?

    init(writer: LogWriter?, output: @escaping @Sendable (Data) -> Void, secrets: [String], logStream: LogStream? = nil) {
        let (stream, continuation) = AsyncStream<Data>.makeStream()
        self.continuation = continuation
        self.writer = writer
        consumer = Task {
            var sanitizer = LogSanitizer()
            // The screen, and so an agent's context, gets the same redaction as the archive.
            var redactor = SecretRedactor(secrets: secrets)
            for await chunk in stream {
                await writer?.write(chunk)
                let shown = redactor.process(sanitizer.clean(chunk))
                if !shown.isEmpty { output(shown); logStream?.add(shown) }
            }
            let rest = redactor.flush()
            if !rest.isEmpty { output(rest); logStream?.add(rest) }
        }
    }

    func add(_ chunk: Data) { continuation.yield(chunk) }
    func close() async {
        continuation.finish()
        await consumer.value
    }
    func complete() async { _ = try? await writer?.finish(complete: true) }
    func abandon() async { _ = try? await writer?.finish(complete: false) }
}
