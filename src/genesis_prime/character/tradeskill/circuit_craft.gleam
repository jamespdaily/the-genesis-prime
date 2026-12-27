//// A circuit craft at a station: a recipe of a tradeskill whose items are built round a power
//// core, with a property and a charge chosen for each crafting socket. A pure decision; the
//// character rule asks the store for each change as one transaction and tells the client when it
//// is saved. It shares the held craft, its pin and its 0x854 with the grid craft
//// (`grid_craft`).
////
//// ```
//// 0x852 cast 0 ─▶ start: (the host draws an element per socket) materials out, craft in ─▶ 0x854
//// 0x84f finish ─▶ unit: the craft spell's cast
////                   BeganCircuit ─▶ `judge` everything; the craft and the press are pinned
////                   Broke        ─▶ the pin goes, the craft stays
////                   Landed       ─▶ `judge` again; (the host draws the roll) core, credits and
////                                   craft out, item or scrap and experience in
////                                   ─▶ items, 0x860, 0x919, 0x853
//// 0x84d ──────────▶ the grid craft's abandon: the craft goes, the core was never taken
//// ```
////
//// - **The finish names only the core's item** (`opcode.0x84f`). The server takes it from the
////   satchel first, then the bags, the bank and the realm's shared bank, the lowest bag index
////   first: a guess, as no client rule says which.
//// - **The client's window makes every check first**, so a finish the server refuses is a stale
////   or changed client: nothing is drawn or taken, and 0x854 tells the craft again.
//// - **The roll** is drawn last, after every refusal and with room found for both the item and
////   the fail item, and fails below the chance the window shows.
//// - **A failed craft** takes the core and the credits as a passed one does, gives the recipe's
////   fail item and the tier's failXp, and its 0x853 names that item: marked guesses, as the
////   client's Lua shows no summary for a result with no item (`CraftingSummaryScreen.lua:139`).

import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/inventory
import genesis_prime/character/item/supply_satchel
import genesis_prime/character/tradeskill/craft
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/vendor/item_price
import genesis_prime/data/gap
import genesis_prime/data/message/float32
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish,
}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2.{type Item2}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/random
import genesis_prime/platform/store/store.{
  type CurrentCraft, type HeldItem, type HeldMaterial, type HeldTradeskill,
}
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/random_stat_word
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/tradeskill/circuit
import genesis_prime/shared/tradeskill/talent_bonus
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, Some}
import gleam/result
import gleam/set.{type Set}

/// The Item2Category of a power core (`0x14059c630`).
pub const core_category = 143

/// The places besides the satchel the window offers a core from, in the order they give one:
/// the bags, the bank and the realm's shared bank (`0x14059c630`).
const core_places = [
  bank_place.inventory_location,
  bank_place.bank_location,
  bank_place.realm_bank_location,
]

/// Entitlement 39, a count of 1 percent of risk reduction each, and 22, which gives more
/// (`0x1405e6480`).
const overcharge_entitlement = 39

const risk_entitlement = 22

/// The elements a socket is drawn among: Air, Water, Earth, Fire, Logic and Life. Fusion, the
/// seventh group, is not drawn: a guess, as is that each of the six, or of those a talent leaves,
/// is as likely as another.
const all_elements = [1, 2, 3, 4, 5, 6]

/// Why a circuit craft's start or finish changes nothing.
pub type Refusal {
  /// A check the plain craft makes too.
  Shared(why: craft.Refusal)
  CraftHeld
  NotCircuit(schematic_id: Int)
  NoSocket(schematic_id: Int)
  PropertyWord(word: Int)
  ChargeCount(count: Int)
  Charge(charge: Int)
  Split(step: Int)
  NotACore(item2_id: Int)
  CoreTooHigh(item2_id: Int, level: Int, highest: Int)
  CoreOffTheSlot(item2_id: Int)
  CoreNotHeld(item2_id: Int)
  Build(why: item_property.ItemPropertyError)
  NoPrice(why: item_price.PriceError)
  AboveHighestChance(chance: Float, highest: Float)
  CreditsShort(cost: Int, held: Int)
}

