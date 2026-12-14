/// 受付の競合方針。判断はこの列挙の分岐だけで決まり、呼び出し側は分岐を追加できない。
package enum AdmissionPolicy: Equatable, Sendable {
    /// 同じ範囲に所有中の実行があれば拒否する。キャンセル済みでも所有が残る間は拒否する。
    case rejectWhileOwned

    /// 同じ範囲で追跡中の実行を追跡から外して受理する。外した実行の所有は残す。
    case supersedeTracked

    /// 同じ範囲の既存の実行と並べて受理する。
    case admitAlongside

    /// 同じ範囲で追跡中の実行があれば拒否する。所有が残っていても、追跡が空なら受理する。
    case rejectWhileTracked
}

/// 処理本体を呼ばずに受付を返した理由。
package enum AdmissionSkip: Equatable, Sendable {
    case closed
    case unfinished
    case inFlight
}

/// 受理した実行と、追跡を外して協調キャンセルの対象にする実行。
package struct AdmittedWork<Run: Hashable & Sendable>: Equatable, Sendable {
    package var run: Run
    package var superseded: [Run]
}

/// 受付の判断。受理と拒否は別のケースであり、成功値や真偽値には畳まない。
package enum AdmissionEffect<Run: Hashable & Sendable>: Equatable, Sendable {
    case admitted(AdmittedWork<Run>)
    case skipped(AdmissionSkip)
}

/// 受付・追跡・所有の台帳。
///
/// 状態を変えるのはこの型のメソッドだけである。メソッドは中断しない。
/// タスクの生成や `await` をここへ置くと、判断と確保の間に別の操作が入り、
/// 追跡と所有が仕様とずれたまま観測される。
package struct AdmissionLedger<
    Scope: Hashable & Sendable,
    Run: Hashable & Sendable,
    Metadata: Sendable
