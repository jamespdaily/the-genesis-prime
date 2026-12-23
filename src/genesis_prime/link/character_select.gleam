//// Character select, the first thing a game connection does once its session
//// key is taken: the account's character list the client shows, and creating
//// a character from it. Its own state and effects sit in one field of the game
//// connection's rule (genesis_prime/connection/connection), which turns them into its own.
////
//// ```
//// client                rule                    effects
//// 0x07E0             ─▶ started(account_id)  ─▶ Ask(ListCharacters(account))
//// 0x025B             ─▶ create_requested(..) ─▶ Ask(CreateCharacter(..))
////                                               or Send(0x00DC), refused
//// 0x0352             ─▶ delete_requested(..) ─▶ Ask(DeleteCharacter(..))
//// 0x0786             ─▶ rename_requested(..) ─▶ Ask(RenameCharacter(..))
////                                               or Send(0x014B), refused
//// play refused       ─▶ play_refused(..)     ─▶ Send(0x0162), Ask(ListCharacters(account))
//// the store's answer ─▶ listed(..), created(..), deleted(..) or renamed(..)
////                                            ─▶ Send 0x097F, 0x0968, 0x0966, 0x0036, 0x0117
////                                               or Send 0x00DC, 0x00E6 or 0x014B
//// ```
////
//// - 0x0036 carries the highest level among the account's characters, 0 with none (opcode.0x36).
//// - 0x0117 follows: server time, entries in creation order, unread fields 0 (opcode.0x117).
//// - Unread fields are 0 (0x14002167a, opcode.0x117.character_unread).
//// - Creation id arrays stay empty; CharacterCreation's `enabled` rows decide (0x140021bb0).
//// - An entry: row fields, the look's body visuals (genesis_prime/shared/item/appearance), bone values.
//// - Worn visuals and slot mask: the items at location 0 (genesis_prime/shared/item/worn_visual).
//// - An item the tables cannot dress is warned about; the entry is still sent.
//// - The client counts its slots as 2 plus the BaseCharacterSlots entitlement
////   (lua.CharacterSelection.OnLoadFromCharacter), so the list sends 0x097F (tier 1)
////   before 0x0968's entry (12, `character_slots` - 2) (opcode.0x97f, opcode.0x968).
//// - 0x0966 follows with every account currency total the account holds, in ascending id, or a
////   count of 0 when it holds none. The client zeroes its totals on login accepted (0x591), which
////   the auth connection sends before any list reply, so each list reply restores them before a
////   0x0967 shows a gain; the client puts no order between 0x0966 and the list, so its place
////   before 0x0036 is the server's choice (opcode.0x966, opcode.0x966.order).
//// - A create is checked against the client's tables (genesis_prime/shared/player/character_creation):
////   a failure refuses at once; else the store is asked (opcode.0xdc).
//// - A delete asks the store, which deletes only a character of the account (opcode.0xe6).
//// - A rename asks the store for a marked character of the account (opcode.0x14b).
//// - World entry (genesis_prime/character/world_entry) refuses a play: 0x0162 with Failed and
////   the list again with that character selected (opcode.0x162.after_create).
//// - The store's answer goes to its ask's function (`listed`, `created`, `deleted`, `renamed`);
////   an answer while no such ask is out is refused.
//// - The game connection holds the client's frames while an ask is out (`waiting`).
//// - Costumes and item colour sets stay unsent in the list; `gaps` lists them.

import genesis_prime/data/gap
import genesis_prime/data/message/account_currency_list.{AccountCurrencyList}
import genesis_prime/data/message/account_currency_total.{AccountCurrencyTotal}
import genesis_prime/data/message/account_entitlements.{AccountEntitlements}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/character_list.{CharacterList}
import genesis_prime/data/message/character_list_entry.{
  type CharacterListEntry, CharacterListEntry,
}
import genesis_prime/data/message/create_character.{type CreateCharacter}
import genesis_prime/data/message/create_character_result.{CreateCharacterResult}
import genesis_prime/data/message/create_result.{type CreateResult}
import genesis_prime/data/message/delete_character.{type DeleteCharacter}
import genesis_prime/data/message/delete_character_result.{DeleteCharacterResult}
import genesis_prime/data/message/delete_result.{type DeleteResult}
import genesis_prime/data/message/float32
import genesis_prime/data/message/held_entitlement.{HeldEntitlement}
import genesis_prime/data/message/max_character_level.{MaxCharacterLevel}
import genesis_prime/data/message/play_character_refused.{PlayCharacterRefused}
import genesis_prime/data/message/play_refusal
import genesis_prime/data/message/premium_tier.{PremiumTier}
import genesis_prime/data/message/rename_character.{type RenameCharacter}
import genesis_prime/data/message/rename_character_result.{RenameCharacterResult}
import genesis_prime/data/message/rename_result.{type RenameResult}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/platform/game_settings
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type ListedCharacter, NameStands,
  NeedsRename,
}
import genesis_prime/shared/item/appearance
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/item/worn_visual
import genesis_prime/shared/player/character_creation
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// The last logout, in days from now, of the character the client should
/// select: a moment ago, which is not 0 (0 is none) and is above every logout
/// further back (lua.CharacterSelection.OnLoadFromCharacter.preselect,
/// 0x1401e83a0: negative for a past time).
const just_now_days = -0.000001

