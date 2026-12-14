/-
受付台帳のモデル。`Spec/TaskAdmission.tla` と `AdmissionLedger` の規則を、
Action の数・実行の数・操作の長さに上限を置かず表す。

追跡は「今キャンセルを依頼できる実行」、所有は「まだ終わっていない実行」。
キャンセルは追跡の印だけを外し、所有は残す。終了した実行だけを所有から外す。
-/

namespace Tasking.Ledger

structure Entry where
  action : Nat
  run : Nat
  tracked : Bool
deriving DecidableEq, Repr

def pairMatches (e : Entry) (a r : Nat) : Bool :=
  e.action == a && e.run == r

def ownedAt : List Entry → Nat → Nat → Bool
  | [], _, _ => false
  | e :: es, a, r => pairMatches e a r || ownedAt es a r

def trackedAt : List Entry → Nat → Nat → Bool
  | [], _, _ => false
  | e :: es, a, r => (pairMatches e a r && e.tracked) || trackedAt es a r

def hasAction : List Entry → Nat → Bool
  | [], _ => false
  | e :: es, a => (e.action == a) || hasAction es a

def hasTracked : List Entry → Nat → Bool
  | [], _ => false
  | e :: es, a => (e.action == a && e.tracked) || hasTracked es a

def dropPair : List Entry → Nat → Nat → List Entry
  | [], _, _ => []
  | e :: es, a, r =>
    if pairMatches e a r then dropPair es a r else e :: dropPair es a r

def takeRuns : List Entry → Nat → Nat → List Nat
  | [], _, _ => []
  | e :: es, a, r =>
    if pairMatches e a r then e.run :: takeRuns es a r else takeRuns es a r

def untrackPair : List Entry → Nat → Nat → List Entry
  | [], _, _ => []
  | e :: es, a, r =>
    (if pairMatches e a r then { e with tracked := false } else e) :: untrackPair es a r

def untrackAction : List Entry → Nat → List Entry
  | [], _ => []
  | e :: es, a =>
    (if e.action == a then { e with tracked := false } else e) :: untrackAction es a

def untrackAll : List Entry → List Entry
  | [] => []
  | e :: es => { e with tracked := false } :: untrackAll es

inductive Policy where
  | ignoreNew
  | cancelExisting
  | allowConcurrent
  | rejectWhileTracked
deriving DecidableEq, Repr, BEq

@[simp] theorem Policy.beq_ignore : (Policy.ignoreNew == .ignoreNew) = true := rfl
@[simp] theorem Policy.beq_cancel : (Policy.cancelExisting == .cancelExisting) = true := rfl
@[simp] theorem Policy.beq_allow : (Policy.allowConcurrent == .allowConcurrent) = true := rfl
@[simp] theorem Policy.beq_reject : (Policy.rejectWhileTracked == .rejectWhileTracked) = true := rfl
@[simp] theorem Policy.beq_ignore_cancel : (Policy.ignoreNew == .cancelExisting) = false := rfl
@[simp] theorem Policy.beq_ignore_reject : (Policy.ignoreNew == .rejectWhileTracked) = false := rfl
@[simp] theorem Policy.beq_cancel_ignore : (Policy.cancelExisting == .ignoreNew) = false := rfl

inductive Cmd where
  | start (action : Nat) (policy : Policy)
  | finish (action : Nat) (run : Nat)
  | cancel (action : Nat) (run : Nat)
  | cancelAction (action : Nat)
  | cancelAll
  | close
deriving DecidableEq, Repr

structure Ledger where
  closed : Bool
  everClosed : Bool
  entries : List Entry
  retired : List Nat
  nextID : Nat
deriving Repr

def Ledger.empty : Ledger where
  closed := false
  everClosed := false
  entries := []
  retired := []
  nextID := 0

