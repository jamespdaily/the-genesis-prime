//// The character's rule for a circuit craft (`character_rule.step` on the craft the unit's cast
//// raised for the client's 0x852, on what the unit tells of the 0x84f finish cast and on the
//// store's answers), over the shared fixture tables. Expected values come from these places.
//// - `opcode.0x854` and `opcode.0x854.circuit_words`: 0x854 replaces the client's whole current
////   craft, schematic 0 for none, and its rune word holds the version 1 and an element for each
////   socket.
//// - `opcode.0x84f`: byte i of the property word is the property of entry i plus 1, byte 6 is
////   0 and the top byte the version 1; the five charges are signed.
//// - `0x14059d660`, `0x14040f160`, `0x140592380`: the window sends a finish only with each
////   socket holding one of the ten socket properties, no property twice (Crafting.lua), a
////   charge of 4 clicks at most (GameFormula 1229: 32 a click, 128 in all), a split of 0 or 1
////   and a failure chance at most 0.3.
//// - `0x14059c630`: a power core (Item2Category 143) held in the bags, the bank, the realm
////   bank or the satchel, of a level at most the output's requiredItemLevel.
//// - The arithmetic as in `character/tradeskill/circuit_craft_test`: one click on one of two
////   sockets of recipe 5617 with core 84107 is a chance of 0.15625, two clicks with the quality 3
////   core 82641 0.296875, and the cost is 1,275 copper.
//// - The rows (the fixture), by `tools/table_rows`: TradeskillSchematic2 5617 (tradeskill 1, tier
////   2, makes 81404 x1 from 81830 x4 and 81870 x2, fails to 81889), 6391 (a
////   universal recipe). TradeskillTier 2 of tradeskill 1: craftXp 20, failXp 4, requiredXp 270.
////   The satchel's materials: 81830 is material 179, 81870 is 256, the cores 84107 and 82641
////   are 133 and 130, 82647 is 145.

