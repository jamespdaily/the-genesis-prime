//// A plain craft on the real store, against a migrated database of the test's own
//// (`test/support/database_support.gleam`). Expected values come from these places.
//// - The contract of `CraftItem` (`genesis_prime/platform/store/store`): one request takes the
////   materials from the stacks and the satchel, gives the output by growing a held stack or
////   making a new one, and raises the tradeskill's experience, all in one transaction, only
////   while the character's epoch is the request's and every row is as the request holds it; a
////   request that does not match is answered `ItemsNotSaved` and changes no row, and a refusal of
////   the database (the unique key `character_item_one_per_slot` of `priv/migrations/0019_*`,
////   checked at the statement's end, so a made stack at the place a taken stack frees is
////   allowed) rolls the whole request back.
//// - The cast rule's craft cast writes nothing: its last go raises `Completed` and the character's
////   one request follows it, so a logout before the go leaves every row as it was
////   (`opcode.0x852`: the client's craft is a cast of Spell4 70386 of castTime 2500).
//// - Each login raises the session epoch (`loot_save_test`), so a request made under an older
////   epoch is not saved.
//// - Item2 14781 and 14982 are the materials 11 and 107 (the satchel's ids); Item2 14892 is a
////   recipe's output (maxStackCount 50), TradeskillSchematic2 1243 of tradeskill 16.

import genesis_prime/character/item/currency
import genesis_prime/character/vendor/vendor_purchase.{Asks}
import genesis_prime/data/message/tradeskill_craft.{TradeskillCraft}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type HeldItem, type HeldTradeskill, CharacterLoaded, ForItems, ForTradeskills,
  HeldItem, HeldTradeskill, ItemsNotSaved, MaterialChange, Placed, SaveRefused,
  SoldStack, StackGrowth, StacksMade, TradeskillsSaved,
}
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/craft_spell
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import gleam/int
import gleam/list
import gleam/set
import platform/store/account_store_support.{type Stored}
import shared/item/item_charge_support
import support/character_support
import support/character_tables
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support

const metal_item = 14_781

const cloth_item = 14_982

const output_item = 14_892

const metal_material = 11

const cloth_material = 107

const tradeskill = 16

const plain = 1243

