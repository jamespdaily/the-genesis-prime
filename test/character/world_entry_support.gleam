//// What the world entry tests share: a character's entry through the rule
//// (`genesis_prime/character/world_entry`) on the tables given, with the effects it
//// decided and the player it keeps.

import character/quest/tutorial_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/character
import genesis_prime/character/character_settings.{
  type QuestRules, type Rules, QuestRules, Rules,
}
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/group/group
import genesis_prime/character/guild/guild_invite
import genesis_prime/character/item_store/store_catalog
import genesis_prime/character/quest/objective
import genesis_prime/character/vendor/vendor
import genesis_prime/character/world_entry
import genesis_prime/data/message/account_currency_list
import genesis_prime/data/message/account_entitlement_changed
import genesis_prime/data/message/account_entitlements
import genesis_prime/data/message/account_item_added
import genesis_prime/data/message/account_item_list
import genesis_prime/data/message/account_item_removed
import genesis_prime/data/message/account_operation_result
import genesis_prime/data/message/achievement_list
import genesis_prime/data/message/achievement_update
import genesis_prime/data/message/daily_login_update
import genesis_prime/data/message/friendship_list
import genesis_prime/data/message/housing_basics
import genesis_prime/data/message/housing_plots
import genesis_prime/data/message/housing_residences
import genesis_prime/data/message/item_added
import genesis_prime/data/message/owned_title_update
import genesis_prime/data/message/owned_titles
import genesis_prime/data/message/play_character.{PlayCharacter}
import genesis_prime/data/message/professions_list.{type ProfessionsList}
import genesis_prime/data/message/residence_privacy_level
import genesis_prime/data/message/taxi_nodes_unlocked
import genesis_prime/data/message/unit_create_plug.{type UnitCreatePlug}
import genesis_prime/data/table/id.{ClassId, Item2Id, RaceId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{type LoadedSpawns}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/game_settings
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now, ConnectionId, Now}
import genesis_prime/platform/store/store.{
  type Character, type HeldItem, type QuestRow, type UnsetItem, AccountId,
  Character, NameStands,
}
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/creature/creature_drop
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/item/loot_bag_content
import genesis_prime/shared/player/account_entitlement
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/tradeskill/harvest_yield
import genesis_prime/shared/unit/player_unit
import genesis_prime/unit/entry as unit_entry
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/start.{type Placement, type UnitStart}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import map/map_support
import shared/creature/spawn_support
import shared/player/zone_welcome_support
import shared/spell/server_proxy_support
import support/character_support
import support/character_tables
import support/connection_rule_support
import support/item_builder
import support/novice_tables
import support/place_support
import support/quest_plan_support
import support/unit_support
import unit/cast/class_resource_support
import unit/movement/pad_support
import unit/movement/projector_support

/// The system time every entry of the tests is made at, as a FILETIME.
pub const filetime = 133_900_000_000_000_000

/// The daily login row of an account with none, after an entry at `filetime`: the day is UTC day
/// 20,202 of the Unix epoch, counted as the account's first login day, none claimed
/// (`genesis_prime/character/daily_login`).
pub const daily_login_at_entry =
  store.HeldDailyLogin(
    login_days: 1,
    streak: 1,
    last_login_day: 20_202,
    claimed_through: 0,
  )

/// The Spell4Base of each alternate spell the class's abilities at the level name, in bag order:
/// the ability book holds them (GetAbilityBookSpell `0x1403bad30`), after the bag. Spell4.43468
/// (Quick Draw) names 76002 of base 52215 and Spell4.34718 (Charged Shot) names 34719 of base
/// 20685 in `spell4IdMechanicAlternateSpell`; no other class's level-1 spell names one. The
/// Spellslinger's SpellLevel 1012 (Spell4 34756, level 4) names 79171 of base 54909; its
/// level-6 Runes of Protection (SpellLevel 1144, Spell4 39092, base 23441) names 39327 of base
/// 23661 and its level-6 Vitality Burst (Spell4 39132, base 23479) names 39133 of base 23480
/// (`table_rows -- Spell4 39092 39327 39132 39133`), and its level-6 Runic Healing (Spell4
/// 38507, base 23012) names 52707 of base 34536, in bag order; the Spellslinger's other
/// rows through level 6 name none that is planned.
pub fn alternate_bases(class_id class_id: Int, level level: Int) -> List(Int) {
  case class_id, level >= 6, level >= 4 {
    7, True, _ -> [52_215, 20_685, 54_909, 23_661, 23_480, 34_536]
    7, False, True -> [52_215, 20_685, 54_909]
    7, False, False -> [52_215, 20_685]
    _, _, _ -> []
  }
}

/// What the quest rules read of the content load when it holds nothing.
/// The character's rule for the player `character` on `tables`: the account 7, the realm
/// "Test Realm" and no development commands.
pub fn character_rules(
  character character: character.State,
  tables tables: table_store.Tables,
) -> Rules {
  Rules(
    tables:,
    numbers: spawn_support.numbers,
    drops: creature_drop.none(),
    bag_contents: loot_bag_content.none(),
    store_catalog: store_catalog.none(),
    harvest: harvest_yield.none(),
    loadout: character.loadout,
    account_id: AccountId(7),
    quests: quest_rules(),
    realm_name: "Test Realm",
    realm_id: 1,
    connection: ConnectionId(1),
    dev_commands: False,
    given_entitlements: given_entitlements(),
    bind_places: dict.new(),
    beaconed_missions: set.new(),
    ending_by_ms: None,
  )
}

/// The entitlement counts a server of the client's own 2 character slots gives every account.
pub fn given_entitlements() -> dict.Dict(Int, Int) {
  account_entitlement.given(
    character_slots: game_settings.client_base_character_slots,
  )
}

pub fn quest_rules() -> QuestRules {
  QuestRules(
    reused_unit_objectives: set.new(),
    held_objectives: set.new(),
    arrival_objectives: set.new(),
    script_rows: objective.no_rows(),
    tutorial_chain: tutorial_support.none(),
    vendors: vendor.none(),
    creature_sets: creature_set.none(),
  )
}

/// The time every entry of the tests is made at.
pub fn now() -> Now {
  Now(monotonic_ms: 0, filetime:)
}

/// The time `ms` after the tests' entries: the monotonic clock and the system time advance together.
pub fn after(ms ms: Int) -> Now {
  let entry = now()
  Now(
    monotonic_ms: entry.monotonic_ms + ms,
    filetime: entry.filetime + ms * 10_000,
  )
}

/// The time a character the store saved at the moment of the tests' entries was saved, in Unix
/// milliseconds: the entry finds no time away, so no rest accrues.
pub fn saved_at_entry() -> Int {
  connection_rule_support.unix_ms_of_filetime(filetime:)
}

/// The store's answer to a play of a character that holds nothing: a test names over it
/// (`store.CharacterLoaded(..bare, ...)`) only the fields it is about.
pub fn character_loaded(character character: Character) -> store.WorldAnswer {
  store.CharacterLoaded(
    character:,
    session_epoch: character_support.epoch(1),
    saved_health: None,
    saved_experience: None,
    items: [],
    unset: [],
    quests: [],
    currencies: [],
    action_sets: limited_action_set.rows(saved: limited_action_set.none()),
    reputations: [],
    schematics: [],
    collected: [],
    taxi_nodes: [],
    reward_tracks: [],
    bind_point_id: 0,
    account_currencies: [],
    tradeskills: [],
    talent_picks: [],
    current_craft: None,
    hidden_centres: [],
    achievements: [],
    path_missions: [],
    path_rewards: [],
    titles: [],
    materials: [],
    daily_login: store.no_daily_login,
    generic_unlocks: [],
    wardrobe: store.no_wardrobe,
    account_items: [],
    account_entitlements: [],
    own_status: store.no_own_status,
    friendships: [],
    friend_cards: [],
    neighbours: [],
    residence: None,
    privacy: residence_privacy_level.Public,
    decor: [],
    rest_experience: 0,
    path_experience: character_support.no_path_experience,
    unlocked_paths: character_support.only_its_own_path(character:),
    path_changed_at: None,
    saved_at_unix_ms: saved_at_entry(),
    return_place: None,
    copy: None,
  )
}

/// What the store's answer to a play of the character leads to on these tables,
/// when it holds these items: the map is asked, or the play is refused.
pub fn loaded(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_holding(
    tables:,
    character:,
    items:,
    saved_experience: None,
    quests: [],
  )
}

/// The character once its play has judged what the saved state proves (`achievement_stands`):
/// the state a test starts from when it reads what an event owes.
pub fn judged(state state: character.State) -> character.State {
  character.State(..state, stands: character.StandsJudged)
}

/// What the store's answer to a play of the character leads to on these tables,
/// when it holds these items, saved experience (`None` for none) and quest rows.
pub fn loaded_holding(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
  saved_experience saved_experience: Option(Int),
  quests quests: List(QuestRow),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_seeing(
    tables:,
    character:,
    items:,
    saved_health: None,
    saved_experience:,
    quests:,
    visibility: dict.new(),
  )
}

/// What the store's answer to a play of the character leads to when the content
/// load holds these visibility prerequisites for the worlds (`Settings.visibility`).
pub fn loaded_seeing(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
  saved_health saved_health: Option(Int),
  saved_experience saved_experience: Option(Int),
  quests quests: List(QuestRow),
  visibility visibility: Dict(Int, List(Prerequisite)),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_answer(
    tables:,
    character:,
    items:,
    currencies: [],
    reputations: [],
    unset: [],
    saved_health:,
    saved_experience:,
    quests:,
    action_sets: limited_action_set.rows(saved: limited_action_set.none()),
    schematics: [],
    visibility:,
    spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
    reward_tracks: [],
    bind_point_id: 0,
    account_currencies: [],
    tradeskills: [],
    achievements: [],
    titles: [],
    materials: [],
    friendships: [],
  )
}