theorem Ledger.ext {L₁ L₂ : Ledger}
    (hc : L₁.closed = L₂.closed) (he : L₁.everClosed = L₂.everClosed)
    (hn : L₁.entries = L₂.entries) (hr : L₁.retired = L₂.retired)
    (hi : L₁.nextID = L₂.nextID) : L₁ = L₂ := by
  cases L₁; cases L₂; simp_all

theorem pair_action {e : Entry} {a r : Nat} (h : pairMatches e a r = true) :
    e.action = a ∧ e.run = r := by
  simp [pairMatches, beq_iff_eq] at h
  exact h

theorem pair_self (e : Entry) : pairMatches e e.action e.run = true := by
  simp [pairMatches, beq_iff_eq]

theorem owned_imp_has : ∀ es a r, ownedAt es a r = true → hasAction es a = true
  | [], _, _, h => by simp [ownedAt] at h
  | e :: es, a, r, h => by
    cases hp : pairMatches e a r with
    | true =>
      have ⟨ha, _⟩ := pair_action hp
      simp [hasAction, ha]
    | false =>
      have hrest : ownedAt es a r = true := by simpa [ownedAt, hp] using h
      simp [hasAction, owned_imp_has es a r hrest]

theorem has_false_owned {es : List Entry} {a r : Nat}
    (h : hasAction es a = false) : ownedAt es a r = false := by
  cases hown : ownedAt es a r with
  | false => rfl
  | true => exact absurd (owned_imp_has es a r hown) (by simp [h])

theorem untrack_id : ∀ es a r, ownedAt es a r = false → untrackPair es a r = es
  | [], _, _, _ => rfl
  | e :: es, a, r, h => by
    cases hp : pairMatches e a r with
    | true =>
      have : ownedAt (e :: es) a r = true := by simp [ownedAt, hp]
      simp [this] at h
    | false =>
      have htail : ownedAt es a r = false := by simpa [ownedAt, hp] using h
      simp [untrackPair, hp, untrack_id es a r htail]

theorem drop_id : ∀ es a r, ownedAt es a r = false → dropPair es a r = es
  | [], _, _, _ => rfl
  | e :: es, a, r, h => by
    cases hp : pairMatches e a r with
    | true =>
      have : ownedAt (e :: es) a r = true := by simp [ownedAt, hp]
      simp [this] at h
    | false =>
      have htail : ownedAt es a r = false := by simpa [ownedAt, hp] using h
      simp [dropPair, hp, drop_id es a r htail]

theorem take_empty : ∀ es a r, ownedAt es a r = false → takeRuns es a r = []
  | [], _, _, _ => rfl
  | e :: es, a, r, h => by
    cases hp : pairMatches e a r with
    | true =>
      have : ownedAt (e :: es) a r = true := by simp [ownedAt, hp]
      simp [this] at h
    | false =>
      have htail : ownedAt es a r = false := by simpa [ownedAt, hp] using h
      simp [takeRuns, hp, take_empty es a r htail]

theorem drop_clears : ∀ es a r, ownedAt (dropPair es a r) a r = false
  | [], _, _ => rfl
  | e :: es, a, r => by
    cases hp : pairMatches e a r <;>
      simp [dropPair, ownedAt, hp, drop_clears es a r]

theorem owned_untrack : ∀ es a r b q, ownedAt (untrackPair es a r) b q = ownedAt es b q
  | [], _, _, _, _ => rfl
  | e :: es, a, r, b, q => by
    cases hp : pairMatches e a r with
    | true =>
      have ⟨ha, hr⟩ := pair_action hp
      simp [untrackPair, ownedAt, pairMatches, hp, ha, hr, owned_untrack es, beq_iff_eq]
    | false =>
      simp [untrackPair, ownedAt, hp, owned_untrack es]

theorem owned_untrackAction : ∀ es a b q, ownedAt (untrackAction es a) b q = ownedAt es b q
  | [], _, _, _ => rfl
  | e :: es, a, b, q => by
    cases ha : e.action == a <;>
      simp [untrackAction, ownedAt, pairMatches, ha, owned_untrackAction es, beq_iff_eq]

