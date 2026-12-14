import TaskingCore

/// MainActor 上の同期 UI コールバックから開始する非構造化タスクを所有する。
///
/// キャンセルすると直ちに追跡から外すが、タスクのハンドルは実際に終了するまで所有する。
/// 既定の受付方針は、キャンセル済みも含む同じ Action ID の未終了処理があれば新規要求を拒否する。
/// 実行状態の照会は同期的なスナップショットであり、監視可能な UI 状態ではない。
/// 読み込み状態や結果は ViewModel が所有する。処理から Store やその所有者を強参照してはならない。
///
/// 受付の判断と台帳の更新は中断しない一つの処理で行い、この型はタスクの生成とハンドルの保持を行う。
@MainActor
public final class ViewTaskStore {
    private var ledger = AdmissionLedger<ActionID, ActionRun, CancellationGroup?>()
    private var tasks = OwnedTasks<ActionRun>()
    private let onUnhandledError: (@MainActor (ActionRun, any Error) -> Void)?

    /// 処理の契約違反を受け取る任意の通知先を指定して Store を作成する。
    ///
    /// 業務上のエラーは処理の外に漏らさず、ViewModel の状態に変換する。
    /// 通知先には、送出された元のエラーを型を変えずに渡す。
    /// 通知先は、完了による追跡の除去より前に呼ばれる。キャンセル済みの実行は既に追跡対象外である。
    /// 通知先がなければ、漏れたエラーは Debug のアサーション対象になる。
    /// Store の解放後のエラーにも同じアサーションの扱いを適用する。
    /// Store は通知先を保持するため、Store の所有者は弱参照で捕捉する。
    public init(
        onUnhandledError: (@MainActor (ActionRun, any Error) -> Void)? = nil
    ) {
        self.onUnhandledError = onUnhandledError
    }

    deinit {
        tasks.cancelAll()
    }

    /// 重複ポリシーまたは受付の終端状態により拒否されなければ、処理を開始する。
    ///
    /// 処理を開始する前に実行を追跡に追加する。重要な中断点で `Task.checkCancellation()` を呼び、
    /// キャンセル要求に協調すること。`CancellationError` は通常の終了として扱う。
    /// 業務上のエラーは ViewModel で処理する。それ以外の漏れたエラーは通知先に報告するか、
    /// Debug のアサーション対象になる。
    @discardableResult
    public func start(
        id: ActionID,
        group: CancellationGroup? = nil,
        policy: TaskStartPolicy = .ignoreNew,
        priority: TaskPriority? = nil,
        operation: @escaping @MainActor @Sendable () async throws -> Void
    ) -> TaskStartOutcome {
        let run = ActionRun(actionID: id)
        let effect = ledger.start(
            scope: id,
            run: run,
            metadata: group,
            policy: admissionPolicy(policy)
        )
        switch effect {
        case .skipped(.closed):
            return .skipped(.closed)
        case .skipped(.unfinished):
            return .skipped(.unfinished)
        case .skipped(.inFlight):
            preconditionFailure("ViewTaskStore は、追跡中だけを理由にする拒否を使いません。")
        case .admitted(let admitted):
            for previous in admitted.superseded {
                tasks.cancel(previous)
            }
            let ownership = TaskOwnership()
            let context = ownership.inheritingCurrent
            // Store や通知先を強参照すると、deinit によるキャンセルが働かなくなるか、
            // Store の解放後も通知先の依存を保持してしまう。
            let handle = Task(priority: priority) { @MainActor [weak self] in
                await TaskOwnership.$current.withValue(context) {
                    defer { self?.finish(run) }
                    do {
                        try await operation()
                    } catch is CancellationError {
                        return
                    } catch {
                        if let observer = self?.onUnhandledError {
                            observer(run, error)
                        } else {
                            assertionFailure(
                                "ViewTaskStore の処理で未処理のエラーが発生しました: "
                                    + "\(String(reflecting: type(of: error))): \(error)"
                            )
                        }
                    }
                }
            }
            tasks.insert(handle, for: run, ownership: ownership)
            assertLedgerMatchesHandles()
            return .started(run)
        }
    }

    /// この Action ID の実行にキャンセルを要求し、直ちに追跡から外す。
    public func cancel(id: ActionID) {
        for run in ledger.untrack(scope: id) {
            tasks.cancel(run)
        }
    }

    /// 指定した1回の実行にキャンセルを要求し、直ちに追跡から外す。
    /// 終了済み・キャンセル済み・この Store に属さない実行には影響しない。
    public func cancel(_ run: ActionRun) {
        guard ledger.untrack(run) != nil else { return }
        tasks.cancel(run)
    }

    /// このグループの追跡中の実行にキャンセルを要求し、直ちに追跡から外す。
    /// ラベルのない実行は対象にならない。
    public func cancel(group: CancellationGroup) {
        for run in ledger.untrack(where: { $0 == .some(group) }) {
            tasks.cancel(run)
        }
    }

