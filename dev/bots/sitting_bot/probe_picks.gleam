//// The items a sitting bot probes with, picked from the sweep the client's own equip answers were
//// saved in, and the places it moves them to.
////
//// ```
//// save file ─▶ read_sweep ─▶ check_profile ─▶ picks (tables) ─▶ probes_in (the bag the server gave)
//// ```

import bots/sitting_bot/equip_checks
import bots/sitting_bot/probe_checks.{
  type Kind, type Missing, type Probe, Allowed, Missing, NotEquippable, Probe,
  RequirementRefused,
}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/item2
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/shared/item/item_property
import gleam/bool
import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/int
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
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
  case sweep.answers, first_outside(answers: sweep.answers) {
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

/// The first character of the answers that is none of the answer characters.
fn first_outside(answers answers: String) -> Result(String, Nil) {
  use #(character, rest) <- result.try(string.pop_grapheme(answers))
  case string.contains(answer_characters, character) {
    True -> first_outside(answers: rest)
    False -> Ok(character)
  }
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

/// The search of the answers for the lowest id of one kind the probe can judge: the pick once
/// found, else how many ids of the kind it has seen and why it skipped them.
type Search {
  Search(kind: Kind, pick: Option(Pick), seen: Int, skipped: Dict(Cause, Int))
}

/// The lowest id of each kind the probe can judge, in the order the kinds are probed: an allowed
/// one (3), one the client refuses for a requirement (2) and a proxy row, which has no slot, of
/// those that are not equippable (0), or why there is none. The sweep holds the client's
/// answers, the tables the facts of each item; the answers are read once, up to the id that
/// completes the last kind.
pub fn picks(
  tables tables: table_store.Tables,
  sweep sweep: Sweep,
) -> List(Result(Pick, Missing)) {
  [Allowed, RequirementRefused, NotEquippable]
  |> list.map(fn(kind) {
    Search(kind:, pick: None, seen: 0, skipped: dict.new())
  })
  |> scan(tables:, answers: <<sweep.answers:utf8>>, item2_id: sweep.first_id)
  |> list.map(closed)
}

/// The searches after the answers are read from the id on, or at once when every search has its pick.
fn scan(
  searches searches: List(Search),
  tables tables: table_store.Tables,
  answers answers: BitArray,
  item2_id item2_id: Int,
) -> List(Search) {
  use <- bool.guard(
    list.all(searches, fn(search) { option.is_some(search.pick) }),
    searches,
  )
  case answers {
    <<character, rest:bits>> ->
      list.map(searches, look(tables:, search: _, character:, item2_id:))
      |> scan(tables:, answers: rest, item2_id: item2_id + 1)
    _ -> searches
  }
}

/// The byte of the answer character a kind is searched in: 3, 2 or 0.
fn answer_byte(kind kind: Kind) -> Int {
  case kind {
    Allowed -> 0x33
    RequirementRefused -> 0x32
    NotEquippable -> 0x30
  }
}

/// The search after it looks at the answer of an id: an id of another kind, or after the pick,
/// changes nothing.
fn look(
  tables tables: table_store.Tables,
  search search: Search,
  character character: Int,
  item2_id item2_id: Int,
) -> Search {
  use <- bool.guard(
    option.is_some(search.pick) || character != answer_byte(kind: search.kind),
    search,
  )
  let search = Search(..search, seen: search.seen + 1)
  case accepted(tables:, kind: search.kind, item2_id:) {
    Ok(slot_flags) ->
      Search(
        ..search,
        pick: Some(Pick(kind: search.kind, item2_id:, slot_flags:)),
      )
    Error(cause) ->
      Search(
        ..search,
        skipped: dict.upsert(search.skipped, cause, fn(count) {
          option.unwrap(count, 0) + 1
        }),
      )
  }
}

/// The pick of a finished search, or why it found none.
fn closed(search search: Search) -> Result(Pick, Missing) {
  let kind = search.kind
  case search.pick, search.seen {
    Some(pick), _ -> Ok(pick)
    None, 0 ->
      Error(Missing(
        kind:,
        reason: "the sweep holds no id the client calls "
          <> probe_checks.kind_name(kind:),
      ))
    None, _ ->
      Error(Missing(
        kind:,
        reason: "no id the client calls "
          <> probe_checks.kind_name(kind:)
          <> " is one the probe can judge: "
          <> skipped_text(skipped: search.skipped),
      ))
  }
}

/// Why the probe cannot judge an id.
type Cause {
  HasPrerequisite
  IsBag
  BindsOnEquip
  IsUniqueEquipped
  HasNoSlot
  NotAProxy
  NoItem2Row
  NoRowFor(error: item_property.ItemPropertyError)
}

fn describe_cause(cause cause: Cause) -> String {
  case cause {
    HasPrerequisite -> "an item with a prerequisite"
    IsBag -> "a bag"
    BindsOnEquip -> "a bind-on-equip item"
    IsUniqueEquipped -> "a unique-equipped item"
    HasNoSlot -> "an item with no slot"
    NotAProxy -> "an item that is not a proxy row"
    NoItem2Row -> "an id with no Item2 row"
    NoRowFor(error:) -> item_property.describe(error:)
  }
}

fn skipped_text(skipped skipped: Dict(Cause, Int)) -> String {
  dict.to_list(skipped)
  |> list.map(fn(row) { #(describe_cause(cause: row.0), row.1) })
  |> list.sort(fn(a, b) { string.compare(a.0, b.0) })
  |> list.map(fn(row) { int.to_string(row.1) <> " x " <> row.0 })
  |> string.join(", ")
}

/// The slot flags of an id the probe can judge as the kind, or the cause it cannot: a proxy row,
/// which has no slot, is the not-equippable kind and has slot flags 0, and any other kind
/// takes what `judgeable` takes.
fn accepted(
  tables tables: table_store.Tables,
  kind kind: Kind,
  item2_id item2_id: Int,
) -> Result(Int, Cause) {
  case kind {
    NotEquippable ->
      case item2.get(tables:, id: Item2Id(item2_id)) {
        Ok(item) ->
          case item_property.is_proxy(item) {
            True -> Ok(0)
            False -> Error(NotAProxy)
          }
        Error(Nil) -> Error(NoItem2Row)
      }
    _ -> judgeable(tables:, item2_id:)
  }
}

/// A table lookup with its error as the cause a skip counts.
fn row(
  found found: Result(a, item_property.ItemPropertyError),
) -> Result(a, Cause) {
  result.map_error(found, NoRowFor)
}

/// The slot flags of an item the probe can judge, or the cause it cannot: the client's reply for
/// a prerequisite, a bag, a bind-on-equip or a unique-equipped item depends on a state the bot
/// does not hold, and an item with no slot is the not-equippable kind. The cheapest lookups
/// come first.
fn judgeable(
  tables tables: table_store.Tables,
  item2_id item2_id: Int,
) -> Result(Int, Cause) {
  use requirements <- result.try(
    row(item_property.equip_requirements(tables:, item2_id:)),
  )
  use <- bool.guard(
    !list.is_empty(requirements.prerequisite_ids),
    Error(HasPrerequisite),
  )
  use bag <- result.try(row(item_property.bag_size(tables:, item2_id:)))
  use <- bool.guard(option.is_some(bag), Error(IsBag))
  use binds <- result.try(row(item_property.binds_on_equip(tables:, item2_id:)))
  use <- bool.guard(binds, Error(BindsOnEquip))
  use unique <- result.try(
    row(item_property.is_unique_equipped(tables:, item2_id:)),
  )
  use <- bool.guard(unique, Error(IsUniqueEquipped))
  use slotted <- result.try(row(item_property.is_slotted(tables:, item2_id:)))
  use slot_flags <- result.try(
    row(item_property.equipped_slot_flags(tables:, item2_id:)),
  )
  case slotted && slot_flags != 0 {
    True -> Ok(slot_flags)
    False -> Error(HasNoSlot)
  }
}

/// The bag index the client's AutoEquip names for an item: the first empty slot whose bit the
/// slot flags hold, else the first slot whose bit they hold (0x140399de0). An item with no such
/// slot has none of the client's; the bot names worn slot 0.
pub fn destination(slot_flags slot_flags: Int, worn worn: List(Int)) -> Int {
  case first_empty(slot_flags:, worn:) {
    Ok(index) -> index
    Error(Nil) ->
      item_property.equipped_slot_index(slot_flags:) |> result.unwrap(0)
  }
}

/// The lowest slot of the flags that is not worn.
fn first_empty(
  slot_flags slot_flags: Int,
  worn worn: List(Int),
) -> Result(Int, Nil) {
  use index <- result.try(item_property.equipped_slot_index(slot_flags:))
  case list.contains(worn, index) {
    False -> Ok(index)
    True ->
      first_empty(
        slot_flags: int.bitwise_and(
          slot_flags,
          int.bitwise_not(int.bitwise_shift_left(1, index)),
        ),
        worn:,
      )
  }
}

/// The probes the bag the server gave holds for the picks, each with the worn slot the client's
/// AutoEquip names for it, and for each pick the bag lacks, why. A kind the picker found
/// nothing of keeps its reason.
pub fn probes_in(
  picks picks: List(Result(Pick, Missing)),
  items items: List(SharedItem),
) -> List(Result(Probe, Missing)) {
  let worn =
    list.filter(items, fn(item) { item.location == equip_checks.worn_location })
    |> list.map(fn(item) { item.bag_index })
  list.map(picks, fn(planned) {
    use pick <- result.try(planned)
    let held =
      list.filter(items, fn(item) {
        item.location == equip_checks.bag_location
        && item.item_id == pick.item2_id
      })
      |> list.sort(fn(a, b) { int.compare(a.bag_index, b.bag_index) })
    case held {
      [item, ..] ->
        Ok(Probe(
          kind: pick.kind,
          item2_id: pick.item2_id,
          item_guid: item.item_guid,
          from: ItemPlace(
            location: equip_checks.bag_location,
            bag_index: item.bag_index,
          ),
          to: ItemPlace(
            location: equip_checks.worn_location,
            bag_index: destination(slot_flags: pick.slot_flags, worn:),
          ),
        ))
      [] ->
        Error(Missing(
          kind: pick.kind,
          reason: "the bag the server gave holds no item "
            <> int.to_string(pick.item2_id),
        ))
    }
  })
}
