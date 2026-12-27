//// The character's rule for a plain craft (`character_rule.step` on `Craft`, then the store's
//// answer), over the shared fixture tables. The cast has run to its last go; the rule judges the
//// whole craft there. Expected values come from these places.
//// - `opcode.0x852`, writer 0x1405a1970: the client checks the materials and the recipe before it
////   sends, and it never compares the station's tradeskill with the recipe's (0x1403a0e80 and
////   0x14065f3b0 open the window for a station of the player's tradeskill or any), so a recipe
////   at a station of another tradeskill is accepted.
//// - `opcode.0x853`, reader 0x1400a4560: the pass flag, the schematic, the item, the experience.
////   Every craft that ends with no item tells pass 0, item 0 and experience 0 (a marked guess:
////   the client's Lua gate returns on item 0).
//// - `opcode.0x860` (`0x1405e52f0`): the client stores the experience as sent and measures its
////   tier itself, adding the recipes of a tier it reaches for itself, so a tier crossing sends no
////   0x85F.
//// - The rows (the fixture), by `tools/table_rows`: TradeskillSchematic2 1243 (tradeskill 16,
////   tier 1, flags 8, makes Item2 14892 x5 from 14781 x10 and 14982 x4), 2940 (tradeskill 16, tier
////   2, flags 8, makes 14960 x2 from 14782 x2 and 14985 x2), 2987 (tradeskill 16, tier 2, flags 8,
////   makes the satchel material 14775 x3 from 14782 x9 and 14775 x1), 1836 (tradeskill 2, tier 1,
////   flags 8, makes 29521 x1 from the bag item 18489 x1 and 14284 x2), 277 (tradeskill 16, flags
////   0) and 2966 (tradeskill 16, tier 2, flags 1: a recipe the client learns for itself at tier
////   2). The satchel's materials: Item2 14781 is material 11, 14982 is 107, 14782 is 12, 14985
////   is 110, 14775 is 17, 14284 is 65; 14892, 14960, 29521 and 18489 are no satchel material.
////   TradeskillTier of tradeskill 16: requiredXp 0, 450, 2160 and craftXp 10, 40, 160 for tiers 1
////   to 3; tradeskill 2 tier 1: requiredXp 0, craftXp 0. Creature2 56722 is a station of
////   tradeskill 1, 6999 of tradeskill 2, 21793 of any.
//// Marked guesses: the materials leave the satchel first and then the bags (the client has no
//// rule for it), the output is given as a development command's item is, a craft always passes,
//// and a craft whose output has no room is refused with nothing taken.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/achievement_earn.{ItemGained, TierReached}
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules}
import genesis_prime/character/interaction
import genesis_prime/character/item/inventory
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/message as character_message
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_count_changed
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/supply_satchel_update
import genesis_prime/data/message/tradeskill_craft_result
import genesis_prime/data/message/tradeskill_update
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import gleam/string
import shared/item/item_charge_support
import support/achievement_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/item_builder
import support/path_unlock_support
import support/planted_table.{Integer}
import support/quest_support
import support/trainer_support as trainers
import tools/owned_test

/// Creature2 56722: a station of tradeskill 1.
const weapons_station = 56_722

/// Creature2 6999: a station of tradeskill 2 (Cooking).
const cooking_station = 6999

/// Creature2 21793: a station of any tradeskill.
const any_station = 21_793

/// The plain recipe the most tests use.
const weapon = 1243

const weapon_output = 14_892

/// 14781 and 14982: the satchel materials of recipe 1243 and their material ids.
const metal = 14_781

const metal_id = 11

const cloth = 14_982

const cloth_id = 107

/// Recipe 2940 (tier 2) and its materials 14782 (material 12) and 14985 (material 110).
const tier_two = 2940

const tier_two_metal_id = 12

const tier_two_cloth_id = 110

/// Recipe 2987: makes the satchel material 14775 (material 17) from 14782 x9 and 14775 x1.
const refining = 2987

const refined_id = 17

/// Recipe 1836 of Cooking: 18489 (a bag item) x1 and 14284 (material 65) x2 make 29521.
const cooking = 1836

const cooking_bag_item = 18_489

const cooking_satchel_id = 65

/// The recipe that makes the plain row's tier 2 recipes known by the client itself.
const learned_at_tier_two = 2966

/// Recipe 277 has no flag 8, so it is no plain recipe.
const not_plain = 277

/// Creature2 49962: a Runecrafting Station.
const engraving_station = 49_962

/// Recipe 3516 of Runecrafting (tradeskill 22, tier 1, flags 1): 1 of Item2 78240 from 2 of the
/// sign 78089 and 1 of the fragment 78096, neither a satchel material. Recipe 4140 is a fusion
/// rune: 1 of Item2 81177 from 24 of the sign 78095 and 12 of the fragment 78103. TradeskillTier
/// 76 (tradeskill 22, tier 1) has craftXp 0 and requiredXp 0.
const rune = 3516

const rune_output = 78_240

const rune_sign = 78_089

const rune_fragment = 78_096

const fusion_rune = 4140

const fusion_output = 81_177

const fusion_sign = 78_095

const fusion_fragment = 78_103

const runecrafting = 22

/// The reason of the item frames of a craft: Item.CodeEnumItemUpdateReason Crafting.
const reason_crafting = 17

/// The guids the tests plant for the stacks the character holds, and the guid the store gives the
/// output's new stack.
const first_guid = 9001

const made_guid = 9100

const opcode_item_added = 0x0111

const opcode_item_removed = 0x0148

const opcode_item_count_changed = 0x017F

const opcode_satchel_update = 0x0199

const opcode_tradeskill_update = 0x0860

const opcode_craft_result = 0x0853

const opcode_schematic_learned = 0x085F

/// What the client is told, in order.
type Told {
  Counted(guid: Int, count: Int, reason: Int)
  Removed(guid: Int, reason: Int)
  Added(guid: Int, item2: Int, count: Int, reason: Int)
  Satchel(material: Int, count: Int)
  Skill(tradeskill: Int, experience: Int, active: Int)
  Result(pass: Int, schematic: Int, item2: Int, experience: Int)
}

