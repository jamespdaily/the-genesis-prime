//// A character at an open vendor window, for the tests of the character's rule over a vendor.

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_settings.{type Rules, Rules}
import genesis_prime/character/interaction
import genesis_prime/platform/store/store.{type HeldItem}
import gleam/option.{Some}
import support/fixture_tables
import support/vendor_support

/// A character entered holding `items` and 100,000 credits, at Dorian Walker's open window.
pub fn at_the_window(items items: List(HeldItem)) -> #(character.State, Rules) {
  let tables = fixture_tables.shared()
  let held = world_entry_support.character(class: 1, faction: 167, level: 3)
  let #(_, played, _) =
    world_entry_support.entry_holding_played(tables:, character: held, items:)
  let rules = world_entry_support.character_rules(character: played, tables:)
  let rules =
    Rules(
      ..rules,
      quests: character_settings.QuestRules(
        ..rules.quests,
        vendors: vendor_support.stocking(creature_ids: [74_812]),
      ),
    )
  let assert Some(opened) = vendor_support.walkers_window()
    as "the window of the test is open"
  #(
    character.State(
      ..played,
      items:,
      currencies: vendor_support.credits(total: 100_000),
      window: Some(interaction.Vendor(opened:)),
    ),
    rules,
  )
}
