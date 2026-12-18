import CADModel
import CADJSON

extension CAD {
    /// A list of complete commands that fully describes a session. Replaying it on an empty document
    /// gives the same document every time, which is how most tests are written (step 3.6).
    /// Undo and redo are commands too, so they are part of a transcript.
    public struct Transcript: Sendable {
        public var commands: [String]

        public init(_ commands: [String]) {
            self.commands = commands
        }

        /// One command per line. Blank lines and lines starting with `//` are ignored.
        public init(text: String) {
            commands = text.split(separator: "\n", omittingEmptySubsequences: true)
                .map { $0.trimmed }
                .filter { !$0.isEmpty && !$0.hasPrefix("//") }
        }

        public struct Replay: Sendable {
            public let document: Document
            public let results: [CommandResult]
            public var succeeded: Bool {
                results.allSatisfy { $0.succeeded }
            }
        }

        public enum Failure: Error, Sendable, CustomStringConvertible {
            case commandFailed(index: Int, command: String, messages: [String])
            case documentDiffers(firstDifferentLine: Int)

            public var description: String {
                switch self {
                case let .commandFailed(index, command, messages):
                    return "command \(index + 1) failed: \(command) (\(messages.joined(separator: "; ")))"
                case .documentDiffers(let line):
                    return "the document differs from the stored file at line \(line)"
                }
            }
        }

        /// Runs every command, in order, in a new session. A failed command does not stop the replay.
        public func replay(on document: Document = Document(),
                           registry: CommandRegistry = .standard) async -> Replay {
            let session = CADSession(document: document, registry: registry)
            var results: [CommandResult] = []
            for c in commands {
                results.append(await session.execute(c))
            }
            return Replay(document: await session.snapshot().document, results: results)
        }

        /// The JSON file for the document the transcript produces. Used to create the stored expected file.
        public func renderJSON(on document: Document = Document(),
                               registry: CommandRegistry = .standard) async throws -> String {
            let replay = await self.replay(on: document, registry: registry)
            if let i = replay.results.firstIndex(where: { !$0.succeeded }) {
                throw Failure.commandFailed(index: i,
                                            command: commands[i],
                                            messages: replay.results[i].messages.map { $0.text })
            }
            return try JSON.encode(replay.document)
        }

        /// Replays the transcript and compares the saved document with the stored JSON, character for character.
        public func verify(against expectedJSON: String,
                           on document: Document = Document(),
                           registry: CommandRegistry = .standard) async throws {
            let actual = try await renderJSON(on: document, registry: registry)
            guard actual == expectedJSON else {
                let a = actual.split(separator: "\n", omittingEmptySubsequences: false)
                let b = expectedJSON.split(separator: "\n", omittingEmptySubsequences: false)
                var line = 0
                while line < a.count, line < b.count, a[line] == b[line] {
                    line += 1
                }
                throw Failure.documentDiffers(firstDifferentLine: line + 1)
            }
        }
    }
}
