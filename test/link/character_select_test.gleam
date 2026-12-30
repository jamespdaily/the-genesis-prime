//// Character select (`genesis_prime/link/character_select`), the feature the
//// game connection's rule holds one field of. Expected values are its doc
//// comment, as approved on the card, and these places.
//// - The create path: a request is checked, then the store is asked to make
////   the character, then 0x00DC answers with the result the store's answer
////   maps to (opcode.0xdc, lua.Character.OnCreateCharacterFailed: 3 CreateOk,
////   6 name unavailable, 9 account full, 10 name length, anything else "due to
////   an error").
//// - The play path after a create: 0x07DD gets 0x0162 Failed, then the list
////   again, after 0x097F and 0x0968, with 0x0036 before 0x0117
////   (opcode.0x162.after_create, opcode.0x36, opcode.0x968, opcode.0x97f).
//// - The list: the character the client's own rule selects is the one with
////   the largest last-logout float among those that have one
////   (lua.CharacterSelection.OnLoadFromCharacter.preselect); 0 is none.
//// - The rows the tests build, and the real CharacterCustomization rows.
//// It asks the store itself and takes each request's answer in the function of
//// that request (`listed`, `created`), which refuses one while no such ask is
//// out. A second 0x07E0 while the
//// store is asked is the game connection's to hold, with the client's other
//// frames (test/root/game_connection_select_test.gleam).

import genesis_prime/data/message/account_currency_list
import genesis_prime/data/message/account_currency_total.{
  type AccountCurrencyTotal, AccountCurrencyTotal,
}
import genesis_prime/data/message/account_entitlements
import genesis_prime/data/message/character_list
import genesis_prime/data/message/character_list_entry.{type CharacterListEntry}
import genesis_prime/data/message/create_character.{CreateCharacter}
import genesis_prime/data/message/create_character_result.{CreateCharacterResult}
import genesis_prime/data/message/create_result
import genesis_prime/data/message/delete_character.{DeleteCharacter}
import genesis_prime/data/message/delete_character_result.{DeleteCharacterResult}
import genesis_prime/data/message/delete_result
import genesis_prime/data/message/held_entitlement.{type HeldEntitlement}
import genesis_prime/data/message/item_visual.{ItemVisual}
import genesis_prime/data/message/max_character_level.{MaxCharacterLevel}
import genesis_prime/data/message/play_character_refused.{PlayCharacterRefused}
import genesis_prime/data/message/play_refusal
import genesis_prime/data/message/premium_tier.{PremiumTier}
import genesis_prime/data/message/rename_character.{RenameCharacter}
import genesis_prime/data/message/rename_character_result.{RenameCharacterResult}
import genesis_prime/data/message/rename_result
import genesis_prime/data/table/id.{
  CharacterCustomizationLabelId, ClassId, Item2Id, RaceId,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/link/character_select.{Ask, Send, TellGuilds, Warn}
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{Now}
import genesis_prime/platform/store/store.{
  type Character, AccountId, Character, CharacterCreated, CharacterDeleted,
  CharacterRenamed, CreateCharacter as StoreCreate, CreateForNoSuchAccount,
  DeleteCharacter as StoreDelete, GuildLeaderRefused, ListCharacters, LookEntry,
  NameBreaksRule, NameStands, NameTaken, NeedsRename, NewCharacter,
  NewNameBreaksRule, NewNameTaken, NoFreeSlot, NoSuchCharacter, NotRenamable,
  RenameCharacter as StoreRename,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_support
import support/character_tables
import support/costume_support
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

const filetime = 133_900_000_000_000_000

fn listed(
  state: character_select.State,
  characters: List(Character),
) -> Result(#(character_select.State, List(character_select.Effect)), Nil) {
  listed_with_slots(state:, characters:, character_slots: 2)
}

fn listed_with_slots(
  state state: character_select.State,
  characters characters: List(Character),
  character_slots character_slots: Int,
) -> Result(#(character_select.State, List(character_select.Effect)), Nil) {
  listed_holding(state:, characters:, character_slots:, account_currencies: [])
}

/// The list answer for an account that holds these totals of account currencies.
fn listed_holding(
  state state: character_select.State,
  characters characters: List(Character),
  character_slots character_slots: Int,
  account_currencies account_currencies: List(store.HeldAccountCurrency),
) -> Result(#(character_select.State, List(character_select.Effect)), Nil) {
  character_select.listed(
    state,
    character_support.unequipped(characters),
    filetime:,
    realm_id: 1,
    max_characters: 2,
    character_slots:,
    account_currencies:,
    tables: character_tables.shared(),
  )
}

/// A stored character of the account with the given id, name and level; race
/// 1, sex 0 (a human male), class 1, faction 166, no look and no bones.
fn stored(id id: Int, name name: String, level level: Int) -> Character {
  Character(
    character_id: store.character_id(id),
    name:,
    gender: 0,
    race_id: RaceId(1),
    class_id: ClassId(1),
    faction_id: 166,
    level:,
    path: 0,
    place: None,
    look: [],
    bones: [],
    naming: NameStands,
    shown_title_id: 0,
    input_key_set: 3,
    pvp_flags: 0,
  )
}

/// What the effects send, as frames, in order.
fn sent(effects: List(character_select.Effect)) -> List(Frame) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Send(frame:) -> Ok(frame)
      Ask(..) | Warn(..) | TellGuilds(..) -> Error(Nil)
    }
  })
}

/// The one 0x00DC in the effects, decoded.
fn create_result_of(
  effects: List(character_select.Effect),
) -> create_character_result.CreateCharacterResult {
  character_support.create_result_in(sent(effects))
}

/// A create request for CharacterCreation row 466 with a path of 1 and the
/// look of labels 2 and 22.
fn a_request(name: String) -> create_character.CreateCharacter {
  CreateCharacter(
    ..character_support.create_request(name),
    path: 1,
    customisation_labels: [2, 22],
    customisation_values: [1, 1],
  )
}

