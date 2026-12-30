//// What a rule asks the store and what the store answers. The store runs each
//// ask in a worker of its own (genesis_prime/platform/store/worker); these types are
//// the ask's contract, so a rule can hold them.

import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/friendship_presence.{
  type FriendshipPresence, Available,
}
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_standard.{
  type GuildStandard, GuildStandard,
}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/data/message/neighbour_level.{type NeighbourLevel}
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel,
}
import genesis_prime/data/table/id.{
  type CharacterCustomizationLabelId, type ClassId, type HousingDecorInfoId,
  type Item2Id, type RaceId, CharacterCustomizationLabelId,
}
import genesis_prime/data/world/grid_point.{type GridPoint}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/guilds/guild_influence
import genesis_prime/platform/login/guid.{type Guid}
import genesis_prime/platform/market/auction
import genesis_prime/platform/market/order_book
import genesis_prime/platform/store/item_gives.{type ItemGives}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// An account, keyed by the account table's id.
pub type AccountId {
  AccountId(Int)
}

/// An account as the STS login needs it.
pub type Account {
  Account(
    account_id: AccountId,
    /// The login name, in lower case, as the client sends it in LoginStart.
    login_name: String,
    /// The SRP salt and verifier the password is checked against; the
    /// password itself is never kept.
    srp_salt: BitArray,
    srp_verifier: BitArray,
    /// The game account's GUID, which the STS login names in the client's
    /// list of game accounts.
    game_account_id: Guid,
  )
}

/// A character, keyed by the character table's id. Only the store's rows and
/// a recorded value make one, through `character_id`.
pub opaque type CharacterId {
  CharacterId(Int)
}

/// The id with this number: the character table's id from a row, or a
/// recorded or test value.
pub fn character_id(number number: Int) -> CharacterId {
  CharacterId(number)
}

/// The id's number, as the database holds it.
pub fn character_id_number(id id: CharacterId) -> Int {
  let CharacterId(number) = id
  number
}

/// A guild, keyed by the guild table's id.
pub type GuildId {
  GuildId(Int)
}

/// How many logins have taken a character: the character's `session_epoch`.
/// Each login that loads the character raises it by one and is told the new
/// value, and a save names the value its login was told, so a save made by an
/// older login finds the epoch moved on and changes nothing. A login's epoch is
/// 1 or more, and only `session_epoch` makes one, so no character id or count
/// passes as an epoch.
pub opaque type SessionEpoch {
  SessionEpoch(Int)
}

/// The epoch with this number, `Error(Nil)` for a number below 1, which no
/// login is told.
pub fn session_epoch(number number: Int) -> Result(SessionEpoch, Nil) {
  use <- bool.guard(when: number < 1, return: Error(Nil))
  Ok(SessionEpoch(number))
}

/// The epoch's number, as the database holds it.
pub fn session_epoch_number(epoch epoch: SessionEpoch) -> Int {
  let SessionEpoch(number) = epoch
  number
}

/// One label of a character's look with the value it was given: the client's
/// own customisation of its model (a label of CharacterCustomizationLabel and
/// one of the values CharacterCustomization lists for it, opcode.0x25b).
pub type LookEntry {
  LookEntry(label: CharacterCustomizationLabelId, value: Int)
}

/// The look of parallel lists of label ids and values, as the client's create
/// request and the character's row hold them, each label with the value at
/// its position; the longer list's extra items are left out.
pub fn look(
  labels labels: List(Int),
  values values: List(Int),
) -> List(LookEntry) {
  list.zip(labels, values)
  |> list.map(fn(pair) {
    LookEntry(label: CharacterCustomizationLabelId(pair.0), value: pair.1)
  })
}

/// Whether a character's name stands or its player must pick another before
/// playing it. The client offers a rename, not play, for a character whose
/// list entry carries the needs-a-rename bit (bRequiresRename; opcode.0x117,
/// lua.CharacterSelection.OnSelectCharacter), and a rename clears it
/// (opcode.0x14b).
pub type Naming {
  NameStands
  NeedsRename
}

/// A character as the character list needs it: what the client's list shows
/// of it (lua.CharacterSelection.OnLoadFromCharacter.list) and what the list's
/// entry carries (opcode.0x117). Each id keys the client table of its name,
/// except `faction_id`, a Faction2 id the CharacterCreation table does not
/// name as one; `gender` and `path` are the client's own numbers (the client
/// shows paths 0 to 3). `place` is where the character is saved, `None` for a
/// row with world 0, which a character made before create wrote its start
/// place has: world 0 is no World row, so its zone and position mean nothing
/// and are not read (opcode.0xad). `look` and `bones` are what the create
/// request carried: the look's labels with their values, and each bone value as
/// the 32 bits of its float. `naming` is the entry's rename bit. `shown_title_id` is the
/// CharacterTitle id the character shows beside its name (0 for none), which the player picks in
/// the character window. `input_key_set` is the kind of key set the character uses, 3 for the account's
/// and 4 for the character's (`opcode.0x571`), which the player chooses in the options window.
pub type Character {
  Character(
    character_id: CharacterId,
    name: String,
    gender: Int,
    race_id: RaceId,
    class_id: ClassId,
    faction_id: Int,
    level: Int,
    path: Int,
    place: Option(Place),
    look: List(LookEntry),
    bones: List(Int),
    naming: Naming,
    shown_title_id: Int,
    input_key_set: Int,
    /// The character's PvP flags (`opcode.0x8bd`), 0 as the store reads it.
    pvp_flags: Int,
  )
}

/// What an item carries beside its place, as the character_item and crafted_item tables keep it.
/// `random_stats` is the item's random-stat word as the client reads it
/// (`opcode.0x111.shared_item_random_stats`): chosen when the item was made, sent as it is
/// with the item, and 0 for an item with no roll. `charges` are the charges the item has
/// left as the client reads them (`opcode.0x111.charges`): its row's maxCharges when it is
/// made, 0 for a row with none, and the source's for a split. `item_flags` is the item's
/// flags byte as the client reads it (`opcode.0x111.shared_item_unnamed`): bit 0 is
/// soulbound and bit 3 no refund; it is 0 when the item is made, and the source's for a
/// split. `expires_at_unix_ms` is the moment a timed item runs out, in Unix milliseconds
/// (`Item2.expirationTimeMinutes` after the item was made, genesis_prime/shared/item/item_expiry):
/// `None` for an item that does not, the source's for a split and the earlier of the two for
/// a merge. `refund` is the refund a vendor buy gave the stack (`Refund`), `None` for a stack
/// no buy made. `durability_lost` is the points of durability the item has lost, 0 for a whole
/// item and for one that holds no durability (genesis_prime/shared/item/durability). A stack
/// made, held, sold and bought back carries the same record at each step.
/// `crafted` is what a crafted item keeps (`None` for any other); its `random_stats` is 0,
/// since the word the client is sent is worked out from `crafted`.
pub type ItemWords {
  ItemWords(
    random_stats: Int,
    charges: Int,
    item_flags: Int,
    expires_at_unix_ms: Option(Int),
    refund: Option(Refund),
    durability_lost: Int,
    crafted: Option(Crafted),
    runes: Option(ItemRunes),
  )
}

/// The rune slots of an item whose slots or runes were changed, as the item_runes table
/// keeps them: the rune slot word as the client is sent it, and the Item2 id of the rune in
/// each slot, in slot order, 0 for an empty one. `None` in an item's words is an item never
/// changed, whose slot word is worked out from its row (genesis_prime/shared/item/sent_words).
pub type ItemRunes {
  ItemRunes(slot_word: Int, rune_item_ids: List(Int))
}

/// The points of durability one held item has lost after a death's wear or a repair, or as a
/// place save holds it.
pub type DurabilityChange {
  DurabilityChange(item_guid: Int, lost: Int)
}

/// The refund of a stack bought from a vendor: the moment its window ends, in Unix milliseconds
/// (the purchase moment plus the `refund_window_ms` game number), the credits one item cost
/// and the currency type of that price. A stack carries it until it is equipped
/// (`item_flags` bit 3), sold or deleted; the window is open only while the moment is ahead
/// (genesis_prime/shared/item/item_refund).
pub type Refund {
  Refund(until_unix_ms: Int, unit_price: Int, currency_type_id: Int)
}

/// What a crafted item keeps beside its other words. `property_ids` and `charges` hold one
/// value for each of the five ItemStat entries: the UnitProperty2 id the player chose, 0 on an
/// entry that is no crafting socket, and the clicks of the socket's charge. `charge_step` is
/// what one click of charge was worth when the item was made, `split` the Assault and Support
/// byte, and `crafter_character_id` the maker, 0 for an item that names none.
pub type Crafted {
  Crafted(
    core_item2_id: Item2Id,
    property_ids: List(Int),
    charges: List(Int),
    charge_step: Int,
    split: Int,
    crafter_character_id: Int,
  )
}

/// The words of an item made with no roll, no charges, no flags and no time limit.
pub const plain_words =
  ItemWords(
    random_stats: 0,
    charges: 0,
    item_flags: 0,
    expires_at_unix_ms: None,
    refund: None,
    durability_lost: 0,
    crafted: None,
    runes: None,
  )

/// A spell the character has collected, a mount's: its Spell4 id and its place in the
/// collection, which gives the bag index a press of it names and never changes.
pub type CollectedSpell {
  CollectedSpell(
    spell4_id: Int,
    position: Int,
    /// The Unix millisecond a rented mount's time ends; none for a spell owned for good.
    ends_at_unix_ms: Option(Int),
  )
}

/// An item a character holds in its equipped slots, inventory or bank, as the
/// character_item table keeps it. `item_guid` is the item's identity for every
/// later message about it: the database made it with the row, never makes it
/// again, and it stays with the item when the item changes place
/// (opcode.0x111.guid). `location` is 0 (equipped), 1 (inventory) or 2 (bank)
/// and `bag_index` the slot in it (the client's own numbers; the table's checks
/// hold the ranges); ability items (location 4) are not stored. `stack_count` is
/// 1 or more. `words` are the item's four stored words.
pub type HeldItem {
  HeldItem(
    item_guid: Int,
    item2_id: Item2Id,
    location: Int,
    bag_index: Int,
    stack_count: Int,
    words: ItemWords,
  )
}

/// A held item the database holds with no charges recorded: a row saved before the
/// character_item table had the column. It has no `charges` field, so it cannot be mistaken
/// for an item that holds none; world entry gives it its row's charges and stores them
/// (`FillCharges`).
pub type UnsetItem {
  UnsetItem(
    item_guid: Int,
    item2_id: Item2Id,
    location: Int,
    bag_index: Int,
    stack_count: Int,
    random_stats: Int,
    item_flags: Int,
    expires_at_unix_ms: Option(Int),
    refund: Option(Refund),
    durability_lost: Int,
    crafted: Option(Crafted),
    runes: Option(ItemRunes),
  )
}

/// The held item an unset one becomes once it has `charges`: the same item with the words
/// the row holds and these charges.
pub fn filled(unset unset: UnsetItem, charges charges: Int) -> HeldItem {
  HeldItem(
    item_guid: unset.item_guid,
    item2_id: unset.item2_id,
    location: unset.location,
    bag_index: unset.bag_index,
    stack_count: unset.stack_count,
    words: ItemWords(
      random_stats: unset.random_stats,
      charges:,
      item_flags: unset.item_flags,
      expires_at_unix_ms: unset.expires_at_unix_ms,
      refund: unset.refund,
      durability_lost: unset.durability_lost,
      crafted: unset.crafted,
      runes: unset.runes,
    ),
  )
}

/// One quest of a character's log as the character_quest table keeps it, read
/// and written whole, in the variant of its lua QuestState: an active quest (state 1
/// or 2) holds the active entry, a completed one (3) the Unix seconds it was
/// completed at, and a quest the client holds only a state of (4 to 7) neither. The
/// quest's id is 15 bits. The table's checks hold the same pairing
/// (`character_quest_state_is_known`, `character_quest_completed_has_a_time`,
/// `character_quest_active_has_its_entry`) and `quest_row` builds a row from the
/// columns under it; the quest log (genesis_prime/character/quest/quest_log) decodes each row
/// against the client's tables and builds the rows it saves.
pub type QuestRow {
  ActiveRow(quest_id: Int, state: ActiveState, active: ActiveQuest)
  CompletedRow(quest_id: Int, at: Int)
  KnownRow(quest_id: Int, state: KnownState)
}

/// The two states the client's active list holds (lua QuestState 1 and 2; any other
/// crashes it, opcode.0x35f.active_state_crash).
pub type ActiveState {
  Accepted
  Achieved
}

/// The states of the client's second list (lua QuestState 4 to 7).
pub type KnownState {
  Botched
  Mentioned
  Abandoned
  Ignored
}

/// The row of a quest from the columns the table keeps, or `Error(Nil)` for a state
/// outside 1 to 7 and for columns that do not go with the state: the completed time
/// for state 3 and no other, the active entry for states 1 and 2 and no other
/// (`priv/migrations/0021_character_quest.sql`).
pub fn quest_row(
  quest_id quest_id: Int,
  state state: Int,
  completed_at completed_at: Option(Int),
  active active: Option(ActiveQuest),
) -> Result(QuestRow, Nil) {
  case state, completed_at, active {
    1, None, Some(active) -> Ok(ActiveRow(quest_id:, state: Accepted, active:))
    2, None, Some(active) -> Ok(ActiveRow(quest_id:, state: Achieved, active:))
    3, Some(at), None -> Ok(CompletedRow(quest_id:, at:))
    4, None, None -> Ok(KnownRow(quest_id:, state: Botched))
    5, None, None -> Ok(KnownRow(quest_id:, state: Mentioned))
    6, None, None -> Ok(KnownRow(quest_id:, state: Abandoned))
    7, None, None -> Ok(KnownRow(quest_id:, state: Ignored))
    _, _, _ -> Error(Nil)
  }
}

/// The columns a quest row is saved as: its lua QuestState, the completed time and
/// the active entry (the columns `quest_row` builds a row from).
pub fn quest_columns(
  quest: QuestRow,
) -> #(Int, Option(Int), Option(ActiveQuest)) {
  case quest {
    ActiveRow(state:, active:, ..) -> #(
      active_state_number(state:),
      None,
      Some(active),
    )
    CompletedRow(at:, ..) -> #(3, Some(at), None)
    KnownRow(state:, ..) -> #(known_state_number(state:), None, None)
  }
}

/// Whether a `ChangePath` with this `fee` is a paid change, which lowers the account's token
/// total, and not a free one, which reads and changes no account row. The worker's statement,
/// the answer the rule accepts and the frames written all follow this.
pub fn path_change_paid(fee fee: Int) -> Bool {
  fee > 0
}

/// The lua QuestState of an active quest.
pub fn active_state_number(state state: ActiveState) -> Int {
  case state {
    Accepted -> 1
    Achieved -> 2
  }
}

/// The lua QuestState of a quest of the second list.
pub fn known_state_number(state state: KnownState) -> Int {
  case state {
    Botched -> 4
    Mentioned -> 5
    Abandoned -> 6
    Ignored -> 7
  }
}

/// One slot of an action set's bar as the character_action_slot table keeps it:
/// the set (0 to 3), the slot (0 to 11) and the Spell4Base id of the ability in it
/// (18 bits, `None` for an empty slot). The table's checks hold the ranges; the
/// ability builder's rule (genesis_prime/character/ability/limited_action_set) reads rows into
/// the bars a player holds and writes the rows it saves.
pub type ActionSlotRow {
  ActionSlotRow(action_set: Int, slot: Int, spell4_base_id: Option(Int))
}

/// One ability held above tier 1 in an action set as the character_ability_tier table
/// keeps it: the set (0 to 3), the Spell4Base id of the ability (18 bits) and the tier it
/// is held at (2 to 15, the 4 bits of the ability book's message, `opcode.0x1a0`). The
/// table's checks hold the ranges; which tiers a base has and the level and points allow is
/// the ability builder's rule (genesis_prime/character/ability/limited_action_set).
pub type AbilityTierRow {
  AbilityTierRow(action_set: Int, spell4_base_id: Int, tier: Int)
}

/// One AMP held in an action set: the set (0 to 3) and the EldanAugmentation id (the 16 bits
/// of the AMP lists of messages 0x00B1 and 0x01A3, `opcode.0x1a3`). Which AMPs a level, a class
/// and the power allow is the ability builder's rule (genesis_prime/shared/spell/amp_spec).
pub type AmpRow {
  AmpRow(action_set: Int, eldan_augmentation_id: Int)
}

/// What a character has saved of its action sets: the slots of every set it has placed a
/// bar in, whole sets in set then slot order, twelve rows for each (none for a character that
/// never saved a bar), the tiers it holds above tier 1, in set then Spell4Base order, and the
/// AMPs it holds, in set then EldanAugmentation order. Every list is whole: a save that carries
/// a shorter tier list deletes the tier rows it leaves out (a tier returned to 1 is no row),
/// and an empty one deletes them all, so every request that saves the place carries the whole
/// held list. A save is refused by name only for a row the table's checks refuse. Two rows for
/// one slot or for one ability of one set, or a set, slot or tier beyond 16 bits (an AMP's set
/// included), fail the statement with an error no check names, which crashes the worker; two
/// rows for one AMP of one set are written once. `limited_action_set.rows` never builds any.
///
/// `opened_sets` are the action sets the character opened with an unlock item, in number order.
/// A place save ignores it: a set opens only with the item's spend (`SpendItem.open_sets`,
/// `DeleteItem.open_sets`).
///
/// `active` is the set the character plays, 0 to 3. A place save writes it.
pub type ActionSets {
  ActionSets(
    slots: List(ActionSlotRow),
    tiers: List(AbilityTierRow),
    amps: List(AmpRow),
    opened_sets: List(Int),
    active: Int,
  )
}

/// The entry the client's active list carries for a quest (opcode.0x35f): the
/// placeholder objective's id (0 for none), whether the quest is tracked, the done
/// mask (a bit for each of the six objectives), the progress of each objective, the
/// quest's time left and each objective's time left, in milliseconds. There is one
/// timer for each progress value (`character_quest_timers_match_progress`). `kill_mask`
/// is the creatures of a named group already killed, one 7-bit value for each of the
/// six objective slots (`character_quest_kill_mask_fits_7_bits`,
/// `character_quest_kill_mask_has_six_slots`). `used` is the objects the quest's objectives
/// have counted, in objective then spawn order (`UsedSpawn`); the table keeps them as two
/// arrays of one length (`character_quest_used_match`), each entry an objective index 0 to 5
/// and a spawn id above 0 (`character_quest_used_objective_in_six`,
/// `character_quest_used_spawn_is_positive`); an active row holds both arrays, empty while it
/// has counted none, and a row that is not active holds NULL in both
/// (`character_quest_active_has_its_used_objects`).
pub type ActiveQuest {
  ActiveQuest(
    placeholder_objective_id: Int,
    tracked: Bool,
    done_mask: Int,
    progress: List(Int),
    quest_ms_left: Int,
    objective_ms_left: List(Int),
    kill_mask: List(Int),
    used: List(UsedSpawn),
  )
}

/// One object the objective at `objective_index` of an active quest has counted: the id
/// of the spawn table's row of the object or creature, which the world's import keeps when
/// it runs again. The quest log decodes the id against the loaded world.
pub type UsedSpawn {
  UsedSpawn(objective_index: Int, spawn_id: Int)
}

/// The amount of one currency a character holds, as the character_currency table
/// keeps it: the client's currency type id (1 credits, 2 to 14 the others the client
/// keeps; opcode.0x25e) and the amount, 0 or more. A currency with no row is 0 and is
/// not listed.
pub type HeldCurrency {
  HeldCurrency(currency_type_id: Int, amount: Int)
}

/// One currency a change of the store gives or takes with the rest of its write (a turn-in's
/// reward, a price paid): the currency type (`HeldCurrency`'s), the amount the rule read as
/// held (the fence: the store changes it only while the character holds exactly that, a
/// missing row reading as 0) and the amount after.
pub type CurrencyChange {
  CurrencyChange(currency_type_id: Int, held: Int, after: Int)
}

/// The total an account holds of one account currency, as the account_currency table keeps
/// it: the client's AccountCurrencyType id (1 or more) and the total, 0 or more. A currency
/// with no row is 0 and is not listed.
pub type HeldAccountCurrency {
  HeldAccountCurrency(account_currency_type_id: Int, amount: Int)
}

/// One account currency a turn-in adds to: the AccountCurrencyType id and the amount to add
/// (not a total: the store adds it to what the account holds when it saves, and answers with
/// the totals), because two characters of one account can each hold a different snapshot.
pub type AccountCurrencyChange {
  AccountCurrencyChange(account_currency_type_id: Int, amount: Int)
}

/// One account currency a conversion spends: the AccountCurrencyType id, the total the rule
/// read as held and the total after. The store changes it only while the account holds `held`.
pub type AccountCurrencySpend {
  AccountCurrencySpend(account_currency_type_id: Int, held: Int, after: Int)
}

/// One faction's standing a conversion raises: the Faction2 id, the saved standing the rule
/// read (none when the character has no row) and the standing after. The store changes it only
/// while the row is as read.
pub type ReputationChange {
  ReputationChange(faction2_id: Int, held: Option(Float), after: Float)
}

/// A character's standing with one faction, as the character_reputation table keeps it: the
/// client's Faction2 id (14 bits, 1 or more) and the standing as the client holds it, a
/// 32-bit float. A faction with no row stands at the start value
/// (genesis_prime/character/reputation_standing).
pub type HeldReputation {
  HeldReputation(faction2_id: Int, value: Float)
}

/// The points a turn-in adds to a reward track: the row the rule holds (`held`) and the
/// points it leaves (`after`). The store writes `after` only while the stored points are
/// `held`, and keeps the claimed mask it stores.
pub type RewardTrackPoints {
  RewardTrackPoints(held: HeldRewardTrack, after: Int)
}

/// What a character holds of one reward track (`character_reward_track`): the RewardTrack id
/// (the 14 bits the client's 0x07CD reads, 1 to 16383), the points as the client's 32-bit
/// word and the mask of claimed milestones (bit i for milestone i, at most 10 bits). A track
/// with no row holds 0 points and claims nothing.
pub type HeldRewardTrack {
  HeldRewardTrack(reward_track_id: Int, points: Int, claimed_mask: Int)
}

