import CoreGraphics

/// Which window is paired with which. A window belongs to at most one pair.
struct Pairing<ID: Hashable> {
    private var partners: [ID: ID] = [:]

    func partner(of id: ID) -> ID? { partners[id] }

    mutating func pair(_ a: ID, _ b: ID) {
        guard a != b else { return }
        unpair(a)
        unpair(b)
        partners[a] = b
        partners[b] = a
    }

    mutating func unpair(_ id: ID) {
        if let other = partners.removeValue(forKey: id) { partners[other] = nil }
    }

    /// Each pair once.
    var pairs: [(ID, ID)] {
        var seen = Set<ID>()
        return partners.compactMap { a, b in
            guard !seen.contains(a) else { return nil }
            seen.insert(b)
            return (a, b)
        }
    }
}

/// True when `a` and `b` sit side by side or stacked and together fill `area`, in any ratio.
/// Coordinates have a top-left origin. `tolerance` absorbs window margins and rounding.
func isSplit(_ a: CGRect, _ b: CGRect, in area: CGRect, tolerance: CGFloat = 10) -> Bool {
    func near(_ x: CGFloat, _ y: CGFloat) -> Bool { abs(x - y) <= tolerance }
    let (left, right) = a.minX <= b.minX ? (a, b) : (b, a)
    let sideBySide = near(left.minX, area.minX) && near(left.maxX, right.minX) && near(right.maxX, area.maxX)
        && [a, b].allSatisfy { near($0.minY, area.minY) && near($0.maxY, area.maxY) }
    let (top, bottom) = a.minY <= b.minY ? (a, b) : (b, a)
    let stacked = near(top.minY, area.minY) && near(top.maxY, bottom.minY) && near(bottom.maxY, area.maxY)
        && [a, b].allSatisfy { near($0.minX, area.minX) && near($0.maxX, area.maxX) }
    return sideBySide || stacked
}

/// True when `window` hides a real part of `target`. Slivers along the edges do not count, such as
/// the resize handle macOS (WindowManager) keeps over the seam between two tiled windows.
func covers(_ window: CGRect, _ target: CGRect) -> Bool {
    window.intersects(target.insetBy(dx: 10, dy: 10))
}

/// `all` with the windows in `recent` first, most recent first; the rest keep their order.
func byRecency<ID: Hashable>(_ all: [ID], recent: [ID]) -> [ID] {
    let present = Set(all), known = Set(recent)
    return recent.filter(present.contains) + all.filter { !known.contains($0) }
}

/// Switcher tiles: a pair is one tile, placed where its most recent window is, that window first.
func tiles<ID: Hashable>(_ ordered: [ID], pairing: Pairing<ID>) -> [[ID]] {
    let present = Set(ordered)
    var used = Set<ID>()
    return ordered.compactMap { id in
        guard !used.contains(id) else { return nil }
        guard let partner = pairing.partner(of: id), present.contains(partner) else { return [id] }
        used.insert(partner)
        return [id, partner]
    }
}
