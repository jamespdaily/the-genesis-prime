//// The player's own character, as a stay keeps it: what the store loaded and what
//// the play has since changed of it, apart from what the unit of the player holds
//// (its place, life, look and casts, genesis_prime/unit/state `State`).
////
//// ```
//// the store's load ─▶ State ◀─ each feature of the connection that changes the
//// character (items, currencies, vendor, buyback, experience, quests, bars, chat)
//// the 60 s timer, a turn-in, a spend ─▶ Saves ─▶ the store's request, numbered
//// ```
////
//// - **The saves** name the login's writes: the epoch is the one the login was told
////   when it loaded the character (genesis_prime/platform/store/store `SessionEpoch`); the sequence
////   numbers the saves the login asks, from 1, so a save of one login that reaches
////   the database after a newer one of its own, as a save cut short by a stop can,
////   changes nothing.
//// - **A save asked and never answered** keeps its number, so a late answer is never
////   taken for a newer save's.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/account_currency.{type AccountCurrencies}
import genesis_prime/character/achievement_earn
import genesis_prime/character/barrier.{type Barrier}
import genesis_prime/character/challenge/challenge.{type Book}
import genesis_prime/character/character_ask
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/costume/costume
import genesis_prime/character/friendship/account_friends
import genesis_prime/character/friendship/account_status
import genesis_prime/character/friendship/friend_invite.{type Invites}
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/friendship/own_status
import genesis_prime/character/group/group
import genesis_prime/character/guild/guild
import genesis_prime/character/interaction
import genesis_prime/character/item/currency.{type Currencies}
import genesis_prime/character/item/rune_edit
import genesis_prime/character/loot_holder.{type Corpse, type Holder}
import genesis_prime/character/mail/mail
import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/character/pvp_flag
import genesis_prime/character/message as character_message
import genesis_prime/character/path_mission
import genesis_prime/character/path_reward
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/reputation_standing.{type Standings}
import genesis_prime/character/residence/decor_prop
import genesis_prime/character/residence/neighbour_invite
import genesis_prime/character/residence/visit
import genesis_prime/character/roll/roll
import genesis_prime/character/seat
import genesis_prime/character/trade/trade
import genesis_prime/character/tradeskill/circuit_craft
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/who_list
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel,
}
import genesis_prime/data/table/id.{type Item2Id, type PublicEventId}
import genesis_prime/data/world/event_medal.{type Reward}
import genesis_prime/data/world/grid_point.{type GridPoint}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/client_connection.{type Allowance}
import genesis_prime/platform/store/store.{
  type AccountId, type ActionSets, type Character, type CharacterId,
  type MoveRequest, type QuestRow, type SessionEpoch, SavePlace,
}
import genesis_prime/shared/creature/creature_drop.{type Drop, type DropList}
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/item/buyback.{type Buyback}
import genesis_prime/shared/item/gear.{type Gear}
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/character_address.{type CharacterAddress}
import genesis_prime/shared/player/place_save
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_report.{type Report}
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