/// One tradeskill a character knows (`character_tradeskill`): the tradeskill id as the
/// client's tables number it, the experience as the client's 32-bit word and whether the
/// character practises it (false after it dropped it). A tradeskill with no row is not
/// known.
pub type HeldTradeskill {
  HeldTradeskill(tradeskill_id: Int, experience: Int, active: Bool)
}

/// One talent a character picked (`character_tradeskill_talent`): the TradeskillBonus id of one
/// talent tier of a tradeskill, the tier by its index from 0.
pub type HeldTalent {
  HeldTalent(tradeskill_id: Int, tier_index: Int, bonus_id: Int)
}

/// One achievement entry a character holds (`character_achievement`): the Achievement id as the
/// client's table numbers it, the two progress words as the client's 32-bit words (word A a
/// counter's progress or checklist bits 0 to 31, word B checklist bits 32 to 63) and the time
/// the character completed it as a Windows FILETIME (0 while it is not complete). An
/// achievement with no row has no entry.
pub type HeldAchievement {
  HeldAchievement(
    achievement_id: Int,
    word_a: Int,
    word_b: Int,
    completed_filetime: Int,
  )
}

/// One path mission a character has progress on (`character_path_mission`): the PathMission id as
/// the client's table numbers it, whether it is complete and the two 32-bit words the client's
/// 0x6B5 and 0x6BB carry (the objective word, then the state word). A mission with no row has no
/// progress.
pub type HeldPathMission {
  HeldPathMission(
    path_mission_id: Int,
    completed: Bool,
    objective_word: Int,
    state_word: Int,
  )
}

/// One title a character owns (`character_title`): the CharacterTitle id, whether it was
/// revoked and the moment it was received, in Unix seconds. The client holds a title with a
/// lifetime only until its receive time plus the row's `lifeTimeSeconds` (`IsOwnedTitleHeld`
/// 0x1403d6d10), so the moment is what a 0x18B entry's remaining time is made from. A row made
/// before the column existed holds 0, and holds a title with no lifetime, which needs none. A
/// title with no row has no entry.
pub type HeldTitle {
  HeldTitle(title_id: Int, revoked: Bool, received_unix_seconds: Int)
}

/// What a character holds of one crafting material in its supply satchel
/// (`character_supply_satchel`): the TradeskillMaterial id, below 512, and the count of 0 to 65535
/// that the client's 0x199 and 0x25E carry in 16 bits. A material with no row holds none, and
/// a row of 0 is a material emptied.
pub type HeldMaterial {
  HeldMaterial(material_id: Int, count: Int)
}

/// A change of one material's count in the supply satchel that a purchase saves with its items:
/// the count the satchel held (`held`, 0 for no row) and the count it holds after (`after`).
pub type MaterialChange {
  MaterialChange(material_id: Int, held: Int, after: Int)
}

/// The craft a character has started and not yet finished or abandoned
/// (`character_current_craft`), a grid craft or a circuit craft, as the client holds one of
/// either: `craft_id` names this one start and no other, `craft_count` how many times the recipe
/// is made at the finish. `socket_groups` holds the element the server drew for each of the
/// five ItemStat entries of a circuit craft's output, three bits each from entry 0 up, and 0
/// for a grid craft.
pub type CurrentCraft {
  CurrentCraft(
    craft_id: Int,
    tradeskill_schematic2_id: Int,
    craft_count: Int,
    additive_count: Int,
    marker: GridPoint,
    socket_groups: Int,
  )
}

/// Where the circle of one hidden variant lies for a character (`character_hidden_centre`):
/// stored once, and the same ever after.
pub type HiddenCentre {
  HiddenCentre(tradeskill_schematic2_id: Int, centre: GridPoint)
}

/// What an account holds of its daily login (`account_daily_login`): the login days counted
/// (`login_days`), the days in a row up to the last one counted (`streak`), the UTC day
/// number of the last day counted (`last_login_day`, days since 1970-01-01; 0 for no day) and
/// the last login day whose reward was claimed (`claimed_through`). An account with no row
/// holds `no_daily_login`.
pub type HeldDailyLogin {
  HeldDailyLogin(
    login_days: Int,
    streak: Int,
    last_login_day: Int,
    claimed_through: Int,
  )
}

/// The daily login of an account with no row: no day counted, none claimed.
pub const no_daily_login =
  HeldDailyLogin(
    login_days: 0,
    streak: 0,
    last_login_day: 0,
    claimed_through: 0,
  )

/// One login day's reward that goes to the account inventory (`account_item`): the login day
/// and the AccountItem id the day's row names.
pub type HeldDailyDay {
  HeldDailyDay(login_day: Int, account_item_id: Int)
}

/// One entry of a character's entries about other characters (`character_friendship`): the friendship id
/// (the client's key for the entry, 2^48 or more; below that the client shows "(Temporary)"),
/// the character it names, the type as the client's FriendshipLib numbers it (0 Friend, 1 Ignore,
/// 3 Rival, 4 Friend and Rival) and the character's note about it.
pub type HeldFriendship {
  HeldFriendship(
    friendship_id: Int,
    other_character_id: Int,
    friendship_type: Int,
    note: String,
  )
}

/// The kind of an ignore or rival entry a request writes: the four kinds the client names
/// (`lua.FriendshipLib.CharacterFriendshipType`, 0x1405dab80) and the `character_friendship` table
/// keeps (migration 0074). The worker maps each to the table's number, so no other number
/// reaches a statement.
pub type FriendshipType {
  /// 0
  Friend
  /// 1
  Ignore
  /// 3
  Rival
  /// 4
  FriendAndRival
}

/// A character's residence (`residence`): the id the client holds as its residence id, which is
/// never 0 (the client treats 0 as owning no residence), and the HousingPropertyInfo id it stands
/// on. A character holds at most one.
pub type HeldResidence {
  /// No plug is stored for the house plot: the Construction Yard stands on it.
  HeldResidence(residence_id: Int, housing_property_info_id: Int)
  /// The house plot's stored plug (`residence_plug`), a HousingPlugItem id.
  HousedResidence(
    residence_id: Int,
    housing_property_info_id: Int,
    house_plug_item_id: Int,
  )
}

/// The plug stored for the residence's house plot, none while the Construction Yard stands.
pub fn house_plug(residence residence: HeldResidence) -> Option(Int) {
  case residence {
    HeldResidence(..) -> None
    HousedResidence(house_plug_item_id:, ..) -> Some(house_plug_item_id)
  }
}

/// The residence with this plug stored for its house plot.
pub fn with_house_plug(
  residence residence: HeldResidence,
  plug plug: Option(Int),
) -> HeldResidence {
  let residence_id = residence.residence_id
  let housing_property_info_id = residence.housing_property_info_id
  case plug {
    None -> HeldResidence(residence_id:, housing_property_info_id:)
    Some(house_plug_item_id) ->
      HousedResidence(
        residence_id:,
        housing_property_info_id:,
        house_plug_item_id:,
      )
  }
}

/// The type of a decor that stands on a plot, the client's own numbers 4, 6 and 8
/// (`opcode.0x4de.decor_entry`). A decor in the crate has none.
pub type PlacedType {
  /// 4: a free placed decor, of HousingDecorInfo hookTypeId 12.
  FreeDecor
  /// 6: the second free placed kind, of hookTypeId 22.
  LandscapeDecor
  /// 8: a mannequin, of hookTypeId 54.
  MannequinDecor
}

/// The client's decor type of a placed decor.
pub fn placed_type_number(placed_type placed_type: PlacedType) -> Int {
  case placed_type {
    FreeDecor -> 4
    LandscapeDecor -> 6
    MannequinDecor -> 8
  }
}

/// Where a decor type number puts a decor: `None` for the crate's 0, the placed type of 4, 6
/// and 8, and `Error(Nil)` for any other number.
pub fn placed_type(number number: Int) -> Result(Option(PlacedType), Nil) {
  case number {
    0 -> Ok(None)
    4 -> Ok(Some(FreeDecor))
    6 -> Ok(Some(LandscapeDecor))
    8 -> Ok(Some(MannequinDecor))
    _ -> Error(Nil)
  }
}

/// The plot index of a decor on no plot (`opcode.0x4de.decor_entry`).
pub const no_plot = 0x7fffffff

/// A position measured from the plot, y the height (`0x1404c63d0`).
pub type DecorPosition {
  DecorPosition(x: Float, y: Float, z: Float)
}

/// A rotation quaternion, of length 1.
pub type DecorRotation {
  DecorRotation(x: Float, y: Float, z: Float, w: Float)
}

/// Where and how a decor stands. Each float is one a 32-bit float holds exactly.
pub type Placement {
  Placement(
    placed_type: PlacedType,
    /// The client's 32-bit mannequin word, handed back as it was given.
    mannequin_word: Int,
    /// The plot the decor stands on, `no_plot` for none.
    plot_index: Int,
    scale: Float,
    position: DecorPosition,
    rotation: DecorRotation,
    /// The decor of the same residence this one is linked to, if any.
    parent_decor_id: Option(Int),
  )
}

/// One decor of a character's residence (`residence_decor`): its decor id, which is its identity
/// for every later message and is never used again, its HousingDecorInfo id, its colour shift id,
/// 0 for none, and where it stands, `None` for a decor in the crate.
pub type HeldDecor {
  HeldDecor(
    decor_id: Int,
    housing_decor_info_id: HousingDecorInfoId,
    color_shift_id: Int,
    placed: Option(Placement),
  )
}

/// A decor before the store gives it an id.
pub type NewDecor {
  NewDecor(
    housing_decor_info_id: HousingDecorInfoId,
    color_shift_id: Int,
    placed: Option(Placement),
  )
}

/// A character's experience on each of the four paths, in the order of the client's 0x6BC
/// (`opcode.0x6bc`): Soldier, Settler, Scientist, Explorer. Each is a total the client keeps in
/// a 32-bit word, and the server holds 0 to 2,147,483,647, the most that word holds when read
/// as signed (the bound is the safe side of either reading); the client derives the path level
/// from it, so no level is kept.
pub type PathExperience {
  PathExperience(soldier: Int, settler: Int, scientist: Int, explorer: Int)
}

/// A held item before its row gives it a guid: the same place and stack as a
/// `HeldItem`, which the store writes in the same transaction as the character
/// that holds it.
pub type NewItem {
  NewItem(
    item2_id: Item2Id,
    location: Int,
    bag_index: Int,
    stack_count: Int,
    charges: Int,
  )
}

/// A character to make, from a create request and the CharacterCreation row it
/// names: the row gives the gender (its sex), race, class and faction, its
/// start the place (genesis_prime/data/world/start_place) and its experience, which
/// the character is stored with and which makes its level
/// (genesis_prime/shared/player/level). `starting_items` are the items the
/// character holds from its first entry, stored with the character, and
/// `starting_credits` the credits it holds from its first entry (a row of
/// character_currency when above 0).
pub type NewCharacter {
  NewCharacter(
    name: String,
    gender: Int,
    race_id: RaceId,
    class_id: ClassId,
    faction_id: Int,
    level: Int,
    experience: Int,
    path: Int,
    place: Place,
    look: List(LookEntry),
    bones: List(Int),
    starting_items: List(NewItem),
    starting_credits: Int,
  )
}

/// What a rule asks the store, grouped by who asks: the STS login's request,
/// character select's, world entry's, the player's movement's, the player's
/// items', the account's items', the player's learned recipes', the player's unlocked taxi nodes', the player's tradeskills', the player's achievements',
/// the player's path missions', the player's owned titles', the player's costumes', a new look bought at a stylist's, the player's bind point's, the player's ignore and rival entries', the player's neighbour links', the account friends', the player's mail's, the player's bug reports' and suggestions', the player's key bindings', the custom chat channels', a character info lookup's, the player's residence's, the reads of another player's home and the player's decor's, so a rule names only the groups it does not ask as a mismatch.
pub type Request {
  Login(request: LoginRequest)
  Select(request: SelectRequest)
  World(request: WorldRequest)
  Move(request: MoveRequest)
  Items(request: ItemsRequest)
  AccountItems(request: AccountItemsRequest)
  Schematics(request: SchematicsRequest)
  TaxiNodes(request: TaxiNodesRequest)
  Tradeskills(request: TradeskillsRequest)
  Talents(request: TalentsRequest)
  GridCraft(request: GridCraftRequest)
  Achievements(request: AchievementsRequest)
  PathMissions(request: PathMissionsRequest)
  Titles(request: TitlesRequest)
  Costumes(request: CostumeRequest)
  Stylist(request: StylistRequest)
  Bind(request: BindRequest)
  Friendships(request: FriendshipsRequest)
  Neighbours(request: NeighbourRequest)
  /// The friends an account keeps and the invites that wait for it.
  AccountFriends(request: AccountFriendsRequest)
  Mail(request: MailRequest)
  Support(request: SupportRequest)
  KeySets(request: KeySetsRequest)
  /// The player's own status, saved.
  OwnStatusWrite(request: OwnStatusRequest)
  Chat(request: ChatRequest)
  Info(request: InfoRequest)
  Residence(request: ResidenceRequest)
  Homes(request: HomeRequest)
  Decor(request: DecorRequest)
  Guilds(request: GuildsRequest)
  Market(request: MarketRequest)
  AuctionHouse(request: AuctionRequest)
}

/// A commodity order as the store holds it.
pub type MarketOrder {
  MarketOrder(
    order_id: Int,
    item2_id: Item2Id,
    side: order_book.Side,
    count_left: Int,
    price_per_unit: Int,
    listed_at_unix_ms: Int,
    expires_at_unix_ms: Int,
  )
}

/// What the commodity exchange asks the store. Each write is one transaction on the asking
/// character's row lock (genesis_prime/platform/store/market_requests).
pub type MarketRequest {
  /// A new order or an at-once trade (`NewOrder`). Answered by `ForMarket` with `Posted`,
  /// `PostRefused`, `MarketNotHeld` or `MarketRefused`.
  PostOrder(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    order: NewOrder,
  )
  /// The character's order cancelled, its goods or credits sent back by letter. Answered by
  /// `ForMarket` with `Cancelled`, `NoSuchOrder` or `MarketNotHeld`.
  CancelOrder(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    order_id: Int,
    item2_id: Item2Id,
    side: order_book.Side,
  )
  /// The character's orders that ran out ended, each by letter, and the rest listed. Answered
  /// by `ForMarket` with `OrdersSettled` or `MarketNotHeld`.
  SettleOrders(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
  )
  /// The counts and prices of one commodity's orders. Answered by `ForMarket` with
  /// `PricesRead`.
  ReadPrices(item2_id: Item2Id)
}

/// What a post carries. The purse goes down from exactly `credits_held` by what the order costs
/// and `tax`, the stacks `taken` and the satchel's `satchel` leave the character, what trades at
/// once is paid by letter, and what waits is stored for `lifetime_seconds`. `order_limit` is the
/// most orders of one side the character holds.
pub type NewOrder {
  NewOrder(
    taker: order_book.Taker,
    credits_held: Int,
    tax: Int,
    order_limit: Int,
    taken: List(SoldStack),
    satchel: List(MaterialChange),
    limits: order_book.Limits,
    lifetime_seconds: Int,
  )
}

/// A waiting order a post traded with, as it stands after: its count is 0 when the post took it
/// whole. `filled` is how many items traded.
pub type OrderFill {
  OrderFill(
    order: MarketOrder,
    filled: Int,
    owner: CharacterId,
    owner_name: String,
  )
}

