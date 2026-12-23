import CADModel

/// Commands by name and alias, looked up without regard to case.
public struct CommandRegistry: Sendable {
    public struct RegistrationError: Error, Equatable, Sendable, CustomStringConvertible {
        public let message: String
        public var description: String {
            message
        }
    }

    private var table: [String: any CADCommand] = [:]
    private var primaryNames: [String] = []

    public init() {}

    public mutating func register(_ command: any CADCommand) throws {
        let spec = command.spec
        let names = ([spec.name] + spec.aliases).map { $0.uppercased() }
        guard Set(names).count == names.count else {
            throw RegistrationError(message: "\(spec.name): a name or alias is listed twice")
        }
        for n in names {
            guard !n.isEmpty, n.allSatisfy({ $0.isASCII && $0.isLetter }) else {
                throw RegistrationError(message: "\"\(n)\" is not a valid command name; use letters only")
            }
            guard table[n] == nil else {
                throw RegistrationError(message: "\"\(n)\" is already registered")
            }
        }
        for n in names {
            table[n] = command
        }
        primaryNames.append(spec.name.uppercased())
    }

    public func command(named name: String) -> (any CADCommand)? {
        table[name.uppercased()]
    }

    /// Every command once, in registration order.
    public var commands: [any CADCommand] {
        primaryNames.compactMap { table[$0] }
    }

    /// The commands that ship with the library. Later phases add their commands here.
    public static var standard: CommandRegistry {
        var r = CommandRegistry()
        // These cannot clash, so failing here is a programming error.
        try! r.register(UndoCommand())
        try! r.register(RedoCommand())
        try! r.register(LineCommand())
        try! r.register(PointCommand())
        try! r.register(CircleCommand())
        try! r.register(ArcCommand())
        try! r.register(RectangCommand())
        try! r.register(PolygonCommand())
        try! r.register(PlineCommand())
        try! r.register(SlotCommand())
        try! r.register(GearCommand())
        try! r.register(SplineCommand())
        try! r.register(EraseCommand())
        try! r.register(MoveCommand())
        try! r.register(CopyCommand())
        try! r.register(RotateCommand())
        try! r.register(ScaleCommand())
        try! r.register(MirrorCommand())
        try! r.register(ArrayCommand())
        try! r.register(OffsetCommand())
        try! r.register(TrimCommand())
        try! r.register(ExtendCommand())
        try! r.register(FilletCommand())
        try! r.register(ChamferCommand())
        try! r.register(DragCommand())
        try! r.register(LayerCommand())
        try! r.register(LinetypeCommand())
        try! r.register(ChpropCommand())
        try! r.register(ConstructionCommand())
        try! r.register(GeomConstraintCommand())
        try! r.register(DimConstraintCommand())
        try! r.register(ParametersCommand())
        try! r.register(InferCommand())
        try! r.register(StyleCommand())
        try! r.register(TextCommand())
        try! r.register(MtextCommand())
        try! r.register(DimCommand())
        try! r.register(ParamCommand())
        try! r.register(ParamDeleteCommand())
        return r
    }
}

/// `UNDO` (`U`): reverts the last step. Handled by the session, not by a transaction.
struct UndoCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(name: "UNDO", aliases: ["U"], summary: "Undo the last command")
    }
    var action: SessionAction {
        .undo
    }
    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        throw CommandError("UNDO is handled by the session")
    }
}

/// `REDO`: repeats the step that was undone.
struct RedoCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(name: "REDO", summary: "Redo the last undone command")
    }
    var action: SessionAction {
        .redo
    }
    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        throw CommandError("REDO is handled by the session")
    }
}