/// What a character holds in a stay: the character as the store loaded it (which a join
/// at the Holocrypt asks the map with again), its id, the items it holds as the store
/// saved them (each with its own guid, its item2 id, where it is held and how many it
/// stacks), what it holds of each currency, its standing with each faction, the vendor window it has open (which a
/// purchase is made from, and a join of a world has none), what it has sold since it
/// entered (the list the vendor window offers to buy back), its experience, its quest
/// log, the bars it saved in the ability builder, the crafting recipes it has learned, the spell buttons its client holds for
/// the open cast objectives of the log (what the connection last told it with 0x176),
/// the quests the server completes for it once the connection is back in the world, what
/// its worn items give, its chat, and the numbering of its saves.
pub type State {
  State(
    loaded: Character,
    character_id: CharacterId,
    items: List(store.HeldItem),
    currencies: Currencies,
    /// What the character stands at with each faction, as the store saved it and the turn-ins
    /// since have moved it (genesis_prime/character/reputation_standing).
    standings: Standings,
    /// What the character's account holds of each account currency, as the login loaded it
    /// and the character's own turn-ins have saved it since
    /// (genesis_prime/character/account_currency).
    account_currencies: AccountCurrencies,
    /// The window the character holds open, a vendor's, a trainer's or a crafting station's:
    /// the client has one interaction at a time, so one result sets it.
    window: Option(interaction.OpenWindow),
    /// The chair the player sits in, set by its 0x014E and cleared by the stand-up that the
    /// client's 0x037E asks for or by the player's death (genesis_prime/character/seat); a move
    /// leaves it (marked guess there).
    seat: Option(seat.Seat),
    /// The chair unit id of a sit the unit has told its map and not had answered: the map
    /// answers with `ChairClaimed` (the seat is set) or `ChairRefused` (nothing is written). A
    /// second 0x014E meanwhile is dropped. Never saved: a new join starts with none.
    claiming: Option(Int),
    buyback: Buyback,
    experience: Int,
    /// The rested experience pool the character holds: the accrual at entry, less what kills took
    /// (genesis_prime/character/experience).
    rest_experience: Int,
    /// The experience the character holds on each of the four paths, as the store held it at
    /// login: every save writes it back unchanged, and the 0x6BC at entry shows it.
    path_experience: store.PathExperience,
    /// The paths the character has unlocked, a mask of 4 bits (path n is bit n) that always
    /// holds its own path: the store's mask at login and what its unlocks have saved since.
    /// The 0x6BC at entry shows it.
    unlocked_paths: Int,
    /// The time of the character's last path change in Unix milliseconds, none for a character
    /// that never changed its path: the store's time at login and what its changes have saved
    /// since. The 0x6BC at entry shows the time since it, and the change's cooldown counts from it.
    path_changed_at: Option(Int),
    quests: QuestLog,
    action_sets: limited_action_set.Saved,
    /// The crafting recipes the character has learned, TradeskillSchematic2 ids
    /// (genesis_prime/character/tradeskill/schematic_book).
    schematics: Set(Int),
    /// The mounts the character has collected, by their place in its collection, as the store
    /// held them at login or as a saved item use added them since.
    collected: List(ability_book.Collected),
    /// The tradeskills the character knows, as the store held them at login, by tradeskill id
    /// (genesis_prime/character/tradeskill/tradeskill_book).
    tradeskills: List(store.HeldTradeskill),
    /// The talents the character picked, as the store held them at login or as a saved pick
    /// or reset left them (genesis_prime/character/tradeskill/talents).
    talent_picks: List(store.HeldTalent),
    /// The achievement entries the character holds, as the store held them at login, by
    /// achievement id; a play's 0xAE list is built from them
    /// (genesis_prime/shared/player/achievement_book).
    achievements: List(store.HeldAchievement),
    /// The titles the character owns, as the store held them at login or as a grant saved them,
    /// by title id; a play's 0x18B is built from them and a map change keeps them
    /// (genesis_prime/character/title_grant).
    titles: List(store.HeldTitle),
    /// The crafting materials the supply satchel holds, as the store held them at login or as a
    /// saved take left them, by TradeskillMaterial id; a play's 0x25E is built from them
    /// (genesis_prime/character/item/supply_satchel).
    materials: List(store.HeldMaterial),
    /// The grid or circuit craft the character holds and the finish cast that runs on it.
    grid_craft: grid_craft.State,
    /// The centres stored for hidden variants, by TradeskillSchematic2 id
    /// (genesis_prime/character/tradeskill/discovery); a map change keeps them.
    hidden_centres: Dict(Int, GridPoint),
    /// The ignore and rival entries the character holds, as the store held them at login, by
    /// friendship id; a play's 0x3BE list is built from them and a map change keeps them.
    friendships: List(store.HeldFriendship),
    /// The characters `friendships` ignores, made when the list changes and held, so that the who
    /// row the player hides them by is not made again at each step.
    ignored: Dict(Int, Nil),
    /// What is held of the friends and neighbours and of what the client was told of them; a map
    /// change keeps it and a camp drops it with the character
    /// (genesis_prime/character/friendship/friend_status).
    friends: friend_status.State,
    /// The neighbour list and the one invite waiting for its answer; a map change keeps them
    /// (genesis_prime/character/residence/neighbour_invite).
    neighbouring: neighbour_invite.State,
    /// The friend invites the character holds and has sent, as a map change keeps them and a
    /// camp closes them (genesis_prime/character/friendship/friend_invite).
    invites: Invites,
    /// The group the client shows and the watch on the groups service, as a map change keeps
    /// them and a camp clears them (genesis_prime/character/group/group).
    group: group.State,
    /// The guild the client shows and the watch on the guilds service, as a map change keeps
    /// them and a camp clears them (genesis_prime/character/guild/guild).
    guild: guild.State,
    /// The custom channels the client holds and the watch on the channels service, as a map
    /// change keeps them and a camp clears them (genesis_prime/character/chat/custom_channels).
    channels: custom_channels.State,
    /// The trade record the client holds and the watch on the trades service; every end of a
    /// stay resets it (genesis_prime/character/trade/trade).
    trade: trade.State,
    /// What is left of the item store's catalog requests, none while the stay made none; every
    /// stay starts full (genesis_prime/character/item_store/item_store).
    store_requests: Option(Allowance),
    /// The count of /who requests and the row the who index was last told
    /// (genesis_prime/character/who_list).
    who: who_list.State,
    /// The reward track rows the character holds that the tables allow, as the store held them at
    /// login and as a claim saved them since: the claim of a milestone judges against them
    /// (genesis_prime/character/reward/contract_track).
    reward_tracks: List(store.HeldRewardTrack),
    /// The account's daily login row: the days counted, the last day counted and the day the
    /// rewards were claimed through, as the store held them at login and as the rule counted
    /// them since (genesis_prime/character/daily_login).
    daily_login: store.HeldDailyLogin,
    /// The GenericUnlockEntry ids the account holds, as the store held them at login and as an
    /// unlock saved them since; a play's 0x981 is built from them and an item whose set gives only
    /// entries listed here is already acquired (genesis_prime/character/generic_unlock).
    generic_unlocks: Set(Int),
    /// The looks the account has unlocked, the character's costumes and the one it wears.
    wardrobe: costume.Wardrobe,
    /// The entries of the account's inventory, in entry id order, as the store held them at
    /// login and as a take or a new entry changed them since.
    account_items: List(store.HeldAccountItem),
    /// The account's stored count of each entitlement, by Entitlement id, as the store held them
    /// at login and as a take saved them since; the counts the server gives are not in it
    /// (genesis_prime/shared/player/account_entitlement).
    account_entitlements: Dict(Int, Int),
    /// The TaxiNode ids the character has unlocked, in id order, as the store held them at login
    /// and as a click on a flight path creature saved them since; a play's 0x188 is built from
    /// them and the kind of a click on a flight path creature reads them
    /// (genesis_prime/character/taxi_unlock).
    taxi_nodes: List(Int),
    /// Whether the player was told the daily login window's state in this stay; a day timer
    /// that fires before the entry sends nothing.
    daily_login_told: Bool,
    /// The residence the character holds, as the store held it at login or as a `!settle` saved
    /// it; `None` before one is settled (the client's `HousingLib.IsResidenceOwner` is true once
    /// the residence id it holds is not 0).
    residence: Option(store.HeldResidence),
    /// Who may enter the residence, as the store holds it; public with none.
    privacy: ResidencePrivacyLevel,
    /// The residence's decor, placed or in the crate, as the store held it at login and as each saved
    /// change left it.
    decor: List(store.HeldDecor),
    /// The decor whose props stand in this stay, and the house doors
    /// (genesis_prime/character/residence/decor_prop).
    props: decor_prop.Held,
    /// The home of another player the player is visiting on the Skyplot, if any.
    visiting: visit.Visit,
    /// Whether the home a housing quest owes (`owes_home`) has been asked of the store in this
    /// stay, which a map change keeps: it is asked once, so a refused settle is asked again only
    /// at the next login.
    home_asked: Bool,
    /// The BindPoint id the character is bound at and the client was told (0x25E at entry,
    /// 0x016D after a bind); 0 when it holds none (the client's `HasBindPoint` finds no row).
    bind_point_id: Int,
    /// What the client was told of the account's friends and invites; a map change keeps it
    /// (genesis_prime/character/friendship/account_friends).
    account_friends: account_friends.State,
    /// What the client was told of each account friend's status, and the round's timer; a map
    /// change keeps it and a camp drops it with the character
    /// (genesis_prime/character/friendship/account_status).
    account_status: account_status.State,
    /// The mail the client was listed, with its goods, as the store listed it and the takes and
    /// deletes since have left it; a map change keeps it (genesis_prime/character/mail/mail).
    mail: mail.State,
    /// The timer of the player's commodity orders (genesis_prime/character/market/commodity).
    market: commodity.State,
    /// What the character holds of the auction house: its timer and what its lists show.
    auction: auction.State,
    buttons: Set(objective.Button),
    completing: List(Int),
    /// The public events the player won that it is still owed the pay of, in the order they
    /// ended. The end of an input starts the first, after the quests, when no ask is out and no
    /// draw is being answered (`Completing`).
    events_won: List(Won),
    gear: Gear,
    chat: chat.Chat,
    /// The player's own status in the friends window, held from the load until the camp.
    status: own_status.State,
    saves: Saves,
    /// The unit the character is attached to: the only sender of an `Event` or `Applied` it
    /// takes.
    unit: UnitAddress,
    /// The character as the unit knows it: the play the link numbered, which a message to the
    /// unit names as its sender.
    address: CharacterAddress,
    /// The loadout of the character's class and faction, which its ability book, class bar and
    /// bag read: the table data the map's answer to the join carries.
    loadout: Loadout,
    /// What orders a client intent against the copies the unit applies
    /// (genesis_prime/character/barrier).
    barrier: Barrier,
    /// The quest view and buttons the unit holds, as the character last sent them: a change
    /// of what the character would send is a new `Copy(Quests)`.
    sent_quests: copy.Quests,
    /// The `ref` of the last `Spend` the character answered, saved or refused (0 before the
    /// first): every items copy carries it, and a unit numbers its next spend above it
    /// (genesis_prime/unit/player/copies).
    spend_answered: Int,
    /// The newest report the attached unit gave, which a save falls back on when the unit's
    /// answer is late or the unit ended; none until the unit
    /// reports, and none again when a new unit is attached.
    report: Option(Report),
    /// The report the character waits for: the request it sent (the number the save will
    /// carry) and what follows the save. None unless a step is between its `ReportNow` and the
    /// answer.
    pulling: Option(Pulling),
    /// The place save asked and not yet decided: out (`asking`) or waiting to be asked again
    /// when the connection's save retry timer fires (genesis_prime/shared/player/save_retry).
    /// None otherwise; every other save cancels a waiting one first and takes a higher number.
    retry: Option(Retry),
    /// The number of the last pull the character sent (0 before the first): each pull takes the
    /// next, so a late report or deadline of a pull that was superseded is told by its number
    /// (the save sequence numbers the saves, not the pulls).
    pull_counter: Int,
    /// The number of the last probe the character sent (0 before the first).
    probe_counter: Int,
    /// The probes the character sent the unit and has no answer for, each with the trigger it
    /// stands for: a trigger that fires again while its probe is out sends none.
    probing: List(Probing),
    /// Whether the link paused the character (`Pause`) while it claims the account again: a move
    /// taken meanwhile is bounced to the unit.
    paused: Bool,
    /// Whether the attached unit's last message was taken: a later end of that unit is
    /// dropped. Cleared when a new unit is attached.
    unit_ended: Bool,
    /// The ask the character has out. While it is out the character's next message is its
    /// answer, the shell takes no other input.
    asking: Option(character_ask.Kind),
    /// The leave the map has answered (`Left`), while the old unit's end is awaited: only then
    /// does the camp end or the next join start. None at every
    /// other time, and at each stay's start.
    leaving: Option(Leaving),
    /// The turn-in the character asked the host to draw entropy for (`Draw`), with the facts it
    /// was taken against and the client's intent when a 0x035D asked it.
    rolling: Option(Rolling),
    /// The items the player is owed that no ask is out for yet: the lists of the creatures the
    /// player killed whose pick is not yet made, one for each item a kill drops, and the items
    /// of collect objectives a kill or a use gave. The end of an input starts the first when no
    /// ask is out and no draw is being answered (`Completing`), so a kill taken while one is
    /// out is not lost and never overwrites the decision that waits.
    loot_owed: List(Owed),
    /// The drops of the player's kills that lie for the player until their corpses' time runs
    /// out, which the take (a later step) moves into the bags. A kill puts its drops here and
    /// never in the bags (genesis_prime/character/loot_holder). Given up without a word when
    /// the stay ends.
    loot_holder: Holder,
    /// The player's PvP flag (genesis_prime/character/pvp_flag), kept across a map change.
    pvp_flag: pvp_flag.Flag,
    /// The kills' creatures the player is owed type 5 achievement credit for, in the order the
    /// kills came, that no ask is out for yet. The end of an input takes them as one batch
    /// when no ask is out and no draw is being answered (`Completing`), after the quests and
    /// before the loot, so a kill taken while an ask is out is not lost.
    achievements_owed: List(achievement_earn.Subject),
    /// The path mission progress of the character.
    path_book: path_mission.Book,
    /// The path rewards given and whether something is left to work out (`path_reward`).
    path_rewards: path_reward.Owing,
    /// The hobbies a level-up gave that no ask is out for yet (`owed_step`
    /// `hobbies_reconciled`).
    hobbies_owed: List(store.HeldTradeskill),
    /// The titles the character's completed achievements or its path's rewards name that it lacks,
    /// as a play finds them, a turn-in's achievements name them or the path's rewards are worked
    /// out, that no ask is out for yet: the end of an input takes them, one ask at a time
    /// (`owed_step` `titles_reconciled`).
    titles_owed: List(Int),
    /// The recipes the character's completed achievements reward that it has not learned yet.
    recipes_owed: List(Int),
    /// How far the judging of what the saved state proves to the achievements is
    /// (`achievement_stands`).
    stands: Stands,
    /// The reasons a request to talk to a unit or to accept or retry a quest was declined that
    /// are already logged: the first of a reason is a warning, a repeat a debug line
    /// (genesis_prime/character/interaction and genesis_prime/character/quest/quest `Declined`).
    logged: Set(String),
    /// The challenges of the Challenge log the client holds, the one the player has started and
    /// the completions of the stay (genesis_prime/character/challenge/challenge).
    challenges: Book,
    /// The zone the client last reported in this stay (its 0x63A or 0xF2), 0 before the first
    /// report: the zone whose chain the communicator calls are rung for again after a level rise
    /// or a quest state message (genesis_prime/character/quest/communicator_call).
    reported_zone: Int,
  )
}