/// The log's words for a refusal.
pub fn refusal_text(refusal: Refusal) -> String {
  case refusal {
    Shared(why:) -> craft.refusal_text(why)
    CraftHeld -> "the character holds a craft already"
    NotCircuit(schematic_id:) ->
      craft.named(schematic_id) <> " is no circuit recipe the server makes"
    NoSocket(schematic_id:) ->
      craft.named(schematic_id) <> "'s output has no crafting socket"
    PropertyWord(word:) ->
      "the property word "
      <> int.to_base16(word)
      <> " is none the window sends for the item's sockets"
    ChargeCount(count:) ->
      "the finish holds " <> int.to_string(count) <> " charges, not 5"
    Charge(charge:) ->
      "a charge of " <> int.to_string(charge) <> " is past what its entry takes"
    Split(step:) -> "a split step of " <> int.to_string(step) <> " is past 1"
    NotACore(item2_id:) -> grid_craft.item(item2_id) <> " is no power core"
    CoreTooHigh(item2_id:, level:, highest:) ->
      grid_craft.item(item2_id)
      <> " is a core of level "
      <> int.to_string(level)
      <> ", above the highest the item takes, "
      <> int.to_string(highest)
    CoreOffTheSlot(item2_id:) ->
      grid_craft.item(item2_id) <> " is a core of another equipped slot"
    CoreNotHeld(item2_id:) -> grid_craft.item(item2_id) <> " is not held"
    Build(why:) -> item_property.describe(error: why)
    NoPrice(why:) -> item_price.describe(error: why)
    AboveHighestChance(chance:, highest:) ->
      "a failure chance of "
      <> float.to_string(chance)
      <> " is above the highest allowed, "
      <> float.to_string(highest)
    CreditsShort(cost:, held:) ->
      "the craft costs "
      <> int.to_string(cost)
      <> " credits and the character holds "
      <> int.to_string(held)
  }
}

/// What the finish window shows of a craft: the failure chance, the highest it may be made at
/// and the credits it costs.
pub type Figures {
  Figures(chance: Float, highest: Float, cost: Int)
}

/// A start the rule accepts, before the elements of its sockets are drawn, `blocked` those the
/// talents keep from being drawn.
pub type Starting {
  Starting(start: grid_craft.Start, sockets: List(Bool), blocked: List(Int))
}

/// A finish the rule accepts, before its roll: what a passed craft gives and what a failed one
/// does, each with the core it takes.
pub type Judged {
  Judged(figures: Figures, success: craft.Crafted, failure: craft.Crafted)
}

/// A charge of the client's 0x84f, which holds it in 32 bits, signed.
pub fn signed(word word: Int) -> Int {
  use <- bool.guard(when: word < 0x8000_0000, return: word)
  word - 0x1_0000_0000
}

/// The bytes of entropy the elements of `sockets` take: a word for each socket.
pub fn draw_bytes(sockets sockets: List(Bool)) -> Int {
  list.count(sockets, fn(socket) { socket }) * random.word_bytes
}

/// The element groups drawn for the sockets, three bits for each entry, 0 for one that is no
/// socket.
pub fn elements(
  sockets sockets: List(Bool),
  blocked blocked: List(Int),
  entropy entropy: BitArray,
) -> Int {
  let left =
    list.filter(all_elements, fn(element) { !list.contains(blocked, element) })
  let count = list.length(left)
  list.index_fold(
    sockets,
    #(0, random.words(entropy)),
    fn(drawn, socket, index) {
      let #(groups, words) = drawn
      case socket, words {
        True, [word, ..rest] -> {
          let group = case list.drop(left, random.scaled(word:, count:)) {
            [group, ..] -> group
            [] -> panic as "at most three elements are blocked"
          }
          #(groups + int.bitwise_shift_left(group, 3 * index), rest)
        }
        True, [] -> panic as "a socket's element takes a word"
        False, _ -> drawn
      }
    },
  ).0
}

/// The element group of entry `index` in `socket_groups`.
fn group_of(socket_groups socket_groups: Int, index index: Int) -> Int {
  socket_groups
  |> int.bitwise_shift_right(3 * index)
  |> int.bitwise_and(7)
}

