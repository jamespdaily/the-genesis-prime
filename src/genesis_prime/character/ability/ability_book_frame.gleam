//// The frames that put abilities in the client's ability book, which the world entry
//// sends for the whole bag and a level rise sends for the abilities it grants
//// (genesis_prime/shared/spell/ability_book).
////
//// ```
//// a bag slot ─▶ 0x0111 (location 4, reason 49)       the item in its bag slot, a press names the slot
//// the book   ─▶ 0x01A0 (the held tier in each set)  the entry the book window and the bar read
//// a bar      ─▶ 0x019D (one action set)              the shortcuts the bar slots hold
//// the AMPs   ─▶ 0x01A3 (one action set)              the AMPs the set holds, which replace the client's list
//// a save     ─▶ 0x00B2 (one bit)                     the answer to the builder's Save
//// a bind     ─▶ 0x017B (the Recall item's entry)     the redraw of the Recall frame's button
//// ```

import genesis_prime/data/message/ability_tier.{AbilityTier}
import genesis_prime/data/message/ability_tiers.{AbilityTiers}
import genesis_prime/data/message/action_set
import genesis_prime/data/message/action_set_amps.{ActionSetAmps}
import genesis_prime/data/message/action_set_saved.{ActionSetSaved}
import genesis_prime/data/message/action_set_switch_result.{
  ActionSetSwitchResult,
}
import genesis_prime/data/message/action_shortcut.{ActionShortcut}
import genesis_prime/data/message/amp_reset_result.{AmpResetResult}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/mount_unlocked.{MountUnlocked}
import genesis_prime/data/message/spell_update.{SpellUpdate}
import genesis_prime/data/message/vanity_pet_unlocked.{VanityPetUnlocked}
import genesis_prime/data/table/id.{type EldanAugmentationId, type Spell4BaseId}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/item/sent_words
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/spell/spell_plan
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The location of the held items that are abilities (`opcode.0x111.ability_bag`).
pub const ability_location = 4

/// The reason an item is added for when it is held from the start: 49, which adds an
/// ability without raising the ability book's change (`opcode.0x111.ability_level_up`)
/// and, as every reason but 27, shows the ability in its bar slot (`0x1403c1bf0`). A level
/// rise adds its abilities the way the entry does, which Eldan's level rise did too.
pub const held_from_the_start = 49

/// The action sets an ability book entry holds, 0 to 3 (`opcode.0x1a0`).
const action_sets = [0, 1, 2, 3]

/// The tier every ability starts at (`opcode.0x1a0`: tier 0 counts as 1).
const first_tier = 1

/// The tier the book shows for an ability that is in the bag and not active: the client draws
/// it locked (`opcode.0x1a0`, tier 0). What retail sent at an AMP's unlock is in no recording,
/// so the frame after a save that unlocks one is a guess.
pub const locked_tier = 0

/// The bag abilities each action set's AMP list leaves locked (`ability_book.locked`), by set:
/// read once for the sets, so each tier looks the set's list up instead of building it.
pub fn locked_by_set(
  gates gates: List(ability_book.Gate),
  held_amps held_amps: fn(Int) -> List(EldanAugmentationId),
) -> Dict(Int, List(Spell4BaseId)) {
  list.map(action_sets, fn(set) {
    #(set, ability_book.locked(gates:, amps: held_amps(set)))
  })
  |> dict.from_list
}

/// The tier the book shows for an ability in a set: `locked_tier` while the set leaves it
/// locked (`locked_by_set`), else `held`, the tier the player holds.
pub fn shown_tier(
  locked locked: Dict(Int, List(Spell4BaseId)),
  set set: Int,
  base base: Spell4BaseId,
  held held: Int,
) -> Int {
  case list.contains(dict.get(locked, set) |> result.unwrap([]), base) {
    True -> locked_tier
    False -> held
  }
}

/// The result of an action set the client takes as ok (`opcode.0x19d`).
pub const action_set_ok = 1

/// The shortcut type of an ability, by its Spell4Base id (`opcode.0x19d`).
const ability_shortcut = 4

/// The shortcut type that empties the slot it names (`opcode.0x19d`).
const empty_shortcut = 0

/// The 2-bit value of an action set: bit 0 set marks the set unlocked, which the
/// ability book's set arrows and the active set's switch read; nothing in casting
/// or the bar reads it (`opcode.0x19d.set_value`). The one set the server sends is
/// unlocked.
const set_unlocked = 1

/// Which slots of a bar a 0x019D names.
pub type Shortcuts {
  /// Each of the bar's slots: an empty one clears the slot, which a changed bar needs.
  EverySlot
  /// Only the filled slots, each at its own place, for a client whose bar is empty.
  FilledSlots
}

