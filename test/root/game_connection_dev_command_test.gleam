//// The development commands on the game connection (`genesis_prime/connection/dev_command`),
//// run as the pure rule it is: a line said on Say in, the frames and effects out. Expected
//// values come from these places.
//// - `opcode.0x1ac`: the client takes experience only by message, adding the first value to
////   its own; the source kind 1 is Cheat (`opcode.0x1ac.kind.1`). No message lowers it.
//// - `opcode.0x938`: stat 10 is the level. `opcode.0x169`: ability points, 0 for levels 1 to
////   9 (XpPerLevel.abilityPointsPerLevel).
//// - XpPerLevel.minXpForLevel: level 3 from 1710, 4 from 2860, 9 from 17330.
//// - The rise's frames are those of a gain of any source: `experience_book_test` and
////   `experience_points_test`; the abilities a rise grants are their tests', not these.
//// - The line each command is answered with is the design's choice (a System line,
////   ChatChannel row 2).
//// - `opcode.0x35c.complete_unheld`, `0x1405fbdc0.state_3`: the client takes 0x35c state 3
////   for a quest with no log entry. Quest2 2910 holds a limit of 30000 ms; the tests' clock is
////   2025-04-24 20:26:40 UTC.
//// - A `!go` into another world is the leave and join of the Holocrypt's move: the old
////   map is asked to take the player out, the new world's map to take it in (`opcode.0xad`
////   names the world the client loads), and the entry burst has no 0x25E and no 0x35F
////   (`game_connection_departures`). WorldLocation2 8300 is in World 870, zone 1227, at the
////   float bits 0xc5f0a7c4, 0xc46b4091, 0xc424d2a8. WorldZone 1189 is in top zone 483 by
////   parentZoneId (1530, 495, 1215). The reply is the Design's choice (a System line).

import bots/game_client
import character/experience_support
import character/world_entry_support
import genesis_prime/character/character_ask
import genesis_prime/character/chat/dev_command
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/dev_command as connection_dev_command
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/client_control_granted.{ClientControlGranted}
import genesis_prime/data/message/disconnect_reason.{
  type DisconnectReason, AccountDisconnected, LostUserServer,
}
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/experience_gained.{ExperienceGained}
import genesis_prime/data/message/float32
import genesis_prime/data/message/path_experience
import genesis_prime/data/message/unit_position_command.{
  type UnitPositionCommand, UnitPositionCommand,
}
import genesis_prime/data/table/id.{AccountCurrencyTypeId, Item2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/socket/exchange.{AskGame, AskStore, FromStore} as connection_exchange
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type Event, type Outcome, CancelTimer, OwnEffect,
  OwnEvent, StoppedWaiting, TimerId,
}
import genesis_prime/platform/store/store.{Move, SavePlace}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/unit/exchange.{type Answer, type Request, AskMap, TellMap}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import root/game_connection_dev_command_support as dev_support
import shared/player/departures_support
import support/character_tables
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/item_builder
import support/place_support
import support/quest_support
import tools/owned_test

/// A Medic (class 4), level 3, holding 1800 experience: 90 past level 3's 1710.
fn medic() -> game_connection.State {
  dev_support.in_world_at(class_id: 4, level: 3, experience: 1800)
}

/// One raise: the line said, what the frames start and end with, the gain and
/// the levels written, the line answered and what the player holds afterwards.
type Raise {
  Raise(
    text: String,
    starts: List(Int),
    ends: List(Int),
    gain: Int,
    levels: List(Int),
    line: String,
    held: #(Int, Int),
    why: String,
  )
}

// Kept: `!level` and `!xp` are run by the host (`connection/dev_command`), and so are their frames and lines.
pub fn a_raise_writes_the_frames_of_an_experience_gain_and_the_level_rise_then_one_line_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      Raise(
        text: "!level 4",
        starts: [0x01C2, 0x01AC, 0x0938],
        ends: [0x01C8],
        gain: 1060,
        levels: [4],
        line: "level 4, experience 2860",
        held: #(4, 2860),
        why: "level 4 starts at 2860, 1060 above 1800",
      ),
      Raise(
        text: "!xp 2859",
        starts: [0x01C2, 0x01AC],
        ends: [0x01C8],
        gain: 1059,
        levels: [],
        line: "level 3, experience 2859",
        held: #(3, 2859),
        why: "2859 is one short of level 4: a gain and no level",
      ),
    ],
    fn(row) {
      let #(state, taken) = dev_support.said(state: medic(), text: row.text)
      let ids = support.written_ids(taken)
      assert list.take(ids, list.length(row.starts)) == row.starts as row.why
      assert list.drop(ids, list.length(ids) - list.length(row.ends))
        == row.ends
        as "the frames end with the player's line"
      assert experience_support.gains(taken:)
        == [
          ExperienceGained(
            experience: row.gain,
            rest_experience_used: 0,
            bonus_experience: 0,
            source_kind: 1,
            source_unit_id: 0,
          ),
        ]
        as row.why
      assert list.map(experience_support.level_writes(taken:), fn(written) {
          written.1
        })
        == row.levels
        as row.why
      assert support.system_lines(taken) == [row.line] as row.why
      let #(_, experience, level) = experience_support.camped(state:)
      assert #(level, experience) == row.held
        as "the player holds the level and experience reached"
    },
  )
}

