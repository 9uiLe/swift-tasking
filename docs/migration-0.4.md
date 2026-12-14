# 0.3.0 から 0.4.0 への移行

日本語 | [English](migration-0.4.en.md)

0.4.0 は 0.3.0 から破壊的に変わります。対応 OS と依存パッケージは変えていません。
置き換えは次のとおりです。完了したあとは、標準の `Task.checkCancellation()` と `Task.isCancelled` だけを使います。

## キャンセル引数を外す

`CancellationContext` は削除しました。処理本体は引数を受け取らず、実行中のタスクの標準 API を呼びます。

```swift
// 0.3.0
store.start(id: "save", lifetime: .screenBound) { cancellation in
    try cancellation.check()
    try await viewModel.save(cancellation)
}

// 0.4.0
store.start(id: "save") {
    try Task.checkCancellation()
    try await viewModel.save()
}
```

`TaskSlot.replace` と `ActionRunner.run` の処理本体も同じです。`cancellation.isCancelled` は `Task.isCancelled` に、`try cancellation.check()` は `try Task.checkCancellation()` に置き換えます。

## 寿命ラベルをグループに変える

`ActionLifetime` と組込みの `.screenBound`、`.sceneBound`、`.appBound` は削除しました。
画面が消えたときに全部止めるなら、Store をその画面が持ち、`onDisappear` で `cancelAll()` を呼びます。
同じ Store の一部だけ選ぶ必要があるときだけ、`CancellationGroup` を渡します。

```swift
// 0.3.0
store.start(id: "download", lifetime: .screenBound) { _ in
    try await download()
}
store.cancel(lifetime: .screenBound)
store.isRunning(lifetime: .screenBound)
store.runningCount(lifetime: .screenBound)

// 0.4.0
store.start(id: "download", group: "downloads") {
    try await download()
}
store.cancel(group: "downloads")
store.isTracked(group: "downloads")
store.trackedCount(group: "downloads")
```

`group:` の既定値は `nil` です。ラベルのない実行は `cancel(group:)` の対象になりません。

## 追跡と未終了を分ける

`isRunning` は `isTracked`、`runningCount` は `trackedCount` です。Store と Runner の両方です。
キャンセルすると追跡からは直ちに外れますが、処理が終わるまで所有は残ります。

```swift
// 0.3.0
store.isRunning(id: "save")
store.isRunning(run)
store.runningCount(for: "save")
runner.isRunning(id: "refresh")
runner.runningCount(for: "refresh")

// 0.4.0
store.isTracked(id: "save")
store.isTracked(run)
store.trackedCount(for: "save")
store.isUnfinished(run)
store.unfinishedCount(for: "save")
store.unfinishedCount
runner.isTracked(id: "refresh")
runner.trackedCount(for: "refresh")
```

既定の `.ignoreNew` は、キャンセル済みでも同じ Action ID の未終了処理があれば次の `start` を拒否します。
拒否理由は `.skipped(.unfinished)` です。古い処理の終わりを待たずに新しい処理を始めるときは `.cancelExisting` を渡します。
受付を閉じたあとは `.skipped(.closed)` です。`ActionSkipReason` は削除しました。

```swift
// 0.3.0
switch store.start(id: "save", lifetime: .screenBound, operation: work) {
case .started(let run):
    break
case .skipped(.alreadyRunning):
    break
}

// 0.4.0
switch store.start(id: "save", operation: work) {
case .started(let run):
    break
case .skipped(.unfinished):
    break
case .skipped(.closed):
    break
}
```

`ActionRun` は `start` が返した値だけを使います。`ActionRun(actionID:)` では作れません。

受付を閉じる `close()` と、閉じてキャンセルしてから待つ `cancelAndWaitForIdle()` を Store に追加しました。
Slot には 0.3.0 から同じ名前のメソッドがあります。

## Runner の結果を組み直す

`ActionDescriptor`、`ActionOutcome`、`ActionFailure`、`onStart`、`rejectWhileRunning` は削除しました。
`run` は呼び出し元のタスクで実行し、エラーはそのまま送出します。重複で呼ばなかったときは `.skipped(.inFlight)` です。

```swift
// 0.3.0
let outcome = await runner.run(ActionDescriptor(id: "refresh")) { cancellation in
    try cancellation.check()
    return try await service.fetch()
}
switch outcome {
case .succeeded(let value):
    show(value)
case .cancelled:
    break
case .skipped(.alreadyRunning):
    break
case .failed(let failure):
    show(failure.message)
}

// 0.4.0
do {
    switch try await runner.run(id: "refresh", operation: {
        try Task.checkCancellation()
        return try await service.fetch()
    }) {
    case .completed(let value):
        show(value)
    case .skipped(.inFlight):
        break
    }
} catch is CancellationError {
    // 呼び出し元で表示を確定する。
} catch {
    show(String(describing: error))
}
```

成功値が `Optional` でも、拒否は `.skipped(.inFlight)`、受理した `nil` は `.completed(.none)` です。

## Slot の差し替え結果を変える

```swift
// 0.3.0
let accepted = await slot.replace { cancellation in
    try? cancellation.check()
    await refresh()
}
if !accepted {
    // 受付は閉じている。
}

// 0.4.0
switch await slot.replace(operation: {
    try? Task.checkCancellation()
    await refresh()
}) {
case .accepted:
    break
case .rejected(.closed):
    break
}
```

## 未処理エラーの型を保つ

`onUnhandledError` は型を消した `ActionFailure` ではなく、処理本体が投げた `any Error` を渡します。

```swift
// 0.3.0
let store = ViewTaskStore { _, failure in
    log(failure.typeName, failure.message)
}

// 0.4.0
let store = ViewTaskStore { _, error in
    log(String(reflecting: type(of: error)), String(describing: error))
}
```
