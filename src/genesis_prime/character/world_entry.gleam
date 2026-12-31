//// Entering the world, the character's side: the client's request to play a character, from
//// the store's read of it, through its map's join, to what the character builds when the
//// map answers (its state, the block of frames the client is sent between the unit's 0x19B and
//// its 0x636, and the `UnitStart` of its unit). The unit's side is genesis_prime/unit/entry: it
//// starts from the `UnitStart` and the map's answer and writes the burst. Like character select
//// it is a feature of the game connection's rule (genesis_prime/connection/connection): it makes its
//// own asks and takes their answers, and the rule turns its effects into writes and asks.
////
//// ```
//// 0x07DD play, character id  ─▶ take ─▶ Ask store LoadCharacter(account, id, now): deletes the items that ran out while away
//// Loaded(character, unset items)
////                            ─▶ loaded         ─▶ Ask store FillCharges(account, id, epoch, each unset item's row charges)
//// ChargesFilled(ItemsSaved)  ─▶ loaded         ─▶ (as the next line; ItemsNotSaved refuses the play, SaveRefused is a Fault)
//// Loaded(character)          ─▶ loaded         ─▶ Ask map `residence_map.map_of`: Join(joiner, character, place, alive, hidden)
////                                                 (or Refused, for a level with no XpPerLevel row too: the rule hands back to select)
//// Joined(unit record, loadout, run)
////                            ─▶ joined         ─▶ the block: 0x92C, 0x169, 0x25E (a play only), 0xAE (a play only), 0x3BE and 0x3A6 (a play only), 0x856 (a play only), 0x35F, 0x176, 0x111 x 10
////                                                 (x 11 with an innate), 0x1A0, 0x19D, 0x19F (with an innate), 0x6BC, 0x6B4, then 0x6B5 and 0x6BF (a zone with a path episode only),
////                                                 then the housing messages of a character that holds a residence: 0x10E, and in the Skyplot 0x4DF, 0x4E1 and the 0x4DE of its decor, then 0x16C for every character there (`housing_sent`);
////                                                 the unit's start (`UnitStart`) and the character it attaches to the unit
////                                                 the unit then writes 0xAD, 0x262, 0x19B, the block, 0x636, 0xF1, 0x61
////                                                 (genesis_prime/unit/entry `begin`; a player saved dead: the ghost's
////                                                 0x262 and 0x1B3 before 0x636, which names the ghost)
//// NotJoined(reason)          ─▶ joined         ─▶ NotInTheWorld: the rule hands back to select
//// the Holocrypt, map left    ─▶ rejoining      ─▶ Ask map `residence_map.map_of` of the place: Join(joiner, character, place, alive: True, hidden)
////                                                 (then Joined and NotJoined as above)
//// ```
////
//// - **The unit** is the map's: it builds the player's unit when it takes the
////   player (genesis_prime/map/map), with the body's visuals and the loadout,
////   and answers 0x262's record and the typed loadout. `joined` works out the gear
////   from the items the character holds at location 0 (genesis_prime/shared/item/gear), which the
////   character and `unit/state.State` keep; the unit's start writes its item visuals and
////   properties into the record (genesis_prime/unit/entry `start`). A level the tables have no
////   Base Health row for is `GearFault`: the connection is ended with an error. A play enters
////   at the health its last save kept, capped at the maximum, and at full health when none was
////   kept; the Holocrypt's join enters at full health (`player_life.entering`; the server's
////   choice), and keeps the moving flag of the stay it leaves (`UnitStart.moving`). A play that
////   enters below its maximum health starts the health tick (genesis_prime/unit/life/player_life),
////   the one timer entry starts. The place the map is given, and 0xAD and 0x262 carry, is
////   bounded (below).
//// - **The character is attached to the new unit at the answer**: it takes the unit's address
////   and the place it entered at as its first report (the capped health, `entry_health.entering_health`),
////   and carries its barrier through the join (`Joining.previous`), which
////   `character_rule.attached` meets with the revisions the new unit is made with.
//// - **A player saved dead** (saved health 0, `player_life.entering`) enters
////   dead: its own 0x262 carries stat 0 = 0, which the client creates dead and
////   refuses nothing for (`0x140457bc5`); the ghost's 0x262 at the saved place,
////   0x1B3 with dead 1 (after 0x19B, before which it fails quietly,
////   `opcode.0x1b3.before_player`) and the entry's 0x636, which names the ghost,
////   follow the 0x6BC in that order; no 0x88C and no 0x89A is sent
////   (`death.enter_dead`, `death.player_branch`), and no regeneration starts. Its
////   shield is 0 in its own 0x262 and its viewers' (`player_life.entering`).
//// - **The order** is the client's: 0xAD first; 0x262 before 0x19B; 0x19B
////   before the loadout, 0x6BC, 0x636 and 0x61 (0x1403b5ad0, 0x14057a630, 0x1403c74d0,
////   and 0x6BC's case 0x1403ecc9b, which does nothing until 0x19B has set the
////   player). 0xF1 sets the flag loading's last stage waits on (0x1403b67e0).
//// - **0x92C** is the player's reward properties, every integer property the premium
////   tier the client was sent gives (genesis_prime/shared/item/reward_property), sent right after
////   0x19B at every play and join. Without it the client holds 0 for each: no bag slot,
////   no Trading, no contract slot (`opcode.0x92c`). Its place in the burst is the
////   server's own choice; the client does not prove it.
//// - **0x25E** is the player character's own state (genesis_prime/character/character_state),
////   sent once per play right after 0x19B, which sets the player its handler needs
////   (`opcode.0x25e.entry_order`). Its handler raises `CharacterCreated`, which the class
////   resource bar waits for. A play from character select, a character switch included,
////   makes the client a new game object, which needs its own copy; the Holocrypt's join is
////   a 0xAD in the world on the same game object (`0x1403b6de0`), where a second copy would
////   add its items and pets again, so it sends none. The frame is built when the store
////   answers, before the map is asked: a character whose level has no XpPerLevel row is
////   refused then, so no unit of it reaches the map. The load requires a Class row for
////   each playable class (`character_state.requirements`).
//// - **0xAE** is the list of the character's achievements (genesis_prime/shared/player/achievement_book),
////   sent right after the 0x25E at a play, a list of none included (a count of 0), since the
////   0x25E seeds empty entries and the 0xAE overwrites them (`opcode.0xae`). Like the 0x25E it
////   belongs to the game object, so the Holocrypt's join sends none. The saved entries stay in
////   the connection's character state, so a join from inside the world carries them on. The entries come from the store's
////   answer with the character, before the map is asked.
//// - **0x35F** is the player's quest log (genesis_prime/character/quest/quest_log), sent right
////   after the 0x25E at every play, an empty log included, because the 0x25E empties
////   what the client holds of it (`opcode.0x35f.entry_order`). The log belongs to the
////   client's process, not to a game object, so the Holocrypt's join sends none
////   (`quest_log.process_wide`). The log the connection keeps remembers the reset time
////   the message carried. A saved log the client would refuse fails the load, before
////   the map is asked.
//// - **0x176** gives the button of each open cast objective, after the 0x35F at a play
////   and alone at the Holocrypt's join: both the 0x25E and the in-world 0xAD empty the
////   client's spell shortcuts (`0x1403ba4a0`).
//// - **The held items** are the character's saved rows (`store.HeldItem`): each is
////   sent as a 0x111 with its own guid, item id, location, bag index and stack
////   count, in location then bag index order, after 0x19B, which sets the player,
////   and before 0x61. A Novice character holds its armor pieces and shield, each
////   at the bag index of its slot, and the weapon in slot 16 (location 0), as
////   its creation saved them.
//// - **The loadout** (genesis_prime/shared/item/loadout) is sent after the held items:
////   one ability item per level-1 spell and the class's innate (0x111 at
////   location 4, bag index from 0: the abilities, then the innate's Spell4Base
////   at index 3; abilities are not saved, so their guid is `loadout.item_guid`,
////   `opcode.0x111.ability_guid`), then the tier 1 of each of them in action
////   sets 0 to 3 (0x1A0) and each open action set with its bar, the class's abilities in
////   slots 0 to 2 where none is saved
////   (0x19D; the innate is in no action set), then, with an innate, 0x19F {0}, which
////   points the innate button at slot 0 (`opcode.0x111.ability_bag`, `opcode.0x1a0`,
////   `opcode.0x19d`, `opcode.0x19f`, `lua.ActionBarFrame.ActionBarInnate`). Without
////   the weapon the client hides the bar and refuses the abilities that need
////   one (`lua.ActionBarFrame.InitializeBars`, `0x1403afb10`). Holding an item
////   draws nothing: the worn set is drawn by the item visuals the map's unit
////   carries in its 0x262 (genesis_prime/shared/unit/player_unit,
////   `opcode.0x262.worn_visuals`). The unit's 0x262 also carries the gear's
////   health, shield and properties (`player_unit.create`), and the player's own
////   carries its class resource's slot at its start and the slot's maximum
////   (`player_unit.with_resource`, genesis_prime/shared/spell/class_resource), and the dash
////   and sprint energy (`player_unit.with_dash`, `player_unit.with_sprint_energy`), which the
////   player then holds.
//// - **The innate's passive and the worn items' equip spells** are never cast by the client,
////   so the unit starts them (genesis_prime/unit/cast/cast `standing_changed`) right after its burst,
////   at each join and for every class: a play and the Holocrypt's join
////   (`Class.spell4IdInnateAbilityPassive00`, `ItemSpecial.spell4IdOnEquip`).
//// - **0xAD** carries the saved world and position, and 0.0 in its last two
////   floats, which neither entry path reads (opcode.0xad.last_floats). The
////   position, here and in 0x262, is bounded to the box the client bounds a
////   unit's position to (`start_place.within_the_worlds_box`), because the
////   client's world load keeps 0xAD's as sent (opcode.0xad.position); the
////   place the character is saved at is not bounded.
//// - **0x6BC** carries the character's stored path, the experience the store holds on each of
////   the four paths, the paths the store holds unlocked for the character and the days since
////   the last path change: minus the time since the stored change over a day, and -1.0 for a
////   character that never changed its path, which leaves no change cooldown
////   (opcode.0x6bc, `path_window.change_days`). The client's path tracker reads the path and
////   the levels.
//// - **0x6B4** follows the 0x6BC at every entry: it drops every path episode the client holds
////   (opcode.0x6b4), because the 0x6BC of a second entry keeps them (opcode.0x6bc) and the
////   client deletes an episode it holds when the same one arrives again (opcode.0x6b5).
//// - **0x6B5 and 0x6BF** follow the 0x6B4 for a zone whose chain has a path episode of the
////   character's path (genesis_prime/shared/player/path_log): the episode with its missions,
////   then the message that makes it current. A zone with none sends neither.
//// - **0x636** carries the player's unit id, the value 0 and the reset bit
////   1 (vector.opcode.0x636.body); the client echoes the value in 0x635.
//// - **0xF1:** Normal difficulty 0, prime level 0, flags 0, for an open world
////   (opcode.0xf1.fields), and the send interval 125 ms, the client's own
////   until 0xF1 arrives (opcode.0xf1); a value below 25 is raised to 25.
//// - **0x19B:** the player's unit id; its second value is never read, 0
////   (opcode.0x19b.second_value).
//// - **Refused.** A character the account does not have, or one with no
////   saved place (world 0, made before create wrote the start place), is not
////   entered: a warning, and the rule hands back to character select, which
////   sends 0x0162 Failed and the list again, as before world entry
////   (opcode.0x162.after_create).
//// - **A class and faction with no Novice set** (`NoNoviceSet`) cannot start a unit: the
////   connection ends at the load with the client told reason 8 (`describe_fault`). The table
////   load refuses such tables (`loadout.of`), so no player reaches it.
//// - **A join the map refuses** (`map_message.NotJoined`) is not entered: a warning, and the
////   rule hands back to character select as for a character with no saved place.
//// - **An answer that is none of the ask out** (the map's while the store is
////   asked, or the reverse, or the map's `Left`, which answers a leave)
////   is `Error(Nil)`, as character select gives, and the
////   rule treats it as a bug.
//// - **The address** (genesis_prime/platform/address/unit_address) is the one the map issues
////   each join and names in `Joined`; `unit/state.State` is built from that answer and keeps it,
////   so a connection waiting for its join holds none, and takes a message another
////   process sent to the player's unit only when it names that one.
//// - **The map** is the residence's own for a place in the Skyplot (World 1229) and a character
////   that holds a residence: the residence id is the instance. Every other place, and a character
////   with no residence, joins instance 0: open worlds share one instance
////   (genesis_prime/platform/address/map_id), so an instanced world has no instance to ask for
////   (genesis_prime/character/residence/residence_map).
//// - **The housing messages** end the client's loading screen of the Skyplot: it waits until the
////   residence list is non-empty and every residence is ready (`housing.entry_order`), and
////   0x010E gives the recall frame's House entry (`housing_sent`); a home a housing quest gives
////   in play is sent the same message then (`home_step`).

