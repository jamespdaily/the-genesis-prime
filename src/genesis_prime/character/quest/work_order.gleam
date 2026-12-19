//// The type 38 row a Work Order quest's crafting slot is given.
////
//// A Work Order quest is a daily quest from a Work Order Board whose only objective is the
//// placeholder slot (QuestObjective type 31). The client has no picker (`QuestObjective.type.31`):
//// the row the slot takes is the server's choice, and it is sent in the quest's state message
//// and login entry, which the client takes into the slot whatever the row is.
////
//// The join (`QuestObjective.type.38.place_link`, `Quest2Reward.quest2RewardTypeId.4.work_order_tier`):
//// the quest's one TradeSkillXp reward names a TradeskillTier (a tradeskill and a tier); the
//// kind word of the quest's title (Training, Prototype, Capstone, Complex, Datascape, Genetic) and
//// those two pick the TradeskillSchematic2 rows whose name has the word; the rows are the type 38
//// rows of those schematics whose text links the place the quest's text links.
////
//// Marked guesses: the quest's text does not say which armor piece, so among the rows that match the
//// server takes the lowest row id; and the row's count of its schematic's output item achieves the slot
//// (the held-item rule of `objective`). The server does not use type 31's own data, which no client
//// code reads. A quest the join gives no row is refused at accept.

