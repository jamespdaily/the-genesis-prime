//// The store's workers: one process per ask, started under the store's
//// factory supervisor, which runs one query on pog's pool, answers the asker
//// and ends. pog's pool caps how many queries reach the database at once.
////
//// ```
//// asker (a shell)                 store supervisor            worker
////   ask(store, pool, request, reply)
////     not running ─▶ Error(Nil): NotRunning
////     start_child ─────────────▶ starts ─────────────────▶ runs the query
////   ◀── Ok(ToWorker(pid)); monitors it
////   ◀──────────────────────────────────────────────────── reply(answer), ends
////   at the deadline, no answer: ends the worker (exit shutdown) ─▶ NoAnswerInTime
////   the worker crashes ─▶ EndedBeforeAnswer
//// ```
////
//// - **Workers are temporary.** The supervisor never restarts one; one the
////   asker ends exits `shutdown`, and a stopping supervisor gives its workers
////   its shutdown timeout: a waiting asker gets `EndedBeforeAnswer`.
//// - **A worker's start does no work**: it spawns the worker and returns, so
////   `start_child` waits only for the starts queued before it.
//// - **The store not running or stopping.** `ask` catches only
////   `start_child`'s noproc and shutdown exits, as `Error(Nil)`.
//// - **A unit ends in the database before the asker's deadline.** The job carries
////   the moment the asker ends the worker; each transaction (`unit_of_work.in_unit`) sets
////   `statement_timeout` to the time left less a margin, so a statement behind a row
////   lock held elsewhere is ended by Postgres (57014), where an ended worker would leave
////   its backend waiting. With no time left the unit takes no connection. Reads wait for
////   no row lock and run as they are. Two gaps: the limit applies to each statement, not
////   to the whole unit, so a unit with several waits can run that many times the time left
////   (a create's account lock, then its insert behind another transaction's uncommitted insert
////   of the same name: two; a chat join's character row lock, name lock and the found channel's
////   row lock inside its statement: three; a chat leave, kick, mute, moderator or password
////   change's channel row lock, then a member row another transaction holds: two; a pass's
////   channel row lock, the old owner's row and the target's row: three; a character's delete's
////   character row lock, one wait for each of its channels' row locks, its guild's row lock,
////   then the delete's own rows: the count of its channels and three; a founding's character
////   row lock, then its guild's name behind another transaction's uncommitted insert of the
////   same name: two; a write of the account's friends, its character's row lock, then the locks
////   of the two accounts in one statement: two); and a server stop shortens the asker's bound
////   after the ask was made, which the worker does not learn, so a worker behind a held row can
////   be ended by the stop before its limit, and its backend waits as before, on a node that is
////   stopping.
//// - **Failures.** `unit_of_work.attempt` maps pog's `ConnectionUnavailable`,
////   `QueryTimeout`, Postgres's 57014 (a cancelled statement, as the unit's limit does) and a pool not running to
////   `Unavailable`; a refused
////   constraint is mapped by the name the schema gave it
////   (`mapped_constraints`); any other error crashes the worker: `EndedBeforeAnswer`.
//// - **A create is one transaction**: the account's row lock, the insert
////   unless the account has its slots, then the starting items. The name's
////   uniqueness is the `lower(name collate "und-x-icu")` index, its form the rule-0 check.
//// - **A load is one transaction**: it names the account's and character's
////   ids and raises `session_epoch` under the row lock, so the item and quest
////   reads on the same connection see the row as taken.
//// - **A save is one transaction** (`locked`): the character's row lock
////   (lock_character_for_save.sql), then one statement (save_place.sql) naming the account,
////   character, epoch and sequence, writing the health, experience, level, rested
////   pool, the time of the save and the place with the quest log (character_quest) and the action sets
////   (character_action_slot, character_ability_tier, character_action_amp).
//// - **A learned recipe is one statement** (learn_character_schematic.sql) after the character's
////   row lock, fenced by the epoch; the load reads the character's recipes
////   (load_character_schematics.sql) in its own transaction.
//// - **An unlocked flight path node is one statement** (save_character_taxi_node.sql) after the
////   character's row lock, fenced by the epoch; the load reads the character's nodes
////   (load_character_taxi_nodes.sql) with the character.
//// - **A bind is one statement** (save_bind_point.sql) after the character's row lock, fenced by
////   the epoch and the sequence as a save is; the load reads the bind point with the character
////   (load_character.sql).
//// - **A friend, ignore or rival entry is one statement** (add_character_friendship.sql,
////   retype_character_friendship.sql, remove_character_friendship.sql,
////   set_character_friendship_note.sql) after the character's row
////   lock, fenced by the epoch; the find of a character by its folded name
////   (find_character_by_name.sql) is one read without a lock; the load reads the entries
////   (load_character_friendships.sql) in its own transaction.
//// - **A private note on an account friend is one statement** (set_account_friend_note.sql)
////   after the character's row lock, fenced by the epoch.
//// - **A settled residence is one statement** (settle_character.sql) after the character's row
////   lock, fenced by the epoch: it inserts the one residence a character holds, or answers the
////   one it holds; the load reads it with the character (load_character_residence.sql).
//// - **A change of decor is one transaction** on the character's row lock, its statements fenced
////   by the epoch; the load reads the residence's decor (load_character_decor.sql).
//// - **The time of a create and of a save is the caller's**: each writes the Unix milliseconds
////   it is given into `last_saved_at` (create_character.sql, save_place.sql) and the load
////   answers them (`saved_at_unix_ms`), without moving them, so the entry counts the time away
////   on its own recorded clock. The database's clock set `last_saved_at` only for a character
////   that existed before migration 0071.
//// - **A custom chat channel's write is one transaction** that takes its locks and then decides
////   every check in one statement, so two asks at once never both pass a check. Locks are taken
////   in this order on every path, so none waits in a cycle: the character's row, then the name,
////   then channel rows (lowest id first when several), then the member rows a statement changes.
////   Every write first holds the channels service's writer epoch for share
////   (`service_writer.fenced`), which a settle raises, so each commits before the settle reads
////   or changes nothing. A join takes the character's row lock (lock_character_for_chat.sql), a lock on the folded
////   name (lock_chat_name.sql) and then makes or joins the channel
////   (join_or_create_chat_channel.sql), which takes the found channel's row lock. A leave, a
////   kick, a mute, a moderator change and a password change take the channel's row lock
////   (lock_chat_channel.sql) and then one statement (leave_chat_channel.sql, or
////   change_chat_channel.sql by the client's ChatChannelAction number). Passing ownership is
////   two statements in that transaction (change_chat_channel.sql with PassOwner, then
////   promote_chat_owner.sql), as the one-owner index is not deferred. A character's delete
////   takes the character's row and the row of each of its channels before it deletes
////   (`delete_character`). The table's trigger passes ownership on and deletes an empty
////   channel when a member row goes, on rows nothing else is changing because of those locks.
////   Each statement answers the number of the client's result (0 for done); the load of
////   memberships and the member list are reads.
//// - **A write of the account's friends is one transaction** that takes the acting character's
////   row lock and then the rows of the accounts it names, lower id first (lock_accounts.sql),
////   before its statement. An invite finds the invited account between the two and deletes the
////   invites past their end that stand in its way.
//// - **A delete and a rename are one statement each**, naming the account; a
////   rename also clears the character's mark, with the create's index and check.
//// - **The probe** (genesis_prime/platform/readiness) runs `select 1`, then reads
////   the `schema_migration` table: `Reached` (`NoRecord`, `NotOnSearchPath`, `Unreadable`) or
////   `Unreached`.

import genesis_prime/data/kind/currency_kind
import genesis_prime/data/message/friendship_presence
import genesis_prime/data/message/neighbour_level
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel,
}
import genesis_prime/data/name_fold
import genesis_prime/data/table/id.{
  type Item2Id, ClassId, HousingDecorInfoId, Item2Id, RaceId,
}
import genesis_prime/data/world/grid_point
import genesis_prime/data/world/start_place.{type Place, Facing}
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/login/guid
import genesis_prime/platform/migration.{
  type Recorded, Migration, NoRecord, NotOnSearchPath, Recorded, Unreadable,
}
import genesis_prime/platform/service/service.{type Sent, ToWorker}
import genesis_prime/platform/step/deadline.{type Deadline}
import genesis_prime/platform/store/auction_requests
import genesis_prime/platform/store/costume_requests
import genesis_prime/platform/store/guild_requests
import genesis_prime/platform/store/hobby
import genesis_prime/platform/store/item_gives.{type ItemGives}
import genesis_prime/platform/store/item_rows
import genesis_prime/platform/store/item_store_requests
import genesis_prime/platform/store/look_requests
import genesis_prime/platform/store/market_requests
import genesis_prime/platform/store/service_writer
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{
  type AccountId, type AchievementsAnswer, type AchievementsRequest, type Answer,
  type BindAnswer, type BindRequest, type Character, type CharacterId,
  type CreateAnswer, type DeleteAnswer, type FindAccountAnswer,
  type FriendshipType, type FriendshipsAnswer, type FriendshipsRequest,
  type HeldItem, type ItemFill, type ItemWords, type ItemsAnswer,
  type ItemsRequest, type ListedCharacter, type MoveAnswer, type MoveRequest,
  type Naming, type NewCharacter, type NewItem, type PathMissionsAnswer,
  type PathMissionsRequest, type QuestRow, type RenameAnswer, type Request,
  type SchematicsAnswer, type SchematicsRequest, type SelectAnswer,
  type SelectRequest, type TradeskillsAnswer, type TradeskillsRequest,
  type UnsetItem, type WorldAnswer, type WorldRequest, AbilityTierRow, Account,
  AccountFound, AccountId, Achievements, AchievementsAlreadyStored,
  AchievementsNotHeld, AchievementsRefused, AchievementsSaved, ActionSetRefused,
  ActionSlotRow, ActiveQuest, AddFriendship, AmpRow, Bind, BindNotHeld,
  BindRefused, BindSaved, Bought, BuyFromVendor, ChangePath, Character,
  CharacterCreated, CharacterDeleted, CharacterDeletedFromGuilds, CharacterFound,
  CharacterLoaded, CharacterNotFound, CharacterRenamed, ChargesFilled,
  CreateCharacter, CreateForNoSuchAccount, Created, CurrencySet, DeleteCharacter,
  DeleteItem, Deleted, ExperienceRefused, FillCharges, FindAccount,
  FindCharacterByName, ForAchievements, ForBind, ForFriendships, ForInfo,
  ForItems, ForLogin, ForMove, ForPathMissions, ForSchematics, ForSelect,
  ForTradeskills, ForWorld, Friend, FriendAndRival, FriendshipAlreadyStored,
  FriendshipMissing, FriendshipNotHeld, FriendshipRefused, FriendshipSaved,
  Friendships, GuildLeaderRefused, HealthRefused, HeldCurrency, HeldItem, Ignore,
  Info, InfoNotFound, ItemMade, ItemWords, Items, ItemsNotSaved, ItemsSaved,
  LearnSchematic, Learned, ListCharacters, Listed, ListedCharacter,
  LoadCharacter, Login, MergeItems, Move, MoveFromSatchel, MoveItems,
  MoveToSatchel, NameBreaksRule, NameStands, NameTaken, NeedsRename,
  NewNameBreaksRule, NewNameTaken, NoFreeSlot, NoSuchAccount, NoSuchCharacter,
  NotHeld, NotTheAccounts, NothingSaved, PathMissions, PathMissionsAlreadyStored,
  PathMissionsNotHeld, PathMissionsRefused, PathMissionsSaved, PlaceRefused,
  PlaceSaved, QuestLogRefused, ReadInfo, RemoveFriendship, RenameCharacter,
  Renamed, RetypeFriendship, Rival, SaveAchievements, SaveBindPoint,
  SavePathMissions, SavePlace, SaveRefused, SaveTradeskills, SchematicRefused,
  Schematics, Select, SellToVendor, SetAccountCurrency, SetCurrency,
  SetFriendshipNote, SpendItem, SplitItem, Tradeskills, TradeskillsAlreadyStored,
  TradeskillsNotHeld, TradeskillsRefused, TradeskillsSaved, TurnInQuest,
  TurnedIn, Unavailable, UnlockPath, UnsetItem, UsedSpawn, World,
}
import genesis_prime/platform/store/unit_of_work.{
  type Failure, type Pool, type RolledBack, Failed, Pool, Refused, Unchanged,
  Unexpected, Unreachable,
}
import gleam/bool
import gleam/dict
import gleam/dynamic/decode
import gleam/erlang/process.{type Name}
import gleam/int
import gleam/json.{type Json}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/actor
import gleam/otp/factory_supervisor
import gleam/otp/supervision.{type ChildSpecification}
import gleam/result
import pog

/// The largest value of a `bigint` column, the character table's key.
const largest_key = 9_223_372_036_854_775_807

/// The unique index on the ICU-folded lower-cased name (migration 0005), which a
/// create or a rename refused is a name another character holds.
const character_name_unique = "character_name_unique"

/// The table's check that a name is a full name by the client's text rule 0
/// (migration 0014), which a create or a rename refused is a name that breaks it.
const character_name_follows_rule_0 = "character_name_follows_rule_0"

/// The table's check that a saved health is not below 0 (migration 0017).
const character_health_is_not_negative = "character_health_is_not_negative"

/// The table's check that a saved experience is not below 0 (migration 0022).
const character_experience_is_not_negative =
  "character_experience_is_not_negative"

/// The table's check that a saved rested pool is not below 0 (migration 0071). The
/// rule never asks for less, so a save it refuses answers `PlaceRefused` with this
/// name.
const character_rest_experience_is_not_negative =
  "character_rest_experience_is_not_negative"

/// The table's checks that a saved experience on a path is from 0 to 2,147,483,647, one
/// for each path (migration 0076). The columns hold more than the driver sends as
/// one 32-bit number, so a value outside the range reaches its check and a save it
/// refuses answers `PlaceRefused` with the check's name.
const character_soldier_experience_is_in_range =
  "character_soldier_experience_is_in_range"

const character_settler_experience_is_in_range =
  "character_settler_experience_is_in_range"

const character_scientist_experience_is_in_range =
  "character_scientist_experience_is_in_range"

const character_explorer_experience_is_in_range =
  "character_explorer_experience_is_in_range"

/// The checks of the character_quest table (migrations 0021, 0026, 0028 and 0052), one for each limit of
/// the client's a quest row can break. A save one of them refuses answers
/// `QuestLogRefused` with the check's own name. The table's primary key and its
/// foreign key to the character are not among them: neither is a limit of the
/// client's, and a refused one is a refused place.
const quest_checks = [
  "character_quest_id_fits_15_bits",
  "character_quest_state_is_known",
  "character_quest_completed_has_a_time",
  "character_quest_active_has_its_entry",
  "character_quest_done_mask_fits_six_objectives",
  "character_quest_progress_fits_six_objectives",
  "character_quest_progress_fits_32_bits",
  "character_quest_timers_match_progress",
  "character_quest_times_are_not_negative",
  "character_quest_placeholder_is_not_negative",
  "character_quest_kill_mask_fits_7_bits",
  "character_quest_active_has_its_kill_mask",
  "character_quest_kill_mask_has_six_slots",
  "character_quest_used_match",
  "character_quest_used_objective_in_six",
  "character_quest_used_spawn_is_positive",
  "character_quest_active_has_its_used_objects",
]

/// The checks and the unique key of the character_action_slot table (migration 0049), the
/// checks of the character_ability_tier table (migration 0050) and those of the
/// character_action_amp table (migration 0051), one for each limit of the client's an action
/// slot row, a tier row or an AMP row can break. A save one of them refuses
/// answers `ActionSetRefused` with its own name. The tables' primary keys and their
/// foreign keys to the character are not among them: none is a limit of the client's, and
/// a refused one is a refused place.
const action_set_checks = [
  "character_action_slot_set_is_one_of_four",
  "character_action_slot_slot_is_one_of_twelve",
  "character_action_slot_ability_fits_the_message",
  "character_action_slot_one_place_per_ability",
  "character_ability_tier_set_is_one_of_four",
  "character_ability_tier_ability_fits_the_message",
  "character_ability_tier_is_above_the_first_and_fits_the_message",
  "character_action_amp_set_is_one_of_four",
  "character_action_amp_id_fits_the_message",
  "character_active_action_set_is_one_of_four",
]

/// The check of the character_action_set_unlock table (migration 0097) that an opened set is one
/// of the four, which a spend refused answers `SaveRefused` with.
const character_action_set_unlock_set_is_one_of_four =
  "character_action_set_unlock_set_is_one_of_four"

/// The check of the character_schematic table (migration 0055) that a recipe's id is above 0,
/// which a learn refused answers `SchematicRefused` with.
const character_schematic_id_is_positive = "character_schematic_id_is_positive"

/// The check of the character_taxi_node table (migration 0093) that a node's id fits the 14 bits
/// the client reads, which a save refused answers `TaxiNodeRefused` with.
const character_taxi_node_id_fits_14_bits = "character_taxi_node_id_fits_14_bits"

/// The checks of the character_tradeskill table (migration 0065): a tradeskill's id is above 0
/// and its experience is one 32-bit word. A save that a check refuses answers
/// `TradeskillsRefused` with the check's name.
const character_tradeskill_id_is_positive = "character_tradeskill_id_is_positive"

const character_tradeskill_experience_in_range =
  "character_tradeskill_experience_in_range"

/// The checks of the character_tradeskill_talent table (migration 0149): a tradeskill's id and a
/// bonus id are above 0 and a tier index is below 10. A change that a check refuses answers
/// `TalentsRefused` with the check's name.
const character_tradeskill_talent_tradeskill_is_positive =
  "character_tradeskill_talent_tradeskill_is_positive"

const character_tradeskill_talent_tier_is_one_of_ten =
  "character_tradeskill_talent_tier_is_one_of_ten"

const character_tradeskill_talent_bonus_is_positive =
  "character_tradeskill_talent_bonus_is_positive"

/// The checks of the character_achievement table (migration 0073): an achievement's id is above
/// 0, each of its two words is one 32-bit word and its completion time is not negative. A save
/// that a check refuses answers `AchievementsRefused` with the check's name.
const character_achievement_id_is_positive =
  "character_achievement_id_is_positive"

const character_achievement_word_a_in_range =
  "character_achievement_word_a_in_range"

const character_achievement_word_b_in_range =
  "character_achievement_word_b_in_range"

const character_achievement_completed_filetime_is_not_negative =
  "character_achievement_completed_filetime_is_not_negative"

/// The checks of the character_path_mission table (migration 0100) that a save can break: a
/// mission id is 1 to 32,767 and each of its two words is one 32-bit word. A save that a check
/// refuses answers `PathMissionsRefused` with the check's name.
const character_path_mission_id_in_range = "character_path_mission_id_in_range"

const character_path_mission_objective_word_in_range =
  "character_path_mission_objective_word_in_range"

const character_path_mission_state_word_in_range =
  "character_path_mission_state_word_in_range"

/// The foreign key and the checks of the character_friendship table (migration 0074) that an add
/// can break: the character the entry names exists, it is not the owner and the note fits the
/// client's text rule. A write one of them refuses answers `FriendshipRefused` with its name.
/// The type's check is not among them, because the request holds a `FriendshipType` and no
/// other number reaches the statement. The primary key, the unique key of the pair and the
/// check of the id are not among them either: an add of a pair that has its entry stores
/// nothing and the identity makes every id, and the owner's foreign key cannot break while the
/// owner's row is locked and found.
const character_friendship_other_character_exists =
  "character_friendship_other_character_exists"

const character_friendship_not_self = "character_friendship_not_self"

const character_friendship_note_fits_the_client =
  "character_friendship_note_fits_the_client"

/// The checks and foreign keys of the custom chat channel tables that a write answers
/// `ChatConstraintRefused` for: a name or a password the table's limits refuse, and a character
/// that does not exist (a join whose member row names it). The other keys cannot break: the
/// identity makes each channel's id, the name is looked up under a lock before it is inserted,
/// the one-owner index and the owner-is-not-moderator check hold because the statements clear a
/// flag before they set the other, and a member row's channel is the row found or made in the
/// same statement.
const character_chat_channel_name_fits = "character_chat_channel_name_fits"

const character_chat_channel_password_fits =
  "character_chat_channel_password_fits"

const character_chat_member_character_exists =
  "character_chat_member_character_exists"

/// The check of the character table (migration 0061) that a bind point's id fits 16 bits, which
/// a bind refused answers `BindRefused` with.
const character_bind_point_id_is_16_bits = "character_bind_point_id_is_16_bits"

/// The check of the residence table (migration 0075) that a residence's property id is 1 or more,
/// which a settle refused answers `ResidenceRefused` with.
const residence_property_id_is_positive = "residence_property_id_is_positive"

/// The check of the character_title table (migration 0079) that a title's id fits the 14 bits
/// of the client's title id, which a title save refused answers `TitleRefused` with.
const character_title_id_fits_14_bits = "character_title_id_fits_14_bits"

/// The checks of the character_supply_satchel table (migration 0084) that a count fits the 16
/// bits of the client's count and a material is one of its 512, which a purchase or a take of a
/// drop that breaks one is answered `SaveRefused` with.
const character_supply_satchel_count_fits_16_bits =
  "character_supply_satchel_count_fits_16_bits"

const character_supply_satchel_material_below_512 =
  "character_supply_satchel_material_below_512"

/// The check of the character table (migration 0085) that the shown title's id fits the 14 bits
/// of the client's title id, which a shown title save refused answers `TitleRefused` with.
const character_shown_title_id_fits_14_bits =
  "character_shown_title_id_fits_14_bits"

/// The checks of the key binding tables and of the character's key set (migration 0095) that a
/// number fits the 32 bits of the client's value, an action id its 14 bits and the kind of set is
/// 3 or 4, which a key set save refused answers `KeySetRefused` with.
const account_key_binding_words_fit_32_bits =
  "account_key_binding_words_fit_32_bits"

const character_key_binding_words_fit_32_bits =
  "character_key_binding_words_fit_32_bits"

const account_key_binding_action_id_fits_14_bits =
  "account_key_binding_action_id_fits_14_bits"

const character_key_binding_action_id_fits_14_bits =
  "character_key_binding_action_id_fits_14_bits"

const character_input_key_set_is_3_or_4 = "character_input_key_set_is_3_or_4"

/// Every constraint or unique index the worker answers for by name. The schema
/// holds each by this name, which a test reads from the catalogue.
pub fn mapped_constraints() -> List(String) {
  [
    character_name_unique,
    character_name_follows_rule_0,
    character_health_is_not_negative,
    character_experience_is_not_negative,
    character_rest_experience_is_not_negative,
    character_soldier_experience_is_in_range,
    character_settler_experience_is_in_range,
    character_scientist_experience_is_in_range,
    character_explorer_experience_is_in_range,
    character_schematic_id_is_positive,
    character_action_set_unlock_set_is_one_of_four,
    character_taxi_node_id_fits_14_bits,
    character_tradeskill_id_is_positive,
    character_tradeskill_experience_in_range,
    character_tradeskill_talent_tradeskill_is_positive,
    character_tradeskill_talent_tier_is_one_of_ten,
    character_tradeskill_talent_bonus_is_positive,
    character_achievement_id_is_positive,
    character_achievement_word_a_in_range,
    character_achievement_word_b_in_range,
    character_achievement_completed_filetime_is_not_negative,
    character_path_mission_id_in_range,
    character_path_mission_objective_word_in_range,
    character_path_mission_state_word_in_range,
    character_friendship_other_character_exists,
    character_friendship_not_self,
    character_friendship_note_fits_the_client,
    character_bind_point_id_is_16_bits,
    residence_property_id_is_positive,
    character_title_id_fits_14_bits,
    character_supply_satchel_count_fits_16_bits,
    character_supply_satchel_material_below_512,
    character_shown_title_id_fits_14_bits,
    character_chat_channel_name_fits,
    character_chat_channel_password_fits,
    character_chat_member_character_exists,
    account_key_binding_words_fit_32_bits,
    character_key_binding_words_fit_32_bits,
    account_key_binding_action_id_fits_14_bits,
    character_key_binding_action_id_fits_14_bits,
    character_input_key_set_is_3_or_4,
    guild_requests.guild_name_per_type,
    guild_requests.guild_rank_name,
    ..list.append(quest_checks, action_set_checks)
  ]
}

/// What one worker is started with: a rule's ask and how to answer it, or the
/// probe `main` makes to know the database answers.
pub type Job {
  /// `ends_at_ms` is the monotonic time at which the asker ends the worker.
  Job(request: Request, ends_at_ms: Int, reply: fn(Answer) -> Nil)
  Probe(reply: fn(Probed) -> Nil)
}

/// What the probe's reads found. The probe is no rule's request, so it has no
/// `Answer` of its own and no recorded rule can hold it.
pub type Probed {
  /// `select 1` returned its row, and the migrations the database recorded
  /// were read after it.
  Reached(recorded: Recorded)
  /// The pool could not run it: no connection yet, a connection lost, a query
  /// that timed out, or no pool running.
  Unreached
}

/// The store's factory supervisor as a permanent child of the server's
/// supervisor, registered as `name`, its workers running on `pool`.
pub fn supervised(
  name name: Name(factory_supervisor.Message(Job, Nil)),
  pool pool: pog.Connection,
) -> ChildSpecification(factory_supervisor.Supervisor(Job, Nil)) {
  factory_supervisor.worker_child(fn(job: Job) { start_worker(job, pool) })
  |> factory_supervisor.named(name)
  |> factory_supervisor.restart_strategy(supervision.Temporary)
  // A temporary worker is never restarted, so this limit is never reached.
  |> factory_supervisor.restart_tolerance(intensity: 1, period: 5)
  // A worker traps no exits, so it ends the moment it is told to.
  |> factory_supervisor.timeout(ms: 1000)
  |> factory_supervisor.supervised
  |> supervision.restart(supervision.Permanent)
}

/// Starts a worker for one ask, for an asker's directory: `Error(Nil)` when
/// the store's supervisor is not running or will not start the worker, else
/// `ToWorker` with the worker the asker monitors and ends at `deadline`, the ask's deadline
/// as the directory is given it: a moment on the node's monotonic clock, not a time from now.
pub fn ask(
  store store: Name(factory_supervisor.Message(Job, Nil)),
  request request: Request,
  deadline due: Deadline,
  reply reply: fn(Answer) -> Nil,
) -> Result(Sent, Nil) {
  service.start_child(
    supervisor: store,
    argument: Job(request:, ends_at_ms: deadline.ends_at_ms(due), reply:),
  )
  |> service.sent_to_worker
}

/// Starts a worker for the probe, for the readiness ask
/// (genesis_prime/platform/readiness): `Error(Nil)` when the store's supervisor is not
/// running or will not start the worker, else `ToWorker` with the worker the
/// asker monitors and ends at its deadline. The worker runs `select 1` on the
/// pool, then reads the recorded migrations, and answers `Reached` or
/// `Unreached`; any other database error is a bug and ends the worker, as it
/// does for a request.
pub fn probe(
  store store: Name(factory_supervisor.Message(Job, Nil)),
  reply reply: fn(Probed) -> Nil,
) -> Result(Sent, Nil) {
  service.start_child(supervisor: store, argument: Probe(reply:))
  |> service.sent_to_worker
}

/// Runs the probe on a pool that no store serves, as the content load's wait for
/// the database does before the tree exists: a process of its own, not linked to
/// the asker, runs the same two queries and answers `Reached` or `Unreached`;
/// the asker monitors it and ends it at its deadline (`ToWorker`).
pub fn probe_pool(
  pool pool: pog.Connection,
  reply reply: fn(Probed) -> Nil,
) -> Result(Sent, Nil) {
  Ok(ToWorker(pid: process.spawn_unlinked(fn() { reply(probed(pool)) })))
}

/// Spawns the worker and returns at once, so the supervisor's start call
/// waits for no work; the worker runs its query after.
fn start_worker(job: Job, pool: pog.Connection) -> actor.StartResult(Nil) {
  let pid = process.spawn(fn() { run(job, pool) })
  Ok(actor.Started(pid:, data: Nil))
}

/// Runs the job on the pool, answers the asker and ends.
fn run(job: Job, pool: pog.Connection) -> Nil {
  case job {
    Job(request:, ends_at_ms:, reply:) ->
      reply(run_request(request, Pool(connection: pool, ends_at_ms:)))
    Probe(reply:) -> reply(probed(pool))
  }
}

/// Runs the probe's two queries, so the pool being away is `Unreached`:
/// `select 1`, through the same `query` the requests use, then the read of the
/// recorded migrations.
fn probed(pool: pog.Connection) -> Probed {
  case unit_of_work.query(fn() { sql.select_one(pool) }) {
    Ok(_) ->
      case recorded(pool) {
        Ok(recorded) -> Reached(recorded:)
        Error(Nil) -> Unreached
      }
    Error(Nil) -> Unreached
  }
}

/// What the database recorded of the migrations it ran: its rows, `NoRecord`
/// when it has no `schema_migration` table (Postgres's `undefined_table`,
/// 42P01), `NotOnSearchPath` when that error comes while the table exists in the
/// `migration` schema (the connection's `search_path` setting is missing), or
/// `Unreadable` with the error of any other failure of the read, since the
/// database answered and what it holds cannot be told. `Error(Nil)` when the
/// database is away.
fn recorded(pool: pog.Connection) -> Result(Recorded, Nil) {
  case unit_of_work.attempt(fn() { sql.list_migrations(pool) }) {
    Ok(rows) ->
      Ok(
        Recorded(
          list.map(rows, fn(row) {
            Migration(name: row.name, sha256: row.sha256)
          }),
        ),
      )
    Error(Unreachable) -> Error(Nil)
    Error(Unexpected(error: pog.PostgresqlError(code: "42P01", ..))) ->
      record_missing(pool)
    Error(Unexpected(error:)) | Error(Refused(error:, ..)) ->
      Ok(Unreadable(reason: describe_query_error(error)))
  }
}

/// Tells a database with no record table (`NoRecord`) from one whose record the connection
/// cannot see by its plain name (`NotOnSearchPath`), by asking for the table with its schema.
fn record_missing(pool: pog.Connection) -> Result(Recorded, Nil) {
  let in_migration_schema =
    pog.query("select to_regclass('migration.schema_migration') is not null")
    |> pog.returning(decode.at([0], decode.bool))
  case unit_of_work.attempt(fn() { pog.execute(in_migration_schema, pool) }) {
    Ok([True]) -> Ok(NotOnSearchPath)
    Ok(_) -> Ok(NoRecord)
    Error(Unreachable) -> Error(Nil)
    Error(Unexpected(error:)) | Error(Refused(error:, ..)) ->
      Ok(Unreadable(reason: describe_query_error(error)))
  }
}

/// The error as a sentence for the log: what Postgres or pog said.
pub fn describe_query_error(error: pog.QueryError) -> String {
  case error {
    pog.PostgresqlError(code:, name:, message:) ->
      name <> " (" <> code <> "): " <> message
    pog.ConstraintViolated(message:, ..) -> message
    pog.UnexpectedArgumentCount(..)
    | pog.UnexpectedArgumentType(..)
    | pog.UnexpectedResultType(..) -> "the query and the table do not match"
    pog.ConnectionUnavailable -> "no connection to the database"
    pog.QueryTimeout -> "the query timed out"
  }
}

