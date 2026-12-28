//// The character's rule for a mount it gains by an item and for a mount it holds. Expected
//// values come from these places.
//// - Item2 4101 casts Spell4 47437, whose UnlockMount row names the mount Spell4 18990 of
////   Spell4Base 8740.
//// - `opcode.0x111.ability_bag`: an ability is an item of location 4; `opcode.0x1a0`: its tier
////   in each of the four action sets; `opcode.0x129`: the chat line of a new mount.
//// - `opcode.0xb1`, `opcode.0x19d`: a save of an action set and its answer, 1 for saved.
//// - The bag index 256 of the first mount is the server's choice.

import character/ability/limited_action_set_support as limited
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_rule.{type Out, Ask, ToLink, ToUnit}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/message/ability_tier.{AbilityTier}
import genesis_prime/data/message/ability_tiers
import genesis_prime/data/message/action_set
import genesis_prime/data/message/mount_unlocked
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/link/message as link_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/item_gives
import genesis_prime/platform/store/store.{ForItems, ItemsSaved}
import genesis_prime/shared/spell/ability_book
import genesis_prime/unit/message as unit_message
import gleam/list
import shared/item/item_charge_support
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import tools/owned_test

const mount_item = 4101

const first_guid = 4_000_010

const second_guid = 4_000_011

/// A character in the world holding two of the mount's items.
fn holding_two() -> #(State, character_rule.Rules, UnitAddress) {
  let tables = fixture_tables.shared()
  let items =
    list.map([#(first_guid, 0), #(second_guid, 1)], fn(one) {
      item_charge_support.held(
        guid: one.0,
        item2: mount_item,
        location: 1,
        bag_index: one.1,
        count: 1,
        charges: 1,
      )
    })
  let #(_, played, entered) =
    world_entry_support.entry_holding_played(
      tables:,
      character: world_entry_support.character(
        class: 4,
        faction: 167,
        level: 12,
      ),
      items:,
    )
  #(
    character.State(..played, items:) |> world_entry_support.judged,
    world_entry_support.character_rules(character: played, tables:),
    entered.address,
  )
}

/// The unit's spend of the item `guid`, and the store's answer that it saved.
fn used(
  state state: State,
  rules rules: character_rule.Rules,
  address address: UnitAddress,
  ref ref: Int,
  guid guid: Int,
) -> #(State, List(Out), List(Out)) {
  let #(asking, asked) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Spend(
        from: address,
        ref:,
        item_guid: guid,
        facts: facts_support.none(),
        gives: item_gives.ItemGives(..item_gives.nothing, collected: [18_990]),
      ),
    )
  case asks(asked) {
    0 -> #(asking, asked, [])
    _ -> {
      let #(after, answered) =
        character_rule.step(
          state: asking,
          rules:,
          now: world_entry_support.now(),
          message: character_message.Answered(Answered(ForItems(ItemsSaved))),
        )
      #(after, asked, answered)
    }
  }
}

fn asks(outs: List(Out)) -> Int {
  list.count(outs, fn(out) {
    case out {
      Ask(..) -> True
      _ -> False
    }
  })
}

/// The frames the outs write, at once or by the unit before an items copy, or with a settled
/// intent.
fn written(outs outs: List(Out)) -> List(Frame) {
  list.flat_map(outs, fn(out) {
    case out {
      ToLink(link_message.Frames(frames:)) -> frames
      ToLink(link_message.Settled(frames:, ..)) -> frames
      ToUnit(unit_message.Copy(before:, ..)) -> before
      _ -> []
    }
  })
}

fn only(frames frames: List(Frame), message_id message_id: Int) -> Frame {
  let assert [frame] =
    list.filter(frames, fn(frame) { frame.message_id == message_id })
    as "one frame of the id"
  frame
}

pub fn a_new_mount_is_told_as_an_item_a_book_entry_and_a_line_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, address) = holding_two()
  let #(_, _, answered) =
    used(state:, rules:, address:, ref: 1, guid: first_guid)
  let frames = written(outs: answered)
  assert list.filter_map(frames, fn(frame) {
      case list.contains([0x0111, 0x01A0, 0x0129], frame.message_id) {
        True -> Ok(frame.message_id)
        False -> Error(Nil)
      }
    })
    == [0x0111, 0x01A0, 0x0129]
    as "the item first: the client names the mount's button from the book, and the line comes last"
  let assert [added] = world_entry_support.items_added(frames:)
    as "one item added"
  let item = added.held_item.item
  assert #(item.location, item.bag_index, item.item_id) == #(4, 256, 8740)
  let assert Ok(tiers) =
    ability_tiers.decode(only(frames:, message_id: 0x01A0).body)
    as "0x1a0 decodes"
  assert tiers.tiers
    == list.map([0, 1, 2, 3], fn(set) {
      AbilityTier(spell4_base_id: 8740, tier: 1, action_set_index: set)
    })
  let assert Ok(line) =
    mount_unlocked.decode(only(frames:, message_id: 0x0129).body)
    as "0x129 decodes"
  assert line.spell4_id == 18_990
}

pub fn a_second_item_of_one_mount_before_the_answer_stays_test() -> Nil {
  use <- owned_test.run(60_000)
  // The unit judged both presses before it heard of the mount, so both spends arrive. The
  // connection holds the second while the first one's write is out.
  let #(state, rules, address) = holding_two()
  let #(state, _, _) = used(state:, rules:, address:, ref: 1, guid: first_guid)
  let #(after, outs, _) =
    used(state:, rules:, address:, ref: 2, guid: second_guid)
  assert asks(outs) == 0 as "no write"
  assert list.length(driver.warnings(outs:)) == 1 as "one log line"
  assert list.any(after.items, fn(held) { held.item_guid == second_guid })
    as "the item stays"
  assert written(outs:)
    |> list.filter(fn(frame) { frame.message_id == 0x0129 })
    == []
}

pub fn a_mount_is_saved_on_an_action_bar_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) =
    driver.a_character_of(class_id: limited.spellslinger, level: 10)
  let state =
    character.State(..player.character, collected: [
      ability_book.Collected(
        spell4_id: 18_990,
        position: 0,
        base: Spell4BaseId(8740),
      ),
    ])
  let #(_, outs) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Forwarded(
        seq: 1,
        intent: intent_character.ActionSetSaved(
          save: character_intent_support.action_set_save(body: limited.body(
            ids: [8740, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            set: 0,
          )),
        ),
        facts: facts_support.none(),
      ),
    )
  let assert Ok(answer) =
    action_set.decode(only(frames: written(outs:), message_id: 0x019D).body)
    as "0x19d decodes"
  assert answer.result == 1 as "saved"
}
