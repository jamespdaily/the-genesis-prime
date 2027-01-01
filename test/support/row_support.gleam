//// What the tests of one row's run (`bots/row_rule`, `bots/row_run`) share: the Exile Warrior
//// row, the frames that show its whole route, the quests a bot sets aside, a play's end, and
//// the measure that the public functions of `bots/bot_measure` build from frames given whole.

import bots/aside_kind
import bots/bot_measure.{
  type Measured, Entered, Landed, Measured, ObjectiveCredited, QuestTold,
}
import bots/quest_plan.{type Aside, Aside}
import bots/route_bot/stops
import bots/row_run.{type Hooks, Hooks}
import bots/tutorial_bot
import genesis_prime/data/message/enter_world.{EnterWorld}
import genesis_prime/data/table/character_creation as creation_table
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/chat/chat_channel
import gleam/erlang/process
import gleam/list
import gleam/option.{type Option, None, Some}
import support/already_there
import support/fixture_tables
import support/quest_plan_support

/// The Exile Warrior row; its creation id plays no part in a row's run.
pub fn warrior_exile() -> bot_measure.Row {
  bot_measure.Row(
    key: "Warrior Exile",
    creation_id: 1,
    class_id: 1,
    faction_id: bot_measure.exile_faction,
  )
}

/// A 0x00AD that puts the player in this world, as the client's reader reads it.
pub fn landing(world_id world_id: Int) -> Frame {
  let assert Ok(body) =
    enter_world.encode(EnterWorld(
      world_id:,
      position_x: 0,
      position_y: 0,
      position_z: 0,
      unread_5: 0,
      unread_6: 0,
    ))
    as "a 0x00AD of these values encodes"
  Frame(message_id: 0x00AD, body:)
}

/// The frames that show every checkpoint of the faction's route, in the order of the route,
/// after the entry's own 0x00AD.
pub fn route_frames(faction_id faction_id: Int) -> List(Frame) {
  [
    landing(world_id: 1),
    ..list.flat_map(bot_measure.route(faction_id:), fn(checkpoint) {
      case checkpoint {
        Entered ->
          list.map(chat_channel.joined(), fn(_) {
            Frame(message_id: 0x01BC, body: <<>>)
          })
        QuestTold(quest_id:, state:) -> [
          quest_plan_support.told(quest: quest_id, state:),
        ]
        ObjectiveCredited(quest_id:, objective_index:) -> [
          quest_plan_support.credited(
            quest: quest_id,
            slot: objective_index,
            progress: 1,
          ),
        ]
        Landed(world_id:) -> [landing(world_id:)]
      }
    })
  ]
}

/// A quest set aside, for the aside lists of a row.
pub fn aside(
  quest_id quest_id: Int,
  slot slot: Option(Int),
  reason reason: String,
) -> Aside {
  Aside(quest_id:, slot:, kind: aside_kind.UnhandledObjective, reason:)
}

/// The two quests a row's tests set aside.
pub fn two_aside() -> List(Aside) {
  [
    aside(quest_id: 3667, slot: Some(0), reason: "no creature gives the quest"),
    aside(quest_id: 3480, slot: None, reason: "stuck after the landing"),
  ]
}

/// A play that ended with these frames, stop and quests set aside.
pub fn played(
  frames frames: List(Frame),
  stopped stopped: Option(stops.Stop),
  aside aside: List(Aside),
) -> tutorial_bot.Played {
  tutorial_bot.Played(
    frames:,
    stopped:,
    aside:,
    refusals: Ok(quest_plan.no_refusals),
  )
}

/// The measure of a row that the public functions give for the frames given whole, with no
/// quest stood in: the way `game_wire_quest_test` builds it from a `Played`. The ending is the
/// stop given, or finished for a run that reached the route's last checkpoint.
pub fn measured_whole(
  row row: bot_measure.Row,
  frames frames: List(Frame),
  stopped stopped: Option(String),
  aside aside: List(Aside),
) -> Measured {
  let reached = bot_measure.reached(faction_id: row.faction_id, frames:)
  let assert Ok(ended) =
    bot_measure.ended(faction_id: row.faction_id, reached:, stopped:)
    as "a stop was given or the frames reach the route's last checkpoint"
  let finishes =
    bot_measure.finished_after_landing(frames:, stood_in: fn(_) { False })
  Measured(
    key: row.key,
    route: bot_measure.route_name(faction_id: row.faction_id),
    reached:,
    ended:,
    level: bot_measure.level_reached(frames:),
    last_quest: bot_measure.last_quest(frames:),
    after_landing: finishes.played,
    stood_in: finishes.stood_in,
    set_aside: aside,
  )
}

/// Hooks whose clock stands at 0 and whose receive ignores its bound and waits for the
/// worker's own messages, so no test waits for a time. `first` runs once, before the first
/// receive.
pub fn waiting_hooks(first first: fn() -> Nil) -> Hooks {
  let once = process.new_subject()
  process.send(once, Nil)
  Hooks(now_ms: fn() { 0 }, receive: fn(selector, _wait) {
    case
      already_there.look(
        from: once,
        because: "this process sent the one turn to itself",
      )
    {
      Ok(Nil) -> first()
      Error(Nil) -> Nil
    }
    Ok(process.selector_receive_forever(selector))
  })
}

/// The twelve rows the fixture's `CharacterCreation` rows give.
pub fn fixture_rows() -> List(bot_measure.Row) {
  bot_measure.rows(creations: creation_table.all(fixture_tables.shared()))
}

/// The fixture's row of this key.
pub fn row_named(key key: String) -> bot_measure.Row {
  let assert Ok(row) = list.find(fixture_rows(), fn(row) { row.key == key })
    as "the fixture holds a row of this key"
  row
}