/// 0x019D of one action set: the bar's slots, each an ability by its Spell4Base id or
/// empty, in slot order, with the result the client raises ActionSetError for unless it
/// is `action_set_ok`. A shortcut of type 4 names the slot in the field the client calls
/// the bag index; the client reads its location for no type 4 shortcut (`0x1403c1bf0`),
/// so it is the ability location.
pub fn action_set(
  set set: Int,
  result result: Int,
  slots slots: List(Option(Spell4BaseId)),
  shortcuts shortcuts: Shortcuts,
) -> Frame {
  let named =
    list.index_map(slots, fn(slot, bag_index) {
      case slot, shortcuts {
        Some(ability), _ ->
          Ok(ActionShortcut(
            shortcut_type: ability_shortcut,
            location: ability_location,
            bag_index:,
            object_id: ability.value,
          ))
        None, EverySlot ->
          Ok(ActionShortcut(
            shortcut_type: empty_shortcut,
            location: 0,
            bag_index:,
            object_id: 0,
          ))
        None, FilledSlots -> Error(Nil)
      }
    })
    |> list.filter_map(fn(shortcut) { shortcut })
  let body =
    bit_stream.must(
      action_set.ActionSet(
        action_set_index: set,
        unlocked: set_unlocked,
        result:,
        shortcuts: named,
      ),
      action_set.encode,
    )
  Frame(message_id: action_set.message_id, body:)
}

/// 0x01A3 of one action set's AMPs, in the order given: the client replaces the set's list with
/// it and forgets its unsaved picks (`opcode.0x1a3`).
pub fn amp_list(set set: Int, ids ids: List(EldanAugmentationId)) -> Frame {
  let body =
    bit_stream.must(
      ActionSetAmps(
        action_set_index: set,
        amp_ids: list.map(ids, fn(id) { id.value }),
      ),
      action_set_amps.encode,
    )
  Frame(message_id: action_set_amps.message_id, body:)
}

/// 0x0175, the answer to the switch of the active set: the set asked for and an
/// `AbilityBook.CodeEnumSpecError` (`opcode.0x175`).
pub fn action_set_switched(index index: Int, error error: Int) -> Frame {
  let body =
    bit_stream.must(
      ActionSetSwitchResult(action_set_index: index, error:),
      action_set_switch_result.encode,
    )
  Frame(message_id: action_set_switch_result.message_id, body:)
}

/// 0x00B2, the answer to the builder's Save: the bit asks the client for a combat log
/// line (`opcode.0xb2`).
pub fn action_set_saved(
  add_combat_log_line add_combat_log_line: Bool,
) -> Frame {
  let body =
    bit_stream.must(
      ActionSetSaved(add_combat_log_line: case add_combat_log_line {
        True -> 1
        False -> 0
      }),
      action_set_saved.encode,
    )
  Frame(message_id: action_set_saved.message_id, body:)
}

/// 0x0111 of the ability at a bag index of the ability location.
pub fn held_ability(
  character_number character_number: Int,
  bag_index bag_index: Int,
  base base: Spell4BaseId,
) -> Frame {
  item_frame.item_added_frame(
    item_guid: loadout.item_guid(
      character_number:,
      location: ability_location,
      bag_index:,
    ),
    item_id: base.value,
    location: ability_location,
    bag_index:,
    stack_count: 1,
    sent: sent_words.none,
    charges: 0,
    item_flags: 0,
    time_left_ms: 0,
    refund: None,
    durability: 1.0,
    reason: held_from_the_start,
  )
}

/// 0x017B of the Recall Ability item at the tier the book shows (`first_tier`), active, in the
/// first action set: the entry the book already holds, so the client changes nothing and
/// raises AbilityBookChange, which the Recall frame answers by deciding again whether to show
/// its button (`opcode.0x17b`, `lua.RecallFrame.RefreshDefaultCommand`). Which set and which
/// activation a retail server sent is not known (a guess: the book's own values).
pub fn recall_item_repeated() -> Frame {
  book_update(
    base: recall_spells.recall_item_base,
    tier: first_tier,
    action_set_index: 0,
    activated: 1,
  )
}

/// 0x17b that takes the collected spell of base `base` out of the book in every set, as a
/// rented mount's end does: activated 0 makes the ability inactive and the action set index 4
/// names every set (`opcode.0x17b`). Tier 0 is what lets the client use the licence again, as
/// its press check asks for a held tier (`0x1403b1f40`).
pub fn rental_over(base base: Spell4BaseId) -> Frame {
  book_update(base: base.value, tier: 0, action_set_index: 4, activated: 0)
}

/// 0x17b for the ability of base `base` (`opcode.0x17b`).
fn book_update(
  base base: Int,
  tier tier: Int,
  action_set_index action_set_index: Int,
  activated activated: Int,
) -> Frame {
  let body =
    bit_stream.must(
      SpellUpdate(spell4_base_id: base, tier:, action_set_index:, activated:),
      spell_update.encode,
    )
  Frame(message_id: spell_update.message_id, body:)
}

