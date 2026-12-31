//// A click on a stylist: the request 0x7EA {unit, kind} (`interaction.take`) and whether the
//// window it opens is still held. Expected values come from these places.
//// - `Creature2.activationFlags.stylist`: the client marks a creature with flag 0x1000 with
////   kind 69, and sends it within 6.0 of the unit; a request may add 3.0 (`opcode.0x7ea`).
//// - The client opens its own window on the click, so the server writes nothing.
//// - The rows (the fixture): Creature2 51913, the Exiles' stylist, and 45058, an auctioneer,
////   which has no stylist flag.

import genesis_prime/character/interaction.{Opens, Stylist}
import genesis_prime/shared/unit/player_faction.{Exile}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/option.{Some}
import gleam/set
import support/character_tables
import support/facts_support
import support/trainer_support as trainers
import tools/owned_test

const stylist_kind = 69

const stylist = 51_913

const auctioneer = 45_058

/// What the rule says of a click of kind 69 on the creature `gap` from the player.
fn click(creature_id creature_id: Int, gap gap: Float) -> interaction.Window {
  trainers.taken(
    player: trainers.player(faction: Exile, level: 10),
    picture: trainers.picture(creature_id:, gap:, alive: True),
    unit_id: trainers.unit,
    kind: stylist_kind,
    logged: set.new(),
  ).window
}

/// Whether the stylist's window is still held when the player sees these units.
fn held_seeing(picture: shown.Picture) -> Bool {
  interaction.unit_window_held(
    window: Some(Stylist(unit_id: trainers.unit)),
    kind: interaction.stylist_kind,
    player: trainers.player(faction: Exile, level: 10),
    facts: facts_support.at(picture:, now_ms: 0),
    tables: character_tables.shared(),
  )
}

/// Whether the stylist's window is still held with the stylist `gap` from the player.
fn held(gap gap: Float) -> Bool {
  held_seeing(trainers.picture(creature_id: stylist, gap:, alive: True))
}

pub fn a_stylist_click_opens_its_window_test() -> Nil {
  use <- owned_test.run(60_000)
  assert click(creature_id: stylist, gap: 1.0)
    == Opens(opened: Stylist(unit_id: trainers.unit))
    as "Creature2 51913 has the stylist flag"
  assert click(creature_id: auctioneer, gap: 1.0)
    != Opens(opened: Stylist(unit_id: trainers.unit))
    as "Creature2 45058 has no stylist flag"
  assert click(creature_id: stylist, gap: 10.0)
    != Opens(opened: Stylist(unit_id: trainers.unit))
    as "the stylist is farther than the 9.0 a click is answered within"
  assert held(gap: 1.0) as "the window is held beside the stylist"
  assert !held(gap: 10.0) as "the player walked away"
}

pub fn a_map_change_ends_the_stylists_window_test() -> Nil {
  use <- owned_test.run(60_000)
  // The character keeps the window it opened; the units of the new map end it.
  assert !held_seeing(dict.new()) as "the new map shows no unit yet"
  assert !held_seeing(trainers.picture(
    creature_id: auctioneer,
    gap: 1.0,
    alive: True,
  ))
    as "the stylist's unit id is another creature's in the new map"
}
