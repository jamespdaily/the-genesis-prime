//// The persistence checks of a lasting cast: whether what it needs still holds, and the end when it does not.
////
//// - **Persistence** is the server's alone: the client never evaluates
////   prerequisiteIdCasterPersistence or prerequisiteIdTargetPersistence, which it keeps
////   to word the results 282 and 283 (`Spell4.prerequisiteIdCasterPersistence`,
////   `0x1405648a0`). The connection calls `cast.persisted` at the end of each input of a player
////   in the world, which is exact and needs no timer or interval (the tables give none).
////   Type 108's arc is the client's rule (`Prerequisite.prerequisiteTypeId.108`), but the
////   client never tests a caster persistence itself, so when the server tests it during the
////   cast is the server's own choice.
////   Each live or lingering cast, lowest id first, whose spell's condition fails ends
////   (checked again after each end, since one can break another's): 0x7f9 {cast id, 282 or
////   283, the caster, 0}, which destroys the nodes the cast holds so its buff goes and leaves
////   the cast filed, then the 0x7fe that takes it out of the client's table, told to the
////   map as a finish (`opcode.0x7f9`, `cast.target_node_end`; which message retail sent
////   is not known). The cast's go, finish and NodesEnd timers are cancelled, its property
////   modifiers and cooldown effects end, its stealth sources drop (the input's last effect
////   is `StealthChanged`), the current cast clears when it was this one, an open threshold
////   it is the base cast of closes as a 0x801 closes it, and a press held for the clear
////   starts. CasterPersistence (282) is checked before TargetPersistence (283), the caster
////   the first unit and the cast's primary target the second; TargetPersistence is checked
////   only for a cast whose primary target is the caster, since the connection holds no
////   creature's state. The arc of a caster persistence does read where a creature or object
////   of the player's picture stands; for a primary target with no place, a node gone from the
////   picture among them, it is not read. A condition of a type not read, a roll and a creature
////   target's persistence keep the cast, with one debug line for the spell.
//// - **What an ally holds under another cast** (`Spell.holder_persistence`, the target
////   persistence of an effect row, as Power Link's bonus under its mark) is checked for each
////   unit that holds the cast, against what the caster's casts hold on that unit. The caster
////   failing ends the whole cast as its column's failure does (283); any other unit that fails
////   loses its node alone (`units_off`). A go gives nothing to a unit that would fail at once
////   (`holds_under`).
//// - **A periodic Proxy's row persistence** is checked after the spell's own caster
////   persistence, in row order, and ends the whole cast with 282 when it fails. Ending the
////   whole cast is the server's guess: the client reads no effect row's persistence
////   (`Spell4Effects.prerequisiteIdCasterApply`), and the tooltip of Augmented Blade's
////   stack removal says it stops with the toggle (text 679906). Its
////   units are the caster first and the caster second, as an effect row's are
////   (`Spell4Effects.prerequisiteIdTargetApply`), not the primary target the spell
////   column's check passes (`spell_plan.proxy_persistences`).
//// - **A mount row's persistence** (`spell_plan.mount_persistences`) is checked the same way,
////   after the spell's target persistence, and ends the cast with 283, which ends its ride.

import genesis_prime/data/message/cast_result
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{LogDebug}
import genesis_prime/shared/combat/area
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/unit/cast/cost as cast_cost
import genesis_prime/unit/cast/field as cast_field
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/state.{
  type Caster, type Effect, type Holder, type State, Log, Send, State,
} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set

/// Whether some live or lingering cast holds a spell with a persistence column, so
/// `cast.persisted` has something to check: the connection asks before it builds the caster,
/// since most inputs find nothing.
pub fn persists(cast cast: State) -> Bool {
  list.any(cast_state.holders(cast:), fn(entry) {
    has_persistence(spell: { entry.1 }.spell)
  })
}

fn has_persistence(spell spell: Spell) -> Bool {
  option.is_some(spell.caster_persistence)
  || option.is_some(spell.target_persistence)
  || option.is_some(spell.holder_persistence)
  || spell_plan.proxy_persistences(spell:) != []
  || spell_plan.mount_persistences(spell:) != []
}

/// The first cast, in the order given, whose persistence fails, with its result and the
/// debug lines of the casts checked on the way.
pub fn first_failing_persistence(
  cast cast: State,
  caster caster: Caster,
  subject subject: prerequisite.Subject,
  holders holders: List(#(Int, Holder)),
  place_of place_of: fn(Int) -> Result(Place, Nil),
  logs logs: List(Effect),
) -> #(State, List(Effect), Option(#(Int, cast_result.CastResult))) {
  case holders {
    [] -> #(cast, logs, None)
    [#(cast_id, holder), ..rest] -> {
      let #(cast, more, failing) =
        persistence_of(cast:, caster:, subject:, holder:, place_of:)
      let logs = list.append(logs, more)
      case failing {
        Some(result) -> #(cast, logs, Some(#(cast_id, result)))
        None ->
          first_failing_persistence(
            cast:,
            caster:,
            subject:,
            holders: rest,
            place_of:,
            logs:,
          )
      }
    }
  }
}