/// What the store's answer to a play of the character leads to when the account holds these
/// GenericUnlockEntry ids.
pub fn loaded_unlocking(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
  generic_unlocks generic_unlocks: List(Int),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_after_rest(
    own_status: store.no_own_status,
    neighbours: [],
    tables:,
    character:,
    items:,
    currencies: [],
    reputations: [],
    unset: [],
    saved_health: None,
    saved_experience: None,
    quests: [],
    action_sets: limited_action_set.rows(saved: limited_action_set.none()),
    schematics: [],
    visibility: dict.new(),
    spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
    reward_tracks: [],
    bind_point_id: 0,
    account_currencies: [],
    tradeskills: [],
    achievements: [],
    titles: [],
    materials: [],
    friendships: [],
    taxi_nodes: [],
    generic_unlocks:,
    account_items: [],
    account_entitlements: [],
    privacy: residence_privacy_level.Public,
    residence: None,
    decor: [],
    rest_experience: 0,
    path_experience: character_support.no_path_experience,
    path_rewards: [],
    saved_at_unix_ms: saved_at_entry(),
    now: now(),
    current_craft: None,
    talent_picks: [],
    hidden_centres: [],
    return_place: None,
    copy: None,
    collected: [],
  )
}

/// What the store's answer to a play of the character leads to when its saved quests are
/// these rows, the loaded world's stored spawns are these and the store holds these items
/// with no charges recorded.
pub fn loaded_with_spawns(
  tables tables: table_store.Tables,
  character character: Character,
  quests quests: List(QuestRow),
  spawns spawns: LoadedSpawns,
  unset unset: List(UnsetItem),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_answer(
    tables:,
    character:,
    items: [],
    currencies: [],
    reputations: [],
    unset:,
    saved_health: None,
    saved_experience: None,
    quests:,
    action_sets: limited_action_set.rows(saved: limited_action_set.none()),
    schematics: [],
    visibility: dict.new(),
    spawns:,
    reward_tracks: [],
    bind_point_id: 0,
    account_currencies: [],
    tradeskills: [],
    achievements: [],
    titles: [],
    materials: [],
    friendships: [],
  )
}

/// What the load of a character whose saved quests are these rows leads to when the loaded
/// world's stored spawns are these and the store holds these items with no charges recorded:
/// the effects the load asks, the effects of the join that follows the store's fill (none
/// when no item is unset, as the load joins at once and its own effects are the join's), and
/// the player the connection keeps once the map took it.
pub fn entry_with_spawns(
  tables tables: table_store.Tables,
  character character: Character,
  quests quests: List(QuestRow),
  spawns spawns: LoadedSpawns,
  unset unset: List(UnsetItem),
) -> #(List(world_entry.Effect), List(world_entry.Effect), unit_state.State) {
  let #(load_effects, join_effects, _, entered) =
    entry_with_spawns_played(tables:, character:, quests:, spawns:, unset:)
  #(load_effects, join_effects, entered)
}

/// `entry_with_spawns` with the character the entry builds beside the unit.
pub fn entry_with_spawns_played(
  tables tables: table_store.Tables,
  character character: Character,
  quests quests: List(QuestRow),
  spawns spawns: LoadedSpawns,
  unset unset: List(UnsetItem),
) -> #(
  List(world_entry.Effect),
  List(world_entry.Effect),
  character.State,
  unit_state.State,
) {
  let #(_, loaded) =
    loaded_with_spawns(tables:, character:, quests:, spawns:, unset:)
  let #(load_effects, joining, join_effects) = case loaded {
    world_entry.Join(state:, effects:) -> #(effects, state, [])
    world_entry.Fill(state: filling, effects:) -> {
      let assert Ok(world_entry.Join(state:, effects: after_fill)) =
        answered(
          state: filling,
          answer: store.ChargesFilled(answer: store.ItemsSaved),
          tables:,
        )
        as "the fill's answer goes on to the join"
      #(effects, state, after_fill)
    }
    world_entry.Refused(..) | world_entry.Fault(..) ->
      panic as "the store holds the character and its place"
  }
  let Played(character: played, unit: entered, ..) =
    played_in(joined_state(
      state: joining,
      tables:,
      character:,
      place: join_place(),
      now: now(),
    ))
  #(load_effects, join_effects, played, entered)
}

/// What the store's answer to a play of the character leads to when the store holds
/// the items `held` with their charges and the items `unset` with none recorded.
pub fn loaded_with_unset(
  tables tables: table_store.Tables,
  character character: Character,
  held items: List(HeldItem),
  unset unset: List(UnsetItem),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_with_unset_and_schematics(
    tables:,
    character:,
    held: items,
    unset:,
    schematics: [],
  )
}

/// The player a play leaves when the store holds these collected spells for the character.
pub fn entry_collecting(
  tables tables: table_store.Tables,
  character character: Character,
  collected collected: List(store.CollectedSpell),
) -> Played {
  let loaded = loaded_collecting(tables:, character:, collected:)
  played_in(joined_after_the_load(tables:, character:, loaded:))
}

/// What the store's answer to a play of the character leads to when it holds these collected
/// spells.
pub fn loaded_collecting(
  tables tables: table_store.Tables,
  character character: Character,
  collected collected: List(store.CollectedSpell),
) -> world_entry.Loaded {
  let #(_, loaded) =
    loaded_after_pools(
      tables:,
      character:,
      neighbours: [],
      rest_experience: 0,
      path_experience: character_support.no_path_experience,
      path_rewards: [],
      taxi_nodes: [],
      account_items: [],
      account_currencies: [],
      account_entitlements: [],
      own_status: store.no_own_status,
      saved_at_unix_ms: saved_at_entry(),
      now: now(),
      collected:,
    )
  loaded
}

/// What the store's answer to a play of the character leads to when its stored recipes are
/// these TradeskillSchematic2 ids.
pub fn loaded_with_schematics(
  tables tables: table_store.Tables,
  character character: Character,
  schematics schematics: List(Int),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_with_unset_and_schematics(
    tables:,
    character:,
    held: novice_items(character:),
    unset: [],
    schematics:,
  )
}

/// What the store's answer to a play of the character leads to when the store holds these
/// quest rows and tradeskills for it and the items `unset` with no charges recorded (the
/// charges path, which asks the store to fill them first).
pub fn loaded_with_tradeskills(
  tables tables: table_store.Tables,
  character character: Character,
  unset unset: List(UnsetItem),
  quests quests: List(QuestRow),
  tradeskills tradeskills: List(store.HeldTradeskill),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_with_unset_schematics_and_tradeskills(
    tables:,
    character:,
    held: novice_items(character:),
    unset:,
    quests:,
    schematics: [],
    tradeskills:,
    achievements: [],
    titles: [],
    materials: [],
    friendships: [],
  )
}

/// What the store's answer to a play of the character leads to when the store holds the items
/// `held` with their charges, the items `unset` with none recorded (the charges path, which asks
/// the store to fill them first) and these stored TradeskillSchematic2 ids.
pub fn loaded_with_unset_and_schematics(
  tables tables: table_store.Tables,
  character character: Character,
  held items: List(HeldItem),
  unset unset: List(UnsetItem),
  schematics schematics: List(Int),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_with_unset_schematics_and_tradeskills(
    tables:,
    character:,
    held: items,
    unset:,
    quests: [],
    schematics:,
    tradeskills: [],
    achievements: [],
    titles: [],
    materials: [],
    friendships: [],
  )
}

/// The store's answer to a play of the character when it holds these items (`held` with their
/// charges, `unset` with none recorded), quest rows, recipes and tradeskills, and nothing else.
fn loaded_with_unset_schematics_and_tradeskills(
  tables tables: table_store.Tables,
  character character: Character,
  held items: List(HeldItem),
  unset unset: List(UnsetItem),
  quests quests: List(QuestRow),
  schematics schematics: List(Int),
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  titles titles: List(store.HeldTitle),
  materials materials: List(store.HeldMaterial),
  friendships friendships: List(store.HeldFriendship),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_answer(
    tables:,
    character:,
    items:,
    currencies: [],
    reputations: [],
    unset:,
    saved_health: None,
    saved_experience: None,
    quests:,
    action_sets: limited_action_set.rows(saved: limited_action_set.none()),
    schematics:,
    visibility: dict.new(),
    spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
    reward_tracks: [],
    bind_point_id: 0,
    account_currencies: [],
    tradeskills:,
    achievements:,
    titles:,
    materials:,
    friendships:,
  )
}

/// What the store's answer to a play of the character leads to when the store holds
/// these action slot rows for it and these items with no charges recorded.
pub fn loaded_with_action_sets(
  tables tables: table_store.Tables,
  character character: Character,
  action_sets action_sets: store.ActionSets,
  unset unset: List(UnsetItem),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_answer(
    tables:,
    character:,
    items: novice_items(character:),
    currencies: [],
    reputations: [],
    unset:,
    saved_health: None,
    saved_experience: None,
    quests: [],
    action_sets:,
    schematics: [],
    visibility: dict.new(),
    spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
    reward_tracks: [],
    bind_point_id: 0,
    account_currencies: [],
    tradeskills: [],
    achievements: [],
    titles: [],
    materials: [],
    friendships: [],
  )
}

/// The entry state after the client asks account 7 to play character 42: the load is asked and
/// waits for the store's answer.
fn asked_to_play() -> world_entry.State {
  let #(state, _asks) =
    world_entry.take(
      account_id: AccountId(7),
      request: PlayCharacter(character_id: 42),
      now_unix_ms: connection_rule_support.unix_ms_of_filetime(filetime:),
    )
  state
}

fn loaded_answer(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
  currencies currencies: List(store.HeldCurrency),
  reputations reputations: List(store.HeldReputation),
  unset unset: List(UnsetItem),
  saved_health saved_health: Option(Int),
  saved_experience saved_experience: Option(Int),
  quests quests: List(QuestRow),
  action_sets action_sets: store.ActionSets,
  schematics schematics: List(Int),
  visibility visibility: Dict(Int, List(Prerequisite)),
  spawns spawns: LoadedSpawns,
  reward_tracks reward_tracks: List(store.HeldRewardTrack),
  bind_point_id bind_point_id: Int,
  account_currencies account_currencies: List(store.HeldAccountCurrency),
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  titles titles: List(store.HeldTitle),
  materials materials: List(store.HeldMaterial),
  friendships friendships: List(store.HeldFriendship),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_after_rest(
    own_status: store.no_own_status,
    neighbours: [],
    tables:,
    character:,
    items:,
    currencies:,
    reputations:,
    unset:,
    saved_health:,
    saved_experience:,
    quests:,
    action_sets:,
    schematics:,
    visibility:,
    spawns:,
    reward_tracks:,
    bind_point_id:,
    account_currencies:,
    tradeskills:,
    achievements:,
    titles:,
    materials:,
    friendships:,
    taxi_nodes: [],
    generic_unlocks: [],
    account_items: [],
    account_entitlements: [],
    privacy: residence_privacy_level.Public,
    residence: None,
    decor: [],
    rest_experience: 0,
    path_experience: character_support.no_path_experience,
    path_rewards: [],
    saved_at_unix_ms: saved_at_entry(),
    now: now(),
    current_craft: None,
    talent_picks: [],
    hidden_centres: [],
    return_place: None,
    copy: None,
    collected: [],
  )
}