import envoy
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/language_file
import genesis_prime/data/table/id.{TradeskillTierId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/quest2.{type Quest2}
import genesis_prime/data/table/quest2_reward
import genesis_prime/data/table/quest_objective.{type QuestObjective}
import genesis_prime/data/table/tradeskill_schematic2.{type TradeskillSchematic2}
import genesis_prime/data/table/tradeskill_tier
import genesis_prime/shared/quest/quest_row
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string

/// Why the client's texts cannot be read.
pub type Failure {
  /// GENESIS_CLIENT_FILES_DIR is not set.
  FolderNotSet
  /// The text file is missing or the client's reader refuses it.
  File(failure: language_file.ReadFailure)
  /// The client's reader refuses the text of this id.
  Text(text_id: Int, refusal: language_file.Refusal)
}

/// The client's texts by id: the texts of the ids asked for that the client has, or why the
/// client's text file cannot be read.
pub type Texts =
  fn(List(Int)) -> Result(Dict(Int, String), Failure)

/// The row of each slot quest that has one, and the slot quests that have none.
pub opaque type Index {
  Index(rows: Dict(Int, Int), refused: List(Int))
}

const index_key: table_store.DerivedKey(Index) =
  table_store.DerivedKey("WorkOrderRows")

const kind_words = [
  "Training", "Prototype", "Capstone", "Complex", "Datascape", "Genetic",
]

/// The type 38 rows of the schematics a quest's tier and tradeskill name, each with its schematic.
type Candidates =
  List(#(QuestObjective, TradeskillSchematic2))

/// The index, built once at the tables' load. The client's texts are read only when a slot quest
/// has rows its tables name, so a load of tables with none never opens the text file.
pub fn derivation(texts texts: Texts) -> table_store.Derivation {
  table_store.derivation(key: index_key, build: fn(tables) {
    let slots = slot_quests(tables:)
    let schematic_rows = schematic_rows(tables:)
    let rewards = tradeskill_rewards(tables:)
    let candidates =
      list.map(slots, fn(quest) {
        candidates(tables:, quest:, rewards:, schematic_rows:)
      })
    let wanted =
      list.zip(slots, candidates)
      |> list.flat_map(fn(pair) { text_ids(quest: pair.0, candidates: pair.1) })
    use found <- result.try(case wanted {
      [] -> Ok(dict.new())
      _ ->
        texts(list.unique(wanted))
        |> result.map_error(describe)
    })
    let picks =
      list.zip(slots, candidates)
      |> list.map(fn(pair) {
        #(pair.0.id, pick(found:, quest: pair.0, candidates: pair.1))
      })
    Ok(Index(
      rows: list.filter_map(picks, fn(pick) {
        result.map(pick.1, fn(row) { #(pick.0, row) })
      })
        |> dict.from_list,
      refused: list.filter_map(picks, fn(pick) {
        case pick.1 {
          Ok(_) -> Error(Nil)
          Error(Nil) -> Ok(pick.0)
        }
      }),
    ))
  })
}

fn describe(failure: Failure) -> String {
  case failure {
    FolderNotSet ->
      "GENESIS_CLIENT_FILES_DIR is not set; the work order rows are joined by the texts of en-US.bin in the folder it names"
    File(failure:) -> language_file.describe_failure(failure:)
    Text(text_id:, refusal:) ->
      "text "
      <> int.to_string(text_id)
      <> ": "
      <> language_file.describe(refusal:)
  }
}

/// The texts of the client's text file, in the folder GENESIS_CLIENT_FILES_DIR names.
pub fn client_texts(ids: List(Int)) -> Result(Dict(Int, String), Failure) {
  use folder <- result.try(
    envoy.get("GENESIS_CLIENT_FILES_DIR") |> result.replace_error(FolderNotSet),
  )
  use file <- result.try(
    language_file.read_file(file: folder <> "/en-US.bin")
    |> result.map_error(File),
  )
  list.try_fold(ids, dict.new(), fn(found, text_id) {
    case language_file.text(file:, text_id:) {
      Ok(Some(text)) -> Ok(dict.insert(found, text_id, text))
      Ok(None) -> Ok(found)
      Error(refusal) -> Error(Text(text_id:, refusal:))
    }
  })
}

/// The quests with a type 31 objective, in id order.
fn slot_quests(tables tables: table_store.Tables) -> List(Quest2) {
  list.filter(quest2.all(tables), fn(quest) {
    list.any(quest_row.objective_ids(quest:), fn(objective_id) {
      case quest_objective.get(tables:, id: id.QuestObjectiveId(objective_id)) {
        Ok(row) ->
          objective_kind.kind_of(type_number: row.type_, data: row.data)
          == objective_kind.Placeholder
        Error(Nil) -> False
      }
    })
  })
}

/// The type 38 rows, in id order, each with the schematic its data names.
fn schematic_rows(
  tables tables: table_store.Tables,
) -> List(#(QuestObjective, TradeskillSchematic2)) {
  list.filter_map(quest_objective.all(tables), fn(row) {
    use schematic_id <- result.try(
      objective_kind.obtained_schematic(objective_kind.kind_of(
        type_number: row.type_,
        data: row.data,
      )),
    )
    tradeskill_schematic2.get(tables:, id: schematic_id)
    |> result.map(fn(schematic) { #(row, schematic) })
  })
}

/// The objects of the TradeSkillXp rewards (Quest2Reward type 4) of each quest.
fn tradeskill_rewards(
  tables tables: table_store.Tables,
) -> Dict(Int, List(Int)) {
  list.fold(quest2_reward.all(tables), dict.new(), fn(rewards, reward) {
    case reward.quest2_reward_type_id {
      4 ->
        dict.upsert(rewards, reward.quest2_id, fn(objects) {
          [reward.object_id, ..option.unwrap(objects, [])]
        })
      _ -> rewards
    }
  })
}

/// The type 38 rows of the schematics of the tradeskill and tier of the quest's one TradeSkillXp
/// reward, whose object is a TradeskillTier; none for a quest with no such reward or with two.
fn candidates(
  tables tables: table_store.Tables,
  quest quest: Quest2,
  rewards rewards: Dict(Int, List(Int)),
  schematic_rows schematic_rows: Candidates,
) -> Candidates {
  case dict.get(rewards, quest.id) {
    Ok([tier_id]) ->
      case tradeskill_tier.get(tables:, id: TradeskillTierId(tier_id)) {
        Ok(tier) ->
          list.filter(schematic_rows, fn(pair) {
            pair.1.trade_skill_id == tier.trade_skill_id
            && pair.1.tier == tier.tier
          })
        Error(Nil) -> []
      }
    _ -> []
  }
}

/// The text ids the join reads for a quest that has rows: its title and text, and the name of each
/// schematic and the text of each row.
fn text_ids(
  quest quest: Quest2,
  candidates candidates: Candidates,
) -> List(Int) {
  case candidates {
    [] -> []
    _ -> [
      quest.localized_text_id_title,
      quest.localized_text_id_text,
      ..list.flat_map(candidates, fn(pair) {
        [pair.0.localized_text_id_full, pair.1.localized_text_id_name]
      })
    ]
  }
}

/// The lowest row id of the candidates whose schematic's name has the title's kind word, whose
/// text links the places the quest's text links (when that text links one place) and links the
/// schematic its data counts: a row whose text links another schematic is left out, as the player
/// is told to obtain one item and the slot counts another.
fn pick(
  found found: Dict(Int, String),
  quest quest: Quest2,
  candidates candidates: Candidates,
) -> Result(Int, Nil) {
  let text = fn(text_id) { dict.get(found, text_id) |> result.unwrap("") }
  let title = text(quest.localized_text_id_title)
  use kind <- result.try(
    list.find(kind_words, fn(word) { string.contains(title, word) }),
  )
  let places = links(text(quest.localized_text_id_text), "Location")
  use <- bool.guard(
    when: list.length(list.unique(places)) != 1,
    return: Error(Nil),
  )
  list.find_map(candidates, fn(pair) {
    case
      string.contains(text(pair.1.localized_text_id_name), kind)
      && links(text(pair.0.localized_text_id_full), "Location") == places
      && links(text(pair.0.localized_text_id_full), "Schematic") == [pair.1.id]
    {
      True -> Ok(pair.0.id)
      False -> Error(Nil)
    }
  })
}

/// The ids the text links as `kind` (`<text Link="Location:N">`, `<text Link="Schematic:N">`), in
/// the order they occur.
fn links(text: String, kind: String) -> List(Int) {
  case string.split(text, "Link=\"" <> kind <> ":") {
    [] -> []
    [_, ..after] ->
      list.filter_map(after, fn(part) {
        let digits =
          string.to_graphemes(part)
          |> list.take_while(fn(grapheme) { result.is_ok(int.parse(grapheme)) })
        case string.drop_start(part, list.length(digits)), digits {
          "\"" <> _, [_, ..] -> int.parse(string.concat(digits))
          _, _ -> Error(Nil)
        }
      })
  }
}

/// The type 38 row the slot of this quest takes, or `Error(Nil)` for a quest the join gives
/// no row.
pub fn row(
  tables tables: table_store.Tables,
  quest_id quest_id: Int,
) -> Result(Int, Nil) {
  let Index(rows:, ..) = table_store.derived(tables:, key: index_key)
  dict.get(rows, quest_id)
}

/// The quest ids of the slot quests that have no row, in id order.
pub fn refused(tables tables: table_store.Tables) -> List(Int) {
  let Index(refused:, ..) = table_store.derived(tables:, key: index_key)
  refused
}