/// The Entitlement row of BaseCharacterSlots, whose count character select
/// adds to its slots (Entitlement.tbl row 12;
/// lua.CharacterSelection.OnLoadFromCharacter).
const base_character_slots_entitlement_id = 12

/// What a character select asks or sends; the game connection's rule turns
/// each into its own effect.
pub type Effect {
  /// Ask the store; its answer comes back to the function of that request.
  Ask(request: store.SelectRequest)
  /// Send this message to the client, in the game wrapper under the
  /// connection's current cipher.
  Send(frame: Frame)
  /// Log this as a warning: a request the real client would not send.
  Warn(text: String)
}

/// Where character select is.
pub opaque type State {
  /// No ask is out.
  Resting
  /// The store is asked for the characters, and the list selects the character
  /// named, if any.
  Listing(selected: Option(CharacterId))
  /// The store is asked to make a character.
  Creating
  /// The store is asked to delete the character with this id.
  Deleting(character_id: Int)
  /// The store is asked to rename the character with this id, which the
  /// answer's result names back to the client.
  Renaming(character_id: Int, name: String)
}

/// The state of a connection that has not entered character select.
pub fn new() -> State {
  Resting
}

/// Whether the store's answer is awaited.
pub fn waiting(state state: State) -> Bool {
  case state {
    Listing(..) | Creating | Deleting(..) | Renaming(..) -> True
    Resting -> False
  }
}

/// The client's 0x07E0 was read for this account: asks the store for its
/// characters, whatever came before.
pub fn started(account_id account_id: AccountId) -> #(State, List(Effect)) {
  #(Listing(selected: None), [
    Ask(request: store.ListCharacters(account_id:)),
  ])
}

/// The client's create request, read for this account: refused at once with
/// 0x00DC when it fails the checks against the client's tables, else the store
/// is asked to make the character, for an account with `character_slots` slots.
/// The name's rule 0 is the table's, so a name that breaks it is the store's to
/// refuse.
pub fn create_requested(
  account_id account_id: AccountId,
  request request: CreateCharacter,
  tables tables: table_store.Tables,
  character_slots character_slots: Int,
  starting_credits starting_credits: Int,
  now now: Now,
) -> #(State, List(Effect)) {
  case character_creation.check(tables:, request:, starting_credits:) {
    Ok(character) -> #(Creating, [
      Ask(request: store.CreateCharacter(
        account_id:,
        character:,
        character_slots:,
        saved_at_unix_ms: step.unix_milliseconds(now:),
      )),
    ])
    Error(refusal) -> #(Resting, [
      Warn(text: character_creation.describe(refusal)),
      create_result(
        character_id: 0,
        result: character_creation.result_of(refusal),
      ),
    ])
  }
}

/// World entry refused the client's request to play the character with this
/// id: 0x0162 with Failed, and the list is asked for again with that character
/// selected.
pub fn play_refused(
  account_id account_id: AccountId,
  character_id character_id: Int,
) -> #(State, List(Effect)) {
  let body =
    bit_stream.must(
      PlayCharacterRefused(result: play_refusal.Failed),
      play_character_refused.encode,
    )
  #(Listing(selected: Some(store.character_id(character_id))), [
    Send(frame: Frame(message_id: play_character_refused.message_id, body:)),
    Ask(request: store.ListCharacters(account_id:)),
  ])
}

/// The client's request to delete a character, read for this account: the
/// store is asked to delete it, which it does only for a character the account
/// has.
pub fn delete_requested(
  account_id account_id: AccountId,
  request request: DeleteCharacter,
) -> #(State, List(Effect)) {
  #(Deleting(character_id: request.character_id), [
    Ask(request: store.DeleteCharacter(
      account_id:,
      character_id: store.character_id(request.character_id),
    )),
  ])
}

