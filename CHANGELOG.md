# 変更履歴

各リリースの API に関する変更を記録します。
設計全体と利用時の契約は [ドキュメントガイド](docs/README.md) を参照してください。

## [Unreleased]

## [0.4.0] - 2026-12-14

0.3.0 からの置き換えは [移行ガイド](https://github.com/9uiLe/swift-tasking/blob/0.4.0/docs/migration-0.4.md)（[English](https://github.com/9uiLe/swift-tasking/blob/0.4.0/docs/migration-0.4.en.md)）に before / after を示す。

### 追加

- `ViewTaskStore.close()` は、受け付け済みの処理をキャンセルせずに、受付を終端状態へ移す。
- `ViewTaskStore.cancelAndWaitForIdle()` は受付を閉じ、キャンセルを要求して、所有するすべてのタスクの終了を待つ。
- キャンセル済みも含む未終了の照会 `unfinishedCount`、`unfinishedCount(for:)`、`isUnfinished(_:)` を追加する。
- 受付の拒否理由 `TaskStartSkipReason`（`.unfinished` と `.closed`）を追加する。
- `ActionRunResult` と `ActionRunSkip.inFlight` を追加する。Runner の受理と拒否を別のケースで返す。
- `SlotAdmission` と `SlotRejection.closed` を追加する。Slot の差し替え結果を返す。
- 任意の文字列ラベル `CancellationGroup` を追加する。同じ Store 内の追跡中の実行をまとめて選ぶ。
- 所有者の認証によるリリースコマンドを追加する。バージョン付き文書の準備、ソースコミットと CI の検証、
  注釈付きタグと変更不能な GitHub Release の公開に対応する。
- `Benchmarks/` の独立した Release ベンチマークで操作コストを測定する。
  [性能特性](https://github.com/9uiLe/swift-tasking/blob/0.4.0/docs/performance.md) に条件と結果を記録する。
- 受付台帳の遷移を `Spec/TaskAdmission.tla` と `Spec/SelfWait.tla` で表し、TLC と台帳テストを CI で実行する。
  読み方は [仕様の検査](https://github.com/9uiLe/swift-tasking/blob/0.4.0/docs/specs.md) にある。
- README・コントリビューションガイド・セキュリティポリシーに英語版を用意する。
- 寿命の種類ごとに、保証することと保証しないことを [問題](https://github.com/9uiLe/swift-tasking/blob/0.4.0/docs/problem.md) にまとめた。
- 受付台帳の中心的な規則を、件数の上限なしに Lean 4 で証明する。読み方は [仕様の検査](https://github.com/9uiLe/swift-tasking/blob/0.4.0/docs/specs.md)。

### 変更

- **破壊的変更:** `CancellationContext` を削除する。Store・Runner・Slot の処理本体は引数なしにし、
  `Task.checkCancellation()` / `Task.isCancelled` を使う。
- **破壊的変更:** `ActionLifetime` と組込みの `screenBound` / `sceneBound` / `appBound` を削除する。
  `lifetime:`、`cancel(lifetime:)`、`isRunning(lifetime:)`、`runningCount(lifetime:)` は
  `CancellationGroup` の `group:`、`cancel(group:)`、`isTracked(group:)`、`trackedCount(group:)` に置き換える。
  通常は所有者ごとに Store を分け、終了時に `cancelAll()` を呼ぶ。
- **破壊的変更:** `isRunning` / `runningCount` を `isTracked` / `trackedCount` に改名する。
  Store の既定 `.ignoreNew` は、追跡中だけでなく、キャンセル済みも含む同じ ActionID の未終了処理を拒否する。
  拒否理由 `.alreadyRunning` は `.unfinished` になる。実終了を待たず差し替えるときは `.cancelExisting` を明示する。
- **破壊的変更:** `ActionRunner.run` は `ActionDescriptor` と `onStart` を受け取らず、
  `run(id:policy:operation:) async rethrows -> ActionRunResult<Success>` になる。
  拒否は `.skipped(.inFlight)`、受理した値は `.completed(value)`。エラーと `CancellationError` はそのまま送出する。
  `ActionDescriptor`、`ActionOutcome`、`ActionSkipReason`、`ActionFailure`、
  非推奨の `ActionDuplicatePolicy.rejectWhileRunning` を削除する。成功値の `Sendable` 制約は不要になる。
- **破壊的変更:** `TaskSlot.replace` の処理本体から `CancellationContext` を外し、戻り値を `Bool` から `SlotAdmission` にする。
  受理は `.accepted`、閉鎖後は `.rejected(.closed)`。
- **破壊的変更:** `ActionRun` をパッケージの外から組み立てられないようにする。
  キャンセルと終了待ちには、`start` が `.started` で返した値を使う。
- **破壊的変更:** `ViewTaskStore` の `onUnhandledError` は `ActionFailure` の代わりに元の `any Error` を渡す。
- 受付の判断と、追跡・所有の更新を内部の台帳に集約する。Store、Runner、Slot はタスクの作成と実行を担当する。
- 文書とコメントの第一言語を日本語にする。検索例は標準 `.task(id:)` を使い、課金情報の例は通常の async と状態ガードを使う。

### 修正

- 個別の実行の照会・キャンセル・完了待ちは、ActionID と ActionRunID の両方の一致を要求する。
  ActionID が異なる実行の指定は影響を与えない。
- プロトタイプの結果反映と後処理は実行の世代に従う。キャンセル時は読み込み状態を復元し、
  業務上の失敗は機能ごとの処理内部で扱う。

## [0.3.0] - 2026-07-15

### 追加

- 受付の閉鎖と終了待ちのため、`TaskSlot.close()` と `cancelAndWaitForIdle()` を追加。
- タスクの実際の終了を待つ `ViewTaskStore.awaitCompletion(of:)` と `waitForIdle()` を追加。
- Release ビルドでも処理の外へ漏れたエラーを報告する `ViewTaskStore(onUnhandledError:)` を追加。

### 変更

- `TaskSlot.replace` は `@discardableResult Bool` を返す。`false` は Slot の受付が閉じていることを表す。
- `ViewTaskStore` はキャンセル済みタスクのハンドルも終了まで所有する。
  キャンセル時は `isRunning` と `runningCount` が照会する追跡から実行を直ちに除く。
- 両方の重複ポリシー型で `.ignoreNew` を使い、同じ Action ID の実行を追跡中なら要求をスキップする。
- `ActionRunner.run` の同期コールバック `onStart` を `@MainActor` として宣言。

### 非推奨

- `ActionDuplicatePolicy.rejectWhileRunning` は `.ignoreNew` の非推奨エイリアス。
  値の構築と網羅的な switch には `.ignoreNew` を使う。静的なエイリアスは enum の網羅性検査に参加しない。

[Unreleased]: https://github.com/9uiLe/swift-tasking/compare/0.4.0...HEAD
[0.4.0]: https://github.com/9uiLe/swift-tasking/compare/0.3.0...0.4.0
[0.3.0]: https://github.com/9uiLe/swift-tasking/releases/tag/0.3.0
