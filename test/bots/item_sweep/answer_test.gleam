//// How the item sweep reads what the server answered to one use: the spell's answer from the
//// frames inside the reply window (`spell_sweep/answer`), and what became of the item from the
//// item frames 0x148 (removed) and 0x17F (count changed).

import bots/item_sweep/answer.{Kept, NotGranted, NotSent, Removed, Used}
import bots/sitting_bot/effects
import bots/spell_sweep/answer.{Cast, Confirmed, NoAnswer, Refused, Timed} as spell_answer
import genesis_prime/data/message/item_count_changed.{ItemCountChanged}
import genesis_prime/data/message/item_removed.{ItemRemoved}
import genesis_prime/data/message/schematic_learned.{SchematicLearned}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import gleam/list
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

/// The child spell of the Proxy effect the use's spell holds, and a spell of another cast.
const child_a = 79_960

const child_b = 79_961

const other_spell = 5000

/// The start of a cast of `child` rooted at `root`, read at the time given.
fn child_started(
  child child: Int,
  root root: Int,
  at_ms at_ms: Int,
) -> spell_answer.Timed {
  Timed(
    at_ms:,
    effect: effects.CastStarted(
      cast_id: server_cast_id + child,
      spell4_id: child,
      root_spell4_id: root,
      parent_spell4_id: root,
      caster_unit_id: player,
    ),
  )
}

/// The go of the use's own cast with no target row, as a use of a spell cast at no one gets.
fn empty_go(at_ms at_ms: Int) -> spell_answer.Timed {
  Timed(
    at_ms:,
    effect: sitting_effect_support.cast_went(
      cast_id: server_cast_id,
      spell4_id: spell,
      rows: [],
    ),
  )
}

/// The 0x85F that teaches the recipe (tradeskill 3), as the server writes it.
pub fn schematic_frame(schematic schematic: Int) -> Frame {
  let assert Ok(body) =
    schematic_learned.encode(SchematicLearned(
      tradeskill_id: 3,
      tradeskill_schematic2_id: schematic,
      centre_x: 0,
      centre_y: 0,
    ))
    as "0x85F encodes"
  Frame(message_id: schematic_learned.message_id, body:)
}

/// What the use gave, as the baseline's text, for the frames and the casts the bot read.
fn gave_of(
  seen seen: List(spell_answer.Timed),
  frames frames: List(Frame),
) -> String {
  let reply = classified(seen:, frames:)
  answer.gave_text(gave: answer.gave(
    answer: reply,
    spell4_id: spell,
    sent_ms:,
    seen:,
    frames:,
  ))
}

/// A use answered "no target" gave the casts the server started for the item's spell after its
/// empty go: a cast rooted at the spell with a spell of its own is a buff the use gave, and the
/// text lists the ids in order. A cast of another root is another use's, and the use's own cast
/// (the spell itself) is no child.
pub fn a_child_cast_rooted_at_the_items_spell_is_read_as_the_buff_it_gave_test() -> Nil {
  use <- owned_test.run(10_000)
  let parent = [started(at_ms: sent_ms + 30), empty_go(at_ms: sent_ms + 40)]
  assert gave_of(seen: parent, frames: []) == "-"
    as "an empty go and no child cast gave nothing"
  let one =
    list.append(parent, [
      child_started(child: child_a, root: spell, at_ms: sent_ms + 50),
    ])
  assert gave_of(seen: one, frames: []) == "buff:79960"
    as "a child cast rooted at the item's spell is the buff it gave"
  let two =
    list.append(parent, [
      child_started(child: child_b, root: spell, at_ms: sent_ms + 50),
      child_started(child: child_a, root: spell, at_ms: sent_ms + 60),
    ])
  assert gave_of(seen: two, frames: []) == "buff:79960,79961"
    as "two children are listed in order of id, whatever order they came"
  let foreign =
    list.append(one, [
      child_started(child: 9000, root: other_spell, at_ms: sent_ms + 70),
    ])
  assert gave_of(seen: foreign, frames: []) == "buff:79960"
    as "a child with another root is not counted"
  let late =
    list.append(parent, [
      child_started(child: child_a, root: spell, at_ms: sent_ms + 100_000),
    ])
  assert gave_of(seen: late, frames: []) == "-"
    as "a child cast read after the reply window is not this use's"
}