/// The craft that the client's 0x852 with cast id 0 starts: its materials, or why nothing is
/// taken.
pub fn start(
  at at: grid_craft.At,
  current current: Option(CurrentCraft),
  schematic_id schematic_id: Int,
  count count: Int,
  book book: List(HeldTradeskill),
  known known: Set(Int),
  materials materials: List(HeldMaterial),
  items items: List(HeldItem),
  bonuses bonuses: talent_bonus.Bonuses,
) -> Result(Starting, Refusal) {
  let tables = at.tables
  use <- craft.require(option.is_none(current), CraftHeld)
  use _ <- result.try(grid_craft.station_held(at:) |> result.map_error(Shared))
  use schematic <- result.try(
    craft.schematic_row(tables:, schematic_id:) |> result.map_error(Shared),
  )
  use <- craft.require(
    craft_spell.is_circuit(tables:, schematic:),
    NotCircuit(schematic_id:),
  )
  use <- craft.require(
    craft.knows(known:, book:, tables:, schematic_id:),
    Shared(craft.NotKnown(schematic_id:)),
  )
  use _ <- result.try(
    craft.count_allowed(tables:, schematic:, known:, book:, count:)
    |> result.map_error(Shared),
  )
  use entry <- result.try(
    craft.usable_entry(book:, tables:, schematic:) |> result.map_error(Shared),
  )
  use paid <- result.try(
    craft.paid(tables:, schematic:, materials:, items:, count:, bonuses:)
    |> result.map_error(Shared),
  )
  use slots <- result.try(
    item_property.crafting_sockets_of(
      tables:,
      item2_id: schematic.item2_id_output,
    )
    |> result.map_error(Build),
  )
  use <- craft.require(list.contains(slots, True), NoSocket(schematic_id:))
  Ok(Starting(
    start: grid_craft.Start(
      schematic_id:,
      tradeskill_id: schematic.trade_skill_id,
      experience: entry.experience,
      count:,
      taken: paid.taken,
      satchel: paid.satchel,
      socket_groups: 0,
    ),
    sockets: slots,
    blocked: list.filter(all_elements, fn(element) {
      talent_bonus.held(
        bonuses:,
        flag: talent_bonus.ElementBlocked,
        tradeskill_id: schematic.trade_skill_id,
        second: element,
      )
    }),
  ))
}

/// The property of each of the five entries that the press's word names, 0 for an entry that is
/// no socket, or `PropertyWord`: the word is `circuit.property_word`'s of those properties with
/// no split, so nothing lies past the entries, each socket names a property and none is named
/// twice (Crafting.lua offers no property a second time). Whether each property is one a socket
/// takes is the item's build's to say.
fn chosen(
  sockets sockets: List(Bool),
  word word: Int,
) -> Result(List(Int), Refusal) {
  let refused = PropertyWord(word:)
  use properties <- result.try(
    list.index_map(sockets, fn(socket, index) {
      #(socket, random_stat_word.choice(word:, entry: index))
    })
    |> list.try_map(fn(entry) {
      case entry {
        #(True, byte) if byte >= 2 -> Ok(byte - 1)
        #(False, 0) -> Ok(0)
        _ -> Error(refused)
      }
    }),
  )
  let named = list.filter(properties, fn(property) { property != 0 })
  use <- craft.require(
    word == circuit.property_word(property_ids: properties, split: 0)
      && list.unique(named) == named,
    refused,
  )
  Ok(properties)
}