import character/character_loot_support as loot
import character/craft_bench
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/character/tradeskill/circuit_craft
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/item_added
import genesis_prime/data/message/supply_satchel_update
import genesis_prime/data/message/tradeskill_additive_add.{TradeskillAdditiveAdd}
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish, TradeskillCircuitFinish,
}
import genesis_prime/data/message/tradeskill_craft_result
import genesis_prime/data/message/tradeskill_current_craft
import genesis_prime/data/message/tradeskill_grid_craft.{TradeskillGridCraft}
import genesis_prime/data/message/tradeskill_update
import genesis_prime/data/table/id.{Item2Id, TradeskillId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/grid_point
import genesis_prime/platform/store/store.{type CurrentCraft, CurrentCraft}
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/tradeskill/circuit
import genesis_prime/shared/tradeskill/talent_bonus
import genesis_prime/shared/unit/unit_facts.{type Facts}
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import shared/item/item_charge_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/item_builder
import support/path_unlock_support
import support/planted_table.{Integer}
import support/trainer_support as trainers
import tools/owned_test

/// Creature2 21793: a station of any tradeskill.
const any_station = 21_793

const recipe = 5617

const output_item = 81_404

const fail_item = 81_889

const weak_core = 84_107

const rare_core = 82_641

const high_core = 82_647

const weak_core_material = 133

const rare_core_material = 130

const first_material = 179

const second_material = 256

/// The client's cast id of the finish casts.
const cast_id = 9

/// The craft id the store gave the craft held.
const craft_id = 77

/// The seq the client's requests are forwarded with.
const seq = 5

/// Air on entry 0 and Fire on entry 1: 1 + 4 x 8.
const air_fire = 33

/// The rune word of a craft with `air_fire`: the version 1, and the groups from bit 8.
const air_fire_word = 8449

/// Properties 32 (Air) on entry 0 and 34 (Fire) on entry 1: the bytes 33 and 35.
const air_and_fire = 0x0100000000002321

const cost = 1275

/// A word of the roll that no chance allowed reaches.
const passing_roll = 4_294_967_295

const opcode_current_craft = 0x0854

const opcode_craft_result = 0x0853

const opcode_item_added = 0x0111

const opcode_satchel_update = 0x0199

const opcode_tradeskill_update = 0x0860

const opcode_currency_changed = 0x0919

/// What the client is told, in order.
type Told {
  /// 0x854: the recipe (0 for none), the count and the word of the sockets' elements.
  Current(schematic: Int, crafts: Int, elements: Int)
  Satchel(material: Int, count: Int)
  Added(item2: Int, count: Int)
  Credits(total: Int)
  Skill(tradeskill: Int, experience: Int)
  Result(pass: Int, schematic: Int, item2: Int, experience: Int)
}

/// The 0x854 of a player with no craft.
const no_craft = Current(schematic: 0, crafts: 0, elements: 0)

/// The 0x854 of the circuit craft held.
const held = Current(schematic: recipe, crafts: 1, elements: air_fire_word)

/// Every frame the outs write, those the unit's copy carries and those that settle an intent.
fn frames(outs outs: List(Out)) -> List(Told) {
  list.append(loot.written(outs:), driver.settled_frames(outs:))
  |> list.filter_map(fn(frame) {
    case frame.message_id {
      id if id == opcode_current_craft -> {
        let assert Ok(message) = tradeskill_current_craft.decode(frame.body)
        assert message.circuit_stat_word == 0 as "no property is pinned"
        Ok(Current(
          schematic: message.schematic_id,
          crafts: message.craft_count,
          elements: message.circuit_rune_word,
        ))
      }
      id if id == opcode_satchel_update -> {
        let assert Ok(message) = supply_satchel_update.decode(frame.body)
        Ok(Satchel(material: message.material_id, count: message.stack_count))
      }
      id if id == opcode_item_added -> {
        let assert Ok(message) = item_added.decode(frame.body)
        let item = message.held_item.item
        Ok(Added(item2: item.item_id, count: item.stack_count))
      }
      id if id == opcode_currency_changed -> {
        let assert Ok(message) = currency_changed.decode(frame.body)
        Ok(Credits(total: message.total))
      }
      id if id == opcode_tradeskill_update -> {
        let assert Ok(message) = tradeskill_update.decode(frame.body)
        Ok(Skill(
          tradeskill: message.entry.tradeskill_id,
          experience: message.entry.experience,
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

/// What a test plants.
type Setup {
  Setup(
    gap: Float,
    tradeskills: List(store.HeldTradeskill),
    schematics: List(Int),
    satchel: List(store.HeldMaterial),
    bags: List(#(Int, Int)),
    /// An item2 held in the location 2 (the bank) or 10 (the realm bank).
    banked: List(#(Int, Int)),
    credits: Int,
    craft: Option(CurrentCraft),
    picks: List(store.HeldTalent),
  )
}

fn weaponsmith() -> store.HeldTradeskill {
  store.HeldTradeskill(tradeskill_id: 1, experience: 270, active: True)
}

fn material(material_id: Int, count: Int) -> store.HeldMaterial {
  store.HeldMaterial(material_id:, count:)
}

/// A Weaponsmith of tier 2 who knows recipe 5617, holds its materials and one weak core, beside
/// a station in reach.
fn setup() -> Setup {
  Setup(
    gap: 1.0,
    tradeskills: [weaponsmith()],
    schematics: [recipe, 6391],
    satchel: [
      material(first_material, 4),
      material(second_material, 2),
      material(weak_core_material, 1),
    ],
    bags: [],
    banked: [],
    credits: 5000,
    craft: None,
    picks: [],
  )
}

fn circuit_held() -> CurrentCraft {
  CurrentCraft(
    craft_id:,
    tradeskill_schematic2_id: recipe,
    craft_count: 1,
    additive_count: 0,
    marker: grid_point.origin,
    socket_groups: air_fire,
  )
}

/// `setup` holding the circuit craft, its materials gone and a weak core in the satchel.
fn crafting() -> Setup {
  Setup(
    ..setup(),
    satchel: [material(weak_core_material, 1)],
    craft: Some(circuit_held()),
  )
}

type Bench {
  Bench(state: State, rules: Rules, picture: shown.Picture)
}

fn bench(setup setup: Setup) -> Bench {
  bench_on(setup:, tables: character_tables.shared())
}

fn bench_on(setup setup: Setup, tables tables: table_store.Tables) -> Bench {
  let #(player, rules) = driver.a_player_in(tables:, level: 20, quests: [])
  let kept =
    list.filter(player.character.items, fn(item) { item.location != 1 })
  let planted =
    item_charge_support.bag_stacks(stacks: setup.bags, first_guid: 9001)
  let banked =
    list.index_map(setup.banked, fn(entry, index) {
      item_charge_support.held(
        guid: 9101 + index,
        item2: entry.0,
        location: entry.1,
        bag_index: index,
        count: 1,
        charges: 0,
      )
    })
  Bench(
    state: State(
      ..player.character,
      items: list.flatten([kept, planted, banked]),
      tradeskills: setup.tradeskills,
      talent_picks: setup.picks,
      schematics: set.from_list(setup.schematics),
      materials: setup.satchel,
      currencies: currency.with_amount(
        currencies: player.character.currencies,
        currency_type_id: currency.credits_type,
        total: setup.credits,
      ),
      grid_craft: grid_craft.State(current: setup.craft, finishing: None),
      window: Some(interaction.Station(unit_id: trainers.unit)),
    ),
    rules: trainers.rules_with_the_vendor(rules:),
    picture: trainers.picture_with_the_vendor(
      creature_id: any_station,
      gap: setup.gap,
    ),
  )
}

fn step(
  state state: State,
  bench bench: Bench,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules: bench.rules,
    now: world_entry_support.now(),
    message:,
  )
}

/// The rule's step on the store's answer, then on the unit's `Applied` of each copy it sent.
fn saved(
  state state: State,
  bench bench: Bench,
  answer answer: store.GridCraftAnswer,
) -> #(State, List(Out)) {
  let #(after, outs) =
    step(
      state:,
      bench:,
      message: character_message.Answered(
        outcome: character_ask.Answered(answer: store.ForGridCraft(answer)),
      ),
    )
  path_unlock_support.applied(state: after, rules: bench.rules, outs:)
}

/// The one request of the craft that `outs` ask the store.
fn the_ask(outs outs: List(Out)) -> store.GridCraftRequest {
  let assert [store.GridCraft(request:)] = path_unlock_support.asked(outs:)
    as "the store is asked once"
  request
}

fn facts(bench bench: Bench) -> Facts {
  facts_support.at(picture: bench.picture, now_ms: 2000)
}

/// The craft the unit's cast raised for the client's 0x852 at the station.
fn started(
  bench bench: Bench,
  schematic schematic: Int,
  count count: Int,
) -> #(State, List(Out)) {
  step(
    state: bench.state,
    bench:,
    message: character_message.Craft(
      from: bench.state.unit,
      station: trainers.unit,
      schematic:,
      count:,
      facts: facts(bench:),
    ),
  )
}

/// The finish the window of the craft held sends with no charge.
fn press() -> TradeskillCircuitFinish {
  TradeskillCircuitFinish(
    client_cast_id: cast_id,
    station_unit_id: trainers.unit,
    schematic_id: recipe,
    property_word: air_and_fire,
    core_item2_id: weak_core,
    split_step: 0,
    charges: [0, 0, 0, 0, 0],
  )
}

/// `press` with these charges, each signed.
fn charged(charges charges: List(Int)) -> TradeskillCircuitFinish {
  TradeskillCircuitFinish(
    ..press(),
    charges: list.map(charges, int.bitwise_and(_, 0xFFFF_FFFF)),
  )
}

fn cast_event(
  bench bench: Bench,
  event event: craft_spell.FinishEvent,
) -> character_message.Message {
  character_message.GridFinish(
    from: bench.state.unit,
    cast: craft_spell.FinishCast(client_cast_id: cast_id, event:),
    facts: facts(bench:),
  )
}

fn began(
  state state: State,
  bench bench: Bench,
  press press: TradeskillCircuitFinish,
) -> #(State, List(Out)) {
  step(
    state:,
    bench:,
    message: cast_event(bench:, event: craft_spell.BeganCircuit(press:)),
  )
}

fn landed(state state: State, bench bench: Bench) -> #(State, List(Out)) {
  step(
    state:,
    bench:,
    message: cast_event(
      bench:,
      event: craft_spell.Landed(station_unit_id: trainers.unit),
    ),
  )
}

fn rolled(
  state state: State,
  bench bench: Bench,
  word word: Int,
) -> #(State, List(Out)) {
  step(state:, bench:, message: loot.drawn(<<word:32>>))
}

/// The finish `press` cast to its end, its roll the word `word`.
fn finished(
  bench bench: Bench,
  press press: TradeskillCircuitFinish,
  word word: Int,
) -> #(State, List(Out)) {
  let #(running, first) = began(state: bench.state, bench:, press:)
  assert path_unlock_support.asked(outs: first) == []
    && !list.any(first, loot.is_draw)
    as "nothing is asked or drawn when the cast begins"
  let #(drawing, outs) = landed(state: running, bench:)
  assert list.filter(outs, loot.is_draw) == [character_rule.Draw(count: 4)]
    as "the roll is one word, drawn when the cast lands"
  assert path_unlock_support.asked(outs:) == []
  rolled(state: drawing, bench:, word:)
}

/// Asserts a request the server refuses: nothing asked, nothing drawn, the client told the craft
/// it holds or none, and nothing held changed.
fn assert_refused(
  name name: String,
  told told: Told,
  before before: State,
  after after: State,
  outs outs: List(Out),
) -> Nil {
  assert path_unlock_support.asked(outs:) == []
    as { name <> ": the store is not asked" }
  assert !list.any(outs, loot.is_draw) as { name <> ": nothing is drawn" }
  assert frames(outs:) == [told]
    as { name <> ": the client is told the craft it holds and nothing else" }
  assert after.materials == before.materials
    && after.items == before.items
    && after.currencies == before.currencies
    && after.tradeskills == before.tradeskills
    && after.grid_craft.current == before.grid_craft.current
    as { name <> ": nothing held changes" }
}

pub fn a_circuit_start_is_refused_and_answers_with_the_craft_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let other = CurrentCraft(..circuit_held(), tradeskill_schematic2_id: 6391)
  let rows = [
    #("a count of 2", setup(), recipe, 2, no_craft),
    #("a universal recipe", setup(), 6391, 1, no_craft),
    #(
      "a craft held",
      Setup(..setup(), craft: Some(other)),
      recipe,
      1,
      Current(schematic: 6391, crafts: 1, elements: air_fire_word),
    ),
    #(
      "a material short",
      Setup(..setup(), satchel: [
        material(first_material, 4),
        material(second_material, 1),
      ]),
      recipe,
      1,
      no_craft,
    ),
    #("no station in reach", Setup(..setup(), gap: 40.0), recipe, 1, no_craft),
    #(
      "the tradeskill not held",
      Setup(..setup(), tradeskills: []),
      recipe,
      1,
      no_craft,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, setup, schematic, count, told) = row
    let bench = bench(setup)
    let #(after, outs) = started(bench:, schematic:, count:)
    assert_refused(name:, told:, before: bench.state, after:, outs:)
  })
  // Every recipe of the fixtures is one the client learns by itself (flags bit 0), so a recipe
  // the player would have to learn is 5617 with no flag.
  use tables <- fixture_tables.changed(
    table: "TradeskillSchematic2",
    id: recipe,
    with: [#("flags", Integer(0))],
  )
  let bench = bench_on(setup: Setup(..setup(), schematics: []), tables:)
  let #(after, outs) = started(bench:, schematic: recipe, count: 1)
  assert_refused(
    name: "a recipe not known",
    told: no_craft,
    before: bench.state,
    after:,
    outs:,
  )
}