/// `loaded_answer` for a store that holds this rested pool and these path experiences, saved at
/// `saved_at_unix_ms`, and an entry made at `now`.
fn loaded_after_rest(
  own_status own_status: store.OwnStatus,
  neighbours neighbours: List(store.HeldNeighbour),
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
  currencies currencies: List(store.HeldCurrency),
  reputations reputations: List(store.HeldReputation),
  unset unset: List(UnsetItem),
  saved_health saved_health: Option(Int),
  saved_experience saved_experience: Option(Int),
  quests quests: List(QuestRow),
  action_sets action_sets: store.ActionSets,
  schematics schematics: List(Int),
  visibility visibility: Dict(Int, List(Prerequisite)),
  spawns spawns: LoadedSpawns,
  reward_tracks reward_tracks: List(store.HeldRewardTrack),
  bind_point_id bind_point_id: Int,
  account_currencies account_currencies: List(store.HeldAccountCurrency),
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  titles titles: List(store.HeldTitle),
  materials materials: List(store.HeldMaterial),
  friendships friendships: List(store.HeldFriendship),
  taxi_nodes taxi_nodes: List(Int),
  generic_unlocks generic_unlocks: List(Int),
  account_items account_items: List(store.HeldAccountItem),
  account_entitlements account_entitlements: List(store.HeldAccountEntitlement),
  privacy privacy: residence_privacy_level.ResidencePrivacyLevel,
  residence residence: Option(store.HeldResidence),
  decor decor: List(store.HeldDecor),
  rest_experience rest_experience: Int,
  path_experience path_experience: store.PathExperience,
  path_rewards path_rewards: List(Int),
  saved_at_unix_ms saved_at_unix_ms: Int,
  now now: Now,
  current_craft current_craft: Option(store.CurrentCraft),
  talent_picks talent_picks: List(store.HeldTalent),
  hidden_centres hidden_centres: List(store.HiddenCentre),
  return_place return_place: Option(Place),
  copy copy: Option(Int),
  collected collected: List(store.CollectedSpell),
) -> #(world_entry.State, world_entry.Loaded) {
  let state = asked_to_play()
  let assert store.CharacterLoaded(..) as bare = character_loaded(character:)
  let assert Ok(loaded) =
    world_entry.loaded(
      state:,
      answer: store.CharacterLoaded(
        ..bare,
        saved_health:,
        saved_experience:,
        items:,
        quests:,
        currencies:,
        reputations:,
        unset:,
        action_sets:,
        schematics:,
        collected:,
        reward_tracks:,
        bind_point_id:,
        account_currencies:,
        tradeskills:,
        current_craft:,
        talent_picks:,
        hidden_centres:,
        achievements:,
        path_rewards:,
        titles:,
        materials:,
        friendships:,
        neighbours:,
        taxi_nodes:,
        generic_unlocks:,
        account_items:,
        account_entitlements:,
        own_status:,
        privacy:,
        residence:,
        decor:,
        rest_experience:,
        path_experience:,
        saved_at_unix_ms:,
        return_place:,
        copy:,
      ),
      connection: ConnectionId(1),
      tables:,
      visibility:,
      spawns:,
      invite_numbers: friend_invite.first_numbers(),
      next_group_watch: group.new().next_watch,
      next_guild_invite: guild_invite.first_number(),
      last_channel_entry: 0,
      origin: origin(),
      now:,
    )
    as "the store's answer is the one world entry asked for"
  #(state, loaded)
}

/// What a play of a character saved at its place in the map of the instance `copy` leads to,
/// with the place it left for the plots and the bind point the store holds.
pub fn loaded_saved_at(
  tables tables: table_store.Tables,
  character character: Character,
  residence residence: Option(store.HeldResidence),
  copy copy: Option(Int),
  return_place return_place: Option(Place),
  bind_point_id bind_point_id: Int,
) -> world_entry.Loaded {
  let #(_, loaded) =
    loaded_after_rest(
      own_status: store.no_own_status,
      neighbours: [],
      tables:,
      character:,
      items: novice_items(character:),
      currencies: [],
      reputations: [],
      unset: [],
      saved_health: None,
      saved_experience: None,
      quests: [],
      action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      schematics: [],
      visibility: dict.new(),
      spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
      reward_tracks: [],
      bind_point_id:,
      account_currencies: [],
      tradeskills: [],
      achievements: [],
      titles: [],
      materials: [],
      friendships: [],
      taxi_nodes: [],
      generic_unlocks: [],
      account_items: [],
      account_entitlements: [],
      privacy: residence_privacy_level.Public,
      residence:,
      decor: [],
      rest_experience: 0,
      path_experience: character_support.no_path_experience,
      path_rewards: [],
      saved_at_unix_ms: saved_at_entry(),
      now: now(),
      current_craft: None,
      talent_picks: [],
      hidden_centres: [],
      return_place:,
      copy:,
      collected: [],
    )
  loaded
}

/// The join a fill asked for leads to once the store answers the fill `ItemsSaved`.
pub fn filled(
  state state: world_entry.State,
  tables tables: table_store.Tables,
) -> world_entry.State {
  let assert Ok(world_entry.Join(state:, ..)) =
    answered(
      state:,
      answer: store.ChargesFilled(answer: store.ItemsSaved),
      tables:,
    )
    as "the saved fill leads to the join"
  state
}

/// What the rule makes of the store's answer `answer` in the state `state`.
pub fn answered(
  state state: world_entry.State,
  answer answer: store.WorldAnswer,
  tables tables: table_store.Tables,
) -> Result(world_entry.Loaded, Nil) {
  world_entry.loaded(
    state:,
    answer:,
    connection: ConnectionId(1),
    tables:,
    visibility: dict.new(),
    spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
    invite_numbers: friend_invite.first_numbers(),
    next_group_watch: group.new().next_watch,
    next_guild_invite: guild_invite.first_number(),
    last_channel_entry: 0,
    origin: origin(),
    now: now(),
  )
}

/// The items a character of a created class and faction holds after its create:
/// the Novice set of its CharacterCreation row at location 0, each in the bag
/// index of its slot, with the guids 1 to 7 in bag order. A character of any
/// other class or faction holds none.
pub fn novice_items(character character: Character) -> List(HeldItem) {
  case
    novice_tables.set_of(
      class_id: character.class_id.value,
      faction_id: character.faction_id,
    )
  {
    Ok(set) ->
      list.index_map(novice_tables.equipped_of(set:), fn(pair, index) {
        item_builder.made(
          item_guid: index + 1,
          item2_id: Item2Id(pair.0),
          stack: store.NewStack(
            location: 0,
            bag_index: pair.1,
            stack_count: 1,
            words: store.plain_words,
          ),
        )
      })
    Error(Nil) -> []
  }
}

/// The frames of the entry of a Dominion character of the class and level on the committed
/// rows, and the player the connection keeps.
pub fn entering(
  class_id class_id: Int,
  level level: Int,
) -> #(List(Frame), unit_state.State) {
  let #(frames, _, entered) = entering_played(class_id:, level:)
  #(frames, entered)
}

/// `entering` with the character the entry builds beside the unit.
pub fn entering_played(
  class_id class_id: Int,
  level level: Int,
) -> #(List(Frame), character.State, unit_state.State) {
  let #(effects, played, entered) =
    entry_at_played(
      tables: character_tables.shared(),
      character: character(class: class_id, faction: 166, level:),
      items: novice_items(character: character(
        class: class_id,
        faction: 166,
        level:,
      )),
      quests: [],
      now: now(),
    )
  #(frames_of(effects:), played, entered)
}

/// The frames of the Holocrypt's join for a Dominion character of the class that entered at
/// `entered_at` and rose to `risen_to` in the session: the rejoin takes the level the
/// session holds (`experience.gained` keeps it in `Entered`).
pub fn rejoining(
  class_id class_id: Int,
  entered_at entered_at: Int,
  risen_to risen_to: Int,
) -> List(Frame) {
  let #(_, played, entered) = entering_played(class_id:, level: entered_at)
  rejoining_from(
    character: character.State(
      ..played,
      loaded: Character(..played.loaded, level: risen_to),
    ),
    entered:,
  )
}

/// The frames of the Holocrypt's join of this player on the committed rows: what it keeps of
/// the stay it leaves is sent again.
pub fn rejoining_from(
  character character: character.State,
  entered entered: unit_state.State,
) -> List(Frame) {
  frames_of(effects: rejoining_effects(character:, entered:))
}

/// The effects of the Holocrypt's join of this player on the committed rows, in order.
pub fn rejoining_effects(
  character character: character.State,
  entered entered: unit_state.State,
) -> List(world_entry.Effect) {
  let #(_, _, effects) = rejoined(character:, entered:)
  effects
}

/// The player the Holocrypt's join of this player on the committed rows builds, and its
/// effects, in order.
pub fn rejoined(
  character played: character.State,
  entered entered: unit_state.State,
) -> #(character.State, unit_state.State, List(world_entry.Effect)) {
  rejoined_at(character: played, entered:, landing: landing_place())
}

/// What the rule makes of the map's answer to the Holocrypt's join of this player on the
/// committed rows.
pub fn rejoined_answer(
  character played: character.State,
  entered entered: unit_state.State,
) -> world_entry.Joined {
  rejoined_answer_at(character: played, entered:, landing: landing_place())
}

/// What the rule makes of the map's answer to a move of this player on the committed rows to
/// `landing`: the join a rejoin asks for, answered by the map as at a play.
pub fn rejoined_answer_at(
  character played: character.State,
  entered entered: unit_state.State,
  landing landing: Place,
) -> world_entry.Joined {
  let tables = character_tables.shared()
  let character = played.loaded
  let #(state, _) = rejoin_asked(character: played, entered:, landing:)
  joined_state_at(
    state:,
    tables:,
    character:,
    place: landing,
    now: now(),
    address: 2,
  )
}

