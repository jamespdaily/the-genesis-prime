//// A click on a banker: the request 0x7EA {unit, kind} (`interaction.take`) and the window
//// the character holds after it. Expected values come from these places.
//// - `Creature2.activationFlags.bank`: the client marks a creature with flag 0x1 with kind
////   66 (bank) and one with flag 0x10000000 with kind 67 (the account's realm bank).
//// - The client opens its own window on the click, so the server writes nothing.
//// - The rows (the fixture): the 18 Creature2 rows of the client's table with flag 0x1, and
////   75889 (Account Depositron 90-Q), which has the realm bank flag. The world database
////   spawns the Depositron as a static object (entity type 32) and a banker as a creature, so
////   the pictures show each so.

import genesis_prime/character/interaction.{Banker, Opens, RealmBanker}
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/unit/player_faction.{Dominion, Exile}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import gleam/set
import support/trainer_support as trainers
import tools/owned_test

/// The kind the client sends for a banker (`Creature2.activationFlags.bank`).
const bank_kind = 66

/// The kind the client sends for a realm banker.
const realm_bank_kind = 67

const bankers = [
  18_838, 26_373, 32_536, 34_606, 34_607, 35_693, 40_530, 42_328, 45_021, 45_057,
  59_243, 59_244, 59_311, 59_446, 59_454, 59_471, 71_324, 71_447,
]

const realm_banker = 75_889

/// The banker or realm banker as unit 40, a yard from the player's edge: the Depositron as
/// the static object it is spawned as.
fn picture(creature_id creature_id: Int) -> shown.Picture {
  let creatures = trainers.picture(creature_id:, gap: 1.0, alive: True)
  case creature_id == realm_banker, dict.get(creatures, trainers.unit) {
    True,
      Ok(shown.ShownCreature(
        spawn_id:,
        creature_id:,
        faction_id:,
        checklist_index:,
        path: creature_path.Standing(at: place),
        hit_radius:,
        hostile_to:,
        ..,
      ))
    ->
      dict.insert(
        creatures,
        trainers.unit,
        shown.ShownObject(
          spawn_id:,
          creature_id:,
          faction_id:,
          checklist_index:,
          place:,
          hit_radius:,
          hostile_to:,
        ),
      )
    _, _ -> creatures
  }
}

/// What the rule says of a request of `kind` on the creature, a yard from the edge of a
/// player of a faction the creature is not hostile to.
fn click(creature_id creature_id: Int, kind kind: Int) -> interaction.Taken {
  let Hostile(exile: hostile_to_exiles, ..) =
    trainers.hostile_to(faction_id: trainers.faction_of(creature_id:))
  let faction = case hostile_to_exiles {
    True -> Dominion
    False -> Exile
  }
  trainers.taken(
    player: trainers.player(faction:, level: 10),
    picture: picture(creature_id:),
    unit_id: trainers.unit,
    kind:,
    logged: set.new(),
  )
}

pub fn bank_interaction_kind_66_opens_the_bank_test() -> Nil {
  use <- owned_test.run(60_000)
  let taken = click(creature_id: 18_838, kind: bank_kind)
  assert taken.window == Opens(opened: Banker(unit_id: trainers.unit))
  assert taken.effects == [] as "the client opens its own window"
}

pub fn realm_bank_interaction_kind_67_opens_the_realm_bank_test() -> Nil {
  use <- owned_test.run(60_000)
  let taken = click(creature_id: realm_banker, kind: realm_bank_kind)
  assert taken.window == Opens(opened: RealmBanker(unit_id: trainers.unit))
  assert taken.effects == [] as "the client opens its own window"
}

pub fn every_creature_with_the_bank_flag_gives_kind_66_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(bankers, fn(creature_id) {
    assert click(creature_id:, kind: bank_kind).window
      == Opens(opened: Banker(unit_id: trainers.unit))
    // The flag of the bank is not the realm bank's.
    assert click(creature_id:, kind: realm_bank_kind).window
      != Opens(opened: RealmBanker(unit_id: trainers.unit))
  })
}

pub fn the_realm_bank_creature_row_gives_kind_67_test() -> Nil {
  use <- owned_test.run(60_000)
  assert click(creature_id: realm_banker, kind: realm_bank_kind).window
    == Opens(opened: RealmBanker(unit_id: trainers.unit))
  assert click(creature_id: realm_banker, kind: bank_kind).window
    != Opens(opened: Banker(unit_id: trainers.unit))
}
