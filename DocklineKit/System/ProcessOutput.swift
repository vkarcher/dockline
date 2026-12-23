import Foundation

public nonisolated enum ProcessOutput {
    /// What a command prints on its standard output, or nil when it fails or its task is cancelled. It gets no input:
    /// a command that would ask a question reads the end of file instead of waiting.
    @concurrent public static func read(_ executable: String, _ arguments: [String], environment: [String: String]? = nil) async -> Data? {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        if let environment { process.environment = environment }
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let exit = AsyncStream<Int32> { continuation in
            process.terminationHandler = { finished in
                continuation.yield(finished.terminationStatus)
                continuation.finish()
            }
        }
        return await withTaskCancellationHandler {
            do { try process.run() } catch { return nil }
            // A cancel that came before the launch found nothing to stop.
            if Task.isCancelled {
                process.terminate()
                return nil
            }
            // Read as it comes, so a large output never fills the pipe and stalls the process.
            var data = Data()
            do {
                for try await byte in pipe.fileHandleForReading.bytes { data.append(byte) }
            } catch { return nil }
            for await status in exit where status == 0 && !Task.isCancelled { return data }
            return nil
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
