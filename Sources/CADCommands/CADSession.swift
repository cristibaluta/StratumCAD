import CADModel
import CADSolver
import CADJSON

/// A message for the app: an error pointing at a token, or information from a command.
public struct CommandMessage: Sendable, Equatable {
    public enum Severity: String, Sendable { case info, warning, error }

    public var severity: Severity
    public var text: String
    /// Character range of the faulty token in the command text, when the message is about one.
    public var range: Range<Int>?

    public init(_ severity: Severity, _ text: String, range: Range<Int>? = nil) {
        self.severity = severity
        self.text = text
        self.range = range
    }
}

public struct CommandResult: Sendable {
    /// False when nothing was done. The document is then unchanged.
    public var succeeded: Bool
    /// The revision after the command (unchanged when the command changed nothing).
    public var revision: Int
    public var changes: CAD.ChangeSet
    public var messages: [CommandMessage]
    public var createdIDs: [CAD.ID]
    /// When the constraint solver refused the command: the constraints that conflict, or that would
    /// over-constrain the geometry (see `CAD.SolverError`). Empty otherwise.
    public var conflicts: [CAD.ID] = []
    /// The constraints inference added (step 9.5), also counted in `changes`.
    public var inferred: [InferredItem] = []

    public var errorMessage: CommandMessage? {
        messages.first { $0.severity == .error }
    }
}

/// The shapes a command would make, without changing the document.
public struct PreviewShape: Sendable, Equatable {
    public var entity: CAD.ID
    public var layer: CAD.ID
    public var isConstruction: Bool
    public var primitive: CAD.Primitive
}

public struct PreviewResult: Sendable {
    public var succeeded: Bool
    /// Entities the command would add or change, as geometry.
    public var shapes: [PreviewShape]
    /// The same shapes as vertices, indices and runs, ready for the canvas. It is the type
    /// `snapshot.renderBatch` returns, so the app draws a preview and the document the same way.
    public var batch: CAD.RenderBatch
    public var removedEntities: Set<CAD.ID>
    public var changes: CAD.ChangeSet
    public var messages: [CommandMessage]
    /// The constraints inference would add (step 9.5), with the IDs they would get, so the app can show
    /// them while the command is being entered.
    public var inferred: [InferredItem] = []
    /// The sizes of the shape being drawn (step 10.3): the length and angle of a line, the width and height of
    /// a rectangle, the radius or diameter of a circle, ... measured on what the command would make, so the app
    /// shows them next to the rubber band as Fusion 360 does. Empty for commands that draw nothing.
    public var liveDimensions: [CAD.LiveDimension] = []
    /// `liveDimensions` as a render batch: `dimensions` runs (with their `role`) and filled arrow `triangles`.
    public var liveDimensionBatch: CAD.RenderBatch = CAD.RenderBatch()
}

