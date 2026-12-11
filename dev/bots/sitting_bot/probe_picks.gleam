//// The items a sitting bot probes with, picked from the sweep the client's own equip answers were
//// saved in, and the places it moves them to.
////
//// ```
//// save file ─▶ read_sweep ─▶ check_profile ─▶ picks (tables) ─▶ probes_in (the bag the server gave)
//// ```

import bots/sitting_bot/probe_checks.{
  type Kind, type Probe, Allowed, NotEquippable, Probe, RequirementRefused,
}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/item_property
import gleam/dict
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string

/// The facts of a character the client's answers depend on.
pub type Profile {
  Profile(race_id: Int, class_id: Int, faction_id: Int, level: Int)
}

/// A saved sweep: the character it was made for, the first Item2 id and one answer character
/// for each id from it.
pub type Sweep {
  Sweep(profile: Profile, first_id: Int, answers: String)
}

/// Why a save is not used.
pub type Refusal {
  Unreadable(why: String)
  ProfileDiffers(field: String, saved: Int, bot: Int)
}

/// An item the bot probes with, and the slot flags of its row.
pub type Pick {
  Pick(kind: Kind, item2_id: Int, slot_flags: Int)
}

/// What the picker chose, and the reason for each kind it found nothing of.
pub type Picked {
  Picked(picks: List(Pick), unseen: List(#(Kind, String)))
}

/// The characters a save's answers are made of: 3 allowed, 2 equippable with a requirement that
/// fails, 0 not equippable, x no data.
const answer_characters = "0123x"

/// Reads the text of a save.
pub fn read_sweep(text text: String) -> Result(Sweep, Refusal) {
  let profile = {
    use race_id <- decode.field("nRaceId", decode.int)
    use class_id <- decode.field("nClassId", decode.int)
    use faction_id <- decode.field("nFactionId", decode.int)
    use level <- decode.field("nLevel", decode.int)
    decode.success(Profile(race_id:, class_id:, faction_id:, level:))
  }
  let sweep = {
    use profile <- decode.field("tProfile", profile)
    use first_id <- decode.field("nFirstId", decode.int)
    use answers <- decode.field("strAnswers", decode.string)
    decode.success(Sweep(profile:, first_id:, answers:))
  }
  use sweep <- result.try(
    json.parse(from: text, using: sweep)
    |> result.map_error(fn(error) {
      Unreadable(why: "the text is not a sweep save: " <> describe_json(error:))
    }),
  )
  case sweep.answers, list.find(string.to_graphemes(sweep.answers), outside) {
    "", _ -> Error(Unreadable(why: "the save holds no answers"))
    _, Ok(character) ->
      Error(Unreadable(
        why: "the answers hold the character \""
        <> character
        <> "\", which is none of "
        <> answer_characters,
      ))
    _, Error(Nil) -> Ok(sweep)
  }
}

fn outside(character character: String) -> Bool {
  !string.contains(answer_characters, character)
}

fn describe_json(error error: json.DecodeError) -> String {
  case error {
    json.UnexpectedEndOfInput -> "it ends early"
    json.UnexpectedByte(byte) -> "an unexpected byte " <> byte
    json.UnexpectedSequence(sequence) -> "an unexpected sequence " <> sequence
    json.UnableToDecode(_) -> "it lacks tProfile, nFirstId or strAnswers"
  }
}

/// Whether the save was made for a character like the bot: the race, class, faction and level
/// the client's answers depend on.
pub fn check_profile(
  sweep sweep: Sweep,
  bot bot: Profile,
) -> Result(Nil, Refusal) {
  let saved = sweep.profile
  let fields = [
    #("race", saved.race_id, bot.race_id),
    #("class", saved.class_id, bot.class_id),
    #("faction", saved.faction_id, bot.faction_id),
    #("level", saved.level, bot.level),
  ]
  case list.find(fields, fn(field) { field.1 != field.2 }) {
    Ok(#(field, saved, bot)) -> Error(ProfileDiffers(field:, saved:, bot:))
    Error(Nil) -> Ok(Nil)
  }
}

/// What a refusal says.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    Unreadable(why:) -> why
    ProfileDiffers(field:, saved:, bot:) ->
      "the save was made for another "
      <> field
      <> ": the save has "
      <> int.to_string(saved)
      <> ", the bot "
      <> int.to_string(bot)
  }
}

/// The lowest id of each kind the probe can judge: an allowed one (3), one the client refuses
/// for a requirement (2) and a proxy row, which has no slot, of those that are not equippable
/// (0). The sweep holds the client's answers, the tables the facts of each item.
pub fn picks(tables tables: table_store.Tables, sweep sweep: Sweep) -> Picked {
  let found = [
    pick_equippable(tables:, sweep:, kind: Allowed),
    pick_equippable(tables:, sweep:, kind: RequirementRefused),
    pick_proxy(tables:, sweep:),
  ]
  let #(picks, unseen) = result.partition(found)
  Picked(picks:, unseen:)
}

/// The ids of the save that hold the answer character.
fn ids_with(sweep sweep: Sweep, character character: String) -> List(Int) {
  string.to_graphemes(sweep.answers)
  |> list.index_map(fn(answer, index) { #(answer, sweep.first_id + index) })
  |> list.filter_map(fn(row) {
    case row.0 == character {
      True -> Ok(row.1)
      False -> Error(Nil)
    }
  })
}

/// What the client's answer of a kind means.
fn answer_of(kind kind: Kind) -> #(String, String) {
  case kind {
    Allowed -> #("3", "allowed")
    RequirementRefused -> #("2", "equippable with a requirement that fails")
    NotEquippable -> #("0", "not equippable")
  }
}

/// The first id of the answer the probe can judge, or the reason it found none, with the count
/// of what it skipped for each cause.
fn pick_equippable(
  tables tables: table_store.Tables,
  sweep sweep: Sweep,
  kind kind: Kind,
) -> Result(Pick, #(Kind, String)) {
  let #(character, meaning) = answer_of(kind:)
  let ids = ids_with(sweep:, character:)
  case ids {
    [] -> Error(#(kind, "the sweep holds no id the client answers " <> meaning))
    _ ->
      pick_from(tables:, kind:, ids:, skipped: dict.new())
      |> result.map_error(fn(skipped) {
        #(
          kind,
          "no id the client answers "
            <> meaning
            <> " is one the probe can judge: "
            <> skipped_text(skipped:),
        )
      })
  }
}

fn pick_from(
  tables tables: table_store.Tables,
  kind kind: Kind,
  ids ids: List(Int),
  skipped skipped: dict.Dict(String, Int),
) -> Result(Pick, dict.Dict(String, Int)) {
  case ids {
    [] -> Error(skipped)
    [item2_id, ..rest] ->
      case judgeable(tables:, item2_id:) {
        Ok(slot_flags) -> Ok(Pick(kind:, item2_id:, slot_flags:))
        Error(skip) ->
          pick_from(
            tables:,
            kind:,
            ids: rest,
            skipped: dict.upsert(skipped, skip_text(skip:), fn(count) {
              option.unwrap(count, 0) + 1
            }),
          )
      }
  }
}

/// Why an item cannot be judged by a probe.
type Skip {
  NoSlot
  HasPrerequisite
  IsBag
  BindsOnEquip
  IsUniqueEquipped
  NoTableRow(why: String)
}

fn skip_text(skip skip: Skip) -> String {
  case skip {
    NoSlot -> "an item with no slot"
    HasPrerequisite -> "an item with a prerequisite"
    IsBag -> "a bag"
    BindsOnEquip -> "a bind-on-equip item"
    IsUniqueEquipped -> "a unique-equipped item"
    NoTableRow(why:) -> why
  }
}

/// The slot flags of an item the probe can judge, or the cause it cannot: the client's reply for
/// a prerequisite, a bag, a bind-on-equip or a unique-equipped item depends on a state the bot
/// does not hold, and an item with no slot is the not-equippable kind.
fn judgeable(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Int, Skip) {
  let missing = fn(error) { NoTableRow(why: item_property.describe(error:)) }
  use slot_flags <- result.try(
    item_property.equipped_slot_flags(tables:, item2_id:)
    |> result.map_error(missing),
  )
  use slotted <- result.try(
    item_property.is_slotted(tables:, item2_id:) |> result.map_error(missing),
  )
  use requirements <- result.try(
    item_property.equip_requirements(tables:, item2_id:)
    |> result.map_error(missing),
  )
  use bag <- result.try(
    item_property.bag_size(tables:, item2_id:) |> result.map_error(missing),
  )
  use binds <- result.try(
    item_property.binds_on_equip(tables:, item2_id:)
    |> result.map_error(missing),
  )
  use unique <- result.try(
    item_property.is_unique_equipped(tables:, item2_id:)
    |> result.map_error(missing),
  )
  case
    slotted && slot_flags != 0,
    requirements.prerequisite_ids,
    bag,
    binds,
    unique
  {
    False, _, _, _, _ -> Error(NoSlot)
    _, [_, ..], _, _, _ -> Error(HasPrerequisite)
    _, _, Some(_), _, _ -> Error(IsBag)
    _, _, _, True, _ -> Error(BindsOnEquip)
    _, _, _, _, True -> Error(IsUniqueEquipped)
    _, [], None, False, False -> Ok(slot_flags)
  }
}

/// The lowest proxy row of the ids the client calls not equippable: its slot flags are 0, so the
/// client's slot check refuses it with 31.
fn pick_proxy(
  tables tables: table_store.Tables,
  sweep sweep: Sweep,
) -> Result(Pick, #(Kind, String)) {
  let kind = NotEquippable
  let ids = ids_with(sweep:, character: "0")
  let is_proxy_row = fn(item2_id) {
    case item2.get(tables:, id: Item2Id(item2_id)) {
      Ok(item) -> item_property.is_proxy(item)
      Error(Nil) -> False
    }
  }
  case ids, list.find(ids, is_proxy_row) {
    [], _ ->
      Error(#(kind, "the sweep holds no id the client answers not equippable"))
    _, Ok(item2_id) -> Ok(Pick(kind:, item2_id:, slot_flags: 0))
    _, Error(Nil) ->
      Error(#(
        kind,
        "none of the "
          <> int.to_string(list.length(ids))
          <> " ids the client answers not equippable is a proxy row, the one item with no slot",
      ))
  }
}

fn skipped_text(skipped skipped: dict.Dict(String, Int)) -> String {
  dict.to_list(skipped)
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  |> list.map(fn(row) { int.to_string(row.1) <> " x " <> row.0 })
  |> string.join(", ")
}

/// The bag index the client's AutoEquip names for an item: the first empty slot whose bit the
/// slot flags hold, else the first slot whose bit they hold (0x140399de0). An item with no such
/// slot has none of the client's; the bot names worn slot 0.
pub fn destination(slot_flags slot_flags: Int, worn worn: List(Int)) -> Int {
  let slots =
    int.range(from: 30, to: -1, with: [], run: list.prepend)
    |> list.filter(fn(index) {
      int.bitwise_and(slot_flags, int.bitwise_shift_left(1, index)) != 0
    })
  case list.find(slots, fn(index) { !list.contains(worn, index) }), slots {
    Ok(index), _ -> index
    Error(Nil), [first, ..] -> first
    Error(Nil), [] -> 0
  }
}

/// The probes the bag the server gave holds for the picks, each with the worn slot the client's
/// AutoEquip names for it, and the reason for each pick the bag lacks.
pub fn probes_in(
  picks picks: List(Pick),
  items items: List(SharedItem),
) -> #(List(Probe), List(#(Kind, String))) {
  let worn =
    list.filter_map(items, fn(item) {
      case item.location == 0 {
        True -> Ok(item.bag_index)
        False -> Error(Nil)
      }
    })
  let found =
    list.map(picks, fn(pick) {
      let held =
        list.filter(items, fn(item) {
          item.location == 1 && item.item_id == pick.item2_id
        })
        |> list.sort(fn(a, b) { int.compare(a.bag_index, b.bag_index) })
      case held {
        [item, ..] ->
          Ok(Probe(
            kind: pick.kind,
            item2_id: pick.item2_id,
            item_guid: item.item_guid,
            from: ItemPlace(location: 1, bag_index: item.bag_index),
            to: ItemPlace(
              location: 0,
              bag_index: destination(slot_flags: pick.slot_flags, worn:),
            ),
          ))
        [] ->
          Error(#(
            pick.kind,
            "the bag the server gave holds no item "
              <> int.to_string(pick.item2_id),
          ))
      }
    })
  result.partition(found)
}
