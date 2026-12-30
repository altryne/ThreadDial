import Foundation

// T3 question answers and model picker rows share wraparound and the click-through outline.
struct ChoiceCursor {
    static func turn(_ delta: Int, from index: Int?, count: Int) -> Int? {
        guard count > 0, delta != 0 else { return nil }
        let start = index.flatMap { (0..<count).contains($0) ? $0 : nil } ?? (delta > 0 ? -1 : 0)
        return (start + delta % count + count) % count
    }
}

protocol RowHighlight {
    var index: Int { get }
    var count: Int { get }
    var visibleRect: CGRect? { get }
}
