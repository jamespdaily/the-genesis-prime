//// How the item sweep reads what the server answered to one use: the spell's answer from the
//// frames inside the reply window (`spell_sweep/answer`), and what became of the item from the
//// item frames 0x148 (removed) and 0x17F (count changed).

import bots/item_sweep/answer.{Kept, NotGranted, NotSent, Removed, Used}
import bots/sitting_bot/effects
import bots/spell_sweep/answer.{Cast, Confirmed, NoAnswer, Refused, Timed} as spell_answer
import genesis_prime/data/message/item_count_changed.{ItemCountChanged}
import genesis_prime/data/message/item_removed.{ItemRemoved}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/option.{Some}
import support/sitting_effect_support
import tools/owned_test

/// The player's unit, the use's client id and server id, Spell4 28 the spell cast, and the guid
/// of the granted item and the count it was granted with.
const player = 0x3001

const client_cast_id = 50

const server_cast_id = 7

const spell = 28

const sent_ms = 10_000

const item_guid = 0x7001

const granted = 3

fn started(at_ms at_ms: Int) -> spell_answer.Timed {
  Timed(
    at_ms:,
    effect: sitting_effect_support.cast_started(
      cast_id: server_cast_id,
      spell4_id: spell,
      caster_unit_id: player,
    ),
  )
}

fn went(at_ms at_ms: Int) -> spell_answer.Timed {
  Timed(
    at_ms:,
    effect: sitting_effect_support.cast_went(
      cast_id: server_cast_id,
      spell4_id: spell,
      rows: [
        #(player, [
          sitting_effect_support.hit(
            amount: 10,
            overkill: 0,
            absorbed: 0,
            shield_absorbed: 0,
          ),
        ]),
      ],
    ),
  )
}

fn refused(result result: Int) -> spell_answer.Timed {
  Timed(
    at_ms: sent_ms + 40,
    effect: effects.PressRefused(client_cast_id:, spell4_id: spell, result:),
  )
}

fn removed_frame(guid guid: Int) -> Frame {
  let assert Ok(body) =
    item_removed.encode(ItemRemoved(item_guid: guid, reason: 0))
    as "0x148 encodes"
  Frame(message_id: item_removed.message_id, body:)
}

fn count_frame(guid guid: Int, count count: Int) -> Frame {
  let assert Ok(body) =
    item_count_changed.encode(ItemCountChanged(
      item_guid: guid,
      count:,
      reason: 0,
    ))
    as "0x17F encodes"
  Frame(message_id: item_count_changed.message_id, body:)
}

fn classified(
  seen seen: List(spell_answer.Timed),
  frames frames: List(Frame),
) -> answer.Answer {
  answer.classify(
    client_cast_id:,
    spell4_id: spell,
    sent_ms:,
    seen:,
    frames:,
    item_guid:,
    granted_count: granted,
  )
}

/// A use is the spell's answer and the item's: a start (0x7ff), a go with a row (0x7f4) and
/// the item's removal (0x148) give "cast", item removed; a start alone is "started", and a
/// count lowered below the granted count (0x17F) is the item lowered, not removed.
pub fn the_answer_classifier_tells_cast_refusal_285_no_answer_and_item_removed_apart_test() -> Nil {
  use <- owned_test.run(10_000)
  let started_only =
    classified(seen: [started(at_ms: sent_ms + 30)], frames: [])
  assert started_only
    == Used(cast: Cast(went_rows: option.None, finished: False), item: Kept)
    as "a cast that started and has not gone, the item untouched"
  assert answer.word(answer: started_only) == "started"
    as "the baseline's word for a started cast"
  let cast =
    classified(
      seen: [started(at_ms: sent_ms + 30), went(at_ms: sent_ms + 40)],
      frames: [removed_frame(guid: item_guid)],
    )
  assert cast
    == Used(cast: Cast(went_rows: Some(1), finished: False), item: Removed)
    as "a cast that went on one unit, and the item removed"
  assert answer.word(answer: cast) == "cast" as "the baseline's word for a cast"
  assert answer.detail(answer: cast) == "removed" as "what became of the item"
  let lowered =
    classified(
      seen: [started(at_ms: sent_ms + 30), went(at_ms: sent_ms + 40)],
      frames: [count_frame(guid: item_guid, count: granted - 1)],
    )
  assert answer.detail(answer: lowered) == "lowered"
    as "a count below the granted one is a lowered stack"
  let other_item =
    classified(seen: [], frames: [
      removed_frame(guid: item_guid + 1),
      count_frame(guid: item_guid + 1, count: 0),
    ])
  assert other_item == Used(cast: NoAnswer, item: Kept)
    as "the removal and the count of another item are not this item's"
  let same_count =
    classified(seen: [], frames: [count_frame(guid: item_guid, count: granted)])
  assert same_count == Used(cast: NoAnswer, item: Kept)
    as "a count that is the granted one is no use"
  let refusal = fn(result) { classified(seen: [refused(result:)], frames: []) }
  assert refusal(17) == Used(cast: Refused(result: 17), item: Kept)
    as "a refusal keeps the client's result number"
  assert answer.word(answer: refusal(17)) == "refused 17"
    as "the baseline's word for a refusal"
  assert answer.word(answer: refusal(285)) == "refused 285"
    as "285, the server's own refusal of a spell it does not build, is a refusal, not no answer"
  assert answer.describe(answer: refusal(285))
    == "refused with result 285 (IllegalSpellCast), item kept"
    as "the line a person reads names 285"
  let silent = classified(seen: [], frames: [])
  assert silent == Used(cast: NoAnswer, item: Kept) as "no frame is no answer"
  assert answer.word(answer: silent) == "none"
    as "the baseline's word for silence"
  assert !answer.complete(answer: silent)
    as "silence is not whole, so the bot waits out the window"
  assert answer.complete(answer: refusal(17)) as "a refusal is whole at once"
  let confirmed =
    classified(
      seen: [
        Timed(
          at_ms: sent_ms + 20,
          effect: effects.PressConfirmed(client_cast_id:, server_cast_id:),
        ),
      ],
      frames: [],
    )
  assert confirmed == Used(cast: Confirmed(went: False), item: Kept)
    as "a confirm with no start"
  assert answer.word(answer: NotSent) == "not sent"
    as "a use the client never sends has its own word"
  assert answer.word(answer: NotGranted) == "not granted"
    as "an item the bag did not take has its own word"
  assert answer.detail(answer: NotSent) == "-"
    as "no use, so nothing became of the item"
}
