//// A grid craft at a station: a recipe of a tradeskill whose finish depends on where a marker
//// lies on a grid. A pure decision; the character rule asks the store for each change as one
//// transaction and tells the client when it is saved. The craft held, its pin, its frame and its
//// abandon are a circuit craft's too (`circuit_craft`): a craft with `socket_groups` is one.
////
//// ```
//// 0x851 start ────▶ materials out, craft in ───────────────▶ 0x854 (marker at 0, 0)
//// 0x84a additive ─▶ (the host draws) credits out, marker moved ─▶ 0x854
//// 0x850 finish ───▶ unit: the craft spell's cast
////                     Began  ─▶ the craft and its additive count are pinned
////                     Broke  ─▶ the pin goes, the craft stays, nothing is told
////                     Landed ─▶ craft out, item and experience in ─▶ items, 0x860, 0x853
//// 0x84d abandon ──▶ craft out ────────────────────────────▶ 0x854 (schematic 0)
//// ```
////
//// - **The finish is of the craft its cast began on.** The unit sends the client's messages and
////   the cast's events in one order, so the pin made at `Began` names the craft the client
////   finished. A cast that lands on another craft, or on another additive count, makes nothing.
//// - **An additive during the finish cast is refused**, as it would move the marker of a finish
////   the client has asked for already.
//// - **A refusal tells 0x854 with what the character holds**, and never 0x853, which clears the
////   client's craft (`0x1405e6690`).
//// - **A finish makes** the first variant the character knows whose circle holds the marker,
////   else the hidden variant it lands in, which the finish learns (`made`), else the base. A
////   finish that finds none tells which way the nearest unknown hidden circle lies and how near
////   (`discovery.hint`).

import genesis_prime/character/interaction
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/tradeskill/craft
import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/item_price
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/tradeskill_additive_add.{
  type TradeskillAdditiveAdd,
}
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish,
}
import genesis_prime/data/message/tradeskill_current_craft.{
  TradeskillCurrentCraft,
}
import genesis_prime/data/message/tradeskill_grid_craft.{
  type TradeskillGridCraft,
}
import genesis_prime/data/table/id.{Item2Id, TradeskillAdditiveId, TradeskillId}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill
import genesis_prime/data/table/tradeskill_additive.{type TradeskillAdditive}
import genesis_prime/data/table/tradeskill_schematic2.{type TradeskillSchematic2}
import genesis_prime/data/world/grid_point.{type GridPoint}
import genesis_prime/platform/random
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  type CurrentCraft, type HeldItem, type HeldMaterial, type HeldTradeskill,
  CurrentCraft,
}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/tradeskill/circuit
import genesis_prime/shared/tradeskill/talent_bonus
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/unit_facts.{type Facts}
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}
import gleam_community/maths

/// What the character holds of its grid craft: the craft as the store holds it, and the finish
/// cast that runs on it.
pub type State {
  State(current: Option(CurrentCraft), finishing: Option(Finishing))
}

/// The craft a finish cast began on, and the finish of a circuit craft as the client sent it.
/// A new unit's character holds none: the cast went with the unit it ran in, and the craft stays.
pub type Finishing {
  Finishing(
    client_cast_id: Int,
    craft_id: Int,
    additive_count: Int,
    circuit: Option(TradeskillCircuitFinish),
  )
}

/// What the client asked of its grid craft.
pub type Asked {
  /// 0x851, the start of a craft of a recipe that uses the grid.
  Starts(press: TradeskillGridCraft)
  /// 0x84a, one additive added to the craft held.
  Adds(press: TradeskillAdditiveAdd)
  /// 0x84d, the craft held is given up.
  Abandons
}

/// Who stands at which station, as every check of a grid craft reads it.
pub type At {
  At(
    window: Option(interaction.OpenWindow),
    station: Int,
    player: interaction_player.Player,
    facts: Facts,
    tables: table_store.Tables,
  )
}

/// A start the rule accepts, as the store is asked for it.
pub type Start {
  Start(
    schematic_id: Int,
    tradeskill_id: Int,
    experience: Int,
    count: Int,
    taken: List(store.SoldStack),
    satchel: List(store.MaterialChange),
    /// The element groups of a circuit craft's sockets, 0 for a grid craft.
    socket_groups: Int,
  )
}