/// An item the player is owed, in the order the events owed it.
pub type Owed {
  /// One pick of a creature's drop list, which the host's entropy rolls, lying at the corpse of
  /// the creature the kill left.
  Rolled(drops: DropList, corpse: Corpse)
  /// A kill's money: the player's share before the roll (`kill_money.share`), which the host's
  /// entropy rolls, lying at the corpse.
  Money(share: Float, corpse: Corpse)
  /// One of a collect objective's item (`collect_source`): no roll, and the grant asks again
  /// whether the objective is still short. A kill's lies at its corpse; a use's has none and
  /// goes into the bags.
  Given(item2_id: Item2Id, corpse: Option(Corpse))
  /// The take of the held loot of this id, which the player asked for (a take, or a vacuum,
  /// which owes one for each drop it takes): the drop stays in the holder until the store
  /// has saved it.
  Taking(loot_id: Int)
  /// A gathering tool a talk owes (`tool_grant.owed`): it goes into the bags.
  Tool(item2_id: Item2Id)
}

/// A leave the character has asked the map for: the unit that is leaving, what follows it, and
/// whether the map has answered (`left`) and the unit has ended (`ended`), which come in either
/// order. Only when both have does the camp end or the join start. Every message of the
/// leaving unit but its end is dropped meanwhile.
pub type Leaving {
  Leaving(
    unit: UnitAddress,
    then: character_ask.AfterLeave,
    left: Bool,
    ended: Bool,
  )
}

