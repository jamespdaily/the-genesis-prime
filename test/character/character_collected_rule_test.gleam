//// The character's rule for a mount it gains by an item and for a mount it holds. Expected
//// values come from these places.
//// - Item2 4101 casts Spell4 47437, whose UnlockMount row names the mount Spell4 18990 of
////   Spell4Base 8740.
//// - `opcode.0x111.ability_bag`: an ability is an item of location 4; `opcode.0x1a0`: its tier
////   in each of the four action sets; `opcode.0x129`: the chat line of a new mount.
//// - `opcode.0xb1`, `opcode.0x19d`: a save of an action set and its answer.
//// - The bag index 256 of the first mount is the server's choice.

import character/ability/limited_action_set_support as limited
import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/message/action_set
import genesis_prime/data/message/mount_unlocked
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/store/item_gives
import genesis_prime/platform/store/store.{ForItems, ItemsSaved}
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/activate
import genesis_prime/shared/spell/ride
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/spell/shortcut_spell
import gleam/list
import gleam/option.{None}
import shared/item/item_charge_support
import shared/spell/ability_book_support
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/facts_support
import support/fixture_tables
import support/mail_support
import support/path_unlock_support
import support/ride_support
import tools/owned_test
import unit/cast/cast_support as support
import unit/spell/cast_item_use_test

const mount_item = 4101

const first_guid = 4_000_010

const second_guid = 4_000_011

/// Item2 49296, the Advanced riding licence.
const advanced_licence = 49_296

/// A character in the world holding two of the mount's items.
fn holding_two() -> #(State, character_settings.Rules, UnitAddress) {
  holding(item2: mount_item)
}

/// A character in the world holding two of the item `item2`.
fn holding(
  item2 item2: Int,
) -> #(State, character_settings.Rules, UnitAddress) {
  let tables = fixture_tables.shared()
  let items =
    list.map([#(first_guid, 0), #(second_guid, 1)], fn(one) {
      item_charge_support.held(
        guid: one.0,
        item2:,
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
  rules rules: character_settings.Rules,
  address address: UnitAddress,
  ref ref: Int,
  guid guid: Int,
) -> #(State, List(Out), List(Out)) {
  used_giving(
    state:,
    rules:,
    address:,
    ref:,
    guid:,
    gives: item_gives.ItemGives(..item_gives.nothing, collected: [18_990]),
  )
}

/// `used` for an item that gives `gives`.
fn used_giving(
  state state: State,
  rules rules: character_settings.Rules,
  address address: UnitAddress,
  ref ref: Int,
  guid guid: Int,
  gives gives: item_gives.ItemGives,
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
        gives:,
      ),
    )
  case path_unlock_support.asked(outs: asked) {
    [] -> #(asking, asked, [])
    [_, ..] -> {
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

pub fn a_new_mount_is_told_as_an_item_a_book_entry_and_a_line_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules, address) = holding_two()
  let #(_, _, answered) =
    used(state:, rules:, address:, ref: 1, guid: first_guid)
  let frames = mail_support.written(outs: answered)
  assert list.filter_map(frames, fn(frame) {
      case list.contains([0x0111, 0x01A0, 0x0129], frame.message_id) {
        True -> Ok(frame.message_id)
        False -> Error(Nil)
      }
    })
    == [0x0111, 0x01A0, 0x0129]
    as "the item first: the client names the mount's button from the book, and the line comes last"
  let assert [added] = ability_book_support.added_in(frames:)
    as "one ability added"
  assert #(added.bag_index, added.base) == #(256, 8740)
  assert ability_book_support.tiers_in(frames:)
    == ability_book_support.tiers_of(bases: [8740])
  let assert Ok(line) =
    mount_unlocked.decode(
      world_entry_support.only_frame(frames:, message_id: 0x0129).body,
    )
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
  assert path_unlock_support.asked(outs:) == [] as "no write"
  assert list.length(driver.warnings(outs:)) == 1 as "one log line"
  assert list.any(after.items, fn(held) { held.item_guid == second_guid })
    as "the item stays"
  assert mail_support.written(outs:)
    |> list.filter(fn(frame) { frame.message_id == 0x0129 })
    == []
}

/// `0x1404aacb0`: the client's own check allows only Class - Ability spells in slots 0 to 7, and
/// Spell4Base 8740 is of type 30, Misc - Mount. The result 18 is the server's for a spell the
/// slot may not hold.
pub fn a_mount_is_refused_in_an_ability_slot_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) =
    driver.a_character_of(class_id: limited.spellslinger, level: 10)
  let state =
    character.State(..player.character, collected: [
      ability_book.Collected(
        spell4_id: 18_990,
        position: 0,
        base: Spell4BaseId(8740),
        kind: ability_book.Mount,
        ends_at_unix_ms: None,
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
    action_set.decode(
      world_entry_support.only_frame(
        frames: mail_support.written(outs:),
        message_id: 0x019D,
      ).body,
    )
    as "0x19d decodes"
  assert answer.result == 18
  assert path_unlock_support.asked(outs:) == [] as "nothing is saved"
}

/// The licence item 49296 casts Spell4 60333: an AddSpell row of Riding Skill 2 (Spell4 75441,
/// Spell4Base 51704) and a Disembark row. A licence is no ability the client can press, so it
/// gets its tiers (0x1a0) alone, with no 0x111, and 0x129 is a mount's line.
pub fn a_licence_item_teaches_and_takes_the_rider_off_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let riding =
    ride_support.started(
      state: cast_state.new(),
      spell: ride_support.instant(spell4_id: ride_support.ground_spell),
      at: 1000,
    )
  assert ride.riding(state: riding.ride) != None
  let assert Ok(#(pressed, effects)) =
    cast_item_use_test.use_item_in(
      tables:,
      state: riding,
      caster: support.caster(),
      item: advanced_licence,
      target: activate.Unseen,
      at: 10_000,
    )
    as "the licence item's use is taken"
  let #(used, _) =
    support.answered_with_no_targets(state: pressed, effects:, at: 10_000)
  assert ride.riding(state: used.ride) == None as "the rider is taken off"
  let assert shortcut_spell.PlayedOnUser(gives:, ..) =
    shortcut_spell.item_spell_of(
      shortcuts: shortcut_spell.shortcuts(tables:),
      spell4_id: 60_333,
    )
    as "the item's spell is played"
  assert gives.collected == [75_441]
  let #(state, rules, address) = holding(item2: advanced_licence)
  let #(after, _, answered) =
    used_giving(state:, rules:, address:, ref: 1, guid: first_guid, gives:)
  let frames = mail_support.written(outs: answered)
  assert list.filter(frames, fn(frame) {
      list.contains([0x0111, 0x0129], frame.message_id)
    })
    == []
    as "no ability item and no chat line"
  assert ability_book_support.tiers_in(frames:)
    == ability_book_support.tiers_of(bases: [51_704])
    as "the book entry alone"
  assert list.map(after.collected, fn(held) { held.spell4_id }) == [75_441]
  // A licence that is held is refused at the press with 320, ItemAlreadyUnlocked, as a known
  // mount is, so the item stays.
  let assert Ok(#(_, again)) =
    cast_item_use_test.use_item_in(
      tables:,
      state: cast_state.new(),
      caster: cast_state.Caster(..support.caster(), collected: after.collected),
      item: advanced_licence,
      target: activate.Unseen,
      at: 20_000,
    )
    as "a known licence's item is answered"
  assert support.refusal_results(effects: again) == [320]
}