fn told(outs outs: List(Out)) -> List(Told) {
  list.filter_map(loot.written(outs:), fn(frame) {
    case frame.message_id {
      id if id == opcode_item_count_changed -> {
        let assert Ok(message) = item_count_changed.decode(frame.body)
        Ok(Counted(
          guid: message.item_guid,
          count: message.count,
          reason: message.reason,
        ))
      }
      id if id == opcode_item_removed -> {
        let assert Ok(message) = item_removed.decode(frame.body)
        Ok(Removed(guid: message.item_guid, reason: message.reason))
      }
      id if id == opcode_item_added -> {
        let assert Ok(message) = item_added.decode(frame.body)
        let item = message.held_item.item
        Ok(Added(
          guid: item.item_guid,
          item2: item.item_id,
          count: item.stack_count,
          reason: message.held_item.reason,
        ))
      }
      id if id == opcode_satchel_update -> {
        let assert Ok(message) = supply_satchel_update.decode(frame.body)
        Ok(Satchel(material: message.material_id, count: message.stack_count))
      }
      id if id == opcode_tradeskill_update -> {
        let assert Ok(message) = tradeskill_update.decode(frame.body)
        Ok(Skill(
          tradeskill: message.entry.tradeskill_id,
          experience: message.entry.experience,
          active: message.entry.active,
        ))
      }
      id if id == opcode_craft_result -> {
        let assert Ok(message) = tradeskill_craft_result.decode(frame.body)
        Ok(Result(
          pass: message.pass,
          schematic: message.schematic_id,
          item2: message.item2_id,
          experience: message.experience,
        ))
      }
      _ -> Error(Nil)
    }
  })
}

/// The 0x853 of a craft that ends with no item.
fn failed(schematic schematic: Int) -> Told {
  Result(pass: 0, schematic:, item2: 0, experience: 0)
}

/// What a test plants: the station, the player's reach to it, the book and the schematics, the
/// satchel and the stacks in the bags (an item and a count each, planted from slot 0 with the guids
/// from 9001), and the window held.
type Setup {
  Setup(
    station: Int,
    gap: Float,
    tradeskills: List(store.HeldTradeskill),
    schematics: List(Int),
    satchel: List(store.HeldMaterial),
    bags: List(#(Int, Int)),
    window: Option(interaction.OpenWindow),
    quests: List(store.QuestRow),
  )
}

/// A character of tradeskill 16 at 0 experience who knows recipe 1243 and holds nothing to make
/// it, at a station in reach whose window it holds.
fn setup() -> Setup {
  Setup(
    station: weapons_station,
    gap: 1.0,
    tradeskills: [
      store.HeldTradeskill(tradeskill_id: 16, experience: 0, active: True),
    ],
    schematics: [weapon],
    satchel: [],
    bags: [],
    window: Some(interaction.Station(unit_id: trainers.unit)),
    quests: [],
  )
}

/// The materials of recipe 1243 for one craft: ten of the metal and four of the cloth.
fn weapon_materials() -> Setup {
  Setup(..setup(), satchel: [
    store.HeldMaterial(material_id: metal_id, count: 10),
    store.HeldMaterial(material_id: cloth_id, count: 4),
  ])
}

type Bench {
  Bench(state: State, rules: Rules, picture: shown.Picture)
}

fn bench(setup setup: Setup, tables tables: table_store.Tables) -> Bench {
  let #(player, rules) =
    driver.a_player_in(tables:, level: 10, quests: setup.quests)
  let kept =
    list.filter(player.character.items, fn(item) { item.location != 1 })
  let planted =
    item_charge_support.bag_stacks(stacks: setup.bags, first_guid: first_guid)
  Bench(
    state: State(
      ..player.character,
      items: list.append(kept, planted),
      tradeskills: setup.tradeskills,
      schematics: set.from_list(setup.schematics),
      materials: setup.satchel,
      window: setup.window,
    ),
    rules: trainers.rules_with_the_vendor(rules:),
    picture: trainers.picture_with_the_vendor(
      creature_id: setup.station,
      gap: setup.gap,
    ),
  )
}

fn on_the_fixture(setup setup: Setup) -> Bench {
  bench(setup:, tables: character_tables.shared())
}

/// The craft message of the attached unit, the station being the unit of the picture.
fn craft_message(
  bench bench: Bench,
  schematic schematic: Int,
  count count: Int,
) -> character_message.Message {
  character_message.Craft(
    from: bench.state.unit,
    station: trainers.unit,
    schematic:,
    count:,
    facts: facts_support.at(picture: bench.picture, now_ms: 1000),
  )
}

fn crafted(
  bench bench: Bench,
  schematic schematic: Int,
  count count: Int,
) -> #(State, List(Out)) {
  character_rule.step(
    state: bench.state,
    rules: bench.rules,
    now: world_entry_support.now(),
    message: craft_message(bench:, schematic:, count:),
  )
}

fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [loot.answered(answer)])
}

/// The one craft the store is asked for, or a failure naming what was asked.
fn the_ask(outs outs: List(Out)) -> store.ItemsRequest {
  let assert [store.Items(request:)] = path_unlock_support.asked(outs:)
    as "a craft that passes asks the store once"
  request
}

fn the_stacks_taken(
  request request: store.ItemsRequest,
) -> List(store.SoldStack) {
  let assert store.CraftItem(taken:, ..) = request as "the ask is a craft's"
  list.sort(taken, fn(a, b) { int.compare(a.item_guid, b.item_guid) })
}

fn the_satchel_changes(
  request request: store.ItemsRequest,
) -> List(store.MaterialChange) {
  let assert store.CraftItem(satchel:, ..) = request as "the ask is a craft's"
  list.sort(satchel, fn(a, b) { int.compare(a.material_id, b.material_id) })
}

fn the_placing(request request: store.ItemsRequest) -> store.Placed {
  let assert store.CraftItem(placed: [placed], ..) = request
    as "the ask is a craft's, of one item"
  placed
}