/// A report the character asked the unit for (`ReportNow`): its number, which is the number the
/// save will carry, and what follows the save.
pub type Pulling {
  Pulling(request: Int, then: after_save.AfterSave)
}

/// The place save last asked, held from its first ask until its answer is decided, so that an
/// answer that leaves the place unsaved can be asked again: the request as it was asked (the
/// same epoch and save sequence, so a request that committed answers `NothingSaved`; the wear
/// it holds is read afresh at each ask), what follows it, the asks made of it so far, and
/// whether an ask of it that got no answer may have committed it. While no ask is out, it is a
/// save waiting for its retry timer.
pub type Retry {
  Retry(
    request: MoveRequest,
    then: after_save.AfterSave,
    tries: Int,
    saved: character_ask.Saved,
  )
}

/// Whether a camp's save is held: the player has given up the stay and leaves after it, so no
/// frame of the client is taken and no periodic save is made meanwhile.
pub fn camp_held(retry retry: Option(Retry)) -> Bool {
  case retry {
    Some(Retry(then: after_save.Camped, ..)) -> True
    Some(Retry(then: after_save.Playing, ..))
    | Some(Retry(then: after_save.Leaving(..), ..))
    | Some(Retry(then: after_save.Rejoining(..), ..))
    | None -> False
  }
}