/// What a move of this player on the committed rows to `landing` asks: the join's state and its
/// effects, the map of `landing`'s world and residence among them.
pub fn rejoin_asked(
  character played: character.State,
  entered entered: unit_state.State,
  landing landing: Place,
) -> #(world_entry.State, List(world_entry.Effect)) {
  let assert Ok(asked) =
    world_entry.rejoining(
      character: played,
      moving: movement.is_moving(state: entered.movement),
      place: landing,
      health: None,
      told: None,
      connection: ConnectionId(1),
      tables: character_tables.shared(),
      visibility: dict.new(),
      origin: origin(),
    )
    as "the character entered this world once, so the tables hold the rows its unit starts from"
  asked
}

/// The maps a move of this player on the committed rows to `landing` asks to take it.
pub fn rejoin_maps(
  character played: character.State,
  entered entered: unit_state.State,
  landing landing: Place,
) -> List(MapId) {
  let #(_, effects) = rejoin_asked(character: played, entered:, landing:)
  list.filter_map(effects, fn(effect) {
    case effect {
      world_entry.AskMap(map:, ..) -> Ok(map)
      _ -> Error(Nil)
    }
  })
}

/// The player and the effects of a move of this player on the committed rows to `landing`.
pub fn rejoined_at(
  character played: character.State,
  entered entered: unit_state.State,
  landing landing: Place,
) -> #(character.State, unit_state.State, List(world_entry.Effect)) {
  let Played(character: played, unit: entered, effects:, ..) =
    played_in(rejoined_answer_at(character: played, entered:, landing:))
  #(played, entered, effects)
}

/// The place of WorldLocation2 row 17419, in World 1229 (the Skyplot), as the client's rows
/// give it.
pub fn skyplot_place() -> Place {
  quest_plan_support.place_of(location_id: 17_419)
}

/// The place the tests' Holocrypt move lands at: in World 426, with WorldZone 648, which the
/// other entry tests move to.
pub fn landing_place() -> Place {
  place_support.at(
    world_id: 426,
    world_zone_id: 648,
    x: 4098.16015625,
    y: -665.9780883789062,
    z: -5165.10009765625,
  )
}

/// What the store's answer to a play of a character saved at `place` that the store holds this
/// residence for (`None` for none) leads to: the map is asked, or the play is refused.
pub fn loaded_residing(
  tables tables: table_store.Tables,
  character saved: Character,
  place place: Place,
  residence residence: Option(store.HeldResidence),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_with_decor(
    tables:,
    character: saved,
    place:,
    residence:,
    decor: [],
    privacy: residence_privacy_level.Public,
  )
}

/// `loaded_residing` with the crate decor the store holds for the residence.
fn loaded_with_decor(
  tables tables: table_store.Tables,
  character saved: Character,
  place place: Place,
  residence residence: Option(store.HeldResidence),
  decor decor: List(store.HeldDecor),
  privacy privacy: residence_privacy_level.ResidencePrivacyLevel,
) -> #(world_entry.State, world_entry.Loaded) {
  let character = Character(..saved, place: Some(place))
  loaded_after_rest(
    own_status: store.no_own_status,
    neighbours: [],
    tables:,
    character:,
    items: novice_items(character:),
    currencies: [],
    reputations: [],
    unset: [],
    saved_health: None,
    saved_experience: None,
    quests: [],
    action_sets: limited_action_set.rows(saved: limited_action_set.none()),
    schematics: [],
    visibility: dict.new(),
    spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
    reward_tracks: [],
    bind_point_id: 0,
    account_currencies: [],
    tradeskills: [],
    achievements: [],
    titles: [],
    materials: [],
    friendships: [],
    taxi_nodes: [],
    generic_unlocks: [],
    account_items: [],
    account_entitlements: [],
    privacy:,
    residence:,
    decor:,
    rest_experience: 0,
    path_experience: character_support.no_path_experience,
    path_rewards: [],
    saved_at_unix_ms: saved_at_entry(),
    now: now(),
    current_craft: None,
    talent_picks: [],
    hidden_centres: [],
    return_place: None,
    copy: None,
    collected: [],
  )
}

/// The play of a character saved at `place` that the store holds this residence for (`None` for
/// none), on a server whose realm is `realm_id`: the entry's effects, in order, the character
/// the entry builds and the unit it starts.
pub fn entry_residing(
  tables tables: table_store.Tables,
  character saved: Character,
  place place: Place,
  residence residence: Option(store.HeldResidence),
  realm_id realm_id: Int,
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_holding_decor(
    tables:,
    character: saved,
    place:,
    residence:,
    decor: [],
    realm_id:,
  )
}

/// The play of a character the store holds these neighbours for: the entry's effects, in
/// order, the character the entry builds and the unit it starts.
pub fn entry_with_neighbours(
  tables tables: table_store.Tables,
  character character: Character,
  neighbours neighbours: List(store.HeldNeighbour),
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  let #(_, loaded) =
    loaded_after_pools(
      tables:,
      character:,
      neighbours:,
      rest_experience: 0,
      path_experience: character_support.no_path_experience,
      path_rewards: [],
      taxi_nodes: [],
      account_items: [],
      account_currencies: [],
      account_entitlements: [],
      own_status: store.no_own_status,
      saved_at_unix_ms: saved_at_entry(),
      now: now(),
      collected: [],
    )
  let Played(character: played, unit:, effects:, ..) =
    played_in(joined_after_the_load(tables:, character:, loaded:))
  #(effects, played, unit)
}

/// `entry_residing` with the crate decor the store holds for the residence.
pub fn entry_holding_decor(
  tables tables: table_store.Tables,
  character saved: Character,
  place place: Place,
  residence residence: Option(store.HeldResidence),
  decor decor: List(store.HeldDecor),
  realm_id realm_id: Int,
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_of_a_home(
    tables:,
    character: saved,
    place:,
    residence:,
    decor:,
    privacy: residence_privacy_level.Public,
    realm_id:,
  )
}

/// `entry_holding_decor` with who the store says may enter the residence.
pub fn entry_of_a_home(
  tables tables: table_store.Tables,
  character saved: Character,
  place place: Place,
  residence residence: Option(store.HeldResidence),
  decor decor: List(store.HeldDecor),
  privacy privacy: residence_privacy_level.ResidencePrivacyLevel,
  realm_id realm_id: Int,
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  let character = Character(..saved, place: Some(place))
  let #(_, loaded) =
    loaded_with_decor(tables:, character:, place:, residence:, decor:, privacy:)
  let Played(character: played, unit:, effects:, ..) =
    played_in(joined_after_the_load_in_realm(
      tables:,
      character:,
      loaded:,
      place:,
      realm_id:,
    ))
  #(effects, played, unit)
}

/// The play of a character the store holds this grid craft, these recipes and these centres of
/// hidden variants for: the entry's effects, in order, the character the entry builds and the unit
/// it starts (a rejoin of the stay takes both).
pub fn entry_holding_a_craft(
  tables tables: table_store.Tables,
  character character: Character,
  current_craft current_craft: Option(store.CurrentCraft),
  schematics schematics: List(Int),
  hidden_centres hidden_centres: List(store.HiddenCentre),
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_holding_state(
    tables:,
    character:,
    current_craft:,
    schematics:,
    hidden_centres:,
    // The recipes of the crafts tested are of tradeskill 16, and a character that holds one
    // holds that tradeskill, so the play sends its profession list.
    tradeskills: [
      store.HeldTradeskill(tradeskill_id: 16, experience: 0, active: True),
    ],
    achievements: [],
    talent_picks: [],
  )
}

/// A play of a character that holds these tradeskills, achievements and talent picks, and the
/// character and unit it enters with.
pub fn entry_holding_talents(
  tables tables: table_store.Tables,
  character character: Character,
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  talent_picks talent_picks: List(store.HeldTalent),
  current_craft current_craft: Option(store.CurrentCraft),
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_holding_state(
    tables:,
    character:,
    current_craft:,
    schematics: [],
    hidden_centres: [],
    tradeskills:,
    achievements:,
    talent_picks:,
  )
}

/// A play of a character that holds these, and the character and unit it enters with.
fn entry_holding_state(
  tables tables: table_store.Tables,
  character character: Character,
  current_craft current_craft: Option(store.CurrentCraft),
  schematics schematics: List(Int),
  hidden_centres hidden_centres: List(store.HiddenCentre),
  tradeskills tradeskills: List(store.HeldTradeskill),
  achievements achievements: List(store.HeldAchievement),
  talent_picks talent_picks: List(store.HeldTalent),
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  let #(_, loaded) =
    loaded_after_rest(
      own_status: store.no_own_status,
      neighbours: [],
      tables:,
      character:,
      items: novice_items(character:),
      currencies: [],
      reputations: [],
      unset: [],
      saved_health: None,
      saved_experience: None,
      quests: [],
      action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      schematics:,
      visibility: dict.new(),
      spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
      reward_tracks: [],
      bind_point_id: 0,
      account_currencies: [],
      tradeskills:,
      achievements:,
      titles: [],
      materials: [],
      friendships: [],
      taxi_nodes: [],
      generic_unlocks: [],
      account_items: [],
      account_entitlements: [],
      privacy: residence_privacy_level.Public,
      residence: None,
      decor: [],
      rest_experience: 0,
      path_experience: character_support.no_path_experience,
      path_rewards: [],
      saved_at_unix_ms: saved_at_entry(),
      now: now(),
      current_craft:,
      talent_picks:,
      hidden_centres:,
      return_place: None,
      copy: None,
      collected: [],
    )
  let Played(character: played, unit:, effects:, ..) =
    played_in(joined_after_the_load_in_realm(
      tables:,
      character:,
      loaded:,
      place: join_place(),
      realm_id: 1,
    ))
  #(effects, played, unit)
}

/// `entry` with the character the entry builds beside the unit.
pub fn entry_played(
  tables tables: table_store.Tables,
  character character: Character,
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_holding_played(tables:, character:, items: novice_items(character:))
}

