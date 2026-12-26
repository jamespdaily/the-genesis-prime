//// The tradeskill trainer on the whole server: a click on a trainer (0x07EA of kind 43) and the
//// learn from its window (0x0857), over real sockets, a real database and the content load's
//// spawn. The trainer is Crafting Trainer Thorpe, Creature2 19938, the world database's spawn
//// 1510 in World 51, area 21 (`test/fixture/world_data_trainer`). Expected values come from
//// these places.
//// - Creature2 19938 holds tradeSkillIdTrainer -1 and the spawn row faction 171: it lists the
////   tradeskills of the Tradeskill rows that carry neither flag bit 1 nor 16 (1, 12, 13, 14,
////   15, 16, 17, 18 and 21: `0x14065efc0`), so 13 and 14 are listed. Faction 171 is Hostile to
////   the Dominion (Faction2Relationship 685) and not to the Exile (faction 167).
//// - `opcode.0x7ea`: kind 43 is the tradeskill trainer, and the client opens its window itself,
////   so the server writes nothing for it; the unit 0 with kind 101 is the client's end of the
////   interaction. A refused request writes nothing either, and closes any window.
//// - `opcode.0x857`: the tradeskill to learn and the one it replaces (0 for none). The server
////   answers a learn it takes with the 0x0860 of the tradeskill's entry, active, once the store
////   has saved the row; a learn it refuses writes nothing (the client reads no refusal).
//// - Level 10 is the client's own mark for a trainer (`0x140479560`), so a level 9 character's
////   kind 43 request is refused.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/tradeskill_learn.{TradeskillLearn}
import genesis_prime/data/message/tradeskill_update
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{HeldTradeskill}
import gleam/list
import platform/store/account_store_support
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{await_settled, read_settled, send_play}
import support/login_support
import tools/owned_test
import unit/cast/cast_support

const folder = "test/fixture/world_data_trainer"

const thorpe = 19_938

/// Thorpe's place, the world database's spawn 1510: World 51, area 21.
const thorpe_place = #(4197.1, -1041.928, -3985.517)

const exile = 167

const dominion = 166

/// The kind of the click on a tradeskill trainer.
const trainer_kind = 43

/// The client's end of its interaction: the unit 0 and this kind.
const end_kind = 101

/// A player standing three metres from Thorpe, in the map, with what the server has written
/// that the test has not read.
type Visitor {
  Visitor(
    game: game_client.Game,
    character: Int,
    /// Thorpe's unit, as the 0x262 of the entry created it.
    trainer: Int,
    have: BitArray,
  )
}

/// The server over the planted world data of Thorpe's spawn, on the driven clock `time`.
fn the_world(time time: driven_time.Time) -> login_support.Started {
  game_wire_support.world_on(
    folder:,
    tables: character_tables.shared(),
    time:,
    tutorial: False,
  )
}

/// A character of the faction and level given, its own account `number`, who enters the map
/// three metres from Thorpe and is shown him.
fn visit(
  started started: login_support.Started,
  time time: driven_time.Time,
  number number: Int,
  character_name character_name: String,
  faction faction: Int,
  level level: Int,
) -> Visitor {
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number:,
      character_name:,
      class_id: 4,
      level:,
    )
  let assert Ok(_) =
    pog.query("update character set faction_id = $2 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(faction))
    |> pog.execute(pool)
    as "the character's faction was set"
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 21,
    position: #(thorpe_place.0 +. 3.0, thorpe_place.1, thorpe_place.2),
  )
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let assert [trainer, ..] =
    list.filter_map(
      game_client.creatures_created_in(frames: list.append(entry, settled)),
      fn(creature) {
        case creature.creature_id == thorpe {
          True -> Ok(creature.unit_id)
          False -> Error(Nil)
        }
      },
    )
    as "opcode.0x262: the entry creates Thorpe's unit for the player beside him"
  Visitor(game:, character:, trainer:, have:)
}

fn click(
  visitor visitor: Visitor,
  unit_id unit_id: Int,
  kind kind: Int,
) -> Nil {
  let assert Ok(body) =
    interaction_request.encode(InteractionRequest(unit_id:, kind:))
    as "the 0x07EA encodes"
  game_client.send_world(
    game: visitor.game,
    message_id: interaction_request.message_id,
    body:,
  )
}