/// The clock of the creates the tests make: 134,411,457,408,620,000 FILETIME ticks, which is
/// 1,796,672,140,862 Unix ms. A FILETIME counts 100-nanosecond intervals from 1601 and Unix ms
/// from 1970, 116,444,736,000,000,000 ticks apart (opcode.0x117's time is the FILETIME form).
const created_at = Now(monotonic_ms: 5000, filetime: 134_411_457_408_620_000)

fn create(
  request: create_character.CreateCharacter,
) -> #(character_select.State, List(character_select.Effect)) {
  create_at(request, now: created_at)
}

fn create_at(
  request: create_character.CreateCharacter,
  now now: step.Now,
) -> #(character_select.State, List(character_select.Effect)) {
  character_select.create_requested(
    account_id: AccountId(7),
    request:,
    tables: character_tables.shared(),
    character_slots: 2,
    starting_credits: 1000,
    now:,
  )
}

fn delete(
  character_id: Int,
) -> #(character_select.State, List(character_select.Effect)) {
  character_select.delete_requested(
    account_id: AccountId(7),
    request: DeleteCharacter(character_id:),
  )
}

fn rename(
  character_id: Int,
  name: String,
) -> #(character_select.State, List(character_select.Effect)) {
  character_select.rename_requested(
    account_id: AccountId(7),
    request: RenameCharacter(character_id:, name:),
  )
}

// ---- the list ----

pub fn the_clients_0x07e0_asks_the_store_for_the_accounts_characters_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) = character_select.started(AccountId(7))
  assert effects == [Ask(request: ListCharacters(account_id: AccountId(7)))]
  assert character_select.waiting(state)
    as "the store's answer is awaited, so the game connection holds the client's frames"
}

pub fn an_answer_that_comes_with_no_ask_of_its_kind_out_is_none_character_select_takes_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = character_select.started(AccountId(7))
  assert character_select.created(
      asking,
      CharacterCreated(character_id: store.character_id(1)),
    )
    == Error(Nil)
    as "a create's answer is none a list ask gets"
  assert listed(character_select.new(), []) == Error(Nil)
    as "rows nobody asked for"
  let assert Ok(#(state, _)) = listed(asking, [])
  assert !character_select.waiting(state) as "the list is sent"
  assert listed(state, []) == Error(Nil) as "one ask has one answer"
  let #(creating, _) = create(a_request("Ab Cd"))
  assert listed(creating, []) == Error(Nil)
    as "a list is none a create ask gets"
}

pub fn a_list_is_0x0036_with_the_accounts_highest_level_and_then_0x0117_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) =
    listed(asking, [
      stored(id: 1, name: "Ab Cd", level: 12),
      stored(id: 2, name: "Ef Gh", level: 50),
      stored(id: 3, name: "Ij Kl", level: 3),
    ])
  let assert [
    Frame(message_id: 0x097F, ..),
    Frame(message_id: 0x0968, ..),
    Frame(message_id: 0x0966, ..),
    Frame(message_id: 0x0036, body: level),
    Frame(message_id: 0x0117, ..),
  ] = sent(effects)
    as "opcode.0x36: the highest level goes to the client before the list it builds the creation choices from (0x140021bb0)"
  assert max_character_level.decode(level) == Ok(MaxCharacterLevel(50))
    as "opcode.0x36: the highest character level the account has reached, here 50"
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) = listed(asking, [])
  let assert [
    Frame(message_id: 0x097F, ..),
    Frame(message_id: 0x0968, ..),
    Frame(message_id: 0x0966, ..),
    Frame(message_id: 0x0036, body: none),
    Frame(message_id: 0x0117, ..),
  ] = sent(effects)
  assert max_character_level.decode(none) == Ok(MaxCharacterLevel(0))
    as "opcode.0x36: an account with no characters has reached level 0, so the Veteran start stays disabled (0x1400266f0)"
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) =
    listed_holding(
      state: asking,
      characters: [
        stored(id: 1, name: "Ab Cd", level: 12),
        stored(id: 2, name: "Ef Gh", level: 50),
      ],
      character_slots: 2,
      account_currencies: [
        store.HeldAccountCurrency(account_currency_type_id: 6, amount: 2),
        store.HeldAccountCurrency(account_currency_type_id: 15, amount: 300),
      ],
    )
  let assert [
    Frame(message_id: 0x097F, ..),
    Frame(message_id: 0x0968, ..),
    Frame(message_id: 0x0966, ..),
    Frame(message_id: 0x0036, body: level),
    Frame(message_id: 0x0117, ..),
  ] = sent(effects)
    as "opcode.0x966 comes before 0x0036 for an account that holds currencies, and the frames after it do not move"
  assert max_character_level.decode(level) == Ok(MaxCharacterLevel(50))
    as "opcode.0x36: the highest level is still 50"
}

/// The totals the 0x0966 in the effects carries, in its order.
fn account_totals_of(
  effects: List(character_select.Effect),
) -> List(AccountCurrencyTotal) {
  let assert Ok(message) =
    account_currency_list.decode(body_of(effects, message_id: 0x0966))
    as "0x0966 decodes"
  message.entries
}

