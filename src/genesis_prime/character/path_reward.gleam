//// What a path's levels, missions and finished episodes give a character: a pure rule over its
//// path experience, its mission rows, its titles and the PathReward rows already given.
////
//// ```text
//// levels reached on each path ─┐
//// completed missions ──────────┼─▶ PathReward rows ─▶ prerequisite ─▶ items not yet given
//// finished episodes ───────────┘                                      titles not yet owned
//// completed bounties ─▶ PathSettlerSheriff's title ──────────────────▶ titles not yet owned
//// ```
////
//// What is owed is worked out and never stored. A title is given once because the character
//// owns it; an item once because the store holds a ledger row for its PathReward row.
////
//// - **An episode is finished** when every mission the client lists of it for the character's
////   side is completed.
//// - **One item a row**: `count` is 0 in all 302 rows; giving one is this project's guess.

import genesis_prime/character/item/item_placement
import genesis_prime/character/path_gain
import genesis_prime/character/title_grant
import genesis_prime/data/gap
import genesis_prime/data/kind/path_mission_kind
import genesis_prime/data/kind/path_reward_kind
import genesis_prime/data/table/id.{
  Item2Id, PathEpisodeId, PathLevelId, PathMissionId, PathSettlerSheriffId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/path_episode
import genesis_prime/data/table/path_level
import genesis_prime/data/table/path_mission
import genesis_prime/data/table/path_reward.{type PathReward}
import genesis_prime/data/table/path_settler_sheriff
import genesis_prime/platform/store/store.{
  type HeldItem, type HeldPathMission, type HeldTitle, type PathExperience,
}
import genesis_prime/shared/player/path_log
import gleam/bool
import gleam/list
import gleam/result
import gleam/set.{type Set}

/// One item a PathReward row gives.
pub type ItemReward {
  ItemReward(path_reward_id: Int, item2_id: Int)
}

/// What is owed: titles by CharacterTitle id, items by PathReward row.
pub type Due {
  Due(titles: List(Int), items: List(ItemReward))
}

/// Whether the character has something to work out.
pub type Waiting {
  Looked
  ToLook
  /// An item was owed and none of those owed had room in these items.
  NoRoom(items: List(HeldItem))
}

/// The item rows already given, what is left to work out, and whether the full bags were told.
pub type Owing {
  Owing(paid: Set(Int), waiting: Waiting, told_full: Bool)
}

/// How a row is paid.
pub type Payment {
  Pays(item: Result(Int, Nil))
  NamesNoRow
  SpellOnly
  ScanBotOnly
  QuestOnly
  Empty
}

/// The state of a character whose item rows `paid` are given, with all the rest to look at.
pub fn starting(paid paid: List(Int)) -> Owing {
  Owing(paid: set.from_list(paid), waiting: ToLook, told_full: False)
}

/// Whether there is something to work out for a character that holds `items`.
pub fn looks(owing owing: Owing, items items: List(HeldItem)) -> Bool {
  case owing.waiting {
    Looked -> False
    ToLook -> True
    NoRoom(items: held) -> held != items
  }
}

/// There may be something new to give: experience, a completed mission.
pub fn to_look(owing owing: Owing) -> Owing {
  Owing(..owing, waiting: ToLook)
}

/// What there was to look at has been.
pub fn looked(owing owing: Owing) -> Owing {
  Owing(..owing, waiting: Looked)
}

/// The item of the row is given; there may be more.
pub fn paid(owing owing: Owing, path_reward_id path_reward_id: Int) -> Owing {
  to_look(Owing(..owing, paid: set.insert(owing.paid, path_reward_id)))
}

/// An owed item has room, so full bags are told again when they next are.
pub fn offered(owing owing: Owing) -> Owing {
  Owing(..owing, told_full: False)
}

/// No owed item has room among `items`: they are tried again when what the character holds
/// changes. The `Bool` is true when the client has not been told the bags are full.
pub fn full(owing owing: Owing, items items: List(HeldItem)) -> #(Owing, Bool) {
  #(Owing(..owing, waiting: NoRoom(items:), told_full: True), !owing.told_full)
}

