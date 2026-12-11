//// How the sitting bot picks its equip probes (`bots/sitting_bot/probe_picks`) from the sweep the
//// client's own answers were saved in, with the client's real tables. The sweep holds one
//// character for each Item2 id from `nFirstId`: 2 times the answer of the client's `IsEquippable`
//// (0x140417f60) plus the answer of its `CanEquip` (0x140417fc0), or `x` for an id the client
//// holds no data for, so 3 is allowed, 2 equippable with a requirement that fails, 0 not
//// equippable. The destination of an item is the client's AutoEquip, 0x140399de0: the first empty
//// slot whose bit the item's slot flags hold, else the first slot whose bit they hold. The rows
//// below are real Item2 ids: the Novice set (81344 legs, 81345 feet, 81346 weapon, 81359 chest,
//// 81380 hands, 81381 shoulder), 1476 unique-equipped, 1137 bind-on-equip, 4753 a bag, 12631 with
//// prerequisites 40040 and 11693, 6411 a chest piece of level 50, and 7343 and 27602, the proxy
//// rows (Item2.flags 0x4000) of the Warped Iron Breastplate that the client's slot check
//// 0x1403b11b0 refuses with 31. Whether the probe judges an item is this tool's own choice.

import bots/sitting_bot/probe_checks.{Allowed, NotEquippable, RequirementRefused}
import bots/sitting_bot/probe_picks.{type Profile, Profile}
import genesis_prime/shared/item/item_property
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import support/client_tables
import tools/owned_test
import unitest

/// The profile of a level 1 Exile Warrior of race 1, the bot's own.
fn warrior() -> Profile {
  Profile(race_id: 1, class_id: 1, faction_id: 167, level: 1)
}

/// The text of a sweep save as the add-on writes it, with the profile's fields.
fn save_of(
  profile profile: Profile,
  first_id first_id: Int,
  answers answers: String,
) -> String {
  "{\"bSweep\":true,\"bReported\":true,\"nReportedAt\":10,\"nInstalledAt\":5,\"nFirstId\":"
  <> int.to_string(first_id)
  <> ",\"nLastId\":"
  <> int.to_string(first_id + string.length(answers) - 1)
  <> ",\"strAnswers\":\""
  <> answers
  <> "\",\"tProfile\":{\"strName\":\"Zed\",\"nRaceId\":"
  <> int.to_string(profile.race_id)
  <> ",\"nClassId\":"
  <> int.to_string(profile.class_id)
  <> ",\"nFactionId\":"
  <> int.to_string(profile.faction_id)
  <> ",\"nLevel\":"
  <> int.to_string(profile.level)
  <> ",\"nGender\":1}}"
}

/// What the probe picks from a save that begins at the id and holds these answers.
fn picked(
  first_id first_id: Int,
  answers answers: String,
) -> List(Result(probe_picks.Pick, probe_checks.Missing)) {
  let assert Ok(sweep) =
    probe_picks.read_sweep(text: save_of(
      profile: warrior(),
      first_id:,
      answers:,
    ))
    as "the save reads"
  probe_picks.picks(tables: client_tables.shared(), sweep:)
}

/// What the picker gives for the kind: its pick or the reason for none.
fn result_of(
  found found: List(Result(probe_picks.Pick, probe_checks.Missing)),
  kind kind: probe_checks.Kind,
) -> Result(probe_picks.Pick, probe_checks.Missing) {
  let assert Ok(result) =
    list.find(found, fn(result) {
      case result {
        Ok(pick) -> pick.kind == kind
        Error(missing) -> missing.kind == kind
      }
    })
    as "the picker gives a result for each kind"
  result
}

/// The Item2 id picked for the kind, if any.
fn pick_of(
  found found: List(Result(probe_picks.Pick, probe_checks.Missing)),
  kind kind: probe_checks.Kind,
) -> Result(Int, Nil) {
  result_of(found, kind)
  |> result.map(fn(pick) { pick.item2_id })
  |> result.replace_error(Nil)
}

