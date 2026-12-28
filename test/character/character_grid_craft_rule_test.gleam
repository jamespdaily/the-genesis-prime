//// The character's rule for a grid craft (`character_rule.step` on the client's 0x851, 0x84a and
//// 0x84d, on what the unit tells of the finish cast and on the store's answers), over the shared
//// fixture tables. Expected values come from these places.
//// - `opcode.0x851`, `opcode.0x84a`, `opcode.0x850`, `opcode.0x84d`, `opcode.0x854`: what each
////   message holds and that 0x854 replaces the client's whole current craft, schematic 0 for none.
//// - Text 729059: once a craft begins its materials are consumed. Text 581643: abandoning it
////   destroys them. Text 279279 and `0x14041bf80`: an additive is bought with credits as it is
////   added.
//// - `0x1405e47c0`: one craft a request here, as a player who may ask for more knows every
////   variant, which the server does not offer. `0x14059b7c0`: an additive needs a craft, its own
////   tradeskill, a tier up to the recipe's (1 for Cooking, whose flags hold bit 0), fewer
////   additives than the tradeskill's maxAdditives (3) and the credits.
//// - `0x1405a0050`: the recipe made is the first variant the player knows whose circle holds the
////   marker, an edge a hit, else the base.
//// - `0x1405e6690`: 0x853 clears the client's current craft, so a refused finish tells 0x854.
//// - The rows (the fixture), by `tools/table_rows`: TradeskillSchematic2 272 (tradeskill 16, tier
////   1, flags 0, makes 14840 x4 from 14781 x4 and 14974 x4), its variants 273 (centre (2.5,
////   -1.0), radius 1.0, makes 14841) and 274 (centre (1.0, -3.5), radius 1.0, makes 14842), 369
////   (tradeskill 17) with the variant 370 (centre (1.72, 1.0), radius 0.5, makes 15871), 32
////   (Cooking, tier 1, makes 12927 x3 from 14283 x4 and 3908 x2), 1243 (plain), 1244 (tradeskill
////   16, tier 2, grid) and 1462 (tradeskill 12, a circuit recipe). TradeskillTier of tradeskill 16:
////   craftXp 10 and requiredXp 0 at tier 1; of tradeskill 2: craftXp 0. TradeskillAdditive: Item2
////   18022 (vector (1, 0), tradeskill 16, tier 1), 18016 (tier 2), 17761 (tradeskill 17), 18669
////   (Cooking, tier 2). The price of 18022 and of 18010 is 7 credits and of 23309 is 10 (the
////   client's price code, `0x14041bf80`: GameFormula 1078's 7.5 x powerLevel^2 x quality 2 x the
////   three vendorMultiplier values 1.0, 0.05 and 0.1). The satchel's materials: Item2 14781 is
////   material 11, 14974 is 100, 14283 is 64 and 3908 is 47.

