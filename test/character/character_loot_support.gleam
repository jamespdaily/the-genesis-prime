//// What the loot tests share (`character_loot_test`, `character_collect_test`): the frames and
//// ids a step writes, the loot messages, the store's answers and a player whose bags are full.

import character/quest/quest_turn_in_support
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Ask, Draw, Ends, Log, ToLink, ToUnit,
}
import genesis_prime/character/character_settings
import genesis_prime/character/loot_holder.{type Corpse, Corpse}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/achievement_update
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/creature_drop.{type DropLists, Row}
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import shared/item/item_expiry_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/place_support
import support/quest_support
import unit/cast/cast_support

/// The frames the outs write to the link or put before the unit's copy.
pub fn written(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      ToUnit(unit_message.Copy(before:, ..)) -> before
      _ -> []
    }
  })
}

/// The updates of the 0xAF frames the outs write, decoded, in order.
pub fn achievement_updates(
  outs outs: List(Out),
) -> List(achievement_update.AchievementUpdate) {
  world_entry_support.achievement_updates(frames: written(outs:))
}

pub fn ids(outs outs: List(Out)) -> List(Int) {
  cast_support.ids(frames: written(outs:))
}

/// The frames of the objectives' progress (0x361) the outs write, each as its id and body.
pub fn quest_frames(outs outs: List(Out)) -> List(#(Int, BitArray)) {
  written(outs:)
  |> list.filter(fn(frame) { frame.message_id == 0x0361 })
  |> list.map(fn(frame) { #(frame.message_id, frame.body) })
}

/// Whether the draw that waits is a kill's money, so no pick of an item waits for its word.
pub fn money_waits(state state: State) -> Bool {
  case state.rolling {
    Some(character.Rolling(waiting: character.WaitingMoney(..), ..)) -> True
    _ -> False
  }
}

/// The end of an input, which starts the first drop owed.
pub fn end_of_input() -> character_message.Message {
  character_message.Completing(facts: facts_support.none())
}

pub fn drawn(entropy: BitArray) -> character_message.Message {
  character_message.Drawn(entropy:)
}

pub fn answered(answer: store.ItemsAnswer) -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(answer: store.ForItems(answer)),
  )
}

pub fn made(
  item2 item2: Int,
  guid guid: Int,
  count count: Int,
) -> store.HeldItem {
  item_expiry_support.held(
    guid:,
    item2:,
    location: 1,
    bag_index: 0,
    count:,
    expires_at_unix_ms: None,
  )
}

/// The Draw and Ask lines of a step: what it leaves for the host to carry out.
pub fn is_draw(out: Out) -> Bool {
  case out {
    Draw(..) -> True
    _ -> False
  }
}

pub fn is_ask(out: Out) -> Bool {
  case out {
    Ask(..) -> True
    _ -> False
  }
}

/// The item the store is asked for, when the outs end in an ask for one.
pub fn asked_item(outs outs: List(Out)) -> Result(Int, Nil) {
  case list.last(outs) {
    Ok(Ask(request: store.Items(store.BuyFromVendor(item2_id:, ..)), ..)) ->
      Ok(item2_id.value)
    _ -> Error(Nil)
  }
}

/// The item of the first drop the character's holder holds: what a kill's pick gave, before the
/// collect item the same kill may owe behind it. A kill never asks the store, so the holder is
/// where the pick shows.
pub fn held_item(state state: State) -> Result(Int, Nil) {
  list.first(state.loot_holder.drops)
  |> result.try(fn(drop) {
    case drop.loot_type {
      loot_holder.ItemLoot(item2_id:) -> Ok(item2_id.value)
      loot_holder.CashLoot(..) -> Error(Nil)
    }
  })
}

/// The log lines among the outs, with the connection's end counted as the line it carries.
pub fn lines(outs outs: List(Out)) -> List(String) {
  list.filter_map(outs, fn(out) {
    case out {
      Log(text:, ..) | Ends(text:, ..) -> Ok(text)
      _ -> Error(Nil)
    }
  })
}

/// A character whose bags are full: the novice set and sixteen stacks of Item2 179, with the
/// given quests.
pub fn a_player_with_full_bags(
  quests quests: List(store.QuestRow),
) -> #(driver.Player, character_settings.Rules) {
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 1, faction: 166, level: 4)
  let filler =
    list.index_map(list.repeat(Nil, 16), fn(_, index) {
      quest_turn_in_support.in_bag(
        guid: 700 + index,
        item2_id: 179,
        index:,
        count: 1,
      )
    })
  let #(_, played, unit) =
    world_entry_support.entry_at_played(
      tables:,
      character:,
      items: list.append(world_entry_support.novice_items(character:), filler),
      quests:,
      now: world_entry_support.now(),
    )
  #(
    driver.Player(character: world_entry_support.judged(state: played), unit:),
    world_entry_support.character_rules(character: played, tables:),
  )
}

/// The list of this creature: each item with its weight, its page having recorded 20 kills.
pub fn lists_for(
  creature creature: Int,
  items items: List(#(Int, Int)),
) -> DropLists {
  let rows =
    list.map(items, fn(item) {
      Row(
        creature_id: creature,
        list_id: 1,
        kills: 20,
        rank_guess: False,
        item2_id: Some(item.0),
        drops: Some(item.1),
      )
    })
  let assert Ok(lists) =
    creature_drop.select(rows:, tables: character_tables.shared())
    as "the list's rows are the tables'"
  lists
}

/// The word that is the first of the points `point` of the weights `total` laid end to end.
pub fn first_word_at(point point: Int, total total: Int) -> Int {
  { point * 4_294_967_296 + total - 1 } / total
}

/// The page of the Coldburrow Xenobreeder (creature 36884): each item with its recorded weight,
/// the Head first.
pub const xenobreeder_page = [
  #(6954, 83),
  #(8195, 12),
  #(14_516, 23),
  #(50_806, 4),
  #(50_848, 1),
  #(50_867, 1),
  #(50_882, 1),
  #(51_172, 1),
]

/// The corpse of the creature a kill of these tests (`driver.a_kill_of`) leaves: its unit, the place
/// its credit names and the end of its corpse's time on the tests' clock.
pub fn a_corpse() -> Corpse {
  Corpse(
    unit_id: driver.killed_unit_id,
    place: place_support.live_character_place(),
    deadline_ms: driver.corpse_for_ms,
  )
}

/// Quest 5474 accepted with its one objective at 0 of 1: objective 8080 (item 13391) of the
/// creature 23428's pane.
pub fn collecting() -> store.QuestRow {
  quest_support.active(
    quest_id: 5474,
    state: 1,
    placeholder: 0,
    tracked: False,
    done_mask: 0,
    progress: [0],
  )
}
