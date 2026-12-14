---------------------------- MODULE TaskAdmission ----------------------------
\* 受付台帳の遷移。Swift の AdmissionLedger が守る規則を、実行の数が少ない範囲で
\* すべての順番について調べる。タスクのスケジューラそのものはモデルに含めない。
\*
\* 追跡は「今キャンセルできる実行」、所有は「まだ終わっていない実行」。
\* キャンセルは追跡だけを外し、所有は残す。終了した実行だけを所有から外す。

EXTENDS Integers, FiniteSets

CONSTANTS
  Scopes, MaxRuns, Policies,
  RejectWhileOwned, SupersedeTracked, AdmitAlongside, RejectWhileTracked,
  EnableUntrack, SingleActive

VARIABLES
  phase, everClosed,
  tracked, owned, retired, issued, nextID,
  prevPhase, prevTracked, prevOwned, prevRetired, prevIssued,
  lastKind, lastScope, lastRun, lastPolicy, lastUntrack

vars == <<
  phase, everClosed, tracked, owned, retired, issued, nextID,
  prevPhase, prevTracked, prevOwned, prevRetired, prevIssued,
  lastKind, lastScope, lastRun, lastPolicy, lastUntrack
>>

Runs == 1..MaxRuns
None == 0

RunsOf(table) == UNION { table[s] : s \in Scopes }

TypeOK ==
  /\ phase \in {"open", "closed"}
  /\ everClosed \in BOOLEAN
  /\ tracked \in [Scopes -> SUBSET Runs]
  /\ owned \in [Scopes -> SUBSET Runs]
  /\ retired \subseteq Runs
  /\ issued \subseteq Runs
  /\ nextID \in 1..(MaxRuns + 1)
  /\ prevPhase \in {"open", "closed"}
  /\ prevTracked \in [Scopes -> SUBSET Runs]
  /\ prevOwned \in [Scopes -> SUBSET Runs]
  /\ prevRetired \subseteq Runs
  /\ prevIssued \subseteq Runs
  /\ lastKind \in {
       "init", "reject", "rejectClosed", "admit", "supersede",
       "finish", "untrack", "close"
     }
  /\ lastScope \in Scopes
  /\ lastRun \in Runs \cup {None}
  /\ lastPolicy \in Policies
  /\ lastUntrack \in {"none", "run", "scope", "all"}

Init ==
  /\ phase = "open"
  /\ everClosed = FALSE
  /\ tracked = [s \in Scopes |-> {}]
  /\ owned = [s \in Scopes |-> {}]
  /\ retired = {}
  /\ issued = {}
  /\ nextID = 1
  /\ prevPhase = "open"
  /\ prevTracked = [s \in Scopes |-> {}]
  /\ prevOwned = [s \in Scopes |-> {}]
  /\ prevRetired = {}
  /\ prevIssued = {}
  /\ lastKind = "init"
  /\ lastScope = CHOOSE s \in Scopes : TRUE
  /\ lastRun = None
  /\ lastPolicy = CHOOSE p \in Policies : TRUE
  /\ lastUntrack = "none"

OwnedRuns == RunsOf(owned)
TrackedRuns == RunsOf(tracked)

Remember(kind, scope, run, policy, untrack) ==
  /\ prevPhase' = phase
  /\ prevTracked' = tracked
  /\ prevOwned' = owned
  /\ prevRetired' = retired
  /\ prevIssued' = issued
  /\ lastKind' = kind
  /\ lastScope' = scope
  /\ lastRun' = run
  /\ lastPolicy' = policy
  /\ lastUntrack' = untrack

ScopeOf(table, run) == CHOOSE s \in Scopes : run \in table[s]

OtherScopesSame(table, previous, scope) ==
  \A other \in Scopes \ {scope} : table[other] = previous[other]