import character/character_loot_support as loot
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/character/trade/trade
import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/data/message/client_request
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/float32
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_count_changed
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/message/supply_satchel_update
import genesis_prime/data/message/trade_asked.{type TradeAsked} as asked
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/message/trade_money_set.{TradeMoneySet}
import genesis_prime/data/message/tradeskill_additive_add.{
  type TradeskillAdditiveAdd, TradeskillAdditiveAdd,
}
import genesis_prime/data/message/tradeskill_craft_result
import genesis_prime/data/message/tradeskill_current_craft
import genesis_prime/data/message/tradeskill_grid_craft.{
  type TradeskillGridCraft, TradeskillGridCraft,
}
import genesis_prime/data/message/tradeskill_update
import genesis_prime/data/table/id.{Item2Id, TradeskillSchematic2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/data/world/grid_point.{type GridPoint}
import genesis_prime/platform/store/store.{type CurrentCraft, CurrentCraft}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import map/map_support
import shared/item/item_charge_support
import support/achievement_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/fixture_tables
import support/item_builder
import support/path_unlock_support
import support/place_support
import support/planted_table.{Integer}
import support/trainer_support as trainers
import tools/owned_test

/// Creature2 21793: a station of any tradeskill.
const any_station = 21_793

/// The base recipe the most tests use, and its variants.
const base = 272

const east_variant = 273

const south_variant = 274

const metal_id = 11

const paste_id = 100

/// The client's cast id of the finish casts.
const cast_id = 9

/// The craft id the store gave the craft held.
const craft_id = 77

/// The seq the client's requests are forwarded with.
const seq = 5

/// The additive that moves the marker east by 1.0, and its price.
const east_additive = 18_022

const east_price = 7

const opcode_current_craft = 0x0854

const opcode_craft_result = 0x0853

const opcode_item_added = 0x0111

const opcode_item_count_changed = 0x017F

const opcode_satchel_update = 0x0199

const opcode_tradeskill_update = 0x0860

const opcode_currency_changed = 0x0919

/// What the client is told, in order.
type Told {
  /// 0x854: the recipe (0 for none), the counts and where the marker lies.
  Current(schematic: Int, crafts: Int, additives: Int, x: Float, y: Float)
  Satchel(material: Int, count: Int)
  Added(item2: Int, count: Int)
  /// A bag stack lowered to `count`.
  Counted(guid: Int, count: Int, reason: Int)
  Credits(total: Int)
  Skill(tradeskill: Int, experience: Int)
  Result(pass: Int, schematic: Int, item2: Int, experience: Int)
  /// 0x85f: a recipe learned, with the centre of its circle.
  Learnt(schematic: Int, x: Float, y: Float)
}

fn marker_of(bits bits: Int) -> Float {
  let assert Ok(word) = float32.bits(number: bits) as "32 bits"
  let assert Ok(value) = float32.value(bits: word) as "a finite float"
  value
}

/// Every frame the outs write, those the unit's copy carries and those that settle an intent.
fn frames(outs outs: List(Out)) -> List(Told) {
  list.append(loot.written(outs:), driver.settled_frames(outs:))
  |> list.filter_map(fn(frame) {
    case frame.message_id {
      id if id == opcode_current_craft -> {
        let assert Ok(message) = tradeskill_current_craft.decode(frame.body)
        assert message.radius_multiplier == float32.to_bits(1.0)
          && message.field_16 == float32.to_bits(1.0)
          && message.discovery_radius_multiplier == float32.to_bits(1.0)
          as "the three multipliers are 1.0"
        Ok(Current(
          schematic: message.schematic_id,
          crafts: message.craft_count,
          additives: message.additive_count,
          x: marker_of(bits: message.marker_x),
          y: marker_of(bits: message.marker_y),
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
      id if id == opcode_item_count_changed -> {
        let assert Ok(message) = item_count_changed.decode(frame.body)
        Ok(Counted(
          guid: message.item_guid,
          count: message.count,
          reason: message.reason,
        ))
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
      id if id == schematic_learned.message_id -> {
        let assert Ok(message) = schematic_learned.decode(frame.body)
        Ok(Learnt(
          schematic: message.tradeskill_schematic2_id,
          x: marker_of(bits: message.centre_x),
          y: marker_of(bits: message.centre_y),
        ))
      }
      _ -> Error(Nil)
    }
  })
}

/// The 0x854 of a player with no craft.
const no_craft = Current(schematic: 0, crafts: 0, additives: 0, x: 0.0, y: 0.0)

/// The 0x854 of a craft held.
fn current(craft craft: CurrentCraft) -> Told {
  Current(
    schematic: craft.tradeskill_schematic2_id,
    crafts: craft.craft_count,
    additives: craft.additive_count,
    x: grid_point.x(craft.marker),
    y: grid_point.y(craft.marker),
  )
}

/// What a test plants.
type Setup {
  Setup(
    gap: Float,
    tradeskills: List(store.HeldTradeskill),
    schematics: List(Int),
    satchel: List(store.HeldMaterial),
    bags: List(#(Int, Int)),
    credits: Int,
    craft: Option(CurrentCraft),
  )
}

fn skill(tradeskill_id: Int) -> store.HeldTradeskill {
  store.HeldTradeskill(tradeskill_id:, experience: 0, active: True)
}

/// A character of the three grid tradeskills who knows recipe 272 and its variants and holds the
/// materials for one craft of it, beside a station in reach.
fn setup() -> Setup {
  Setup(
    gap: 1.0,
    tradeskills: [skill(16), skill(2), skill(17)],
    schematics: [base, east_variant, south_variant],
    satchel: [
      store.HeldMaterial(material_id: metal_id, count: 4),
      store.HeldMaterial(material_id: paste_id, count: 4),
    ],
    bags: [],
    credits: 100,
    craft: None,
  )
}

/// A craft of recipe 272 held at `marker` with `additives` additives.
fn held_craft(
  marker marker: GridPoint,
  additives additives: Int,
) -> CurrentCraft {
  CurrentCraft(
    craft_id:,
    tradeskill_schematic2_id: base,
    craft_count: 1,
    additive_count: additives,
    marker:,
    socket_groups: 0,
  )
}

/// `setup` holding a craft whose marker lies at `x`, `y`, with no materials left.
fn crafting_at(x x: Float, y y: Float) -> Setup {
  Setup(
    ..setup(),
    satchel: [],
    craft: Some(held_craft(marker: grid_point.new(x:, y:), additives: 0)),
  )
}

type Bench {
  Bench(state: State, rules: Rules, picture: shown.Picture)
}

fn bench(setup setup: Setup, tables tables: table_store.Tables) -> Bench {
  let #(player, rules) = driver.a_player_in(tables:, level: 10, quests: [])
  let kept =
    list.filter(player.character.items, fn(item) { item.location != 1 })
  let planted =
    item_charge_support.bag_stacks(stacks: setup.bags, first_guid: 9001)
  Bench(
    state: State(
      ..player.character,
      items: list.append(kept, planted),
      tradeskills: setup.tradeskills,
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

fn on_the_fixture(setup setup: Setup) -> Bench {
  bench(setup:, tables: character_tables.shared())
}

fn asked(
  bench bench: Bench,
  asked asked: grid_craft.Asked,
) -> character_message.Message {
  character_message.Forwarded(
    seq:,
    intent: intent_character.GridCraft(asked:),
    facts: facts_support.at(picture: bench.picture, now_ms: 1000),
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

/// The one request of the grid craft that `outs` ask the store.
fn the_ask(outs outs: List(Out)) -> store.GridCraftRequest {
  let assert [store.GridCraft(request:)] = path_unlock_support.asked(outs:)
    as "the store is asked once"
  request
}

/// The seqs the outs settle.
fn settled(outs outs: List(Out)) -> List(Int) {
  list.map(path_unlock_support.settled(outs:), fn(entry) { entry.0 })
}

/// The press of a start of `schematic` at the station.
fn start(schematic schematic: Int) -> TradeskillGridCraft {
  TradeskillGridCraft(
    client_cast_id: 0,
    station_unit_id: trainers.unit,
    schematic_id: schematic,
    count: 1,
    catalyst_item2_id: 0,
  )
}

/// The press of an additive at the station.
fn additive(item2 item2: Int) -> TradeskillAdditiveAdd {
  TradeskillAdditiveAdd(
    station_unit_id: trainers.unit,
    additive_item2_id: item2,
    catalyst_item2_id: 0,
  )
}

/// The additive of `item2` pressed and its draw answered with words of 0, which land the marker
/// on the vector's end.
fn added(
  state state: State,
  bench bench: Bench,
  item2 item2: Int,
) -> #(State, List(Out)) {
  let #(drawing, first) =
    step(
      state:,
      bench:,
      message: asked(bench:, asked: grid_craft.Adds(additive(item2:))),
    )
  assert list.filter(first, loot.is_draw) == [character_out.Draw(count: 8)]
    as "an additive that may be added draws its landing"
  let #(asking, outs) =
    step(state: drawing, bench:, message: loot.drawn(<<0:64>>))
  #(asking, list.append(first, outs))
}

fn cast_event(
  bench bench: Bench,
  event event: craft_spell.FinishEvent,
) -> character_message.Message {
  character_message.GridFinish(
    from: bench.state.unit,
    cast: craft_spell.FinishCast(client_cast_id: cast_id, event:),
    facts: facts_support.at(picture: bench.picture, now_ms: 2000),
  )
}

/// The finish cast of the craft held begins.
fn began(state state: State, bench bench: Bench) -> #(State, List(Out)) {
  let assert Some(craft) = state.grid_craft.current as "a craft is held"
  step(
    state:,
    bench:,
    message: cast_event(
      bench:,
      event: craft_spell.Began(
        tradeskill_schematic2_id: craft.tradeskill_schematic2_id,
      ),
    ),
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

/// The finish cast of the craft held runs to its end.
fn finished(state state: State, bench bench: Bench) -> #(State, List(Out)) {
  let #(running, _) = began(state:, bench:)
  landed(state: running, bench:)
}

/// The item2 a finish ask makes, and how many of it.
fn made_of(request request: store.GridCraftRequest) -> #(Int, Int) {
  let assert store.FinishCraft(placed: [placed], ..) = request
    as "the ask is a finish of one item"
  let assert [stack] = placed.make as "of one new stack"
  let Item2Id(item2) = placed.item2_id
  #(item2, stack.stack_count)
}

pub fn a_grid_craft_start_takes_the_materials_and_tells_the_craft_at_the_origin_test() -> Nil {
  use <- owned_test.run(60_000)
  let bench = on_the_fixture(setup())
  let #(asking, outs) =
    step(
      state: bench.state,
      bench:,
      message: asked(bench:, asked: grid_craft.Starts(start(schematic: base))),
    )
  let request = the_ask(outs:)
  let assert store.StartCraft(satchel_out:, ..) = request as "a start"
  assert request
    == store.StartCraft(
      account_id: bench.rules.account_id,
      character_id: bench.state.character_id,
      session_epoch: bench.state.saves.session_epoch,
      tradeskill_id: 16,
      experience: 0,
      tradeskill_schematic2_id: base,
      craft_count: 1,
      socket_groups: 0,
      taken: [],
      satchel_out:,
    )
    as "the ask names the account, the epoch, the tradeskill and the recipe"
  assert list.sort(satchel_out, fn(a, b) {
      int.compare(a.material_id, b.material_id)
    })
    == [
      store.MaterialChange(material_id: metal_id, held: 4, after: 0),
      store.MaterialChange(material_id: paste_id, held: 4, after: 0),
    ]
    as "the materials leave at the start (text 729059)"
  assert settled(outs:) == [] && frames(outs:) == []
    as "nothing is told before the store has saved"
  assert asking.materials == bench.state.materials
    && asking.grid_craft.current == None
    as "nothing is held differently before the store has saved"
  let #(after, told) =
    saved(state: asking, bench:, answer: store.CraftStarted(craft_id:))
  assert frames(outs: told)
    == [
      Satchel(material: metal_id, count: 0),
      Satchel(material: paste_id, count: 0),
      Current(schematic: base, crafts: 1, additives: 0, x: 0.0, y: 0.0),
    ]
    as "the satchel and then the craft, its marker in the middle (opcode.0x854)"
  assert settled(outs: told) == [seq] as "the client's 0x851 is settled"
  assert after.grid_craft.current
    == Some(held_craft(marker: grid_point.origin, additives: 0))
    as "the character holds the craft the store made"
  assert after.materials
    == [
      store.HeldMaterial(material_id: metal_id, count: 0),
      store.HeldMaterial(material_id: paste_id, count: 0),
    ]
    as "and holds none of the materials"
  // The satchel holds all the metal and one of the four paste, and a bag stack of five the
  // rest of it (guid 9001).
  let bench =
    on_the_fixture(
      Setup(
        ..setup(),
        satchel: [
          store.HeldMaterial(material_id: metal_id, count: 4),
          store.HeldMaterial(material_id: paste_id, count: 1),
        ],
        bags: [#(14_974, 5)],
      ),
    )
  let #(asking, outs) =
    step(
      state: bench.state,
      bench:,
      message: asked(bench:, asked: grid_craft.Starts(start(schematic: base))),
    )
  let assert store.StartCraft(taken:, satchel_out:, ..) = the_ask(outs:)
    as "a start"
  assert taken
    == [
      store.SoldStack(
        item_guid: 9001,
        location: 1,
        held_count: 5,
        sold_count: 3,
      ),
    ]
    as "the bag gives the three the satchel is short of"
  assert list.sort(satchel_out, fn(a, b) {
      int.compare(a.material_id, b.material_id)
    })
    == [
      store.MaterialChange(material_id: metal_id, held: 4, after: 0),
      store.MaterialChange(material_id: paste_id, held: 1, after: 0),
    ]
    as "and the satchel all it holds"
  let #(after, told) =
    saved(state: asking, bench:, answer: store.CraftStarted(craft_id:))
  assert frames(outs: told)
    == [
      Counted(guid: 9001, count: 2, reason: item_frame.crafting),
      Satchel(material: metal_id, count: 0),
      Satchel(material: paste_id, count: 0),
      Current(schematic: base, crafts: 1, additives: 0, x: 0.0, y: 0.0),
    ]
    as "the bag stack, the satchel and then the craft"
  let assert [stack] =
    list.filter(after.items, fn(item) { item.item_guid == 9001 })
    as "the bag stack stays"
  assert stack.stack_count == 2 as "and holds what was not taken"
}

/// The commands the outs give the trades service.
fn traded(outs outs: List(Out)) -> List(trades_rule.Command) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Traded(effect: trade.TellTrades(message:, ..)) ->
        Ok(message.command)
      _ -> Error(Nil)
    }
  })
}

/// The bench's character in an open trade with a player beside it, in which it has offered as
/// `asked` says, and the trade.
fn offering(
  bench bench: Bench,
  asked asked: TradeAsked,
) -> #(State, trades_rule.InviteRef) {
  let facts = facts_support.at(picture: bench.picture, now_ms: 500)
  let partner =
    unit_facts.AnotherPlayer(
      address: Some(map_support.address(number: 2)),
      place: Some(facts.place),
      hit_radius: place_support.player_hit_radius,
      faction_id: bench.state.loaded.faction_id,
    )
  let sends = fn(asked) {
    character_message.Forwarded(
      seq: 1,
      intent: intent_character.AfterUnit(client_request.Trade(asked)),
      facts: unit_facts.Facts(
        ..facts,
        units: dict.insert(facts.units, 102, partner),
      ),
    )
  }
  let #(state, outs) =
    step(
      state: bench.state,
      bench:,
      message: sends(asked.TradeInvite(TradeInvite(102))),
    )
  let assert [trades_rule.Inviting(invite:)] = traded(outs:)
    as "the service is told of the invite"
  let #(state, _) =
    driver.steps(state:, rules: bench.rules, messages: [
      character_message.TradeDelivered(trades_rule.Registered(invite:)),
      character_message.TradeDelivered(trades_rule.Resulted(
        invite,
        trades_rule.PlayerAcceptedInvite,
      )),
    ])
  let #(state, outs) = step(state:, bench:, message: sends(asked))
  let assert [_] = traded(outs:) as "the offer is told"
  #(state, invite)
}

/// The trades service takes back both commits at a stack taken back or credits offered anew
/// (`trade_offer_test`), so the command is what the partner's safety hangs on.
pub fn a_grid_craft_start_that_takes_an_offered_stack_takes_it_back_from_the_trade_test() -> Nil {
  use <- owned_test.run(60_000)
  let bench =
    on_the_fixture(
      Setup(
        ..setup(),
        satchel: [store.HeldMaterial(material_id: metal_id, count: 4)],
        bags: [#(14_974, 4), #(14_974, 5)],
      ),
    )
  // The start takes the four of the first stack (guid 9001) and none of the second.
  list.each([#(9001, True), #(9002, False)], fn(row) {
    let #(item_guid, taken_back) = row
    let #(state, invite) =
      offering(bench:, asked: asked.TradeItemAdd(TradeItemAdd(item_guid:)))
    let #(asking, outs) =
      step(
        state:,
        bench:,
        message: asked(bench:, asked: grid_craft.Starts(start(schematic: base))),
      )
    let assert store.StartCraft(taken: [stack], ..) = the_ask(outs:)
      as "a start that takes one stack"
    assert stack.item_guid == 9001 as "the first in the bag"
    assert traded(outs:) == [] as "the offer stands while nothing is saved"
    let #(after, told) =
      saved(state: asking, bench:, answer: store.CraftStarted(craft_id:))
    assert after.grid_craft.current != None as "the craft is held"
    assert traded(outs: told)
      == case taken_back {
        True -> [trades_rule.WithdrawItem(invite:, item_guid:)]
        False -> []
      }
      as "only a stack the start took is taken back"
  })
}

pub fn a_grid_craft_additive_that_takes_offered_credits_takes_them_back_from_the_trade_test() -> Nil {
  use <- owned_test.run(60_000)
  // The purse holds 100 and the additive costs 7, so it leaves 93.
  let bench = on_the_fixture(crafting_at(x: 0.0, y: 0.0))
  list.each([#(94, True), #(93, False)], fn(row) {
    let #(amount, taken_back) = row
    let #(state, invite) =
      offering(bench:, asked: asked.TradeMoneySet(TradeMoneySet(amount:)))
    let #(asking, outs) = added(state:, bench:, item2: east_additive)
    assert traded(outs:) == [] as "the offer stands while nothing is saved"
    let #(_, told) = saved(state: asking, bench:, answer: store.AdditiveAdded)
    assert traded(outs: told)
      == case taken_back {
        True -> [trades_rule.OfferCredits(invite:, amount: 0)]
        False -> []
      }
      as "credits the purse no longer holds are offered as none"
  })
}

/// A stack keeps its own soulbound bit and does not join one without it, so a player can hold
/// one material in both. The client counts a material by its Item2 and its place and reads no
/// flag (`0x1403ac840`), so a start counts both; it takes the lower place first.
pub fn a_grid_craft_start_takes_bound_and_unbound_stacks_of_one_material_test() -> Nil {
  use <- owned_test.run(60_000)
  let bench =
    on_the_fixture(
      Setup(
        ..setup(),
        satchel: [store.HeldMaterial(material_id: metal_id, count: 4)],
        bags: [#(14_974, 2), #(14_974, 3)],
      ),
    )
  list.each([9001, 9002], fn(bound) {
    let items =
      list.map(bench.state.items, fn(item) {
        case item.item_guid == bound {
          True ->
            store.HeldItem(
              ..item,
              words: store.ItemWords(
                ..item.words,
                item_flags: item_property.soulbound_bit,
              ),
            )
          False -> item
        }
      })
    let #(asking, outs) =
      step(
        state: State(..bench.state, items:),
        bench:,
        message: asked(bench:, asked: grid_craft.Starts(start(schematic: base))),
      )
    let assert store.StartCraft(taken:, ..) = the_ask(outs:) as "a start"
    assert list.map(taken, fn(stack) { #(stack.item_guid, stack.sold_count) })
      == [#(9001, 2), #(9002, 2)]
      as "four of the five held, from both stacks"
    let #(after, _) =
      saved(state: asking, bench:, answer: store.CraftStarted(craft_id:))
    assert list.filter_map(after.items, fn(item) {
        case item.item2_id == Item2Id(14_974) {
          True -> Ok(#(item.item_guid, item.stack_count, item.words.item_flags))
          False -> Error(Nil)
        }
      })
      == [
        #(9002, 1, case bound {
          9002 -> item_property.soulbound_bit
          _ -> 0
        }),
      ]
      as "one is left, as bound as it was"
  })
}

/// Asserts a request the server refuses: nothing asked, nothing drawn, the client told the craft
/// it holds, the intent settled and nothing held changed.
fn assert_refused(
  name name: String,
  before before: State,
  after after: State,
  outs outs: List(Out),
) -> Nil {
  assert path_unlock_support.asked(outs:) == []
    as { name <> ": the store is not asked" }
  assert !list.any(outs, loot.is_draw) as { name <> ": nothing is drawn" }
  let told = case before.grid_craft.current {
    Some(craft) -> current(craft:)
    None -> no_craft
  }
  assert frames(outs:) == [told]
    as { name <> ": the client is told the craft it holds and nothing else" }
  assert settled(outs:) == [seq] as { name <> ": the intent is settled" }
  assert after.materials == before.materials
    && after.items == before.items
    && after.currencies == before.currencies
    && after.tradeskills == before.tradeskills
    && after.grid_craft.current == before.grid_craft.current
    as { name <> ": nothing held changes" }
}

pub fn a_refused_grid_craft_start_takes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let known = [base, east_variant, south_variant, 1243, 1244, 1462]
  let held = held_craft(marker: grid_point.new(x: 1.0, y: -2.0), additives: 2)
  let rows = [
    #("no recipe row", setup(), start(schematic: 30_000)),
    #("a variant", setup(), start(schematic: east_variant)),
    #(
      "a plain recipe",
      Setup(..setup(), schematics: known),
      start(schematic: 1243),
    ),
    #(
      "a circuit recipe",
      Setup(..setup(), schematics: known, tradeskills: [skill(16), skill(12)]),
      start(schematic: 1462),
    ),
    #(
      "a recipe not known",
      Setup(..setup(), schematics: []),
      start(schematic: base),
    ),
    #(
      "a tier above the one measured",
      Setup(..setup(), schematics: known),
      start(schematic: 1244),
    ),
    #("the station gone", Setup(..setup(), gap: 40.0), start(schematic: base)),
    #(
      "a material short",
      Setup(..setup(), satchel: [
        store.HeldMaterial(material_id: metal_id, count: 4),
        store.HeldMaterial(material_id: paste_id, count: 3),
      ]),
      start(schematic: base),
    ),
    #(
      "a catalyst",
      setup(),
      TradeskillGridCraft(..start(schematic: base), catalyst_item2_id: 18_022),
    ),
    #(
      "a count above 1",
      setup(),
      TradeskillGridCraft(..start(schematic: base), count: 2),
    ),
    #(
      "a craft held",
      Setup(..setup(), craft: Some(held)),
      start(schematic: base),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, setup, press) = row
    let bench = on_the_fixture(setup)
    let #(after, outs) =
      step(
        state: bench.state,
        bench:,
        message: asked(bench:, asked: grid_craft.Starts(press)),
      )
    assert_refused(name:, before: bench.state, after:, outs:)
  })
  // An output with no row in the client's tables, and 81404, whose ItemStat has crafting
  // sockets, as the outputs of 45 Technologist recipes do.
  use #(name, output) <- list.each([
    #("an output with no Item2 row", 999_999_999),
    #("an output with a crafting socket", 81_404),
  ])
  use tables <- fixture_tables.changed(
    table: "TradeskillSchematic2",
    id: base,
    with: [#("item2IdOutput", Integer(output))],
  )
  let bench = bench(setup: setup(), tables:)
  let #(after, outs) =
    step(
      state: bench.state,
      bench:,
      message: asked(bench:, asked: grid_craft.Starts(start(schematic: base))),
    )
  assert_refused(name:, before: bench.state, after:, outs:)
}

