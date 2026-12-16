//// What the server answered to the use of one item: the answer of the spell the use starts
//// (`spell_sweep/answer.classify`, read from the cast frames 0x7fd, 0x7fc, 0x7ff, 0x7fe and
//// 0x7f4) and what became of the item (0x17F, 0x148). A bot that never sent a use, or never held
//// the item, has the answer of its own.

import bots/item_bot
import bots/sitting_bot/cast_checks
import bots/sitting_bot/effects
import bots/spell_sweep/answer.{type Timed} as spell_answer
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/int
import gleam/list
import gleam/string

/// What became of the granted item after the use.
pub type Item {
  /// A 0x148 removed the item: its use consumed it.
  Removed
  /// A 0x17F gave the stack a lower count.
  CountLowered
  /// Neither came: the item is still held as it was.
  Kept
}

/// What a use answered "no target" gave: the child casts the server started for the item's spell
/// and the recipes it taught. Both empty is a use that gave nothing the frames show.
pub type Gave {
  Gave(
    /// The Spell4 ids of the casts rooted at the item's spell that are not the item's own cast, in
    /// order of id, each once: a periodic Proxy starts its child at each tick, and the number of
    /// ticks inside the reply window is a timing, not what the use gave.
    buffs: List(Int),
    /// The TradeskillSchematic2 ids of the 0x85F frames, in order of id.
    schematics: List(Int),
  )
}

/// The server's answer to the use of an item.
pub type Answer {
  /// The use was sent: the spell's answer and what became of the item.
  Used(cast: spell_answer.Answer, item: Item)
  /// The bot sent no use: the client sends none for an item whose spell has no row.
  NotSent
  /// The bot sent no use: the item was not put in its bag, so there was nothing to use. The
  /// server's grant puts a crafting material in the supply satchel and not in a bag.
  NotGranted
}

/// The answer the frames give to the use `client_cast_id` of the spell `spell4_id` sent at
/// `sent_ms`: the spell's answer from what `seen` holds inside the reply window, and the item's
/// from the frames of the item with `item_guid` and the count it was granted with.
pub fn classify(
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  sent_ms sent_ms: Int,
  seen seen: List(Timed),
  frames frames: List(Frame),
  item_guid item_guid: Int,
  granted_count granted_count: Int,
) -> Answer {
  Used(
    cast: spell_answer.classify(client_cast_id:, spell4_id:, sent_ms:, seen:),
    item: item_of(frames:, item_guid:, granted_count:),
  )
}

/// What the frames say became of the item with the guid: removed, a count below the one it
/// was granted with, or neither.
pub fn item_of(
  frames frames: List(Frame),
  item_guid item_guid: Int,
  granted_count granted_count: Int,
) -> Item {
  let told = item_bot.answer_in(frames:)
  case
    list.any(told.removed, fn(removed) { removed.item_guid == item_guid }),
    list.any(told.count_changed, fn(changed) {
      changed.item_guid == item_guid && changed.count < granted_count
    })
  {
    True, _ -> Removed
    False, True -> CountLowered
    False, False -> Kept
  }
}

/// Whether the use's answer is whole, so the bot need not wait out the reply window.
pub fn complete(answer answer: Answer) -> Bool {
  case answer {
    Used(cast:, ..) -> spell_answer.complete(answer: cast)
    NotSent | NotGranted -> True
  }
}

/// The word of an answer in the baseline: the spell's word, or what the bot did not do.
pub fn word(answer answer: Answer) -> String {
  case answer {
    Used(cast:, ..) -> spell_answer.word(answer: cast)
    NotSent -> "not sent"
    NotGranted -> "not granted"
  }
}

/// What became of the item as the baseline holds it; `-` where no use was made.
pub fn detail(answer answer: Answer) -> String {
  case answer {
    Used(item: Removed, ..) -> "removed"
    Used(item: CountLowered, ..) -> "lowered"
    Used(item: Kept, ..) -> "kept"
    NotSent | NotGranted -> "-"
  }
}

/// The answer as a person reads it.
pub fn describe(answer answer: Answer) -> String {
  case answer {
    Used(cast:, item:) ->
      spell_answer.describe(answer: cast)
      <> ", item "
      <> case item {
        Removed -> "removed"
        CountLowered -> "count lowered"
        Kept -> "kept"
      }
    NotSent ->
      "not sent: the item's spell has no Spell4 row, so the client sends no use"
    NotGranted ->
      "not granted: the item is not in the bot's bag (a crafting material goes to the supply satchel)"
  }
}

/// What the use gave, for an answer of "no target" only: the frames of the window hold the
/// child casts rooted at `spell4_id` and the recipes the use taught. Any other answer gave
/// nothing the sweep reads.
pub fn gave(
  answer answer: Answer,
  spell4_id spell4_id: Int,
  sent_ms sent_ms: Int,
  seen seen: List(Timed),
  frames frames: List(Frame),
) -> Gave {
  case answer {
    Used(cast: spell_answer.NoTargetInReach, ..) -> {
      let buffs =
        list.filter_map(seen, fn(timed) {
          case
            cast_checks.inside_window(sent_ms:, at_ms: timed.at_ms),
            timed.effect
          {
            True,
              effects.CastStarted(spell4_id: started, root_spell4_id: root, ..)
              if root == spell4_id && started != spell4_id
            -> Ok(started)
            _, _ -> Error(Nil)
          }
        })
      let schematics =
        list.flat_map(frames, effects.read_schematic)
        |> list.map(fn(learned) { learned.tradeskill_schematic2_id })
      Gave(
        buffs: list.sort(list.unique(buffs), int.compare),
        schematics: list.sort(schematics, int.compare),
      )
    }
    _ -> Gave(buffs: [], schematics: [])
  }
}

/// What the use gave as the baseline holds it: `buff:` and the child Spell4 ids, `schematic:` and
/// the TradeskillSchematic2 ids (each list in order of id, the ids joined by `,`), the two joined by
/// `+` when both are given, or `-` for a use that gave nothing.
pub fn gave_text(gave gave: Gave) -> String {
  let ids = fn(ids) { string.join(list.map(ids, int.to_string), ",") }
  case gave.buffs, gave.schematics {
    [], [] -> "-"
    buffs, [] -> "buff:" <> ids(buffs)
    [], schematics -> "schematic:" <> ids(schematics)
    buffs, schematics ->
      "buff:" <> ids(buffs) <> "+schematic:" <> ids(schematics)
  }
}
