import Foundation

/// ユーザー操作やライフサイクルイベントから始まる Action の種類を識別する安定した ID。
///
/// 複数の入口や機能で共有する ID は、機能ごとの名前空間に定数として宣言する。
public struct ActionID: Hashable, Sendable, RawRepresentable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: StringLiteralType) {
        rawValue = value
    }

    public var description: String {
        rawValue
    }
}

/// Action の1回の実行を識別する安定した ID。
public struct ActionRunID: Hashable, Sendable, RawRepresentable, CustomStringConvertible {
    public let rawValue: UUID

    public init(rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }

    public var description: String {
        rawValue.uuidString
    }
}

/// Store が受理した1回の実行。
///
/// 値を作れるのは Store だけである。照会・キャンセル・終了待ちには、
/// `TaskStartOutcome.started` が返した値を使う。別の識別子を組み立てても、
/// その Store が受理した実行にはならない。
public struct ActionRun: Hashable, Sendable {
    public let actionID: ActionID
    public let runID: ActionRunID

    package init(actionID: ActionID, runID: ActionRunID = ActionRunID()) {
        self.actionID = actionID
        self.runID = runID
    }
}
