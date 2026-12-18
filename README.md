# StratumCAD

Swift library for 2D geometry drawing and editing. See `specification.md`.

## Layout

| Module | Contents | Spec phase |
| --- | --- | --- |
| `CADGeometry` | `CAD` namespace, tolerances, `SIMD2<Double>` helpers, angles, `Primitive` (bounds, length, nearest point) | 0, 1.5, 6.1 |
| `CADModel` | IDs, document, tables, entities, constraints, parameters, operations, transactions, `DocumentStore` actor (undo, redo, snapshots, notices) | 0.3, 1, 2.1 to 2.3 |
| `CADSolver` | `ConstraintSolver` protocol | S, 9 |
| `CADJSON` | Native file reader and writer | 2.4 to 2.6 |
| `CADCommands` | Command parser, `CADCommand` protocol and registry, `CADSession` (`execute`, `preview`, `spec(for:)`), transcripts | 3 onwards |
| `StratumCAD` | Umbrella that re-exports all of the above | |

The library uses only Swift, Foundation and stdlib `SIMD2<Double>` (no `import simd`), so it builds on Linux.

Progress: Phase 0 (foundations) and Phase 1 (data model) are implemented with tests (✅). Phases 2 and 3 (changes, undo, JSON file, command language, `CADSession`) are implemented without tests (🟡). See `specification.md`.

Run tests with `swift test`.