/// The store's answer to a craft that saved: each stack the ask makes, with the guid the
/// store gave it.
fn stacks_made(request request: store.ItemsRequest) -> store.ItemsAnswer {
  let placed = the_placing(request:)
  store.StacksMade(
    made: list.map(placed.make, fn(stack) {
      item_builder.made(item_guid: made_guid, item2_id: placed.item2_id, stack:)
    }),
  )
}

/// What the satchel holds of a material.
fn held_material(state state: State, material material: Int) -> Int {
  supply_satchel.held_of(held: state.materials, material_id: material)
}

/// The count of an item in the character's bags, over every stack of it.
fn in_bags(state state: State, item2 item2: Int) -> Int {
  list.filter(state.items, fn(item) {
    item.location == 1 && item.item2_id == Item2Id(item2)
  })
  |> list.map(fn(item) { item.stack_count })
  |> int.sum
}

/// Asserts the craft was refused: nothing asked, nothing held changed, and the client told pass 0
/// and nothing else.
fn assert_refused(
  name name: String,
  before before: State,
  after after: State,
  outs outs: List(Out),
  schematic schematic: Int,
) -> Nil {
  assert path_unlock_support.asked(outs:) == []
    as { name <> ": the store is not asked" }
  assert told(outs:) == [failed(schematic:)]
    as { name <> ": the client is told 0x853 pass 0, item 0 and nothing else" }
  assert after.items == before.items
    as { name <> ": the bags are as they were" }
  assert after.materials == before.materials
    as { name <> ": the satchel is as it was" }
  assert after.tradeskills == before.tradeskills
    as { name <> ": the experience is as it was" }
  assert after.schematics == before.schematics
    as { name <> ": the recipes are as they were" }
}