/// The player that a play leaves when the store holds these path experiences and the items of
/// these PathReward rows already given.
pub fn entry_rewarded(
  tables tables: table_store.Tables,
  character character: Character,
  path_experience path_experience: store.PathExperience,
  path_rewards path_rewards: List(Int),
) -> Played {
  let #(_, loaded) =
    loaded_after_pools(
      tables:,
      character:,
      neighbours: [],
      rest_experience: 0,
      path_experience:,
      path_rewards:,
      taxi_nodes: [],
      account_items: [],
      account_currencies: [],
      account_entitlements: [],
      own_status: store.no_own_status,
      saved_at_unix_ms: saved_at_entry(),
      now: now(),
      collected: [],
    )
  played_in(joined_after_the_load(tables:, character:, loaded:))
}

/// What a character's entry decides on these tables, with the Novice set its
/// create stored: its effects, in order, and the player the connection keeps.
pub fn entry(
  tables tables: table_store.Tables,
  character character: Character,
) -> #(List(world_entry.Effect), unit_state.State) {
  entry_holding(tables:, character:, items: novice_items(character:))
}

/// What a character's entry decides on these tables when the store holds these
/// items for it: its effects, in order, and the player the connection keeps.
pub fn entry_holding(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
) -> #(List(world_entry.Effect), unit_state.State) {
  entry_at(
    tables:,
    character:,
    items:,
    quests: [],
    currencies: [],
    reputations: [],
    now: now(),
  )
}

/// `entry_holding` with the character the entry builds beside the unit.
pub fn entry_holding_played(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_at_played(tables:, character:, items:, quests: [], now: now())
}

/// What a character's entry decides on these tables when the store holds these
/// items, quest rows, currency amounts and standings for it and the entry is made at `now`: its
/// effects, in order, and the player the connection keeps.
pub fn entry_at(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
  quests quests: List(QuestRow),
  currencies currencies: List(store.HeldCurrency),
  reputations reputations: List(store.HeldReputation),
  now now: Now,
) -> #(List(world_entry.Effect), unit_state.State) {
  let Played(unit: entered, effects:, ..) =
    played_in(answered_holding(
      tables:,
      character:,
      items:,
      quests:,
      currencies:,
      reputations:,
      reward_tracks: [],
      bind_point_id: 0,
      account_currencies: [],
      now:,
    ))
  #(effects, entered)
}

/// `entry_at` for a character the store holds these reward track rows for.
pub fn entry_with_reward_tracks(
  tables tables: table_store.Tables,
  character character: Character,
  reward_tracks reward_tracks: List(store.HeldRewardTrack),
) -> List(world_entry.Effect) {
  let #(joined, before_the_map) =
    answered_holding_warned(
      tables:,
      character:,
      items: novice_items(character:),
      quests: [],
      currencies: [],
      reputations: [],
      reward_tracks:,
      bind_point_id: 0,
      account_currencies: [],
      now: now(),
    )
  let Played(effects:, ..) = played_in(joined)
  list.append(before_the_map, effects)
}

/// The character the play builds for a character the store holds these reward track rows
/// for: the state the entry keeps, with the rows the entry kept.
pub fn entry_with_reward_tracks_played(
  tables tables: table_store.Tables,
  character character: Character,
  reward_tracks reward_tracks: List(store.HeldRewardTrack),
) -> character.State {
  let #(joined, _) =
    answered_holding_warned(
      tables:,
      character:,
      items: novice_items(character:),
      quests: [],
      currencies: [],
      reputations: [],
      reward_tracks:,
      bind_point_id: 0,
      account_currencies: [],
      now: now(),
    )
  let Played(character: played, ..) = played_in(joined)
  played
}

/// The play of a character the store holds these tradeskills and these TradeskillSchematic2 ids
/// for: the entry's effects, in order, and the character the entry builds.
pub fn entry_with_tradeskills(
  tables tables: table_store.Tables,
  character character: Character,
  tradeskills tradeskills: List(store.HeldTradeskill),
  schematics schematics: List(Int),
) -> #(List(world_entry.Effect), character.State) {
  let #(effects, played, _) =
    entry_with_stored_rows(
      tables:,
      character:,
      tradeskills:,
      schematics:,
      achievements: [],
      titles: [],
      materials: [],
      friendships: [],
      realm_id: 1,
    )
  #(effects, played)
}

/// The play of a character the store holds these achievement rows for: the entry's effects, in
/// order, the character the entry builds and the unit it starts (a rejoin of the stay takes both).
pub fn entry_with_achievements(
  tables tables: table_store.Tables,
  character character: Character,
  achievements achievements: List(store.HeldAchievement),
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_with_stored_rows(
    tables:,
    character:,
    tradeskills: [],
    schematics: [],
    achievements:,
    titles: [],
    materials: [],
    friendships: [],
    realm_id: 1,
  )
}

/// The play of a character the store holds these title rows for: the entry's effects, in order,
/// the character the entry builds and the unit it starts (a rejoin of the stay takes both).
pub fn entry_with_titles(
  tables tables: table_store.Tables,
  character character: Character,
  titles titles: List(store.HeldTitle),
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_with_achievements_and_titles(
    tables:,
    character:,
    achievements: [],
    titles:,
  )
}

/// The play of a character the store holds these achievement rows and these title rows for: the
/// entry's effects, in order, the character the entry builds and the unit it starts.
pub fn entry_with_achievements_and_titles(
  tables tables: table_store.Tables,
  character character: Character,
  achievements achievements: List(store.HeldAchievement),
  titles titles: List(store.HeldTitle),
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_with_stored_rows(
    tables:,
    character:,
    tradeskills: [],
    schematics: [],
    achievements:,
    titles:,
    materials: [],
    friendships: [],
    realm_id: 1,
  )
}

/// The play of a character the store holds these supply satchel rows for: the entry's effects, in
/// order, the character the entry builds and the unit it starts.
pub fn entry_with_materials(
  tables tables: table_store.Tables,
  character character: Character,
  materials materials: List(store.HeldMaterial),
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_with_stored_rows(
    tables:,
    character:,
    tradeskills: [],
    schematics: [],
    achievements: [],
    titles: [],
    materials:,
    friendships: [],
    realm_id: 1,
  )
}

/// Two entries as the store gives them, the friendship id ascending: an ignored character with no
/// note and a rival with one.
pub fn held_friendships() -> List(store.HeldFriendship) {
  [
    store.HeldFriendship(
      friendship_id: 281_474_976_710_657,
      other_character_id: 1234,
      friendship_type: 1,
      note: "",
    ),
    store.HeldFriendship(
      friendship_id: 281_474_976_710_659,
      other_character_id: 77,
      friendship_type: 3,
      note: "Rival",
    ),
  ]
}

/// The play of a character the store holds these ignore and rival entries for, on a server whose
/// realm is `realm_id`: the entry's effects, in order, the character the entry builds and the
/// unit it starts.
pub fn entry_with_friendships(
  tables tables: table_store.Tables,
  character character: Character,
  friendships friendships: List(store.HeldFriendship),
  realm_id realm_id: Int,
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_with_stored_rows(
    tables:,
    character:,
    tradeskills: [],
    schematics: [],
    achievements: [],
    titles: [],
    materials: [],
    friendships:,
    realm_id:,
  )
}

/// The play of a character the store holds the novice items and these tradeskills, recipes,
/// achievement rows and ignore and rival entries for, on a server whose realm is `realm_id`: the
/// entry's effects, in order, the character the entry builds and the unit it starts.
fn entry_with_stored_rows(
  tables tables: table_store.Tables,
  character character: Character,
  tradeskills tradeskills: List(store.HeldTradeskill),
  schematics schematics: List(Int),
  achievements achievements: List(store.HeldAchievement),
  titles titles: List(store.HeldTitle),
  materials materials: List(store.HeldMaterial),
  friendships friendships: List(store.HeldFriendship),
  realm_id realm_id: Int,
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  let #(_, loaded) =
    loaded_with_unset_schematics_and_tradeskills(
      tables:,
      character:,
      held: novice_items(character:),
      unset: [],
      quests: [],
      schematics:,
      tradeskills:,
      achievements:,
      titles:,
      materials:,
      friendships:,
    )
  let Played(character: played, unit:, effects:, ..) =
    played_in(joined_after_the_load_in_realm(
      tables:,
      character:,
      loaded:,
      place: join_place(),
      realm_id:,
    ))
  #(effects, played, unit)
}

/// The play that follows the store's own answer to a load of the character (the rows a real
/// store gave, not rows a test built): the entry's effects, in order, and the character the
/// entry builds.
pub fn entry_after_the_stored_load(
  tables tables: table_store.Tables,
  answer answer: store.WorldAnswer,
) -> #(List(world_entry.Effect), character.State) {
  let assert store.CharacterLoaded(character:, ..) = answer
    as "the account's character loads"
  let state = asked_to_play()
  let assert Ok(loaded) = answered(state:, answer:, tables:)
    as "the store's answer is the one world entry asked for"
  let Played(character: played, effects:, ..) =
    played_in(joined_after_the_load(tables:, character:, loaded:))
  #(effects, played)
}

/// The play of a character the store holds this own status for: the entry's effects, in order,
/// the character the entry builds and its unit.
pub fn entry_with_status(
  tables tables: table_store.Tables,
  character character: Character,
  status status: store.OwnStatus,
) -> Played {
  let #(_, loaded) =
    loaded_after_pools(
      tables:,
      character:,
      neighbours: [],
      rest_experience: 0,
      path_experience: character_support.no_path_experience,
      path_rewards: [],
      taxi_nodes: [],
      account_items: [],
      account_currencies: [],
      account_entitlements: [],
      own_status: status,
      saved_at_unix_ms: saved_at_entry(),
      now: now(),
      collected: [],
    )
  played_in(joined_after_the_load(tables:, character:, loaded:))
}

