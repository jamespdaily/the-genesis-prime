//// The press of a mount by its place in the player's bag. Expected values come from these
//// places.
//// - `0x14077fc70`: the Mount key presses the mount's ability, so the press is a 0x9a with
////   the mount's bag index.
//// - Spell4 18990 and 66663 are mounts of Spell4Base 8740 and 44433; the bag index 256 plus
////   the place in the collection is the server's choice.
//// - `Spell4CastResult` 4, SpellUnknown: the server's answer to an index that names nothing.

import character/world_entry_support
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/platform/store/store.{CollectedSpell}
import genesis_prime/shared/spell/ability_book.{Collected, Mount}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/unit_settings
import gleam/list
import gleam/option.{None}
import support/character_tables
import tools/owned_test
import unit/cast/cast_support as support

pub fn a_press_of_a_mount_index_casts_that_mount_test() -> Nil {
  use <- owned_test.run(60_000)
  let played =
    world_entry_support.entry_collecting(
      tables: character_tables.shared(),
      character: world_entry_support.character(
        class: 4,
        faction: 167,
        level: 12,
      ),
      collected: [
        CollectedSpell(spell4_id: 18_990, position: 0, ends_at_unix_ms: None),
        CollectedSpell(spell4_id: 66_663, position: 2, ends_at_unix_ms: None),
      ],
    )
  let plans =
    unit_settings.held_plans(
      unit_settings: world_entry_support.unit_settings(),
      entered: played.unit,
    )
  let caster =
    cast_state.Caster(..support.caster(), collected: [
      Collected(
        spell4_id: 18_990,
        position: 0,
        base: Spell4BaseId(8740),
        kind: Mount,
        ends_at_unix_ms: None,
      ),
      Collected(
        spell4_id: 66_663,
        position: 2,
        base: Spell4BaseId(44_433),
        kind: Mount,
        ends_at_unix_ms: None,
      ),
    ])
  let press = fn(bag) {
    support.press_by(plans:, state: cast_state.new(), caster:, bag:, at: 1000).1
  }
  // A mount's cast takes time, so its start is read from what the map is told: the 0x7ff that
  // the caster is sent comes only when the cast ends.
  let started = fn(effects) {
    list.map(support.started_told(effects:), fn(start) { start.0 })
  }
  assert started(press(258)) == [66_663]
  assert started(press(256)) == [18_990]
  let gap = press(257)
  assert started(gap) == [] && support.refusal_results(effects: gap) == [4]
    as "the gap in the collection names no mount"
}
