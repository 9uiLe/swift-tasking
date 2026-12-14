# 仕様の検査

この文書は、Tasking の「守らなければならない振る舞い」を、数式の知識なしで読めるように説明する。
各検査が何を保証するか、何を保証しないか、手元と CI でどう動かすかを書く。

設計の意図は [設計](design.md)、操作の契約は [アーキテクチャ](architecture.md) にある。

## たとえで言うと

台帳は、受付の窓口である。窓口は次のメモだけを持つ。

- 窓口が開いているか、閉じて二度と開かないか
- 今キャンセルを頼める実行（追跡）
- まだ終わっていない実行（所有）。キャンセルを頼んだあとも、終わるまではここにある

検査は、このメモの書き換え方が規則から外れないかを、プログラムで確かめる。
「保存ボタンを二度押したとき、古い保存が終わるまで次を拒否する」のような規則である。

Swift のタスクがどの CPU で走るかは、この検査の対象ではない。
対象は、窓口がメモをどう書き換えるかである。

## 保証の持ち主

一つの主張を、複数の検査が同時に「正解」にしない。食い違ったときに、どちらを直すか決まらなくなるためである。

| 主張 | 正解にする検査 | 確かめていないこと |
|---|---|---|
| 台帳の書き換えが、方針どおりで、状態の規則を破らない | TLA+ のモデルを TLC が全部調べる | Swift の `Task` がいつ走るか |
| Swift の `AdmissionLedger` が、その書き換えから外れない | `AdmissionLedgerTests` | タスクのキャンセルが処理本体に届くこと |
| キャンセルが処理に届き、待ちが実終了まで戻ること | Store と Slot の実行テスト | 台帳のすべての操作順 |
| データの競合がないこと | Swift 6 の並行性チェック | 業務の結果が正しいこと |
| 必須の検査項目が設定から消えていないこと | `scripts/check_spec_manifest.py` | 項目の中身が弱まっていないことは、TLC が中身を見て失敗する |

実行テストが台帳の全順序まで証明したことにはしない。
TLC が「キャンセルすると処理がすぐ止まる」と証明したことにもしない。キャンセルは依頼であり、止まり方は処理本体が決める。

## モデルが調べる規則

モデルは `Spec/TaskAdmission.tla` にある。TLC は、処理の種類2つ、同時に覚えられる実行3件までのすべての操作順を調べる。
それより多い件数は直接は調べない。同じ書き換え規則の繰り返しであり、長い列は Swift のランダムな操作列が補う。
ランダムな列は「よくある順番」を広く見るだけで、すべての順番の証明ではない。

三つの設定は、三つの入口に対応する。

| 設定 | 入口 | 許す受付の方針 |
|---|---|---|
| `Store.cfg` | `ViewTaskStore` | 未終了なら拒否、追跡中を外して即受理、重ねて受理。追跡を外す操作あり |
| `Slot.cfg` | `TaskSlot` | 追跡中を外して即受理だけ。追跡は範囲ごとに1件以下 |
| `Runner.cfg` | `ActionRunner` | 追跡中なら拒否、重ねて受理。追跡を外すだけの操作はなし |

### 状態がいつも守ること

これらは `INVARIANT` である。どの操作のあとでも成り立たなければならない。

| 名前 | 日常の言葉での保証 |
|---|---|
| `TypeOK` | 窓口のメモが、決めた形以外の値を持たない |
| `TrackedSubsetOfOwned` | キャンセルを頼める実行は、必ず「まだ終わっていない」側にも入っている。追跡だけが残って所有が消える、ということはない |
| `RunBelongsToOneScope` | 1回の実行は、一つの Action にしか属さない |
| `IssuedPartition` | 受理した実行は、まだ所有しているか、終わったと記録したかのどちらかである。キャンセルしただけでは「終わった」にならない |
| `IssuedArePrefix` | 実行の番号は 1 から順に、一度だけ発行する。同じ番号を再利用しない |
| `ClosedIsSticky` | 一度閉じたら、開いた状態に戻らない |
| `PolicyStep` | 直前の操作が、方針どおりの変化しかしない。拒否なのにメモが増える、終了なのに隣の実行まで消える、差し替えなのに古い実行の所有まで消える、といった変化は失敗になる |
| `SingleActiveWhenRequired` | Slot の設定では、追跡中の実行は1件以下である。差し替えで「今の処理」が二つにならない |
| `RunnerKeepsTrackedUntilFinish` | Runner の設定では、追跡と所有がずれない。呼び出しが戻るまで件数は残り、戻ったら両方から外れる |

