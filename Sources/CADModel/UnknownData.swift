extension CAD {
    /// Content of a loaded file that this version does not understand. It is never dropped:
    /// the file writer puts it back where it was found.
    public struct UnknownData: Sendable, Equatable {
        /// Unknown keys inside known sections. Section names: `root`, `tolerances`, `tables`, `modelSpace`.
        public var sections: [String: [String: JSONValue]] = [:]
        /// Unknown keys inside known records, keyed by kind and ID, e.g. `entities/4`.
        public var records: [String: [String: JSONValue]] = [:]
        /// Whole records of a kind this version cannot represent (such as a newer constraint type),
        /// keyed like `constraints/7`.
        public var rawRecords: [String: JSONValue] = [:]

        public init() {}

        public var isEmpty: Bool {
            sections.isEmpty && records.isEmpty && rawRecords.isEmpty
        }
    }
}
