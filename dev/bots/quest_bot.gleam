//// The quest actions of a scripted client: each encodes its message with the codec,
//// sends it as a world message, reads what the server wrote in answer and gives that
//// decoded. The answer to a talk, an accept and an activate is all the server wrote once
//// the caller's `Reading` returns (its processes have taken all they were sent); the go of
//// an activate and a turn-in are answered after the server's own steps, so they wait on the
//// frame that ends them.

import bots/bot_frames
import bots/game_client.{type Game}
import bots/silence
import genesis_prime/data/message/cast_activate.{CastActivate}
import genesis_prime/data/message/cast_objective_ability.{CastObjectiveAbility}
import genesis_prime/data/message/client_activate_unit.{ClientActivateUnit}
import genesis_prime/data/message/client_side_interaction_result.{
  ClientSideInteractionResult,
}
import genesis_prime/data/message/experience_gained.{type ExperienceGained}
import genesis_prime/data/message/float32
import genesis_prime/data/message/held_item.{type HeldItem}
import genesis_prime/data/message/interaction_result.{type InteractionResult}
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/quest_accept.{QuestAccept}
import genesis_prime/data/message/quest_mention.{QuestMention}
import genesis_prime/data/message/quest_objective_progress.{
  type QuestObjectiveProgress,
}
import genesis_prime/data/message/quest_state.{type QuestState}
import genesis_prime/data/message/quest_turn_in.{QuestTurnIn}
import genesis_prime/data/message/spell_cast_confirmed.{type SpellCastConfirmed}
import genesis_prime/data/message/unit_dialog_open.{type UnitDialogOpen}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import gleam/result

/// How a bot reads the server's answer to what it sent: every frame the server has written
/// once the processes that answer have taken all they were sent, and the bytes read beyond
/// (a unit writes through its connection, so the connection's own pong does not wait for it).
pub type Reading =
  fn(Game, BitArray) -> #(List(Frame), BitArray)

/// The interaction kind of a right-click on a unit that gives or takes a quest
/// (opcode.0x7ea).
const quest_talk_kind = 37

/// What the server wrote in answer to an action, each message kind decoded in the
/// order it came, and every frame as it came.
pub type Answer {
  Answer(
    frames: List(Frame),
    /// 0x357: a unit's quest dialog opened.
    dialogs: List(UnitDialogOpen),
    /// 0x35C: a quest's new state.
    states: List(QuestState),
    /// 0x361: an objective's new progress.
    progress: List(QuestObjectiveProgress),
    /// 0x7FD: a cast the server confirmed.
    confirmed: List(SpellCastConfirmed),
    /// 0x1AC: experience gained.
    experience: List(ExperienceGained),
    /// 0x111: an item the character now holds.
    added: List(HeldItem),
  )
}

/// The answer the frames make, each message decoded as the client's reader reads it.
fn answer_in(frames frames: List(Frame)) -> Answer {
  Answer(
    frames:,
    dialogs: bot_frames.decoded(
      frames,
      unit_dialog_open.message_id,
      unit_dialog_open.decode,
    ),
    states: bot_frames.decoded(
      frames,
      quest_state.message_id,
      quest_state.decode,
    ),
    progress: bot_frames.decoded(
      frames,
      quest_objective_progress.message_id,
      quest_objective_progress.decode,
    ),
    confirmed: bot_frames.decoded(
      frames,
      spell_cast_confirmed.message_id,
      spell_cast_confirmed.decode,
    ),
    experience: bot_frames.decoded(
      frames,
      experience_gained.message_id,
      experience_gained.decode,
    ),
    added: bot_frames.decoded(frames, item_added.message_id, fn(body) {
      item_added.decode(body) |> result.map(fn(message) { message.held_item })
    }),
  )
}

/// Right-clicks the unit as a quest giver or receiver: the answer is its dialog.
pub fn talk(
  game game: Game,
  have have: BitArray,
  read read: Reading,
  unit_id unit_id: Int,
) -> #(Answer, BitArray) {
  game_client.click(game:, unit_id:, kind: quest_talk_kind)
  let #(frames, have) = read(game, have)
  #(answer_in(frames:), have)
}

/// Mentions the quest, which the client sends for a quest it holds no state of
/// (opcode.0x360); the server answers nothing.
pub fn mention(
  game game: Game,
  have have: BitArray,
  read read: Reading,
  quest_id quest_id: Int,
) -> #(Answer, BitArray) {
  let body =
    encoded(
      result: quest_mention.encode(QuestMention(quest_id:, mentioned: 1)),
      message: "0x360 encodes",
    )
  acted(game:, have:, read:, message_id: quest_mention.message_id, body:)
}