theorem owned_untrackAll : ∀ es b q, ownedAt (untrackAll es) b q = ownedAt es b q
  | [], _, _ => rfl
  | e :: es, b, q => by
    simp [untrackAll, ownedAt, pairMatches, owned_untrackAll es, beq_iff_eq]

/-- `TrackedSubsetOfOwned`。追跡の印が付く実行は、同じ組で所有されている。 -/
theorem tracked_subset_unfinished : ∀ es a r, trackedAt es a r = true → ownedAt es a r = true
  | [], _, _, h => by simp [trackedAt] at h
  | e :: es, a, r, h => by
    cases hp : pairMatches e a r && e.tracked with
    | true =>
      have hpair : pairMatches e a r = true := by
        cases ht : e.tracked <;> simp [ht] at hp
        exact hp
      simp [ownedAt, hpair]
    | false =>
      have hrest : trackedAt es a r = true := by simpa [trackedAt, hp] using h
      have ih := tracked_subset_unfinished es a r hrest
      simp [ownedAt, ih]

def AtMostOne (es : List Entry) (a : Nat) : Prop :=
  ∀ r1 r2, ownedAt es a r1 = true → ownedAt es a r2 = true → r1 = r2

def AtMostOneAll (es : List Entry) : Prop :=
  ∀ a, AtMostOne es a

theorem atMost_empty : AtMostOneAll [] := by
  intro _ _ _ h
  simp [ownedAt] at h

theorem owned_drop_imp : ∀ es a r b q, ownedAt (dropPair es a r) b q = true → ownedAt es b q = true
  | [], _, _, _, _, h => by simp [dropPair, ownedAt] at h
  | e :: es, a, r, b, q, h => by
    cases hp : pairMatches e a r with
    | true =>
      have hrest : ownedAt (dropPair es a r) b q = true := by simpa [dropPair, hp] using h
      simpa [ownedAt] using Or.inr (owned_drop_imp es a r b q hrest)
    | false =>
      have hdis : pairMatches e b q = true ∨ ownedAt (dropPair es a r) b q = true := by
        simpa [dropPair, ownedAt, hp] using h
      cases hdis with
      | inl hm => simp [ownedAt, hm]
      | inr hrest => simpa [ownedAt] using Or.inr (owned_drop_imp es a r b q hrest)

theorem atMost_drop (es : List Entry) (a r : Nat) (h : AtMostOneAll es) :
    AtMostOneAll (dropPair es a r) := by
  intro b q1 q2 h1 h2
  exact h b q1 q2 (owned_drop_imp es a r b q1 h1) (owned_drop_imp es a r b q2 h2)

theorem atMost_prepend (es : List Entry) (a n : Nat)
    (h : AtMostOneAll es) (hnone : hasAction es a = false) :
    AtMostOneAll ({ action := a, run := n, tracked := true } :: es) := by
  intro b r1 r2 h1 h2
  by_cases hb : b = a
  · have h1a : ownedAt ({ action := a, run := n, tracked := true } :: es) a r1 = true := by
      simpa [hb] using h1
    have h2a : ownedAt ({ action := a, run := n, tracked := true } :: es) a r2 = true := by
      simpa [hb] using h2
    have only (q : Nat)
        (hq : ownedAt ({ action := a, run := n, tracked := true } :: es) a q = true) : q = n := by
      have hdis : pairMatches { action := a, run := n, tracked := true } a q = true ∨
          ownedAt es a q = true := by simpa [ownedAt] using hq
      cases hdis with
      | inl hpm => exact (pair_action hpm).2.symm
      | inr hrest => exact absurd (owned_imp_has es a q hrest) (by simp [hnone])
    exact (only r1 h1a).trans (only r2 h2a).symm
  · have split (q : Nat) (hq : ownedAt ({ action := a, run := n, tracked := true } :: es) b q = true) :
        ownedAt es b q = true := by
      have hdis : pairMatches { action := a, run := n, tracked := true } b q = true ∨
          ownedAt es b q = true := by simpa [ownedAt] using hq
      cases hdis with
      | inl hpm => exact False.elim (hb (pair_action hpm).1.symm)
      | inr hrest => exact hrest
    exact h b r1 r2 (split r1 h1) (split r2 h2)

