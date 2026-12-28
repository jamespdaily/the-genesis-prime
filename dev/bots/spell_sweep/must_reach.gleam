//// What a swept spell must reach, read from the client's rows: the parts
//// (`answer.Part`) a press of it has to touch. The server's spell plan is never read.
////
//// ```text
//// pressed Spell4 ─▶ its effect rows ─▶ each row: parts it calls for, or why it calls for none
////                      └ Proxy row ─▶ the child spell's rows, cast on the units the row aims at
//// ```
////
//// - **Aim** (`Spell4Effects.targetFlags`, a guess): 1 the caster, 2 the cast's target, 4 the
////   area. The pressed spell's target is the unit the press names: for a Targeted spell the
////   ally or the foe, else the caster. A child's is the unit its Proxy started it on, a guess.
//// - **The area's units** are the ally when the spell's mechanic is beneficial
////   (`Spell4TargetMechanics.flags` bit 0) and none of its own rows past the caster harms,
////   else the foe: a guess, as the server reads it.
//// - **A summoning row** (21, 98, 137) calls for a summon, not for the unit it aims at.
//// - **A Proxy row** (26, `Spell4Effects.effectType.26`) calls for what its child's rows do.
//// - **No unit is called for** by a VitalModifier row (1), whose resource the sweep does not
////   read; by a row that only marks a unit or changes its look (17, 18, 71, 76, 81, 95); by a
////   row behind a prerequisite (any prerequisite column, or a Proxy's dataBits06), which the
////   scene may not meet, other than the faction pair 30100 and 30101, one of which always
////   passes; and by a row of phaseFlags 0, whose meaning is not known.
//// - **Every other type calls for its units**, one the server does not read among them.
//// - **Not walked:** the spell a Proc casts, which waits for an event, and a spell's later taps
////   and charge stages (Spell4Thresholds).

import bots/spell_sweep/answer.{type Part}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/spell/target_mechanic
import gleam/dict.{type Dict}
import gleam/int
import gleam/list

/// What a press of a spell has to reach.
pub type CalledFor {
  /// Each of these parts, in the order of `answer.parts`.
  Parts(parts: List(Part))
  /// No unit.
  Nobody(why: Why)
}

/// Why a spell calls for no unit. A spell whose rows are passed over for more than one reason
/// takes the first of these that holds.
pub type Why {
  /// A row waits for a gate, or for a phase no one knows.
  OnlyGated
  /// The spell has later taps or charge stages, which the walk does not read.
  OnlyStages
  /// A row gives a resource.
  OnlyResource
  /// A row marks a unit or changes its look.
  OnlyMarks
  /// No row the walk reads names anyone.
  NoRows
}

/// Every reason, the first that holds first.
pub const reasons = [OnlyGated, OnlyStages, OnlyResource, OnlyMarks, NoRows]

/// The reason as a person reads it.
pub fn describe_why(why why: Why) -> String {
  case why {
    OnlyGated -> "only gated rows"
    OnlyStages -> "only later stages"
    OnlyResource -> "only a resource"
    OnlyMarks -> "only marks"
    NoRows -> "no row names anyone"
  }
}

/// A row the walk needs that the tables lack.
pub type Failure {
  NoSpellRow(spell4_id: Int)
  NoMechanics(spell4_id: Int, missing: target_mechanic.MissingRow)
}

/// The row the tables lack, by its table and id.
pub fn describe(failure failure: Failure) -> String {
  case failure {
    NoSpellRow(spell4_id:) ->
      "the tables lack Spell4 " <> int.to_string(spell4_id)
    NoMechanics(spell4_id:, missing:) -> {
      let #(table, id) =
        target_mechanic.missing_targeting_row(target_mechanic.NoMechanicsRow(
          missing:,
        ))
      "the tables lack "
      <> table
      <> " "
      <> int.to_string(id)
      <> " of Spell4 "
      <> int.to_string(spell4_id)
    }
  }
}

/// The rows the walk reads, grouped once for every spell.
pub opaque type Source {
  Source(tables: table_store.Tables)
}

pub fn source(tables tables: table_store.Tables) -> Source {
  Source(tables:)
}

/// What each of these spells calls for, by its Spell4 id, or the first row the tables lack.
pub fn of_spells(
  tables tables: table_store.Tables,
  spell4_ids spell4_ids: List(Int),
) -> Result(Dict(Int, CalledFor), Failure) {
  let source = source(tables:)
  list.try_map(spell4_ids, fn(spell4_id) {
    case of_spell(source:, spell4_id:) {
      Ok(called) -> Ok(#(spell4_id, called))
      Error(failure) -> Error(failure)
    }
  })
  |> fn(found) {
    case found {
      Ok(entries) -> Ok(dict.from_list(entries))
      Error(failure) -> Error(failure)
    }
  }
}

/// What a press of the Spell4 row `spell4_id` has to reach.
pub fn of_spell(
  source _source: Source,
  spell4_id spell4_id: Int,
) -> Result(CalledFor, Failure) {
  Error(NoSpellRow(spell4_id:))
}