/// The counts and the average prices of the best 1, 10 and 50 units of one side of a
/// commodity.
pub type MarketSide {
  MarketSide(orders: Int, prices: #(Int, Int, Int))
}

/// What the store answers a `MarketRequest`.
pub type MarketAnswer {
  /// The post stood: the purse after it, the order that waits (`None` when all traded) and the
  /// waiting orders it traded with. `next_expiry_in_ms` is how long until the character's next
  /// order runs out, `None` when none will.
  Posted(
    credits: Int,
    order: Option(MarketOrder),
    fills: List(OrderFill),
    next_expiry_in_ms: Option(Int),
  )
  PostRefused(refusal: order_book.Refusal)
  /// The order is cancelled and its letter made.
  Cancelled(order: MarketOrder, next_expiry_in_ms: Option(Int))
  /// The cancel named no order of the character: its own orders.
  NoSuchOrder(orders: List(MarketOrder), next_expiry_in_ms: Option(Int))
  /// `expired` ran out and were ended by letter; `orders` are the rest.
  OrdersSettled(
    expired: List(MarketOrder),
    orders: List(MarketOrder),
    next_expiry_in_ms: Option(Int),
  )
  PricesRead(buys: MarketSide, sells: MarketSide)
  /// A later login holds the character, or the purse, a stack or the satchel is not as held.
  MarketNotHeld
  /// A check or a key refused a row, so nothing was stored.
  MarketRefused(constraint: String)
}

/// What the auction house asks the store. Each write is one transaction on the asking
/// character's row lock (genesis_prime/platform/store/auction_requests).
pub type AuctionRequest {
  /// A new auction of a held stack (`NewAuction`). Answered by `ForAuctionHouse` with
  /// `AuctionPosted`, `AuctionRefused`, `AuctionNotHeld` or `AuctionConstraintRefused`.
  PostAuction(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    listing: NewAuction,
  )
  /// A bid, or a buyout when `bid` is the auction's buyout. `credits_held` is what the
  /// character's purse holds, `bid_limit` the most auctions it leads and `rake_percent` the
  /// broker's cut. Answered with `AuctionBidTaken`, `AuctionRefused` or `AuctionNotHeld`.
  BidOnAuction(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    auction_id: Int,
    bid: Int,
    credits_held: Int,
    bid_limit: Int,
    rake_percent: Int,
  )
  /// The seller takes an auction with no bid back. Answered with `AuctionCancelled`,
  /// `AuctionRefused` or `AuctionNotHeld`.
  CancelAuction(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    auction_id: Int,
  )
  /// Ends the auctions the character sells or leads whose time is over, and lists the ones
  /// left. Answered with `AuctionsSettled` or `AuctionNotHeld`.
  SettleAuctions(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    rake_percent: Int,
  )
  /// One page of the auctions that match. Answered with `AuctionsFound`.
  SearchAuctions(search: AuctionSearch)
}

/// A stack to be listed for auction: the stack as the login holds it, the prices, the listing
/// cost, the purse it is paid from, the most auctions the character lists, how long it lasts
/// and what a search reads of the item.
pub type NewAuction {
  NewAuction(
    item: HeldItem,
    min_bid: Int,
    buyout: Int,
    fee: Int,
    credits_held: Int,
    listing_limit: Int,
    lifetime_seconds: Int,
    facts: AuctionFacts,
  )
}

/// What a search reads of an auctioned item, worked out from the tables when it is posted.
/// `rune_types` holds the type of each rune slot, 1 to 7, and `properties` each UnitProperty2
/// id the item gives with its value.
pub type AuctionFacts {
  AuctionFacts(
    family: Int,
    category: Int,
    item_type: Int,
    quality: Int,
    item_level: Int,
    race_mask: Int,
    class_mask: Int,
    faction_id: Int,
    required_level: Int,
    proficiency_mask: Int,
    rune_types: List(Int),
    properties: List(#(Int, Float)),
  )
}

/// Which items a search looks among.
pub type AuctionSelect {
  ByFamily(family: Int)
  ByCategory(category: Int)
  ByType(item_type: Int)
  ByItems(item2_ids: List(Int))
}

/// What a search's page is ordered by.
pub type AuctionOrder {
  /// The larger of the minimum bid and the current bid.
  ByMinBid
  /// The buyout, the auctions with none last in both directions.
  ByBuyout
  ByTimeLeft
  /// The item's value of a UnitProperty2, 0 for one it does not give.
  ByProperty(property_id: Int)
}

/// Who an item must be usable by: ids of 0 are not asked, and `proficiencies` is the mask of
/// the asked class, 0 for no class.
pub type Wearable {
  Wearable(
    race_id: Int,
    class_id: Int,
    faction_id: Int,
    level: Int,
    proficiencies: Int,
  )
}

/// A search of the auctions with time left. Each list and bound narrows it; `buyout_max` 0
/// asks none.
pub type AuctionSearch {
  AuctionSearch(
    select: AuctionSelect,
    property_least: List(#(Int, Float)),
    property_most: List(#(Int, Float)),
    level_min: Int,
    level_max: Int,
    quality_min: Int,
    quality_max: Int,
    rune_slots: List(#(Int, Int)),
    buyout_max: Int,
    wearable: Wearable,
    order: AuctionOrder,
    reverse: Bool,
    page: Int,
  )
}

/// A character an auction names, for the message and the tell it gets.
pub type Party {
  Party(character_id: CharacterId, name: String)
}

/// The number of the party's character, 0 for no one.
pub fn party_number(party party: Option(Party)) -> Int {
  case party {
    Some(party) -> character_id_number(party.character_id)
    None -> 0
  }
}

/// An auction as the store holds it: its seller and its leader (each `None` when there is none
/// or it was deleted), its prices with a `buyout` of 0 for none, the milliseconds left (0 or
/// less for one that ran out) and the item.
pub type ItemAuction {
  ItemAuction(
    auction_id: Int,
    seller: Option(Party),
    bidder: Option(Party),
    min_bid: Int,
    buyout: Int,
    current_bid: Int,
    ends_in_ms: Int,
    item: MailedItem,
  )
}

/// What the store answers an `AuctionRequest`. `next_end_in_ms` is how long until the first
/// auction the character sells or leads runs out.
pub type AuctionAnswer {
  AuctionPosted(auction: ItemAuction, credits: Int, next_end_in_ms: Option(Int))
  /// A bid that stands, `bought` when it was the buyout. `outbid` is the leader it took the
  /// lead from, `auction` the auction as it stands after; a bought one holds the price paid
  /// and no leader, since the asker is its buyer and its row is gone.
  AuctionBidTaken(
    auction: ItemAuction,
    credits: Int,
    bought: Bool,
    outbid: Option(Party),
    next_end_in_ms: Option(Int),
  )
  AuctionCancelled(auction: ItemAuction, next_end_in_ms: Option(Int))
  /// `ended` are the auctions this settlement ended, `auctions` those the character still
  /// sells or leads.
  AuctionsSettled(
    ended: List(ItemAuction),
    auctions: List(ItemAuction),
    next_end_in_ms: Option(Int),
  )
  AuctionsFound(total: Int, auctions: List(ItemAuction))
  /// Nothing changed; `auction` is the one asked for, when there is one.
  AuctionRefused(refusal: auction.Refusal, auction: Option(ItemAuction))
  /// A later login holds the character, or the purse or the stack is not as held.
  AuctionNotHeld
  /// A check or a key refused a row, so nothing was stored.
  AuctionConstraintRefused(constraint: String)
}

/// What the guilds service and a founder's connection ask the store.
pub type GuildsRequest {
  /// Raises the guilds service's writer epoch, so that a write naming an older one changes nothing,
  /// then reads each character's standing, in one transaction. Answered by `ForGuilds` with
  /// `GuildsSettled`.
  SettleGuilds(characters: List(CharacterId))
  /// The members of the guild, in the order of their character ids. Answered by `ForGuilds`
  /// with `GuildRosterRead`.
  ReadGuildRoster(guild_id: GuildId)
  /// How many members the guild has. Answered by `ForGuilds` with `GuildMembersCounted`.
  CountGuildMembers(guild_id: GuildId)
  /// The newest lines of the guild's bank log `log` (0 to 4 a tab, 10 money, 11 repairs), but
  /// for those of a deleted character. Answered by `ForGuilds` with `GuildBankLogRead`.
  ReadGuildBankLog(guild_id: GuildId, log: Int)
  /// The items in the guild's bank tab `tab` (0 to 4), by slot. Answered by `ForGuilds` with
  /// `GuildBankTabRead`.
  ReadGuildBankTab(guild_id: GuildId, tab: Int)
  /// The newest lines of the guild's news list. Answered by `ForGuilds` with `GuildNewsRead`.
  ReadGuildNews(guild_id: GuildId)
  /// Founds a guild of `kind` with its ranks and its founder as the member of rank 0, all or
  /// none, while the login is the character's current one, the character is in fewer of the
  /// kind than it may be, and no guild of the kind has the name. A kind with a price takes
  /// `cost` of the currency from a founder that holds `held`. Answered by `ForGuilds` with
  /// `GuildFounded`, `FounderInGuild`, `GuildNameHeld`, `RankNamesAlike`, `FounderNotHeld` or
  /// `GuildRefused`.
  FoundGuild(
    kind: guild_kind.Kind,
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    name: String,
    ranks: List(GuildRank),
    currency_type_id: Int,
    held: Int,
    cost: Int,
    banner: GuildStandard,
  )
  /// One change of a guild that the guilds service asks for the character under its
  /// current login, in one transaction that writes nothing once a settle raised the writer's
  /// epoch past `epoch`. Answered by `ForGuilds` with `GuildChanged`, `GuildChangeRefused`,
  /// `GuildPurseNotHeld` or `StaleWriter`. A change that adds to the guild's news is answered
  /// with `GuildNoted` in place of `GuildChanged`.
  ChangeGuild(
    epoch: Int,
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    change: GuildChange,
  )
  /// Adds each guild's influence for the kills of `experience` in all since the last such ask,
  /// with the day's bonus, up to the cap (`guild_influence`), and reads the bank's money of each
  /// guild of `taxed`, whose bank a looted tax added to since the last such ask, in one
  /// transaction that writes nothing once a settle raised the writer's epoch past `epoch`.
  /// Answered by `ForGuilds` with `GuildInfluenceAdded`, which has no entry for a guild that is
  /// gone or that nothing changed, or with `StaleWriter`.
  AddGuildInfluence(
    epoch: Int,
    experience: List(#(GuildId, Int)),
    taxed: List(GuildId),
    limits: guild_influence.Limits,
  )
}

/// A guild's influence and what it has had of today's bonus.
pub type GuildInfluence {
  GuildInfluence(guild_id: GuildId, influence: Int, bonus_used: Int)
}

/// A change of one guild's members, asked by a character.
pub type GuildChange {
  /// The character joins at the invite of `inviter`.
  Join(guild: GuildId, inviter: CharacterId)
  /// The character leaves.
  Leave(guild: GuildId)
  /// The character removes the member named `name`.
  Kick(guild: GuildId, name: String)
  /// The character ends the guild.
  Disband(guild: GuildId)
  /// The character adds the rank `name` in the empty slot `rank_index`.
  AddRank(guild: GuildId, rank_index: Int, name: String)
  /// The character removes the rank of the slot.
  RemoveRank(guild: GuildId, rank_index: Int)
  /// The character sets the rank's rights to the client's `word`. Its bit 0 is the client's
  /// bValid, set for a rank it holds as valid and clear for a new one (`0x140696f30`); the
  /// stored word never has it.
  ModifyRank(guild: GuildId, rank_index: Int, word: Int)
  RenameRank(guild: GuildId, rank_index: Int, name: String)
  /// The character moves the member named `name` one rank up.
  Promote(guild: GuildId, name: String)
  /// The character moves the member named `name` one rank down.
  Demote(guild: GuildId, name: String)
  /// The character passes the leadership to the member named `name`. `data` is the request's,
  /// which the client sends as 1.
  MakeLeader(guild: GuildId, name: String, data: Int)
  SetMessageOfTheDay(guild: GuildId, text: String)
  SetInfo(guild: GuildId, text: String)
  /// The character sets its own note.
  SetNote(guild: GuildId, note: String)
  /// The character moves credits between its purse and the bank: a negative `amount` puts in,
  /// a positive one takes out (`opcode.0x4a8`). `held` is what the connection holds and `cap`
  /// the most its purse takes.
  MoveMoney(guild: GuildId, amount: Int, held: Int, cap: Int)
  /// The character sets one of the bank values of the rank in the slot.
  SetRankBank(guild: GuildId, rank_index: Int, value: BankValue)
  /// The character buys the guild's bank tab `tab` (0 to 4) for `cost` influence.
  BuyTab(guild: GuildId, tab: Int, cost: Int)
  /// The character names the guild's bank tab `tab`.
  NameTab(guild: GuildId, tab: Int, name: String)
  /// The character moves an item into, out of or inside the bank. It is answered by
  /// `GuildStackNotHeld` when a stack the move names is not as named.
  MoveItem(guild: GuildId, move: BankItemMove, limits: BankItemLimits)
  /// The guild's bank pays `cost` credits for the character's repair at a vendor. `worn` is
  /// each item as the connection holds it, with the points it has lost, and each ends whole.
  /// It is answered by `GuildStackNotHeld` when an item is not the character's, is not worn or
  /// in its bags, or its row has lost more than that.
  PayRepair(guild: GuildId, worn: List(DurabilityChange), cost: Int)
  /// The character sets the guild's flags word (`opcode.0x48b`), of which only the tax is
  /// stored.
  SetFlags(guild: GuildId, flags: Int)
  /// The character buys the guild's perk for `cost` influence. It needs the perks `requires`,
  /// and `needs_achievement` when its row names a guild achievement.
  BuyPerk(
    guild: GuildId,
    perk: Int,
    cost: Int,
    requires: List(Int),
    needs_achievement: Bool,
  )
  /// The character activates the guild's perk for `cost` influence, for the `lasts_ms` of its
  /// spell, `None` for a perk with no spell.
  ActivatePerk(guild: GuildId, perk: Int, cost: Int, lasts_ms: Option(Int))
  /// The character changes the guild's banner for `cost` influence (`opcode.0x4a6`).
  SetBanner(guild: GuildId, banner: GuildStandard, cost: Int)
}

/// A perk the guild has, other than a bank tab's: `active_until_ms` is when it ends, in Unix
/// milliseconds, or `None` when it is not active.
pub type GuildPerkHeld {
  GuildPerkHeld(perk_id: Int, active_until_ms: Option(Int))
}

/// What a line of a guild's news list tells.
pub type GuildNewsEvent {
  PerkWasUnlocked(perk_id: Int)
  PerkWasActivated(perk_id: Int)
  MemberWasAdded(character_id: CharacterId)
  MemberWasRemoved(character_id: CharacterId)
  RankWasChanged(character_id: CharacterId, old_rank: Int, new_rank: Int)
  MessageOfTheDayWasSet
}

/// The line's `GuildLib.CodeEnumGuildEventType` and the numbers it holds, as the table keeps
/// them: the member of a member's or a rank's line (else 0), then the perk of a perk's line or
/// the old rank, then the new rank.
pub fn news_fields(event event: GuildNewsEvent) -> #(Int, Int, Int, Int) {
  case event {
    PerkWasUnlocked(perk_id:) -> #(1, 0, perk_id, 0)
    PerkWasActivated(perk_id:) -> #(2, 0, perk_id, 0)
    MemberWasAdded(character_id:) -> #(
      3,
      character_id_number(character_id),
      0,
      0,
    )
    MemberWasRemoved(character_id:) -> #(
      4,
      character_id_number(character_id),
      0,
      0,
    )
    RankWasChanged(character_id:, old_rank:, new_rank:) -> #(
      5,
      character_id_number(character_id),
      old_rank,
      new_rank,
    )
    MessageOfTheDayWasSet -> #(6, 0, 0, 0)
  }
}

/// The line that `news_fields` gave these numbers.
pub fn news_event(
  kind kind: Int,
  character_id number: Int,
  value_1 value_1: Int,
  value_2 value_2: Int,
) -> GuildNewsEvent {
  let member = character_id(number:)
  case kind {
    1 -> PerkWasUnlocked(value_1)
    2 -> PerkWasActivated(value_1)
    3 -> MemberWasAdded(member)
    4 -> MemberWasRemoved(member)
    5 -> RankWasChanged(member, old_rank: value_1, new_rank: value_2)
    6 -> MessageOfTheDayWasSet
    _ -> panic as "the table holds only the kinds of migration 0160"
  }
}

/// One line of a guild's news list; a line with a later `entry_id` is newer.
pub type GuildNewsLine {
  GuildNewsLine(entry_id: Int, event: GuildNewsEvent, at_ms: Int)
}

/// A slot of one of a guild's bank tabs, both counted from 0.
pub type BankPlace {
  BankPlace(tab: Int, slot: Int)
}

/// An item move on a guild's bank (`opcode.0x473`, `opcode.0x471`). A `count` of 0 is the
/// whole stack.
pub type BankItemMove {
  /// `count` of the bag stack `held`, as the connection holds it, into the bank slot `to`.
  FromBag(held: HeldItem, count: Int, to: BankPlace)
  /// `count` of the bank item into the bag slot `bag_index`; `onto` is the stack the
  /// connection holds there.
  ToBag(
    item_guid: Int,
    from: BankPlace,
    count: Int,
    bag_index: Int,
    onto: Option(HeldItem),
  )
  /// `count` of the bank item to another slot of the bank; `onto_guid` is the item the
  /// client saw there.
  WithinBank(
    item_guid: Int,
    from: BankPlace,
    to: BankPlace,
    count: Int,
    onto_guid: Option(Int),
  )
}

/// What the tables say of the item a move is of: the most one stack of it holds, and the
/// withdrawals a day that the rank's limit indexes 1 to 6 allow.
pub type BankItemLimits {
  BankItemLimits(stack: Int, daily: List(Int))
}

/// A change of a bank tab's content that its readers are told.
pub type BankNews {
  BankRemoved(tab: Int, item_guid: Int)
  /// `item`'s location is its tab's (`bank_location`) and its bag index its slot.
  BankAdded(item: HeldItem)
  BankCounted(tab: Int, item_guid: Int, count: Int)
}

/// A change of the asker's bag that an item move made.
pub type BagChange {
  BagGone(item_guid: Int)
  BagCounted(item_guid: Int, count: Int)
  BagGot(item: HeldItem)
}

/// The item location of a guild's first bank tab (GameFormula 644's tabs are at 100 and on).
pub const first_bank_location = 100

/// The item location of the bank tab `tab`.
pub fn bank_location(tab: Int) -> Int {
  first_bank_location + tab
}

/// The bank tab, counted from 0, of the item location `location`.
pub fn tab_of_location(location: Int) -> Int {
  location - first_bank_location
}

/// The bank value of a rank that a change sets.
pub type BankValue {
  TabRights(rights: Int)
  MoneyLimit(limit: Int)
  RepairLimit(limit: Int)
}

/// What a change wrote. `member_count` is the guild's after it.
pub type GuildChangeDone {
  MemberJoined(standing: GuildStanding)
  MemberLeft(member: GuildMemberRow, member_count: Int)
  MemberKicked(member: GuildMemberRow, member_count: Int)
  /// The guild is gone. `mailed` when the leader was mailed the money of its bank.
  Disbanded(mailed: Bool)
  /// The guild's ranks after the change.
  RanksChanged(ranks: List(GuildRank))
  /// The records of the members a promote, a demote, a new leader or a note changed: the one
  /// the change names, and the leader who passed the lead.
  MembersChanged(named: GuildMemberRow, others: List(GuildMemberRow))
  /// The guild's message of the day is now `text`.
  MessageWritten(text: String)
  /// The guild's information is now `text`.
  InfoWritten(text: String)
  /// The character's purse holds `purse` and the bank `bank_money`; `own_use` is what the
  /// character has taken from the bank today.
  MoneyMoved(purse: Int, bank_money: Int, own_use: BankUse)
  /// The guild has the tab now, and `influence` and `bonus_used` are what it holds.
  TabBought(tab: Int, influence: Int, bonus_used: Int)
  /// The names of the guild's tabs, in their order.
  TabNamed(names: List(String))
  /// An item moved: what the asker's bag and the bank's tabs became. `own_use` is what the
  /// character has taken from the bank today, when the move was a withdrawal.
  ItemsMoved(
    bag: List(BagChange),
    bank: List(BankNews),
    own_use: Option(BankUse),
  )
  /// The bank paid a repair and holds `bank_money`; `own_use` is what the character has taken
  /// from it today.
  RepairPaid(bank_money: Int, own_use: BankUse)
  /// The guild's flags word is now `flags`.
  FlagsWritten(flags: Int)
  /// The guild has the perk now, and `influence` and `bonus_used` are what it holds.
  PerkUnlocked(perk: Int, influence: Int, bonus_used: Int)
  /// The perk is active until `active_until_ms`.
  PerkActivated(
    perk: Int,
    active_until_ms: Int,
    influence: Int,
    bonus_used: Int,
  )
  /// The guild's banner is now `banner`, and `influence` and `bonus_used` are what it holds.
  BannerWritten(banner: GuildStandard, influence: Int, bonus_used: Int)
}

const no_part = GuildStandardPart(part_id: 0, color_1: 0, color_2: 0, color_3: 0)

/// The banner of a guild that has designed none: every part and colour 0.
pub const no_banner =
  GuildStandard(
    background_icon: no_part,
    foreground_icon: no_part,
    scan_lines: no_part,
  )

/// The twelve numbers of a banner as `guild.banner` keeps them (migration 0170): the background
/// icon, the foreground icon and the scan lines, each a part and its three colours.
pub fn banner_numbers(banner banner: GuildStandard) -> List(Int) {
  list.flat_map(
    [banner.background_icon, banner.foreground_icon, banner.scan_lines],
    fn(part) { [part.part_id, part.color_1, part.color_2, part.color_3] },
  )
}

/// The banner of `banner_numbers`, which the column's check holds to twelve.
pub fn banner_of(numbers numbers: List(Int)) -> GuildStandard {
  case numbers {
    [a, b, c, d, e, f, g, h, i, j, k, l] ->
      GuildStandard(
        background_icon: GuildStandardPart(a, b, c, d),
        foreground_icon: GuildStandardPart(e, f, g, h),
        scan_lines: GuildStandardPart(i, j, k, l),
      )
    _ -> panic as "a guild's banner is twelve numbers"
  }
}

/// One rank of a guild: its place (0 the leader's), its name and its permission bits.
pub type GuildRank {
  GuildRank(rank_index: Int, name: String, permissions: Int, bank: RankBank)
}

/// A rank's rights on the bank: the rights on its tabs, six bits a tab, and the most credits it
/// takes out and spends on repairs in a day, 2^63 - 1 for no limit.
pub type RankBank {
  RankBank(tab_rights: Int, money_limit: Int, repair_limit: Int)
}

/// What a member has taken from the bank today: money, credits spent on repairs, and the
/// withdrawals from each of the five tabs.
pub type BankUse {
  BankUse(money_taken: Int, repair_spent: Int, items_taken: List(Int))
}

/// Nothing taken today.
pub const no_bank_use =
  BankUse(money_taken: 0, repair_spent: 0, items_taken: [0, 0, 0, 0, 0])

/// Which way a line of a bank log moved what it names.
pub type BankMove {
  PutIn
  TakenOut
}

/// What a line of a bank log did, from its `guild_bank_log.kind`.
pub fn bank_move(number number: Int) -> BankMove {
  case number {
    0 -> PutIn
    1 -> TakenOut
    _ -> panic as "a bank log's line is of money put in or taken out"
  }
}

/// The `guild_bank_log.log` of the repairs the bank paid (migration 0153).
pub const guild_repair_log = 11

/// The `guild_bank_log.kind` of a line (migration 0153).
pub fn bank_move_number(move move: BankMove) -> Int {
  case move {
    PutIn -> 0
    TakenOut -> 1
  }
}

/// One line of a bank log.
pub type BankLogEntry {
  BankLogEntry(
    entry_id: Int,
    kind: BankMove,
    character_id: CharacterId,
    /// The credits, or how many of the item.
    amount: Int,
    at_ms: Int,
    /// The item moved, by its Item2 id; 0 for money.
    item2_id: Int,
  )
}

/// One member of a guild as the store holds it, with what its character's row says of it.
pub type GuildMemberRow {
  GuildMemberRow(
    character_id: CharacterId,
    rank_index: Int,
    name: String,
    gender: Int,
    class_id: ClassId,
    path: Int,
    level: Int,
    /// When the character was last saved, in Unix milliseconds.
    last_saved_ms: Int,
    note: String,
  )
}

/// One guild of a character as the store holds it: the guild, its ranks and the character's
/// own member record.
pub type GuildStanding {
  GuildStanding(
    guild_id: GuildId,
    kind: guild_kind.Kind,
    name: String,
    message_of_the_day: String,
    info_message: String,
    /// When the guild was founded, in Unix milliseconds.
    created_ms: Int,
    ranks: List(GuildRank),
    member_count: Int,
    member: GuildMemberRow,
    /// The credits in the bank.
    bank_money: Int,
    /// What the character has taken from the bank today.
    bank_use: BankUse,
    influence: Int,
    /// What the guild has had of today's bonus (UTC).
    bonus_used: Int,
    /// The names of the guild's bank tabs in their order, one for each it has bought.
    bank_tabs: List(String),
    /// The guild's flags word, of which only the tax is ever set.
    flags: Int,
    /// The guild's perks, but for its bank tabs'.
    perks: List(GuildPerkHeld),
    /// `no_banner` for a guild that has designed none.
    banner: GuildStandard,
  )
}

/// What a settle read of one character: its guilds, in the order it joined them, and by
/// their ids for one time.
pub type CharacterStanding {
  CharacterStanding(character_id: CharacterId, guilds: List(GuildStanding))
}

/// What the store answers a `GuildsRequest`.
pub type GuildsAnswer {
  /// The writer's epoch is `epoch` now, and each character's standing as it was read after it.
  GuildsSettled(epoch: Int, standings: List(CharacterStanding))
  GuildRosterRead(members: List(GuildMemberRow))
  GuildMembersCounted(member_count: Int)
  GuildBankLogRead(entries: List(BankLogEntry))
  GuildBankTabRead(items: List(HeldItem))
  /// The newest first.
  GuildNewsRead(lines: List(GuildNewsLine))
  /// A stack an item move names, in the bag or in the bank, is not as named. Nothing was
  /// written.
  GuildStackNotHeld
  /// `banks` is the money in the bank of each guild asked as taxed that still is.
  GuildInfluenceAdded(
    guilds: List(GuildInfluence),
    banks: List(#(GuildId, Int)),
  )
  GuildFounded(guild_id: GuildId)
  /// The founder is in as many of the kind as it may be: nothing was changed.
  FounderInGuild
  /// Another guild has the name: nothing was changed.
  GuildNameHeld
  /// Two of the new guild's rank names are one name to the database: nothing was changed.
  RankNamesAlike
  /// The login is no longer the character's current one, or the character does not hold
  /// `held`: nothing was changed.
  FounderNotHeld
  /// The database refused a row for the constraint of this name, which nothing the rule keeps
  /// breaks: a bug of the server's, so nothing was changed.
  GuildRefused(constraint: String)
  GuildChanged(done: GuildChangeDone)
  /// As `GuildChanged`, with the lines the change added to the guild's news, in their order.
  GuildNoted(done: GuildChangeDone, lines: List(GuildNewsLine))
  /// The change is one the guild's rules refuse: nothing was changed.
  GuildChangeRefused(result: GuildResult)
  /// The character does not hold the credits the change names: nothing was changed. The
  /// connection held other credits than the table, which is a fault of the server's.
  GuildPurseNotHeld
  /// A settle raised the writer's epoch before the change ran: nothing was changed.
  StaleWriter
}

/// What the player's bug reports and suggestions ask the store.
pub type SupportRequest {
  /// One report saved as one row of `support_report`, for the character that sent it: no
  /// session fence, since a report is no part of the character's state. `subcategory_id` is
  /// the bug subcategory of a bug report and `None` for a suggestion, `unit_id` and `quest_id`
  /// are `None` when the client sent 0. Answered by `ForSupport` with `ReportSaved` or
  /// `ReportRefused`.
  SaveReport(
    character_id: CharacterId,
    kind: ReportKind,
    subcategory_id: Option(Int),
    unit_id: Option(Int),
    quest_id: Option(Int),
    text: String,
  )
  /// One report about another player (0x06C5) saved as one row of `support_report` of kind
  /// player, from the character `character_id` about `reported_character_id`: the reason (0 to
  /// 3), the source (0 to 11), the reported unit's id (`None` when the client sent 0), the days
  /// from now of the report's time as the client sent it, whether the player asked to ignore the
  /// other, and the text (empty for a report of a unit). Answered by `ForSupport` with
  /// `ReportSaved` or `ReportRefused`; a reported character that does not exist is refused by
  /// the table's key.
  SavePlayerReport(
    character_id: CharacterId,
    reported_character_id: CharacterId,
    reason: Int,
    source: Int,
    unit_id: Option(Int),
    days_from_now: Float,
    ignore_permanently: Bool,
    text: String,
  )
}

/// Whose key set a request names: the account's, which every character of the account shares, or
/// the one character's.
pub type KeySetScope {
  AccountSet
  CharacterSet
}

/// One input action's binding as the store keeps it: the client's InputAction id and the twelve
/// 32-bit numbers the client sent with it, in the client's order (`opcode.0x56f`), stored as sent.
pub type KeyBinding {
  KeyBinding(action_id: Int, words: List(Int))
}

/// What the player's key bindings ask the store.
pub type KeySetsRequest {
  /// The bindings saved for the account or for the character, in the order of their action ids.
  /// A read on the pool with no fence. Answered by `ForKeySets` with `KeySetLoaded`, an empty list
  /// for a set that was never saved.
  LoadKeySet(
    account_id: AccountId,
    character_id: CharacterId,
    scope: KeySetScope,
  )
  /// The whole set of the scope replaced by `bindings`, in one transaction, only while the
  /// character's `session_epoch` is still `session_epoch` and the account holds it. Answered by
  /// `ForKeySets`: `KeySetSaved`, `KeySetNotHeld` for a character another login holds, or
  /// `KeySetRefused`.
  SaveKeySet(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    scope: KeySetScope,
    bindings: List(KeyBinding),
  )
  /// The set the character uses, 3 for the account's and 4 for the character's, saved under the
  /// same fence as `SaveKeySet`. Answered by `ForKeySets`: `KeySetSaved`, `KeySetNotHeld` or
  /// `KeySetRefused`.
  SaveKeySetKind(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    kind: Int,
  )
}

/// The part of the player's own status the account holds: the row of `account.account_social`,
/// whose absence is `no_own_status`.
pub type AccountSocial {
  AccountSocial(
    display_name: Option(String),
    public_note: String,
    presence: FriendshipPresence,
    ignores_strangers: Bool,
    /// Held only while the saved presence is busy.
    busy_reply: Option(String),
  )
}

/// The player's own status as the store holds it: the account's row, the character's block of
/// friend requests and its choice of the guild holomark's marks.
pub type OwnStatus {
  OwnStatus(
    social: AccountSocial,
    friend_requests_blocked: Bool,
    holomark: HolomarkChoice,
    /// The guild or circle the character picked for its nameplate.
    nameplate_guild: Option(GuildId),
  )
}

/// The parts of the guild holomark the player hides, and whether it shows them at the near
/// distance (`opcode.0x10c`).
pub type HolomarkChoice {
  HolomarkChoice(
    left_hidden: Bool,
    right_hidden: Bool,
    back_hidden: Bool,
    near: Bool,
  )
}

/// The choice of a character that has made none: all three marks, far.
pub const no_holomark_choice =
  HolomarkChoice(
    left_hidden: False,
    right_hidden: False,
    back_hidden: False,
    near: False,
  )

/// The choice as the character's row holds it, migration 0170's bits.
pub fn holomark_number(choice choice: HolomarkChoice) -> Int {
  holomark_bits(choice:, left: 1, right: 2, back: 4, near: 8)
}

/// The sum of the given bits of what the choice says yes to.
pub fn holomark_bits(
  choice choice: HolomarkChoice,
  left left: Int,
  right right: Int,
  back back: Int,
  near near: Int,
) -> Int {
  [
    #(choice.left_hidden, left),
    #(choice.right_hidden, right),
    #(choice.back_hidden, back),
    #(choice.near, near),
  ]
  |> list.fold(0, fn(number, bit) {
    case bit.0 {
      True -> number + bit.1
      False -> number
    }
  })
}

/// The choice the character's row holds as `number`.
pub fn holomark_of(number number: Int) -> HolomarkChoice {
  let holds = fn(bit) { int.bitwise_and(number, bit) != 0 }
  HolomarkChoice(
    left_hidden: holds(1),
    right_hidden: holds(2),
    back_hidden: holds(4),
    near: holds(8),
  )
}

/// The status of an account with no row, on a character that blocks nothing.
pub const no_own_status =
  OwnStatus(
    social: AccountSocial(
      display_name: None,
      public_note: "",
      presence: Available,
      ignores_strangers: False,
      busy_reply: None,
    ),
    friend_requests_blocked: False,
    holomark: no_holomark_choice,
    nameplate_guild: None,
  )

/// What the player's own status asks the store to save. Each takes the character's row lock and
/// changes nothing unless the character is at the login `session_epoch` and of the account.
/// Answered by `ForOwnStatus`.
pub type OwnStatusRequest {
  /// The account's whole row replaced.
  SaveAccountSocial(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    social: AccountSocial,
  )
  /// The character's block of friend requests.
  SaveFriendRequestsBlocked(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    blocked: Bool,
  )
  /// The character's choice of the guild holomark's marks.
  SaveHolomarkChoice(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    choice: HolomarkChoice,
  )
  /// The guild or circle the character picked for its nameplate.
  SaveNameplateGuild(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    guild: GuildId,
  )
}

/// What a saved report is: the client's bug report (0x0830) or its suggestion (0x0833).
pub type ReportKind {
  BugKind
  SuggestionKind
}

/// What the player's mail asks the store. Each write is one transaction that first takes the row
/// lock of the character that asks, then those of the mails it names by ascending id. It changes
/// all it names or nothing, and only for the login that holds the character (`session_epoch`).
pub type MailRequest {
  /// A mail sent. The credits go from exactly `credits_held` to that less `cost` and
  /// `gift_credits`; one row is made for `recipient_id` that asks `cod_credits` for its goods,
  /// due `deliver_after_seconds` after it is sent and running out `expire_after_days` after it is
  /// sent; and each of `items`, still in the bags as held (its guid, place, Item2, count and
  /// flags, with no moment it runs out), moves into the mail at its position in the list, with
  /// the words of its own row and no refund. A recipient that holds `inbox_cap` mails that have
  /// not run out, the ones not yet due among them, takes no more: `MailNotHeld`. Two sends to one
  /// recipient are ordered, so both never pass the cap together.
  /// Answered by `ForMail` with `MailSent`, `MailNotHeld` or `MailRefused`.
  SendMail(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    recipient_id: CharacterId,
    credits_held: Int,
    cost: Int,
    gift_credits: Int,
    cod_credits: Int,
    items: List(HeldItem),
    subject: String,
    body: String,
    deliver_after_seconds: Int,
    expire_after_days: Int,
    inbox_cap: Int,
  )
  /// The character's mail put in order, then listed. Each mail it sent whose recipient was
  /// deleted becomes its own: due at once, unread, from nobody, with nothing asked for its goods,
  /// not returnable and never running out. Each mail to or from it that has run out goes home to
  /// its sender the same way, as a return does, when it holds goods and the sender exists, and is
  /// deleted with its items otherwise. Then the due mail for it that is not in `held` is read with
  /// its items. Answered by `ForMail` with `DueMail` or `MailNotHeld`.
  SettleMail(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    held: List(Int),
  )
  /// One item taken from a due mail of the character into the empty bag slot `bag_index`, under
  /// its guid. The mail is then read and not returnable. Answered by `ForMail` with
  /// `MailItemTaken`, `MailNotHeld` or `MailRefused`.
  TakeMailItem(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    mail_id: Int,
    item_guid: Int,
    bag_index: Int,
  )
  /// The credits taken from a due mail of the character that holds exactly `gift_credits`: the
  /// purse goes from exactly `credits_held` to the sum. The mail is then read and not returnable.
  /// Answered by `ForMail` with `MailCreditsTaken`, `MailNotHeld` or `MailRefused`.
  TakeMailCredits(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    mail_id: Int,
    gift_credits: Int,
    credits_held: Int,
  )
  /// The cash on delivery of a due mail of the character that asks exactly `cod_credits`, paid:
  /// the purse goes from exactly `credits_held` to that less the price, the mail then asks
  /// nothing, is read, not returnable and never runs out, and its sender gets the price in a mail
  /// of its own that never runs out. A mail whose sender was deleted asks nothing: it is made so
  /// and nothing is paid. Answered by `ForMail` with `MailPaid`, `MailNotHeld` or `MailRefused`.
  PayMail(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    mail_id: Int,
    cod_credits: Int,
    credits_held: Int,
  )
  /// A due, returnable mail of the character sent back to its sender, who exists: the same row,
  /// with the character as its sender, due at once, unread, asking nothing for its goods, not
  /// returnable and never running out. Answered by `ForMail` with `MailReturned`, `MailNotHeld`
  /// or `MailRefused`.
  ReturnMail(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    mail_id: Int,
  )
  /// The items and the credits of several due mails of the character taken together: each item as
  /// `TakeMailItem` moves one, and the credits of each mail as `TakeMailCredits` takes them, the
  /// purse going from exactly `credits_held` to the sum. Answered by `ForMail` with
  /// `MailAllTaken`, `MailNotHeld` or `MailRefused`.
  TakeAllMail(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    items: List(MailSlot),
    gifts: List(MailGift),
    credits_held: Int,
  )
  /// Marks each due mail of the character in `mail_ids` read, keeping the time of one that is
  /// read already, fenced by the epoch as a send is. Another character's id changes nothing.
  /// Answered by `ForMail` with `MailMarked` or `MailNotHeld`.
  MarkMailRead(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    mail_ids: List(Int),
  )
  /// Deletes each mail of the character in `mail_ids`, fenced by the epoch as a send is.
  /// Another character's id, an id deleted already and a mail that holds credits or an item change
  /// nothing. Answered by `ForMail` with `MailRemoved` or `MailNotHeld`.
  DeleteMail(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    mail_ids: List(Int),
  )
}

/// What the custom chat channels ask the store. Each write is one transaction that decides all
/// its checks in the database, so two asks at once never both pass a check the first one's
/// write would fail: the character and the channel are named by their ids and the member a
/// change is about by its name, and no request names the login's epoch, since the channels
/// service is the one writer. Every write
/// names the service's writer `epoch`, which each settle raises
/// (genesis_prime/platform/store/service_writer): one that names an older epoch changes nothing
/// and is answered `ChatStale`. A refusal of a check is `ChatRefused` with the number the client
/// names for it (`ChatRefusal`); a refusal of a constraint is `ChatConstraintRefused` with its
/// name.
///
/// Who may do what, and the order of a join's checks, are rules the client does not state (its
/// senders' local checks are unread). Their lead is bezgelor's chat core
/// (`social/chat/core.ex`: `kick` and `set_muted` need the owner or a moderator; `set_password`
/// and `set_moderator` need the owner; a join checks the limit, then the channel, then
/// membership, then the password), taken as a retail record would be, until the client's checks
/// are read.
pub type ChatRequest {
  /// The character joins the channel named `name`, whatever the case, making it with the
  /// character as owner when no channel has the name. An empty `password` is the same as none:
  /// it makes an open channel, and an open channel takes any text. The checks run in this order
  /// (bezgelor's lead, see the type):
  /// the character is in fewer than `chat_channel_limit` channels (`TooManyChatChannels`), the
  /// character is not a member of the channel (`AlreadyChatMember`), and the channel's password
  /// is empty or equals `password` (`WrongChatPassword`). The member's number is `number` when
  /// it is from 1 to 99 and no channel of the character has it, else the lowest that is free.
  /// Answered with `ChatJoined`, `ChatRefused` or `ChatStale`.
  JoinChatChannel(
    epoch: Int,
    character_id: CharacterId,
    name: String,
    password: Option(String),
    number: Int,
  )
  /// The character leaves the channel. When it was the owner, ownership passes to a moderator,
  /// else to the member who joined first (the lowest character id when they joined at one
  /// instant); a channel left with no member is deleted. Answered with `ChatLeft`,
  /// `ChatRefused` with `ChatChannelDoesNotExist` or `NotChatMember`, or `ChatStale`.
  LeaveChatChannel(epoch: Int, character_id: CharacterId, channel_id: Int)
  /// The owner or a moderator removes the target from the channel (bezgelor's lead, see the
  /// type; the client's action 6, Kicked). Nothing bans it, so it may
  /// join again at once. A moderator may kick the owner, and the owner rule above then runs.
  /// `target` is the member's name, whatever its case. Answered with `ChatKicked`,
  /// `ChatRefused` or `ChatStale`.
  KickChatMember(
    epoch: Int,
    character_id: CharacterId,
    channel_id: Int,
    target: String,
  )
  /// The owner makes the target the owner and becomes a plain member (the client's action 1,
  /// PassOwner; only the owner, bezgelor's lead). Answered with `ChatPassed`, `ChatRefused`
  /// or `ChatStale`.
  PassChatOwner(
    epoch: Int,
    character_id: CharacterId,
    channel_id: Int,
    target: String,
  )
  /// The owner makes the target a moderator (`moderator` True) or a plain member again (the
  /// client's actions 2 and 3; only the owner, bezgelor's lead). Answered with
  /// `ChatMemberChanged`, `ChatRefused` or `ChatStale`.
  SetChatModerator(
    epoch: Int,
    character_id: CharacterId,
    channel_id: Int,
    target: String,
    moderator: Bool,
  )
  /// The owner or a moderator mutes the target (`muted` True) or lets it speak again (the
  /// client's actions 4 and 5; bezgelor's lead). Answered with `ChatMemberChanged`,
  /// `ChatRefused` or `ChatStale`.
  SetChatMute(
    epoch: Int,
    character_id: CharacterId,
    channel_id: Int,
    target: String,
    muted: Bool,
  )
  /// The owner gives the channel a password, or with an empty or no `password` removes it (the
  /// client's actions 8 and 9; only the owner, bezgelor's lead). Answered with `ChatDone`,
  /// `ChatRefused`, `ChatConstraintRefused` or `ChatStale`.
  SetChatPassword(
    epoch: Int,
    character_id: CharacterId,
    channel_id: Int,
    password: Option(String),
  )
  /// The places the characters hold, ordered by character, then when they joined, then channel,
  /// without a channel's password: a read that takes no lock and changes nothing. Answered with
  /// `ChatMemberships`.
  LoadChatMemberships(character_ids: List(CharacterId))
  /// Raises the service's writer epoch and then reads the places of the characters and the
  /// present owner of each of the channels, in one transaction, so what is read has every write
  /// that named an older epoch, or that write will change nothing. Answered with `ChatSettled`.
  SettleChatChannels(character_ids: List(CharacterId), channel_ids: List(Int))
  /// The members of the channel as `asker` is shown them, ordered by when they joined, then
  /// character id, with their names and flags: the first `chat_member_list_limit`, and the
  /// asker's own row when it joined after those. A read that takes no lock and changes nothing.
  /// A channel that is not there, or that `asker` is not in, has none. Answered with
  /// `ChatMembers`.
  ListChatMembers(channel_id: Int, asker: CharacterId)
}

/// The most channels one character is in: this project's own guess, as the client states none.
pub const chat_channel_limit = 20

/// The most members one list shows before the asker's own row: this project's own guess, so
/// that a channel of any size answers in one frame.
pub const chat_member_list_limit = 1000

/// Why a chat request changed nothing. The numbers are the client's ChatChannelResult values
/// that it prints for each.
pub type ChatRefusal {
  /// 1: the channel is not there.
  ChatChannelDoesNotExist
  /// 2: the channel has a password and the request gave another.
  WrongChatPassword
  /// 3: the asker is not allowed this action in the channel.
  ChatNoPermission
  /// 12: the asker is in the channel already.
  AlreadyChatMember
  /// 14: the asker, or the target, is not in the channel.
  NotChatMember
  /// 20: the target is the asker.
  InvalidChatTarget
  /// 23: the asker is in `chat_channel_limit` channels already.
  TooManyChatChannels
}

/// A character's place in a channel, as the flag word of the client's channel list shows it
/// (owner, moderator and muted), and the number the client is asked to give it.
pub type ChatMembership {
  ChatMembership(
    character_id: CharacterId,
    channel_id: Int,
    name: String,
    is_owner: Bool,
    is_moderator: Bool,
    is_muted: Bool,
    number: Int,
  )
}

/// The member that owns a channel.
pub type ChatOwner {
  ChatOwner(channel_id: Int, member: ChatMember)
}

/// A member of a channel as its list shows them: the character, its name and its flags.
pub type ChatMember {
  ChatMember(
    character_id: CharacterId,
    name: String,
    is_owner: Bool,
    is_moderator: Bool,
    is_muted: Bool,
  )
}

/// What a mail row is: one a character wrote, the price of a cash on delivery, or a letter of
/// the commodity exchange or of the auction house.
pub type MailKind {
  Written
  Payment
  Exchange(letter: order_book.LetterKind)
  Auctioned(letter: auction.LetterKind)
  /// The money of a disbanded guild's bank, sent to its leader.
  GuildBankDisbanded
}

/// The `character_mail.kind` of the letter of a disbanded guild (migration 0153).
pub const guild_bank_letter_kind = 13

/// The number of a guild's money log among its bank's logs: 0 to 4 are its tabs' and 11 its
/// repairs' (`0x14057f020`).
pub const guild_money_log = 10

/// What a mail is, from its `character_mail.kind`.
pub fn mail_kind(number number: Int) -> MailKind {
  case number {
    0 -> Written
    1 -> Payment
    2 -> Exchange(letter: order_book.Bought)
    3 -> Exchange(letter: order_book.BuyCancelled)
    4 -> Exchange(letter: order_book.BuyExpired)
    5 -> Exchange(letter: order_book.Sold)
    6 -> Exchange(letter: order_book.SellCancelled)
    7 -> Exchange(letter: order_book.SellExpired)
    8 -> Auctioned(letter: auction.Sold)
    9 -> Auctioned(letter: auction.Won)
    10 -> Auctioned(letter: auction.Outbid)
    11 -> Auctioned(letter: auction.Expired)
    12 -> Auctioned(letter: auction.Cancelled)
    13 -> GuildBankDisbanded
    _ -> panic as "the mail's kind check allows 0 to 13"
  }
}

/// The `character_mail.kind` of a letter of the exchange (migration 0117).
pub fn letter_kind_number(kind kind: order_book.LetterKind) -> Int {
  case kind {
    order_book.Bought -> 2
    order_book.BuyCancelled -> 3
    order_book.BuyExpired -> 4
    order_book.Sold -> 5
    order_book.SellCancelled -> 6
    order_book.SellExpired -> 7
  }
}

/// The `character_mail.kind` of a letter of the auction house (migration 0119).
pub fn auction_letter_number(kind kind: auction.LetterKind) -> Int {
  case kind {
    auction.Sold -> 8
    auction.Won -> 9
    auction.Outbid -> 10
    auction.Expired -> 11
    auction.Cancelled -> 12
  }
}

/// A mail row as the recipient's inbox lists it, with its items in the order of their positions.
/// `cod_credits` is what it asks for its goods, 0 once its sender is gone. `kind` `Payment` is the mail
/// that brings a cash on delivery to its seller, which has no texts of its own.
/// `expires_in_ms` is how long the database's clock gives it, `None` for one that never runs out.
pub type StoredMail {
  StoredMail(
    mail_id: Int,
    sender_id: Option(Int),
    subject: String,
    body: String,
    read: Bool,
    gift_credits: Int,
    cod_credits: Int,
    returnable: Bool,
    kind: MailKind,
    expires_in_ms: Option(Int),
    items: List(MailedItem),
  )
}

/// An item of a mail taken into the empty bag slot `bag_index`.
pub type MailSlot {
  MailSlot(mail_id: Int, item_guid: Int, bag_index: Int)
}

/// The credits a mail holds, taken.
pub type MailGift {
  MailGift(mail_id: Int, gift_credits: Int)
}

/// An item in a mail: its guid, its row and count, and the words it keeps (never a refund or a
/// moment it runs out).
pub type MailedItem {
  MailedItem(
    item_guid: Int,
    item2_id: Item2Id,
    stack_count: Int,
    words: ItemWords,
  )
}

/// What the player's residence asks the store.
pub type ResidenceRequest {
  /// Stores that the character holds a residence on the HousingPropertyInfo id
  /// `housing_property_info_id`: one statement, in the transaction that holds the character's row
  /// lock, that changes the rows only while the character's `session_epoch` is still
  /// `session_epoch`, the one the login was told. A character holds one residence: asking again
  /// answers the residence it holds and changes nothing, so a retry is safe. Answered by
  /// `ForResidence`.
  SettleCharacter(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    housing_property_info_id: Int,
  )
  /// Stores who may enter the home of the character, one statement in the transaction that holds
  /// the character's row lock, while its `session_epoch` is still `session_epoch`. Answered
  /// `PrivacySaved`, or `ResidenceNotHeld` when a later login holds the character.
  SetPrivacy(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    level: ResidencePrivacyLevel,
  )
}

/// The reads of a home that is not the asker's to write, each in no transaction and with no lock,
/// so the owner is not touched. All are answered by `ForHomes`.
pub type HomeRequest {
  /// Whose home `by` names, and what its owner's door says of the character `reader`: whether
  /// the owner ignores it, the home's level and the link it has in the home. Answered
  /// `HomeFound`, `NoHome` or `NoOwner`.
  FindHome(by: HomeBy, reader: CharacterId)
  /// The home of the residence `residence_id` with these placed decor of it. A decor in the
  /// crate is the owner's alone and is never read. Answered `HomeRead`, or `NoOwner` when no
  /// character holds the residence.
  ReadHome(residence_id: Int, reader: CharacterId, rows: HomeRows)
  /// Up to `most` public homes other than `asker`'s, all of them when no more are open, else
  /// picked from `points` random residence ids. Answered `OpenHomes`.
  ListOpenHomes(asker: CharacterId, most: Int, points: Int)
}

/// How a home is named: by its owner's name, folded (`character_name.fold`), by its owner's
/// character id, or by its residence id.
pub type HomeBy {
  ByName(folded: String)
  ByCharacter(character_id: CharacterId)
  ByResidence(residence_id: Int)
}

/// Which of a home's placed decor a read takes.
pub type HomeRows {
  EveryRow
  OnlyRows(decor_ids: List(Int))
}

/// A home another character may visit: its residence, with its house plug, and its owner.
pub type Home {
  Home(residence: HeldResidence, owner: CharacterId, owner_name: String)
}

/// A public home of the list of random homes, by its owner.
pub type OpenHome {
  OpenHome(owner: CharacterId, owner_name: String)
}

/// What the store answers a `HomeRequest`.
pub type HomeAnswer {
  /// `ignored` is whether the owner holds an ignore entry for the reader, `level` who may enter
  /// and `link` the level the reader has as a neighbour of the home, none for no neighbour.
  HomeFound(
    home: Home,
    ignored: Bool,
    level: ResidencePrivacyLevel,
    link: Option(NeighbourLevel),
  )
  HomeRead(
    home: Home,
    ignored: Bool,
    level: ResidencePrivacyLevel,
    link: Option(NeighbourLevel),
    decor: List(HeldDecor),
  )
  /// The character exists and holds no residence.
  NoHome(owner_name: String)
  /// No character has the name or the id, or holds the residence.
  NoOwner
  OpenHomes(homes: List(OpenHome))
}

/// What the player's decor and house ask the store. Each request is one transaction on the
/// character's row lock that changes rows only while the character's `session_epoch` is still
/// `session_epoch`, and changes everything it names or nothing. All are answered by `ForDecor`.
pub type DecorRequest {
  /// Adds the decor `added` to the residence `residence_id`, stores each decor of `changed` as it
  /// is given, destroys the decor `removed` of it, and sets each currency of the character
  /// (`currencies`) and each account currency (`account_currencies`, whose `currency_type_id` is
  /// the AccountCurrencyType id) from the total held to the total after.
  SaveDecor(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    residence_id: Int,
    added: List(NewDecor),
    changed: List(HeldDecor),
    removed: List(Int),
    currencies: List(CurrencyChange),
    account_currencies: List(CurrencyChange),
  )
  /// Takes one of the stack of the bag item `item`, as the character holds it, and adds the decor
  /// `decor` to the crate of the residence `residence_id`: the stack is lowered to `stack_count`,
  /// or the item is deleted when there is none.
  CrateDecorItem(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    residence_id: Int,
    item: HeldItem,
    stack_count: Option(Int),
    decor: NewDecor,
  )
  /// A change of the plug of plot `plot_index` of the residence `residence_id`, from `known`,
  /// the plug the login holds, to `plug` (none for either is no stored row), with the decor it
  /// crates (`changed`) and each currency it takes. It stores nothing when the stored plug is
  /// not `known`.
  SaveHousePlug(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    residence_id: Int,
    plot_index: Int,
    known: Option(Int),
    plug: Option(Int),
    changed: List(HeldDecor),
    currencies: List(CurrencyChange),
  )
}

/// What the friends of an account and the invites between accounts ask the store. A write is one
/// transaction: the row lock of the acting character (lock_character_for_save.sql), then the row
/// locks of the accounts it names, the lower id first (lock_accounts.sql), then its statements,
/// each fenced by the login's `session_epoch`. A write of an older login changes nothing and
/// answers `AccountFriendsNotHeld`.
pub type AccountFriendsRequest {
  /// The account's friends and the invites waiting for it that are not past their end: a read
  /// that takes no lock. Answered by `ForAccountFriends` with `AccountFriendsListed`.
  LoadAccountFriends(account_id: AccountId)
  /// An invite of the actor's account to the account `invitee` names, with `note`. It first
  /// deletes the invites past their end between the two and those waiting for the invited
  /// account, then judges the cases of `AccountInviteCase` in their order and stores the invite
  /// when none stands, to end `wait_seconds` from now. It takes one invite id whatever it
  /// judged. Answered with `AccountInviteJudged`.
  InviteAccountFriend(
    actor: AcceptParty,
    invitee: AccountInvitee,
    note: String,
    friend_limit: Int,
    invite_limit: Int,
    wait_seconds: Int,
  )
  /// Deletes the invite `invite_id` of the account `inviter` to the actor's account and, from
  /// what it deleted, stores a friendship row for each of the two, unless either holds
  /// `friend_limit` friends or the invite is past its end. Answered with
  /// `AccountInviteAccepted`, `AccountInviteOwnFull`, `AccountInviteInviterFull`,
  /// `AccountInviteRanOut` or `AccountInviteMissing`.
  AcceptAccountInvite(
    actor: AcceptParty,
    invite_id: Int,
    inviter: AccountId,
    friend_limit: Int,
  )
  /// Deletes the invite. Answered with `AccountInviteDeclined`, whether it was there or not.
  DeclineAccountInvite(actor: AcceptParty, invite_id: Int, inviter: AccountId)
  /// Marks the invite seen. Answered with `AccountInviteSeen`, whether it was there or not.
  SeeAccountInvite(actor: AcceptParty, invite_id: Int, inviter: AccountId)
  /// Deletes both rows of the friendship `friendship_id` of the actor's account with `friend`.
  /// Answered with `AccountFriendRemoved`, or `AccountFriendMissing` when the actor's account
  /// holds no row with that id.
  RemoveAccountFriend(actor: AcceptParty, friendship_id: Int, friend: AccountId)
  /// Keeps `note` as the private note of the actor's own row of the friendship. Answered with
  /// `AccountFriendNoted` or, when the account has no such row, `AccountFriendMissing`.
  SetAccountFriendNote(actor: AcceptParty, friendship_id: Int, note: String)
}

/// How an invite names the invited account.
pub type AccountInvitee {
  /// The account whose login name is this email, without regard to case. The text is private:
  /// no line, error or ask kind holds it.
  InviteeByEmail(email: String)
  /// The account of the character whose name folds (`character_name.fold`) to this.
  InviteeByName(folded_name: String)
  /// The account of this character.
  InviteeByCharacter(character_id: CharacterId)
}

/// What the store judged of an invite, in the order it judges: the first case that stands.
pub type AccountInviteCase {
  /// The actor's account holds the most friends it may.
  JudgedOwnFriendsFull
  /// No account has the email, name or character.
  JudgedNobodyFound
  /// It is the actor's own account.
  JudgedOwnAccount
  /// The two accounts are friends already.
  JudgedAlreadyFriends
  /// The character named blocks friend requests; judged for an invite by name alone.
  JudgedCharacterBlocks
  /// The invited account refuses strangers, and none of its characters lists a character of the
  /// actor's account as a friend.
  JudgedRefusesStrangers
  /// The invited account holds the most waiting invites it may.
  JudgedInvitesFull
  /// An invite waits between the two accounts, either way.
  JudgedInviteWaits
  /// A character of the invited account ignores a character of the actor's account.
  JudgedIgnored
  /// None of the above: the invite is stored.
  JudgedStored
}

/// One friend of an account as the load reads it: the friendship's id, the other account, the
/// name it goes by, its public note and the time its characters were last saved, `None` when it
/// has no character.
pub type AccountFriend {
  AccountFriend(
    friendship_id: Int,
    account_id: AccountId,
    name: String,
    public_note: String,
    last_played_unix_ms: Option(Int),
    /// The note only the account that reads the row sees.
    private_note: String,
  )
}

/// One invite waiting for an account as the load reads it: the invite's id, the inviting account,
/// the name it goes by, the note, whether the invited player has seen it and the milliseconds
/// until its end.
pub type AccountInvite {
  AccountInvite(
    invite_id: Int,
    account_id: AccountId,
    name: String,
    note: String,
    seen: Bool,
    milliseconds_left: Int,
  )
}

/// What the store answers an `AccountFriendsRequest`. `other_names` are the names of all
/// characters of the other account, for the write's process to tell; they go in no frame and no
/// line.
pub type AccountFriendsAnswer {
  AccountFriendsListed(
    friends: List(AccountFriend),
    invites: List(AccountInvite),
  )
  AccountInviteJudged(judged: AccountInviteCase, other_names: List(String))
  AccountInviteAccepted(other_names: List(String))
  AccountInviteOwnFull
  AccountInviteInviterFull
  AccountInviteRanOut
  AccountInviteMissing
  AccountInviteDeclined
  AccountInviteSeen
  AccountFriendRemoved(other_names: List(String))
  AccountFriendMissing
  /// The private note now stored.
  AccountFriendNoted(note: String)
  AccountFriendsNotHeld
}

/// What the player's ignore and rival entries ask the store.
pub type FriendshipsRequest {
  /// The character whose name folds (`character_name.fold`, as the unique index of migration 0005
  /// does) to `folded_name`, whoever holds it: a read that takes no lock and changes nothing, so
  /// the character's login and its `session_epoch` are as they were. Answered by
  /// `ForFriendships` with `CharacterFound` or `CharacterNotFound`.
  FindCharacterByName(folded_name: String)
  /// Stores an entry of the character about `other_character_id` with the type and the note:
  /// one statement, in the transaction that holds the character's row lock, that inserts only
  /// while the character's `session_epoch` is still `session_epoch`, the one the login was
  /// told. A pair the character already has an entry for changes nothing and answers the entry
  /// as it is stored, so a retry of an add that was stored is safe. The table's checks run
  /// before the pair is looked up, so an add of a stored pair with a note the table refuses
  /// answers `FriendshipRefused`, not `FriendshipAlreadyStored`: the type is a `FriendshipType`,
  /// so the note is the only check left that can refuse a stored pair's add. Answered by
  /// `ForFriendships`.
  AddFriendship(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    other_character_id: CharacterId,
    friendship_type: FriendshipType,
    note: String,
  )
  /// Gives the character's entry `friendship_id` the type `friendship_type`, in place: one
  /// statement, in the transaction that holds the character's row lock, fenced by the epoch as
  /// an add is. Another character's entry is none the character has. Answered by
  /// `ForFriendships`.
  RetypeFriendship(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    friendship_id: Int,
    friendship_type: FriendshipType,
  )
  /// Deletes the character's entry `friendship_id`: one statement, in the transaction that holds
  /// the character's row lock, fenced by the epoch as an add is. Another character's entry is
  /// none the character has. Answered by `ForFriendships`.
  RemoveFriendship(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    friendship_id: Int,
  )
  /// Gives the character's entry `friendship_id` the note `note`, in place: one statement, in the
  /// transaction that holds the character's row lock, fenced by the epoch as an add is. Another
  /// character's entry is none the character has; a note the table refuses answers
  /// `FriendshipRefused`. Answered by `ForFriendships`.
  SetFriendshipNote(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    friendship_id: Int,
    note: String,
  )
  /// Stores the friendship of two characters, one row each, in one transaction: the two characters'
  /// row locks (the lower character id first, so two accepts that cross wait for each other but never deadlock),
  /// then one statement fenced by both accounts and both epochs. Each side's friend rows are counted
  /// in the statement against `limit`, and a row of another type for the pair on either side stops
  /// both rows. A side that already holds its friend row for the pair keeps it. Answered by
  /// `ForFriendships` with `FriendshipsAccepted` or `FriendshipAcceptRefused`.
  AcceptFriendship(accepter: AcceptParty, inviter: AcceptParty, limit: Int)
}

/// One of the two characters an accept writes for, or the character a write of the account's
/// friends acts for: the account that holds it, the character and the `session_epoch` the
/// character's login was told, which fences the write as an add's does.
pub type AcceptParty {
  AcceptParty(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
  )
}

/// Which of the two characters of an accept an answer is about.
pub type AcceptRole {
  /// The character that accepted the invite.
  Accepter
  /// The character that sent the invite.
  Inviter
}

/// Why an accept stored nothing for one of its two characters.
pub type AcceptRefusal {
  /// A later login raised the character's `session_epoch` past the request's, or the account has no
  /// such character.
  SideNotHeld
  /// The character holds a row of another type for the pair (an ignore or a rival), which the
  /// accept leaves as it is.
  PairHeld
  /// The character holds as many friend rows as the request's limit and none for the pair.
  ListFull
}

/// What the player's neighbour links ask the store, each one transaction that changes rows only
/// while the character's `session_epoch` is still `session_epoch`. A link is two rows, one in
/// each home. All are answered by `ForNeighbours`, an old login by `NeighbourNotHeld`.
pub type NeighbourRequest {
  /// Stores the link of the character with the character `inviter`, which invited it: both rows
  /// or none, each home holding at most `limit` neighbours, after the row locks of both
  /// characters, the lower id first. Only the accepter's epoch is tested. A row that exists
  /// already is kept and counts as made. Answered `NeighbourAccepted`, `NeighbourListFull` or
  /// `NeighbourGone`.
  AcceptNeighbour(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    inviter: CharacterId,
    limit: Int,
  )
  /// Deletes both rows of the link with `neighbour`, after the same locks. Answered
  /// `NeighbourEvicted`, also when no row was there.
  EvictNeighbour(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    neighbour: CharacterId,
  )
  /// Sets the level the character's own home gives `neighbour`. Answered `NeighbourLevelSet`,
  /// or `NeighbourMissing` when the home holds no row of it.
  SetNeighbourLevel(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    neighbour: CharacterId,
    level: NeighbourLevel,
  )
}

/// One neighbour of a character: what the character table keeps of the neighbour, and the level
/// the character's own home gives it.
pub type HeldNeighbour {
  HeldNeighbour(card: CharacterInfo, level: NeighbourLevel)
}

/// What the store answers a `NeighbourRequest`.
pub type NeighbourAnswer {
  /// Both rows are stored: `neighbour` is the inviter as the accepter's home holds it, and
  /// `their_level` the level the inviter's home gives the accepter.
  NeighbourAccepted(neighbour: HeldNeighbour, their_level: NeighbourLevel)
  /// The home of this side holds `limit` neighbours, so nothing was stored.
  NeighbourListFull(role: AcceptRole)
  /// The inviter's character, or a home of one of the two, is gone: nothing was stored.
  NeighbourGone
  NeighbourEvicted
  NeighbourLevelSet
  NeighbourMissing
  /// A later login holds the character: nothing was changed.
  NeighbourNotHeld
}

/// What a character info lookup asks the store.
pub type InfoRequest {
  /// The name, faction, class, path, level and last save of the character with this id, whoever
  /// holds it: a read by primary key that changes nothing (the character's `session_epoch` stays the
  /// one its login was told). A deleted character has no row. Answered by `ForInfo`.
  ReadInfo(character_id: CharacterId)
}

/// What the store holds of a character that a lookup of it answers, as the character table
/// keeps it: `faction_id` is the stored Faction2 id, `class_id` and `path` the client's own
/// numbers, as for the character list.
pub type CharacterInfo {
  CharacterInfo(
    character_id: CharacterId,
    name: String,
    faction_id: Int,
    class_id: ClassId,
    path: Int,
    level: Int,
    /// The time of the character's last save in Unix milliseconds: every save of its place
    /// sets it, so it is when a character not in the world was last there.
    last_saved_ms: Int,
  )
}

/// What the store answers a `ReadInfo`.
pub type InfoAnswer {
  /// The character's row.
  InfoFound(info: CharacterInfo)
  /// No row has the id: a character that was never made, or one that was deleted.
  InfoNotFound
}

/// What the player's tradeskills ask the store.
pub type TradeskillsRequest {
  /// Stores the character's tradeskill entries `changes` (an entry is one `character_tradeskill`
  /// row, written whole): one statement, in the transaction that holds the character's row lock,
  /// that changes the rows, all or none, only while the character's `session_epoch` is still
  /// `session_epoch`, the one the login was told. An entry the row already holds changes
  /// nothing, so a retry is safe. Answered by `ForTradeskills`.
  SaveTradeskills(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    changes: List(HeldTradeskill),
  )
}

/// What a character's talent picks ask the store. Each request is one transaction that holds
/// the character's row lock and changes something only while the character's `session_epoch` is
/// still `session_epoch`, the one the login was told. Answered by `ForTalents`.
pub type TalentsRequest {
  /// Stores one pick; a tier that holds a pick is left as it is.
  PickTalent(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    pick: HeldTalent,
  )
  /// Removes the picks of the tradeskill and takes the price, both or neither: only while the
  /// stored picks of the tradeskill are exactly `picks` and the character holds exactly
  /// `price.held` of its currency.
  ResetTalents(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    tradeskill_id: Int,
    picks: List(HeldTalent),
    price: CurrencyChange,
  )
}

/// What a grid or a circuit craft asks the store. Each request is one transaction that takes the character's
/// row lock first and changes everything it names or nothing: only while the character's
/// `session_epoch` is still `session_epoch`, the one the login was told, and only while every row
/// it names is as it is held. A request about a craft names its `craft_id` and the additive count
/// it was decided on, so one that comes late changes nothing on a later craft, and one that is
/// repeated changes nothing the second time. Answered by `ForGridCraft`.
pub type GridCraftRequest {
  /// The materials `taken` and `satchel_out` leave as `CraftItem` takes them, and the character holds
  /// a new craft of the recipe with the marker at the origin. `experience` is what the active
  /// tradeskill `tradeskill_id` holds, which the start leaves as it is. Answered by
  /// `CraftStarted`, and by `CraftRefused` with `character_current_craft_pkey` when the character
  /// holds a craft already.
  StartCraft(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    tradeskill_id: Int,
    experience: Int,
    tradeskill_schematic2_id: Int,
    craft_count: Int,
    socket_groups: Int,
    taken: List(SoldStack),
    satchel_out: List(MaterialChange),
  )
  /// The character's credits go from `credits_held` to `credits_after`, the marker of the craft
  /// lies at `marker` and its additive count goes up by one. Answered by `AdditiveAdded`.
  AddAdditive(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    craft_id: Int,
    additive_count: Int,
    credits_held: Int,
    credits_after: Int,
    marker: GridPoint,
  )
  /// The craft goes, and `placed`, `satchel_in` and the experience come as `CraftItem` gives
  /// them. The start took the materials, so a finish takes nothing: every change of
  /// `satchel_in` holds more after than before, and one that does not is a bug of the server's
  /// that crashes the worker before it writes. Each centre of `centres` is stored unless the
  /// character holds one for its variant already, and the recipe `found`, when there is one, is
  /// learned. Answered by `CraftFinished`.
  FinishCraft(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    craft_id: Int,
    additive_count: Int,
    tradeskill_id: Int,
    experience: Int,
    experience_after: Int,
    satchel_in: List(MaterialChange),
    placed: List(Placed),
    centres: List(HiddenCentre),
    found: Option(Int),
  )
  /// The end of a circuit craft: the craft `craft_id` goes, the credits go from `credits_held`
  /// to `credits_after`, the power core leaves as `taken` (bags, bank or realm bank) or
  /// `satchel` says, and `placed`, the item or the scrap, and the experience come as
  /// `CraftItem` gives them. Answered by `CraftFinished`.
  FinishCircuit(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    craft_id: Int,
    credits_held: Int,
    credits_after: Int,
    tradeskill_id: Int,
    experience: Int,
    experience_after: Int,
    taken: List(SoldStack),
    satchel: List(MaterialChange),
    placed: List(Placed),
  )
  /// The craft goes and nothing comes back. Answered by `CraftAbandoned`.
  AbandonCraft(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    craft_id: Int,
    additive_count: Int,
  )
}

/// What the player's achievements ask the store.
pub type AchievementsRequest {
  /// Stores the character's achievement entries `changes` (an entry is one
  /// `character_achievement` row, written whole): one statement, in the transaction that holds
  /// the character's row lock, that changes the rows, all or none, only while the character's
  /// `session_epoch` is still `session_epoch`, the one the login was told. An entry the row
  /// already holds changes nothing, so a retry is safe, and an entry that is not complete
  /// changes no complete row. Answered by `ForAchievements`.
  SaveAchievements(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    changes: List(HeldAchievement),
  )
}

/// What the player's path missions ask the store.
pub type PathMissionsRequest {
  /// Stores the character's path mission rows `missions` (each written whole) and its experience
  /// on each path as `path_experience` says: one statement, in the transaction that holds the
  /// character's row lock, that changes both, all or none, only while the character's
  /// `session_epoch` is still `session_epoch`, the one the login was told. A row and a total the
  /// store already holds change nothing, so a retry is safe. Answered by `ForPathMissions`.
  SavePathMissions(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    missions: List(HeldPathMission),
    path_experience: PathExperience,
  )
  /// Gives the character the item of the PathReward row `path_reward_id`.
  ClaimPathReward(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    path_reward_id: Int,
    placed: Placed,
  )
}

/// What the player's owned titles ask the store.
pub type TitlesRequest {
  /// Stores that the character owns the CharacterTitle id `title_id`: one statement, in the
  /// transaction that holds the character's row lock, that adds the row only while the
  /// character's `session_epoch` is still `session_epoch`, the one the login was told. A title
  /// the character already owns changes nothing, a revoked one stays revoked, so a retry is
  /// safe. The row holds `received_unix_seconds`, the moment the character received the title.
  /// Answered by `ForTitles`.
  SaveTitle(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    title_id: Int,
    received_unix_seconds: Int,
  )
  /// Takes back the CharacterTitle id `title_id` the character owns: one statement, in the
  /// transaction that holds the character's row lock, that sets the row's `revoked` only while
  /// the character's `session_epoch` is still `session_epoch`. A row that is revoked already
  /// changes nothing, so a retry is safe. Answered by `ForTitles`: `TitleSaved` for a row now
  /// revoked, `TitleAlreadyStored` for one that was, `TitleNotOwned` for none.
  RevokeTitle(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    title_id: Int,
  )
  /// Stores the CharacterTitle id `title_id` (0 for none) as the title the character shows: one
  /// statement, in the transaction that holds the character's row lock, that sets the character's
  /// `shown_title_id` only while its `session_epoch` is still `session_epoch`. The owned set is not
  /// read: the rule decides that a title may be shown. Answered by `ForTitles`, never with
  /// `TitleAlreadyStored`.
  SaveShownTitle(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    title_id: Int,
  )
}

/// One costume as the character_costume table keeps it: its index, 0 to 11, the mask of the
/// shown slots (bit n for slot n) and the Item2 id of each of the seven pieces in the client's
/// slot order (chest, legs, head, shoulder, feet, hands, weapon; `opcode.0xd8`), 0 for none.
/// `dyes` holds the seven pieces' packed dyes in the same order (`0x14073f5c0`), 0 for none.
pub type HeldCostume {
  HeldCostume(index: Int, shown_slots: Int, pieces: List(Int), dyes: List(Int))
}

/// What a save of a costume pays for its dyes, or a new look bought at a stylist: a change of the
/// character's credits, or of the account's total of an account currency (the Service Token),
/// each fenced by the amount held.
pub type Payment {
  PaidInCredits(change: CurrencyChange)
  PaidInTokens(change: CurrencyChange)
}

/// What pays, as save_costume.sql and save_look.sql read it: 0 nothing, 1 the character's
/// currency, 2 the account's, with the change of the amount.
pub fn payment_columns(paid paid: Option(Payment)) -> #(Int, CurrencyChange) {
  case paid {
    None -> #(0, CurrencyChange(0, 0, 0))
    Some(PaidInCredits(change:)) -> #(1, change)
    Some(PaidInTokens(change:)) -> #(2, change)
  }
}

/// What the store keeps of a character's costumes: the Item2 ids of the looks its account has
/// unlocked, the costumes the character saved and the index of the one it wears.
pub type HeldWardrobe {
  HeldWardrobe(looks: List(Int), costumes: List(HeldCostume), worn: Option(Int))
}

/// The wardrobe of a character with nothing stored.
pub const no_wardrobe = HeldWardrobe(looks: [], costumes: [], worn: None)

/// What the player's costumes ask the store. Each is written in one transaction that holds the
/// character's row lock, only while the character's `session_epoch` is still `session_epoch`, and
/// is answered by `ForCostumes`.
pub type CostumeRequest {
  /// Stores that the account unlocked the look of `item`, sets the bits `flags_set` in the
  /// item's flags and takes the credits of `paid`: only while the character holds that item at
  /// its place and exactly the credits `paid` names.
  UnlockLook(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    item: HeldItem,
    flags_set: Int,
    paid: Option(CurrencyChange),
  )
  /// Takes the look of the Item2 id out of the account's.
  ForgetLook(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    item2_id: Int,
  )
  /// Stores the costume at its index of the character's and takes what `paid` names, only while
  /// exactly that much is held.
  SaveCostume(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    costume: HeldCostume,
    paid: Option(Payment),
  )
  /// Stores the index of the costume the character wears, `None` for none.
  WearCostume(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    index: Option(Int),
  )
}

/// What the store answers a `CostumeRequest`.
pub type CostumesAnswer {
  /// The change is stored.
  CostumeSaved
  /// Nothing was stored: a later login raised the character's `session_epoch` past the
  /// request's, or what the change takes is not held as the request says.
  CostumeNotSaved
  /// The database refused the change for the check constraint or unique key of this name, so
  /// nothing was stored.
  CostumeRefused(constraint: String)
}

/// The other race or sex a character takes at a stylist.
pub type NewBody {
  NewBody(race_id: RaceId, sex: Int)
}

/// What a look bought at a stylist asks the store. It is written by one statement in a
/// transaction that holds the character's row lock, and is answered by `ForStylist`.
pub type StylistRequest {
  /// Stores `look` and `bones` as the character's, with the race and sex of `new_body` when
  /// there is one, and takes `paid`: only while the character's `session_epoch` is still
  /// `session_epoch` and it holds exactly the amount `paid` names.
  SaveNewLook(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    new_body: Option(NewBody),
    look: List(LookEntry),
    bones: List(Int),
    paid: Option(Payment),
  )
}

/// What the store answers a `StylistRequest`.
pub type StylistAnswer {
  /// The look and the bones are stored and the price is paid.
  NewLookSaved
  /// Nothing was stored: a later login raised the character's `session_epoch` past the
  /// request's, or what pays is not held as the request says.
  NewLookNotSaved
  /// The database refused the change for the check constraint or unique key of this name, so
  /// nothing was stored.
  NewLookRefused(constraint: String)
}

/// What the player's bind point asks the store.
pub type BindRequest {
  /// Stores that the character holds the BindPoint id `bind_point_id` as its bind point: one
  /// statement, in the transaction that holds the character's row lock, that changes the row
  /// only while the character's `session_epoch` is still `session_epoch`, the one the login
  /// was told, and only when `save_sequence` is above the one stored (save_bind_point.sql). A
  /// second bind overwrites the first. Answered by `ForBind`.
  SaveBindPoint(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    save_sequence: Int,
    bind_point_id: Int,
  )
}

/// What the player's learned crafting recipes ask the store.
pub type SchematicsRequest {
  /// Stores that the character has learned the recipes `tradeskill_schematic2_ids`
  /// (TradeskillSchematic2 ids): one statement, in the transaction that holds the character's
  /// row lock, that changes the rows only while the character's `session_epoch` is still
  /// `session_epoch`, the one the login was told. Storing a recipe the character holds
  /// changes nothing, so a retry is safe. Answered by `ForSchematics`.
  LearnSchematic(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    tradeskill_schematic2_ids: List(Int),
  )
}

/// One entry of the account's inventory (`account.account_item`): the id the client is sent
/// for it and the AccountItem id it holds.
pub type HeldAccountItem {
  HeldAccountItem(entry_id: Int, account_item_id: Int)
}

/// One entitlement the account has a stored count of (`account.account_entitlement`). The
/// counts the server gives every account are not stored
/// (genesis_prime/shared/player/account_entitlement).
pub type HeldAccountEntitlement {
  HeldAccountEntitlement(entitlement_id: Int, count: Int)
}

/// What the account inventory asks the store.
pub type AccountItemsRequest {
  /// The account's entry `entry_id` taken, all or none, in one transaction that holds the
  /// character's row lock and then the account's: only while the login is the character's
  /// current one, the account holds the entry and each stack of `grant` is raised from what the
  /// request holds, the entry is deleted (kept when `keeps_entry`) and `grant` given. Answered
  /// by `AccountItemTaken`, `AccountItemGone` when the account no longer holds the entry
  /// (nothing is changed) and `AccountItemNotSaved` when the login is no longer current or a
  /// row was not as held.
  TakeAccountItem(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    entry_id: Int,
    keeps_entry: Bool,
    grant: AccountItemGrant,
  )
  /// A new entry of `account_item_id` in the account's inventory. Answered by
  /// `AccountItemAdded`.
  AddAccountItem(account_id: AccountId, account_item_id: Int)
  /// A purchase of the item store, in one transaction that holds the character's row lock and
  /// then the account's: only while the login is the character's current one and the account
  /// holds `price` of the currency, the price is taken, one entry is added for each of
  /// `account_item_ids` and the purchase is recorded. Answered by `OfferBought`,
  /// `OfferTooDear` (nothing is changed), `AccountItemNotSaved` when the login is no longer
  /// current and `AccountItemSaveRefused` when a constraint refused a row.
  BuyOffer(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    offer_id: Int,
    offer_name: String,
    account_currency_type_id: Int,
    price: Int,
    account_item_ids: List(Int),
  )
  /// The account's newest 100 purchases. Answered by `PurchasesListed`.
  ListPurchases(account_id: AccountId)
}

/// One purchase of the item store as the store holds it, with the FILETIME it was made.
pub type HeldPurchase {
  HeldPurchase(
    purchase_id: Int,
    offer_name: String,
    account_currency_type_id: Int,
    price: Int,
    purchased_at_filetime: Int,
  )
}

/// What a take gives.
pub type AccountItemGrant {
  /// Items put into the character's bags, as `BuyFromVendor` puts them.
  GrantedItem(placed: Placed)
  /// An amount (not a total) added to the account's currency.
  GrantedCurrency(account_currency_type_id: Int, amount: Int)
  /// An amount (not a total) added to the account's stored count of an entitlement, only while
  /// the stored count after it is at most `most_stored`.
  GrantedEntitlement(entitlement_id: Int, count: Int, most_stored: Int)
}

/// What the store answers the account inventory.
pub type AccountItemsAnswer {
  /// The take is saved: `made` the new stacks, each with the guid the database gave it, and
  /// `total` what the account holds of the granted currency, or has stored of the granted
  /// entitlement, after it (`None` for items).
  AccountItemTaken(made: List(HeldItem), total: Option(Int))
  /// The account no longer holds the entry: nothing was changed, and `total` is what the
  /// account holds of the currency, or has stored of the entitlement, the take would have added
  /// to (`None` for items).
  AccountItemGone(total: Option(Int))
  /// The entitlement would pass the request's `most_stored`: nothing was changed, and `stored`
  /// is the account's stored count.
  AccountItemOverCap(stored: Int)
  /// Nothing was saved: a later login raised the character's `session_epoch`, a row was not as
  /// the request held it, or the account has no such character.
  AccountItemNotSaved
  /// The database refused the take under `constraint`; nothing was saved.
  AccountItemSaveRefused(constraint: String)
  /// The entry is added. `account_currencies` is every total the account holds.
  AccountItemAdded(
    held: HeldAccountItem,
    account_currencies: List(HeldAccountCurrency),
  )
  /// The purchase is saved: the entries it added, and every total the account holds after it.
  OfferBought(
    entries: List(HeldAccountItem),
    account_currencies: List(HeldAccountCurrency),
  )
  /// The account holds less than the price: nothing was changed, and `account_currencies` is
  /// every total it holds.
  OfferTooDear(account_currencies: List(HeldAccountCurrency))
  /// The account's purchases, the newest first.
  PurchasesListed(purchases: List(HeldPurchase))
}

/// What the player's unlocked flight path nodes ask the store.
pub type TaxiNodesRequest {
  /// Stores that the character has unlocked the flight path node `taxi_node_id` (a TaxiNode
  /// id, 1 to 16383, the 14 bits the client's 0x186 reads): one statement, in the transaction
  /// that holds the character's row lock, that changes the rows only while the character's
  /// `session_epoch` is still `session_epoch`, the one the login was told. Storing a node the
  /// character holds changes nothing, so a retry is safe. Answered by `ForTaxiNodes`.
  SaveTaxiNode(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    taxi_node_id: Int,
  )
}

/// What world entry asks the store.
pub type WorldRequest {
  /// The account's character with this id, with its saved place, taken by this
  /// login: the character's `session_epoch` is raised by one in the same
  /// statement and returned. The account's id is in the statement, so no other
  /// account's character is taken. The same transaction deletes the character's
  /// items whose `expires_at_unix_ms` is `now_unix_ms` or earlier before it reads
  /// them, so an item that ran out while its owner was away is not in the answer.
  LoadCharacter(
    account_id: AccountId,
    character_id: CharacterId,
    now_unix_ms: Int,
  )
  /// Stores the charges of the character's items that hold none (`CharacterLoaded.unset`):
  /// each `fills` entry is an item's guid and the charges to give it, and the statement
  /// (fill_character_item_charges.sql) changes rows, all or none, only while the character's
  /// `session_epoch` is still `session_epoch`, the one the load told, and only while every
  /// row named is the character's and still unset, so a replay changes nothing. Answered
  /// `ChargesFilled`.
  FillCharges(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    fills: List(ItemFill),
  )
}

/// The charges to store for one unset item.
pub type ItemFill {
  ItemFill(item_guid: Int, charges: Int)
}

/// What the player's movement asks the store.
pub type MoveRequest {
  /// Saves where the character stands, only while its `session_epoch` is still
  /// `session_epoch`, the one the login that saves was told when it loaded the
  /// character, and only when `save_sequence` is above the last one stored for
  /// that login. A login numbers its saves from 1, in the order it asks them,
  /// so a save that reaches the database after a newer one of its own changes
  /// nothing. The account's id is in the statement, as for a load. The
  /// character's `health` is written by the same statement: `Some` the health
  /// the player has, 0 while it is dead, and `None` when there is none to keep,
  /// which leaves nothing saved, so the next entry is alive at full health. A
  /// health the table refuses, below 0, is `HealthRefused`. The character's
  /// `experience` and the `level` it makes are written by the same statement, so
  /// the two stand together after a camp and a new login; an experience the
  /// table refuses, below 0, is `ExperienceRefused`. The character's quest log,
  /// `quests`, is the whole log: the same statement writes the rows
  /// that changed and deletes the rows it no longer holds, both under the same
  /// fence, so a refused save changes no quest row. A row a check of the
  /// character_quest table refuses is `QuestLogRefused`, which no log the rule
  /// keeps breaks. The character's `action_sets` are the slots of the bars it has
  /// saved, the tiers it holds above tier 1 and the AMPs it holds: the statement
  /// writes the slots that changed and no other, under the same fence, and none
  /// for an empty record; the tiers and the AMPs are the whole lists, so the
  /// statement also deletes the rows it leaves out. A slot, tier or AMP a check of
  /// the character_action_slot, character_ability_tier or character_action_amp
  /// table refuses, or an ability twice in one set, is `ActionSetRefused`, which
  /// nothing the rule keeps breaks. The character's `rest_experience` is the rested pool,
  /// written by the same statement, and `saved_at_unix_ms` is the time of the save in
  /// Unix milliseconds (the saving connection's recorded clock, never the database's),
  /// which the load answers back and the next entry counts its time away from. The
  /// character's `path_experience` is its experience on each path, written by the same
  /// statement under the same fence; a value the table refuses, below 0 or above
  /// 2,147,483,647, is `PlaceRefused` with the check's name, and nothing of the save is
  /// written. A total below the stored one leaves the stored one: `SavePathMissions` writes
  /// the totals too, and a place save made before it may arrive after it. `wear` is the points
  /// of durability lost of each item worn or in the bags that holds durability: the same
  /// statement writes the rows that differ, under the same fence, and touches no item at
  /// another location.
  SavePlace(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    save_sequence: Int,
    saved_at_unix_ms: Int,
    place: Place,
    /// The place the player left for a plot, written beside `place` and never alone.
    return_place: Option(Place),
    /// The instance of the dungeon copy `place` lies in, `None` for any other place.
    copy: Option(Int),
    health: Option(Int),
    experience: Int,
    rest_experience: Int,
    path_experience: PathExperience,
    level: Int,
    quests: List(QuestRow),
    action_sets: ActionSets,
    daily_login: HeldDailyLogin,
    wear: List(DurabilityChange),
  )
}

/// The location of the bags' items.
pub const inventory_location = 1

/// Bit 3 of an item's flags byte: no refund (`opcode.0x567`).
pub const no_refund_bit = 8

/// The location of the account's realm bank, one bank for every character of the account: a
/// statement holds its rows as the character's only while it runs.
pub const realm_bank_location = 10

/// A place in the character's held items: the client's location (0 equipped, 1
/// inventory, 2 bank, 10 the account's realm bank) and the slot in it, as `HeldItem` keeps
/// them.
pub type ItemPlace {
  ItemPlace(location: Int, bag_index: Int)
}

/// One item's move: the item `item_guid`, held at `from`, goes to `to`, and the bits
/// `flags_set` are set in its flags byte (0 sets none; a move never clears a bit). The row is
/// given `durability_lost`, the loss the character holds, which a death since the last place
/// save has raised above the row's. A swap is two moves, each item to the other's place.
pub type ItemMove {
  ItemMove(
    item_guid: Int,
    from: ItemPlace,
    to: ItemPlace,
    flags_set: Int,
    durability_lost: Int,
  )
}

/// What the player's items ask the store. Each request changes the character's
/// item rows in one statement, only while the character's `session_epoch` is
/// still `session_epoch`, the one the login that asks was told when it loaded the
/// character, and only when each row it names is as the request holds it (its
/// guid, place, count and, for a spend or a delete, charges). The account's id is in the
/// statement, as for a load.
pub type ItemsRequest {
  /// Moves each side's given stacks and credits to the other, all or none, in one transaction
  /// (swap_trade.sql): only while both logins hold their characters, both purses hold exactly
  /// `credits_held`, each stack is as `item` holds it, and no purse that gets credits passes its
  /// `most_credits`. The stacks keep their guids and lose their refunds, and none are merged.
  /// `ItemsSaved` or `ItemsNotSaved`. An asker that gets neither must not ask again: credits may
  /// have come back to the same amounts, and the same swap would pass a second time.
  SwapTrade(swap: TradeSwap)
  /// Deletes the character's rented mounts whose time ended at `ended_by_unix_ms` or earlier
  /// (end_character_rentals.sql), only while the login that asks holds the character:
  /// `ItemsSaved` or `ItemsNotSaved`. Asked again it deletes nothing more.
  EndRentals(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    ended_by_unix_ms: Int,
  )
  /// Moves the character's items, all or none, only when each item is at the
  /// place its move leaves, and sets each move's `flags_set` bits in its item's flags byte in
  /// the same statement. The statement is one UPDATE under the character_item table's
  /// deferrable unique key, so the moves of a swap pass it together. An item of the realm bank
  /// is named as one of the character's, at location 10; so it is for a split, a merge and a
  /// delete.
  MoveItems(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    moves: List(ItemMove),
  )
  /// Takes `count` off the stack `source` and makes a new stack of them at `to`,
  /// which holds no item: one statement that lowers the source's count and
  /// inserts the new row, answered by `ItemMade` with the new row's guid.
  SplitItem(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    source: HeldItem,
    count: Int,
    to: ItemPlace,
  )
  /// Puts `count` of the stack `source` onto the stack `target`, of the same
  /// Item2: one statement that adds them to the target and takes them off the
  /// source, deleting the source when none are left.
  MergeItems(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    source: HeldItem,
    target: HeldItem,
    count: Int,
  )
  /// Moves `count` of the stack `item` into the supply satchel, all or none: one statement that
  /// lowers the stack's count by `count` (deleting the row when none is left) while the row is
  /// held as `item` holds it, and sets the material of `material` to its `after` while the
  /// satchel holds its `held`. Answered by `ItemsSaved`.
  MoveToSatchel(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    item: HeldItem,
    count: Int,
    material: MaterialChange,
  )
  /// Moves material out of the supply satchel into the bags, all or none: one statement that sets
  /// the material of `material` to its `after` while the satchel holds its `held`, raises each
  /// stack of `grow` and makes a stack of the Item2 `item2_id` for each of `make`. Answered by
  /// `Bought` with `amount` the satchel's count of the material after the move, and the rows made.
  MoveFromSatchel(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    material: MaterialChange,
    item2_id: Item2Id,
    grow: List(StackGrowth),
    make: List(NewStack),
  )
  /// Repairs items for `cost` of the currency `currency_type_id`, all or none: one statement
  /// that takes the cost while the purse holds `held` and sets each item of `repaired`, worn or
  /// in the bags, to its `lost`, whatever loss its row holds, since the row may still wait for
  /// a place save. Answered by `ItemsSaved`.
  RepairItems(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    currency_type_id: Int,
    held: Int,
    cost: Int,
    repaired: List(DurabilityChange),
  )
  /// Looted credits of a character whose guild taxes them: the purse goes from `held` to
  /// `after`, less the tax of the sum between (`guild_change.taxed`), which goes to the bank of
  /// `guild`, both or neither, in one transaction. Under the guild's row it reads the flag and
  /// the membership: with either gone, or a bank that cannot hold the tax, the purse gets all.
  /// Answered by `CurrencySet` with the credits the purse holds after, or `ItemsNotSaved` as
  /// `SetCurrency` is.
  TakeTaxedCredits(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    held: Int,
    after: Int,
    guild: GuildId,
  )
  /// Changes the rune slots of the item `item`, all or none, in one statement: a rune put
  /// in, or a slot added, emptied or rerolled. Each stack of `taken` is lowered by its
  /// `sold_count` and deleted when that empties it, the bits `flags_set` are set in the
  /// item's flags byte, its slots are stored as `runes`, `paid` leaves its currency at
  /// `after` and `made`, the rune that comes out of a slot, is a new item; only while the
  /// item is at its location with the slot word and runes `item` holds, each stack is held
  /// as `taken` names it and the currency as `paid` does. Answered by `ItemsSaved`, or with
  /// a `made` by `ItemMade`, the new item's guid.
  ChangeItemRunes(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    item: HeldItem,
    flags_set: Int,
    runes: ItemRunes,
    taken: List(SoldStack),
    paid: Option(CurrencyChange),
    made: Option(Returned),
  )
  /// Destroys the whole stack `item`: one statement that deletes its row while it holds
  /// `item`'s count and charges. The last charge or the last of a stack a use spends is
  /// this request too, with what the use `gives` (`item_gives.nothing` for a delete of any
  /// other kind): the transaction stores it only when the row was deleted.
  DeleteItem(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    item: HeldItem,
    gives: ItemGives,
  )
  /// Lowers the stack `item` to `stack_count` and its charges to `charges`, the spend of
  /// one use (genesis_prime/shared/item/item_charge): one statement that changes the row only
  /// while it is held as `item` holds it, answered by `ItemsSaved`. A use that takes the
  /// last charge or the last of a stack is `DeleteItem`. The transaction stores what the use
  /// `gives` only when the row was lowered, so the spend and what it gives are saved together
  /// or not at all; a recipe already stored is kept.
  SpendItem(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    item: HeldItem,
    stack_count: Int,
    charges: Int,
    gives: ItemGives,
  )
  /// A purchase from a vendor, all or none, only while the character holds exactly
  /// `held` of the currency `currency_type_id` (the total the connection holds; a missing
  /// row reads as 0) and at least `cost`: one statement that takes `cost` off that
  /// currency, raises each stack of `grow` from its `held_count` to its `new_count`, and
  /// inserts a stack of the Item2 `item2_id` for each of `make`, and sets each material of
  /// `satchel` to its `after` only while the satchel holds its `held`. Answered by `Bought` with
  /// the amount of that currency left and the rows made. `reuse_item_guid` is the id the
  /// made stack takes, the one a bought back item was sold under; `None` gives a new id.
  BuyFromVendor(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    currency_type_id: Int,
    held: Int,
    cost: Int,
    grow: List(StackGrowth),
    make: List(NewStack),
    satchel: List(MaterialChange),
    item2_id: Item2Id,
    reuse_item_guid: Option(Int),
  )
  /// A sale to a vendor, all or none, only while the character holds exactly `held` of
  /// the currency `currency_type_id` (the total the connection holds; a missing row
  /// reads as 0) and each stack of `sold` is held with its `held_count` at its
  /// `location`: one statement that sets that currency to `after` (making its row when
  /// none is held), deletes each stack sold whole and lowers each stack sold in part.
  /// Answered by `Sold` with the amount held after and the word of each stack sold.
  SellToVendor(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    currency_type_id: Int,
    held: Int,
    after: Int,
    sold: List(SoldStack),
  )
  /// A currency set to a total, for a development command (genesis_prime/character/chat/dev_command):
  /// one statement that sets the currency `currency_type_id` to `after` (making its row when
  /// none is held, and lowering the total when `after` is below it), only while the character
  /// holds exactly `held` of it (the total the connection holds; a missing row reads as 0).
  /// Answered by `CurrencySet` with the amount held after.
  SetCurrency(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    currency_type_id: Int,
    held: Int,
    after: Int,
  )
  /// An account currency set to a total, for a development command: one statement that sets
  /// the account's total of `account_currency_type_id` to `after` (making its row when none is
  /// held, and lowering the total when `after` is below it), only while the account holds
  /// exactly `held` of it (the total the connection holds; a missing row reads as 0) and the
  /// login is the character's current one. Answered by `CurrencySet` with the total held after.
  SetAccountCurrency(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    account_currency_type_id: Int,
    held: Int,
    after: Int,
  )
  /// A path unlocked and paid for, all or none, in one statement: the account's total of
  /// `account_currency_type_id` is lowered from `held` to `after` (never below 0) and the
  /// character's unlocked paths are changed from `held_paths` to `paths_after`. It changes
  /// nothing and answers `ItemsNotSaved` unless the login is the character's current one, the
  /// character holds exactly `held_paths`, the account holds exactly `held` of the currency
  /// (a missing row reads as 0, which no cost can be paid from) and `after` is not below 0; a
  /// value the character table's checks refuse (a mask outside 0 to 15, or one that leaves out
  /// the active path's bit) is answered by `SaveRefused` with the check's name and changes
  /// nothing. Answered by `CurrencySet` with the total held after.
  UnlockPath(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    held_paths: Int,
    paths_after: Int,
    account_currency_type_id: Int,
    held: Int,
    after: Int,
  )
  /// The active path changed, for the account's character (the path window's change): the
  /// character's path is set from `held_path` to `path_after` and the time of its last change
  /// from `held_changed_at` (`None`: never changed) to `changed_at_after`, in Unix milliseconds,
  /// and for a `fee` above 0 the account's total of `account_currency_type_id` is lowered from
  /// `held` to `after`, all or none. It changes nothing and answers `ItemsNotSaved` unless the
  /// login is the character's current one, the character holds exactly `held_path`,
  /// `unlocked_paths` and `held_changed_at` and, for a fee, the account holds exactly `held` of
  /// the currency (a missing row reads as 0) and `after` is `held - fee` and not below 0; a
  /// free change (a `fee` of 0) reads and changes no account row. A value the character table's
  /// checks refuse (a mask without the new path's bit, a negative time) is answered by
  /// `SaveRefused` with the check's name and changes nothing. Answered by `CurrencySet` with
  /// the total held after for a paid change, and by `ItemsSaved` for a free one.
  ChangePath(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    held_path: Int,
    path_after: Int,
    unlocked_paths: Int,
    held_changed_at: Option(Int),
    changed_at_after: Int,
    account_currency_type_id: Int,
    fee: Int,
    held: Int,
    after: Int,
  )
  /// A quest turned in, all or none: the place, experience, rested pool, path experience,
  /// level, quest rows, action sets and wear saved as `SavePlace` saves them (the quest log
  /// then holds the quest Completed, and
  /// the action sets are the whole held list, as a place save's), and then
  /// the credits set to `credits_after` only while the character holds exactly
  /// `credits_held` of them (a missing row reads as 0) and each stack of `placed` raised and
  /// made as `BuyFromVendor` does it, in one transaction, with each currency of `currencies`
  /// set to its `after` only while the character holds exactly its `held` (as `SetCurrency`
  /// does) and each standing of `reputations` set to its value (the totals after the
  /// turn-in's gains) and each account currency of `account_currencies` raised by its
  /// amount, once the save and the rewards have changed their rows, and each entry of
  /// `tradeskills` stored whole as `SaveTradeskills` stores it (a row that already holds it is
  /// left as it is), and each entry of
  /// `achievements` stored whole as `SaveAchievements` stores it (a row that already holds its
  /// words is left as it is), and the reward track's points set to `track_points.after` only
  /// while the stored points are `track_points.held.points` (a missing row reads as 0 points
  /// and nothing claimed; the claimed mask stored is kept), when there are some. Answered by
  /// `TurnedIn` with the credits held after, the rows made and the account totals after.
  TurnInQuest(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    save_sequence: Int,
    saved_at_unix_ms: Int,
    place: Place,
    return_place: Option(Place),
    copy: Option(Int),
    health: Option(Int),
    experience: Int,
    rest_experience: Int,
    path_experience: PathExperience,
    level: Int,
    quests: List(QuestRow),
    action_sets: ActionSets,
    credits_held: Int,
    credits_after: Int,
    currencies: List(CurrencyChange),
    placed: List(Placed),
    reputations: List(HeldReputation),
    account_currencies: List(AccountCurrencyChange),
    tradeskills: List(HeldTradeskill),
    achievements: List(HeldAchievement),
    track_points: Option(RewardTrackPoints),
    wear: List(DurabilityChange),
  )
  /// The daily login rewards claimed, all or none, in one transaction that holds the character's
  /// row lock: only while the login is the character's current one and the account's
  /// `claimed_through` is exactly `expected_claimed_through` (a missing row reads as 0), the
  /// account's daily login row is set to `daily_login`, each stack of `placed` is raised and
  /// made as `BuyFromVendor` does it, and each day of `held_days` adds an entry to the account
  /// inventory, the earliest day first. Answered by `DailyLoginClaimed` with the rows made and the row stored, by
  /// `DailyLoginAlreadyClaimed` with the stored row when another claim moved `claimed_through`
  /// first (nothing is changed), and by `ItemsNotSaved` when the login is no longer current.
  ClaimDailyLogin(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    expected_claimed_through: Int,
    daily_login: HeldDailyLogin,
    placed: List(Placed),
    held_days: List(HeldDailyDay),
  )
  /// A reward track milestone claimed, all or none, in one transaction that holds the character's
  /// row lock: only while the login is the character's current one and the track's
  /// `claimed_mask` is exactly `expected_claimed_mask` (a missing row reads as 0), the track's
  /// row is set to `row`, `reward` is given (items as `BuyFromVendor` puts them, or an entry of
  /// the account's inventory),
  /// and the character's credits are set to `credits_after` when they are held as
  /// `credits_held` (a claim that pays none sends both equal and writes no credits). Answered by
  /// `RewardTrackClaimed` with the rows made, the credits held after and the row stored, by
  /// `RewardTrackAlreadyClaimed` with the stored row when the login is current and the stored
  /// mask holds the bit `row` adds to `expected_claimed_mask` (nothing is changed), and by
  /// `ItemsNotSaved` when the login is no longer current, another milestone's bit moved the mask,
  /// or a stack or the credits were not as held.
  ClaimRewardTrack(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    expected_claimed_mask: Int,
    row: HeldRewardTrack,
    reward: TrackReward,
    credits_held: Int,
    credits_after: Int,
  )
  /// A loot bag opened or an item salvaged, all or none: only while the login is the character's
  /// current one and the row of `bag` is held as `bag` holds it (and each stack of `placed.grow`
  /// as its `held_count` holds it), the bag's row is deleted when `bag_after` is 0 or else set to
  /// the stack count `bag_after`, each stack of `placed.grow` is raised and each of `placed.make`
  /// inserted as `BuyFromVendor` does it. `placed` holds one entry for each kind of item given.
  /// A yield that joins the bag's own stack is folded into `bag_after` and is in no `grow`. With
  /// `satchel`, the satchel's count of its material is also set to `after`, only while it is held
  /// as `held` (no row is 0), in the same transaction. Answered by `StacksMade` with the stacks
  /// made (none when `placed` makes none), and `ItemsNotSaved` when the login is no longer
  /// current or a row was not as held.
  OpenBag(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    bag: HeldItem,
    bag_after: Int,
    placed: List(Placed),
    satchel: Option(MaterialChange),
  )
  /// A craft, all or none, in one statement: only while the login is the character's current
  /// one and every stack of `taken`, every satchel row of `satchel`, every stack to raise of
  /// `placed` and the experience of the tradeskill `tradeskill_id` are as they are held
  /// (`held_count`, `held`, `experience`), each stack of `taken` is lowered by its `sold_count`
  /// and deleted when that empties it, each satchel row is set to its `after` (a row that
  /// reaches 0 holds 0, as the move out of the satchel leaves it), the stacks of `placed` are
  /// raised and made as `BuyFromVendor` does it, and the tradeskill's experience is set to
  /// `experience_after`. `satchel` names a material once, and `placed` a stack to raise once:
  /// the amounts of one Item2 are summed before they are placed, as two raises of one stack
  /// lose one of them or refuse the save. Answered by `StacksMade` with the stacks made (none
  /// when `placed` makes none), and `ItemsNotSaved` when the login is no longer current or a
  /// row was not as held.
  CraftItem(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    tradeskill_id: Int,
    experience: Int,
    experience_after: Int,
    taken: List(SoldStack),
    satchel: List(MaterialChange),
    placed: List(Placed),
  )
  /// A costed AMP reset, both writes or neither, in one transaction that holds the character's
  /// row lock: the whole place save `place_save`, whose action sets already lack the AMPs the
  /// reset removes, and the character's credits set to `credits_after` only while they are held
  /// as `credits_held`. Answered by `CurrencySet` with the credits held after, and by
  /// `ItemsNotSaved` when the login is no longer current, the save's number is not above the
  /// stored one or the credits are held otherwise (nothing is changed).
  ResetAmps(place_save: MoveRequest, credits_held: Int, credits_after: Int)
  /// A resource conversion, all or none (convert_resource.sql): the stacks `taken`, the
  /// items `placed`, the supply satchel's counts and each currency and standing, each only
  /// while the holding is as the request holds it. `StacksMade` with the stacks it made, or
  /// `ItemsNotSaved` with nothing changed.
  ConvertResource(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    taken: List(SoldStack),
    satchel: List(MaterialChange),
    placed: List(Placed),
    currencies: List(CurrencyChange),
    account_currencies: List(AccountCurrencySpend),
    reputations: List(ReputationChange),
  )
}

/// The swap of an open trade (`SwapTrade`): the inviter's side and the invited's.
pub type TradeSwap {
  TradeSwap(inviter: TradeSide, invited: TradeSide)
}

/// One side of a swap, as its login holds it: the whole purse `credits_held`, what it gives of
/// it, the most it may hold after when it gets any, and the stacks it gives.
pub type TradeSide {
  TradeSide(
    account_id: AccountId,
    character_id: CharacterId,
    session_epoch: SessionEpoch,
    credits_held: Int,
    credits_given: Int,
    most_credits: Int,
    gives: List(GivenStack),
  )
}

/// A stack in the giver's inventory, and the inventory slot of the other side it goes to.
pub type GivenStack {
  GivenStack(item: HeldItem, to_index: Int)
}

/// The stacks that grow and the stacks that are made to hold one Item2 a request gives.
pub type Placed {
  Placed(item2_id: Item2Id, grow: List(StackGrowth), make: List(NewStack))
}

/// What a reward track milestone's claim gives.
pub type TrackReward {
  /// Items put into the character's bags.
  TrackItem(placed: Placed)
  /// An entry of the account's inventory.
  TrackAccountItem(account_item_id: Int)
}

/// A held stack a sale sells from: the item `item_guid`, at `location`, held with
/// `held_count`, has `sold_count` of its items sold; all of them when the two are equal.
pub type SoldStack {
  SoldStack(item_guid: Int, location: Int, held_count: Int, sold_count: Int)
}

/// A held stack that a purchase fills: the item `item_guid`, held with `held_count`,
/// holds `new_count` after the purchase.
pub type StackGrowth {
  StackGrowth(item_guid: Int, held_count: Int, new_count: Int)
}

/// A rune that comes out of a slot: the item it is made as.
pub type Returned {
  Returned(item2_id: Item2Id, stack: NewStack)
}

/// A stack a purchase or a reward makes, at a place that holds no item: the place, the
/// count and the words of the new row, whose Item2 is the request's.
pub type NewStack {
  NewStack(location: Int, bag_index: Int, stack_count: Int, words: ItemWords)
}

/// The words of a stack a sale sold, as the database held them: the random-stat word is what
/// the buyback entry carries to the client (`opcode.0xba.random_stats`).
pub type SoldWord {
  SoldWord(item_guid: Int, words: ItemWords)
}

/// What the STS login asks the store.
pub type LoginRequest {
  /// The account with this login name.
  FindAccount(login_name: String)
}

/// What character select asks the store.
pub type SelectRequest {
  /// The account's characters, in the order they were created.
  ListCharacters(account_id: AccountId)
  /// Makes the character for the account unless it already has
  /// `character_slots` characters, and stores its `starting_items` in the same
  /// transaction, so a refused create leaves no item. The name must be a full
  /// name by the client's text rule 0 and unique ignoring case, and the
  /// account's creates run one at a time, all held by the database. The character's
  /// first saved time is `saved_at_unix_ms`, in Unix milliseconds (the creating
  /// connection's recorded clock, never the database's), which a save writes the same
  /// way and the load answers back.
  CreateCharacter(
    account_id: AccountId,
    character: NewCharacter,
    character_slots: Int,
    saved_at_unix_ms: Int,
  )
  /// Deletes the account's character. The account's id is in the delete, so
  /// no other account's character can be touched.
  DeleteCharacter(account_id: AccountId, character_id: CharacterId)
  /// Gives the account's character the name and clears its rename mark, in
  /// one update, when the account has the character and it is marked. The name
  /// must be a full name by the client's text rule 0 and unique ignoring case,
  /// held by the database.
  RenameCharacter(
    account_id: AccountId,
    character_id: CharacterId,
    name: String,
  )
}

/// What the store answers: the failure every request shares, or the answer to
/// the group of the request asked, so a rule that asks one group takes only
/// that group's answers and names the other group once.
pub type Answer {
  /// The database could not be reached, or a read waited longer than its
  /// query's timeout for a connection (pog's query timeout bounds that wait,
  /// not the query's run). A list changed nothing, and a load raised the
  /// epoch at most once more than the asker learned, so asking again is safe;
  /// a save that did not run leaves the place saved before it. A
  /// create's statements run on the one connection its transaction holds and
  /// have no query timeout: the asker's deadline bounds them. A create ran in
  /// one transaction, which committed or did not, and the account's list on its
  /// next login shows which.
  Unavailable
  ForLogin(answer: FindAccountAnswer)
  ForSelect(answer: SelectAnswer)
  ForWorld(answer: WorldAnswer)
  ForMove(answer: MoveAnswer)
  ForItems(answer: ItemsAnswer)
  ForAccountItems(answer: AccountItemsAnswer)
  ForSchematics(answer: SchematicsAnswer)
  ForTaxiNodes(answer: TaxiNodesAnswer)
  ForTradeskills(answer: TradeskillsAnswer)
  ForTalents(answer: TalentsAnswer)
  ForGridCraft(answer: GridCraftAnswer)
  ForAchievements(answer: AchievementsAnswer)
  ForPathMissions(answer: PathMissionsAnswer)
  ForTitles(answer: TitlesAnswer)
  ForCostumes(answer: CostumesAnswer)
  ForStylist(answer: StylistAnswer)
  ForBind(answer: BindAnswer)
  ForFriendships(answer: FriendshipsAnswer)
  ForNeighbours(answer: NeighbourAnswer)
  ForAccountFriends(answer: AccountFriendsAnswer)
  ForMail(answer: MailAnswer)
  ForSupport(answer: SupportAnswer)
  ForKeySets(answer: KeySetsAnswer)
  ForOwnStatus(answer: OwnStatusAnswer)
  ForChat(answer: ChatAnswer)
  ForInfo(answer: InfoAnswer)
  ForResidence(answer: ResidenceAnswer)
  ForHomes(answer: HomeAnswer)
  ForDecor(answer: DecorAnswer)
  ForGuilds(answer: GuildsAnswer)
  ForMarket(answer: MarketAnswer)
  ForAuctionHouse(answer: AuctionAnswer)
}

/// The answer to an account's lookup, when this is one.
pub fn login_answer(answer answer: Answer) -> Result(FindAccountAnswer, Nil) {
  case answer {
    ForLogin(answer:) -> Ok(answer)
    _ -> Error(Nil)
  }
}

/// The answer to character select's ask, when this is one.
pub fn select_answer(answer answer: Answer) -> Result(SelectAnswer, Nil) {
  case answer {
    ForSelect(answer:) -> Ok(answer)
    _ -> Error(Nil)
  }
}

/// The answer to a world entry's ask, when this is one.
pub fn world_answer(answer answer: Answer) -> Result(WorldAnswer, Nil) {
  case answer {
    ForWorld(answer:) -> Ok(answer)
    _ -> Error(Nil)
  }
}

/// What the store answers a `MailRequest`.
pub type MailAnswer {
  /// The mail `mail_id` is stored with its goods, and the character's credits are `credits`.
  MailSent(mail_id: Int, credits: Int)
  /// The item is in the bags at the slot the request named.
  MailItemTaken
  /// The credits are in the purse, which holds `credits`.
  MailCreditsTaken(credits: Int)
  /// Nothing was changed: a later login raised the character's `session_epoch` past the
  /// request's, the account has no such character, or the purse, an item or a mail is not as the
  /// request names it.
  MailNotHeld
  /// The database refused the write for the constraint of this name
  /// (`character_mail_recipient_exists` when the recipient is gone), so nothing was stored.
  MailRefused(constraint: String)
  /// The cash on delivery is paid and the character's credits are `credits`. `seller_name` is
  /// whom the price went to, `None` when the seller was deleted and nothing was paid.
  MailPaid(credits: Int, seller_name: Option(String))
  /// The mail went back to the character named `sender_name`.
  MailReturned(sender_name: String)
  /// The items and the credits of the take of several mails are the character's, and its credits
  /// are `credits`.
  MailAllTaken(credits: Int)
  /// The answer to a settle. `mails` are the character's due mail that the request did not hold,
  /// ids ascending; `gone` are the ids it held that are no longer its due mail; `next_in_ms` is
  /// how long until the next mail is due or one to or from the character runs out, `None` when
  /// none will; `destroyed` are the guids of the items deleted with the mail that ran out.
  DueMail(
    mails: List(StoredMail),
    gone: List(Int),
    next_in_ms: Option(Int),
    destroyed: List(Int),
  )
  /// The answer to a mark: the ids of the character's due mail the request named, read now or
  /// before.
  MailMarked(mail_ids: List(Int))
  /// The answer to a delete: the ids the request named that the character held and the
  /// statement deleted.
  MailRemoved(mail_ids: List(Int))
}

/// What the store answers a `DecorRequest`.
pub type DecorAnswer {
  /// Everything the request named is stored; `added` are the new decor rows, in the request's
  /// order.
  DecorSaved(added: List(HeldDecor))
  /// Nothing was changed: a later login raised the character's `session_epoch` past the
  /// request's, or the residence, the purse, the item or a decor is not as the request names it.
  DecorNotSaved
  /// The database refused the write for the constraint of this name, so nothing was stored.
  DecorRefused(constraint: String)
}

/// The answer to a save of the player's own status.
pub type OwnStatusAnswer {
  OwnStatusSaved
  /// Another account holds the display name, without regard to case.
  DisplayNameTaken
  /// Another login holds the character, or it is not the account's: nothing changed.
  OwnStatusNotHeld
  OwnStatusRefused(constraint: String)
}

/// What the store answers a key bindings request.
pub type KeySetsAnswer {
  /// The bindings of a `LoadKeySet`, in the order of their action ids.
  KeySetLoaded(bindings: List(KeyBinding))
  /// The save changed the rows as asked.
  KeySetSaved
  /// The character is held by another login, or the account does not hold it, so nothing was
  /// saved.
  KeySetNotHeld
  /// The database refused a row for the constraint of this name, so nothing was saved.
  KeySetRefused(constraint: String)
}

/// What the store answers a `SaveReport`.
pub type SupportAnswer {
  /// The report is stored as the row `report_id`.
  ReportSaved(report_id: Int)
  /// The database refused the row for the constraint of this name, so nothing was stored.
  ReportRefused(constraint: String)
}

/// What the store answers a chat request.
pub type ChatAnswer {
  /// The character is in the channel, which the join made when the character is its owner.
  ChatJoined(membership: ChatMembership)
  /// The password change is stored.
  ChatDone
  /// The kick is stored. `target` is the member removed. `new_owner` is the member the
  /// channel's ownership passed to when the target was the owner and a member remains.
  ChatKicked(target: ChatMember, new_owner: Option(ChatMember))
  /// The ownership has passed to `target`, as it stands now. The asker is a plain member,
  /// muted or not as `asker_muted` says.
  ChatPassed(target: ChatMember, asker_muted: Bool)
  /// The moderator or mute change is stored; `target` is the member as it stands now.
  ChatMemberChanged(target: ChatMember)
  /// The leave is stored. `new_owner` is the member the channel's ownership passed to when the
  /// leaver was the owner and a member remains, as the channel's members list shows it; none
  /// when the leaver was not the owner or the channel was deleted.
  ChatLeft(new_owner: Option(ChatMember))
  /// A check refused the request, so nothing changed.
  ChatRefused(refusal: ChatRefusal)
  /// The database refused the write for the constraint of this name, so nothing was stored.
  ChatConstraintRefused(constraint: String)
  /// The answer to a load of memberships.
  ChatMemberships(memberships: List(ChatMembership))
  /// The answer to a member list.
  ChatMembers(members: List(ChatMember))
  /// The answer to a settle: the writer epoch the next writes name, the characters' places and
  /// the owners of those of the channels that are there.
  ChatSettled(
    epoch: Int,
    memberships: List(ChatMembership),
    owners: List(ChatOwner),
  )
  /// A settle came before the write, which changed nothing.
  ChatStale
}

/// What the store answers a `ResidenceRequest`.
pub type ResidenceAnswer {
  /// The residence is stored: the character's `session_epoch` was the request's and it held no
  /// residence. `residence` is the row.
  ResidenceSettled(residence: HeldResidence)
  /// The character's `session_epoch` was the request's and it already held a residence, by an
  /// earlier settle whose answer may not have been seen. `residence` is the row held, which the
  /// request changed nothing of.
  ResidenceAlreadySettled(residence: HeldResidence)
  /// Nothing was stored: a later login raised the character's `session_epoch` past the
  /// request's, or the account has no such character.
  ResidenceNotHeld
  /// The database refused the property id or the privacy level for the check constraint of this
  /// name (`residence_property_id_is_positive`, `residence_privacy_is_named_by_the_client`),
  /// which no HousingPropertyInfo row of a table and no level the rule saves breaks: a bug of
  /// the server's, so nothing was stored.
  ResidenceRefused(constraint: String)
  /// The privacy level is stored.
  PrivacySaved
}

/// What the store answers a `FindCharacterByName`, an `AddFriendship`, a `RetypeFriendship` and
/// a `RemoveFriendship`.
pub type FriendshipsAnswer {
  /// The answer to a find: the character whose folded name it is, its account, the name as
  /// stored and its Faction2 id.
  CharacterFound(
    character_id: CharacterId,
    account_id: AccountId,
    name: String,
    faction_id: Int,
  )
  /// The answer to a find: no character has the name.
  CharacterNotFound
  /// The entry `friendship_id` is stored: an add made it (the id is the database's, 2^48 or
  /// more), a retype changed its type or a remove deleted it, while the character's
  /// `session_epoch` was the request's.
  FriendshipSaved(friendship_id: Int)
  /// The answer to an add: the character's `session_epoch` was the request's and it already
  /// had an entry about the other character, so nothing was stored. These are that entry as
  /// stored, which the request's type and note never overwrite.
  FriendshipAlreadyStored(
    friendship_id: Int,
    friendship_type: Int,
    note: String,
  )
  /// The answer to a retype or a remove: the character's `session_epoch` was the request's and
  /// it has no entry with the id, because it never had one, another character's entry has it,
  /// or the entry was removed, by a remove or with the other character.
  FriendshipMissing
  /// Nothing was stored: a later login raised the character's `session_epoch` past the
  /// request's, or the account has no such character.
  FriendshipNotHeld
  /// The database refused the write for the constraint of this name (the other character's
  /// foreign key `character_friendship_other_character_exists`, `character_friendship_not_self`
  /// or `character_friendship_note_fits_the_client`), so nothing was stored.
  FriendshipRefused(constraint: String)
  /// The answer to an accept: both characters hold their friend row for the pair, each as stored
  /// (a row a side already held is the one it keeps, so a second accept answers the same rows).
  FriendshipsAccepted(accepter: HeldFriendship, inviter: HeldFriendship)
  /// The answer to an accept: nothing was stored, for `refusal` of the character in `role`. When
  /// both characters have a reason, the order is `SideNotHeld`, `PairHeld`, `ListFull`, and the
  /// accepter's before the inviter's.
  FriendshipAcceptRefused(role: AcceptRole, refusal: AcceptRefusal)
}

/// What the store answers a `SaveTradeskills`.
pub type TradeskillsAnswer {
  /// The entries are stored: the character's `session_epoch` was the request's and at least one
  /// entry differed from its row.
  TradeskillsSaved
  /// The character's `session_epoch` was the request's and every entry already held its values,
  /// by an earlier save whose answer was not seen.
  TradeskillsAlreadyStored
  /// Nothing was stored: a later login raised the character's `session_epoch` past the
  /// request's, or the account has no such character.
  TradeskillsNotHeld
  /// The database refused an entry for the check constraint of this name
  /// (`character_tradeskill_id_is_positive` or `character_tradeskill_experience_in_range`),
  /// which no entry of the rule's breaks: a bug of the server's, so nothing was stored.
  TradeskillsRefused(constraint: String)
}

/// What the store answers a `TalentsRequest`.
pub type TalentsAnswer {
  /// The pick is stored.
  TalentPicked
  /// The tier already held this same pick, by an earlier save whose answer was not seen.
  TalentAlreadyPicked
  /// The tier holds another pick: nothing was stored.
  TalentTierTaken
  /// The picks are gone and the character holds `amount` of the price's currency.
  TalentsReset(amount: Int)
  /// The stored picks or the amount held were not the request's: nothing changed.
  TalentsNotReset
  /// A later login raised the character's `session_epoch` past the request's, or the account
  /// has no such character: nothing changed.
  TalentsNotHeld
  /// The database refused the change for the constraint of this name, which no request of the
  /// rule's breaks: a bug of the server's, so nothing changed.
  TalentsRefused(constraint: String)
}

/// What the store answers a `GridCraftRequest`. A request whose commit is not known to have run
/// gets none of these: the ask is lost and the session ends, and the next login loads what the
/// store holds.
pub type GridCraftAnswer {
  /// The materials left and the character holds the craft `craft_id`.
  CraftStarted(craft_id: Int)
  /// The credits left and the craft holds the marker and the additive.
  AdditiveAdded
  /// The craft is gone and the item and the experience are the character's: `made` the new
  /// stacks, each with the guid the database gave it.
  CraftFinished(made: List(HeldItem))
  /// The craft is gone.
  CraftAbandoned
  /// Nothing was changed: a later login holds the character, or a row was not as the request
  /// holds it.
  CraftNotSaved
  /// The database refused the request for the constraint of this name, so nothing was changed.
  CraftRefused(constraint: String)
}

/// What the store answers a `SaveAchievements`.
pub type AchievementsAnswer {
  /// The entries are stored: the character's `session_epoch` was the request's and at least one
  /// entry differed from its row.
  AchievementsSaved
  /// The character's `session_epoch` was the request's and no row changed: each already held its
  /// entry's values, or was complete where the entry was not, by an earlier save whose answer was
  /// not seen.
  AchievementsAlreadyStored
  /// Nothing was stored: a later login raised the character's `session_epoch` past the
  /// request's, or the account has no such character.
  AchievementsNotHeld
  /// The database refused an entry for the check constraint of this name
  /// (`character_achievement_id_is_positive`, `character_achievement_word_a_in_range` or
  /// `character_achievement_word_b_in_range`: a word is the client's 32 bits, 0 to 4294967295,
  /// or `character_achievement_completed_filetime_is_not_negative`), which no entry of the rule's
  /// breaks: a bug of the server's, so nothing was stored.
  AchievementsRefused(constraint: String)
}

/// What the store answers a `SavePathMissions` or a `ClaimPathReward`.
pub type PathMissionsAnswer {
  /// The rows and the totals are stored: the character's `session_epoch` was the request's and at
  /// least one row or total differed from what was held.
  PathMissionsSaved
  /// The reward row and its item are stored: the stacks made.
  PathRewardPaid(made: List(HeldItem))
  /// The character's `session_epoch` was the request's and everything already held its values, by
  /// an earlier save whose answer was not seen; for a claim, the ledger held the reward already.
  PathMissionsAlreadyStored
  /// Nothing was stored: a later login raised the character's `session_epoch` past the request's,
  /// the account has no such character, or a claim's stack is no longer as held.
  PathMissionsNotHeld
  /// The database refused a row for the constraint of this name, such as
  /// `character_path_mission_id_in_range` or a claim's taken place, which nothing of the rule's
  /// breaks: a bug of the server's, so nothing was stored.
  PathMissionsRefused(constraint: String)
}

/// What the store answers a `SaveTitle`, a `RevokeTitle` or a `SaveShownTitle`.
pub type TitlesAnswer {
  /// The title is stored: for a `SaveTitle`, the character's `session_epoch` was the request's and
  /// it did not own the title; for a `SaveShownTitle`, it was the request's and the title is the
  /// character's shown title now.
  TitleSaved
  /// A `SaveTitle`: the character's `session_epoch` was the request's and it already owned
  /// the title, by an earlier save whose answer was not seen. A `RevokeTitle`: the title was
  /// revoked already.
  TitleAlreadyStored
  /// A `RevokeTitle` only: the character's `session_epoch` was the request's and it owns no row
  /// of the title, so nothing was changed.
  TitleNotOwned
  /// Nothing was stored: a later login raised the character's `session_epoch` past the
  /// request's, or the account has no such character.
  TitleNotHeld
  /// The database refused the row for the check constraint of this name
  /// (`character_title_id_fits_14_bits`: the id is 1 to 16383, what the client's messages
  /// carry; `character_shown_title_id_fits_14_bits`: 0 to 16383), which a title the rule grants or
  /// shows never breaks: a bug of the server's, so nothing was stored.
  TitleRefused(constraint: String)
}

/// What the store answers a `SaveBindPoint`.
pub type BindAnswer {
  /// The bind point is stored: the character's `session_epoch` was the request's and its
  /// `save_sequence` was below the request's.
  BindSaved
  /// Nothing was stored: a later login raised the character's `session_epoch` past the
  /// request's, a newer write of this login came first, or the account has no such character.
  BindNotHeld
  /// The database refused the id for the check constraint of this name
  /// (`character_bind_point_id_is_16_bits`), which no BindPoint row of a table breaks: a bug of
  /// the server's, so nothing was stored.
  BindRefused(constraint: String)
}

/// What the store answers a `LearnSchematic`.
pub type SchematicsAnswer {
  /// The character's `session_epoch` was the request's and every recipe of the request is
  /// stored. `added` holds the ids this request stored: one the character already held, by an
  /// earlier learn whose answer was not seen, is not among them.
  Learned(added: List(Int))
  /// Nothing was stored: a later login raised the character's `session_epoch` past the
  /// request's, or the account has no such character.
  NotHeld
  /// The database refused the recipe for the check constraint of this name
  /// (`character_schematic_id_is_positive`), which no recipe of a table row breaks: a bug of
  /// the server's, so nothing was stored.
  SchematicRefused(constraint: String)
}

/// What the store answers a `SaveTaxiNode`.
pub type TaxiNodesAnswer {
  /// The node is stored: the character's `session_epoch` was the request's and it held none
  /// of that node.
  TaxiNodeSaved
  /// The character's `session_epoch` was the request's and the node was already stored, by an
  /// earlier save whose answer was not seen.
  TaxiNodeAlreadyStored
  /// Nothing was stored: a later login raised the character's `session_epoch` past the
  /// request's, or the account has no such character.
  TaxiNodeNotHeld
  /// The database refused the node for the check constraint of this name
  /// (`character_taxi_node_id_fits_14_bits`), which no node of a table row breaks: a bug of the
  /// server's, so nothing was stored.
  TaxiNodeRefused(constraint: String)
}

/// What the store answers world entry. `items` hold the rows whose charges are recorded and
/// `unset` the rows that are not (`UnsetItem`), each list by location then bag index.
pub type WorldAnswer {
  /// The account's character, taken by this login, whose `session_epoch` is
  /// `session_epoch` after the raise, the health its last save kept
  /// (`saved_health`: `None` when none was saved), the experience its last save
  /// or its creation kept (`saved_experience`: `None` when none was saved, which
  /// enters at the least experience of its level) and the items it holds, by
  /// location then bag index (none for a character with no stored items) and
  /// the rows of its quest log, in quest id order (none for a character with no
  /// quest) and the currencies it holds, by type (none for a character that holds
  /// none) and its standings with factions, by Faction2 id (none for a character with
  /// no standing saved). The rows are read in the transaction that raised the epoch, so no
  /// delete lands between them, and the slots and tiers of the action sets it has saved
  /// (none for a character that never saved a bar or bought a tier) and the crafting recipes it
  /// has learned (`schematics`, TradeskillSchematic2 ids in id order; none for a character
  /// that learned none) and the flight path nodes it has unlocked (`taxi_nodes`, TaxiNode ids in id order; none for a character that unlocked none) and its reward tracks (`reward_tracks`, by track id; none for a
  /// character with no row) and the BindPoint id it holds (`bind_point_id`, 0 for a character
  /// that never bound) and the totals its account holds of each account currency
  /// (`account_currencies`, by AccountCurrencyType id; none for an account that earned none)
  /// and the tradeskills it knows (`tradeskills`, by tradeskill id; none for a character
  /// that knows none) and the achievement entries it holds (`achievements`, by Achievement id,
  /// a character's own only; none for a character with no row) and the path missions it has
  /// progress on (`path_missions`, by PathMission id; none for a character with no row) and the
  /// titles it owns (`titles`,
  /// by CharacterTitle id, a character's own only; none for a character with no row) and the
  /// crafting materials its supply satchel holds (`materials`, by TradeskillMaterial id; none
  /// for a satchel that holds none) and its entries about other characters
  /// (`friendships`, by friendship id, a character's own only; none for a character with no row)
  /// and, for each of those entries, what the character it names is in the character table
  /// (`friend_cards`, in the same order)
  /// and the neighbours of its home, each with its level and what the character table keeps of
  /// it (`neighbours`, in character id order)
  /// and the GenericUnlockEntry ids its account holds (`generic_unlocks`, in id order; none for
  /// an account that holds none) and the entries of its account's inventory
  /// (`account_items`, in entry id order) and the entitlements its account has stored counts of
  /// (`account_entitlements`, in id order) and the residence it holds (`residence`; `None` for
  /// a character that holds none) and that residence's decor, placed and in the crate (`decor`,
  /// in decor id order)
  /// and the rested experience its last save kept (`rest_experience`, 0 for
  /// a character that never rested) and its experience on each path (`path_experience`,
  /// 0 on every path for a character with none saved) and the paths it has unlocked
  /// (`unlocked_paths`, a mask of 4 bits, path n being bit n, the character's own path always
  /// set) and the time of its last path change in Unix milliseconds (`path_changed_at`, `None`
  /// for a character that never changed its path) and the time of its last save in Unix
  /// milliseconds
  /// (`saved_at_unix_ms`, as the save was given it, to the millisecond), read in the same
  /// statement as the pool, and the grid craft it holds (`current_craft`; `None` for a
  /// character with none).
  /// Asking again takes the
  /// character again and raises it again.
  CharacterLoaded(
    character: Character,
    session_epoch: SessionEpoch,
    saved_health: Option(Int),
    saved_experience: Option(Int),
    items: List(HeldItem),
    unset: List(UnsetItem),
    quests: List(QuestRow),
    currencies: List(HeldCurrency),
    action_sets: ActionSets,
    reputations: List(HeldReputation),
    schematics: List(Int),
    /// The mounts the character has collected, by their place in its collection.
    collected: List(CollectedSpell),
    taxi_nodes: List(Int),
    reward_tracks: List(HeldRewardTrack),
    bind_point_id: Int,
    account_currencies: List(HeldAccountCurrency),
    tradeskills: List(HeldTradeskill),
    /// The talents the character picked, by tradeskill id and tier index.
    talent_picks: List(HeldTalent),
    current_craft: Option(CurrentCraft),
    hidden_centres: List(HiddenCentre),
    achievements: List(HeldAchievement),
    path_missions: List(HeldPathMission),
    /// The PathReward rows whose items the character has been given.
    path_rewards: List(Int),
    titles: List(HeldTitle),
    materials: List(HeldMaterial),
    daily_login: HeldDailyLogin,
    generic_unlocks: List(Int),
    /// The looks the account has unlocked and the character's costumes.
    wardrobe: HeldWardrobe,
    account_items: List(HeldAccountItem),
    account_entitlements: List(HeldAccountEntitlement),
    own_status: OwnStatus,
    friendships: List(HeldFriendship),
    friend_cards: List(CharacterInfo),
    neighbours: List(HeldNeighbour),
    residence: Option(HeldResidence),
    /// Who may enter the home; public with no home.
    privacy: ResidencePrivacyLevel,
    decor: List(HeldDecor),
    rest_experience: Int,
    path_experience: PathExperience,
    unlocked_paths: Int,
    path_changed_at: Option(Int),
    saved_at_unix_ms: Int,
    return_place: Option(Place),
    /// The instance of the dungeon copy the saved place lies in, `None` when it lies in none.
    copy: Option(Int),
  )
  /// The account has no character with the id.
  NotTheAccounts
  /// The answer to `FillCharges`: `ItemsSaved` when every fill changed its row,
  /// `ItemsNotSaved` when a row was not unset any more or a later login raised the
  /// character's `session_epoch` past the request's (the statement cannot tell them
  /// apart), and `SaveRefused` when a check refused a value, which no fill the rule asks
  /// breaks.
  ChargesFilled(answer: ItemsAnswer)
}

/// What the store answers the player's movement.
pub type MoveAnswer {
  /// The place was saved: the character's `session_epoch` was the save's.
  PlaceSaved
  /// Nothing was saved, for one of three causes the statement cannot tell
  /// apart: a later login raised the character's `session_epoch` past the
  /// save's, a newer save of the same login was stored first, or the account
  /// has no such character.
  NothingSaved
  /// The database refused the place for the check constraint of this name,
  /// which no place the rule keeps breaks: a bug of the server's, so nothing
  /// was saved.
  PlaceRefused(constraint: String)
  /// The database refused a quest row of the log for the check constraint of this
  /// name, which no log the rule keeps breaks: a bug of the server's, so nothing
  /// was saved, neither the quest rows nor the place beside them.
  QuestLogRefused(constraint: String)
  /// The database refused a slot, a tier or an AMP of the action sets for the check
  /// constraint or the unique key of this name, which nothing the rule keeps breaks: a
  /// bug of the server's, so nothing was saved, neither the slots, tiers and AMPs nor
  /// the place beside them.
  ActionSetRefused(constraint: String)
  /// The database refused the health (`character_health_is_not_negative`),
  /// which the rule never asks to keep below 0: a bug of the server's, so
  /// nothing was saved, neither the health nor the place beside it.
  HealthRefused
  /// The database refused the experience (`character_experience_is_not_negative`),
  /// which the rule never asks to keep below 0: a bug of the server's, so
  /// nothing was saved, neither the experience nor the place beside it.
  ExperienceRefused
}

/// What the store answers the player's items.
pub type ItemsAnswer {
  /// Every row the request changes is changed: the character's `session_epoch`
  /// was the request's and each row was as the request held it.
  ItemsSaved
  /// A split's rows are saved, the new stack's row having this guid, the
  /// database's identity for it.
  ItemMade(item_guid: Int)
  /// A craft's, a conversion's or an opened bag's rows are saved: `made` the new stacks, each
  /// with the guid the database gave it.
  StacksMade(made: List(HeldItem))
  /// A purchase's rows are saved: `amount` is what the character holds of the
  /// purchase's currency after the cost was taken, and `made` the new stacks, each with
  /// the guid the database gave it.
  Bought(amount: Int, made: List(HeldItem))
  /// A sale's rows are saved: `amount` is what the character holds of the sale's
  /// currency after it, and `words` the random-stat word each stack sold held, by guid.
  Sold(amount: Int, words: List(SoldWord))
  /// A turn-in's rows are saved: `credits` is what the character holds of credits after
  /// the turn-in, `made` the new stacks, each with the guid the database gave it, and
  /// `account_currencies` the account's total of each currency the turn-in added to, as the
  /// store held it after the add (none when the turn-in added to none).
  TurnedIn(
    credits: Int,
    made: List(HeldItem),
    account_currencies: List(HeldAccountCurrency),
  )
  /// A daily login claim's rows are saved: `made` the new stacks, each with the guid the database
  /// gave it, and `daily_login` the account's row after the claim.
  /// `held_items` are the account inventory entries the claim made, and `account_currencies`
  /// every total the account holds.
  DailyLoginClaimed(
    made: List(HeldItem),
    daily_login: HeldDailyLogin,
    held_items: List(HeldAccountItem),
    account_currencies: List(HeldAccountCurrency),
  )
  /// A daily login claim found the account's `claimed_through` moved since the request's
  /// `expected_claimed_through`: nothing was changed, and `daily_login` is the row stored.
  DailyLoginAlreadyClaimed(daily_login: HeldDailyLogin)
  /// A reward track claim's rows are saved: `made` the new stacks, each with the guid the database
  /// gave it, `credits` what the character holds of credits after the claim, and `row` the
  /// track's row after it.
  RewardTrackClaimed(
    made: List(HeldItem),
    credits: Int,
    row: HeldRewardTrack,
    held_items: List(HeldAccountItem),
    account_currencies: List(HeldAccountCurrency),
  )
  /// A reward track claim found the bit it adds already stored by the character's current login:
  /// nothing was changed, and `row` is the row stored.
  RewardTrackAlreadyClaimed(row: HeldRewardTrack)
  /// A currency's total is set: `amount` is what the character (`SetCurrency`, `ResetAmps`) or
  /// the account (`SetAccountCurrency`, `UnlockPath`, a paid `ChangePath`) holds of the request's
  /// currency after it.
  CurrencySet(amount: Int)
  /// Nothing was saved, for one of three causes the statement cannot tell apart:
  /// a later login raised the character's `session_epoch` past the request's, a
  /// row was not as the request held it, or the account has no such character.
  ItemsNotSaved
  /// The database refused the change for the check constraint or unique key of
  /// this name, which no change the rule asks for breaks: a bug of the server's,
  /// so nothing was saved.
  SaveRefused(constraint: String)
}

/// One character of the account's list with the Item2 ids of the items it holds
/// at location 0 (worn), in bag order, which the select screen draws on it, and the
/// costume it wears, `None` for none and for a worn index with no costume stored.
pub type ListedCharacter {
  ListedCharacter(
    character: Character,
    worn: List(Item2Id),
    costume: Option(HeldCostume),
  )
}

/// What the store answers character select, one variant for each of its
/// requests.
pub type SelectAnswer {
  /// The account's characters, in the order they were created; none when it
  /// has none, or when no such account exists. With them the account currency
  /// totals the account holds at the moment of the list, in ascending id, none
  /// when it holds none.
  Listed(
    characters: List(ListedCharacter),
    account_currencies: List(HeldAccountCurrency),
  )
  Created(answer: CreateAnswer)
  Deleted(answer: DeleteAnswer)
  Renamed(answer: RenameAnswer)
}

/// What the store answers a `FindAccount`.
pub type FindAccountAnswer {
  AccountFound(account: Account)
  NoSuchAccount
}

/// What the store answers a `CreateCharacter`.
pub type CreateAnswer {
  /// The character was made, with this id.
  CharacterCreated(character_id: CharacterId)
  /// Another character has the name, in any case; nothing was made.
  NameTaken
  /// The name is no full name by the client's text rule 0, which the table's
  /// `character_name_follows_rule_0` holds; nothing was made.
  NameBreaksRule
  /// The account already has as many characters as its slots; nothing was
  /// made.
  NoFreeSlot
  /// The account has no row, so no character was made for it.
  CreateForNoSuchAccount
}

/// What the store answers a `DeleteCharacter`.
pub type DeleteAnswer {
  /// The character was deleted.
  CharacterDeleted
  /// The character was deleted and with it its membership of each of `guild_ids`.
  CharacterDeletedFromGuilds(guild_ids: List(GuildId))
  /// The character leads `led` guilds, so nothing was deleted.
  GuildLeaderRefused(led: Int)
  /// The account has no such character; nothing was deleted.
  NoSuchCharacter
}

/// What the store answers a `RenameCharacter`.
pub type RenameAnswer {
  /// The character has the name, as stored, and is no longer marked.
  CharacterRenamed(name: String)
  /// Another character has the name, in any case; nothing changed, and the
  /// character is still marked.
  NewNameTaken
  /// The name is no full name by the client's text rule 0, which the table's
  /// `character_name_follows_rule_0` holds; nothing changed, and the character
  /// is still marked.
  NewNameBreaksRule
  /// The account has no such character, or it is not marked; nothing changed.
  NotRenamable
}