/// A probe the character sent the unit for `trigger`, numbered `probe`.
pub type Probing {
  Probing(probe: Int, trigger: character_message.Trigger)
}

/// What waits for the entropy its rewards need, and how many values of the host's stream it
/// asked for (`Draw`).
pub type Rolling {
  Rolling(count: Int, waiting: Waiting)
}

/// The decision that waits for entropy: a turn-in, a purchase whose made stacks roll their
/// random stats, the pick of a drop, a kill's money, or the number of a random roll. `seq` is the client's intent that asked it, none for one
/// the server made (a completed quest, a development command's gift).
pub type Waiting {
  WaitingLoot(drops: DropList, corpse: Corpse, facts: unit_facts.Facts)
  /// The roll of a kill's money.
  WaitingMoney(share: Float, corpse: Corpse, facts: unit_facts.Facts)
  WaitingTurnIn(
    turn_in: quest_turn_in.TurnIn,
    facts: unit_facts.Facts,
    seq: Option(Int),
  )
  WaitingPurchase(
    purchase: vendor_purchase.Purchase,
    facts: unit_facts.Facts,
    seq: Option(Int),
  )
  /// The pick of the item a loot bag the character opens, or gear it salvages, gives among `drops`.
  WaitingBagOpen(bag: store.HeldItem, drops: List(Drop))
  /// A decision of a craft or a gather.
  WaitingCraft(waiting: CraftWaiting)
  /// The element an accepted rune slot request rolls.
  WaitingRuneSlot(asked: rune_edit.Asked, facts: unit_facts.Facts, seq: Int)
  /// The number of a random roll the player asked for, drawn in `range`, to be written with the
  /// `realm` the connection serves.
  WaitingRoll(realm: Int, range: roll.Range)
}