def blocked (L : Ledger) (a : Nat) (p : Policy) : Bool :=
  L.closed || (p == .ignoreNew && hasAction L.entries a) ||
    (p == .rejectWhileTracked && hasTracked L.entries a)

def baseEntries (L : Ledger) (a : Nat) (p : Policy) : List Entry :=
  if p == .cancelExisting then untrackAction L.entries a else L.entries

def recordRun (L : Ledger) (a : Nat) (p : Policy) : Ledger :=
  { L with
    entries := { action := a, run := L.nextID, tracked := true } :: baseEntries L a p
    nextID := L.nextID + 1 }

def step (L : Ledger) : Cmd → Ledger
  | .close => { L with closed := true, everClosed := true }
  | .cancel a r => { L with entries := untrackPair L.entries a r }
  | .cancelAction a => { L with entries := untrackAction L.entries a }
  | .cancelAll => { L with entries := untrackAll L.entries }
  | .finish a r =>
      { L with
        entries := dropPair L.entries a r
        retired := L.retired ++ takeRuns L.entries a r }
  | .start a p => if blocked L a p then L else recordRun L a p

def execFrom : Ledger → List Cmd → Ledger
  | L, [] => L
  | L, c :: cs => execFrom (step L c) cs

def exec (cs : List Cmd) : Ledger :=
  execFrom Ledger.empty cs

def isIgnore : Cmd → Bool
  | .start _ .ignoreNew => true
  | .start _ _ => false
  | _ => true

theorem atMost_untrack (es : List Entry) (a r : Nat) (h : AtMostOneAll es) :
    AtMostOneAll (untrackPair es a r) := by
  intro b q1 q2 h1 h2
  exact h b q1 q2 (by simpa [owned_untrack] using h1) (by simpa [owned_untrack] using h2)

theorem atMost_untrackAction (es : List Entry) (a : Nat) (h : AtMostOneAll es) :
    AtMostOneAll (untrackAction es a) := by
  intro b q1 q2 h1 h2
  exact h b q1 q2 (by simpa [owned_untrackAction] using h1) (by simpa [owned_untrackAction] using h2)

theorem atMost_untrackAll (es : List Entry) (h : AtMostOneAll es) :
    AtMostOneAll (untrackAll es) := by
  intro b q1 q2 h1 h2
  exact h b q1 q2 (by simpa [owned_untrackAll] using h1) (by simpa [owned_untrackAll] using h2)

theorem atMost_step (L : Ledger) (c : Cmd) (h : AtMostOneAll L.entries)
    (hc : isIgnore c = true) : AtMostOneAll (step L c).entries := by
  cases c with
  | start a p =>
    cases p with
    | ignoreNew =>
      cases hcl : L.closed with
      | true =>
        have hb : blocked L a .ignoreNew = true := by simp [blocked, hcl]
        simpa [step, hb] using h
      | false =>
        cases hhas : hasAction L.entries a with
        | true =>
          have hb : blocked L a .ignoreNew = true := by simp [blocked, hhas]
          simpa [step, hb] using h
        | false =>
          have hb : blocked L a .ignoreNew = false := by simp [blocked, hcl, hhas]
          simpa [step, hb, recordRun, baseEntries] using atMost_prepend L.entries a L.nextID h hhas
    | cancelExisting => simp [isIgnore] at hc
    | allowConcurrent => simp [isIgnore] at hc
    | rejectWhileTracked => simp [isIgnore] at hc
  | finish a r => simpa [step] using atMost_drop L.entries a r h
  | cancel a r => simpa [step] using atMost_untrack L.entries a r h
  | cancelAction a => simpa [step] using atMost_untrackAction L.entries a h
  | cancelAll => simpa [step] using atMost_untrackAll L.entries h
  | close => simpa [step] using h