pub fn a_list_reply_sends_0x966_with_each_account_total_before_the_character_list_test() -> Nil {
  use <- owned_test.run(60_000)
  // The store answers the rows in any order; the frame lists them in ascending id.
  let held = [
    store.HeldAccountCurrency(
      account_currency_type_id: 15,
      amount: 5_000_000_000,
    ),
    store.HeldAccountCurrency(account_currency_type_id: 6, amount: 2),
  ]
  let characters = [stored(id: 1, name: "Ab Cd", level: 4)]
  let ids = fn(effects) {
    list.map(sent(effects), fn(frame) { frame.message_id })
  }
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, holding)) =
    listed_holding(
      state: asking,
      characters:,
      character_slots: 2,
      account_currencies: held,
    )
  assert ids(holding) == [0x097F, 0x0968, 0x0966, 0x0036, 0x0117]
    as "opcode.0x966.order: one 0x0966 among the account's frames, before 0x0036 and 0x0117 (the client places no order, so this is the server's choice)"
  assert account_totals_of(holding)
    == [
      AccountCurrencyTotal(account_currency_type_id: 6, total: 2),
      AccountCurrencyTotal(account_currency_type_id: 15, total: 5_000_000_000),
    ]
    as "opcode.0x966: every total the account holds, in ascending id"
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, holding_none)) =
    listed_holding(
      state: asking,
      characters:,
      character_slots: 2,
      account_currencies: [],
    )
  assert ids(holding_none) == [0x097F, 0x0968, 0x0966, 0x0036, 0x0117]
    as "an account holding none is sent the same frames"
  assert account_totals_of(holding_none) == []
    as "opcode.0x966: a count of 0, which the client reads as no entry and keeps its reset 0"
  let #(refused, _) =
    character_select.play_refused(account_id: AccountId(7), character_id: 1)
  let assert Ok(#(_, after_refusal)) =
    listed_holding(
      state: refused,
      characters:,
      character_slots: 2,
      account_currencies: held,
    )
  assert ids(after_refusal) == [0x097F, 0x0968, 0x0966, 0x0036, 0x0117]
    as "the list that follows a refused play sends 0x0966 too"
  assert account_totals_of(after_refusal) == account_totals_of(holding)
    as "and the same totals"
}

pub fn a_list_built_from_0x07e0_selects_no_character_by_its_logout_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) =
    listed(asking, [
      stored(id: 1, name: "Ab Cd", level: 1),
      stored(id: 2, name: "Ef Gh", level: 1),
    ])
  assert list.map(entries(effects), fn(entry) { entry.last_logged_out_days })
    == [0, 0]
    as "lua.CharacterSelection.OnLoadFromCharacter.preselect: a character sent with 0 has no last logout, so the client selects the first in the list"
}

pub fn an_entry_carries_the_level_the_character_is_stored_with_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) =
    listed(asking, [
      stored(id: 1, name: "Ab Cd", level: 12),
      stored(id: 2, name: "Ij Kl", level: 3),
    ])
  assert list.map(entries(effects), fn(entry) { entry.level }) == [12, 3]
    as "opcode.0x117: each entry's level is the level its character is stored with (a character made from a Veteran row is stored at level 3)"
}

// ---- the entry's appearance ----

pub fn an_entry_carries_the_body_visuals_of_its_look_and_its_bones_test() -> Nil {
  use <- owned_test.run(60_000)
  let character =
    Character(
      ..stored(id: 1, name: "Ab Cd", level: 1),
      look: character_tables.row_10_look(),
      bones: [0x3F800000, 0x40000000],
      naming: NameStands,
      shown_title_id: 0,
      input_key_set: 3,
      pvp_flags: 0,
    )
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) = listed(asking, [character])
  let assert [entry] = entries(effects)
  assert list.contains(
    entry.body_visuals,
    ItemVisual(slot: 25, display_id: 137, item_color_set_id: 0, dye: 0),
  )
    as "CharacterCustomization row 10 (race 1, sex 0, slot 25, labels 21 = 2 and 2 = 1, display 137): a Dominion human male with that look has display 137 on BodyFace"
  assert entry.worn_visuals == []
    as "opcode.0x117.costume_slots: a character that holds nothing at location 0 is drawn with none"
  assert entry.bone_values == [0x3F800000, 0x40000000]
    as "opcode.0x25b: the bone values the client sent come back as they were"
  assert entry.costume_slot_mask == 0
    && entry.costume_item_ids == []
    && entry.costume_dyes == []
    as "0x140027380: a character with no worn items has no mask bit, so every armour and weapon slot draws nothing"
}

/// The Warrior of faction 167's chest and weapon (CharacterCreation row 466,
/// Item2.novice_visuals): the displays 3838 in slot 1 and 119 in slot 20.
const novice_chest = 81_359

const novice_weapon = 81_346

fn worn_by(character: Character, items: List(Int)) -> store.ListedCharacter {
  store.ListedCharacter(
    character:,
    worn: list.map(items, Item2Id),
    costume: None,
  )
}

fn listed_worn(
  characters: List(store.ListedCharacter),
  tables tables: table_store.Tables,
) -> List(character_select.Effect) {
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) =
    character_select.listed(
      asking,
      characters,
      filetime:,
      realm_id: 1,
      max_characters: 2,
      character_slots: 2,
      account_currencies: [],
      tables:,
    )
  effects
}

pub fn an_entry_carries_the_worn_visuals_and_slot_mask_of_a_chest_piece_and_a_weapon_test() -> Nil {
  use <- owned_test.run(10_000)
  let effects =
    listed_worn(
      [
        worn_by(stored(id: 1, name: "Ab Cd", level: 1), [
          novice_weapon,
          novice_chest,
        ]),
      ],
      tables: character_tables.shared(),
    )
  let assert [entry] = entries(effects)
  assert entry.worn_visuals
    == [
      ItemVisual(slot: 1, display_id: 3838, item_color_set_id: 0, dye: 0),
      ItemVisual(slot: 20, display_id: 119, item_color_set_id: 0, dye: 0),
    ]
    as "opcode.0x262.worn_visuals, Item2.novice_visuals: the chest and the weapon are drawn in slots 1 and 20, in slot order"
  assert entry.costume_slot_mask == 0x41
    as "0x140027380: bit 0 for slot 1 and bit 6 for slot 20 are the only ones set"
  assert entry.costume_item_ids == [novice_chest, 0, 0, 0, 0, 0, novice_weapon]
    as "0x140027380: the item of each set bit in its place, 0 in the others"
  assert entry.costume_dyes == [0, 0, 0, 0, 0, 0, 0]
    as "a dye of 0 beside each id, as the 0x262 sends"
}