pub fn a_circuit_finish_at_the_limits_is_accepted_test() -> Nil {
  use <- owned_test.run(60_000)
  let rare = Setup(..crafting(), satchel: [material(rare_core_material, 1)])
  let rows = [
    #("four clicks up and down", crafting(), charged([4, -4, 0, 0, 0])),
    #(
      "a split of 1",
      crafting(),
      TradeskillCircuitFinish(..press(), split_step: 1),
    ),
    #(
      "a chance just under 0.3",
      rare,
      TradeskillCircuitFinish(
        ..charged([2, 0, 0, 0, 0]),
        core_item2_id: rare_core,
      ),
    ),
    #(
      "exactly the credits it costs",
      Setup(..crafting(), credits: cost),
      press(),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, setup, press) = row
    let bench = bench(setup)
    let #(_, outs) = finished(bench:, press:, word: passing_roll)
    let assert store.FinishCircuit(placed: [placed], ..) = the_ask(outs:)
      as { name <> ": the finish is asked" }
    assert placed.item2_id == Item2Id(output_item) as name
  })
}

pub fn a_finish_the_window_would_not_send_is_refused_and_draws_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let word = fn(property_word) {
    TradeskillCircuitFinish(..press(), property_word:)
  }
  let core = fn(core_item2_id) {
    TradeskillCircuitFinish(..press(), core_item2_id:)
  }
  let holding = fn(material_id) {
    Setup(..crafting(), satchel: [material(material_id, 1)])
  }
  let rows = [
    #("an unset socket as byte 1", crafting(), word(0x0100000000000121)),
    #("an unset socket as byte 0", crafting(), word(0x0100000000000021)),
    #("a word of 0", crafting(), word(0)),
    #("a property not of the ten", crafting(), word(0x0100000000000421)),
    #("one property twice", crafting(), word(0x0100000000002121)),
    #("a property past the sockets", crafting(), word(0x01000000001E2321)),
    #("a charge past the sockets", crafting(), charged([0, 0, 1, 0, 0])),
    #("a version other than 1", crafting(), word(0x0200000000002321)),
    #("a byte 6 other than 0", crafting(), word(0x0101000000002321)),
    #("a charge of 5", crafting(), charged([5, -4, 0, 0, 0])),
    #(
      "a charge whose 32-bit product is 0",
      crafting(),
      charged([0x0800_0000, 0, 0, 0, 0]),
    ),
    #("four charges", crafting(), charged([0, 0, 0, 0])),
    #("a chance above 0.3", crafting(), charged([2, 0, 0, 0, 0])),
    #(
      "a split of 2",
      crafting(),
      TradeskillCircuitFinish(..press(), split_step: 2),
    ),
    #(
      "another recipe",
      crafting(),
      TradeskillCircuitFinish(..press(), schematic_id: 6391),
    ),
    #("a core of another category", holding(first_material), core(81_830)),
    #("a core too high for the item", holding(145), core(high_core)),
    #("a core not held", crafting(), core(rare_core)),
    #("no core", crafting(), core(0)),
    #("credits short", Setup(..crafting(), credits: cost - 1), press()),
    #(
      "no bag room",
      Setup(..crafting(), bags: list.repeat(#(fail_item, 1), 16)),
      press(),
    ),
    #("the station gone", Setup(..crafting(), gap: 40.0), press()),
    #("the tradeskill dropped", Setup(..crafting(), tradeskills: []), press()),
  ]
  list.each(rows, fn(row) {
    let #(name, setup, press) = row
    let bench = bench(setup)
    let #(running, outs) = began(state: bench.state, bench:, press:)
    assert_refused(
      name:,
      told: held,
      before: bench.state,
      after: running,
      outs:,
    )
    let #(after, outs) = landed(state: running, bench:)
    assert path_unlock_support.asked(outs:) == []
      && !list.any(outs, loot.is_draw)
      && after.grid_craft.current == bench.state.grid_craft.current
      as { name <> ": the cast that lands finishes nothing" }
  })
}