/// The decision of a craft or a gather that waits for entropy.
pub type CraftWaiting {
  /// Where an accepted additive moves the marker of the grid craft held.
  WaitingAdditive(addition: grid_craft.Addition, seq: Int)
  /// The element of each socket of a circuit craft that starts.
  WaitingCircuitStart(starting: circuit_craft.Starting, facts: unit_facts.Facts)
  /// The roll of the circuit craft `held` whose finish cast landed.
  WaitingCircuitRoll(
    judged: circuit_craft.Judged,
    held: store.CurrentCraft,
    facts: unit_facts.Facts,
  )
  /// The items a broken harvest node gives.
  WaitingGather(gathered: harvest_node.Gathered, facts: unit_facts.Facts)
}

/// How far a play's judging of the saved state is, which a join from inside the world carries.
pub type Stands {
  /// The judging is owed: the end of the next input asks it. A play owes it, and so does a reward
  /// recipe that a slot names. What it proves is complete from `played_filetime`, the moment the
  /// character entered or the first such recipe was learned.
  StandsOwed(played_filetime: Int)
  /// Its save was asked and no answer has come. Should none come, the next event asks it again,
  /// alone and from the same moment, before the event's own save, and a turn-in holds its rows in
  /// its own save: a save replaces an incomplete row whole, so the event's alone could take away
  /// what the store holds of the lost one.
  StandsAsked(played_filetime: Int)
  /// It is done for this play.
  StandsJudged
}