/// `opcode.0x117.costume_slots` and `opcode.0xd8`: the select screen draws the item its mask bit
/// names, so under a costume each slot names the item drawn there. 69754 is a chest of level 50,
/// whose display is 4595, and 81334 a head piece.
pub fn the_select_screen_shows_the_worn_costume_test() -> Nil {
  use <- owned_test.run(10_000)
  let chest_costume = 69_754
  let head_costume = 81_334
  let under = [novice_weapon, novice_chest]
  let dressed =
    store.ListedCharacter(
      character: stored(id: 1, name: "Ab Cd", level: 1),
      worn: list.map(under, Item2Id),
      // The weapon slot (bit 6) is hidden.
      costume: Some(
        store.HeldCostume(
          index: 0,
          shown_slots: 0x3F,
          pieces: [
            chest_costume,
            0,
            head_costume,
            0,
            0,
            0,
            0,
          ],
          dyes: [0, 0, 0, 0, 0, 0, 0],
        ),
      ),
    )
  // A character whose worn index has no stored costume is listed with none.
  let bare = worn_by(stored(id: 2, name: "Ef Gh", level: 1), under)
  let assert [first, second] =
    entries(listed_worn([dressed, bare], tables: character_tables.shared()))
    as "two entries"
  assert first.costume_slot_mask == 0x05
    as "bit 0 for the chest and bit 2 for the head; the hidden weapon has none"
  assert first.costume_item_ids == [chest_costume, 0, head_costume, 0, 0, 0, 0]
    as "the item drawn in each slot"
  assert list.map(first.worn_visuals, fn(visual) { visual.slot }) == [1, 3]
    as "the visuals of the two slots"
  let assert [chest_visual, _] = first.worn_visuals
    as "the chest comes first, in slot order"
  assert chest_visual.display_id == 4595 as "the costume's chest is drawn"
  assert second.costume_slot_mask == 0x41
    && second.costume_item_ids == [novice_chest, 0, 0, 0, 0, 0, novice_weapon]
    as "with no stored costume the worn items show"
}

/// `0x1400201f0` stores a visual's dye as it comes, where the world's readers fill its undyed
/// channels from the colour set (`0x140458db0`), so the list sends it filled. The chest 447 names
/// the ItemColorSet 319, whose ramps 156, 106 and 116 have the rampIndexes 155, 105 and 115.
pub fn an_undyed_channel_of_a_dyed_piece_keeps_the_items_colour_test() -> Nil {
  use <- owned_test.run(10_000)
  let chest_dye_of = fn(dye) {
    let dressed =
      store.ListedCharacter(
        character: stored(id: 1, name: "Ab Cd", level: 1),
        worn: [Item2Id(447)],
        costume: Some(
          store.HeldCostume(
            ..costume_support.chest_only(
              index: 0,
              shown_slots: 0x7F,
              item2_id: 0,
            ),
            dyes: [dye, 0, 0, 0, 0, 0, 0],
          ),
        ),
      )
    let assert [entry] =
      entries(listed_worn([dressed], tables: fixture_tables.shared()))
      as "one entry"
    let assert [visual] = entry.worn_visuals as "the chest alone"
    assert visual.item_color_set_id == 319 as "the chest's own colour set"
    visual.dye
  }
  let packed = fn(first, second, third) {
    0x8000_0000 + first + second * 1024 + third * 1_048_576
  }
  assert chest_dye_of(packed(3, 0, 0)) == packed(3, 105, 115)
    as "channels 1 and 2 keep the chest's colours"
  assert chest_dye_of(packed(0, 4, 0)) == packed(155, 4, 115)
    as "channels 0 and 2 keep them"
  assert chest_dye_of(packed(3, 4, 5)) == packed(3, 4, 5)
    as "a dye of every channel is sent as it is"
  assert chest_dye_of(0) == 0 as "with no dye the client reads the set itself"
}

pub fn each_entry_carries_the_worn_items_of_its_own_character_in_the_lists_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let effects =
    listed_worn(
      [
        worn_by(stored(id: 1, name: "Ab Cd", level: 1), [novice_chest]),
        worn_by(stored(id: 2, name: "Ef Gh", level: 1), [novice_weapon]),
        worn_by(stored(id: 3, name: "Ij Kl", level: 1), []),
      ],
      tables: character_tables.shared(),
    )
  assert list.map(entries(effects), fn(entry) {
      #(entry.character_id, entry.costume_slot_mask, entry.worn_visuals)
    })
    == [
      #(1, 0x01, [
        ItemVisual(slot: 1, display_id: 3838, item_color_set_id: 0, dye: 0),
      ]),
      #(2, 0x40, [
        ItemVisual(slot: 20, display_id: 119, item_color_set_id: 0, dye: 0),
      ]),
      #(3, 0, []),
    ]
    as "opcode.0x117: each entry holds the visuals and mask of the items its own character wears, in the order of the list"
}

pub fn a_worn_item_the_tables_cannot_dress_is_warned_about_and_the_entry_is_still_sent_test() -> Nil {
  use <- owned_test.run(10_000)
  // A copy of the weapon at a power level no ItemDisplaySourceEntry of its source holds.
  use tables <- fixture_tables.added(
    table: "Item2",
    copy_of: novice_weapon,
    id: 99_002,
    with: [#("powerLevel", Integer(9999))],
  )
  let effects =
    listed_worn(
      [worn_by(stored(id: 1, name: "Ab Cd", level: 1), [novice_chest, 99_002])],
      tables:,
    )
  let assert [entry] = entries(effects)
  assert entry.costume_slot_mask == 0x01
    && list.map(entry.worn_visuals, fn(visual) { visual.slot }) == [1]
    as "the chest is still drawn and the entry still sent"
  let assert [Warn(text:)] =
    list.filter(effects, fn(effect) {
      case effect {
        Warn(..) -> True
        Ask(..) | Send(..) | TellGuilds(..) -> False
      }
    })
    as "one warning, for the one item the tables cannot dress"
  assert string.contains(text, "99002")
    && string.contains(text, "ItemDisplaySourceEntry")
    as "the warning names the item and says which table has no row"
}

// ---- create ----

pub fn a_valid_request_asks_the_store_to_make_the_character_with_the_slot_count_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) = create(a_request("Ab Cd"))
  assert effects
    == [
      Ask(request: StoreCreate(
        account_id: AccountId(7),
        character: NewCharacter(
          name: "Ab Cd",
          gender: 1,
          race_id: RaceId(1),
          class_id: ClassId(1),
          faction_id: 167,
          level: 1,
          experience: 0,
          path: 1,
          place: character_tables.novice_start_place(),
          look: [
            LookEntry(label: CharacterCustomizationLabelId(2), value: 1),
            LookEntry(label: CharacterCustomizationLabelId(22), value: 1),
          ],
          bones: character_support.bones(46),
          starting_items: character_support.row_466_items(),
          starting_credits: 1000,
        ),
        character_slots: 2,
        saved_at_unix_ms: 1_796_672_140_862,
      )),
    ]
    as "CharacterCreation row 466 gives class 1, race 1, sex 1 and faction 167, and its PreTutorial start WorldLocation2 row 51596 (World 3460, zone 6009 and its position); the request gives the name, path, look and bones; the slot count is the account's (lua.CharacterSelection.OnLoadFromCharacter: 2 without an entitlement)"
  assert character_select.waiting(state) as "the store's answer is awaited"
}