pub fn a_plain_craft_takes_satchel_first_then_bags_gives_the_output_and_tells_0x853_test() -> Nil {
  use <- owned_test.run(60_000)
  // Ten of the metal are needed: six in the satchel and six in a bag, so the satchel is emptied
  // and four leave the bag. Four of the cloth: two in the satchel and two in a bag, so the bag's
  // stack is emptied and removed.
  let bench =
    on_the_fixture(
      Setup(
        ..setup(),
        satchel: [
          store.HeldMaterial(material_id: metal_id, count: 6),
          store.HeldMaterial(material_id: cloth_id, count: 2),
        ],
        bags: [#(metal, 6), #(cloth, 2)],
      ),
    )
  let #(asking, outs) = crafted(bench:, schematic: weapon, count: 1)
  let request = the_ask(outs:)
  assert the_stacks_taken(request:)
    == [
      store.SoldStack(
        item_guid: first_guid,
        location: 1,
        held_count: 6,
        sold_count: 4,
      ),
      store.SoldStack(
        item_guid: first_guid + 1,
        location: 1,
        held_count: 2,
        sold_count: 2,
      ),
    ]
    as "the bags give what the satchel could not, four of the metal and both of the cloth"
  assert the_satchel_changes(request:)
    == [
      store.MaterialChange(material_id: metal_id, held: 6, after: 0),
      store.MaterialChange(material_id: cloth_id, held: 2, after: 0),
    ]
    as "the satchel gives all it holds of each material first"
  let assert store.Placed(
    item2_id: Item2Id(weapon_output),
    grow: [],
    make: [store.NewStack(location: 1, stack_count: 5, ..)],
  ) = the_placing(request:)
    as "the output is five of Item2 14892 in one new stack, the recipe's outputCount"
  assert request
    == store.CraftItem(
      account_id: bench.rules.account_id,
      character_id: bench.state.character_id,
      session_epoch: bench.state.saves.session_epoch,
      tradeskill_id: 16,
      experience: 0,
      experience_after: 10,
      taken: the_stacks_taken(request:),
      satchel: the_satchel_changes(request:),
      placed: [the_placing(request:)],
    )
    as "the ask names the account, the epoch and the tradeskill's experience before and after"
  assert asking.items == bench.state.items
    as "nothing is held differently until the store has saved"
  assert asking.materials == bench.state.materials
    as "the satchel is the same until the store has saved"
  assert told(outs:) == []
    as "the client is told nothing before the store has saved"
  let #(after, saved) =
    answered(state: asking, rules: bench.rules, answer: stacks_made(request:))
  assert told(outs: saved)
    == [
      Counted(guid: first_guid, count: 2, reason: reason_crafting),
      Removed(guid: first_guid + 1, reason: reason_crafting),
      Added(
        guid: made_guid,
        item2: weapon_output,
        count: 5,
        reason: reason_crafting,
      ),
      Satchel(material: metal_id, count: 0),
      Satchel(material: cloth_id, count: 0),
      Skill(tradeskill: 16, experience: 10, active: 1),
      Result(pass: 1, schematic: weapon, item2: weapon_output, experience: 10),
    ]
    as "the items, the satchel and the experience are told first and 0x853 last"
  assert loot.ids(outs: saved)
    == [
      opcode_item_count_changed,
      opcode_item_removed,
      opcode_item_added,
      opcode_satchel_update,
      opcode_satchel_update,
      opcode_tradeskill_update,
      opcode_craft_result,
    ]
    as "the frame ids in order"
  assert driver.link_frames(outs: saved) == []
    as "the frames ride in the unit's copy, which writes them once it holds the items"
  assert in_bags(state: after, item2: metal) == 2
    as "the bag's stack of the metal holds what the craft left"
  assert in_bags(state: after, item2: cloth) == 0
    as "the bag's stack of the cloth is gone"
  assert in_bags(state: after, item2: weapon_output) == 5
    as "the character holds the output"
  assert held_material(state: after, material: metal_id) == 0
    as "the satchel holds no metal"
  assert held_material(state: after, material: cloth_id) == 0
    as "the satchel holds no cloth"
  assert after.tradeskills
    == [store.HeldTradeskill(tradeskill_id: 16, experience: 10, active: True)]
    as "the tradeskill holds the experience and stays active"
  // A material held in the satchel alone leaves the bags alone.
  let satchel_only = on_the_fixture(weapon_materials())
  let #(_, satchel_outs) =
    crafted(bench: satchel_only, schematic: weapon, count: 1)
  assert the_stacks_taken(request: the_ask(outs: satchel_outs)) == []
    as "a craft the satchel pays for takes no stack from the bags"
  // A store that did not save: nothing changes and the client is told pass 0.
  let #(unsaved, unsaved_outs) =
    answered(state: asking, rules: bench.rules, answer: store.ItemsNotSaved)
  assert unsaved.items == bench.state.items
    && unsaved.materials == bench.state.materials
    && unsaved.tradeskills == bench.state.tradeskills
    as "a craft the store did not save changes nothing held"
  assert told(outs: unsaved_outs) == [failed(schematic: weapon)]
    as "and the client is told 0x853 pass 0"
}

pub fn a_craft_counts_the_type_33_objective_and_the_item_gained_tick_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 7415's objective 13485 is a type 33 on schematic 374; it names schematic 1243 here, a
  // plain recipe whose output is Item2 14892. The achievement of type 9 lists that item: the
  // client holds no rule for what ticks a tradeskill achievement, and a made item is a gained
  // one (the existing rule). A craft owes no type 44 tick: that is a recipe learned.
  use tables <- achievement_support.with_listed_after(
    changes: [#("QuestObjective", 13_485, [#("data", Integer(weapon))])],
    listed: [
      achievement_support.item_gain_listing(id: 20_011, items: [weapon_output]),
    ],
  )
  let bench =
    bench(
      setup: Setup(..weapon_materials(), quests: [
        quest_support.accepted(quest_id: 7415, progress: [0]),
      ]),
      tables:,
    )
  let #(asking, asked) = crafted(bench:, schematic: weapon, count: 1)
  let #(after, saved) =
    answered(
      state: asking,
      rules: bench.rules,
      answer: stacks_made(request: the_ask(outs: asked)),
    )
  assert list.contains(loot.ids(outs: saved), 0x0361)
    as "the output's held count tells the objective's progress"
  assert list.contains(loot.ids(outs: saved), 0x035C)
    as "and the quest is done at its count"
  assert after.achievements_owed
    == [TierReached(trade_skill_id: 16, tier: 1), ItemGained(weapon_output)]
    as "the made item is owed to the checklist that lists it, and the tier the experience reaches to the row of that tier"
  let #(_, drained) =
    driver.steps(state: after, rules: bench.rules, messages: [
      loot.end_of_input(),
    ])
  assert list.length(driver.achievement_saves(outs: drained)) == 1
    as "the end of the input saves the tick in one ask"
}

pub fn a_craft_refused_at_the_go_takes_nothing_and_tells_0x853_pass_0_test() -> Nil {
  use <- owned_test.run(60_000)
  let metal_short = [
    store.HeldMaterial(material_id: metal_id, count: 9),
    store.HeldMaterial(material_id: cloth_id, count: 4),
  ]
  let rows: List(#(String, Setup)) = [
    #(
      "one material short in the satchel",
      Setup(..setup(), satchel: metal_short),
    ),
    #(
      "one material short in the bags",
      Setup(
        ..setup(),
        satchel: [store.HeldMaterial(material_id: cloth_id, count: 4)],
        bags: [#(metal, 9)],
      ),
    ),
    #(
      "one material short over the satchel and the bags together",
      Setup(..setup(), satchel: metal_short, bags: [#(metal, 0)]),
    ),
    #("no window held at the go", Setup(..weapon_materials(), window: None)),
    #(
      "the window of another unit",
      Setup(
        ..weapon_materials(),
        window: Some(interaction.Station(unit_id: trainers.unit + 1)),
      ),
    ),
    #("the player out of reach", Setup(..weapon_materials(), gap: 40.0)),
  ]
  list.each(rows, fn(row) {
    let bench = on_the_fixture(row.1)
    let #(after, outs) = crafted(bench:, schematic: weapon, count: 1)
    assert_refused(
      name: row.0,
      before: bench.state,
      after:,
      outs:,
      schematic: weapon,
    )
  })
  // The materials were held at the press and are gone at the go: the bags' stack was sold or
  // moved during the 2.5 s.
  let held = on_the_fixture(Setup(..setup(), bags: [#(metal, 10), #(cloth, 4)]))
  let moved = Bench(..held, state: State(..held.state, items: []))
  let #(after_moved, moved_outs) =
    crafted(bench: moved, schematic: weapon, count: 1)
  assert_refused(
    name: "the materials moved during the cast",
    before: moved.state,
    after: after_moved,
    outs: moved_outs,
    schematic: weapon,
  )
  // A picture with no station in it: the unit left.
  let gone = Bench(..on_the_fixture(weapon_materials()), picture: dict.new())
  let #(after_gone, gone_outs) =
    crafted(bench: gone, schematic: weapon, count: 1)
  assert_refused(
    name: "the station's unit is not in the picture",
    before: gone.state,
    after: after_gone,
    outs: gone_outs,
    schematic: weapon,
  )
}

pub fn a_craft_with_full_bags_is_refused_and_takes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let bags_full = fn(bench: Bench) {
    let assert Ok(size) =
      inventory.size(items: bench.state.items, tables: bench.rules.tables)
      as "the character's bags are known items"
    let kept = list.filter(bench.state.items, fn(item) { item.location != 1 })
    let filler =
      list.map(
        list.take(
          [
            0,
            1,
            2,
            3,
            4,
            5,
            6,
            7,
            8,
            9,
            10,
            11,
            12,
            13,
            14,
            15,
            16,
            17,
            18,
            19,
            20,
            21,
            22,
            23,
            24,
            25,
            26,
            27,
            28,
            29,
            30,
            31,
            32,
            33,
            34,
            35,
            36,
            37,
            38,
            39,
            40,
          ],
          size,
        ),
        fn(index) {
          item_charge_support.held(
            guid: 8000 + index,
            item2: 179,
            location: 1,
            bag_index: index,
            count: 1,
            charges: 0,
          )
        },
      )
    Bench(
      ..bench,
      state: State(..bench.state, items: list.append(kept, filler)),
    )
  }
  // The output is Item2 14892, no satchel material, and every slot is held.
  let full = bags_full(on_the_fixture(weapon_materials()))
  let #(after, outs) = crafted(bench: full, schematic: weapon, count: 1)
  assert_refused(
    name: "the output does not fit the bags",
    before: full.state,
    after:,
    outs:,
    schematic: weapon,
  )
  // The output is the satchel material 14775: the satchel holds the most of it, so the output
  // that fits no satchel goes to the bags, which hold no place.
  let limit = supply_satchel.limit(tables: full.rules.tables)
  let refining_bench =
    bags_full(on_the_fixture(
      Setup(
        ..setup(),
        schematics: [refining],
        tradeskills: [
          store.HeldTradeskill(tradeskill_id: 16, experience: 450, active: True),
        ],
        satchel: [
          store.HeldMaterial(material_id: tier_two_metal_id, count: 9),
          store.HeldMaterial(material_id: refined_id, count: limit),
        ],
      ),
    ))
  let #(after_refining, refining_outs) =
    crafted(bench: refining_bench, schematic: refining, count: 1)
  assert_refused(
    name: "the material output does not fit the satchel",
    before: refining_bench.state,
    after: after_refining,
    outs: refining_outs,
    schematic: refining,
  )
  // The same bags with a stack of the output that has room grow it: nothing is refused.
  let growing =
    Bench(
      ..full,
      state: State(..full.state, items: [
        item_charge_support.held(
          guid: 8999,
          item2: weapon_output,
          location: 1,
          bag_index: 0,
          count: 45,
          charges: 0,
        ),
        ..list.filter(full.state.items, fn(item) {
          item.location != 1 || item.bag_index != 0
        })
      ]),
    )
  let #(_, growing_outs) = crafted(bench: growing, schematic: weapon, count: 1)
  assert the_placing(request: the_ask(outs: growing_outs))
    == store.Placed(
      item2_id: Item2Id(weapon_output),
      grow: [store.StackGrowth(item_guid: 8999, held_count: 45, new_count: 50)],
      make: [],
    )
    as "a stack with room grows to its limit of 50, so the full bags are no reason to refuse"
}

pub fn a_craft_of_an_unknown_recipe_or_a_tier_too_high_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let two_materials = [
    store.HeldMaterial(material_id: tier_two_metal_id, count: 2),
    store.HeldMaterial(material_id: tier_two_cloth_id, count: 2),
  ]
  let at = fn(experience) {
    [store.HeldTradeskill(tradeskill_id: 16, experience:, active: True)]
  }
  let rows: List(#(String, Setup, Int)) = [
    #(
      "a recipe the character does not know",
      Setup(..weapon_materials(), schematics: []),
      weapon,
    ),
    #(
      "a recipe with no row",
      Setup(..weapon_materials(), schematics: [32_000]),
      32_000,
    ),
    #(
      "a tradeskill that is not active",
      Setup(..weapon_materials(), tradeskills: [
        store.HeldTradeskill(tradeskill_id: 16, experience: 5000, active: False),
      ]),
      weapon,
    ),
    #(
      "a tradeskill the character does not hold",
      Setup(..weapon_materials(), tradeskills: []),
      weapon,
    ),
    #(
      "a tier above the measured tier",
      Setup(
        ..setup(),
        schematics: [tier_two],
        tradeskills: at(449),
        satchel: two_materials,
      ),
      tier_two,
    ),
    #(
      "a recipe that is no plain one",
      Setup(..weapon_materials(), schematics: [not_plain]),
      not_plain,
    ),
  ]
  list.each(rows, fn(row) {
    let bench = on_the_fixture(row.1)
    let #(after, outs) = crafted(bench:, schematic: row.2, count: 1)
    assert_refused(
      name: row.0,
      before: bench.state,
      after:,
      outs:,
      schematic: row.2,
    )
  })
  // The measured tier is the number of rows whose requiredXp is reached: 450 reaches tier 2.
  let reached =
    on_the_fixture(
      Setup(
        ..setup(),
        schematics: [tier_two],
        tradeskills: at(450),
        satchel: two_materials,
      ),
    )
  let #(_, reached_outs) =
    crafted(bench: reached, schematic: tier_two, count: 1)
  assert path_unlock_support.asked(outs: reached_outs) != []
    as "a recipe of the measured tier is made"
  // The count the client sends for a plain recipe is 1; the rule refuses another.
  let counted = on_the_fixture(weapon_materials())
  list.each([0, 2, 10], fn(count) {
    let #(after, outs) = crafted(bench: counted, schematic: weapon, count:)
    assert_refused(
      name: "a count of " <> int.to_string(count),
      before: counted.state,
      after:,
      outs:,
      schematic: weapon,
    )
  })
}

