//// A circuit craft's saves and the circuit vendors' rows on the real store, against a migrated
//// database of the test's own (`test/support/database_support.gleam`). Expected values come from
//// these places.
//// - The contract of `GridCraftRequest` (`genesis_prime/platform/store/store`): each request is
////   one transaction that changes everything it names or nothing.
//// - Item2 81830 and 81870 are materials 179 and 256, the power core 84107 is material 133;
////   TradeskillSchematic2 5617 makes 81404 from the first two.
//// - `0x14059c630`: a power core may be held in the bank (location 2) or the realm's shared bank (location 10).

import genesis_prime/character/item/currency
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/world/grid_point
import genesis_prime/platform/store/store.{
  type CurrentCraft, CharacterLoaded, CurrentCraft, MaterialChange, NewItem,
  SoldStack,
}
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support.{type Stored}
import platform/store/craft_store_support
import support/character_support
import tools/owned_test

const recipe = 5617

const output_item = 81_404

const core_item = 84_107

const core_material = 133

const tradeskill = 1

const air_fire = 33

const realm_bank = store.realm_bank_location

/// What the store holds of the character, as one login finds it.
type Held {
  Held(
    epoch: store.SessionEpoch,
    items: List(#(Int, Int, Int, Int)),
    satchel: List(#(Int, Int)),
    experience: List(Int),
    credits: Int,
    craft: Option(CurrentCraft),
  )
}

fn held(stored stored: Stored) -> Held {
  let assert CharacterLoaded(
    session_epoch:,
    items:,
    materials:,
    tradeskills:,
    currencies:,
    current_craft:,
    ..,
  ) =
    account_store_support.load_character(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
    as "the character loads"
  Held(
    epoch: session_epoch,
    items: items
      |> list.filter(fn(item) {
        list.contains([1, 2, realm_bank], item.location)
      })
      |> list.map(fn(item) {
        #(item.item_guid, item.item2_id.value, item.location, item.stack_count)
      }),
    satchel: materials
      |> list.filter(fn(material) { material.count > 0 })
      |> list.map(fn(material) { #(material.material_id, material.count) }),
    // The load stores Cooking beside what the character learned.
    experience: tradeskills
      |> list.filter(fn(skill) { skill.tradeskill_id == tradeskill })
      |> list.map(fn(skill) { skill.experience }),
    credits: currency.credits(currencies: currency.from_held(held: currencies)),
    craft: current_craft,
  )
}

/// Everything but the epoch, which each load raises.
fn rows(held held: Held) -> Held {
  Held(..held, epoch: character_support.epoch(1))
}

/// A character with 1 core in the satchel, one in the bank, tradeskill 1 at 0 experience, 5,000
/// credits and a circuit craft of recipe 5617 held.
fn seeded() -> #(Stored, Int) {
  let stored =
    account_store_support.stored_holding_credits(
      worn: character_support.row_466_items(),
      items: [
        NewItem(
          item2_id: Item2Id(core_item),
          location: 2,
          bag_index: 0,
          stack_count: 1,
          charges: 0,
        ),
      ],
      starting_credits: 5000,
    )
  let start = held(stored:)
  craft_store_support.with_materials(
    stored:,
    epoch: start.epoch,
    currencies: [
      store.HeldCurrency(currency_type_id: currency.credits_type, amount: 5000),
    ],
    satchel: [MaterialChange(material_id: core_material, held: 0, after: 1)],
    tradeskill:,
  )
  let assert store.CraftStarted(craft_id:) =
    craft_store_support.craft(
      stored:,
      request: begun(stored:, epoch: held(stored:).epoch, experience: 0),
    )
    as "the craft is saved"
  #(stored, craft_id)
}

/// A start of the craft by a character whose tradeskill holds `experience`.
fn begun(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  experience experience: Int,
) -> store.GridCraftRequest {
  store.StartCraft(
    account_id: stored.account,
    character_id: stored.character_id,
    session_epoch: epoch,
    tradeskill_id: tradeskill,
    experience:,
    tradeskill_schematic2_id: recipe,
    craft_count: 1,
    socket_groups: air_fire,
    taken: [],
    satchel_out: [],
  )
}

const made_with =
  store.Crafted(
    core_item2_id: Item2Id(core_item),
    property_ids: [32, 34, 0, 0, 0],
    charges: [1, 0, 0, 0, 0],
    charge_step: 32,
    split: 0,
    crafter_character_id: 3,
  )

/// A finish of the craft `craft_id` that takes `taken` and `satchel`, makes the item and adds 20
/// to the tradeskill's `experience`.
fn finish(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  craft_id craft_id: Int,
  credits_held credits_held: Int,
  taken taken: List(store.SoldStack),
  satchel satchel: List(store.MaterialChange),
  place place: Int,
  experience experience: Int,
) -> store.GridCraftRequest {
  store.FinishCircuit(
    account_id: stored.account,
    character_id: stored.character_id,
    session_epoch: epoch,
    craft_id:,
    credits_held:,
    credits_after: credits_held - 1275,
    tradeskill_id: tradeskill,
    experience:,
    experience_after: experience + 20,
    taken:,
    satchel:,
    placed: [
      store.Placed(item2_id: Item2Id(output_item), grow: [], make: [
        store.NewStack(
          location: 1,
          bag_index: place,
          stack_count: 1,
          words: store.ItemWords(..store.plain_words, crafted: Some(made_with)),
        ),
      ]),
    ],
  )
}

fn satchel_core(held_count held_count: Int) -> store.MaterialChange {
  MaterialChange(
    material_id: core_material,
    held: held_count,
    after: held_count - 1,
  )
}

pub fn a_circuit_start_stores_the_elements_and_a_login_offers_the_craft_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(stored, craft_id) = seeded()
  assert held(stored:).craft
    == Some(CurrentCraft(
      craft_id:,
      tradeskill_schematic2_id: recipe,
      craft_count: 1,
      additive_count: 0,
      marker: grid_point.origin,
      socket_groups: air_fire,
    ))
    as "the login reads the craft with the element of each socket"
}

pub fn a_circuit_finish_takes_the_core_and_the_credits_or_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(stored, craft_id) = seeded()
  let before = held(stored:)
  let assert [#(bank_core, _, 2, 1)] =
    list.filter(before.items, fn(item) { item.2 == 2 })
    as "the bank holds the other core"
  let from_bank = [
    SoldStack(item_guid: bank_core, location: 2, held_count: 1, sold_count: 1),
  ]
  let refused = fn(what: String, request) {
    let before = held(stored:)
    assert craft_store_support.craft(stored:, request: request(before.epoch))
      == store.CraftNotSaved
      as { what <> ": not saved" }
    assert rows(held: held(stored:)) == rows(held: before)
      as { what <> ": no row changed" }
  }
  refused("another craft", fn(epoch) {
    finish(
      stored:,
      epoch:,
      craft_id: craft_id + 1,
      credits_held: 5000,
      taken: [],
      satchel: [satchel_core(held_count: 1)],
      place: 3,
      experience: 0,
    )
  })
  refused("credits not as held", fn(epoch) {
    finish(
      stored:,
      epoch:,
      craft_id:,
      credits_held: 4999,
      taken: [],
      satchel: [satchel_core(held_count: 1)],
      place: 3,
      experience: 0,
    )
  })
  refused("a satchel count not as held", fn(epoch) {
    finish(
      stored:,
      epoch:,
      craft_id:,
      credits_held: 5000,
      taken: [],
      satchel: [satchel_core(held_count: 2)],
      place: 3,
      experience: 0,
    )
  })
  refused("a bank stack not as held", fn(epoch) {
    finish(
      stored:,
      epoch:,
      craft_id:,
      credits_held: 5000,
      taken: [
        SoldStack(
          item_guid: bank_core,
          location: 2,
          held_count: 2,
          sold_count: 1,
        ),
      ],
      satchel: [],
      place: 3,
      experience: 0,
    )
  })
  // The core from the bank.
  let assert store.CraftFinished(made: [made]) =
    craft_store_support.craft(
      stored:,
      request: finish(
        stored:,
        epoch: held(stored:).epoch,
        craft_id:,
        credits_held: 5000,
        taken: from_bank,
        satchel: [],
        place: 3,
        experience: 0,
      ),
    )
    as "the finish is saved"
  assert made.words.crafted == Some(made_with)
  let after = held(stored:)
  assert after.items == [#(made.item_guid, output_item, 1, 1)]
    as "the bank core is gone and the item is made"
  assert after.satchel == [#(core_material, 1)]
  assert after.experience == [20]
    && after.credits == 3725
    && after.craft == None
  // The craft has ended: the same request finishes nothing.
  refused("a craft finished", fn(epoch) {
    finish(
      stored:,
      epoch:,
      craft_id:,
      credits_held: 3725,
      taken: [],
      satchel: [satchel_core(held_count: 1)],
      place: 3,
      experience: 20,
    )
  })
  // The core from the satchel, of a second craft.
  let assert store.CraftStarted(craft_id: second) =
    craft_store_support.craft(
      stored:,
      request: begun(stored:, epoch: held(stored:).epoch, experience: 20),
    )
    as "a second craft"
  let assert store.CraftFinished(made: [_]) =
    craft_store_support.craft(
      stored:,
      request: finish(
        stored:,
        epoch: held(stored:).epoch,
        craft_id: second,
        credits_held: 3725,
        taken: [],
        satchel: [satchel_core(held_count: 1)],
        place: 4,
        experience: 20,
      ),
    )
    as "the second finish is saved"
  let last = held(stored:)
  assert last.satchel == [] && last.credits == 2450 && last.craft == None
}

pub fn a_circuit_finish_takes_a_core_from_the_realm_bank_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(stored, craft_id) = seeded()
  let before = held(stored:)
  let assert [#(core, _, 2, 1)] =
    list.filter(before.items, fn(item) { item.2 == 2 })
    as "the bank holds a core"
  assert account_store_support.ask(
      store: stored.store,
      request: store.Items(
        store.MoveItems(
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch: before.epoch,
          moves: [
            store.ItemMove(
              item_guid: core,
              from: store.ItemPlace(location: 2, bag_index: 0),
              to: store.ItemPlace(location: realm_bank, bag_index: 0),
              flags_set: 0,
              durability_lost: 0,
            ),
          ],
        ),
      ),
    )
    == store.ForItems(store.ItemsSaved)
    as "the core moves to the realm bank"
  let moved = held(stored:)
  assert moved.items == [#(core, core_item, realm_bank, 1)]
  let assert store.CraftFinished(made: [made]) =
    craft_store_support.craft(
      stored:,
      request: finish(
        stored:,
        epoch: moved.epoch,
        craft_id:,
        credits_held: 5000,
        taken: [
          SoldStack(
            item_guid: core,
            location: realm_bank,
            held_count: 1,
            sold_count: 1,
          ),
        ],
        satchel: [],
        place: 3,
        experience: 0,
      ),
    )
    as "the finish is saved"
  let after = held(stored:)
  assert after.items == [#(made.item_guid, output_item, 1, 1)]
    as "the realm bank's core is gone and the item is made"
  assert after.satchel == [#(core_material, 1)]
    && after.credits == 3725
    && after.craft == None
}