pub fn a_create_asks_the_store_to_save_the_recorded_time_with_the_character_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first saved time is the step's recorded clock, the one a replay of the recording holds,
  // in Unix ms. 134,411,457,408,620,000 FILETIME ticks are 1,796,672,140,862 ms and
  // 135,444,736,009,990,000 are 1,900,000,000,999 ms, each less 116,444,736,000,000,000 ticks
  // and divided by 10,000; the monotonic clock differs in each, so it is not the time.
  let asked_at = fn(now: step.Now) {
    let #(_, effects) = create_at(a_request("Ab Cd"), now:)
    let assert [Ask(request: StoreCreate(saved_at_unix_ms:, ..))] = effects
      as "a valid request asks the store to make the character"
    saved_at_unix_ms
  }
  assert asked_at(Now(monotonic_ms: 5000, filetime: 134_411_457_408_620_000))
    == 1_796_672_140_862
    as "the ask carries the recorded time in Unix ms"
  assert asked_at(Now(monotonic_ms: 9000, filetime: 135_444_736_009_990_000))
    == 1_900_000_000_999
    as "another recorded time is carried as it is, to the millisecond"
}

pub fn the_stores_answer_to_a_create_becomes_the_result_the_client_shows_test() -> Nil {
  use <- owned_test.run(60_000)
  let result_for = fn(answer) {
    let #(asking, _) = create(a_request("Ab Cd"))
    let assert Ok(#(state, effects)) = character_select.created(asking, answer)
    assert !character_select.waiting(state) as "the result is sent"
    create_result_of(effects)
  }
  assert result_for(
      CharacterCreated(character_id: store.character_id(0x1_0000_0001)),
    )
    == CreateCharacterResult(
      character_id: 0x1_0000_0001,
      unread_2: 0,
      result: create_result.CreateOk,
    )
    as "opcode.0xdc: the new character's id, 0 in the field the client never reads (opcode.0xdc.field_2), and CreateOk"
  assert result_for(NameTaken)
    == CreateCharacterResult(
      character_id: 0,
      unread_2: 0,
      result: create_result.NameUnavailable,
    )
    as "lua.Character.OnCreateCharacterFailed: 6, 'that name is not available'"
  assert result_for(NameBreaksRule)
    == CreateCharacterResult(
      character_id: 0,
      unread_2: 0,
      result: create_result.NameLength,
    )
    as "lua.Character.OnCreateCharacterFailed: 10, 'Character names may only contain 3 to 20 letters.'"
  assert result_for(NoFreeSlot)
    == CreateCharacterResult(
      character_id: 0,
      unread_2: 0,
      result: create_result.AccountFull,
    )
    as "lua.Character.OnCreateCharacterFailed: 9, 'your account is full'"
}

pub fn a_name_that_breaks_rule_0_is_asked_of_the_store_whose_table_refuses_it_with_0x00dc_name_length_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, effects) = create(a_request("Abcd"))
  let assert [Ask(request: StoreCreate(character: NewCharacter(name:, ..), ..))] =
    effects
    as "the name's rule 0 is the table's, so the rule asks the store like any create"
  assert name == "Abcd"
  assert character_select.waiting(asking)
  let assert Ok(#(state, effects)) =
    character_select.created(asking, NameBreaksRule)
  assert create_result_of(effects).result == create_result.NameLength
    as "lua.Character.OnCreateCharacterFailed: 10"
  assert list.all(effects, fn(effect) {
    case effect {
      Send(..) -> True
      Ask(..) | Warn(..) | TellGuilds(..) -> False
    }
  })
    as "a name is a player's to mistype, so no warning, and nothing more is asked"
  assert !character_select.waiting(state)
}

pub fn a_create_for_an_account_the_store_does_not_have_is_0x00dc_create_failed_with_a_warning_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = create(a_request("Ab Cd"))
  let assert Ok(#(state, effects)) =
    character_select.created(asking, CreateForNoSuchAccount)
  assert create_result_of(effects).result == create_result.CreateFailed
    as "lua.Character.OnCreateCharacterFailed: 4 is 'due to an error': the logged-in account has no row, which is the server's fault, not the player's"
  assert list.length(warnings(effects)) == 1
  assert !character_select.waiting(state)
}

pub fn a_request_the_client_would_not_send_is_refused_with_a_warning_naming_the_row_and_nothing_is_asked_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) =
    create(create_character.CreateCharacter(..a_request("Ab Cd"), path: 4))
  assert create_result_of(effects).result == create_result.CreateFailed
    as "lua.Character.OnCreateCharacterFailed: 4 is 'due to an error'"
  let assert [Warn(text:)] =
    list.filter(effects, fn(effect) {
      case effect {
        Warn(..) -> True
        Ask(..) | Send(..) | TellGuilds(..) -> False
      }
    })
    as "the refusal is logged once"
  assert string.contains(text, "466") as "the warning names the creation row"
  assert list.all(effects, fn(effect) {
    case effect {
      Ask(..) | TellGuilds(..) -> False
      Send(..) | Warn(..) -> True
    }
  })
    as "nothing is stored"
  assert !character_select.waiting(state)
}

