//// A player clicks a chair, sits, and stands up on the client's own request: what the
//// character's rule answers to the client's 0x014E (the sit) and 0x037E (the emote the client
//// sends to play a sit emote and to end one). Expected values come from these places.
//// - `opcode.0x14e`: the client sends 0x014E only from RequestSit (0x1403a0f80) after
////   ChairClick (0x14039d8b0): the controlled unit alive (`0x1403a0f80`), no crowd control
////   state whose CCStates flags hold bit 2 (`0x14045e630`), the unit moved by the client
////   itself (`unit.0xd50`), the chair a Creature2 whose activationFlags hold 0x200000
////   (`0x140479560.chair_kind`), shown (`0x14039d2c0`) and in the click's range 0.1
////   (`0x1403ebe80`). Its one flag bit is always 0 (`0x14007aea0`).
//// - `opcode.0x8cf`, `0x14047fc40`: the answer is 0x08CF {player unit, chair unit, 0}; the
////   chair 0 stands the player up. The client then sends a 0x037E {366 to 370, seed, 0, 0, 1}
////   (`opcode.0x37e.sit`) and, to end an emote, a 0x037E with every field 0 (`0x1403a2550`).
//// - The map holds one claim per chair (`genesis_prime/map/map`): a sit is asked of the map
////   (`ClaimChair`) and the player sits, and is written the 0x08CF, only when the map answers
////   `ChairClaimed`; `ChairRefused` writes nothing. A stand or a death tells the map `ReleaseChair`.
////   The claim is never saved: a rejoin builds the player's state from the entry, with no seat and
////   no claim. The client drops its own chair click while the chair's in-use word is set
////   (`unit.0x1e4.seated_chair`, `0x14047a060.chair_click`), so it sends no second 0x014E for a
////   chair it sits in; a second one while the claim is out is a request it would not send.
//// - Marked guesses: the sit range of 3.1 (the click's 0.1 and the 3.0 a request may add on
////   the 0x07EA path), the stand on death, the refusal of a second sit and that a move does
////   not stand the player.
//// - The rows (the fixture): Creature2 57200 and 57201 (activationFlags 0x200000 and more,
////   faction 219, Friendly to both player factions) are chairs; 56722 (Weapons Crafting
////   Station, faction 219, activationFlags 0) is not. The CCStates rows whose flags hold bit 2 are 0, 1, 2,
////   7, 8, 12, 16, 17, 18, 19 and 26; the other 17 of the 28 rows do not.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/character/seat.{Seat}
import genesis_prime/character/world_entry
import genesis_prime/connection/intent
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chair_sit_request.{ChairSitRequest}
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/message/emote_request.{EmoteRequest}
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{ConnectionId, LogInfo}
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/player/map_answer
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/movement/movement
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/place_support
import support/trainer_support as trainers
import tools/owned_test
import unit/cast/cast_support

/// Creature2 57200: a chair (activationFlags 2100224).
const chair = 57_200

/// Creature2 57201: a second chair.
const another_chair = 57_201

/// Creature2 56722, a Weapons Crafting Station of faction 219: activationFlags 0.
const no_chair = 56_722

/// The unit the chair is in a picture (`trainers.unit`).
const chair_unit = 40

/// A second unit of the picture that holds the second chair.
const second_chair_unit = 41

/// The CCStates rows whose flags hold bit 2 (the fixture's CCStates.tsv).
const blocking_states = [0, 1, 2, 7, 8, 12, 16, 17, 18, 19, 26]

/// The CCStates rows of the fixture.
const all_states = 28

/// The edge gap a sit is answered up to (marked guess: 0.1 and the 3.0 a request may add).
const range = 3.1

/// The 0x08CF body {player 4001, chair 40, 0}: the player's unit id is `facts_support.own_unit_id`.
const sat_body = <<0xa1, 0x0f, 0x00, 0x00, 0x28, 0x00, 0x00, 0x00, 0x00>>

/// The 0x08CF body {player 4001, 0, 0}.
const stood_body = <<0xa1, 0x0f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00>>