### いつか終わると言えること

これは `PROPERTY` である。状態の写真ではなく、「このあとどうなるか」である。

| 名前 | 日常の言葉での保証 |
|---|---|
| `EventuallyIdleAfterClose` | 窓口を閉じたあと、残っている実行がそれぞれいつか終われば、所有は空になる。閉じたあとにも新しい実行が足され続ける、ということはモデル上起きない。実行が自分から終わらない場合は、待ちも終わらない。それは検査の失敗ではなく、協調しない処理の限界である |

仕事が残っていない終端では、これ以上の操作がない。TLC の設定 `CHECK_DEADLOCK FALSE` は、その「もうやることがない」状態を失敗にしない、という意味である。
閉じたのに所有が残ったまま動けなくなる場合は、上の「いつか空になる」が失敗する。

### 自分の終わりを待つ場合

`Spec/SelfWait.tla` は、別の小さなモデルである。

所有されている処理が、自分の終わりを待つと、その処理は待ちが戻るまで終われない。
モデルでは、待ちに入った実行を「終了できる実行」から外す。それでも待ちが戻るのは、待ちに入っていない残りが空になったときだけである。

| 名前 | 日常の言葉での保証 |
|---|---|
| `ReturnKeepsOwnership` | 待ちから戻る操作は、所有を減らさない。戻ったことと、処理が終わったことは別である |
| `ReturnOnlyWhenRemainderEmpty` | 戻ってよいのは、待つ側を除いた残りが空のときだけである |
| `FinishDropsOnlyThatRun` | 終了できるのは、待ちに入っていない実行だけである。外れるのもその1件だけである |
| `SelfWaitReturns` | 残っているのが待つ側だけになったら、その実行が終わらなくても待ちは戻る。戻る条件に自分を含めると、この性質は成り立たない |

このモデルは、待ちの途中で新しい実行を足さない。実物の `waitForIdle` は、待っている間に受理した実行も待つ。
「今残っている実行のうち、自分を除いたものが終われば戻れる」ことだけを、このモデルは保証する。
TaskLocal で自分を見つける実装が正しいことは、Store と Slot の実行テストが確かめる。

## 終わった順番は保証しない

モデルには「先に始めた実行が先に終わる」という規則がない。
TLC が成功しても、古い保存が新しい保存より先に終わる、とは読めない。
表示にどちらを採用するかは、利用側の世代で決める。

## 手元で動かす

Java 21 と、ネットワークで TLA+ のツールを一度取得できることが必要である。
リポジトリのルートで次を実行する。

```sh
scripts/run-specs.sh
```

スクリプトは `v1.7.4` の `tla2tools.jar` を `.build/` に置き、四つの設定を順に TLC へ渡す。
先に `scripts/check_spec_manifest.py` を実行し、`Spec/required.txt` に書いた項目がモデルと設定の両方に残っていることを確認する。

Swift の台帳テストは、パッケージのテストに含まれている。

```sh
swift test -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors
```

`AdmissionLedgerTests` が、名前の付いた例と、ランダムな操作列を実行する。
Release でも同じテストを実行する。デバッグ専用の `assert` だけに依存しない。

## 件数の上限がない証明

TLC は、範囲 2 つ、実行 3 件までのすべての操作順を調べる。
Lean 4 は同じ台帳の規則を、Action の数・実行の数・操作の長さに上限を置かず証明する。
Mathlib は使わない。証明に `sorry`、`admit`、`axiom` は置かない。

Lean が証明するのはモデルである。Swift の `AdmissionLedger` や `Task` がモデルどおりに動くことは、台帳テストと Store・Slot の実行テストが確かめる。
二つの検査は、同じ文を正解にしない。TLC の担当は「設定した上限の中のすべての順番」、Lean の担当は「その上限を外しても中心の規則が残ること」である。

