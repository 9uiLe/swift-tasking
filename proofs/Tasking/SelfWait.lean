/-
自分の終了を待つモデル。`Spec/SelfWait.tla` と同じ規則を、実行の件数に上限を置かず表す。

待つ側は終了操作の対象から外す。戻れるのは、待つ側を除いた残りが空のときだけである。
-/

namespace Tasking.SelfWait

@[simp] def elemB : List Nat → Nat → Bool
  | [], _ => false
  | x :: xs, a => (x == a) || elemB xs a

structure State where
  owned : List Nat
  excluded : List Nat
  returned : Bool
deriving Repr

def remainder (s : State) : List Nat :=
  s.owned.filter fun r => !(elemB s.excluded r)

def finish (s : State) (r : Nat) : State :=
  if elemB s.owned r && !(elemB s.excluded r) then
    { s with owned := s.owned.filter fun x => !(x == r) }
  else
    s

def exclude (s : State) (r : Nat) : State :=
  if elemB s.owned r && !(elemB s.excluded r) then
    { s with excluded := r :: s.excluded }
  else
    s

def ret (s : State) : State :=
  if remainder s = [] then { s with returned := true } else s

theorem filter_of_excluded (owned excluded : List Nat)
    (h : ∀ r, elemB owned r = true → elemB excluded r = true) :
    owned.filter (fun r => !(elemB excluded r)) = [] := by
  induction owned with
  | nil => simp
  | cons x xs ih =>
    have hx : elemB excluded x = true := h x (by simp [elemB])
    have htail : ∀ r, elemB xs r = true → elemB excluded r = true := by
      intro r hr
      exact h r (by simp [elemB, hr])
    simp [List.filter, hx, ih htail]

/-- `ReturnKeepsOwnership`。待ちから戻る操作は、所有のリストを変えない。 -/
theorem return_keeps_ownership (s : State) :
    (ret s).owned = s.owned ∧ (ret s).excluded = s.excluded := by
  unfold ret
  split <;> simp

/-- `ReturnOnlyWhenRemainderEmpty`。戻したあとにフラグが立つのは、戻る前の残りが空だったときだけ。 -/
theorem return_only_when_remainder_empty (s : State)
    (hfalse : s.returned = false) (hret : (ret s).returned = true) :
    remainder s = [] := by
  unfold ret at hret
  split at hret
  · assumption
  · simp [hfalse] at hret

/-- 待ちに入った実行は終了操作で外れない。 -/
theorem finish_skips_excluded (s : State) (r : Nat) (h : elemB s.excluded r = true) :
    finish s r = s := by
  simp [finish, h]

theorem elemB_filter_drop (xs : List Nat) (r : Nat) :
    elemB (xs.filter fun x => !(x == r)) r = false := by
  induction xs <;> grind [elemB]

theorem elemB_filter_keep (xs : List Nat) (r q : Nat) (hq : q ≠ r) :
    elemB (xs.filter fun x => !(x == r)) q = elemB xs q := by
  induction xs <;> grind [elemB]

/-- 終了できるのは、待ちに入っていない実行だけである。外れるのもその実行だけである。 -/
theorem finish_drops_only_that_run (s : State) (r : Nat)
    (hOwn : elemB s.owned r = true) (hEx : elemB s.excluded r = false) :
    elemB (finish s r).owned r = false ∧
      (finish s r).excluded = s.excluded ∧
      ∀ q, q ≠ r → elemB (finish s r).owned q = elemB s.owned q := by
  refine ⟨?_, ?_, ?_⟩
  · simp [finish, hOwn, hEx, elemB_filter_drop]
  · simp [finish, hOwn, hEx]
  · intro q hq
    simp [finish, hOwn, hEx, elemB_filter_keep _ _ _ hq]

/-- `SelfWaitReturns`。残っている実行がすべて待つ側なら、その実行が終わらなくても待ちは戻る。 -/
theorem self_wait_returns (s : State)
    (h : ∀ r, elemB s.owned r = true → elemB s.excluded r = true) :
    (ret s).returned = true ∧ (ret s).owned = s.owned ∧ (ret s).excluded = s.excluded := by
  have hrem : remainder s = [] := by
    simpa [remainder] using filter_of_excluded s.owned s.excluded h
  simp [ret, hrem]

end Tasking.SelfWait