>: Sendable {
    private var closed = false
    private var tracked: [Scope: [Run: Metadata]] = [:]
    private var owned: [Scope: Set<Run>] = [:]
    private var scopeOfRun: [Run: Scope] = [:]

    package init() {}

    package var isClosed: Bool { closed }

    package var ownedCount: Int { scopeOfRun.count }

    package var ownedRuns: Set<Run> { Set(scopeOfRun.keys) }

    package mutating func close() {
        closed = true
    }

    package func ownedCount(in scope: Scope) -> Int {
        owned[scope]?.count ?? 0
    }

    package func trackedCount(in scope: Scope) -> Int {
        tracked[scope]?.count ?? 0
    }

    package func isTracked(_ run: Run) -> Bool {
        guard let scope = scopeOfRun[run] else { return false }
        return tracked[scope]?[run] != nil
    }

    package func isOwned(_ run: Run) -> Bool {
        scopeOfRun[run] != nil
    }

    package func ownedRuns(in scope: Scope) -> Set<Run> {
        owned[scope] ?? []
    }

    package func trackedRuns(in scope: Scope) -> Set<Run> {
        guard let runs = tracked[scope] else { return [] }
        return Set(runs.keys)
    }

    package func containsTracked(where predicate: (Metadata) -> Bool) -> Bool {
        tracked.values.contains { runs in
            runs.values.contains(where: predicate)
        }
    }

    package func trackedCount(where predicate: (Metadata) -> Bool) -> Int {
        tracked.values.reduce(0) { count, runs in
            count + runs.values.count(where: predicate)
        }
    }

    /// 方針に従って受理または拒否し、受理したときだけ追跡と所有へ加える。
    ///
    /// 閉鎖の判定、競合の判定、台帳への追加は一つの呼び出しで終わる。
    /// 拒否した要求は `run` を台帳へ残さない。
    package mutating func start(
        scope: Scope,
        run: Run,
        metadata: Metadata,
        policy: AdmissionPolicy
    ) -> AdmissionEffect<Run> {
        guard !closed else { return .skipped(.closed) }
        precondition(scopeOfRun[run] == nil, "同じ実行識別子を二度受付できません。")

        switch policy {
        case .rejectWhileOwned where owned[scope]?.isEmpty == false:
            return .skipped(.unfinished)
        case .rejectWhileTracked where tracked[scope]?.isEmpty == false:
            return .skipped(.inFlight)
        case .supersedeTracked:
            let superseded = tracked[scope].map { Array($0.keys) } ?? []
            tracked[scope] = [run: metadata]
            insertOwned(scope, run)
            assertInvariants()
            return .admitted(AdmittedWork(run: run, superseded: superseded))
        case .rejectWhileOwned, .rejectWhileTracked, .admitAlongside:
            var runs = tracked[scope] ?? [:]
            runs[run] = metadata
            tracked[scope] = runs
            insertOwned(scope, run)
            assertInvariants()
            return .admitted(AdmittedWork(run: run, superseded: []))
        }
    }

    /// 追跡だけを外す。所有は残る。追跡していない実行では `nil`。
    @discardableResult
    package mutating func untrack(_ run: Run) -> Metadata? {
        guard let scope = scopeOfRun[run], let metadata = tracked[scope]?.removeValue(forKey: run) else {
            return nil
        }
        if tracked[scope]?.isEmpty == true {
            tracked[scope] = nil
        }
        assertInvariants()
        return metadata
    }

    /// この範囲の追跡をすべて外し、外した実行を返す。所有は残る。
    package mutating func untrack(scope: Scope) -> [Run] {
        guard let runs = tracked.removeValue(forKey: scope) else { return [] }
        assertInvariants()
        return Array(runs.keys)
    }

    /// 追跡を空にする。所有は残る。
    package mutating func untrackAll() -> [Run] {
        let runs = tracked.values.flatMap { Array($0.keys) }
        guard !runs.isEmpty else { return [] }
        tracked.removeAll()
        assertInvariants()
        return runs
    }

    /// メタデータが一致する追跡だけを外す。所有は残る。
    package mutating func untrack(where predicate: (Metadata) -> Bool) -> [Run] {
        var removed: [Run] = []
        for scope in Array(tracked.keys) {
            guard var runs = tracked[scope] else { continue }
            let matching = runs.filter { predicate($0.value) }.map(\.key)
            guard !matching.isEmpty else { continue }
            for run in matching {
                runs[run] = nil
                removed.append(run)
            }
            tracked[scope] = runs.isEmpty ? nil : runs
        }
        if !removed.isEmpty {
            assertInvariants()
        }
        return removed
    }

    /// この実行の追跡と所有を外す。他の実行は残す。
    package mutating func finish(_ run: Run) {
        guard let scope = scopeOfRun.removeValue(forKey: run) else {
            preconditionFailure("所有していない実行は終了できません。")
        }
        owned[scope]?.remove(run)
        if owned[scope]?.isEmpty == true {
            owned[scope] = nil
        }
        tracked[scope]?.removeValue(forKey: run)
        if tracked[scope]?.isEmpty == true {
            tracked[scope] = nil
        }
        assertInvariants()
    }

    /// 状態不変条件に反する名前を返す。名前は `Spec/TaskAdmission.tla` の不変条件と対応する。
    package func invariantViolations() -> [String] {
        var failures: [String] = []
        var seen: [Run: Scope] = [:]
        for (scope, runs) in owned {
            for run in runs {
                if seen[run] != nil {
                    failures.append("RunBelongsToOneScope")
                }
                seen[run] = scope
                if scopeOfRun[run] != scope {
                    failures.append("RunBelongsToOneScope")
                }
            }
        }
        if seen.count != scopeOfRun.count {
            failures.append("RunBelongsToOneScope")
        }
        for (run, scope) in scopeOfRun where owned[scope]?.contains(run) != true {
            failures.append("RunBelongsToOneScope")
        }
        for (scope, runs) in tracked {
            for run in runs.keys {
                if scopeOfRun[run] != scope || owned[scope]?.contains(run) != true {
                    failures.append("TrackedSubsetOfOwned")
                }
            }
        }
        return Array(Set(failures))
    }

    private mutating func insertOwned(_ scope: Scope, _ run: Run) {
        var runs = owned[scope] ?? []
        runs.insert(run)
        owned[scope] = runs
        scopeOfRun[run] = scope
    }

    private func assertInvariants() {
        // 全件走査は件数に比例する。開始のたびに行うと、大量の同時実行が二次時間になる。
        // 件数の少ない通常の操作では毎回確認し、多いときは台帳テストの不変条件に任せる。
        guard scopeOfRun.count <= 32 else { return }
        let failures = invariantViolations()
        assert(failures.isEmpty, "受付台帳の不変条件が破れました: \(failures.joined(separator: ", "))")
    }
}
