//// A player sits in a chair and stands up again, as the sitter's own client sees it.
////
//// - The client sends 0x014E only for a chair it may sit in: the controlled unit is alive and
////   under no crowd control state whose CCStates flags have bit 2, the client moves the unit
////   itself, and the chair is a living, non-hostile creature or object whose Creature2
////   activationFlags hold bit 0x200000 (`opcode.0x14e`: RequestSit 0x1403a0f80, ChairClick
////   0x14039d8b0, the check 0x14045e630). Its one flag bit is always 0.
//// - The map holds one claim per chair. The server asks it for the chair, and only when the
////   map answers that the chair is the player's does it write 0x08CF `{player, chair, 0}`; the
////   client's handler (0x1403dc1e0) seats the unit and plays the sit emote (SetUnitSeat
////   0x14047fc40), which it echoes in a 0x037E (`opcode.0x8cf`, `opcode.0x37e`). A taken chair
////   is answered with nothing.
//// - A 0x037E with every field 0 is what the client sends to end an emote: it leaves its seat
////   word set, so the server answers a seated player with 0x08CF `{player, 0}` (EndPlayerEmote
////   0x1403a2550). From a player who is not seated it is the same message a move, a cast or a
////   fight sends, and nothing is answered.
//// - Marked guess: only that message and the player's death stand a seated player up. The
////   client's own code for a move, a cast or a fight while seated is not checked, and the
////   server keeps the seat through each of them.

import genesis_prime/character/interaction.{
  type ClickRefused, ChairClick, ClickDead, ClickHostile, ClickNotACreature,
  ClickNotShown, ClickOwn, ClickTooFar, SkipReach,
}
import genesis_prime/data/gap
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chair_sit_request.{type ChairSitRequest}
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/message/emote_request.{type EmoteRequest}
import genesis_prime/data/message/unit_seat_set.{UnitSeatSet}
import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/unit/interaction_player.{type Player}
import genesis_prime/shared/unit/unit_facts.{type Facts}
import gleam/bool
import gleam/int
import gleam/option.{type Option, None, Some}
import gleam/result

/// The chair a player sits in, and the player's own unit that sits in it.
pub type Seat {
  Seat(unit_id: Int, chair_unit_id: Int)
}

/// The Creature2 activationFlags bit the client's chair click needs (`opcode.0x14e`).
const chair_flag = 0x200000

/// The first and the last of the emotes the client plays when it sits, by the height of the
/// chair (SetUnitSeat 0x14047fc40).
const first_sit_emote = 366

const last_sit_emote = 370

/// The edge to edge distance a sit is answered within, in metres: the client's own range for
/// the chair click is 0.1 and it walks the player to the chair when it is further; the 3.0 a
/// request may add beyond the client's range is the allowance the 0x07EA path keeps
/// (`opcode.0x7ea`). Marked guess: the client's code does not name the sum.
const sit_range = 3.1

/// Why a request is not answered.
pub type Refusal {
  /// The unit is not in the player's picture.
  NotShown(unit_id: Int)
  /// The unit is another player's, which is no chair.
  NotACreature(unit_id: Int)
  /// The chair is dead; the client does not click it.
  ChairDead(unit_id: Int)
  /// The chair is Hostile to the player; the client does not click it.
  ChairHostile(unit_id: Int)
  /// The unit's Creature2 row has no chair flag.
  NotAChair(unit_id: Int, creature_id: Creature2Id)
  /// The chair is further than the range.
  TooFar(unit_id: Int)
  /// The player is dead; the client does not send a sit.
  PlayerDead
  /// The client does not move the player itself.
  NotClientControlled
  /// A crowd control state whose CCStates flags hold bit 2 holds the player.
  HeldByCrowdControl(state: Int)
  /// The flag bit that is always 0 is not.
  FlagNotZero(value: Int)
  /// The player sits already. Marked guess: the client does not click a chair while it sits,
  /// and the server keeps the first seat; bezgelor swaps chairs, a lead only.
  AlreadySeated(chair_unit_id: Int)
  /// The map's answer for an earlier sit is out. Marked guess: the client does not click a chair
  /// while it waits for the answer to its click, so a second request is one it would not send.
  AlreadyClaiming(chair_unit_id: Int)
  /// The sit emote of a player who is not seated.
  SitEmoteWithoutSeat
}