/// The reason the kind has no pick, if it has none.
fn reason_of(
  found found: List(Result(probe_picks.Pick, probe_checks.Missing)),
  kind kind: probe_checks.Kind,
) -> String {
  case result_of(found, kind) {
    Error(missing) -> missing.reason
    Ok(_) -> ""
  }
}

pub fn the_lowest_id_of_each_digit_is_picked_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.guard(client_tables.present())
  // The ids 81344 to 81359: 81344 has no data, 81345 and 81346 are allowed, 81359 is refused for
  // a requirement; no id is not equippable.
  let answers = "x33" <> string.repeat("x", 12) <> "2"
  let found = picked(first_id: 81_344, answers:)
  assert pick_of(found, Allowed) == Ok(81_345)
    as "the lowest allowed id is picked, after the id with no data and before the later one"
  assert pick_of(found, RequirementRefused) == Ok(81_359)
    as "the lowest id the client refuses for a requirement is picked"
  assert pick_of(found, NotEquippable) == Error(Nil)
    as "no id of the answers is not equippable"
  assert string.contains(reason_of(found, NotEquippable), "not equippable")
    as "the line of a kind with no pick says why"
  // Ids no row of the tables holds are skipped, however the save answers them.
  let beyond = picked(first_id: 999_999_990, answers: "3203")
  assert list.all(beyond, result.is_error)
    as "an id the tables hold no row for is no pick"
  assert string.contains(reason_of(beyond, Allowed), "no row")
    as "the reason names the missing row"
  // A save with no data for any id gives nothing to pick.
  let nothing = picked(first_id: 81_344, answers: "xxx")
  assert list.all(nothing, result.is_error)
    as "a save with no data for any id gives no pick"
  // The kinds come in the order they are probed, which the probe rule trusts.
  assert list.map(nothing, fn(result) {
      let assert Error(missing) = result as "no pick"
      missing.kind
    })
    == [Allowed, RequirementRefused, NotEquippable]
    as "the allowed kind first, then the requirement-refused, then the not-equippable"
}

pub fn items_the_probe_cannot_judge_are_skipped_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.guard(client_tables.present())
  // Each row is an id the sweep calls allowed that the probe leaves out, with the word its reason
  // holds: the client's reply for such an item depends on a state the bot does not hold.
  let rows = [
    #(12_631, "prerequisite"),
    #(4753, "bag"),
    #(1137, "bind-on-equip"),
    #(1476, "unique-equipped"),
  ]
  list.each(rows, fn(row) {
    let #(item2_id, word) = row
    let found = picked(first_id: item2_id, answers: "3")
    assert pick_of(found, Allowed) == Error(Nil)
      as { "item " <> int.to_string(item2_id) <> " is skipped" }
    assert string.contains(reason_of(found, Allowed), word)
      as { "the reason names the " <> word <> " it skipped" }
  })
  // A skipped id does not stop the search: the next id of the digit is picked.
  let found =
    picked(first_id: 1476, answers: "3" <> string.repeat("x", 79_868) <> "3")
  assert pick_of(found, Allowed) == Ok(81_345)
    as "the first id the probe can judge is picked after one it skips"
}

pub fn the_not_equippable_pick_is_a_proxy_row_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.guard(client_tables.present())
  let found = picked(first_id: 7343, answers: "0")
  assert pick_of(found, NotEquippable) == Ok(7343)
    as "the Warped Iron Breastplate's proxy row is the pick for a level 1 warrior's file"
  let assert Ok(flags) =
    item_property.equipped_slot_flags(
      tables: client_tables.shared(),
      item2_id: 7343,
    )
  assert flags == 0
    as "its slot flags are 0, which the client's slot check refuses with 31"
  let plain = picked(first_id: 81_344, answers: "0")
  assert pick_of(plain, NotEquippable) == Error(Nil)
    as "an id the client calls not equippable that is no proxy row is not the proof case"
  assert string.contains(reason_of(plain, NotEquippable), "proxy")
    as "the reason names the proxy row it looks for"
}