Start(scope, policy) ==
  /\ phase = "open"
  /\ policy \in Policies
  /\ LET run == nextID
         ownedBlocked == policy = RejectWhileOwned /\ owned[scope] # {}
         trackedBlocked == policy = RejectWhileTracked /\ tracked[scope] # {}
         blocked == ownedBlocked \/ trackedBlocked
     IN
     \/ /\ blocked
        /\ Remember("reject", scope, None, policy, "none")
        /\ UNCHANGED <<phase, everClosed, tracked, owned, retired, issued, nextID>>
     \/ /\ ~blocked
        /\ nextID <= MaxRuns
        /\ policy = SupersedeTracked
        /\ tracked' = [tracked EXCEPT ![scope] = {run}]
        /\ owned' = [owned EXCEPT ![scope] = @ \cup {run}]
        /\ issued' = issued \cup {run}
        /\ nextID' = nextID + 1
        /\ Remember("supersede", scope, run, policy, "none")
        /\ UNCHANGED <<phase, everClosed, retired>>
     \/ /\ ~blocked
        /\ nextID <= MaxRuns
        /\ policy # SupersedeTracked
        /\ tracked' = [tracked EXCEPT ![scope] = @ \cup {run}]
        /\ owned' = [owned EXCEPT ![scope] = @ \cup {run}]
        /\ issued' = issued \cup {run}
        /\ nextID' = nextID + 1
        /\ Remember("admit", scope, run, policy, "none")
        /\ UNCHANGED <<phase, everClosed, retired>>

RejectClosed(scope, policy) ==
  /\ phase = "closed"
  /\ policy \in Policies
  /\ Remember("rejectClosed", scope, None, policy, "none")
  /\ UNCHANGED <<phase, everClosed, tracked, owned, retired, issued, nextID>>

Finish(run) ==
  /\ run \in OwnedRuns
  /\ LET scope == ScopeOf(owned, run)
     IN /\ owned' = [owned EXCEPT ![scope] = @ \ {run}]
        /\ tracked' = [tracked EXCEPT ![scope] = @ \ {run}]
        /\ retired' = retired \cup {run}
        /\ Remember("finish", scope, run, lastPolicy, "none")
        /\ UNCHANGED <<phase, everClosed, issued, nextID>>

UntrackRun(run) ==
  /\ EnableUntrack
  /\ run \in TrackedRuns
  /\ LET scope == ScopeOf(tracked, run)
     IN /\ tracked' = [tracked EXCEPT ![scope] = @ \ {run}]
        /\ Remember("untrack", scope, run, lastPolicy, "run")
        /\ UNCHANGED <<phase, everClosed, owned, retired, issued, nextID>>

UntrackScope(scope) ==
  /\ EnableUntrack
  /\ tracked[scope] # {}
  /\ tracked' = [tracked EXCEPT ![scope] = {}]
  /\ Remember("untrack", scope, None, lastPolicy, "scope")
  /\ UNCHANGED <<phase, everClosed, owned, retired, issued, nextID>>

UntrackAll ==
  /\ EnableUntrack
  /\ TrackedRuns # {}
  /\ tracked' = [s \in Scopes |-> {}]
  /\ Remember("untrack", lastScope, None, lastPolicy, "all")
  /\ UNCHANGED <<phase, everClosed, owned, retired, issued, nextID>>

Close ==
  /\ phase = "open"
  /\ phase' = "closed"
  /\ everClosed' = TRUE
  /\ Remember("close", lastScope, None, lastPolicy, "none")
  /\ UNCHANGED <<tracked, owned, retired, issued, nextID>>

Next ==
  \/ \E scope \in Scopes : \E policy \in Policies : Start(scope, policy)
  \/ \E scope \in Scopes : \E policy \in Policies : RejectClosed(scope, policy)
  \/ \E run \in Runs : Finish(run)
  \/ \E run \in Runs : UntrackRun(run)
  \/ \E scope \in Scopes : UntrackScope(scope)
  \/ UntrackAll
  \/ Close

FinishStep == \E run \in Runs : Finish(run)

Spec == Init /\ [][Next]_vars /\ WF_vars(FinishStep)

\* 追跡中の実行は、同じ範囲で所有されている。
TrackedSubsetOfOwned ==
  \A scope \in Scopes : tracked[scope] \subseteq owned[scope]

\* 一つの実行は、高々一つの範囲に属する。
RunBelongsToOneScope ==
  \A run \in Runs :
    /\ Cardinality({scope \in Scopes : run \in owned[scope]}) <= 1
    /\ Cardinality({scope \in Scopes : run \in tracked[scope]}) <= 1

\* 発行した実行は、所有中か、終了済みかのどちらか一方である。
\* キャンセルでは終了済みにならない。
IssuedPartition ==
  /\ OwnedRuns \cup retired = issued
  /\ OwnedRuns \cap retired = {}

\* 実行識別子は 1 から順に一度だけ発行する。
IssuedArePrefix ==
  issued = 1..(nextID - 1)

\* 一度閉じたら、開いた状態へ戻らない。
ClosedIsSticky ==
  /\ everClosed => phase = "closed"
  /\ phase = "closed" => everClosed

