import CoreGraphics
import Testing
@testable import TwinSnap

@Test func pairingIsMutual() {
    var p = Pairing<Int>()
    p.pair(1, 2)
    #expect(p.partner(of: 1) == 2)
    #expect(p.partner(of: 2) == 1)
    #expect(p.pairs.count == 1)
}

@Test func windowBelongsToOnePairOnly() {
    var p = Pairing<Int>()
    p.pair(1, 2)
    p.pair(3, 4)
    p.pair(2, 3)
    #expect(p.partner(of: 1) == nil)
    #expect(p.partner(of: 4) == nil)
    #expect(p.partner(of: 2) == 3)
    #expect(p.pairs.count == 1)
}

@Test func unpairRemovesBothSidesAndSelfPairIsIgnored() {
    var p = Pairing<Int>()
    p.pair(1, 1)
    #expect(p.pairs.isEmpty)
    p.pair(1, 2)
    p.unpair(2)
    #expect(p.partner(of: 1) == nil)
    #expect(p.pairs.isEmpty)
}

private let area = CGRect(x: 0, y: 25, width: 1000, height: 600)
private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: w, height: h)
}

@Test func detectsSplitsInAnyRatioAndOrder() {
    #expect(isSplit(rect(0, 25, 500, 600), rect(500, 25, 500, 600), in: area))
    #expect(isSplit(rect(700, 25, 300, 600), rect(0, 25, 700, 600), in: area))
    #expect(isSplit(rect(0, 325, 1000, 300), rect(0, 25, 1000, 300), in: area))
    // With window margins.
    #expect(isSplit(rect(8, 33, 488, 584), rect(504, 33, 488, 584), in: area))
}

@Test func rejectsNonSplits() {
    let left = rect(0, 25, 500, 600)
    #expect(!isSplit(left, rect(400, 25, 600, 600), in: area))  // overlap
    #expect(!isSplit(left, rect(500, 25, 300, 600), in: area))  // does not fill the width
    #expect(!isSplit(left, rect(500, 25, 500, 300), in: area))  // one is short
    #expect(!isSplit(area, area, in: area))                     // both maximised
    #expect(!isSplit(left, left, in: area))
}

@Test func tilingHandleOverTheSeamDoesNotCount() {
    // Frames measured on a real split: two windows and the macOS resize handle between them.
    let left = rect(1440, -150, 972, 1050), right = rect(2413, -150, 947, 1050)
    let handle = rect(2406, 349, 12, 52)
    #expect(!covers(handle, left))
    #expect(!covers(handle, right))
    #expect(covers(rect(1440, -150, 1920, 1050), right))
}

@Test func recentWindowsComeFirstAndClosedOnesDrop() {
    #expect(byRecency([1, 2, 3, 4], recent: [3, 9, 1]) == [3, 1, 2, 4])
}

@Test func aPairIsOneTile() {
    var p = Pairing<Int>()
    p.pair(2, 4)
    #expect(tiles([1, 4, 3, 2], pairing: p) == [[1], [4, 2], [3]])
    // A partner that is not listed (other Space) leaves a single tile.
    #expect(tiles([1, 4], pairing: p) == [[1], [4]])
}
