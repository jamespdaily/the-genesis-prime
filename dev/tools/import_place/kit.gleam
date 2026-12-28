//// The auto-attacks and specials of a place's creatures that the server runs.

import genesis_prime/shared/creature/boss_ability
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import tools/import_place/facts.{type Facts}
import tools/import_place/place_file.{type Encounter}

pub type Refused {
  Refused(encounter: String, spell4_id: Int, reason: String)
}

/// How many of the file's entries are taken.
pub type Count {
  Count(taken: Int, read: Int)
}

pub type Kit {
  Kit(
    rows: List(boss_ability.Row),
    refused: List(Refused),
    autos: Count,
    specials: Count,
  )
}

/// One entry of the file's kits, by its place among them.
type Entry {
  Entry(order: Int, encounter: String, row: boss_ability.Row)
}

/// The rows of the encounters' Normal creatures that the server's load takes. An
/// entry it refuses is left out and the rest are checked again, since what a row
/// is refused for can depend on the other rows of its creature.
pub fn kit(encounters encounters: List(Encounter), facts facts: Facts) -> Kit {
  let read =
    list.flat_map(encounters, fn(one) {
      let creature = option.unwrap(one.creature_id, 0)
      let autos =
        list.map(one.autos, fn(spell) {
          #(one.id, creature, Some(spell), boss_ability.Auto)
        })
      let specials =
        list.map(one.abilities, fn(ability) {
          #(
            one.id,
            creature,
            ability.spell4_id,
            boss_ability.Special(ability.first_ms, ability.every_ms, 0, 100),
          )
        })
      list.append(autos, specials)
    })
  let #(entries, unnamed) =
    list.index_map(read, fn(entry, order) {
      let #(encounter, creature, spell, slot) = entry
      case spell, creature {
        _, 0 ->
          Error(#(
            order,
            Refused(
              encounter,
              option.unwrap(spell, 0),
              "the file names no Normal creature",
            ),
          ))
        None, _ ->
          Error(#(order, Refused(encounter, 0, "the file names no spell")))
        Some(spell), _ ->
          Ok(Entry(
            order:,
            encounter:,
            row: boss_ability.Row(creature, spell, slot, 0),
          ))
      }
    })
    |> result.partition
  let #(taken, refused) =
    settle(
      list.sort(entries, fn(a, b) { int.compare(a.order, b.order) }),
      facts,
      unnamed,
    )
  let count = fn(of_autos: Bool) {
    Count(
      taken: list.count(taken, fn(row) { is_auto(row.slot) == of_autos }),
      read: list.count(read, fn(entry) { is_auto(entry.3) == of_autos }),
    )
  }
  Kit(
    rows: taken,
    refused: list.sort(refused, fn(a, b) { int.compare(a.0, b.0) })
      |> list.map(fn(one) { one.1 }),
    autos: count(True),
    specials: count(False),
  )
}

fn is_auto(slot: boss_ability.Slot) -> Bool {
  case slot {
    boss_ability.Auto -> True
    boss_ability.Special(..) -> False
  }
}

fn settle(
  entries: List(Entry),
  facts: Facts,
  refused: List(#(Int, Refused)),
) -> #(List(boss_ability.Row), List(#(Int, Refused))) {
  let numbered = numbered(entries)
  case facts.spell_refusals(list.map(numbered, fn(one) { one.row })) {
    [] -> #(list.map(numbered, fn(one) { one.row }), refused)
    refusals -> {
      let #(kept, dropped) =
        list.fold(numbered, #([], refused), fn(found, entry) {
          case list.key_find(refusals, entry.row) {
            Ok(reason) -> #(found.0, [
              #(
                entry.order,
                Refused(entry.encounter, entry.row.spell4_id, reason),
              ),
              ..found.1
            ])
            Error(Nil) -> #([entry, ..found.0], found.1)
          }
        })
      settle(list.reverse(kept), facts, dropped)
    }
  }
}

/// The entries with each row's place among its creature's rows of its slot.
fn numbered(entries: List(Entry)) -> List(Entry) {
  list.map_fold(entries, [], fn(before, entry) {
    let place =
      list.count(before, fn(other: boss_ability.Row) {
        other.creature_id == entry.row.creature_id
        && is_auto(other.slot) == is_auto(entry.row.slot)
      })
    let row = boss_ability.Row(..entry.row, order_index: place)
    #([row, ..before], Entry(..entry, row:))
  }).1
}