theorem ignoreNew_from : ∀ (L : Ledger) (cs : List Cmd),
    AtMostOneAll L.entries → (∀ c ∈ cs, isIgnore c = true) → AtMostOneAll (execFrom L cs).entries
  | L, [], hL, _ => by simpa [execFrom] using hL
  | L, c :: cs, hL, hcs => by
    exact ignoreNew_from (step L c) cs
      (atMost_step L c hL (hcs c (List.mem_cons_self ..)))
      (fun d hd => hcs d (List.mem_cons_of_mem _ hd))

/-- `.ignoreNew` だけの操作列では、同じ ActionID の未終了は同時に高々 1 件である。 -/
theorem ignoreNew_atMostOne (cs : List Cmd) (hc : ∀ c ∈ cs, isIgnore c = true) :
    AtMostOneAll (exec cs).entries := by
  simpa [exec] using ignoreNew_from Ledger.empty cs atMost_empty hc

/-- 同じ Action に未終了が残っているとき、`.ignoreNew` は台帳を変えない。 -/
theorem ignoreNew_rejects_when_owned (L : Ledger) (a r : Nat)
    (h : ownedAt L.entries a r = true) : step L (.start a .ignoreNew) = L := by
  have hb : blocked L a .ignoreNew = true := by simp [blocked, owned_imp_has _ _ _ h]
  simp [step, hb]

/-- 閉じたあとの開始は、方針によらず台帳を変えない。 -/
theorem closed_rejects_admission (L : Ledger) (a : Nat) (p : Policy)
    (h : L.closed = true) : step L (.start a p) = L := by
  have hb : blocked L a p = true := by simp [blocked, h]
  simp [step, hb]

/-- 台帳にない組へのキャンセルと終了は、何も変えない。 -/
theorem mismatching_run_has_no_effect (L : Ledger) (a r : Nat)
    (h : ownedAt L.entries a r = false) :
    step L (.cancel a r) = L ∧ step L (.finish a r) = L := by
  constructor
  · simp [step, untrack_id L.entries a r h]
  · simp [step, drop_id L.entries a r h, take_empty L.entries a r h, List.append_nil]

theorem exists_owned : ∀ es a r, ownedAt es a r = true → ∃ e, e ∈ es ∧ e.action = a ∧ e.run = r
  | [], _, _, h => by simp [ownedAt] at h
  | e :: es, a, r, h => by
    cases hp : pairMatches e a r with
    | true =>
      have ⟨ha, hr⟩ := pair_action hp
      exact ⟨e, List.mem_cons_self .., ha, hr⟩
    | false =>
      have hrest : ownedAt es a r = true := by simpa [ownedAt, hp] using h
      rcases exists_owned es a r hrest with ⟨e0, hmem, ha, hr⟩
      exact ⟨e0, List.mem_cons_of_mem e hmem, ha, hr⟩

def RunUnique (es : List Entry) : Prop :=
  ∀ e1 e2, e1 ∈ es → e2 ∈ es → e1.run = e2.run → e1 = e2