/// What a 0x037E from the client asks.
pub type Emoted {
  /// The player stands up: the frame tells the client.
  Stands(frame: Frame)
  /// A 0x037E the server does not answer.
  Unanswered
  /// A 0x037E the client would not send.
  Refused(refusal: Refusal)
}

/// The seat a player takes for a 0x014E, or why the server does not answer it.
pub fn take_sit(
  request request: ChairSitRequest,
  seated seated: Option(Seat),
  claiming claiming: Option(Int),
  player player: Player,
  facts facts: Facts,
  tables tables: table_store.Tables,
) -> Result(Seat, Refusal) {
  let unit_id = request.chair_unit_id
  use <- bool.guard(facts.life.dead, Error(PlayerDead))
  use <- bool.guard(!facts.control.client_moves, Error(NotClientControlled))
  use _ <- result.try(not_held(held: facts.control.held_states, tables:))
  use <- bool.guard(
    request.always_zero != 0,
    Error(FlagNotZero(value: request.always_zero)),
  )
  use _ <- result.try(case seated {
    Some(Seat(chair_unit_id:, ..)) -> Error(AlreadySeated(chair_unit_id:))
    None -> Ok(Nil)
  })
  use _ <- result.try(case claiming {
    Some(chair_unit_id) -> Error(AlreadyClaiming(chair_unit_id:))
    None -> Ok(Nil)
  })
  use #(talkable, _) <- result.try(
    interaction.click_check(
      click: ChairClick,
      unit_id:,
      player:,
      facts:,
      tables:,
      reach: SkipReach,
      own: fn(talkable) {
        let creature_id = talkable.creature_id
        let row = spawn.row_of_spawned(tables:, creature_id:)
        case int.bitwise_and(row.activation_flags, chair_flag) != 0 {
          True -> Ok(Nil)
          False -> Error(NotAChair(unit_id:, creature_id:))
        }
      },
    )
    |> result.map_error(refusal_of(refused: _, unit_id:)),
  )
  use <- bool.guard(
    !interaction.within(
      player:,
      tables:,
      place: talkable.place,
      unit_radius: talkable.hit_radius,
      range: sit_range,
    ),
    Error(TooFar(unit_id:)),
  )
  Ok(Seat(unit_id: facts.own_unit_id, chair_unit_id: unit_id))
}

/// Whether none of the crowd control states held is one that stops a sit: the states whose
/// CCStates flags hold bit 2, the mask the client's own movement check shares
/// (genesis_prime/shared/spell/crowd_control `stopping_mask`).
fn not_held(
  held held: List(CrowdControlState),
  tables tables: table_store.Tables,
) -> Result(Nil, Refusal) {
  case
    crowd_control.first_masked(
      mask: crowd_control.stopping_mask(tables:),
      held:,
    )
  {
    Ok(state) ->
      Error(HeldByCrowdControl(state: crowd_control_state.to_value(state)))
    Error(Nil) -> Ok(Nil)
  }
}

fn refusal_of(
  refused refused: ClickRefused(Refusal),
  unit_id unit_id: Int,
) -> Refusal {
  case refused {
    ClickNotShown -> NotShown(unit_id:)
    ClickNotACreature -> NotACreature(unit_id:)
    ClickDead -> ChairDead(unit_id:)
    ClickHostile -> ChairHostile(unit_id:)
    ClickTooFar -> TooFar(unit_id:)
    ClickOwn(refused:) -> refused
  }
}

/// What a 0x037E asks of a player who is `seated` or not. Every field 0 asks the stand-up of a
/// seated player and nothing of another; the sit emote the client plays after its own sit
/// (`emote_id` 366 to 370, no target, silent) asks nothing of a seated player and is refused
/// from another; any other emote is not answered.
pub fn emoted(
  request request: EmoteRequest,
  seated seated: Option(Seat),
) -> Emoted {
  let all_zero =
    request.emote_id == 0
    && request.seed == 0
    && request.target_unit_id == 0
    && request.has_target == 0
    && request.silent == 0
  let sit_emote =
    request.emote_id >= first_sit_emote
    && request.emote_id <= last_sit_emote
    && request.target_unit_id == 0
    && request.has_target == 0
    && request.silent == 1
  case seated {
    Some(seat) if all_zero -> Stands(frame: stand_frame(seat:))
    None if sit_emote -> Refused(refusal: SitEmoteWithoutSeat)
    Some(_) | None -> Unanswered
  }
}