import genesis_prime/character/ability/ability_book_frame
import genesis_prime/character/ability/ability_points
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/account_currency.{type AccountCurrencies}
import genesis_prime/character/account_inventory
import genesis_prime/character/achievement_earn
import genesis_prime/character/barrier.{type Barrier}
import genesis_prime/character/bind_point_held
import genesis_prime/character/challenge/challenge
import genesis_prime/character/character.{
  type State as CharacterState, Saves, State as CharacterState,
}
import genesis_prime/character/character_frame
import genesis_prime/character/character_state
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/costume/costume
import genesis_prime/character/experience
import genesis_prime/character/friendship/account_friends
import genesis_prime/character/friendship/account_status
import genesis_prime/character/friendship/friend_invite.{type Invites}
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/friendship/friendship
import genesis_prime/character/friendship/own_status
import genesis_prime/character/generic_unlock
import genesis_prime/character/group/group
import genesis_prime/character/guild/guild
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/wear
import genesis_prime/character/loot_holder.{type Holder}
import genesis_prime/character/mail/mail
import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/character/path_mission
import genesis_prime/character/path_reward
import genesis_prime/character/path_window
import genesis_prime/character/pvp_flag
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/character/quest/tutorial
import genesis_prime/character/reputation_standing.{type Standings}
import genesis_prime/character/residence/decor
import genesis_prime/character/residence/decor_prop
import genesis_prime/character/residence/house
import genesis_prime/character/residence/house_door
import genesis_prime/character/residence/neighbour_invite
import genesis_prime/character/residence/neighbours
import genesis_prime/character/residence/plot_exit
import genesis_prime/character/residence/privacy
import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/skyplot_property
import genesis_prime/character/residence/visit
import genesis_prime/character/reward/contract_track.{
  type TrackOwner, TrackOwner,
}
import genesis_prime/character/reward/good_contract
import genesis_prime/character/reward/reward_rotation
import genesis_prime/character/taxi_unlock
import genesis_prime/character/title_grant
import genesis_prime/character/trade/trade
import genesis_prime/character/tradeskill/discovery
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/tradeskill/schematic_book
import genesis_prime/character/tradeskill/talents
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/who_list
import genesis_prime/data/gap
import genesis_prime/data/message/achievement_entry.{type AchievementEntry}
import genesis_prime/data/message/achievement_list
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/friendship_list.{FriendshipList}
import genesis_prime/data/message/housing_basics.{HousingBasics}
import genesis_prime/data/message/innate_index_set.{InnateIndexSet}
import genesis_prime/data/message/play_character.{type PlayCharacter}
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel,
}
import genesis_prime/data/message/reward_properties
import genesis_prime/data/message/unit_create_plug.{type UnitCreatePlug}
import genesis_prime/data/table/id.{
  type Faction2Id, type PrerequisiteId, type Spell4BaseId, Faction2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/data/world/grid_point.{type GridPoint}
import genesis_prime/data/world/spawn_id.{type LoadedSpawns, SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{type ConnectionId, type Now}
import genesis_prime/platform/store/store.{
  type AccountId, type Character, type CharacterId,
}
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/combat/ability_charges.{type Book}
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/friendship/neighbour_tell
import genesis_prime/shared/item/buyback.{type Buyback, Buyback}
import genesis_prime/shared/item/gear.{type Gear}
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/item_refund
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/player/account_entitlement
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/player/character_address.{
  type CharacterAddress, CharacterAddress,
}
import genesis_prime/shared/player/departures
import genesis_prime/shared/player/entry_health
import genesis_prime/shared/player/path_log.{type PathLog}
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/quest/visibility
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/amp_spec
import genesis_prime/shared/spell/spell_tier
import genesis_prime/shared/tradeskill/talent_bonus
import genesis_prime/shared/unit/copy.{Revisions}
import genesis_prime/shared/unit/unit_frame
import genesis_prime/shared/unit/unit_report
import genesis_prime/unit/start.{
  type Arrival, type Placement, type UnitStart, ArrivesFromPlay,
  ArrivesFromWorld, Identity, Placement, UnitStart,
}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result
import gleam/set.{type Set}
import gleam/string

/// What world entry asks or sends; the game connection's rule turns each into
/// its own effect.
pub type Effect {
  /// Ask the store; its answer comes back to `loaded`.
  AskStore(request: store.WorldRequest)
  /// Ask the map; its answer comes back to `joined`.
  AskMap(map: MapId, message: map_message.Message)
  /// Ask the map when it is running, never starting it; the answer comes back to
  /// `copy_answered`.
  AskCopy(map: MapId, message: map_message.Message)
  /// Ask the store whose home a saved place names; its answer goes to `home_answered`.
  AskHome(request: store.HomeRequest)
  /// Send this message to the client, in the game wrapper under the
  /// connection's cipher.
  Send(frame: Frame)
  /// A line for the log at the warning level.
  Warn(text: String)
}

/// Where world entry is.
pub opaque type State {
  /// The store is asked for the character.
  Loading(account_id: AccountId, character_id: CharacterId)
  /// The copy of a dungeon the character was saved in is asked whether it is in use: `enter`
  /// takes the character on to `place` in `copy`, or to `outside` when it is not.
  Placing(
    copy: MapId,
    place: Place,
    outside: Place,
    enter: fn(Place, Option(MapId)) -> Loaded,
  )
  /// A play saved on a plot that is not the player's own: the store is asked whose home it
  /// is, and `then` goes on with its answer, or with `None` when it gave none.
  Finding(then: fn(Option(store.HomeAnswer), Dict(Int, Place)) -> Loaded)
  /// The store is asked to store the charges of the items the load found with none
  /// (`store.FillCharges`); the rest is what the join needs once it answers, `items` being
  /// every item the character holds, with the charges the fill gives.
  Filling(
    account_id: AccountId,
    character: Character,
    place: Place,
    return_place: Option(Place),
    /// The instance of the dungeon copy `place` lies in, `None` for any other place.
    copy: Option(Int),
    /// The time of the save the load gave, in Unix milliseconds: the question about `copy`
    /// carries it.
    saved_at_unix_ms: Int,
    session_epoch: store.SessionEpoch,
    saved_health: Option(Int),
    saved_experience: Option(Int),
    /// The rested pool the character enters with: its saved pool and what its time offline
    /// added (`experience.accrued`).
    rest_experience: Int,
    path_experience: store.PathExperience,
    unlocked_paths: Int,
    path_missions: List(store.HeldPathMission),
    path_rewards: List(Int),
    path_changed_at: Option(Int),
    items: List(store.HeldItem),
    currencies: Currencies,
    standings: Standings,
    account_currencies: AccountCurrencies,
    quests: QuestLog,
    action_sets: store.ActionSets,
    /// The TradeskillSchematic2 ids the store holds, as it held them: the join judges them once.
    schematics: List(Int),
    collected: List(ability_book.Collected),
    /// The reward tracks the store holds, as it held them: the join judges them once.
    reward_tracks: List(store.HeldRewardTrack),
    /// The tradeskills the store holds, as it held them, in its order: the character keeps them
    /// whole (an id no table names included) and the quest turn-in's rule reads them.
    tradeskills: List(store.HeldTradeskill),
    /// The talents the store holds, as it held them: the character keeps them whole.
    talent_picks: List(store.HeldTalent),
    /// The achievement entries the store holds, as it held them, in achievement id order: the
    /// character keeps them whole (an id the Achievement table lacks included) and a play's list
    /// to the client is built from them.
    achievements: List(store.HeldAchievement),
    /// The titles the store holds, as it held them, in title id order: the character keeps them
    /// whole (an id the CharacterTitle table lacks included) and a play's 0x18B is built from them.
    titles: List(store.HeldTitle),
    /// The crafting materials the supply satchel holds, as the store held them, in material id
    /// order: the character keeps them whole and a play's 0x25E counts are built from them.
    materials: List(store.HeldMaterial),
    /// The ignored and rival entries the store holds, as it held them, in friendship id order:
    /// the character keeps them whole and a play's 0x3be is built from them.
    friendships: List(store.HeldFriendship),
    friends: friend_status.State,
    neighbouring: neighbour_invite.State,
    status: own_status.State,
    /// The account's daily login row as the store held it at login, as the character keeps it.
    daily_login: store.HeldDailyLogin,
    /// The GenericUnlockEntry ids the account holds as the store held them: the character keeps
    /// them and a play's 0x981 is built from them.
    generic_unlocks: Set(Int),
    wardrobe: costume.Wardrobe,
    account_items: List(store.HeldAccountItem),
    /// The account's stored entitlement counts, by Entitlement id.
    account_entitlements: Dict(Int, Int),
    /// The TaxiNode ids the character has unlocked, as the store held them, in id order: the
    /// character keeps them and a play's 0x188 is built from them.
    taxi_nodes: List(Int),
    /// The residence the store holds, as it held it: the character keeps it whole.
    residence: Option(store.HeldResidence),
    privacy: ResidencePrivacyLevel,
    /// The decor of that residence, placed or in the crate, as the store held it.
    decor: List(store.HeldDecor),
    /// The grid craft the store holds, as it held it: the character keeps it.
    current_craft: Option(store.CurrentCraft),
    /// The centres the store holds of hidden variants, by TradeskillSchematic2 id.
    hidden_centres: Dict(Int, GridPoint),
    /// The BindPoint id the store holds, as it held it: the join judges it once
    /// (genesis_prime/character/bind_point_held).
    bind_point_id: Int,
  )
  /// The map is asked to take the character at `place`, with the movement it
  /// enters with: at a play, the saved place as the login whose epoch the store
  /// gave; at the Holocrypt, the stay's own movement placed there, so its saves
  /// go on numbered after the earlier ones (`movement.placed`). `saved_health`
  /// is the health the character's last save kept, which a play enters at
  /// (`player_life.entering`) and the Holocrypt's join does not have: it enters
  /// at full health. `experience` is what the character enters with
  /// (`experience.entering`; the Holocrypt's join keeps the stay's own). `items`
  /// are the items the character holds, which the Holocrypt's join keeps from the
  /// stay it leaves. `quests` is the quest log the character holds
  /// (genesis_prime/character/quest/quest_log), which the Holocrypt's join keeps from the
  /// stay it leaves as well. `action_sets` is the slots of the bars the character saved
  /// in the ability builder (genesis_prime/character/ability/limited_action_set): the store's rows at a
  /// play, the stay's own bars written as rows at the Holocrypt's join, which `joined` reads
  /// against the loadout the map answers with. `buyback` is the list the player has to buy back
  /// (genesis_prime/character/vendor/vendor_sale): a play starts it empty and the Holocrypt's join
  /// keeps the stay's own, as the client keeps its Buyback tab across the world
  /// change (only a 0xBC replaces it).
  /// `hidden` is the visibility prerequisites of the world
  /// that fail for the character as it enters (genesis_prime/shared/quest/visibility
  /// `hidden_at_entry`), which the Join names and the connection then holds.
  Joining(
    character: Character,
    place: Place,
    moving: Bool,
    saves: character.Saves,
    /// Whose home the place is on, when it is a plot of another player's.
    visiting: visit.Visit,
    /// At the Holocrypt's join, the character's address and its barrier, which it keeps (a held
    /// frame, an intent unsettled) through the join until the new unit is attached
    /// (`character_rule.attached`); a play has none and starts a barrier of its own.
    previous: Option(#(CharacterAddress, Barrier)),
    saved_health: Option(Int),
    experience: Int,
    rest_experience: Int,
    path_experience: store.PathExperience,
    unlocked_paths: Int,
    path_missions: List(store.HeldPathMission),
    path_changed_at: Option(Int),
    items: List(store.HeldItem),
    currencies: Currencies,
    standings: Standings,
    account_currencies: AccountCurrencies,
    quests: QuestLog,
    action_sets: store.ActionSets,
    /// The crafting recipes the character holds, TradeskillSchematic2 ids judged at the load
    /// (genesis_prime/character/tradeskill/schematic_book `judged`); a map change keeps the
    /// stay's own.
    schematics: Set(Int),
    collected: List(ability_book.Collected),
    /// The tradeskills the character holds, as the store held them; a map change keeps the
    /// stay's own.
    tradeskills: List(store.HeldTradeskill),
    /// The talents the character picked; a map change keeps the stay's own.
    talent_picks: List(store.HeldTalent),
    /// The achievement entries the character holds, as the store held them; a map change keeps
    /// the stay's own.
    achievements: List(store.HeldAchievement),
    /// The titles the character holds, as the store held them; a map change keeps the stay's own.
    titles: List(store.HeldTitle),
    /// The supply satchel's counts as the store held them; a map change keeps the stay's own.
    materials: List(store.HeldMaterial),
    /// The ignored and rival entries the character holds, as the store held them; a map change
    /// keeps the stay's own.
    friendships: List(store.HeldFriendship),
    friends: friend_status.State,
    neighbouring: neighbour_invite.State,
    status: own_status.State,
    /// The friend invites the character holds and has sent; a map change keeps them, a play
    /// starts with none.
    invites: Invites,
    /// The group the client shows and the watch on the groups service; a map change keeps
    /// them, a play starts with none.
    group: group.State,
    /// The guild the client shows and the watch on the guilds service, kept the same way.
    guild: guild.State,
    /// The custom channels the client holds, kept the same way.
    channels: custom_channels.State,
    /// The count of /who requests and the row the who index was last told; a map change keeps
    /// them, a play starts with none.
    who: who_list.State,
    /// The reward track rows the character holds that the tables allow, as the store held them at
    /// login and as a claim saved them since (`contract_track.judged`): the claim judges against
    /// them.
    reward_tracks: List(store.HeldRewardTrack),
    /// The account's daily login row as the store held it at login, as the character keeps it.
    daily_login: store.HeldDailyLogin,
    /// The GenericUnlockEntry ids the account holds as the store held them: the character keeps
    /// them and a play's 0x981 is built from them.
    generic_unlocks: Set(Int),
    wardrobe: costume.Wardrobe,
    account_items: List(store.HeldAccountItem),
    /// The account's stored entitlement counts, by Entitlement id.
    account_entitlements: Dict(Int, Int),
    /// The TaxiNode ids the character has unlocked, as the store held them, in id order: the
    /// character keeps them and a play's 0x188 is built from them.
    taxi_nodes: List(Int),
    /// The residence the character holds, as the store held it; a map change keeps the stay's own.
    residence: Option(store.HeldResidence),
    privacy: ResidencePrivacyLevel,
    /// The decor of that residence, placed or in the crate, as the store held it.
    decor: List(store.HeldDecor),
    /// The grid craft the character holds, as the store held it; a map change keeps
    /// the stay's own.
    current_craft: Option(store.CurrentCraft),
    /// The centres the store holds of hidden variants, by TradeskillSchematic2 id.
    hidden_centres: Dict(Int, GridPoint),
    /// The BindPoint id the character holds and 0x25E told the client, judged at the load
    /// (genesis_prime/character/bind_point_held); a map change keeps the stay's own.
    bind_point_id: Int,
    buyback: Buyback,
    /// The loot holder the stay carries into the new world: a play starts it empty, and a map
    /// change keeps only its count of loot ids given, so an id the client may still know is not
    /// given to a new drop (genesis_prime/character/loot_holder `cleared`).
    loot_holder: Holder,
    pvp_flag: pvp_flag.Flag,
    map: MapId,
    entry: Entry,
    hidden: Set(PrerequisiteId),
  )
}

/// Which way the player comes into a world: a play from character select, which
/// the client starts a new game object for and so needs its 0x25E (the frame,
/// built before the map is asked), or a join from inside the world (the Holocrypt, a
/// departures landing, a `!go`), a 0xAD on the same game object, which sends none
/// and may carry one system line (`told`) for the connection to write after the
/// chat burst. A play also holds the 0x07D3 built from the character's reward tracks.
type Entry {
  PlayEntry(
    character_state: Frame,
    reward_tracks: Frame,
    /// The PathReward rows the store's ledger holds for the character.
    path_rewards: List(Int),
  )
  InWorldEntry(
    completing: List(Int),
    events_won: List(character.Won),
    hobbies_owed: List(store.HeldTradeskill),
    titles_owed: List(Int),
    recipes_owed: List(Int),
    path_rewards: path_reward.Owing,
    stands: character.Stands,
    home_asked: Bool,
    told: Option(String),
  )
}

/// What the store's read of the character leads to.
pub type Loaded {
  /// The map is asked to take the player, or the copy of a dungeon it was saved in whether it
  /// is in use.
  Join(state: State, effects: List(Effect))
  /// The store is asked to store the charges of the items the load found with none; its
  /// answer comes back to `loaded`, which then goes on to the join.
  Fill(state: State, effects: List(Effect))
  /// The character is not entered; character select refuses the play.
  Refused(character_id: Int, warning: String)
  /// The character's saved quest log holds an entry the client would refuse, or a spell it
  /// collected has no Spell4 row, which no gift can store (`spell_plan.plans_collected`). Only
  /// the server writes these rows, so it is a bug of the server's, and nothing
  /// repairs the row: the connection is ended and the text is logged as an error.
  Fault(text: String)
}

/// What a join starts its unit from beside the character: the play the link numbered (a
/// play's character is named by it, and a map change keeps the earlier one), the counters of
/// the connection's life the unit goes on from, and the base seed of its random stream.
pub type Origin {
  Origin(
    play: Int,
    move_seq: Int,
    report_seq: Int,
    unrelayed_logged: Set(Int),
    sprint_setting: Int,
    /// The charges the connection's last unit left (`unit_carried`), which a join from inside
    /// the world takes on.
    charges: Book,
    /// Whether the connection's last unit left a camp running, which a join from inside the
    /// world takes on.
    camping: Bool,
    /// The base seed of the unit's random stream: the connection's own, from which the unit
    /// derives its stream for its stay (`unit/state` `stream_label`).
    seed: BitArray,
    /// The connection's count of unit starts, this one included (`Session.starts`): the label of
    /// the unit's stream under the base seed (`unit/state` `stream_label`).
    stay: Int,
    /// The accept ordinal of the connection, by which the unit finds its player's script
    /// (genesis_prime/unit/start `UnitLaunch`).
    ordinal: Int,
    /// The time of the connection's input that asks the map to join: the unit's start takes
    /// it (genesis_prime/unit/start `UnitLaunch`).
    stamp: Now,
  )
}

/// What a join starts its unit from beside the character, built from what the rows and the
/// tables give and nothing of the map's answer: the character's items, gear, bars and revisions,
/// the visibility it fails, who it is, the quests as loaded (the login's settle comes with
/// `Begin`), the counters and the base seed of the unit's random stream. `Error(Nil)` when the
/// tables hold no row the start needs.
pub fn start_at_join(
  state state: State,
  tables tables: table_store.Tables,
  origin origin: Origin,
) -> Result(UnitStart, Nil) {
  result.replace_error(start_or_fault(state:, tables:, origin:), Nil)
}

/// `start_at_join` with the sentence that says why the start cannot be built, which ends the
/// connection with an error line: the one sentence of a saved action row the table's checks
/// refuse (`ActionSlotFault`), or of a class and faction with no Novice set.
fn start_or_fault(
  state state: State,
  tables tables: table_store.Tables,
  origin origin: Origin,
) -> Result(UnitStart, StartFault) {
  case state {
    Joining(
      character:,
      place:,
      moving:,
      saves:,
      previous:,
      saved_health:,
      items:,
      quests:,
      action_sets:,
      schematics:,
      collected:,
      tradeskills:,
      achievements:,
      generic_unlocks:,
      wardrobe:,
      bind_point_id:,
      entry:,
      hidden:,
      group:,
      ..,
    ) -> {
      use loadout <- result.try(
        loadout.of(
          tables:,
          class_id: character.class_id,
          faction_id: character.faction_id,
        )
        |> result.replace_error(
          NoNoviceSet(character_id: character_number(character)),
        ),
      )
      let book = ability_book.book(tables:, loadout:, level: character.level)
      use judged <- result.try(
        judged_bars(
          tables:,
          character:,
          book:,
          gates: ability_book.gates(loadout:, level: character.level),
          rows: action_sets,
        )
        |> result.map_error(fn(error) {
          ActionRow(character_id: character_number(character), error:)
        }),
      )
      let #(address, carried) = attachment(previous:, play: origin.play)
      Ok(unit_start_of(
        character:,
        address:,
        revisions: carried.sent,
        entry:,
        place:,
        return_place: saves.return_place,
        saved_health:,
        moving:,
        hidden:,
        bind_point_id:,
        bars: limited_action_set.held_bars(
          saved: judged.saved,
          class_bar: loadout.abilities,
        ),
        quests: character.quests_copy(quests:, buttons: set.new()),
        items:,
        schematics:,
        collected:,
        generic_unlocks:,
        looks: wardrobe.looks,
        worn: gear.of_dressed(
          tables:,
          items:,
          level: character.level,
          costume: costume.worn_costume(wardrobe:),
        ),
        tradeskill_tiers: tradeskill_book.tiers(book: tradeskills, tables:),
        achievements: achievement_book.view(tables:, held: achievements),
        group_id: group.held_id(group:),
        origin:,
      ))
    }
    Loading(..) | Placing(..) | Finding(..) | Filling(..) -> Error(NoJoin)
  }
}

/// Why the start of a join's unit cannot be built.
pub type StartFault {
  /// No Novice set holds the character's class and faction.
  NoNoviceSet(character_id: Int)
  /// A saved action slot, tier or AMP row is outside the table's checks.
  ActionRow(character_id: Int, error: limited_action_set.RowError)
  /// The entry is not at a join.
  NoJoin
}

/// The sentence that ends the connection for a start that cannot be built, naming the character
/// and the row. `what` is the kind of entry (`a play`, `a move`).
pub fn describe_fault(fault fault: StartFault, what what: String) -> String {
  case fault {
    NoNoviceSet(character_id:) ->
      what
      <> " of character "
      <> int.to_string(character_id)
      <> ", whose class and faction hold no Novice set"
    ActionRow(character_id:, error:) ->
      what
      <> " of character "
      <> int.to_string(character_id)
      <> ", whose saved action slots, tiers or AMPs hold a row the table's checks cannot: "
      <> limited_action_set.describe_row(error:)
    NoJoin -> what <> " that is no join"
  }
}

/// The start of a unit from the pieces both builders of it hold.
fn unit_start_of(
  character character: Character,
  address address: CharacterAddress,
  revisions revisions: copy.Revisions,
  entry entry: Entry,
  place place: Place,
  return_place return_place: Option(Place),
  saved_health saved_health: Option(Int),
  moving moving: Bool,
  hidden hidden: Set(PrerequisiteId),
  bind_point_id bind_point_id: Int,
  bars bars: copy.Bars,
  quests quests: copy.Quests,
  items items: List(store.HeldItem),
  schematics schematics: Set(Int),
  collected collected: List(ability_book.Collected),
  generic_unlocks generic_unlocks: Set(Int),
  looks looks: Set(Int),
  worn worn: gear.Gear,
  tradeskill_tiers tradeskill_tiers: Dict(Int, Int),
  achievements achievements: Dict(Int, AchievementEntry),
  group_id group_id: Int,
  origin origin: Origin,
) -> UnitStart {
  UnitStart(
    character: address,
    identity: Identity(
      race_id: character.race_id,
      class_id: character.class_id,
      faction_id: character.faction_id,
      gender: character.gender,
    ),
    arrival: arrival_of(entry:),
    place:,
    return_place:,
    saved_health:,
    moving:,
    hidden:,
    bind_held: bind_point_id != 0,
    bars:,
    quests:,
    items:,
    schematics:,
    collected:,
    generic_unlocks:,
    looks:,
    gear: worn,
    path: character.path,
    tradeskill_tiers:,
    achievements:,
    group_id:,
    revisions:,
    move_seq: origin.move_seq,
    report_seq: origin.report_seq,
    unrelayed_logged: origin.unrelayed_logged,
    sprint_setting: origin.sprint_setting,
    charges: case arrival_of(entry:) {
      ArrivesFromWorld -> origin.charges
      ArrivesFromPlay -> ability_charges.new()
    },
    camping: arrival_of(entry:) == ArrivesFromWorld && origin.camping,
    seed: origin.seed,
    stay: origin.stay,
  )
}

/// What the map's answer to the join leads to.
pub type Joined {
  /// The player is in the world: what it keeps, and the messages that put it
  /// there, and the system line to write after them and the chat burst, when the
  /// entry carries one.
  InTheWorld(
    character: CharacterState,
    /// The system line to write after the entry burst and the chat burst, when the entry
    /// carries one.
    told: Option(String),
    /// What the unit starts from beside the map's answer (`placement`).
    start: UnitStart,
    placement: Placement,
    /// The character's frames of the entry, between the unit's 0x19B and its 0x636
    /// (`Begin`).
    block: List(Frame),
    /// The warnings of the entry, for the log.
    warnings: List(String),
  )
  /// The map refused the character (`map_message.NotJoined`); character select refuses
  /// the play, as it does for a character with no saved place.
  NotInTheWorld(character_id: Int, warning: String)
  /// The tables have no Base Health row for the character's level, so its maximum
  /// health is unknown: no unit of it is made, the connection is ended and the text,
  /// which names the level, is logged as an error.
  GearFault(text: String)
  /// The character's saved action slots hold a row the table's checks cannot hold, which
  /// the load never gives: no unit of it is made, the connection is ended and the text,
  /// which names the row, is logged as an error.
  ActionSlotFault(text: String)
  /// The unit of the join did not start (`map_message.UnitFailedToStart`): the connection is
  /// ended with an error and the text, which names the supervisor's reason, is logged as one. It
  /// is the server's failure, so the play is not refused as for `NotInTheWorld`.
  UnitNotStarted(text: String)
}

/// The frames among an entry's effects, in order.
pub fn frames_of(effects effects: List(Effect)) -> List(Frame) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Send(frame:) -> Ok(frame)
      _ -> Error(Nil)
    }
  })
}