fn sat_frame() -> frame.Frame {
  Frame(message_id: 0x08CF, body: sat_body)
}

fn stood_frame() -> frame.Frame {
  Frame(message_id: 0x08CF, body: stood_body)
}

fn player() -> #(driver.Player, Rules) {
  driver.a_medic_at(level: 10)
}

/// `player` holding nothing, so its death wears no gear and tells the unit of no items.
fn player_without_gear() -> #(driver.Player, Rules) {
  let #(entered, rules) = player()
  let character = character.State(..entered.character, items: [])
  #(driver.Player(..entered, character:), rules)
}

/// The facts of a picture with the chair as an object `gap` from the player's edge.
fn facts_with_the_chair(gap gap: Float) -> unit_facts.Facts {
  facts_support.at(
    picture: trainers.object_picture(creature_id: chair, gap:),
    now_ms: 0,
  )
}

fn the_player_is_dead(facts facts: unit_facts.Facts) -> unit_facts.Facts {
  unit_facts.Facts(
    ..facts,
    life: unit_facts.OwnLife(dead: True, in_combat: False, saved_health: 0),
  )
}

fn the_player_is_held_by(
  facts facts: unit_facts.Facts,
  states states: List(Int),
) -> unit_facts.Facts {
  unit_facts.Facts(
    ..facts,
    control: unit_facts.OwnControl(
      client_moves: True,
      held_states: list.map(states, crowd_control_state.from_value),
    ),
  )
}

/// The client's 0x014E as the link hands it to the character, with the facts.
fn sit_asked(
  chair_unit_id chair_unit_id: Int,
  always_zero always_zero: Int,
  facts facts: unit_facts.Facts,
) -> character_message.Message {
  let body =
    bit_stream.must(
      ChairSitRequest(chair_unit_id:, always_zero:),
      chair_sit_request.encode,
    )
  let assert Ok(asked) = intent.for_character(message_id: 0x014E, body:)
    as "the body is one the client's reader accepts"
  character_message.Forwarded(seq: 1, intent: asked, facts:)
}

/// The client's 0x037E as the connection hands it to the character.
fn emote_asked(
  emote_id emote_id: Int,
  seed seed: Int,
  target_unit_id target_unit_id: Int,
  has_target has_target: Int,
  silent silent: Int,
) -> character_message.Message {
  character_message.Emoted(request: EmoteRequest(
    emote_id:,
    seed:,
    target_unit_id:,
    has_target:,
    silent:,
  ))
}

fn stand_asked() -> character_message.Message {
  emote_asked(emote_id: 0, seed: 0, target_unit_id: 0, has_target: 0, silent: 0)
}

fn step(
  state state: State,
  rules rules: Rules,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [message])
}

/// The map's answer that the chair of unit `chair_unit_id` is the player's, as the unit hands it
/// to the character with the picture's facts.
fn claimed_notice(
  entered entered: driver.Player,
  chair_unit_id chair_unit_id: Int,
) -> character_message.Message {
  character_message.Event(
    from: entered.unit.address,
    facts: facts_with_the_chair(gap: 1.0),
    event: character_message.MapAnswered(answer: map_answer.ChairClaimed(
      chair_unit_id:,
    )),
  )
}

/// The map's answer that the chair of unit `chair_unit_id` has a holder.
fn refused_notice(
  entered entered: driver.Player,
  chair_unit_id chair_unit_id: Int,
) -> character_message.Message {
  character_message.Event(
    from: entered.unit.address,
    facts: facts_with_the_chair(gap: 1.0),
    event: character_message.MapAnswered(answer: map_answer.ChairRefused(
      chair_unit_id:,
    )),
  )
}

/// The messages the outs send the unit, in order.
fn unit_messages(outs outs: List(Out)) -> List(unit_message.CharacterMessage) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(message) -> Ok(message)
      _ -> Error(Nil)
    }
  })
}

/// The sit of the free chair in range, as the client sends it.
fn sit_in_range() -> character_message.Message {
  sit_asked(
    chair_unit_id: chair_unit,
    always_zero: 0,
    facts: facts_with_the_chair(gap: 1.0),
  )
}