pub fn the_destination_slot_follows_the_client_test() -> Nil {
  use <- owned_test.run(300_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let flags_of = fn(item2_id) {
    let assert Ok(flags) = item_property.equipped_slot_flags(tables:, item2_id:)
      as "the item is a row of the Item2 table"
    flags
  }
  let novice_worn = [0, 1, 3, 4, 5, 15, 16]
  // A row is the slot flags, the worn slots, the slot AutoEquip names, and what it shows.
  let rows = [
    #(0b110, [], 1, "the first empty slot of two"),
    #(0b110, [1], 2, "the first empty slot when the lower one is taken"),
    #(0b110, [1, 2], 1, "the first matching slot when every one is taken"),
    #(
      0b110,
      [0, 5],
      1,
      "a worn piece of a slot the item does not fit changes nothing",
    ),
    #(
      flags_of(81_359),
      novice_worn,
      0,
      "a chest piece with the chest worn takes the chest slot",
    ),
    #(
      flags_of(81_346),
      novice_worn,
      16,
      "a weapon takes the weapon slot, bit 16",
    ),
    #(
      flags_of(81_359),
      [],
      0,
      "a chest piece takes the chest slot when it is empty",
    ),
    #(
      0,
      novice_worn,
      0,
      "an item with no slot has no slot of the client's: worn slot 0 is the bot's choice",
    ),
  ]
  list.each(rows, fn(row) {
    let #(slot_flags, worn, slot, name) = row
    assert probe_picks.destination(slot_flags:, worn:) == slot as name
  })
}

pub fn a_sweep_file_of_another_character_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let bot = warrior()
  let save = fn(profile) { save_of(profile:, first_id: 1, answers: "3203x") }
  let assert Ok(sweep) = probe_picks.read_sweep(text: save(bot))
    as "the save of the bot's own profile reads"
  assert sweep.profile == bot as "the profile is the save's tProfile"
  assert probe_picks.check_profile(sweep:, bot:) == Ok(Nil)
    as "a save of a character like the bot is accepted"
  // A profile unlike the bot's is refused, naming the field.
  let rows = [
    #(Profile(..bot, race_id: 2), "race"),
    #(Profile(..bot, class_id: 4), "class"),
    #(Profile(..bot, faction_id: 166), "faction"),
    #(Profile(..bot, level: 50), "level"),
  ]
  list.each(rows, fn(row) {
    let #(other, field) = row
    let assert Ok(sweep) = probe_picks.read_sweep(text: save(other))
      as "the save reads"
    let assert Error(refusal) = probe_picks.check_profile(sweep:, bot:)
      as { "a save with another " <> field <> " is refused" }
    assert string.contains(probe_picks.describe(refusal:), field)
      as "the refusal names the field"
  })
  // A save the probe cannot read is refused.
  let unreadable = [
    #("not json at all", "text that is no JSON"),
    #("{\"strAnswers\":\"3\",\"nFirstId\":1}", "a save with no tProfile"),
    #(
      "{\"tProfile\":{\"strName\":\"Zed\",\"nRaceId\":1,\"nClassId\":1,\"nFactionId\":167,\"nLevel\":1,\"nGender\":1},\"nFirstId\":1}",
      "a save with no strAnswers",
    ),
    #(
      save_of(profile: bot, first_id: 1, answers: "32a"),
      "a character outside 0123x",
    ),
    #(
      save_of(profile: bot, first_id: 1, answers: "32 3"),
      "a space in the answers",
    ),
    #(save_of(profile: bot, first_id: 1, answers: ""), "no answers at all"),
  ]
  list.each(unreadable, fn(row) {
    let #(text, name) = row
    assert result.is_error(probe_picks.read_sweep(text:)) as name
  })
}