/// The client's request to rename a character, read for this account: the store
/// is asked to rename the character. The name's rule 0 is the table's, so a name
/// that breaks it is the store's to refuse.
pub fn rename_requested(
  account_id account_id: AccountId,
  request request: RenameCharacter,
) -> #(State, List(Effect)) {
  #(Renaming(character_id: request.character_id, name: request.name), [
    Ask(request: store.RenameCharacter(
      account_id:,
      character_id: store.character_id(request.character_id),
      name: request.name,
    )),
  ])
}

/// The store's answer to the ask for the characters: sends 0x097F and 0x0968,
/// which give the client `character_slots` slots as its sum of 2 and an
/// entitlement count, then 0x0966 with the `account_currencies` the account holds, then
/// 0x0036 and 0x0117 with one entry per character, in
/// the order given. With no list asked for,
/// it is none this module asked for and gives an `Error`. `filetime` is the
/// system time of the input as a Windows FILETIME (genesis_prime/platform/step/step), the
/// server's time the client keeps the difference from.
pub fn listed(
  state state: State,
  characters characters: List(ListedCharacter),
  filetime filetime: Int,
  realm_id realm_id: Int,
  max_characters max_characters: Int,
  character_slots character_slots: Int,
  account_currencies account_currencies: List(store.HeldAccountCurrency),
  tables tables: table_store.Tables,
) -> Result(#(State, List(Effect)), Nil) {
  case state {
    Listing(selected:) ->
      Ok(#(
        Resting,
        list.flatten([
          slot_effects(character_slots:),
          account_currency_effects(account_currencies:),
          list_effects(
            characters:,
            selected:,
            filetime:,
            realm_id:,
            max_characters:,
            tables:,
          ),
        ]),
      ))
    Resting | Creating | Deleting(..) | Renaming(..) -> Error(Nil)
  }
}

/// The store's answer to the ask to make a character: sends 0x00DC with the
/// result. With no create asked for, it is none this module asked for and
/// gives an `Error`.
pub fn created(
  state state: State,
  answer answer: store.CreateAnswer,
) -> Result(#(State, List(Effect)), Nil) {
  case state {
    Creating ->
      Ok(case answer {
        store.CharacterCreated(character_id:) ->
          created_with(
            character_id: store.character_id_number(character_id),
            result: create_result.CreateOk,
          )
        store.NameTaken ->
          created_with(character_id: 0, result: create_result.NameUnavailable)
        store.NameBreaksRule ->
          created_with(character_id: 0, result: create_result.NameLength)
        store.NoFreeSlot ->
          created_with(character_id: 0, result: create_result.AccountFull)
        store.CreateForNoSuchAccount -> #(Resting, [
          Warn(text: "a create for an account the store has no row for"),
          create_result(character_id: 0, result: create_result.CreateFailed),
        ])
      })
    Resting | Listing(..) | Deleting(..) | Renaming(..) -> Error(Nil)
  }
}

/// The store's answer to the ask to delete a character: sends 0x00E6 with the
/// result. The client removes the character from its own list on result 0 and
/// rebuilds the list, so no 0x0117 follows. For a character the account does
/// not have the result is 1, and a warning says so, since the real client
/// deletes only a character of its list. With no delete asked for, it is none
/// this module asked for and gives an `Error`.
pub fn deleted(
  state state: State,
  answer answer: store.DeleteAnswer,
) -> Result(#(State, List(Effect)), Nil) {
  case state {
    Deleting(character_id:) -> {
      let #(warning, result) = case answer {
        store.CharacterDeleted -> #([], delete_result.DeleteOk)
        store.NoSuchCharacter -> #(
          [
            Warn(
              text: "a delete of character "
              <> int.to_string(character_id)
              <> ", which the account does not have",
            ),
          ],
          delete_result.DeleteFailed,
        )
      }
      Ok(#(Resting, list.append(warning, [delete_result(result:)])))
    }
    Resting | Listing(..) | Creating | Renaming(..) -> Error(Nil)
  }
}