/// The warnings among an entry's effects, in order.
pub fn warnings_of(effects effects: List(Effect)) -> List(String) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Warn(text:) -> Ok(text)
      _ -> Error(Nil)
    }
  })
}

/// The process whose answer world entry waits for, for the log line of an ask
/// that gets none.
pub type Awaiting {
  AwaitingStore
  AwaitingMap
  /// The copy of a dungeon the character was saved in.
  AwaitingCopy
  /// The home the character was saved on.
  AwaitingHome
}

/// The client's request to play, 0x07DD, read for this account: the store is
/// asked for the character.
pub fn take(
  account_id account_id: AccountId,
  request request: PlayCharacter,
  now_unix_ms now_unix_ms: Int,
) -> #(State, List(Effect)) {
  #(
    Loading(account_id:, character_id: store.character_id(request.character_id)),
    [
      AskStore(request: store.LoadCharacter(
        account_id:,
        character_id: store.character_id(request.character_id),
        now_unix_ms:,
      )),
    ],
  )
}

/// The group feature's state of the character the map is asked to take; `Error(Nil)` while
/// the store is asked, when none is held yet.
pub fn group_held(entry entry: State) -> Result(group.State, Nil) {
  case entry {
    Joining(group:, ..) -> Ok(group)
    Loading(..) | Placing(..) | Finding(..) | Filling(..) -> Error(Nil)
  }
}

