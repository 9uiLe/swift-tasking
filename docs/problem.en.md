# The problem

In Swift Concurrency it is hard to read, from the place a `Task` is created, how long that task lives.
Tasking makes the kind of lifetime a choice at implementation time, and fixes what that kind guarantees and what it does not.

Placement is described in [lifetimes](lifetimes.md). Machine-checked statements are explained in [spec checks](specs.md). Those documents are maintained in Japanese.

## The concrete pain

A `Task` created inside a button action does not keep its handle after the function returns.
The save continues after the screen goes away, and pressing the button again overlaps another save.
The lifetime is not visible at the call site.

```swift
Button("Save") {
    Task {
        await viewModel.save()
    }
}
```

Cancellation is not completion either. After the request, the work stays owned until it actually finishes.
Starting another save during that interval overlaps the unfinished save with the new one.
The default `.ignoreNew` rejects the next start while an unfinished run remains.

```swift
store.cancel(saveRun)
let again = store.start(id: "editor.save") {
    try await viewModel.save()
}
```

`again` is `.skipped(.unfinished)` until the earlier save actually finishes.
Use `.cancelExisting` only when the new work should be admitted immediately.

## What each lifetime guarantees

| Lifetime | What you place at implementation time | What is guaranteed | What is not guaranteed |
|---|---|---|---|
| View | The screen owns the Store and calls `cancelAll()` when it disappears | Disappearance requests cancellation of tracked runs. The Store keeps owning them until they actually finish | That the work stops at the moment the view disappears. That the task lifetime matches the time the view is on screen, as with `.task` |
| Lifecycle (scene, app) | The scene root or an app container owns the Store. Destruction or logout calls `cancelAndWaitForIdle()` or `close()` | Admission and ownership continue until that owner's end event. After `close`, new runs are not admitted. `cancelAndWaitForIdle` closes admission, requests cancellation, and waits until ownership is empty | OS background execution. That `scenePhase == .inactive` means destruction. That a screen's `onDisappear` stops the app's Store |
| Logic | An ActionID and an admission policy. The default is `.ignoreNew` | At most one unfinished run for the same ActionID at a time. Tracked runs are a subset of unfinished runs. An operation whose ActionID and ActionRunID do not match does nothing. After close, nothing new is admitted | That the operation checks cancellation. That an earlier run finishes before a later one |

The View row applies when the screen is the Store's owner.
Work that should outlive a screen belongs on the lifecycle row. That screen's `onDisappear` does not cancel that Store.

"At most one" is the guarantee of the default `.ignoreNew`.
`.allowConcurrent` admits another run. `.cancelExisting` drops tracking and admits immediately, and the dropped run stays owned.

## What is explicitly not guaranteed

Cooperative cancellation depends on the operation calling `Task.checkCancellation()` or a cancellation-aware API.
If it does not, the work runs to the end after the cancellation request.
The ledger separates "cancellation was requested" from "the work has not finished". It does not forcibly stop the work.

Completion order, presentation, undoing a side effect that was already sent, and resuming after process exit are outside this library's guarantees.
