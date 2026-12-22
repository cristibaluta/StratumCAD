import CADGeometry

extension CAD {
    /// An immutable view of the document at one revision. Later edits never change it.
    public struct Snapshot: Sendable {
        public let revision: Int
        public let document: Document
    }

    /// What one commit (or undo, or redo) did. Also the notice sent to subscribers.
    public struct CommitInfo: Sendable, Equatable {
        /// The revision after the commit. Unchanged when `changes` is empty.
        public let revision: Int
        public let label: String
        public let changes: ChangeSet
    }

    /// The result of running a transaction without committing it.
    public struct DryRun<Value: Sendable>: Sendable {
        public let value: Value
        /// The document as it would be after the commit.
        public let document: Document
        public let changes: ChangeSet
    }

    public struct Outcome<Value: Sendable>: Sendable {
        public let value: Value
        public let commit: CommitInfo
    }

    /// The transaction result did not pass validation, so nothing was changed.
    public struct TransactionError: Error, Sendable, CustomStringConvertible {
        public let problems: [ModelError]
        public var description: String {
            guard let first = problems.first else {
                return "transaction rejected"
            }
            let more = problems.count > 1 ? " (and \(problems.count - 1) more)" : ""
            return "transaction rejected: \(first)\(more)"
        }
    }

    /// Working copy of the document while a command runs. Changes become real only when the store
    /// commits it, so a failure at any point leaves the document unchanged.
    public struct Transaction {
        /// The working copy, readable while the command builds its operations.
        public private(set) var document: Document
        var forward: [Operation] = []
        var inverse: [Operation] = []
        var changes = ChangeSet()

        init(document: Document) {
            self.document = document
        }

        /// What the operations applied so far have changed (the constraint solver reads it to know which
        /// groups to solve, and what the command has just placed).
        public var pendingChanges: ChangeSet {
            changes
        }

        /// A new ID for an object the command is about to add. IDs are never reused.
        public mutating func allocateID() -> ID {
            document.ids.allocate()
        }

        public mutating func apply(_ op: Operation) throws {
            let inv = try document.apply(op, changes: &changes)
            forward.append(op)
            inverse.append(inv)
        }

        public mutating func apply(_ ops: [Operation]) throws {
            for op in ops {
                try apply(op)
            }
        }

        /// Entities that use a moved point have changed too.
        mutating func expandDependents() {
            var moved = Set<ID>()
            for r in changes.modified {
                if case let .point(id) = r {
                    moved.insert(id)
                }
            }
            guard !moved.isEmpty else {
                return
            }
            for (id, e) in document.modelSpace.entities where e.curve.pointIDs.contains(where: { moved.contains($0) }) {
                changes.recordModified(.entity(id))
            }
        }
    }