/// Runs the ask's query on the pool. `Error(Nil)` is the database being away,
/// the failure every request shares, which the asker is told as `Unavailable`.
fn run_request(request: Request, pool: Pool) -> Answer {
  let answer = case request {
    Login(request: FindAccount(login_name:)) ->
      find_account(pool, login_name)
      |> result.map(ForLogin)
    Select(request:) ->
      select(pool, request)
      |> result.map(ForSelect)
    World(request:) ->
      world(pool, request)
      |> result.map(ForWorld)
    Move(request:) ->
      move(pool, request)
      |> result.map(ForMove)
    Items(request:) ->
      items(pool, request)
      |> result.map(ForItems)
    Schematics(request:) ->
      schematics(pool, request)
      |> result.map(ForSchematics)
    store.AccountItems(request:) ->
      account_items(pool, request)
      |> result.map(store.ForAccountItems)
    store.TaxiNodes(request:) ->
      taxi_nodes(pool, request)
      |> result.map(store.ForTaxiNodes)
    Tradeskills(request:) ->
      tradeskills(pool, request)
      |> result.map(ForTradeskills)
    store.Talents(request:) ->
      talents(pool, request)
      |> result.map(store.ForTalents)
    store.GridCraft(request:) ->
      grid_craft(pool, request)
      |> result.map(store.ForGridCraft)
    Achievements(request:) ->
      achievements(pool, request)
      |> result.map(ForAchievements)
    PathMissions(request:) ->
      path_missions(pool, request)
      |> result.map(ForPathMissions)
    store.Titles(request:) ->
      titles(pool, request)
      |> result.map(store.ForTitles)
    store.Costumes(request:) ->
      costume_requests.run(pool:, request:)
      |> result.map(store.ForCostumes)
    store.Stylist(request:) ->
      look_requests.run(pool:, request:)
      |> result.map(store.ForStylist)
    Bind(request:) ->
      bind(pool, request)
      |> result.map(ForBind)
    Friendships(request:) ->
      friendships(pool, request)
      |> result.map(ForFriendships)
    store.AccountFriends(request:) ->
      account_friends(pool, request)
      |> result.map(store.ForAccountFriends)
    store.Neighbours(request:) ->
      neighbours(pool, request)
      |> result.map(store.ForNeighbours)
    store.Mail(request:) ->
      mail(pool, request)
      |> result.map(store.ForMail)
    store.Support(request:) ->
      support(pool, request)
      |> result.map(store.ForSupport)
    store.OwnStatusWrite(request:) ->
      own_status_saved(pool:, request:)
      |> result.map(store.ForOwnStatus)
    store.KeySets(request:) ->
      key_sets(pool, request)
      |> result.map(store.ForKeySets)
    store.Chat(request:) ->
      chat(pool, request)
      |> result.map(store.ForChat)
    Info(request:) ->
      info(pool, request)
      |> result.map(ForInfo)
    store.Residence(request:) ->
      residence(pool, request)
      |> result.map(store.ForResidence)
    store.Homes(request:) ->
      homes(pool, request)
      |> result.map(store.ForHomes)
    store.Decor(request:) ->
      decor(pool, request)
      |> result.map(store.ForDecor)
    store.Guilds(request:) ->
      guild_requests.run(pool, request) |> result.map(store.ForGuilds)
    store.Market(request:) ->
      market_requests.run(pool, request) |> result.map(store.ForMarket)
    store.AuctionHouse(request:) ->
      auction_requests.run(pool, request) |> result.map(store.ForAuctionHouse)
  }
  result.unwrap(answer, Unavailable)
}

/// Runs one of the player's learned recipes' requests: one transaction, the character's row
/// lock (lock_character_for_save.sql) and then learn_character_schematic.sql, which names the
/// account, the character and the epoch. The list stored is `Learned` with the ids the statement
/// added, a character another login holds `NotHeld`, and a refusal of the id check
/// `SchematicRefused`; `Error(Nil)` when the database is away.
fn schematics(
  pool: Pool,
  request: SchematicsRequest,
) -> Result(SchematicsAnswer, Nil) {
  let LearnSchematic(
    account_id:,
    character_id:,
    session_epoch:,
    tradeskill_schematic2_ids:,
  ) = request
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let attempted =
    locked(pool:, account_id:, character_id:, statement: fn(connection) {
      sql.learn_character_schematic(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        tradeskill_schematic2_ids,
      )
    })
  one_row_answer(
    attempted,
    answer: fn(row) {
      case row {
        sql.LearnCharacterSchematicRow(held: 0, ..) -> NotHeld
        sql.LearnCharacterSchematicRow(held: _, added:) -> Learned(added:)
      }
    },
    refused: SchematicRefused,
  )
}

/// Runs `EndRentals`: one transaction, the character's row lock and then
/// end_character_rentals.sql, which names the account, the character and the epoch.
fn end_rentals(
  pool pool: Pool,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  ended_by_unix_ms ended_by_unix_ms: Int,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.end_character_rentals(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      ended_by_unix_ms,
    )
  })
  |> one_row_answer(
    answer: fn(row) {
      case row {
        sql.EndCharacterRentalsRow(held: 0) -> ItemsNotSaved
        sql.EndCharacterRentalsRow(..) -> ItemsSaved
      }
    },
    refused: SaveRefused,
  )
}

/// Runs the player's flight path node save: one transaction, the character's row lock
/// (lock_character_for_save.sql) and then save_character_taxi_node.sql, which names the account,
/// the character and the epoch. A node stored is `TaxiNodeSaved`, one already stored
/// `TaxiNodeAlreadyStored`, a character another login holds `TaxiNodeNotHeld`, and a refusal of
/// the id check `TaxiNodeRefused`; `Error(Nil)` when the database is away.
fn taxi_nodes(
  pool: Pool,
  request: store.TaxiNodesRequest,
) -> Result(store.TaxiNodesAnswer, Nil) {
  let store.SaveTaxiNode(
    account_id:,
    character_id:,
    session_epoch:,
    taxi_node_id:,
  ) = request
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let attempted =
    locked(pool:, account_id:, character_id:, statement: fn(connection) {
      sql.save_character_taxi_node(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        taxi_node_id,
      )
    })
  one_row_answer(
    attempted,
    answer: fn(row) {
      case row {
        sql.SaveCharacterTaxiNodeRow(held: 0, ..) -> store.TaxiNodeNotHeld
        sql.SaveCharacterTaxiNodeRow(held: _, added: 0) ->
          store.TaxiNodeAlreadyStored
        sql.SaveCharacterTaxiNodeRow(held: _, added: _) -> store.TaxiNodeSaved
      }
    },
    refused: store.TaxiNodeRefused,
  )
}

/// Runs the player's tradeskill save: one transaction, the character's row lock
/// (lock_character_for_save.sql) and then save_character_tradeskills.sql, which names the
/// account, the character, the epoch and the entries. Entries stored are `TradeskillsSaved`,
/// entries every row already holds `TradeskillsAlreadyStored`, a character another login holds
/// `TradeskillsNotHeld`, and a refusal of a check `TradeskillsRefused` (the transaction rolled
/// back, so no entry of the save is stored); `Error(Nil)` when the database is away.
fn tradeskills(
  pool: Pool,
  request: TradeskillsRequest,
) -> Result(TradeskillsAnswer, Nil) {
  let SaveTradeskills(account_id:, character_id:, session_epoch:, changes:) =
    request
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let attempted =
    locked(pool:, account_id:, character_id:, statement: fn(connection) {
      sql.save_character_tradeskills(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        list.map(changes, fn(entry) { entry.tradeskill_id }),
        list.map(changes, fn(entry) { entry.experience }),
        list.map(changes, fn(entry) { entry.active }),
      )
    })
  one_row_answer(
    attempted,
    answer: fn(row) {
      case row {
        sql.SaveCharacterTradeskillsRow(held: 0, ..) -> TradeskillsNotHeld
        sql.SaveCharacterTradeskillsRow(held: _, stored: 0) ->
          TradeskillsAlreadyStored
        sql.SaveCharacterTradeskillsRow(held: _, stored: _) -> TradeskillsSaved
      }
    },
    refused: TradeskillsRefused,
  )
}

/// Runs a change of the player's picked talents. A pick is one transaction under the character's
/// row lock (save_character_talent.sql). A reset is one too (reset_character_talents.sql, then
/// set_currency.sql): unless the statement removes exactly the picks priced, which are all the
/// tradeskill has, and the amount held is the one the price was taken from, it rolls back
/// (`TalentsNotReset`). A character another login holds is `TalentsNotHeld`, a refusal of a
/// check `TalentsRefused`, and `Error(Nil)` the database being away.
fn talents(
  pool: Pool,
  request: store.TalentsRequest,
) -> Result(store.TalentsAnswer, Nil) {
  case request {
    store.PickTalent(
      account_id: AccountId(account_id),
      character_id:,
      session_epoch:,
      pick:,
    ) -> {
      let character_id = store.character_id_number(character_id)
      let attempted =
        locked(pool:, account_id:, character_id:, statement: fn(connection) {
          sql.save_character_talent(
            connection,
            character_id,
            account_id,
            store.session_epoch_number(session_epoch),
            pick.tradeskill_id,
            pick.tier_index,
            pick.bonus_id,
          )
        })
      one_row_answer(
        attempted,
        answer: fn(row) {
          case row {
            sql.SaveCharacterTalentRow(held: 0, ..) -> store.TalentsNotHeld
            sql.SaveCharacterTalentRow(stored: 1, ..) -> store.TalentPicked
            sql.SaveCharacterTalentRow(same: 1, ..) -> store.TalentAlreadyPicked
            sql.SaveCharacterTalentRow(..) -> store.TalentTierTaken
          }
        },
        refused: store.TalentsRefused,
      )
    }
    store.ResetTalents(
      account_id: AccountId(account_id),
      character_id:,
      session_epoch:,
      tradeskill_id:,
      picks:,
      price:,
    ) -> {
      let character_id = store.character_id_number(character_id)
      let session_epoch = store.session_epoch_number(session_epoch)
      let priced = list.length(picks)
      use connection <- unit_of_work.on_character_lock(
        pool:,
        account_id:,
        character_id:,
        not_held: store.TalentsNotReset,
        refused: store.TalentsRefused,
      )
      use counted <- result.try(
        unit_of_work.changed(sql.reset_character_talents(
          connection,
          character_id,
          account_id,
          session_epoch,
          tradeskill_id,
          list.map(picks, fn(pick) { pick.tier_index }),
          list.map(picks, fn(pick) { pick.bonus_id }),
        )),
      )
      use <- bool.guard(counted.held == 0, Ok(store.TalentsNotHeld))
      use <- bool.guard(
        counted.stored != priced || counted.removed != priced,
        Error(Unchanged),
      )
      use _ <- result.try(
        set_currencies(
          connection:,
          account_id:,
          character_id:,
          session_epoch:,
          currencies: [price],
        ),
      )
      Ok(store.TalentsReset(amount: price.after))
    }
  }
}

/// Runs one save of a grid craft: one transaction under the character's row lock, which rolls
/// back whole when a statement returns no row (`CraftNotSaved`), and when the database refuses it
/// for a constraint (`CraftRefused`); `Error(Nil)` when the database is away.
fn grid_craft(
  pool: Pool,
  request: store.GridCraftRequest,
) -> Result(store.GridCraftAnswer, Nil) {
  case request {
    store.StartCraft(
      account_id: AccountId(account_id),
      character_id:,
      session_epoch:,
      tradeskill_id:,
      experience:,
      tradeskill_schematic2_id:,
      craft_count:,
      socket_groups:,
      taken:,
      satchel_out:,
    ) -> {
      let character_id = store.character_id_number(character_id)
      locked_pair(
        pool:,
        account_id:,
        character_id:,
        first: fn(connection) {
          craft_statement(
            connection:,
            account_id:,
            character_id:,
            session_epoch:,
            tradeskill_id:,
            experience:,
            experience_after: experience,
            taken:,
            satchel: satchel_out,
            placed: [],
          )
        },
        then: fn(connection) {
          sql.insert_current_craft(
            connection,
            character_id,
            account_id,
            store.session_epoch_number(session_epoch),
            tradeskill_schematic2_id,
            craft_count,
            socket_groups,
          )
        },
      )
      |> grid_craft_answer(saved: fn(row, _) {
        store.CraftStarted(row.craft_id)
      })
    }
    store.AddAdditive(
      account_id: AccountId(account_id),
      character_id:,
      session_epoch:,
      craft_id:,
      additive_count:,
      credits_held:,
      credits_after:,
      marker:,
    ) -> {
      let character_id = store.character_id_number(character_id)
      let epoch = store.session_epoch_number(session_epoch)
      locked_pair(
        pool:,
        account_id:,
        character_id:,
        first: fn(connection) {
          sql.set_currency(
            connection,
            character_id,
            account_id,
            epoch,
            currency_kind.credits_type,
            credits_held,
            credits_after,
          )
        },
        then: fn(connection) {
          sql.move_craft_marker(
            connection,
            character_id,
            account_id,
            epoch,
            craft_id,
            additive_count,
            grid_point.x(marker),
            grid_point.y(marker),
          )
        },
      )
      |> grid_craft_answer(saved: fn(_, _) { store.AdditiveAdded })
    }
    store.FinishCraft(
      account_id: AccountId(account_id),
      character_id:,
      session_epoch:,
      craft_id:,
      additive_count:,
      tradeskill_id:,
      experience:,
      experience_after:,
      satchel_in:,
      placed:,
      centres:,
      found:,
    ) -> {
      let character_id = store.character_id_number(character_id)
      use <- bool.lazy_guard(
        when: !list.all(satchel_in, fn(change) { change.after > change.held }),
        return: fn() {
          panic as "a finish takes no material: the start took them"
        },
      )
      locked_pair(
        pool:,
        account_id:,
        character_id:,
        first: fn(connection) {
          sql.delete_current_craft(
            connection,
            character_id,
            account_id,
            store.session_epoch_number(session_epoch),
            craft_id,
            additive_count,
          )
        },
        then: fn(connection) {
          use _ <- result.try(kept_discoveries(
            connection:,
            character_id:,
            centres:,
            found:,
          ))
          craft_statement(
            connection:,
            account_id:,
            character_id:,
            session_epoch:,
            tradeskill_id:,
            experience:,
            experience_after:,
            taken: [],
            satchel: satchel_in,
            placed:,
          )
        },
      )
      |> grid_craft_answer(saved: fn(first, rest) {
        store.CraftFinished(made: made_items([first, ..rest]))
      })
    }
    store.FinishCircuit(
      account_id: AccountId(account_id),
      character_id:,
      session_epoch:,
      craft_id:,
      credits_held:,
      credits_after:,
      tradeskill_id:,
      experience:,
      experience_after:,
      taken:,
      satchel:,
      placed:,
    ) -> {
      let character_id = store.character_id_number(character_id)
      let epoch = store.session_epoch_number(session_epoch)
      locked_pair(
        pool:,
        account_id:,
        character_id:,
        first: fn(connection) {
          sql.delete_current_craft(
            connection,
            character_id,
            account_id,
            epoch,
            craft_id,
            0,
          )
        },
        then: fn(connection) {
          use paid <- result.try(sql.set_currency(
            connection,
            character_id,
            account_id,
            epoch,
            currency_kind.credits_type,
            credits_held,
            credits_after,
          ))
          use <- bool.guard(paid.rows == [], Ok(pog.Returned(0, [])))
          // The core may come from the realm's shared bank.
          banked(
            connection:,
            account_id:,
            character_id:,
            named: list.map(taken, fn(stack) { stack.location }),
            run: fn() {
              craft_statement(
                connection:,
                account_id:,
                character_id:,
                session_epoch:,
                tradeskill_id:,
                experience:,
                experience_after:,
                taken:,
                satchel:,
                placed:,
              )
            },
          )
        },
      )
      |> grid_craft_answer(saved: fn(first, rest) {
        store.CraftFinished(made: made_items([first, ..rest]))
      })
    }
    store.AbandonCraft(
      account_id: AccountId(account_id),
      character_id:,
      session_epoch:,
      craft_id:,
      additive_count:,
    ) -> {
      let character_id = store.character_id_number(character_id)
      locked(pool:, account_id:, character_id:, statement: fn(connection) {
        sql.delete_current_craft(
          connection,
          character_id,
          account_id,
          store.session_epoch_number(session_epoch),
          craft_id,
          additive_count,
        )
      })
      |> grid_craft_answer(saved: fn(_, _) { store.CraftAbandoned })
    }
  }
}

/// What a grid craft's finish keeps of hidden recipes, in its transaction: each circle the
/// character holds none of yet, and the recipe it found, when it found one.
fn kept_discoveries(
  connection connection: pog.Connection,
  character_id character_id: Int,
  centres centres: List(store.HiddenCentre),
  found found: Option(Int),
) -> Result(Nil, pog.QueryError) {
  use _ <- result.try(
    stored_unless_empty(
      list.map(centres, fn(kept) { kept.tradeskill_schematic2_id }),
      fn(variants) {
        sql.insert_hidden_centres(
          connection,
          character_id,
          variants,
          list.map(centres, fn(kept) { grid_point.x(kept.centre) }),
          list.map(centres, fn(kept) { grid_point.y(kept.centre) }),
        )
      },
    ),
  )
  stored_unless_empty(option.values([found]), fn(recipes) {
    sql.learn_character_schematics(connection, character_id, recipes)
  })
}

/// The answer to a grid craft's save from what its statements gave.
fn grid_craft_answer(
  attempted: Result(List(row), Failure),
  saved saved: fn(row, List(row)) -> store.GridCraftAnswer,
) -> Result(store.GridCraftAnswer, Nil) {
  rows_answer(
    attempted,
    saved:,
    not_saved: store.CraftNotSaved,
    refused: store.CraftRefused,
  )
}

/// Two statements on a character in one transaction under its row lock: the second runs only when
/// the first returned a row, and both roll back unless each returns one. Gives the second's rows,
/// none when they rolled back for returning none.
fn locked_pair(
  pool pool: Pool,
  account_id account_id: Int,
  character_id character_id: Int,
  first first: fn(pog.Connection) ->
    Result(pog.Returned(before), pog.QueryError),
  then then: fn(pog.Connection) -> Result(pog.Returned(row), pog.QueryError),
) -> Result(List(row), Failure) {
  unit_of_work.attempt_transaction(fn() {
    unit_of_work.in_unit(pool, fn(connection) {
      use _ <- result.try(
        sql.lock_character_for_save(connection, character_id, account_id)
        |> result.map_error(Failed),
      )
      use before <- result.try(first(connection) |> result.map_error(Failed))
      use <- bool.guard(before.rows == [], Error(Unchanged))
      use after <- result.try(then(connection) |> result.map_error(Failed))
      use <- bool.guard(after.rows == [], Error(Unchanged))
      Ok(after)
    })
  })
}

/// Runs the player's achievement save: one transaction, the character's row lock
/// (lock_character_for_save.sql) and then save_character_achievements.sql, which names the
/// account, the character, the epoch and the entries. Entries stored are `AchievementsSaved`,
/// entries that change no row `AchievementsAlreadyStored`, a character another login holds
/// `AchievementsNotHeld`, and a refusal of a check `AchievementsRefused` (the transaction rolled
/// back, so no entry of the save is stored); `Error(Nil)` when the database is away.
fn achievements(
  pool: Pool,
  request: AchievementsRequest,
) -> Result(AchievementsAnswer, Nil) {
  let SaveAchievements(account_id:, character_id:, session_epoch:, changes:) =
    request
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let attempted =
    locked(pool:, account_id:, character_id:, statement: fn(connection) {
      sql.save_character_achievements(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        list.map(changes, fn(entry) { entry.achievement_id }),
        list.map(changes, fn(entry) { entry.word_a }),
        list.map(changes, fn(entry) { entry.word_b }),
        list.map(changes, fn(entry) { entry.completed_filetime }),
      )
    })
  one_row_answer(
    attempted,
    answer: fn(row) {
      case row {
        sql.SaveCharacterAchievementsRow(held: 0, ..) -> AchievementsNotHeld
        sql.SaveCharacterAchievementsRow(held: _, stored: 0) ->
          AchievementsAlreadyStored
        sql.SaveCharacterAchievementsRow(held: _, stored: _) ->
          AchievementsSaved
      }
    },
    refused: AchievementsRefused,
  )
}

/// Runs the player's path mission save: one transaction, the character's row lock
/// (lock_character_for_save.sql) and then save_character_path_missions.sql, which names the
/// account, the character, the epoch, the rows and the four path experience totals, so a
/// completed mission and the experience it gave are stored together. Values stored are
/// `PathMissionsSaved`, values the database already holds `PathMissionsAlreadyStored`, a
/// character another login holds `PathMissionsNotHeld`, and a refusal of a check
/// `PathMissionsRefused` (the transaction rolled back); `Error(Nil)` when the database is away.
fn path_missions(
  pool: Pool,
  request: PathMissionsRequest,
) -> Result(PathMissionsAnswer, Nil) {
  case request {
    SavePathMissions(
      account_id:,
      character_id:,
      session_epoch:,
      missions:,
      path_experience:,
    ) ->
      saved_path_missions(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        missions:,
        path_experience:,
      )
    store.ClaimPathReward(
      account_id:,
      character_id:,
      session_epoch:,
      path_reward_id:,
      placed:,
    ) ->
      claim_path_reward(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        path_reward_id:,
        placed:,
      )
  }
}

fn saved_path_missions(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  missions missions: List(store.HeldPathMission),
  path_experience path_experience: store.PathExperience,
) -> Result(PathMissionsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let attempted =
    locked(pool:, account_id:, character_id:, statement: fn(connection) {
      sql.save_character_path_missions(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        list.map(missions, fn(row) { row.path_mission_id }),
        list.map(missions, fn(row) { row.completed }),
        list.map(missions, fn(row) { row.objective_word }),
        list.map(missions, fn(row) { row.state_word }),
        path_experience.soldier,
        path_experience.settler,
        path_experience.scientist,
        path_experience.explorer,
      )
    })
  one_row_answer(
    attempted,
    answer: fn(row) {
      case row {
        sql.SaveCharacterPathMissionsRow(held: 0, ..) -> PathMissionsNotHeld
        sql.SaveCharacterPathMissionsRow(held: _, stored: 0) ->
          PathMissionsAlreadyStored
        sql.SaveCharacterPathMissionsRow(held: _, stored: _) ->
          PathMissionsSaved
      }
    },
    refused: PathMissionsRefused,
  )
}

/// Runs a path reward's claim: one transaction, the character's row lock and then
/// claim_path_reward.sql, which stores the ledger row and the item together. An item made is
/// `PathRewardPaid`, a reward the ledger holds already `PathMissionsAlreadyStored`, a
/// character another login holds or a stack no longer as held `PathMissionsNotHeld`, and a
/// refusal of a check or of a taken place `PathMissionsRefused`; `Error(Nil)` when the database
/// is away.
fn claim_path_reward(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  path_reward_id path_reward_id: Int,
  placed placed: store.Placed,
) -> Result(PathMissionsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let columns = stack_columns(placed: [placed])
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.claim_path_reward(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      path_reward_id,
      columns.grown_guids,
      columns.grown_item2_ids,
      columns.grown_held_counts,
      columns.grown_new_counts,
      columns.made_item2_ids,
      columns.made_locations,
      columns.made_bag_indexes,
      columns.made_stack_counts,
      columns.made_words.random_stats,
      columns.made_words.charges,
      columns.made_words.item_flags,
      columns.made_words.expires_at_unix_ms,
    )
  })
  |> rows_answer(
    saved: fn(first, rest) {
      case first.stored {
        False -> PathMissionsAlreadyStored
        True ->
          store.PathRewardPaid(
            made: list.filter_map([first, ..rest], fn(made) {
              item_rows.made_item(
                item_guid: made.item_guid,
                item2_id: made.item2_id,
                location: made.location,
                bag_index: made.bag_index,
                stack_count: made.stack_count,
                random_stats: made.random_stats,
                charges: made.charges,
                item_flags: made.item_flags,
                expires_at_unix_ms: made.expires_at_unix_ms,
                crafted: None,
              )
            }),
          )
      }
    },
    not_saved: PathMissionsNotHeld,
    refused: PathMissionsRefused,
  )
}

/// Runs the player's title save: one transaction, the character's row lock
/// (lock_character_for_save.sql) and then save_character_titles.sql, which names the account,
/// the character, the epoch, the title and the time it was received. A title stored is `TitleSaved`, one the character
/// owns already `TitleAlreadyStored`, a character another login holds `TitleNotHeld`, and a
/// refusal of a check `TitleRefused` (the transaction rolled back); `Error(Nil)` when the
/// database is away. A save of the shown title is the same transaction with its own statement
/// (`shown_title_saved`).
fn titles(
  pool: Pool,
  request: store.TitlesRequest,
) -> Result(store.TitlesAnswer, Nil) {
  case request {
    store.SaveTitle(
      account_id:,
      character_id:,
      session_epoch:,
      title_id:,
      received_unix_seconds:,
    ) ->
      title_saved(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        title_id:,
        received_unix_seconds:,
      )
    store.RevokeTitle(account_id:, character_id:, session_epoch:, title_id:) ->
      title_revoked(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        title_id:,
      )
    store.SaveShownTitle(account_id:, character_id:, session_epoch:, title_id:) ->
      shown_title_saved(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        title_id:,
      )
  }
}

fn title_saved(
  pool pool: Pool,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  title_id title_id: Int,
  received_unix_seconds received_unix_seconds: Int,
) -> Result(store.TitlesAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let attempted =
    locked(pool:, account_id:, character_id:, statement: fn(connection) {
      sql.save_character_titles(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        title_id,
        received_unix_seconds,
      )
    })
  one_row_answer(
    attempted,
    answer: fn(row) {
      case row {
        sql.SaveCharacterTitlesRow(held: 0, ..) -> store.TitleNotHeld
        sql.SaveCharacterTitlesRow(held: _, stored: 0) ->
          store.TitleAlreadyStored
        sql.SaveCharacterTitlesRow(held: _, stored: _) -> store.TitleSaved
      }
    },
    refused: fn(constraint) { store.TitleRefused(constraint:) },
  )
}

/// The revoke of a title: one transaction, the character's row lock and then
/// revoke_character_titles.sql. A flag set is `TitleSaved`, a row revoked already
/// `TitleAlreadyStored`, a title the character has no row for `TitleNotOwned`, a character a
/// later login holds `TitleNotHeld`, and a refusal of a check `TitleRefused`.
fn title_revoked(
  pool pool: Pool,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  title_id title_id: Int,
) -> Result(store.TitlesAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let attempted =
    locked(pool:, account_id:, character_id:, statement: fn(connection) {
      sql.revoke_character_titles(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        title_id,
      )
    })
  one_row_answer(
    attempted,
    answer: fn(row) {
      case row {
        sql.RevokeCharacterTitlesRow(held: 0, ..) -> store.TitleNotHeld
        sql.RevokeCharacterTitlesRow(owned: 0, ..) -> store.TitleNotOwned
        sql.RevokeCharacterTitlesRow(revoked: 0, ..) -> store.TitleAlreadyStored
        sql.RevokeCharacterTitlesRow(..) -> store.TitleSaved
      }
    },
    refused: fn(constraint) { store.TitleRefused(constraint:) },
  )
}

/// The save of the title the character shows: one transaction, the character's row lock and then
/// save_shown_title.sql. A character the login still holds is `TitleSaved` (the same title saved
/// again too), one another login holds `TitleNotHeld`, and a refusal of the check
/// `TitleRefused`; the store never answers `TitleAlreadyStored` here.
fn shown_title_saved(
  pool pool: Pool,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  title_id title_id: Int,
) -> Result(store.TitlesAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let attempted =
    locked(pool:, account_id:, character_id:, statement: fn(connection) {
      sql.save_shown_title(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        title_id,
      )
    })
  one_row_answer(
    attempted,
    answer: fn(row) {
      case row {
        sql.SaveShownTitleRow(held: 0) -> store.TitleNotHeld
        sql.SaveShownTitleRow(held: _) -> store.TitleSaved
      }
    },
    refused: fn(constraint) { store.TitleRefused(constraint:) },
  )
}

/// Runs one of the player's ignore and rival entries' requests. A find is one read on the pool,
/// without a lock or a fence (find_character_by_name.sql). Each of the three writes is one
/// transaction, the character's row lock (lock_character_for_save.sql) and then its statement,
/// which names the account, the character and the epoch: a character another login holds is
/// `FriendshipNotHeld`, an entry stored, retyped or removed `FriendshipSaved` with its id, an add
/// of a pair that has its entry `FriendshipAlreadyStored` with the entry as stored, a retype or
/// remove of an id the character does not hold `FriendshipMissing`, and a refusal of a check or
/// the foreign key on the other character `FriendshipRefused` (the transaction rolled back);
/// `Error(Nil)` when the database is away.
fn friendships(
  pool: Pool,
  request: FriendshipsRequest,
) -> Result(FriendshipsAnswer, Nil) {
  case request {
    FindCharacterByName(folded_name:) -> {
      use rows <- result.map(
        unit_of_work.query(fn() {
          sql.find_character_by_name(pool.connection, folded_name)
        }),
      )
      case rows {
        [] -> CharacterNotFound
        [
          sql.FindCharacterByNameRow(
            character_id:,
            account_id:,
            name:,
            faction_id:,
          ),
        ] ->
          CharacterFound(
            character_id: store.character_id(character_id),
            account_id: AccountId(account_id),
            name:,
            faction_id:,
          )
        _ -> panic as "the unique index allows one character for a folded name"
      }
    }
    AddFriendship(
      account_id:,
      character_id:,
      session_epoch:,
      other_character_id:,
      friendship_type:,
      note:,
    ) -> {
      let AccountId(account_id) = account_id
      let character_id = store.character_id_number(character_id)
      locked(pool:, account_id:, character_id:, statement: fn(connection) {
        sql.add_character_friendship(
          connection,
          character_id,
          account_id,
          store.session_epoch_number(session_epoch),
          store.character_id_number(other_character_id),
          friendship_type_number(friendship_type),
          note,
        )
      })
      |> one_row_answer(
        answer: fn(row) {
          case row {
            sql.AddCharacterFriendshipRow(held: 0, ..) -> FriendshipNotHeld
            sql.AddCharacterFriendshipRow(
              added: 0,
              friendship_id:,
              friendship_type:,
              note:,
              ..,
            ) ->
              FriendshipAlreadyStored(friendship_id:, friendship_type:, note:)
            sql.AddCharacterFriendshipRow(friendship_id:, ..) ->
              FriendshipSaved(friendship_id:)
          }
        },
        refused: FriendshipRefused,
      )
    }
    RetypeFriendship(
      account_id:,
      character_id:,
      session_epoch:,
      friendship_id:,
      friendship_type:,
    ) ->
      changing_one_friendship(
        pool:,
        account_id:,
        character_id:,
        friendship_id:,
        statement: fn(connection, character_id, account_id) {
          sql.retype_character_friendship(
            connection,
            character_id,
            account_id,
            store.session_epoch_number(session_epoch),
            friendship_id,
            friendship_type_number(friendship_type),
          )
        },
        counts: fn(row) { #(row.held, row.retyped) },
      )
    RemoveFriendship(account_id:, character_id:, session_epoch:, friendship_id:) ->
      changing_one_friendship(
        pool:,
        account_id:,
        character_id:,
        friendship_id:,
        statement: fn(connection, character_id, account_id) {
          sql.remove_character_friendship(
            connection,
            character_id,
            account_id,
            store.session_epoch_number(session_epoch),
            friendship_id,
          )
        },
        counts: fn(row) { #(row.held, row.removed) },
      )
    SetFriendshipNote(
      account_id:,
      character_id:,
      session_epoch:,
      friendship_id:,
      note:,
    ) ->
      changing_one_friendship(
        pool:,
        account_id:,
        character_id:,
        friendship_id:,
        statement: fn(connection, character_id, account_id) {
          sql.set_character_friendship_note(
            connection,
            character_id,
            account_id,
            store.session_epoch_number(session_epoch),
            friendship_id,
            note,
          )
        },
        counts: fn(row) { #(row.held, row.changed) },
      )
    store.AcceptFriendship(accepter:, inviter:, limit:) -> {
      let AccountId(accepter_account) = accepter.account_id
      let AccountId(inviter_account) = inviter.account_id
      let accepter_character = store.character_id_number(accepter.character_id)
      let inviter_character = store.character_id_number(inviter.character_id)
      locked_all(
        pool:,
        owners: [
          #(accepter_account, accepter_character),
          #(inviter_account, inviter_character),
        ],
        statement: fn(connection) {
          sql.accept_character_friendship(
            connection,
            accepter_character,
            accepter_account,
            store.session_epoch_number(accepter.session_epoch),
            inviter_character,
            inviter_account,
            store.session_epoch_number(inviter.session_epoch),
            limit,
          )
        },
      )
      |> one_row_answer(
        answer: accept_answer(_, accepter_character, inviter_character),
        refused: FriendshipRefused,
      )
    }
  }
}

/// The answer to an accept from the row its statement gave: the first reason in the order
/// `SideNotHeld`, `PairHeld`, `ListFull`, the accepter's before the inviter's, or both stored
/// rows, each naming the other character of its side.
fn accept_answer(
  row: sql.AcceptCharacterFriendshipRow,
  accepter_character: Int,
  inviter_character: Int,
) -> FriendshipsAnswer {
  case
    row.accepter_held,
    row.inviter_held,
    row.accepter_blocked,
    row.inviter_blocked,
    row.accepter_full,
    row.inviter_full
  {
    0, _, _, _, _, _ ->
      store.FriendshipAcceptRefused(
        role: store.Accepter,
        refusal: store.SideNotHeld,
      )
    _, 0, _, _, _, _ ->
      store.FriendshipAcceptRefused(
        role: store.Inviter,
        refusal: store.SideNotHeld,
      )
    _, _, True, _, _, _ ->
      store.FriendshipAcceptRefused(
        role: store.Accepter,
        refusal: store.PairHeld,
      )
    _, _, _, True, _, _ ->
      store.FriendshipAcceptRefused(
        role: store.Inviter,
        refusal: store.PairHeld,
      )
    _, _, _, _, True, _ ->
      store.FriendshipAcceptRefused(
        role: store.Accepter,
        refusal: store.ListFull,
      )
    _, _, _, _, _, True ->
      store.FriendshipAcceptRefused(
        role: store.Inviter,
        refusal: store.ListFull,
      )
    _, _, False, False, False, False ->
      store.FriendshipsAccepted(
        accepter: store.HeldFriendship(
          friendship_id: row.accepter_friendship_id,
          other_character_id: inviter_character,
          friendship_type: row.accepter_friendship_type,
          note: row.accepter_note,
        ),
        inviter: store.HeldFriendship(
          friendship_id: row.inviter_friendship_id,
          other_character_id: accepter_character,
          friendship_type: row.inviter_friendship_type,
          note: row.inviter_note,
        ),
      )
  }
}

/// Runs one of the requests of the account's friends.
fn account_friends(
  pool: Pool,
  request: store.AccountFriendsRequest,
) -> Result(store.AccountFriendsAnswer, Nil) {
  case request {
    store.LoadAccountFriends(account_id:) ->
      load_account_friends(pool, account_id)
    store.InviteAccountFriend(
      actor:,
      invitee:,
      note:,
      friend_limit:,
      invite_limit:,
      wait_seconds:,
    ) -> {
      let #(account_id, character_id, epoch) = party_numbers(actor)
      let #(email, folded_name, named_id) = case invitee {
        store.InviteeByEmail(email:) -> #(email, "", 0)
        store.InviteeByName(folded_name:) -> #("", folded_name, 0)
        store.InviteeByCharacter(character_id:) -> #(
          "",
          "",
          store.character_id_number(character_id),
        )
      }
      unit_of_work.attempt(fn() {
        unit_of_work.in_transaction(pool, fn(connection) {
          use _ <- result.try(sql.lock_character_for_save(
            connection,
            character_id,
            account_id,
          ))
          use found <- result.try(sql.find_invitee_account(
            connection,
            email,
            folded_name,
            named_id,
          ))
          // No account has the id 0: nobody is named, and only the player's own is locked.
          let #(other, blocks) = case found.rows {
            [row] -> #(row.account_id, row.blocks)
            _ -> #(0, False)
          }
          use _ <- result.try(
            sql.lock_accounts(connection, [account_id, other]),
          )
          use _ <- result.try(sql.delete_run_out_account_invites(
            connection,
            character_id,
            account_id,
            epoch,
            other,
          ))
          sql.invite_account_friend(
            connection,
            character_id,
            account_id,
            epoch,
            other,
            blocks,
            note,
            friend_limit,
            invite_limit,
            wait_seconds,
          )
        })
      })
      |> account_friends_answer(fn(row) {
        store.AccountInviteJudged(
          judged: invite_case(row.verdict),
          other_names: row.other_names,
        )
      })
    }
    store.AcceptAccountInvite(actor:, invite_id:, inviter:, friend_limit:) -> {
      let AccountId(inviter) = inviter
      let #(account_id, character_id, epoch) = party_numbers(actor)
      after_account_locks(
        pool:,
        actor:,
        other: inviter,
        statement: sql.accept_account_invite(
          _,
          character_id,
          account_id,
          epoch,
          invite_id,
          inviter,
          friend_limit,
        ),
      )
      |> account_friends_answer(fn(row) {
        case row.verdict {
          "accepted" ->
            store.AccountInviteAccepted(other_names: row.other_names)
          "own_full" -> store.AccountInviteOwnFull
          "inviter_full" -> store.AccountInviteInviterFull
          "ran_out" -> store.AccountInviteRanOut
          "missing" -> store.AccountInviteMissing
          verdict -> panic as { "no verdict of an accept is " <> verdict }
        }
      })
    }
    store.DeclineAccountInvite(actor:, invite_id:, inviter:) -> {
      let AccountId(inviter) = inviter
      let #(account_id, character_id, epoch) = party_numbers(actor)
      after_account_locks(
        pool:,
        actor:,
        other: inviter,
        statement: sql.decline_account_invite(
          _,
          character_id,
          account_id,
          epoch,
          invite_id,
          inviter,
        ),
      )
      |> account_friends_answer(fn(row) {
        case row.held {
          0 -> store.AccountFriendsNotHeld
          _ -> store.AccountInviteDeclined
        }
      })
    }
    store.SeeAccountInvite(actor:, invite_id:, inviter:) -> {
      let AccountId(inviter) = inviter
      let #(account_id, character_id, epoch) = party_numbers(actor)
      after_account_locks(
        pool:,
        actor:,
        other: inviter,
        statement: sql.see_account_invite(
          _,
          character_id,
          account_id,
          epoch,
          invite_id,
          inviter,
        ),
      )
      |> account_friends_answer(fn(row) {
        case row.held {
          0 -> store.AccountFriendsNotHeld
          _ -> store.AccountInviteSeen
        }
      })
    }
    store.SetAccountFriendNote(actor:, friendship_id:, note:) -> {
      let #(account_id, character_id, epoch) = party_numbers(actor)
      locked(
        pool:,
        account_id:,
        character_id:,
        statement: sql.set_account_friend_note(
          _,
          character_id,
          account_id,
          epoch,
          friendship_id,
          note,
        ),
      )
      |> account_friends_answer(fn(row) {
        case row.held, row.noted {
          0, _ -> store.AccountFriendsNotHeld
          _, None -> store.AccountFriendMissing
          _, Some(note) -> store.AccountFriendNoted(note:)
        }
      })
    }
    store.RemoveAccountFriend(actor:, friendship_id:, friend:) -> {
      let AccountId(friend) = friend
      let #(account_id, character_id, epoch) = party_numbers(actor)
      after_account_locks(
        pool:,
        actor:,
        other: friend,
        statement: sql.remove_account_friend(
          _,
          character_id,
          account_id,
          epoch,
          friendship_id,
          friend,
        ),
      )
      |> account_friends_answer(fn(row) {
        case row.removed {
          True -> store.AccountFriendRemoved(other_names: row.other_names)
          False -> store.AccountFriendMissing
        }
      })
    }
  }
}