// Kept: `!level` and `!xp` are run by the host (`connection/dev_command`), and so are their frames and lines.
pub fn a_lowering_or_an_equal_target_changes_nothing_and_says_so_in_one_system_line_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        "!level 2",
        "!level 2 would lower level 3; the client takes experience only upward: use a character at or below level 2",
        "a level below the held 3",
      ),
      #(
        "!xp 1500",
        "!xp 1500 would lower experience 1800; the client takes experience only upward: use a character at or below experience 1500",
        "an experience below the held 1800",
      ),
      #(
        "!xp 1800",
        "already at level 3, experience 1800",
        "the experience held",
      ),
      #(
        "!level 3",
        "already at level 3, experience 1800",
        "the level held, though 1800 is above its 1710",
      ),
    ],
    fn(row) {
      let #(state, taken) = dev_support.said(state: medic(), text: row.0)
      assert support.written_ids(taken) == [0x01C2, 0x01C8]
        as "opcode.0x1ac: no frame lowers the client's experience, so none is written"
      assert support.system_lines(taken) == [row.1] as row.2
      let #(_, experience, level) = experience_support.camped(state:)
      assert #(level, experience) == #(3, 1800) as "nothing changed"
    },
  )
}

/// The totals of the 0x1aa messages a step writes to the player's client, in order.
fn path_totals_written(taken taken: step.ConnectionStep(Request)) -> List(Int) {
  support.decoded(
    support.heard(taken, support.keyed()),
    path_experience.message_id,
    path_experience.decode,
  )
  |> list.map(fn(message) { message.total })
}

// A development command's own frames: the chat echo, then the frames of the command, then its line.
pub fn pathxp_writes_the_chat_echo_then_the_new_total_in_0x1aa_test() -> Nil {
  use <- owned_test.run(60_000)
  // The tests' player holds no path experience, on the Explorer path (3).
  let #(state, first) = dev_support.said(state: medic(), text: "!pathxp 270")
  assert support.written_ids(first) == [0x01C2, 0x01AA, 0x01C8]
    as "opcode.0x1aa: the chat echo, the one message that tells the client the new total (no 0x6bc, 0x1ac or 0x938 beside it), then the command's line"
  assert path_totals_written(taken: first) == [270]
    as "opcode.0x1aa: the new total, not the gain: 0 held plus 270"
  assert support.system_lines(first) == ["path experience 270, path level 4"]
    as "the line the design answers a gain with: the new total and the level it reaches (PathLevel row 99: level 4 from 270)"
  // Level 3 gives an item and level 2 a title, which the character asks the store for before
  // it takes the next line.
  let #(state, paid) =
    support.answer(
      state:,
      taken: first,
      outcome: step.Answer(
        FromStore(
          store.ForPathMissions(
            store.PathRewardPaid(made: [
              store.HeldItem(
                ..item_builder.held_item(),
                item_guid: 9001,
                item2_id: Item2Id(12_889),
              ),
            ]),
          ),
        ),
      ),
    )
  let #(state, _) =
    support.answer(
      state:,
      taken: paid,
      outcome: step.Answer(FromStore(store.ForTitles(store.TitleSaved))),
    )
  let #(_, second) = dev_support.said(state:, text: "!pathxp 270")
  assert path_totals_written(taken: second) == [540]
    as "the second line adds to the total the first left, 270 plus 270, and the client is sent that total"
  assert support.system_lines(second) == ["path experience 540, path level 5"]
    as "the line names the total the second gain made (PathLevel row 100: level 5 from 480)"
}

/// The tests' connection with the development commands on, holding `credits`, in the world.
fn holding(credits credits: Int) -> game_connection.State {
  support.entered_with_dev_commands(
    tables: character_tables.shared(),
    quests: [],
    items: [],
    credits:,
  )
}

// ---- !currency ----
//
// Expected values come from these places.
// - `opcode.0x919` and `opcode.0xdd.with_0x919`: a set writes the 0x919 total, and the 0xdd
//   gain only when the total is higher; the 0x1c8 line is the command's System line.
// - `character_currency` holds one row for each currency the player has: the connection
//   holds what the store's load gave (a missing row reads as 0) and the request names it.
// - The tests' player is account 7, character 42, epoch 1 (`game_connection_support`).

/// The Unix seconds of the tests' clock: the FILETIME 133,900,000,000,000,000 is
/// 2025-04-24 20:26:40 UTC.
const now_seconds = 1_745_526_400

const credits_800 = store.HeldCurrency(currency_type_id: 1, amount: 800)

/// The player holding these currencies after it said the line.
fn granting(
  currencies currencies: List(store.HeldCurrency),
  text text: String,
) -> #(game_connection.State, step.ConnectionStep(Request)) {
  dev_support.said(
    state: dev_support.in_world_holding_currencies(currencies:),
    text:,
  )
}