pub fn a_craft_at_a_station_of_another_tradeskill_is_accepted_test() -> Nil {
  use <- owned_test.run(60_000)
  // The client never compares the station's tradeskill with the recipe's.
  let cooking_setup =
    Setup(
      ..setup(),
      schematics: [cooking],
      tradeskills: [
        store.HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
      ],
      satchel: [store.HeldMaterial(material_id: cooking_satchel_id, count: 2)],
      bags: [#(cooking_bag_item, 1)],
    )
  let rows = [
    #(
      "a Cooking recipe at the Weaponsmith's station",
      Setup(..cooking_setup, station: weapons_station),
      cooking,
      2,
    ),
    #(
      "a Cooking recipe at the Cooking station",
      Setup(..cooking_setup, station: cooking_station),
      cooking,
      2,
    ),
    #(
      "a Cooking recipe at a station of any tradeskill",
      Setup(..cooking_setup, station: any_station),
      cooking,
      2,
    ),
    #(
      "a Weaponsmith recipe at the Cooking station",
      Setup(..weapon_materials(), station: cooking_station),
      weapon,
      16,
    ),
    #(
      "a Weaponsmith recipe at a station of any tradeskill",
      Setup(..weapon_materials(), station: any_station),
      weapon,
      16,
    ),
  ]
  list.each(rows, fn(row) {
    let bench = on_the_fixture(row.1)
    let #(_, outs) = crafted(bench:, schematic: row.2, count: 1)
    let request = the_ask(outs:)
    let assert store.CraftItem(tradeskill_id:, ..) = request
      as { row.0 <> ": the ask is a craft's" }
    assert tradeskill_id == row.3
      as { row.0 <> ": the experience goes to the recipe's tradeskill" }
  })
}