fn load_account_friends(
  pool: Pool,
  account_id: AccountId,
) -> Result(store.AccountFriendsAnswer, Nil) {
  let AccountId(account_id) = account_id
  use friends <- result.try(
    unit_of_work.query(fn() {
      sql.load_account_friends(pool.connection, account_id)
    }),
  )
  use invites <- result.map(
    unit_of_work.query(fn() {
      sql.load_account_friend_invites(pool.connection, account_id)
    }),
  )
  store.AccountFriendsListed(
    friends: list.map(friends, fn(row) {
      store.AccountFriend(
        friendship_id: row.friendship_id,
        account_id: AccountId(row.friend_account_id),
        name: row.name,
        public_note: row.public_note,
        last_played_unix_ms: row.last_played_unix_ms,
        private_note: row.private_note,
      )
    }),
    invites: list.map(invites, fn(row) {
      store.AccountInvite(
        invite_id: row.invite_id,
        account_id: AccountId(row.inviter_account_id),
        name: row.name,
        note: row.note,
        seen: row.seen,
        milliseconds_left: row.milliseconds_left,
      )
    }),
  )
}

/// The account id, character id and session epoch of the character a write of the account's
/// friends acts for.
fn party_numbers(party: store.AcceptParty) -> #(Int, Int, Int) {
  let AccountId(account_id) = party.account_id
  #(
    account_id,
    store.character_id_number(party.character_id),
    store.session_epoch_number(party.session_epoch),
  )
}

/// Runs a write of the account's friends under the acting character's row lock and then the
/// locks of its account and of the `other` account (lock_accounts.sql).
fn after_account_locks(
  pool pool: Pool,
  actor actor: store.AcceptParty,
  other other: Int,
  statement statement: fn(pog.Connection) ->
    Result(pog.Returned(row), pog.QueryError),
) -> Result(List(row), Failure) {
  let #(account_id, character_id, _) = party_numbers(actor)
  after_lock(
    pool:,
    lock: fn(connection) {
      use _ <- result.try(sql.lock_character_for_save(
        connection,
        character_id,
        account_id,
      ))
      sql.lock_accounts(connection, [account_id, other])
    },
    statement:,
  )
}

/// The answer to a write of the account's friends: its statement gives no row when the
/// character's login has moved on. The locks and the statement's own cases keep every
/// constraint, so a broken one is a bug, named alone, as the values may hold a typed address.
fn account_friends_answer(
  attempted: Result(List(row), Failure),
  answer: fn(row) -> store.AccountFriendsAnswer,
) -> Result(store.AccountFriendsAnswer, Nil) {
  rows_answer(
    attempted,
    saved: fn(row, _) { answer(row) },
    not_saved: store.AccountFriendsNotHeld,
    refused: fn(constraint) {
      panic as { "an account friend write broke the constraint " <> constraint }
    },
  )
}

fn invite_case(verdict: String) -> store.AccountInviteCase {
  case verdict {
    "own_friends_full" -> store.JudgedOwnFriendsFull
    "nobody_found" -> store.JudgedNobodyFound
    "own_account" -> store.JudgedOwnAccount
    "already_friends" -> store.JudgedAlreadyFriends
    "character_blocks" -> store.JudgedCharacterBlocks
    "refuses_strangers" -> store.JudgedRefusesStrangers
    "invites_full" -> store.JudgedInvitesFull
    "invite_waits" -> store.JudgedInviteWaits
    "ignored" -> store.JudgedIgnored
    "stored" -> store.JudgedStored
    verdict -> panic as { "no verdict of an invite is " <> verdict }
  }
}

/// Runs one of the player's neighbour links' requests. An accept and an evict take the row
/// locks of both characters first (lock_neighbours.sql), so two writes of one pair run one after
/// the other; a level takes the character's own (lock_character_for_save.sql). Each then runs
/// its one statement, which names the account, the character and the epoch. `Error(Nil)` when
/// the database is away.
fn neighbours(
  pool: Pool,
  request: store.NeighbourRequest,
) -> Result(store.NeighbourAnswer, Nil) {
  let AccountId(account_id) = request.account_id
  let character_id = store.character_id_number(request.character_id)
  let epoch = store.session_epoch_number(request.session_epoch)
  case request {
    store.AcceptNeighbour(inviter:, limit:, ..) -> {
      let inviter = store.character_id_number(inviter)
      after_lock(
        pool:,
        lock: sql.lock_neighbours(_, [character_id, inviter]),
        statement: fn(connection) {
          sql.accept_neighbour(
            connection,
            character_id,
            account_id,
            epoch,
            inviter,
            limit,
          )
        },
      )
      |> one_row_answer(
        answer: neighbour_accept_answer(_, inviter),
        refused: neighbour_refused,
      )
    }
    store.EvictNeighbour(neighbour:, ..) -> {
      let neighbour = store.character_id_number(neighbour)
      after_lock(
        pool:,
        lock: sql.lock_neighbours(_, [character_id, neighbour]),
        statement: fn(connection) {
          sql.evict_neighbour(
            connection,
            character_id,
            account_id,
            epoch,
            neighbour,
          )
        },
      )
      |> one_row_answer(
        answer: fn(row) {
          case row.held {
            0 -> store.NeighbourNotHeld
            _ -> store.NeighbourEvicted
          }
        },
        refused: neighbour_refused,
      )
    }
    store.SetNeighbourLevel(neighbour:, level:, ..) ->
      locked(pool:, account_id:, character_id:, statement: fn(connection) {
        sql.set_neighbour_permission(
          connection,
          character_id,
          account_id,
          epoch,
          store.character_id_number(neighbour),
          neighbour_level.to_value(level),
        )
      })
      |> one_row_answer(
        answer: fn(row) {
          case row.held, row.changed {
            0, _ -> store.NeighbourNotHeld
            _, 0 -> store.NeighbourMissing
            _, _ -> store.NeighbourLevelSet
          }
        },
        refused: neighbour_refused,
      )
  }
}

/// A constraint of residence_neighbour refuses none of these statements: the locks keep the
/// rows they name, and a level is one the request's type names.
fn neighbour_refused(constraint: String) -> store.NeighbourAnswer {
  panic as { "the database refused a write of a neighbour: " <> constraint }
}

/// The answer to an accept from the row its statement gave: the first reason in the order an
/// old login, a side that is gone, the accepter's full home and the inviter's, else both rows.
fn neighbour_accept_answer(
  row: sql.AcceptNeighbourRow,
  inviter: Int,
) -> store.NeighbourAnswer {
  case row.held, row.found, row.accepter_full, row.inviter_full {
    0, _, _, _ -> store.NeighbourNotHeld
    _, False, _, _ -> store.NeighbourGone
    _, _, True, _ -> store.NeighbourListFull(role: store.Accepter)
    _, _, _, True -> store.NeighbourListFull(role: store.Inviter)
    _, True, False, False ->
      store.NeighbourAccepted(
        neighbour: store.HeldNeighbour(
          card: character_info(
            character_id: inviter,
            name: row.name,
            faction_id: row.faction_id,
            class_id: row.class_id,
            path: row.path,
            level: row.level,
            last_saved_ms: row.last_saved_ms,
          ),
          level: neighbour_level.from_value(row.accepter_permission),
        ),
        their_level: neighbour_level.from_value(row.inviter_permission),
      )
  }
}

/// A character's card from the columns a statement read of it.
fn character_info(
  character_id character_id: Int,
  name name: String,
  faction_id faction_id: Int,
  class_id class_id: Int,
  path path: Int,
  level level: Int,
  last_saved_ms last_saved_ms: Int,
) -> store.CharacterInfo {
  store.CharacterInfo(
    character_id: store.character_id(number: character_id),
    name:,
    faction_id:,
    class_id: ClassId(class_id),
    path:,
    level:,
    last_saved_ms:,
  )
}

/// The number the character_friendship table keeps for a kind of entry: the client's own, as
/// migration 0074 states them and its check
/// `character_friendship_type_is_named_by_the_client` holds them.
fn friendship_type_number(friendship_type: FriendshipType) -> Int {
  case friendship_type {
    Friend -> 0
    Ignore -> 1
    Rival -> 3
    FriendAndRival -> 4
  }
}

/// The answer to a statement that changes the one entry `friendship_id` of a character, under the
/// character's row lock: `statement` runs with the character's and the account's numbers, and
/// `counts` reads the characters it found held (0 or 1) and the entries it changed (0 or 1) from
/// the row it returns.
fn changing_one_friendship(
  pool pool: Pool,
  account_id account_id: AccountId,
  character_id character_id: store.CharacterId,
  friendship_id friendship_id: Int,
  statement statement: fn(pog.Connection, Int, Int) ->
    Result(pog.Returned(row), pog.QueryError),
  counts counts: fn(row) -> #(Int, Int),
) -> Result(FriendshipsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    statement(connection, character_id, account_id)
  })
  |> one_row_answer(
    answer: fn(row) {
      let #(held, changed) = counts(row)
      friendship_changed(held:, changed:, friendship_id:)
    },
    refused: FriendshipRefused,
  )
}

/// The answer to a retype, a removal or a note from its statement's counts: `held` characters found (0 or
/// 1) and `changed` entries found (0 or 1).
fn friendship_changed(
  held held: Int,
  changed changed: Int,
  friendship_id friendship_id: Int,
) -> FriendshipsAnswer {
  case held, changed {
    0, _ -> FriendshipNotHeld
    _, 0 -> FriendshipMissing
    _, _ -> FriendshipSaved(friendship_id:)
  }
}

/// Runs one of the player's mail's requests, each one transaction that takes the character's row
/// lock first (lock_character_for_save.sql). A step that finds what it names changed rolls all of
/// it back (`Unchanged`) and answers `MailNotHeld`; a check or key that refuses a row rolls it back
/// too and answers `MailRefused`. `Error(Nil)` when the database is away.
///
/// One order of locks: the character's row, the rows of the other characters a write will name
/// (lock_mail_parties.sql), the mails by ascending id, the inbox of the recipient of a send
/// (lock_mail_inbox.sql), then the items and the purse. Only a send takes an inbox lock, as only a
/// send is held to the cap: a payment and a returned mail may pass it.
///
/// ```
/// SendMail        ─▶ lock_mail_inbox ─▶ send_mail (its debit is cost + gift) ─ not held: back
///                 ─▶ move_items_to_mail ─ fewer than named: back
/// SettleMail      ─▶ bring_mail_home ─ not held: back ─▶ the mail that ran out, if any:
///                    lock_mail_parties ─▶ lock_either_mail ─▶ end_run_out_mail
///                 ─▶ list_due_mail ─▶ list_due_mail_items ─▶ mail_changes
/// TakeMailItem    ─▶ lock_mail ─▶ take_mail_item ─ no row: back
/// TakeMailCredits ─▶ lock_mail ─▶ set_currency ─ no row: back ─▶ empty_mail_gift ─ no row: back
/// TakeAllMail     ─▶ lock_mail ─▶ each take_mail_item ─▶ set_currency ─▶ each empty_mail_gift
/// PayMail         ─▶ lock_mail_parties ─▶ lock_mail ─▶ pay_mail
///                 ─▶ a seller: set_currency ─▶ send_payment_mail
/// ReturnMail      ─▶ lock_mail_parties ─▶ lock_mail ─▶ return_mail
/// MarkMailRead    ─▶ lock_mail ─▶ mark_mail_read
/// DeleteMail      ─▶ lock_mail ─▶ delete_mail
/// ```
fn mail(
  pool: Pool,
  request: store.MailRequest,
) -> Result(store.MailAnswer, Nil) {
  let AccountId(account_id) = request.account_id
  let character_id = store.character_id_number(request.character_id)
  let epoch = store.session_epoch_number(request.session_epoch)
  use connection <- mail_transaction(pool:, account_id:, character_id:)
  let owner = MailOwner(connection:, account_id:, character_id:, epoch:)
  case request {
    store.SendMail(
      recipient_id:,
      credits_held:,
      cost:,
      gift_credits:,
      cod_credits:,
      items:,
      subject:,
      body:,
      deliver_after_seconds:,
      expire_after_days:,
      inbox_cap:,
      ..,
    ) -> {
      let recipient_id = store.character_id_number(recipient_id)
      use _ <- result.try(lock_inbox(owner:, character_id: recipient_id))
      use made <- result.try(
        unit_of_work.changed(sql.send_mail(
          connection,
          character_id,
          account_id,
          epoch,
          currency_kind.credits_type,
          credits_held,
          cost + gift_credits,
          recipient_id,
          subject,
          body,
          deliver_after_seconds,
          gift_credits,
          expire_after_days,
          cod_credits,
          inbox_cap,
        )),
      )
      use <- bool.guard(made.held == 0, Error(Unchanged))
      use moved <- result.try(
        sql.move_items_to_mail(
          connection,
          character_id,
          made.mail_id,
          list.map(items, fn(item) { item.item_guid }),
          list.map(items, fn(item) { item.bag_index }),
          list.map(items, fn(item) {
            let Item2Id(number) = item.item2_id
            number
          }),
          list.map(items, fn(item) { item.stack_count }),
          list.map(items, fn(item) { item.words.item_flags }),
        )
        |> result.map_error(Failed),
      )
      use <- bool.guard(
        list.length(moved.rows) != list.length(items),
        Error(Unchanged),
      )
      Ok(store.MailSent(mail_id: made.mail_id, credits: made.amount))
    }
    store.SettleMail(held:, ..) -> settled_mail(owner:, held:)
    store.TakeMailItem(mail_id:, item_guid:, bag_index:, ..) -> {
      use _ <- result.try(lock_mail(owner:, mail_ids: [mail_id]))
      use _ <- result.map(taken_item(
        owner:,
        slot: store.MailSlot(mail_id:, item_guid:, bag_index:),
      ))
      store.MailItemTaken
    }
    store.TakeMailCredits(mail_id:, gift_credits:, credits_held:, ..) -> {
      use _ <- result.try(lock_mail(owner:, mail_ids: [mail_id]))
      use credits <- result.try(purse_set(
        owner:,
        from: credits_held,
        to: credits_held + gift_credits,
      ))
      use _ <- result.map(emptied_gift(
        owner:,
        gift: store.MailGift(mail_id:, gift_credits:),
      ))
      store.MailCreditsTaken(credits:)
    }
    store.TakeAllMail(items:, gifts:, credits_held:, ..) -> {
      let mail_ids =
        list.append(
          list.map(items, fn(slot) { slot.mail_id }),
          list.map(gifts, fn(gift) { gift.mail_id }),
        )
      use _ <- result.try(lock_mail(owner:, mail_ids:))
      use _ <- result.try(
        list.try_each(items, fn(slot) { taken_item(owner:, slot:) }),
      )
      let total =
        list.fold(gifts, credits_held, fn(sum, gift) { sum + gift.gift_credits })
      use credits <- result.try(case gifts {
        [] -> Ok(credits_held)
        _ -> purse_set(owner:, from: credits_held, to: total)
      })
      use _ <- result.map(
        list.try_each(gifts, fn(gift) { emptied_gift(owner:, gift:) }),
      )
      store.MailAllTaken(credits:)
    }
    store.PayMail(mail_id:, cod_credits:, credits_held:, ..) -> {
      use _ <- result.try(named_others_locked(owner:, mail_id:))
      use paid <- result.try(
        unit_of_work.changed(sql.pay_mail(
          connection,
          character_id,
          account_id,
          epoch,
          mail_id,
          cod_credits,
        )),
      )
      case paid.sender_id {
        0 -> Ok(store.MailPaid(credits: credits_held, seller_name: None))
        seller_id -> {
          use <- bool.guard(credits_held < cod_credits, Error(Unchanged))
          use credits <- result.try(purse_set(
            owner:,
            from: credits_held,
            to: credits_held - cod_credits,
          ))
          use made <- result.map(
            unit_of_work.changed(sql.send_payment_mail(
              connection,
              seller_id,
              character_id,
              cod_credits,
            )),
          )
          store.MailPaid(credits:, seller_name: Some(made.name))
        }
      }
    }
    store.ReturnMail(mail_id:, ..) -> {
      use _ <- result.try(named_others_locked(owner:, mail_id:))
      use back <- result.map(
        unit_of_work.changed(sql.return_mail(
          connection,
          character_id,
          account_id,
          epoch,
          mail_id,
        )),
      )
      store.MailReturned(sender_name: back.name)
    }
    store.MarkMailRead(mail_ids:, ..) -> {
      use _ <- result.try(lock_mail(owner:, mail_ids:))
      use marked <- result.try(
        unit_of_work.changed(sql.mark_mail_read(
          connection,
          character_id,
          account_id,
          epoch,
          mail_ids,
        )),
      )
      case marked {
        sql.MarkMailReadRow(held: 0, ..) -> Error(Unchanged)
        sql.MarkMailReadRow(mail_ids:, ..) -> Ok(store.MailMarked(mail_ids:))
      }
    }
    store.DeleteMail(mail_ids:, ..) -> {
      use _ <- result.try(lock_mail(owner:, mail_ids:))
      use removed <- result.try(
        unit_of_work.changed(sql.delete_mail(
          connection,
          character_id,
          account_id,
          epoch,
          mail_ids,
        )),
      )
      case removed {
        sql.DeleteMailRow(held: 0, ..) -> Error(Unchanged)
        sql.DeleteMailRow(mail_ids:, ..) -> Ok(store.MailRemoved(mail_ids:))
      }
    }
  }
}

/// The character a mail request is made for, in its transaction.
type MailOwner {
  MailOwner(
    connection: pog.Connection,
    account_id: Int,
    character_id: Int,
    epoch: Int,
  )
}

/// The locks of a write that makes a mail name the other character of the character's mail
/// `mail_id`: that character's row, then the mail.
fn named_others_locked(
  owner owner: MailOwner,
  mail_id mail_id: Int,
) -> Result(Nil, RolledBack) {
  use _ <- result.try(lock_parties(owner:, mail_ids: [mail_id]))
  lock_mail(owner:, mail_ids: [mail_id])
}

/// The key share locks of the other characters of the mails (lock_mail_parties.sql).
fn lock_parties(
  owner owner: MailOwner,
  mail_ids mail_ids: List(Int),
) -> Result(Nil, RolledBack) {
  sql.lock_mail_parties(owner.connection, owner.character_id, mail_ids)
  |> result.replace(Nil)
  |> result.map_error(Failed)
}

/// The inbox lock of the character `character_id` (lock_mail_inbox.sql).
fn lock_inbox(
  owner owner: MailOwner,
  character_id character_id: Int,
) -> Result(Nil, RolledBack) {
  sql.lock_mail_inbox(owner.connection, character_id)
  |> result.replace(Nil)
  |> result.map_error(Failed)
}

/// One item moved out of its mail into the bags (take_mail_item.sql).
fn taken_item(
  owner owner: MailOwner,
  slot slot: store.MailSlot,
) -> Result(Nil, RolledBack) {
  unit_of_work.changed(sql.take_mail_item(
    owner.connection,
    owner.character_id,
    owner.account_id,
    owner.epoch,
    slot.mail_id,
    slot.item_guid,
    slot.bag_index,
  ))
  |> result.replace(Nil)
}

/// The purse set from the credits the request holds to `to`, and what it then holds
/// (set_currency.sql).
fn purse_set(
  owner owner: MailOwner,
  from from: Int,
  to to: Int,
) -> Result(Int, RolledBack) {
  unit_of_work.changed(sql.set_currency(
    owner.connection,
    owner.character_id,
    owner.account_id,
    owner.epoch,
    currency_kind.credits_type,
    from,
    to,
  ))
  |> result.map(fn(set) { set.amount })
}

/// The credits taken out of a mail (empty_mail_gift.sql).
fn emptied_gift(
  owner owner: MailOwner,
  gift gift: store.MailGift,
) -> Result(Nil, RolledBack) {
  unit_of_work.changed(sql.empty_mail_gift(
    owner.connection,
    owner.character_id,
    gift.mail_id,
    gift.gift_credits,
  ))
  |> result.replace(Nil)
}

/// One mail request as one transaction on the character's row lock: `Unchanged` answers
/// `MailNotHeld` and a refusing check or key `MailRefused` (`unit_of_work.on_character_lock`).
fn mail_transaction(
  pool pool: Pool,
  account_id account_id: Int,
  character_id character_id: Int,
  work work: fn(pog.Connection) -> Result(store.MailAnswer, RolledBack),
) -> Result(store.MailAnswer, Nil) {
  unit_of_work.on_character_lock(
    pool:,
    account_id:,
    character_id:,
    not_held: store.MailNotHeld,
    refused: store.MailRefused,
    work:,
  )
}

/// The row locks of the character's mails among `mail_ids` (lock_mail.sql).
fn lock_mail(
  owner owner: MailOwner,
  mail_ids mail_ids: List(Int),
) -> Result(Nil, RolledBack) {
  sql.lock_mail(owner.connection, owner.character_id, mail_ids)
  |> result.replace(Nil)
  |> result.map_error(Failed)
}

/// The mail put in order, then listed: what the character sent to a character that is gone is its
/// own again (bring_mail_home.sql), the mail to or from it that ran out goes home or is deleted,
/// and its due mail that `held` does not name is read with its items, beside the ids of `held`
/// that are gone and the next moment the mail changes by itself.
fn settled_mail(
  owner owner: MailOwner,
  held held: List(Int),
) -> Result(store.MailAnswer, RolledBack) {
  let MailOwner(connection:, account_id:, character_id:, epoch:) = owner
  use home <- result.try(
    unit_of_work.changed(sql.bring_mail_home(
      connection,
      character_id,
      account_id,
      epoch,
    )),
  )
  use <- bool.guard(home.held == 0, Error(Unchanged))
  use destroyed <- result.try(ended_mail(owner:))
  use mails <- result.try(
    sql.list_due_mail(connection, character_id, held)
    |> result.map_error(Failed),
  )
  // With no mail to list there are no items to read, the usual answer to the mail timer.
  use items <- result.try(case mails.rows {
    [] -> Ok([])
    _ ->
      sql.list_due_mail_items(connection, character_id, held)
      |> result.map(fn(returned) { returned.rows })
      |> result.map_error(Failed)
  })
  use changes <- result.map(
    unit_of_work.changed(sql.mail_changes(connection, character_id, held)),
  )
  // The rows come by the mail's id, so each mail's items are one run, in their order.
  let attached =
    list.chunk(items, fn(item) { item.mail_id })
    |> list.filter_map(fn(run) {
      use first <- result.map(list.first(run))
      #(first.mail_id, list.map(run, mailed_item))
    })
    |> dict.from_list
  store.DueMail(
    mails: list.map(mails.rows, fn(row) {
      let sql.ListDueMailRow(
        mail_id:,
        sender_id:,
        subject:,
        body:,
        read:,
        gift_credits:,
        cod_credits:,
        returnable:,
        kind:,
        expires_in_ms:,
      ) = row
      store.StoredMail(
        mail_id:,
        sender_id: case sender_id {
          0 -> None
          sender_id -> Some(sender_id)
        },
        subject:,
        body:,
        read:,
        gift_credits:,
        cod_credits:,
        returnable:,
        kind: store.mail_kind(number: kind),
        expires_in_ms: moment(expires_in_ms),
        items: result.unwrap(dict.get(attached, mail_id), []),
      )
    }),
    gone: changes.gone,
    next_in_ms: moment(changes.next_in_ms),
    destroyed:,
  )
}

/// The statements' sign for no such moment, -1, as `None`.
fn moment(in_ms in_ms: Int) -> Option(Int) {
  use <- bool.guard(when: in_ms < 0, return: None)
  Some(in_ms)
}

/// The mail to or from the character that has run out ended (end_run_out_mail.sql), and the
/// guids of the items deleted with it.
fn ended_mail(owner owner: MailOwner) -> Result(List(Int), RolledBack) {
  use run_out <- result.try(
    sql.list_run_out_mail(owner.connection, owner.character_id)
    |> result.map_error(Failed),
  )
  case list.map(run_out.rows, fn(row) { row.mail_id }) {
    [] -> Ok([])
    mail_ids -> {
      use _ <- result.try(lock_parties(owner:, mail_ids:))
      use _ <- result.try(
        sql.lock_either_mail(owner.connection, owner.character_id, mail_ids)
        |> result.map_error(Failed),
      )
      use ended <- result.map(
        unit_of_work.changed(sql.end_run_out_mail(
          owner.connection,
          owner.character_id,
          mail_ids,
        )),
      )
      ended.item_guids
    }
  }
}

/// A mailed item, with the slots of a shaped item. Its slots are all empty: a filled item is
/// soulbound, and the mail takes a soulbound item only when it is bound to the account, which no
/// armor or weapon is.
fn mailed_item(row: sql.ListDueMailItemsRow) -> store.MailedItem {
  store.MailedItem(
    item_guid: row.item_guid,
    item2_id: Item2Id(row.item2_id),
    stack_count: row.stack_count,
    words: store.ItemWords(
      ..store.plain_words,
      random_stats: row.random_stats,
      charges: row.charges,
      item_flags: row.item_flags,
      durability_lost: row.durability_lost,
      crafted: item_rows.crafted(
        core_item2_id: row.core_item2_id,
        property_ids: row.property_ids,
        charges: row.socket_charges,
        charge_step: row.charge_step,
        split: row.split,
        crafter_character_id: row.crafter_character_id,
      ),
      runes: item_rows.runes(
        slot_word: row.rune_slot_word,
        rune_item_ids: row.rune_item_ids,
      ),
    ),
  )
}

/// Runs one of the player's report requests: one insert, with no row lock and no epoch, since a
/// report changes nothing the character holds. A number the client sent as 0 is `None` here and
/// goes to the statement as 0, which stores it as null. A refusal of a check or of the
/// character's key is `ReportRefused`, `Error(Nil)` when the database is away.
fn support(
  pool: Pool,
  request: store.SupportRequest,
) -> Result(store.SupportAnswer, Nil) {
  case request {
    store.SaveReport(
      character_id:,
      kind:,
      subcategory_id:,
      unit_id:,
      quest_id:,
      text:,
    ) ->
      unit_of_work.attempt(fn() {
        sql.save_support_report(
          pool.connection,
          case kind {
            store.BugKind -> "bug"
            store.SuggestionKind -> "suggestion"
          },
          store.character_id_number(character_id),
          option.unwrap(subcategory_id, 0),
          option.unwrap(unit_id, 0),
          option.unwrap(quest_id, 0),
          text,
        )
      })
      |> one_row_answer(
        answer: fn(row) {
          let sql.SaveSupportReportRow(report_id:) = row
          store.ReportSaved(report_id:)
        },
        refused: store.ReportRefused,
      )
    store.SavePlayerReport(
      character_id:,
      reported_character_id:,
      reason:,
      source:,
      unit_id:,
      days_from_now:,
      ignore_permanently:,
      text:,
    ) ->
      unit_of_work.attempt(fn() {
        sql.save_player_report(
          pool.connection,
          store.character_id_number(character_id),
          store.character_id_number(reported_character_id),
          reason,
          source,
          option.unwrap(unit_id, 0),
          days_from_now,
          ignore_permanently,
          text,
        )
      })
      |> one_row_answer(
        answer: fn(row) {
          let sql.SavePlayerReportRow(report_id:) = row
          store.ReportSaved(report_id:)
        },
        refused: store.ReportRefused,
      )
  }
}