/// The five charges, signed: a socket's within the limit its clicks may reach, any other 0.
fn charged(
  sockets sockets: List(Bool),
  words words: List(Int),
  values values: circuit.Values,
) -> Result(List(Int), Refusal) {
  let count = list.length(words)
  use <- craft.require(count == list.length(sockets), ChargeCount(count:))
  list.map2(sockets, words, fn(socket, word) { #(socket, signed(word:)) })
  |> list.try_map(fn(entry) {
    let #(socket, charge) = entry
    let fits = case socket {
      True ->
        int.absolute_value(charge * values.charge_step) <= values.charge_limit
      False -> charge == 0
    }
    case fits {
      True -> Ok(charge)
      False -> Error(Charge(charge:))
    }
  })
}

/// The row of a power core the output takes: of category 143, of a level at most the output's
/// requiredItemLevel, and of no equipped slot or one the output has (`0x14059c630`).
fn core_row(
  tables tables: table_store.Tables,
  output output: Item2,
  item2_id item2_id: Int,
) -> Result(Item2, Refusal) {
  use core <- result.try(
    item2.get(tables:, id: Item2Id(item2_id))
    |> result.replace_error(NotACore(item2_id:)),
  )
  use <- craft.require(
    core.item2_category_id == core_category,
    NotACore(item2_id:),
  )
  use <- craft.require(
    core.power_level <= output.required_item_level,
    CoreTooHigh(
      item2_id:,
      level: core.power_level,
      highest: output.required_item_level,
    ),
  )
  use slots <- result.try(
    item_property.equipped_slot_flags(tables:, item2_id: output.id)
    |> result.map_error(Build),
  )
  use <- craft.require(
    core.equipped_slot_flags == 0
      || int.bitwise_and(core.equipped_slot_flags, slots) != 0,
    CoreOffTheSlot(item2_id:),
  )
  Ok(core)
}

/// What the finish window of a craft of the item `output_item2_id` shows for `press`, its
/// sockets holding the element groups `socket_groups`, and what the item would be made with; or
/// why the window could not send it.
fn shown(
  tables tables: table_store.Tables,
  output_item2_id output_item2_id: Int,
  press press: TradeskillCircuitFinish,
  socket_groups socket_groups: Int,
  entitlements entitlements: Dict(Int, Int),
  crafter_character_id crafter_character_id: Int,
  values values: circuit.Values,
) -> Result(#(Figures, store.Crafted), Refusal) {
  use slots <- result.try(
    item_property.crafting_sockets_of(tables:, item2_id: output_item2_id)
    |> result.map_error(Build),
  )
  use property_ids <- result.try(chosen(
    sockets: slots,
    word: press.property_word,
  ))
  use charges <- result.try(charged(
    sockets: slots,
    words: press.charges,
    values:,
  ))
  use <- craft.require(
    press.split_step <= values.split_steps,
    Split(step: press.split_step),
  )
  use output <- result.try(
    item2.get(tables:, id: Item2Id(output_item2_id))
    |> result.replace_error(
      Build(item_property.NoRow(table: "Item2", id: output_item2_id)),
    ),
  )
  use core <- result.try(core_row(
    tables:,
    output:,
    item2_id: press.core_item2_id,
  ))
  let made =
    store.Crafted(
      core_item2_id: Item2Id(press.core_item2_id),
      property_ids:,
      charges:,
      charge_step: values.charge_step,
      split: circuit.split_byte(values:, step: press.split_step),
      crafter_character_id:,
    )
  // The build of the item refuses a property that no socket or not this slot takes.
  use _ <- result.try(
    item_property.of_item(
      tables:,
      item2_id: output_item2_id,
      random_stats: 0,
      crafted: Some(made),
      level: core.power_level,
    )
    |> result.map_error(Build),
  )
  use points <- result.try(
    item_property.craft_points(
      tables:,
      item2_id: output_item2_id,
      crafted: made,
    )
    |> result.map_error(Build),
  )
  use used <- result.try(used_points(
    tables:,
    points: points.points,
    property_ids:,
    socket_groups:,
    values:,
  ))
  let count_of = fn(entitlement) {
    result.unwrap(dict.get(entitlements, entitlement), 0)
  }
  let risk =
    circuit.risk_reduction(
      tables:,
      overcharge_count: count_of(overcharge_entitlement),
      bonus: count_of(risk_entitlement) > 0,
    )
  use price <- result.try(
    item_price.computed_at(tables:, item: output, level: core.power_level)
    |> result.map_error(NoPrice),
  )
  Ok(#(
    Figures(
      chance: circuit.failure_chance(
        tables:,
        values:,
        used:,
        scale: points.scale,
        quality: core.item_quality_id,
        risk:,
      ),
      highest: circuit.highest_chance(tables:, values:, risk:),
      cost: circuit.cost(tables:, price:),
    ),
    made,
  ))
}

/// The points the craft uses of its budget: each entry's, and for a socket whose property is not
/// of its element a share of its points again (`0x140592020`).
fn used_points(
  tables tables: table_store.Tables,
  points points: List(Float),
  property_ids property_ids: List(Int),
  socket_groups socket_groups: Int,
  values values: circuit.Values,
) -> Result(Float, Refusal) {
  list.zip(points, property_ids)
  |> list.index_fold(Ok(0.0), fn(used, entry, index) {
    use used <- result.try(used)
    let #(points, property_id) = entry
    let used = float32.sum(used, points)
    // A socket holds a property and no other entry does (`chosen`).
    use <- bool.guard(property_id == 0, Ok(used))
    use mask <- result.map(
      item_property.crafting_groups_of(tables:, property_id:)
      |> result.map_error(Build),
    )
    float32.sum(
      used,
      circuit.mismatch(
        values:,
        group: group_of(socket_groups:, index:),
        mask:,
        points:,
      ),
    )
  })
}

/// What the finish window of a craft of `output_item2_id` shows for `press`, its talents'
/// figures `values`.
pub fn figures(
  tables tables: table_store.Tables,
  output_item2_id output_item2_id: Int,
  press press: TradeskillCircuitFinish,
  socket_groups socket_groups: Int,
  entitlements entitlements: Dict(Int, Int),
  values values: circuit.Values,
) -> Result(Figures, Refusal) {
  shown(
    tables:,
    output_item2_id:,
    press:,
    socket_groups:,
    entitlements:,
    crafter_character_id: 0,
    values:,
  )
  |> result.map(fn(both) { both.0 })
}

/// One of the core, from the satchel first and then the places of `core_places`.
fn core_taken(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
  materials materials: List(HeldMaterial),
  items items: List(HeldItem),
) -> Result(craft.Paid, Refusal) {
  let core = Item2Id(item2_id)
  let from_satchel =
    supply_satchel.material_of(tables:, item2_id: core)
    |> result.try(fn(material_id) {
      let held = supply_satchel.held_of(held: materials, material_id:)
      use after <- result.map(supply_satchel.take(held:, count: 1))
      craft.Paid(taken: [], satchel: [
        store.MaterialChange(material_id:, held:, after:),
      ])
    })
  from_satchel
  |> result.lazy_or(fn() {
    list.find_map(core_places, fn(place) {
      let stacks =
        list.filter(items, fn(held) {
          held.location == place && held.item2_id == core
        })
      case inventory.drawn(stacks, wanted: 1) {
        #(taken, 0) -> Ok(craft.Paid(taken:, satchel: []))
        _ -> Error(Nil)
      }
    })
  })
  |> result.replace_error(CoreNotHeld(item2_id:))
}

/// Whether the finish `press` of the craft `held` may be made at the station, and what it then
/// gives. `held` is a circuit craft of the press's recipe, as the pin of its cast holds only such
/// a one (`grid_craft.began`).
pub fn judge(
  at at: grid_craft.At,
  craft held: CurrentCraft,
  press press: TradeskillCircuitFinish,
  book book: List(HeldTradeskill),
  materials materials: List(HeldMaterial),
  items items: List(HeldItem),
  currencies currencies: Currencies,
  entitlements entitlements: Dict(Int, Int),
  logged logged: Set(String),
  now_unix_ms now_unix_ms: Int,
  crafter_character_id crafter_character_id: Int,
  bonuses bonuses: talent_bonus.Bonuses,
) -> Result(Judged, Refusal) {
  let tables = at.tables
  let schematic_id = held.tradeskill_schematic2_id
  use _ <- result.try(grid_craft.station_held(at:) |> result.map_error(Shared))
  use schematic <- result.try(
    craft.schematic_row(tables:, schematic_id:) |> result.map_error(Shared),
  )
  use entry <- result.try(
    craft.usable_entry(book:, tables:, schematic:) |> result.map_error(Shared),
  )
  use output_type_id <- result.try(
    talent_bonus.item_type(tables:, item2_id: schematic.item2_id_output)
    |> result.replace_error(
      Build(item_property.NoRow(table: "Item2", id: schematic.item2_id_output)),
    ),
  )
  let values =
    circuit.values(
      tables:,
      bonuses:,
      tradeskill_id: schematic.trade_skill_id,
      output_type_id:,
    )
  // The item names its maker only when a talent says so ("add your mark"); 0 names none.
  let crafter_character_id = case
    talent_bonus.held(
      bonuses:,
      flag: talent_bonus.MakersMark,
      tradeskill_id: schematic.trade_skill_id,
      second: output_type_id,
    )
  {
    True -> crafter_character_id
    False -> 0
  }
  use #(figures, made) <- result.try(shown(
    tables:,
    output_item2_id: schematic.item2_id_output,
    press:,
    socket_groups: held.socket_groups,
    entitlements:,
    crafter_character_id:,
    values:,
  ))
  use paid <- result.try(core_taken(
    tables:,
    item2_id: press.core_item2_id,
    materials:,
    items:,
  ))
  use <- craft.require(
    figures.chance <=. figures.highest,
    AboveHighestChance(chance: figures.chance, highest: figures.highest),
  )
  let credits = currency.credits(currencies:)
  use <- craft.require(
    figures.cost <= credits,
    CreditsShort(cost: figures.cost, held: credits),
  )
  use tier <- result.try(
    craft.tier_row(tables:, schematic:) |> result.map_error(Shared),
  )
  let given = fn(item2_id, count, award, crafts) {
    use #(placed, satchel, logged) <- result.map(
      craft.placed_item(
        tables:,
        schematic_id:,
        item2_id:,
        count:,
        paid:,
        materials:,
        items:,
        currencies:,
        logged:,
        now_unix_ms:,
      )
      |> result.map_error(Shared),
    )
    craft.Crafted(
      schematic_id:,
      tradeskill_id: schematic.trade_skill_id,
      entry:,
      experience_after: craft.experience_after(
        tables:,
        tradeskill_id: schematic.trade_skill_id,
        held: entry.experience,
        gained: award,
      ),
      taken: paid.taken,
      satchel:,
      placed:,
      crafts:,
      logged:,
    )
  }
  use success <- result.try(given(
    schematic.item2_id_output,
    schematic.output_count,
    tier.craft_xp,
    1,
  ))
  // A failed craft counts for no achievement: a guess.
  use failure <- result.try(given(
    schematic.item2_id_output_fail,
    1,
    tier.fail_xp,
    0,
  ))
  Ok(Judged(figures:, success: made_with(success, made), failure:))
}