/// The first of the owed items that has a place among `items`, with where it goes, or why none
/// of them has one. No item after the one found is placed.
pub fn first_fit(
  tables tables: table_store.Tables,
  rewards rewards: List(ItemReward),
  items items: List(HeldItem),
  size size: Int,
  unix_ms unix_ms: Int,
) -> Result(
  #(ItemReward, store.Placed),
  List(#(ItemReward, item_placement.Failure)),
) {
  case rewards {
    [] -> Error([])
    [reward, ..rest] ->
      case
        item_placement.place(
          tables:,
          items:,
          size:,
          item2_id: Item2Id(reward.item2_id),
          amount: 1,
          item_flags: 0,
          unix_ms:,
        )
      {
        Ok(#(placed, _)) -> Ok(#(reward, placed))
        Error(failure) ->
          first_fit(tables:, rewards: rest, items:, size:, unix_ms:)
          |> result.map_error(list.prepend(_, #(reward, failure)))
      }
  }
}

/// What the character is owed and has not been given.
pub fn due(
  tables tables: table_store.Tables,
  experience experience: PathExperience,
  rows rows: List(HeldPathMission),
  faction faction: Int,
  paid paid: Set(Int),
  owned owned: List(HeldTitle),
  holds holds: fn(Int) -> Bool,
) -> Due {
  let missions =
    list.filter_map(rows, fn(row) {
      case row.completed {
        True -> Ok(row.path_mission_id)
        False -> Error(Nil)
      }
    })
    |> set.from_list
  let levels = reached_levels(tables:, experience:)
  let episodes = finished_episodes(tables:, faction:, missions:)
  let earned =
    path_reward.all(tables)
    |> list.filter(fn(row) {
      let among = case path_reward_kind.of_reward(row) {
        path_reward_kind.LevelReached -> levels
        path_reward_kind.MissionCompleted -> missions
        path_reward_kind.EpisodeFinished -> episodes
        path_reward_kind.Unread(_) -> set.new()
      }
      set.contains(among, row.object_id)
      && { row.prerequisite_id == 0 || holds(row.prerequisite_id) }
    })
  let items =
    list.filter_map(earned, fn(row) {
      case row.item2_id > 0 && !set.contains(paid, row.id) {
        True -> Ok(ItemReward(path_reward_id: row.id, item2_id: row.item2_id))
        False -> Error(Nil)
      }
    })
  let titles =
    list.append(
      list.map(earned, fn(row) { row.character_title_id }),
      bounty_titles(tables:, missions:),
    )
    |> list.unique
    |> list.filter(fn(title_id) {
      title_id > 0
      && title_grant.decide(tables:, owned:, title_id:) == title_grant.Granted
    })
  Due(titles:, items:)
}

/// The PathLevel rows each of the four paths has reached.
fn reached_levels(
  tables tables: table_store.Tables,
  experience experience: PathExperience,
) -> Set(Int) {
  let levels =
    [
      experience.soldier,
      experience.settler,
      experience.scientist,
      experience.explorer,
    ]
    |> list.index_map(fn(total, path) {
      #(path, path_gain.level_of(tables:, path:, total:))
    })
  path_level.all(tables)
  |> list.filter_map(fn(row) {
    case list.key_find(levels, row.path_type_enum) {
      Ok(level) if row.path_level <= level -> Ok(row.id)
      _ -> Error(Nil)
    }
  })
  |> set.from_list
}

/// The episodes of the completed missions whose listed missions are all completed.
fn finished_episodes(
  tables tables: table_store.Tables,
  faction faction: Int,
  missions missions: Set(Int),
) -> Set(Int) {
  let path_episode_ids =
    set.to_list(missions)
    |> list.filter_map(fn(mission_id) {
      path_mission.get(tables:, id: PathMissionId(mission_id))
      |> result.map(fn(mission) { mission.path_episode_id })
    })
    |> set.from_list
  let #(done, unfinished) =
    path_log.listed_in(tables:, path_episode_ids:, faction:)
    |> list.partition(fn(mission) { set.contains(missions, mission.id) })
  let episodes_of = fn(listed: List(path_mission.PathMission)) {
    list.map(listed, fn(mission) { mission.path_episode_id }) |> set.from_list
  }
  set.difference(episodes_of(done), episodes_of(unfinished))
}

/// The titles of the completed bounties' PathSettlerSheriff rows.
fn bounty_titles(
  tables tables: table_store.Tables,
  missions missions: Set(Int),
) -> List(Int) {
  set.to_list(missions)
  |> list.filter_map(fn(mission_id) {
    use mission <- result.try(path_mission.get(
      tables:,
      id: PathMissionId(mission_id),
    ))
    use <- bool.guard(
      when: path_mission_kind.of_mission(mission) != path_mission_kind.Bounty,
      return: Error(Nil),
    )
    path_settler_sheriff.get(
      tables:,
      id: PathSettlerSheriffId(mission.object_id),
    )
    |> result.map(fn(sheriff) { sheriff.character_title_id_reward })
  })
}

/// How the row is paid, or why it is not.
pub fn payment(
  tables tables: table_store.Tables,
  row row: PathReward,
) -> Payment {
  let given = fn(value) {
    case value {
      0 -> Error(Nil)
      _ -> Ok(value)
    }
  }
  let item = given(row.item2_id)
  let title = given(row.character_title_id)
  let empty =
    row.item2_id == 0
    && row.character_title_id == 0
    && row.spell4_id == 0
    && row.quest2_id == 0
    && row.path_scientist_scan_bot_profile_id == 0
  use <- bool.guard(when: empty, return: Empty)
  use <- bool.guard(when: !names_a_row(tables:, row:), return: NamesNoRow)
  case item, title {
    Error(Nil), Error(Nil) ->
      case row.spell4_id > 0, row.quest2_id > 0 {
        True, _ -> SpellOnly
        False, True -> QuestOnly
        False, False -> ScanBotOnly
      }
    _, _ -> Pays(item:)
  }
}

fn names_a_row(tables tables: table_store.Tables, row row: PathReward) -> Bool {
  case path_reward_kind.of_reward(row) {
    path_reward_kind.LevelReached ->
      result.is_ok(path_level.get(tables:, id: PathLevelId(row.object_id)))
    path_reward_kind.MissionCompleted ->
      result.is_ok(path_mission.get(tables:, id: PathMissionId(row.object_id)))
    path_reward_kind.EpisodeFinished ->
      result.is_ok(path_episode.get(tables:, id: PathEpisodeId(row.object_id)))
    path_reward_kind.Unread(_) -> False
  }
}

/// What a path reward gives in the client that the server does not.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Path rewards",
      missing: "the spells the path rewards give, among them every level and mission reward that gives a spell alone",
    ),
    gap.Entry(
      area: "Path rewards",
      missing: "the Scientist's scanbot profiles and the one quest a path reward gives",
    ),
  ]
}