/// The step after the store answered the ask `taken` ended with.
fn answered(
  state state: game_connection.State,
  taken taken: step.ConnectionStep(Request),
  outcome outcome: Outcome(Answer),
) -> #(game_connection.State, step.ConnectionStep(Request)) {
  support.answer(state:, taken:, outcome:)
}

// Kept: the end of a connection on a lost ask, its save and its 0x036A, is the host's.
pub fn a_store_that_gives_no_answer_to_a_currency_ask_ends_the_connection_with_reason_8_and_saves_the_place_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(step.Answer(FromStore(store.Unavailable)), 1),
      #(step.NotRunning, 1),
      #(step.NoAnswerInTime, 1),
      #(step.EndedBeforeAnswer, 1),
      #(StoppedWaiting, 0),
    ],
    fn(row) {
      let #(outcome, errors) = row
      let #(state, taken) =
        granting(currencies: [credits_800], text: "!currency 1 5000")
      let #(state, answer) = answered(state:, taken:, outcome:)
      assert support.ask_request(answer)
        == support.save_asked(1, support.entry_place())
        as "one SavePlace ask, as in the world"
      let assert Some(ask) = rule_support.asked(answer)
      assert ask.deadline_ms == rule_support.now_ms + 4000
        as "the settings' ask deadline, not a stop's"
      assert list.length(rule_support.logs_of(
          step: answer,
          level: step.LogError,
        ))
        == errors
        as "an error line for a store that failed, none for a stop"
      assert support.written_ids(answer) == []
        as "no frame and no line: nothing says whether the total was set"
      let #(_, saved) =
        support.answer(state:, taken: answer, outcome: support.place_saved())
      assert support.disconnect(saved, support.keyed()) == LostUserServer
        as "the place saved, 0x036A reason 8"
    },
  )
}

// ---- !currency account ----
//
// The account form is the character's own ask too: the connection sends the character
// `AccountCurrencySet`, which asks the store for the total under the login's epoch and waits in
// `Granting` (`character_ask.Granting`, `dev_command.AccountGrant`).

/// The tests' player in the world as a session, for a connection rule that takes one.
fn session_in_world() -> connection_state.Session {
  support.session_in(status: connection_state.InWorld(
    holder: support.holder(),
    character: world_entry_support.a_character(),
    unit: support.the_unit(),
  ))
}

fn set_to_60() -> dev_command.Command {
  dev_command.SetAccountCurrency(
    account_currency_type_id: AccountCurrencyTypeId(9),
    total: 60,
  )
}

pub fn an_account_currency_line_tells_the_character_and_ends_a_player_not_in_the_world_test() -> Nil {
  use <- owned_test.run(60_000)
  let now = world_entry_support.now()
  // A player in the world: the line reaches the store as the account's total under the epoch
  // the connection holds, and nothing is written before the answer.
  let #(_, taken) =
    dev_support.said(
      state: dev_support.in_world_holding_currencies(currencies: []),
      text: "!currency account 9 60",
    )
  assert support.ask_request(taken)
    == dev_support.account_currency_asked(
      account_currency_type_id: 9,
      held: 0,
      after: 60,
    )
    as "the line asks the store to set account currency 9 to 60 while the connection holds 0"
  assert support.written_ids(taken) == [0x01C2]
    as "opcode.0x1c2: only the line's echo is written before the store answers, no 0x967 and no system line"
  // The command the line makes, run on a session in the world: the connection sends the
  // character `AccountCurrencySet(9, 60)`, asks what the character asks, and waits in `Granting`.
  let assert connection_exchange.Asking(session: waiting, ask:, ..) =
    connection_dev_command.run(
      session: session_in_world(),
      now:,
      written: [],
      command: set_to_60(),
    )
    as "a player in the world asks the store"
  let assert AskStore(store.Items(store.SetAccountCurrency(
    account_currency_type_id: 9,
    held: 0,
    after: 60,
    ..,
  ))) = ask.request
    as "the ask is the character's SetAccountCurrency"
  let assert connection_state.Waiting(
    on: connection_state.Asked(character:, ..),
    ..,
  ) = waiting.status
    as "the connection waits on the character's ask"
  assert character.asking
    == Some(
      character_ask.Granting(grant: dev_command.AccountGrant(
        account_currency_type_id: 9,
        held: 0,
      )),
    )
    as "the ask is a Granting of the account form, holding 0"
  // A player not in the world cannot have said the line: that is a bug, and it ends the
  // connection with one error line and no ask.
  let assert connection_exchange.Done(ended, effects) =
    connection_dev_command.run(
      session: support.session_in(status: connection_state.NotPlaying),
      now:,
      written: [],
      command: set_to_60(),
    )
    as "no player in the world ends the connection"
  assert list.contains(ended.to_link, link_message.Ended(notice: None))
    as "the connection tells the link it ended, with no notice to the client"
  assert list.filter_map(effects, fn(effect) {
      case effect {
        step.Log(line) if line.level == step.LogError -> Ok(line.text)
        _ -> Error(Nil)
      }
    })
    == ["!currency account was run while the player was not in the world"]
    as "one error line names the command"
}

// A `!go`: the placement the client takes as the server's move within a world
// (`opcode.0x83c`, `opcode.0x639`, `opcode.0x638`, `opcode.0x636`, `opcode.0x635`).