/-- 一つの実行番号は一つの Action にしか属さない。 -/
theorem one_action_per_run {es : List Entry} (hu : RunUnique es) {a a' r : Nat}
    (hne : a ≠ a') (h : ownedAt es a' r = true) : ownedAt es a r = false := by
  cases hbad : ownedAt es a r with
  | false => rfl
  | true =>
    rcases exists_owned es a' r h with ⟨e1, h1, ha1, hr1⟩
    rcases exists_owned es a r hbad with ⟨e2, h2, ha2, hr2⟩
    have he : e1 = e2 := hu e1 e2 h1 h2 (hr1.trans hr2.symm)
    have ha1' : e2.action = a' := by simpa [he] using ha1
    have hneq : a = a' := ha2.symm.trans ha1'
    exact absurd hneq hne

theorem mismatch_leaves_other_action (L : Ledger) (a a' r : Nat)
    (hu : RunUnique L.entries) (hne : a ≠ a') (h : ownedAt L.entries a' r = true) :
    step L (.cancel a r) = L ∧ step L (.finish a r) = L :=
  mismatching_run_has_no_effect L a r (one_action_per_run hu hne h)

theorem owned_drop_other : ∀ es a r a' r', a ≠ a' ∨ r ≠ r' →
    ownedAt (dropPair es a r) a' r' = ownedAt es a' r'
  | [], _, _, _, _, _ => rfl
  | e :: es, a, r, a', r', hdiff => by
    cases hp : pairMatches e a r with
    | true =>
      have ⟨ha, hr⟩ := pair_action hp
      have hpm : pairMatches e a' r' = false := by
        cases hdiff with
        | inl hne => simp [pairMatches, beq_iff_eq, ha, hne]
        | inr hne => simp [pairMatches, beq_iff_eq, hr, hne]
      simp [dropPair, ownedAt, hp, hpm, owned_drop_other es a r a' r' hdiff]
    | false =>
      simp [dropPair, ownedAt, hp, owned_drop_other es a r a' r' hdiff]

/-- 終了は、指定した組だけを所有から外す。 -/
theorem finish_drops_only_that_pair (L : Ledger) (a r a' r' : Nat)
    (hdiff : a ≠ a' ∨ r ≠ r') :
    ownedAt (step L (.finish a r)).entries a' r' = ownedAt L.entries a' r' ∧
      ownedAt (step L (.finish a r)).entries a r = false := by
  constructor
  · simpa [step] using owned_drop_other L.entries a r a' r' hdiff
  · simpa [step] using drop_clears L.entries a r

/-- `.cancelExisting` は、同じ Action の以前の所有を残す。 -/
theorem cancelExisting_keeps_previous_owned (L : Ledger) (a r : Nat)
    (h : ownedAt L.entries a r = true) :
    ownedAt (step L (.start a .cancelExisting)).entries a r = true := by
  by_cases hb : blocked L a .cancelExisting = true
  · simpa [step, hb] using h
  · have hkeep : ownedAt (untrackAction L.entries a) a r = true := by
      simpa [owned_untrackAction] using h
    simp [step, hb, recordRun, baseEntries, ownedAt, hkeep, Policy.beq_cancel]

def transform (e : Entry) (a r : Nat) : Entry :=
  if pairMatches e a r then { e with tracked := false } else e

theorem untrack_preimage : ∀ es a r x, x ∈ untrackPair es a r →
    ∃ e, e ∈ es ∧ transform e a r = x
  | [], _, _, _, h => by cases h
  | e :: es, a, r, x, h => by
    cases h with
    | head => exact ⟨e, List.mem_cons_self .., rfl⟩
    | tail _ hmem =>
      rcases untrack_preimage es a r x hmem with ⟨e0, hm, heq⟩
      exact ⟨e0, List.mem_cons_of_mem _ hm, heq⟩

theorem untrack_image : ∀ es a r e, e ∈ es → transform e a r ∈ untrackPair es a r
  | [], _, _, _, h => by cases h
  | hd :: es, a, r, e, h => by
    cases h with
    | head => simp [untrackPair, transform]
    | tail _ hmem =>
      exact List.mem_cons_of_mem _ (untrack_image es a r e hmem)

theorem drop_length_le : ∀ es a r, (dropPair es a r).length ≤ es.length
  | [], _, _ => by simp [dropPair]
  | e :: es, a, r => by
    cases hp : pairMatches e a r with
    | true => simpa [dropPair, hp] using Nat.le_succ_of_le (drop_length_le es a r)
    | false => simpa [dropPair, hp] using Nat.succ_le_succ (drop_length_le es a r)

/-- 先頭の組を終了する操作の繰り返し。各再帰は `step (.finish 先頭)` の entries と同じ `dropPair` である。 -/
def drain : List Entry → List Entry
  | [] => []
  | e :: es => drain (dropPair es e.action e.run)
termination_by es => es.length
decreasing_by
  simp_wf
  exact Nat.lt_succ_of_le (drop_length_le es e.action e.run)

theorem drain_nil : ∀ es, drain es = []
  | [] => by simp [drain]
  | e :: es => by
    have ih := drain_nil (dropPair es e.action e.run)
    simp [drain, ih]
termination_by es => es.length
decreasing_by
  simp_wf
  exact Nat.lt_succ_of_le (drop_length_le es e.action e.run)

theorem finish_head_entries (L : Ledger) (e : Entry) (es : List Entry)
    (h : L.entries = e :: es) :
    (step L (Cmd.finish e.action e.run)).entries = dropPair es e.action e.run := by
  simp [step, h, dropPair, pair_self]

def cancelAndWait (L : Ledger) : Ledger :=
  let quiet := step (step L .close) .cancelAll
  { quiet with entries := drain quiet.entries }

/-- `EventuallyIdleAfterClose` の台帳側。閉じ、追跡を外し、残っている実行を順に終了すると未終了は空になる。 -/
theorem cancelAndWaitForIdle_ends_empty (L : Ledger) :
    (cancelAndWait L).entries = [] ∧ (cancelAndWait L).closed = true ∧
      ∀ a r, ownedAt (cancelAndWait L).entries a r = false := by
  refine ⟨?_, ?_, ?_⟩
  · simp [cancelAndWait, drain_nil]
  · simp [cancelAndWait, step]
  · intro a r
    simp [cancelAndWait, ownedAt, drain_nil]

theorem phase_step (L : Ledger) (c : Cmd) (h : L.closed = L.everClosed) :
    (step L c).closed = (step L c).everClosed := by
  cases c with
  | close => simp [step]
  | cancel _ _ => simp [step, h]
  | cancelAction _ => simp [step, h]
  | cancelAll => simp [step, h]
  | finish _ _ => simp [step, h]
  | start a p =>
    by_cases hb : blocked L a p = true
    · simp [step, hb, h]
    · simp [step, hb, recordRun, h]

theorem phase_from : ∀ L cs, L.closed = L.everClosed → (execFrom L cs).closed = (execFrom L cs).everClosed
  | L, [], h => by simpa [execFrom] using h
  | L, c :: cs, h => phase_from (step L c) cs (phase_step L c h)

theorem closed_step (L : Ledger) (c : Cmd) (h : L.closed = true) : (step L c).closed = true := by
  cases c with
  | close => simp [step]
  | cancel _ _ => simpa [step] using h
  | cancelAction _ => simpa [step] using h
  | cancelAll => simpa [step] using h
  | finish _ _ => simpa [step] using h
  | start a p =>
    have hb : blocked L a p = true := by simp [blocked, h]
    simpa [step, hb] using h

/-- `ClosedIsSticky`。一度閉じると開かず、閉じた印と履歴は一致する。 -/
theorem closed_is_sticky (cs : List Cmd) (c : Cmd) (h : (exec cs).closed = true) :
    (exec cs).everClosed = true ∧ (step (exec cs) c).closed = true := by
  have hphase : (exec cs).closed = (exec cs).everClosed := by
    simpa [exec] using phase_from Ledger.empty cs rfl
  exact ⟨hphase.symm.trans h, closed_step (exec cs) c h⟩

end Tasking.Ledger
