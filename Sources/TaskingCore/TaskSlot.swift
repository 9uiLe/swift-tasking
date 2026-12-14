/// 差し替えを受理したか、受付を閉じたために拒否したか。
public enum SlotRejection: Equatable, Sendable {
    /// 受付を閉じた後である。処理本体は呼ばない。
    case closed
}

/// `TaskSlot.replace` の受付結果。真偽値では、拒否の理由を後から増やしたときに利用側が気づけない。
public enum SlotAdmission: Equatable, Sendable {
    /// それまでアクティブだったタスクへキャンセルを要求し、新しいタスクを開始した。
    case accepted

    /// 処理本体を呼ばなかった。
    case rejected(SlotRejection)
}

/// UI の分離領域の外で、差し替え可能な非構造化タスクを所有する。
///
/// 差し替えとキャンセルでは協調キャンセルを要求する。差し替えた処理も終了まで所有するため、
/// `waitForIdle()` はその処理の終了も待つ。
/// 処理内から Slot の所有者を強参照しないこと。
/// アクティブなタスクは台帳の追跡、未終了のタスクは台帳の所有である。
public actor TaskSlot {
    private enum Scope: Hashable, Sendable {
        case only
    }

    private var ledger = AdmissionLedger<Scope, TaskOwnership, Void>()
    private var tasks = OwnedTasks<TaskOwnership>()

    public init() {}

    deinit {
        tasks.cancelAll()
    }

    /// アクティブなタスクをキャンセルして代わりのタスクを開始する。受付の閉鎖後は拒否する。
    ///
    /// 処理は `Task.isCancelled` など標準 Swift のキャンセル API で協調すること。
    /// 優先度は `Task` に渡し、`nil` なら呼び出し元の優先度を継承する。
    @discardableResult
    public func replace(
        priority: TaskPriority? = nil,
        operation: @escaping @Sendable () async -> Void
    ) -> SlotAdmission {
        let ownership = TaskOwnership()
        switch ledger.start(scope: .only, run: ownership, metadata: (), policy: .supersedeTracked) {
        case .skipped(.closed):
            return .rejected(.closed)
        case .skipped(.unfinished), .skipped(.inFlight):
            preconditionFailure("TaskSlot の差し替えは、未終了や実行中を理由に拒否しません。")
        case .admitted(let admitted):
            for previous in admitted.superseded {
                tasks.cancel(previous)
            }
            let context = ownership.inheritingCurrent
            // ここで Slot を保持すると、deinit によるキャンセルが働かなくなる。
            let handle = Task(priority: priority) { [weak self] in
                await TaskOwnership.$current.withValue(context) {
                    await operation()
                }
                await self?.finish(ownership)
            }
            tasks.insert(handle, for: ownership, ownership: ownership)
            assertLedgerMatchesHandles()
            return .accepted
        }
    }

    /// 既存の処理をキャンセルせずに、差し替えの受付を終端状態へ移す。
    /// 繰り返し閉じても結果は変わらない。処理を完了させて終了するには、続けて `waitForIdle()` を使う。
    public func close() {
        ledger.close()
    }

    /// アクティブなタスクに協調キャンセルを要求する。受付は開いたままにする。
    public func cancel() {
        for run in ledger.untrack(scope: .only) {
            tasks.cancel(run)
        }
    }

    /// 受付を閉じ、キャンセルを要求して、所有するすべての処理の終了を待つ。
    /// このメソッドの中断中も差し替えを開始できない。閉鎖は終端状態である。
    public func cancelAndWaitForIdle() async {
        close()
        cancel()
        await waitForIdle()
    }

    /// 待機中に受け付けた差し替えも含め、所有するすべてのタスクを待つ。
    ///
    /// 処理は自分を所有する Slot の終了を待ってはならない。Debug ビルドではアサーションで検出する。
    /// Release ビルドでは継承された所有文脈を除き、ほかの処理を待つ。
    /// 呼び出し元をキャンセルしても、所有する処理をキャンセルしたり、この待機を中断したりしない。
    public func waitForIdle() async {
        let excluded = tasks.keysExcludedFromWait()
        while let handle = tasks.firstHandle(excluding: excluded) {
            await handle.value
        }
    }

    private func finish(_ ownership: TaskOwnership) {
        ledger.finish(ownership)
        tasks.remove(ownership)
        assertLedgerMatchesHandles()
    }

    private func assertLedgerMatchesHandles() {
        assert(tasks.count == ledger.ownedCount, "所有台帳とタスクハンドルの件数が一致しません。")
        if tasks.count <= 32 {
            assert(tasks.keys == ledger.ownedRuns, "所有台帳とタスクハンドルの実行が一致しません。")
        }
    }
}