\* 差し替えだけを使うモデルでは、範囲ごとの追跡は 1 件以下である。
SingleActiveWhenRequired ==
  ~SingleActive \/ \A scope \in Scopes : Cardinality(tracked[scope]) <= 1

\* 追跡を外す操作がないモデルでは、追跡と所有は一致する。
RunnerKeepsTrackedUntilFinish ==
  EnableUntrack \/ tracked = owned

\* 直前の操作が、方針どおりの変化だけを起こした。
PolicyStep ==
  \/ lastKind = "init"
  \/ /\ lastKind = "reject"
     /\ tracked = prevTracked /\ owned = prevOwned
     /\ retired = prevRetired /\ issued = prevIssued
     /\ phase = prevPhase /\ phase = "open"
     /\ \/ /\ lastPolicy = RejectWhileOwned /\ prevOwned[lastScope] # {}
        \/ /\ lastPolicy = RejectWhileTracked /\ prevTracked[lastScope] # {}
  \/ /\ lastKind = "rejectClosed"
     /\ tracked = prevTracked /\ owned = prevOwned
     /\ retired = prevRetired /\ issued = prevIssued
     /\ phase = "closed" /\ prevPhase = "closed"
  \/ /\ lastKind = "admit"
     /\ phase = "open" /\ prevPhase = "open"
     /\ retired = prevRetired
     /\ issued = prevIssued \cup {lastRun}
     /\ lastRun \notin RunsOf(prevOwned)
     /\ owned[lastScope] = prevOwned[lastScope] \cup {lastRun}
     /\ tracked[lastScope] = prevTracked[lastScope] \cup {lastRun}
     /\ OtherScopesSame(owned, prevOwned, lastScope)
     /\ OtherScopesSame(tracked, prevTracked, lastScope)
     /\ \/ lastPolicy = AdmitAlongside
        \/ /\ lastPolicy = RejectWhileOwned /\ prevOwned[lastScope] = {}
        \/ /\ lastPolicy = RejectWhileTracked /\ prevTracked[lastScope] = {}
  \/ /\ lastKind = "supersede"
     /\ phase = "open" /\ prevPhase = "open"
     /\ lastPolicy = SupersedeTracked
     /\ retired = prevRetired
     /\ issued = prevIssued \cup {lastRun}
     /\ lastRun \notin RunsOf(prevOwned)
     /\ owned[lastScope] = prevOwned[lastScope] \cup {lastRun}
     /\ tracked[lastScope] = {lastRun}
     /\ prevTracked[lastScope] \subseteq owned[lastScope]
     /\ OtherScopesSame(owned, prevOwned, lastScope)
     /\ OtherScopesSame(tracked, prevTracked, lastScope)
  \/ /\ lastKind = "finish"
     /\ phase = prevPhase
     /\ issued = prevIssued
     /\ lastRun \in RunsOf(prevOwned)
     /\ retired = prevRetired \cup {lastRun}
     /\ \A scope \in Scopes : owned[scope] = prevOwned[scope] \ {lastRun}
     /\ \A scope \in Scopes : tracked[scope] = prevTracked[scope] \ {lastRun}
  \/ /\ lastKind = "untrack"
     /\ EnableUntrack
     /\ phase = prevPhase
     /\ owned = prevOwned
     /\ retired = prevRetired
     /\ issued = prevIssued
     /\ \A scope \in Scopes : tracked[scope] \subseteq prevTracked[scope]
     /\ \/ /\ lastUntrack = "run"
           /\ lastRun \in RunsOf(prevTracked)
           /\ \A scope \in Scopes : tracked[scope] = prevTracked[scope] \ {lastRun}
        \/ /\ lastUntrack = "scope"
           /\ prevTracked[lastScope] # {}
           /\ tracked[lastScope] = {}
           /\ OtherScopesSame(tracked, prevTracked, lastScope)
        \/ /\ lastUntrack = "all"
           /\ RunsOf(prevTracked) # {}
           /\ tracked = [scope \in Scopes |-> {}]
  \/ /\ lastKind = "close"
     /\ prevPhase = "open"
     /\ phase = "closed"
     /\ tracked = prevTracked /\ owned = prevOwned
     /\ retired = prevRetired /\ issued = prevIssued

\* 受付を閉じたあと、残っている実行がいつか終われば、所有は空になる。
EventuallyIdleAfterClose ==
  (phase = "closed") ~> (OwnedRuns = {})

=============================================================================
