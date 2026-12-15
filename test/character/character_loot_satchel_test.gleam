//// The take of a held crafting material through the character's rule
//// (`genesis_prime/character/character_rule`): the supply satchel takes it, the store is asked to
//// save the counts, and only the store's answer tells the client. Expected values come from these
//// places.
//// - `opcode.0x199` (handler 0x1403c0d70): the client keeps the count 0x0199 names and raises its
////   own loot toast from the count's rise, so a saved take sends 0x0199 and then the answer to the
////   looter 0x08A5, and no 0x0111 or 0x017F for a drop the satchel took.
//// - A take the store did not save leaves the drop held and the client's count as it was
////   (the held drop lives in the character's state until the store has answered; Jim's decision of
////   2026-12-11 in `character_loot_take_test`).
//// - Material 11 is TradeskillMaterial row 11, whose `item2IdStatRevolution` is Item2 14781.

import character/character_loot_support as loot
import character/character_take_support as take_support
import genesis_prime/character/character
import genesis_prime/character/character_rule.{Ask}
import genesis_prime/platform/store/store.{HeldMaterial, MaterialChange}
import gleam/list
import support/character_rule_driver_support as driver
import tools/owned_test

const omniplasm = 14_781

const omniplasm_material = 11

pub fn an_update_follows_a_save_not_a_request_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  let held =
    character.State(
      ..take_support.holding(state: player.character, drops: [
        #(omniplasm, 3, 1.0),
      ]),
      materials: [HeldMaterial(material_id: omniplasm_material, count: 4)],
    )
  let drop = take_support.drop_at(state: held, index: 0)
  let #(asked, outs) =
    take_support.input(state: held, rules:, message: take_support.take(drop:))
  let assert Ok(Ask(
    request: store.Items(store.BuyFromVendor(satchel:, make:, grow:, ..)),
    ..,
  )) = list.last(outs)
    as "the take asks the store to save the satchel's count, not to make a bag stack"
  assert satchel
    == [MaterialChange(material_id: omniplasm_material, held: 4, after: 7)]
  assert make == [] && grow == []
  assert loot.written(outs:) == []
    as "nothing is written before the store has answered: a request sends no 0x0199"
  assert asked.materials
    == [HeldMaterial(material_id: omniplasm_material, count: 4)]
    as "the character's count is raised by the answer, not by the request"
  // The store saved it.
  let #(done, outs) =
    take_support.input(
      state: asked,
      rules:,
      message: loot.answered(store.Bought(amount: 0, made: [])),
    )
  assert loot.ids(outs:) == [0x0199, 0x08A5]
    as "opcode.0x199: the new count, then the answer to the looter; no 0x0111 and no 0x017F"
  assert done.materials
    == [HeldMaterial(material_id: omniplasm_material, count: 7)]
    as "the character holds the count the store saved"
  assert done.items == held.items as "the bags did not change"
  assert done.loot_holder.drops == [] as "the entry left the holder"
  // The same take, when the store did not save it.
  {
    let #(player, rules) = driver.a_player_with(quests: [])
    let held =
      character.State(
        ..take_support.holding(state: player.character, drops: [
          #(omniplasm, 3, 1.0),
        ]),
        materials: [HeldMaterial(material_id: omniplasm_material, count: 4)],
      )
    let drop = take_support.drop_at(state: held, index: 0)
    let #(asked, _) =
      take_support.input(state: held, rules:, message: take_support.take(drop:))
    list.each(
      [
        loot.answered(store.ItemsNotSaved),
        loot.answered(store.SaveRefused(
          constraint: "character_supply_satchel_count_fits_16_bits",
        )),
      ],
      fn(message) {
        let #(after, outs) = take_support.input(state: asked, rules:, message:)
        assert !list.contains(loot.ids(outs:), 0x0199)
          as "no update goes out for a count the store did not save"
        assert after.materials
          == [HeldMaterial(material_id: omniplasm_material, count: 4)]
          as "the client's count and the character's are as they were"
        assert after.loot_holder.drops == [drop] as "the drop stays held"
      },
    )
  }
}
