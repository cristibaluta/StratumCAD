extension CAD {
    /// An AutoCAD-style polyline: line and arc entities that share end points, in order.
    public struct Path: Sendable, Equatable {
        public var segments: [ID]
        public var isClosed: Bool

        public init(segments: [ID], isClosed: Bool) {
            self.segments = segments
            self.isClosed = isClosed
        }

        /// One segment as walked from the path's start.
        public struct Step: Sendable, Equatable {
            public var segment: ID
            /// True when the walk runs from the segment's start point to its end point.
            public var forward: Bool
            public var from: ID
            public var to: ID
        }

        /// Walks the path and checks that consecutive segments share end points
        /// (a closed path must return to its start). `endpoints` gives a segment's start and end point IDs.
        public func traverse(endpoints: (ID) -> (start: ID, end: ID)?) throws -> [Step] {
            guard !segments.isEmpty else {
                throw ModelError(.invalidPath, "a path needs at least one segment")
            }
            guard Set(segments).count == segments.count else {
                throw ModelError(.invalidPath, "a segment appears twice in the path")
            }
            var ends: [(start: ID, end: ID)] = []
            for s in segments {
                guard let e = endpoints(s) else {
                    throw ModelError(.invalidPath, "segment #\(s) is not a line or arc")
                }
                ends.append(e)
            }
            if segments.count == 1 {
                if isClosed {
                    throw ModelError(.invalidPath, "a closed path needs at least 2 segments")
                }
                return [Step(segment: segments[0], forward: true, from: ends[0].start, to: ends[0].end)]
            }

            let first = ends[0], second = ends[1]
            let exit: ID
            if first.end == second.start || first.end == second.end {
                exit = first.end
            } else if first.start == second.start || first.start == second.end {
                exit = first.start
            } else {
                throw ModelError(.invalidPath,
                                 "segment #\(segments[0]) does not connect to segment #\(segments[1])")
            }
            let entry = exit == first.end ? first.start : first.end
            var steps = [Step(segment: segments[0], forward: exit == first.end, from: entry, to: exit)]
            var current = exit

            for i in 1..<segments.count {
                let e = ends[i]
                if current == e.start {
                    steps.append(Step(segment: segments[i], forward: true, from: e.start, to: e.end))
                    current = e.end
                } else if current == e.end {
                    steps.append(Step(segment: segments[i], forward: false, from: e.end, to: e.start))
                    current = e.start
                } else {
                    throw ModelError(.invalidPath,
                                     "segment #\(segments[i]) does not connect to segment #\(segments[i - 1])")
                }
            }

            if isClosed {
                guard current == entry else {
                    throw ModelError(.invalidPath, "closed path does not return to its start point")
                }
            } else if current == entry {
                throw ModelError(.invalidPath, "open path ends at its start point; mark it closed")
            }
            return steps
        }
    }
}
