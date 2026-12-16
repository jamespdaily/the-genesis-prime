//// What the item sweep expects of each item the client gives a spell, from the client's raw
//// Item2, ItemSpecial, Spell4 and Spell4TargetMechanics rows alone. Every figure a test names was
//// read from those rows (`gleam run -m tools/table_rows -- Item2 <ids>`), never from the server's
//// item-use rule.

import bots/item_sweep
import bots/item_sweep/agree.{Differs}
import bots/item_sweep/answer.{Kept, Used}
import bots/item_sweep/expect.{type Expected}
import bots/spell_sweep/answer as spell_answer
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/item_use.{ItemUse}
import genesis_prime/data/table/id.{Item2Id, Spell4Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/spell4
import genesis_prime/shared/spell/target_mechanic
import gleam/int
import gleam/list
import support/client_tables
import tools/coverage/item_use as coverage_item_use
import tools/owned_test
import unitest

/// The expectations over the client's tables.
fn all() -> List(Expected) {
  expect.of_tables(tables: client_tables.shared())
}

/// The one expectation of an Item2 row.
fn the_item(item item: Int) -> Expected {
  let assert Ok(row) = list.find(all(), fn(row) { row.item2_id == item })
    as "the list holds the item"
  row
}

/// The list holds every Item2 row whose own ItemSpecial names a spell to cast, but a proxy
/// row (flags 0x4000), which the client builds from Item2 74201 and which has no spell
/// (`0x1404445d0`, `0x1403998e0`): the coverage line gives the count, and no row of the list is
/// a proxy.
pub fn the_item_list_holds_each_non_proxy_row_with_an_activate_spell_and_no_proxy_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("coverage")
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let report = coverage_item_use.measure(tables:)
  let rows = all()
  assert list.length(rows) == report.items_with_a_spell - report.proxy_items
    as "the rows with a spell, less the proxy rows the measure counts"
  assert report.proxy_items > 0
    as "the client holds proxy rows that name a spell"
  list.each(rows, fn(row) {
    let assert Ok(item) = item2.get(tables:, id: Item2Id(row.item2_id))
      as "each listed item has an Item2 row"
    assert int.bitwise_and(item.flags, 0x4000) == 0
      as "no listed row holds the proxy flag 0x4000"
  })
  assert list.length(list.unique(list.map(rows, fn(row) { row.item2_id })))
    == list.length(rows)
    as "each row is listed once"
}

/// Items 6038, 6041, 6127, 6129, 6130, 6189 and 15048 name Spell4 ids (7150, 7152, 7150, 7152,
/// 8126, 8160, 32066) the Spell4 table has no row for: seven rows. The client's UseItem finds no
/// spell for them, so it skips the 0x943 block and sends no use: each is listed expecting no
/// cast.
pub fn an_item_whose_spell_row_is_missing_is_listed_expecting_no_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let missing = list.filter(all(), fn(row) { !expect.casts(row:) })
  assert list.map(missing, fn(row) { row.item2_id })
    == [6038, 6041, 6127, 6129, 6130, 6189, 15_048]
    as "seven rows name a spell with no row"
  list.each(missing, fn(row) {
    assert spell4.get(tables:, id: Spell4Id(row.spell4_id)) == Error(Nil)
      as "the Spell4 table holds no row for the item's spell"
    assert row.kind == expect.no_spell_kind
      as "there is no target mechanic to read"
    assert expect.refusals(row:, level: 50) == []
      as "the client sends no use, so no check of a use can refuse it"
  })
  assert list.all(list.filter(all(), expect.casts), fn(row) {
    row.kind != expect.no_spell_kind
  })
    as "a spell with a row has a target mechanic"
}

/// Item2 12631 holds prerequisiteId 40040: the client refuses its use with 17 when the
/// condition fails, so 17 is one of its results beside the cast. Item2 446 holds none, so
/// nothing refuses it: it is a cast.
pub fn an_item_with_a_prerequisite_expects_refusal_17_or_a_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let with = the_item(item: 12_631)
  assert with.prerequisite_id == 40_040
    as "the client's row 12631 holds prerequisiteId 40040"
  assert list.contains(expect.refusals(row: with, level: 50), 17)
    as "a prerequisite allows the refusal 17"
  let without = the_item(item: 446)
  assert without.prerequisite_id == 0
    as "the client's row 446 holds no prerequisite"
  assert !list.contains(expect.refusals(row: without, level: 50), 17)
    as "an item with no prerequisite is never refused 17"
  assert expect.refusals(row: without, level: 50) == []
    as "nothing refuses it, so its use is a cast"
}

/// Item2 7227's spell (Spell4 25506) holds caster prerequisite 390: one condition, type 28 with
/// comparison 2, which the client passes for a unit that is out of combat
/// (`Prerequisite.prerequisiteTypeId.28`, `0x1404a3045`). The bot stands out of combat, so the
/// rows name no 151 for it: 7227's first refusal is its quest's 28 and 12229's (no quest) is
/// none. Item 6991's caster prerequisite 3716 is of type 26, which the sweep does not
/// evaluate: its rows still name 151 first.
pub fn a_caster_prerequisite_of_not_in_combat_names_no_151_for_the_bot_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  assert the_item(item: 7227).caster_prerequisite_id == 390
    as "the client's Spell4 25506 holds prerequisiteIdCasterCast 390"
  assert expect.refusals(row: the_item(item: 7227), level: 50) == [28]
    as "out of combat passes 390, so the quest's 28 is first"
  assert expect.refusals(row: the_item(item: 12_229), level: 50) == []
    as "no quest, so nothing refuses it"
  assert the_item(item: 6991).caster_prerequisite_id == 3716
    as "the client's Spell4 of item 6991 holds prerequisiteIdCasterCast 3716"
  assert expect.refusals(row: the_item(item: 6991), level: 50) == [151, 28]
    as "a prerequisite the sweep does not evaluate stays a refusal"
}