/// The result a cast's persistence fails with, none when it holds or cannot be read.
fn persistence_of(
  cast cast: State,
  caster caster: Caster,
  subject subject: prerequisite.Subject,
  holder holder: Holder,
  place_of place_of: fn(Int) -> Result(Place, Nil),
) -> #(State, List(Effect), Option(cast_result.CastResult)) {
  let spell = holder.spell
  // The client tests no persistence gate of type 16, so the subject holds no height for it.
  let subject = prerequisite.Subject(..subject, height: None)
  let #(cast, caster_logs, caster_fails) =
    persistence_column(
      cast:,
      spell:,
      result: cast_result.PrereqCasterPersistence,
      gate: spell.caster_persistence,
      subject: prerequisite.Subject(
        ..subject,
        second_unit: Some(holder.primary_target),
        positions: case spell.caster_persistence {
          None -> subject.positions
          Some(_) ->
            target_positions(
              held: subject.positions,
              caster:,
              primary_target: holder.primary_target,
              place_of:,
            )
        },
      ),
    )
  use <- bool.guard(when: caster_fails, return: #(
    cast,
    caster_logs,
    Some(cast_result.PrereqCasterPersistence),
  ))
  let #(cast, row_logs, row_fails) =
    row_persistences_checked(
      cast:,
      spell:,
      gates: spell_plan.proxy_persistences(spell:),
      result: cast_result.PrereqCasterPersistence,
      subject:,
    )
  use <- bool.guard(when: row_fails, return: #(
    cast,
    list.append(caster_logs, row_logs),
    Some(cast_result.PrereqCasterPersistence),
  ))
  let caster_logs = list.append(caster_logs, row_logs)
  let #(cast, target_logs, target_fails) = case
    holder.primary_target == caster.unit_id
  {
    True ->
      persistence_column(
        cast:,
        spell:,
        result: cast_result.PrereqTargetPersistence,
        gate: spell.target_persistence,
        subject:,
      )
    False ->
      case spell.target_persistence {
        None -> #(cast, [], False)
        Some(_) -> {
          let #(cast, log) =
            logged_once(
              cast:,
              spell:,
              result: cast_result.PrereqTargetPersistence,
              text: "has a target persistence on a creature, whose state this connection does not hold, so it is not checked",
            )
          #(cast, log, False)
        }
      }
  }
  let caster_logs = list.append(caster_logs, target_logs)
  use <- bool.guard(when: target_fails, return: #(
    cast,
    caster_logs,
    Some(cast_result.PrereqTargetPersistence),
  ))
  // A mount row's target is its caster.
  let #(cast, mount_logs, mount_fails) =
    row_persistences_checked(
      cast:,
      spell:,
      gates: spell_plan.mount_persistences(spell:),
      result: cast_result.PrereqTargetPersistence,
      subject:,
    )
  let caster_logs = list.append(caster_logs, mount_logs)
  use <- bool.guard(when: mount_fails, return: #(
    cast,
    caster_logs,
    Some(cast_result.PrereqTargetPersistence),
  ))
  let #(cast, holder_logs, holder_fails) = case
    dict.has_key(holder.nodes, caster.unit_id)
  {
    True ->
      persistence_column(
        cast:,
        spell:,
        result: cast_result.PrereqTargetPersistence,
        gate: spell.holder_persistence,
        subject:,
      )
    False -> #(cast, [], False)
  }
  #(cast, list.append(caster_logs, holder_logs), case holder_fails {
    True -> Some(cast_result.PrereqTargetPersistence)
    False -> None
  })
}

/// Whether `unit_id` may hold what the spell gives under its `holder_persistence`, checked
/// with the caster's subject against what the caster's casts hold on that unit; a spell with
/// none, and a gate the server cannot read, let it.
pub fn holds_under(
  spell spell: Spell,
  cast cast: State,
  caster caster: Caster,
  subject subject: prerequisite.Subject,
  unit_id unit_id: Int,
) -> Bool {
  cast_cost.column_verdict(
    gate: spell.holder_persistence,
    subject: prerequisite.Subject(
      ..subject,
      under: cast_tick.held_by_caster_on(cast:, caster:, unit_id:),
    ),
  )
  != prerequisite.Fails
}

