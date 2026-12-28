//// The character's chairs and emotes.

import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{type Out, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/message as character_message
import genesis_prime/character/seat
import genesis_prime/data/message/chair_sit_request.{type ChairSitRequest}
import genesis_prime/data/message/emote_request.{type EmoteRequest}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, LogInfo, LogWarning}
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}

/// The client's 0x014E for the chair `request` names, judged by `seat.take_sit` against the
/// picture, the place, the life and what controls the player: a sit the client would not send
/// is logged and answered with nothing, and any other asks the map for the chair and waits for
/// its answer (`chair_answered`); nothing is written before it.
pub fn chair_sit_asked(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  request request: ChairSitRequest,
) -> #(State, List(Out)) {
  case
    seat.take_sit(
      request:,
      seated: state.seat,
      claiming: state.claiming,
      player: character_step.standing_of(state:, place: facts.place),
      facts:,
      tables: rules.tables,
    )
  {
    Error(refusal) ->
      character_step.intent_dropped(state:, seq:, text: seat.describe(refusal:))
    Ok(taken) ->
      character_step.intent_settled(
        state: State(..state, claiming: Some(taken.chair_unit_id)),
        seq:,
        before: [
          character_step.tells_map(
            state:,
            told: map_message.ClaimChair(
              unit: state.unit,
              chair_unit_id: taken.chair_unit_id,
            ),
          ),
        ],
        frames: [],
        told: character_step.quiet,
        copied: [],
      )
  }
}

/// The map's answer to a claim. A chair that is the player's seats the player and writes the
/// seat set; an answer for a claim the player no longer waits on (the player died while it was
/// out) gives the chair back and writes nothing.
pub fn chair_claimed(
  state state: State,
  facts facts: unit_facts.Facts,
  chair_unit_id chair_unit_id: Int,
) -> #(State, List(Out)) {
  case state.claiming == Some(chair_unit_id) {
    True -> {
      let taken = seat.Seat(unit_id: facts.own_unit_id, chair_unit_id:)
      character_step.writing(State(..state, seat: Some(taken), claiming: None), [
        seat.sit_frame(seat: taken),
      ])
    }
    False -> #(state, [
      release_chair(state:, chair_unit_id:),
      Log(
        level: LogInfo,
        text: "the map held the chair "
          <> int.to_string(chair_unit_id)
          <> " for the player, who is not asking for it, so it is released",
      ),
    ])
  }
}

/// The tell that gives the chair of unit `chair_unit_id` back to the map.
fn release_chair(state state: State, chair_unit_id chair_unit_id: Int) -> Out {
  character_step.tells_map(
    state:,
    told: map_message.ReleaseChair(unit: state.unit, chair_unit_id:),
  )
}

/// The client's 0x037E, read by `seat.emoted`: the stand-up of a seated player clears the seat
/// and writes the seat set to chair 0, a message the client would not send is logged, and any
/// other writes nothing.
pub fn emoted(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  request request: EmoteRequest,
) -> #(State, List(Out)) {
  let #(state, seated) = case seat.emoted(request:, seated: state.seat) {
    seat.Stands(frame:) -> stood(state:, frame:)
    seat.Unanswered -> #(state, [])
    seat.Refused(refusal:) -> #(state, [
      Log(level: LogWarning, text: seat.describe(refusal:)),
    ])
  }
  // Only an aimed emote that a slot names asks the unit what it is aimed at (`opcode.0x37e`).
  let asks =
    request.has_target == 1
    && achievement_earn.emote_named(
      tables: rules.tables,
      emote_id: request.emote_id,
    )
  use <- bool.guard(when: !asks, return: #(state, seated))
  let #(state, probed) =
    character_step.fired(
      state:,
      trigger: character_message.EmoteAt(
        emote_id: request.emote_id,
        target_unit_id: request.target_unit_id,
      ),
    )
  #(state, list.append(seated, probed))
}

/// The emote `emote_id` aimed at the unit `target_unit_id`, as the unit's facts show it: a
/// creature owes the achievements a slot of which names it with the emote, anything else nothing.
pub fn emoted_at(
  state state: State,
  rules rules: Rules,
  facts facts: unit_facts.Facts,
  emote_id emote_id: Int,
  target_unit_id target_unit_id: Int,
) -> State {
  case dict.get(facts.units, target_unit_id) {
    Ok(unit_facts.Creature(talkable:)) ->
      character_step.achievements_owed_by(state:, rules:, subjects: [
        achievement_earn.EmotedAt(
          emote_id:,
          creature_id: talkable.creature_id.value,
        ),
      ])
    Ok(unit_facts.Object(..)) | Ok(unit_facts.AnotherPlayer(..)) | Error(Nil) ->
      state
  }
}

/// The seat of the player ends: the seat set to chair 0 is written and the chair goes back to
/// the map, which tells every connection that shows it, the sitter's too.
pub fn stood(state state: State, frame frame: Frame) -> #(State, List(Out)) {
  let released = case state.seat {
    Some(seat.Seat(chair_unit_id:, ..)) -> [
      release_chair(state:, chair_unit_id:),
    ]
    None -> []
  }
  let #(state, written) =
    character_step.writing(State(..state, seat: None), [frame])
  #(state, list.append(released, written))
}