/// Item2 4268 holds quest2IdActivationRequired 2018, objective 0: a bot that holds no quest is
/// refused 28 (ItemQuestRequirementsNotMet, `0x140398cc0`) and never 29 (the quest or its
/// objective already done). An item with no quest is not refused 28.
pub fn an_item_with_a_quest_requirement_expects_the_clients_quest_refusal_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let quest = the_item(item: 4268)
  assert quest.quest_id == 2018 && quest.quest_objective == 0
    as "the client's row 4268 holds quest 2018, objective 0"
  assert expect.refusals(row: quest, level: 50) == [28]
    as "a bot with no quest is refused 28"
  assert !list.contains(expect.refusals(row: quest, level: 50), 29)
    as "29 is for a quest already done, which the bot does not hold"
  assert !list.contains(
    expect.refusals(row: the_item(item: 446), level: 50),
    28,
  )
    as "an item with no quest is not refused 28"
}

/// Item2 2277 holds maxCharges 1: the item is granted with its charges, so the client does not
/// refuse its use with 25 (ItemCharges) and no item of the list is. No row asks a level above 50
/// (Item2.requiredLevel), so no item is refused 26 at level 50, and one that asks more than the
/// bot's level is refused 26.
pub fn an_item_with_charges_expects_no_25_and_level_fifty_expects_no_26_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let charged = the_item(item: 2277)
  assert charged.max_charges == 1 as "the client's row 2277 holds maxCharges 1"
  assert agree.agreement(
      row: charged,
      answer: Used(cast: spell_answer.Refused(result: 25), item: Kept),
      level: 50,
    )
    == Differs(
      why: "the server refused 25 and the client's rows name no such refusal",
    )
    as "an item granted with its charges is not refused 25: a server that does differs"
  list.each(all(), fn(row) {
    assert row.required_level <= 50 as "no row asks a level above 50"
    assert !list.contains(expect.refusals(row:, level: 50), 26)
      as "no item is refused 26 at level 50"
  })
  let assert Ok(asking) = list.find(all(), fn(row) { row.required_level > 1 })
    as "some row asks a level above 1"
  assert list.contains(expect.refusals(row: asking, level: 1), 26)
    as "an item that asks more than the bot's level is refused 26"
}

/// Spell4 32695 (Item2 4685) holds prerequisiteIdCasterCast 17536: the client refuses it with
/// 151 (PrereqCasterCast, `0x14056a070`). Spell4 7077 (Item2 6003) holds
/// prerequisiteIdTargetCast 2010: 281 (PrereqTargetCast). Item2 12631 holds both, and its own
/// prerequisite 40040, so its refusals are 17, 151 and 281 in the client's order.
pub fn a_spell_with_a_caster_or_target_prerequisite_allows_refusal_151_or_281_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let caster = the_item(item: 4685)
  assert caster.caster_prerequisite_id == 17_536
    && caster.target_prerequisite_id == 0
    as "Spell4 32695 holds prerequisiteIdCasterCast 17536 and no target prerequisite"
  assert expect.refusals(row: caster, level: 50) == [151]
    as "a caster prerequisite allows 151"
  let target = the_item(item: 6003)
  assert target.target_prerequisite_id == 2010
    && target.caster_prerequisite_id == 0
    as "Spell4 7077 holds prerequisiteIdTargetCast 2010 and no caster prerequisite"
  assert expect.refusals(row: target, level: 50) == [281]
    as "a target prerequisite allows 281"
  let both = the_item(item: 12_631)
  assert expect.refusals(row: both, level: 50) == [17, 151, 281]
    as "the client's order: the item's prerequisite, the caster's, the target's"
}

/// The use names the item's place, the second place the client always sends ({300, 0xffffffff}),
/// and the unit its spell's target mechanic picks (`0x14055bdc0`): the caster's own unit for a
/// Caster spell (Item2 2277), the unit the player has targeted for a Targeted one (Item2 446),
/// none for a Ground one, whose position the sweep leaves 0.
pub fn the_use_message_names_the_item_place_and_the_target_the_client_picks_by_target_type_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let place = ItemPlace(location: 1, bag_index: 3)
  let own_unit = 0x3001
  let picked = 0x4002
  let used = fn(expected) {
    item_sweep.use_message(
      expected:,
      place:,
      own_unit:,
      picked:,
      client_cast_id: 9,
    )
  }
  let caster = the_item(item: 2277)
  assert caster.kind == target_mechanic.Caster
    as "Spell4 1272 is cast on the caster"
  assert used(caster)
    == ItemUse(
      client_cast_id: 9,
      item: place,
      target_unit_id: own_unit,
      second_item: ItemPlace(location: 300, bag_index: 0xffffffff),
      position_x: 0,
      position_y: 0,
      position_z: 0,
    )
    as "a Caster spell names the caster's own unit"
  let targeted = the_item(item: 446)
  assert targeted.kind == target_mechanic.Targeted
    as "Spell4 365 is cast at a target"
  assert used(targeted).target_unit_id == picked
    as "a Targeted spell names the unit the player has targeted"
  let assert Ok(ground) =
    list.find(all(), fn(row) { row.kind == target_mechanic.Ground })
    as "some item's spell is cast at the ground"
  assert used(ground).target_unit_id == 0 as "a Ground spell names no unit"
  assert used(ground).item == place && used(ground).second_item.location == 300
    as "the places are the same whatever the kind"
}