/// The store's answer to the ask to rename a character: sends 0x014B with the
/// result, the character's id and the name: the stored one for result 18,
/// which the client gives the listed character, else the request's. A
/// character the account does not have or that is not marked is 13 with a
/// warning, since the real client offers a rename only for a marked character
/// of its list. With no rename asked for, it is none this module asked for and
/// gives an `Error`.
pub fn renamed(
  state state: State,
  answer answer: store.RenameAnswer,
) -> Result(#(State, List(Effect)), Nil) {
  case state {
    Renaming(character_id:, name: asked) -> {
      let #(warning, name, result) = case answer {
        store.CharacterRenamed(name: stored) -> #(
          [],
          stored,
          rename_result.RenameOk,
        )
        store.NewNameTaken -> #([], asked, rename_result.NameUnavailable)
        store.NewNameBreaksRule -> #([], asked, rename_result.NameLength)
        store.NotRenamable -> #(
          [
            Warn(
              text: "a rename of character "
              <> int.to_string(character_id)
              <> ", which the account does not have or which is not marked",
            ),
          ],
          asked,
          rename_result.RenameFailed,
        )
      }
      Ok(#(
        Resting,
        list.append(warning, [rename_result(character_id:, name:, result:)]),
      ))
    }
    Resting | Listing(..) | Creating | Deleting(..) -> Error(Nil)
  }
}

/// The transition a create's answer makes: the create is done, and 0x00DC
/// tells the client the result.
fn created_with(
  character_id character_id: Int,
  result result: CreateResult,
) -> #(State, List(Effect)) {
  #(Resting, [create_result(character_id:, result:)])
}

/// 0x00DC with the character's id (0 for none) and the result.
fn create_result(
  character_id character_id: Int,
  result result: CreateResult,
) -> Effect {
  let body =
    bit_stream.must(
      CreateCharacterResult(character_id:, unread_2: 0, result:),
      create_character_result.encode,
    )
  Send(frame: Frame(message_id: create_character_result.message_id, body:))
}

/// 0x00E6 with the result and 0 in the value, which the client reads only for
/// a guild leader's count (opcode.0xe6.value).
fn delete_result(result result: DeleteResult) -> Effect {
  let body =
    bit_stream.must(
      DeleteCharacterResult(result:, data: 0),
      delete_character_result.encode,
    )
  Send(frame: Frame(message_id: delete_character_result.message_id, body:))
}

/// 0x014B with the result, the character's id and the name.
fn rename_result(
  character_id character_id: Int,
  name name: String,
  result result: RenameResult,
) -> Effect {
  let body =
    bit_stream.must(
      RenameCharacterResult(result:, character_id:, name:),
      rename_character_result.encode,
    )
  Send(frame: Frame(message_id: rename_character_result.message_id, body:))
}

/// 0x097F with the premium tier and 0x0968 with the account's entitlements: the
/// SharedRealmBankUnlock that every account is given, without which the client's realm bank has
/// no slot (`player.realm_bank_capacity`), and the BaseCharacterSlots
/// entitlement that raises the client's own 2 slots to `character_slots`. The
/// latter entry is sent at 2 slots too, with a count of 0, which the client counts as
/// absent (0x1404e4960): 0x0968 sets only the entries it lists, so a count
/// the client still holds from an earlier list is overwritten
/// (SetAccountEntitlement 0x1400062c0).
fn slot_effects(character_slots character_slots: Int) -> List(Effect) {
  let tier =
    bit_stream.must(
      PremiumTier(tier: reward_property.signature_tier),
      premium_tier.encode,
    )
  let entitlements =
    bit_stream.must(
      AccountEntitlements(entitlements: [
        HeldEntitlement(
          entitlement_id: base_character_slots_entitlement_id,
          count: character_slots - game_settings.client_base_character_slots,
        ),
        HeldEntitlement(
          entitlement_id: bank_place.unlock_entitlement_id,
          count: 1,
        ),
      ]),
      account_entitlements.encode,
    )
  [
    Send(frame: Frame(message_id: premium_tier.message_id, body: tier)),
    Send(frame: Frame(
      message_id: account_entitlements.message_id,
      body: entitlements,
    )),
  ]
}

/// 0x0966 with every account currency total held, in ascending id: the client stores each
/// as the held amount and raises no loot event, so a later 0x0967 shows a gain as its new
/// total minus this one. An account holding none is sent a count of 0, which the client
/// reads as no entry and keeps the 0 its login accepted left.
fn account_currency_effects(
  account_currencies account_currencies: List(store.HeldAccountCurrency),
) -> List(Effect) {
  let body =
    bit_stream.must(
      AccountCurrencyList(
        entries: list.map(
          list.sort(account_currencies, fn(a, b) {
            int.compare(a.account_currency_type_id, b.account_currency_type_id)
          }),
          fn(held) {
            AccountCurrencyTotal(
              account_currency_type_id: held.account_currency_type_id,
              total: held.amount,
            )
          },
        ),
      ),
      account_currency_list.encode,
    )
  [Send(frame: Frame(message_id: account_currency_list.message_id, body:))]
}