/// An additive the rule accepts, before its landing is drawn.
pub type Addition {
  Addition(craft: CurrentCraft, additive: TradeskillAdditive, price: Int)
}

/// One of the saves, with what its answer needs.
pub type Save {
  /// The start of a grid craft, which settles the client's 0x851, or of a circuit craft, which
  /// the cast raised and settles nothing.
  SavingStart(start: Start, facts: Facts, seq: Option(Int))
  /// `craft` as the store holds it once the additive is saved.
  SavingAdditive(craft: CurrentCraft, credits_after: Int, seq: Int)
  SavingFinish(finished: Finished, craft: CurrentCraft, facts: Facts)
  SavingAbandon(craft: CurrentCraft, seq: Int)
  /// The finish of the circuit craft `craft`, whether it passed or not.
  SavingCircuit(
    crafted: craft.Crafted,
    outcome: craft_spell.Outcome,
    credits_after: Int,
    craft: CurrentCraft,
    facts: Facts,
  )
}

/// The words for a save.
pub fn save_text(save: Save) -> String {
  case save {
    SavingStart(start:, ..) ->
      "the start of a craft of " <> craft.named(start.schematic_id)
    SavingAdditive(craft: held, ..) ->
      "the additive to the grid craft of "
      <> craft.named(held.tradeskill_schematic2_id)
    SavingFinish(craft: held, ..) ->
      "the finish of the grid craft of "
      <> craft.named(held.tradeskill_schematic2_id)
    SavingAbandon(craft: held, ..) ->
      "the abandon of the craft of "
      <> craft.named(held.tradeskill_schematic2_id)
    SavingCircuit(craft: held, ..) ->
      "the finish of the circuit craft of "
      <> craft.named(held.tradeskill_schematic2_id)
  }
}

/// Why a grid craft's start, additive or finish changes nothing.
pub type Refusal {
  /// A check the plain craft makes too.
  Shared(why: craft.Refusal)
  Catalyst
  CraftHeld
  IsVariant(schematic_id: Int)
  IsPlain(schematic_id: Int)
  NotGrid(schematic_id: Int)
  Socketed(schematic_id: Int)
  Output(why: item_property.ItemPropertyError)
  NoCraft
  FinishRunning
  NotAnAdditive(item2_id: Int)
  OtherTradeskill(item2_id: Int, tradeskill_id: Int)
  AboveAdditiveTier(item2_id: Int, tier: Int, highest: Int)
  TooManyAdditives(count: Int)
  NoPrice(why: item_price.PriceError)
  CreditsShort(price: Int, held: Int)
}

/// The log's words for a refusal.
pub fn refusal_text(refusal: Refusal) -> String {
  case refusal {
    Shared(why:) -> craft.refusal_text(why)
    Catalyst -> "a catalyst is named, and no catalyst is built"
    CraftHeld -> "the character holds a craft already"
    IsVariant(schematic_id:) ->
      craft.named(schematic_id) <> " is a variant, which a finish makes"
    IsPlain(schematic_id:) -> craft.named(schematic_id) <> " is a plain recipe"
    NotGrid(schematic_id:) ->
      craft.named(schematic_id)
      <> " is of a tradeskill with no grid, a circuit craft"
    Socketed(schematic_id:) ->
      craft.named(schematic_id)
      <> "'s output has a crafting socket, and no such grid craft is built"
    Output(why:) -> item_property.describe(error: why)
    NoCraft -> "the character holds no grid craft"
    FinishRunning -> "the craft's finish cast runs"
    NotAnAdditive(item2_id:) -> item(item2_id) <> " is no additive"
    OtherTradeskill(item2_id:, tradeskill_id:) ->
      item(item2_id)
      <> " is an additive of the tradeskill "
      <> int.to_string(tradeskill_id)
    AboveAdditiveTier(item2_id:, tier:, highest:) ->
      item(item2_id)
      <> " is an additive of tier "
      <> int.to_string(tier)
      <> ", above the highest the craft takes, "
      <> int.to_string(highest)
    TooManyAdditives(count:) ->
      "the craft holds " <> int.to_string(count) <> " additives already"
    NoPrice(why:) -> item_price.describe(error: why)
    CreditsShort(price:, held:) ->
      "the additive costs "
      <> int.to_string(price)
      <> " credits and the character holds "
      <> int.to_string(held)
  }
}

