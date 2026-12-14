/// `ActionRunner` が処理本体を呼ばなかった理由。
public enum ActionRunSkip: Equatable, Sendable {
    /// 同じ Action ID の処理が、まだ呼び出し元へ戻っていない。
    case inFlight
}

/// `ActionRunner` が処理を受理したか、方針により拒否したか。
///
/// 受理した成功値が `Optional` でも、拒否とは別のケースである。
/// エラーと `CancellationError` は結果に包まず、そのまま送出する。
/// 成功値は呼び出し元のタスクへ戻すだけで、別のタスクへ送らない。`Sendable` は成功値が送れるときだけ付く。
public enum ActionRunResult<Success> {
    /// 処理を受理し、処理本体が返した値。
    case completed(Success)

    /// 処理本体を呼ばなかった。
    case skipped(ActionRunSkip)
}

extension ActionRunResult: Equatable where Success: Equatable {}

extension ActionRunResult: Sendable where Success: Sendable {}
