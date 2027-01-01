//// The unit's side of a Soldier event: a press at a starter names the event to the map, and
//// the map's news becomes the client's messages and, for a win, the quest goal's advance.
////
//// ```
//// use of a starter, its goal open ─▶ map
//// map news ─▶ 0x67b, 0x679, 0x67f, 0x67c ; a win ─▶ the goal's advance
//// ```

import genesis_prime/data/kind/objective_kind
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/soldier_event_death.{SoldierEventDeath}
import genesis_prime/data/message/soldier_event_end.{SoldierEventEnd}
import genesis_prime/data/message/soldier_event_next_wave.{SoldierEventNextWave}
import genesis_prime/data/message/soldier_event_result.{Success}
import genesis_prime/data/message/soldier_event_status.{SoldierEventStatus}
import genesis_prime/data/message/soldier_event_unit.{SoldierEventUnit}
import genesis_prime/data/table/id.{
  type Creature2Id, type PathSoldierEventId, PathSoldierEventId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/soldier_event
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/map/message.{
  type SoldierNews, SoldierDeath, SoldierEnded, SoldierNextWave, SoldierPressed,
  SoldierStatus,
}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/quest/objective_advance.{type Advance, Advance}
import genesis_prime/shared/quest/quest_row.{type Quest}
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import gleam/bool
import gleam/list

/// The tell of a press at the unit `target`, whose spawn is `starter`: for each event it
/// starts whose goal the press finds open. A goal that asks for a use of this very creature
/// counts as done, since the character has not heard of this use yet.
pub fn pressed(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  target target: target_group.Unit,
  starter starter: SpawnId,
) -> List(Out) {
  use <- bool.guard(
    when: !soldier_event.is_starter(tables:, creature_id: target.creature_id),
    return: [],
  )
  let view = entered.copies.quests.view
  use quest_id <- list.flat_map(quest_view.active_ids(view:))
  let quest =
    quest_view.as_logged(view:, quest: quest_view.quest_of(tables:, quest_id:))
  use #(event_id, index) <- list.filter_map(event_goals(quest:))
  case
    soldier_event.of_event(tables:, event_id:),
    press_opens(view:, quest:, index:, creature_id: target.creature_id)
  {
    Ok(event), True if event.starter == target.creature_id ->
      Ok(
        unit_tell.to_the_map(told: SoldierPressed(
          from: entered.address,
          event_id:,
          starter:,
        )),
      )
    _, _ -> Error(Nil)
  }
}

/// The player's frames for the map's news, and on a win the advance of its goals.
pub fn told(
  entered entered: unit_state.State,
  tables tables: table_store.Tables,
  news news: SoldierNews,
) -> #(List(Out), List(Advance)) {
  let advances = case news {
    SoldierEnded(event_id:, result: Success) ->
      won(view: entered.copies.quests.view, tables:, event_id:)
    SoldierEnded(..)
    | SoldierStatus(..)
    | SoldierNextWave(..)
    | SoldierDeath(..) -> []
  }
  #([out.Write(frame_of(news:))], advances)
}

/// The goals of the quest that an event's win does, each as its event and index.
fn event_goals(quest quest: Quest) -> List(#(PathSoldierEventId, Int)) {
  list.index_map(quest.objectives, fn(objective, index) {
    #(objective_kind.soldier_event(objective.kind), index)
  })
  |> list.filter_map(fn(pair) {
    case pair {
      #(Ok(event_id), index) -> Ok(#(event_id, index))
      #(Error(Nil), _) -> Error(Nil)
    }
  })
}

/// Whether the goal at `index` is open once the press of the creature has counted.
fn press_opens(
  view view: QuestView,
  quest quest: Quest,
  index index: Int,
  creature_id creature_id: Creature2Id,
) -> Bool {
  let done = fn(at) {
    quest_view.objective_done(view:, quest:, index: at)
    || case list.drop(quest.objectives, at) {
      [objective, ..] ->
        objective_kind.used_creature(objective.kind) == Ok(creature_id)
      [] -> False
    }
  }
  !quest_view.objective_done(view:, quest:, index:)
  && quest_row.reachable_when(quest:, index:, done:)
}

/// The advance of every open goal of the player's quests that the event's win does.
fn won(
  view view: QuestView,
  tables tables: table_store.Tables,
  event_id event_id: PathSoldierEventId,
) -> List(Advance) {
  use quest_id <- list.flat_map(quest_view.active_ids(view:))
  let quest = quest_view.quest_of(tables:, quest_id:)
  use #(objective_index, objective) <- list.filter_map(
    quest_view.open_objectives(view:, quest:),
  )
  case objective_kind.soldier_event(objective.kind) == Ok(event_id) {
    True -> Ok(Advance(quest_id:, objective_index:, amount: 1))
    False -> Error(Nil)
  }
}

/// The client's message of the news.
fn frame_of(news news: SoldierNews) -> Frame {
  case news {
    SoldierStatus(
      event_id: PathSoldierEventId(event_id),
      event_unit_id:,
      mode:,
      wave_index:,
      boss:,
      stage_ms:,
      since_start_ms:,
      units:,
    ) ->
      Frame(
        message_id: soldier_event_status.message_id,
        body: bit_stream.must(
          SoldierEventStatus(
            event_id:,
            // A listed unit of value 0 is one to defend, whose health the client shows. A
            // holdout lists none, and no Defend event has a greatest health to show
            // (opcode.0x67b.health_and_units).
            units: list.map(units, SoldierEventUnit(_, value: 0)),
            event_unit_id:,
            boss: connection_frames.bit(boss),
            mode:,
            stage_ms:,
            wave_index:,
            defend_health_max: 0,
            auxiliary_health_max: 0,
            since_start_ms:,
          ),
          soldier_event_status.encode,
        ),
      )
    SoldierNextWave(event_id: PathSoldierEventId(event_id), wave_index:, boss:) ->
      Frame(
        message_id: soldier_event_next_wave.message_id,
        body: bit_stream.must(
          SoldierEventNextWave(
            event_id:,
            wave_index:,
            boss: connection_frames.bit(boss),
          ),
          soldier_event_next_wave.encode,
        ),
      )
    SoldierDeath(event_id: PathSoldierEventId(event_id)) ->
      Frame(
        message_id: soldier_event_death.message_id,
        body: bit_stream.must(
          SoldierEventDeath(event_id:),
          soldier_event_death.encode,
        ),
      )
    SoldierEnded(event_id: PathSoldierEventId(event_id), result:) ->
      Frame(
        message_id: soldier_event_end.message_id,
        body: bit_stream.must(
          SoldierEventEnd(event_id:, result:),
          soldier_event_end.encode,
        ),
      )
  }
}
