//// The random roll a player asks for (`genesis_prime/character/roll/roll`, the character rule's
//// `RollRequested` and the `Drawn` that answers its draw). Expected values come from these
//// places.
//// - `opcode.0x71b`, `0x14063f320`: the client sends a request only when the minimum is at most
////   the maximum (compared unsigned) and the maximum is below 0xf4241, so a request outside
////   that is one the client would not send, and the rule refuses it.
//// - `opcode.0x71c`, `0x14040aa40`: the result names the roller's realm and character, the
////   range asked and the result, and the client prints the roller's own name when the identity
////   is the player's. The client does not check the result against the range.
//// - The server's choices, each marked as a guess in the code: the server draws the number, both
////   ends included, and answers with its own identity whatever identity the request holds.
//// The draw is the rule's `Draw` and the `Drawn` that answers it, so a test hands the rule the
//// bytes it chooses.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_out.{type Out, Draw, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/character/roll/roll
import genesis_prime/data/message/random_roll_request.{RandomRollRequest}
import genesis_prime/data/message/random_roll_result
import genesis_prime/platform/random
import genesis_prime/platform/step/step.{LogWarning}
import gleam/int
import gleam/list
import gleam/set
import gleam/string
import qcheck
import support/character_rule_driver_support as driver
import support/friendship_support
import support/game_connection_support as connection_support
import tools/owned_test

/// What the client sends for the range: the identity and the result as zeros.
fn asked(min min: Int, max max: Int) -> character_message.Message {
  character_message.RollRequested(
    request: RandomRollRequest(realm: 0, character_id: 0, min:, max:, result: 0),
    own_realm: 1,
  )
}

/// The rule's outs for the request, then for the draw answered with `entropy`: the state the
/// request left, its outs, then the outs of the answer.
fn rolled(
  state state: State,
  rules rules: Rules,
  request request: character_message.Message,
  entropy entropy: BitArray,
) -> #(State, List(Out), List(Out)) {
  let #(waiting, asking) = driver.steps(state:, rules:, messages: [request])
  let #(_, answering) =
    driver.steps(state: waiting, rules:, messages: [
      character_message.Drawn(entropy:),
    ])
  #(waiting, asking, answering)
}

pub fn roll_draws_within_range_test() -> Nil {
  use <- owned_test.run(20_000)
  // 10,000 words of the connection's own stream, each taken through the ranges the client may
  // ask for: the number is never outside the range, and both ends are drawn.
  let #(_, bytes) =
    random.bytes(random: random.new(seed: <<"roll":utf8>>), count: 40_000)
  let words = random.words(bytes:)
  assert list.length(words) == 10_000 as "10,000 words were drawn"
  list.each(
    [
      #(1, 100),
      #(1, 6),
      #(0, 0),
      #(5, 5),
      #(0, 1),
      #(7, 8),
      #(0, 1_000_000),
      #(999_999, 1_000_000),
    ],
    fn(range) {
      let #(min, max) = range
      let numbers =
        list.map(words, fn(word) {
          roll.result(range: roll.Range(min:, max:), word:)
        })
      assert list.all(numbers, fn(number) { number >= min && number <= max })
        as "every number is in the range, both ends included"
      case max - min <= 7 {
        True -> {
          assert set.size(set.from_list(numbers)) == max - min + 1
            as "every number of a small range comes up in 10,000 draws, the ends too"
        }
        False -> Nil
      }
    },
  )
  // The lowest word gives the minimum and the highest the maximum; the middle word the middle.
  assert roll.result(range: roll.Range(min: 1, max: 100), word: 0) == 1
    as "the word 0 gives the minimum"
  assert roll.result(range: roll.Range(min: 1, max: 100), word: 0xFFFFFFFF)
    == 100
    as "the highest word gives the maximum"
  assert roll.result(range: roll.Range(min: 1, max: 100), word: 0x80000000)
    == 51
    as "the middle word gives the middle of the range"
  // Through the rule: the request asks for one word, and the answer holds the number.
  let #(state, rules) = friendship_support.a_player()
  let #(_, asking, answering) =
    rolled(state:, rules:, request: asked(min: 1, max: 100), entropy: <<
      0x80000000:32,
    >>)
  assert asking == [Draw(count: 4)] as "a request draws four bytes, one word"
  let assert [answer] =
    connection_support.decoded(
      driver.link_frames(outs: answering),
      0x071C,
      random_roll_result.decode,
    )
    as "the draw's answer writes one result"
  assert answer.result == 51 as "the middle word gives 51 in 1 to 100"
  use #(min, span, word) <- qcheck.given(qcheck.tuple3(
    qcheck.bounded_int(from: 0, to: 1_000_000),
    qcheck.bounded_int(from: 0, to: 1_000_000),
    qcheck.bounded_int(from: 0, to: 0xFFFFFFFF),
  ))
  let max = int.min(min + span, 1_000_000)
  let number = roll.result(range: roll.Range(min:, max:), word:)
  assert number >= min && number <= max
    as "any word gives a number in any range the client may ask"
}