pub fn an_additive_costs_its_price_when_it_is_added_test() -> Nil {
  use <- owned_test.run(60_000)
  let bench = on_the_fixture(crafting_at(x: 0.0, y: 0.0))
  let #(asking, outs) = added(state: bench.state, bench:, item2: east_additive)
  assert the_ask(outs:)
    == store.AddAdditive(
      account_id: bench.rules.account_id,
      character_id: bench.state.character_id,
      session_epoch: bench.state.saves.session_epoch,
      craft_id:,
      additive_count: 0,
      credits_held: 100,
      credits_after: 100 - east_price,
      marker: grid_point.new(x: 1.0, y: 0.0),
    )
    as "the price leaves and the marker moves together (text 279279)"
  assert currency.credits(currencies: asking.currencies) == 100
    && settled(outs:) == []
    as "nothing changes before the store has saved"
  let #(after, told) = saved(state: asking, bench:, answer: store.AdditiveAdded)
  let moved = held_craft(marker: grid_point.new(x: 1.0, y: 0.0), additives: 1)
  assert frames(outs: told)
    == [Credits(total: 100 - east_price), current(craft: moved)]
    as "the credits and then the craft"
  assert settled(outs: told) == [seq] as "the 0x84a is settled"
  assert after.grid_craft.current == Some(moved)
  assert currency.credits(currencies: after.currencies) == 100 - east_price
  // A second one, of 23309 whose price is 10, from where the first left the marker.
  let #(again, more) = added(state: after, bench:, item2: 23_309)
  let assert store.AddAdditive(
    additive_count: 1,
    credits_held:,
    credits_after:,
    marker:,
    ..,
  ) = the_ask(outs: more)
    as "the second additive is asked"
  assert credits_held == 93 && credits_after == 83
  assert marker == grid_point.new(x: 3.5, y: -1.0)
    as "1.0 and 2.5 along X, -1.0 along Y"
  assert again.grid_craft.current == Some(moved)
}

