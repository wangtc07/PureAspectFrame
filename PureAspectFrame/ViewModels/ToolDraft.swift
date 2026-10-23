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

    /// 目標槽還有資訊列時用它；搬移後舊槽已空、且畫上只剩一條時，改跟那一條。
    public nonisolated func resolvedInfoSlot(in occupied: some Sequence<InfoSlot>) -> InfoSlot? {
        let slots = Set(occupied)
        switch self {
        case .existing(.info(let slot)) where slots.contains(slot):
            return slot
        case .new(.info(let slot?)) where slots.contains(slot):
            return slot
        default:
            let present = InfoSlot.allCases.filter { slots.contains($0) }
            return present.count == 1 ? present[0] : nil
        }
    }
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