/// 0x0036 with the highest level and 0x0117 with the list.
fn list_effects(
  characters characters: List(ListedCharacter),
  selected selected: Option(CharacterId),
  filetime filetime: Int,
  realm_id realm_id: Int,
  max_characters max_characters: Int,
  tables tables: table_store.Tables,
) -> List(Effect) {
  let level =
    bit_stream.must(
      MaxCharacterLevel(
        highest_level: list.fold(characters, 0, fn(highest, listed) {
          int.max(highest, listed.character.level)
        }),
      ),
      max_character_level.encode,
    )
  let index = appearance.index(tables:)
  let worns =
    list.map(characters, fn(listed) {
      #(listed, worn_visual.of_items(tables:, item2_ids: listed.worn))
    })
  let body =
    bit_stream.must(
      CharacterList(
        server_time: filetime,
        characters: list.map(worns, fn(pair) {
          entry(listed: pair.0, worn: pair.1, selected:, index:)
        }),
        enabled_creation_ids: [],
        disabled_creation_ids: [],
        realm_id:,
        in_world_realm_id: 0,
        in_world_character_id: 0,
        in_world_logoff_ms: 0,
        reservations: 0,
        max_characters:,
        unread_11: 0,
        faction_restriction: 0,
        free_level_50_available: 0,
      ),
      character_list.encode,
    )
  let warnings =
    list.flat_map(worns, fn(pair) {
      let character_id =
        store.character_id_number({ pair.0 }.character.character_id)
      list.map(pair.1.undrawn, fn(undrawn) {
        Warn(
          text: "character "
          <> int.to_string(character_id)
          <> ": "
          <> worn_visual.describe_undrawn(item2_id: undrawn.0, error: undrawn.1),
        )
      })
    })
  list.append(warnings, [
    Send(frame: Frame(message_id: max_character_level.message_id, body: level)),
    Send(frame: Frame(message_id: character_list.message_id, body:)),
  ])
}

/// One character as its entry in the list: each field of the row, the body
/// visuals of its look, no disabled flag, its rename bit from its naming, 0 in the three fields the
/// client never reads, the worn visuals and slot mask of its worn items, and its bone values; a
/// last logout only for the selected character.
fn entry(
  listed listed: ListedCharacter,
  selected selected: Option(CharacterId),
  worn worn: worn_visual.Worn,
  index index: appearance.Index,
) -> CharacterListEntry {
  let character = listed.character
  let slots = worn_visual.slot_mask(drawn: worn.drawn)
  let character_id = store.character_id_number(character.character_id)
  let #(world_id, world_zone_id, position_x, position_y, position_z) = case
    character.place
  {
    Some(place) -> #(
      start_place.world_id(place),
      start_place.world_zone_id(place),
      float32.to_bits(start_place.x(place)),
      float32.to_bits(start_place.y(place)),
      float32.to_bits(start_place.z(place)),
    )
    None -> #(0, 0, 0, 0, 0)
  }
  CharacterListEntry(
    character_id:,
    name: character.name,
    gender: character.gender,
    race_id: character.race_id.value,
    class_id: character.class_id.value,
    faction_id: character.faction_id,
    level: character.level,
    body_visuals: appearance.character_body_visuals(index:, character:),
    worn_visuals: list.map(worn.drawn, fn(drawn) {
      worn_visual.item_visual(drawn.visual)
    }),
    world_id:,
    world_zone_id:,
    unread_12: 0,
    position_x:,
    position_y:,
    position_z:,
    unread_16: 0,
    unread_17: 0,
    path: character.path,
    disabled: 0,
    requires_rename: case character.naming {
      NeedsRename -> 1
      NameStands -> 0
    },
    costume_slot_mask: slots.mask,
    costume_item_ids: list.map(slots.item2_ids, fn(item2_id) { item2_id.value }),
    costume_dyes: slots.dyes,
    bone_values: character.bones,
    last_logged_out_days: case selected == Some(character.character_id) {
      True -> float32.to_bits(just_now_days)
      False -> 0
    },
  )
}

/// What the character list leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Character select",
      missing: "real costumes are not sent in the character list (0x117): its costume fields hold the worn gear's slot mask alone, so no costume is drawn at select",
    ),
    gap.Entry(
      area: "Character select",
      missing: "an item's itemColorSetId is not sent: at select an item with its own display is coloured from its colour set (0x140027380 passes Item2 +0xa8 to 0x140445140), while the list's dyes and the world's 0x262 give colour 0",
    ),
  ]
}