// ---- delete ----

/// The warnings among the effects.
fn warnings(effects: List(character_select.Effect)) -> List(String) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Warn(text:) -> Ok(text)
      Ask(..) | Send(..) | TellGuilds(..) -> Error(Nil)
    }
  })
}

pub fn the_clients_0x0352_asks_the_store_to_delete_the_character_of_the_account_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) = delete(0x1_0000_0002)
  assert effects
    == [
      Ask(request: StoreDelete(
        account_id: AccountId(7),
        character_id: store.character_id(0x1_0000_0002),
      )),
    ]
    as "opcode.0x352: the request names the character by its id; the store deletes it only if the account has it"
  assert character_select.waiting(state) as "the store's answer is awaited"
}

pub fn a_deleted_character_is_0x00e6_result_0_with_value_0_and_no_new_list_follows_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = delete(5)
  let assert Ok(#(state, effects)) =
    character_select.deleted(asking, CharacterDeleted)
  assert character_support.delete_result_in(sent(effects))
    == DeleteCharacterResult(result: delete_result.DeleteOk, data: 0)
    as "opcode.0xe6: result 0 removes the character from the client's own list, and the value is read only for result 2 (opcode.0xe6.value), so 0 is safe"
  assert list.length(effects) == 1
    as "lua.CharacterSelection.OnCharacterDeleteResult: the client rebuilds its list itself, so no new 0x0117 is needed"
  assert !character_select.waiting(state) as "the result is sent"
}

pub fn a_character_the_account_does_not_have_is_0x00e6_result_1_with_a_warning_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = delete(5)
  let assert Ok(#(state, effects)) =
    character_select.deleted(asking, NoSuchCharacter)
  assert character_support.delete_result_in(sent(effects))
    == DeleteCharacterResult(result: delete_result.DeleteFailed, data: 0)
    as "lua.CharacterSelection.OnCharacterDeleteResult: 1 DeleteFailed shows 'Something went wrong...'"
  let assert [text] = warnings(effects)
    as "the real client deletes only a listed character, so the request is logged once"
  assert string.contains(text, "5") as "the warning names the character's id"
  assert !character_select.waiting(state)
}

pub fn a_guild_leaders_delete_is_refused_as_the_guild_masters_test() -> Nil {
  use <- owned_test.run(5000)
  let #(asking, _) = delete(5)
  let assert Ok(#(_, effects)) =
    character_select.deleted(asking, GuildLeaderRefused(led: 1))
  assert character_support.delete_result_in(sent(effects))
    == DeleteCharacterResult(result: delete_result.GuildMaster, data: 1)
    as "the client is told it leads one guild"
}

pub fn a_deleted_member_is_told_gone_in_each_guild_test() -> Nil {
  use <- owned_test.run(5000)
  let #(asking, _) = delete(5)
  let guild_ids = [store.GuildId(7), store.GuildId(100), store.GuildId(101)]
  let assert Ok(#(_, effects)) =
    character_select.deleted(
      asking,
      store.CharacterDeletedFromGuilds(guild_ids:),
    )
  assert list.filter_map(effects, fn(effect) {
      case effect {
        TellGuilds(guilds_rule.CharacterGone(guild:, character:)) ->
          Ok(#(guild, store.character_id_number(character)))
        _ -> Error(Nil)
      }
    })
    == list.map(guild_ids, fn(guild) { #(guild, 5) })

  // The value of 0x00e6 result 2 is the count of the guilds it leads (opcode.0xe6.value).
  let #(asking, _) = delete(5)
  let assert Ok(#(_, effects)) =
    character_select.deleted(asking, GuildLeaderRefused(led: 2))
  assert character_support.delete_result_in(sent(effects))
    == DeleteCharacterResult(result: delete_result.GuildMaster, data: 2)
}

pub fn a_delete_answer_with_no_delete_asked_is_none_character_select_takes_test() -> Nil {
  use <- owned_test.run(60_000)
  assert character_select.deleted(character_select.new(), CharacterDeleted)
    == Error(Nil)
    as "no ask is out"
  let #(listing, _) = character_select.started(AccountId(7))
  assert character_select.deleted(listing, CharacterDeleted) == Error(Nil)
    as "a list is asked for, not a delete"
}

// ---- rename ----

pub fn the_clients_0x0786_with_a_name_that_passes_rule_0_asks_the_store_to_rename_the_character_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) = rename(5, "Ab Cd")
  assert effects
    == [
      Ask(request: StoreRename(
        account_id: AccountId(7),
        character_id: store.character_id(5),
        name: "Ab Cd",
      )),
    ]
    as "opcode.0x786: the character's id and the name the player typed"
  assert character_select.waiting(state)
}

pub fn a_name_that_breaks_rule_0_is_asked_of_the_store_whose_table_refuses_it_with_0x014b_result_15_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, effects) = rename(5, "Abcd")
  assert effects
    == [
      Ask(request: StoreRename(
        account_id: AccountId(7),
        character_id: store.character_id(5),
        name: "Abcd",
      )),
    ]
    as "the name's rule 0 is the table's, so the rule asks the store like any rename"
  let assert Ok(#(state, effects)) =
    character_select.renamed(asking, NewNameBreaksRule)
  assert character_support.rename_result_in(sent(effects))
    == RenameCharacterResult(
      result: rename_result.NameLength,
      character_id: 5,
      name: "Abcd",
    )
    as "lua.CharacterSelection.OnCharacterRenameResult: 15 shows 'Character names may only contain 3 to 20 letters.'; the name is the request's"
  assert warnings(effects) == []
    as "a name is a player's to mistype, so no warning, as for a create"
  assert list.length(effects) == 1 as "nothing more is asked"
  assert !character_select.waiting(state)
}

pub fn the_stores_answer_to_a_rename_becomes_the_result_the_client_shows_test() -> Nil {
  use <- owned_test.run(60_000)
  let result_for = fn(answer) {
    let #(asking, _) = rename(0x1_0000_0001, "Ab Cd")
    let assert Ok(#(state, effects)) = character_select.renamed(asking, answer)
    assert !character_select.waiting(state) as "the result is sent"
    #(character_support.rename_result_in(sent(effects)), warnings(effects))
  }
  assert result_for(CharacterRenamed(name: "Ab Cd"))
    == #(
      RenameCharacterResult(
        result: rename_result.RenameOk,
        character_id: 0x1_0000_0001,
        name: "Ab Cd",
      ),
      [],
    )
    as "opcode.0x14b: 18 gives the listed character with that id the name and clears its mark; the name is the stored one"
  assert result_for(NewNameTaken)
    == #(
      RenameCharacterResult(
        result: rename_result.NameUnavailable,
        character_id: 0x1_0000_0001,
        name: "Ab Cd",
      ),
      [],
    )
    as "lua.CharacterSelection.OnCharacterRenameResult: 16 'The name you picked is unavailable.'"
  assert result_for(NewNameBreaksRule)
    == #(
      RenameCharacterResult(
        result: rename_result.NameLength,
        character_id: 0x1_0000_0001,
        name: "Ab Cd",
      ),
      [],
    )
    as "lua.CharacterSelection.OnCharacterRenameResult: 15; the name is the request's"
  let #(refused, logged) = result_for(NotRenamable)
  assert refused
    == RenameCharacterResult(
      result: rename_result.RenameFailed,
      character_id: 0x1_0000_0001,
      name: "Ab Cd",
    )
    as "lua.CharacterSelection.OnCharacterRenameResult: 13 'We are unable to process your request at this time.'"
  assert list.length(logged) == 1
    as "the real client offers a rename only for a marked character of its own list, so the request is logged"
}

pub fn a_rename_answer_with_no_rename_asked_is_none_character_select_takes_test() -> Nil {
  use <- owned_test.run(60_000)
  assert character_select.renamed(character_select.new(), NewNameTaken)
    == Error(Nil)
  let #(deleting, _) = delete(5)
  assert character_select.renamed(deleting, NotRenamable) == Error(Nil)
    as "a delete is asked for, not a rename"
}

pub fn an_entry_carries_the_rename_bit_from_the_characters_naming_and_the_in_world_fields_are_zeros_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) =
    listed(asking, [
      Character(..stored(id: 1, name: "Ab Cd", level: 1), naming: NeedsRename),
      stored(id: 2, name: "Ef Gh", level: 1),
    ])
  assert list.map(entries(effects), fn(entry) { entry.requires_rename })
    == [1, 0]
    as "lua.CharacterSelection.OnSelectCharacter: bRequiresRename opens the rename form; opcode.0x117 names the entry's bit"
  let assert [_, _, _, _, Frame(message_id: 0x0117, body:)] = sent(effects)
  let assert Ok(list_message) = character_list.decode(body)
  assert list_message.in_world_realm_id == 0
    && list_message.in_world_character_id == 0
    && list_message.in_world_logoff_ms == 0
    as "lua.CharacterSelection.OnRemoveCountdown: the client reads a character still in the world only with a realm and an id that are not 0; no session enters the world yet"
}