/// The tests' player, standing in World 3460 at the place of `world_character()`.
fn camp_player() -> game_connection.State {
  dev_support.in_world_as(
    character: support.world_character(),
    experience: None,
  )
}

/// A place in World 3460.
fn in_camp(zone zone: Int, x x: Float, y y: Float, z z: Float) -> Place {
  place_support.at(world_id: 3460, world_zone_id: zone, x:, y:, z:)
}

/// WorldLocation2 51615, Warfare Woods, in World 3460: its facing quaternion is
/// (0, 0xb157d016, 0, 1), a turn of 2 * asin(-3.1404900902032296e-9) about the vertical.
fn warfare_woods() -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id: 3460,
      world_zone_id: 5967,
      x: -50.53350067138672,
      y: -861.4010009765625,
      z: 307.8080139160156,
      facing: start_place.Facing(
        yaw: -6.280980180406459e-9,
        pitch: 0.0,
        roll: 0.0,
      ),
    )
    as "the row's world is not 0"
  place
}

/// The 32-bit float bits the client's position command carries for a place.
fn position_bits(place place: Place) -> UnitPositionCommand {
  UnitPositionCommand(
    x: float32.to_bits(start_place.x(place)),
    y: float32.to_bits(start_place.y(place)),
    z: float32.to_bits(start_place.z(place)),
    blends: 0,
  )
}

/// One `!go` in the player's world, with what the player sees of it.
type Placed {
  Placed(
    text: String,
    viewers: List(Int),
    fighter: Bool,
    place: Place,
    line: String,
    why: String,
  )
}

pub fn a_position_is_written_as_a_plain_decimal_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(
        -7700.0,
        "-7700.0",
        "a whole number that float.to_string writes as -7.7e3",
      ),
      #(100.0, "100.0", "a whole number it writes plainly"),
      #(20_000.0, "20000.0", "a whole number it writes as 2.0e4"),
      #(-7700.970703125, "-7700.970703125", "a fraction it writes plainly"),
      #(0.00001, "0.00001", "a fraction below one it writes as 1.0e-5"),
      #(-0.00000015, "-0.00000015", "a negative fraction it writes as -1.5e-7"),
      #(0.0, "0.0", "zero"),
    ],
    fn(row) {
      assert connection_dev_command.plain_decimal(value: row.0) == row.1
        as row.2
    },
  )
}

// Kept: `!go` is run by the host, which places the unit and tells the map.
pub fn a_go_in_the_same_world_places_the_player_at_once_and_tells_the_map_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      Placed(
        text: "!go 3460 5967 100 -50 200",
        viewers: [],
        fighter: False,
        place: in_camp(zone: 5967, x: 100.0, y: -50.0, z: 200.0),
        line: "moved to world 3460, zone 5967, (100.0, -50.0, 200.0)",
        why: "coordinates: the place is as asked, with the facing the player has",
      ),
      Placed(
        text: "!go 51615",
        viewers: [],
        fighter: False,
        place: warfare_woods(),
        line: "moved to world 3460, zone 5967, (-50.53350067138672, -861.4010009765625, 307.8080139160156)",
        why: "WorldLocation2 51615: a named place is the row's own world, zone, position and facing",
      ),
      Placed(
        text: "!go 3460 5967 100 -50 200",
        viewers: [2],
        fighter: True,
        place: in_camp(zone: 5967, x: 100.0, y: -50.0, z: 200.0),
        line: "moved to world 3460, zone 5967, (100.0, -50.0, 200.0)",
        why: "a viewer is sent the move and a fighter is told the place",
      ),
    ],
    fn(row) {
      let state = support.watched_by(state: camp_player(), viewers: row.viewers)
      let state = case row.fighter {
        True ->
          support.feed(
            state:,
            event: support.foe(strike_tell.Threatened(unit_id: 7, life: 3)),
          ).0
        False -> state
      }
      let #(state, taken) = dev_support.said(state:, text: row.text)
      let frames = support.written(taken:)
      assert support.written_ids(taken)
        == [0x01C2, 0x083C, 0x0639, 0x0638, 0x0636, 0x01C8]
        as "the answer to the line, the client's placement, then the system line"
      assert support.placed_at(frames:) == position_bits(place: row.place)
        as row.why
      assert support.decoded(frames, 0x0636, client_control_granted.decode)
        == [
          ClientControlGranted(
            echo_value: 1,
            reset_movement: 1,
            unit_id: support.own_unit_id,
          ),
        ]
        as "opcode.0x636: the echo is the next move number, 1, and the player's own unit takes control back"
      assert support.system_lines(taken) == [row.line] as row.why
      assert support.told_the_map_but_creatures(taken)
        == [
          support.map_tell(
            AskGame(
              TellMap(told: map_message.Moved(
                unit: support.own_address(),
                place: row.place,
                seq: 1,
              )),
            ),
          ),
        ]
        as "the map is told the move with the echo's number"
      assert list.count(support.viewer_moves(taken:), fn(tell) {
          list.contains(row.viewers, tell.0)
        })
        == list.length(row.viewers)
        as "opcode.0x638: each player who sees the unit is sent the move"
      assert support.told_creatures(taken)
        == case row.fighter {
          True -> [
            #(
              7,
              map_message.TargetMoved(
                place: row.place,
                seq: 1,
                hit_radius: place_support.player_hit_radius,
              ),
            ),
          ]
          False -> []
        }
        as "a creature fighting the player is told the place"
      assert list.length(rule_support.logs_of(step: taken, level: step.LogInfo))
        == 1
        as "one info line for the accepted command"
      assert dev_support.saved_place(state:) == row.place
        as "the next save holds the commanded place"
      let #(state, dropped) =
        support.read(
          state,
          support.moves_message([
            game_client.position_command(
              x: 29.128599166870117,
              y: -853.87158203125,
              z: -560.18798828125,
            ),
          ]),
        )
      assert rule_support.effects_of(dropped) == []
        as "a 0x637 sent from the old place before the client took the placement is no move"
      assert dev_support.saved_place(state:) == row.place
        as "and it moves nothing"
    },
  )
}