pub fn the_core_is_taken_from_every_place_the_window_offers_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let none = Setup(..crafting(), satchel: [])
  let from_satchel = #([], [
    store.MaterialChange(material_id: weak_core_material, held: 1, after: 0),
  ])
  let from_stack = fn(item_guid, location) {
    #(
      [store.SoldStack(item_guid:, location:, held_count: 1, sold_count: 1)],
      [],
    )
  }
  let rows = [
    #("the satchel", crafting(), from_satchel),
    #("the bags", Setup(..none, bags: [#(weak_core, 1)]), from_stack(9001, 1)),
    #("the bank", Setup(..none, banked: [#(weak_core, 2)]), from_stack(9101, 2)),
    #(
      "the realm bank",
      Setup(..none, banked: [#(weak_core, 10)]),
      from_stack(9101, 10),
    ),
    #(
      "the satchel before the bags",
      Setup(..crafting(), bags: [#(weak_core, 1)]),
      from_satchel,
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, setup, expected) = row
    let bench = bench(setup)
    let #(_, outs) = finished(bench:, press: press(), word: passing_roll)
    let assert store.FinishCircuit(taken:, satchel:, ..) = the_ask(outs:)
      as "a circuit finish"
    assert #(taken, satchel) == expected as name
  })
}

pub fn a_roll_below_the_chance_fails_and_a_roll_at_it_passes_test() -> Nil {
  use <- owned_test.run(60_000)
  // One click on one socket: 0.15625. The word of the chance itself passes, and the one below
  // it fails.
  let press = charged([1, 0, 0, 0, 0])
  let assert Ok(shown) =
    circuit_craft.figures(
      tables: character_tables.shared(),
      output_item2_id: output_item,
      press:,
      socket_groups: air_fire,
      entitlements: dict.new(),
      values: untalented(),
    )
    as "the window shows figures"
  let boundary = float.round(shown.chance *. 4_294_967_296.0)
  assert int.absolute_value(boundary - 671_088_640) < 10_000
  let rows = [
    #("at the chance", boundary, output_item, 290, 1),
    #("below it", boundary - 1, fail_item, 274, 0),
  ]
  list.each(rows, fn(row) {
    let #(name, word, item2, experience_after, pass) = row
    let bench = bench(crafting())
    let #(asking, outs) = finished(bench:, press:, word:)
    let request = the_ask(outs:)
    let assert store.FinishCircuit(placed:, ..) = request as "a finish"
    assert request
      == store.FinishCircuit(
        account_id: bench.rules.account_id,
        character_id: bench.state.character_id,
        session_epoch: bench.state.saves.session_epoch,
        craft_id:,
        credits_held: 5000,
        credits_after: 5000 - cost,
        tradeskill_id: 1,
        experience: 270,
        experience_after:,
        taken: [],
        satchel: [
          store.MaterialChange(
            material_id: weak_core_material,
            held: 1,
            after: 0,
          ),
        ],
        placed:,
      )
      as name
    let assert [store.Placed(item2_id:, grow: [], make: [stack])] = placed
      as "one new stack"
    assert item2_id == Item2Id(item2) && stack.stack_count == 1 as name
    assert stack.words.crafted
      == case pass {
        1 ->
          Some(store.Crafted(
            core_item2_id: Item2Id(weak_core),
            property_ids: [32, 34, 0, 0, 0],
            charges: [1, 0, 0, 0, 0],
            charge_step: 32,
            split: 0,
            crafter_character_id: 0,
          ))
        _ -> None
      }
      as { name <> ": only the item carries what it was made with" }
    assert frames(outs:) == []
      && currency.credits(currencies: asking.currencies) == 5000
      as "nothing is told or changed before the store has saved"
    let #(after, told) =
      saved(
        state: asking,
        bench:,
        answer: store.CraftFinished(made: [
          item_builder.made(item_guid: 9100, item2_id:, stack:),
        ]),
      )
    assert frames(outs: told)
      == [
        Added(item2:, count: 1),
        Satchel(material: weak_core_material, count: 0),
        Skill(tradeskill: 1, experience: experience_after),
        Credits(total: 5000 - cost),
        Result(
          pass:,
          schematic: recipe,
          item2:,
          experience: experience_after - 270,
        ),
      ]
      as name
    assert after.grid_craft == grid_craft.State(current: None, finishing: None)
      && currency.credits(currencies: after.currencies) == 5000 - cost
      as name
  })
}