/// The craft whose new stacks carry what the item was made with.
fn made_with(crafted: craft.Crafted, made: store.Crafted) -> craft.Crafted {
  let make =
    list.map(crafted.placed.make, fn(stack) {
      store.NewStack(
        ..stack,
        words: store.ItemWords(..stack.words, crafted: Some(made)),
      )
    })
  craft.Crafted(..crafted, placed: store.Placed(..crafted.placed, make:))
}

/// Whether the craft passed, and what it gives: the roll of the entropy's first word fails below
/// the chance.
pub fn rolled(
  judged judged: Judged,
  entropy entropy: BitArray,
) -> #(craft_spell.Outcome, craft.Crafted) {
  let word = case random.words(entropy) {
    [word, ..] -> word
    [] -> panic as "a roll takes a word"
  }
  case random.fraction(word) <. judged.figures.chance {
    True -> #(craft_spell.Failed, judged.failure)
    False -> #(craft_spell.Passed(craft_spell.NoHint), judged.success)
  }
}

/// What a circuit craft does not do, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Crafting",
      missing: "the circuit recipes a universal flag marks (189 with Master Craftsman, and the 45 of the Technologist with a socket): their start is refused",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "a source of leather, cloth and Luminite, so an Outfitter and a Tailor cannot finish a craft",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "the element of each socket, drawn evenly among six, which place gives the core, the credits, the fail item, the failXp and no achievement of a failed craft and the item its 0x853 names: guesses, as no client rule says",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "a record of who sold the 20 power core parts, the 5 catalysts and the 5 weak power cores: four vendbots and nine crafting suppliers sell them by a guess",
    ),
    gap.Entry(
      area: "Crafting",
      missing: "the materials in the bank and the realm's shared bank at a circuit craft's start, which it does not count",
    ),
  ]
}