/// A periodic Proxy starts its child at each tick, so the same child cast comes again and again
/// inside the window: the use gave that buff, and the text lists its id once, whatever the number
/// of ticks the window holds.
pub fn a_child_cast_at_each_tick_is_listed_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let parent = [started(at_ms: sent_ms + 30), empty_go(at_ms: sent_ms + 40)]
  let ticks =
    list.append(parent, [
      child_started(child: child_a, root: spell, at_ms: sent_ms + 500),
      child_started(child: child_b, root: spell, at_ms: sent_ms + 500),
      child_started(child: child_a, root: spell, at_ms: sent_ms + 1000),
      child_started(child: child_a, root: spell, at_ms: sent_ms + 1500),
    ])
  assert gave_of(seen: ticks, frames: []) == "buff:79960,79961"
    as "each child the ticks started is listed once, in order of id"
}

/// A 0x85F the use's reply holds is a recipe the use taught: its TradeskillSchematic2 id, in
/// order of id when two come, and `-` when none does.
pub fn a_schematic_frame_is_read_as_the_recipe_the_use_gave_test() -> Nil {
  use <- owned_test.run(10_000)
  let parent = [started(at_ms: sent_ms + 30), empty_go(at_ms: sent_ms + 40)]
  assert gave_of(seen: parent, frames: [removed_frame(guid: item_guid)]) == "-"
    as "no 0x85F, nothing taught"
  assert gave_of(seen: parent, frames: [schematic_frame(schematic: 4417)])
    == "schematic:4417"
    as "one 0x85F is the recipe it names"
  assert gave_of(seen: parent, frames: [
      schematic_frame(schematic: 4500),
      removed_frame(guid: item_guid),
      schematic_frame(schematic: 4417),
    ])
    == "schematic:4417,4500"
    as "two recipes are listed in order of id"
}

/// What a use gave is read for the answer "no target" only: a cast that went on a unit, a
/// refusal and silence gave nothing the sweep reads, though the frames hold a child cast and a
/// 0x85F.
pub fn gave_is_read_only_for_the_no_target_word_test() -> Nil {
  use <- owned_test.run(10_000)
  let child = child_started(child: child_a, root: spell, at_ms: sent_ms + 50)
  let recipe = [schematic_frame(schematic: 4417)]
  let went_on_a_unit = [started(at_ms: sent_ms + 30), went(at_ms: sent_ms + 40)]
  assert answer.word(answer: classified(seen: went_on_a_unit, frames: []))
    == "cast"
    as "the case is a cast"
  assert gave_of(seen: [child, ..went_on_a_unit], frames: recipe) == "-"
    as "a cast gave nothing the sweep reads"
  assert gave_of(seen: [child, refused(result: 17)], frames: recipe) == "-"
    as "a refusal gave nothing"
  assert gave_of(seen: [child], frames: recipe) == "-"
    as "a started cast with no go gave nothing"
  let started_only = [started(at_ms: sent_ms + 30), child]
  assert answer.word(answer: classified(seen: started_only, frames: []))
    == "started"
    as "the case is a started cast"
  assert gave_of(seen: started_only, frames: recipe) == "-"
    as "a started cast gave nothing"
  let no_target = [
    started(at_ms: sent_ms + 30),
    empty_go(at_ms: sent_ms + 40),
    child,
  ]
  assert answer.word(answer: classified(seen: no_target, frames: []))
    == "no target"
    as "the case is no target"
  assert gave_of(seen: no_target, frames: recipe) == "buff:79960+schematic:4417"
    as "no target is the one word whose use is read, both kinds joined"
}