/// Runs one of the player's key binding requests. A load is one read on the pool, the character's
/// own set only for the account that holds it. A save of a set, and of the kind of set, is one
/// transaction: the character's row lock (lock_character_for_save.sql) and then its statement,
/// which names the account, the character and the epoch. A character another login holds is
/// `KeySetNotHeld` and nothing is changed, a refusal of a check `KeySetRefused` (the transaction
/// rolled back), `Error(Nil)` when the database is away.
fn key_sets(
  pool: Pool,
  request: store.KeySetsRequest,
) -> Result(store.KeySetsAnswer, Nil) {
  case request {
    store.LoadKeySet(account_id:, character_id:, scope:) -> {
      let AccountId(account_id) = account_id
      let character_id = store.character_id_number(character_id)
      case scope {
        store.AccountSet ->
          unit_of_work.query(fn() {
            sql.load_account_key_set(pool.connection, account_id)
          })
          |> result.map(fn(rows) {
            store.KeySetLoaded(
              bindings: list.map(rows, fn(row) {
                store.KeyBinding(action_id: row.action_id, words: row.words)
              }),
            )
          })
        store.CharacterSet ->
          unit_of_work.query(fn() {
            sql.load_character_key_set(
              pool.connection,
              character_id,
              account_id,
            )
          })
          |> result.map(fn(rows) {
            store.KeySetLoaded(
              bindings: list.map(rows, fn(row) {
                store.KeyBinding(action_id: row.action_id, words: row.words)
              }),
            )
          })
      }
    }
    store.SaveKeySet(
      account_id:,
      character_id:,
      session_epoch:,
      scope:,
      bindings:,
    ) -> {
      let AccountId(account_id) = account_id
      let character_id = store.character_id_number(character_id)
      let session_epoch = store.session_epoch_number(session_epoch)
      let ids = list.map(bindings, fn(binding) { binding.action_id })
      let words = list.flat_map(bindings, fn(binding) { binding.words })
      case scope {
        store.AccountSet ->
          locked(pool:, account_id:, character_id:, statement: fn(connection) {
            sql.save_account_key_set(
              connection,
              character_id,
              account_id,
              session_epoch,
              ids,
              words,
            )
          })
          |> one_row_answer(
            answer: fn(row) { key_set_held(held: row.held) },
            refused: store.KeySetRefused,
          )
        store.CharacterSet ->
          locked(pool:, account_id:, character_id:, statement: fn(connection) {
            sql.save_character_key_set(
              connection,
              character_id,
              account_id,
              session_epoch,
              ids,
              words,
            )
          })
          |> one_row_answer(
            answer: fn(row) { key_set_held(held: row.held) },
            refused: store.KeySetRefused,
          )
      }
    }
    store.SaveKeySetKind(account_id:, character_id:, session_epoch:, kind:) -> {
      let AccountId(account_id) = account_id
      let character_id = store.character_id_number(character_id)
      locked(pool:, account_id:, character_id:, statement: fn(connection) {
        sql.save_input_key_set(
          connection,
          character_id,
          account_id,
          store.session_epoch_number(session_epoch),
          kind,
        )
      })
      |> one_row_answer(
        answer: fn(row) { key_set_held(held: row.held) },
        refused: store.KeySetRefused,
      )
    }
  }
}

/// The unique index a taken display name raises.
const display_name_taken = "account_social_display_name_unique"

fn own_status_of(row row: sql.LoadOwnStatusRow) -> store.OwnStatus {
  store.OwnStatus(
    social: store.AccountSocial(
      display_name: row.display_name,
      public_note: row.public_note,
      presence: friendship_presence.from_value(row.presence),
      ignores_strangers: row.ignores_strangers,
      busy_reply: row.busy_reply,
    ),
    friend_requests_blocked: row.friend_requests_blocked,
    holomark: store.holomark_of(row.holomark),
    nameplate_guild: option.map(row.nameplate_guild_id, store.GuildId),
  )
}

fn own_status_saved(
  pool pool: Pool,
  request request: store.OwnStatusRequest,
) -> Result(store.OwnStatusAnswer, Nil) {
  case request {
    store.SaveAccountSocial(account_id:, character_id:, session_epoch:, social:) -> {
      let AccountId(account_id) = account_id
      let character_id = store.character_id_number(character_id)
      locked(pool:, account_id:, character_id:, statement: fn(connection) {
        sql.save_account_social(
          connection,
          character_id,
          account_id,
          store.session_epoch_number(session_epoch),
          option.unwrap(social.display_name, ""),
          social.public_note,
          friendship_presence.to_value(social.presence),
          social.ignores_strangers,
          option.unwrap(social.busy_reply, ""),
        )
      })
      |> one_row_answer(
        answer: fn(row) { own_status_held(held: row.held) },
        refused: fn(constraint) {
          case constraint == display_name_taken {
            True -> store.DisplayNameTaken
            False -> store.OwnStatusRefused(constraint:)
          }
        },
      )
    }
    store.SaveFriendRequestsBlocked(
      account_id:,
      character_id:,
      session_epoch:,
      blocked:,
    ) -> {
      use connection, account, character, epoch <- own_value_saved(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        held: fn(row: sql.SaveFriendRequestsBlockedRow) { row.held },
      )
      sql.save_friend_requests_blocked(
        connection,
        character,
        account,
        epoch,
        blocked,
      )
    }
    store.SaveNameplateGuild(account_id:, character_id:, session_epoch:, guild:) -> {
      let store.GuildId(guild) = guild
      use connection, account, character, epoch <- own_value_saved(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        held: fn(row: sql.SaveNameplateGuildRow) { row.held },
      )
      sql.save_nameplate_guild(connection, character, account, epoch, guild)
    }
    store.SaveHolomarkChoice(
      account_id:,
      character_id:,
      session_epoch:,
      choice:,
    ) -> {
      use connection, account, character, epoch <- own_value_saved(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        held: fn(row: sql.SaveHolomarkChoiceRow) { row.held },
      )
      sql.save_holomark_choice(
        connection,
        character,
        account,
        epoch,
        store.holomark_number(choice),
      )
    }
  }
}

/// The save of one value of the character's own status: `statement` runs under the character's
/// lock with the numbers of the account, the character and the login, and `held` reads from its
/// one row whether that login still holds the character.
fn own_value_saved(
  pool pool: Pool,
  account_id account_id: AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  held held: fn(row) -> Int,
  statement statement: fn(pog.Connection, Int, Int, Int) ->
    Result(pog.Returned(row), pog.QueryError),
) -> Result(store.OwnStatusAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    statement(
      connection,
      account_id,
      character_id,
      store.session_epoch_number(session_epoch),
    )
  })
  |> one_row_answer(
    answer: fn(row) { own_status_held(held: held(row)) },
    refused: store.OwnStatusRefused,
  )
}

fn own_status_held(held held: Int) -> store.OwnStatusAnswer {
  case held {
    0 -> store.OwnStatusNotHeld
    _ -> store.OwnStatusSaved
  }
}

/// What a key set statement's count of characters held answers: none held is a character another
/// login holds.
fn key_set_held(held held: Int) -> store.KeySetsAnswer {
  case held {
    0 -> store.KeySetNotHeld
    _ -> store.KeySetSaved
  }
}

/// Runs a custom chat channels request: a write is one transaction of its locks and then its
/// statement (see the header); a load of memberships and a member list are one read each. A
/// refusal of a check is `ChatRefused` with the client's number, a refusal of a constraint
/// `ChatConstraintRefused`, `Error(Nil)` when the database is away.
fn chat(
  pool: Pool,
  request: store.ChatRequest,
) -> Result(store.ChatAnswer, Nil) {
  case request {
    store.JoinChatChannel(
      epoch:,
      character_id:,
      name:,
      password:,
      number: wanted,
    ) -> {
      let number = store.character_id_number(character_id)
      fenced_chat_write(
        pool,
        epoch,
        fn(connection) {
          use _ <- result.try(sql.lock_character_for_chat(connection, number))
          use _ <- result.try(sql.lock_chat_name(connection, name))
          sql.join_or_create_chat_channel(
            connection,
            number,
            name,
            option.unwrap(password, ""),
            store.chat_channel_limit,
            wanted,
          )
        },
        fn(row: sql.JoinOrCreateChatChannelRow) {
          case row.result {
            0 ->
              store.ChatJoined(store.ChatMembership(
                character_id:,
                channel_id: row.channel_id,
                name: row.name,
                is_owner: row.is_owner,
                is_moderator: False,
                is_muted: False,
                number: row.slot,
              ))
            result -> chat_result(result)
          }
        },
      )
    }
    store.LeaveChatChannel(epoch:, character_id:, channel_id:) ->
      leaving_channel(pool, epoch, character_id, channel_id)
    store.KickChatMember(epoch:, character_id:, channel_id:, target:) ->
      changing_channel(
        pool,
        epoch,
        character_id,
        channel_id,
        Kicked,
        target,
        "",
      )
    store.SetChatModerator(
      epoch:,
      character_id:,
      channel_id:,
      target:,
      moderator:,
    ) ->
      changing_channel(
        pool,
        epoch,
        character_id,
        channel_id,
        case moderator {
          True -> AddModerator
          False -> RemoveModerator
        },
        target,
        "",
      )
    store.SetChatMute(epoch:, character_id:, channel_id:, target:, muted:) ->
      changing_channel(
        pool,
        epoch,
        character_id,
        channel_id,
        case muted {
          True -> Muted
          False -> Unmuted
        },
        target,
        "",
      )
    store.PassChatOwner(epoch:, character_id:, channel_id:, target:) ->
      changing_channel(
        pool,
        epoch,
        character_id,
        channel_id,
        PassOwner,
        target,
        "",
      )
    store.SetChatPassword(epoch:, character_id:, channel_id:, password:) -> {
      let #(action, password) = case password {
        Some(password) if password != "" -> #(AddPassword, password)
        Some(_) | None -> #(RemovePassword, "")
      }
      changing_channel(
        pool,
        epoch,
        character_id,
        channel_id,
        action,
        "",
        password,
      )
    }
    store.LoadChatMemberships(character_ids:) -> {
      use rows <- result.map(
        unit_of_work.query(fn() {
          sql.load_chat_memberships(
            pool.connection,
            list.map(character_ids, store.character_id_number),
          )
        }),
      )
      store.ChatMemberships(list.map(rows, chat_membership))
    }
    store.SettleChatChannels(character_ids:, channel_ids:) ->
      settle_chat(pool, character_ids, channel_ids)
    store.ListChatMembers(channel_id:, asker:) -> {
      use rows <- result.map(
        unit_of_work.query(fn() {
          sql.list_chat_members(
            pool.connection,
            channel_id,
            store.character_id_number(asker),
            store.chat_member_list_limit,
          )
        }),
      )
      store.ChatMembers(
        list.map(rows, fn(row) {
          chat_member(
            character_id: row.character_id,
            name: row.name,
            is_owner: row.is_owner,
            is_moderator: row.is_moderator,
            is_muted: row.is_muted,
          )
        }),
      )
    }
  }
}

/// The channels service's name in the writer epochs (genesis_prime/platform/store/service_writer).
const channels_writer = "channels"

/// Raises the channels service's writer epoch and then reads the characters' places and the
/// channels' owners (`service_writer.settle`).
fn settle_chat(
  pool: Pool,
  character_ids: List(store.CharacterId),
  channel_ids: List(Int),
) -> Result(store.ChatAnswer, Nil) {
  let ids = list.map(character_ids, store.character_id_number)
  use answers <- result.map(
    unit_of_work.query(fn() {
      service_writer.settle(
        pool:,
        service: channels_writer,
        read: fn(connection) {
          use memberships <- result.try(sql.load_chat_memberships(
            connection,
            ids,
          ))
          use owners <- result.map(sql.load_chat_owners(connection, channel_ids))
          #(memberships.rows, owners.rows)
        },
      )
    }),
  )
  let #(epoch, #(memberships, owners)) = case answers {
    [answer] -> answer
    _ -> panic as "a settle gives one answer"
  }
  store.ChatSettled(
    epoch:,
    memberships: list.map(memberships, chat_membership),
    owners: list.map(owners, chat_owner),
  )
}

fn chat_membership(row: sql.LoadChatMembershipsRow) -> store.ChatMembership {
  store.ChatMembership(
    character_id: store.character_id(row.character_id),
    channel_id: row.channel_id,
    name: row.name,
    is_owner: row.is_owner,
    is_moderator: row.is_moderator,
    is_muted: row.is_muted,
    number: row.slot,
  )
}

fn chat_owner(row: sql.LoadChatOwnersRow) -> store.ChatOwner {
  store.ChatOwner(
    channel_id: row.channel_id,
    member: chat_member(
      character_id: row.character_id,
      name: row.name,
      is_owner: True,
      is_moderator: row.is_moderator,
      is_muted: row.is_muted,
    ),
  )
}

fn chat_member(
  character_id character_id: Int,
  name name: String,
  is_owner is_owner: Bool,
  is_moderator is_moderator: Bool,
  is_muted is_muted: Bool,
) -> store.ChatMember {
  store.ChatMember(
    character_id: store.character_id(character_id),
    name:,
    is_owner:,
    is_moderator:,
    is_muted:,
  )
}

/// A write of the channels service in one unit of work, fenced by its writer epoch
/// (`service_writer.fenced`): `answer` reads the one row `work` gives, and an older epoch is
/// `ChatStale`.
fn fenced_chat_write(
  pool: Pool,
  epoch: Int,
  work: fn(pog.Connection) -> Result(pog.Returned(row), pog.QueryError),
  answer: fn(row) -> store.ChatAnswer,
) -> Result(store.ChatAnswer, Nil) {
  unit_of_work.attempt(fn() {
    service_writer.fenced(pool:, service: channels_writer, epoch:, work:)
  })
  |> one_row_answer(
    answer: fn(fenced) {
      case fenced {
        service_writer.Stale -> store.ChatStale
        service_writer.Ran(pog.Returned(rows: [row], ..)) -> answer(row)
        service_writer.Ran(_) -> panic as "a chat write returns exactly one row"
      }
    },
    refused: store.ChatConstraintRefused,
  )
}

/// The client's ChatChannelAction values (client-facts.toml, "lua.ChatSystemLib.ChatChannelAction"),
/// which change_chat_channel.sql takes by number.
type ChatChannelAction {
  PassOwner
  AddModerator
  RemoveModerator
  Muted
  Unmuted
  Kicked
  AddPassword
  RemovePassword
}

fn chat_channel_action_number(action: ChatChannelAction) -> Int {
  case action {
    PassOwner -> 1
    AddModerator -> 2
    RemoveModerator -> 3
    Muted -> 4
    Unmuted -> 5
    Kicked -> 6
    AddPassword -> 8
    RemovePassword -> 9
  }
}

