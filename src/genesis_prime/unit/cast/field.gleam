//// A field (`spell_plan.is_field`): a cast of method 10 whose changes of the allies in its
//// area follow who stands inside it. The caster's unit looks at its area again every 500 ms
//// (a server guess: no client row names the time), until the aura ends or, for one without an
//// end, for as long as the cast is held, and the cast lives until then also with nobody
//// inside.
////
//// ```
//// the field's go ─▶ cast.field_opened: the record, and a FieldLook timer
//// FieldLook ─▶ FindFieldUnits ─▶ strike.select_field ─▶ cast.field_looked
////     holds and is inside        ─▶ keeps its place, nothing is told
////     inside, a place is free    ─▶ the followed rows, and a 0x7f4 that names it
////     holds and is not found     ─▶ `left`: the followed rows end, and a 0x811
//// an ally's death news, or its unit leaves sight ─▶ its whole node goes (`cast.fields_let_go`)
//// the aura's end, or any end of the cast ─▶ `over`
//// ```
////
//// Who holds a field is read from the changes the cast holds, not from its nodes, so a look
//// also ends the change of an ally that left the caster's sight and kept it. A unit that holds
//// a cast of the same stack that ranks above the field is passed over (`outranked`).

import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/spell_plan.{type Spell}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/cast/control as cast_control
import genesis_prime/unit/cast/state.{
  type Effect, type Field, type State, CasterChangeEnds, Field, FieldLook,
  ProcHold, State,
} as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// How long after a look the next one comes: a server guess, marked in the module's doc.
const look_ms = 500

/// The field of the cast `cast_id` recorded, with its next look started.
pub fn opened(
  cast cast: State,
  cast_id cast_id: Int,
  field field: Field,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let cast = State(..cast, fields: dict.insert(cast.fields, cast_id, field))
  look_armed(cast:, cast_id:, ends_ms: field.ends_ms, now_ms:)
}

/// The next look of the field of the cast `cast_id` started, no later than its aura's end
/// when it has one.
pub fn look_armed(
  cast cast: State,
  cast_id cast_id: Int,
  ends_ms ends_ms: Option(Int),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let after_ms = case ends_ms {
    Some(ends_ms) -> int.max(int.min(look_ms, ends_ms - now_ms), 0)
    None -> look_ms
  }
  let #(cast, _, started) =
    cast_state.armed(cast:, due: FieldLook(cast_id:), after_ms:)
  #(cast, [started])
}

/// The cast `cast_id` is no field any more: its record and its look's timer go. A cast that
/// is no field is left as it is.
pub fn over(cast cast: State, cast_id cast_id: Int) -> #(State, List(Effect)) {
  let #(cast, cancels) =
    cast_state.cancel_timers(cast:, matching: fn(due) {
      due == FieldLook(cast_id:)
    })
  #(State(..cast, fields: dict.delete(cast.fields, cast_id)), cancels)
}

/// The units that hold a followed row of the field: the allies the cast holds a change on, in
/// the order it was told, and the caster when it holds its own.
pub fn holders(
  cast cast: State,
  cast_id cast_id: Int,
  field field: Field,
) -> List(Int) {
  let followed = spell_plan.followed_rows(spell: field.live.spell)
  let allies =
    dict.get(cast.on_units, cast_id)
    |> result.unwrap([])
    |> list.filter(fn(on) {
      list.contains(followed, cast_state.held_source(on:).effect_id)
    })
    |> list.map(fn(on) { cast_state.held_unit_id(on:) })
    |> list.unique
  case field.holds_caster {
    True -> list.append(allies, [cast_state.caster_of(cast_id)])
    False -> allies
  }
}

/// Whether the unit `unit_id` holds casts of the caster's that rank above the cast `cast_id`
/// of the stack of `spell` (`lasting.outranked`), so the field gives it nothing.
pub fn outranked(
  cast cast: State,
  cast_id cast_id: Int,
  spell spell: Spell,
  started_ms started_ms: Int,
  unit_id unit_id: Int,
) -> Bool {
  let #(holds, kept) = cast_control.others_on(cast:, cast_id:, unit_id:)
  let others = list.map(holds, lasting.stacked) |> list.append(kept)
  lasting.outranked(
    casts: others,
    mine: lasting.StackedCast(
      cast_id:,
      spell4_id: spell.spell4_id,
      stack: spell.stack,
      started_ms:,
    ),
  )
}

