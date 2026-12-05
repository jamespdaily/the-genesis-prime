//// The settles the tests of the quest rule run over a quest: the player's work done, then
//// `objective.settle` over the tables and the server's sets of scripts.

import genesis_prime/character/quest/objective.{type Advanced}
import genesis_prime/character/quest/quest_log
import genesis_prime/data/kind/objective_kind
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/tradeskill_schematic2
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/store/store.{type HeldItem, HeldItem}
import genesis_prime/shared/quest/quest_row
import genesis_prime/shared/quest/quest_view
import gleam/int
import gleam/list
import gleam/option
import gleam/result
import gleam/set.{type Set}
import shared/creature/spawn_support
import support/quest_support

/// The time the settles run at: 2025-04-24 20:26:40 UTC in Unix milliseconds, the entry
/// time of the connection tests (`world_entry_support.filetime`).
pub const settled_at_ms = 1_745_526_400_000

/// The settle of the log with the player at `place` and these sets of scripts: the place
/// scripts (`arrivals`), the kill and click scripts (`rows`) and the objectives the server
/// holds open (`held`).
pub fn settled(
  log log: quest_log.QuestLog,
  tables tables: table_store.Tables,
  items items: List(HeldItem),
  place place: Place,
  arrivals arrivals: Set(Int),
  rows rows: objective.ScriptRows,
  held held: Set(Int),
) -> Advanced {
  objective.settle(
    log:,
    tables:,
    items:,
    zones: [],
    place:,
    standing: fn() { [] },
    now_ms: 0,
    numbers: spawn_support.numbers,
    arrival_objectives: arrivals,
    held_objectives: held,
    unix_ms: settled_at_ms,
    scripts: rows,
  )
}

/// The indexes of the `scripts` the settles complete: settles with the player's work
/// done, again with the scripts the last settle completed and the objectives they opened
/// done, while a settle completes a script not completed before: a script the client keeps
/// closed behind an objective is completed by a later settle (`0x140553790`). A script is
/// complete when the settled log holds its done bit, which a count-0 script has with no
/// progress sent. The `held` objective ids are the scripts the settle leaves open.
pub fn sent_over_settles(
  tables tables: table_store.Tables,
  quest quest: quest_row.Quest,
  scripts scripts: List(Int),
  place place: Place,
  arrivals arrivals: Set(Int),
  rows rows: objective.ScriptRows,
  held held: List(Int),
  done_mask done_mask: Int,
  sent sent: List(Int),
) -> List(Int) {
  let log = player_done(tables:, quest:, scripts:, done_mask:)
  let settled =
    settled(
      log:,
      tables:,
      items: held_for(tables:, quest:),
      place:,
      arrivals:,
      rows:,
      held: set.from_list(held),
    ).log
  let done =
    list.index_map(quest.objectives, fn(_, index) { index })
    |> list.filter(quest_view.objective_done(
      view: quest_log.view(log: settled),
      quest:,
      index: _,
    ))
  let completed =
    list.filter(done, fn(index) {
      list.contains(scripts, index)
      && !quest_view.objective_done(
        view: quest_log.view(log: log),
        quest:,
        index:,
      )
    })
  let new_scripts =
    list.filter(completed, fn(index) { !list.contains(sent, index) })
  let sent = list.append(sent, new_scripts)
  case new_scripts {
    [] -> sent
    _ ->
      sent_over_settles(
        tables:,
        quest:,
        scripts:,
        place:,
        arrivals:,
        rows:,
        held:,
        done_mask: list.fold(done, 0, fn(mask, index) {
          int.bitwise_or(mask, int.bitwise_shift_left(1, index))
        }),
        sent:,
      )
  }
}

/// The items a player who did the quest's collect (type 4) and make (type 33) objectives
/// holds: each objective's item, in its count, in the bags. The rule counts these
/// objectives from the held items at every settle, so the done bits mean nothing without
/// them.
pub fn held_for(
  tables tables: table_store.Tables,
  quest quest: quest_row.Quest,
) -> List(HeldItem) {
  list.filter_map(quest.objectives, fn(objective) {
    let item2_id = case
      objective_kind.collected_item(objective.kind),
      objective_kind.output_schematic(objective.kind)
    {
      Ok(item2_id), _ -> Ok(item2_id)
      Error(Nil), Ok(#(schematic_id, _)) ->
        tradeskill_schematic2.get(tables:, id: schematic_id)
        |> result.map(tradeskill_schematic2.item2_id_output)
      Error(Nil), Error(Nil) -> Error(Nil)
    }
    use item2_id <- result.map(item2_id)
    HeldItem(
      item_guid: objective.objective_id,
      item2_id:,
      location: 1,
      bag_index: 0,
      stack_count: objective.count,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: option.None,
      ),
    )
  })
}

/// The log of a quest in which every required objective that is open and not one of the
/// `scripts` is done, again until none is open.
pub fn player_done(
  tables tables: table_store.Tables,
  quest quest: quest_row.Quest,
  scripts scripts: List(Int),
  done_mask done_mask: Int,
) -> quest_log.QuestLog {
  let assert Ok(log) =
    quest_log.from_rows(
      rows: [
        quest_support.active(
          quest_id: quest.id,
          state: 1,
          placeholder: 0,
          tracked: False,
          done_mask:,
          progress: list.map(quest.objectives, fn(_) { 0 }),
        ),
      ],
      tables:,
    )
    as "the saved row is one the client takes"
  let next =
    quest_log.open_objectives(log:, quest:)
    |> list.filter(fn(open) {
      let #(index, objective) = open
      !list.contains(scripts, index)
      && int.bitwise_and(objective.flags, quest_row.optional_flag) == 0
    })
  case next {
    [] -> log
    _ ->
      player_done(
        tables:,
        quest:,
        scripts:,
        done_mask: list.fold(next, done_mask, fn(mask, open) {
          int.bitwise_or(mask, int.bitwise_shift_left(1, open.0))
        }),
      )
  }
}