/// The state of a player who sits in the chair (the free chair in range): its sit is asked of the
/// map and the map answers `ChairClaimed`.
fn seated(entered entered: driver.Player, rules rules: Rules) -> State {
  let #(claiming, _) =
    step(state: entered.character, rules:, message: sit_in_range())
  let #(state, _) =
    step(
      state: claiming,
      rules:,
      message: claimed_notice(entered:, chair_unit_id: chair_unit),
    )
  assert state.seat == Some(Seat(unit_id: 4001, chair_unit_id: chair_unit))
    as "the sit of the free chair in range, answered claimed, seats the player"
  state
}

/// Asserts a sit that is asked of the map: no frame, no seat yet, the claim waiting, and the one
/// `ClaimChair` of the unit.
fn assert_claim_asked(
  entered entered: driver.Player,
  after after: #(State, List(Out)),
  why why: String,
) -> Nil {
  let #(state, outs) = after
  assert unit_messages(outs:)
    == [
      unit_message.TellMap(
        from: entered.character.address,
        told: map_message.ClaimChair(
          unit: entered.character.unit,
          chair_unit_id: chair_unit,
        ),
      ),
    ]
    as { why <> ": the map is asked for the chair" }
  assert driver.settled_frames(outs:) == [] && driver.link_frames(outs:) == []
    as { why <> ": nothing is written to the client before the map answers" }
  assert driver.warnings(outs:) == [] as { why <> ": nothing is logged" }
  assert state.seat == None as { why <> ": no seat before the answer" }
  assert state.claiming == Some(chair_unit)
    as { why <> ": the claim is waiting" }
}

/// Asserts the request is dropped: one warning with the refusal's text, no frame, the seat as it
/// was.
fn assert_dropped(
  before before: State,
  after after: #(State, List(Out)),
  refusal refusal: seat.Refusal,
  why why: String,
) -> Nil {
  let #(state, outs) = after
  assert driver.warnings(outs:) == [seat.describe(refusal:)]
    as { why <> ": one warning names the refusal" }
  assert driver.settled_frames(outs:) == []
    as { why <> ": nothing is settled to the client" }
  assert driver.link_frames(outs:) == []
    as { why <> ": nothing is written to the client" }
  assert state.seat == before.seat as { why <> ": the seat is as it was" }
  assert state.claiming == before.claiming
    as { why <> ": the claim is as it was" }
  assert unit_messages(outs:) == [] as { why <> ": the map is asked nothing" }
}

pub fn seat_free_chair_in_range_answers_set_chair_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let before = entered.character
  list.each(
    [
      #(chair, 1.0, "a chair an edge gap of 1.0 away"),
      #(another_chair, 0.0, "a chair against the player"),
    ],
    fn(row) {
      let #(creature_id, gap, why) = row
      let facts =
        facts_support.at(
          picture: trainers.object_picture(creature_id:, gap:),
          now_ms: 0,
        )
      let asked =
        step(
          state: before,
          rules:,
          message: sit_asked(chair_unit_id: chair_unit, always_zero: 0, facts:),
        )
      assert_claim_asked(entered:, after: asked, why:)
      let #(state, outs) =
        step(
          state: asked.0,
          rules:,
          message: claimed_notice(entered:, chair_unit_id: chair_unit),
        )
      assert driver.link_frames(outs:) == [sat_frame()]
        as { why <> ": the answer is 0x08CF {player, chair, 0}" }
      assert driver.warnings(outs:) == [] as { why <> ": nothing is logged" }
      assert state.seat == Some(Seat(unit_id: 4001, chair_unit_id: chair_unit))
        as { why <> ": the seat is held" }
      assert state.claiming == None as { why <> ": the claim is done" }
    },
  )
  // A chair that is a creature in the picture sits the player too.
  let facts =
    facts_support.at(
      picture: trainers.picture(creature_id: chair, gap: 1.0, alive: True),
      now_ms: 0,
    )
  let asked =
    step(
      state: before,
      rules:,
      message: sit_asked(chair_unit_id: chair_unit, always_zero: 0, facts:),
    )
  assert_claim_asked(entered:, after: asked, why: "a living creature chair")
  let #(state, outs) =
    step(
      state: asked.0,
      rules:,
      message: claimed_notice(entered:, chair_unit_id: chair_unit),
    )
  assert driver.link_frames(outs:) == [sat_frame()]
    as "a living creature chair answers the same"
  assert state.seat == Some(Seat(unit_id: 4001, chair_unit_id: chair_unit))
    as "a living creature chair seats the player"
}