fn learn_body(
  learn_id learn_id: Int,
  replaced_id replaced_id: Int,
) -> BitArray {
  let assert Ok(body) =
    tradeskill_learn.encode(TradeskillLearn(learn_id:, replaced_id:))
    as "the 0x0857 encodes"
  body
}

fn learn(
  visitor visitor: Visitor,
  learn_id learn_id: Int,
  replaced_id replaced_id: Int,
) -> Nil {
  game_client.send_world(
    game: visitor.game,
    message_id: tradeskill_learn.message_id,
    body: learn_body(learn_id:, replaced_id:),
  )
}

/// The frames the server writes after what the visitor sent so far, once the participants are
/// quiet, and the visitor with the bytes it has not read.
fn settled(
  time time: driven_time.Time,
  visitor visitor: Visitor,
) -> #(List(Frame), Visitor) {
  let #(frames, have) =
    read_settled(time:, game: visitor.game, have: visitor.have)
  #(frames, Visitor(..visitor, have:))
}

/// As `settled`, failing when no `count` of 0x0860 are among the frames.
fn settled_with_learned(
  time time: driven_time.Time,
  visitor visitor: Visitor,
  count count: Int,
) -> #(List(Frame), Visitor) {
  let #(frames, have) =
    await_settled(
      time:,
      game: visitor.game,
      have: visitor.have,
      what: "the learn's 0x0860",
      found: fn(frames) {
        list.count(cast_support.ids(frames:), fn(id) {
          id == tradeskill_update.message_id
        })
        >= count
      },
    )
  #(frames, Visitor(..visitor, have:))
}

/// Each 0x0860 among the frames as the entry it carries: the tradeskill, the experience and the
/// active word.
fn entries(frames frames: List(Frame)) -> List(#(Int, Int, Int)) {
  list.map(
    bot_frames.decoded(
      frames,
      tradeskill_update.message_id,
      tradeskill_update.decode,
    ),
    fn(update) {
      #(
        update.entry.tradeskill_id,
        update.entry.experience,
        update.entry.active,
      )
    },
  )
}