pub fn a_broken_circuit_cast_keeps_the_craft_the_core_and_the_credits_test() -> Nil {
  use <- owned_test.run(60_000)
  let bench = bench(crafting())
  let #(running, _) = began(state: bench.state, bench:, press: press())
  assert running.grid_craft.finishing != None as "the cast is pinned"
  let #(broken, outs) =
    step(
      state: running,
      bench:,
      message: cast_event(bench:, event: craft_spell.Broke),
    )
  assert path_unlock_support.asked(outs:) == [] && frames(outs:) == []
  assert broken.grid_craft == bench.state.grid_craft
    as "the craft stays and no cast is pinned to it"
  let #(after, outs) = landed(state: broken, bench:)
  assert path_unlock_support.asked(outs:) == [] && !list.any(outs, loot.is_draw)
    as "a broken cast that lands finishes nothing"
  assert after.materials == bench.state.materials
    && after.items == bench.state.items
    && after.currencies == bench.state.currencies
    && after.grid_craft.current == bench.state.grid_craft.current
  let #(_, outs) =
    finished(
      bench: Bench(..bench, state: after),
      press: press(),
      word: passing_roll,
    )
  let assert store.FinishCircuit(..) = the_ask(outs:)
    as "a second cast finishes the craft kept"
  Nil
}