/// A leave of a channel in one fenced write: the channel's row lock, the leave and, when the
/// leaver was the owner, the owner's row. The table's trigger has passed the ownership on by the
/// time it is read, so the member that holds it now is the new owner; none when the channel
/// was deleted with the leaver's row.
fn leaving_channel(
  pool: Pool,
  epoch: Int,
  character_id: CharacterId,
  channel_id: Int,
) -> Result(store.ChatAnswer, Nil) {
  fenced_chat_write(
    pool,
    epoch,
    fn(connection) {
      use _ <- result.try(sql.lock_chat_channel(connection, channel_id))
      use left <- result.try(sql.leave_chat_channel(
        connection,
        channel_id,
        store.character_id_number(character_id),
      ))
      case left.rows {
        [sql.LeaveChatChannelRow(result: 0, was_owner: True)] ->
          present_owner(connection, channel_id)
          |> result.map(fn(new_owner) { unit_of_work.one(#(0, new_owner)) })
        [row] -> Ok(unit_of_work.one(#(row.result, None)))
        _ -> panic as "the leave statement returns exactly one row"
      }
    },
    fn(left) {
      case left {
        #(0, new_owner) -> store.ChatLeft(new_owner:)
        #(result, _) -> chat_result(result)
      }
    },
  )
}

/// The member that owns the channel as the transaction sees it, after the table's trigger has
/// passed the ownership on; none when the channel was deleted.
fn present_owner(
  connection: pog.Connection,
  channel_id: Int,
) -> Result(Option(store.ChatMember), pog.QueryError) {
  use owners <- result.map(sql.load_chat_owners(connection, [channel_id]))
  list.first(owners.rows)
  |> option.from_result
  |> option.map(fn(row) { chat_owner(row).member })
}

/// A change of a channel or of one of its members by the action, in one fenced write: the
/// channel's row lock, change_chat_channel.sql and then what the action needs more. `target` is
/// the name of the member an action 1 to 6 changes, and `password` the one an AddPassword gives.
/// Passing ownership promotes the target once the asker's flag is cleared: its row is there to
/// promote, since the first statement found it and the channel's lock is held, as is a delete's
/// of the target's character. A kick of the owner reads the owner the table's trigger passed
/// the channel to.
fn changing_channel(
  pool: Pool,
  epoch: Int,
  character_id: CharacterId,
  channel_id: Int,
  action: ChatChannelAction,
  target: String,
  password: String,
) -> Result(store.ChatAnswer, Nil) {
  fenced_chat_write(
    pool,
    epoch,
    fn(connection) {
      use _ <- result.try(sql.lock_chat_channel(connection, channel_id))
      use changed <- result.try(sql.change_chat_channel(
        connection,
        store.character_id_number(character_id),
        channel_id,
        name_fold.fold(name: target),
        chat_channel_action_number(action),
        password,
      ))
      let row = case changed.rows {
        [row] -> row
        _ -> panic as "the change statement returns exactly one row"
      }
      let unchanged = Ok(unit_of_work.one(#(row, None)))
      use <- bool.guard(when: row.result != 0, return: unchanged)
      case action {
        PassOwner -> {
          use promoted <- result.try(sql.promote_chat_owner(
            connection,
            channel_id,
            row.target_id,
          ))
          case promoted.rows {
            [_] -> unchanged
            _ ->
              panic as "the target the demote found is promoted, the channel being locked and a character's delete holding it too"
          }
        }
        Kicked if row.target_is_owner -> {
          use new_owner <- result.map(present_owner(connection, channel_id))
          unit_of_work.one(#(row, new_owner))
        }
        Kicked
        | AddModerator
        | RemoveModerator
        | Muted
        | Unmuted
        | AddPassword
        | RemovePassword -> unchanged
      }
    },
    fn(changed) {
      let #(row, new_owner) = changed
      change_answer(action, row, new_owner)
    },
  )
}

/// The answer of a change from its statement's row, with the owner a kick passed the channel to.
fn change_answer(
  action: ChatChannelAction,
  row: sql.ChangeChatChannelRow,
  new_owner: Option(store.ChatMember),
) -> store.ChatAnswer {
  use <- bool.lazy_guard(when: row.result != 0, return: fn() {
    chat_result(row.result)
  })
  let target =
    chat_member(
      character_id: row.target_id,
      name: row.target_name,
      is_owner: row.target_is_owner,
      is_moderator: row.target_is_moderator,
      is_muted: row.target_is_muted,
    )
  case action {
    Kicked -> store.ChatKicked(target:, new_owner:)
    PassOwner -> store.ChatPassed(target:, asker_muted: row.asker_is_muted)
    AddModerator | RemoveModerator | Muted | Unmuted ->
      store.ChatMemberChanged(target:)
    AddPassword | RemovePassword -> store.ChatDone
  }
}

/// The answer for the number a chat statement gives, which is the client's result: 0 is done.
/// The statements give no other number.
fn chat_result(result: Int) -> store.ChatAnswer {
  case result {
    0 -> store.ChatDone
    1 -> store.ChatRefused(store.ChatChannelDoesNotExist)
    2 -> store.ChatRefused(store.WrongChatPassword)
    3 -> store.ChatRefused(store.ChatNoPermission)
    12 -> store.ChatRefused(store.AlreadyChatMember)
    14 -> store.ChatRefused(store.NotChatMember)
    20 -> store.ChatRefused(store.InvalidChatTarget)
    23 -> store.ChatRefused(store.TooManyChatChannels)
    _ -> panic as "a chat statement answers only the client's results it names"
  }
}

/// Runs the player's bind point's request: one transaction, the character's row lock
/// (lock_character_for_save.sql) and then save_bind_point.sql, which names the account, the
/// character, the epoch and the sequence. A bind stored is `BindSaved`, one a later login or a
/// newer write fenced out `BindNotHeld`, and a refusal of the id check `BindRefused`;
/// `Error(Nil)` when the database is away.
fn bind(pool: Pool, request: BindRequest) -> Result(BindAnswer, Nil) {
  let SaveBindPoint(
    account_id:,
    character_id:,
    session_epoch:,
    save_sequence:,
    bind_point_id:,
  ) = request
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let attempted =
    locked(pool:, account_id:, character_id:, statement: fn(connection) {
      sql.save_bind_point(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        save_sequence,
        bind_point_id,
      )
    })
  one_row_answer(
    attempted,
    answer: fn(row) {
      case row {
        sql.SaveBindPointRow(saved: 0) -> BindNotHeld
        sql.SaveBindPointRow(saved: _) -> BindSaved
      }
    },
    refused: BindRefused,
  )
}

/// Runs one of the player's decor's requests as one transaction on the character's row lock, so
/// the decor, the money and the bag item are stored together or not at all.
///
/// ```text
/// SaveDecor      ─▶ set_currency / set_account_currency, each ─▶ insert_residence_decor
///                   ─▶ update_residence_decor ─▶ delete_residence_decor
/// SaveHousePlug  ─▶ set_currency, each ─▶ update_residence_decor
///                   ─▶ save_residence_plug or delete_residence_plug
/// CrateDecorItem ─▶ delete_character_item or spend_character_item ─▶ insert_residence_decor
/// a statement that changes fewer rows than asked ─▶ all of it back (`DecorNotSaved`)
/// ```
fn decor(
  pool: Pool,
  request: store.DecorRequest,
) -> Result(store.DecorAnswer, Nil) {
  let AccountId(account_id) = request.account_id
  let character_id = store.character_id_number(request.character_id)
  let session_epoch = store.session_epoch_number(request.session_epoch)
  use connection <- unit_of_work.on_character_lock(
    pool:,
    account_id:,
    character_id:,
    not_held: store.DecorNotSaved,
    refused: fn(constraint) { store.DecorRefused(constraint:) },
  )
  case request {
    store.SaveDecor(
      residence_id:,
      added:,
      changed: restated,
      removed:,
      currencies:,
      account_currencies:,
      ..,
    ) -> {
      use _ <- result.try(set_currencies(
        connection:,
        account_id:,
        character_id:,
        session_epoch:,
        currencies:,
      ))
      use _ <- result.try(
        list.try_map(account_currencies, fn(change) {
          unit_of_work.changed(sql.set_account_currency(
            connection,
            character_id,
            account_id,
            session_epoch,
            change.currency_type_id,
            change.held,
            change.after,
          ))
        }),
      )
      use made <- result.try(added_decor(
        connection:,
        account_id:,
        character_id:,
        session_epoch:,
        residence_id:,
        decor: added,
      ))
      // The changed rows go before the destroyed ones, so no link to a destroyed decor is left
      // for the database to clear.
      use _ <- result.try(updated_decor(
        connection:,
        account_id:,
        character_id:,
        session_epoch:,
        residence_id:,
        decor: restated,
      ))
      let saved = store.DecorSaved(added: made)
      use <- bool.guard(removed == [], Ok(saved))
      use destroyed <- result.try(
        sql.delete_residence_decor(
          connection,
          character_id,
          account_id,
          session_epoch,
          residence_id,
          removed,
        )
        |> result.map_error(Failed),
      )
      use <- bool.guard(
        list.length(destroyed.rows) != list.length(removed),
        Error(Unchanged),
      )
      Ok(saved)
    }
    store.SaveHousePlug(
      residence_id:,
      plot_index:,
      known:,
      plug:,
      changed: crated,
      currencies:,
      ..,
    ) -> {
      use _ <- result.try(set_currencies(
        connection:,
        account_id:,
        character_id:,
        session_epoch:,
        currencies:,
      ))
      use _ <- result.try(updated_decor(
        connection:,
        account_id:,
        character_id:,
        session_epoch:,
        residence_id:,
        decor: crated,
      ))
      // The statements take no row as 0, which no stored plug is.
      let known = option.unwrap(known, 0)
      use _ <- result.map(case plug {
        Some(plug) ->
          unit_of_work.changed(sql.save_residence_plug(
            connection,
            character_id,
            account_id,
            session_epoch,
            residence_id,
            plot_index,
            known,
            plug,
          ))
          |> result.replace(Nil)
        None ->
          unit_of_work.changed(sql.delete_residence_plug(
            connection,
            character_id,
            account_id,
            session_epoch,
            residence_id,
            plot_index,
            known,
          ))
          |> result.replace(Nil)
      })
      store.DecorSaved(added: [])
    }
    store.CrateDecorItem(residence_id:, item:, stack_count:, decor:, ..) -> {
      use _ <- result.try(case stack_count {
        None ->
          unit_of_work.changed(sql.delete_character_item(
            connection,
            character_id,
            account_id,
            session_epoch,
            item.item_guid,
            item.location,
            item.bag_index,
            item.stack_count,
            item.words.charges,
          ))
          |> result.replace(Nil)
        Some(left) ->
          unit_of_work.changed(sql.spend_character_item(
            connection,
            character_id,
            account_id,
            session_epoch,
            item.item_guid,
            item.location,
            item.bag_index,
            item.stack_count,
            left,
            item.words.charges,
            item.words.charges,
          ))
          |> result.replace(Nil)
      })
      use made <- result.map(
        added_decor(
          connection:,
          account_id:,
          character_id:,
          session_epoch:,
          residence_id:,
          decor: [decor],
        ),
      )
      store.DecorSaved(added: made)
    }
  }
}

/// Each currency set from what the login holds to its new total (set_currency.sql); `Unchanged`
/// when one is not as held or a later login holds the character.
fn set_currencies(
  connection connection: pog.Connection,
  account_id account_id: Int,
  character_id character_id: Int,
  session_epoch session_epoch: Int,
  currencies currencies: List(store.CurrencyChange),
) -> Result(Nil, RolledBack) {
  list.try_each(currencies, fn(change) {
    unit_of_work.changed(sql.set_currency(
      connection,
      character_id,
      account_id,
      session_epoch,
      change.currency_type_id,
      change.held,
      change.after,
    ))
  })
}

/// The columns a decor's place is stored in; a decor in the crate takes the values migration
/// 0113 asks of one.
type DecorColumns {
  DecorColumns(
    decor_type: Int,
    mannequin_word: Int,
    plot_index: Int,
    scale: Float,
    position: store.DecorPosition,
    rotation: store.DecorRotation,
    parent: Int,
  )
}

fn decor_columns(placed: Option(store.Placement)) -> DecorColumns {
  case placed {
    None ->
      DecorColumns(
        decor_type: 0,
        mannequin_word: 0,
        plot_index: store.no_plot,
        scale: 0.0,
        position: store.DecorPosition(x: 0.0, y: 0.0, z: 0.0),
        rotation: store.DecorRotation(x: 0.0, y: 0.0, z: 0.0, w: 1.0),
        parent: 0,
      )
    Some(placement) ->
      DecorColumns(
        decor_type: store.placed_type_number(placement.placed_type),
        mannequin_word: placement.mannequin_word,
        plot_index: placement.plot_index,
        scale: placement.scale,
        position: placement.position,
        rotation: placement.rotation,
        parent: option.unwrap(placement.parent_decor_id, 0),
      )
  }
}

/// The new decor of a residence, in the order given (insert_residence_decor.sql); `Unchanged`
/// when the residence is not the character's or a later login holds it. No decor runs no
/// statement.
fn added_decor(
  connection connection: pog.Connection,
  account_id account_id: Int,
  character_id character_id: Int,
  session_epoch session_epoch: Int,
  residence_id residence_id: Int,
  decor decor: List(store.NewDecor),
) -> Result(List(store.HeldDecor), RolledBack) {
  use <- bool.guard(decor == [], Ok([]))
  let columns = list.map(decor, fn(new) { decor_columns(new.placed) })
  use returned <- result.try(
    sql.insert_residence_decor(
      connection,
      character_id,
      account_id,
      session_epoch,
      residence_id,
      list.map(decor, fn(new) {
        let HousingDecorInfoId(number) = new.housing_decor_info_id
        number
      }),
      list.map(decor, fn(new) { new.color_shift_id }),
      list.map(columns, fn(column) { column.decor_type }),
      list.map(columns, fn(column) { column.mannequin_word }),
      list.map(columns, fn(column) { column.plot_index }),
      list.map(columns, fn(column) { column.scale }),
      list.map(columns, fn(column) { column.position.x }),
      list.map(columns, fn(column) { column.position.y }),
      list.map(columns, fn(column) { column.position.z }),
      list.map(columns, fn(column) { column.rotation.x }),
      list.map(columns, fn(column) { column.rotation.y }),
      list.map(columns, fn(column) { column.rotation.z }),
      list.map(columns, fn(column) { column.rotation.w }),
      list.map(columns, fn(column) { column.parent }),
    )
    |> result.map_error(Failed),
  )
  use <- bool.guard(
    when: list.length(returned.rows) != list.length(decor),
    return: Error(Unchanged),
  )
  // The ids are made in the order the rows are inserted, the order given.
  let ids =
    list.map(returned.rows, fn(row) { row.decor_id })
    |> list.sort(int.compare)
  Ok(
    list.map2(ids, decor, fn(decor_id, new) {
      store.HeldDecor(
        decor_id:,
        housing_decor_info_id: new.housing_decor_info_id,
        color_shift_id: new.color_shift_id,
        placed: new.placed,
      )
    }),
  )
}

/// The held decor stored as given (update_residence_decor.sql); `Unchanged` when one is not the
/// residence's or a later login holds the character. No decor runs no statement.
fn updated_decor(
  connection connection: pog.Connection,
  account_id account_id: Int,
  character_id character_id: Int,
  session_epoch session_epoch: Int,
  residence_id residence_id: Int,
  decor decor: List(store.HeldDecor),
) -> Result(Nil, RolledBack) {
  use <- bool.guard(decor == [], Ok(Nil))
  let columns = list.map(decor, fn(held) { decor_columns(held.placed) })
  use returned <- result.try(
    sql.update_residence_decor(
      connection,
      character_id,
      account_id,
      session_epoch,
      residence_id,
      list.map(decor, fn(held) { held.decor_id }),
      list.map(decor, fn(held) { held.color_shift_id }),
      list.map(columns, fn(column) { column.decor_type }),
      list.map(columns, fn(column) { column.mannequin_word }),
      list.map(columns, fn(column) { column.plot_index }),
      list.map(columns, fn(column) { column.scale }),
      list.map(columns, fn(column) { column.position.x }),
      list.map(columns, fn(column) { column.position.y }),
      list.map(columns, fn(column) { column.position.z }),
      list.map(columns, fn(column) { column.rotation.x }),
      list.map(columns, fn(column) { column.rotation.y }),
      list.map(columns, fn(column) { column.rotation.z }),
      list.map(columns, fn(column) { column.rotation.w }),
      list.map(columns, fn(column) { column.parent }),
    )
    |> result.map_error(Failed),
  )
  use <- bool.guard(
    when: list.length(returned.rows) != list.length(decor),
    return: Error(Unchanged),
  )
  Ok(Nil)
}

/// Runs a read of a home: no lock and no transaction, so its owner is not touched
/// (find_home.sql, and load_home_decor.sql or load_home_decor_rows.sql for the decor).
/// `Error(Nil)` when the database is away.
fn homes(
  pool: Pool,
  request: store.HomeRequest,
) -> Result(store.HomeAnswer, Nil) {
  case request {
    store.FindHome(by:, reader:) -> found_home(pool, by:, reader:)
    store.ReadHome(residence_id:, reader:, rows:) -> {
      use found <- result.try(found_home(
        pool,
        by: store.ByResidence(residence_id:),
        reader:,
      ))
      case found {
        store.HomeFound(home:, ignored:, level:, link:) ->
          home_decor(pool, residence_id:, rows:)
          |> result.map(store.HomeRead(home:, ignored:, level:, link:, decor: _))
        store.HomeRead(..)
        | store.NoHome(..)
        | store.NoOwner
        | store.OpenHomes(..) -> Ok(store.NoOwner)
      }
    }
    store.ListOpenHomes(asker:, most:, points:) ->
      unit_of_work.query(fn() {
        sql.list_open_homes(
          pool.connection,
          store.character_id_number(asker),
          most,
          points,
        )
      })
      |> result.map(fn(rows) {
        store.OpenHomes(
          homes: list.map(rows, fn(row) {
            store.OpenHome(
              owner: store.character_id(number: row.character_id),
              owner_name: row.name,
            )
          }),
        )
      })
  }
}

/// The home `by` names. An id the tables' `bigint` keys cannot hold, which the client's 64 bits
/// can name, is nobody's.
fn found_home(
  pool: Pool,
  by by: store.HomeBy,
  reader reader: store.CharacterId,
) -> Result(store.HomeAnswer, Nil) {
  let key = fn(number) {
    case number < 0 || number > largest_key {
      True -> 0
      False -> number
    }
  }
  let #(name, character_id, residence_id) = case by {
    store.ByName(folded:) -> #(folded, 0, 0)
    store.ByCharacter(character_id:) -> #(
      "",
      key(store.character_id_number(character_id)),
      0,
    )
    store.ByResidence(residence_id:) -> #("", 0, key(residence_id))
  }
  unit_of_work.query(fn() {
    sql.find_home(
      pool.connection,
      name,
      character_id,
      residence_id,
      store.character_id_number(reader),
    )
  })
  |> result.map(fn(rows) {
    case rows {
      [] -> store.NoOwner
      [sql.FindHomeRow(residence_id: 0, name:, ..), ..] ->
        store.NoHome(owner_name: name)
      [row, ..] ->
        store.HomeFound(
          home: store.Home(
            residence: held_residence(
              residence_id: row.residence_id,
              housing_property_info_id: row.housing_property_info_id,
              house_plug_item_id: row.house_plug_item_id,
            ),
            owner: store.character_id(number: row.character_id),
            owner_name: row.name,
          ),
          ignored: row.ignored,
          level: residence_privacy_level.from_value(row.privacy),
          link: case row.link {
            -1 -> None
            permission -> Some(neighbour_level.from_value(permission))
          },
        )
    }
  })
}

/// The placed decor of the residence that `rows` names.
fn home_decor(
  pool: Pool,
  residence_id residence_id: Int,
  rows rows: store.HomeRows,
) -> Result(List(store.HeldDecor), Nil) {
  case rows {
    store.EveryRow ->
      unit_of_work.query(fn() {
        sql.load_home_decor(pool.connection, residence_id)
      })
      |> result.map(
        list.map(_, fn(row) {
          held_decor(sql.LoadCharacterDecorRow(
            decor_id: row.decor_id,
            housing_decor_info_id: row.housing_decor_info_id,
            color_shift_id: row.color_shift_id,
            decor_type: row.decor_type,
            mannequin_word: row.mannequin_word,
            plot_index: row.plot_index,
            scale: row.scale,
            position_x: row.position_x,
            position_y: row.position_y,
            position_z: row.position_z,
            rotation_x: row.rotation_x,
            rotation_y: row.rotation_y,
            rotation_z: row.rotation_z,
            rotation_w: row.rotation_w,
            parent_decor_id: row.parent_decor_id,
          ))
        }),
      )
    store.OnlyRows(decor_ids: []) -> Ok([])
    store.OnlyRows(decor_ids:) ->
      unit_of_work.query(fn() {
        sql.load_home_decor_rows(pool.connection, residence_id, decor_ids)
      })
      |> result.map(
        list.map(_, fn(row) {
          held_decor(sql.LoadCharacterDecorRow(
            decor_id: row.decor_id,
            housing_decor_info_id: row.housing_decor_info_id,
            color_shift_id: row.color_shift_id,
            decor_type: row.decor_type,
            mannequin_word: row.mannequin_word,
            plot_index: row.plot_index,
            scale: row.scale,
            position_x: row.position_x,
            position_y: row.position_y,
            position_z: row.position_z,
            rotation_x: row.rotation_x,
            rotation_y: row.rotation_y,
            rotation_z: row.rotation_z,
            rotation_w: row.rotation_w,
            parent_decor_id: row.parent_decor_id,
          ))
        }),
      )
  }
}

/// A decor as its row holds it.
fn held_decor(row: sql.LoadCharacterDecorRow) -> store.HeldDecor {
  store.HeldDecor(
    decor_id: row.decor_id,
    housing_decor_info_id: HousingDecorInfoId(row.housing_decor_info_id),
    color_shift_id: row.color_shift_id,
    placed: row_placement(row),
  )
}

/// Where the row stands its decor, `None` for the crate's type 0. Migration 0113 lets a row's
/// type be 0, 4, 6 or 8.
fn row_placement(row: sql.LoadCharacterDecorRow) -> Option(store.Placement) {
  case store.placed_type(number: row.decor_type) {
    Error(Nil) -> panic as "the table's check lets no other decor type in"
    Ok(None) -> None
    Ok(Some(placed_type)) ->
      Some(
        store.Placement(
          placed_type:,
          mannequin_word: row.mannequin_word,
          plot_index: row.plot_index,
          scale: row.scale,
          position: store.DecorPosition(
            x: row.position_x,
            y: row.position_y,
            z: row.position_z,
          ),
          rotation: store.DecorRotation(
            x: row.rotation_x,
            y: row.rotation_y,
            z: row.rotation_z,
            w: row.rotation_w,
          ),
          parent_decor_id: case row.parent_decor_id {
            0 -> None
            parent -> Some(parent)
          },
        ),
      )
  }
}

/// Runs the player's residence's request: one transaction, the character's row lock
/// (lock_character_for_save.sql) and then settle_character.sql, which names the account, the
/// character, the epoch and the property. A residence made is `ResidenceSettled`, the one the
/// character already held `ResidenceAlreadySettled`, a character another login holds (or none of
/// the account's) `ResidenceNotHeld`, and a refusal of the property check `ResidenceRefused`;
/// `Error(Nil)` when the database is away.
fn residence(
  pool: Pool,
  request: store.ResidenceRequest,
) -> Result(store.ResidenceAnswer, Nil) {
  case request {
    store.SettleCharacter(
      account_id:,
      character_id:,
      session_epoch:,
      housing_property_info_id:,
    ) ->
      settled_character(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        housing_property_info_id:,
      )
    store.SetPrivacy(account_id:, character_id:, session_epoch:, level:) ->
      set_privacy(pool:, account_id:, character_id:, session_epoch:, level:)
  }
}

/// One transaction: the character's row lock and then set_residence_privacy.sql.
fn set_privacy(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  level level: ResidencePrivacyLevel,
) -> Result(store.ResidenceAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.set_residence_privacy(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      residence_privacy_level.to_value(level),
    )
  })
  |> one_row_answer(
    answer: fn(row) {
      case row.changed {
        0 -> store.ResidenceNotHeld
        _ -> store.PrivacySaved
      }
    },
    refused: store.ResidenceRefused,
  )
}

fn settled_character(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  housing_property_info_id housing_property_info_id: Int,
) -> Result(store.ResidenceAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let attempted =
    locked(pool:, account_id:, character_id:, statement: fn(connection) {
      sql.settle_character(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        housing_property_info_id,
      )
    })
  one_row_answer(
    attempted,
    answer: fn(row) {
      let residence =
        held_residence(
          residence_id: row.residence_id,
          housing_property_info_id: row.housing_property_info_id,
          house_plug_item_id: row.house_plug_item_id,
        )
      case row {
        sql.SettleCharacterRow(held: 0, ..) -> store.ResidenceNotHeld
        sql.SettleCharacterRow(added: 0, ..) ->
          store.ResidenceAlreadySettled(residence)
        sql.SettleCharacterRow(..) -> store.ResidenceSettled(residence)
      }
    },
    refused: store.ResidenceRefused,
  )
}

/// A residence as its row holds it, with the house plot's stored plug: 0 is none.
fn held_residence(
  residence_id residence_id: Int,
  housing_property_info_id housing_property_info_id: Int,
  house_plug_item_id house_plug_item_id: Int,
) -> store.HeldResidence {
  store.with_house_plug(
    residence: store.HeldResidence(residence_id:, housing_property_info_id:),
    plug: case house_plug_item_id {
      0 -> None
      plug -> Some(plug)
    },
  )
}

/// The character a character info lookup names: its row by primary key, read in no transaction
/// and with no lock (read_character_info.sql), so a login that holds the character is not
/// touched. An id the table's `bigint` key cannot hold, which the client's 64 bits can name, is
/// no character's: it is `InfoNotFound` without a query, as is an id no row holds.
/// `Error(Nil)` when the database is away.
fn info(
  pool: Pool,
  request: store.InfoRequest,
) -> Result(store.InfoAnswer, Nil) {
  let ReadInfo(character_id:) = request
  let number = store.character_id_number(character_id)
  case number < 0 || number > largest_key {
    True -> Ok(InfoNotFound)
    False ->
      unit_of_work.query(fn() {
        sql.read_character_info(pool.connection, number)
      })
      |> result.map(fn(rows) {
        case rows {
          [] -> InfoNotFound
          [row] ->
            store.InfoFound(info: character_info(
              character_id: row.character_id,
              name: row.name,
              faction_id: row.faction_id,
              class_id: row.class_id,
              path: row.path,
              level: row.level,
              last_saved_ms: row.last_saved_ms,
            ))
          _ -> panic as "a primary key names at most one row"
        }
      })
  }
}

/// Runs one of the player's items' requests: each is one transaction, the
/// character's row lock (lock_character_for_save.sql) and then one statement
/// that names the account, the character, the epoch and each item as the request
/// holds it (move_character_items.sql, split_character_item.sql,
/// merge_character_items.sql, delete_character_item.sql, buy_from_vendor.sql,
/// craft_item.sql, set_currency.sql); an AMP reset runs save_place.sql and then set_currency.sql,
/// both or neither; a spend or a delete of a use that taught recipes or opened action sets runs
/// learn_character_schematics.sql or open_character_action_sets.sql after its statement matched,
/// in the same transaction. A
/// move answers `ItemsSaved` when it moved as many items as the request has moves, a split
/// `ItemMade` with the new stack's guid, a craft `StacksMade` with the stacks it made, a merge
/// and a delete `ItemsSaved`, a purchase `Bought` with the amount of its currency left and the
/// stacks it made, a sale `Sold` with the amount of its currency held after it, a turn-in
/// `TurnedIn` with the credits held after it and the stacks it made, a currency set and an AMP
/// reset `CurrencySet` with the amount held after it, a daily login claim `DailyLoginClaimed`
/// with the stacks it made and the row it stored (or `DailyLoginAlreadyClaimed` with the stored
/// row when another claim moved first);
/// each answers `ItemsNotSaved` when it changed nothing and `SaveRefused` when a
/// check or the unique key of the character_item table refused a place;
/// `Error(Nil)` when the database is away.
fn items(pool: Pool, request: ItemsRequest) -> Result(ItemsAnswer, Nil) {
  case request {
    store.SwapTrade(swap:) -> swap_trade(pool:, swap:)
    store.EndRentals(
      account_id:,
      character_id:,
      session_epoch:,
      ended_by_unix_ms:,
    ) ->
      end_rentals(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        ended_by_unix_ms:,
      )
    store.ChangeItemRunes(
      account_id:,
      character_id:,
      session_epoch:,
      item:,
      flags_set:,
      runes:,
      taken:,
      paid:,
      made:,
    ) ->
      change_item_runes(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        item:,
        flags_set:,
        runes:,
        taken:,
        paid:,
        made:,
      )
    store.RepairItems(
      account_id:,
      character_id:,
      session_epoch:,
      currency_type_id:,
      held:,
      cost:,
      repaired:,
    ) ->
      repair_items(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        currency_type_id:,
        held:,
        cost:,
        repaired:,
      )
    store.TakeTaxedCredits(
      account_id:,
      character_id:,
      session_epoch:,
      held:,
      after:,
      guild:,
    ) ->
      take_taxed_credits(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        held:,
        after:,
        guild:,
      )
    store.ConvertResource(
      account_id:,
      character_id:,
      session_epoch:,
      taken:,
      satchel:,
      placed:,
      currencies:,
      account_currencies:,
      reputations:,
    ) ->
      convert_resource(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        taken:,
        satchel:,
        placed:,
        currencies:,
        account_currencies:,
        reputations:,
      )
    store.ResetAmps(place_save:, credits_held:, credits_after:) ->
      reset_amps(pool:, save: place_save, credits_held:, credits_after:)
    store.ClaimDailyLogin(
      account_id:,
      character_id:,
      session_epoch:,
      expected_claimed_through:,
      daily_login:,
      placed:,
      held_days:,
    ) ->
      claim_daily_login(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        expected_claimed_through:,
        daily_login:,
        placed:,
        held_days:,
      )
    store.ClaimRewardTrack(
      account_id:,
      character_id:,
      session_epoch:,
      expected_claimed_mask:,
      row:,
      reward:,
      credits_held:,
      credits_after:,
    ) ->
      claim_reward_track(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        expected_claimed_mask:,
        row:,
        reward:,
        credits_held:,
        credits_after:,
      )
    store.OpenBag(
      account_id:,
      character_id:,
      session_epoch:,
      bag:,
      bag_after:,
      placed:,
      satchel:,
    ) ->
      open_bag(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        bag:,
        bag_after:,
        placed:,
        satchel:,
      )
    store.CraftItem(
      account_id:,
      character_id:,
      session_epoch:,
      tradeskill_id:,
      experience:,
      experience_after:,
      taken:,
      satchel:,
      placed:,
    ) ->
      craft_item(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        tradeskill_id:,
        experience:,
        experience_after:,
        taken:,
        satchel:,
        placed:,
      )
    MoveItems(account_id:, character_id:, session_epoch:, moves:) ->
      move_items(pool:, account_id:, character_id:, session_epoch:, moves:)
    SplitItem(account_id:, character_id:, session_epoch:, source:, count:, to:) ->
      split_item(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        source:,
        count:,
        to:,
      )
    MergeItems(
      account_id:,
      character_id:,
      session_epoch:,
      source:,
      target:,
      count:,
    ) ->
      merge_items(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        source:,
        target:,
        count:,
      )
    DeleteItem(account_id:, character_id:, session_epoch:, item:, gives:) ->
      delete_item(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        item:,
        gives:,
      )
    SpendItem(
      account_id:,
      character_id:,
      session_epoch:,
      item:,
      stack_count:,
      charges:,
      gives:,
    ) ->
      spend_item(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        item:,
        stack_count:,
        charges:,
        gives:,
      )
    MoveToSatchel(
      account_id:,
      character_id:,
      session_epoch:,
      item:,
      count:,
      material:,
    ) ->
      move_to_satchel(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        item:,
        count:,
        material:,
      )
    MoveFromSatchel(
      account_id:,
      character_id:,
      session_epoch:,
      material:,
      item2_id:,
      grow:,
      make:,
    ) ->
      move_from_satchel(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        material:,
        item2_id:,
        grow:,
        make:,
      )
    BuyFromVendor(
      account_id:,
      character_id:,
      session_epoch:,
      currency_type_id:,
      held:,
      cost:,
      grow:,
      make:,
      satchel:,
      item2_id:,
      reuse_item_guid:,
    ) ->
      buy_from_vendor(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        currency_type_id:,
        held:,
        cost:,
        grow:,
        make:,
        satchel:,
        item2_id:,
        reuse_item_guid:,
      )
    SellToVendor(
      account_id:,
      character_id:,
      session_epoch:,
      currency_type_id:,
      held:,
      after:,
      sold:,
    ) ->
      sell_to_vendor(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        currency_type_id:,
        held:,
        after:,
        sold:,
      )
    SetAccountCurrency(
      account_id:,
      character_id:,
      session_epoch:,
      account_currency_type_id:,
      held:,
      after:,
    ) ->
      set_account_currency(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        account_currency_type_id:,
        held:,
        after:,
      )
    SetCurrency(
      account_id:,
      character_id:,
      session_epoch:,
      currency_type_id:,
      held:,
      after:,
    ) ->
      set_currency(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        currency_type_id:,
        held:,
        after:,
      )
    UnlockPath(
      account_id:,
      character_id:,
      session_epoch:,
      held_paths:,
      paths_after:,
      account_currency_type_id:,
      held:,
      after:,
    ) ->
      unlock_path(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        held_paths:,
        paths_after:,
        account_currency_type_id:,
        held:,
        after:,
      )
    ChangePath(
      account_id:,
      character_id:,
      session_epoch:,
      held_path:,
      path_after:,
      unlocked_paths:,
      held_changed_at:,
      changed_at_after:,
      account_currency_type_id:,
      fee:,
      held:,
      after:,
    ) ->
      change_path(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        held_path:,
        path_after:,
        unlocked_paths:,
        held_changed_at:,
        changed_at_after:,
        account_currency_type_id:,
        fee:,
        held:,
        after:,
      )
    TurnInQuest(
      account_id:,
      character_id:,
      session_epoch:,
      save_sequence:,
      saved_at_unix_ms:,
      place:,
      return_place:,
      copy:,
      health:,
      experience:,
      rest_experience:,
      path_experience:,
      level:,
      quests:,
      action_sets:,
      credits_held:,
      credits_after:,
      currencies:,
      placed:,
      reputations:,
      account_currencies:,
      tradeskills:,
      achievements:,
      track_points:,
      wear:,
    ) ->
      turn_in_quest(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        save_sequence:,
        saved_at_unix_ms:,
        place:,
        return_place:,
        copy:,
        health:,
        experience:,
        rest_experience:,
        path_experience:,
        level:,
        quests:,
        action_sets:,
        credits_held:,
        credits_after:,
        currencies:,
        placed:,
        reputations:,
        account_currencies:,
        tradeskills:,
        achievements:,
        track_points:,
        wear:,
      )
  }
}

/// A quest turned in: save_place.sql, then turn_in_rewards.sql, which also sets each standing
/// of `reputations` to its total, then set_currency.sql for each of `currencies`, then
/// add_account_currency.sql for `account_currencies` when there are any, then
/// save_character_tradeskills.sql for `tradeskills` and save_character_achievements.sql for
/// `achievements` when there are any, then add_reward_track_points.sql for `track_points` when
/// it is given, in the one transaction of the character's row lock. The add, the tradeskills and the achievements run only after the
/// save and the rewards statement have each returned a row, so a stale, refused or repeated
/// turn-in adds nothing; a tradeskill or achievement row that already holds its words is left as it is, and
/// a check that refuses an entry rolls the whole turn-in back (`SaveRefused`).
/// It answers `TurnedIn`, the credits held after, the stacks made in the order of the request
/// and the total of each account currency it added to, when every statement changed its
/// rows; `ItemsNotSaved` when any changed nothing (a currency not held as the change read it
/// included), which rolls the others back; `SaveRefused` when a check or the unique key of a
/// table refused a row, which rolls the transaction back too.
fn turn_in_quest(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  save_sequence save_sequence: Int,
  saved_at_unix_ms saved_at_unix_ms: Int,
  place place: Place,
  return_place return_place: Option(Place),
  copy copy: Option(Int),
  health health: Option(Int),
  experience experience: Int,
  rest_experience rest_experience: Int,
  path_experience path_experience: store.PathExperience,
  level level: Int,
  quests quests: List(store.QuestRow),
  action_sets action_sets: store.ActionSets,
  credits_held credits_held: Int,
  credits_after credits_after: Int,
  currencies currencies: List(store.CurrencyChange),
  placed placed: List(store.Placed),
  reputations reputations: List(store.HeldReputation),
  account_currencies account_currencies: List(store.AccountCurrencyChange),
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  track_points track_points: Option(store.RewardTrackPoints),
  wear wear: List(store.DurabilityChange),
) -> Result(ItemsAnswer, Nil) {
  let save =
    SavePlace(
      account_id:,
      character_id:,
      session_epoch:,
      save_sequence:,
      saved_at_unix_ms:,
      place:,
      return_place:,
      copy:,
      health:,
      experience:,
      rest_experience:,
      path_experience:,
      level:,
      quests:,
      action_sets:,
      daily_login: store.no_daily_login,
      wear:,
    )
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let columns = stack_columns(placed:)
  let transaction = fn() {
    unit_of_work.in_unit(pool, fn(connection) {
      use _ <- result.try(locked_place_save(connection:, save:))
      use rewarded <- result.try(
        sql.turn_in_rewards(
          connection,
          character_id,
          account_id,
          store.session_epoch_number(session_epoch),
          currency_kind.credits_type,
          credits_held,
          credits_after,
          columns.grown_guids,
          columns.grown_item2_ids,
          columns.grown_held_counts,
          columns.grown_new_counts,
          columns.made_item2_ids,
          columns.made_locations,
          columns.made_bag_indexes,
          columns.made_stack_counts,
          columns.made_words.random_stats,
          columns.made_words.charges,
          columns.made_words.item_flags,
          columns.made_words.expires_at_unix_ms,
          list.map(reputations, fn(standing) { standing.faction2_id }),
          list.map(reputations, fn(standing) { standing.value }),
        )
        |> result.map_error(Failed),
      )
      use <- bool.guard(rewarded.rows == [], Error(Unchanged))
      use _ <- result.try(set_currencies(
        connection:,
        account_id:,
        character_id:,
        session_epoch: store.session_epoch_number(session_epoch),
        currencies:,
      ))
      use added <- result.try(case account_currencies {
        [] -> Ok([])
        _ ->
          sql.add_account_currency(
            connection,
            account_id,
            list.map(account_currencies, fn(change) {
              change.account_currency_type_id
            }),
            list.map(account_currencies, fn(change) { change.amount }),
          )
          |> result.map(fn(returned) { returned.rows })
          |> result.map_error(Failed)
      })
      use _ <- result.try(turn_in_tradeskills(
        connection:,
        account_id:,
        character_id:,
        session_epoch:,
        tradeskills:,
      ))
      use _ <- result.try(turn_in_achievements(
        connection:,
        account_id:,
        character_id:,
        session_epoch:,
        achievements:,
      ))
      use _ <- result.try(case track_points {
        None -> Ok(Nil)
        Some(store.RewardTrackPoints(held:, after:)) ->
          case
            sql.add_reward_track_points(
              connection,
              character_id,
              account_id,
              store.session_epoch_number(session_epoch),
              held.reward_track_id,
              held.points,
              after,
            )
          {
            Ok(pog.Returned(rows: [_, ..], ..)) -> Ok(Nil)
            Ok(pog.Returned(rows: [], ..)) -> Error(Unchanged)
            Error(error) -> Error(Failed(error))
          }
      })
      Ok(
        pog.Returned(..rewarded, rows: [
          TurnedInRows(rewards: rewarded.rows, account_totals: added),
        ]),
      )
    })
  }
  unit_of_work.attempt_transaction(transaction)
  |> items_answer(saved: fn(rows) {
    let assert [TurnedInRows(rewards: [first, ..] as rewards, account_totals:)] =
      rows
      as "the transaction gives one row, and the rewards statement returns a row or none"
    TurnedIn(
      credits: first.amount,
      account_currencies: list.map(account_totals, fn(total) {
        store.HeldAccountCurrency(
          account_currency_type_id: total.account_currency_type_id,
          amount: total.amount,
        )
      }),
      made: list.filter_map(rewards, fn(row) {
        item_rows.made_item(
          item_guid: row.item_guid,
          item2_id: row.item2_id,
          location: row.location,
          bag_index: row.bag_index,
          stack_count: row.stack_count,
          random_stats: row.random_stats,
          charges: row.charges,
          item_flags: row.item_flags,
          expires_at_unix_ms: row.expires_at_unix_ms,
          crafted: None,
        )
      }),
    )
  })
}

/// An AMP reset as one transaction: the character's row lock, the whole place save with the
/// lists the reset leaves (save_place.sql), then the credits (set_currency.sql). `CurrencySet`
/// with the credits held after it; a statement that changes nothing rolls both back
/// (`ItemsNotSaved`), as a check that refuses the credits does (`SaveRefused`).
fn reset_amps(
  pool pool: Pool,
  save save: MoveRequest,
  credits_held credits_held: Int,
  credits_after credits_after: Int,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = save.account_id
  let character_id = store.character_id_number(save.character_id)
  let transaction = fn() {
    unit_of_work.in_unit(pool, fn(connection) {
      use _ <- result.try(locked_place_save(connection:, save:))
      use set <- result.try(
        sql.set_currency(
          connection,
          character_id,
          account_id,
          store.session_epoch_number(save.session_epoch),
          currency_kind.credits_type,
          credits_held,
          credits_after,
        )
        |> result.map_error(Failed),
      )
      use <- bool.guard(set.rows == [], Error(Unchanged))
      Ok(set)
    })
  }
  unit_of_work.attempt_transaction(transaction)
  |> items_answer(saved: currency_set(_, amount: fn(row) { row.amount }))
}

/// The swap of a trade in one transaction: both characters' row locks
/// (lock_character_for_save.sql, a statement each, the lower character id first), then
/// swap_trade.sql, whose snapshot is taken with both locks held. Any count but every stack and
/// two purses rolls back as `Unchanged`. No account is locked and no realm bank row is touched.
/// One character as both sides is refused with no statement, since the purse of each side is
/// worked out from the other's.
fn swap_trade(
  pool pool: Pool,
  swap swap: store.TradeSwap,
) -> Result(ItemsAnswer, Nil) {
  let store.TradeSwap(inviter:, invited:) = swap
  use <- bool.guard(
    inviter.character_id == invited.character_id,
    Ok(ItemsNotSaved),
  )
  let sides = [inviter, invited]
  let number = fn(side: store.TradeSide) {
    store.character_id_number(side.character_id)
  }
  let account = fn(side: store.TradeSide) {
    let AccountId(account_id) = side.account_id
    account_id
  }
  let stacks =
    list.flat_map([#(inviter, invited), #(invited, inviter)], fn(pair) {
      let #(giver, taker) = pair
      list.map(giver.gives, fn(given) {
        let Item2Id(item2) = given.item.item2_id
        #(given, item2, number(giver), number(taker))
      })
    })
  let moves = list.length(stacks)
  let owners = list.map(sides, fn(side) { #(account(side), number(side)) })
  let transaction = fn() {
    unit_of_work.in_unit(pool, fn(connection) {
      use _ <- result.try(
        lock_owners(connection, owners) |> result.map_error(Failed),
      )
      use swapped <- result.try(
        sql.swap_trade(
          connection,
          list.map(sides, number),
          list.map(sides, account),
          list.map(sides, fn(side) {
            store.session_epoch_number(side.session_epoch)
          }),
          list.map(sides, fn(side) { side.credits_held }),
          list.map(sides, fn(side) { side.credits_given }),
          list.map(sides, fn(side) { side.most_credits }),
          currency_kind.credits_type,
          list.map(stacks, fn(stack) { { stack.0 }.item.item_guid }),
          list.map(stacks, fn(stack) { stack.2 }),
          list.map(stacks, fn(stack) { stack.3 }),
          list.map(stacks, fn(stack) { { stack.0 }.item.bag_index }),
          list.map(stacks, fn(stack) { { stack.0 }.to_index }),
          list.map(stacks, fn(stack) { stack.1 }),
          list.map(stacks, fn(stack) { { stack.0 }.item.stack_count }),
          list.map(stacks, fn(stack) { { stack.0 }.item.words.item_flags }),
          list.map(stacks, fn(stack) { { stack.0 }.item.words.random_stats }),
        )
        |> result.map_error(Failed),
      )
      case swapped.rows {
        [sql.SwapTradeRow(moved:, paid: 2)] if moved == moves -> Ok(swapped)
        [] | [_, ..] -> Error(Unchanged)
      }
    })
  }
  unit_of_work.attempt_transaction(transaction)
  |> items_answer(saved: fn(_) { store.ItemsSaved })
}

/// The start of a transaction that writes the place with other writes: the character's row lock
/// (lock_character_for_save.sql), then the place save (save_place.sql), `Unchanged` when the save
/// matched no row.
fn locked_place_save(
  connection connection: pog.Connection,
  save save: MoveRequest,
) -> Result(Nil, RolledBack) {
  let AccountId(account_id) = save.account_id
  use _ <- result.try(
    sql.lock_character_for_save(
      connection,
      store.character_id_number(save.character_id),
      account_id,
    )
    |> result.map_error(Failed),
  )
  use saved <- result.try(
    save_place(connection, save) |> result.map_error(Failed),
  )
  use <- bool.guard(saved.rows == [], Error(Unchanged))
  Ok(Nil)
}

/// The tradeskill entries a turn-in saves, whole, in the turn-in's transaction: none when there
/// are none; otherwise save_character_tradeskills.sql, which leaves a row that already holds the
/// entry as it is. A character the statement does not find held fails the turn-in as the other
/// statements do; a check that refuses an entry rolls the whole turn-in back (`SaveRefused`).
fn turn_in_tradeskills(
  connection connection: pog.Connection,
  account_id account_id: Int,
  character_id character_id: Int,
  session_epoch session_epoch: store.SessionEpoch,
  tradeskills tradeskills: List(store.HeldTradeskill),
) -> Result(Nil, RolledBack) {
  use <- bool.guard(when: tradeskills == [], return: Ok(Nil))
  case
    sql.save_character_tradeskills(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      list.map(tradeskills, fn(entry) { entry.tradeskill_id }),
      list.map(tradeskills, fn(entry) { entry.experience }),
      list.map(tradeskills, fn(entry) { entry.active }),
    )
  {
    Ok(pog.Returned(rows: [sql.SaveCharacterTradeskillsRow(held: 0, ..)], ..))
    | Ok(pog.Returned(rows: [], ..)) -> Error(Unchanged)
    Ok(_) -> Ok(Nil)
    Error(error) -> Error(Failed(error))
  }
}

/// The achievement entries a turn-in saves, in the turn-in's transaction: none when there are
/// none; otherwise save_character_achievements.sql, which leaves a row that already holds the
/// entry's words, and a complete row under an entry that is not complete, as it is. A character the statement does not find held fails the turn-in as
/// the other statements do.
fn turn_in_achievements(
  connection connection: pog.Connection,
  account_id account_id: Int,
  character_id character_id: Int,
  session_epoch session_epoch: store.SessionEpoch,
  achievements achievements: List(store.HeldAchievement),
) -> Result(Nil, RolledBack) {
  use <- bool.guard(when: achievements == [], return: Ok(Nil))
  case
    sql.save_character_achievements(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      list.map(achievements, fn(entry) { entry.achievement_id }),
      list.map(achievements, fn(entry) { entry.word_a }),
      list.map(achievements, fn(entry) { entry.word_b }),
      list.map(achievements, fn(entry) { entry.completed_filetime }),
    )
  {
    Ok(pog.Returned(rows: [sql.SaveCharacterAchievementsRow(held: 0, ..)], ..))
    | Ok(pog.Returned(rows: [], ..)) -> Error(Unchanged)
    Ok(_) -> Ok(Nil)
    Error(error) -> Error(Failed(error))
  }
}

/// The one row a turn-in's transaction gives: the rows of turn_in_rewards.sql, and the totals
/// add_account_currency.sql returned (none when the turn-in adds to no account currency).
type TurnedInRows {
  TurnedInRows(
    rewards: List(sql.TurnInRewardsRow),
    account_totals: List(sql.AddAccountCurrencyRow),
  )
}

/// What the claim's statement leaves: the rows of claim_daily_login.sql when it changed the
/// account's row, or, when it changed nothing, the row the account holds now (none for an
/// account with no row).
type ClaimOutcome {
  ClaimMade(
    rows: List(sql.ClaimDailyLoginRow),
    currencies: List(sql.LoadAccountCurrenciesRow),
  )
  ClaimRefused(stored: Option(sql.LoadAccountDailyLoginRow))
}

/// A daily login claim: claim_daily_login.sql, in the character's row lock. When it changed
/// nothing, load_account_daily_login.sql reads the row the account holds in the same
/// transaction: a `claimed_through` other than `expected_claimed_through` means another claim
/// moved first (`DailyLoginAlreadyClaimed` with that row), anything else (the login is no longer
/// current, or a stack to raise is no longer as held) is `ItemsNotSaved`.
fn claim_daily_login(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  expected_claimed_through expected_claimed_through: Int,
  daily_login daily_login: store.HeldDailyLogin,
  placed placed: List(store.Placed),
  held_days held_days: List(store.HeldDailyDay),
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let columns = stack_columns(placed:)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    use claimed <- result.try(sql.claim_daily_login(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      expected_claimed_through,
      daily_login.login_days,
      daily_login.streak,
      daily_login.last_login_day,
      daily_login.claimed_through,
      columns.grown_guids,
      columns.grown_item2_ids,
      columns.grown_held_counts,
      columns.grown_new_counts,
      columns.made_item2_ids,
      columns.made_locations,
      columns.made_bag_indexes,
      columns.made_stack_counts,
      columns.made_words.random_stats,
      columns.made_words.charges,
      columns.made_words.item_flags,
      columns.made_words.expires_at_unix_ms,
      list.map(held_days, fn(day) { day.login_day }),
      list.map(held_days, fn(day) { day.account_item_id }),
    ))
    case claimed.rows {
      [_, ..] -> {
        use currencies <- result.map(sql.load_account_currencies(
          connection,
          account_id,
        ))
        pog.Returned(count: 1, rows: [
          ClaimMade(rows: claimed.rows, currencies: currencies.rows),
        ])
      }
      [] -> {
        use stored <- result.map(sql.load_account_daily_login(
          connection,
          account_id,
        ))
        pog.Returned(count: 1, rows: [
          ClaimRefused(stored: list.first(stored.rows) |> option.from_result),
        ])
      }
    }
  })
  |> items_answer(saved: fn(outcomes) {
    case outcomes {
      [ClaimMade(rows: [first, ..] as rows, currencies:)] ->
        store.DailyLoginClaimed(
          made: list.filter_map(rows, fn(row) {
            item_rows.made_item(
              item_guid: row.item_guid,
              item2_id: row.item2_id,
              location: row.location,
              bag_index: row.bag_index,
              stack_count: row.stack_count,
              random_stats: row.random_stats,
              charges: row.charges,
              item_flags: row.item_flags,
              expires_at_unix_ms: row.expires_at_unix_ms,
              crafted: None,
            )
          }),
          daily_login: store.HeldDailyLogin(
            login_days: first.login_days,
            streak: first.streak,
            last_login_day: first.last_login_day,
            claimed_through: first.claimed_through,
          ),
          held_items: list.map2(
            first.entry_ids,
            first.entry_account_item_ids,
            store.HeldAccountItem,
          ),
          account_currencies: list.map(
            currencies,
            item_rows.held_account_currency,
          ),
        )
      [ClaimRefused(stored: Some(row))]
        if row.claimed_through != expected_claimed_through
      ->
        store.DailyLoginAlreadyClaimed(daily_login: store.HeldDailyLogin(
          login_days: row.login_days,
          streak: row.streak,
          last_login_day: row.last_login_day,
          claimed_through: row.claimed_through,
        ))
      _ -> ItemsNotSaved
    }
  })
}

/// What a reward track claim's statement leaves: the rows of claim_reward_track.sql when it
/// changed the track's row, or, when it changed nothing, whether the login is the character's
/// current one and the row the character holds now (none for a track with no row).
type TrackClaimOutcome {
  TrackClaimMade(
    rows: List(sql.ClaimRewardTrackRow),
    currencies: List(sql.LoadAccountCurrenciesRow),
  )
  TrackClaimRefused(
    login_is_current: Bool,
    stored: Option(sql.LoadCharacterRewardTracksRow),
  )
}

/// A reward track claim: claim_reward_track.sql, in the character's row lock. When it changed
/// nothing, read_character_epoch.sql and load_character_reward_tracks.sql read the character's
/// epoch and rows in the same transaction: for the current login, a stored `claimed_mask` that
/// holds the bit the claim adds to `expected_claimed_mask` means another claim of the milestone
/// moved first (`RewardTrackAlreadyClaimed` with that row); anything else (the login is no longer
/// current, another milestone's bit moved the mask, the credits or a stack to raise are no longer
/// as held) is `ItemsNotSaved`.
fn claim_reward_track(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  expected_claimed_mask expected_claimed_mask: Int,
  row row: store.HeldRewardTrack,
  reward reward: store.TrackReward,
  credits_held credits_held: Int,
  credits_after credits_after: Int,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  // The stacks of an item reward, or the AccountItem id of the entry to add, 0 for none.
  let #(placed, account_item_id) = case reward {
    store.TrackItem(placed:) -> #([placed], 0)
    store.TrackAccountItem(account_item_id:) -> #([], account_item_id)
  }
  let columns = stack_columns(placed:)
  // The bits the claim adds to the mask it expected.
  let added_bits =
    int.bitwise_exclusive_or(row.claimed_mask, expected_claimed_mask)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    use claimed <- result.try(sql.claim_reward_track(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      row.reward_track_id,
      expected_claimed_mask,
      row.points,
      row.claimed_mask,
      credits_held,
      credits_after,
      columns.grown_guids,
      columns.grown_item2_ids,
      columns.grown_held_counts,
      columns.grown_new_counts,
      columns.made_item2_ids,
      columns.made_locations,
      columns.made_bag_indexes,
      columns.made_stack_counts,
      columns.made_words.random_stats,
      columns.made_words.charges,
      columns.made_words.item_flags,
      columns.made_words.expires_at_unix_ms,
      account_item_id,
    ))
    case claimed.rows {
      [_, ..] -> {
        use currencies <- result.map(sql.load_account_currencies(
          connection,
          account_id,
        ))
        pog.Returned(count: 1, rows: [
          TrackClaimMade(rows: claimed.rows, currencies: currencies.rows),
        ])
      }
      [] -> {
        use epoch <- result.try(sql.read_character_epoch(
          connection,
          character_id,
          account_id,
        ))
        use stored <- result.map(sql.load_character_reward_tracks(
          connection,
          character_id,
        ))
        pog.Returned(count: 1, rows: [
          TrackClaimRefused(
            login_is_current: list.map(epoch.rows, fn(held) {
              held.session_epoch
            })
              == [store.session_epoch_number(session_epoch)],
            stored: list.find(stored.rows, fn(held) {
              held.reward_track_id == row.reward_track_id
            })
              |> option.from_result,
          ),
        ])
      }
    }
  })
  |> items_answer(saved: fn(outcomes) {
    case outcomes {
      [TrackClaimMade(rows: [first, ..] as rows, currencies:)] ->
        store.RewardTrackClaimed(
          made: list.filter_map(rows, fn(made) {
            item_rows.made_item(
              item_guid: made.item_guid,
              item2_id: made.item2_id,
              location: made.location,
              bag_index: made.bag_index,
              stack_count: made.stack_count,
              random_stats: made.random_stats,
              charges: made.charges,
              item_flags: made.item_flags,
              expires_at_unix_ms: made.expires_at_unix_ms,
              crafted: None,
            )
          }),
          credits: first.credits,
          row: store.HeldRewardTrack(
            reward_track_id: row.reward_track_id,
            points: first.points,
            claimed_mask: first.claimed_mask,
          ),
          held_items: list.map(first.entry_ids, store.HeldAccountItem(
            _,
            account_item_id,
          )),
          account_currencies: list.map(
            currencies,
            item_rows.held_account_currency,
          ),
        )
      [TrackClaimRefused(login_is_current: True, stored: Some(stored))] ->
        case int.bitwise_and(stored.claimed_mask, added_bits) {
          0 -> ItemsNotSaved
          _ ->
            store.RewardTrackAlreadyClaimed(row: store.HeldRewardTrack(
              reward_track_id: stored.reward_track_id,
              points: stored.points,
              claimed_mask: stored.claimed_mask,
            ))
        }
      _ -> ItemsNotSaved
    }
  })
}

/// Runs one of the account inventory's requests.
fn account_items(
  pool: Pool,
  request: store.AccountItemsRequest,
) -> Result(store.AccountItemsAnswer, Nil) {
  case request {
    store.AddAccountItem(account_id:, account_item_id:) ->
      add_account_item(pool:, account_id:, account_item_id:)
    store.TakeAccountItem(
      account_id:,
      character_id:,
      session_epoch:,
      entry_id:,
      keeps_entry:,
      grant:,
    ) ->
      take_account_item(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        entry_id:,
        keeps_entry:,
        grant:,
      )
    store.BuyOffer(
      account_id:,
      character_id:,
      session_epoch:,
      offer_id:,
      offer_name:,
      account_currency_type_id:,
      price:,
      account_item_ids:,
    ) ->
      item_store_requests.buy(
        pool:,
        account_id:,
        character_id:,
        session_epoch:,
        offer_id:,
        offer_name:,
        account_currency_type_id:,
        price:,
        account_item_ids:,
      )
    store.ListPurchases(account_id:) ->
      item_store_requests.purchases(pool:, account_id:)
  }
}

/// A new entry: add_account_item.sql, then load_account_currencies.sql in the same
/// transaction for the totals the answer carries.
fn add_account_item(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  account_item_id account_item_id: Int,
) -> Result(store.AccountItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  unit_of_work.attempt(fn() {
    unit_of_work.in_transaction(pool, fn(connection) {
      use added <- result.try(sql.add_account_item(
        connection,
        account_id,
        account_item_id,
      ))
      use currencies <- result.map(sql.load_account_currencies(
        connection,
        account_id,
      ))
      pog.Returned(
        count: added.count,
        rows: list.map(added.rows, fn(row) {
          store.AccountItemAdded(
            held: store.HeldAccountItem(
              entry_id: row.account_item_row_id,
              account_item_id:,
            ),
            account_currencies: list.map(
              currencies.rows,
              item_rows.held_account_currency,
            ),
          )
        }),
      )
    })
  })
  |> one_row_answer(
    answer: fn(added) { added },
    refused: store.AccountItemSaveRefused,
  )
}

/// What a take's transaction leaves: the rows of take_account_item.sql when it took the
/// entry, or, when it changed nothing, whether the login is the character's current one, whether
/// the account still holds the entry and what it holds of the currency, or has stored of the
/// entitlement, the take would have added to (`None` for items).
type TakeOutcome {
  Took(rows: List(sql.TakeAccountItemRow))
  TakeRefused(login_is_current: Bool, entry_held: Bool, total: Option(Int))
}

/// A take: in the character's row lock, lock_account_no_key.sql, then
/// take_account_item.sql. When it changed nothing, read_character_epoch.sql,
/// load_account_items.sql, load_account_currencies.sql and load_account_entitlements.sql read
/// in the same transaction whether the login is current, the entry is gone, or the entitlement
/// is at its cap.
fn take_account_item(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  entry_id entry_id: Int,
  keeps_entry keeps_entry: Bool,
  grant grant: store.AccountItemGrant,
) -> Result(store.AccountItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let #(currency_type_id, amount, entitlement_id, count, most_stored, placed) = case
    grant
  {
    store.GrantedCurrency(account_currency_type_id:, amount:) -> #(
      account_currency_type_id,
      amount,
      0,
      0,
      0,
      [],
    )
    store.GrantedEntitlement(entitlement_id:, count:, most_stored:) -> #(
      0,
      0,
      entitlement_id,
      count,
      most_stored,
      [],
    )
    store.GrantedItem(placed:) -> #(0, 0, 0, 0, 0, [placed])
  }
  let columns = stack_columns(placed:)
  let outcome =
    locked(pool:, account_id:, character_id:, statement: fn(connection) {
      use _ <- result.try(sql.lock_account_no_key(connection, account_id))
      use taken <- result.try(sql.take_account_item(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        entry_id,
        keeps_entry,
        currency_type_id,
        amount,
        columns.grown_guids,
        columns.grown_item2_ids,
        columns.grown_held_counts,
        columns.grown_new_counts,
        columns.made_item2_ids,
        columns.made_locations,
        columns.made_bag_indexes,
        columns.made_stack_counts,
        columns.made_words.random_stats,
        columns.made_words.charges,
        columns.made_words.item_flags,
        columns.made_words.expires_at_unix_ms,
        entitlement_id,
        count,
        most_stored,
      ))
      case taken.rows {
        [_, ..] -> Ok(pog.Returned(count: 1, rows: [Took(rows: taken.rows)]))
        [] -> {
          use epoch <- result.try(sql.read_character_epoch(
            connection,
            character_id,
            account_id,
          ))
          use entries <- result.try(sql.load_account_items(
            connection,
            account_id,
          ))
          use currencies <- result.try(sql.load_account_currencies(
            connection,
            account_id,
          ))
          use entitlements <- result.map(sql.load_account_entitlements(
            connection,
            account_id,
          ))
          let total = case grant {
            store.GrantedItem(..) -> None
            store.GrantedCurrency(..) ->
              Some(
                list.find(currencies.rows, fn(row) {
                  row.account_currency_type_id == currency_type_id
                })
                |> result.map(fn(row) { row.amount })
                |> result.unwrap(0),
              )
            store.GrantedEntitlement(..) ->
              Some(
                list.find(entitlements.rows, fn(row) {
                  row.entitlement_id == entitlement_id
                })
                |> result.map(fn(row) { row.entitlement_count })
                |> result.unwrap(0),
              )
          }
          pog.Returned(count: 1, rows: [
            TakeRefused(
              login_is_current: list.map(epoch.rows, fn(held) {
                held.session_epoch
              })
                == [store.session_epoch_number(session_epoch)],
              entry_held: list.any(entries.rows, fn(row) {
                row.account_item_row_id == entry_id
              }),
              total:,
            ),
          ])
        }
      }
    })
  case outcome {
    Ok([Took(rows: [first, ..] as rows)]) ->
      Ok(store.AccountItemTaken(
        made: list.filter_map(rows, fn(row) {
          item_rows.made_item(
            item_guid: row.item_guid,
            item2_id: row.item2_id,
            location: row.location,
            bag_index: row.bag_index,
            stack_count: row.stack_count,
            random_stats: row.random_stats,
            charges: row.charges,
            item_flags: row.item_flags,
            expires_at_unix_ms: row.expires_at_unix_ms,
            crafted: None,
          )
        }),
        total: option.or(first.total, first.entitlement_total),
      ))
    Ok([TakeRefused(login_is_current: True, entry_held: False, total:)]) ->
      Ok(store.AccountItemGone(total:))
    Ok([TakeRefused(login_is_current: True, entry_held: True, total:)]) ->
      case grant, total {
        store.GrantedEntitlement(count:, most_stored:, ..), Some(stored)
          if stored + count > most_stored
        -> Ok(store.AccountItemOverCap(stored:))
        store.GrantedEntitlement(..), _
        | store.GrantedItem(..), _
        | store.GrantedCurrency(..), _
        -> Ok(store.AccountItemNotSaved)
      }
    Ok(_) -> Ok(store.AccountItemNotSaved)
    Error(Unreachable) -> Error(Nil)
    Error(Refused(constraint:, ..)) ->
      Ok(store.AccountItemSaveRefused(constraint:))
    Error(Unexpected(error:)) -> unit_of_work.exit_with(error)
  }
}