/// The frame that stands a seated player up when it dies, or none when it is not seated.
/// Marked guess: the client's own behaviour for a dead sitter is not checked, and the server
/// stands the player up on death.
pub fn stood_by_death(seated seated: Option(Seat)) -> Option(Frame) {
  option.map(seated, fn(seat) { stand_frame(seat:) })
}

/// The 0x08CF that seats the player in the chair. Its last bit makes the client wait for an
/// unknown unit: 0 for the player's own unit, which the client knows (`opcode.0x8cf`).
pub fn sit_frame(seat seat: Seat) -> Frame {
  seat_frame(unit_id: seat.unit_id, chair_unit_id: seat.chair_unit_id)
}

/// The 0x08CF that stands the player up: chair 0.
fn stand_frame(seat seat: Seat) -> Frame {
  seat_frame(unit_id: seat.unit_id, chair_unit_id: 0)
}

fn seat_frame(unit_id unit_id: Int, chair_unit_id chair_unit_id: Int) -> Frame {
  Frame(
    message_id: unit_seat_set.message_id,
    body: bit_stream.must(
      UnitSeatSet(unit_id:, chair_unit_id:, wait_for_unit: 0),
      unit_seat_set.encode,
    ),
  )
}

/// The log line of a request that is not answered.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    NotShown(unit_id:) ->
      "the sit on unit "
      <> int.to_string(unit_id)
      <> " is dropped: it is not in the player's picture"
    NotACreature(unit_id:) ->
      "the sit on unit "
      <> int.to_string(unit_id)
      <> " is dropped: it is another player's unit"
    ChairDead(unit_id:) ->
      "the sit on unit " <> int.to_string(unit_id) <> " is dropped: it is dead"
    ChairHostile(unit_id:) ->
      "the sit on unit "
      <> int.to_string(unit_id)
      <> " is dropped: it is hostile to the player"
    NotAChair(unit_id:, creature_id:) ->
      "the sit on unit "
      <> int.to_string(unit_id)
      <> " is dropped: creature "
      <> int.to_string(creature_id.value)
      <> " has no chair flag"
    TooFar(unit_id:) ->
      "the sit on unit "
      <> int.to_string(unit_id)
      <> " is dropped: it is out of range"
    PlayerDead -> "the sit is dropped: the player is dead"
    NotClientControlled ->
      "the sit is dropped: the client does not move the player itself"
    HeldByCrowdControl(state:) ->
      "the sit is dropped: crowd control state "
      <> int.to_string(state)
      <> " holds the player"
    FlagNotZero(value:) ->
      "the sit is dropped: its flag bit is "
      <> int.to_string(value)
      <> ", which the client always sends as 0"
    AlreadySeated(chair_unit_id:) ->
      "the sit is dropped: the player sits in the chair of unit "
      <> int.to_string(chair_unit_id)
    AlreadyClaiming(chair_unit_id:) ->
      "the sit is dropped: the map's answer for the chair of unit "
      <> int.to_string(chair_unit_id)
      <> " is out"
    SitEmoteWithoutSeat -> "the sit emote is dropped: the player is not seated"
  }
}

/// What the chair leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Chair",
      missing: "that a player who comes into sight of a claimed creature chair is told it is in use: the map tells a late viewer of a static chair only, so that client may click the chair and the map answers it taken",
    ),
    gap.Entry(
      area: "Chair",
      missing: "that other players see the sitter: the server tells the sitter's own client only",
    ),
    gap.Entry(
      area: "Chair",
      missing: "that a fight or a forced move stands the player up: the server stands the player up on the client's own request and on death, and the client's code names no other rule",
    ),
    gap.Entry(
      area: "Chair",
      missing: "the emotes the Lua emote command sends in 0x037E: the server answers none of them",
    ),
    gap.Entry(
      area: "Chair",
      missing: "that a player in a vehicle is refused a sit: the client sends 0x01AF first, which the vehicle step owns",
    ),
    gap.Entry(
      area: "Chair",
      missing: "the can-sit word of the chair's model and the attach point 0xC1 the client's sit needs: the server checks the chair flag of the creature row only",
    ),
  ]
}