pub fn a_refused_additive_costs_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let crafting = crafting_at(x: 0.0, y: 0.0)
  let full =
    Setup(
      ..crafting,
      craft: Some(held_craft(marker: grid_point.origin, additives: 3)),
    )
  let cooking =
    Setup(
      ..crafting,
      craft: Some(
        CurrentCraft(
          ..held_craft(marker: grid_point.origin, additives: 0),
          tradeskill_schematic2_id: 32,
        ),
      ),
    )
  let rows = [
    #("no craft held", Setup(..setup(), satchel: []), additive(east_additive)),
    #("an item that is no additive", crafting, additive(14_781)),
    #("an additive of another tradeskill", crafting, additive(17_761)),
    #("a tier above the recipe's", crafting, additive(18_016)),
    #("a fourth additive", full, additive(east_additive)),
    #("credits short", Setup(..crafting, credits: 6), additive(east_additive)),
    #("the station gone", Setup(..crafting, gap: 40.0), additive(east_additive)),
    #(
      "a catalyst",
      crafting,
      TradeskillAdditiveAdd(
        ..additive(east_additive),
        catalyst_item2_id: 14_781,
      ),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, setup, press) = row
    let bench = on_the_fixture(setup)
    let #(after, outs) =
      step(
        state: bench.state,
        bench:,
        message: asked(bench:, asked: grid_craft.Adds(press)),
      )
    assert_refused(name:, before: bench.state, after:, outs:)
  })
  // The finish cast of the craft runs: the marker is the one the client finished.
  let casting = on_the_fixture(crafting)
  let #(running, _) = began(state: casting.state, bench: casting)
  let #(after, outs) =
    step(
      state: running,
      bench: casting,
      message: asked(
        bench: casting,
        asked: grid_craft.Adds(additive(east_additive)),
      ),
    )
  assert_refused(name: "during the finish cast", before: running, after:, outs:)
  // Cooking takes additives of tier 1 alone, whatever the recipe's tier (flags bit 0).
  use tables <- fixture_tables.changed(
    table: "TradeskillSchematic2",
    id: 32,
    with: [#("tier", Integer(2))],
  )
  let bench = bench(setup: cooking, tables:)
  let #(after, outs) =
    step(
      state: bench.state,
      bench:,
      message: asked(bench:, asked: grid_craft.Adds(additive(18_669))),
    )
  assert_refused(
    name: "a Cooking additive above tier 1",
    before: bench.state,
    after:,
    outs:,
  )
}