/// A refused `!go`, `!level`, `!item`, `!quest` or `!currency` line and the one line
/// that answers it, with the player it is said by.
type Refused {
  Refused(
    state: fn() -> game_connection.State,
    text: String,
    line: String,
    why: String,
  )
}

// Kept: the host runs a development command and answers a refusal.
pub fn a_refused_command_writes_only_its_line_and_asks_tells_logs_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      Refused(
        state: camp_player,
        text: "!go 99999 1189 0 0 0",
        line: "!go: World 99999 is not in the client's tables",
        why: "a world with no row: the client's load fails on it (opcode.0xad)",
      ),
      Refused(
        state: camp_player,
        text: "!go 3460 6009 99999 0 0",
        line: "!go: x 99999 is outside -32768 to 32768",
        why: "a position outside the box the client clamps to",
      ),
      Refused(
        state: fn() { support.killed(camp_player()).0 },
        text: "!go 3460 5967 100 -50 200",
        line: "!go is refused while the player is dead",
        why: "a dead player's go in the player's world: the departures' move refuses it the same way",
      ),
      Refused(
        state: fn() { support.killed(camp_player()).0 },
        text: "!go 870 1227 -7700 -941 -659",
        line: "!go is refused while the player is dead",
        why: "a dead player's go into another world asks no leave",
      ),
      Refused(
        state: camp_player,
        text: "!level 51",
        line: "!level 51 is outside the levels 1 to 50",
        why: "a level above GameFormula 145's highest",
      ),
      Refused(
        state: fn() { holding(credits: 0) },
        text: "!item 29213",
        line: "!item does not give a proxy item (29213): its row is deprecated, and the client builds it from another item",
        why: "Item2 29213 has the proxy flag 0x4000",
      ),
      Refused(
        state: camp_player,
        text: "!quest 999999 done",
        line: "!quest 999999 names no Quest2 row",
        why: "the client refuses a quest it has no row for",
      ),
      Refused(
        state: fn() {
          dev_support.in_world_holding_quests(level: 1, quests: [
            quest_support.completed(quest_support.one_time, at: now_seconds),
          ])
        },
        text: "!quest " <> int.to_string(quest_support.one_time) <> " done",
        line: "quest "
          <> int.to_string(quest_support.one_time)
          <> " is already done",
        why: "a quest with no period that was completed is not completed again",
      ),
      Refused(
        state: camp_player,
        text: "!currency 8 1",
        line: "!currency 8 is no currency type the client keeps (1 to 7 and 9 to 14)",
        why: "CurrencyType has no row 8",
      ),
    ],
    fn(row) {
      let start = row.state()
      let place_before = dev_support.saved_place(state: start)
      let quests_before = dev_support.saved_quests(state: start)
      let #(state, taken) = dev_support.said(state: start, text: row.text)
      assert support.written_ids(taken) == [0x01C2, 0x01C8] as row.why
      assert support.system_lines(taken) == [row.line] as row.why
      assert rule_support.asked(taken) == None as "nothing is asked"
      assert support.told_the_map(taken) == [] as "the map is told nothing"
      assert rule_support.logs(taken) == []
        as "a refused command is its System line, with no log"
      assert dev_support.saved_place(state:) == place_before
        as "the place is as it was"
      assert dev_support.saved_quests(state:) == quests_before
        as "the quest log is as it was"
    },
  )
}

// A `!go` into another world: the leave of the old map and the join of the new one
// (`opcode.0xad`), as the Holocrypt's and the departures' moves do them. World 870 is
// WorldLocation2 8300's world, zone 1227, at x -7700.970703125, y -941.0088500976562,
// z -659.29150390625 (the row's float bits 0xc5f0a7c4, 0xc46b4091, 0xc424d2a8).

/// The map of World 22, which the tests' player in World 22 joined.
fn map_of_world_22() -> MapId {
  MapId(world_id: 22, instance: 0)
}