pub fn a_circuit_lands_only_on_what_its_cast_began_with_test() -> Nil {
  use <- owned_test.run(60_000)
  let bench = bench(crafting())
  let lost = [
    #("the core sold", fn(state: State) { State(..state, materials: []) }),
    #("the credits spent", fn(state: State) {
      State(
        ..state,
        currencies: currency.with_amount(
          currencies: state.currencies,
          currency_type_id: currency.credits_type,
          total: cost - 1,
        ),
      )
    }),
  ]
  list.each(lost, fn(row) {
    let #(name, loses) = row
    let #(running, _) = began(state: bench.state, bench:, press: press())
    let before = loses(running)
    let #(after, outs) = landed(state: before, bench:)
    assert_refused(name:, told: held, before:, after:, outs:)
    assert after.grid_craft.finishing == None as name
  })
  // A finish of a craft already made.
  let #(asking, outs) = finished(bench:, press: press(), word: passing_roll)
  let assert store.FinishCircuit(placed: [placed], ..) = the_ask(outs:)
    as "a finish"
  let assert [stack] = placed.make as "one stack"
  let #(made, _) =
    saved(
      state: asking,
      bench:,
      answer: store.CraftFinished(made: [
        item_builder.made(item_guid: 9100, item2_id: placed.item2_id, stack:),
      ]),
    )
  let #(second, outs) = began(state: made, bench:, press: press())
  assert_refused(
    name: "a second finish",
    told: no_craft,
    before: made,
    after: second,
    outs:,
  )
}

pub fn each_finish_message_takes_only_its_own_kind_of_recipe_test() -> Nil {
  use <- owned_test.run(60_000)
  // The finish of a grid craft, 0x850, on a circuit craft.
  let circuit = bench(crafting())
  let #(after, outs) =
    step(
      state: circuit.state,
      bench: circuit,
      message: cast_event(
        bench: circuit,
        event: craft_spell.Began(tradeskill_schematic2_id: recipe),
      ),
    )
  assert_refused(
    name: "0x850 on a circuit craft",
    told: held,
    before: circuit.state,
    after:,
    outs:,
  )
  assert after.grid_craft.finishing == None
  // The finish of a circuit craft, 0x84f, on a grid craft of recipe 272.
  let grid_held =
    CurrentCraft(
      ..circuit_held(),
      tradeskill_schematic2_id: 272,
      socket_groups: 0,
    )
  let grid =
    bench(
      Setup(
        ..crafting(),
        tradeskills: [
          store.HeldTradeskill(tradeskill_id: 16, experience: 0, active: True),
        ],
        schematics: [272],
        craft: Some(grid_held),
      ),
    )
  let #(after, outs) =
    began(
      state: grid.state,
      bench: grid,
      press: TradeskillCircuitFinish(..press(), schematic_id: 272),
    )
  assert_refused(
    name: "0x84f on a grid craft",
    told: Current(schematic: 272, crafts: 1, elements: 0),
    before: grid.state,
    after:,
    outs:,
  )
  // An additive is bought for a grid craft alone.
  let #(after, outs) =
    step(
      state: circuit.state,
      bench: circuit,
      message: character_message.Forwarded(
        seq:,
        intent: intent_character.GridCraft(
          asked: grid_craft.Adds(TradeskillAdditiveAdd(
            station_unit_id: trainers.unit,
            additive_item2_id: 18_022,
            catalyst_item2_id: 0,
          )),
        ),
        facts: facts(bench: circuit),
      ),
    )
  assert_refused(
    name: "an additive on a circuit craft",
    told: held,
    before: circuit.state,
    after:,
    outs:,
  )
}

/// A Weaponsmith's figures for its weapon with no talent.
fn untalented() -> circuit.Values {
  circuit.values(
    tables: character_tables.shared(),
    bonuses: talent_bonus.none(),
    tradeskill_id: 1,
    output_type_id: 51,
  )
}

/// The Weaponsmith bonuses the talent tests pick, each in a tier that offers it: kinds 8 and 13
/// (359), kind 1 (303), kind 3 (309), kind 9 (306), kind 21 (308), kind 6 for the material item
/// types 521 and 540 (305), and kind 12 for Fire (310), Earth (311) and Life (312).
const field_damping = 303

const material_saving = 305

const finer_clicks = 306

const finer_split = 308

const more_charge = 309

const no_fire = 310

const no_earth = 311

const no_life = 312

const marked = 359

/// The picks of these bonuses in the tradeskill, each in a tier of its own.
fn picked(
  tradeskill tradeskill: Int,
  bonuses bonuses: List(Int),
) -> List(store.HeldTalent) {
  list.index_map(bonuses, fn(bonus_id, tier) {
    store.HeldTalent(tradeskill, tier, bonus_id)
  })
}