pub fn a_finish_makes_the_first_known_variant_that_holds_the_marker_else_the_base_test() -> Nil {
  use <- owned_test.run(60_000)
  let known = fn(setup: Setup, schematics: List(Int)) {
    Setup(..setup, schematics:)
  }
  let all = [base, east_variant, south_variant]
  let rows = [
    #("the centre of the east variant", 2.5, -1.0, all, 14_841),
    #("its edge, the radius away", 3.5, -1.0, all, 14_841),
    #("just outside it", 3.6, -1.0, all, 14_840),
    #("the centre of a variant not known", 2.5, -1.0, [base], 14_840),
    #("another variant known", 2.5, -1.0, [base, south_variant], 14_840),
    #("the centre of the south variant", 1.0, -3.5, all, 14_842),
    #("the middle of the grid", 0.0, 0.0, all, 14_840),
  ]
  list.each(rows, fn(row) {
    let #(name, x, y, schematics, item2) = row
    let bench = on_the_fixture(known(crafting_at(x:, y:), schematics))
    let #(_, outs) = finished(state: bench.state, bench:)
    assert made_of(request: the_ask(outs:)) == #(item2, 4) as name
  })
}

pub fn a_grid_finish_takes_no_materials_and_gives_the_tiers_experience_test() -> Nil {
  use <- owned_test.run(60_000)
  let bench =
    on_the_fixture(
      Setup(
        ..crafting_at(x: 2.5, y: -1.0),
        craft: Some(held_craft(
          marker: grid_point.new(x: 2.5, y: -1.0),
          additives: 2,
        )),
      ),
    )
  let #(asking, outs) = finished(state: bench.state, bench:)
  let request = the_ask(outs:)
  let assert store.FinishCraft(placed:, ..) = request as "a finish"
  assert request
    == store.FinishCraft(
      account_id: bench.rules.account_id,
      character_id: bench.state.character_id,
      session_epoch: bench.state.saves.session_epoch,
      craft_id:,
      additive_count: 2,
      tradeskill_id: 16,
      experience: 0,
      experience_after: 10,
      satchel_in: [],
      placed:,
      centres: [],
      found: None,
    )
    as "the materials left at the start; the craft of tier 1 gives craftXp 10"
  assert made_of(request:) == #(14_841, 4)
  let assert [store.Placed(item2_id:, make: [stack], ..)] = placed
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
      Added(item2: 14_841, count: 4),
      Skill(tradeskill: 16, experience: 10),
      Result(pass: 1, schematic: east_variant, item2: 14_841, experience: 10),
    ]
    as "the item, the experience and then 0x853, which clears the client's craft"
  assert after.grid_craft == grid_craft.State(current: None, finishing: None)
  assert after.tradeskills
    == [
      skill(2),
      store.HeldTradeskill(tradeskill_id: 16, experience: 10, active: True),
      skill(17),
    ]
  // Cooking's tier 1 gives no experience (craftXp 0), so no 0x860.
  let cooked =
    on_the_fixture(
      Setup(
        ..setup(),
        satchel: [],
        schematics: [32],
        craft: Some(
          CurrentCraft(
            ..held_craft(marker: grid_point.origin, additives: 0),
            tradeskill_schematic2_id: 32,
          ),
        ),
      ),
    )
  let #(_, cooked_outs) = finished(state: cooked.state, bench: cooked)
  let assert store.FinishCraft(experience: 0, experience_after: 0, ..) =
    the_ask(outs: cooked_outs)
    as "Cooking gives no experience at tier 1"
  assert made_of(request: the_ask(outs: cooked_outs)) == #(12_927, 3)
}

