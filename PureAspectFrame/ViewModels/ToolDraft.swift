import Foundation

public nonisolated enum NewLayerKind: Equatable, Sendable {
    case border
    case info(InfoSlot? = nil)
    case split
}

public nonisolated enum ToolTarget: Equatable, Sendable {
    case new(NewLayerKind)
    case existing(LayerRef)
    case photo
}

public nonisolated struct ToolDraft: Equatable, Sendable {
    public var target: ToolTarget
    public var snapshot: EditSnapshot
    public var optionCheckpoint: EditSnapshot?

    public init(
        target: ToolTarget,
        snapshot: EditSnapshot,
        optionCheckpoint: EditSnapshot? = nil
    ) {
        self.target = target
        self.snapshot = snapshot
        self.optionCheckpoint = optionCheckpoint
    }
}