/// What the item of a finish with these picks and this press is made with.
fn made_with(
  picks picks: List(Int),
  press press: TradeskillCircuitFinish,
) -> store.Crafted {
  let bench =
    bench(Setup(..crafting(), picks: picked(tradeskill: 1, bonuses: picks)))
  let #(_, outs) = finished(bench:, press:, word: passing_roll)
  let assert store.FinishCircuit(placed: [placed], ..) = the_ask(outs:)
    as "the finish is asked"
  let assert [stack] = placed.make as "one new stack"
  let assert Some(made) = stack.words.crafted
    as "it keeps what it was made with"
  made
}

pub fn a_finish_is_judged_with_the_talents_held_at_the_finish_test() -> Nil {
  use <- owned_test.run(60_000)
  let five = charged([5, -5, 0, 0, 0])
  let one = charged([1, -1, 0, 0, 0])
  let second_step = TradeskillCircuitFinish(..press(), split_step: 2)
  assert made_with(picks: [more_charge], press: five).charges
    == [5, -5, 0, 0, 0]
    as "a charge of 160 passes a limit of 160"
  assert made_with(picks: [finer_clicks], press: one).charge_step == 16
    as "the finer click is stored on the item"
  assert made_with(picks: [finer_split], press: second_step).split == 255
    as "the second step of two is all to Support"
  assert made_with(picks: [], press: one).charge_step == 32 as "no talent"
  // The same presses after a reset took the talent: refused, and nothing is taken.
  list.each(
    [
      #("a charge past 128", more_charge, five),
      #("a split step of 2", finer_split, second_step),
    ],
    fn(row) {
      let #(why, bonus_id, press) = row
      let bench =
        bench(
          Setup(..crafting(), picks: picked(tradeskill: 1, bonuses: [bonus_id])),
        )
      let #(running, _) = began(state: bench.state, bench:, press:)
      let reset = State(..running, talent_picks: [])
      let #(after, outs) = landed(state: reset, bench:)
      assert path_unlock_support.asked(outs:) == []
        && !list.any(outs, loot.is_draw)
        as { why <> ": nothing is asked or drawn" }
      assert frames(outs:) == [held] as { why <> ": the craft is told again" }
      assert after.materials == bench.state.materials
        && after.grid_craft.current == bench.state.grid_craft.current
        as { why <> ": nothing is taken" }
    },
  )
}

/// The element groups a start with these picks draws over sixty words spread over all of a
/// word's values, each once.
fn elements_drawn(picks picks: List(Int)) -> List(Int) {
  let bench =
    bench(Setup(..setup(), picks: picked(tradeskill: 1, bonuses: picks)))
  let #(drawing, _) = started(bench:, schematic: recipe, count: 1)
  int.range(from: 0, to: 60, with: [], run: fn(drawn, step_number) {
    let word = step_number * 4_294_967_296 / 60
    let #(_, outs) =
      step(state: drawing, bench:, message: loot.drawn(<<word:32, word:32>>))
    let assert store.StartCraft(socket_groups:, ..) = the_ask(outs:)
      as "the start is asked"
    [socket_groups % 8, socket_groups / 8 % 8, ..drawn]
  })
  |> list.unique
  |> list.sort(int.compare)
}

pub fn a_blocked_element_is_never_drawn_test() -> Nil {
  use <- owned_test.run(60_000)
  assert elements_drawn(picks: []) == [1, 2, 3, 4, 5, 6] as "no talent"
  assert elements_drawn(picks: [no_fire]) == [1, 2, 3, 5, 6] as "no Fire"
  assert elements_drawn(picks: [no_fire, no_earth, no_life]) == [1, 2, 5]
    as "one on each of three tiers"
}

pub fn only_the_mark_talent_names_the_maker_test() -> Nil {
  use <- owned_test.run(60_000)
  let mine = store.character_id_number(bench(crafting()).state.character_id)
  let rows = [
    #("no talent", [], 0),
    #(
      "a talent with no mark",
      picked(tradeskill: 1, bonuses: [field_damping]),
      0,
    ),
    #("a mark talent", picked(tradeskill: 1, bonuses: [marked]), mine),
    #("another tradeskill's mark", picked(tradeskill: 12, bonuses: [marked]), 0),
  ]
  list.each(rows, fn(row) {
    let #(why, picks, maker) = row
    let bench = bench(Setup(..crafting(), picks:))
    let #(_, outs) = finished(bench:, press: press(), word: passing_roll)
    let assert store.FinishCircuit(placed: [placed], ..) = the_ask(outs:)
      as "the finish is asked"
    let assert [stack] = placed.make as "one new stack"
    let assert Some(made) = stack.words.crafted
      as "it keeps what it was made with"
    assert made.crafter_character_id == maker as why
  })
}

/// Recipe 2987 (tradeskill 16, tier 2) makes the satchel material 14775 (material 17, item type
/// 214) from 14782 x9 (material 12, item type 202) and 14775 x1; bonus 268 takes 4 of an item
/// type 202 for that output.
const refining = 2987

const tailored = 268

/// Cooking's recipe 32 makes a dish from 14283 x4 (item type 269) and 3908 x2 (item type 221);
/// bonuses 168 and 165 take 1 of each.
const dish = 32