/// Asserts a finish that made nothing: the craft stays, the client is told it and never 0x853,
/// and the pin is gone.
fn assert_kept(
  name name: String,
  before before: State,
  after after: State,
  outs outs: List(Out),
) -> Nil {
  let assert Some(craft) = before.grid_craft.current as "a craft was held"
  assert frames(outs:) == [current(craft:)]
    as { name <> ": the client is told the craft it holds, and no 0x853" }
  assert after.grid_craft
    == grid_craft.State(current: Some(craft), finishing: None)
    as { name <> ": the craft stays and no cast is pinned to it" }
  assert after.items == before.items && after.tradeskills == before.tradeskills
    as { name <> ": nothing held changes" }
}

pub fn a_refused_grid_finish_keeps_the_craft_and_tells_0x854_test() -> Nil {
  use <- owned_test.run(60_000)
  let crafting = crafting_at(x: 2.5, y: -1.0)
  let refused_at_the_landing = fn(
    name: String,
    setup: Setup,
    spoilt: fn(Bench) -> Bench,
  ) {
    let bench = on_the_fixture(setup)
    let #(running, _) = began(state: bench.state, bench:)
    let #(after, outs) = landed(state: running, bench: spoilt(bench))
    assert path_unlock_support.asked(outs:) == []
      as { name <> ": the store is not asked" }
    assert_kept(name:, before: running, after:, outs:)
  }
  let untouched = fn(bench: Bench) { bench }
  refused_at_the_landing(
    "the bags full",
    Setup(..crafting, bags: list.repeat(#(179, 1), 16)),
    untouched,
  )
  refused_at_the_landing("the station gone", crafting, fn(bench) {
    Bench(
      ..bench,
      picture: trainers.picture_with_the_vendor(
        creature_id: any_station,
        gap: 40.0,
      ),
    )
  })
  refused_at_the_landing(
    "the tradeskill dropped",
    Setup(..crafting, tradeskills: [skill(2), skill(17)]),
    untouched,
  )
  refused_at_the_landing(
    "a stored craft of a recipe with no row",
    Setup(
      ..crafting,
      craft: Some(
        CurrentCraft(
          ..held_craft(marker: grid_point.origin, additives: 0),
          tradeskill_schematic2_id: 30_000,
        ),
      ),
    ),
    untouched,
  )
  list.each(
    [
      #("the save not made", store.CraftNotSaved),
      #(
        "the save refused",
        store.CraftRefused(constraint: "character_item_pkey"),
      ),
    ],
    fn(row) {
      let bench = on_the_fixture(crafting)
      let #(asking, _) = finished(state: bench.state, bench:)
      let #(after, outs) = saved(state: asking, bench:, answer: row.1)
      assert_kept(name: row.0, before: asking, after:, outs:)
    },
  )
}

pub fn an_abandon_clears_the_craft_and_answers_0x854_with_0_test() -> Nil {
  use <- owned_test.run(60_000)
  let abandoned = fn(name: String, setup: Setup) {
    let bench = on_the_fixture(setup)
    let #(asking, outs) =
      step(
        state: bench.state,
        bench:,
        message: asked(bench:, asked: grid_craft.Abandons),
      )
    let assert Some(craft) = bench.state.grid_craft.current as "a craft is held"
    assert the_ask(outs:)
      == store.AbandonCraft(
        account_id: bench.rules.account_id,
        character_id: bench.state.character_id,
        session_epoch: bench.state.saves.session_epoch,
        craft_id:,
        additive_count: craft.additive_count,
      )
      as { name <> ": the craft goes" }
    let #(after, told) =
      saved(state: asking, bench:, answer: store.CraftAbandoned)
    assert frames(outs: told) == [no_craft]
      as { name <> ": 0x854 with schematic 0 clears the client's" }
    assert settled(outs: told) == [seq] as { name <> ": the 0x84d is settled" }
    assert after.grid_craft == grid_craft.State(current: None, finishing: None)
      as { name <> ": no craft is held" }
    assert after.materials == bench.state.materials
      && after.items == bench.state.items
      as { name <> ": nothing comes back (text 581643)" }
  }
  abandoned("a craft", crafting_at(x: 1.0, y: 1.0))
  abandoned(
    "a craft of a recipe with no row",
    Setup(
      ..setup(),
      craft: Some(
        CurrentCraft(
          ..held_craft(marker: grid_point.origin, additives: 0),
          tradeskill_schematic2_id: 30_000,
        ),
      ),
    ),
  )
  // With no craft held the client is told there is none at once.
  let bench = on_the_fixture(setup())
  let #(_, outs) =
    step(
      state: bench.state,
      bench:,
      message: asked(bench:, asked: grid_craft.Abandons),
    )
  assert path_unlock_support.asked(outs:) == []
  assert frames(outs:) == [no_craft]
  assert settled(outs:) == [seq]
}

pub fn a_finish_cast_of_an_abandoned_craft_makes_nothing_of_the_new_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let bench = on_the_fixture(crafting_at(x: 2.5, y: -1.0))
  let #(running, _) = began(state: bench.state, bench:)
  let #(asking, _) =
    step(
      state: running,
      bench:,
      message: asked(bench:, asked: grid_craft.Abandons),
    )
  let #(cleared, _) = saved(state: asking, bench:, answer: store.CraftAbandoned)
  // A new craft of the same recipe, as a start saves it.
  let restarted =
    State(
      ..cleared,
      materials: setup().satchel,
      window: Some(interaction.Station(unit_id: trainers.unit)),
    )
  let #(starting, _) =
    step(
      state: restarted,
      bench:,
      message: asked(bench:, asked: grid_craft.Starts(start(schematic: base))),
    )
  let #(new, _) =
    saved(state: starting, bench:, answer: store.CraftStarted(craft_id: 78))
  let assert Some(CurrentCraft(craft_id: 78, ..)) = new.grid_craft.current
    as "the new craft is held"
  let #(after, outs) = landed(state: new, bench:)
  assert path_unlock_support.asked(outs:) == []
    as "the old cast finishes nothing"
  assert after.grid_craft.current == new.grid_craft.current
    as "the new craft stays"
}

