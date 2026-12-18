//
//  DemoInfo.swift
//  StratumCAD
//
//  Human-readable description of what a demo is doing and of the document it produced.
//  Shown by `DemoInfoOverlay` on top of the canvas.
//

import Foundation

struct DemoInfo: Equatable {

    struct Row: Equatable {
        let label: String
        let value: String

        init(_ label: String, _ value: String) {
            self.label = label
            self.value = value
        }
    }

    struct Block: Equatable {
        var title: String
        var rows: [Row]
    }

    var blocks: [Block]

    var isEmpty: Bool {
        blocks.isEmpty
    }

    init(blocks: [Block] = []) {
        self.blocks = blocks
    }

    /// One block that says what the demo shows.
    init(shows: String, commandCount: Int) {
        self.blocks = [
            Block(title: "Demo", rows: [Row("Commands", "\(commandCount)"), Row("Shows", shows)])
        ]
    }
}