/// The words that name an item in the log of a grid or a circuit craft.
pub fn item(item2_id: Int) -> String {
  "the item " <> int.to_string(item2_id)
}

/// `craft.station_held` of the station a craft's request names, for the grid and the circuit
/// craft.
pub fn station_held(at at: At) -> Result(Nil, craft.Refusal) {
  craft.station_held(
    window: at.window,
    station: at.station,
    of: interaction.Station,
    player: at.player,
    facts: at.facts,
    tables: at.tables,
  )
}

fn schematic_row(
  tables tables: table_store.Tables,
  schematic_id schematic_id: Int,
) -> Result(TradeskillSchematic2, Refusal) {
  craft.schematic_row(tables:, schematic_id:) |> result.map_error(Shared)
}

/// The craft that the press starts: its materials, or why nothing is taken.
pub fn start(
  at at: At,
  current current: Option(CurrentCraft),
  press press: TradeskillGridCraft,
  book book: List(HeldTradeskill),
  known known: Set(Int),
  materials materials: List(HeldMaterial),
  items items: List(HeldItem),
  bonuses bonuses: talent_bonus.Bonuses,
) -> Result(Start, Refusal) {
  let tables = at.tables
  let schematic_id = press.schematic_id
  use <- craft.require(press.catalyst_item2_id == 0, Catalyst)
  use <- craft.require(option.is_none(current), CraftHeld)
  use _ <- result.try(station_held(at:) |> result.map_error(Shared))
  use schematic <- result.try(schematic_row(tables:, schematic_id:))
  use <- craft.require(
    schematic.tradeskill_schematic2_id_parent == 0,
    IsVariant(schematic_id:),
  )
  use <- craft.require(
    !craft_spell.is_plain(schematic:),
    IsPlain(schematic_id:),
  )
  use <- craft.require(
    craft_spell.is_grid(tables:, schematic:),
    NotGrid(schematic_id:),
  )
  use <- craft.require(
    craft.knows(known:, book:, tables:, schematic_id:),
    Shared(craft.NotKnown(schematic_id:)),
  )
  use _ <- result.try(
    craft.count_allowed(tables:, schematic:, known:, book:, count: press.count)
    |> result.map_error(Shared),
  )
  use entry <- result.try(
    craft.usable_entry(book:, tables:, schematic:) |> result.map_error(Shared),
  )
  use paid <- result.try(
    craft.paid(
      tables:,
      schematic:,
      materials:,
      items:,
      count: press.count,
      bonuses:,
    )
    |> result.map_error(Shared),
  )
  // The finish gives the item, so a recipe that could give none takes nothing now.
  use <- craft.require(
    schematic.output_count > 0,
    Shared(craft.MakesNothing(schematic_id:)),
  )
  use _ <- result.try(
    item2.get(tables:, id: Item2Id(schematic.item2_id_output))
    |> result.replace_error(
      Shared(craft.OutputHasNoRow(
        schematic_id:,
        item2_id: schematic.item2_id_output,
      )),
    ),
  )
  use sockets <- result.try(
    item_property.crafting_sockets_of(
      tables:,
      item2_id: schematic.item2_id_output,
    )
    |> result.map_error(Output),
  )
  use <- craft.require(!list.contains(sockets, True), Socketed(schematic_id:))
  Ok(Start(
    schematic_id:,
    tradeskill_id: schematic.trade_skill_id,
    experience: entry.experience,
    count: press.count,
    taken: paid.taken,
    satchel: paid.satchel,
    socket_groups: 0,
  ))
}