pub fn a_marker_on_a_circles_edge_makes_the_same_recipe_at_once_and_after_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  // Variant 370's circle is (1.72, 1.0) with radius 0.5. From (2.22, 1.0) the distance is 0.5 in
  // 32-bit floats, a hit, and 0.5000000000000002 in 64-bit ones.
  let setup =
    Setup(
      ..crafting_at(x: 2.22, y: 1.0),
      schematics: [369, 370, 371],
      craft: Some(
        CurrentCraft(
          ..held_craft(marker: grid_point.new(x: 2.22, y: 1.0), additives: 1),
          tradeskill_schematic2_id: 369,
        ),
      ),
    )
  let bench = on_the_fixture(setup)
  let #(_, at_once) = finished(state: bench.state, bench:)
  assert made_of(request: the_ask(outs: at_once)) == #(15_871, 1)
    as "the edge is a hit at once"
  // The store keeps the marker as two 32-bit floats; a login builds the point from them.
  let assert Some(craft) = bench.state.grid_craft.current as "a craft"
  let read = fn(value: Float) { marker_of(bits: float32.to_bits(value)) }
  let relogged =
    grid_point.new(
      x: read(grid_point.x(craft.marker)),
      y: read(grid_point.y(craft.marker)),
    )
  assert relogged == craft.marker as "the point is the same one after a login"
  let again =
    on_the_fixture(
      Setup(..setup, craft: Some(CurrentCraft(..craft, marker: relogged))),
    )
  let #(_, later) = finished(state: again.state, bench: again)
  assert made_of(request: the_ask(outs: later)) == #(15_871, 1)
    as "and the same recipe after it"
}

pub fn a_lost_grid_craft_save_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let start_bench = on_the_fixture(setup())
  let #(starting, _) =
    step(
      state: start_bench.state,
      bench: start_bench,
      message: asked(
        bench: start_bench,
        asked: grid_craft.Starts(start(schematic: base)),
      ),
    )
  let bench = on_the_fixture(crafting_at(x: 0.0, y: 0.0))
  let #(adding, _) = added(state: bench.state, bench:, item2: east_additive)
  let #(finishing, _) = finished(state: bench.state, bench:)
  let #(abandoning, _) =
    step(
      state: bench.state,
      bench:,
      message: asked(bench:, asked: grid_craft.Abandons),
    )
  list.each(
    [
      #("a start", start_bench, starting),
      #("an additive", bench, adding),
      #("a finish", bench, finishing),
      #("an abandon", bench, abandoning),
    ],
    fn(row) {
      let #(name, bench, state) = row
      let #(_, outs) =
        step(
          state:,
          bench:,
          message: character_message.Answered(
            outcome: character_ask.NoAnswerInTime,
          ),
        )
      assert driver.ends(outs:)
        as { name <> ": it is not known whether the store saved" }
    },
  )
}

/// The store's answer to a finish that saved, each new stack with a guid from 9100 up.
fn made_answer(
  request request: store.GridCraftRequest,
) -> store.GridCraftAnswer {
  let assert store.FinishCraft(placed: [placed], ..) = request
    as "the ask is a finish of one item"
  store.CraftFinished(
    made: list.index_map(placed.make, fn(stack, index) {
      item_builder.made(
        item_guid: 9100 + index,
        item2_id: placed.item2_id,
        stack:,
      )
    }),
  )
}

pub fn landing_in_a_hidden_variant_makes_it_and_saves_it_once_test() -> Nil {
  use <- owned_test.run(60_000)
  // Text 563850: landing in a hidden circle makes that recipe and teaches it. 201 and 204 are
  // the fixture's hidden variants of the Cooking recipe 32; 201 makes 14618 x3, 32's tier gives
  // no experience. The 0x853 clears the client's craft, so the 0x85f goes before it.
  let tables = character_tables.shared()
  let cooking = Setup(..setup(), schematics: [32], satchel: [])
  let character_id =
    store.character_id_number(on_the_fixture(cooking).state.character_id)
  let centre_of = fn(id) {
    let assert Ok(variant) =
      tradeskill_schematic2.get(tables:, id: TradeskillSchematic2Id(id))
    discovery.centre(
      places: discovery.Places(character_id:, stored: dict.new()),
      variant:,
    )
  }
  let marker = centre_of(201)
  let held =
    CurrentCraft(
      craft_id:,
      tradeskill_schematic2_id: 32,
      craft_count: 1,
      additive_count: 0,
      marker:,
      socket_groups: 0,
    )
  let bench = on_the_fixture(Setup(..cooking, craft: Some(held)))
  let #(asking, outs) = finished(state: bench.state, bench:)
  let request = the_ask(outs:)
  let assert store.FinishCraft(found:, centres:, ..) = request as "a finish"
  assert found == Some(201) as "the finish learns the recipe it found"
  assert centres
    == [
      store.HiddenCentre(tradeskill_schematic2_id: 201, centre: centre_of(201)),
      store.HiddenCentre(tradeskill_schematic2_id: 204, centre: centre_of(204)),
    ]
    as "the first finish of a base stores each hidden circle of it"
  assert made_of(request:) == #(14_618, 3)
  assert asking.schematics == bench.state.schematics
    && asking.hidden_centres == dict.new()
    as "nothing is held differently before the store has saved"
  let #(after, told) =
    saved(state: asking, bench:, answer: made_answer(request:))
  assert frames(outs: told)
    == [
      Added(item2: 14_618, count: 3),
      Learnt(201, grid_point.x(marker), grid_point.y(marker)),
      Result(pass: 1, schematic: 201, item2: 14_618, experience: 0),
    ]
    as "the recipe is told with its centre before the result"
  assert set.contains(after.schematics, 201)
  assert after.hidden_centres
    == dict.from_list([#(201, centre_of(201)), #(204, centre_of(204))])
  // The same landing again makes the known recipe, and nothing more is saved or told.
  let again =
    State(
      ..after,
      grid_craft: grid_craft.State(current: Some(held), finishing: None),
    )
  let #(asking, outs) = finished(state: again, bench:)
  let request = the_ask(outs:)
  let assert store.FinishCraft(found:, centres:, placed: [placed], ..) = request
    as "a finish"
  assert found == None && centres == [] as "found once and stored once"
  // The second output joins the stack of the first.
  assert placed.item2_id == Item2Id(14_618)
  let #(_, told) = saved(state: asking, bench:, answer: made_answer(request:))
  assert list.filter(frames(outs: told), fn(frame) {
      case frame {
        Learnt(..) -> True
        _ -> False
      }
    })
    == []
}

/// The press of a plain craft of `schematic` at the station.
fn plain(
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
      facts: facts_support.at(picture: bench.picture, now_ms: 1000),
    ),
  )
}