/// `loaded_after_rest` for a character with its novice items and nothing else stored, holding
/// these neighbours, this rested pool, these path experiences, given PathReward rows and taxi
/// nodes, these inventory entries and currency totals of its account, and this own status.
fn loaded_after_pools(
  tables tables: table_store.Tables,
  character character: Character,
  neighbours neighbours: List(store.HeldNeighbour),
  rest_experience rest_experience: Int,
  path_experience path_experience: store.PathExperience,
  path_rewards path_rewards: List(Int),
  taxi_nodes taxi_nodes: List(Int),
  account_items account_items: List(store.HeldAccountItem),
  account_currencies account_currencies: List(store.HeldAccountCurrency),
  account_entitlements account_entitlements: List(store.HeldAccountEntitlement),
  own_status own_status: store.OwnStatus,
  saved_at_unix_ms saved_at_unix_ms: Int,
  now now: Now,
  collected collected: List(store.CollectedSpell),
) -> #(world_entry.State, world_entry.Loaded) {
  loaded_after_rest(
    own_status:,
    neighbours:,
    tables:,
    character:,
    items: novice_items(character:),
    currencies: [],
    reputations: [],
    unset: [],
    saved_health: None,
    saved_experience: None,
    quests: [],
    action_sets: limited_action_set.rows(saved: limited_action_set.none()),
    schematics: [],
    visibility: dict.new(),
    spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
    reward_tracks: [],
    bind_point_id: 0,
    account_currencies:,
    tradeskills: [],
    achievements: [],
    titles: [],
    materials: [],
    friendships: [],
    taxi_nodes:,
    generic_unlocks: [],
    account_items:,
    account_entitlements:,
    privacy: residence_privacy_level.Public,
    residence: None,
    decor: [],
    rest_experience:,
    path_experience:,
    path_rewards:,
    saved_at_unix_ms:,
    now:,
    current_craft: None,
    talent_picks: [],
    hidden_centres: [],
    return_place: None,
    copy: None,
    collected:,
  )
}

/// The play of a character the store holds these path experiences for: the entry's effects, in
/// order, and the character the entry builds.
pub fn entry_with_path_experience(
  tables tables: table_store.Tables,
  character character: Character,
  path_experience path_experience: store.PathExperience,
) -> #(List(world_entry.Effect), character.State) {
  let #(_, loaded) =
    loaded_after_pools(
      tables:,
      character:,
      neighbours: [],
      rest_experience: 0,
      path_experience:,
      path_rewards: [],
      taxi_nodes: [],
      account_items: [],
      account_currencies: [],
      account_entitlements: [],
      own_status: store.no_own_status,
      saved_at_unix_ms: saved_at_entry(),
      now: now(),
      collected: [],
    )
  let Played(character: played, effects:, ..) =
    played_in(joined_after_the_load(tables:, character:, loaded:))
  #(effects, played)
}

/// The play of a character the store holds these taxi nodes for: the entry's effects, in order,
/// and the character the entry builds.
pub fn entry_with_taxi_nodes(
  tables tables: table_store.Tables,
  character character: Character,
  taxi_nodes taxi_nodes: List(Int),
) -> #(List(world_entry.Effect), character.State) {
  let #(_, loaded) =
    loaded_after_pools(
      tables:,
      character:,
      neighbours: [],
      rest_experience: 0,
      path_experience: character_support.no_path_experience,
      path_rewards: [],
      taxi_nodes:,
      account_items: [],
      account_currencies: [],
      account_entitlements: [],
      own_status: store.no_own_status,
      saved_at_unix_ms: saved_at_entry(),
      now: now(),
      collected: [],
    )
  let Played(character: played, effects:, ..) =
    played_in(joined_after_the_load(tables:, character:, loaded:))
  #(effects, played)
}

/// `entry_at` for a character the store holds this BindPoint id for (0 for none): the load's
/// warnings and the entry's effects, in order, and the character the entry builds.
pub fn entry_with_bind_point(
  tables tables: table_store.Tables,
  character character: Character,
  bind_point_id bind_point_id: Int,
) -> #(List(world_entry.Effect), character.State) {
  entry_with_loaded_rows(
    tables:,
    character:,
    bind_point_id:,
    account_currencies: [],
  )
}

/// `entry_at` for a character the store holds these account currency totals for: the
/// character the entry builds.
pub fn entry_with_account_currencies(
  tables tables: table_store.Tables,
  character character: Character,
  account_currencies account_currencies: List(store.HeldAccountCurrency),
) -> character.State {
  let #(_, played) =
    entry_with_loaded_rows(
      tables:,
      character:,
      bind_point_id: 0,
      account_currencies:,
    )
  played
}

/// `entry_at` for a character whose account the store holds these inventory entries, account
/// currency totals and stored entitlement counts for: the load's warnings and the entry's
/// effects, in order, and the character the entry builds.
pub fn entry_with_account_items(
  tables tables: table_store.Tables,
  character character: Character,
  account_items account_items: List(store.HeldAccountItem),
  account_currencies account_currencies: List(store.HeldAccountCurrency),
  account_entitlements account_entitlements: List(store.HeldAccountEntitlement),
) -> #(List(world_entry.Effect), character.State) {
  let assert #(_, world_entry.Join(state:, effects: before_the_map)) =
    loaded_after_pools(
      tables:,
      character:,
      neighbours: [],
      rest_experience: 0,
      path_experience: character_support.no_path_experience,
      path_rewards: [],
      taxi_nodes: [],
      account_items:,
      account_currencies:,
      account_entitlements:,
      own_status: store.no_own_status,
      saved_at_unix_ms: saved_at_entry(),
      now: now(),
      collected: [],
    )
    as "the store holds the character, its place and its level's row"
  let Played(character: played, effects:, ..) =
    played_in(joined_state(
      state:,
      tables:,
      character:,
      place: join_place(),
      now: now(),
    ))
  #(list.append(before_the_map, effects), played)
}

fn entry_with_loaded_rows(
  tables tables: table_store.Tables,
  character character: Character,
  bind_point_id bind_point_id: Int,
  account_currencies account_currencies: List(store.HeldAccountCurrency),
) -> #(List(world_entry.Effect), character.State) {
  let #(joined, before_the_map) =
    answered_holding_warned(
      tables:,
      character:,
      items: novice_items(character:),
      quests: [],
      currencies: [],
      reputations: [],
      reward_tracks: [],
      bind_point_id:,
      account_currencies:,
      now: now(),
    )
  let Played(character: played, effects:, ..) = played_in(joined)
  #(list.append(before_the_map, effects), played)
}

/// `entry_at` with the character the entry builds beside the unit.
pub fn entry_at_played(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
  quests quests: List(QuestRow),
  now now: Now,
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  entry_at_played_holding_standings(
    tables:,
    character:,
    items:,
    quests:,
    reputations: [],
    now:,
  )
}

/// `entry_at_played` for a character the store holds these standings for.
pub fn entry_at_played_holding_standings(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
  quests quests: List(QuestRow),
  reputations reputations: List(store.HeldReputation),
  now now: Now,
) -> #(List(world_entry.Effect), character.State, unit_state.State) {
  let Played(character: played, unit: entered, effects:, ..) =
    played_in(answered_holding(
      tables:,
      character:,
      items:,
      quests:,
      currencies: [],
      reputations:,
      reward_tracks: [],
      bind_point_id: 0,
      account_currencies: [],
      now:,
    ))
  #(effects, played, entered)
}

/// The effects of the play of a character who stands at `place` and holds these quest rows,
/// on a server whose content tables for quest goals are `scripts`.
pub fn entry_with_scripts(
  tables tables: table_store.Tables,
  character character: Character,
  quests quests: List(QuestRow),
  place place: Place,
  scripts scripts: objective.ScriptRows,
) -> List(world_entry.Effect) {
  let character = Character(..character, place: Some(place))
  let assert #(_, world_entry.Join(state:, ..)) =
    loaded_answer(
      tables:,
      character:,
      items: novice_items(character:),
      currencies: [],
      reputations: [],
      unset: [],
      saved_health: None,
      saved_experience: None,
      quests:,
      action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      schematics: [],
      visibility: dict.new(),
      spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
      reward_tracks: [],
      bind_point_id: 0,
      account_currencies: [],
      tradeskills: [],
      achievements: [],
      titles: [],
      materials: [],
      friendships: [],
    )
    as "the store holds the character, its place and its level's row"
  played_in(joined_with_scripts(
    state:,
    tables:,
    character:,
    place:,
    now: now(),
    address: 2,
    realm_id: 1,
    buildings: [],
    scripts:,
  )).effects
}

/// What the rule makes of the map's answer to a join of the character on these tables
/// when the store holds these items and quest rows for it, made at `now`: the answer
/// the map gives a character of a created class and faction, which holds no health or
/// gear of its own.
pub fn answered_at(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
  quests quests: List(QuestRow),
  now now: Now,
) -> world_entry.Joined {
  answered_holding(
    tables:,
    character:,
    items:,
    quests:,
    currencies: [],
    reputations: [],
    reward_tracks: [],
    bind_point_id: 0,
    account_currencies: [],
    now:,
  )
}

fn answered_holding(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
  quests quests: List(QuestRow),
  currencies currencies: List(store.HeldCurrency),
  reputations reputations: List(store.HeldReputation),
  reward_tracks reward_tracks: List(store.HeldRewardTrack),
  bind_point_id bind_point_id: Int,
  account_currencies account_currencies: List(store.HeldAccountCurrency),
  now now: Now,
) -> world_entry.Joined {
  let #(joined, _) =
    answered_holding_warned(
      tables:,
      character:,
      items:,
      quests:,
      currencies:,
      reputations:,
      reward_tracks:,
      bind_point_id:,
      account_currencies:,
      now:,
    )
  joined
}

/// `answered_holding` with the effects the load's answer gave before the map was asked: the
/// warnings of rows the entry dropped.
fn answered_holding_warned(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(HeldItem),
  quests quests: List(QuestRow),
  currencies currencies: List(store.HeldCurrency),
  reputations reputations: List(store.HeldReputation),
  reward_tracks reward_tracks: List(store.HeldRewardTrack),
  bind_point_id bind_point_id: Int,
  account_currencies account_currencies: List(store.HeldAccountCurrency),
  now now: Now,
) -> #(world_entry.Joined, List(world_entry.Effect)) {
  let assert #(_, world_entry.Join(state:, effects:)) =
    loaded_answer(
      tables:,
      character:,
      items:,
      currencies:,
      reputations:,
      unset: [],
      saved_health: None,
      saved_experience: None,
      quests:,
      action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      schematics: [],
      visibility: dict.new(),
      spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
      reward_tracks:,
      bind_point_id:,
      account_currencies:,
      tradeskills: [],
      achievements: [],
      titles: [],
      materials: [],
      friendships: [],
    )
    as "the store holds the character, its place and its level's row"
  #(
    joined_state(state:, tables:, character:, place: join_place(), now:),
    effects,
  )
}

