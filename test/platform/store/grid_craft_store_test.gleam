//// A grid craft's four saves on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The contract of `GridCraftRequest` (`genesis_prime/platform/store/store`): each request is
////   one transaction that changes everything it names or nothing, only while the character's
////   epoch is the request's and every row is as the request holds it; a character holds at most
////   one craft (`priv/migrations/0110_*`), and no craft id is given twice.
//// - Item2 14781 is material 11 and 14974 is material 100; Item2 14840 is TradeskillSchematic2
////   272's output.

import genesis_prime/character/item/currency
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/world/grid_point
import genesis_prime/platform/store/store.{
  type CurrentCraft, type HeldTradeskill, CharacterLoaded, CurrentCraft,
  HeldTradeskill, MaterialChange, SoldStack,
}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import platform/store/account_store_support.{type Stored}
import platform/store/craft_store_support
import shared/item/item_charge_support
import support/character_support
import tools/owned_test

const metal_item = 14_781

const paste_material = 100

const tradeskill = 16

const recipe = 272

const output_item = 14_840

/// What the store holds of the character, as one login finds it.
type Held {
  Held(
    epoch: store.SessionEpoch,
    stacks: List(#(Int, Int, Int, Int)),
    satchel: List(#(Int, Int)),
    tradeskills: List(HeldTradeskill),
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
    stacks: items
      |> list.filter(fn(item) { item.location == 1 })
      |> list.sort(fn(a, b) { int.compare(a.bag_index, b.bag_index) })
      |> list.map(fn(item) {
        #(item.item_guid, item.item2_id.value, item.bag_index, item.stack_count)
      }),
    satchel: materials
      |> list.filter(fn(material) { material.count > 0 })
      |> list.map(fn(material) { #(material.material_id, material.count) })
      |> list.sort(fn(a, b) { int.compare(a.0, b.0) }),
    tradeskills:,
    credits: currency.credits(currencies: currency.from_held(held: currencies)),
    craft: current_craft,
  )
}

/// Everything but the epoch, which each load raises.
fn rows(held held: Held) -> Held {
  Held(..held, epoch: character_support.epoch(1))
}

fn craft(
  stored stored: Stored,
  request request: store.GridCraftRequest,
) -> store.GridCraftAnswer {
  let assert store.ForGridCraft(answer) =
    account_store_support.ask(
      store: stored.store,
      request: store.GridCraft(request:),
    )
    as "a grid craft request is answered for the grid craft"
  answer
}

/// A character with 8 metal in the bags and 8 paste in the satchel, tradeskill 16 at 0 experience
/// and 100 credits.
fn seeded() -> Stored {
  let stored =
    account_store_support.stored_holding_credits(
      worn: character_support.row_466_items(),
      items: [
        item_charge_support.bag_item(
          item2: metal_item,
          bag_index: 0,
          count: 8,
          charges: 0,
        ),
      ],
      starting_credits: 100,
    )
  let start = held(stored:)
  craft_store_support.with_materials(
    stored:,
    epoch: start.epoch,
    currencies: [
      store.HeldCurrency(currency_type_id: currency.credits_type, amount: 100),
    ],
    satchel: [MaterialChange(material_id: paste_material, held: 0, after: 8)],
    tradeskill:,
  )
  stored
}

/// A start of recipe 272 over the seeded rows: 4 metal of the bag stack and 4 paste of the
/// satchel, each as `metal_held` and `paste_held` say they are held.
fn start(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  stack stack: Int,
  metal_held metal_held: Int,
  paste_held paste_held: Int,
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
    socket_groups: 0,
    taken: [
      SoldStack(
        item_guid: stack,
        location: 1,
        held_count: metal_held,
        sold_count: 4,
      ),
    ],
    satchel_out: [
      MaterialChange(
        material_id: paste_material,
        held: paste_held,
        after: paste_held - 4,
      ),
    ],
  )
}

fn additive(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  craft_id craft_id: Int,
  count count: Int,
  credits_held credits_held: Int,
) -> store.GridCraftRequest {
  store.AddAdditive(
    account_id: stored.account,
    character_id: stored.character_id,
    session_epoch: epoch,
    craft_id:,
    additive_count: count,
    credits_held:,
    credits_after: credits_held - 7,
    marker: grid_point.new(x: 1.25, y: -0.5),
  )
}

/// A finish of the craft: the output made at `place`, 10 experience, and the hidden recipe 201
/// found with its centre.
fn finish(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  craft_id craft_id: Int,
  count count: Int,
  experience experience: Int,
  place place: Int,
) -> store.GridCraftRequest {
  store.FinishCraft(
    account_id: stored.account,
    character_id: stored.character_id,
    session_epoch: epoch,
    craft_id:,
    additive_count: count,
    tradeskill_id: tradeskill,
    experience:,
    experience_after: experience + 10,
    satchel_in: [],
    placed: [
      store.Placed(item2_id: Item2Id(output_item), grow: [], make: [
        character_support.plain_stack(index: place, count: 4),
      ]),
    ],
    centres: [
      store.HiddenCentre(
        tradeskill_schematic2_id: 201,
        centre: grid_point.new(x: 1.5, y: -0.25),
      ),
    ],
    found: Some(201),
  )
}

fn abandon(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  craft_id craft_id: Int,
  count count: Int,
) -> store.GridCraftRequest {
  store.AbandonCraft(
    account_id: stored.account,
    character_id: stored.character_id,
    session_epoch: epoch,
    craft_id:,
    additive_count: count,
  )
}

/// Asserts the request is answered `answer` and changed no row, `request` made under the epoch
/// of the login before the check.
fn refused(
  stored stored: Stored,
  what what: String,
  answer answer: store.GridCraftAnswer,
  request request: fn(store.SessionEpoch) -> store.GridCraftRequest,
) -> Nil {
  let discovered_before = discovered(stored:)
  let before = held(stored:)
  assert craft(stored:, request: request(before.epoch)) == answer
    as { what <> ": the answer" }
  assert rows(held: held(stored:)) == rows(held: before)
    as { what <> ": no row changed" }
  assert discovered(stored:) == discovered_before
    as { what <> ": no recipe is learned and no centre kept" }
}

pub fn each_grid_craft_save_changes_everything_it_names_or_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = seeded()
  let before = held(stored:)
  let assert [#(stack, _, _, 8)] = before.stacks as "the bags hold the metal"
  assert before.satchel == [#(paste_material, 8)] && before.craft == None
  // A start over a count the bag does not hold, over one the satchel does not, or under an
  // earlier login's epoch saves nothing.
  refused(
    stored:,
    what: "a start over another stack count",
    answer: store.CraftNotSaved,
    request: fn(epoch) {
      start(
        stored:,
        epoch:,
        stack:,
        metal_held: 7,
        paste_held: 8,
        experience: 0,
      )
    },
  )
  refused(
    stored:,
    what: "a start over another satchel count",
    answer: store.CraftNotSaved,
    request: fn(epoch) {
      start(
        stored:,
        epoch:,
        stack:,
        metal_held: 8,
        paste_held: 9,
        experience: 0,
      )
    },
  )
  let late = held(stored:).epoch
  // A second login.
  let _newer = held(stored:)
  refused(
    stored:,
    what: "a start under an earlier login",
    answer: store.CraftNotSaved,
    request: fn(_) {
      start(
        stored:,
        epoch: late,
        stack:,
        metal_held: 8,
        paste_held: 8,
        experience: 0,
      )
    },
  )
  let assert store.CraftStarted(craft_id:) =
    craft(
      stored:,
      request: start(
        stored:,
        epoch: held(stored:).epoch,
        stack:,
        metal_held: 8,
        paste_held: 8,
        experience: 0,
      ),
    )
    as "the start is saved"
  let started = held(stored:)
  assert started.stacks == [#(stack, metal_item, 0, 4)]
  assert started.satchel == [#(paste_material, 4)]
  assert started.craft
    == Some(CurrentCraft(
      craft_id:,
      tradeskill_schematic2_id: recipe,
      craft_count: 1,
      additive_count: 0,
      marker: grid_point.origin,
      socket_groups: 0,
    ))
    as "the materials left and the craft is stored with its marker in the middle"
  // A second start while a craft is held: its materials stay.
  refused(
    stored:,
    what: "a second start",
    answer: store.CraftRefused(constraint: "character_current_craft_pkey"),
    request: fn(epoch) {
      start(
        stored:,
        epoch:,
        stack:,
        metal_held: 4,
        paste_held: 4,
        experience: 0,
      )
    },
  )
  // An additive: the credits and the marker together, only over the craft and the count named.
  refused(
    stored:,
    what: "an additive over other credits",
    answer: store.CraftNotSaved,
    request: fn(epoch) {
      additive(stored:, epoch:, craft_id:, count: 0, credits_held: 99)
    },
  )
  refused(
    stored:,
    what: "an additive over another count",
    answer: store.CraftNotSaved,
    request: fn(epoch) {
      additive(stored:, epoch:, craft_id:, count: 1, credits_held: 100)
    },
  )
  assert craft(
      stored:,
      request: additive(
        stored:,
        epoch: held(stored:).epoch,
        craft_id:,
        count: 0,
        credits_held: 100,
      ),
    )
    == store.AdditiveAdded
  let added = held(stored:)
  assert added.credits == 93
  assert added.craft
    == Some(CurrentCraft(
      craft_id:,
      tradeskill_schematic2_id: recipe,
      craft_count: 1,
      additive_count: 1,
      marker: grid_point.new(x: 1.25, y: -0.5),
      socket_groups: 0,
    ))
  // A finish over another count, another experience, another craft, or at a taken place: the
  // craft stays and nothing is given.
  refused(
    stored:,
    what: "a finish over another additive count",
    answer: store.CraftNotSaved,
    request: fn(epoch) {
      finish(stored:, epoch:, craft_id:, count: 0, experience: 0, place: 1)
    },
  )
  refused(
    stored:,
    what: "a finish over another experience",
    answer: store.CraftNotSaved,
    request: fn(epoch) {
      finish(stored:, epoch:, craft_id:, count: 1, experience: 5, place: 1)
    },
  )
  refused(
    stored:,
    what: "a finish at a taken place",
    answer: store.CraftRefused(constraint: "character_item_one_per_slot"),
    request: fn(epoch) {
      finish(stored:, epoch:, craft_id:, count: 1, experience: 0, place: 0)
    },
  )
  let assert store.CraftFinished(made: [store.HeldItem(item_guid: made, ..)]) =
    craft(
      stored:,
      request: finish(
        stored:,
        epoch: held(stored:).epoch,
        craft_id:,
        count: 1,
        experience: 0,
        place: 1,
      ),
    )
    as "the finish is saved"
  let finished = held(stored:)
  assert finished.craft == None as "the craft is gone"
  assert finished.stacks
    == [#(stack, metal_item, 0, 4), #(made, output_item, 1, 4)]
    as "the item is given and no material leaves"
  assert finished.satchel == [#(paste_material, 4)]
  // The load gives Cooking with the tradeskill the craft raised.
  assert finished.tradeskills
    == [
      HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
      HeldTradeskill(tradeskill_id: tradeskill, experience: 10, active: True),
    ]
  // An abandon removes the craft and nothing comes back; with none it changes nothing.
  refused(
    stored:,
    what: "an abandon with no craft",
    answer: store.CraftNotSaved,
    request: fn(epoch) { abandon(stored:, epoch:, craft_id:, count: 1) },
  )
  let assert store.CraftStarted(craft_id: next) =
    craft(
      stored:,
      request: start(
        stored:,
        epoch: held(stored:).epoch,
        stack:,
        metal_held: 4,
        paste_held: 4,
        experience: 10,
      ),
    )
    as "a second craft starts after the first ended"
  let before_abandon = held(stored:)
  assert craft(
      stored:,
      request: abandon(
        stored:,
        epoch: before_abandon.epoch,
        craft_id: next,
        count: 0,
      ),
    )
    == store.CraftAbandoned
  let abandoned = held(stored:)
  assert abandoned.craft == None
    && abandoned.stacks == before_abandon.stacks
    && abandoned.satchel == before_abandon.satchel
    as "the craft goes and the materials are not given back"
  account_store_support.stop(stored.store)
}

pub fn a_late_grid_craft_save_changes_nothing_on_a_later_craft_of_the_same_recipe_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = seeded()
  let assert [#(stack, _, _, _)] = held(stored:).stacks
  let assert store.CraftStarted(craft_id: first) =
    craft(
      stored:,
      request: start(
        stored:,
        epoch: held(stored:).epoch,
        stack:,
        metal_held: 8,
        paste_held: 8,
        experience: 0,
      ),
    )
    as "the first craft starts"
  assert craft(
      stored:,
      request: abandon(
        stored:,
        epoch: held(stored:).epoch,
        craft_id: first,
        count: 0,
      ),
    )
    == store.CraftAbandoned
  let assert store.CraftStarted(craft_id: second) =
    craft(
      stored:,
      request: start(
        stored:,
        epoch: held(stored:).epoch,
        stack:,
        metal_held: 4,
        paste_held: 4,
        experience: 0,
      ),
    )
  assert second != first as "a craft id is never given twice"
  list.each(
    [
      #("an additive", fn(epoch) {
        additive(stored:, epoch:, craft_id: first, count: 0, credits_held: 100)
      }),
      #("a finish", fn(epoch) {
        finish(
          stored:,
          epoch:,
          craft_id: first,
          count: 0,
          experience: 0,
          place: 1,
        )
      }),
      #("an abandon", fn(epoch) {
        abandon(stored:, epoch:, craft_id: first, count: 0)
      }),
    ],
    fn(row) {
      refused(
        stored:,
        what: row.0 <> " of the first craft",
        answer: store.CraftNotSaved,
        request: row.1,
      )
    },
  )
  account_store_support.stop(stored.store)
}

/// The recipes and the hidden centres a login finds the character holds.
fn discovered(stored stored: Stored) -> #(List(Int), List(store.HiddenCentre)) {
  let assert CharacterLoaded(schematics:, hidden_centres:, ..) =
    account_store_support.load_character(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
    as "the character loads"
  #(schematics, hidden_centres)
}

/// The experience a login found the character holds in the tradeskill.
fn experience_of(held held: Held) -> Int {
  let assert Ok(entry) =
    list.find(held.tradeskills, fn(entry) { entry.tradeskill_id == tradeskill })
    as "the character holds the tradeskill"
  entry.experience
}

pub fn a_finish_saves_the_recipe_it_found_and_keeps_each_centre_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = seeded()
  let at = fn(schematic, x, y) {
    store.HiddenCentre(
      tradeskill_schematic2_id: schematic,
      centre: grid_point.new(x:, y:),
    )
  }
  let finishing = fn(craft_id, place, centres, found) {
    let before = held(stored:)
    let assert store.FinishCraft(..) as request =
      finish(
        stored:,
        epoch: before.epoch,
        craft_id:,
        count: 0,
        experience: experience_of(held: before),
        place:,
      )
    store.FinishCraft(..request, centres:, found:)
  }
  let started = fn() {
    let before = held(stored:)
    let assert [#(stack, _, _, metal), ..] =
      list.filter(before.stacks, fn(stack) { stack.1 == metal_item })
    let assert Ok(#(_, paste)) =
      list.find(before.satchel, fn(row) { row.0 == paste_material })
    let assert store.CraftStarted(craft_id:) =
      craft(
        stored:,
        request: start(
          stored:,
          epoch: before.epoch,
          stack:,
          metal_held: metal,
          paste_held: paste,
          experience: experience_of(held: before),
        ),
      )
      as "the start saves"
    craft_id
  }
  let first = started()
  let assert store.CraftFinished(..) =
    craft(
      stored:,
      request: finishing(
        first,
        1,
        [at(201, 1.5, -0.25), at(204, 0.5, 2.0)],
        Some(201),
      ),
    )
    as "the finish saves"
  let #(schematics, centres) = discovered(stored:)
  assert schematics == [201] as "the recipe found is learned"
  assert centres == [at(201, 1.5, -0.25), at(204, 0.5, 2.0)]
  let second = started()
  let assert store.CraftFinished(..) =
    craft(
      stored:,
      request: finishing(
        second,
        2,
        [at(201, 9.0, 9.0), at(207, 3.0, 3.0)],
        None,
      ),
    )
    as "a later finish saves"
  assert discovered(stored:)
    == #([201], [at(201, 1.5, -0.25), at(204, 0.5, 2.0), at(207, 3.0, 3.0)])
    as "a stored centre never moves"
}