pub fn seat_sit_emote_from_seated_player_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let sitting = seated(entered:, rules:)
  list.each([366, 367, 368, 369, 370], fn(emote_id) {
    let #(state, outs) =
      step(
        state: sitting,
        rules:,
        message: emote_asked(
          emote_id:,
          seed: 5,
          target_unit_id: 0,
          has_target: 0,
          silent: 1,
        ),
      )
    assert outs == [] as "the sit emote of a seated player answers nothing"
    assert state == sitting
      as "the sit emote of a seated player changes nothing"
  })
}

pub fn seat_sit_emote_from_unseated_player_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let before = entered.character
  list.each([366, 367, 368, 369, 370], fn(emote_id) {
    assert_dropped(
      before:,
      after: step(
        state: before,
        rules:,
        message: emote_asked(
          emote_id:,
          seed: 5,
          target_unit_id: 0,
          has_target: 0,
          silent: 1,
        ),
      ),
      refusal: seat.SitEmoteWithoutSeat,
      why: "the sit emote " <> "of a player who sits in no chair",
    )
  })
  // The emotes just outside 366 to 370 are other emotes: no answer, no warning.
  list.each([365, 371], fn(emote_id) {
    let #(state, outs) =
      step(
        state: before,
        rules:,
        message: emote_asked(
          emote_id:,
          seed: 5,
          target_unit_id: 0,
          has_target: 0,
          silent: 1,
        ),
      )
    assert outs == [] as "an emote outside the sit emotes is not answered"
    assert state == before as "an emote outside the sit emotes changes nothing"
  })
}

pub fn seat_stand_on_emote_all_zero_answers_chair_0_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let sitting = seated(entered:, rules:)
  let #(state, outs) = step(state: sitting, rules:, message: stand_asked())
  assert driver.link_frames(outs:) == [stood_frame()]
    as "the answer is 0x08CF {player, 0}"
  assert driver.warnings(outs:) == [] as "nothing is logged"
  assert state.seat == None as "the seat is cleared"
  // A second stand request finds no seat.
  let #(_, outs) = step(state:, rules:, message: stand_asked())
  assert outs == [] as "the player stands once"
}

/// Each tell of the character to the map names the unit address the character holds
/// (`State.unit`) and is sent under the character's own address: a claim and a release of a
/// chair and a line said.
pub fn a_character_tell_carries_the_units_address_the_character_holds_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let sitting = seated(entered:, rules:)
  let rows = [
    #(
      "a claim of a chair",
      step(state: entered.character, rules:, message: sit_in_range()),
      fn(told) {
        case told {
          map_message.ClaimChair(unit:, ..) -> Ok(unit)
          _ -> Error(Nil)
        }
      },
    ),
    #(
      "a release of a chair",
      step(state: sitting, rules:, message: stand_asked()),
      fn(told) {
        case told {
          map_message.ReleaseChair(unit:, ..) -> Ok(unit)
          _ -> Error(Nil)
        }
      },
    ),
    #(
      "a line said",
      step(
        state: entered.character,
        rules:,
        message: driver.said_by_the_player(chat_channel.Say, 0, "Hello"),
      ),
      fn(told) {
        case told {
          map_message.Say(from:, ..) -> Ok(from)
          _ -> Error(Nil)
        }
      },
    ),
  ]
  list.each(rows, fn(row) {
    let #(kind, after, address_of) = row
    let #(_, outs) = after
    let tells =
      list.filter_map(outs, fn(out) {
        case out {
          ToUnit(unit_message.TellMap(from:, told:)) ->
            result.map(address_of(told), fn(unit) { #(from, unit) })
          _ -> Error(Nil)
        }
      })
    assert tells == [#(entered.character.address, entered.character.unit)]
      as { kind <> ": one tell, from the character, naming the unit it holds" }
  })
}

pub fn stand_emits_release_chair_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let sitting = seated(entered:, rules:)
  let #(state, outs) = step(state: sitting, rules:, message: stand_asked())
  assert unit_messages(outs:)
    == [
      unit_message.TellMap(
        from: entered.character.address,
        told: map_message.ReleaseChair(
          unit: entered.character.unit,
          chair_unit_id: chair_unit,
        ),
      ),
    ]
    as "the stand frees the chair in the map, which writes the sitter's {chair, 0} too"
  assert state.seat == None && state.claiming == None
    as "no seat and no claim are left"
  let #(_, outs) = step(state:, rules:, message: stand_asked())
  assert unit_messages(outs:) == []
    as "a stand of a player that does not sit frees nothing"
}

pub fn seat_stand_request_from_unseated_player_is_ignored_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let before = entered.character
  let #(state, outs) = step(state: before, rules:, message: stand_asked())
  assert outs == [] as "a cast or a move sends it; no answer, no warning"
  assert state == before as "nothing changes"
}