/// The additive the press adds to the craft held, with its price, or why it costs nothing.
pub fn addition(
  at at: At,
  state state: State,
  press press: TradeskillAdditiveAdd,
  currencies currencies: Currencies,
) -> Result(Addition, Refusal) {
  let tables = at.tables
  let item2_id = press.additive_item2_id
  use <- craft.require(press.catalyst_item2_id == 0, Catalyst)
  use <- craft.require(option.is_none(state.finishing), FinishRunning)
  use held <- result.try(option.to_result(state.current, NoCraft))
  use <- craft.require(
    held.socket_groups == 0,
    NotGrid(held.tradeskill_schematic2_id),
  )
  use _ <- result.try(station_held(at:) |> result.map_error(Shared))
  use schematic <- result.try(schematic_row(
    tables:,
    schematic_id: held.tradeskill_schematic2_id,
  ))
  use row <- result.try(
    item2.get(tables:, id: Item2Id(item2_id))
    |> result.replace_error(NotAnAdditive(item2_id:)),
  )
  use additive <- result.try(
    tradeskill_additive.get(
      tables:,
      id: TradeskillAdditiveId(row.tradeskill_additive_id),
    )
    |> result.replace_error(NotAnAdditive(item2_id:)),
  )
  use <- craft.require(
    additive.trade_skill_id == schematic.trade_skill_id,
    OtherTradeskill(item2_id:, tradeskill_id: additive.trade_skill_id),
  )
  use skill <- result.try(
    tradeskill.get(tables:, id: TradeskillId(schematic.trade_skill_id))
    |> result.replace_error(NotGrid(schematic.id)),
  )
  // A hobby's additives are of tier 1 only (bIsHobby).
  let highest = case tradeskill_book.hobby(row: skill) {
    True -> 1
    False -> craft.tier_of(schematic:)
  }
  use <- craft.require(
    additive.tier <= highest,
    AboveAdditiveTier(item2_id:, tier: additive.tier, highest:),
  )
  use <- craft.require(
    held.additive_count < skill.max_additives,
    TooManyAdditives(count: held.additive_count),
  )
  use price <- result.try(
    item_price.additive(tables:, item: row) |> result.map_error(NoPrice),
  )
  let credits = currency.credits(currencies:)
  use <- craft.require(price <= credits, CreditsShort(price:, held: credits))
  Ok(Addition(craft: held, additive:, price:))
}

/// The bytes of entropy that one additive's landing takes: a word for how far from the end of
/// its vector and a word for the angle.
pub const landing_bytes = 8

/// Where the marker lies after `additive` is added to a craft whose marker lies at `marker`: the
/// marker plus the additive's vector plus a point inside the additive's radius, every part of
/// that circle as likely as any other of its size. No client code draws the point, so how it is
/// spread is a marked guess, the same as bezgelor's (`crafting/grid.ex`, `apply_additive`).
pub fn landed(
  marker marker: GridPoint,
  additive additive: TradeskillAdditive,
  entropy entropy: BitArray,
) -> GridPoint {
  let #(far, turn) = random.fraction_pair(bytes: entropy)
  // A fraction is never negative, so the root has no error case.
  let distance = additive.radius *. result.unwrap(float.square_root(far), 0.0)
  let angle = turn *. 2.0 *. maths.pi()
  grid_point.new(
    x: grid_point.x(marker) +. additive.vector_x +. distance *. maths.cos(angle),
    y: grid_point.y(marker) +. additive.vector_y +. distance *. maths.sin(angle),
  )
}

/// What a finish makes: the recipe, and whether the finish discovers it.
pub type Made {
  Made(schematic: TradeskillSchematic2, found: Bool)
}

/// What a finish the rule accepts gives: the craft as the store is asked for it, what the result
/// tells of the hidden circles, the variant it discovers and the centres to store.
pub type Finished {
  Finished(
    crafted: craft.Crafted,
    hint: craft_spell.Hint,
    found: Option(Int),
    centres: List(store.HiddenCentre),
  )
}

