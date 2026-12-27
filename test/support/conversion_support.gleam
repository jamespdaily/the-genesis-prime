//// A character beside a converting creature for the tests of the conversion's rule, on the
//// client's committed rows. The creatures and their rows (Creature2
//// `resourceConversionGroupId`, then ResourceConversion):
//// - 13546, group 11: row 18, 1 of Item2 6998 for 20 reputation with faction 260 (kind 41).
//// - 69025, group 29: row 44, 30 of Item2 42569 for 1 of Item2 50719 (kind 40).
//// - 70419, group 30: row 46, 1 of account currency 14 for 50 reputation with faction 1323
////   (kind 41).
//// - 71753, group 44: row 60, Item2 81325 into itself (kind 40).

import character/world_entry_support
import genesis_prime/character/account_currency
import genesis_prime/character/character
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_rule.{type Out, type Rules, Ask}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/character/reputation_standing
import genesis_prime/data/message/conversion_asked
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/resource_convert.{ResourceConvert}
import genesis_prime/data/table/id.{Creature2Id, Item2Id}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/unit/unit_facts.{type Facts}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import support/item_builder
import support/vendor_support

/// The unit the converting creature is in the player's picture.
pub const unit = 40

/// The converting creatures of the header.
pub const note_to_reputation_converter = 70_419

pub const item_to_reputation_converter = 13_546

pub const item_to_item_converter = 69_025

pub const own_item_converter = 71_753

/// The kinds of the client's click (`Creature2.resourceConversionGroupId`).
pub const convert_item_kind = 40

pub const convert_rep_kind = 41

/// What a character holds beside its items.
pub type Held {
  Held(
    items: List(HeldItem),
    currencies: List(store.HeldCurrency),
    account_currencies: List(store.HeldAccountCurrency),
    standings: List(store.HeldReputation),
    materials: List(store.HeldMaterial),
  )
}

/// Holding nothing.
pub fn nothing() -> Held {
  Held(
    items: [],
    currencies: [],
    account_currencies: [],
    standings: [],
    materials: [],
  )
}

/// A stack of `count` of an Item2 at a place.
pub fn stack(
  guid guid: Int,
  item2_id item2_id: Int,
  location location: Int,
  bag_index bag_index: Int,
  count count: Int,
) -> HeldItem {
  store.HeldItem(
    ..item_builder.held_item(),
    item_guid: guid,
    item2_id: Item2Id(item2_id),
    location:,
    bag_index:,
    stack_count: count,
  )
}

/// A level 3 Exile holding `held`, played into the world with no window open.
pub fn entered(held held: Held) -> #(character.State, Rules) {
  let tables = fixture_tables.shared()
  let loaded = world_entry_support.character(class: 1, faction: 167, level: 3)
  let #(_, played, _) =
    world_entry_support.entry_holding_played(
      tables:,
      character: loaded,
      items: held.items,
    )
  let rules = world_entry_support.character_rules(character: played, tables:)
  #(
    character.State(
      ..played,
      items: held.items,
      currencies: currency.from_held(held.currencies),
      account_currencies: account_currency.from_held(held.account_currencies),
      standings: reputation_standing.from_held(held.standings),
      materials: held.materials,
    ),
    rules,
  )
}

/// The facts of the player beside the creature `creature_id`, `gap` from its edge.
pub fn facts(creature_id creature_id: Int, gap gap: Float) -> Facts {
  let picture = vendor_support.picture_with_walker(gap:)
  let assert Ok(shown.ShownCreature(..) as walker) =
    dict.get(picture, vendor_support.walker_unit)
    as "the support's picture holds its creature"
  let creature =
    shown.ShownCreature(..walker, creature_id: Creature2Id(creature_id))
  facts_support.at(picture: dict.from_list([#(unit, creature)]), now_ms: 0)
}

/// The click of `kind` on the creature.
pub fn click(kind kind: Int, facts facts: Facts) -> character_message.Message {
  character_message.Forwarded(
    seq: 1,
    intent: intent_character.Interaction(
      interaction.RequestAsked(InteractionRequest(unit_id: unit, kind:)),
    ),
    facts:,
  )
}

/// The client's 0x00D7 for `amount` of the source of the conversion, with no item's guid.
pub fn convert(
  conversion_id conversion_id: Int,
  amount amount: Int,
  facts facts: Facts,
) -> character_message.Message {
  asked(conversion_id:, amount:, item_guid: 0, facts:)
}

/// The client's 0x00D7.
pub fn asked(
  conversion_id conversion_id: Int,
  amount amount: Int,
  item_guid item_guid: Int,
  facts facts: Facts,
) -> character_message.Message {
  character_message.Forwarded(
    seq: 2,
    intent: intent_character.Conversion(
      conversion_asked.ResourceConvert(ResourceConvert(
        conversion_id:,
        amount:,
        item_guid:,
      )),
    ),
    facts:,
  )
}

/// A character holding `held` that has clicked `creature_id` with `kind`, beside it.
pub fn at_the_window(
  held held: Held,
  creature_id creature_id: Int,
  kind kind: Int,
) -> #(character.State, Rules, Facts) {
  let #(state, rules) = entered(held:)
  let facts = facts(creature_id:, gap: 1.0)
  let #(state, _) =
    driver.steps(state:, rules:, messages: [click(kind:, facts:)])
  #(state, rules, facts)
}

/// The store's answer to the request.
pub fn answer(answer answer: store.ItemsAnswer) -> character_message.Message {
  character_message.Answered(outcome: Answered(answer: store.ForItems(answer:)))
}

/// The conversion the outs ask the store to save, when they ask for one.
pub fn saves(outs outs: List(Out)) -> List(store.ItemsRequest) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request: store.Items(store.ConvertResource(..) as request), ..) ->
        Ok(request)
      _ -> Error(Nil)
    }
  })
}
