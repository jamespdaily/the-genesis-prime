//// A click on a converting creature: the request 0x07EA {unit, 40 or 41} and the window it
//// leaves for 0x00D7. Expected values come from these places.
//// - `Creature2.resourceConversionGroupId`: the client clicks with kind 40 when the group
////   converts to items and 41 when it converts to reputation, within 6.0 (plus the 3.0 a
////   request may add, `opcode.0x7ea`), opens its window itself and sends 0x00D7 with no
////   creature id, so the server holds the window.
//// - `ResourceConversion` rows 18 (creature 13546) and 44 (creature 69025), as
////   `conversion_support` states them.

import genesis_prime/platform/store/store
import gleam/list
import support/character_rule_driver_support as driver
import support/conversion_support as converters
import tools/owned_test

/// The edge gap a request is answered up to.
const reach = 9.0

/// The conversion each kind of row asks, for one turn.
fn notes() -> converters.Held {
  converters.Held(..converters.nothing(), items: [
    converters.stack(
      guid: 1,
      item2_id: 6998,
      location: 1,
      bag_index: 0,
      count: 5,
    ),
    converters.stack(
      guid: 2,
      item2_id: 42_569,
      location: 1,
      bag_index: 1,
      count: 40,
    ),
  ])
}

/// What a click of `kind` on `creature_id` then the conversion `conversion_id`, from `gap`
/// away, asks the store to save.
fn converted(
  creature_id creature_id: Int,
  kind kind: Int,
  conversion_id conversion_id: Int,
  amount amount: Int,
  gap gap: Float,
) -> List(store.ItemsRequest) {
  let #(state, rules) = converters.entered(held: notes())
  let near = converters.facts(creature_id:, gap: 1.0)
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      converters.click(kind:, facts: near),
    ])
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      converters.convert(
        conversion_id:,
        amount:,
        facts: converters.facts(creature_id:, gap:),
      ),
    ])
  converters.saves(outs:)
}

pub fn a_converter_click_holds_the_window_only_for_its_kind_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        converters.item_to_reputation_converter,
        converters.convert_rep_kind,
        18,
        1,
        1.0,
        True,
        "a group that gives reputation is clicked with kind 41",
      ),
      #(
        converters.item_to_item_converter,
        converters.convert_item_kind,
        44,
        30,
        1.0,
        True,
        "a group that gives items is clicked with kind 40",
      ),
      #(
        converters.item_to_item_converter,
        converters.convert_item_kind,
        44,
        30,
        reach -. 0.1,
        True,
        "just within the reach the window still serves",
      ),
      #(
        converters.item_to_reputation_converter,
        converters.convert_item_kind,
        18,
        1,
        1.0,
        False,
        "kind 40 on a group that gives reputation holds no window",
      ),
      #(
        converters.item_to_item_converter,
        converters.convert_rep_kind,
        44,
        30,
        1.0,
        False,
        "kind 41 on a group that gives items holds no window",
      ),
      #(
        // Dorian Walker, whose row names no conversion group.
        74_812,
        converters.convert_item_kind,
        44,
        30,
        1.0,
        False,
        "a creature with no conversion group holds no window",
      ),
      #(
        converters.item_to_item_converter,
        converters.convert_item_kind,
        44,
        30,
        reach +. 0.1,
        False,
        "a player who walked away is refused",
      ),
    ],
    fn(row) {
      let #(creature_id, kind, conversion_id, amount, gap, asks, why) = row
      let asked = converted(creature_id:, kind:, conversion_id:, amount:, gap:)
      assert list.length(asked)
        == case asks {
          True -> 1
          False -> 0
        }
        as why
    },
  )
}