/// As `group_held`, for the custom channels feature, with the character it is of and its name.
pub fn channels_held(
  entry entry: State,
) -> Result(#(custom_channels.State, store.CharacterId, String), Nil) {
  case entry {
    Joining(channels:, character:, ..) ->
      Ok(#(channels, character.character_id, character.name))
    Loading(..) | Placing(..) | Finding(..) | Filling(..) -> Error(Nil)
  }
}

/// As `group_held`, for the guild feature, with the character it is of.
pub fn guild_held(
  entry entry: State,
) -> Result(#(guild.State, store.CharacterId), Nil) {
  case entry {
    Joining(guild:, character:, ..) -> Ok(#(guild, character.character_id))
    Loading(..) | Placing(..) | Finding(..) | Filling(..) -> Error(Nil)
  }
}

/// As `group_held`, for the invite to be neighbours the character holds, with the character as
/// the tell of its end names it.
pub fn neighbour_invite_held(
  entry entry: State,
) -> Result(#(neighbour_invite.State, neighbour_tell.Sender), Nil) {
  case entry {
    Joining(neighbouring:, character:, ..) ->
      Ok(#(
        neighbouring,
        neighbour_tell.Sender(
          character_id: character_number(character),
          name: character.name,
        ),
      ))
    Loading(..) | Placing(..) | Finding(..) | Filling(..) -> Error(Nil)
  }
}

/// As `group_held`, for the friend invites the character holds and has sent.
pub fn invites_held(entry entry: State) -> Result(Invites, Nil) {
  case entry {
    Joining(invites:, ..) -> Ok(invites)
    Loading(..) | Placing(..) | Finding(..) | Filling(..) -> Error(Nil)
  }
}

/// The place save of a character whose map refused its join: what the next stay's first save
/// would hold, at the place it was to enter. A move saves nothing itself, so this is the last
/// that can write what the character did since its last save.
pub fn refused_save(
  entry entry: State,
  account_id account_id: AccountId,
  tables tables: table_store.Tables,
  now now: Now,
) -> Result(store.MoveRequest, Nil) {
  case entry {
    Joining(
      character:,
      place:,
      saves:,
      visiting:,
      saved_health:,
      experience:,
      rest_experience:,
      path_experience:,
      items:,
      quests:,
      action_sets:,
      daily_login:,
      map:,
      ..,
    ) -> {
      let #(_, save) =
        character.save(
          saves: Saves(..saves, copy: saved_copy(tables:, map:, visiting:)),
          account_id:,
          character_id: character.character_id,
          saved_at_unix_ms: step.unix_milliseconds(now:),
          place: start_place.within_the_worlds_box(place),
          health: saved_health,
          experience:,
          rest_experience:,
          path_experience:,
          level: character.level,
          quests: quest_log.rows(log: quests, now_ms: now.monotonic_ms),
          action_sets:,
          daily_login:,
          wear: wear.to_save(tables:, items:),
        )
      Ok(save)
    }
    Loading(..) | Placing(..) | Finding(..) | Filling(..) -> Error(Nil)
  }
}

/// Whose answer is awaited.
pub fn awaiting(state state: State) -> Awaiting {
  case state {
    Loading(..) | Filling(..) -> AwaitingStore
    Joining(..) -> AwaitingMap
    Placing(..) -> AwaitingCopy
    Finding(..) -> AwaitingHome
  }
}

/// The answer to the ask about the saved copy: in use, the character enters it at its saved
/// place; else it enters at the dungeon's return place. With no copy asked about, it is none
/// this module asked for and gives an `Error`.
pub fn copy_answered(
  state state: State,
  in_use in_use: Bool,
) -> Result(Loaded, Nil) {
  case state {
    Placing(copy:, place:, outside:, enter:) ->
      Ok(case in_use {
        True -> enter(place, Some(copy))
        False -> enter(outside, None)
      })
    _ -> Error(Nil)
  }
}

/// The answer to the ask of the home a saved place names, `None` when the store gave none.
pub fn home_answered(
  state state: State,
  answer answer: Option(store.HomeAnswer),
  bind_places bind_places: Dict(Int, Place),
) -> Result(Loaded, Nil) {
  case state {
    Finding(then:) -> Ok(then(answer, bind_places))
    _ -> Error(Nil)
  }
}

/// A play whose saved place lies on a plot goes on once the store says whose home it is. The
/// player is back on that home while it is still there and lets the player in. Otherwise it
/// arrives on its own plot, and with no home of its own it goes where the exit pad would
/// take it. A place kept in a dungeon leads outside it, as a save with no copy does.
fn at_the_saved_home(
  tables tables: table_store.Tables,
  character character: Character,
  place saved: Place,
  residence residence: Option(store.HeldResidence),
  instance instance: Int,
  return_place return_place: Option(Place),
  bind_point_id bind_point_id: Int,
  saved_at_unix_ms saved_at_unix_ms: Int,
  enter enter: fn(Place, Option(MapId), visit.Visit) -> Loaded,
) -> Loaded {
  let then = fn(answer, bind_places) {
    let at_home = fn(place, held) { enter(place, held, visit.NotVisiting) }
    let lets_in = case answer {
      Some(store.HomeFound(home:, ignored:, level:, link:)) ->
        privacy.may_enter(
          home:,
          reader: character.character_id,
          ignored:,
          level:,
          link:,
        )
        |> result.replace(home)
        |> option.from_result
      _ -> None
    }
    case lets_in, residence {
      Some(home), _ ->
        enter(
          house_door.visitor_entry_place(
            tables:,
            residence: home.residence,
            saved:,
          ),
          None,
          visit.Entering(home:),
        )
      None, Some(_) -> at_home(skyplot_property.skyplot(tables).entry, None)
      None, None ->
        case
          plot_exit.way_off(
            held: return_place,
            bind_point_id:,
            faction_id: character.faction_id,
            bind_places:,
          )
        {
          Error(Nil) ->
            Fault(
              text: "a play of character "
              <> int.to_string(store.character_id_number(character.character_id))
              <> ", saved on a home that is gone, finds no place to go to",
            )
          Ok(place) ->
            at_the_saved_copy(
              tables:,
              place:,
              copy: None,
              saved_at_unix_ms:,
              faction: Faction2Id(character.faction_id),
              return_place:,
              enter: at_home,
            )
        }
    }
  }
  Join(state: Finding(then:), effects: [
    AskHome(request: store.FindHome(
      by: store.ByResidence(residence_id: instance),
      reader: character.character_id,
    )),
  ])
}

/// The character saved at `place`, at `saved_at_unix_ms`, goes on by `enter`. A place in a
/// built dungeon is entered only in the copy it was saved in while that copy is in use and is
/// the run of that save, which is asked first; with no saved copy the character enters at the
/// dungeon's return place.
fn at_the_saved_copy(
  tables tables: table_store.Tables,
  place place: Place,
  copy copy: Option(Int),
  saved_at_unix_ms saved_at_unix_ms: Int,
  faction faction: Faction2Id,
  return_place return_place: Option(Place),
  enter enter: fn(Place, Option(MapId)) -> Loaded,
) -> Loaded {
  case dungeon.by_world(tables:, world_id: start_place.world_id(place)) {
    Error(Nil) -> enter(place, None)
    Ok(built) ->
      case
        dungeon.return_place(
          tables:,
          dungeon: built,
          faction:,
          kept: return_place,
        ),
        copy
      {
        Error(Nil), _ ->
          Fault(
            text: "the tables hold no return place for the dungeon of world "
            <> int.to_string(built.world_id),
          )
        Ok(outside), None -> enter(outside, None)
        Ok(outside), Some(instance) -> {
          let copy = MapId(world_id: built.world_id, instance:)
          let message =
            map_message.InUse(saved_at_unix_ms: Some(saved_at_unix_ms))
          Join(state: Placing(copy:, place:, outside:, enter:), effects: [
            AskCopy(map: copy, message:),
          ])
        }
      }
  }
}

/// The store's answer to `take`'s ask: the map is asked to take the
/// character at its saved world, or the play is refused, for
/// a character the account does not have, one with no saved place or one whose
/// level has no XpPerLevel row (`character_state.frame`). A load that holds items with no
/// charges recorded (`store.UnsetItem`) first asks the store to store each one's row charges
/// (`Fill`), and the answer to that ask takes the same road on; a fill the store did not
/// change (a later login took the character, or the rows were not unset) refuses the play, so
/// no entry goes on with charges the database does not hold. With no read asked for, it is
/// none this module asked for and gives an `Error`. The objects the saved quest log remembers
/// as used whose spawn the loaded world's `stored` spawns lost are dropped, and the entry's
/// effects begin with one warning that lists them (`quest_log.without_lost_spawns`). The
/// rested pool the character enters with is its saved pool and the time away `now` counts since
/// the saved time of the load (`experience.accrued`), never a clock this machine reads for it.
/// The saved time was written from a recorded clock by the create and by each save; only a
/// character that existed before migration 0071 holds a time the database's clock set (the
/// migration's moment, the least it was away).
pub fn loaded(
  state state: State,
  answer answer: store.WorldAnswer,
  connection connection: ConnectionId,
  tables tables: table_store.Tables,
  visibility visibility: Dict(Int, List(Prerequisite)),
  spawns spawns: LoadedSpawns,
  invite_numbers invite_numbers: friend_invite.Numbers,
  next_group_watch next_group_watch: Int,
  next_guild_invite next_guild_invite: Int,
  last_channel_entry last_channel_entry: Int,
  origin origin: Origin,
  now now: Now,
) -> Result(Loaded, Nil) {
  case state, answer {
    Loading(character_id:, ..), store.NotTheAccounts -> {
      let character_id = store.character_id_number(character_id)
      Ok(Refused(
        character_id:,
        warning: "a play of character "
          <> int.to_string(character_id)
          <> ", which the account does not have",
      ))
    }
    Loading(account_id:, character_id:),
      store.CharacterLoaded(
        character:,
        session_epoch:,
        saved_health:,
        saved_experience:,
        items:,
        unset:,
        currencies:,
        quests:,
        action_sets:,
        reputations:,
        schematics:,
        collected: stored_collected,
        reward_tracks:,
        bind_point_id:,
        account_currencies: held_account_currencies,
        tradeskills:,
        talent_picks:,
        current_craft:,
        hidden_centres:,
        achievements:,
        path_missions:,
        path_rewards:,
        titles:,
        materials:,
        friendships:,
        friend_cards:,
        neighbours: held_neighbours,
        daily_login:,
        generic_unlocks:,
        wardrobe: stored_wardrobe,
        account_items:,
        account_entitlements:,
        own_status: stored_status,
        taxi_nodes:,
        residence:,
        privacy:,
        decor:,
        rest_experience: saved_rest_experience,
        path_experience:,
        unlocked_paths:,
        path_changed_at:,
        saved_at_unix_ms:,
        return_place:,
        copy:,
      )
    -> {
      let friends =
        friend_status.loaded(cards: list.append(
          friend_cards,
          list.map(held_neighbours, fn(neighbour) { neighbour.card }),
        ))
      let neighbouring = neighbour_invite.loaded(held: held_neighbours)
      let status = own_status.loaded(stored: stored_status)
      let wardrobe = costume.loaded(held: stored_wardrobe)
      let generic_unlocks = set.from_list(generic_unlocks)
      let account_entitlements =
        account_entitlement.stored_counts(held: account_entitlements)
      let hidden_centres = discovery.stored_centres(held: hidden_centres)
      // The time away is counted on the recorded clock the caller holds: a saved time after
      // it gives a negative number, which is under the grace and earns nothing.
      let rest_experience =
        experience.accrued(
          tables:,
          level: character.level,
          pool: saved_rest_experience,
          offline_seconds: { step.unix_milliseconds(now:) - saved_at_unix_ms }
            / 1000,
        )
      Ok(case character.place {
        None ->
          Refused(
            character_id: store.character_id_number(character_id),
            warning: "a play of character "
              <> int.to_string(store.character_id_number(character_id))
              <> ", which has no saved place",
          )
        Some(place) ->
          case
            quest_log.from_rows(rows: quests, tables:)
            |> result.map(quest_log.without_lost_spawns(log: _, spawns:)),
            ability_book.collected_of(tables:, stored: stored_collected)
          {
            _, Error(spell4_id) ->
              Fault(
                text: "a play of character "
                <> int.to_string(store.character_id_number(character_id))
                <> ", which collected the spell "
                <> int.to_string(spell4_id)
                <> " that has no Spell4 row",
              )
            Error(refused), _ ->
              Fault(
                text: "a play of character "
                <> int.to_string(store.character_id_number(character_id))
                <> ", whose saved quest log the client would refuse: "
                <> quest_log.describe(refused:),
              )
            Ok(#(log, lost)), Ok(collected) ->
              case unset {
                [] ->
                  joining_a_play(
                    character:,
                    place:,
                    return_place:,
                    copy:,
                    saved_at_unix_ms:,
                    session_epoch:,
                    saved_health:,
                    saved_experience:,
                    rest_experience:,
                    path_experience:,
                    unlocked_paths:,
                    path_missions:,
                    path_rewards:,
                    path_changed_at:,
                    items:,
                    currencies: currency.from_held(held: currencies),
                    standings: reputation_standing.from_held(held: reputations),
                    account_currencies: account_currency.from_held(
                      held: held_account_currencies,
                    ),
                    quests: log,
                    lost:,
                    action_sets:,
                    schematics:,
                    collected:,
                    reward_tracks:,
                    tradeskills:,
                    talent_picks:,
                    achievements:,
                    titles:,
                    materials:,
                    friendships:,
                    friends:,
                    neighbouring:,
                    status:,
                    daily_login:,
                    generic_unlocks:,
                    wardrobe:,
                    account_items:,
                    account_entitlements:,
                    taxi_nodes:,
                    residence:,
                    privacy:,
                    decor:,
                    current_craft:,
                    hidden_centres:,
                    bind_point_id:,
                    connection:,
                    tables:,
                    visibility:,
                    invite_numbers:,
                    next_group_watch:,
                    next_guild_invite:,
                    last_channel_entry:,
                    origin:,
                  )
                _ ->
                  charges_asked(
                    account_id:,
                    character:,
                    place:,
                    return_place:,
                    copy:,
                    saved_at_unix_ms:,
                    session_epoch:,
                    saved_health:,
                    saved_experience:,
                    rest_experience:,
                    path_experience:,
                    unlocked_paths:,
                    path_missions:,
                    path_rewards:,
                    path_changed_at:,
                    items:,
                    unset:,
                    currencies: currency.from_held(held: currencies),
                    standings: reputation_standing.from_held(held: reputations),
                    account_currencies: account_currency.from_held(
                      held: held_account_currencies,
                    ),
                    quests: log,
                    lost:,
                    action_sets:,
                    schematics:,
                    collected:,
                    reward_tracks:,
                    tradeskills:,
                    talent_picks:,
                    achievements:,
                    titles:,
                    materials:,
                    friendships:,
                    friends:,
                    neighbouring:,
                    status:,
                    daily_login:,
                    generic_unlocks:,
                    wardrobe:,
                    account_items:,
                    account_entitlements:,
                    taxi_nodes:,
                    residence:,
                    privacy:,
                    decor:,
                    current_craft:,
                    hidden_centres:,
                    bind_point_id:,
                    tables:,
                  )
              }
          }
      })
    }
    Filling(
      character:,
      place:,
      return_place:,
      copy:,
      saved_at_unix_ms:,
      session_epoch:,
      saved_health:,
      saved_experience:,
      rest_experience:,
      path_experience:,
      unlocked_paths:,
      path_missions:,
      path_rewards:,
      path_changed_at:,
      items:,
      currencies:,
      standings:,
      account_currencies:,
      quests:,
      action_sets:,
      schematics:,
      collected:,
      reward_tracks:,
      tradeskills:,
      talent_picks:,
      achievements:,
      titles:,
      materials:,
      friendships:,
      friends:,
      neighbouring:,
      status:,
      daily_login:,
      generic_unlocks:,
      wardrobe:,
      account_items:,
      account_entitlements:,
      taxi_nodes:,
      residence:,
      privacy:,
      decor:,
      current_craft:,
      hidden_centres:,
      bind_point_id:,
      ..,
    ),
      store.ChargesFilled(answer:)
    ->
      Ok(case answer {
        // The fill that came before this answer carried the warning of the dropped objects.
        store.ItemsSaved ->
          joining_a_play(
            character:,
            place:,
            return_place:,
            copy:,
            saved_at_unix_ms:,
            session_epoch:,
            saved_health:,
            saved_experience:,
            rest_experience:,
            path_experience:,
            unlocked_paths:,
            path_missions:,
            path_rewards:,
            path_changed_at:,
            items:,
            currencies:,
            standings:,
            account_currencies:,
            quests:,
            lost: [],
            action_sets:,
            schematics:,
            collected:,
            reward_tracks:,
            tradeskills:,
            talent_picks:,
            achievements:,
            titles:,
            materials:,
            friendships:,
            friends:,
            neighbouring:,
            status:,
            daily_login:,
            generic_unlocks:,
            wardrobe:,
            account_items:,
            account_entitlements:,
            taxi_nodes:,
            residence:,
            privacy:,
            decor:,
            current_craft:,
            hidden_centres:,
            bind_point_id:,
            connection:,
            tables:,
            visibility:,
            invite_numbers:,
            next_group_watch:,
            next_guild_invite:,
            last_channel_entry:,
            origin:,
          )
        store.ItemsNotSaved ->
          Refused(
            character_id: character_number(character),
            warning: "a play of character "
              <> int.to_string(character_number(character))
              <> ", whose items' charges the store did not change: a later login took the character, or the rows already held charges",
          )
        store.SaveRefused(constraint:) ->
          Fault(
            text: "a play of character "
            <> int.to_string(character_number(character))
            <> ", whose items' charges the database refused for "
            <> constraint,
          )
        store.ItemMade(..)
        | store.StacksMade(..)
        | store.Bought(..)
        | store.Sold(..)
        | store.TurnedIn(..)
        | store.DailyLoginClaimed(..)
        | store.RewardTrackClaimed(..)
        | store.RewardTrackAlreadyClaimed(..)
        | store.DailyLoginAlreadyClaimed(..)
        | store.CurrencySet(..) ->
          panic as "the store answers a fill of charges only with ItemsSaved, ItemsNotSaved or SaveRefused"
      })
    Loading(..), store.ChargesFilled(..)
    | Filling(..), store.CharacterLoaded(..)
    | Filling(..), store.NotTheAccounts
    | Placing(..), _
    | Finding(..), _
    | Joining(..), _
    -> Error(Nil)
  }
}

/// The character's id as the number the log lines name it by.
fn character_number(character: Character) -> Int {
  store.character_id_number(character.character_id)
}

/// The character the reward tracks are chosen for.
fn track_owner(character character: Character) -> TrackOwner {
  TrackOwner(
    character_number: character_number(character),
    class_id: character.class_id.value,
    faction_id: character.faction_id,
  )
}

/// The items by location, then bag index, the order the client is sent them in.
fn in_sending_order(items: List(store.HeldItem)) -> List(store.HeldItem) {
  list.sort(items, fn(first, second) {
    int.compare(first.location, second.location)
    |> order.break_tie(int.compare(first.bag_index, second.bag_index))
  })
}

/// The ask for the charges of the loaded items that hold none: each gets its row's charges
/// (`item_property.max_charges`, 0 for a row with none or a proxy row) and the store is asked
/// to store them, once, under the character's `session_epoch`. A character with none of
/// them asks nothing (`loaded` joins at once). The items the join goes on with are those the
/// load held and these filled, by location then bag index. A row of an Item2 the tables lack
/// is a `Fault`, as a saved quest the client would refuse is.
fn charges_asked(
  account_id account_id: AccountId,
  character character: Character,
  place place: Place,
  return_place return_place: Option(Place),
  copy copy: Option(Int),
  saved_at_unix_ms saved_at_unix_ms: Int,
  session_epoch session_epoch: store.SessionEpoch,
  saved_health saved_health: Option(Int),
  saved_experience saved_experience: Option(Int),
  rest_experience rest_experience: Int,
  path_experience path_experience: store.PathExperience,
  unlocked_paths unlocked_paths: Int,
  path_missions path_missions: List(store.HeldPathMission),
  path_rewards path_rewards: List(Int),
  path_changed_at path_changed_at: Option(Int),
  items items: List(store.HeldItem),
  unset unset: List(store.UnsetItem),
  currencies currencies: Currencies,
  standings standings: Standings,
  account_currencies account_currencies: AccountCurrencies,
  quests quests: QuestLog,
  lost lost: List(quest_log.Lost),
  action_sets action_sets: store.ActionSets,
  schematics stored_schematics: List(Int),
  collected collected: List(ability_book.Collected),
  reward_tracks held_reward_tracks: List(store.HeldRewardTrack),
  tradeskills tradeskills: List(store.HeldTradeskill),
  talent_picks talent_picks: List(store.HeldTalent),
  achievements achievements: List(store.HeldAchievement),
  titles titles: List(store.HeldTitle),
  materials materials: List(store.HeldMaterial),
  friendships friendships: List(store.HeldFriendship),
  friends friends: friend_status.State,
  neighbouring neighbouring: neighbour_invite.State,
  status status: own_status.State,
  daily_login daily_login: store.HeldDailyLogin,
  generic_unlocks generic_unlocks: Set(Int),
  wardrobe wardrobe: costume.Wardrobe,
  account_items account_items: List(store.HeldAccountItem),
  account_entitlements account_entitlements: Dict(Int, Int),
  taxi_nodes taxi_nodes: List(Int),
  residence residence: Option(store.HeldResidence),
  privacy privacy: ResidencePrivacyLevel,
  decor decor: List(store.HeldDecor),
  current_craft current_craft: Option(store.CurrentCraft),
  hidden_centres hidden_centres: Dict(Int, GridPoint),
  bind_point_id bind_point_id: Int,
  tables tables: table_store.Tables,
) -> Loaded {
  let filled =
    list.try_map(unset, fn(item) {
      item_property.max_charges(tables:, item2_id: item.item2_id.value)
      |> result.map(fn(charges) { store.filled(unset: item, charges:) })
    })
  case filled {
    Error(error) ->
      Fault(
        text: "a play of character "
        <> int.to_string(character_number(character))
        <> ", with an item the tables do not read: "
        <> item_property.describe(error:),
      )
    Ok(filled) ->
      Fill(
        state: Filling(
          account_id:,
          character:,
          place:,
          return_place:,
          copy:,
          saved_at_unix_ms:,
          session_epoch:,
          saved_health:,
          saved_experience:,
          rest_experience:,
          path_experience:,
          unlocked_paths:,
          path_missions:,
          path_rewards:,
          path_changed_at:,
          items: list.append(items, filled) |> in_sending_order,
          currencies:,
          standings:,
          account_currencies:,
          quests:,
          action_sets:,
          schematics: stored_schematics,
          collected:,
          reward_tracks: held_reward_tracks,
          tradeskills:,
          talent_picks:,
          achievements:,
          titles:,
          materials:,
          friendships:,
          friends:,
          neighbouring:,
          status:,
          daily_login:,
          generic_unlocks:,
          wardrobe:,
          account_items:,
          account_entitlements:,
          taxi_nodes:,
          residence:,
          privacy:,
          decor:,
          current_craft:,
          hidden_centres:,
          bind_point_id:,
        ),
        effects: list.append(
          lost_spawns_warned(character_id: character_number(character), lost:),
          [
            AskStore(request: store.FillCharges(
              account_id:,
              character_id: character.character_id,
              session_epoch:,
              fills: list.map(filled, fn(item) {
                store.ItemFill(
                  item_guid: item.item_guid,
                  charges: item.words.charges,
                )
              }),
            )),
          ],
        ),
      )
  }
}

/// The one warning that names the used objects of a character's saved quests the loaded world
/// has no spawn for, or none when there are none.
fn lost_spawns_warned(
  character_id character_id: Int,
  lost lost: List(quest_log.Lost),
) -> List(Effect) {
  case lost {
    [] -> []
    _ -> [
      Warn(
        text: "a play of character "
        <> int.to_string(character_id)
        <> ", whose saved quests remember objects the loaded world has no spawn for, dropped: "
        <> string.join(
          list.map(lost, fn(one) {
            let SpawnId(spawn) = one.spawn_id
            "spawn "
            <> int.to_string(spawn)
            <> " of objective "
            <> int.to_string(one.objective_index)
            <> " of quest "
            <> int.to_string(one.quest_id)
          }),
          ", ",
        ),
      ),
    ]
  }
}

/// The play of a character at its saved place, at the plot's arrival place when the saved one
/// is on a plot and no longer exists (`house_door.entry_place`), or at a departures terminal's
/// landing when the save lies between the terminal's count and its move
/// (`departures.recovered`): the
/// map is asked to take it with its 0x25E ready, or the play is refused for a level with no
/// XpPerLevel row.
/// The entry's effects begin with the warning that names the used objects dropped at the load
/// (`lost`).
fn joining_a_play(
  character character: Character,
  place saved_place: Place,
  return_place return_place: Option(Place),
  copy copy: Option(Int),
  saved_at_unix_ms saved_at_unix_ms: Int,
  session_epoch session_epoch: store.SessionEpoch,
  saved_health saved_health: Option(Int),
  saved_experience saved_experience: Option(Int),
  rest_experience rest_experience: Int,
  path_experience path_experience: store.PathExperience,
  unlocked_paths unlocked_paths: Int,
  path_missions path_missions: List(store.HeldPathMission),
  path_rewards path_rewards: List(Int),
  path_changed_at path_changed_at: Option(Int),
  items items: List(store.HeldItem),
  currencies currencies: Currencies,
  standings standings: Standings,
  account_currencies account_currencies: AccountCurrencies,
  quests quests: QuestLog,
  lost lost: List(quest_log.Lost),
  action_sets action_sets: store.ActionSets,
  schematics stored_schematics: List(Int),
  collected collected: List(ability_book.Collected),
  reward_tracks held_reward_tracks: List(store.HeldRewardTrack),
  tradeskills tradeskills: List(store.HeldTradeskill),
  talent_picks talent_picks: List(store.HeldTalent),
  achievements achievements: List(store.HeldAchievement),
  titles titles: List(store.HeldTitle),
  materials materials: List(store.HeldMaterial),
  friendships friendships: List(store.HeldFriendship),
  friends friends: friend_status.State,
  neighbouring neighbouring: neighbour_invite.State,
  status status: own_status.State,
  daily_login daily_login: store.HeldDailyLogin,
  generic_unlocks generic_unlocks: Set(Int),
  wardrobe wardrobe: costume.Wardrobe,
  account_items account_items: List(store.HeldAccountItem),
  account_entitlements account_entitlements: Dict(Int, Int),
  taxi_nodes taxi_nodes: List(Int),
  residence residence: Option(store.HeldResidence),
  privacy privacy: ResidencePrivacyLevel,
  decor decor: List(store.HeldDecor),
  current_craft current_craft: Option(store.CurrentCraft),
  hidden_centres hidden_centres: Dict(Int, GridPoint),
  bind_point_id stored_bind_point_id: Int,
  connection connection: ConnectionId,
  tables tables: table_store.Tables,
  visibility visibility: Dict(Int, List(Prerequisite)),
  invite_numbers invite_numbers: friend_invite.Numbers,
  next_group_watch next_group_watch: Int,
  next_guild_invite next_guild_invite: Int,
  last_channel_entry last_channel_entry: Int,
  origin origin: Origin,
) -> Loaded {
  let schematics = schematic_book.judged(tables:, stored: stored_schematics)
  let reward_tracks = contract_track.judged(tables:, held: held_reward_tracks)
  let held_account_items =
    account_inventory.judged(tables:, held: account_items)
  let bind_point = bind_point_held.judged(tables:, stored: stored_bind_point_id)
  let place =
    departures.recovered(
      tables:,
      quests: quest_log.view(log: quests),
      place: house_door.entry_place(tables:, residence:, saved: saved_place),
    )
  case
    experience.entering(
      tables:,
      level: character.level,
      saved: saved_experience,
    )
  {
    Error(Nil) -> {
      let character_id = store.character_id_number(character.character_id)
      Refused(
        character_id:,
        warning: "a play of character "
          <> int.to_string(character_id)
          <> ", whose level "
          <> int.to_string(character.level)
          <> " has no XpPerLevel row",
      )
    }
    Ok(experience) -> {
      let frame =
        character_state.frame(
          tables:,
          character:,
          experience:,
          rest_experience:,
          currencies:,
          standings:,
          materials:,
          bind_point: bind_point.held,
          active_action_set: action_sets.active,
          costume_index: wardrobe.worn,
        )
      case
        contract_track.entries(
          tables:,
          owner: track_owner(character:),
          held: reward_tracks.kept,
        )
      {
        Error(unproven) -> {
          let character_id = store.character_id_number(character.character_id)
          Refused(
            character_id:,
            warning: "a play of character "
              <> int.to_string(character_id)
              <> ", whose class and faction the tables give no reward track entry for: "
              <> contract_track.unproven_text(unproven),
          )
        }
        Ok(track_entries) -> {
          let enter = fn(
            place: Place,
            held: Option(MapId),
            visiting: visit.Visit,
          ) {
            case
              joining(
                character:,
                place:,
                held:,
                moving: False,
                saves: Saves(
                  session_epoch:,
                  return_place:,
                  copy: None,
                  save_sequence: 0,
                  asked: None,
                  acknowledged: None,
                ),
                visiting:,
                previous: None,
                saved_health:,
                experience:,
                rest_experience:,
                path_experience:,
                unlocked_paths:,
                path_missions:,
                path_changed_at:,
                items:,
                currencies:,
                standings:,
                account_currencies:,
                quests:,
                action_sets:,
                collected:,
                // The set holds the recipes the client learns for itself at the book's tiers, which the
                // login list leaves out and no store row holds.
                schematics: set.union(
                  schematics.known,
                  tradeskill_book.auto_recipes(book: tradeskills, tables:),
                ),
                tradeskills:,
                talent_picks:,
                achievements:,
                titles:,
                materials:,
                friendships:,
                friends:,
                neighbouring:,
                status:,
                invites: friend_invite.starting(numbers: invite_numbers),
                group: group.starting(next_watch: next_group_watch),
                guild: guild.State(
                  ..guild.starting(next_invite: next_guild_invite),
                  pick: status.stored.nameplate_guild,
                ),
                channels: custom_channels.starting(entry: last_channel_entry),
                who: who_list.new(),
                reward_tracks: reward_tracks.kept,
                daily_login:,
                generic_unlocks:,
                wardrobe:,
                account_items: held_account_items.kept,
                account_entitlements:,
                taxi_nodes:,
                residence:,
                privacy:,
                decor:,
                current_craft:,
                hidden_centres:,
                bind_point_id: bind_point.held,
                buyback: Buyback(next_id: 1, entries: []),
                loot_holder: loot_holder.empty(),
                pvp_flag: pvp_flag.Off,
                connection:,
                entry: PlayEntry(
                  character_state: frame,
                  reward_tracks: contract_track.frame(entries: track_entries),
                  path_rewards:,
                ),
                tables:,
                visibility:,
                origin:,
              )
            {
              Error(fault) ->
                Fault(text: describe_fault(fault:, what: "a play"))
              Ok(#(state, effects)) ->
                Join(
                  state:,
                  effects: list.flatten([
                    lost_spawns_warned(
                      character_id: character_number(character),
                      lost:,
                    ),
                    dropped_rows_warned(
                      character:,
                      holds: "stored recipes",
                      dropped: schematics.dropped,
                      named: fn(dropped) {
                        schematic_book.dropped_text(dropped:)
                      },
                    ),
                    dropped_rows_warned(
                      character:,
                      holds: "stored reward tracks the tables do not allow, which it drops",
                      dropped: reward_tracks.dropped,
                      named: fn(dropped) {
                        contract_track.dropped_text(dropped:)
                      },
                    ),
                    dropped_rows_warned(
                      character:,
                      holds: "stored account items the tables do not allow, which it drops",
                      dropped: held_account_items.dropped,
                      named: fn(dropped) {
                        account_inventory.dropped_text(dropped:)
                      },
                    ),
                    dropped_rows_warned(
                      character:,
                      holds: "a stored bind point the tables do not allow, which it drops",
                      dropped: bind_point.dropped,
                      named: fn(dropped) {
                        bind_point_held.dropped_text(dropped:)
                      },
                    ),
                    effects,
                  ]),
                )
            }
          }
          // A save on a plot names an instance only for another player's home; a player with no
          // home of its own has no plot but another's.
          case
            residence_map.on_a_plot(place: saved_place)
            && { option.is_some(copy) || option.is_none(residence) }
          {
            True ->
              at_the_saved_home(
                tables:,
                character:,
                place: saved_place,
                residence:,
                instance: option.unwrap(copy, 0),
                return_place:,
                bind_point_id: bind_point.held,
                saved_at_unix_ms:,
                enter:,
              )
            False ->
              at_the_saved_copy(
                tables:,
                place:,
                copy:,
                saved_at_unix_ms:,
                faction: Faction2Id(character.faction_id),
                return_place:,
                enter: fn(place, held) { enter(place, held, visit.NotVisiting) },
              )
          }
        }
      }
    }
  }
}

/// The map's answer to `loaded`'s ask: the messages that put the player in
/// the world, in the client's order, then the watch on the run of the map that
/// took it. With no join asked for, it is none this
/// module asked for and gives an `Error`.
pub fn joined(
  state state: State,
  answer answer: map_message.Outgoing,
  realm_id realm_id: Int,
  next_whisper next_whisper: Int,
  numbers numbers: GameNumbers,
  chain chain: tutorial.Chain,
  arrival_objectives arrival_objectives: Set(Int),
  scripts scripts: objective.ScriptRows,
  held_objectives held_objectives: Set(Int),
  tables tables: table_store.Tables,
  given_entitlements given_entitlements: Dict(Int, Int),
  origin origin: Origin,
  now now: Now,
) -> Result(Joined, Nil) {
  case state {
    Joining(
      character:,
      place:,
      moving:,
      saves:,
      visiting:,
      previous:,
      saved_health:,
      experience:,
      rest_experience:,
      path_experience:,
      unlocked_paths:,
      path_missions:,
      path_changed_at:,
      items:,
      currencies:,
      standings:,
      account_currencies:,
      quests:,
      action_sets:,
      schematics:,
      collected:,
      tradeskills:,
      talent_picks:,
      achievements:,
      titles:,
      materials:,
      friendships:,
      friends:,
      neighbouring:,
      status:,
      invites:,
      group:,
      guild:,
      channels:,
      who:,
      reward_tracks:,
      daily_login:,
      generic_unlocks:,
      wardrobe:,
      account_items:,
      account_entitlements:,
      taxi_nodes:,
      residence:,
      privacy:,
      decor:,
      current_craft:,
      hidden_centres:,
      bind_point_id:,
      buyback:,
      loot_holder:,
      pvp_flag:,
      map:,
      entry:,
      hidden:,
    ) -> {
      let items =
        item_refund.marked_at_load(
          items:,
          now_unix_ms: step.unix_milliseconds(now:),
        )
      case answer {
        map_message.Joined(
          unit:,
          loadout:,
          address:,
          incarnation:,
          clock_origin_ms:,
          buildings:,
        ) -> {
          let placement =
            Placement(
              map:,
              address:,
              incarnation:,
              unit:,
              loadout:,
              clock_origin_ms:,
              buildings:,
            )
          let worn =
            gear.of_dressed(
              tables:,
              items:,
              level: character.level,
              costume: costume.worn_costume(wardrobe:),
            )
          let #(market, auction) = markets_at(entry:, now_ms: now.monotonic_ms)
          use max_health <- with_max_health(
            tables:,
            worn:,
            level: character.level,
          )
          let book =
            ability_book.book(tables:, loadout:, level: character.level)
          use judged <- with_saved_bars(
            tables:,
            character:,
            book:,
            gates: ability_book.gates(loadout:, level: character.level),
            rows: action_sets,
          )
          let action_sets = judged.saved
          let unit_id = unit.unit_id
          let #(carried_character, carried) =
            attachment(previous:, play: origin.play)
          // Each join starts a unit that numbers its spends from 1, and an earlier unit's spends are
          // dropped by address, so no spend is answered at a join.
          let spend_answered = 0
          let character_id_number =
            store.character_id_number(character.character_id)
          // The unit starts with the quests as the store loaded them; the login's settle (the
          // reset, the tutorial grant) reaches it with `Begin`, as `sent_quests`.
          let loaded_quests = character.quests_copy(quests:, buttons: set.new())
          let #(quests, buttons, completing, quest_effects) =
            quest_log_sent(
              entry:,
              chain:,
              faction_id: character.faction_id,
              quests:,
              items:,
              materials:,
              tradeskills:,
              place:,
              numbers:,
              arrival_objectives:,
              scripts:,
              held_objectives:,
              tables:,
              now:,
            )
          let bars =
            limited_action_set.held_bars(
              saved: action_sets,
              class_bar: loadout.abilities,
            )
          let quests_copy = character.quests_copy(quests:, buttons:)
          let start =
            unit_start_of(
              character:,
              address: carried_character,
              revisions: carried.sent,
              entry:,
              place:,
              return_place: saves.return_place,
              saved_health:,
              moving:,
              hidden:,
              bind_point_id:,
              bars:,
              quests: loaded_quests,
              items:,
              schematics:,
              collected:,
              generic_unlocks:,
              looks: wardrobe.looks,
              worn:,
              tradeskill_tiers: tradeskill_book.tiers(
                book: tradeskills,
                tables:,
              ),
              achievements: achievement_book.view(tables:, held: achievements),
              group_id: group.held_id(group:),
              origin:,
            )
          // The path episode of the zone the character enters. The 0x6B4 before it empties the
          // client's episodes at every entry, so none is held when the episode is chosen.
          let paths =
            path_log.entry(
              tables:,
              path: character.path,
              world_id: start_place.world_id(place),
              world_zone_id: start_place.world_zone_id(place),
              faction: character.faction_id,
              held: set.new(),
              stored: path_missions,
            )
          // The Challenge log of the zone the character enters.
          let challenged =
            challenge.entered_zone(
              tables:,
              book: challenge.new(),
              owner: track_owner(character:),
              now_ms: now.monotonic_ms,
              world_zone_id: start_place.world_zone_id(place),
            )
          // The block the client is sent between the unit's 0x19B and its 0x636, built at this
          // answer's time: 0x92C, the points, the AMP lists, the flight path nodes at a play, 0x25E
          // at a play, the friendship lists and 0x856 at a play, the quest log, the items, the
          // loadout and the path.
          let block =
            list.flatten([
              [
                // The client reads the properties when a bag is worn and keeps
                // them in a map, so the place of 0x92C is the server's; the
                // frame is sent once per play and join.
                reward_properties_sent(tables:),
                // Before 0x25E, whose handler raises CharacterCreated, when the
                // interface menu's Abilities button reads the points
                // (`lua.Abilities.UpdateInterfaceMenuAlerts`).
                Send(ability_points.frame(
                  tables:,
                  level: character.level,
                  spent: limited_action_set.points_spent(
                    tiers: spell_tier.tiers(tables:),
                    saved: action_sets,
                  ),
                )),
              ],
              // The AMPs of each set that holds any, before 0x25E: the 0x01A3 handler raises
              // the event the power counter reads (`opcode.0x1a3`), and a set with none needs
              // no message, since the client's lists start empty (`0x140034330`).
              amp_lists_sent(action_sets:),
              // The flight path nodes at a play. The place is the server's: the client needs only
              // 0x19B before it, which sets the faction the list is filtered by (`0x1404accf0`).
              taxi_nodes_sent(entry:, node_ids: taxi_nodes),
              costumes_sent(entry:, wardrobe:),
              character_state_sent(entry:),
              list.map(
                pvp_flag.join_frames(flag: pvp_flag, now_ms: now.monotonic_ms),
                Send,
              ),
              achievements_sent(entry:, achievements:, tables:),
              titles_sent(
                entry:,
                tables:,
                held: titles,
                now_unix_seconds: step.unix_seconds_of(now:),
              ),
              generic_unlocks_sent(entry:, entries: generic_unlocks),
              account_items_sent(
                entry:,
                tables:,
                held: account_items,
                account_currencies:,
                given: given_entitlements,
                stored: account_entitlements,
              ),
              login_lists_sent(
                entry:,
                friendships:,
                status:,
                neighbours: neighbouring.neighbours,
                realm_id:,
              ),
              professions_sent(
                entry:,
                character_id: store.character_id_number(character.character_id),
                tradeskills:,
                talents: talents.of(achievements:, picks: talent_picks, tables:),
                talent_picks:,
                schematics:,
                current_craft:,
                hidden_centres:,
                tables:,
              ),
              quest_effects,
              contracts_sent(
                entry:,
                tables:,
                quests:,
                level: character.level,
                numbers:,
                now:,
              ),
              items_sent(
                tables:,
                items:,
                now_unix_ms: step.unix_milliseconds(now:),
              ),
              loadout_sent(
                character_number: character_id_number,
                loadout:,
                level: character.level,
                action_sets:,
                book:,
                tiers: spell_tier.tiers(tables:),
                collected:,
              ),
              [
                Send(path_window.path_frame(
                  path: character.path,
                  experience: path_experience,
                  unlocked_paths:,
                  days: path_window.change_days(
                    changed_at: path_changed_at,
                    now: step.unix_milliseconds(now:),
                  ),
                )),
              ],
              list.map(path_log.frames(paths:), Send),
              list.map(challenged.frames, Send),
              housing_sent(
                owner: character_id_number,
                realm_id:,
                place:,
                residence:,
                privacy:,
                visiting:,
                decor:,
                buildings:,
                tables:,
              ),
            ])
          Ok(InTheWorld(
            character: CharacterState(
              loaded: character,
              character_id: character.character_id,
              items:,
              currencies:,
              standings:,
              account_currencies:,
              window: None,
              seat: None,
              claiming: None,
              buyback:,
              experience:,
              rest_experience:,
              path_experience:,
              unlocked_paths:,
              path_changed_at:,
              quests:,
              action_sets:,
              schematics:,
              collected:,
              tradeskills:,
              talent_picks:,
              achievements:,
              titles:,
              materials:,
              grid_craft: grid_craft.State(
                current: current_craft,
                finishing: None,
              ),
              hidden_centres:,
              friendships:,
              ignored: friendship.ignored(held: friendships),
              friends:,
              neighbouring:,
              status:,
              invites:,
              group:,
              guild:,
              channels:,
              trade: trade.new(),
              store_requests: None,
              who:,
              reward_tracks:,
              daily_login:,
              generic_unlocks:,
              wardrobe:,
              account_items:,
              account_entitlements:,
              taxi_nodes:,
              daily_login_told: False,
              residence:,
              privacy:,
              decor:,
              props: decor_prop.entered(place:),
              visiting:,
              home_asked: home_asked_at(entry:),
              bind_point_id:,
              account_friends: account_friends.NotRead,
              account_status: account_status.new(),
              mail: mail.NotListed,
              market:,
              auction:,
              buttons:,
              completing:,
              events_won: events_won_at(entry:),
              hobbies_owed: hobbies_owed_at(entry:),
              gear: worn,
              chat: chat.new(
                speaker: chat_tell.Speaker(
                  realm_id:,
                  character_id: character_id_number,
                  name: character.name,
                  faction_id: character.faction_id,
                  unit_id:,
                  map:,
                  incarnation:,
                  presence: status.presence,
                ),
                next_whisper:,
              ),
              saves: Saves(..saves, copy: saved_copy(tables:, map:, visiting:)),
              unit: address,
              address: carried_character,
              loadout:,
              barrier: carried,
              sent_quests: quests_copy,
              spend_answered:,
              report: Some(unit_report.Report(
                revision: 0,
                place:,
                health: Some(entry_health.entering_health(
                  saved: saved_health,
                  max_health:,
                )),
              )),
              pulling: None,
              retry: None,
              pull_counter: 0,
              probe_counter: 0,
              probing: [],
              paused: False,
              unit_ended: False,
              asking: None,
              leaving: None,
              rolling: None,
              loot_owed: [],
              loot_holder:,
              pvp_flag:,
              achievements_owed: [],
              path_book: path_mission.bounties(
                tables:,
                path: character.path,
                faction: character.faction_id,
                book: path_mission.Book(
                  rows: path_missions,
                  held: paths.held,
                  current: path_log.current_episode(paths:),
                  owed: [],
                ),
                quest_done: quest_log.is_completed(log: quests, quest_id: _),
              ),
              path_rewards: path_rewards_at(
                entry:,
                tables:,
                experience: path_experience,
                rows: path_missions,
                faction: character.faction_id,
                titles:,
              ),
              titles_owed: titles_owed_at(
                entry:,
                tables:,
                achievements:,
                titles:,
              ),
              recipes_owed: recipes_owed_at(
                entry:,
                tables:,
                achievements:,
                known: schematics,
              ),
              stands: stands_at(entry:, now:),
              logged: set.new(),
              challenges: challenged.book,
              reported_zone: 0,
            ),
            told: told_after(entry:),
            start:,
            placement:,
            block: frames_of(effects: block),
            warnings: warnings_of(
              effects: list.flatten([
                unread_warned(gear: worn),
                dropped_amps_warned(character:, dropped: judged.dropped_amps),
                path_log_warned(paths:),
                titles_left_out_warned(
                  entry:,
                  character:,
                  tables:,
                  held: titles,
                  now_unix_seconds: step.unix_seconds_of(now:),
                ),
              ]),
            ),
          ))
        }
        map_message.NotJoined(reason:) -> {
          let character_id = store.character_id_number(character.character_id)
          Ok(NotInTheWorld(
            character_id:,
            warning: "the map refused the join of character "
              <> int.to_string(character_id)
              <> ": "
              <> loadout.describe_missing(
              class_id: reason.class_id,
              faction_id: reason.faction_id,
            ),
          ))
        }
        map_message.UnitFailedToStart(reason:) ->
          Ok(UnitNotStarted(
            text: "the unit of character "
            <> int.to_string(store.character_id_number(character.character_id))
            <> " did not start: "
            <> reason,
          ))
        map_message.Left
        | map_message.StartsUnit(..)
        | map_message.Summoned(..)
        | map_message.NotSummoned(..)
        | map_message.Noticed(..)
        | map_message.Seen(..)
        | map_message.Unseen(..)
        | map_message.Relayed(..)
        | map_message.Retire
        | map_message.Walk(..)
        | map_message.Approached(..)
        | map_message.Withdrew(..)
        | map_message.PlayerDied(..)
        | map_message.CasterGone(..)
        | map_message.ToldCreature(..)
        | map_message.Looked(..)
        | map_message.CopyUse(..)
        | map_message.CopyReset(..) -> Error(Nil)
      }
    }
    _ -> Error(Nil)
  }
}

/// The map a place save of the stay names by its instance: a dungeon's copy, or a visited
/// home's; `None` for any other map.
fn saved_copy(
  tables tables: table_store.Tables,
  map map: MapId,
  visiting visiting: visit.Visit,
) -> Option(MapId) {
  case visiting {
    visit.Entering(..) | visit.Shown(..) -> Some(map)
    visit.NotVisiting ->
      case residence_map.stand(tables:, map:) {
        residence_map.NoDungeonCopy -> None
        residence_map.OwnCopy | residence_map.GroupCopy(..) -> Some(map)
      }
  }
}

/// One warning for each worn item the gear lists as unread or undrawn, at entry, where
/// none is known yet.
fn unread_warned(gear gear: gear.Gear) -> List(Effect) {
  list.map(gear.warnings(gear:, known: None), fn(text) { Warn(text:) })
}

/// One warning for each fault the path log found (a path the client refuses).
fn path_log_warned(paths paths: PathLog) -> List(Effect) {
  list.map(paths.warnings, fn(text) { Warn(text:) })
}

/// One warning for each action set whose stored AMP list the client's check refuses, which the
/// entry drops whole; the next save deletes its rows.
fn dropped_amps_warned(
  character character: Character,
  dropped dropped: List(limited_action_set.DroppedAmps),
) -> List(Effect) {
  list.map(dropped, fn(dropped) {
    Warn(
      text: "a play of character "
      <> int.to_string(character_number(character))
      <> " drops the AMPs stored in action set "
      <> int.to_string(dropped.set)
      <> ": "
      <> amp_spec.describe(refusal: dropped.refusal),
    )
  })
}

/// One warning that names the stored rows of a kind the character's play drops, with the
/// words that name each, or none when there are none.
fn dropped_rows_warned(
  character character: Character,
  holds holds: String,
  dropped dropped: List(row),
  named named: fn(List(row)) -> String,
) -> List(Effect) {
  case dropped {
    [] -> []
    _ -> [
      Warn(
        text: "a play of character "
        <> int.to_string(character_number(character))
        <> " holds "
        <> holds
        <> ": "
        <> named(dropped),
      ),
    ]
  }
}

/// The health the character enters at against its maximum, as `player_life.entering`
/// makes its life from them when the map answers; none when the tables have no Base
/// Health row for its level, which ends the connection then (`GearFault`).
fn entering_health(
  tables tables: table_store.Tables,
  character character: Character,
  items items: List(store.HeldItem),
  saved_health saved_health: Option(Int),
) -> Option(prerequisite.Vital) {
  gear.max_health(
    tables:,
    gear: gear.of_items(tables:, items:, level: character.level),
    level: character.level,
  )
  |> result.map(fn(max_health) {
    prerequisite.Vital(
      current: int.to_float(entry_health.entering_health(
        saved: saved_health,
        max_health:,
      )),
      maximum: int.to_float(max_health),
    )
  })
  |> option.from_result
}

/// The maximum health of the gear at `level`, handed to `next`, or the fault that ends the
/// connection when the tables have no Base Health row for the level.
fn with_max_health(
  tables tables: table_store.Tables,
  worn worn: Gear,
  level level: Int,
  next next: fn(Int) -> Result(Joined, Nil),
) -> Result(Joined, Nil) {
  case gear.max_health(tables:, gear: worn, level:) {
    Ok(max_health) -> next(max_health)
    Error(error) -> Ok(GearFault(text: gear.describe(error:)))
  }
}

/// The character's saved action slots, tiers and AMPs judged as at entry against the player's
/// `book` and level: the one judgement of the join's character side and of the unit's start.
/// The mounts they collected are not in it: the client allows none in these slots
/// (`0x1404aacb0`).
fn judged_bars(
  tables tables: table_store.Tables,
  character character: Character,
  book book: List(Spell4BaseId),
  gates gates: List(ability_book.Gate),
  rows rows: store.ActionSets,
) -> Result(limited_action_set.Judged, limited_action_set.RowError) {
  limited_action_set.entering(
    unlocks: limited_action_set.unlocks(tables:),
    tiers: spell_tier.tiers(tables:),
    amps: amp_spec.specs(tables:),
    class_id: character.class_id,
    points_total: ability_points.total(tables:, level: character.level),
    level: character.level,
    book:,
    gates:,
    rows:,
  )
}

/// The bars the character has from its saved action slots, judged as at entry against the
/// player's `book` and level, handed to `next`, or the fault that ends the connection when a
/// saved row is outside the table's checks.
fn with_saved_bars(
  tables tables: table_store.Tables,
  character character: Character,
  book book: List(Spell4BaseId),
  gates gates: List(ability_book.Gate),
  rows rows: store.ActionSets,
  next next: fn(limited_action_set.Judged) -> Result(Joined, Nil),
) -> Result(Joined, Nil) {
  case judged_bars(tables:, character:, book:, gates:, rows:) {
    Ok(judged) -> next(judged)
    Error(error) ->
      Ok(
        ActionSlotFault(text: describe_fault(
          fault: ActionRow(character_id: character_number(character), error:),
          what: "a play",
        )),
      )
  }
}

/// Which way the player comes into the world, which the readiness its client starts the stay
/// in follows from (`unit/state.new`).
fn arrival_of(entry entry: Entry) -> Arrival {
  case entry {
    PlayEntry(..) -> ArrivesFromPlay
    InWorldEntry(..) -> ArrivesFromWorld
  }
}

/// 0x35F for a play, with the log that remembers the reset time it carried, then 0x176
/// for each open cast objective's button, and the buttons the client holds after them;
/// the Holocrypt's join sends the 0x176 of each button alone, since its client keeps the
/// quest log. The log is the saved one with each collect
/// objective set to what the player holds now, since the player may have lost or
/// gained the items since the save: the client takes the whole log in this one message
/// (`objective.settle`; no zone is known yet, so no visit counts here), and each learn
/// tradeskills objective to the number the stored book holds. Each entry's
/// client holds no button: 0x25E empties its shortcuts (`opcode.0x25e`) and so does the
/// in-world 0xAD (`0x1403ba4a0`).
fn quest_log_sent(
  entry entry: Entry,
  chain chain: tutorial.Chain,
  faction_id faction_id: Int,
  quests quests: QuestLog,
  items items: List(store.HeldItem),
  materials materials: List(store.HeldMaterial),
  tradeskills tradeskills: List(store.HeldTradeskill),
  place place: Place,
  numbers numbers: GameNumbers,
  arrival_objectives arrival_objectives: Set(Int),
  scripts scripts: objective.ScriptRows,
  held_objectives held_objectives: Set(Int),
  tables tables: table_store.Tables,
  now now: Now,
) -> #(QuestLog, Set(objective.Button), List(Int), List(Effect)) {
  case entry {
    PlayEntry(..) -> {
      let settle = fn(log) {
        objective.settle(
          log:,
          tables:,
          items:,
          materials:,
          tradeskills:,
          zones: [],
          place:,
          standing: fn() { [] },
          numbers:,
          arrival_objectives:,
          scripts:,
          held_objectives:,
          unix_ms: step.unix_milliseconds(now:),
          now_ms: now.monotonic_ms,
        )
      }
      let #(told, frame) =
        quest_log.login(log: settle(quests).log, numbers:, tables:, now:)
      // The tutorial quest due is given after the log, which the client replaces whole.
      let granted = case
        start_place.world_id(place) == start_place.training_world
      {
        True ->
          tutorial.grant(
            chain:,
            log: told,
            faction_id:,
            tables:,
            now_ms: now.monotonic_ms,
          )
        False -> None
      }
      let #(told, given) = case granted {
        Some(tutorial.Granted(log:, frame:)) -> {
          let advanced = settle(log)
          #(advanced.log, [frame, ..objective.frames(effects: advanced.effects)])
        }
        None -> #(told, [])
      }
      let buttons = objective.buttons(log: told, tables:, scripts:)
      #(told, buttons, objective.server_completions(log: told, tables:), [
        Send(frame:),
        ..list.append(
          list.map(given, fn(frame) { Send(frame:) }),
          list.map(
            objective.button_changes(held: set.new(), now: buttons),
            fn(change) { Send(frame: objective.button_frame(change:)) },
          ),
        )
      ])
    }
    InWorldEntry(completing:, ..) -> {
      let buttons = objective.buttons(log: quests, tables:, scripts:)
      #(
        quests,
        buttons,
        completing,
        list.map(
          objective.button_changes(held: set.new(), now: buttons),
          fn(change) { Send(frame: objective.button_frame(change:)) },
        ),
      )
    }
  }
}