/// A sale: sell_to_vendor.sql, answered with `Sold` and the amount held of the currency
/// after, when it set that currency to `after`, deleted each stack sold whole and lowered
/// each stack sold in part.
fn sell_to_vendor(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  currency_type_id currency_type_id: Int,
  held held: Int,
  after after: Int,
  sold sold: List(store.SoldStack),
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.sell_to_vendor(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      currency_type_id,
      held,
      after,
      list.map(sold, fn(stack) { stack.item_guid }),
      list.map(sold, fn(stack) { stack.location }),
      list.map(sold, fn(stack) { stack.held_count }),
      list.map(sold, fn(stack) { stack.sold_count }),
    )
  })
  |> items_answer(saved: fn(rows) {
    let assert [first, ..] = rows as "the statement returns a row or none"
    store.Sold(
      amount: first.amount,
      words: list.map(rows, fn(row) {
        store.SoldWord(
          item_guid: row.item_guid,
          words: ItemWords(
            random_stats: row.random_stats,
            charges: row.charges,
            item_flags: row.item_flags,
            expires_at_unix_ms: minus_one_as_never(row.expires_at_unix_ms),
            refund: item_rows.refund_of(
              until_unix_ms: minus_one_as_never(row.refund_until_unix_ms),
              unit_price: minus_one_as_never(row.refund_unit_price),
              currency_type_id: minus_one_as_never(row.refund_currency_type_id),
            ),
            durability_lost: row.durability_lost,
            crafted: item_rows.crafted(
              core_item2_id: row.core_item2_id,
              property_ids: row.property_ids,
              charges: row.socket_charges,
              charge_step: row.charge_step,
              split: row.split,
              crafter_character_id: row.crafter_character_id,
            ),
            runes: item_rows.runes(
              slot_word: row.rune_slot_word,
              rune_item_ids: row.rune_item_ids,
            ),
          ),
        )
      }),
    )
  })
}

/// A currency set: set_currency.sql, answered with `CurrencySet` and the amount held of
/// the currency after, when it set the currency to `after` for the held total.
fn set_currency(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  currency_type_id currency_type_id: Int,
  held held: Int,
  after after: Int,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.set_currency(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      currency_type_id,
      held,
      after,
    )
  })
  |> items_answer(saved: currency_set(_, amount: fn(row) { row.amount }))
}

/// Looted credits of a guild's member: the purse and the guild's bank in one transaction, both
/// or neither. The character's row is locked before the guild's, as a change of a guild locks
/// them, and the guild's flag and the membership are read under it.
fn take_taxed_credits(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  held held: Int,
  after after: Int,
  guild guild: store.GuildId,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let store.GuildId(guild_id) = guild
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    use tax <- result.try(guild_requests.tax_due(
      connection,
      character_id,
      guild_id,
      after - held,
    ))
    use paid <- result.try(sql.set_currency(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      currency_kind.credits_type,
      held,
      after - tax,
    ))
    case paid.rows != [] && tax > 0 {
      True ->
        guild_requests.move_money(connection, guild_id, tax)
        |> result.replace(paid)
      False -> Ok(paid)
    }
  })
  |> items_answer(saved: currency_set(_, amount: fn(row) { row.amount }))
}

/// The answer to a currency write: `CurrencySet` with the total the statement's first row holds
/// after, and `ItemsNotSaved` when it returned none. `amount` reads that total from the row,
/// whose type each statement generates for itself.
fn currency_set(
  rows rows: List(row),
  amount amount: fn(row) -> Int,
) -> ItemsAnswer {
  case rows {
    [first, ..] -> CurrencySet(amount: amount(first))
    [] -> ItemsNotSaved
  }
}

/// An account currency set: set_account_currency.sql, answered with `CurrencySet` and the
/// total the account holds of the currency after, when it set the currency to `after` for the
/// held total.
fn set_account_currency(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  account_currency_type_id account_currency_type_id: Int,
  held held: Int,
  after after: Int,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.set_account_currency(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      account_currency_type_id,
      held,
      after,
    )
  })
  |> items_answer(saved: currency_set(_, amount: fn(row) { row.amount }))
}

/// A path unlocked and paid for: unlock_path.sql, answered with `CurrencySet` and the total
/// the account holds after the debit when the statement set the mask and lowered the total,
/// and with `ItemsNotSaved` when it changed nothing. A mask the character table's checks refuse
/// is `SaveRefused` with the check's name, with the tokens kept (`items_answer`).
fn unlock_path(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  held_paths held_paths: Int,
  paths_after paths_after: Int,
  account_currency_type_id account_currency_type_id: Int,
  held held: Int,
  after after: Int,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.unlock_path(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      held_paths,
      paths_after,
      account_currency_type_id,
      held,
      after,
    )
  })
  |> items_answer(saved: currency_set(_, amount: fn(row) { row.amount }))
}

/// The active path changed: change_path_paid.sql for a fee above 0, answered with `CurrencySet`
/// and the total the account holds after the debit, and change_path_free.sql for none, answered
/// with `ItemsSaved` and reading no account row; both answer `ItemsNotSaved` when they changed
/// nothing. A value the character table's checks refuse is `SaveRefused` with the check's name,
/// with the tokens kept (`items_answer`). A time of never is -1 in the statements, which the
/// table's check keeps from being a time.
fn change_path(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  held_path held_path: Int,
  path_after path_after: Int,
  unlocked_paths unlocked_paths: Int,
  held_changed_at held_changed_at: Option(Int),
  changed_at_after changed_at_after: Int,
  account_currency_type_id account_currency_type_id: Int,
  fee fee: Int,
  held held: Int,
  after after: Int,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let session_epoch = store.session_epoch_number(session_epoch)
  let held_changed_at = option.unwrap(held_changed_at, or: -1)
  case store.path_change_paid(fee:) {
    True ->
      locked(pool:, account_id:, character_id:, statement: fn(connection) {
        sql.change_path_paid(
          connection,
          character_id,
          account_id,
          session_epoch,
          held_path,
          path_after,
          unlocked_paths,
          held_changed_at,
          changed_at_after,
          account_currency_type_id,
          held,
          after,
          fee,
        )
      })
      |> items_answer(saved: currency_set(_, amount: fn(row) { row.amount }))
    False ->
      locked(pool:, account_id:, character_id:, statement: fn(connection) {
        sql.change_path_free(
          connection,
          character_id,
          account_id,
          session_epoch,
          held_path,
          path_after,
          unlocked_paths,
          held_changed_at,
          changed_at_after,
        )
      })
      |> items_answer(saved: fn(_) { ItemsSaved })
  }
}

/// An opened loot bag or salvaged item: change_supply_satchel.sql when the satchel takes what it
/// gives, then open_bag.sql, both or neither, answered with `StacksMade` and the stacks it made
/// (none when `placed` makes none) in the order of `placed`; a taken place that broke the
/// table's unique key is `SaveRefused`.
fn open_bag(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  bag bag: HeldItem,
  bag_after bag_after: Int,
  placed placed: List(store.Placed),
  satchel satchel: Option(store.MaterialChange),
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let columns = stack_columns(placed:)
  let opened = fn(connection) {
    sql.open_bag(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      bag.item_guid,
      bag.location,
      bag.bag_index,
      bag.stack_count,
      bag_after,
      columns.grown_guids,
      columns.grown_item2_ids,
      columns.grown_held_counts,
      columns.grown_new_counts,
      columns.made_item2_ids,
      columns.made_locations,
      columns.made_bag_indexes,
      columns.made_stack_counts,
      columns.made_words.random_stats,
      columns.made_words.charges,
      columns.made_words.item_flags,
      columns.made_words.expires_at_unix_ms,
    )
  }
  case satchel {
    None -> locked(pool:, account_id:, character_id:, statement: opened)
    Some(change) ->
      locked_pair(
        pool:,
        account_id:,
        character_id:,
        first: fn(connection) {
          sql.change_supply_satchel(
            connection,
            character_id,
            account_id,
            store.session_epoch_number(session_epoch),
            change.material_id,
            change.held,
            change.after,
          )
        },
        then: opened,
      )
  }
  |> items_answer(saved: fn(rows) {
    store.StacksMade(
      made: list.filter_map(rows, fn(row) {
        item_rows.made_item(
          item_guid: row.item_guid,
          item2_id: row.item2_id,
          location: row.location,
          bag_index: row.bag_index,
          stack_count: row.stack_count,
          random_stats: row.random_stats,
          charges: row.charges,
          item_flags: row.item_flags,
          expires_at_unix_ms: row.expires_at_unix_ms,
          crafted: None,
        )
      }),
    )
  })
}

/// A craft: craft_item.sql, answered with `StacksMade` and the stacks it made in the order of
/// `placed`; a taken place that broke the table's unique key is `SaveRefused`.
fn craft_item(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  tradeskill_id tradeskill_id: Int,
  experience experience: Int,
  experience_after experience_after: Int,
  taken taken: List(store.SoldStack),
  satchel satchel: List(store.MaterialChange),
  placed placed: List(store.Placed),
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    craft_statement(
      connection:,
      account_id:,
      character_id:,
      session_epoch:,
      tradeskill_id:,
      experience:,
      experience_after:,
      taken:,
      satchel:,
      placed:,
    )
  })
  |> items_answer(saved: fn(rows) { store.StacksMade(made: made_items(rows)) })
}

/// A resource conversion: in one transaction the character's row lock, the account's
/// (lock_account_no_key.sql), since an account currency is the account's, and
/// convert_resource.sql, which rolls all of it back when it returns no row.
fn convert_resource(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  taken taken: List(store.SoldStack),
  satchel satchel: List(store.MaterialChange),
  placed placed: List(store.Placed),
  currencies currencies: List(store.CurrencyChange),
  account_currencies account_currencies: List(store.AccountCurrencySpend),
  reputations reputations: List(store.ReputationChange),
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let columns = stack_columns(placed:)
  locked_pair(
    pool:,
    account_id:,
    character_id:,
    first: sql.lock_account_no_key(_, account_id),
    then: fn(connection) {
      sql.convert_resource(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        list.map(taken, fn(stack) { stack.item_guid }),
        list.map(taken, fn(stack) { stack.location }),
        list.map(taken, fn(stack) { stack.held_count }),
        list.map(taken, fn(stack) { stack.sold_count }),
        list.map(satchel, fn(change) { change.material_id }),
        list.map(satchel, fn(change) { change.held }),
        list.map(satchel, fn(change) { change.after }),
        columns.grown_guids,
        columns.grown_item2_ids,
        columns.grown_held_counts,
        columns.grown_new_counts,
        columns.made_item2_ids,
        columns.made_locations,
        columns.made_bag_indexes,
        columns.made_stack_counts,
        columns.made_words.random_stats,
        columns.made_words.charges,
        columns.made_words.item_flags,
        columns.made_words.expires_at_unix_ms,
        list.map(currencies, fn(change) { change.currency_type_id }),
        list.map(currencies, fn(change) { change.held }),
        list.map(currencies, fn(change) { change.after }),
        list.map(account_currencies, fn(spend) {
          spend.account_currency_type_id
        }),
        list.map(account_currencies, fn(spend) { spend.held }),
        list.map(account_currencies, fn(spend) { spend.after }),
        list.map(reputations, fn(change) { change.faction2_id }),
        list.map(reputations, fn(change) { option.is_some(change.held) }),
        list.map(reputations, fn(change) { option.unwrap(change.held, 0.0) }),
        list.map(reputations, fn(change) { change.after }),
      )
    },
  )
  |> items_answer(saved: fn(rows) {
    store.StacksMade(
      made: list.filter_map(rows, fn(row) {
        item_rows.made_item(
          item_guid: row.item_guid,
          item2_id: row.item2_id,
          location: row.location,
          bag_index: row.bag_index,
          stack_count: row.stack_count,
          random_stats: row.random_stats,
          charges: row.charges,
          item_flags: row.item_flags,
          expires_at_unix_ms: row.expires_at_unix_ms,
          crafted: None,
        )
      }),
    )
  })
}

/// craft_item.sql on a transaction's connection: the materials of `taken` and `satchel` and the
/// items of `placed` and the experience.
fn craft_statement(
  connection connection: pog.Connection,
  account_id account_id: Int,
  character_id character_id: Int,
  session_epoch session_epoch: store.SessionEpoch,
  tradeskill_id tradeskill_id: Int,
  experience experience: Int,
  experience_after experience_after: Int,
  taken taken: List(store.SoldStack),
  satchel satchel: List(store.MaterialChange),
  placed placed: List(store.Placed),
) -> Result(pog.Returned(sql.CraftItemRow), pog.QueryError) {
  let columns = stack_columns(placed:)
  let crafted = item_rows.crafted_lists(placed:)
  sql.craft_item(
    connection,
    character_id,
    account_id,
    store.session_epoch_number(session_epoch),
    tradeskill_id,
    experience,
    experience_after,
    list.map(taken, fn(stack) { stack.item_guid }),
    list.map(taken, fn(stack) { stack.location }),
    list.map(taken, fn(stack) { stack.held_count }),
    list.map(taken, fn(stack) { stack.sold_count }),
    list.map(satchel, fn(change) { change.material_id }),
    list.map(satchel, fn(change) { change.held }),
    list.map(satchel, fn(change) { change.after }),
    columns.grown_guids,
    columns.grown_item2_ids,
    columns.grown_held_counts,
    columns.grown_new_counts,
    columns.made_item2_ids,
    columns.made_locations,
    columns.made_bag_indexes,
    columns.made_stack_counts,
    columns.made_words.random_stats,
    columns.made_words.charges,
    columns.made_words.item_flags,
    columns.made_words.expires_at_unix_ms,
    crafted.locations,
    crafted.bag_indexes,
    crafted.core_item2_ids,
    crafted.property_ids,
    crafted.charges,
    crafted.charge_steps,
    crafted.splits,
    crafted.crafter_character_ids,
  )
}

/// The stacks craft_item.sql made, as the rows it returned give them.
fn made_items(rows: List(sql.CraftItemRow)) -> List(HeldItem) {
  list.filter_map(rows, fn(row) {
    item_rows.made_item(
      item_guid: row.item_guid,
      item2_id: row.item2_id,
      location: row.location,
      bag_index: row.bag_index,
      stack_count: row.stack_count,
      random_stats: row.random_stats,
      charges: row.charges,
      item_flags: row.item_flags,
      expires_at_unix_ms: row.expires_at_unix_ms,
      crafted: item_rows.crafted(
        core_item2_id: row.core_item2_id,
        property_ids: row.property_ids,
        charges: row.socket_charges,
        charge_step: row.charge_step,
        split: row.split,
        crafter_character_id: row.crafter_character_id,
      ),
    )
  })
}

/// A split: split_character_item.sql, answered with `ItemMade` and the new
/// stack's guid; a taken place that broke the table's unique key is
/// `SaveRefused`.
fn split_item(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  source source: store.HeldItem,
  count count: Int,
  to to: store.ItemPlace,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked_banks(
    pool:,
    account_id:,
    character_id:,
    named: [source.location, to.location],
    statement: fn(connection) {
      sql.split_character_item(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        source.item_guid,
        source.location,
        source.bag_index,
        source.stack_count,
        count,
        to.location,
        to.bag_index,
      )
    },
  )
  |> items_answer(saved: fn(rows) {
    case rows {
      [row] -> ItemMade(item_guid: row.item_guid)
      _ -> panic as "the statement makes one stack or none"
    }
  })
}

/// A merge: merge_character_items.sql, answered with `ItemsSaved` when it
/// changed both stacks.
fn merge_items(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  source source: store.HeldItem,
  target target: store.HeldItem,
  count count: Int,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked_banks(
    pool:,
    account_id:,
    character_id:,
    named: [source.location, target.location],
    statement: fn(connection) {
      sql.merge_character_items(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        source.item_guid,
        source.location,
        source.bag_index,
        source.stack_count,
        target.item_guid,
        target.location,
        target.bag_index,
        target.stack_count,
        count,
      )
    },
  )
  |> items_answer(saved: fn(rows) {
    case rows {
      [_, _] -> ItemsSaved
      _ -> panic as "the statement changes both stacks or none"
    }
  })
}

/// A repair: repair_character_items.sql, answered with `ItemsSaved` when it took the cost
/// and gave every item of `repaired` its new loss.
fn repair_items(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  currency_type_id currency_type_id: Int,
  held held: Int,
  cost cost: Int,
  repaired repaired: List(store.DurabilityChange),
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.repair_character_items(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      currency_type_id,
      held,
      cost,
      list.map(repaired, fn(change) { change.item_guid }),
      list.map(repaired, fn(change) { change.lost }),
    )
  })
  |> items_answer(saved: fn(_) { ItemsSaved })
}

/// A change of an item's rune slots: change_item_runes.sql, answered with `ItemsSaved` when
/// it took the change, or with `ItemMade` when the change made the rune that came out of a
/// slot.
fn change_item_runes(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  item item: HeldItem,
  flags_set flags_set: Int,
  runes runes: store.ItemRunes,
  taken taken: List(store.SoldStack),
  paid paid: Option(store.CurrencyChange),
  made made: Option(store.Returned),
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let paid =
    option.unwrap(
      paid,
      store.CurrencyChange(currency_type_id: 0, held: 0, after: 0),
    )
  // A rune that comes out is one stack to make, or none.
  let made =
    stack_columns(placed: case made {
      Some(store.Returned(item2_id:, stack:)) -> [
        store.Placed(item2_id:, grow: [], make: [stack]),
      ]
      None -> []
    })
  // What the statement reads of an item with no item_runes row.
  let held =
    option.unwrap(
      item.words.runes,
      store.ItemRunes(slot_word: 0, rune_item_ids: []),
    )
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.change_item_runes(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      item.item_guid,
      item.location,
      flags_set,
      runes.slot_word,
      runes.rune_item_ids,
      list.map(taken, fn(stack) { stack.item_guid }),
      list.map(taken, fn(stack) { stack.location }),
      list.map(taken, fn(stack) { stack.held_count }),
      list.map(taken, fn(stack) { stack.sold_count }),
      held.rune_item_ids,
      paid.currency_type_id,
      paid.held,
      paid.held - paid.after,
      made.made_item2_ids,
      made.made_locations,
      made.made_bag_indexes,
      made.made_stack_counts,
      made.made_words.random_stats,
      made.made_words.charges,
      made.made_words.item_flags,
      held.slot_word,
    )
  })
  |> items_answer(saved: fn(rows) {
    case rows {
      [row] ->
        case row.made_guid {
          0 -> ItemsSaved
          item_guid -> store.ItemMade(item_guid:)
        }
      _ -> panic as "the statement changes one item or none"
    }
  })
}

/// A purchase: buy_from_vendor.sql, answered with `Bought`, the amount left of the
/// currency and the stacks it made in the order the database made them, when it took the
/// cost.
fn buy_from_vendor(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  currency_type_id currency_type_id: Int,
  held held: Int,
  cost cost: Int,
  grow grow: List(store.StackGrowth),
  make make: List(store.NewStack),
  satchel satchel: List(store.MaterialChange),
  item2_id item2_id: Item2Id,
  reuse_item_guid reuse_item_guid: Option(Int),
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let Item2Id(item2) = item2_id
  let columns = stack_columns(placed: [store.Placed(item2_id:, grow:, make:)])
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.buy_from_vendor(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      currency_type_id,
      held,
      cost,
      item2,
      columns.grown_guids,
      columns.grown_held_counts,
      columns.grown_new_counts,
      columns.made_locations,
      columns.made_bag_indexes,
      columns.made_stack_counts,
      columns.made_words.random_stats,
      columns.made_words.charges,
      columns.made_words.item_flags,
      columns.made_words.expires_at_unix_ms,
      columns.made_words.refund_until_unix_ms,
      columns.made_words.refund_unit_price,
      columns.made_words.refund_currency_type_id,
      list.map(satchel, fn(change) { change.material_id }),
      list.map(satchel, fn(change) { change.held }),
      list.map(satchel, fn(change) { change.after }),
      option.unwrap(reuse_item_guid, -1),
      columns.made_words.durability_lost,
    )
  })
  |> items_answer(saved: fn(rows) {
    let assert [first, ..] = rows as "the statement returns a row or none"
    Bought(
      amount: first.amount,
      made: list.filter_map(rows, fn(row) {
        item_rows.made_with_refund(
          item2_id:,
          item_guid: row.item_guid,
          location: row.location,
          bag_index: row.bag_index,
          stack_count: row.stack_count,
          random_stats: row.random_stats,
          charges: row.charges,
          item_flags: row.item_flags,
          expires_at_unix_ms: row.expires_at_unix_ms,
          refund_until_unix_ms: row.refund_until_unix_ms,
          refund_unit_price: row.refund_unit_price,
          refund_currency_type_id: row.refund_currency_type_id,
          durability_lost: option.unwrap(row.durability_lost, 0),
          crafted: item_rows.crafted(
            core_item2_id: row.core_item2_id,
            property_ids: row.property_ids,
            charges: row.socket_charges,
            charge_step: row.charge_step,
            split: row.split,
            crafter_character_id: row.crafter_character_id,
          ),
          runes: item_rows.runes(
            slot_word: row.rune_slot_word,
            rune_item_ids: row.rune_item_ids,
          ),
        )
      }),
    )
  })
}