/// 0x01A0 with one entry for each ability and each of the action sets, the tier from
/// `tier_of` (the set, then the ability).
pub fn tiers(
  abilities abilities: List(Spell4BaseId),
  sets sets: List(Int),
  tier_of tier_of: fn(Int, Spell4BaseId) -> Int,
) -> Frame {
  let body =
    bit_stream.must(
      AbilityTiers(
        tiers: list.flat_map(abilities, fn(ability) {
          list.map(sets, fn(action_set_index) {
            AbilityTier(
              spell4_base_id: ability.value,
              tier: tier_of(action_set_index, ability),
              action_set_index:,
            )
          })
        }),
      ),
      ability_tiers.encode,
    )
  Frame(message_id: ability_tiers.message_id, body:)
}

/// The action sets of the book's entry: all four (`opcode.0x1a0`).
pub fn every_set() -> List(Int) {
  action_sets
}

/// The tier of an ability nobody has raised.
pub fn first_tier_of(_set: Int, _ability: Spell4BaseId) -> Int {
  first_tier
}

/// The frames of collected spells, at a play and when one is gained: 0x0111 of each mount and
/// pet at the bag index of its place (a riding licence has no bag slot, `ability_book.Kept`),
/// then one 0x01A0 of them all at the first tier in each set; none for none.
pub fn collected(
  character_number character_number: Int,
  collected collected: List(ability_book.Collected),
) -> List(Frame) {
  case collected {
    [] -> []
    [_, ..] ->
      list.append(
        list.map(ability_book.in_bag(collected:), fn(held) {
          held_ability(
            character_number:,
            bag_index: ability_book.collected_index(position: held.position),
            base: held.base,
          )
        }),
        [
          tiers(
            abilities: ability_book.collected_bases(collected:),
            sets: every_set(),
            tier_of: first_tier_of,
          ),
        ],
      )
  }
}

/// The chat line of a new collectible the player gained: 0x0129 of a mount, which also reloads
/// the collection window (`opcode.0x129`), or 0x01AE of a vanity pet (`opcode.0x1ae`); none for
/// a riding licence. The client reads an id with no spell unchecked, so only a spell with a
/// Spell4 row is named.
pub fn unlocked(held held: ability_book.Collected) -> Result(Frame, Nil) {
  let spell4_id = held.spell4_id
  case held.kind {
    ability_book.Mount ->
      Ok(Frame(
        message_id: mount_unlocked.message_id,
        body: bit_stream.must(MountUnlocked(spell4_id:), mount_unlocked.encode),
      ))
    ability_book.Pet ->
      Ok(Frame(
        message_id: vanity_pet_unlocked.message_id,
        body: bit_stream.must(
          VanityPetUnlocked(spell4_id:),
          vanity_pet_unlocked.encode,
        ),
      ))
    ability_book.Licence(..) -> Error(Nil)
  }
}

/// The frames of a level rise: 0x0111 of each ability it grants, at the bag indexes after
/// the bag the old level held, then one 0x01A0 of the granted abilities and the alternates
/// the plans give them, an ability gated by an AMP at `locked_tier` in each set whose list
/// (`held_amps`, by set) lacks that AMP; none for a rise that grants nothing.
pub fn granted(
  character_number character_number: Int,
  loadout loadout: Loadout,
  plans plans: spell_plan.Plans,
  from_level from_level: Int,
  to_level to_level: Int,
  held_amps held_amps: fn(Int) -> List(EldanAugmentationId),
) -> List(Frame) {
  let abilities = ability_book.granted(loadout:, from_level:, to_level:)
  let locked =
    locked_by_set(
      gates: ability_book.gates(loadout:, level: to_level),
      held_amps:,
    )
  case abilities {
    [] -> []
    [_, ..] -> {
      let first_index = ability_book.size(loadout:, level: from_level)
      list.append(
        list.index_map(abilities, fn(base, offset) {
          held_ability(
            character_number:,
            bag_index: first_index + offset,
            base:,
          )
        }),
        [
          tiers(
            abilities: spell_plan.book(plans:, bag: abilities),
            sets: action_sets,
            tier_of: fn(set, base) {
              shown_tier(locked:, set:, base:, held: first_tier_of(set, base))
            },
          ),
        ],
      )
    }
  }
}

/// 0x0152 naming one action set: the client empties the set's AMP list and reads the result as an
/// action set result (`opcode.0x152`), here 1, ok. The 0x01A3 that follows refills the list.
pub fn amp_reset_result(set set: Int) -> Frame {
  let body =
    bit_stream.must(
      AmpResetResult(set_indices: [set], results: [action_set_ok]),
      amp_reset_result.encode,
    )
  Frame(message_id: amp_reset_result.message_id, body:)
}