/// The place the tests' map gives a joining character.
pub fn join_place() -> Place {
  place_support.at(
    world_id: 3460,
    world_zone_id: 6009,
    x: 29.0,
    y: -853.0,
    z: -560.0,
  )
}

/// What the rule makes of the map's answer to the join of a Dominion character of the class
/// and level on the committed rows when the store holds these action slot rows for it and
/// these items with no charges recorded. With none unset the load goes straight to the join;
/// with some the store is asked to fill them, and the join follows the fill's answer. A row the
/// table's checks refuse is the load's fault, which ends the entry before the map is asked; it is
/// given as the `ActionSlotFault` the entry's text names.
pub fn joined_with_action_sets(
  class_id class_id: Int,
  level level: Int,
  action_sets action_sets: store.ActionSets,
  unset unset: List(UnsetItem),
) -> world_entry.Joined {
  let tables = character_tables.shared()
  let character = character(class: class_id, faction: 166, level:)
  let #(_, loaded) =
    loaded_with_action_sets(tables:, character:, action_sets:, unset:)
  case loaded {
    world_entry.Fault(text:) -> world_entry.ActionSlotFault(text:)
    world_entry.Join(..) | world_entry.Fill(..) | world_entry.Refused(..) ->
      joined_after_the_load(tables:, character:, loaded:)
  }
}

/// The answer the map gives the join the load asked for.
fn joined_after_the_load(
  tables tables: table_store.Tables,
  character character: Character,
  loaded loaded: world_entry.Loaded,
) -> world_entry.Joined {
  joined_after_the_load_in_realm(
    tables:,
    character:,
    loaded:,
    place: join_place(),
    realm_id: 1,
  )
}

/// `joined_after_the_load` at `place` on a server whose realm is `realm_id`.
fn joined_after_the_load_in_realm(
  tables tables: table_store.Tables,
  character character: Character,
  loaded loaded: world_entry.Loaded,
  place place: Place,
  realm_id realm_id: Int,
) -> world_entry.Joined {
  let joining = case loaded {
    world_entry.Join(state:, ..) -> state
    world_entry.Fill(state: filling, ..) -> {
      let assert Ok(world_entry.Join(state:, ..)) =
        answered(
          state: filling,
          answer: store.ChargesFilled(answer: store.ItemsSaved),
          tables:,
        )
        as "the fill's answer goes on to the join"
      state
    }
    world_entry.Refused(..) | world_entry.Fault(..) ->
      panic as "the store holds the character, its place and its level's row"
  }
  joined_state_in_realm(
    state: joining,
    tables:,
    character:,
    place:,
    now: now(),
    address: 1,
    realm_id:,
  )
}

/// What the rule makes of the map's answer to the join `state` asked for, the answer
/// the map gives a character of a created class and faction at `place`, made at `now`.
pub fn joined_state(
  state state: world_entry.State,
  tables tables: table_store.Tables,
  character character: Character,
  place place: Place,
  now now: Now,
) -> world_entry.Joined {
  joined_state_at(state:, tables:, character:, place:, now:, address: 1)
}

/// `joined_state` for the unit the map issued the address number `address`.
pub fn joined_state_at(
  state state: world_entry.State,
  tables tables: table_store.Tables,
  character character: Character,
  place place: Place,
  now now: Now,
  address address: Int,
) -> world_entry.Joined {
  joined_state_in_realm(
    state:,
    tables:,
    character:,
    place:,
    now:,
    address:,
    realm_id: 1,
  )
}

/// `joined_state_at` on a server whose realm is `realm_id`, the one the unit and the chat
/// speaker carry.
pub fn joined_state_in_realm(
  state state: world_entry.State,
  tables tables: table_store.Tables,
  character character: Character,
  place place: Place,
  now now: Now,
  address address: Int,
  realm_id realm_id: Int,
) -> world_entry.Joined {
  joined_state_building(
    state:,
    tables:,
    character:,
    place:,
    now:,
    address:,
    realm_id:,
    buildings: [],
  )
}

/// `joined_state_in_realm` where the map made these plug units for the join.
pub fn joined_state_building(
  state state: world_entry.State,
  tables tables: table_store.Tables,
  character character: Character,
  place place: Place,
  now now: Now,
  address address: Int,
  realm_id realm_id: Int,
  buildings buildings: List(UnitCreatePlug),
) -> world_entry.Joined {
  joined_with_scripts(
    state:,
    tables:,
    character:,
    place:,
    now:,
    address:,
    realm_id:,
    buildings:,
    scripts: objective.no_rows(),
  )
}

/// `joined_state_building` on a server whose content tables for quest goals are `scripts`.
fn joined_with_scripts(
  state state: world_entry.State,
  tables tables: table_store.Tables,
  character character: Character,
  place place: Place,
  now now: Now,
  address address: Int,
  realm_id realm_id: Int,
  buildings buildings: List(UnitCreatePlug),
  scripts scripts: objective.ScriptRows,
) -> world_entry.Joined {
  let unit =
    unit_support.novice_unit(tables:, character:, place:, unit_id: 1, body: [])
  let assert Ok(joined) =
    world_entry.joined(
      state:,
      answer: map_message.Joined(
        unit: player_unit.create(unit:, realm_id:),
        loadout: player_unit.loadout(unit:),
        address: map_support.address(number: address),
        incarnation: 1,
        clock_origin_ms: 0,
        buildings:,
      ),
      realm_id:,
      next_whisper: 1,
      numbers: spawn_support.numbers,
      chain: tutorial_support.none(),
      arrival_objectives: set.new(),
      scripts:,
      held_objectives: set.new(),
      tables:,
      given_entitlements: given_entitlements(),
      origin: origin(),
      now:,
    )
    as "the map's answer to the join is the one world entry asked for"
  joined
}

/// The rested pool a character of the level holds in the world when the store answers its play
/// with the pool `saved_pool`, saved at `saved_at_unix_ms`, and the map takes it, the entry
/// made at `now`.
pub fn pool_on_entry(
  level level: Int,
  saved_pool saved_pool: Int,
  saved_at_unix_ms saved_at_unix_ms: Int,
  now now: Now,
) -> Int {
  let tables = character_tables.shared()
  let character = character(class: 1, faction: 166, level:)
  let #(_, loaded) =
    loaded_after_pools(
      tables:,
      character:,
      neighbours: [],
      rest_experience: saved_pool,
      path_experience: character_support.no_path_experience,
      path_rewards: [],
      taxi_nodes: [],
      account_items: [],
      account_currencies: [],
      account_entitlements: [],
      own_status: store.no_own_status,
      saved_at_unix_ms:,
      now:,
      collected: [],
    )
  let assert world_entry.Join(state:, ..) = loaded
    as "the store's answer leads to the join of a character with no unset item"
  let assert world_entry.InTheWorld(character: entered, ..) =
    joined_state(state:, tables:, character:, place: join_place(), now:)
    as "the map takes the character"
  entered.rest_experience
}

/// The frames among an entry's effects, in order.
pub fn frames_of(effects effects: List(world_entry.Effect)) -> List(Frame) {
  world_entry.frames_of(effects:)
}

/// A character of the class, faction and level, a human male at the planted start
/// place of World 3460, that the world entry tests play.
pub fn character(
  class class: Int,
  faction faction: Int,
  level level: Int,
) -> Character {
  Character(
    character_id: store.character_id(42),
    name: "Ab Cd",
    gender: 0,
    race_id: RaceId(1),
    class_id: ClassId(class),
    faction_id: faction,
    level:,
    path: 3,
    place: Some(place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 29.0,
      y: -853.0,
      z: -560.0,
    )),
    look: [],
    bones: [],
    naming: NameStands,
    shown_title_id: 0,
    input_key_set: 3,
    pvp_flags: 0,
  )
}

/// The character of the player `entered_after` builds, for a status that holds both.
pub fn a_character() -> character.State {
  let #(_, played, _) =
    entry_played(
      tables: character_tables.shared(),
      character: character(class: 4, faction: 167, level: 1),
    )
  played
}

/// A player that entered a map whose clock started at `clock_origin_ms` on the
/// monotonic clock: what the frames of another unit's movement are written from.
pub fn entered_after(clock_origin_ms clock_origin_ms: Int) -> unit_state.State {
  let #(_, entered) =
    entry(
      tables: character_tables.shared(),
      character: character(class: 4, faction: 167, level: 1),
    )
  unit_state.State(..entered, clock_origin_ms:)
}

/// The messages among the frames that have this message id, decoded by `decode`, in order. A
/// frame of the id that does not decode fails the test, and `what` names the message in the
/// failure.
fn decoded_frames(
  frames frames: List(Frame),
  message_id message_id: Int,
  decode decode: fn(BitArray) -> Result(message, error),
  what what: String,
) -> List(message) {
  list.filter(frames, fn(frame) { frame.message_id == message_id })
  |> list.map(fn(frame) {
    let assert Ok(message) = decode(frame.body)
      as { "a " <> what <> " decodes" }
    message
  })
}

/// The `item_added` (0x0111) messages among the frames, decoded, in order.
pub fn items_added(frames frames: List(Frame)) -> List(item_added.ItemAdded) {
  decoded_frames(
    frames:,
    message_id: item_added.message_id,
    decode: item_added.decode,
    what: "item_added",
  )
}

/// The `professions_list` (0x0856) messages among the frames, decoded, in order.
pub fn professions_lists(frames frames: List(Frame)) -> List(ProfessionsList) {
  decoded_frames(
    frames:,
    message_id: professions_list.message_id,
    decode: professions_list.decode,
    what: "professions_list",
  )
}

/// The `achievement_list` (0x00AE) messages among the frames, decoded, in order.
pub fn achievement_lists(
  frames frames: List(Frame),
) -> List(achievement_list.AchievementList) {
  decoded_frames(
    frames:,
    message_id: achievement_list.message_id,
    decode: achievement_list.decode,
    what: "achievement_list",
  )
}

/// The `daily_login_update` (0x096E) messages among the frames, decoded, in order.
pub fn daily_login_updates(
  frames frames: List(Frame),
) -> List(daily_login_update.DailyLoginUpdate) {
  decoded_frames(
    frames:,
    message_id: daily_login_update.message_id,
    decode: daily_login_update.decode,
    what: "daily_login_update",
  )
}