/// Accepts the quest at the dialog, which the client sends with no item
/// (location 300 and bag index -1: opcode.0x35b).
pub fn accept(
  game game: Game,
  have have: BitArray,
  read read: Reading,
  quest_id quest_id: Int,
) -> #(Answer, BitArray) {
  let body =
    encoded(
      result: quest_accept.encode(QuestAccept(
        item: ItemPlace(location: 300, bag_index: 4_294_967_295),
        quest_id:,
      )),
      message: "0x35B encodes",
    )
  acted(game:, have:, read:, message_id: quest_accept.message_id, body:)
}

/// Right-clicks the unit to use it, which presses its activate spell: the answer
/// holds the cast's confirmation, and the go follows when the cast time has passed
/// (`went`).
pub fn activate(
  game game: Game,
  have have: BitArray,
  read read: Reading,
  client_cast_id client_cast_id: Int,
  unit_id unit_id: Int,
) -> #(Answer, BitArray) {
  let body =
    encoded(
      result: cast_activate.encode(CastActivate(
        client_cast_id:,
        target_unit_id: unit_id,
      )),
      message: "0x97 encodes",
    )
  acted(game:, have:, read:, message_id: cast_activate.message_id, body:)
}

/// The body of the client's press of a tool's shortcut (0x9d): its own id for the cast, the
/// Spell4 id the shortcut holds, the target unit and the unit's position.
pub fn tool_press_body(
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  unit_id unit_id: Int,
  at at: #(Float, Float, Float),
) -> BitArray {
  encoded(
    result: cast_objective_ability.encode(CastObjectiveAbility(
      client_cast_id:,
      spell4_id:,
      target_unit_id: unit_id,
      position_x: float32.to_bits(at.0),
      position_y: float32.to_bits(at.1),
      position_z: float32.to_bits(at.2),
    )),
    message: "0x9D encodes",
  )
}

/// Presses the button of a tool's shortcut at the unit (`tool_press_body`): the answer holds
/// the cast's confirmation, and the go follows when the cast time has passed (`went`).
pub fn press_tool(
  game game: Game,
  have have: BitArray,
  read read: Reading,
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  unit_id unit_id: Int,
  at at: #(Float, Float, Float),
) -> #(Answer, BitArray) {
  acted(
    game:,
    have:,
    read:,
    message_id: cast_objective_ability.message_id,
    body: tool_press_body(client_cast_id:, spell4_id:, unit_id:, at:),
  )
}

/// Uses the unit by the client's own use of a unit whose creature has no activate
/// spell (0xb3): the answer is all the server wrote once the `Reading` returns.
pub fn use_unit(
  game game: Game,
  have have: BitArray,
  read read: Reading,
  unit_id unit_id: Int,
) -> #(Answer, BitArray) {
  let body =
    encoded(
      result: client_activate_unit.encode(ClientActivateUnit(unit_id:)),
      message: "0xB3 encodes",
    )
  acted(game:, have:, read:, message_id: client_activate_unit.message_id, body:)
}

/// Answers the server's cast of `cast_id`, whose interaction window the client shows
/// and closes with `result` (opcode.0x805): `spell4_base_id` is the base the window was
/// opened for, which the message holds plus one. The answer is all the server wrote once
/// the `Reading` returns.
pub fn answer_window(
  game game: Game,
  have have: BitArray,
  read read: Reading,
  cast_id cast_id: Int,
  spell4_base_id spell4_base_id: Int,
  result result: InteractionResult,
) -> #(Answer, BitArray) {
  let body =
    encoded(
      result: client_side_interaction_result.encode(ClientSideInteractionResult(
        cast_id:,
        result:,
        spell4_base_id_plus_one: spell4_base_id + 1,
      )),
      message: "0x805 encodes",
    )
  acted(
    game:,
    have:,
    read:,
    message_id: client_side_interaction_result.message_id,
    body:,
  )
}

/// Why a read for a frame ended without it.
pub type Unmet {
  /// The unit asked about was marked dead (0x88c) by the frames read: the frame waited for
  /// does not come to a dead unit's cast. The frames are all read so far.
  Died(frames: List(Frame), have: BitArray)
  /// The silence is `Final` and the settled read holds neither the frame nor the unit's
  /// death: the server has written all it will. The frames are all read.
  NothingMore(frames: List(Frame), have: BitArray)
}