/// The single entry point of the library (spec "Single API"): one complete AutoCAD-style command in,
/// one undoable step out. The library does not ask questions; the app collects the input.
///
/// ```swift
/// let session = CADSession(document: doc)
/// await session.execute("LINE 0,0 @100,0")   // one undo step
/// await session.execute("U")                 // reverts it
/// ```
public actor CADSession {
    private let store: CAD.DocumentStore
    public nonisolated let registry: CommandRegistry
    /// Solves the constraints at the end of every command (step 9.1).
    public nonisolated let solver: any ConstraintSolver
    private var parameters: CAD.GlobalParameters
    private var inference: InferenceOptions

    /// `parameters` are the global parameters (see `CAD.GlobalParameters`) that commands can use.
    /// `solver` keeps the constraints satisfied after every command; it can be swapped (spec "Build or buy").
    /// `inference` says which constraints drawing commands infer from their input (step 9.5).
    public init(document: CAD.Document = CAD.Document(),
                registry: CommandRegistry = .standard,
                parameters: CAD.GlobalParameters = CAD.GlobalParameters(),
                solver: any ConstraintSolver = CAD.NewtonSolver(),
                inference: InferenceOptions = .off) {
        self.store = CAD.DocumentStore(document: document)
        self.registry = registry
        self.parameters = parameters
        self.solver = solver
        self.inference = inference
    }

    // MARK: reading

    /// An immutable copy of the document, for drawing and queries.
    public func snapshot() async -> CAD.Snapshot {
        await store.snapshot()
    }

    /// Change notices, one per new revision.
    public func notices() async -> AsyncStream<CAD.CommitInfo> {
        await store.notices()
    }

    public var canUndo: Bool {
        get async {
            await store.canUndo
        }
    }
    public var canRedo: Bool {
        get async {
            await store.canRedo
        }
    }

    /// Ordered arguments, prompts and options of a command, found by name or alias.
    public nonisolated func spec(for name: String) -> CommandSpec? {
        registry.command(named: name)?.spec
    }

    /// All commands, for command lists and autocomplete.
    public nonisolated func allSpecs() -> [CommandSpec] {
        registry.commands.map { $0.spec }
    }

    // MARK: writing

    /// Parses and runs one complete command as one transaction. It succeeds completely or changes nothing.
    /// Bad input returns a message that points at the faulty token.
    @discardableResult
    public func execute(_ input: String) async -> CommandResult {
        let document = await store.snapshot().document
        let units = document.header.units
        let parameters = commandParameters(for: document)
        let prepared: (command: any CADCommand, invocation: Invocation)
        do {
            prepared = try prepare(input, units: units, parameters: parameters)
        } catch {
            return await failed(error)
        }

        switch prepared.command.action {
        case .undo: return await undo()
        case .redo: return await redo()
        case .parameter: return await applyParameterCommand(prepared.command, prepared.invocation)
        case .setting: return await applySettingCommand(prepared.command, prepared.invocation)
        case .edit: break
        }

        let command = prepared.command
        let invocation = prepared.invocation
        let solver = self.solver
        let inference = self.inference
        do {
            let outcome = try await store.perform(input.trimmed) {
                (tx: inout CAD.Transaction) throws -> (CommandOutput, [InferredItem]) in
                try Self.run(command, invocation, solver: solver, inference: inference, in: &tx)
            }
            let (output, inferred) = outcome.value
            var messages = output.messages
            if let line = InferenceStep.message(inferred) {
                messages.append(line)
            }
            var result = CommandResult(
                succeeded: true,
                revision: outcome.commit.revision,
                changes: outcome.commit.changes,
                messages: messages.map { CommandMessage(.info, $0) },
                createdIDs: output.createdIDs)
            result.inferred = inferred
            return result
        } catch {
            return await failed(error)
        }
    }

    @discardableResult
    public func undo() async -> CommandResult {
        do {
            guard let info = try await store.undo() else {
                return CommandResult(succeeded: false,
                                     revision: await store.currentRevision,
                                     changes: CAD.ChangeSet(),
                                     messages: [CommandMessage(.warning, "Nothing to undo")],
                                     createdIDs: [])
            }
            return CommandResult(succeeded: true,
                                 revision: info.revision,
                                 changes: info.changes,
                                 messages: [CommandMessage(.info, info.label)],
                                 createdIDs: [])
        } catch {
            return await failed(error)
        }
    }

    @discardableResult
    public func redo() async -> CommandResult {
        do {
            guard let info = try await store.redo() else {
                return CommandResult(succeeded: false,
                                     revision: await store.currentRevision,
                                     changes: CAD.ChangeSet(),
                                     messages: [CommandMessage(.warning, "Nothing to redo")],
                                     createdIDs: [])
            }
            return CommandResult(succeeded: true,
                                 revision: info.revision,
                                 changes: info.changes,
                                 messages: [CommandMessage(.info, info.label)],
                                 createdIDs: [])
        } catch {
            return await failed(error)
        }
    }

    /// Replaces the whole document (a file was opened). Clears undo and redo.
    public func load(_ document: CAD.Document) async throws {
        try await store.load(document)
    }

    // MARK: saving and loading

    /// The document as the native JSON file text (step 4.3). The same document always gives the same text.
    public func save() async throws -> String {
        let document = await store.snapshot().document
        return try CAD.JSON.encode(document)
    }

    /// Opens a native JSON file: replaces the document and clears undo and redo.
    /// A file that cannot be read, or that is invalid, leaves the current document unchanged.
    public func load(json: String) async throws {
        let document = try CAD.JSON.decode(json)
        try await store.load(document)
    }

    // MARK: global parameters
    //
    // Named values for the command line (`CIRCLE 0,0 pocket_w/2`). They belong to the session, not to the
    // document: they are not part of the document file, are not undone and make no revision. A command
    // reads their values when it runs, and nothing in the drawing remembers them.

    /// The global parameters now in force.
    public var globalParameters: CAD.GlobalParameters {
        parameters
    }

    /// Adds a parameter, or replaces the one with the same name. Throws, and changes nothing, when the
    /// name or expression is invalid, the expression gives the wrong kind of value for the unit, or
    /// parameters would depend on each other in a circle.
    public func setParameter(_ parameter: CAD.Parameter) throws {
        var updated = parameters
        try updated.set(parameter)
        parameters = updated
    }

    /// Removes a parameter. Throws when it does not exist or when other parameters use it.
    @discardableResult
    public func removeParameter(named name: String) throws -> CAD.Parameter {
        var updated = parameters
        let removed = try updated.remove(named: name)
        parameters = updated
        return removed
    }

    /// Replaces all global parameters.
    public func setParameters(_ parameters: CAD.GlobalParameters) {
        self.parameters = parameters
    }

    /// `PARAM name value` sets the parameter the command text describes and reports its value, `PARAMDEL name`
    /// removes one. Neither is a transaction: the document and its undo stack stay as they are.
    private func applyParameterCommand(_ command: any CADCommand, _ invocation: Invocation) async -> CommandResult {
        do {
            let message: String
            if command is ParamDeleteCommand {
                let name = try ParamDeleteCommand.name(from: invocation)
                let removed = try removeParameter(named: name)
                message = "Parameter \(removed.name) removed"
            } else {
                let parameter = try ParamCommand.parameter(from: invocation)
                try setParameter(parameter)
                message = ParamCommand.summary(of: parameter, in: parameters)
            }
            return CommandResult(succeeded: true,
                                 revision: await store.currentRevision,
                                 changes: CAD.ChangeSet(),
                                 messages: [CommandMessage(.info, message)],
                                 createdIDs: [])
        } catch {
            return await failed(error)
        }
    }

    // MARK: inference

    /// Which constraints drawing commands infer from their input (step 9.5).
    public var inferenceOptions: InferenceOptions {
        inference
    }

    /// Changes which constraints are inferred. Session state: no revision and no undo step.
    public func setInference(_ options: InferenceOptions) {
        inference = options
    }

    /// `INFER ...` changes the inference options and reports them. Not a transaction.
    private func applySettingCommand(_ command: any CADCommand, _ invocation: Invocation) async -> CommandResult {
        do {
            inference = try InferCommand.options(from: invocation, current: inference)
            return CommandResult(succeeded: true,
                                 revision: await store.currentRevision,
                                 changes: CAD.ChangeSet(),
                                 messages: [CommandMessage(.info, InferCommand.summary(inference))],
                                 createdIDs: [])
        } catch {
            return await failed(error)
        }
    }

    /// The value of an expression such as `pocket_w / 2`, in millimetres or degrees.
    public func evaluate(_ expression: String) throws -> CAD.Quantity {
        try parameters.evaluate(expression)
    }

    /// The global parameters as the text of the parameters file. The same parameters always give the same text.
    public func saveParameters() -> String {
        CAD.JSON.encode(parameters)
    }

    /// Replaces the global parameters with those of a parameters file. A file that cannot be read, or
    /// that breaks the rules, leaves the current parameters unchanged.
    public func loadParameters(json: String) throws {
        parameters = try CAD.JSON.decodeParameters(json)
    }

    // MARK: constraints

    /// Degrees of freedom left in the document, and which entities are fully constrained (step 9.1).
    public func constraintAnalysis() async -> CAD.ConstraintAnalysis {
        solver.analyze(await store.snapshot().document)
    }

    // MARK: preview

    /// The shapes the command would make, without changing the document: no revision, no undo step.
    /// While the user moves the mouse, the app calls it with the cursor point as the last argument.
    /// The geometry and IDs are the same as `execute` would then produce.
    /// `pixelSize` (model units per pixel) and `origin` are passed on to the render batch in the result.
    /// `dimensionStyle` lays out the live dimensions (see `PreviewResult.liveDimensions`), at
    /// `dimensionPixelSize` model units per screen pixel: the zoom of the view, for an app that flattens the
    /// shapes finer than the screen. Nil uses `pixelSize`.
    public func preview(_ input: String,
                        pixelSize: Double = 1,
                        origin: SIMD2<Double> = .zero,
                        dimensionStyle: CAD.DimensionStyle = .standard,
                        dimensionPixelSize: Double? = nil) async -> PreviewResult {
        let current = await store.snapshot().document
        let units = current.header.units
        let parameters = commandParameters(for: current)
        do {
            let prepared = try prepare(input, units: units, parameters: parameters)
            guard prepared.command.action == .edit else {
                throw CommandError("UNDO, REDO and PARAM cannot be previewed", range: prepared.invocation.parsed.name.range)
            }
            let command = prepared.command
            let invocation = prepared.invocation
            let solver = self.solver
            let inference = self.inference
            let dry = try await store.dryRun {
                (tx: inout CAD.Transaction) throws -> (CommandOutput, [InferredItem]) in
                try Self.run(command, invocation, solver: solver, inference: inference, in: &tx)
            }
            let document = dry.document
            var shapes: [PreviewShape] = []
            let rebuilt = dry.changes.entitiesToRebuild(in: document)
            for id in rebuilt.sorted() {
                guard let e = document.modelSpace.entities[id],
                      let primitive = e.curve.primitive(position: { document.position(of: $0) }) else { continue }
                shapes.append(PreviewShape(entity: id,
                                           layer: e.layer,
                                           isConstruction: e.isConstruction,
                                           primitive: primitive))
            }
            let batch = CAD.RenderBatch(document: document,
                                        pixelSize: pixelSize,
                                        origin: origin,
                                        entities: rebuilt)
            var messages = dry.value.0.messages
            if let line = InferenceStep.message(dry.value.1) {
                messages.append(line)
            }
            let context = CAD.LiveDimensionContext(style: dimensionStyle,
                                                   pixelSize: dimensionPixelSize ?? pixelSize,
                                                   units: units)
            let live = LiveDimensions.of(command, invocation, output: dry.value.0, in: document, context: context)
            var liveBatch = CAD.RenderBatch(origin: origin, pixelSize: context.pixelSize)
            for dimension in live {
                liveBatch.append(dimension.graphic, role: dimension.role)
            }
            return PreviewResult(succeeded: true,
                                 shapes: shapes,
                                 batch: batch,
                                 removedEntities: dry.changes.removedEntityIDs,
                                 changes: dry.changes,
                                 messages: messages.map { CommandMessage(.info, $0) },
                                 inferred: dry.value.1,
                                 liveDimensions: live,
                                 liveDimensionBatch: liveBatch)
        } catch {
            return PreviewResult(succeeded: false,
                                 shapes: [],
                                 batch: CAD.RenderBatch(origin: origin, pixelSize: pixelSize),
                                 removedEntities: [],
                                 changes: CAD.ChangeSet(),
                                 messages: [Self.message(for: error)])
        }
    }

    // MARK: helpers

    /// One command inside its transaction: the command, the constraints it inferred, the parameters that
    /// changed, then the solver. The same for `execute` and `preview`.
    private static func run(_ command: any CADCommand,
                            _ invocation: Invocation,
                            solver: any ConstraintSolver,
                            inference: InferenceOptions,
                            in tx: inout CAD.Transaction) throws -> (CommandOutput, [InferredItem]) {
        let before = tx.document
        let output = try command.run(invocation, in: &tx)
        let inferred = InferenceStep.run(output.inferred,
                                         options: inference,
                                         solver: solver,
                                         before: before,
                                         in: &tx)
        if !output.isSolved || !inferred.isEmpty {
            try SolveStep.run(solver, before: before, in: &tx)
        }
        return (output, inferred)
    }

    /// The global parameters with the document's own parameters laid over them, for one command. A
    /// document parameter hides a global one with the same name.
    private func commandParameters(for document: CAD.Document) -> CAD.GlobalParameters {
        parameters.overlaid(by: (try? document.parameterValues()) ?? [:])
    }

    private nonisolated func prepare(_ input: String,
                                     units: CAD.LengthUnit,
                                     parameters: CAD.GlobalParameters) throws
        -> (command: any CADCommand, invocation: Invocation) {
        let parsed = try CommandParser.parse(input, defaultUnit: units, parameters: parameters)
        guard let command = registry.command(named: parsed.name.text) else {
            throw CommandError("unknown command \"\(parsed.name.text)\"", range: parsed.name.range)
        }
        return (command, Invocation(parsed: parsed, defaultUnit: units, parameters: parameters, solver: solver))
    }

    private static func message(for error: Error) -> CommandMessage {
        switch error {
        case let e as CommandError:
            return CommandMessage(.error, e.message, range: e.range)
        case let e as CAD.ModelError:
            return CommandMessage(.error, e.description)
        case let e as CAD.TransactionError:
            return CommandMessage(.error, e.description)
        case let e as CAD.SolverError:
            return CommandMessage(.error, e.description)
        default:
            return CommandMessage(.error, "\(error)")
        }
    }

    private func failed(_ error: Error) async -> CommandResult {
        CommandResult(succeeded: false,
                      revision: await store.currentRevision,
                      changes: CAD.ChangeSet(),
                      messages: [Self.message(for: error)],
                      createdIDs: [],
                      conflicts: (error as? CAD.SolverError)?.constraints ?? [])
    }
}