/// The unit `unit_id` holds the field no more: its followed rows end, told once. What other
/// rows of the cast hold on it keeps its node for as long as they last. With none, the node
/// goes and a 0x811 takes the cast off the unit, which would end those rows' buff too.
pub fn left(
  cast cast: State,
  cast_id cast_id: Int,
  unit_id unit_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case dict.get(cast.fields, cast_id), cast_state.holder_of(cast:, cast_id:) {
    Ok(field), Ok(holder) -> {
      let #(cast, ended) = followed_ended(cast:, cast_id:, field:, unit_id:)
      case node_left(holder:, unit_id:, now_ms:) {
        Ok(node) -> {
          let cast =
            cast_tick.with_nodes(
              cast:,
              cast_id:,
              nodes: dict.insert(holder.nodes, unit_id, node),
            )
          let #(cast, armed) = cast_tick.rearmed(cast:, cast_id:, now_ms:)
          #(cast, list.append(ended, armed))
        }
        Error(Nil) -> {
          let #(cast, ticks) =
            cast_tick.ticks_dropped(cast:, cast_id:, unit_id:)
          let cast =
            cast_tick.with_nodes(
              cast:,
              cast_id:,
              nodes: dict.delete(holder.nodes, unit_id),
            )
          let #(cast, armed) = cast_tick.rearmed(cast:, cast_id:, now_ms:)
          let removed =
            cast_tick.targets_removed_effects(
              cast_id:,
              unit_ids: [unit_id],
              destroyed: False,
            )
          #(cast, list.flatten([ended, ticks, removed, armed]))
        }
      }
    }
    _, _ -> #(cast, [])
  }
}

/// The unit's node with the followed rows taken out (`lasting.without`), or `Error(Nil)` when
/// nothing of the cast holds the unit any more.
fn node_left(
  holder holder: cast_state.Holder,
  unit_id unit_id: Int,
  now_ms now_ms: Int,
) -> Result(lasting.Node, Nil) {
  let spell = holder.spell
  use node <- result.try(dict.get(holder.nodes, unit_id))
  let node =
    lasting.without(
      node:,
      effect_ids: spell_plan.followed_rows(spell:),
      longer_of_delay_and_duration: spell.longer_of_delay_and_duration,
      aura_ends_ms: spell_plan.aura_ends_ms(
        spell:,
        started_ms: holder.started_ms,
      ),
    )
  let #(_, kept) =
    cast_tick.ended_and_kept(
      nodes: dict.from_list([#(unit_id, node)]),
      ticking: holder.ticking,
      now_ms:,
    )
  list.key_find(kept, unit_id)
}

/// The followed rows of the field on one unit ended: an ally's changes are told ended to it,
/// and the caster ends its own changes and Procs.
fn followed_ended(
  cast cast: State,
  cast_id cast_id: Int,
  field field: Field,
  unit_id unit_id: Int,
) -> #(State, List(Effect)) {
  let spell = field.live.spell
  let followed = spell_plan.followed_rows(spell:)
  use <- bool.lazy_guard(
    when: unit_id != cast_state.caster_of(cast_id),
    return: fn() {
      cast_control.rows_ended(cast:, cast_id:, unit_id:, effect_ids: followed)
    },
  )
  let changes =
    spell_plan.payloads(spell:, as_kind: spell_plan.as_modifier)
    |> list.filter(fn(row) { list.contains(followed, row.effect_id) })
    |> list.map(fn(row) {
      CasterChangeEnds(source: unit_properties.Source(
        cast_id:,
        effect_id: row.effect_id,
      ))
    })
  let procs =
    list.fold(followed, cast.procs, fn(procs, effect_id) {
      dict.delete(
        procs,
        ProcHold(
          source: unit_properties.Source(cast_id:, effect_id:),
          holder: None,
        ),
      )
    })
  let fields =
    dict.insert(cast.fields, cast_id, Field(..field, holds_caster: False))
  #(State(..cast, procs:, fields:), changes)
}

/// Every unit the cast holds something on, a node or a change, in unit id order: what an end
/// of the whole field takes it off.
pub fn units_of(
  cast cast: State,
  cast_id cast_id: Int,
  holder holder: cast_state.Holder,
) -> List(Int) {
  dict.get(cast.on_units, cast_id)
  |> result.unwrap([])
  |> list.map(fn(on) { cast_state.held_unit_id(on:) })
  |> list.append(dict.keys(holder.nodes))
  |> list.unique
  |> list.sort(int.compare)
}