pub fn a_craft_awards_the_tier_row_experience_and_a_new_tier_adds_its_recipes_test() -> Nil {
  use <- owned_test.run(60_000)
  let tier_three = 2941
  let tier_three_materials = [
    store.HeldMaterial(material_id: 13, count: 2),
    store.HeldMaterial(material_id: 124, count: 2),
  ]
  // The tier row of the recipe's tier gives its craftXp: 10, 40 and 160 for tiers 1 to 3.
  let rows = [
    #("tier 1", weapon, 0, 10, weapon_materials().satchel),
    #("tier 2", tier_two, 450, 40, [
      store.HeldMaterial(material_id: tier_two_metal_id, count: 2),
      store.HeldMaterial(material_id: tier_two_cloth_id, count: 2),
    ]),
    #("tier 3", tier_three, 2160, 160, tier_three_materials),
  ]
  list.each(rows, fn(row) {
    let #(name, schematic, experience, award, satchel) = row
    let bench =
      on_the_fixture(
        Setup(
          ..setup(),
          schematics: [schematic],
          tradeskills: [
            store.HeldTradeskill(tradeskill_id: 16, experience:, active: True),
          ],
          satchel:,
        ),
      )
    let #(asking, outs) = crafted(bench:, schematic:, count: 1)
    let assert store.CraftItem(experience: before, experience_after: after, ..) =
      the_ask(outs:)
      as { name <> ": the ask is a craft's" }
    assert before == experience as { name <> ": the experience held is asked" }
    assert after == experience + award
      as { name <> ": the tier row's craftXp is added" }
    let #(saved, saved_outs) =
      answered(
        state: asking,
        rules: bench.rules,
        answer: stacks_made(request: the_ask(outs:)),
      )
    assert list.contains(
      told(outs: saved_outs),
      Skill(tradeskill: 16, experience: experience + award, active: 1),
    )
      as { name <> ": 0x860 tells the new experience" }
    assert saved.tradeskills
      == [
        store.HeldTradeskill(
          tradeskill_id: 16,
          experience: experience + award,
          active: True,
        ),
      ]
      as { name <> ": the character holds it" }
  })
  // 440 and a craft of 10 reach 450, the requiredXp of tier 2: the recipes the client learns at
  // tier 2 are added to the set, with no 0x85F, as the client adds them for itself on the 0x860.
  let crossing =
    on_the_fixture(
      Setup(..weapon_materials(), tradeskills: [
        store.HeldTradeskill(tradeskill_id: 16, experience: 440, active: True),
      ]),
    )
  assert !set.contains(crossing.state.schematics, learned_at_tier_two)
    as "the recipe of tier 2 is not known at tier 1"
  let #(asking, asked) = crafted(bench: crossing, schematic: weapon, count: 1)
  let #(saved, saved_outs) =
    answered(
      state: asking,
      rules: crossing.rules,
      answer: stacks_made(request: the_ask(outs: asked)),
    )
  assert tradeskill_book.tiers(
      book: saved.tradeskills,
      tables: crossing.rules.tables,
    )
    == dict.from_list([#(16, 2)])
    as "450 experience measures tier 2"
  assert set.contains(saved.schematics, learned_at_tier_two)
    as "the tier's recipe joins the set"
  assert !list.contains(loot.ids(outs: saved_outs), opcode_schematic_learned)
    as "the client adds a tier's recipes for itself, so no 0x85F is sent"
  // A craft inside a tier adds no recipe.
  let entered = on_the_fixture(weapon_materials())
  // The set a character holds in play already has the recipes its tiers give, as world entry
  // joins them (`auto_recipes_joined`); the planted state does not, so it is given them here.
  let inside =
    Bench(
      ..entered,
      state: State(
        ..entered.state,
        schematics: set.union(
          entered.state.schematics,
          tradeskill_book.auto_recipes(
            book: entered.state.tradeskills,
            tables: entered.rules.tables,
          ),
        ),
      ),
    )
  let #(inside_asking, inside_asked) =
    crafted(bench: inside, schematic: weapon, count: 1)
  let #(inside_saved, _) =
    answered(
      state: inside_asking,
      rules: inside.rules,
      answer: stacks_made(request: the_ask(outs: inside_asked)),
    )
  assert inside_saved.schematics == inside.state.schematics
    as "no recipe is added inside a tier"
  // The experience stops at the requiredXp of the tradeskill's top tier, 109134 for tradeskill
  // 16 (tier 6), as bezgelor caps it: a craft of 10 at 109130 holds 109134, and one at the cap
  // adds nothing.
  let capped = fn(held: Int) {
    let bench =
      on_the_fixture(
        Setup(..weapon_materials(), tradeskills: [
          store.HeldTradeskill(
            tradeskill_id: 16,
            experience: held,
            active: True,
          ),
        ]),
      )
    let #(asking, outs) = crafted(bench:, schematic: weapon, count: 1)
    let assert store.CraftItem(experience_after:, ..) = the_ask(outs:)
    let #(saved, saved_outs) =
      answered(
        state: asking,
        rules: bench.rules,
        answer: stacks_made(request: the_ask(outs:)),
      )
    #(experience_after, saved.tradeskills, told(outs: saved_outs))
  }
  let #(near_after, near_book, _) = capped(109_130)
  assert near_after == 109_134
    && near_book
    == [
      store.HeldTradeskill(tradeskill_id: 16, experience: 109_134, active: True),
    ]
    as "a craft near the top tier's requiredXp stops at it"
  let #(top_after, _, top_told) = capped(109_134)
  assert top_after == 109_134
    as "a craft at the top tier's requiredXp adds nothing"
  assert !list.any(top_told, fn(frame) {
    case frame {
      Skill(..) -> True
      _ -> False
    }
  })
    as "and 0x860 is not sent, the experience being as it was"
  // A recipe whose tier row gives no experience (Cooking tier 1: craftXp 0) sends no 0x860.
  let cooking_bench =
    on_the_fixture(
      Setup(
        ..setup(),
        schematics: [cooking],
        tradeskills: [
          store.HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
        ],
        satchel: [store.HeldMaterial(material_id: cooking_satchel_id, count: 2)],
        bags: [#(cooking_bag_item, 1)],
      ),
    )
  let #(cooking_asking, cooking_asked) =
    crafted(bench: cooking_bench, schematic: cooking, count: 1)
  let #(_, cooking_saved) =
    answered(
      state: cooking_asking,
      rules: cooking_bench.rules,
      answer: stacks_made(request: the_ask(outs: cooking_asked)),
    )
  assert !list.any(told(outs: cooking_saved), fn(frame) {
    case frame {
      Skill(..) -> True
      _ -> False
    }
  })
    as "a craft that adds no experience sends no 0x860"
  assert list.contains(
    told(outs: cooking_saved),
    Result(pass: 1, schematic: cooking, item2: 29_521, experience: 0),
  )
    as "and 0x853 tells the experience 0"
}

/// TradeskillTier rows 34, 35 and 36 are tradeskill 16's tiers 1 to 3 (requiredXp 0, 450, 2160);
/// row 1 is tradeskill 1's tier 1. Achievement 1470 is the client's type 37 row of tier row 34 and
/// 1151 of tier row 1.
fn tier_rows() -> List(achievement_support.Listed) {
  [
    achievement_support.object_listing(
      id: 20_001,
      type_id: 37,
      object: 35,
      value: 1,
    ),
    achievement_support.object_listing(
      id: 20_002,
      type_id: 37,
      object: 36,
      value: 1,
    ),
  ]
}

/// The achievements the end of the input after this state asks the store to save, by id.
fn completed_tiers(state state: State, rules rules: Rules) -> List(Int) {
  let #(_, outs) = driver.steps(state:, rules:, messages: [loot.end_of_input()])
  driver.achievement_changes(outs:)
  |> list.flatten
  |> list.map(fn(change) { change.achievement_id })
}

pub fn a_tier_of_an_active_tradeskill_completes_its_rows_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: tier_rows())
  // The XP rise: the craft's 10 takes tradeskill 16 from 440 to 450, its tier 2.
  let bench =
    bench(
      setup: Setup(..weapon_materials(), tradeskills: [
        store.HeldTradeskill(tradeskill_id: 16, experience: 440, active: True),
      ]),
      tables:,
    )
  let #(asking, asked) = crafted(bench:, schematic: weapon, count: 1)
  let #(after, _) =
    answered(
      state: asking,
      rules: bench.rules,
      answer: stacks_made(request: the_ask(outs: asked)),
    )
  assert completed_tiers(state: after, rules: bench.rules) == [1470, 20_001]
    as "the XP rise completes the rows of tiers 1 and 2, and not of tier 3"
  // A learn and a learn again, by the store's answer.
  let learned = fn(book, changes) {
    let asking =
      State(
        ..bench.state,
        tradeskills: book,
        achievements: [],
        asking: Some(character_ask.Tradeskilling(
          changes:,
          facts: facts_support.none(),
          seq: Some(1),
        )),
      )
    let #(after, _) =
      driver.steps(state: asking, rules: bench.rules, messages: [
        character_message.Answered(
          outcome: character_ask.Answered(store.ForTradeskills(
            store.TradeskillsSaved,
          )),
        ),
      ])
    completed_tiers(state: after, rules: bench.rules)
  }
  let held = fn(id, experience, active) {
    store.HeldTradeskill(tradeskill_id: id, experience:, active:)
  }
  assert learned([], [held(1, 0, True)]) == [1151]
    as "a learned tradeskill holds its tier 1"
  assert learned([held(16, 500, False)], [held(16, 500, True)])
    == [1470, 20_001]
    as "a tradeskill learned again is judged by the experience it kept"
  assert learned([held(16, 500, True)], [
      held(16, 500, False),
      held(1, 0, True),
    ])
    == [1151]
    as "a dropped tradeskill is not judged"
}