/// A move into the supply satchel: move_to_satchel.sql, answered with `ItemsSaved` when it
/// lowered or deleted the stack and set the satchel's count.
fn move_to_satchel(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  item item: store.HeldItem,
  count count: Int,
  material material: store.MaterialChange,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.move_to_satchel(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      item.item_guid,
      item.location,
      item.bag_index,
      item.stack_count,
      count,
      material.material_id,
      material.held,
      material.after,
    )
  })
  |> items_answer(saved: fn(rows) {
    case rows {
      [_] -> ItemsSaved
      _ -> panic as "the statement moves one stack or none"
    }
  })
}

/// A move out of the supply satchel: move_from_satchel.sql, answered with `Bought` whose amount
/// is the satchel's count after the move and whose made stacks are the rows it inserted.
fn move_from_satchel(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  material material: store.MaterialChange,
  item2_id item2_id: Item2Id,
  grow grow: List(store.StackGrowth),
  make make: List(store.NewStack),
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let Item2Id(item2) = item2_id
  let columns = stack_columns(placed: [store.Placed(item2_id:, grow:, make:)])
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.move_from_satchel(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      material.material_id,
      material.held,
      material.after,
      item2,
      columns.grown_guids,
      columns.grown_held_counts,
      columns.grown_new_counts,
      columns.made_locations,
      columns.made_bag_indexes,
      columns.made_stack_counts,
      columns.made_words.random_stats,
      columns.made_words.charges,
      columns.made_words.item_flags,
      columns.made_words.expires_at_unix_ms,
      columns.made_words.refund_until_unix_ms,
      columns.made_words.refund_unit_price,
      columns.made_words.refund_currency_type_id,
    )
  })
  |> items_answer(saved: fn(rows) {
    case rows {
      [first, ..] ->
        Bought(
          amount: first.amount,
          made: list.filter_map(rows, fn(row) {
            item_rows.made_with_refund(
              item2_id:,
              item_guid: row.item_guid,
              location: row.location,
              bag_index: row.bag_index,
              stack_count: row.stack_count,
              random_stats: row.random_stats,
              charges: row.charges,
              item_flags: row.item_flags,
              expires_at_unix_ms: row.expires_at_unix_ms,
              refund_until_unix_ms: row.refund_until_unix_ms,
              refund_unit_price: row.refund_unit_price,
              refund_currency_type_id: row.refund_currency_type_id,
              durability_lost: 0,
              crafted: None,
              runes: None,
            )
          }),
        )
      [] -> ItemsNotSaved
    }
  })
}

/// A delete: delete_character_item.sql, answered with `ItemsSaved` when it
/// deleted the stack, and then, in the same transaction, what the use `gives` (`use_stored`).
fn delete_item(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  item item: store.HeldItem,
  gives gives: ItemGives,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked_banks(
    pool:,
    account_id:,
    character_id:,
    named: [item.location],
    statement: fn(connection) {
      sql.delete_character_item(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        item.item_guid,
        item.location,
        item.bag_index,
        item.stack_count,
        item.words.charges,
      )
      |> use_stored(connection:, account_id:, character_id:, gives:)
    },
  )
  |> items_answer(saved: fn(rows) {
    case rows {
      [_] -> ItemsSaved
      _ -> panic as "the statement deletes one stack or none"
    }
  })
}

/// A spend: spend_character_item.sql, answered with `ItemsSaved` when it lowered the
/// row, and then, in the same transaction, what the use `gives` (`use_stored`).
fn spend_item(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  item item: store.HeldItem,
  stack_count stack_count: Int,
  charges charges: Int,
  gives gives: ItemGives,
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked_banks(
    pool:,
    account_id:,
    character_id:,
    named: [item.location],
    statement: fn(connection) {
      sql.spend_character_item(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        item.item_guid,
        item.location,
        item.bag_index,
        item.stack_count,
        stack_count,
        charges,
        item.words.charges,
      )
      |> use_stored(connection:, account_id:, character_id:, gives:)
    },
  )
  |> items_answer(saved: fn(rows) {
    case rows {
      [_] -> ItemsSaved
      _ -> panic as "the statement lowers one row or none"
    }
  })
}

/// What a spend statement gave, and, when it matched a row, what the use gave on the same
/// connection: the recipes it taught (learn_character_schematics.sql), the action sets it opened
/// (open_character_action_sets.sql), the spells it added to the collection
/// (collect_character_spells.sql) and the unlock entries it gave the account
/// (unlock_account_generic_entries.sql), so the item's change and all of them are one
/// transaction's. A spend that matched nothing stores none; a recipe, a set, a collected spell or an
/// entry the database refuses gives its error, which rolls the spend back.
fn use_stored(
  spent spent: Result(pog.Returned(row), pog.QueryError),
  connection connection: pog.Connection,
  account_id account_id: Int,
  character_id character_id: Int,
  gives gives: ItemGives,
) -> Result(pog.Returned(row), pog.QueryError) {
  use returned <- result.try(spent)
  case returned.rows {
    [] -> Ok(returned)
    [_, ..] -> {
      use _ <- result.try(
        stored_unless_empty(gives.recipes, fn(recipes) {
          sql.learn_character_schematics(connection, character_id, recipes)
        }),
      )
      use _ <- result.try(
        stored_unless_empty(gives.action_sets, fn(sets) {
          sql.open_character_action_sets(connection, character_id, sets)
        }),
      )
      use _ <- result.try(
        stored_unless_empty(gives.collected, fn(spells) {
          let ends = option.unwrap(item_gives.ends_at_unix_ms(gives:), -1)
          sql.collect_character_spells(connection, character_id, spells, ends)
        }),
      )
      stored_unless_empty(gives.account_unlocks, fn(entries) {
        sql.unlock_account_generic_entries(connection, account_id, entries)
      })
      |> result.replace(returned)
    }
  }
}

/// Runs `statement` for `ids`, and nothing when there are none.
fn stored_unless_empty(
  ids: List(Int),
  statement: fn(List(Int)) -> Result(pog.Returned(row), pog.QueryError),
) -> Result(Nil, pog.QueryError) {
  case ids {
    [] -> Ok(Nil)
    _ -> statement(ids) |> result.replace(Nil)
  }
}

/// A move or swap: move_character_items.sql, answered with `ItemsSaved` when it
/// moved as many items as the request has moves.
fn move_items(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  moves moves: List(store.ItemMove),
) -> Result(ItemsAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked_banks(
    pool:,
    account_id:,
    character_id:,
    named: list.flat_map(moves, fn(move) {
      [move.from.location, move.to.location]
    }),
    statement: fn(connection) {
      sql.move_character_items(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        list.map(moves, fn(move) { move.item_guid }),
        list.map(moves, fn(move) { move.from.location }),
        list.map(moves, fn(move) { move.from.bag_index }),
        list.map(moves, fn(move) { move.to.location }),
        list.map(moves, fn(move) { move.to.bag_index }),
        list.map(moves, fn(move) { move.flags_set }),
        list.map(moves, fn(move) { move.durability_lost }),
      )
    },
  )
  |> items_answer(saved: fn(rows) {
    case list.length(rows) == list.length(moves) {
      True -> ItemsSaved
      False -> panic as "the statement moves every item of the request or none"
    }
  })
}

/// The answer to a request whose statement returns exactly one row: `answer` of that row,
/// `refused` of the check's name when the database refused a check, and `Error(Nil)` when the
/// database is away. Any other number of rows is a bug in the statement, which ends the worker.
fn one_row_answer(
  attempted: Result(List(row), Failure),
  answer answer: fn(row) -> answer,
  refused refused: fn(String) -> answer,
) -> Result(answer, Nil) {
  case attempted {
    Ok([row]) -> Ok(answer(row))
    Ok(_) -> panic as "the statement returns exactly one row"
    Error(Unreachable) -> Error(Nil)
    Error(Refused(constraint:, ..)) -> Ok(refused(constraint))
    Error(Unexpected(error:)) -> unit_of_work.exit_with(error)
  }
}

/// The answer to an items request from what its statement gave: `ItemsNotSaved`
/// for no row, `saved` of the rows otherwise, `SaveRefused` for a check or the
/// unique key of the character_item table, and `Error(Nil)` for the database
/// being away.
fn items_answer(
  attempted: Result(List(row), Failure),
  saved saved: fn(List(row)) -> ItemsAnswer,
) -> Result(ItemsAnswer, Nil) {
  rows_answer(
    attempted,
    saved: fn(first, rest) { saved([first, ..rest]) },
    not_saved: ItemsNotSaved,
    refused: SaveRefused,
  )
}

/// The answer to a request from what its statement gave: `not_saved` for no row, `saved` of the
/// rows otherwise, `refused` of the constraint a check or a unique key broke, and `Error(Nil)`
/// for the database being away.
fn rows_answer(
  attempted: Result(List(row), Failure),
  saved saved: fn(row, List(row)) -> answer,
  not_saved not_saved: answer,
  refused refused: fn(String) -> answer,
) -> Result(answer, Nil) {
  case attempted {
    Ok([]) -> Ok(not_saved)
    Ok([first, ..rest]) -> Ok(saved(first, rest))
    Error(Unreachable) -> Error(Nil)
    Error(Refused(constraint:, ..)) -> Ok(refused(constraint))
    Error(Unexpected(error:)) -> unit_of_work.exit_with(error)
  }
}

/// Runs one statement in a transaction that first takes the character's row lock
/// (lock_character_for_save.sql), so two statements on a character never
/// overlap, and gives the statement's rows or why it gave none.
fn locked(
  pool pool: Pool,
  account_id account_id: Int,
  character_id character_id: Int,
  statement statement: fn(pog.Connection) ->
    Result(pog.Returned(row), pog.QueryError),
) -> Result(List(row), Failure) {
  locked_all(pool:, owners: [#(account_id, character_id)], statement:)
}

/// `locked` for an item statement whose request names the places of the locations `named`.
/// Only a request that names the realm bank locks the account and has its rows
/// (`with_realm_bank`): the statement matches each item by the place named and puts it only in a
/// place named, so any other request reads and writes no realm bank row.
fn locked_banks(
  pool pool: Pool,
  account_id account_id: Int,
  character_id character_id: Int,
  named named: List(Int),
  statement statement: fn(pog.Connection) ->
    Result(pog.Returned(row), pog.QueryError),
) -> Result(List(row), Failure) {
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    banked(connection:, account_id:, character_id:, named:, run: fn() {
      statement(connection)
    })
  })
}

/// Runs `run` with the account's realm bank among the character's items when `named`, the places
/// of the items the statement names, holds the realm bank (`with_realm_bank`).
fn banked(
  connection connection: pog.Connection,
  account_id account_id: Int,
  character_id character_id: Int,
  named named: List(Int),
  run run: fn() -> Result(value, pog.QueryError),
) -> Result(value, pog.QueryError) {
  case list.contains(named, store.realm_bank_location) {
    True -> with_realm_bank(connection:, account_id:, character_id:, run:)
    False -> run()
  }
}

/// Runs `run` on the transaction's connection with the account's realm bank among the
/// character's items, at location 10 (borrow_realm_bank_items.sql), and moves it back after
/// (return_realm_bank_items.sql), so one statement reads and writes the items of both. The
/// account's row is locked first (lock_account_no_key.sql), so no other character of
/// the account reads the realm bank while it is moved. A character that is not the account's
/// is given none of it.
fn with_realm_bank(
  connection connection: pog.Connection,
  account_id account_id: Int,
  character_id character_id: Int,
  run run: fn() -> Result(value, pog.QueryError),
) -> Result(value, pog.QueryError) {
  use _ <- result.try(sql.lock_account_no_key(connection, account_id))
  use _ <- result.try(sql.borrow_realm_bank_items(
    connection,
    character_id,
    account_id,
  ))
  use value <- result.try(run())
  use _ <- result.map(sql.return_realm_bank_items(connection, character_id))
  value
}

/// Runs one statement in a transaction that first takes the row lock of each of the characters
/// `owners` (`lock_owners`), so two statements that take the same characters the other way round
/// wait for each other and never deadlock.
fn locked_all(
  pool pool: Pool,
  owners owners: List(#(Int, Int)),
  statement statement: fn(pog.Connection) ->
    Result(pog.Returned(row), pog.QueryError),
) -> Result(List(row), Failure) {
  after_lock(pool:, lock: lock_owners(_, owners), statement:)
}

/// Runs one statement in a transaction after `lock` has taken its row locks.
fn after_lock(
  pool pool: Pool,
  lock lock: fn(pog.Connection) -> Result(locked, pog.QueryError),
  statement statement: fn(pog.Connection) ->
    Result(pog.Returned(row), pog.QueryError),
) -> Result(List(row), Failure) {
  unit_of_work.attempt(fn() {
    unit_of_work.in_transaction(pool, fn(connection) {
      use _ <- result.try(lock(connection))
      statement(connection)
    })
  })
}

/// Takes the row lock of each of the characters `owners` (account id and character id), the
/// lowest character id first whatever the order given.
fn lock_owners(
  connection: pog.Connection,
  owners: List(#(Int, Int)),
) -> Result(Nil, pog.QueryError) {
  list.sort(owners, fn(one, other) { int.compare(one.1, other.1) })
  |> list.try_each(fn(owner) {
    sql.lock_character_for_save(connection, owner.1, owner.0)
  })
}

/// Runs one of character select's requests.
fn select(pool: Pool, request: SelectRequest) -> Result(SelectAnswer, Nil) {
  case request {
    ListCharacters(account_id:) -> {
      use characters <- result.try(list_characters(pool, account_id))
      use account_currencies <- result.map(list_account_currencies(
        pool,
        account_id,
      ))
      Listed(characters:, account_currencies:)
    }
    CreateCharacter(
      account_id:,
      character:,
      character_slots:,
      saved_at_unix_ms:,
    ) ->
      create_character(
        pool:,
        account_id:,
        character:,
        character_slots:,
        saved_at_unix_ms:,
      )
      |> result.map(Created)
    DeleteCharacter(account_id:, character_id:) ->
      delete_character(pool:, account_id:, character_id:)
      |> result.map(Deleted)
    RenameCharacter(account_id:, character_id:, name:) ->
      rename_character(pool:, account_id:, character_id:, name:)
      |> result.map(Renamed)
  }
}

/// The account with the login name, if there is one; `Error(Nil)` when the
/// database is away.
fn find_account(
  pool: Pool,
  login_name: String,
) -> Result(FindAccountAnswer, Nil) {
  use rows <- result.map(
    unit_of_work.query(fn() { sql.find_account(pool.connection, login_name) }),
  )
  case rows {
    [] -> NoSuchAccount
    [row] -> {
      let assert Ok(game_account_id) = guid.from_text(row.game_account_id)
        as "the database holds game account ids that are GUIDs"
      AccountFound(Account(
        account_id: AccountId(row.account_id),
        login_name: row.login_name,
        srp_salt: row.srp_salt,
        srp_verifier: row.srp_verifier,
        game_account_id:,
      ))
    }
    _ ->
      panic as "a login name is unique, so the query returns at most one account"
  }
}

/// Runs one of world entry's requests.
fn world(pool: Pool, request: WorldRequest) -> Result(WorldAnswer, Nil) {
  case request {
    LoadCharacter(account_id:, character_id:, now_unix_ms:) ->
      load_character(pool:, account_id:, character_id:, now_unix_ms:)
    FillCharges(account_id:, character_id:, session_epoch:, fills:) ->
      fill_charges(pool:, account_id:, character_id:, session_epoch:, fills:)
  }
}

/// Stores the charges of the items that hold none: fill_character_item_charges.sql under the
/// character's row lock, answered `ChargesFilled(ItemsSaved)` when it set as many rows as the
/// request has fills and `ChargesFilled(ItemsNotSaved)` when it set none (a stale epoch, a row
/// that is not the character's or no longer unset: a replay).
fn fill_charges(
  pool pool: Pool,
  account_id account_id: store.AccountId,
  character_id character_id: store.CharacterId,
  session_epoch session_epoch: store.SessionEpoch,
  fills fills: List(ItemFill),
) -> Result(WorldAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  locked(pool:, account_id:, character_id:, statement: fn(connection) {
    sql.fill_character_item_charges(
      connection,
      character_id,
      account_id,
      store.session_epoch_number(session_epoch),
      list.map(fills, fn(fill) { fill.item_guid }),
      list.map(fills, fn(fill) { fill.charges }),
    )
  })
  |> items_answer(saved: fn(rows) {
    case list.length(rows) == list.length(fills) {
      True -> ItemsSaved
      False -> panic as "the statement fills every item of the request or none"
    }
  })
  |> result.map(ChargesFilled)
}

/// Runs one of the player's movement's requests: a save is one transaction, the
/// character's row lock (lock_character_for_save.sql) and then one statement that
/// names the account, the character, the epoch and the save's sequence
/// (save_place.sql), so two saves of a character never overlap and the later one
/// reads the quest rows the earlier one committed, answering `PlaceSaved` when it changed a row and
/// `NothingSaved` when it matched none, `HealthRefused` when the table's
/// `character_health_is_not_negative` refused the health, `ExperienceRefused` when
/// `character_experience_is_not_negative` refused the experience, `QuestLogRefused`
/// when a check of the character_quest table refused a quest row, `ActionSetRefused` when a
/// check or the unique key of the character_action_slot table refused a slot and `PlaceRefused` when
/// another check of the table refused the place; `Error(Nil)` when the database
/// is away.
fn move(pool: Pool, request: MoveRequest) -> Result(MoveAnswer, Nil) {
  let SavePlace(account_id: AccountId(account_id), character_id:, ..) = request
  let character_id = store.character_id_number(character_id)
  case
    locked(pool:, account_id:, character_id:, statement: save_place(_, request))
  {
    Ok([_]) -> Ok(PlaceSaved)
    Ok([]) -> Ok(NothingSaved)
    Ok(_) -> panic as "a character id is unique, so a save changes at most one"
    Error(Unreachable) -> Error(Nil)
    Error(Refused(constraint:, ..))
      if constraint == character_health_is_not_negative
    -> Ok(HealthRefused)
    Error(Refused(constraint:, ..))
      if constraint == character_experience_is_not_negative
    -> Ok(ExperienceRefused)
    Error(Refused(constraint:, ..)) ->
      case
        list.contains(quest_checks, constraint),
        list.contains(action_set_checks, constraint)
      {
        True, _ -> Ok(QuestLogRefused(constraint:))
        _, True -> Ok(ActionSetRefused(constraint:))
        False, False -> Ok(PlaceRefused(constraint:))
      }
    Error(Unexpected(error:)) -> unit_of_work.exit_with(error)
  }
}

/// save_place.sql for the save on the connection of a transaction that holds the
/// character's row lock.
fn save_place(
  connection: pog.Connection,
  request: MoveRequest,
) -> Result(pog.Returned(sql.SavePlaceRow), pog.QueryError) {
  let SavePlace(
    account_id: AccountId(account_id),
    character_id:,
    session_epoch:,
    save_sequence:,
    saved_at_unix_ms:,
    place:,
    return_place:,
    copy:,
    health:,
    experience:,
    rest_experience:,
    path_experience:,
    level:,
    quests:,
    action_sets:,
    daily_login:,
    wear:,
  ) = request
  let character_id = store.character_id_number(character_id)
  let facing = start_place.facing(place)
  // squirrel cannot type a parameter that may be NULL (save_place.sql): the
  // health goes as a number and whether to keep it.
  let #(health, keeps_health) = case health {
    Some(health) -> #(health, True)
    None -> #(0, False)
  }
  // The same for the dungeon copy the place lies in.
  let #(copy_instance, in_a_copy) = case copy {
    Some(instance) -> #(instance, True)
    None -> #(0, False)
  }
  // The same for the return place: with none, the place stands in and is not kept.
  let kept = option.unwrap(return_place, place)
  let kept_facing = start_place.facing(kept)
  use saved <- result.try(sql.save_place(
    connection,
    character_id,
    account_id,
    store.session_epoch_number(session_epoch),
    start_place.world_id(place),
    start_place.world_zone_id(place),
    start_place.x(place),
    start_place.y(place),
    start_place.z(place),
    facing.yaw,
    facing.pitch,
    facing.roll,
    save_sequence,
    health,
    keeps_health,
    experience,
    level,
    quests_json(quests),
    rows_json(rows: action_sets.slots, fields: fn(slot) {
      [
        #("action_set", json.int(slot.action_set)),
        #("slot", json.int(slot.slot)),
        #("spell4_base_id", json.nullable(slot.spell4_base_id, json.int)),
      ]
    }),
    rows_json(rows: action_sets.tiers, fields: fn(tier) {
      [
        #("action_set", json.int(tier.action_set)),
        #("spell4_base_id", json.int(tier.spell4_base_id)),
        #("tier", json.int(tier.tier)),
      ]
    }),
    rows_json(rows: action_sets.amps, fields: fn(amp) {
      [
        #("action_set", json.int(amp.action_set)),
        #("eldan_augmentation_id", json.int(amp.eldan_augmentation_id)),
      ]
    }),
    rest_experience,
    saved_at_unix_ms,
    path_experience.soldier,
    path_experience.settler,
    path_experience.scientist,
    path_experience.explorer,
    action_sets.active,
    option.is_some(return_place),
    start_place.world_id(kept),
    start_place.world_zone_id(kept),
    start_place.x(kept),
    start_place.y(kept),
    start_place.z(kept),
    kept_facing.yaw,
    kept_facing.pitch,
    kept_facing.roll,
    in_a_copy,
    copy_instance,
    rows_json(rows: wear, fields: fn(worn) {
      [
        #("item_guid", json.int(worn.item_guid)),
        #("durability_lost", json.int(worn.lost)),
      ]
    }),
  ))
  // The day the sitting counted goes with the place save, inside its transaction and
  // only when the character's row matched, so a fenced save writes nothing.
  case saved.rows, daily_login.last_login_day > 0 {
    [_, ..], True ->
      sql.save_daily_login(
        connection,
        character_id,
        account_id,
        store.session_epoch_number(session_epoch),
        daily_login.login_days,
        daily_login.streak,
        daily_login.last_login_day,
      )
      |> result.replace(saved)
    _, _ -> Ok(saved)
  }
}

/// The account's characters in creation order; an account with none, or no
/// such account, has an empty list. `Error(Nil)` when the database is away.
fn list_characters(
  pool: Pool,
  account_id: AccountId,
) -> Result(List(ListedCharacter), Nil) {
  let AccountId(account_id) = account_id
  unit_of_work.query(fn() { sql.list_characters(pool.connection, account_id) })
  |> result.map(
    list.map(_, fn(row) {
      ListedCharacter(
        character: character(row),
        worn: list.map(row.worn_item2_ids, Item2Id),
        costume: costume_requests.worn_row(
          index: row.worn_costume_index,
          shown_slots: row.worn_shown_slots,
          pieces: row.worn_costume_item2_ids,
          dyes: row.worn_costume_dyes,
        ),
      )
    }),
  )
}

/// The account currency totals the account holds now, in ascending id; an account with none,
/// or no such account, has an empty list. `Error(Nil)` when the database is away.
fn list_account_currencies(
  pool: Pool,
  account_id: AccountId,
) -> Result(List(store.HeldAccountCurrency), Nil) {
  let AccountId(account_id) = account_id
  unit_of_work.query(fn() {
    sql.load_account_currencies(pool.connection, account_id)
  })
  |> result.map(list.map(_, item_rows.held_account_currency))
}

/// The tradeskills a load hands on, in id order: the stored ones and the hobbies the character
/// lacks for its level (`hobby.lacked`), which are stored here, in the load's transaction, under
/// the epoch the load raised.
fn with_hobby(
  connection connection: pog.Connection,
  account_id account_id: Int,
  character_id character_id: Int,
  loaded loaded: List(sql.LoadCharacterRow),
  stored stored: List(sql.LoadCharacterTradeskillsRow),
) -> Result(List(store.HeldTradeskill), pog.QueryError) {
  let held =
    list.map(stored, fn(row) {
      store.HeldTradeskill(
        tradeskill_id: row.tradeskill_id,
        experience: row.experience,
        active: row.active,
      )
    })
  case loaded {
    [character] -> {
      let lacked = hobby.lacked(held:, level: character.level)
      use <- bool.guard(when: lacked == [], return: Ok(held))
      use _ <- result.try(sql.save_character_tradeskills(
        connection,
        character_id,
        account_id,
        character.session_epoch,
        list.map(lacked, fn(entry) { entry.tradeskill_id }),
        list.map(lacked, fn(entry) { entry.experience }),
        list.map(lacked, fn(entry) { entry.active }),
      ))
      Ok(
        list.append(held, lacked)
        |> list.sort(fn(a, b) { int.compare(a.tradeskill_id, b.tradeskill_id) }),
      )
    }
    _ -> Ok(held)
  }
}

/// The rows of one kind (items, quests, currencies, action slots) of the character a
/// load found: `read` runs only when the load found exactly one character, and no
/// character gives no rows. A failed read is passed on, so the transaction ends.
fn of_the_loaded(
  characters characters: List(a),
  read read: fn() -> Result(pog.Returned(b), pog.QueryError),
) -> Result(pog.Returned(b), pog.QueryError) {
  case characters {
    [_] -> read()
    _ -> Ok(pog.Returned(count: 0, rows: []))
  }
}