// Whole server: a trainer click and a learn from its window are a new message in and a new order across the connection, the character and the store, over a real socket and a real database
pub fn a_trainer_click_then_a_learn_saves_the_row_and_writes_0x860_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = the_world(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  // A level 10 Exile at the faction 171 trainer.
  let first =
    visit(
      started:,
      time:,
      number: 1,
      character_name: "Zed Qu",
      faction: exile,
      level: 10,
    )
  click(visitor: first, unit_id: first.trainer, kind: trainer_kind)
  let #(opened, first) = settled(time:, visitor: first)
  assert opened == []
    as "opcode.0x7ea: the client opens its own window, so nothing is written"
  learn(visitor: first, learn_id: 13, replaced_id: 0)
  let #(learned, first) = settled_with_learned(time:, visitor: first, count: 1)
  assert entries(frames: learned) == [#(13, 0, 1)]
    as "one 0x0860 of the tradeskill 13, no experience, active"
  assert account_store_support.tradeskills_of(
      pool:,
      character_id: first.character,
    )
    == [
      account_store_support.cooking,
      HeldTradeskill(tradeskill_id: 13, experience: 0, active: True),
    ]
    as "the row is in the database"
  // The client's own close.
  click(visitor: first, unit_id: 0, kind: end_kind)
  let #(closed, first) = settled(time:, visitor: first)
  assert closed == []
    as "the client's end of the interaction is answered with nothing"
  // With no window, no learn is taken: not the tradeskill it already holds, not a new one.
  learn(visitor: first, learn_id: 13, replaced_id: 0)
  learn(visitor: first, learn_id: 14, replaced_id: 0)
  let #(shut, _) = settled(time:, visitor: first)
  assert shut == [] as "a learn with no window open writes nothing"
  assert account_store_support.tradeskills_of(
      pool:,
      character_id: first.character,
    )
    == [
      account_store_support.cooking,
      HeldTradeskill(tradeskill_id: 13, experience: 0, active: True),
    ]
    as "and stores nothing: 14 is listed, so a server that did not check the window would have learned it"
  // A level 9 character: the client sends no click below level 10, and the server refuses one.
  let young =
    visit(
      started:,
      time:,
      number: 2,
      character_name: "Ann Qu",
      faction: exile,
      level: 9,
    )
  click(visitor: young, unit_id: young.trainer, kind: trainer_kind)
  learn(visitor: young, learn_id: 13, replaced_id: 0)
  let #(refused, young) = settled(time:, visitor: young)
  assert refused == []
    as "a level 9 character's click and the learn after it write nothing"
  assert account_store_support.tradeskills_of(
      pool:,
      character_id: young.character,
    )
    == [account_store_support.cooking]
    as "the refused click opened no window, so the learn stored nothing"
  // A Dominion character: the trainer's faction 171 is Hostile to it.
  let hostile =
    visit(
      started:,
      time:,
      number: 3,
      character_name: "Bo Qu",
      faction: dominion,
      level: 10,
    )
  click(visitor: hostile, unit_id: hostile.trainer, kind: trainer_kind)
  learn(visitor: hostile, learn_id: 13, replaced_id: 0)
  let #(unwelcome, hostile) = settled(time:, visitor: hostile)
  assert !list.contains(
    cast_support.ids(frames: unwelcome),
    tradeskill_update.message_id,
  )
    as "a Hostile trainer's click is refused, and the learn after it writes no 0x0860"
  assert account_store_support.tradeskills_of(
      pool:,
      character_id: hostile.character,
    )
    == [account_store_support.cooking]
    as "and stores nothing"
  game_client.close(game: first.game)
  game_client.close(game: young.game)
  game_client.close(game: hostile.game)
  login_support.stop(started)
}

// Whole server: the learns held in one buffered input are made by the link's unsettled intent, the client connection's asking check and the shell's selective wait, which no layer below shows
pub fn two_learns_in_one_buffered_input_are_taken_one_after_the_other_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = the_world(time:)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  // A level 10 Exile with an empty book and the window open.
  let first =
    visit(
      started:,
      time:,
      number: 1,
      character_name: "Zed Qu",
      faction: exile,
      level: 10,
    )
  assert account_store_support.tradeskills_of(
      pool:,
      character_id: first.character,
    )
    == [account_store_support.cooking]
    as "the book starts with Cooking alone"
  click(visitor: first, unit_id: first.trainer, kind: trainer_kind)
  let #(opened, first) = settled(time:, visitor: first)
  assert opened == [] as "the client opens its own window"
  // One socket write holds three learns: the connection takes the first, waits for its store
  // answer, writes the 0x0860, and only then takes the second, then the third.
  game_client.send_worlds(game: first.game, messages: [
    #(tradeskill_learn.message_id, learn_body(learn_id: 13, replaced_id: 0)),
    #(tradeskill_learn.message_id, learn_body(learn_id: 13, replaced_id: 0)),
    #(tradeskill_learn.message_id, learn_body(learn_id: 14, replaced_id: 0)),
  ])
  let #(taken, first) = settled_with_learned(time:, visitor: first, count: 2)
  assert entries(frames: taken) == [#(13, 0, 1), #(14, 0, 1)]
    as "the first is learned, the second finds it active and writes nothing, the third is learned: two 0x0860, in the order sent"
  assert account_store_support.tradeskills_of(
      pool:,
      character_id: first.character,
    )
    == [
      account_store_support.cooking,
      HeldTradeskill(tradeskill_id: 13, experience: 0, active: True),
      HeldTradeskill(tradeskill_id: 14, experience: 0, active: True),
    ]
    as "each row is written once"
  // A second input: the book holds two active tradeskills, the most there are, so a third is
  // refused.
  learn(visitor: first, learn_id: 15, replaced_id: 0)
  let #(refused, first) = settled(time:, visitor: first)
  assert !list.contains(
    cast_support.ids(frames: refused),
    tradeskill_update.message_id,
  )
    as "a third tradeskill writes no 0x0860"
  assert account_store_support.tradeskills_of(
      pool:,
      character_id: first.character,
    )
    |> list.map(fn(held) { held.tradeskill_id })
    == [2, 13, 14]
    as "and no row for 15"
  game_client.close(game: first.game)
  login_support.stop(started)
}