pub fn a_craft_saves_the_craft_then_the_achievement_then_the_recipe_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_rewards(
    listed: [
      achievement_support.object_listing(
        id: 20_011,
        type_id: 35,
        object: weapon_output,
        value: 1,
      ),
    ],
    rewards: [#(20_011, [2954])],
  )
  let bench = bench(setup: weapon_materials(), tables:)
  // Tier 1 of the tradeskill is completed already, so the craft's one row is the counted one.
  let bench =
    Bench(
      ..bench,
      state: State(..bench.state, achievements: [achievement_support.met(1470)]),
    )
  let end = fn(state) {
    driver.steps(state:, rules: bench.rules, messages: [loot.end_of_input()])
  }
  let #(crafting, asked) = crafted(bench:, schematic: weapon, count: 1)
  let request = the_ask(outs: asked)
  let #(made, craft_told) =
    answered(state: crafting, rules: bench.rules, answer: stacks_made(request:))
  assert list.last(loot.ids(outs: craft_told)) == Ok(opcode_craft_result)
    as "the craft is told first"
  let #(saving, outs) = end(made)
  let complete = achievement_support.met(20_011)
  assert outs
    == [
      driver.achievement_ask_for(state: saving, rules: bench.rules, changes: [
        complete,
      ]),
    ]
    as "then the boundary asks the store to save the achievement"
  let #(saved, achievement_told) =
    driver.steps(state: saving, rules: bench.rules, messages: [
      driver.an_achievements_answer(answer: store.AchievementsSaved),
    ])
  assert driver.written_ids(achievement_told) == [0x00AF]
    as "the answer tells it in one 0xAF"
  let #(learning, outs) = end(saved)
  assert path_unlock_support.asked(outs:)
    == [
      store.Schematics(
        store.LearnSchematic(
          account_id: bench.rules.account_id,
          character_id: bench.state.character_id,
          session_epoch: bench.state.saves.session_epoch,
          tradeskill_schematic2_ids: [2954],
        ),
      ),
    ]
    as "then the next boundary asks to learn the reward recipe"
  let #(_, recipe_told) =
    driver.steps(state: learning, rules: bench.rules, messages: [
      character_message.Answered(
        outcome: character_ask.Answered(
          store.ForSchematics(store.Learned(added: [2954])),
        ),
      ),
    ])
  assert driver.written_ids(recipe_told) == [opcode_schematic_learned]
    as "and its answer tells it in one 0x85F"
}

