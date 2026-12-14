------------------------------- MODULE SelfWait -------------------------------
\* 自分が所有されている処理の終了を、その処理自身が待つ場合。
\* 待つ側の実行は、待ちが戻るまで終了できない。終了を待たずに戻れるのは、
\* 待つ側を除いた残りが空になったときだけである。
\*
\* 新しい実行を足す操作は入れない。待ちの途中で足した実行は、実物の
\* waitForIdle では待ちの対象になる。ここでは「今残っている実行」だけを見る。

EXTENDS FiniteSets

CONSTANTS Runs

VARIABLES owned, excluded, returned, prevOwned, lastKind, lastRun

vars == <<owned, excluded, returned, prevOwned, lastKind, lastRun>>

Init ==
  /\ owned = Runs
  /\ excluded = {}
  /\ returned = FALSE
  /\ prevOwned = Runs
  /\ lastKind = "init"
  /\ lastRun = CHOOSE run \in Runs : TRUE

\* 待ちに入っていない実行だけが終了できる。
Finish(run) ==
  /\ run \in owned \ excluded
  /\ owned' = owned \ {run}
  /\ prevOwned' = owned
  /\ lastKind' = "finish"
  /\ lastRun' = run
  /\ UNCHANGED <<excluded, returned>>

\* この実行は、自分の終了を待っている。終了操作の対象から外す。
Exclude(run) ==
  /\ run \in owned
  /\ run \notin excluded
  /\ excluded' = excluded \cup {run}
  /\ prevOwned' = owned
  /\ lastKind' = "exclude"
  /\ lastRun' = run
  /\ UNCHANGED <<owned, returned>>

\* 待つ側を除いた残りが空なら、待つ側がまだ所有されていても戻る。
Return ==
  /\ owned \ excluded = {}
  /\ returned' = TRUE
  /\ prevOwned' = owned
  /\ lastKind' = "return"
  /\ UNCHANGED <<owned, excluded, lastRun>>

Next ==
  \/ \E run \in Runs : Finish(run)
  \/ \E run \in Runs : Exclude(run)
  \/ Return

FinishStep == \E run \in Runs : Finish(run)

Spec ==
  Init /\ [][Next]_vars /\ WF_vars(FinishStep) /\ WF_vars(Return)

TypeOK ==
  /\ owned \subseteq Runs
  /\ excluded \subseteq Runs
  /\ returned \in BOOLEAN
  /\ prevOwned \subseteq Runs
  /\ lastKind \in {"init", "finish", "exclude", "return"}
  /\ lastRun \in Runs

\* 待ちから戻る操作は、所有を減らさない。
ReturnKeepsOwnership ==
  lastKind = "return" => owned = prevOwned

\* 戻ってよいのは、待つ側を除いた残りが空のときだけである。
ReturnOnlyWhenRemainderEmpty ==
  lastKind = "return" => prevOwned \ excluded = {}

\* 終了してよいのは、待ちに入っていない実行だけである。その実行だけが外れる。
FinishDropsOnlyThatRun ==
  lastKind = "finish" =>
    /\ lastRun \notin excluded
    /\ lastRun \in prevOwned
    /\ owned = prevOwned \ {lastRun}

\* 待つ側だけが残ったら、その実行が終わらなくても待ちは戻る。
SelfWaitReturns ==
  (owned # {} /\ owned \subseteq excluded) ~> returned

=============================================================================
