# Migrating from 0.3.0 to 0.4.0

[日本語](migration-0.4.md) | English

0.4.0 breaks source compatibility with 0.3.0. Supported platforms and package dependencies are unchanged.
After the replacements below, cancellation uses only `Task.checkCancellation()` and `Task.isCancelled`.

## Remove the cancellation argument

`CancellationContext` is removed. Operations take no argument and read the task that is running them.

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

The same change applies to the operations passed to `TaskSlot.replace` and `ActionRunner.run`. Replace `cancellation.isCancelled` with `Task.isCancelled`, and `try cancellation.check()` with `try Task.checkCancellation()`.

## Replace lifetime labels with a group

`ActionLifetime` and the built-in values `.screenBound`, `.sceneBound`, and `.appBound` are removed.
When a screen should stop all of its work, that screen owns the store and calls `cancelAll()` from `onDisappear`.
Pass a `CancellationGroup` only when one store must cancel a subset of its tracked runs.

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

`group:` defaults to `nil`. A run without a label is not selected by `cancel(group:)`.

## Separate tracking from unfinished work

`isRunning` is now `isTracked`, and `runningCount` is now `trackedCount`, on both the store and the runner.
Cancellation removes a run from tracking immediately. The store keeps owning it until the work finishes.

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

The default `.ignoreNew` skips the next `start` when the same Action ID still has unfinished work, including work that was already cancelled.
The skip reason is `.skipped(.unfinished)`. Pass `.cancelExisting` when the new work should start without waiting for the old work to finish.
After admission is closed, the result is `.skipped(.closed)`. `ActionSkipReason` is removed.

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

Use only the `ActionRun` returned by `start`. `ActionRun(actionID:)` cannot be constructed outside the package.

`close()` and `cancelAndWaitForIdle()` are new on `ViewTaskStore`. `TaskSlot` already had methods with those names in 0.3.0.

## Rebuild runner results

`ActionDescriptor`, `ActionOutcome`, `ActionFailure`, `onStart`, and `rejectWhileRunning` are removed.
`run` continues on the caller's task and rethrows errors. A duplicate that is not started is `.skipped(.inFlight)`.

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
    // Decide the cancellation presentation in the caller.
} catch {
    show(String(describing: error))
}
```

When the success value is itself `Optional`, rejection stays `.skipped(.inFlight)` and an accepted `nil` is `.completed(.none)`.

## Change the slot replacement result

```swift
// 0.3.0
let accepted = await slot.replace { cancellation in
    try? cancellation.check()
    await refresh()
}
if !accepted {
    // Admission is closed.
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

## Keep the unhandled error type

`onUnhandledError` receives the `any Error` thrown by the operation, not an `ActionFailure` that erased the type.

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