pub fn seat_death_stands_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let died =
    character_message.Event(
      from: entered.unit.address,
      facts: the_player_is_dead(facts: facts_support.none()),
      event: character_message.Died,
    )
  let sitting = seated(entered:, rules:)
  let #(state, outs) = step(state: sitting, rules:, message: died)
  assert driver.link_frames(outs:) == [stood_frame()]
    as "a seated player that dies is stood up: 0x08CF {player, 0}"
  assert state.seat == None as "the seat is cleared"
  let #(state, outs) = step(state: entered.character, rules:, message: died)
  assert driver.link_frames(outs:) == []
    as "a player that does not sit is told nothing"
  assert state.seat == None as "an unseated player stays unseated"
}

pub fn death_emits_release_chair_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player_without_gear()
  let died =
    character_message.Event(
      from: entered.unit.address,
      facts: the_player_is_dead(facts: facts_support.none()),
      event: character_message.Died,
    )
  let sitting = seated(entered:, rules:)
  let #(state, outs) = step(state: sitting, rules:, message: died)
  assert unit_messages(outs:)
    == [
      unit_message.TellMap(
        from: entered.character.address,
        told: map_message.ReleaseChair(
          unit: entered.character.unit,
          chair_unit_id: chair_unit,
        ),
      ),
    ]
    as "a seated player that dies frees its chair in the map"
  assert state.seat == None && state.claiming == None
    as "no seat and no claim are left"
  let #(_, outs) = step(state: entered.character, rules:, message: died)
  assert unit_messages(outs:) == []
    as "a player that does not sit frees nothing"
  // A death while the map's answer is out: the claim is dropped, and the answer that comes after
  // is given back (`claimed_notice_writes_sit_frame_and_sets_seat_test`).
  let #(claiming, _) =
    step(state: entered.character, rules:, message: sit_in_range())
  let #(dead, outs) = step(state: claiming, rules:, message: died)
  assert dead.claiming == None && unit_messages(outs:) == []
    as "a death while the claim is out drops the claim; the map has not answered, so it holds nothing yet"
}

pub fn seat_other_emote_gets_no_answer_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let unseated = entered.character
  let sitting = seated(entered:, rules:)
  list.each(
    [
      #(16, 5, 0, 0, 0, "an emote with no target"),
      #(16, 5, 7, 1, 0, "an emote at a target"),
      #(366, 5, 0, 0, 0, "a sit emote that is not silent"),
      #(366, 5, 7, 1, 1, "a sit emote at a target"),
      #(0, 5, 0, 0, 0, "an end of emote with a seed"),
    ],
    fn(row) {
      let #(emote_id, seed, target_unit_id, has_target, silent, why) = row
      let message =
        emote_asked(emote_id:, seed:, target_unit_id:, has_target:, silent:)
      let #(state, outs) = step(state: unseated, rules:, message:)
      assert outs == [] as { why <> ": no answer when the player is up" }
      assert state == unseated as { why <> ": nothing changes when up" }
      let #(state, outs) = step(state: sitting, rules:, message:)
      assert outs == [] as { why <> ": no answer when the player sits" }
      assert state == sitting as { why <> ": the seat stays" }
    },
  )
}