/// A public event the player was in when it was won, with what it rewards the player with.
pub type Won {
  Won(event_id: PublicEventId, reward: Reward)
}

/// Whether the end of an input has something to complete for the character: a quest the server
/// owes, the pay of a won public event, a home a housing quest owes, a hobby of a level-up, a
/// title or a reward recipe the character lacks, the judging of the saved state a play owes, what
/// it owes achievement credit for, the kills and uses not yet counted for the path missions, a
/// path's rewards to work out, or an item a kill owes. The connection fires the completion only when this holds, so the
/// facts are built only then.
pub fn owes_completion(state state: State) -> Bool {
  case
    state.completing,
    state.events_won,
    state.hobbies_owed,
    state.titles_owed,
    state.recipes_owed,
    state.achievements_owed,
    state.path_book.owed,
    state.loot_owed
  {
    [], [], [], [], [], [], [], [] ->
      case state.stands {
        StandsOwed(..) -> True
        StandsAsked(..) | StandsJudged ->
          owes_home(state:)
          || path_reward.looks(owing: state.path_rewards, items: state.items)
      }
    _, _, _, _, _, _, _, _ -> True
  }
}

/// The quests "Housing of the Future", both of level 14: Quest2 9160 for the Exile and 9159 for
/// the Dominion (LevelUpUnlock 124 and LocalizedText 552563 name the call that offers it).
const housing_quests = [9160, 9159]

/// Whether the character is owed a home: it holds no residence, its log holds a housing quest
/// that is accepted, achieved or completed (states 1 to 3), and this stay has not asked yet. That
/// the quest taken is what gives the home is the server's design: no client row says it.
pub fn owes_home(state state: State) -> Bool {
  state.residence == None
  && !state.home_asked
  && list.any(housing_quests, fn(quest_id) {
    case quest_log.stored_state(log: state.quests, quest_id:) {
      1 | 2 | 3 -> True
      _ -> False
    }
  })
}

/// What the unit reads of the quest log, as a copy: the view and the Spell4 ids of the buttons
/// the client holds.
pub fn quests_copy(
  quests quests: QuestLog,
  buttons buttons: Set(objective.Button),
) -> copy.Quests {
  copy.Quests(
    view: quest_log.view(log: quests),
    held_buttons: set.map(buttons, fn(button) { button.spell4_id.value }),
  )
}

/// The epoch the login was told, which every store request of this login that
/// writes the character is fenced by, the number of the last save it asked (0
/// for a login that asked none), the place save asked and not answered yet, and the last
/// place save the store answered as saved, as long as no other write of the place came
/// after it: `None` when there is none. `return_place` is where a plot's or a
/// dungeon's exit returns the player to: the place it left for a plot, or that of the dungeon
/// transport it clicked last. Every place save writes it beside the place, and it is `None`
/// before the first of either.
pub type Saves {
  Saves(
    session_epoch: SessionEpoch,
    return_place: Option(Place),
    /// The stay's map when its instance says where a login goes back to, a dungeon copy or a
    /// visited home, `None` for any other map: a place save writes the instance beside the
    /// place.
    copy: Option(MapId),
    save_sequence: Int,
    asked: Option(MoveRequest),
    acknowledged: Option(MoveRequest),
  )
}