/// A Technologist who knows the refining recipe, holds 5 of its metal and these talents.
fn refiner(picks picks: List(store.HeldTalent)) -> craft_bench.Bench {
  let bench =
    craft_bench.bench(
      setup: craft_bench.Setup(
        ..craft_bench.setup(),
        tradeskills: [
          store.HeldTradeskill(tradeskill_id: 16, experience: 450, active: True),
        ],
        schematics: [refining],
        satchel: [material(12, 5), material(17, 1)],
      ),
      tables: character_tables.shared(),
    )
  craft_bench.Bench(..bench, state: State(..bench.state, talent_picks: picks))
}

fn rule_step(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  character_rule.step(state:, rules:, now: world_entry_support.now(), message:)
}

/// What the refining craft of `bench` takes of the metal: the changes the store is asked for, or
/// none when the craft is refused.
fn metal_taken(
  bench bench: craft_bench.Bench,
  state state: State,
) -> List(store.MaterialChange) {
  let #(_, outs) =
    rule_step(
      state:,
      rules: bench.rules,
      message: craft_bench.craft_message(bench:, schematic: refining, count: 1),
    )
  case path_unlock_support.asked(outs:) {
    [store.Items(store.CraftItem(satchel:, ..))] ->
      list.filter(satchel, fn(change) { change.material_id == 12 })
    _ -> []
  }
}

pub fn a_material_talent_lowers_what_a_craft_takes_test() -> Nil {
  use <- owned_test.run(60_000)
  // A plain craft: 9 of the metal less 4.
  let picks = [store.HeldTalent(16, 5, tailored)]
  let plain = refiner(picks:)
  assert metal_taken(bench: plain, state: plain.state)
    == [store.MaterialChange(material_id: 12, held: 5, after: 0)]
    as "a plain craft takes 5"
  let none = refiner(picks: [])
  assert metal_taken(bench: none, state: none.state) == []
    as "and 9 with no talent, which the satchel lacks"
  // A reset during the cast: the materials are taken with the talents held when they are taken.
  let vouchers =
    State(
      ..plain.state,
      currencies: currency.with_amount(
        currencies: plain.state.currencies,
        currency_type_id: 4,
        total: 20_000,
      ),
    )
  let #(asking, _) =
    rule_step(
      state: vouchers,
      rules: plain.rules,
      message: character_message.Forwarded(
        seq: 3,
        intent: intent_character.Talent(
          asked: intent_character.TalentReset(TradeskillId(16)),
        ),
        facts: facts_support.none(),
      ),
    )
  let #(reset, _) =
    rule_step(
      state: asking,
      rules: plain.rules,
      message: character_message.Answered(
        character_ask.Answered(
          store.ForTalents(store.TalentsReset(amount: 10_000)),
        ),
      ),
    )
  assert reset.talent_picks == [] as "the reset is taken"
  assert metal_taken(bench: plain, state: reset) == []
    as "short after it, so nothing is taken"
  // A grid start: one less of each material.
  let cook =
    craft_bench.bench(
      setup: craft_bench.Setup(
        ..craft_bench.setup(),
        tradeskills: [
          store.HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
        ],
        schematics: [dish],
        bags: [#(14_283, 3), #(3908, 1)],
      ),
      tables: character_tables.shared(),
    )
  let state =
    State(
      ..cook.state,
      talent_picks: picked(tradeskill: 2, bonuses: [168, 165]),
    )
  let #(_, outs) =
    rule_step(
      state:,
      rules: cook.rules,
      message: character_message.Forwarded(
        seq: 3,
        intent: intent_character.GridCraft(
          asked: grid_craft.Starts(press: TradeskillGridCraft(
            client_cast_id: 0,
            station_unit_id: trainers.unit,
            schematic_id: dish,
            count: 1,
            catalyst_item2_id: 0,
          )),
        ),
        facts: facts_support.at(picture: cook.picture, now_ms: 1000),
      ),
    )
  let assert store.StartCraft(taken:, ..) = the_ask(outs:) as "a grid start"
  assert list.map(taken, fn(stack) { stack.sold_count }) == [3, 1]
    as "one less of each"
  // A circuit start: 2 of the second material less 1, and none when the talents take more.
  let start_takes = fn(picks) {
    let bench = bench(Setup(..setup(), picks:))
    let #(drawing, _) = started(bench:, schematic: recipe, count: 1)
    let #(_, outs) =
      step(state: drawing, bench:, message: loot.drawn(<<0:32, 0:32>>))
    let assert store.StartCraft(satchel_out:, ..) = the_ask(outs:)
      as "a circuit start"
    list.map(satchel_out, fn(change) {
      #(change.material_id, change.held - change.after)
    })
  }
  assert start_takes([]) == [#(first_material, 4), #(second_material, 2)]
    as "no talent"
  assert start_takes(picked(tradeskill: 1, bonuses: [material_saving]))
    == [#(first_material, 4), #(second_material, 1)]
    as "one talent"
  assert start_takes(picked(
      tradeskill: 1,
      bonuses: list.repeat(material_saving, 3),
    ))
    == [#(first_material, 4)]
    as "a reduction above the cost makes the material free"
}