/// The player in World 22 after the earlier commands of a sitting: level 4 (experience
/// 2860, XpPerLevel.minXpForLevel), quest 5972 done and 5000 credits, seen by these
/// viewers, holding a health of 1 (the store's saved health).
fn commanded_in_world_22(viewers viewers: List(Int)) -> game_connection.State {
  let state =
    support.watched_by(
      state: dev_support.in_world_22(saved_health: Some(1)),
      viewers:,
    )
  let #(state, _) = dev_support.said(state:, text: "!level 4")
  let #(state, _) = dev_support.said(state:, text: "!quest 5972 done")
  let #(state, granting) = dev_support.said(state:, text: "!currency 1 5000")
  support.answer(
    state:,
    taken: granting,
    outcome: dev_support.currency_set(amount: 5000),
  ).0
}

/// The commanded player after a `!go` into World 870: the step of the line, which asks the
/// leave.
fn leaving_world_22() -> #(game_connection.State, step.ConnectionStep(Request)) {
  dev_support.said(
    state: commanded_in_world_22(viewers: [2, 3]),
    text: "!go 870 1227 -7700 -941 -659",
  )
}

/// The system line of the `!go` into World 870.
const line_of_the_go = "moved to world 870, zone 1227, (-7700.0, -941.0, -659.0)"

type Crossing {
  Crossing(
    text: String,
    x: Float,
    y: Float,
    z: Float,
    line: String,
    why: String,
  )
}

// Kept: the host carries the unit and the character across a `!go` to another world.
pub fn a_kill_after_a_go_to_another_world_still_gives_experience_test() -> Nil {
  use <- owned_test.run(10_000)
  // The character is attached to the unit of the stay it joined; the kill credit comes from the
  // creature of the new stay to the new unit's address (`Attached` is what tells it). Without
  // that, every kill after a map change would give nothing and no other test would fail
  // (review of 7a1, L1).
  let state = commanded_in_world_22(viewers: [2, 3])
  let #(state, leaving) = dev_support.said(state:, text: "!go 8300")
  let #(state, joining) = dev_support.left_the_map(state:, leaving:)
  let #(_, answer) =
    support.mapped(
      map_state: support.map_of_world_with_four_players(
        map: MapId(world_id: 870, instance: 0),
        run: 5,
      ),
      taken: joining,
    )
  let assert map_message.Joined(address:, ..) = answer
    as "the map answers the join with the new unit's address"
  let #(state, _) =
    support.answer(
      state:,
      taken: joining,
      outcome: step.Answer(
        connection_exchange.FromGame(exchange.FromMap(answer)),
      ),
    )
  let #(_, killed) =
    experience_support.credited_in(
      state:,
      address:,
      creature_id: 73_464,
      level: 1,
    )
  assert list.length(experience_support.gains(taken: killed)) == 1
    as "opcode.0x1ac: the kill of the new stay's unit gives its experience once"
}

/// The ids of a join into World 870's WorldZone 1227: the entry's, and the zone's path episode
/// after the 0x6B4 (`opcode.0x6b5`, `opcode.0x6bf`), then the zone's challenge list, 0xC7. The
/// zone's parent is 1218 and its parent 622, which the PathEpisode rows 15, 17, 18 and 19 of every
/// path name, so any path has one, and which holds Challenge row 251 (a first-scope row), so the
/// Challenge log lists it (`world_entry`). The player is an Engineer past level 4, so one more
/// 0x111 before the 0x1A0 gives the Artillery Bot's ability (SpellLevel row 1230, Spell4 42814).
fn join_ids_in_a_zone_with_an_episode() -> List(Int) {
  list.flat_map(game_client.holocrypt_entry_ids(), fn(id) {
    case id {
      0x01A0 -> [0x0111, 0x01A0]
      0x06B4 -> [0x06B4, 0x06B5, 0x06BF, 0x00C7]
      _ -> [id]
    }
  })
}

