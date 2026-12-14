import TaskingCore
import Testing

/// `AdmissionLedger` の観測できる受付規則。
///
/// 状態不変条件の名前は `Spec/TaskAdmission.tla` と揃える。
/// すべての割り込み順は TLC が調べ、ここは Swift の台帳がその規則から外れないことを調べる。
@Suite(.timeLimit(.minutes(1)))
struct AdmissionLedgerTests {
    @Test func closedAdmissionDoesNotRecordTheRun() {
        var ledger = AdmissionLedger<Int, Int, Int>()
        ledger.close()
        ledger.close()
        let effect = ledger.start(scope: 1, run: 1, metadata: 0, policy: .admitAlongside)
        #expect(effect == .skipped(.closed))
        #expect(ledger.ownedCount == 0)
        #expect(ledger.isClosed)
        #expect(ledger.invariantViolations().isEmpty)
    }

    @Test func rejectWhileOwnedSeesCancelledRuns() {
        var ledger = AdmissionLedger<Int, Int, Int>()
        let first = LedgerExamples.admit(&ledger, scope: 1, policy: .rejectWhileOwned)
        #expect(ledger.untrack(first) == 1)
        #expect(!ledger.isTracked(first))
        #expect(ledger.isOwned(first))
        let effect = ledger.start(scope: 1, run: 99, metadata: 1, policy: .rejectWhileOwned)
        #expect(effect == .skipped(.unfinished))
        #expect(!ledger.isOwned(99))
        #expect(ledger.ownedCount(in: 1) == 1)
    }

    @Test func rejectWhileTrackedAllowsAnOwnedRunThatIsNoLongerTracked() {
        var ledger = AdmissionLedger<Int, Int, Int>()
        let first = LedgerExamples.admit(&ledger, scope: 1, policy: .rejectWhileTracked)
        #expect(ledger.untrack(first) == 1)
        let second = LedgerExamples.admit(&ledger, scope: 1, policy: .rejectWhileTracked)
        #expect(ledger.isTracked(second))
        #expect(ledger.isOwned(first))
        #expect(ledger.trackedCount(in: 1) == 1)
        #expect(ledger.ownedCount(in: 1) == 2)
    }

    @Test func supersedeDropsTrackingAndKeepsOwnership() {
        var ledger = AdmissionLedger<Int, Int, Int>()
        let first = LedgerExamples.admit(&ledger, scope: 1, policy: .supersedeTracked)
        let other = LedgerExamples.admit(&ledger, scope: 2, policy: .supersedeTracked)
        guard case .admitted(let admitted) = ledger.start(scope: 1, run: 30, metadata: 1, policy: .supersedeTracked) else {
            Issue.record("差し替えが受理されませんでした。")
            return
        }
        #expect(admitted.superseded == [first])
        #expect(ledger.trackedRuns(in: 1) == [30])
        #expect(ledger.ownedRuns(in: 1) == [first, 30])
        #expect(ledger.trackedRuns(in: 2) == [other])
        #expect(ledger.isOwned(other))
        ledger.finish(first)
        #expect(ledger.trackedRuns(in: 1) == [30])
        #expect(ledger.ownedRuns(in: 1) == [30])
        #expect(ledger.invariantViolations().isEmpty)
    }

    @Test func finishRemovesOnlyTheFinishedRun() {
        var ledger = AdmissionLedger<Int, Int, Int>()
        let first = LedgerExamples.admit(&ledger, scope: 1, policy: .admitAlongside)
        let second = LedgerExamples.admit(&ledger, scope: 1, policy: .admitAlongside)
        ledger.finish(first)
        #expect(!ledger.isOwned(first))
        #expect(!ledger.isTracked(first))
        #expect(ledger.isTracked(second))
        #expect(ledger.ownedRuns(in: 1) == [second])
    }

    @Test func metadataSelectsOnlyMatchingTrackedRuns() {
        var ledger = AdmissionLedger<Int, Int, Int>()
        let labeled = LedgerExamples.admit(&ledger, scope: 1, policy: .admitAlongside, metadata: 7)
        let plain = LedgerExamples.admit(&ledger, scope: 1, policy: .admitAlongside, metadata: 0)
        let removed = ledger.untrack { $0 == 7 }
        #expect(removed == [labeled])
        #expect(!ledger.isTracked(labeled))
        #expect(ledger.isOwned(labeled))
        #expect(ledger.isTracked(plain))
        #expect(ledger.trackedCount { $0 == 7 } == 0)
        #expect(ledger.containsTracked { $0 == 0 })
    }

    @Test(arguments: 0..<24)
    func randomStoreStepsStayInsideTheInvariants(seed: Int) {
        var harness = Harness(seed: UInt64(seed), mode: .store)
        for _ in 0..<80 {
            harness.step()
        }
    }

    @Test(arguments: 0..<12)
    func randomReplacementStepsKeepASingleActiveRun(seed: Int) {
        var harness = Harness(seed: UInt64(seed), mode: .slot)
        for _ in 0..<60 {
            harness.step()
        }
    }

    @Test(arguments: 0..<12)
    func randomInFlightStepsKeepTrackingEqualToOwnership(seed: Int) {
        var harness = Harness(seed: UInt64(seed), mode: .runner)
        for _ in 0..<60 {
            harness.step()
        }
    }
}

private enum LedgerMode {
    case store
    case slot
    case runner

    var policies: [AdmissionPolicy] {
        switch self {
        case .store:
            [.rejectWhileOwned, .supersedeTracked, .admitAlongside]
        case .slot:
            [.supersedeTracked]
        case .runner:
            [.rejectWhileTracked, .admitAlongside]
        }
    }

    var allowsUntrack: Bool {
        self != .runner
    }
}