pub fn materials_output_and_experience_follow_the_count_test() -> Nil {
  use <- owned_test.run(60_000)
  // `0x1405e47c0`: up to 10 at once when every variant is known. 1277 (tradeskill 16, tier 3,
  // makes one 14935, which does not stack, from 14992 x3) has the variants 1278 and 1280; 1243
  // is a plain recipe of 14781 x10 and 14982 x4 that makes 14892 x5. That the experience follows
  // the count is a marked guess. TradeskillTier of tradeskill 16: craftXp 160 at tier 3.
  let tier_three = [
    store.HeldTradeskill(tradeskill_id: 16, experience: 2160, active: True),
  ]
  let grid =
    Setup(
      ..setup(),
      tradeskills: tier_three,
      schematics: [1277, 1278, 1280],
      satchel: [],
      bags: [#(14_992, 30)],
    )
  let bench = on_the_fixture(grid)
  let starts = fn(count) {
    step(
      state: bench.state,
      bench:,
      message: asked(
        bench:,
        asked: grid_craft.Starts(
          TradeskillGridCraft(..start(schematic: 1277), count:),
        ),
      ),
    )
  }
  list.each([0, 11], fn(count) {
    let #(_, outs) = starts(count)
    assert path_unlock_support.asked(outs:) == []
      as "a count the client cannot ask for takes nothing"
  })
  let #(_, outs) = starts(10)
  let assert store.StartCraft(craft_count:, taken:, ..) = the_ask(outs:)
    as "a start"
  assert craft_count == 10
  assert list.map(taken, fn(stack) { stack.sold_count }) == [30]
    as "ten times the materials"
  let held =
    CurrentCraft(
      craft_id:,
      tradeskill_schematic2_id: 1277,
      craft_count: 10,
      additive_count: 0,
      marker: grid_point.origin,
      socket_groups: 0,
    )
  let finishing = fn(filled) {
    let bench =
      on_the_fixture(
        Setup(..grid, bags: list.repeat(#(179, 1), filled), craft: Some(held)),
      )
    finished(state: bench.state, bench:)
  }
  let #(_, outs) = finishing(6)
  let assert store.FinishCraft(placed: [placed], experience_after:, ..) =
    the_ask(outs:)
    as "a finish with ten places free"
  assert placed.item2_id == Item2Id(14_935)
    && list.map(placed.make, fn(stack) { stack.stack_count })
    == list.repeat(1, 10)
    as "ten items, each in its own stack"
  assert experience_after == 2160 + 1600 as "ten times the craft's experience"
  let #(after, outs) = finishing(7)
  assert path_unlock_support.asked(outs:) == []
    && after.grid_craft.current == Some(held)
    as "nine places are too few, so the craft stays"
  // A plain craft follows the count the same way.
  let bench =
    on_the_fixture(
      Setup(..setup(), schematics: [1243], satchel: [
        store.HeldMaterial(material_id: metal_id, count: 30),
        store.HeldMaterial(material_id: 107, count: 12),
      ]),
    )
  let #(_, outs) = plain(bench:, schematic: 1243, count: 3)
  let assert [store.Items(request:)] = path_unlock_support.asked(outs:)
    as "the store is asked once"
  let assert store.CraftItem(satchel:, placed: [placed], experience_after:, ..) =
    request
    as "a craft"
  assert list.map(satchel, fn(change) { change.after }) == [0, 0]
  assert list.map(placed.make, fn(stack) { stack.stack_count }) == [15]
  assert experience_after == 30
  let #(_, outs) = plain(bench:, schematic: 1243, count: 11)
  assert path_unlock_support.asked(outs:) == [] as "eleven is refused"
}

/// A finish of a held craft of three: recipe 272's east variant makes Item2 14841.
pub fn a_grid_finish_counts_its_crafts_once_and_a_refused_one_none_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- achievement_support.with_listed(listed: [
    achievement_support.object_listing(
      id: 20_001,
      type_id: 35,
      object: 14_841,
      value: 10,
    ),
  ])
  let bench =
    bench(
      setup: Setup(
        ..crafting_at(x: 2.5, y: -1.0),
        craft: Some(
          CurrentCraft(
            ..held_craft(marker: grid_point.new(x: 2.5, y: -1.0), additives: 0),
            craft_count: 3,
          ),
        ),
      ),
      tables:,
    )
  let #(asking, outs) = finished(state: bench.state, bench:)
  let assert store.FinishCraft(placed: [store.Placed(item2_id:, make:, ..)], ..) =
    the_ask(outs:)
    as "a finish of one item"
  let counted = fn(state) {
    let #(_, outs) = step(state:, bench:, message: loot.end_of_input())
    driver.achievement_changes(outs:)
    |> list.flatten
    |> list.filter(fn(change) { change.achievement_id == 20_001 })
  }
  let #(made, _) =
    saved(
      state: asking,
      bench:,
      answer: store.CraftFinished(
        made: list.map(make, fn(stack) {
          item_builder.made(item_guid: 9100, item2_id:, stack:)
        }),
      ),
    )
  assert counted(made) == [achievement_support.ticked(id: 20_001, word_a: 3)]
    as "three crafts count three, once"
  let #(refused, _) = saved(state: asking, bench:, answer: store.CraftNotSaved)
  assert counted(refused) == [] as "a finish the store did not save counts none"
}