// Kept: the host runs `!go` and carries out the leave and the join in order.
pub fn a_go_to_another_world_leaves_the_map_then_joins_the_new_one_at_the_place_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      Crossing(
        text: "!go 870 1227 -7700 -941 -659",
        x: -7700.0,
        y: -941.0,
        z: -659.0,
        line: line_of_the_go,
        why: "coordinates: the place is as asked",
      ),
      Crossing(
        text: "!go 8300",
        x: -7700.970703125,
        y: -941.0088500976562,
        z: -659.29150390625,
        line: "moved to world 870, zone 1227, (-7700.970703125, -941.0088500976562, -659.29150390625)",
        why: "WorldLocation2 8300: a named place is the row's own world, zone and position",
      ),
    ],
    fn(row) {
      let state = commanded_in_world_22(viewers: [2, 3])
      let #(state, leaving) = dev_support.said(state:, text: row.text)
      assert support.written_ids(leaving) == [0x01C2]
        as "opcode.0x1c2: only the line's echo is written before the join"
      assert support.ask_request(leaving)
        == support.leave_asked_from(map: map_of_world_22())
        as "the run of the map that took the player is asked to take it out"
      assert support.news_broadcast(leaving) == []
        as "each viewer is told nothing by the leaving connection: the unit's 0x355 is the map's PlayerUnseen when it takes the leave"
      let effects = rule_support.effects_of(leaving)
      list.each(
        [
          OwnEffect(step.LeaveGroup(step.CharacterNamed("ab cd"))),
          OwnEffect(
            step.LeaveGroup(step.ZoneChannel(
              map: map_of_world_22(),
              incarnation: support.incarnation,
              top_zone_id: 483,
            )),
          ),
          OwnEffect(CancelTimer(TimerId(8))),
          OwnEffect(CancelTimer(connection_state.save_timer)),
          OwnEffect(CancelTimer(TimerId(10))),
          OwnEffect(CancelTimer(TimerId(11))),
          OwnEffect(CancelTimer(TimerId(13))),
          OwnEffect(CancelTimer(TimerId(17))),
          OwnEffect(CancelTimer(TimerId(18))),
        ],
        fn(left_behind) {
          assert list.contains(effects, left_behind)
            as "the chat groups are left (WorldZone 1189 is in top zone 483 by parentZoneId: 1530, 495, 1215) and the stay's regeneration, save, quest reset, quest deadline, item expiry and loot holder timers cancelled"
        },
      )
      let #(state, joining) = dev_support.left_the_map(state:, leaving:)
      let assert AskGame(AskMap(
        map: map_id,
        message: map_message.Join(place:, alive:, ..),
      )) = support.ask_request(joining)
        as "the answer to the leave is the new world's join"
      assert map_id == MapId(world_id: 870, instance: 0) as row.why
      assert alive as "a player holding a health of 1 is alive"
      assert start_place.world_id(place) == 870
        && start_place.world_zone_id(place) == 1227
        && start_place.x(place) == row.x
        && start_place.y(place) == row.y
        && start_place.z(place) == row.z
        as row.why
      assert support.written_ids(joining) == []
        as "nothing is written between the leave's answer and the join's"
      let #(state, joined) = dev_support.joined_world_870(state:, joining:)
      assert game_client.without_passive_cast(ids: support.written_ids(joined))
        == list.append(join_ids_in_a_zone_with_an_episode(), [0x01C8, 0x096E])
        as "the entry burst with no 0x25E and no 0x35F, with the zone's path episode and challenge list, then the chat burst, then the line, then the daily login window's state"
      let assert [entered] =
        support.decoded(
          support.written(taken: joined),
          enter_world.message_id,
          enter_world.decode,
        )
        as "one 0xAD"
      assert entered.world_id == 870
        && entered.position_x == float32.to_bits(row.x)
        && entered.position_y == float32.to_bits(row.y)
        && entered.position_z == float32.to_bits(row.z)
        as "opcode.0xad: the client loads World 870 at the place"
      assert support.system_lines(joined) == [row.line] as row.why
      let #(_, save) = dev_support.save_timer_fires(state:)
      let assert AskStore(Move(SavePlace(
        place: saved,
        health:,
        experience:,
        level:,
        quests:,
        ..,
      ))) = support.ask_request(save)
        as "the new stay's save timer saves the place"
      assert start_place.world_id(saved) == 870
        && start_place.x(saved) == row.x
        && start_place.y(saved) == row.y
        && start_place.z(saved) == row.z
        as "the next save holds the new place"
      assert health == Some(1) as "the saved health is kept, not made full"
      assert level == 4 && experience == 2860
        as "XpPerLevel: the level and experience a `!level 4` set are kept"
      assert quests == [quest_support.completed(5972, at: now_seconds)]
        as "the quest log is kept"
      let #(_, granting) = dev_support.said(state:, text: "!currency 1 6000")
      assert support.ask_request(granting)
        == dev_support.currency_asked(
          currency_type_id: 1,
          held: 5000,
          after: 6000,
        )
        as "the credits are kept"
    },
  )
}

// Kept: the host carries the leave's outcome to the join.
pub fn an_old_map_that_is_gone_lets_the_join_go_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, leaving) = leaving_world_22()
  let #(_, joining) =
    support.answer(state:, taken: leaving, outcome: step.NotRunning)
  let #(map_id, _, _) = departures_support.join_of(taken: joining)
  assert map_id == MapId(world_id: 870, instance: 0)
    as "a map that is gone has nothing to leave: the join goes on"
}

type Ending {
  Ending(
    event: Event(ConnectionEvent(exchange.Message, Answer)),
    notice: Option(DisconnectReason),
    why: String,
  )
}

// Kept: the end of a connection while the host leaves or enters is the host's.
pub fn a_connection_that_ends_while_leaving_or_entering_makes_no_final_save_test() -> Nil {
  use <- owned_test.run(60_000)
  let endings = [
    Ending(
      event: OwnEvent(step.PeerClosed),
      notice: None,
      why: "the peer closed",
    ),
    Ending(
      event: support.taken_over(),
      notice: Some(AccountDisconnected),
      why: "another login takes the account's session",
    ),
  ]
  list.each(endings, fn(ending) {
    list.each(
      [
        #("the leave is out", leaving_world_22()),
        #("the join is out", {
          let #(state, leaving) = leaving_world_22()
          dev_support.left_the_map(state:, leaving:)
        }),
      ],
      fn(waiting) {
        let why = ending.why <> " while " <> waiting.0
        let #(_, ended) = support.feed(state: waiting.1.0, event: ending.event)
        assert rule_support.asked(ended) == None
          as { why <> ": no SavePlace is asked" }
        assert rule_support.stops(ended)
          as { why <> ": the connection ends at once" }
        assert option.map(ending.notice, fn(_) {
            support.disconnect(ended, support.keyed())
          })
          == ending.notice
          as why
      },
    )
  })
}