/// The won events still owed their pay, which a join from inside the world keeps.
fn events_won_at(entry entry: Entry) -> List(character.Won) {
  case entry {
    PlayEntry(..) -> []
    InWorldEntry(events_won:, ..) -> events_won
  }
}

/// The hobbies a level-up gave and no ask is out for, carried across a change of world.
fn hobbies_owed_at(entry entry: Entry) -> List(store.HeldTradeskill) {
  case entry {
    InWorldEntry(hobbies_owed:, ..) -> hobbies_owed
    PlayEntry(..) -> []
  }
}

/// The system line a join from inside the world carries, and none for a play.
fn told_after(entry entry: Entry) -> Option(String) {
  case entry {
    PlayEntry(..) -> None
    InWorldEntry(told:, ..) -> told
  }
}

/// What `sent` builds for a play, and nothing for a join from inside the world: the client keeps
/// these lists in its game object, which a play makes new and the Holocrypt's join keeps. The
/// frames are built only at a play.
fn at_a_play(
  entry entry: Entry,
  sent sent: fn() -> List(Effect),
) -> List(Effect) {
  case entry {
    PlayEntry(..) -> sent()
    InWorldEntry(..) -> []
  }
}

/// 0x25E for a play, and nothing for a join from inside the world.
fn character_state_sent(entry entry: Entry) -> List(Effect) {
  case entry {
    PlayEntry(character_state:, ..) -> [Send(frame: character_state)]
    InWorldEntry(..) -> []
  }
}

