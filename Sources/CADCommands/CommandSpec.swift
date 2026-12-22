import CADModel
import CADSolver

/// Describes a command's arguments, in order, so an app can build step-by-step input
/// (prompts, clickable options) without copying command logic. When all arguments are known,
/// the app sends one complete `execute`.
public struct CommandSpec: Sendable, Equatable {
    public struct Option: Sendable, Equatable {
        /// What the user types, such as `C`.
        public var keyword: String
        public var label: String

        public init(keyword: String, label: String) {
            self.keyword = keyword
            self.label = label
        }
    }

    public enum ArgumentKind: String, Sendable, Equatable {
        case point, length, number, angle, integer, reference, text, keyword
    }

    public struct Argument: Sendable, Equatable {
        public var name: String
        /// Text the app shows, for example "Specify next point or [Close]:".
        public var prompt: String
        public var kind: ArgumentKind
        public var isRequired: Bool
        /// True when the argument can be given again and again (LINE takes many points).
        public var repeats: Bool
        public var options: [Option]

        public init(name: String,
                    prompt: String,
                    kind: ArgumentKind,
                    isRequired: Bool = true,
                    repeats: Bool = false,
                    options: [Option] = []) {
            self.name = name
            self.prompt = prompt
            self.kind = kind
            self.isRequired = isRequired
            self.repeats = repeats
            self.options = options
        }
    }

    public var name: String
    public var aliases: [String]
    public var summary: String
    public var arguments: [Argument]

    public init(name: String, aliases: [String] = [], summary: String, arguments: [Argument] = []) {
        self.name = name
        self.aliases = aliases
        self.summary = summary
        self.arguments = arguments
    }
}

/// What the session does with a command.
public enum SessionAction: Sendable {
    /// Runs inside a transaction: one revision, one undo step.
    case edit
    case undo
    case redo
    /// Sets a global parameter (`PARAM`). Session state, so no revision and no undo step.
    case parameter
    /// Changes a session setting (`INFER`). Session state, so no revision and no undo step.
    case setting
}

public struct CommandOutput: Sendable {
    public var messages: [String]
    /// IDs of the objects the command created, so an app can select them.
    public var createdIDs: [CAD.ID]
    /// Constraints the command proposes from the way its input was given (step 9.5). The session adds
    /// the ones its `InferenceOptions` allow.
    public var inferred: [InferredConstraint] = []
    /// True when the command has already run the solve step itself (DRAG, step 9.7), so the session does
    /// not solve again.
    var isSolved = false

    public init(messages: [String] = [], createdIDs: [CAD.ID] = []) {
        self.messages = messages
        self.createdIDs = createdIDs
    }
}

/// What a command sees: its parsed text, the default unit of the document and the global parameters.
public struct Invocation: Sendable {
    public let parsed: ParsedCommand
    public let defaultUnit: CAD.LengthUnit
    public let parameters: CAD.GlobalParameters
    /// The session's solver, for the modify commands that try a change before making it (step 9.6).
    public let solver: any ConstraintSolver

    public init(parsed: ParsedCommand,
                defaultUnit: CAD.LengthUnit,
                parameters: CAD.GlobalParameters = CAD.GlobalParameters(),
                solver: any ConstraintSolver = CAD.NewtonSolver()) {
        self.parsed = parsed
        self.defaultUnit = defaultUnit
        self.parameters = parameters
        self.solver = solver
    }

    public func cursor() -> ArgumentCursor {
        ArgumentCursor(parsed, defaultUnit: defaultUnit, parameters: parameters)
    }
}

/// One implementation per command. Toolbar, shortcut and command line all arrive here as command text.
///
/// `run` receives a working copy of the document inside a transaction. It reads `tx.document`,
/// allocates IDs with `tx.allocateID()` and applies operations. If it throws, nothing is kept.
public protocol CADCommand: Sendable {
    var spec: CommandSpec { get }
    var action: SessionAction { get }
    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput
}

extension CADCommand {
    public var action: SessionAction {
        .edit
    }
}