/// What a finish with its marker at `marker` makes of the recipe `base` (`0x1405a0050`): the
/// first variant the character knows whose circle holds the marker, an edge a hit, in the order
/// the client's list has them; else a hidden variant it does not know, which it then finds; else
/// the base.
pub fn made(
  tables tables: table_store.Tables,
  base base: TradeskillSchematic2,
  marker marker: GridPoint,
  known known: Set(Int),
  places places: discovery.Places,
) -> Made {
  let holding =
    craft.variants(tables:, base:)
    |> list.filter(fn(variant) {
      let #(x, y) = discovery.floats(places:, schematic: variant)
      grid_point.distance(from: marker, to: grid_point.new(x:, y:))
      <=. float32.rounded(value: variant.radius)
    })
  let #(held, unknown) =
    list.partition(holding, fn(variant) { set.contains(known, variant.id) })
  let first_known =
    held
    // The client's list is of the file's records, so it is read by each one's place there.
    |> list.filter_map(fn(variant) {
      table_store.place(
        entry: tradeskill_schematic2.entry(),
        tables:,
        id: variant.id,
      )
      |> result.map(fn(place) { #(place, variant) })
    })
    |> list.sort(fn(a, b) { int.compare(a.0, b.0) })
    |> list.first
    |> result.map(fn(first) { Made(schematic: first.1, found: False) })
  use <- result.lazy_unwrap(first_known)
  unknown
  |> list.find(fn(variant) { discovery.is_hidden(variant:) })
  |> result.map(fn(variant) { Made(schematic: variant, found: True) })
  |> result.unwrap(Made(schematic: base, found: False))
}

/// What the finish of the craft gives at the station its cast began at, or why the craft stays.
/// It takes nothing: the materials left at the start.
pub fn finish(
  at at: At,
  craft held: CurrentCraft,
  book book: List(HeldTradeskill),
  known known: Set(Int),
  materials materials: List(HeldMaterial),
  items items: List(HeldItem),
  currencies currencies: Currencies,
  logged logged: Set(String),
  now_unix_ms now_unix_ms: Int,
  places places: discovery.Places,
  distances distances: discovery.HintDistances,
) -> Result(Finished, Refusal) {
  let tables = at.tables
  use _ <- result.try(station_held(at:) |> result.map_error(Shared))
  use base <- result.try(schematic_row(
    tables:,
    schematic_id: held.tradeskill_schematic2_id,
  ))
  use entry <- result.try(
    craft.usable_entry(book:, tables:, schematic: base)
    |> result.map_error(Shared),
  )
  let Made(schematic: variant, found:) =
    made(tables:, base:, marker: held.marker, known:, places:)
  let hidden =
    craft.variants(tables:, base:)
    |> list.filter(fn(row) { discovery.is_hidden(variant: row) })
  use award <- result.try(
    craft.award_of(tables:, schematic: base) |> result.map_error(Shared),
  )
  use #(placed, satchel, logged) <- result.try(
    craft.placed(
      tables:,
      schematic: variant,
      paid: craft.Paid(taken: [], satchel: []),
      materials:,
      items:,
      currencies:,
      logged:,
      now_unix_ms:,
      count: held.craft_count,
    )
    |> result.map_error(Shared),
  )
  let crafted =
    craft.Crafted(
      schematic_id: variant.id,
      tradeskill_id: base.trade_skill_id,
      entry:,
      experience_after: craft.experience_after(
        tables:,
        tradeskill_id: base.trade_skill_id,
        held: entry.experience,
        gained: award * held.craft_count,
      ),
      taken: [],
      satchel:,
      placed:,
      crafts: held.craft_count,
      logged:,
    )
  let #(found, hint) = case found {
    True -> #(Some(variant.id), craft_spell.NoHint)
    False -> #(
      None,
      discovery.hint(
        marker: held.marker,
        circles: hidden
          |> list.filter(fn(row) { !set.contains(known, row.id) })
          |> list.map(fn(row) {
            #(
              discovery.centre(places:, variant: row),
              float32.rounded(value: row.radius),
            )
          }),
        distances:,
      ),
    )
  }
  Ok(Finished(
    crafted:,
    hint:,
    found:,
    centres: hidden
      |> list.filter(fn(row) { !dict.has_key(places.stored, row.id) })
      |> list.map(fn(row) {
        store.HiddenCentre(
          tradeskill_schematic2_id: row.id,
          centre: discovery.centre(places:, variant: row),
        )
      }),
  ))
}

/// The finish cast `client_cast_id` of the recipe `schematic_id` began, `circuit` the finish of
/// a circuit craft: the craft held is pinned to it, `Error(Nil)` when the character holds no
/// craft of that recipe and of that kind.
pub fn began(
  state state: State,
  client_cast_id client_cast_id: Int,
  schematic_id schematic_id: Int,
  circuit circuit: Option(TradeskillCircuitFinish),
) -> Result(State, Nil) {
  let is_circuit = option.is_some(circuit)
  case state.current {
    Some(held)
      if held.tradeskill_schematic2_id == schematic_id
      && { held.socket_groups != 0 } == is_circuit
    ->
      Ok(
        State(
          ..state,
          finishing: Some(Finishing(
            client_cast_id:,
            craft_id: held.craft_id,
            additive_count: held.additive_count,
            circuit:,
          )),
        ),
      )
    Some(_) | None -> Error(Nil)
  }
}