/// 0x07D3, 0x0252 and 0x07CA for a play, and nothing for a join from inside the world: the
/// client keeps the reward tracks, the Good contracts and the reward rotations in its game
/// object, which a play makes new and the Holocrypt's join keeps (`opcode.0x7d3`,
/// `opcode.0x252`, `opcode.0x7ca`). They follow the quest log, whose reset time decides the
/// day's Good contracts and the day's rotation, so 0x252 and 0x07CA are built from the time the
/// log was told; the rotation lists what is left of the day (`reward_rotation`) and is empty
/// below the level that opens the essence pool.
fn contracts_sent(
  entry entry: Entry,
  tables tables: table_store.Tables,
  quests quests: QuestLog,
  level level: Int,
  numbers numbers: GameNumbers,
  now now: Now,
) -> List(Effect) {
  case entry {
    PlayEntry(reward_tracks:, ..) ->
      list.flatten([
        [
          Send(frame: reward_tracks),
          Send(
            frame: good_contract.frame(good: good_contract.good_contracts(
              tables:,
              reset_time: quest_log.told_reset(log: quests),
            )),
          ),
        ],
        list.map(
          reward_rotation.frames_at(
            tables:,
            numbers:,
            quests:,
            level:,
            at_ms: step.unix_milliseconds(now:),
            content_type: reward_rotation.quest_reward_content_type,
          ),
          fn(frame) { Send(frame:) },
        ),
      ])
    InWorldEntry(..) -> []
  }
}