| 定理 | 日常の言葉 | TLA+ で対応する項目 | Swift で観測するテスト |
|---|---|---|---|
| `ignoreNew_atMostOne` | `.ignoreNew` だけを使うと、同じ Action の未終了は同時に 1 件を超えない | `PolicyStep` の拒否（`Store.cfg` の `RejectWhileOwned`） | `AdmissionLedgerTests.rejectWhileOwnedSeesCancelledRuns`、`ViewTaskStoreTests` の重複拒否 |
| `closed_rejects_admission` | 閉じたあとの開始は台帳を変えない | `ClosedIsSticky` と `rejectClosed` | `AdmissionLedgerTests.closedAdmissionDoesNotRecordTheRun` |
| `cancelAndWaitForIdle_ends_empty` | 閉じ、追跡を外し、残っている実行を順に終了すると未終了は空になる。件数の上限はない | `EventuallyIdleAfterClose` | `ViewTaskStoreTests` と `TaskSlotTests` の `cancelAndWaitForIdle` |
| `tracked_subset_unfinished` | 追跡の印が付いている実行は、未終了でもある | `TrackedSubsetOfOwned` | `cancelledWorkIsUntrackedButOwnedUntilTermination`。キャンセル後は追跡が外れ、所有は残る |
| `mismatching_run_has_no_effect` | Action と実行番号の組が台帳になければ、キャンセルも終了も何もしない | 実行は範囲と番号で一意（`RunBelongsToOneScope`） | `ViewTaskStoreTests.runIdentityIncludesActionID` |
| `one_action_per_run` | 実行番号が台帳の中で重複していなければ、別の Action からはその番号を所有できない | `RunBelongsToOneScope` | 同上。別 Action の同じ `ActionRunID` は未終了にならない |
| `finish_drops_only_that_pair` | 終了は、指定した組だけを所有から外す | `PolicyStep` の `finish` | `AdmissionLedgerTests.finishRemovesOnlyTheFinishedRun` |
| `cancelExisting_keeps_previous_owned` | 差し替えは、前の実行の所有を残す | `PolicyStep` の `supersede` | `AdmissionLedgerTests.supersedeDropsTrackingAndKeepsOwnership` |
| `closed_is_sticky` | 一度閉じると開かず、閉じた印は履歴と一致する | `ClosedIsSticky` | `closedAdmissionDoesNotRecordTheRun` の再閉じ |
| `self_wait_returns` | 残っている実行がすべて待つ側なら、その実行が終わらなくても待ちは戻る | `SelfWaitReturns` | `TaskSlotTests.selfWaitExcludesCurrentStructuredContext`、`ViewTaskStoreTests.selfWaitFromStructuredChildReturnsInRelease` |
| `return_keeps_ownership` | 待ちから戻っても所有は減らない | `ReturnKeepsOwnership` | 同上。戻ることと、処理が終わることは別である |
| `return_only_when_remainder_empty` | 戻ってよいのは、待つ側を除いた残りが空のときだけ | `ReturnOnlyWhenRemainderEmpty` | `TaskSlotTests.selfWaitStillWaitsForSupersededWork` |
| `finish_drops_only_that_run` | 終了できるのは待ちに入っていない実行だけで、外れるのもその 1 件 | `FinishDropsOnlyThatRun` | 自己待機のテストが、待つ側を終了扱いにしないこと |

`IssuedArePrefix`（発行した番号が欠番なく並ぶこと）は、この Lean の定理には含めていない。
番号の発行が単調であることはモデルの `nextID` の更新として書き、有限のすべての順番は TLC の `IssuedArePrefix` が調べる。

手元では `proofs/` で `lake build` を実行する。ツールチェーンは `proofs/lean-toolchain` に固定してある。

## CI

GitHub Actions の `Formal spec checks` が、PR と `master` への push ごとに `scripts/run-specs.sh` を Ubuntu 上で実行する。
`Lean proofs` が同じ契機で `proofs/` を検査する。
Swift のパッケージテスト、Release、Thread Sanitizer、iOS 向けビルド、プロトタイプは、従来どおり `Swift package checks` が macOS で実行する。

## 変えるとき

受付の意味を変える場合は、次を同じ変更に含める。

- `AdmissionLedger` の書き換え
- `Spec/TaskAdmission.tla` または `Spec/SelfWait.tla`
- `proofs/` のモデルと定理
- `Spec/required.txt` と、対応する `.cfg`。項目を消して検査を通してはならない
- `AdmissionLedgerTests` と、観測できる振る舞いのテスト
- この文書と [アーキテクチャ](architecture.md)

項目の名前だけ残して中身を弱めると、TLC がその項目で失敗する。
名前ごと消すと、`check_spec_manifest.py` が失敗する。
Swift だけを変えてモデルを残すと、台帳テストか、モデルと実装の対応を読むレビューで見つかる。
モデルだけを実装に合わせて緩めても、残っている不変条件が破れていれば TLC が失敗する。