pub fn seat_refused_for_unit_without_chair_flag_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let before = entered.character
  // A creature whose row has no 0x200000.
  assert_dropped(
    before:,
    after: step(
      state: before,
      rules:,
      message: sit_asked(
        chair_unit_id: chair_unit,
        always_zero: 0,
        facts: facts_support.at(
          picture: trainers.object_picture(creature_id: no_chair, gap: 1.0),
          now_ms: 0,
        ),
      ),
    ),
    refusal: seat.NotAChair(
      unit_id: chair_unit,
      creature_id: Creature2Id(no_chair),
    ),
    why: "a creature without the chair flag",
  )
  // Another player's unit is no creature.
  assert_dropped(
    before:,
    after: step(
      state: before,
      rules:,
      message: sit_asked(
        chair_unit_id: trainers.another_player,
        always_zero: 0,
        facts: facts_with_the_chair(gap: 1.0),
      ),
    ),
    refusal: seat.NotACreature(unit_id: trainers.another_player),
    why: "another player's unit",
  )
  // A unit id the picture does not hold.
  assert_dropped(
    before:,
    after: step(
      state: before,
      rules:,
      message: sit_asked(
        chair_unit_id: 999,
        always_zero: 0,
        facts: facts_with_the_chair(gap: 1.0),
      ),
    ),
    refusal: seat.NotShown(unit_id: 999),
    why: "an unknown unit id",
  )
}

pub fn seat_refused_for_unit_not_shown_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let before = entered.character
  assert_dropped(
    before:,
    after: step(
      state: before,
      rules:,
      message: sit_asked(
        chair_unit_id: chair_unit,
        always_zero: 0,
        facts: facts_support.none(),
      ),
    ),
    refusal: seat.NotShown(unit_id: chair_unit),
    why: "a chair the player's picture does not hold",
  )
}

pub fn seat_refused_out_of_range_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let before = entered.character
  list.each(
    [
      #(1.0, True, "inside the range"),
      #(range -. 0.01, True, "just inside the range of 3.1"),
      #(range +. 0.01, False, "just outside the range of 3.1"),
      #(20.0, False, "far outside the range"),
    ],
    fn(row) {
      let #(gap, sits, why) = row
      let after =
        step(
          state: before,
          rules:,
          message: sit_asked(
            chair_unit_id: chair_unit,
            always_zero: 0,
            facts: facts_with_the_chair(gap:),
          ),
        )
      case sits {
        True -> assert_claim_asked(entered:, after:, why:)
        False ->
          assert_dropped(
            before:,
            after:,
            refusal: seat.TooFar(unit_id: chair_unit),
            why:,
          )
      }
    },
  )
}

pub fn seat_refused_for_dead_player_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let before = entered.character
  assert_dropped(
    before:,
    after: step(
      state: before,
      rules:,
      message: sit_asked(
        chair_unit_id: chair_unit,
        always_zero: 0,
        facts: the_player_is_dead(facts: facts_with_the_chair(gap: 1.0)),
      ),
    ),
    refusal: seat.PlayerDead,
    why: "a dead player",
  )
}

pub fn seat_refused_for_player_not_client_controlled_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let before = entered.character
  let facts =
    unit_facts.Facts(
      ..facts_with_the_chair(gap: 1.0),
      control: unit_facts.OwnControl(client_moves: False, held_states: []),
    )
  assert_dropped(
    before:,
    after: step(
      state: before,
      rules:,
      message: sit_asked(chair_unit_id: chair_unit, always_zero: 0, facts:),
    ),
    refusal: seat.NotClientControlled,
    why: "a player the client does not move",
  )
}