/// The nodes to take off the units other than the caster that no longer pass their cast's
/// `holder_persistence`, in cast id then unit id order.
pub fn units_off(
  cast cast: State,
  caster caster: Caster,
  subject subject: prerequisite.Subject,
) -> List(lasting.Removal) {
  cast_state.holders(cast:)
  |> list.filter(fn(entry) {
    option.is_some({ entry.1 }.spell.holder_persistence)
  })
  |> list.flat_map(fn(entry) {
    let #(cast_id, holder) = entry
    cast_field.units_of(cast:, cast_id:, holder:)
    |> list.filter(fn(unit_id) {
      unit_id != caster.unit_id
      && !holds_under(
        spell: holder.spell,
        cast:,
        caster:,
        subject:,
        unit_id:,
      )
    })
    |> list.map(fn(unit_id) { lasting.NodeOff(cast_id:, unit_id:) })
  })
}

/// Where the caster column's two units stand, which the arc of a gathering tool's channel
/// reads (`Prerequisite.prerequisiteTypeId.108`): the caster at its pose and the cast's
/// primary target where `place_of` puts it. A primary target with no place, such as a node
/// gone from the player's picture, leaves the two not placed: there is nothing to measure the
/// arc to, so it is not read and the cast is kept.
fn target_positions(
  held held: prerequisite.Positions,
  caster caster: Caster,
  primary_target primary_target: Int,
  place_of place_of: fn(Int) -> Result(Place, Nil),
) -> prerequisite.Positions {
  use <- bool.guard(when: primary_target == caster.unit_id, return: held)
  case place_of(primary_target) {
    Ok(place) ->
      prerequisite.Placed(
        first: area.pose_of(place: caster.place),
        second: area.pose_of(place:),
      )
    Error(Nil) -> prerequisite.NotPlaced
  }
}

/// The persistences of some of the spell's effect rows checked in row order, up to the first
/// that fails, with the subject as it stands: the effect rows' second unit is the caster
/// (`Spell4Effects.prerequisiteIdTargetApply`), not the cast's primary target the spell
/// column's check passes. `result` is the one a failure ends the cast with.
fn row_persistences_checked(
  cast cast: State,
  spell spell: Spell,
  gates gates: List(prerequisite.Prerequisite),
  result result: cast_result.CastResult,
  subject subject: prerequisite.Subject,
) -> #(State, List(Effect), Bool) {
  list.fold_until(
    gates,
    #(cast, [], False),
    fn(so_far, persistence) {
      let #(cast, logs, _) = so_far
      let #(cast, more, fails) =
        persistence_column(
          cast:,
          spell:,
          result:,
          gate: Some(persistence),
          subject:,
        )
      let so_far = #(cast, list.append(logs, more), fails)
      case fails {
        True -> list.Stop(so_far)
        False -> list.Continue(so_far)
      }
    },
  )
}

/// One persistence column checked: whether it fails, and the debug line when it cannot
/// be read, once for the spell.
fn persistence_column(
  cast cast: State,
  spell spell: Spell,
  result result: cast_result.CastResult,
  gate gate: Option(prerequisite.Prerequisite),
  subject subject: prerequisite.Subject,
) -> #(State, List(Effect), Bool) {
  case cast_cost.column_verdict(gate:, subject:) {
    prerequisite.Passes -> #(cast, [], False)
    prerequisite.Fails -> #(cast, [], True)
    prerequisite.NotRead(prerequisite_type:) -> {
      let #(cast, log) =
        logged_once(
          cast:,
          spell:,
          result:,
          text: "has a persistence of the PrerequisiteType "
            <> int.to_string(prerequisite_type)
            <> ", which the server does not read, so its casts go on",
        )
      #(cast, log, False)
    }
  }
}

/// A debug line about the spell's persistence column of this result, unless one was
/// written already on this connection.
fn logged_once(
  cast cast: State,
  spell spell: Spell,
  result result: cast_result.CastResult,
  text text: String,
) -> #(State, List(Effect)) {
  let key = #(spell.spell4_id.value, cast_result.to_value(result))
  use <- bool.guard(
    when: set.contains(cast.persistence_logged, key),
    return: #(cast, []),
  )
  #(
    State(..cast, persistence_logged: set.insert(cast.persistence_logged, key)),
    [
      Log(
        level: LogDebug,
        text: "the cast of Spell4 "
          <> int.to_string(spell.spell4_id.value)
          <> " "
          <> text,
      ),
    ],
  )
}

/// 0x7f9 for a cast that failed with this result: the bit is the 0 the 0x7fe path passes
/// (`opcode.0x7f9`). The unit is the caster, not the 0 the 0x7fe path passes: FinishCast
/// releases the threshold of a RapidTap cast ended with a result other than 6 or 8 only
/// when the end names another unit (`0x14053e1b0`), and this rule keeps the threshold of a
/// stage it ends open (only a charge's base cast closes its own), so the unit must not be
/// another; the 0x7fe path's result 8 never touches a threshold, which is why 0 is safe
/// there.
pub fn failed_effect(
  cast_id cast_id: Int,
  result result: cast_result.CastResult,
  unit_id unit_id: Int,
) -> Effect {
  Send(frame: cast_frame.failed_frame(cast_id:, result:, unit_id:))
}