/// The instance a save of `place` writes: the stay's, for a place in the world of the stay's
/// map. The map is named at its join, so the save of a move to another world writes none.
pub fn copy_beside(saves saves: Saves, place place: Place) -> Option(Int) {
  let world_id = start_place.world_id(place)
  case saves.copy {
    Some(map) if map.world_id == world_id -> Some(map.instance)
    Some(_) | None -> None
  }
}

/// The saves after the next one, one above the last this login asked, and that
/// number: for a request that carries the save's number itself.
pub fn next_save(saves saves: Saves) -> #(Saves, Int) {
  let save_sequence = saves.save_sequence + 1
  #(Saves(..saves, save_sequence:), save_sequence)
}

/// The saves once the place save `request` is asked.
pub fn asking_save(saves saves: Saves, request request: MoveRequest) -> Saves {
  Saves(..saves, asked: Some(request))
}

/// The saves once the store answered the place save it was asked as saved.
pub fn acknowledge_asked(saves saves: Saves) -> Saves {
  Saves(..saves, asked: None, acknowledged: saves.asked)
}

/// The saves once the store was asked a write of what a place save holds that is not a place
/// save (the place itself, or an item's loss at a repair): what it holds is no longer what the
/// last acknowledged place save wrote.
pub fn forget_acknowledged(saves saves: Saves) -> Saves {
  Saves(..saves, acknowledged: None)
}

/// Whether `request` repeats the last acknowledged save: it differs from it in nothing but its
/// number and its time, and its time is under `place_save.repeat_age_ms` after the
/// acknowledged one's. A repeat writes the store nothing new.
pub fn repeats_acknowledged(
  saves saves: Saves,
  request request: MoveRequest,
) -> Bool {
  case saves.acknowledged {
    Some(held) ->
      request.saved_at_unix_ms - held.saved_at_unix_ms
      < place_save.repeat_age_ms
      && SavePlace(
        ..held,
        save_sequence: request.save_sequence,
        saved_at_unix_ms: request.saved_at_unix_ms,
      )
      == request
    None -> False
  }
}

/// The save of where the player stands now at `place`, named by the login's epoch and
/// numbered one above the last save this login asked, and the saves that hold that
/// number, with the `health` the player keeps (`player_life.saved_health`) and the
/// `experience` and `level` it has and the `quests` rows of the quest log the player
/// keeps (`quest_log.rows`) and the `action_sets` slots of the bars it has saved, the
/// ability tiers and the AMPs it holds (`limited_action_set.rows`); the whole lists
/// replace the stored rows, so a slot, tier or AMP the lists leave out is deleted; the
/// account's `daily_login` row counts the login days it holds, and the save raises them
/// and never lowers them; `wear` is the loss of durability of the items worn or in the bags
/// (`wear.to_save`).
pub fn save(
  saves saves: Saves,
  account_id account_id: AccountId,
  character_id character_id: CharacterId,
  saved_at_unix_ms saved_at_unix_ms: Int,
  place place: Place,
  health health: Option(Int),
  experience experience: Int,
  rest_experience rest_experience: Int,
  path_experience path_experience: store.PathExperience,
  level level: Int,
  quests quests: List(QuestRow),
  action_sets action_sets: ActionSets,
  daily_login daily_login: store.HeldDailyLogin,
  wear wear: List(store.DurabilityChange),
) -> #(Saves, MoveRequest) {
  let #(saves, save_sequence) = next_save(saves:)
  #(
    saves,
    SavePlace(
      account_id:,
      character_id:,
      session_epoch: saves.session_epoch,
      save_sequence:,
      saved_at_unix_ms:,
      place:,
      return_place: saves.return_place,
      copy: copy_beside(saves:, place:),
      health:,
      experience:,
      rest_experience:,
      path_experience:,
      level:,
      quests:,
      action_sets:,
      daily_login:,
      wear:,
    ),
  )
}