/// 0x3BE and 0x3A6 for a play, and nothing for a join from inside the world. The client keeps
/// the friendship lists in its game object, which a play makes new and the Holocrypt's join
/// keeps (`opcode.0x3be`, `opcode.0x3a6`). The list holds the entries the store gave, in its
/// order, each with the realm the chat speaker carries (`realm_id`: the client keys the chat
/// filter by realm and character id, `0x140402f20.ignore_table`); an empty list, a count of 0,
/// is all the Social window waits for. The status is the stored one (`own_status.play_frames`),
/// with the flags word after it when friend requests are blocked. The status goes with the
/// list because the friends window keeps the player's own status beside it; what raised the Add
/// Friend error of the 2026-12-02 sitting is open until a live sitting records its text. The
/// 0x507 of the neighbour list goes last, which the client keeps in the same way
/// (`opcode.0x507`).
fn login_lists_sent(
  entry entry: Entry,
  friendships friendships: List(store.HeldFriendship),
  status status: own_status.State,
  neighbours listed: List(neighbours.Neighbour),
  realm_id realm_id: Int,
) -> List(Effect) {
  use <- at_a_play(entry)
  [
    Send(Frame(
      message_id: friendship_list.message_id,
      body: bit_stream.must(
        FriendshipList(
          entries: list.map(friendships, fn(held) {
            friendship.entry_of(held:, realm_id:)
          }),
        ),
        friendship_list.encode,
      ),
    )),
    ..list.append(
      list.map(own_status.play_frames(state: status), fn(frame) { Send(frame:) }),
      [Send(neighbours.list_frame(neighbours: listed, realm_id:))],
    )
  ]
}

/// The 0x00AE list of the character's achievements for a play, sent even when the character
/// holds none (a count of 0), and nothing for a join from inside the world: the client keeps its
/// achievement entries in its game object, which a play makes new and the Holocrypt's join keeps
/// (`opcode.0xae`).
fn achievements_sent(
  entry entry: Entry,
  achievements achievements: List(store.HeldAchievement),
  tables tables: table_store.Tables,
) -> List(Effect) {
  use <- at_a_play(entry)
  [
    Send(Frame(
      message_id: achievement_list.message_id,
      body: bit_stream.must(
        achievement_book.list(tables:, held: achievements),
        achievement_list.encode,
      ),
    )),
  ]
}

/// 0x18B with the character's owned titles for a play, and nothing for a join from inside the
/// world or for a character with none to send. The client's owned-title set starts empty at a
/// play (a play makes a new game object, `0x140034330`), and a join from inside the world
/// keeps it (the join handler `0x1403b6de0` clears no title); 0x18B frees every entry the
/// client holds before it writes its own (`0x140615f20`), so it is a snapshot and an empty one
/// needs no message. A saved title it leaves out (a row the table lacks, or one with a
/// lifetime that has run out) is logged by `titles_left_out_warned`.
fn titles_sent(
  entry entry: Entry,
  tables tables: table_store.Tables,
  held held: List(store.HeldTitle),
  now_unix_seconds now_unix_seconds: Int,
) -> List(Effect) {
  use <- at_a_play(entry)
  case title_grant.entries(tables:, held:, now_unix_seconds:).sent {
    [] -> []
    entries -> [Send(character_frame.owned_titles_frame(entries:))]
  }
}

/// The titles a play owes: the title of each completed, listed achievement the character holds
/// that it does not own, once each, in ascending achievement id (`achievement_earn.titles_of`). A
/// join from inside the world owes what the stay it leaves still owed.
fn titles_owed_at(
  entry entry: Entry,
  tables tables: table_store.Tables,
  achievements achievements: List(store.HeldAchievement),
  titles titles: List(store.HeldTitle),
) -> List(Int) {
  case entry {
    PlayEntry(..) ->
      achievement_earn.titles_of(tables:, owned: titles, changes: achievements).grants
      |> list.map(fn(source) { source.title_id })
    InWorldEntry(titles_owed:, ..) -> titles_owed
  }
}

/// What a play has to work out of the path's rewards: nothing for a character that no row of
/// its levels, missions and episodes owes anything it lacks, whatever the prerequisites say, so
/// such a play fires no completion for them. A join from inside the world goes on from where the
/// stay it leaves stood.
fn path_rewards_at(
  entry entry: Entry,
  tables tables: table_store.Tables,
  experience experience: store.PathExperience,
  rows rows: List(store.HeldPathMission),
  faction faction: Int,
  titles titles: List(store.HeldTitle),
) -> path_reward.Owing {
  case entry {
    PlayEntry(path_rewards:, ..) -> {
      let owing = path_reward.starting(paid: path_rewards)
      let at_most =
        path_reward.due(
          tables:,
          experience:,
          rows:,
          faction:,
          paid: owing.paid,
          owned: titles,
          holds: fn(_) { True },
        )
      case at_most {
        path_reward.Due(titles: [], items: []) -> path_reward.looked(owing:)
        path_reward.Due(..) -> owing
      }
    }
    InWorldEntry(path_rewards:, ..) -> path_rewards
  }
}

/// The recipes a play owes: those the completed achievements the character holds reward that it
/// does not know (`achievement_earn.rewards_of`). A join from inside the world owes what the
/// stay it leaves still owed.
fn recipes_owed_at(
  entry entry: Entry,
  tables tables: table_store.Tables,
  achievements achievements: List(store.HeldAchievement),
  known known: Set(Int),
) -> List(Int) {
  case entry {
    PlayEntry(..) ->
      achievement_earn.rewards_of(tables:, known:, changes: achievements)
    InWorldEntry(recipes_owed:, ..) -> recipes_owed
  }
}

/// How far the judging of the saved state is: owed at a play, and at a join from inside the world
/// what the stay it leaves had done.
fn stands_at(entry entry: Entry, now now: Now) -> character.Stands {
  case entry {
    PlayEntry(..) -> character.StandsOwed(played_filetime: now.filetime)
    InWorldEntry(stands:, ..) -> stands
  }
}

/// Whether the stay has asked for the home a housing quest owes: not at a play, and at a join
/// from inside the world what the stay it leaves had done.
fn home_asked_at(entry entry: Entry) -> Bool {
  case entry {
    PlayEntry(..) -> False
    InWorldEntry(home_asked:, ..) -> home_asked
  }
}

/// The two markets as the stay starts with them: empty after a play, whose client asks for its
/// own orders and auctions, and with each whole list due at a join from inside the world, whose
/// client asks for neither.
fn markets_at(
  entry entry: Entry,
  now_ms now_ms: Int,
) -> #(commodity.State, auction.State) {
  case entry {
    PlayEntry(..) -> #(commodity.new(), auction.new())
    InWorldEntry(..) -> #(
      commodity.joined_from_a_world(now_ms:),
      auction.joined_from_a_world(now_ms:),
    )
  }
}

/// 0x00D9 and 0x025A for a play, before the 0x025E that carries the worn index and raises the
/// event add-ons wait for. A join from inside the world sends neither: the client keeps its
/// costumes and looks (`0x1403b8dc0.map_change`).
fn costumes_sent(
  entry entry: Entry,
  wardrobe wardrobe: costume.Wardrobe,
) -> List(Effect) {
  use <- at_a_play(entry)
  list.map(costume.play_frames(wardrobe:), Send)
}

/// 0x0981 for a play, the entries of the account's generic unlocks (`opcode.0x981`): the client
/// marks each as held, and an empty list changes nothing, so an account with none is sent none. A
/// join from inside the world sends none.
fn generic_unlocks_sent(
  entry entry: Entry,
  entries entries: Set(Int),
) -> List(Effect) {
  use <- at_a_play(entry)
  case list.sort(set.to_list(entries), int.compare) {
    [] -> []
    entries -> [Send(generic_unlock.list_frame(entries:))]
  }
}

/// The account's items for a play (`account_inventory.entry_frames`), and nothing for a join
/// from inside the world.
fn account_items_sent(
  entry entry: Entry,
  tables tables: table_store.Tables,
  held held: List(store.HeldAccountItem),
  account_currencies account_currencies: AccountCurrencies,
  given given: Dict(Int, Int),
  stored stored: Dict(Int, Int),
) -> List(Effect) {
  use <- at_a_play(entry)
  account_inventory.entry_frames(
    tables:,
    held:,
    account_currencies:,
    given:,
    stored:,
  )
  |> list.map(Send)
}

/// 0x0188 for a play, the whole set of flight path nodes the character has unlocked
/// (`opcode.0x188`): the client replaces its own set with it, and the client's code does not show
/// that anything else clears it between two characters of one client run, so it is sent also when
/// empty (count 0), which clears the nodes of the character played before. Unlike
/// `generic_unlocks_sent`, whose empty list changes nothing. A join from inside the world sends
/// none.
fn taxi_nodes_sent(
  entry entry: Entry,
  node_ids node_ids: List(Int),
) -> List(Effect) {
  use <- at_a_play(entry)
  [Send(taxi_unlock.list_frame(node_ids:))]
}

/// One warning for each title a play leaves out of its 0x18B, with the reason, and none at a
/// join from inside the world, which sends no list.
fn titles_left_out_warned(
  entry entry: Entry,
  character character: Character,
  tables tables: table_store.Tables,
  held held: List(store.HeldTitle),
  now_unix_seconds now_unix_seconds: Int,
) -> List(Effect) {
  use <- at_a_play(entry)
  list.map(
    title_grant.entries(tables:, held:, now_unix_seconds:).left_out,
    fn(title) {
      Warn(
        text: "a play of character "
        <> int.to_string(character_number(character))
        <> " leaves out title "
        <> int.to_string(title.0)
        <> " because "
        <> title_grant.refusal_text(refusal: title.1),
      )
    },
  )
}

/// 0x856 for a play, and nothing for a join from inside the world. The client keeps the
/// profession list in its game object, and the in-world 0xAD, which the Holocrypt's join is,
/// calls nothing that clears it, so the join keeps the list the play filled
/// (`0x1405e4980.profession_list_lifetime`). Its handler clears the list before it fills it
/// (`0x1405e4aa0`) and reads only the tables and the game object (`0x1405e4cd0`), so the frame's
/// place after the friendship lists and before the quest log is the server's.
/// A character that holds a grid craft is told it with 0x854 after the list: the client holds
/// none after a new login, and nothing else gives it one (`opcode.0x854.resume`). The bonuses of
/// its talents go between them in one 0x084C, none when there is no bonus, as each world session
/// starts with none (`0x1405e4ba0`): the craft window sets a circuit craft's limits on that 0x854.
fn professions_sent(
  entry entry: Entry,
  character_id character_id: Int,
  tradeskills tradeskills: List(store.HeldTradeskill),
  talents talents: tradeskill_book.Talents,
  talent_picks talent_picks: List(store.HeldTalent),
  schematics schematics: Set(Int),
  current_craft current_craft: Option(store.CurrentCraft),
  hidden_centres hidden_centres: Dict(Int, GridPoint),
  tables tables: table_store.Tables,
) -> List(Effect) {
  use <- at_a_play(entry)
  let resumed = case current_craft {
    Some(_) -> [grid_craft.frame(current: current_craft)]
    None -> []
  }
  let bonuses = talent_bonus.of(picks: talent_picks, tables:)
  let bonuses_told = case talent_bonus.is_none(bonuses:) {
    True -> []
    False -> [talent_bonus.frame(bonuses:)]
  }
  tradeskill_book.login_list(
    book: tradeskills,
    learned: schematics,
    tables:,
    places: discovery.Places(character_id:, stored: hidden_centres),
    talents:,
  )
  |> list.append(bonuses_told)
  |> list.append(resumed)
  |> list.map(Send)
}