/// The `account_operation_result` (0x0970) messages among the frames, decoded, in order.
pub fn account_operation_results(
  frames frames: List(Frame),
) -> List(account_operation_result.AccountOperationResult) {
  decoded_frames(
    frames:,
    message_id: account_operation_result.message_id,
    decode: account_operation_result.decode,
    what: "account_operation_result",
  )
}

/// The `account_item_list` (0x096D) messages among the frames, decoded, in order.
pub fn account_item_lists(
  frames frames: List(Frame),
) -> List(account_item_list.AccountItemList) {
  decoded_frames(
    frames:,
    message_id: account_item_list.message_id,
    decode: account_item_list.decode,
    what: "account_item_list",
  )
}

/// The `account_item_added` (0x0975) messages among the frames, decoded, in order.
pub fn account_item_additions(
  frames frames: List(Frame),
) -> List(account_item_added.AccountItemAdded) {
  decoded_frames(
    frames:,
    message_id: account_item_added.message_id,
    decode: account_item_added.decode,
    what: "account_item_added",
  )
}

/// The `account_item_removed` (0x097C) messages among the frames, decoded, in order.
pub fn account_item_removals(
  frames frames: List(Frame),
) -> List(account_item_removed.AccountItemRemoved) {
  decoded_frames(
    frames:,
    message_id: account_item_removed.message_id,
    decode: account_item_removed.decode,
    what: "account_item_removed",
  )
}

/// The `account_entitlements` (0x0968) messages among the frames, decoded, in order.
pub fn account_entitlement_lists(
  frames frames: List(Frame),
) -> List(account_entitlements.AccountEntitlements) {
  decoded_frames(
    frames:,
    message_id: account_entitlements.message_id,
    decode: account_entitlements.decode,
    what: "account_entitlements",
  )
}

/// The `account_entitlement_changed` (0x0973) messages among the frames, decoded, in order.
pub fn account_entitlement_changes(
  frames frames: List(Frame),
) -> List(account_entitlement_changed.AccountEntitlementChanged) {
  decoded_frames(
    frames:,
    message_id: account_entitlement_changed.message_id,
    decode: account_entitlement_changed.decode,
    what: "account_entitlement_changed",
  )
}

/// The `account_currency_list` (0x0966) messages among the frames, decoded, in order.
pub fn account_currency_lists(
  frames frames: List(Frame),
) -> List(account_currency_list.AccountCurrencyList) {
  decoded_frames(
    frames:,
    message_id: account_currency_list.message_id,
    decode: account_currency_list.decode,
    what: "account_currency_list",
  )
}

/// The `owned_titles` (0x018B) messages among the frames, decoded, in order.
pub fn owned_title_lists(
  frames frames: List(Frame),
) -> List(owned_titles.OwnedTitles) {
  decoded_frames(
    frames:,
    message_id: owned_titles.message_id,
    decode: owned_titles.decode,
    what: "owned_titles",
  )
}

/// The `taxi_nodes_unlocked` (0x0188) messages among the frames, decoded, in order.
pub fn taxi_node_lists(
  frames frames: List(Frame),
) -> List(taxi_nodes_unlocked.TaxiNodesUnlocked) {
  decoded_frames(
    frames:,
    message_id: taxi_nodes_unlocked.message_id,
    decode: taxi_nodes_unlocked.decode,
    what: "taxi_nodes_unlocked",
  )
}

/// The `owned_title_update` (0x018A) messages among the frames, decoded, in order.
pub fn owned_title_updates(
  frames frames: List(Frame),
) -> List(owned_title_update.OwnedTitleUpdate) {
  decoded_frames(
    frames:,
    message_id: owned_title_update.message_id,
    decode: owned_title_update.decode,
    what: "owned_title_update",
  )
}

/// The `friendship_list` (0x03BE) messages among the frames, decoded, in order.
pub fn friendship_lists(
  frames frames: List(Frame),
) -> List(friendship_list.FriendshipList) {
  decoded_frames(
    frames:,
    message_id: friendship_list.message_id,
    decode: friendship_list.decode,
    what: "friendship_list",
  )
}

/// The `housing_basics` (0x010E) messages among the frames, decoded, in order.
pub fn housing_basics_of(
  frames frames: List(Frame),
) -> List(housing_basics.HousingBasics) {
  decoded_frames(
    frames:,
    message_id: housing_basics.message_id,
    decode: housing_basics.decode,
    what: "housing_basics",
  )
}

/// The privacy bits of each 0x010E among the frames, in order.
pub fn privacy_bits_of(frames frames: List(Frame)) -> List(Int) {
  list.map(housing_basics_of(frames:), fn(basics) { basics.privacy })
}

/// The `housing_residences` (0x04DF) messages among the frames, decoded, in order.
pub fn housing_residences_of(
  frames frames: List(Frame),
) -> List(housing_residences.HousingResidences) {
  decoded_frames(
    frames:,
    message_id: housing_residences.message_id,
    decode: housing_residences.decode,
    what: "housing_residences",
  )
}

/// The `housing_plots` (0x04E1) messages among the frames, decoded, in order.
pub fn housing_plots_of(
  frames frames: List(Frame),
) -> List(housing_plots.HousingPlots) {
  decoded_frames(
    frames:,
    message_id: housing_plots.message_id,
    decode: housing_plots.decode,
    what: "housing_plots",
  )
}

/// The `achievement_update` (0x00AF) messages among the frames, decoded, in order.
pub fn achievement_updates(
  frames frames: List(Frame),
) -> List(achievement_update.AchievementUpdate) {
  decoded_frames(
    frames:,
    message_id: achievement_update.message_id,
    decode: achievement_update.decode,
    what: "achievement_update",
  )
}

/// The one frame with this message id among the frames.
pub fn only_frame(
  frames frames: List(Frame),
  message_id message_id: Int,
) -> Frame {
  let assert [frame] =
    list.filter(frames, fn(frame) { frame.message_id == message_id })
    as "the entry sends the message once"
  frame
}

/// The settings the unit's start reads, as the connection's tests make them.
pub fn unit_settings() -> UnitSettings {
  UnitSettings(
    tables: character_tables.shared(),
    zone_welcomes: zone_welcome_support.none(),
    projector_landings: projector_support.landings(),
    cave_pads: pad_support.none(),
    touch_goals: [],
    plot_arrival: skyplot_place(),
    server_proxies: server_proxy_support.none(),
    visibility: dict.new(),
    ask_deadline_ms: 15_000,
    numbers: spawn_support.numbers,
    class_resources: class_resource_support.classes(),
    camp_countdown_ms: 10_000,
    use_targets: fn(_) { fn(_, _, _) { False } },
  )
}

/// What the map's answer to the play of a Dominion character of the class and level on the
/// committed rows gives the unit: its start and the map's part of it, as the character's
/// `joined` makes them.
pub fn start_inputs(
  class_id class_id: Int,
  level level: Int,
) -> #(UnitStart, Placement) {
  let character = character(class: class_id, faction: 166, level:)
  let Played(start:, placement:, ..) =
    played_in(answered_at(
      tables: character_tables.shared(),
      character:,
      items: novice_items(character:),
      quests: [],
      now: now(),
    ))
  #(start, placement)
}

/// A join that put the player in the world, as the connection carries it out: the character
/// the answer built, the unit started and begun (`unit_entry.start`, `begin`), the frames of the
/// burst as `Send` effects in order with the entry's warnings, and what the answer gave the
/// character's side.
pub type Played {
  Played(
    character: character.State,
    unit: unit_state.State,
    effects: List(world_entry.Effect),
    told: Option(String),
    start: UnitStart,
    placement: Placement,
    block: List(Frame),
  )
}

/// The player the map's answer puts in the world: the character's side, the unit started and
/// begun with the burst written in the order the client reads.
pub fn played_in(joined joined: world_entry.Joined) -> Played {
  let assert world_entry.InTheWorld(
    character:,
    told:,
    start:,
    placement:,
    block:,
    warnings:,
  ) = joined
    as "the map's answer to the join puts the player in the world"
  let assert Ok(unit) =
    unit_entry.start(start:, placement:, unit_settings: unit_settings())
    as "the tables hold the level's rows"
  let #(entered, outs) =
    unit_entry.begin_with(
      state: unit,
      from: character.address,
      block:,
      quests: character.sent_quests,
      unit_settings: unit_settings(),
      now: now(),
    )
  Played(
    character:,
    unit: entered,
    effects: list.flatten([
      list.map(unit_out.frames(outs:), fn(frame) { world_entry.Send(frame:) }),
      list.map(warnings, fn(text) { world_entry.Warn(text:) }),
    ]),
    told:,
    start:,
    placement:,
    block:,
  )
}

/// The origin of the connection a world entry test plays on: its first play, no earlier unit's
/// counters, a seed of one byte and accept ordinal 1.
pub fn origin() -> world_entry.Origin {
  world_entry.Origin(
    play: 1,
    move_seq: 0,
    report_seq: 0,
    unrelayed_logged: set.new(),
    sprint_setting: sprint_rule.sprint_setting,
    charges: ability_charges.new(),
    camping: False,
    seed: <<0>>,
    stay: 1,
    ordinal: 1,
    stamp: now(),
  )
}

/// The place and the plugs of the one join the effects ask the map for.
fn joined(
  effects: List(world_entry.Effect),
) -> #(Place, List(static_object.Plug)) {
  let assert [join] =
    list.filter_map(effects, fn(effect) {
      case effect {
        world_entry.AskMap(message: map_message.Join(place:, plugs:, ..), ..) ->
          Ok(#(place, plugs))
        _ -> Error(Nil)
      }
    })
    as "one join is asked"
  join
}

/// The place of the one join the effects ask the map for.
pub fn joined_place(effects: List(world_entry.Effect)) -> Place {
  joined(effects).0
}

/// The plugs of the one join the effects ask the map for.
pub fn joined_plugs(
  effects: List(world_entry.Effect),
) -> List(static_object.Plug) {
  joined(effects).1
}

/// Each 0x966 among the frames as its pairs of currency and total.
pub fn account_currency_totals(
  frames frames: List(Frame),
) -> List(List(#(Int, Int))) {
  list.map(account_currency_lists(frames:), fn(message) {
    list.map(message.entries, fn(total) {
      #(total.account_currency_type_id, total.total)
    })
  })
}