pub fn roll_refuses_min_above_max_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = friendship_support.a_player()
  list.each(
    [#(101, 100), #(1, 0), #(0xFFFFFFFF, 0), #(1_000_000, 999_999)],
    fn(range) {
      let #(min, max) = range
      let #(after, outs) =
        driver.steps(state:, rules:, messages: [asked(min:, max:)])
      let assert [warning] = driver.warnings(outs:)
        as "a request the client would not send is logged once"
      assert string.contains(warning, int.to_string(min))
        && string.contains(warning, int.to_string(max))
        as "the line names the bounds"
      assert outs == [Log(level: LogWarning, text: warning)]
        as "nothing else is done: no draw and no frame"
      assert after == state as "the state does not change"
    },
  )
  // A minimum equal to the maximum is a range of one number, which the client sends.
  let #(_, asking) =
    driver.steps(state:, rules:, messages: [asked(min: 5, max: 5)])
  assert asking == [Draw(count: 4)] as "min equal to max is asked of the draw"
}

pub fn roll_refuses_max_over_one_million_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = friendship_support.a_player()
  let #(_, accepted) =
    driver.steps(state:, rules:, messages: [asked(min: 1, max: 1_000_000)])
  assert accepted == [Draw(count: 4)]
    as "opcode.0x71b: a maximum of 1,000,000 is below 0xf4241 and is asked of the draw"
  list.each([1_000_001, 0xFFFFFFFF], fn(max) {
    let #(after, outs) =
      driver.steps(state:, rules:, messages: [asked(min: 1, max:)])
    assert list.length(driver.warnings(outs:)) == 1
      && driver.link_frames(outs:) == []
      && !list.contains(outs, Draw(count: 4))
      as "a maximum of 0xf4241 or more is logged and nothing is drawn or written"
    assert after == state as "the state does not change"
  })
}

pub fn roll_answer_carries_roller_identity_and_range_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = friendship_support.a_player()
  let #(_, _, answering) =
    rolled(state:, rules:, request: asked(min: 10, max: 20), entropy: <<
      0x80000000:32,
    >>)
  let assert [answer] =
    connection_support.decoded(
      driver.link_frames(outs: answering),
      0x071C,
      random_roll_result.decode,
    )
    as "one result is written"
  assert answer
    == random_roll_result.RandomRollResult(
      realm: 1,
      character_id: friendship_support.own_number(state:),
      min: 10,
      max: 20,
      result: 15,
    )
    as "opcode.0x71c: the roller's realm and character, the range asked and the number drawn"
  assert driver.written_ids(outs: answering) == [0x071C]
    as "the result is the only frame the answer writes"
}

pub fn roll_request_ignores_identity_bytes_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = friendship_support.a_player()
  let other_identity =
    character_message.RollRequested(
      request: RandomRollRequest(
        realm: 77,
        character_id: 999_999,
        min: 3,
        max: 9,
        result: 123_456,
      ),
      own_realm: 1,
    )
  let #(_, _, answering) =
    rolled(state:, rules:, request: other_identity, entropy: <<0:32>>)
  let assert [answer] =
    connection_support.decoded(
      driver.link_frames(outs: answering),
      0x071C,
      random_roll_result.decode,
    )
    as "one result is written"
  assert answer.realm == 1
    && answer.character_id == friendship_support.own_number(state:)
    as "the answer names the session's own realm and character, not the bytes' identity"
  assert answer.result == 3 && answer.min == 3 && answer.max == 9
    as "the number is drawn, not the result the bytes held"
}