/// The player has left its map for another place in the game (the Holocrypt, a
/// departures terminal's landing): the map `residence_map.map_of` gives for `place` is
/// asked to take it there, with the earlier stay's movement placed at `place`
/// and `health` as its saved health (`None` is a full one, as the Holocrypt's join
/// gives). The system line `told`, when there is one, is written after the entry
/// burst. The map's answer comes back to `joined`, as at a play.
pub fn rejoining(
  character character: CharacterState,
  moving moving: Bool,
  place place: Place,
  health health: Option(Int),
  told told: Option(String),
  connection connection: ConnectionId,
  tables tables: table_store.Tables,
  visibility visibility: Dict(Int, List(Prerequisite)),
  origin origin: Origin,
) -> Result(#(State, List(Effect)), StartFault) {
  joining(
    character: character.loaded,
    place:,
    held: character.group.stands,
    moving:,
    saves: character.saves,
    visiting: visit.stayed(visit: character.visiting),
    previous: Some(#(character.address, character.barrier)),
    saved_health: health,
    experience: character.experience,
    rest_experience: character.rest_experience,
    path_experience: character.path_experience,
    unlocked_paths: character.unlocked_paths,
    path_missions: character.path_book.rows,
    path_changed_at: character.path_changed_at,
    items: character.items,
    currencies: character.currencies,
    standings: character.standings,
    account_currencies: character.account_currencies,
    quests: character.quests,
    action_sets: limited_action_set.rows(saved: character.action_sets),
    schematics: character.schematics,
    collected: character.collected,
    tradeskills: character.tradeskills,
    talent_picks: character.talent_picks,
    achievements: character.achievements,
    titles: character.titles,
    materials: character.materials,
    friendships: character.friendships,
    friends: character.friends,
    neighbouring: character.neighbouring,
    status: character.status,
    invites: character.invites,
    group: character.group,
    guild: character.guild,
    channels: character.channels,
    who: character.who,
    reward_tracks: character.reward_tracks,
    daily_login: character.daily_login,
    generic_unlocks: character.generic_unlocks,
    wardrobe: character.wardrobe,
    account_items: character.account_items,
    account_entitlements: character.account_entitlements,
    taxi_nodes: character.taxi_nodes,
    residence: character.residence,
    privacy: character.privacy,
    decor: character.decor,
    current_craft: character.grid_craft.current,
    hidden_centres: character.hidden_centres,
    bind_point_id: character.bind_point_id,
    buyback: character.buyback,
    loot_holder: loot_holder.cleared(holder: character.loot_holder),
    pvp_flag: character.pvp_flag,
    connection:,
    entry: InWorldEntry(
      completing: character.completing,
      events_won: character.events_won,
      hobbies_owed: character.hobbies_owed,
      titles_owed: character.titles_owed,
      recipes_owed: character.recipes_owed,
      path_rewards: character.path_rewards,
      stands: character.stands,
      home_asked: character.home_asked,
      told:,
    ),
    tables:,
    visibility:,
    origin:,
  )
}

/// The ask of the map `residence_map.map_of` gives for `place` to take the character there, with the
/// movement it enters with and the way it comes in (which the readiness its
/// client starts the stay in follows from): the place the map is given is the
/// bounded one the client is told.
fn joining(
  character character: Character,
  place place: Place,
  held held: Option(MapId),
  moving moving: Bool,
  saves saves: character.Saves,
  visiting visiting: visit.Visit,
  previous previous: Option(#(CharacterAddress, Barrier)),
  saved_health saved_health: Option(Int),
  experience experience: Int,
  rest_experience rest_experience: Int,
  path_experience path_experience: store.PathExperience,
  unlocked_paths unlocked_paths: Int,
  path_missions path_missions: List(store.HeldPathMission),
  path_changed_at path_changed_at: Option(Int),
  items items: List(store.HeldItem),
  currencies currencies: Currencies,
  standings standings: Standings,
  account_currencies account_currencies: AccountCurrencies,
  quests quests: QuestLog,
  action_sets action_sets: store.ActionSets,
  schematics schematics: Set(Int),
  collected collected: List(ability_book.Collected),
  tradeskills tradeskills: List(store.HeldTradeskill),
  talent_picks talent_picks: List(store.HeldTalent),
  achievements achievements: List(store.HeldAchievement),
  titles titles: List(store.HeldTitle),
  materials materials: List(store.HeldMaterial),
  friendships friendships: List(store.HeldFriendship),
  friends friends: friend_status.State,
  neighbouring neighbouring: neighbour_invite.State,
  status status: own_status.State,
  invites invites: Invites,
  group group: group.State,
  guild guild: guild.State,
  channels channels: custom_channels.State,
  who who: who_list.State,
  reward_tracks reward_tracks: List(store.HeldRewardTrack),
  daily_login daily_login: store.HeldDailyLogin,
  generic_unlocks generic_unlocks: Set(Int),
  wardrobe wardrobe: costume.Wardrobe,
  account_items account_items: List(store.HeldAccountItem),
  account_entitlements account_entitlements: Dict(Int, Int),
  taxi_nodes taxi_nodes: List(Int),
  residence residence: Option(store.HeldResidence),
  privacy privacy: ResidencePrivacyLevel,
  decor decor: List(store.HeldDecor),
  current_craft current_craft: Option(store.CurrentCraft),
  hidden_centres hidden_centres: Dict(Int, GridPoint),
  bind_point_id bind_point_id: Int,
  buyback buyback: Buyback,
  loot_holder loot_holder: Holder,
  pvp_flag pvp_flag: pvp_flag.Flag,
  connection connection: ConnectionId,
  entry entry: Entry,
  tables tables: table_store.Tables,
  visibility visibility: Dict(Int, List(Prerequisite)),
  origin origin: Origin,
) -> Result(#(State, List(Effect)), StartFault) {
  let stood = visit.stood_on(visit: visiting, own: residence)
  let map =
    residence_map.map_of(
      tables:,
      place:,
      residence: stood,
      character_id: character.character_id,
      group_id: group.held_id(group:),
      held:,
    )
  let hidden =
    visibility.hidden_at_entry(
      prerequisites: result.unwrap(dict.get(visibility, map.world_id), []),
      tables:,
      character:,
      place:,
      quests: quest_log.view(log: quests),
      health: entering_health(tables:, character:, items:, saved_health:),
      open_sets: limited_action_set.open_sets_of(
        opened: action_sets.opened_sets,
      ),
    )
  let state =
    Joining(
      character:,
      place:,
      moving:,
      saves:,
      visiting:,
      previous:,
      saved_health:,
      experience:,
      rest_experience:,
      path_experience:,
      unlocked_paths:,
      path_missions:,
      path_changed_at:,
      items:,
      currencies:,
      standings:,
      account_currencies:,
      quests:,
      action_sets:,
      schematics:,
      collected:,
      tradeskills:,
      talent_picks:,
      achievements:,
      titles:,
      materials:,
      friendships:,
      friends:,
      neighbouring:,
      status:,
      invites:,
      group:,
      guild:,
      channels:,
      who:,
      reward_tracks:,
      daily_login:,
      generic_unlocks:,
      wardrobe:,
      account_items:,
      account_entitlements:,
      taxi_nodes:,
      residence:,
      privacy:,
      decor:,
      current_craft:,
      hidden_centres:,
      bind_point_id:,
      buyback:,
      loot_holder:,
      pvp_flag:,
      map:,
      entry:,
      hidden:,
    )
  use start <- result.map(start_or_fault(state:, tables:, origin:))
  #(state, [
    AskMap(
      map:,
      message: map_message.Join(
        joiner: connection,
        character:,
        place: start_place.within_the_worlds_box(place),
        alive: bool.negate(entry_health.saved_dead(saved: saved_health)),
        hidden:,
        start:,
        ordinal: origin.ordinal,
        stamp: origin.stamp,
        writer: None,
        plugs: case stood, residence_map.on_a_plot(place:) {
          Some(held), True -> [house.building(tables:, residence: held)]
          Some(_), False | None, _ -> []
        },
      ),
    ),
  ])
}

/// 0x92C with the reward properties the server holds for the player: each
/// integer property the premium tier the client was sent gives (`reward_property`),
/// which the client reads for its trade, bag, bank and contract allowances
/// (`opcode.0x92c`).
fn reward_properties_sent(tables tables: table_store.Tables) -> Effect {
  let values =
    reward_property.premium_values(
      tables:,
      system: reward_property.hybrid_system,
      tier: reward_property.signature_tier,
    )
  let body =
    bit_stream.must(reward_property.message(values:), reward_properties.encode)
  Send(Frame(message_id: reward_properties.message_id, body:))
}

/// 0x010E for a character that holds the residence: the residence id, 0 for the second id (the
/// client stores it and reads it nowhere traced) and the privacy bits of the home's level
/// (`opcode.0x10e`, `privacy.bits`). A residence id that is not 0 makes the client take the
/// player as a homeowner.
pub fn housing_basics_frame(
  held: store.HeldResidence,
  level level: ResidencePrivacyLevel,
) -> Frame {
  Frame(
    message_id: housing_basics.message_id,
    body: bit_stream.must(
      HousingBasics(
        residence_id: held.residence_id,
        field_2: 0,
        privacy: privacy.bits(level:),
      ),
      housing_basics.encode,
    ),
  )
}

/// The bar the housing buttons are on: FloatingSpellBar, bar 7
/// (`ActionSetLib.CodeEnumShortcutSet`, `opcode.0x16c`).
const housing_bar = 7

/// ActionBarShortcutSet 1553, the housing buttons, Escape among them
/// (`ActionBarShortcutSet.1553`).
const housing_shortcut_set = 1553

/// The housing messages of an entry, after the 0x00AD: those the client's loading screen waits
/// for, for a character that holds a residence, then the housing bar of an entry onto a plot.
/// A holder is sent 0x010E at every entry, and for an entry into the Skyplot the 0x04DF list
/// with the residence and the 0x04E1 list of its plots, in that order, after the 0x00AD that
/// wipes the client's residences (`housing.entry_order`). The 0x04DE frames of its decor
/// follow, none for a residence with no decor (`opcode.0x4de.count_zero`).
/// - The 0x262 of each of the plot's buildings goes ahead of the residence and its plots, so
///   the client has the unit before the loading screen ends (`opcode.0x61`, `opcode.0x262.plug`).
/// - 0x016C puts the housing bar up at every entry into the Skyplot, for a visitor too: its
///   Escape button puts a player back at the plot's arrival place, a visitor as an owner
///   (`opcode.0x16c`, `ActionBarShortcutSet.1553.send`). The 0x00AD of the next world change
///   empties the bar, so leaving sends nothing.
/// - An entry onto another player's home sends none of its 0x04DF, 0x04E1 and 0x04DE: the
///   home is read once the player is in it (genesis_prime/character/residence/visit).
/// - 0x010E (`housing_basics_frame`) is sent at every entry, not at a play only, because a
///   residence can be settled after the play (`opcode.0x10e`).
/// - The 0x04DF record names the player as the owner (the client's own residence is the one
///   whose owner id and realm are the player's, `0x1405b0f50`) of the held property, with the
///   realm the entry is configured with, remove flag 0 and the type `own_residence_type`, and
///   the parts of the house that stands (`house.frames`).
/// - The 0x04E1 list is the plots of the tables' Skyplot property with the residence's realm
///   and id, so the client finds the residence 0x04DF filled, the house plot with its standing
///   plug (`house.frames`).
fn housing_sent(
  owner owner: Int,
  realm_id realm_id: Int,
  place place: Place,
  residence residence: Option(store.HeldResidence),
  privacy privacy: ResidencePrivacyLevel,
  visiting visiting: visit.Visit,
  decor held_decor: List(store.HeldDecor),
  buildings buildings: List(UnitCreatePlug),
  tables tables: table_store.Tables,
) -> List(Effect) {
  let on_a_plot = residence_map.on_a_plot(place:)
  let bar = case on_a_plot {
    True -> [Send(housing_bar_frame())]
    False -> []
  }
  let messages = case residence {
    None -> []
    Some(held) -> {
      let basics = Send(housing_basics_frame(held, level: privacy))
      case on_a_plot, visiting {
        False, _ | True, visit.Entering(..) | True, visit.Shown(..) -> [basics]
        True, visit.NotVisiting -> {
          let frames =
            list.append(
              house.frames(tables:, realm_id:, owner:, residence: held),
              decor.entry_frames(realm_id:, residence: held, decor: held_decor),
            )
          [basics, ..list.map(frames, Send)]
        }
      }
    }
  }
  let buildings =
    list.map(buildings, fn(building) {
      Send(static_object.plug_frame(building:))
    })
  list.flatten([buildings, messages, bar])
}

/// The 0x016C that puts the housing bar on bar 7 (`ActionBarShortcutSet.1553.send`). Every
/// used slot of the set is a game command, so the client ignores the value.
fn housing_bar_frame() -> Frame {
  unit_frame.action_bar_frame(
    bar: housing_bar,
    shortcut_set_id: housing_shortcut_set,
    value: 0,
  )
}

/// The innate slot the client points its button at: the first of the Class row
/// (`opcode.0x19f`).
const first_innate_slot = 0

/// The 0x111 of each saved item, in location then bag index order, each with the time it has
/// left to run out (`item_expiry.time_left_ms`).
fn items_sent(
  tables tables: table_store.Tables,
  items items: List(store.HeldItem),
  now_unix_ms now_unix_ms: Int,
) -> List(Effect) {
  items
  |> in_sending_order
  |> list.map(fn(item) {
    Send(item_frame.held_item_frame(
      tables:,
      item:,
      now_unix_ms:,
      reason: ability_book_frame.held_from_the_start,
    ))
  })
}

/// The 0x01A3 of each action set that holds AMPs, in set order.
fn amp_lists_sent(
  action_sets action_sets: limited_action_set.Saved,
) -> List(Effect) {
  list.filter_map(ability_book_frame.every_set(), fn(set) {
    case limited_action_set.held_amps(saved: action_sets, set:) {
      [] -> Error(Nil)
      ids -> Ok(Send(ability_book_frame.amp_list(set:, ids:)))
    }
  })
}

/// The loadout's messages, in order: each ability and the innate, the tiers of the
/// ability book (the bag and the alternates a surged press casts, `ability_book.book`, each
/// alternate at the tier of the ability that names it, `limited_action_set.shown_tier_of`, 0 for a gated ability whose AMP the set lacks),
/// each open action set with the bar the player has in it (the class's, or the one saved in
/// the builder) and the innate's index. The collected spells follow the bag's tiers.
fn loadout_sent(
  character_number character_number: Int,
  loadout loadout: Loadout,
  level level: Int,
  action_sets action_sets: limited_action_set.Saved,
  book book: List(Spell4BaseId),
  tiers tiers: spell_tier.SpellTiers,
  collected collected: List(ability_book.Collected),
) -> List(Effect) {
  let abilities =
    list.index_map(ability_book.bag(loadout:, level:), fn(base, bag_index) {
      Send(ability_book_frame.held_ability(character_number:, bag_index:, base:))
    })
  let innate = case loadout.innate {
    Some(_) -> [innate_index_frame()]
    None -> []
  }
  let locked =
    ability_book_frame.locked_by_set(
      gates: ability_book.gates(loadout:, level:),
      held_amps: fn(set) {
        limited_action_set.held_amps(saved: action_sets, set:)
      },
    )
  list.flatten([
    abilities,
    [
      Send(
        ability_book_frame.tiers(
          abilities: book,
          sets: ability_book_frame.every_set(),
          tier_of: fn(set, base) {
            limited_action_set.shown_tier_of(
              tiers:,
              saved: action_sets,
              set:,
              book:,
              locked:,
              base:,
            )
          },
        ),
      ),
    ],
    list.map(ability_book_frame.collected(character_number:, collected:), Send),
    list.map(
      limited_action_set.opened_frames(
        saved: action_sets,
        sets: limited_action_set.open_sets(saved: action_sets),
        class_bar: loadout.abilities,
      ),
      Send,
    ),
    innate,
  ])
}

/// 0x19F with index 0, the innate slot the loadout holds (`opcode.0x19f`).
fn innate_index_frame() -> Effect {
  let body =
    bit_stream.must(
      InnateIndexSet(innate_index: first_innate_slot),
      innate_index_set.encode,
    )
  Send(Frame(message_id: innate_index_set.message_id, body:))
}

/// What the world entry tells that differs from the client's.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "World entry",
      missing: "a world difficulty other than Normal, which instances, matching and PvP set: the server tells every player 0",
    ),
    gap.Entry(
      area: "World entry",
      missing: "that the reward properties (0x92C) belong right after the player's creation (0x19B): the client's code does not show it, so the place is the server's",
    ),
    gap.Entry(
      area: "World entry",
      missing: "the friend invites list (0x3BA): a play sends none, since no friend invite is stored and the client's lists are empty at each entry from character select; a map change keeps them, and nothing is sent again (fact 0x1405dd5a0.lists_map_change, only fairly sure)",
    ),
    gap.Entry(
      area: "World entry",
      missing: "the mail list (0x5A3): the stored mail is read after the join, as the character's own ask to the store, so the entry's frames hold none of it",
    ),
    gap.Entry(
      area: "World entry",
      missing: "the collectibles lists (datacubes, the galactic archive, pet flair, fortune cards): the client waits for no message and the server stores no unlock",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "the 0x04DF residence record's fields no client reader settles (the name, the neighbourhood, the community owner, the tile, the six values after the house's parts and the 64 raw bytes): the server sends each as 0 or empty, a marked guess",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "the 0x04E1 plot fields no client reader settles (the two 20-byte blocks, the upkeep charges and time, the build bonus and the build start time): the server sends each as 0, a marked guess",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "the house plot's build progress: a house stands at once, sent as build state 4 and stage 0 with no build animation",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "the end of a residence map: a map that is started runs until the server stops or the map crashes, and nothing ends one that holds no player",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "what the House recall does to an owner already inside their own instance of the Skyplot: the server moves nobody and logs one line, a marked guess, since the client's tables name no effect for a press there",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "the cooldown group 169 that the recall bar's House press (Spell4 38408) shares with the Stuck window's House button (Spell4 49882): the server runs one cooldown for both, and how the client shows it on the bar's button is not read",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "what the House recall does to a character that holds no residence: the server moves nobody and logs a warning, and answers a use of the housing hologram (Creature2 26350) with the housing result 'not a homeowner', a marked guess, since every character's bag holds the House item and the client's tables name no effect without a residence",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "whether abandoning a housing quest (Quest2 9160 or 9159) takes the home it gave: the server keeps it, a marked guess, since no client row removes a residence",
    ),
    gap.Entry(
      area: "Housing entry",
      missing: "what a use of the housing hologram (Creature2 26350) by a dead player does: the server moves nobody, a marked guess",
    ),
  ]
}

/// The character's address and barrier as it enters: at a play its own address, numbered by
/// the link, and a barrier made with no copy sent; at the Holocrypt's join the address and the
/// barrier it keeps, so a held frame or an unsettled intent outlives the unit that left.
fn attachment(
  previous previous: Option(#(CharacterAddress, Barrier)),
  play play: Int,
) -> #(CharacterAddress, Barrier) {
  case previous {
    Some(#(character, kept)) -> #(character, kept)
    None -> #(
      CharacterAddress(play:),
      barrier.new(revisions: Revisions(
        bars: 0,
        level: 0,
        quests: 0,
        items: 0,
        gear: 0,
        path: 0,
        title: 0,
        body: 0,
        guild: 0,
        tradeskills: 0,
        group: 0,
        achievements: 0,
        pvp_flag: 0,
      )),
    )
  }
}
