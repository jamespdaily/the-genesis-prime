//// What a scripted client presses in a fight, chosen from the abilities its bag holds and the
//// client's rows: a killer that strikes a creature and an interrupter that crowd-controls
//// one, each with the time before its go, the time before the next press and the distances
//// it is pressed from. The rule is pure, and the server's own plans and areas answer
//// every question about reach, so the bot and the server cannot disagree about it.
////
//// ```
//// loadout (bag index ─▶ Spell4Base) + plans + areas + aggro range ─▶ plan ─▶ Plan(killer, interrupter)
//// ```
////
//// - **The killer** is the first bag slot, in slot order, whose spell costs nothing, has no
////   recharge of its own and strikes with a damage effect in its tree (`Spell4Effects` type 8,
////   through a Proxy child as well).
//// - **The interrupter** is the first slot whose tree puts a crowd-control state on a unit past
////   the caster (`Spell4Effects` type 4), at no cost; a turret's charge is broken by any state
////   that lands in it (`creature_fight`).
//// - **The wait** after a press is what the server holds the next press back for: the cast's
////   life and the longer of the spell's own recharge and how long its states last
////   (`Spell4.spellCoolDown`, `Spell4Effects.durationTime`), never less than the global
////   cooldown (`SpellCoolDown` of `spellCoolDownIdGlobal`).
//// - **The stand distance** is a distance from the creature at which the press strikes it, by
////   the area the server strikes with (`area.select_ordered`), with a step of slack either side so
////   a creature's small move does not lose it. It is the one nearest to just outside the
////   creatures' aggro ring, so a creature that cannot be struck from outside the ring is fought
////   from the farthest distance inside it.
////
//// Where the rows cannot say, the rule says so: a bag that holds no killer or no interrupter
//// is `NoKiller` or `NoInterrupter` with the bag's contents, and a base the plans do not hold
//// is `UnknownBase`, a failure of the run's rows and no limit of the script.

import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import gleam/int
import gleam/list

/// What the rule reads: the server's plans and areas of the abilities, and the ring of the
/// creatures' aggro (`GameNumbers.aggro_range`).
pub type Rows {
  Rows(
    plans: spell_plan.Plans,
    areas: spell_area.Areas,
    aggro_range_metres: Float,
  )
}

/// One ability pressed in a fight.
pub type Press {
  Press(
    /// The bag index the press names.
    bag_index: Int,
    spell4_base_id: Int,
    /// How long the clock runs before the first go of the cast.
    cast_ms: Int,
    /// How long after the press the next press may be made.
    wait_ms: Int,
    /// The distance from the creature the press is made from.
    stand_metres: Float,
    /// The nearest and the farthest distance at which the press strikes a creature.
    reach_metres: #(Float, Float),
  )
}

/// The two presses a fight needs.
pub type Plan {
  Plan(killer: Press, interrupter: Press)
}

/// Why no plan is made.
pub type PlanError {
  /// No slot holds an ability that strikes at no cost and no recharge: the bag, as
  /// (bag index, Spell4Base).
  NoKiller(bag: List(#(Int, Int)))
  /// No slot holds an ability that crowd-controls a unit it strikes.
  NoInterrupter(bag: List(#(Int, Int)))
  /// The bag holds a base the plans do not.
  UnknownBase(bag_index: Int, spell4_base_id: Int)
}

/// The words a refusal is recorded in.
pub fn describe(error error: PlanError) -> String {
  case error {
    NoKiller(bag:) ->
      "no ability of " <> bag_words(bag) <> " strikes at no cost"
    NoInterrupter(bag:) ->
      "no ability of " <> bag_words(bag) <> " crowd-controls a unit it strikes"
    UnknownBase(bag_index:, spell4_base_id:) ->
      "slot "
      <> int.to_string(bag_index)
      <> " holds Spell4Base "
      <> int.to_string(spell4_base_id)
      <> ", which the plans do not"
  }
}

fn bag_words(bag: List(#(Int, Int))) -> String {
  "the slots ["
  <> list.map(bag, fn(held) {
    int.to_string(held.0) <> ": Spell4Base " <> int.to_string(held.1)
  })
  |> list.intersperse(", ")
  |> list.fold("", fn(joined, part) { joined <> part })
  <> "]"
}

/// The plan for the bag (bag index, Spell4Base), or why there is none.
pub fn plan(
  bag _bag: List(#(Int, Int)),
  rows _rows: Rows,
) -> Result(Plan, PlanError) {
  Error(UnknownBase(bag_index: 0, spell4_base_id: 0))
}