// Kept: the host holds the stay a message is for across a join.
pub fn a_message_for_the_old_stay_is_dropped_once_the_join_has_given_a_new_one_test() -> Nil {
  use <- owned_test.run(60_000)
  // While the leave and the join are out the shell takes no message; what other processes sent
  // for the old stay waits in the mailbox and is taken after the join's answer (`ask_test`),
  // when the connection's player has the new stay's address and the old one's is dropped.
  let seen_by =
    support.sent_by_the_map(map_message.SeenBy(
      by: support.viewer_address(4),
      unit_id: support.viewer_unit_id(4),
      generation: support.viewer_sight(4),
    ))
  let #(_, taken) =
    support.feed(state: commanded_in_world_22(viewers: []), event: seen_by)
  assert support.snapshot_items(taken) != []
    as "the same message is taken by a connection that stands in the world"
  let #(leaving_state, leaving) = leaving_world_22()
  let #(state, joining) =
    dev_support.left_the_map(state: leaving_state, leaving:)
  let #(state, _) = dev_support.joined_world_870(state:, joining:)
  let #(_, late) = support.feed(state:, event: seen_by)
  assert rule_support.effects_of(late) == []
    as "after the join, a message that carries the old stay's number is dropped"
}

// A `!go` into the Skyplot (`housing.entry_order`: the client waits in World 1229's loading
// screen for the residence's messages, so only a character that holds a residence is sent
// there, to the map of that residence). WorldLocation2 17419 is a place in World 1229.

/// HousingPropertyInfo 35, the client's one Skyplot property.
const the_property = 35

const skyplot_go = "!go 17419"

/// The line a `!go` into the Skyplot says when the character holds no residence: the design's
/// choice, a System line as the other refusals are.
const no_residence_line =
  "!go into the Skyplot is refused: the character holds no residence"

/// The map of the Skyplot's World 1229 for this instance.
fn skyplot_map(instance instance: Int) -> MapId {
  MapId(world_id: 1229, instance:)
}

pub fn a_go_to_the_skyplot_without_a_residence_says_so_and_moves_nobody_test() -> Nil {
  use <- owned_test.run(60_000)
  // No residence: the line is the one answer. A character with none can not stand in the
  // Skyplot's own map of instance 0: a login there leaves for the place it left for the plots
  // (a_login_on_a_visited_plot_returns_there_or_falls_back_test).
  list.each([#("from the map of World 3460", camp_player())], fn(row) {
    let #(name, start) = row
    let place_before = dev_support.saved_place(state: start)
    let #(state, taken) = dev_support.said(state: start, text: skyplot_go)
    assert support.written_ids(taken) == [0x01C2, 0x01C8]
      as { name <> ": the line's echo and the one System line, no placement" }
    assert support.system_lines(taken) == [no_residence_line]
      as { name <> ": the refusal says why" }
    assert rule_support.asked(taken) == None
      as { name <> ": no leave of the map and no join" }
    assert support.told_the_map(taken) == []
      as { name <> ": the map is told no move" }
    assert rule_support.logs(taken) == []
      as { name <> ": a refused command is its System line, with no log" }
    assert dev_support.saved_place(state:) == place_before
      as { name <> ": the place is as it was" }
  })
  // A residence the store settled: the map the player is in is left and the map of its
  // residence joined.
  let residence = store.HeldResidence(7, the_property)
  list.each(
    [#("from the map of World 3460", camp_player(), support.leave_asked())],
    fn(row) {
      let #(name, start, leave) = row
      let settled = dev_support.settled(state: start, residence:)
      let #(state, leaving) = dev_support.said(state: settled, text: skyplot_go)
      assert support.ask_request(leaving) == leave
        as { name <> ": the map the player is in is asked to take it out" }
      assert support.written_ids(leaving) == [0x01C2]
        as { name <> ": only the line's echo is written before the join" }
      let #(state, joining) = dev_support.left_the_map(state:, leaving:)
      let assert AskGame(AskMap(
        map: map_id,
        message: map_message.Join(place:, ..),
      )) = support.ask_request(joining)
        as { name <> ": the answer to the leave is a join" }
      assert map_id == skyplot_map(instance: 7)
        as { name <> ": the join is of the map of the residence, instance 7" }
      assert start_place.world_id(place) == 1229
        as { name <> ": at the place asked for" }
      // A player already in the map of its residence is placed where it asks, and no map
      // is left.
      let #(state, _) =
        departures_support.joined_in_map(
          state:,
          joining:,
          map: skyplot_map(instance: 7),
        )
      let #(_, stayed) = dev_support.said(state:, text: skyplot_go)
      assert support.written_ids(stayed)
        == [0x01C2, 0x083C, 0x0639, 0x0638, 0x0636, 0x01C8]
        as { name <> ": in its residence's map the go places the player" }
      assert rule_support.asked(stayed) == None
        as { name <> ": and leaves no map" }
    },
  )
}