/// The craft that the finish cast `client_cast_id` is pinned to, while the character still holds
/// it with the additives it held when the cast began.
pub fn pinned(
  state state: State,
  client_cast_id client_cast_id: Int,
) -> Result(CurrentCraft, Nil) {
  case state.current, state.finishing {
    Some(held), Some(pin)
      if pin.client_cast_id == client_cast_id
      && pin.craft_id == held.craft_id
      && pin.additive_count == held.additive_count
    -> Ok(held)
    _, _ -> Error(Nil)
  }
}

/// The finish cast `client_cast_id` ended: its pin goes, and another cast's stays.
pub fn unpinned(
  state state: State,
  client_cast_id client_cast_id: Int,
) -> State {
  case state.finishing {
    Some(pin) if pin.client_cast_id == client_cast_id ->
      State(..state, finishing: None)
    Some(_) | None -> state
  }
}

/// The 0x854 of a circuit craft held, sent again for the craft window to redraw its limits,
/// none for a grid craft or no craft.
pub fn redrawn(current current: Option(CurrentCraft)) -> List(Frame) {
  case current {
    Some(held) if held.socket_groups != 0 -> [frame(current:)]
    Some(_) | None -> []
  }
}

/// The 0x854 that tells the client the craft it holds, schematic 0 for none: it rebuilds the
/// window (`opcode.0x854`). The rune word holds a circuit craft's elements; the first circuit
/// word pins no property, the catalysts are 0, as none is built, and the three multipliers 1.0,
/// as no bonus that changes one is applied.
pub fn frame(current current: Option(CurrentCraft)) -> Frame {
  let #(schematic_id, craft_count, additive_count, marker, socket_groups) = case
    current
  {
    Some(CurrentCraft(
      tradeskill_schematic2_id:,
      craft_count:,
      additive_count:,
      marker:,
      socket_groups:,
      ..,
    )) -> #(
      tradeskill_schematic2_id,
      craft_count,
      additive_count,
      marker,
      socket_groups,
    )
    None -> #(0, 0, 0, grid_point.origin, 0)
  }
  let one = float32.to_bits(value: 1.0)
  Frame(
    message_id: tradeskill_current_craft.message_id,
    body: bit_stream.must(
      TradeskillCurrentCraft(
        schematic_id:,
        circuit_stat_word: 0,
        circuit_rune_word: circuit.rune_word(socket_groups:),
        craft_count:,
        additive_count:,
        catalyst_count: 0,
        catalyst_item2_id_1: 0,
        catalyst_item2_id_2: 0,
        catalyst_item2_id_3: 0,
        catalyst_item2_id_4: 0,
        catalyst_item2_id_5: 0,
        global_catalyst_item2_id: 0,
        marker_x: float32.to_bits(value: grid_point.x(marker)),
        marker_y: float32.to_bits(value: grid_point.y(marker)),
        radius_multiplier: one,
        field_16: one,
        discovery_radius_multiplier: one,
      ),
      tradeskill_current_craft.encode,
    ),
  )
}

/// What a grid craft does not do, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Crafting",
      missing: "where a hidden circle lies inside the zone the client draws for it, how near is hot and how near warm: the server's choices, marked, as the client names none; which way its arrow points has not been seen in play",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "a catalyst in a grid craft: a start or an additive that names one is refused",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "the bonuses of premium and loyalty on a grid craft, and of its talents all but the material cost: 0x854 sends each multiplier as 1.0, an additive's price and radius take none, and the highest additive tier is not raised",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "how an additive's landing spreads inside its radius: an even spread over the circle's area is a marked guess, the same as bezgelor's (crafting/grid.ex)",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "the 0x854 of a held craft at a zone change that keeps the client's play: it is sent at a play, and what the client keeps over a zone change is unread",
    ),
  ]
}