    /// Owns the document. Every change is a transaction, and every transaction is one undo step.
    public actor DocumentStore {
        private struct UndoEntry {
            var label: String
            var forward: [Operation]
            var inverse: [Operation]      // already in the order they must be applied to undo
        }

        private var document: Document
        private var revision = 0
        private var undoStack: [UndoEntry] = []
        private var redoStack: [UndoEntry] = []
        private var subscribers: [Int: AsyncStream<CommitInfo>.Continuation] = [:]
        private var nextSubscriberID = 0

        public init(document: Document = Document()) {
            self.document = document
        }

        public var currentRevision: Int {
            revision
        }
        public var canUndo: Bool {
            !undoStack.isEmpty
        }
        public var canRedo: Bool {
            !redoStack.isEmpty
        }
        public var undoLabel: String? {
            undoStack.last?.label
        }
        public var redoLabel: String? {
            redoStack.last?.label
        }

        public func snapshot() -> Snapshot {
            Snapshot(revision: revision, document: document)
        }

        /// Runs `body` on a working copy. If it returns normally and the result is valid, the copy becomes
        /// the document as one new revision and one undo step. If it throws, or the result is invalid,
        /// the document is untouched.
        @discardableResult
        public func perform<Value: Sendable>(_ label: String,
                                             _ body: (inout Transaction) throws -> Value) throws -> Outcome<Value> {
            var tx = Transaction(document: document)
            let value = try body(&tx)
            if tx.forward.isEmpty {
                document.ids = tx.document.ids          // IDs handed out must not be handed out again
                return Outcome(value: value, commit: CommitInfo(revision: revision, label: label, changes: ChangeSet()))
            }
            let info = try finish(tx, label: label)
            undoStack.append(UndoEntry(label: label, forward: tx.forward, inverse: tx.inverse.reversed()))
            redoStack.removeAll()
            return Outcome(value: value, commit: info)
        }

        /// Runs `body` on a working copy and validates the result like `perform`, but changes nothing:
        /// no revision, no undo step, no notice, and the ID counter stays where it was. IDs allocated
        /// in the working copy are the ones a real commit would hand out, so a preview matches the real result.
        public func dryRun<Value: Sendable>(_ body: (inout Transaction) throws -> Value) throws -> DryRun<Value> {
            var tx = Transaction(document: document)
            let value = try body(&tx)
            let problems = tx.document.validate()
            guard problems.isEmpty else {
                throw TransactionError(problems: problems)
            }
            tx.expandDependents()
            return DryRun(value: value, document: tx.document, changes: tx.changes)
        }

        /// Reverts the last step. Returns nil when there is nothing to undo.
        @discardableResult
        public func undo() throws -> CommitInfo? {
            guard let entry = undoStack.popLast() else {
                return nil
            }
            do {
                var tx = Transaction(document: document)
                try tx.apply(entry.inverse)
                let info = try finish(tx, label: "Undo " + entry.label)
                redoStack.append(entry)
                return info
            } catch {
                undoStack.append(entry)
                throw error
            }
        }

        @discardableResult
        public func redo() throws -> CommitInfo? {
            guard let entry = redoStack.popLast() else {
                return nil
            }
            do {
                var tx = Transaction(document: document)
                try tx.apply(entry.forward)
                let info = try finish(tx, label: "Redo " + entry.label)
                undoStack.append(entry)
                return info
            } catch {
                redoStack.append(entry)
                throw error
            }
        }

        /// Replaces the whole document (a file was opened). Clears undo and redo.
        public func load(_ newDocument: Document) throws {
            let problems = newDocument.validate()
            guard problems.isEmpty else {
                throw TransactionError(problems: problems)
            }
            document = newDocument
            revision += 1
            undoStack.removeAll()
            redoStack.removeAll()
            var changes = ChangeSet()
            changes.isFullReload = true
            publish(CommitInfo(revision: revision, label: "Load", changes: changes))
        }

        /// A stream of commit notices: which objects changed in each new revision.
        public func notices() -> AsyncStream<CommitInfo> {
            var continuation: AsyncStream<CommitInfo>.Continuation!
            let stream = AsyncStream<CommitInfo> { continuation = $0 }
            let id = nextSubscriberID
            nextSubscriberID += 1
            subscribers[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeSubscriber(id) }
            }
            return stream
        }

        private func removeSubscriber(_ id: Int) {
            subscribers[id] = nil
        }

        private func publish(_ info: CommitInfo) {
            for c in subscribers.values {
                c.yield(info)
            }
        }

        /// Validates the whole result (the cost grows with document size; narrowing it to touched
        /// objects is a later optimisation), then makes it the current document.
        private func finish(_ transaction: Transaction, label: String) throws -> CommitInfo {
            var tx = transaction
            let problems = tx.document.validate()
            guard problems.isEmpty else {
                throw TransactionError(problems: problems)
            }
            tx.expandDependents()
            document = tx.document
            revision += 1
            let info = CommitInfo(revision: revision, label: label, changes: tx.changes)
            publish(info)
            return info
        }
    }
}