/// The account's character with the id, taken in one transaction: one statement
/// names the account too, so another account's character is never taken, and
/// raises the session epoch, which locks the character's row; the read of the
/// character's items then runs on the same connection before the commit, so a
/// delete of the character waits for the lock and an answer never holds a
/// character without the items it had. `NotTheAccounts` when the account has no
/// such character, and `Error(Nil)` when the database is away. Between the raise and the read
/// of the items it deletes the items that ran out at `now_unix_ms` or earlier
/// (delete_expired_character_items.sql), and between the raise and the read of the collected
/// spells it moves each rented mount's end on by the time the player was away
/// (move_character_rentals.sql) and deletes those whose time is over
/// (end_character_rentals.sql). The items are the character's and the account's realm bank's
/// (`with_realm_bank`).
fn load_character(
  pool pool: Pool,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  now_unix_ms now_unix_ms: Int,
) -> Result(WorldAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  let transaction = fn() {
    unit_of_work.in_transaction(pool, fn(connection) {
      use loaded <- result.try(sql.load_character(
        connection,
        character_id,
        account_id,
      ))
      use item_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          with_realm_bank(connection:, account_id:, character_id:, run: fn() {
            use _ <- result.try(sql.delete_expired_character_items(
              connection,
              character_id,
              now_unix_ms,
            ))
            sql.load_character_items(connection, character_id)
          })
        }),
      )
      use quest_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_quest_log(connection, character_id)
        }),
      )
      use currency_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_currencies(connection, character_id)
        }),
      )
      use reputation_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_reputations(connection, character_id)
        }),
      )
      use action_slot_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_action_slots(connection, character_id)
        }),
      )
      use ability_tier_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_ability_tiers(connection, character_id)
        }),
      )
      use action_amp_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_action_amps(connection, character_id)
        }),
      )
      use opened_set_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_action_set_unlocks(connection, character_id)
        }),
      )
      use schematic_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_schematics(connection, character_id)
        }),
      )
      use _ <- result.try(
        list.try_map(loaded.rows, fn(row) {
          use _ <- result.try(sql.move_character_rentals(
            connection,
            character_id,
            row.saved_at_unix_ms,
            now_unix_ms,
          ))
          sql.end_character_rentals(
            connection,
            character_id,
            account_id,
            row.session_epoch,
            now_unix_ms,
          )
        }),
      )
      use collected_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_collected_spells(connection, character_id)
        }),
      )
      use taxi_node_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_taxi_nodes(connection, character_id)
        }),
      )
      use reward_track_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_reward_tracks(connection, character_id)
        }),
      )
      use tradeskill_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_tradeskills(connection, character_id)
        }),
      )
      use held_tradeskills <- result.try(with_hobby(
        connection:,
        account_id:,
        character_id:,
        loaded: loaded.rows,
        stored: tradeskill_rows.rows,
      ))
      use talent_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_talents(connection, character_id)
        }),
      )
      use hidden_centre_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_hidden_centres(connection, character_id)
        }),
      )
      use current_craft_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_current_craft(connection, character_id)
        }),
      )
      use achievement_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_achievements(connection, character_id)
        }),
      )
      use path_mission_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_path_missions(connection, character_id)
        }),
      )
      use path_reward_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_path_rewards(connection, character_id)
        }),
      )
      use title_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_titles(connection, character_id)
        }),
      )
      use satchel_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_supply_satchel(connection, character_id)
        }),
      )
      use friendship_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_friendships(connection, character_id)
        }),
      )
      use residence_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_residence(connection, character_id)
        }),
      )
      use neighbour_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_neighbours(connection, character_id)
        }),
      )
      use decor_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_decor(connection, character_id)
        }),
      )
      use account_currency_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_account_currencies(connection, account_id)
        }),
      )
      use daily_login_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_account_daily_login(connection, account_id)
        }),
      )
      use generic_unlock_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_account_generic_unlocks(connection, account_id)
        }),
      )
      use account_item_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_account_items(connection, account_id)
        }),
      )
      use look_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_account_costume_items(connection, account_id)
        }),
      )
      use costume_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_character_costumes(connection, character_id)
        }),
      )
      use account_entitlement_rows <- result.try(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_account_entitlements(connection, account_id)
        }),
      )
      use own_status_rows <- result.map(
        of_the_loaded(characters: loaded.rows, read: fn() {
          sql.load_own_status(connection, character_id)
        }),
      )
      pog.Returned(
        ..loaded,
        rows: list.map(loaded.rows, fn(row) {
          LoadedRow(
            row:,
            items: item_rows.rows,
            quests: quest_rows.rows,
            currencies: currency_rows.rows,
            reputations: reputation_rows.rows,
            action_slots: action_slot_rows.rows,
            ability_tiers: ability_tier_rows.rows,
            action_amps: action_amp_rows.rows,
            opened_sets: opened_set_rows.rows,
            schematics: schematic_rows.rows,
            collected: collected_rows.rows,
            taxi_nodes: taxi_node_rows.rows,
            reward_tracks: reward_track_rows.rows,
            tradeskills: held_tradeskills,
            talents: talent_rows.rows,
            hidden_centres: hidden_centre_rows.rows,
            current_crafts: current_craft_rows.rows,
            achievements: achievement_rows.rows,
            path_missions: path_mission_rows.rows,
            path_rewards: path_reward_rows.rows,
            titles: title_rows.rows,
            satchel: satchel_rows.rows,
            friendships: friendship_rows.rows,
            neighbours: neighbour_rows.rows,
            residences: residence_rows.rows,
            decor: decor_rows.rows,
            account_currencies: account_currency_rows.rows,
            daily_logins: daily_login_rows.rows,
            generic_unlocks: generic_unlock_rows.rows,
            looks: look_rows.rows,
            costumes: costume_rows.rows,
            account_items: account_item_rows.rows,
            account_entitlements: account_entitlement_rows.rows,
            own_statuses: own_status_rows.rows,
          )
        }),
      )
    })
  }
  use rows <- result.map(unit_of_work.query(transaction))
  case rows {
    [
      LoadedRow(
        row:,
        items: item_rows,
        quests: quest_rows,
        currencies: currency_rows,
        reputations: reputation_rows,
        action_slots: action_slot_rows,
        ability_tiers: ability_tier_rows,
        action_amps: action_amp_rows,
        opened_sets: opened_set_rows,
        schematics: schematic_rows,
        collected: collected_rows,
        taxi_nodes: taxi_node_rows,
        reward_tracks: reward_track_rows,
        tradeskills: held_tradeskills,
        talents: talent_rows,
        hidden_centres: hidden_centre_rows,
        current_crafts: current_craft_rows,
        achievements: achievement_rows,
        path_missions: path_mission_rows,
        path_rewards: path_reward_rows,
        titles: title_rows,
        satchel: satchel_rows,
        friendships: friendship_rows,
        neighbours: neighbour_rows,
        residences: residence_rows,
        decor: decor_rows,
        account_currencies: account_currency_rows,
        account_items: account_item_rows,
        daily_logins: daily_login_rows,
        generic_unlocks: generic_unlock_rows,
        looks: look_rows,
        costumes: costume_rows,
        account_entitlements: account_entitlement_rows,
        own_statuses: own_status_rows,
      ),
    ] -> {
      let assert Ok(epoch) = store.session_epoch(row.session_epoch)
        as "a load raises the epoch by one, so it is 1 or more"
      let held = held_items(item_rows)
      CharacterLoaded(
        character: Character(
          character_id: store.character_id(row.character_id),
          name: row.name,
          gender: row.gender,
          race_id: RaceId(row.race_id),
          class_id: ClassId(row.class_id),
          faction_id: row.faction_id,
          level: row.level,
          path: row.path,
          place: saved_place(
            world_id: row.world_id,
            world_zone_id: row.world_zone_id,
            position_x: row.position_x,
            position_y: row.position_y,
            position_z: row.position_z,
            rotation_yaw: row.rotation_yaw,
            rotation_pitch: row.rotation_pitch,
            rotation_roll: row.rotation_roll,
          ),
          look: store.look(labels: row.look_labels, values: row.look_values),
          bones: row.bones,
          naming: naming(row.needs_rename),
          shown_title_id: row.shown_title_id,
          input_key_set: row.input_key_set,
          pvp_flags: 0,
        ),
        collected: list.map(collected_rows, fn(row) {
          store.CollectedSpell(
            spell4_id: row.spell4_id,
            position: row.position,
            ends_at_unix_ms: row.ends_at_unix_ms,
          )
        }),
        return_place: returned_place(row:),
        copy: row.copy_instance,
        session_epoch: epoch,
        daily_login: case daily_login_rows {
          [] -> store.no_daily_login
          [row] ->
            store.HeldDailyLogin(
              login_days: row.login_days,
              streak: row.streak,
              last_login_day: row.last_login_day,
              claimed_through: row.claimed_through,
            )
          _ ->
            panic as "an account's daily login row is unique, so a read returns at most one"
        },
        account_items: list.map(account_item_rows, fn(row) {
          store.HeldAccountItem(
            entry_id: row.account_item_row_id,
            account_item_id: row.account_item_id,
          )
        }),
        wardrobe: costume_requests.wardrobe(
          looks: look_rows,
          costumes: costume_rows,
          worn: row.costume_index,
        ),
        generic_unlocks: list.map(generic_unlock_rows, fn(row) {
          row.generic_unlock_entry_id
        }),
        own_status: case own_status_rows {
          [row] -> own_status_of(row)
          _ -> panic as "the status read returns one row for a loaded character"
        },
        account_entitlements: list.map(account_entitlement_rows, fn(row) {
          store.HeldAccountEntitlement(
            entitlement_id: row.entitlement_id,
            count: row.entitlement_count,
          )
        }),
        saved_health: row.health,
        saved_experience: row.experience,
        items: held.0,
        unset: held.1,
        quests: quest_rows_of(quest_rows),
        currencies: list.map(currency_rows, fn(row) {
          HeldCurrency(
            currency_type_id: row.currency_type_id,
            amount: row.amount,
          )
        }),
        action_sets: action_sets_of(
          active: row.active_action_set,
          slots: action_slot_rows,
          tiers: ability_tier_rows,
          amps: action_amp_rows,
          opened: opened_set_rows,
        ),
        reputations: list.map(reputation_rows, fn(row) {
          store.HeldReputation(faction2_id: row.faction2_id, value: row.value)
        }),
        schematics: list.map(schematic_rows, fn(row) {
          row.tradeskill_schematic2_id
        }),
        taxi_nodes: list.map(taxi_node_rows, fn(row) { row.taxi_node_id }),
        reward_tracks: list.map(reward_track_rows, fn(row) {
          store.HeldRewardTrack(
            reward_track_id: row.reward_track_id,
            points: row.points,
            claimed_mask: row.claimed_mask,
          )
        }),
        bind_point_id: row.bind_point_id,
        account_currencies: list.map(
          account_currency_rows,
          item_rows.held_account_currency,
        ),
        hidden_centres: list.map(hidden_centre_rows, fn(row) {
          store.HiddenCentre(
            tradeskill_schematic2_id: row.tradeskill_schematic2_id,
            centre: grid_point.new(x: row.centre_x, y: row.centre_y),
          )
        }),
        current_craft: current_craft_rows
          |> list.first
          |> option.from_result
          |> option.map(fn(row) {
            store.CurrentCraft(
              craft_id: row.craft_id,
              tradeskill_schematic2_id: row.tradeskill_schematic2_id,
              craft_count: row.craft_count,
              additive_count: row.additive_count,
              marker: grid_point.new(x: row.marker_x, y: row.marker_y),
              socket_groups: row.socket_groups,
            )
          }),
        tradeskills: held_tradeskills,
        talent_picks: list.map(talent_rows, fn(row) {
          store.HeldTalent(
            tradeskill_id: row.tradeskill_id,
            tier_index: row.tier_index,
            bonus_id: row.bonus_id,
          )
        }),
        achievements: list.map(achievement_rows, fn(row) {
          store.HeldAchievement(
            achievement_id: row.achievement_id,
            word_a: row.word_a,
            word_b: row.word_b,
            completed_filetime: row.completed_filetime,
          )
        }),
        path_rewards: list.map(path_reward_rows, fn(row) { row.path_reward_id }),
        path_missions: list.map(path_mission_rows, fn(row) {
          store.HeldPathMission(
            path_mission_id: row.path_mission_id,
            completed: row.completed,
            objective_word: row.objective_word,
            state_word: row.state_word,
          )
        }),
        materials: list.map(satchel_rows, fn(row) {
          store.HeldMaterial(material_id: row.material_id, count: row.count)
        }),
        titles: list.map(title_rows, fn(row) {
          store.HeldTitle(
            title_id: row.title_id,
            revoked: row.revoked,
            received_unix_seconds: row.received_unix_seconds,
          )
        }),
        friendships: list.map(friendship_rows, fn(row) {
          store.HeldFriendship(
            friendship_id: row.friendship_id,
            other_character_id: row.other_character_id,
            friendship_type: row.friendship_type,
            note: row.note,
          )
        }),
        friend_cards: list.map(friendship_rows, fn(row) {
          character_info(
            character_id: row.other_character_id,
            name: row.name,
            faction_id: row.faction_id,
            class_id: row.class_id,
            path: row.path,
            level: row.level,
            last_saved_ms: row.last_saved_ms,
          )
        }),
        neighbours: list.map(neighbour_rows, fn(row) {
          store.HeldNeighbour(
            card: character_info(
              character_id: row.character_id,
              name: row.name,
              faction_id: row.faction_id,
              class_id: row.class_id,
              path: row.path,
              level: row.level,
              last_saved_ms: row.last_saved_ms,
            ),
            level: neighbour_level.from_value(row.permission),
          )
        }),
        privacy: case residence_rows {
          [row] -> residence_privacy_level.from_value(row.privacy)
          _ -> residence_privacy_level.Public
        },
        residence: case residence_rows {
          [] -> None
          [row] ->
            Some(held_residence(
              residence_id: row.residence_id,
              housing_property_info_id: row.housing_property_info_id,
              house_plug_item_id: row.house_plug_item_id,
            ))
          _ ->
            panic as "a character's residence is unique, so a read returns at most one"
        },
        decor: list.map(decor_rows, held_decor),
        rest_experience: row.rest_experience,
        path_experience: store.PathExperience(
          soldier: row.soldier_experience,
          settler: row.settler_experience,
          scientist: row.scientist_experience,
          explorer: row.explorer_experience,
        ),
        unlocked_paths: row.unlocked_paths,
        path_changed_at: row.path_changed_at,
        saved_at_unix_ms: row.saved_at_unix_ms,
      )
    }
    [] -> NotTheAccounts
    _ -> panic as "a character id is unique, so a read returns at most one"
  }
}

/// The one row a load's transaction gives: the character whose epoch the
/// update raised, with its items, quest log, currencies, standings, action slots, ability tiers, AMPs, learned recipes, reward tracks, tradeskills, talents, achievements, ignored and rival entries, residence and the account's currency totals, inventory entries and entitlements.
type LoadRow {
  LoadedRow(
    row: sql.LoadCharacterRow,
    items: List(sql.LoadCharacterItemsRow),
    quests: List(sql.LoadQuestLogRow),
    currencies: List(sql.LoadCharacterCurrenciesRow),
    reputations: List(sql.LoadCharacterReputationsRow),
    action_slots: List(sql.LoadCharacterActionSlotsRow),
    ability_tiers: List(sql.LoadCharacterAbilityTiersRow),
    action_amps: List(sql.LoadCharacterActionAmpsRow),
    opened_sets: List(sql.LoadCharacterActionSetUnlocksRow),
    schematics: List(sql.LoadCharacterSchematicsRow),
    collected: List(sql.LoadCharacterCollectedSpellsRow),
    taxi_nodes: List(sql.LoadCharacterTaxiNodesRow),
    reward_tracks: List(sql.LoadCharacterRewardTracksRow),
    tradeskills: List(store.HeldTradeskill),
    talents: List(sql.LoadCharacterTalentsRow),
    hidden_centres: List(sql.LoadHiddenCentresRow),
    current_crafts: List(sql.LoadCurrentCraftRow),
    achievements: List(sql.LoadCharacterAchievementsRow),
    path_missions: List(sql.LoadCharacterPathMissionsRow),
    path_rewards: List(sql.LoadCharacterPathRewardsRow),
    titles: List(sql.LoadCharacterTitlesRow),
    satchel: List(sql.LoadCharacterSupplySatchelRow),
    friendships: List(sql.LoadCharacterFriendshipsRow),
    neighbours: List(sql.LoadCharacterNeighboursRow),
    residences: List(sql.LoadCharacterResidenceRow),
    decor: List(sql.LoadCharacterDecorRow),
    account_currencies: List(sql.LoadAccountCurrenciesRow),
    daily_logins: List(sql.LoadAccountDailyLoginRow),
    generic_unlocks: List(sql.LoadAccountGenericUnlocksRow),
    looks: List(sql.LoadAccountCostumeItemsRow),
    costumes: List(sql.LoadCharacterCostumesRow),
    account_items: List(sql.LoadAccountItemsRow),
    account_entitlements: List(sql.LoadAccountEntitlementsRow),
    own_statuses: List(sql.LoadOwnStatusRow),
  )
}

/// The action sets a load's rows hold, in the order the queries gave them (set, then slot;
/// set, then Spell4Base; set, then EldanAugmentation).
fn action_sets_of(
  active active: Int,
  slots slots: List(sql.LoadCharacterActionSlotsRow),
  tiers tiers: List(sql.LoadCharacterAbilityTiersRow),
  amps amps: List(sql.LoadCharacterActionAmpsRow),
  opened opened: List(sql.LoadCharacterActionSetUnlocksRow),
) -> store.ActionSets {
  store.ActionSets(
    active:,
    opened_sets: list.map(opened, fn(row) { row.action_set }),
    slots: list.map(slots, fn(row) {
      ActionSlotRow(
        action_set: row.action_set,
        slot: row.slot,
        spell4_base_id: row.spell4_base_id,
      )
    }),
    tiers: list.map(tiers, fn(row) {
      AbilityTierRow(
        action_set: row.action_set,
        spell4_base_id: row.spell4_base_id,
        tier: row.tier,
      )
    }),
    amps: list.map(amps, fn(row) {
      AmpRow(
        action_set: row.action_set,
        eldan_augmentation_id: row.eldan_augmentation_id,
      )
    }),
  )
}

/// The rows of one table as the JSON array save_place.sql unpacks: one object for each row,
/// whose keys are the table's columns, which `fields` gives (a null for an empty slot).
fn rows_json(
  rows rows: List(row),
  fields fields: fn(row) -> List(#(String, Json)),
) -> Json {
  json.array(from: rows, of: fn(row) { json.object(fields(row)) })
}

/// The rows of a character's quest log as the rows the store hands the quest log's
/// decode, in the order the query gave them (quest id). A row's completed time is
/// read only for state 3, and its active columns only for states 1 and 2, where
/// the table's checks hold them all (`character_quest_completed_has_a_time`,
/// `character_quest_active_has_its_entry`). The objects counted are the two arrays that
/// `character_quest_used_match` holds to one length, read together, and
/// `character_quest_active_has_its_used_objects` holds present for an active row and NULL for
/// any other.
fn quest_rows_of(rows: List(sql.LoadQuestLogRow)) -> List(QuestRow) {
  list.map(rows, fn(row) {
    let completed_at = case row.state {
      3 -> Some(row.completed_at)
      _ -> None
    }
    let active = case
      row.placeholder_objective_id,
      row.tracked,
      row.done_mask,
      row.progress,
      row.quest_ms_left,
      row.objective_ms_left,
      row.kill_mask,
      row.used_objective,
      row.used_spawn
    {
      Some(placeholder_objective_id),
        Some(tracked),
        Some(done_mask),
        Some(progress),
        Some(quest_ms_left),
        Some(objective_ms_left),
        Some(kill_mask),
        Some(used_objective),
        Some(used_spawn)
      ->
        Some(ActiveQuest(
          placeholder_objective_id:,
          tracked:,
          done_mask:,
          progress:,
          quest_ms_left:,
          objective_ms_left:,
          kill_mask:,
          used: list.map(list.zip(used_objective, used_spawn), fn(entry) {
            UsedSpawn(objective_index: entry.0, spawn_id: entry.1)
          }),
        ))
      None, None, None, None, None, None, None, None, None -> None
      _, _, _, _, _, _, _, _, _ ->
        panic as "character_quest_active_has_its_entry and character_quest_active_has_its_used_objects hold all the active columns or none"
    }
    let assert Ok(quest) =
      store.quest_row(
        quest_id: row.quest_id,
        state: row.state,
        completed_at:,
        active:,
      )
      as "character_quest_state_is_known, character_quest_completed_has_a_time and character_quest_active_has_its_entry hold the state and its columns together"
    quest
  })
}

/// The quest log's rows as the JSON array save_place.sql unpacks, one object for
/// each row whose keys are the character_quest columns, a completed time in whole
/// Unix seconds and the active columns null for a row without an active entry.
fn quests_json(quests: List(QuestRow)) -> Json {
  json.array(from: quests, of: fn(quest) {
    let #(state, completed_at, active_entry) = store.quest_columns(quest)
    json.object([
      #("quest_id", json.int(quest.quest_id)),
      #("state", json.int(state)),
      #("completed_at", json.nullable(completed_at, json.int)),
      #(
        "placeholder_objective_id",
        json.nullable(active_entry, fn(active) {
          json.int(active.placeholder_objective_id)
        }),
      ),
      #(
        "tracked",
        json.nullable(active_entry, fn(active) { json.bool(active.tracked) }),
      ),
      #(
        "done_mask",
        json.nullable(active_entry, fn(active) { json.int(active.done_mask) }),
      ),
      #(
        "progress",
        json.nullable(active_entry, fn(active) {
          json.array(active.progress, json.int)
        }),
      ),
      #(
        "quest_ms_left",
        json.nullable(active_entry, fn(active) {
          json.int(active.quest_ms_left)
        }),
      ),
      #(
        "objective_ms_left",
        json.nullable(active_entry, fn(active) {
          json.array(active.objective_ms_left, json.int)
        }),
      ),
      #(
        "kill_mask",
        json.nullable(active_entry, fn(active) {
          json.array(active.kill_mask, json.int)
        }),
      ),
      #(
        "used_objective",
        json.nullable(active_entry, fn(active) {
          json.array(active.used, fn(used) { json.int(used.objective_index) })
        }),
      ),
      #(
        "used_spawn",
        json.nullable(active_entry, fn(active) {
          json.array(active.used, fn(used) { json.int(used.spawn_id) })
        }),
      ),
    ])
  })
}

/// What a loaded row holds of a crafted item.
fn loaded_crafted(row: sql.LoadCharacterItemsRow) -> Option(store.Crafted) {
  item_rows.crafted(
    core_item2_id: row.core_item2_id,
    property_ids: row.property_ids,
    charges: row.socket_charges,
    charge_step: row.charge_step,
    split: row.split,
    crafter_character_id: row.crafter_character_id,
  )
}

/// What a loaded row holds of an item's runes.
fn loaded_runes(row: sql.LoadCharacterItemsRow) -> Option(store.ItemRunes) {
  item_rows.runes(
    slot_word: row.rune_slot_word,
    rune_item_ids: row.rune_item_ids,
  )
}

/// The rows of a character's items as the items they hold, in the order the query gave
/// them, and apart from those the rows that hold no charges (`UnsetItem`). A moment is read
/// as the row holds it: a timed row saved before the column has none and never runs out.
fn held_items(
  rows: List(sql.LoadCharacterItemsRow),
) -> #(List(HeldItem), List(UnsetItem)) {
  list.fold_right(rows, #([], []), fn(kept, row) {
    let #(set, unset) = kept
    case row.charges {
      Some(charges) -> #(
        [
          HeldItem(
            item_guid: row.item_guid,
            item2_id: Item2Id(row.item2_id),
            location: row.location,
            bag_index: row.bag_index,
            stack_count: row.stack_count,
            words: ItemWords(
              random_stats: row.random_stats,
              charges:,
              item_flags: row.item_flags,
              expires_at_unix_ms: row.expires_at_unix_ms,
              refund: item_rows.refund_of(
                until_unix_ms: row.refund_until_unix_ms,
                unit_price: row.refund_unit_price,
                currency_type_id: row.refund_currency_type_id,
              ),
              durability_lost: row.durability_lost,
              crafted: loaded_crafted(row),
              runes: loaded_runes(row),
            ),
          ),
          ..set
        ],
        unset,
      )
      None -> #(set, [
        UnsetItem(
          item_guid: row.item_guid,
          item2_id: Item2Id(row.item2_id),
          location: row.location,
          bag_index: row.bag_index,
          stack_count: row.stack_count,
          random_stats: row.random_stats,
          item_flags: row.item_flags,
          expires_at_unix_ms: row.expires_at_unix_ms,
          refund: item_rows.refund_of(
            until_unix_ms: row.refund_until_unix_ms,
            unit_price: row.refund_unit_price,
            currency_type_id: row.refund_currency_type_id,
          ),
          durability_lost: row.durability_lost,
          crafted: loaded_crafted(row),
          runes: loaded_runes(row),
        ),
        ..unset
      ])
    }
  })
}

/// Stores the new character's items on the transaction's connection.
pub fn store_items(
  connection connection: pog.Connection,
  character_id character_id: Int,
  items items: List(NewItem),
) -> Result(Nil, pog.QueryError) {
  sql.create_character_items(
    connection,
    character_id,
    list.map(items, fn(item) { item.item2_id.value }),
    list.map(items, fn(item) { item.location }),
    list.map(items, fn(item) { item.bag_index }),
    list.map(items, fn(item) { item.stack_count }),
    list.map(items, fn(item) { item.charges }),
  )
  |> result.replace(Nil)
}

/// The stacks of a statement's `grow` and `make` lists, column by column.
type StackColumns {
  StackColumns(
    grown_guids: List(Int),
    grown_item2_ids: List(Int),
    grown_held_counts: List(Int),
    grown_new_counts: List(Int),
    made_item2_ids: List(Int),
    made_locations: List(Int),
    made_bag_indexes: List(Int),
    made_stack_counts: List(Int),
    made_words: WordLists,
  )
}

/// Each stack of `placed` to raise and to make, with the Item2 it holds, in the order of
/// `placed`, as a statement's parallel lists take them.
fn stack_columns(placed placed: List(store.Placed)) -> StackColumns {
  let grown =
    list.flat_map(placed, fn(one) {
      list.map(one.grow, fn(growth) { #(one.item2_id, growth) })
    })
  let made =
    list.flat_map(placed, fn(one) {
      list.map(one.make, fn(stack) { #(one.item2_id, stack) })
    })
  StackColumns(
    grown_guids: list.map(grown, fn(one) { { one.1 }.item_guid }),
    grown_item2_ids: list.map(grown, fn(one) { { one.0 }.value }),
    grown_held_counts: list.map(grown, fn(one) { { one.1 }.held_count }),
    grown_new_counts: list.map(grown, fn(one) { { one.1 }.new_count }),
    made_item2_ids: list.map(made, fn(one) { { one.0 }.value }),
    made_locations: list.map(made, fn(one) { { one.1 }.location }),
    made_bag_indexes: list.map(made, fn(one) { { one.1 }.bag_index }),
    made_stack_counts: list.map(made, fn(one) { { one.1 }.stack_count }),
    made_words: word_lists(list.map(made, fn(one) { { one.1 }.words })),
  )
}

/// The words of the stacks a statement makes, as one list for each word in the stacks' order,
/// which its parallel `unnest` lists take. A moment that never comes is -1 (a list cannot
/// hold a missing value); the statement stores it as NULL, and `minus_one_as_never` reads it
/// back.
fn word_lists(words: List(ItemWords)) -> WordLists {
  WordLists(
    random_stats: list.map(words, fn(word) { word.random_stats }),
    charges: list.map(words, fn(word) { word.charges }),
    item_flags: list.map(words, fn(word) { word.item_flags }),
    expires_at_unix_ms: list.map(words, fn(word) {
      option.unwrap(word.expires_at_unix_ms, -1)
    }),
    refund_until_unix_ms: refund_column(words, fn(refund) {
      refund.until_unix_ms
    }),
    refund_unit_price: refund_column(words, fn(refund) { refund.unit_price }),
    refund_currency_type_id: refund_column(words, fn(refund) {
      refund.currency_type_id
    }),
    durability_lost: list.map(words, fn(word) { word.durability_lost }),
  )
}

/// One column of the refunds of `words`, -1 for a stack with none.
fn refund_column(
  words: List(ItemWords),
  column: fn(store.Refund) -> Int,
) -> List(Int) {
  list.map(words, fn(word) {
    word.refund |> option.map(column) |> option.unwrap(-1)
  })
}

/// One list for each of the words of the stacks a statement makes (the refund's three
/// columns each, -1 for a stack with none).
type WordLists {
  WordLists(
    random_stats: List(Int),
    charges: List(Int),
    item_flags: List(Int),
    expires_at_unix_ms: List(Int),
    refund_until_unix_ms: List(Int),
    refund_unit_price: List(Int),
    refund_currency_type_id: List(Int),
    durability_lost: List(Int),
  )
}

/// The moment a statement returned for an item (-1 when it never comes) as the item's own.
fn minus_one_as_never(expires_at_unix_ms: Int) -> Option(Int) {
  case expires_at_unix_ms {
    -1 -> None
    moment -> Some(moment)
  }
}

/// One row as the character it holds.
fn character(row: sql.ListCharactersRow) -> Character {
  Character(
    character_id: store.character_id(row.character_id),
    name: row.name,
    gender: row.gender,
    race_id: RaceId(row.race_id),
    class_id: ClassId(row.class_id),
    faction_id: row.faction_id,
    level: row.level,
    path: row.path,
    place: saved_place(
      world_id: row.world_id,
      world_zone_id: row.world_zone_id,
      position_x: row.position_x,
      position_y: row.position_y,
      position_z: row.position_z,
      rotation_yaw: row.rotation_yaw,
      rotation_pitch: row.rotation_pitch,
      rotation_roll: row.rotation_roll,
    ),
    look: store.look(labels: row.look_labels, values: row.look_values),
    bones: row.bones,
    naming: naming(row.needs_rename),
    shown_title_id: row.shown_title_id,
    input_key_set: row.input_key_set,
    pvp_flags: 0,
  )
}

/// The place a row saves: `None` for world 0, which is no World row, so its
/// zone, position and facing mean nothing (opcode.0xad).
fn saved_place(
  world_id world_id: Int,
  world_zone_id world_zone_id: Int,
  position_x position_x: Float,
  position_y position_y: Float,
  position_z position_z: Float,
  rotation_yaw rotation_yaw: Float,
  rotation_pitch rotation_pitch: Float,
  rotation_roll rotation_roll: Float,
) -> Option(Place) {
  start_place.place(
    world_id:,
    world_zone_id:,
    x: position_x,
    y: position_y,
    z: position_z,
    facing: Facing(
      yaw: rotation_yaw,
      pitch: rotation_pitch,
      roll: rotation_roll,
    ),
  )
  |> option.from_result
}

/// The place the row keeps for the player's way back from a plot, or `None` for a character
/// that has left for none: its columns are NULL all together
/// (`character_return_place_is_whole`).
fn returned_place(row row: sql.LoadCharacterRow) -> Option(Place) {
  use world_id <- option.then(row.return_world_id)
  use world_zone_id <- option.then(row.return_world_zone_id)
  use position_x <- option.then(row.return_position_x)
  use position_y <- option.then(row.return_position_y)
  use position_z <- option.then(row.return_position_z)
  use rotation_yaw <- option.then(row.return_rotation_yaw)
  use rotation_pitch <- option.then(row.return_rotation_pitch)
  use rotation_roll <- option.then(row.return_rotation_roll)
  saved_place(
    world_id:,
    world_zone_id:,
    position_x:,
    position_y:,
    position_z:,
    rotation_yaw:,
    rotation_pitch:,
    rotation_roll:,
  )
}

/// Whether the row's rename mark is set.
fn naming(needs_rename: Bool) -> Naming {
  use <- bool.guard(needs_rename, NeedsRename)
  NameStands
}

/// Makes the character in one transaction: the account's row lock, which finds
/// no row for an account that does not exist, then the insert, which makes no row
/// once the account has its slots. The name's unique index refusing the row is
/// `NameTaken`, and its rule-0 check refusing it is `NameBreaksRule`.
fn create_character(
  pool pool: Pool,
  account_id account_id: AccountId,
  character character: NewCharacter,
  character_slots character_slots: Int,
  saved_at_unix_ms saved_at_unix_ms: Int,
) -> Result(CreateAnswer, Nil) {
  let AccountId(account_id) = account_id
  let transaction = fn() {
    unit_of_work.in_transaction(pool, fn(connection) {
      use locked <- result.try(sql.lock_account(connection, account_id))
      use <- bool.guard(
        locked.rows == [],
        Ok(pog.Returned(count: 1, rows: [NoAccountRow])),
      )
      use made <- result.try(sql.create_character(
        connection,
        account_id,
        character.name,
        character.gender,
        character.race_id.value,
        character.class_id.value,
        character.faction_id,
        character.path,
        list.map(character.look, fn(entry) { entry.label.value }),
        list.map(character.look, fn(entry) { entry.value }),
        character.bones,
        character_slots,
        start_place.world_id(character.place),
        start_place.world_zone_id(character.place),
        start_place.x(character.place),
        start_place.y(character.place),
        start_place.z(character.place),
        character.level,
        start_place.facing(character.place).yaw,
        start_place.facing(character.place).pitch,
        start_place.facing(character.place).roll,
        character.experience,
        character.starting_credits,
        saved_at_unix_ms,
      ))
      use Nil <- result.map(case made.rows {
        [row] ->
          store_items(
            connection:,
            character_id: row.character_id,
            items: character.starting_items,
          )
        _ -> Ok(Nil)
      })
      pog.Returned(
        ..made,
        rows: list.map(made.rows, fn(row) { MadeRow(row.character_id) }),
      )
    })
  }
  case unit_of_work.attempt(transaction) {
    Ok([MadeRow(character_id:)]) ->
      Ok(CharacterCreated(store.character_id(character_id)))
    Ok([NoAccountRow]) -> Ok(CreateForNoSuchAccount)
    Ok([]) -> Ok(NoFreeSlot)
    Ok(_) -> panic as "one insert of one row makes at most one character"
    Error(Unreachable) -> Error(Nil)
    Error(Refused(constraint:, ..)) if constraint == character_name_unique ->
      Ok(NameTaken)
    Error(Refused(constraint:, ..))
      if constraint == character_name_follows_rule_0
    -> Ok(NameBreaksRule)
    Error(Refused(error:, ..)) | Error(Unexpected(error:)) ->
      unit_of_work.exit_with(error)
  }
}

/// The one row a create's transaction gives: the character it made, or the
/// account's lock finding no account.
type CreateRow {
  MadeRow(character_id: Int)
  NoAccountRow
}

/// Deletes the account's character with the id, which the statement names the account for too,
/// after the character's row lock (lock_character_for_delete.sql, so a join of the character and a
/// mail to it that are in flight end first; no row ends the delete before it changes anything),
/// the row locks of its custom chat channels
/// (lock_character_chat_channels.sql): the delete removes member rows, and the table's trigger
/// that keeps a channel whole must decide on rows no leave, kick, pass or join is changing,
/// and the row locks of its guild and circles (lock_guild_of_character.sql). Each and its rank
/// are read after those locks (find_guild_of_character.sql): one who leads any of them is not
/// deleted, another member's rows go with the character. Then the auctions it sells or leads
/// (`delete_auctions`), then the row locks of the mail to and from it
/// (lock_character_mail.sql), and the mail that ends with it (delete_character_mail.sql): mail that
/// holds the goods of a sender who exists stays, unless it never runs out, and the sender's next
/// listing brings it home.
/// `Error(Nil)` when the database is away.
fn delete_character(
  pool pool: Pool,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
) -> Result(DeleteAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  use answers <- result.map(
    unit_of_work.query(fn() {
      unit_of_work.in_transaction(pool, fn(connection) {
        use held <- result.try(sql.lock_character_for_delete(
          connection,
          character_id,
          account_id,
        ))
        use <- bool.guard(
          held.rows == [],
          Ok(unit_of_work.one(NoSuchCharacter)),
        )
        use _ <- result.try(sql.lock_character_chat_channels(
          connection,
          character_id,
          account_id,
        ))
        use _ <- result.try(sql.lock_guild_of_character(
          connection,
          character_id,
          account_id,
        ))
        use guild <- result.try(sql.find_guild_of_character(
          connection,
          character_id,
          account_id,
        ))
        let led =
          list.count(guild.rows, fn(row) {
            row.rank_index == guild_change.leader_rank
          })
        case led {
          0 -> {
            use _ <- result.try(delete_auctions(connection, character_id))
            use _ <- result.try(sql.lock_character_mail(
              connection,
              character_id,
            ))
            use _ <- result.try(sql.delete_character_mail(
              connection,
              character_id,
            ))
            use deleted <- result.try(sql.delete_character(
              connection,
              character_id,
              account_id,
            ))
            case deleted.rows, guild.rows {
              [], _ -> Ok(unit_of_work.one(NoSuchCharacter))
              [_], [] -> Ok(unit_of_work.one(CharacterDeleted))
              [_], rows ->
                Ok(
                  unit_of_work.one(
                    CharacterDeletedFromGuilds(
                      guild_ids: list.map(rows, fn(row) {
                        store.GuildId(row.guild_id)
                      }),
                    ),
                  ),
                )
              _, _ -> panic as "a character id is unique"
            }
          }
          _ -> Ok(unit_of_work.one(GuildLeaderRefused(led:)))
        }
      })
    }),
  )
  case answers {
    [answer] -> answer
    _ -> panic as "a delete gives one answer"
  }
}

/// What a deletion does to the auctions the character sells or leads, with their rows locked
/// first: it leads none any more, and one left with no seller and no leader goes with its item.
/// One that a leader bids on runs on (the foreign key empties its seller).
fn delete_auctions(
  connection: pog.Connection,
  character_id: Int,
) -> Result(Nil, pog.QueryError) {
  use held <- result.try(sql.lock_deleted_character_auctions(
    connection,
    character_id,
  ))
  use _ <- result.try(sql.clear_deleted_bidder(connection, character_id))
  sql.delete_abandoned_auctions(
    connection,
    character_id,
    list.map(held.rows, fn(row) { row.auction_id }),
  )
  |> result.replace(Nil)
}

/// Gives the account's marked character the name and clears the mark in one
/// update. The name's unique index refusing the row is `NewNameTaken` and its
/// rule-0 check refusing it is `NewNameBreaksRule`; `Error(Nil)` when the
/// database is away.
fn rename_character(
  pool pool: Pool,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  name name: String,
) -> Result(RenameAnswer, Nil) {
  let AccountId(account_id) = account_id
  let character_id = store.character_id_number(character_id)
  case
    unit_of_work.attempt(fn() {
      unit_of_work.in_transaction(pool, fn(connection) {
        sql.rename_character(connection, character_id, account_id, name)
      })
    })
  {
    Ok([row]) -> Ok(CharacterRenamed(name: row.name))
    Ok([]) -> Ok(store.NotRenamable)
    Ok(_) -> panic as "a character id is unique, so a rename changes at most one"
    Error(Unreachable) -> Error(Nil)
    Error(Refused(constraint:, ..)) if constraint == character_name_unique ->
      Ok(NewNameTaken)
    Error(Refused(constraint:, ..))
      if constraint == character_name_follows_rule_0
    -> Ok(NewNameBreaksRule)
    Error(Refused(error:, ..)) | Error(Unexpected(error:)) ->
      unit_of_work.exit_with(error)
  }
}
