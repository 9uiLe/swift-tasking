# 導入と運用

Tasking を導入する際は、所有者・受付方針・状態更新・終了処理を一組として設計する。
動作要件は [README](../README.md#導入)、厳密な公開契約は [アーキテクチャ](architecture.md) を参照する。

## 1. 標準機能で寿命が表せるか確認する

async 関数内の並行処理は `async let` / task group、表示や入力に連動する処理は `.task` / `.task(id:)` を使う。
単一の async 操作の多重呼び出しは、ViewModel の状態ガードで表せるか確認する。
同期イベントの外でハンドルを所有して終了を待つ必要があれば Store / Slot を選ぶ。
複数の async 入口で Action 単位の受付を共有する場合は Runner を選べる。

## 2. 所有者と実行場所を決める

Store と ViewModel は処理を管理・表示したい期間に合う所有者へ置く。
非 UI の差し替え可能な処理はサービスに Slot を置く。
通常は寿命ごとに Store を分ける。グループが必要なら、一括キャンセルの範囲を使う機能間で合意する。
配置例は [寿命と所有構成](lifetimes.md) に示す。

Store と Runner は MainActor に隔離される。重い同期処理は担当する actor や関数の隔離を見直す。
`await` だけでは実行場所は変わらない。Swift tools 6.0 の対応範囲を保ち、
`@concurrent` や default actor isolation などの採用には別途の互換性検証を行う。

## 3. ActionID と受付方針を定める

ActionID は同じ Store / Runner 内で共有される受付単位である。共有する場合は機能名や対象の識別子を含める。
ID や方針の呼び出し箇所が多ければ、機能専用の同期ハンドラへ集約する。

```swift
import Tasking

enum DownloadActions {
    static func download(_ documentID: String) -> ActionID {
        ActionID("documents.download.\(documentID)")
    }
}
```

Store の既定 `.ignoreNew` は、キャンセル済みも含めた未終了の実行を拒否する。
保存の実終了前に次の保存を始めないようにしたい場合は、この既定値を使う。
旧処理の終了を待たずすぐ次を始める必要がある場合は `.cancelExisting` を明示する。
スキップ理由は `.unfinished` / `.closed`。表示やログが必要なら受付結果を確認する。
Runner は `.ignoreNew` / `.allowConcurrent` を持ち、重複拒否は `.skipped(.inFlight)` で表す。

## 4. 業務状態とキャンセル協調を定義する

`Task.checkCancellation()` / `Task.isCancelled` と対応 API で、世代や表示状態を変える前・中断後・副作用の前などに終了を判断する。
キャンセル時に元の表示へ戻すか、結果を残すかを ViewModel の状態遷移として定義する。
重なる処理では、結果・エラー・後処理を世代で保護する。
大量の入力は開始前のデバウンスや集約を検討する。具体例は [利用レシピ](recipes.md) を参照する。

## 5. 終了処理と診断を接続する

再表示する画面のキャンセルには `cancelAll()`、所有者の終了には `cancelAndWaitForIdle()` を使う。
受理済みの自然完了を待つ場合は `close()` と `waitForIdle()` を組み合わせる。
待機側のキャンセルは処理へ伝播せず、待機も中断しない。終了しない処理を強制停止する機能はない。

Store の `onUnhandledError` へ、処理本体から漏れた元のエラーを受け取る診断を接続する。
業務上の回復と表示は処理本体で行い、通知先から所有者へ戻る参照は弱参照を使う。
通知先がない場合や Store 解放後の漏れは Debug でアサーション、Release では通知しない。
OS による停止を越える完遂には、要件に合うバックグラウンドタスクや転送 API を別途使う。

## 6. 機能として検証する

- 同じ要求の連続呼び出しが受付方針に従い、キャンセル直後も未終了の副作用を重ねない。
- 処理本体がキャンセルを観測し、実終了時に表示状態を復旧する。
- 古い処理の結果や後処理が新しい状態を上書きしない。
- 所有者の終了時は新規受付を止め、キャンセル済みを含む全処理の終了を待つ。
- 画面離脱後に継続する処理と、終了する処理を確認し、不要な参照を残さない。

業務結果は状態やイベント、タスクの終了は完了待ち API で確認する。
[コントリビューションガイド](../CONTRIBUTING.md) の検証を行い、大量の開始や照会には
[性能特性](performance.md) に沿って負荷・未終了数・MainActor の占有を測る。
配布は [リリース設計と運用](releasing.md) の準備・検証・公開手順に従う。