// ---- a play world entry refuses ----

pub fn a_refused_play_is_0x0162_failed_and_the_list_is_asked_for_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, effects) =
    character_select.play_refused(account_id: AccountId(7), character_id: 42)
  let assert [Send(Frame(message_id: 0x0162, body:)), Ask(request:)] = effects
    as "opcode.0x162.after_create: 0x0162 first, then the store is asked for the list"
  assert play_character_refused.decode(body)
    == Ok(PlayCharacterRefused(result: play_refusal.Failed))
    as "opcode.0x162: 2 Failed is the generic refusal"
  assert request == ListCharacters(account_id: AccountId(7))
  assert character_select.waiting(state)
}

pub fn after_a_refused_play_the_character_it_named_is_selected_by_the_clients_rule_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) =
    character_select.play_refused(account_id: AccountId(7), character_id: 2)
  let assert Ok(#(state, effects)) =
    listed(asking, [
      stored(id: 1, name: "Ab Cd", level: 4),
      stored(id: 2, name: "Ef Gh", level: 1),
      stored(id: 3, name: "Ij Kl", level: 9),
    ])
  assert !character_select.waiting(state)
  let assert [
    Frame(message_id: 0x097F, ..),
    Frame(message_id: 0x0968, ..),
    Frame(message_id: 0x0966, ..),
    Frame(message_id: 0x0036, ..),
    Frame(message_id: 0x0117, ..),
  ] = sent(effects)
    as "opcode.0x36 and opcode.0x117 follow 0x0162, which was sent when the play was refused, with the tier and the entitlements the client's list reads"
  let days =
    list.map(entries(effects), fn(entry) { entry.last_logged_out_days })
  let assert [0, chosen, 0] = days
    as "lua.CharacterSelection.OnLoadFromCharacter.preselect: only the character named has a last logout"
  let assert <<value:float-size(32)>> = <<chosen:size(32)>>
  assert value <. 0.0 && value >. -1.0
    as "the entry's float is signed days from now, negative for a past logout (0x1401e83a0): a logout a moment ago is the largest value there can be, and 0 is none"
  assert list.map(entries(effects), fn(entry) { entry.character_id })
    == [1, 2, 3]
    as "the list keeps the store's order"
  // A character the account does not have selects nobody by its logout.
  let #(asking, _) =
    character_select.play_refused(account_id: AccountId(7), character_id: 99)
  let assert Ok(#(_, effects)) =
    listed(asking, [stored(id: 1, name: "Ab Cd", level: 4)])
  assert list.map(entries(effects), fn(entry) { entry.last_logged_out_days })
    == [0]
}

/// The body of the message with this id that the effects send.
fn body_of(
  effects: List(character_select.Effect),
  message_id message_id: Int,
) -> BitArray {
  let assert Ok(Frame(body:, ..)) =
    list.find(sent(effects), fn(frame) { frame.message_id == message_id })
    as "the effects send the message"
  body
}

/// The entries of the 0x0117 in the effects.
fn entries(effects: List(character_select.Effect)) -> List(CharacterListEntry) {
  let assert Ok(list) =
    character_list.decode(body_of(effects, message_id: 0x0117))
    as "0x0117 decodes"
  list.characters
}

// ---- the account's slots the client shows ----

/// The entries of the 0x0968 in the effects.
fn entitlements_of(
  effects: List(character_select.Effect),
) -> List(HeldEntitlement) {
  let assert Ok(message) =
    account_entitlements.decode(body_of(effects, message_id: 0x0968))
    as "0x0968 decodes"
  message.entitlements
}

/// The slots the client's character select offers a client of premium system
/// `base` (2 for Hybrid, 3 for VIP) when it is sent `entitlements`: the base
/// plus the count of entitlement 12 when the account holds it, the larger of
/// the base and the characters listed otherwise
/// (lua.CharacterSelection.OnLoadFromCharacter).
fn client_slots(
  base base: Int,
  entitlements entitlements: List(HeldEntitlement),
  listed listed: Int,
) -> Int {
  case
    list.find(entitlements, fn(entry) {
      entry.entitlement_id == 12 && entry.count > 0
    })
  {
    Ok(entry) -> base + entry.count
    Error(Nil) -> int.max(base, listed)
  }
}

pub fn a_list_is_sent_after_the_premium_tier_and_the_entitlements_in_that_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) =
    listed_with_slots(state: asking, characters: [], character_slots: 6)
  assert list.map(sent(effects), fn(frame) { frame.message_id })
    == [0x097F, 0x0968, 0x0966, 0x0036, 0x0117]
    as "opcode.0x97f before opcode.0x968, since 0x968 refreshes the tier and a tier never sent drops from 255 to 0; both before opcode.0x117, which character select reads them from when it arrives"
  let assert Ok(Frame(body:, ..)) =
    list.find(sent(effects), fn(frame) { frame.message_id == 0x097F })
  assert premium_tier.decode(body) == Ok(PremiumTier(tier: 1))
    as "lua.AccountItemLib.GetPremiumTier.users: tier 1 is Signature, which the client shows today (255 counts as Signature); tier 0 would show Basic and its upsells"
}