pub fn seat_refused_under_crowd_control_flag_02_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(entered, rules) = player()
  let before = entered.character
  list.each(
    int.range(from: 0, to: all_states, with: [], run: fn(rows, state_id) {
      [state_id, ..rows]
    })
      |> list.reverse,
    fn(state_id) {
      let after =
        step(
          state: before,
          rules:,
          message: sit_asked(
            chair_unit_id: chair_unit,
            always_zero: 0,
            facts: the_player_is_held_by(
              facts: facts_with_the_chair(gap: 1.0),
              states: [state_id],
            ),
          ),
        )
      case list.contains(blocking_states, state_id) {
        True ->
          assert_dropped(
            before:,
            after:,
            refusal: seat.HeldByCrowdControl(state: state_id),
            why: "CCStates row " <> "with flag 2",
          )
        False ->
          assert_claim_asked(
            entered:,
            after:,
            why: "a CCStates row without flag 2 lets the player ask for the chair",
          )
      }
    },
  )
}

pub fn seat_refused_when_already_seated_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let sitting = seated(entered:, rules:)
  let picture = trainers.object_picture(creature_id: chair, gap: 1.0)
  let assert Ok(second) = dict.get(picture, chair_unit)
    as "the picture holds the chair"
  let facts =
    facts_support.at(
      picture: dict.insert(picture, second_chair_unit, second),
      now_ms: 0,
    )
  assert_dropped(
    before: sitting,
    after: step(
      state: sitting,
      rules:,
      message: sit_asked(
        chair_unit_id: second_chair_unit,
        always_zero: 0,
        facts:,
      ),
    ),
    refusal: seat.AlreadySeated(chair_unit_id: chair_unit),
    why: "a second sit while seated",
  )
}

pub fn seat_refused_for_nonzero_bool_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let before = entered.character
  assert_dropped(
    before:,
    after: step(
      state: before,
      rules:,
      message: sit_asked(
        chair_unit_id: chair_unit,
        always_zero: 1,
        facts: facts_with_the_chair(gap: 1.0),
      ),
    ),
    refusal: seat.FlagNotZero(value: 1),
    why: "a flag bit of 1",
  )
}

pub fn seat_movement_does_not_stand_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let sitting = seated(entered:, rules:)
  let #(state, outs) =
    step(
      state: sitting,
      rules:,
      message: character_message.Event(
        from: entered.unit.address,
        facts: facts_with_the_chair(gap: 1.0),
        event: character_message.Moved,
      ),
    )
  assert state.seat == Some(Seat(unit_id: 4001, chair_unit_id: chair_unit))
    as "a move leaves the seat"
  assert !list.contains(
    cast_support.ids(frames: driver.link_frames(outs:)),
    0x08CF,
  )
    as "a move writes no seat change"
  assert !list.contains(
    cast_support.ids(frames: driver.settled_frames(outs:)),
    0x08CF,
  )
    as "a move settles no seat change"
}

pub fn claimed_notice_writes_sit_frame_and_sets_seat_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let #(claiming, _) =
    step(state: entered.character, rules:, message: sit_in_range())
  let #(state, outs) =
    step(
      state: claiming,
      rules:,
      message: claimed_notice(entered:, chair_unit_id: chair_unit),
    )
  assert driver.link_frames(outs:) == [sat_frame()]
    as "the map's answer writes 0x08CF {player, chair, 0} (`opcode.0x8cf`)"
  assert state.seat == Some(Seat(unit_id: 4001, chair_unit_id: chair_unit))
    as "the player sits in the chair"
  assert state.claiming == None as "the claim is done"
  assert unit_messages(outs:) == [] as "the map is asked nothing more"
  assert driver.warnings(outs:) == [] as "nothing is logged"
}