/// What the store holds of the character, as one login finds it: its epoch, the bags' stacks
/// (guid, Item2, bag index, count) by place, the satchel's counts above 0 and the tradeskills.
type Held {
  Held(
    epoch: store.SessionEpoch,
    stacks: List(#(Int, Int, Int, Int)),
    satchel: List(#(Int, Int)),
    tradeskills: List(HeldTradeskill),
  )
}

fn held(stored stored: Stored) -> Held {
  let assert CharacterLoaded(
    session_epoch:,
    items:,
    materials:,
    tradeskills:,
    ..,
  ) =
    account_store_support.load_character(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
    as "the character loads"
  let stacks =
    items
    |> list.filter(fn(item: HeldItem) { item.location == 1 })
    |> list.sort(fn(a, b) { int.compare(a.bag_index, b.bag_index) })
    |> list.map(fn(item) {
      #(item.item_guid, item.item2_id.value, item.bag_index, item.stack_count)
    })
  let satchel =
    materials
    |> list.filter(fn(material) { material.count > 0 })
    |> list.map(fn(material) { #(material.material_id, material.count) })
  Held(epoch: session_epoch, stacks:, satchel:, tradeskills:)
}

/// Everything but the epoch, which each load raises.
fn rows(
  held held: Held,
) -> #(List(#(Int, Int, Int, Int)), List(#(Int, Int)), List(HeldTradeskill)) {
  #(held.stacks, held.satchel, held.tradeskills)
}

/// A character with 6 metal and 2 cloth in the bags (places 0 and 1) and 6 metal and 2 cloth in
/// the satchel, and tradeskill 16 at 0 experience: the materials of Item2 14892's recipe
/// (TradeskillSchematic2 1243), 10 metal and 4 cloth, are held over both.
fn seeded() -> Stored {
  // With no starting credits the character has no credits row, so the purchase that fills the
  // satchel (a drop, no cost) is made over the 0 credits it holds.
  let stored =
    account_store_support.stored_holding_credits(
      worn: character_support.row_466_items(),
      items: [
        item_charge_support.bag_item(
          item2: metal_item,
          bag_index: 0,
          count: 6,
          charges: 0,
        ),
        item_charge_support.bag_item(
          item2: cloth_item,
          bag_index: 1,
          count: 2,
          charges: 0,
        ),
      ],
      starting_credits: 0,
    )
  let epoch = held(stored:).epoch
  let tables = character_tables.shared()
  let assert Ok(Asks(purchase:, ..)) =
    vendor_purchase.looted(
      item2_id: Item2Id(1039),
      count: 1,
      materials: [],
      items: [],
      currencies: currency.from_held(held: []),
      tables:,
      now_unix_ms: 1_745_526_400_000,
      logged: set.new(),
    )
    as "the bags have room for the drop"
  let purchase =
    vendor_purchase.Purchase(
      ..vendor_purchase.rolled(purchase:, tables:, entropy: <<>>),
      satchel: [
        MaterialChange(material_id: metal_material, held: 0, after: 6),
        MaterialChange(material_id: cloth_material, held: 0, after: 2),
      ],
      grow: [],
      make: [],
    )
  let assert ForItems(store.Bought(..)) =
    account_store_support.ask(
      store: stored.store,
      request: vendor_purchase.request(
        purchase:,
        account_id: stored.account,
        character_id: stored.character_id,
        session_epoch: epoch,
      ),
    )
    as "the satchel is filled"
  assert account_store_support.ask(
      store: stored.store,
      request: store.Tradeskills(
        store.SaveTradeskills(
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch: epoch,
          changes: [
            HeldTradeskill(
              tradeskill_id: tradeskill,
              experience: 0,
              active: True,
            ),
          ],
        ),
      ),
    )
    == ForTradeskills(TradeskillsSaved)
    as "the tradeskill is saved"
  stored
}

/// The first craft of the seeded character, under `epoch`, over the bag stacks `stacks` (the
/// metal's, then the cloth's): 10 metal (6 of the satchel, 4 of the bag's 6) and 4 cloth (2 of
/// the satchel, the bag's 2), the output made at place 1 the cloth frees, 10 experience. The
/// request holds the bag's metal as `metal_held`.
fn first(
  stored stored: Stored,
  stacks stacks: List(#(Int, Int, Int, Int)),
  epoch epoch: store.SessionEpoch,
  metal_held metal_held: Int,
) -> store.Request {
  let assert [#(metal, _, _, _), #(cloth, _, _, _)] = stacks
    as "the seeded bags hold the metal and the cloth"
  craft_request(
    stored:,
    epoch:,
    experience: 0,
    experience_after: 10,
    taken: [
      SoldStack(
        item_guid: metal,
        location: 1,
        held_count: metal_held,
        sold_count: 4,
      ),
      SoldStack(item_guid: cloth, location: 1, held_count: 2, sold_count: 2),
    ],
    satchel: [
      MaterialChange(material_id: metal_material, held: 6, after: 0),
      MaterialChange(material_id: cloth_material, held: 2, after: 0),
    ],
    placed: [
      Placed(item2_id: Item2Id(output_item), grow: [], make: [
        character_support.plain_stack(index: 1, count: 5),
      ]),
    ],
  )
}

/// A second craft after the first: the 2 metal that remain, the 5 outputs grown to 10, the
/// experience 10 to 20. Each argument is the value the request holds of a row, so a wrong one
/// is a row that is not as held.
fn second(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  metal metal: Int,
  metal_held metal_held: Int,
  satchel_held satchel_held: Int,
  output output: Int,
  output_held output_held: Int,
  experience experience: Int,
  make make: List(store.NewStack),
) -> store.Request {
  craft_request(
    stored:,
    epoch:,
    experience:,
    experience_after: 20,
    taken: [
      SoldStack(
        item_guid: metal,
        location: 1,
        held_count: metal_held,
        sold_count: 2,
      ),
    ],
    satchel: [
      MaterialChange(material_id: metal_material, held: satchel_held, after: 0),
    ],
    placed: [
      Placed(
        item2_id: Item2Id(output_item),
        grow: [
          StackGrowth(item_guid: output, held_count: output_held, new_count: 10),
        ],
        make:,
      ),
    ],
  )
}

fn ask(stored stored: Stored, request request: store.Request) -> store.Answer {
  account_store_support.ask(store: stored.store, request:)
}

/// A craft request of the seeded character's tradeskill under `epoch`, from `experience` to
/// `experience_after`.
fn craft_request(
  stored stored: Stored,
  epoch epoch: store.SessionEpoch,
  experience experience: Int,
  experience_after experience_after: Int,
  taken taken: List(store.SoldStack),
  satchel satchel: List(store.MaterialChange),
  placed placed: List(store.Placed),
) -> store.Request {
  store.Items(store.CraftItem(
    account_id: stored.account,
    character_id: stored.character_id,
    session_epoch: epoch,
    tradeskill_id: tradeskill,
    experience:,
    experience_after:,
    taken:,
    satchel:,
    placed:,
  ))
}

/// The made stacks as their Item2, bag index and count.
fn shown(made made: List(HeldItem)) -> List(#(Int, Int, Int)) {
  list.map(made, fn(item) {
    #(item.item2_id.value, item.bag_index, item.stack_count)
  })
}

pub fn one_craft_save_writes_two_items_satchel_counts_and_experience_or_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = seeded()
  let before = held(stored:)
  let assert [#(metal, _, _, _), #(cloth, _, _, _)] = before.stacks
    as "the seeded bags hold the metal and the cloth"
  // A stack of each of two Item2s, the second's at `second_index`, with the satchel's counts
  // and the experience.
  let two_items = fn(epoch, second_index) {
    craft_request(
      stored:,
      epoch:,
      experience: 0,
      experience_after: 10,
      taken: [],
      satchel: [
        MaterialChange(material_id: metal_material, held: 6, after: 1),
        MaterialChange(material_id: cloth_material, held: 2, after: 0),
      ],
      placed: [
        Placed(item2_id: Item2Id(output_item), grow: [], make: [
          character_support.plain_stack(index: 2, count: 3),
        ]),
        Placed(item2_id: Item2Id(cloth_item), grow: [], make: [
          character_support.plain_stack(index: second_index, count: 4),
        ]),
      ],
    )
  }
  // One place already taken (the metal's, for the second Item2) saves nothing: not the first
  // Item2's stack, not the satchel's counts, not the experience.
  assert ask(stored:, request: two_items(before.epoch, 0))
    == ForItems(SaveRefused(constraint: "character_item_one_per_slot"))
    as "one place already taken refuses the whole save"
  let refused = held(stored:)
  assert rows(held: refused) == rows(held: before)
    as "the refused save changed no stack, no satchel count and no experience"
  let assert ForItems(StacksMade(made:)) =
    ask(stored:, request: two_items(refused.epoch, 3))
    as "two stacks of different Item2s are saved in one request"
  assert shown(made:) == [#(output_item, 2, 3), #(cloth_item, 3, 4)]
    as "each made stack is answered with its own Item2, place and count"
  let assert [
    HeldItem(item_guid: output, ..),
    HeldItem(item_guid: made_cloth, ..),
  ] = made
  let two = held(stored:)
  assert two.stacks
    == [
      #(metal, metal_item, 0, 6),
      #(cloth, cloth_item, 1, 2),
      #(output, output_item, 2, 3),
      #(made_cloth, cloth_item, 3, 4),
    ]
    as "both stacks are held"
  assert two.satchel == [#(metal_material, 1)]
    as "the satchel holds what is left"
  assert two.tradeskills
    == [HeldTradeskill(tradeskill_id: tradeskill, experience: 10, active: True)]
    as "the experience rose"
  // One grown stack of one Item2 and one made stack of another.
  let assert ForItems(StacksMade(made:)) =
    ask(
      stored:,
      request: craft_request(
        stored:,
        epoch: two.epoch,
        experience: 10,
        experience_after: 20,
        taken: [],
        satchel: [],
        placed: [
          Placed(
            item2_id: Item2Id(output_item),
            grow: [StackGrowth(item_guid: output, held_count: 3, new_count: 8)],
            make: [],
          ),
          Placed(item2_id: Item2Id(metal_item), grow: [], make: [
            character_support.plain_stack(index: 4, count: 2),
          ]),
        ],
      ),
    )
    as "a grown stack and a made stack are saved in one request"
  assert shown(made:) == [#(metal_item, 4, 2)]
    as "only the made stack is answered"
  let assert [HeldItem(item_guid: made_metal, ..)] = made
  let grown = held(stored:)
  assert grown.stacks
    == [
      #(metal, metal_item, 0, 6),
      #(cloth, cloth_item, 1, 2),
      #(output, output_item, 2, 8),
      #(made_cloth, cloth_item, 3, 4),
      #(made_metal, metal_item, 4, 2),
    ]
    as "the output stack grew and the new stack is held"
  // No placed item: only the satchel's counts and the experience.
  assert ask(
      stored:,
      request: craft_request(
        stored:,
        epoch: grown.epoch,
        experience: 20,
        experience_after: 30,
        taken: [],
        satchel: [
          MaterialChange(material_id: metal_material, held: 1, after: 9),
        ],
        placed: [],
      ),
    )
    == ForItems(StacksMade(made: []))
    as "a save with no item writes the counts and the experience"
  let counted = held(stored:)
  assert counted.stacks == grown.stacks as "no stack changed"
  assert counted.satchel == [#(metal_material, 9)]
    as "the satchel's count is set"
  assert counted.tradeskills
    == [HeldTradeskill(tradeskill_id: tradeskill, experience: 30, active: True)]
    as "the experience rose again"
  // Two grown stacks of different Item2s, the second named as `second_item` with
  // `second_held` in it.
  let two_grown = fn(epoch, second_item, second_held) {
    craft_request(
      stored:,
      epoch:,
      experience: 30,
      experience_after: 40,
      taken: [],
      satchel: [],
      placed: [
        Placed(
          item2_id: Item2Id(output_item),
          grow: [StackGrowth(item_guid: output, held_count: 8, new_count: 10)],
          make: [],
        ),
        Placed(
          item2_id: Item2Id(second_item),
          grow: [
            StackGrowth(
              item_guid: made_cloth,
              held_count: second_held,
              new_count: 7,
            ),
          ],
          make: [],
        ),
      ],
    )
  }
  assert ask(stored:, request: two_grown(counted.epoch, cloth_item, 3))
    == ForItems(ItemsNotSaved)
    as "one stack whose count is not as held refuses both growths"
  assert ask(stored:, request: two_grown(counted.epoch, metal_item, 4))
    == ForItems(ItemsNotSaved)
    as "one stack that holds another Item2 refuses both growths"
  let unchanged = held(stored:)
  assert rows(held: unchanged) == rows(held: counted)
    as "the refused growths changed no stack, no satchel count and no experience"
  assert ask(stored:, request: two_grown(unchanged.epoch, cloth_item, 4))
    == ForItems(StacksMade(made: []))
    as "two stacks of different Item2s grow in one request"
  assert held(stored:).stacks
    == [
      #(metal, metal_item, 0, 6),
      #(cloth, cloth_item, 1, 2),
      #(output, output_item, 2, 10),
      #(made_cloth, cloth_item, 3, 7),
      #(made_metal, metal_item, 4, 2),
    ]
    as "each stack grew to its own count"
  account_store_support.stop(stored.store)
}

pub fn a_craft_is_saved_all_or_none_and_a_stale_count_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = seeded()
  let before = held(stored:)
  assert before.stacks
    |> list.map(fn(stack) { #(stack.1, stack.2, stack.3) })
    == [#(metal_item, 0, 6), #(cloth_item, 1, 2)]
    as "the seeded bags hold the metal and the cloth"
  assert before.satchel == [#(metal_material, 6), #(cloth_material, 2)]
    as "the satchel holds the metal and the cloth"
  // A request over a count the bag does not hold saves nothing, not even its satchel or its
  // experience.
  assert ask(
      stored:,
      request: first(
        stored:,
        stacks: before.stacks,
        epoch: before.epoch,
        metal_held: 7,
      ),
    )
    == ForItems(ItemsNotSaved)
    as "a stack held with another count saves nothing"
  let after_stale = held(stored:)
  assert rows(held: after_stale) == rows(held: before)
    as "the stale request changed no stack, no satchel count and no experience"
  // The craft saves whole: the materials go, the output is made at the place the cloth
  // frees, and the experience rises.
  let assert ForItems(StacksMade(made: [HeldItem(item_guid: made, ..)])) =
    ask(
      stored:,
      request: first(
        stored:,
        stacks: before.stacks,
        epoch: after_stale.epoch,
        metal_held: 6,
      ),
    )
    as "the craft is saved and answers the made stack's guid"
  let crafted = held(stored:)
  let assert [#(metal, _, _, _), ..] = before.stacks
  assert crafted.stacks
    == [#(metal, metal_item, 0, 2), #(made, output_item, 1, 5)]
    as "4 metal left the bag's 6, the cloth stack went and the output took its place"
  assert crafted.satchel == [] as "the satchel gave its 6 metal and its 2 cloth"
  assert crafted.tradeskills
    == [HeldTradeskill(tradeskill_id: tradeskill, experience: 10, active: True)]
    as "the experience rose by the tier row's 10"
  // The same request again is the stale one: its stacks are no longer as it holds them.
  assert ask(
      stored:,
      request: first(
        stored:,
        stacks: before.stacks,
        epoch: crafted.epoch,
        metal_held: 6,
      ),
    )
    == ForItems(ItemsNotSaved)
    as "a craft repeated over rows that changed is not saved"
  assert rows(held: held(stored:)) == rows(held: crafted)
    as "the repeated craft changed nothing"
  // Each row of a request that is not as held is a refusal of the whole request.
  let wrong = [
    #("the metal's count", fn(epoch) {
      second(
        stored:,
        epoch:,
        metal:,
        metal_held: 3,
        satchel_held: 0,
        output: made,
        output_held: 5,
        experience: 10,
        make: [],
      )
    }),
    #("the satchel's count", fn(epoch) {
      second(
        stored:,
        epoch:,
        metal:,
        metal_held: 2,
        satchel_held: 5,
        output: made,
        output_held: 5,
        experience: 10,
        make: [],
      )
    }),
    #("the output stack's count", fn(epoch) {
      second(
        stored:,
        epoch:,
        metal:,
        metal_held: 2,
        satchel_held: 0,
        output: made,
        output_held: 4,
        experience: 10,
        make: [],
      )
    }),
    #("the experience", fn(epoch) {
      second(
        stored:,
        epoch:,
        metal:,
        metal_held: 2,
        satchel_held: 0,
        output: made,
        output_held: 5,
        experience: 99,
        make: [],
      )
    }),
  ]
  list.each(wrong, fn(row) {
    let #(what, request) = row
    assert ask(stored:, request: request(held(stored:).epoch))
      == ForItems(ItemsNotSaved)
      as { "a request over another " <> what <> " is not saved" }
    assert rows(held: held(stored:)) == rows(held: crafted)
      as { "a request over another " <> what <> " changed a row" }
  })
  // A made stack at a place that holds a stack breaks the unique key: the taken stack, the
  // satchel and the experience of the same request are rolled back too.
  assert ask(
      stored:,
      request: second(
        stored:,
        epoch: held(stored:).epoch,
        metal:,
        metal_held: 2,
        satchel_held: 0,
        output: made,
        output_held: 5,
        experience: 10,
        make: [
          character_support.plain_stack(index: 1, count: 1),
        ],
      ),
    )
    == ForItems(SaveRefused(constraint: "character_item_one_per_slot"))
    as "a made stack at a taken place is refused"
  let refused = held(stored:)
  assert rows(held: refused) == rows(held: crafted)
    as "the refused craft left the metal, the satchel and the experience"
  // The craft that grows a held stack is saved with no new guid.
  assert ask(
      stored:,
      request: second(
        stored:,
        epoch: refused.epoch,
        metal:,
        metal_held: 2,
        satchel_held: 0,
        output: made,
        output_held: 5,
        experience: 10,
        make: [],
      ),
    )
    == ForItems(StacksMade(made: []))
    as "a craft that makes no stack is answered with none"
  let grown = held(stored:)
  assert grown.stacks == [#(made, output_item, 1, 10)]
    as "the last metal went and the output stack grew to 10"
  assert grown.tradeskills
    == [HeldTradeskill(tradeskill_id: tradeskill, experience: 20, active: True)]
    as "the experience rose to 20"
  account_store_support.stop(stored.store)
}

/// The cast of a craft pressed at 1000 ms for the station's recipe, its timers run to the time
/// given: what the cast raises up to then.
fn cast_run_to(ms ms: Int) -> List(cast_state.Effect) {
  let assert Ok(#(state, started)) =
    cast.craft(
      cast: cast_state.new(),
      press: TradeskillCraft(
        client_cast_id: 41,
        station_unit_id: 5000,
        schematic_id: plain,
        count: 1,
      ),
      caster: cast_support.caster(),
      activations: activate.activations(tables: fixture_tables.shared()),
      verdict: craft_spell.verdict(
        tables: fixture_tables.shared(),
        schematic_id: plain,
        count: 1,
      ),
      now: cast_support.at(ms: 1000),
    )
    as "the press is taken"
  let #(_, steps) =
    cast_support.run_timers_until(
      state:,
      effects: started,
      from_ms: 1000,
      until_ms: ms,
    )
  list.flat_map(steps, fn(step) { step.1 })
  |> list.filter(fn(effect) {
    case effect {
      cast_state.Completed(from: cast_state.Craft(..)) -> True
      _ -> False
    }
  })
}

pub fn a_logout_during_the_cast_writes_nothing_and_a_relog_after_crafted_shows_all_or_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = seeded()
  let before = held(stored:)
  // The cast runs 2500 ms from its press at 1000 and raises Completed at its last go: a player
  // who logs out before it has the cast dropped with the unit, so nothing was asked of the store
  // and a relog finds every row as it was.
  assert cast_run_to(ms: 3499) == []
    as "the cast raises no craft before its last go"
  let relogged = held(stored:)
  assert rows(held: relogged) == rows(held: before)
    as "a logout before the go wrote nothing"
  // The last go raises Completed, the character's one request follows under the login's epoch,
  // and a relog after it finds the whole craft.
  assert list.length(cast_run_to(ms: 3500)) == 1
    as "the last go raises one craft"
  let assert ForItems(StacksMade(made: [HeldItem(item_guid: made, ..)])) =
    ask(
      stored:,
      request: first(
        stored:,
        stacks: before.stacks,
        epoch: relogged.epoch,
        metal_held: 6,
      ),
    )
    as "the craft after the go is saved"
  let after = held(stored:)
  let assert [#(metal, _, _, _), ..] = before.stacks
  assert after.stacks
    == [#(metal, metal_item, 0, 2), #(made, output_item, 1, 5)]
    as "the relog finds the materials taken and the output given"
  assert after.satchel == [] as "and the satchel's materials taken"
  assert after.tradeskills
    == [HeldTradeskill(tradeskill_id: tradeskill, experience: 10, active: True)]
    as "and the experience raised"
  // A craft whose request was made under the epoch before that relog arrives after it: the
  // login is no longer current, so none of it is saved, and a relog finds the first craft only.
  assert ask(
      stored:,
      request: first(
        stored:,
        stacks: before.stacks,
        epoch: relogged.epoch,
        metal_held: 6,
      ),
    )
    == ForItems(ItemsNotSaved)
    as "a request under the epoch of an earlier login is not saved"
  let last = held(stored:)
  assert rows(held: last) == rows(held: after)
    as "the late request changed nothing"
  account_store_support.stop(stored.store)
}