/// The entitlements sent: BaseCharacterSlots (12) with `extra_slots`, and what every account is
/// given: the two that lift a trial account's caps (10 and 14, `AccountItem.trial_entitlements`),
/// EconomyParticipation (15) and the realm bank's unlock (74). The client adds this list to the
/// character's own (`0x1403d2140`).
fn the_entitlements(extra_slots extra_slots: Int) -> List(HeldEntitlement) {
  [
    held_entitlement.HeldEntitlement(entitlement_id: 10, count: 1),
    held_entitlement.HeldEntitlement(entitlement_id: 12, count: extra_slots),
    held_entitlement.HeldEntitlement(entitlement_id: 14, count: 1),
    held_entitlement.HeldEntitlement(entitlement_id: 15, count: 1),
    held_entitlement.HeldEntitlement(entitlement_id: 74, count: 1),
  ]
}

pub fn with_6_slots_the_entitlements_hold_base_character_slots_4_and_with_2_they_hold_0_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, six)) =
    listed_with_slots(state: asking, characters: [], character_slots: 6)
  assert entitlements_of(six) == the_entitlements(extra_slots: 4)
    as "lua.CharacterSelection.OnLoadFromCharacter: Hybrid gives 2 slots from the reward property, and the account's BaseCharacterSlots (Entitlement 12) count is added, so 6 slots is a count of 4"
  assert client_slots(base: 2, entitlements: entitlements_of(six), listed: 0)
    == 6
    as "the client's own sum for a Hybrid client"
  let assert Ok(#(_, two)) =
    listed_with_slots(state: asking, characters: [], character_slots: 2)
  assert entitlements_of(two) == the_entitlements(extra_slots: 0)
    as "2 slots is the client's own count for an account with no entitlement, and a count of 0 counts as absent (0x1404e4960); the entry is sent so a count the client holds from an earlier list is overwritten, since 0x968 sets only the entries it lists (SetAccountEntitlement 0x1400062c0)"
  let assert Ok(#(_, fourteen)) =
    listed_with_slots(state: asking, characters: [], character_slots: 14)
  assert entitlements_of(fourteen) == the_entitlements(extra_slots: 12)
    as "Entitlement 12's maxCount is 12, so 14 slots, the client's most, is the largest count it has"
}

pub fn a_client_of_the_vip_system_offers_one_slot_more_than_a_create_is_allowed_test() -> Nil {
  use <- owned_test.run(60_000)
  let server_slots = 6
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) =
    listed_with_slots(
      state: asking,
      characters: [],
      character_slots: server_slots,
    )
  let vip_slots =
    client_slots(base: 3, entitlements: entitlements_of(effects), listed: 0)
  assert vip_slots == 7
    as "RewardPropertyPremiumModifier row 119: a client started with gmode 1 (VIP) gets 3 slots from the reward property, and the entitlement's 4 is added to it"
  assert vip_slots == server_slots + 1
    as "the gap: the server sends the same entitlements to every client and never reads the gmode the client sends in 0x0592, so a VIP client offers one slot more than the server's refusal of a create allows (CreateFailed_AccountFull)"
}

pub fn the_account_is_sent_the_shared_bank_unlock_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(asking, _) = character_select.started(AccountId(7))
  let assert Ok(#(_, effects)) =
    listed_with_slots(state: asking, characters: [], character_slots: 6)
  assert list.contains(
    entitlements_of(effects),
    held_entitlement.HeldEntitlement(entitlement_id: 74, count: 1),
  )
    as "C player.realm_bank_capacity: without entitlement 74 the client's realm bank holds 0 slots"
  assert !list.any(sent(effects), fn(frame) { frame.message_id == 0x0111 })
    as "it is held before the world entry that adds the first item, at each of which the client works the size out again"
}