pub fn died_clears_claiming_and_a_late_claimed_notice_sends_release_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player_without_gear()
  let #(claiming, _) =
    step(state: entered.character, rules:, message: sit_in_range())
  let #(dead, outs) =
    step(
      state: claiming,
      rules:,
      message: character_message.Event(
        from: entered.unit.address,
        facts: the_player_is_dead(facts: facts_support.none()),
        event: character_message.Died,
      ),
    )
  assert dead.claiming == None && dead.seat == None
    as "a death while the claim is out drops the claim"
  assert unit_messages(outs:) == []
    as "the map has not answered, so it is told nothing yet"
  // The answer that was out comes after the death: the claim it answers is not the player's, so
  // the chair the map holds for it is given back, with one info line, and nothing is written.
  let #(state, outs) =
    step(
      state: dead,
      rules:,
      message: claimed_notice(entered:, chair_unit_id: chair_unit),
    )
  assert driver.link_frames(outs:) == []
    && driver.settled_frames(outs:) == []
    && state.seat == None
    && state.claiming == None
    as "a player that is no longer asking is not seated"
  assert unit_messages(outs:)
    == [
      unit_message.TellMap(
        from: entered.character.address,
        told: map_message.ReleaseChair(
          unit: entered.character.unit,
          chair_unit_id: chair_unit,
        ),
      ),
    ]
    as "and the chair the map holds for it is freed"
  assert list.map(driver.logs(outs:), fn(line) { line.0 }) == [LogInfo]
    as "the late answer is no fault of the map or the player: one info line, no warning or error"
}

pub fn taken_notice_writes_nothing_and_clears_claiming_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let #(claiming, _) =
    step(state: entered.character, rules:, message: sit_in_range())
  let #(state, outs) =
    step(
      state: claiming,
      rules:,
      message: refused_notice(entered:, chair_unit_id: chair_unit),
    )
  assert outs == []
    as "the refusal writes nothing, logs nothing and asks nothing"
  assert state.claiming == None && state.seat == None
    as "the player neither sits nor waits"
  let asked = step(state:, rules:, message: sit_in_range())
  assert_claim_asked(entered:, after: asked, why: "a new sit after the refusal")
}

pub fn second_click_while_claiming_is_dropped_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(entered, rules) = player()
  let #(claiming, _) =
    step(state: entered.character, rules:, message: sit_in_range())
  let facts = facts_with_the_chair(gap: 1.0)
  list.each(
    [
      #(chair_unit, "the same chair again"),
      #(second_chair_unit, "another chair"),
    ],
    fn(row) {
      let #(chair_unit_id, why) = row
      assert_dropped(
        before: claiming,
        after: step(
          state: claiming,
          rules:,
          message: sit_asked(chair_unit_id:, always_zero: 0, facts:),
        ),
        refusal: seat.AlreadyClaiming(chair_unit_id: chair_unit),
        why: "a second sit while the map's answer is out, " <> why,
      )
    },
  )
}

pub fn map_lost_rejoin_clears_seat_and_claiming_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let #(_, played, entered) =
    world_entry_support.entering_played(class_id: 4, level: 3)
  let place =
    place_support.at(
      world_id: 426,
      world_zone_id: 648,
      x: 4098.16015625,
      y: -665.9780883789062,
      z: -5165.10009765625,
    )
  // The map ran out with the player in a chair and with a claim out: the map that comes back
  // holds no claim, and the player's state is built from the entry, which has neither.
  list.each(
    [
      #(
        character.State(
          ..played,
          seat: Some(Seat(unit_id: 4001, chair_unit_id: chair_unit)),
        ),
        "a seated player",
      ),
      #(
        character.State(..played, claiming: Some(chair_unit)),
        "a player whose claim is out",
      ),
    ],
    fn(row) {
      let #(held, why) = row
      let assert Ok(#(state, _)) =
        world_entry.rejoining(
          character: held,
          moving: movement.is_moving(state: entered.movement),
          place:,
          health: None,
          told: None,
          connection: ConnectionId(1),
          tables:,
          visibility: dict.new(),
          origin: world_entry_support.origin(),
        )
        as "the character entered once, so the tables hold the rows its unit starts from"
      let rejoined =
        world_entry_support.played_in(joined: world_entry_support.joined_state(
          state:,
          tables:,
          character: played.loaded,
          place:,
          now: world_entry_support.now(),
        ))
      assert rejoined.character.seat == None
        && rejoined.character.claiming == None
        as { why <> ": the rejoined player holds no seat and no claim" }
    },
  )
}