/// A character who holds Runecrafting at an engraving station in reach, whose window it holds,
/// with the stacks `bags`.
fn rune_setup(bags bags: List(#(Int, Int))) -> Setup {
  Setup(
    ..setup(),
    station: engraving_station,
    tradeskills: [
      store.HeldTradeskill(
        tradeskill_id: runecrafting,
        experience: 0,
        active: True,
      ),
    ],
    schematics: [],
    bags:,
    window: Some(interaction.EngravingStation(unit_id: trainers.unit)),
  )
}

/// The warnings' text the refused craft logged, as one.
fn refusal_logged(outs outs: List(Out)) -> String {
  string.join(driver.warnings(outs), "; ")
}

pub fn a_rune_craft_takes_the_materials_and_gives_one_rune_with_no_experience_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(rune, rune_output, rune_sign, 2, rune_fragment, 1, "a stat rune"),
      #(
        fusion_rune,
        fusion_output,
        fusion_sign,
        24,
        fusion_fragment,
        12,
        "a fusion rune",
      ),
    ],
    fn(row) {
      let #(schematic, output, sign, signs, fragment, fragments, why) = row
      // Three signs more than the recipe takes stay in the bags.
      let bench =
        on_the_fixture(
          rune_setup(bags: [#(sign, signs + 3), #(fragment, fragments)]),
        )
      let #(asking, outs) = crafted(bench:, schematic:, count: 1)
      let request = the_ask(outs:)
      assert the_stacks_taken(request:)
        == [
          store.SoldStack(
            item_guid: first_guid,
            location: 1,
            held_count: signs + 3,
            sold_count: signs,
          ),
          store.SoldStack(
            item_guid: first_guid + 1,
            location: 1,
            held_count: fragments,
            sold_count: fragments,
          ),
        ]
        as { why <> ": the sign and the fragment leave the bags" }
      let assert store.CraftItem(
        tradeskill_id:,
        experience:,
        experience_after:,
        ..,
      ) = request
        as { why <> ": the ask is a craft's" }
      assert #(tradeskill_id, experience, experience_after)
        == #(runecrafting, 0, 0)
        as { why <> ": TradeskillTier 76 gives no experience" }
      let assert store.Placed(
        item2_id: Item2Id(made),
        grow: [],
        make: [store.NewStack(location: 1, stack_count: 1, ..)],
      ) = the_placing(request:)
        as { why <> ": one rune in a new stack of the bags" }
      assert made == output as { why <> ": the recipe's output" }
      let #(after, saved) =
        answered(
          state: asking,
          rules: bench.rules,
          answer: stacks_made(request:),
        )
      assert told(outs: saved)
        == [
          Counted(guid: first_guid, count: 3, reason: reason_crafting),
          Removed(guid: first_guid + 1, reason: reason_crafting),
          Added(
            guid: made_guid,
            item2: output,
            count: 1,
            reason: reason_crafting,
          ),
          Result(pass: 1, schematic:, item2: output, experience: 0),
        ]
        as { why <> ": the items, then 0x853, and no 0x860" }
      assert in_bags(state: after, item2: output) == 1
        as { why <> ": the rune is in the bags" }
    },
  )
}

pub fn a_craft_at_the_other_kind_of_station_window_takes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let rune_bags = [#(rune_sign, 2), #(rune_fragment, 1)]
  list.each(
    [
      #(
        "a rune recipe at a crafting station's window",
        Setup(
          ..rune_setup(bags: rune_bags),
          window: Some(interaction.Station(unit_id: trainers.unit)),
        ),
        rune,
        "no engraving station window",
      ),
      #(
        "a Cooking recipe at an engraving window",
        Setup(
          ..weapon_materials(),
          station: engraving_station,
          tradeskills: [
            store.HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
          ],
          satchel: [
            store.HeldMaterial(material_id: cooking_satchel_id, count: 2),
          ],
          bags: [#(cooking_bag_item, 1)],
          window: Some(interaction.EngravingStation(unit_id: trainers.unit)),
        ),
        cooking,
        "no station window",
      ),
    ],
    fn(row) {
      let #(name, setup, schematic, word) = row
      let bench = on_the_fixture(setup)
      let #(after, outs) = crafted(bench:, schematic:, count: 1)
      assert_refused(name:, before: bench.state, after:, outs:, schematic:)
      assert string.contains(refusal_logged(outs:), word)
        as { name <> ": refused for the window" }
    },
  )
}

pub fn a_rune_recipe_without_runecrafting_takes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let bench =
    on_the_fixture(
      Setup(
        ..rune_setup(bags: [#(rune_sign, 2), #(rune_fragment, 1)]),
        tradeskills: [],
      ),
    )
  let #(after, outs) = crafted(bench:, schematic: rune, count: 1)
  assert_refused(
    name: "no Runecrafting",
    before: bench.state,
    after:,
    outs:,
    schematic: rune,
  )
  assert string.contains(refusal_logged(outs:), "is not known")
    as "the client learns no rune recipe without the tradeskill"
}