/// Reads until the frames hold what `found` wants, and gives them with the bytes kept. Where
/// the silence is `Final` the one settled `read` is all the server has written, so a read
/// that holds neither `found` nor the death of `own` ends as `NothingMore`. Where the absence
/// is pending (`Open`) the socket is read until `found` holds or `own` is marked dead, the
/// wait of the game's own limit. A read that holds the death of `own` without `found` ends as
/// `Died`: a dead unit's live casts end with their timers cancelled (`cast.died`, in the server's
/// cast rule), so they write no more of what it waited for.
pub fn read_for(
  game game: Game,
  have have: BitArray,
  read read: Reading,
  silence silence: silence.Silence,
  own own: Int,
  found found: fn(List(Frame)) -> Bool,
) -> Result(#(List(Frame), BitArray), Unmet) {
  let died = fn(frames) { list.contains(game_client.dead_in(frames:), own) }
  let #(frames, have) = case
    silence.next(silence:, elapsed_ms: 0, news_decides: False)
  {
    silence.PlanDecides -> read(game, have)
    silence.Pending | silence.TimedOut(..) ->
      game_client.read_until(game:, have:, found: fn(frames) {
        found(frames) || died(frames)
      })
  }
  case found(frames), died(frames) {
    True, _ -> Ok(#(frames, have))
    False, True -> Error(Died(frames:, have:))
    False, False -> Error(NothingMore(frames:, have:))
  }
}

/// Reads what the server writes when the cast of an `activate` goes: up to the objective's
/// new progress and then what the `Reading` returns, which follows all the go wrote (where
/// the silence is `Final` the settled read holds both). The cast of the unit `own` that
/// ends in its death, or that the server has nothing more to write of, writes no progress:
/// that is the `Unmet`.
pub fn went(
  game game: Game,
  have have: BitArray,
  read read: Reading,
  silence silence: silence.Silence,
  own own: Int,
) -> Result(#(Answer, BitArray), Unmet) {
  use #(first, have) <- result.try(
    read_for(game:, have:, read:, silence:, own:, found: fn(frames) {
      list.any(frames, fn(frame) {
        frame.message_id == quest_objective_progress.message_id
      })
    }),
  )
  let #(rest, have) = case
    silence.next(silence:, elapsed_ms: 0, news_decides: False)
  {
    silence.PlanDecides -> #([], have)
    silence.Pending | silence.TimedOut(..) -> read(game, have)
  }
  Ok(#(answer_in(frames: list.append(first, rest)), have))
}

/// Turns the quest in with the reward choice. The server saves the character before it
/// answers, so the answer is all it wrote up to the quest's state 3, its last frame.
pub fn turn_in(
  game game: Game,
  have have: BitArray,
  quest_id quest_id: Int,
  reward_id reward_id: Int,
  by_communicator by_communicator: Bool,
) -> #(Answer, BitArray) {
  game_client.send_world(
    game:,
    message_id: quest_turn_in.message_id,
    body: turn_in_body(quest_id:, reward_id:, by_communicator:),
  )
  let #(frames, have) =
    game_client.read_until(game:, have:, found: fn(frames) {
      list.any(answer_in(frames:).states, fn(told) {
        told.quest_id == quest_id && told.state == 3
      })
    })
  #(answer_in(frames:), have)
}

/// Turns the quest in like `turn_in`, but reads once what the connection wrote after its
/// processes took all they were sent (`read`) and waits for no completion: a turn-in the
/// server refuses gives an answer with no completion in it, which the caller judges.
pub fn turn_in_settled(
  game game: Game,
  have have: BitArray,
  read read: Reading,
  quest_id quest_id: Int,
  reward_id reward_id: Int,
  by_communicator by_communicator: Bool,
) -> #(Answer, BitArray) {
  acted(
    game:,
    have:,
    read:,
    message_id: quest_turn_in.message_id,
    body: turn_in_body(quest_id:, reward_id:, by_communicator:),
  )
}

fn turn_in_body(
  quest_id quest_id: Int,
  reward_id reward_id: Int,
  by_communicator by_communicator: Bool,
) -> BitArray {
  encoded(
    result: quest_turn_in.encode(
      QuestTurnIn(quest_id:, reward_id:, by_communicator: case by_communicator {
        True -> 1
        False -> 0
      }),
    ),
    message: "0x35D encodes",
  )
}

fn acted(
  game game: Game,
  have have: BitArray,
  read read: Reading,
  message_id message_id: Int,
  body body: BitArray,
) -> #(Answer, BitArray) {
  game_client.send_world(game:, message_id:, body:)
  let #(frames, have) = read(game, have)
  #(answer_in(frames:), have)
}

/// The bytes of an encoded message. An encode that fails is the bot's own fault, which stops it.
fn encoded(
  result result: Result(BitArray, error),
  message message: String,
) -> BitArray {
  let assert Ok(body) = result as message
  body
}
