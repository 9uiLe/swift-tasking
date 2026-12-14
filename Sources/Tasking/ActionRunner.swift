import TaskingCore

/// 呼び出し元の既存の async コンテキストで、Action ID ごとの重複受付を制御する。
///
/// タスクは作成・所有せず、キャンセル状態と送出されたエラーをそのまま処理へ渡す。
/// UI の読み込み状態や結果は呼び出し側が所有する。
/// 受付の判断と件数の更新は中断しない一つの処理で行い、この型は呼び出し元のタスクで処理本体を実行する。
@MainActor
public final class ActionRunner {
    private var ledger = AdmissionLedger<ActionID, Int, Void>()
    private var nextRun = 0

    public init() {}

    /// 重複方針に従って処理を実行し、受理した値と拒否を別のケースで返す。
    ///
    /// 拒否のときは処理本体を呼ばない。受理したあとは、成功・失敗・キャンセルのいずれでも
    /// 呼び出しが戻るときに追跡を外す。処理が送出したエラーは、`CancellationError` を含め変換せず再送出する。
    public func run<Success>(
        id: ActionID,
        policy: ActionDuplicatePolicy = .ignoreNew,
        operation: @MainActor () async throws -> Success
    ) async rethrows -> ActionRunResult<Success> {
        let run = nextRun
        switch ledger.start(scope: id, run: run, metadata: (), policy: admissionPolicy(policy)) {
        case .skipped(.inFlight):
            return .skipped(.inFlight)
        case .skipped(.closed), .skipped(.unfinished):
            preconditionFailure("ActionRunner は受付の閉鎖と、キャンセル後も残る所有を扱いません。")
        case .admitted:
            nextRun += 1
            defer { ledger.finish(run) }
            return .completed(try await operation())
        }
    }

    /// この Action ID で受け付けた処理が終了していないかどうか。平均 O(1) で照会する。
    /// 同期的なスナップショットであり、SwiftUI の再描画は起こさない。
    public func isTracked(id: ActionID) -> Bool {
        trackedCount(for: id) > 0
    }

    /// この Action ID で受け付けた未終了の処理数。平均 O(1) で照会する。
    /// 同期的なスナップショットであり、SwiftUI の再描画は起こさない。
    public func trackedCount(for id: ActionID) -> Int {
        ledger.trackedCount(in: id)
    }

    private func admissionPolicy(_ policy: ActionDuplicatePolicy) -> AdmissionPolicy {
        switch policy {
        case .ignoreNew:
            // 呼び出しが戻った時点で追跡も外れる。キャンセル済みの所有は残さない。
            return .rejectWhileTracked
        case .allowConcurrent:
            return .admitAlongside
        }
    }
}