    /// 所有するすべてのタスクにキャンセルを要求し、追跡を空にする。受付は開いたままにする。
    public func cancelAll() {
        for run in ledger.untrackAll() {
            tasks.cancel(run)
        }
    }

    /// 既存の処理をキャンセルせずに、新しい開始要求の受付を終端状態へ移す。
    /// 繰り返し閉じても結果は変わらない。処理を完了させて終了するには、続けて `waitForIdle()` を使う。
    public func close() {
        ledger.close()
    }

    /// 受付を閉じ、所有するすべての処理にキャンセルを要求して、実際の終了を待つ。
    /// このメソッドの中断中も新しい実行は開始できない。閉鎖は終端状態である。
    public func cancelAndWaitForIdle() async {
        close()
        cancelAll()
        await waitForIdle()
    }

    /// キャンセル済みや待機中に受け付けた実行も含め、所有するすべてのタスクを待つ。
    ///
    /// 処理は自分を所有する Store の終了を待ってはならない。Debug ビルドではアサーションで検出する。
    /// Release ビルドでは継承された所有文脈を除き、ほかの処理を待つ。
    /// 呼び出し元をキャンセルしても、所有する処理をキャンセルしたり、この待機を中断したりしない。
    public func waitForIdle() async {
        let excluded = tasks.keysExcludedFromWait()
        while let handle = tasks.firstHandle(excluding: excluded) {
            await handle.value
        }
    }

    /// 指定した1回の実行を待つ。キャンセル済みでも終了まで所有している実行を含む。
    /// 終了済みか、この Store に属さない実行なら直ちに戻る。自己待機は構造化子タスク経由も含め、
    /// Debug ビルドではアサーションで検出し、Release ビルドでは直ちに戻る。
    /// 呼び出し元をキャンセルしても、対象の実行をキャンセルしたり、この待機を中断したりしない。
    public func awaitCompletion(of run: ActionRun) async {
        await tasks.handleToWait(for: run)?.value
    }

    /// この Action ID の実行をキャンセル対象として追跡しているかどうか。平均 O(1) で照会する。
    public func isTracked(id: ActionID) -> Bool {
        trackedCount(for: id) > 0
    }

    /// 指定した1回の実行をキャンセル対象として追跡しているかどうか。平均 O(1) で照会する。
    public func isTracked(_ run: ActionRun) -> Bool {
        ledger.isTracked(run)
    }

    /// このグループの実行を追跡しているかどうか。追跡中の実行数に比例する時間で照会する。
    public func isTracked(group: CancellationGroup) -> Bool {
        ledger.containsTracked { $0 == .some(group) }
    }

    /// この Action ID の追跡中の実行数。平均 O(1) で照会する。
    public func trackedCount(for id: ActionID) -> Int {
        ledger.trackedCount(in: id)
    }

    /// このグループの追跡中の実行数。追跡中の実行数に比例する時間で照会する。
    public func trackedCount(group: CancellationGroup) -> Int {
        ledger.trackedCount { $0 == .some(group) }
    }

    /// キャンセル済みも含む、所有する未終了タスクの総数。平均 O(1) で照会する。
    public var unfinishedCount: Int {
        ledger.ownedCount
    }

    /// この Action ID の未終了タスク数。キャンセルで減らず、処理の終了時に減る。
    /// 平均 O(1) で照会する。
    public func unfinishedCount(for id: ActionID) -> Int {
        ledger.ownedCount(in: id)
    }

    /// この Store が所有し、終了を確認していない実行かどうか。平均 O(1) で照会する。
    public func isUnfinished(_ run: ActionRun) -> Bool {
        ledger.isOwned(run)
    }

    private func admissionPolicy(_ policy: TaskStartPolicy) -> AdmissionPolicy {
        switch policy {
        case .ignoreNew:
            return .rejectWhileOwned
        case .cancelExisting:
            return .supersedeTracked
        case .allowConcurrent:
            return .admitAlongside
        }
    }

    private func finish(_ run: ActionRun) {
        ledger.finish(run)
        tasks.remove(run)
        assertLedgerMatchesHandles()
    }

    private func assertLedgerMatchesHandles() {
        assert(tasks.count == ledger.ownedCount, "所有台帳とタスクハンドルの件数が一致しません。")
        // 全キーの集合比較は件数に比例する。1万件の開始ごとに行うと二次時間になり、
        // スケールテストが制限時間を超える。件数の一致は毎回確認し、キーの一致は小さいときだけ確認する。
        if tasks.count <= 32 {
            assert(tasks.keys == ledger.ownedRuns, "所有台帳とタスクハンドルの実行が一致しません。")
        }
    }
}