private struct Harness {
    var ledger = AdmissionLedger<Int, Int, Int>()
    var nextRun = 1
    var issued: Set<Int> = []
    var retired: Set<Int> = []
    var generator: SplitMix64
    var mode: LedgerMode

    init(seed: UInt64, mode: LedgerMode) {
        generator = SplitMix64(state: seed)
        self.mode = mode
    }

    mutating func step() {
        switch generator.nextInt(mode.allowsUntrack ? 6 : 3) {
        case 0:
            start()
        case 1:
            finishOne()
        case 2:
            close()
        case 3:
            untrackOne()
        case 4:
            untrackScope()
        default:
            untrackAll()
        }
        check()
    }

    mutating func start() {
        let scope = mode == .slot ? 0 : generator.nextInt(2)
        let policy = mode.policies[generator.nextInt(mode.policies.count)]
        let wasClosed = ledger.isClosed
        let ownedBefore = ledger.ownedRuns(in: scope)
        let trackedBefore = ledger.trackedRuns(in: scope)
        let allOwnedBefore = ledger.ownedRuns
        let run = nextRun
        let effect = ledger.start(scope: scope, run: run, metadata: scope, policy: policy)

        switch effect {
        case .skipped(let reason):
            #expect(ledger.ownedRuns == allOwnedBefore)
            #expect(ledger.trackedRuns(in: scope) == trackedBefore)
            if wasClosed {
                #expect(reason == .closed)
            } else if policy == .rejectWhileOwned, !ownedBefore.isEmpty {
                #expect(reason == .unfinished)
            } else if policy == .rejectWhileTracked, !trackedBefore.isEmpty {
                #expect(reason == .inFlight)
            } else {
                Issue.record("受理できる要求を拒否しました。scope=\(scope) policy=\(policy)")
            }
        case .admitted(let admitted):
            nextRun += 1
            issued.insert(run)
            #expect(!wasClosed)
            #expect(admitted.run == run)
            #expect(ledger.isOwned(run))
            #expect(ledger.isTracked(run))
            switch policy {
            case .supersedeTracked:
                #expect(Set(admitted.superseded) == trackedBefore)
                #expect(ledger.trackedRuns(in: scope) == [run])
                #expect(trackedBefore.isSubset(of: ledger.ownedRuns(in: scope)))
                #expect(ledger.ownedRuns(in: scope) == ownedBefore.union([run]))
            case .admitAlongside, .rejectWhileOwned, .rejectWhileTracked:
                #expect(admitted.superseded.isEmpty)
                #expect(ledger.trackedRuns(in: scope) == trackedBefore.union([run]))
                #expect(ledger.ownedRuns(in: scope) == ownedBefore.union([run]))
            }
        }
    }

    mutating func finishOne() {
        let owned = Array(ledger.ownedRuns)
        guard !owned.isEmpty else { return }
        let run = owned[generator.nextInt(owned.count)]
        let before = ledger.ownedRuns
        ledger.finish(run)
        retired.insert(run)
        #expect(ledger.ownedRuns == before.subtracting([run]))
        #expect(!ledger.isTracked(run))
        #expect(!ledger.isOwned(run))
    }

    mutating func close() {
        ledger.close()
        #expect(ledger.isClosed)
    }

    mutating func untrackOne() {
        let tracked = Array(ledger.ownedRuns.filter { ledger.isTracked($0) })
        guard let run = tracked[safe: generator.nextInt(max(tracked.count, 1))], !tracked.isEmpty else { return }
        let ownedBefore = ledger.ownedRuns
        #expect(ledger.untrack(run) != nil)
        #expect(!ledger.isTracked(run))
        #expect(ledger.ownedRuns == ownedBefore)
        #expect(ledger.isOwned(run))
    }

    mutating func untrackScope() {
        let scope = mode == .slot ? 0 : generator.nextInt(2)
        let beforeOwned = ledger.ownedRuns
        let beforeTracked = ledger.trackedRuns(in: scope)
        let removed = Set(ledger.untrack(scope: scope))
        #expect(removed == beforeTracked)
        #expect(ledger.trackedRuns(in: scope).isEmpty)
        #expect(ledger.ownedRuns == beforeOwned)
    }

    mutating func untrackAll() {
        let beforeOwned = ledger.ownedRuns
        let removed = Set(ledger.untrackAll())
        let stillTracked = ledger.ownedRuns.contains { ledger.isTracked($0) }
        #expect(!stillTracked)
        #expect(removed.isSubset(of: beforeOwned))
        #expect(ledger.ownedRuns == beforeOwned)
    }

    func check() {
        #expect(ledger.invariantViolations().isEmpty)
        #expect(ledger.ownedRuns == issued.subtracting(retired))
        #expect(retired.isDisjoint(with: ledger.ownedRuns))
        if mode == .slot {
            #expect(ledger.trackedCount(in: 0) <= 1)
        }
        if mode == .runner {
            #expect(ledger.ownedRuns == Set(ledger.ownedRuns.filter { ledger.isTracked($0) }))
        }
    }
}

private enum LedgerExamples {
    static func admit(
        _ ledger: inout AdmissionLedger<Int, Int, Int>,
        scope: Int,
        policy: AdmissionPolicy,
        metadata: Int = 1
    ) -> Int {
        let run = (ledger.ownedCount + 1) * 10 + scope
        guard case .admitted(let admitted) = ledger.start(scope: scope, run: run, metadata: metadata, policy: policy) else {
            preconditionFailure("例の受付が拒否されました。")
        }
        return admitted.run
    }
}

private struct SplitMix64 {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextInt(_ bound: Int) -> Int {
        precondition(bound > 0)
        return Int(next() % UInt64(bound))
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
