//// The character's asks and how each ends: one table, kind
//// by outcome. A pure rule, read by genesis_prime/character/character_rule at an `Answered` and by
//// the host, which waits for the answer.
////
//// ```
//// kind ───────────────── outcome ──────────────────────────────────────────▶ next
//// TurningIn   an answer of the turn-in ─▶ ReadTurnIn   (quest_turn_in.answered: saved, or not saved)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8, the pending work discarded,
////                                                nothing saved (the store may be committing)
//// ResettingAmps an answer of the items ─▶ ReadResettingAmps   (the credits left, not saved,
////             refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8, nothing saved (the request holds the
////                                                place, and the store may be committing it with the
////                                                lists and the credits)
//// SavingPlace an answer of the save    ─▶ ReadSave   (saved: the lines)
////             unavailable, not running, ended, no answer in time, the server began stopping
////                                     ─▶ SaveUnanswered   the outcome for `save_retry.decide`, which
////                                                says whether the save is asked again; a give-up warns,
////                                                and for no answer in time says whether the place was
////                                                saved is unknown, as the store may have committed it
//// MovingItem, MovingSatchel, Buying, Selling, Repairing, ChangingRunes, Converting, Granting, TakingCash, PayingFare, Spending
////             an answer of the items  ─▶ ReadMovingItem, ReadMovingSatchel, ReadBuying, ReadSelling, ReadRepairing, ReadChangingRunes, ReadConverting, ReadGranting, ReadTakingCash, ReadPayingFare, ReadSpending
////                                        (the kind's rule: saved, not saved, refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (a spend: the store may have committed the spend and
////                                                its recipes together, so the next entry reads both;
////                                                no copy and no 0x085F is sent; a repair: its items
////                                                are left out of the save)
////                                     ─▶ RentalsUnanswered  instead, for EndingRentals (the
////                                                delete of rented mounts that are over, answered
////                                                with ReadEndingRentals): a warning, the timer
////                                                asks again
////                                     ─▶ ExpiryUnanswered   instead, for the delete of an item
////                                                that ran out: a warning, the item stays and its
////                                                timer asks again, as the player asked for nothing
//// Learning    an answer of the schematics ─▶ ReadLearning   (Learned, NotHeld, SchematicRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the set stays)
//// Tradeskilling an answer of the tradeskills ─▶ ReadTradeskilling   (TradeskillsSaved, TradeskillsAlreadyStored,
////                                                                    TradeskillsNotHeld, TradeskillsRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the book stays;
////                                                the next login loads what the table holds)
//// ChangingTalents an answer of the talents ─▶ ReadChangingTalents   (TalentPicked,
////                                        TalentAlreadyPicked, TalentTierTaken, TalentsReset, TalentsNotReset,
////                                        TalentsNotHeld, TalentsRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads what the store holds)
//// SavingAchievements an answer of the achievements ─▶ ReadSavingAchievements   (AchievementsSaved,
////                                        AchievementsAlreadyStored, AchievementsNotHeld, AchievementsRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the held list
////                                                stays; the next login loads what the table holds)
//// SavingPathMissions an answer of the path missions ─▶ ReadSavingPathMissions   (PathMissionsSaved,
////                                        PathMissionsAlreadyStored, PathMissionsNotHeld, PathMissionsRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed: the place save
////                                                lowers no path total)
//// ClaimingPathReward an answer of the path missions ─▶ ReadClaimingPathReward   (PathRewardPaid,
////                                        PathMissionsAlreadyStored, PathMissionsNotHeld, PathMissionsRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed, and the bags held
////                                                would lack its item; the next login loads both)
//// SavingTaxiNode an answer of the taxi nodes ─▶ ReadSavingTaxiNode   (TaxiNodeSaved, TaxiNodeAlreadyStored,
////                                        TaxiNodeNotHeld, TaxiNodeRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the node set
////                                                stays; the next login loads what the table holds)
//// SavingTitle an answer of the titles ─▶ ReadSavingTitle   (TitleSaved, TitleAlreadyStored,
////                                        TitleNotHeld, TitleRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the held list
////                                                stays; the next login loads what the table holds)
//// JudgingAchievements, LearningReward, SavingTitle of an achievement
////             an answer                ─▶ as SavingAchievements, Learning, SavingTitle (a
////                                                reward recipe's is ReadLearningReward)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ OwedAgain   instead of Lost: a warning, and the next play
////                                                owes it again (`owed_at_a_play`)
//// RevokingTitle an answer of the titles ─▶ ReadRevokingTitle   (TitleSaved, TitleAlreadyStored,
////                                        TitleNotOwned, TitleNotHeld, TitleRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the held list
////                                                stays; the next login loads what the table holds)
//// SavingShownTitle an answer of the titles ─▶ ReadSavingShownTitle   (TitleSaved, TitleNotHeld,
////                                        TitleRefused; TitleAlreadyStored is an invariant failure)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no copy and no 0x189
////                                                follow; the next login loads what the table holds)
//// Costuming   an answer of the costumes ─▶ ForCostume    (CostumeSaved, CostumeNotSaved,
////                                        CostumeRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame follows;
////                                                the next login loads what the tables hold)
//// Unlocking   an answer of the items   ─▶ ReadUnlocking   (the total after, not saved, refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads the mask and the total the store holds)
//// ClaimingRewardTrack an answer of the items ─▶ ReadClaimingRewardTrack   (the claim saved, a claim
////                                        another sitting made first, not saved, refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads the mask and the credits the store holds)
//// ClaimingDailyLogin an answer of the items ─▶ ReadClaimingDailyLogin   (the claim saved, a claim
////                                        another sitting made first, not saved, refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads the row and the bags the store holds)
//// TakingAccountItem, GivingAccountItem an answer of the account inventory ─▶ ReadTakingAccountItem, ReadGivingAccountItem
//// BuyingOffer, ListingPurchases        an answer of the account inventory ─▶ ReadBuyingOffer, ReadListingPurchases
////             (taken, added or bought, the entry gone, too dear, not saved, refused, listed)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads the entries, the bags and the totals)
//// UnlockingGeneric an answer of the items ─▶ ReadUnlockingGeneric   (the spend and the entries saved,
////             not saved, refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads the items and the entries the store holds)
//// OpeningBag  an answer of the items   ─▶ ReadOpeningBag   (the bag removed and the yield given, not saved,
////             refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads the items the store holds)
//// Gathering   an answer of the items   ─▶ ReadGathering    (the materials, stacks and experience of
////                                                         a broken harvest node)
//// Crafting    an answer of the items   ─▶ ReadCrafting     (the materials taken, the item made and the
////             experience added, not saved, refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads the items, the materials and the
////                                                experience the store holds)
//// GridCrafting an answer of the grid craft ─▶ ReadGridCraft (a start, an additive, a finish or
////             an abandon: saved, not saved, refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads what the store holds)
//// Changing    an answer of the items   ─▶ ReadChanging   (the total after or saved, not saved, refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads the path, the time and the total the
////                                                store holds)
//// Binding     an answer of the bind     ─▶ ReadBinding   (BindSaved, BindNotHeld, BindRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the id stays)
//// Informing   an answer of the info     ─▶ ReadInfo   (InfoFound, InfoNotFound)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (nothing was written; no 0x599 is sent)
//// Finding     an answer of the friendships ─▶ ReadFound   (CharacterFound, CharacterNotFound)
//// Listing     an answer of the friendships ─▶ ReadListing   (FriendshipSaved, FriendshipAlreadyStored,
////                                                           FriendshipMissing, FriendshipNotHeld,
////                                                           FriendshipRefused)
//// Accepting   an answer of the friendships ─▶ ReadAccepting   (FriendshipsAccepted, FriendshipAcceptRefused,
////                                                           FriendshipRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (a find wrote nothing; a write or an accept may have
////                                                committed, so no frame is sent and the next login
////                                                loads the rows)
//// FindingNeighbour an answer of the residence ─▶ ReadNeighbourFound (whose home the name or the
////             unavailable, not running, ended, no answer in time   identity of an invite names)
////                                     ─▶ ReadNeighbourFound(None)   the read changed nothing
//// Neighbouring an answer of the neighbours ─▶ ReadNeighbouring   (an accept, an evict, a level)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads the list the store holds)
//// FindingMailRecipient, SendingMail, TakingMail, ListingMail, OpeningMail, DeletingMail
////             an answer of the friendships (the find) or of the mail ─▶ ReadMailRecipient, ReadMailSent,
////                                        ReadMailTaken, ReadMailListed, ReadMailOpened, ReadMailDeleted
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (a send or a take may have committed, so no frame is
////                                                sent and nothing is asked again; the next login
////                                                loads the items, the credits and the mail)
////                                     ─▶ MailUnlisted   instead, for a ListingMail after the entry's
////                                                (`MailCame`): a warning, and the mail timer asks
////                                                again, as a settle can be repeated and nothing of
////                                                the bags or the purse waits on it
//// SavingReport an answer of the support reports ─▶ ReadReportSaved
//// FindingReportedPlayer an answer of the friendships (the find) ─▶ ReadReportedPlayerFound   (found: then the save of the report about that character)
//// SavingPlayerReport an answer of the support reports ─▶ ReadPlayerReportSaved   (saved: then the ignore entry the report asked for, when it asked)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the row may have committed; the client expects no
////                                                answer, so no frame is sent)
//// LoadingKeySet, SavingKeySet, SavingKeySetKind
////             an answer of the key bindings ─▶ ReadKeySetLoaded, ReadKeySetSaved, ReadKeySetKindSaved
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (a save may have committed; the client sends a set
////                                                only to the server and asks for it again at entry)
//// ListingAccountFriends, WritingAccountFriends
////             an answer of the account friends ─▶ ReadAccountFriends, ReadAccountFriendsWritten
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8, for a write (it may have committed)
////                                     ─▶ AccountFriendsUnlisted   instead, for a read: a warning
//// SavingOwnStatus an answer of the save   ─▶ ReadOwnStatusSaved   (saved, name taken, not held,
////                                                           refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the save may have committed; the next login shows
////                                                what the store holds)
//// Decorating  an answer of the decor    ─▶ ReadDecor   (DecorSaved, DecorNotSaved, DecorRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the change may have committed; no frame, the next
////                                                login loads the crate, the purse and the bags)
//// Settling    an answer of the residence ─▶ ReadSettling   (ResidenceSettled, ResidenceAlreadySettled,
////                                                           ResidenceNotHeld, ResidenceRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; no frame, the next
////                                                login loads what the table holds)
//// SavingPrivacy  an answer of the residence ─▶ ReadPrivacySaved   (PrivacySaved, ResidenceNotHeld,
////                                                           ResidenceRefused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the write may have committed; the next entry's
////                                                0x010E shows what the home holds)
//// ListingHomes   an answer of the homes      ─▶ ReadHomesListed   (OpenHomes)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ ReadHomesListed(None)   nothing is sent, the player goes on
//// Readying    an answer of the trades service ─▶ ReadTrades   (Go, Swapped, NotSwapped, Unknown)
////             not running, ended, no answer in time
////                                     ─▶ ReadTrades(Unknown)   the trade feature ends the
////                                                connection, the place saved
//// BankingGuild an answer of the guilds service ─▶ ReadBank (moved, refused), ReadGuildItems,
////                                                ReadGuildRepair (paid, refused)
////             not running             ─▶ ReadBank or ReadGuildRepair(refused)  nothing was
////                                                written
////             unknown, ended, no answer in time
////                                     ─▶ Lost    reason 8; the connection's end saves the place
////                                                (the store may have committed the move; the
////                                                items of a repair are left out of the save)
//// Swapping    an answer of the items   ─▶ ReadSwap   (saved, not saved, refused)
////             unavailable, not running, ended, no answer in time
////                                     ─▶ ReadSwap(Error)   the service is told Unknown, then the
////                                                connection ends, the place saved
//// Visiting, Resetting  an answer of a dungeon's copy ─▶ ReadCopyUse, ReadCopyReset
////             not running, ended, no answer in time ─▶ the same, with the answer the copy
////                                        would give: not in use; not reset, save that a copy
////                                        no map runs is as new
//// Summoning   an answer of the map     ─▶ ReadSummoned, or ReadNotSummoned with its reason
////             not running, ended, no answer in time
////                                     ─▶ NotAnswered   one system line "not summoned", the player goes on
//// LeavingMap  Left                     ─▶ ReadLeft        the unit's end is next (`character_rule`)
////             not running, ended       ─▶ NoMapHolds      the same: no map holds the player
////             no answer in time       ─▶ Unanswered   reason 8 logged as a warning, nothing saved
////                                                (the map drops the player by its watch)
//// Loading     an answer of the store   ─▶ ReadWorld   (genesis_prime/character/world_entry)
//// Joining     an answer of the map     ─▶ ReadJoin (genesis_prime/character/world_entry)
//// Loading, Joining
////             unavailable, not running, ended, no answer in time
////                                     ─▶ Unanswered   reason 8 logged as a warning, nothing saved
//// any other   the server began stopping ─▶ Stopped
////             an answer none it asked   ─▶ NotAsked
//// ```
////
//// - **One feature reads each answer.** `ReadStore` carries a `Reading` and `ReadMap` a
////   `MapReading`: the answer (the store's, the guilds or trades service's, the map's, or that
////   none came, where the feature goes on without one) with the data of the kind that asked for
////   it, so the rule that reads it never matches the kind again. Each is of one feature's type
////   (`ForMail(MailReading)`), which that feature's `answered` or `map_answered` reads, so a new
////   ask of a feature changes this module and the feature's own files, and not the router.
//// - Each kind expects the answers of one group (`expects`), and an answer of another group is
////   none it asked for.
//// - **`Ended`** is an ask that ended with nothing for a feature to read: `Lost`, `Unanswered`,
////   `Stopped` or `NotAsked` above. The router alone reads it, the same way for every kind.
//// - **`end_saves`** says whether an end of the connection saves the place while a kind is out:
////   not for a kind whose own request holds the place (a turn-in, an AMP reset, a save), the
////   kinds that leave the stay (`LeavingMap`) or hold no player yet (`Loading`, `Joining`). It
////   replaces the connection's status list `holds_a_player`.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/chat/dev_command
import genesis_prime/character/costume/costume
import genesis_prime/character/friendship/account_friends
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friendship
import genesis_prime/character/friendship/own_status
import genesis_prime/character/guild/founding
import genesis_prime/character/item/conversion
import genesis_prime/character/item/inventory
import genesis_prime/character/item/rune_install
import genesis_prime/character/item/satchel_move
import genesis_prime/character/mail/mail
import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/character/path_mission
import genesis_prime/character/path_window
import genesis_prime/character/quest/quest_turn_in.{type TurnIn}
import genesis_prime/character/residence/decor
import genesis_prime/character/residence/neighbours.{type Neighbour}
import genesis_prime/character/stylist/stylist
import genesis_prime/character/support/report
import genesis_prime/character/tradeskill/craft
import genesis_prime/character/tradeskill/gather
import genesis_prime/character/tradeskill/grid_craft
import genesis_prime/character/tradeskill/schematic_book
import genesis_prime/character/tradeskill/talents
import genesis_prime/character/tradeskill/tradeskill_book
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/vendor/vendor_repair
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/neighbour_level.{type NeighbourLevel}
import genesis_prime/data/message/residence_privacy_level.{
  type ResidencePrivacyLevel,
}
import genesis_prime/data/message/schematic_learned.{type SchematicLearned}
import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/item_gives.{type ItemGives}
import genesis_prime/platform/store/store.{
  type GuildId, type HeldItem, type MoveAnswer, ActionSetRefused,
  ExperienceRefused, HealthRefused, NothingSaved, PlaceRefused, PlaceSaved,
  QuestLogRefused,
}
import genesis_prime/platform/trades/trades_rule.{type InviteRef}
import genesis_prime/shared/friendship/neighbour_tell
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/player/achievement_book
import genesis_prime/shared/player/after_save.{type AfterSave}
import genesis_prime/shared/player/save_retry
import genesis_prime/shared/unit/unit_facts
import gleam/bool
import gleam/int
import gleam/option.{type Option, None, Some}

/// Who asked for a reset: the dialog of the visit `visit`, the command `/resetinstances`,
/// forwarded as `seq`, or the start of a group finder's match, whose copy is `copy` and
/// which started at the Unix time `started_unix_ms`.
pub type ResetAsker {
  ByDialog(visit: Int)
  ByCommand(seq: Int)
  ByMatch(copy: MapId, started_unix_ms: Int)
}

/// What follows the map's answer to a leave (`LeavingMap`) and the end of the old unit that
/// follows it.
pub type AfterLeave {
  /// The camp: 0x0594 and a new character select (`link_message.ToSelect`).
  ToCharacterSelect
  /// The Holocrypt, a departures terminal or a `!go` into another world: the map of `place`'s
  /// world is asked to take the player there, with `health` as its saved health (`None` is a
  /// full one), and its entry burst follows, then the system line `told` when there is one. The
  /// old unit writes no burst for it.
  JoinAt(place: Place, health: Option(Int), told: Option(String))
}

/// Why a title is saved.
pub type TitleSource {
  /// The dev command `!title`: its answer writes the system line "title N granted".
  ByDevCommand
  /// An earned achievement, or a path reward the character is owed: its answer sends only the
  /// 0x18A, and `then` are the titles owed with it that wait for their asks, in order.
  ByAchievement(then: List(Int))
}

/// What a paid fare is for: the flight or shuttle over the routes `route_ids`, asked by the
/// client's intent `seq` from the window on the unit `unit_id`, or the rapid transport. Each
/// ends at `place`, which the player is moved to with the `health` its unit had at the request
/// or the go.
pub type FareFor {
  Flight(
    route_ids: List(Int),
    seq: Int,
    unit_id: Int,
    place: Place,
    health: Int,
  )
  RapidTransport(place: Place, health: Int)
}

/// A looted tax asked of the store: the guild whose bank takes it, and the credits the purse
/// would hold with no tax, against which the store's answer is read.
pub type Taxing {
  Taxing(guild: GuildId, after: Int)
}

/// An ask the character has out. It is held in the state while it is out, and the next message
/// of the character is its answer.
pub type Kind {
  /// A turn-in the store is asked to save, made against `facts` (the place and life the ask
  /// carries, and what its answer counts), for the client's intent `seq` when a 0x035D asked it
  /// and for none when the server completes the quest.
  TurningIn(turn_in: TurnIn, facts: unit_facts.Facts, seq: Option(Int))
  /// A costed AMP reset the store is asked to save, for the client's intent `seq`: the sets as
  /// the reset leaves them (`saved`), and the frames that tell the client of it.
  ResettingAmps(saved: limited_action_set.Saved, frames: List(Frame), seq: Int)
  /// The place saved, with a report the unit gave, and what follows the answer.
  SavingPlace(then: AfterSave)
  /// A change of the held items the store is asked to save (`moving`: a move, merge, split or
  /// delete), made against `facts`, for the client's intent `seq`, or for none when the item ran
  /// out.
  MovingItem(
    moving: inventory.Moving,
    facts: unit_facts.Facts,
    seq: Option(Int),
  )
  /// A move of crafting material between the bags and the supply satchel the store is asked to
  /// save (`moving`), made against `facts`, for the client's intent `seq`.
  MovingSatchel(moving: satchel_move.Moving, facts: unit_facts.Facts, seq: Int)
  /// A buy or buy back the store is asked to save, for the client's intent `seq`, or for none
  /// when a development command gives the items.
  Buying(
    purchase: vendor_purchase.Purchase,
    facts: unit_facts.Facts,
    seq: Option(Int),
  )
  /// A sale the store is asked to save, for the client's intent `seq`.
  Selling(sale: vendor_sale.Sale, facts: unit_facts.Facts, seq: Int)
  /// A repair the store is asked to save, for the client's intent `seq`.
  Repairing(repair: vendor_repair.Repair, facts: unit_facts.Facts, seq: Int)
  /// A change of an item's runes, which the store is asked to save, for the client's intent
  /// `seq`.
  ChangingRunes(change: rune_install.Change, facts: unit_facts.Facts, seq: Int)
  /// A resource conversion the store is asked to save, for the client's intent `seq`.
  Converting(
    converting: conversion.Converting,
    facts: unit_facts.Facts,
    seq: Int,
  )
  /// The currency total a development command sets, which the store is asked to save.
  Granting(grant: dev_command.Grant)
  /// The take of the held cash of loot id `loot_id`: the store is asked to set the currency
  /// `currency_type_id` from the total `held` to the total with the cash added, for the player's
  /// unit `looter_unit_id`, which the answer to the take names.
  TakingCash(
    loot_id: Int,
    currency_type_id: Int,
    held: Int,
    looter_unit_id: Int,
    /// The tax the store was asked to take of the cash, `None` for a take of no tax.
    taxing: Option(Taxing),
  )
  /// The payment of the fare `fare` of the flight or shuttle over the routes, or of the rapid
  /// transport to a place, as `for` says: the store is asked to set the credits to the total
  /// after it, and the answer writes the total.
  PayingFare(fare: Int, for: FareFor)
  /// The spend of `item`, as the character holds it, which the unit predicted as `ref` and the
  /// store is asked to save (`spend`: the lowered count or charges, or the item removed), made
  /// against `facts`, together with what the item `gives`, which the same store request
  /// saves. Its answer, whatever it is, is an items copy that names `ref`
  /// answered; a failure to answer ends the connection and sends none.
  Spending(
    ref: Int,
    item: HeldItem,
    spend: item_charge.Spend,
    facts: unit_facts.Facts,
    gives: ItemGives,
  )
  /// The learn of the crafting recipes the store is asked to save (`schematic_book.learn` made
  /// each of `messages`): the frames and the set change wait for the store's answer.
  Learning(messages: List(SchematicLearned))
  /// The learn of the recipes completed achievements reward
  /// (`owed_step.recipes_reconciled`): as `Learning`, but nobody asked for it and the next
  /// play owes it again.
  LearningReward(messages: List(SchematicLearned))
  /// The entries `changes` of the character's tradeskill book the store is asked to save (a learn
  /// or a swap: `tradeskill_book.learn` made them), made against `facts` (what the answer's quest
  /// count reads), for the client's intent `seq`: the book change and the frames of 0x0860 wait
  /// for the store's answer, and so does the intent, so a second learn is judged against the
  /// book this answer leaves. A hobby a level-up gave is saved so too, with no client intent
  /// (`seq` is none).
  Tradeskilling(
    changes: List(store.HeldTradeskill),
    facts: unit_facts.Facts,
    seq: Option(Int),
  )
  /// The pick or the reset of a tradeskill's talents the store is asked to make, for the
  /// client's intent `seq`: the frames, the picks and the currency wait for the store's answer,
  /// and so does the intent, so a second request is judged against what this answer leaves.
  ChangingTalents(request: store.TalentsRequest, seq: Int)
  /// The unlock of a path the store is asked to make (`unlock`: the mask and the Service Token
  /// total, from what the character holds to what it holds after), for the client's intent
  /// `seq`: the frames and the character's mask and snapshot wait for the store's answer, and so
  /// does the intent, so a second request is judged against what this answer leaves.
  Unlocking(unlock: path_window.Unlock, seq: Int)
  /// The delete of the rented mounts `spell4_ids`, whose time is over, that the store is asked to
  /// make when their timer fires: they stay until it answers.
  EndingRentals(spell4_ids: List(Int))
  /// The claim of the waiting daily login days the store is asked to save: `placed` are the
  /// stacks of the plain days the bags take. The frames, the bags and the account's row wait for
  /// the store's answer.
  ClaimingDailyLogin(placed: List(store.Placed))
  /// The claim of one reward track milestone the store is asked to save: `grow` is the stacks of
  /// the bags the chosen item adds to (none for an account item), `credits_held` the credits the
  /// character held when the claim was judged. The frames, the bags, the credits and the track's
  /// row wait for the store's answer.
  ClaimingRewardTrack(grow: List(store.StackGrowth), credits_held: Int)
  /// The take of the account inventory's entry `entry_id` the store is asked to save: `grant`
  /// is what it gives and `keeps_entry` whether the entry stays. The frames, the bags, the
  /// total and the entry wait for the store's answer.
  TakingAccountItem(
    seq: Int,
    entry_id: Int,
    keeps_entry: Bool,
    grant: store.AccountItemGrant,
  )
  /// A new entry of the account's inventory the store is asked to save. The entry and its
  /// frames wait for the store's answer.
  GivingAccountItem
  /// A purchase of the item store the store is asked to make, paid in the currency. The
  /// entries, the total and the result wait for the store's answer.
  BuyingOffer(seq: Int, account_currency_type_id: Int)
  /// The account's purchase history the store is asked to list.
  ListingPurchases(seq: Int)
  /// The use of the item `item` for its generic unlock: the store is asked to save the item's
  /// `spend` together with the account's `entries`. The frames, the items and the account's
  /// entries wait for the store's answer.
  UnlockingGeneric(item: HeldItem, spend: item_charge.Spend, entries: List(Int))
  /// The opening of the loot bag `bag`, or the salvage of the item `bag`: the store is asked to
  /// remove it (or lower its stack to `bag_after`) and give the items `yields`, to the satchel as
  /// `satchel` and to the bags as `placed`. The frames, the items and the satchel wait for the
  /// store's answer.
  OpeningBag(
    bag: HeldItem,
    bag_after: Int,
    yields: List(Int),
    placed: List(store.Placed),
    satchel: List(store.MaterialChange),
  )
  /// The craft `crafted`: the store is asked to take its materials, make its item and add its
  /// experience. The frames and the state wait for the store's answer.
  Crafting(crafted: craft.Crafted, facts: unit_facts.Facts)
  /// One of the saves of a grid or a circuit craft: the frames and the state wait for the store's
  /// answer.
  GridCrafting(save: grid_craft.Save)
  /// What a broken harvest node gives: the store is asked to add its materials, stacks and
  /// experience. The frames and the state wait for the store's answer.
  Gathering(gain: gather.Gain, facts: unit_facts.Facts)
  /// The change of the active path the store is asked to make (`change`: the path, the time of
  /// the change and, for a paid change, the Service Token total, from what the character holds
  /// to what it holds after), for the client's intent `seq`: the frames and the character's path,
  /// time and snapshot wait for the store's answer, and so does the intent, so a second request
  /// is judged against what this answer leaves. `place` is where the unit read the player, whose
  /// zone the path log after the change is chosen in.
  Changing(change: path_window.Change, seq: Int, place: Place)
  /// The entries `changes` of the character's achievements the store is asked to save (the batch
  /// of what events ticked: `achievement_earn.earned_by` made them): the held list and the one
  /// 0x00AF wait for the store's answer.
  SavingAchievements(changes: List(store.HeldAchievement))
  /// The entries a judging of the saved state changes (`achievement_stands`): as
  /// `SavingAchievements`, but nobody asked for it: the next event or play judges again.
  JudgingAchievements(changes: List(store.HeldAchievement))
  /// The path mission rows `missions` the store is asked to save, with the experience on each path
  /// after it as `path_experience`: the held rows, the experience and each 0x6BB wait for the
  /// store's answer. `total` is the current path's new total when the save completes a mission
  /// that pays, which the one 0x1AA carries.
  SavingPathMissions(
    missions: List(store.HeldPathMission),
    path_experience: store.PathExperience,
    total: Option(Int),
  )
  /// The item of the PathReward row `path_reward_id` the store is asked to give, with the stacks
  /// it raises.
  ClaimingPathReward(path_reward_id: Int, grow: List(store.StackGrowth))
  /// The flight path node `node_id` (a TaxiNode id) the store is asked to save as unlocked, for
  /// the client's intent `seq` (a click on the node's creature): the character's set and the one
  /// 0x0186 wait for the store's answer, and so does the intent, so a second click is judged
  /// against the set this answer leaves.
  SavingTaxiNode(node_id: Int, seq: Int)
  /// The CharacterTitle `title_id` the store is asked to save, as received at `received_unix_seconds`
  /// (a grant of `!title`, or the title of an achievement earned): the held list and the one 0x18A
  /// wait for the store's answer. `source` says which, and for an achievement the titles that wait
  /// behind this one.
  SavingTitle(title_id: Int, received_unix_seconds: Int, source: TitleSource)
  /// The CharacterTitle `title_id` the store is asked to mark revoked (a `!title revoke`): the
  /// held list and the one 0x18A with the revoked bit wait for the store's answer.
  RevokingTitle(title_id: Int)
  /// The CharacterTitle `title_id` the player picked in the character window (0 for none), which
  /// the store is asked to save as the title the character shows: the rule changes nothing and
  /// sends nothing until the answer.
  SavingShownTitle(title_id: Int)
  /// A change of the player's costumes or unlocked looks, which the store is asked to keep, for
  /// the client's intent `seq`.
  Costuming(change: costume.Change, facts: unit_facts.Facts, seq: Int)
  /// The new look `change` the store is asked to keep, for the client's intent `seq`.
  Styling(change: stylist.Change, seq: Int)
  /// The founding of a guild, for the client's intent `seq`: what it founds and the credits
  /// the character held when it asked.
  FoundingGuild(founding: founding.Founding, held: Int, seq: Int)
  /// The bind of the BindPoint id `bind_point_id` the store is asked to save (the unit's cast
  /// bound at a Transmat Terminal): the id and the client's message 0x16D wait for the store's
  /// answer.
  Binding(bind_point_id: Int)
  /// The player's map is asked to start the creature of a `!summon` (`map_message.Summon`):
  /// the player stays in the world, and the answer is told as one system line.
  Summoning(creature2_id: Creature2Id, level: Option(Int))
  /// The player's map is asked to take the player out (`map_message.Leave`), after the unit's
  /// leave (`unit_message.Leave`): `then` goes on once the map says `Left` and the old unit
  /// has ended. The camp's place is saved before the ask; a map change saves nothing.
  LeavingMap(then: AfterLeave)
  /// The store is asked for the character a play loads or fills (`world_entry` `LoadCharacter`,
  /// `FillCharges`). The entry's own state is the host's (`Waiting`'s `Joining` case).
  Loading
  /// Whether the owner's copy of a dungeon is in use, asked for the dialog of the visit `visit`.
  Visiting(visit: Int)
  /// A copy of the dungeon `world_id` is asked to reset, and then those of `rest`.
  Resetting(asker: ResetAsker, world_id: Int, rest: List(Int), kept: Bool)
  /// The map is asked to take the character in (`map_message.Join`): a play's, or a map
  /// change's after the old unit's end. The entry's own state is the host's.
  Joining
  /// The store is asked for the row of the character the client's 0x597 `asked` names, which
  /// the 0x599 answers: the player stays in the world and nothing is written.
  Informing(asked: CharacterInfoRequest)
  /// The store is asked for the character whose name an add or a removal of a friend, ignore or rival
  /// entry names (`friendship.plan` checked it): `then` says what the answer leads to. The
  /// player stays in the world and nothing is written.
  Finding(then: friendship.Then)
  /// The write of a friend, ignore or rival entry the store is asked to make, an add, a retype or a
  /// removal (`change`, which holds the whole request, since the answer carries none of it): the
  /// held list and the client's frames wait for the answer.
  Listing(change: friendship.Change)
  /// The store is asked for the character the mail `draft` is to (`mail.plan` checked it). `facts`
  /// and `seq` go on to the send, which settles the intent.
  FindingMailRecipient(draft: mail.Draft, facts: unit_facts.Facts, seq: Int)
  /// The store is asked to save the mail, take its cost and move its goods into it, in one
  /// transaction.
  SendingMail(parcel: mail.Parcel, facts: unit_facts.Facts, seq: Int)
  /// The store is asked to move one item or the credits of a mail to the character, in one
  /// transaction.
  TakingMail(take: mail.Take, facts: unit_facts.Facts, seq: Int)
  /// The store is asked to bring home the mail nobody can receive and to list the mails due.
  ListingMail(listing: mail.Listing)
  /// The store is asked to mark the mails the client opened as read.
  OpeningMail(seq: Int)
  /// The store is asked to remove the mails with these ids, which the client deleted.
  DeletingMail(mail_ids: List(Int), seq: Int)
  /// The store is asked for a post, a cancel, the prices of a commodity or a settlement of the
  /// character's orders (`commodity.Asking`); `intent` is the client's request and the facts it
  /// came with, none for the expiry timer's.
  Marketing(asking: commodity.Asking, intent: Option(#(Int, unit_facts.Facts)))
  /// The store is asked for a post, a bid, a cancel, a search or a settlement of the
  /// character's auctions (`auction.Asking`); `intent` is the client's request and the facts it
  /// came with, none for the end timer's.
  Auctioning(asking: auction.Asking, intent: Option(#(Int, unit_facts.Facts)))
  /// The store is asked to save the bug report or suggestion the client sent, which the rule
  /// checked.
  SavingReport
  /// The store is asked for the character a report about a player names only by a typed name
  /// (`facts` holds the rest of the report, which the rule checked); `own_realm` is the realm
  /// this server serves.
  FindingReportedPlayer(facts: report.PlayerFacts, own_realm: Int)
  /// The store is asked to save the report about another player the client sent, which the rule
  /// checked: `ignore` is the add of an ignore entry the report's bit asks for once the report is
  /// saved, which the friendship rule decides as it does for the client's own add, and
  /// `own_realm` is the realm this server serves.
  SavingPlayerReport(ignore: Option(friendship.Asked), own_realm: Int)
  /// The store is asked for the key set with this id (0 the account's, else the character's),
  /// which the client asked for and is sent.
  LoadingKeySet(set_id: Int)
  /// The store is asked to replace the key set the client sent.
  SavingKeySet
  /// The trades service is asked `Ready` for an attempt of the open trade: nothing moves, and
  /// no answer ends the connection, the swap perhaps stored.
  Readying
  /// A move of money or of an item with the character's guild bank, out to the guilds service.
  /// The intent `seq` settles with its answer; `facts` are those it was asked with.
  BankingGuild(
    guild: GuildId,
    seq: Int,
    facts: unit_facts.Facts,
    /// The items, each with the points it has lost, of the repair the guild's bank pays;
    /// `None` for a move of money or of an item.
    paying: Option(List(store.DurabilityChange)),
  )
  /// The store is asked for the swap the trades service allowed this side, the inviter, which
  /// tells the service how it ended.
  Swapping(invite: InviteRef, attempt: Int, swap: store.TradeSwap)
  /// The store is asked to keep the kind of key set the client chose (3 or 4).
  SavingKeySetKind(kind: Int)
  /// The store is asked to save a value of the player's own status.
  SavingOwnStatus(write: own_status.Write)
  /// The store is asked for the account's friends and the invites waiting for it, at an entry
  /// after the mail listing, after a tell and after a write of the player's own
  /// (`account_friends.listed`).
  ListingAccountFriends
  /// The store is asked to write an invite, an answer to one, a mark or a removal of the
  /// account's friends; `sent` is what the answer does not carry, and never a typed email.
  WritingAccountFriends(sent: account_friends.Sent)
  /// The accept of a held friend invite the store is asked to write, both friendship rows in
  /// one transaction: `invite` is the held invite (the answer carries none of it), and the
  /// invitee's list, the client's frames and the sender's tell wait for the answer.
  Accepting(invite: friend_invite.Held)
  /// The residence the store is asked to save for the character, for the `asker`: the player
  /// stays in the world.
  Settling(asker: SettleAsker)
  /// The store is asked to save a change of the player's decor, in one transaction.
  Decorating(save: decor.Save)
  /// The store is asked whose home the player pressed to visit (`visit`): `name` is what the
  /// player typed, and `facts` are the unit's at the press, for the move.
  FindingHome(by: store.HomeBy, name: String, seq: Int, facts: unit_facts.Facts)
  /// The store is asked for the home the player visits, these rows of its decor; `facts` are
  /// the unit's as the read is asked.
  ReadingHome(rows: store.HomeRows, facts: unit_facts.Facts)
  /// The save of who may enter the player's home.
  SavingPrivacy(level: ResidencePrivacyLevel, seq: Int)
  /// The list of the random homes.
  ListingHomes(seq: Int)
  /// The store is asked whose home the player of an invite to be neighbours names; `name` is
  /// what the player typed.
  FindingNeighbour(by: store.HomeBy, name: String)
  /// The store is asked to write a change of the neighbour links.
  Neighbouring(asked: NeighbourAsk)
}

/// A change of the neighbour links the store is asked for, with what its answer does not carry.
pub type NeighbourAsk {
  /// The accept of the invite of `inviter`: both rows of the link.
  AcceptingInvite(inviter: neighbour_tell.Sender)
  /// The evict of a neighbour: both rows of the link.
  Evicting(neighbour: Neighbour)
  /// The level the player's home gives a neighbour.
  Leveling(neighbour: Neighbour, level: NeighbourLevel)
}

/// Who asked the store to settle a residence, which decides what its answer tells the player.
pub type SettleAsker {
  /// A development command's `!settle`, whose answer is told as one system line.
  DevCommand
  /// A housing quest the character holds with no home (`character.owes_home`), whose answer
  /// sends the housing basics.
  HousingQuest
}

/// How an ask ended, as the shell tells the character.
pub type Outcome {
  /// The store answered.
  Answered(answer: store.Answer)
  /// The map answered.
  Mapped(answer: map_message.Outgoing)
  /// The trades service answered.
  Readied(delivery: trades_rule.Delivery)
  /// The guilds service's answer to a bank move.
  Banked(delivery: guilds_rule.Delivery)
  /// A process the ask did not ask answered.
  Misdirected
  /// The asked process was not running.
  NotRunning
  /// The asked process ended before it answered.
  EndedBeforeAnswer
  /// No answer came before the deadline: it is not known whether the asked process acted.
  NoAnswerInTime
  /// The server began stopping, so the shell stopped waiting.
  StoppedWaiting
}

/// What a feature reads of its ask, with the data of the kind that asked for it, grouped by the
/// feature. The table makes one only for the kind that asked for the answer's group.
pub type Reading {
  /// What the store answers an ask of the quests with.
  ForQuest(reading: QuestReading)
  /// What the store answers an ask about the abilities with.
  ForAbility(reading: AbilityReading)
  /// What an ask about a held item is answered with.
  ForItem(reading: ItemReading)
  /// What an ask of the vendors' is answered with.
  ForVendor(reading: VendorReading)
  /// What the store answers an ask about the currencies with.
  ForCurrency(reading: CurrencyReading)
  /// What the store answers an ask of the loot with.
  ForLoot(reading: LootReading)
  /// What the store answers an ask of travel with.
  ForTravel(reading: TravelReading)
  /// What the store answers a save of the player's place with.
  ForSave(reading: SaveReading)
  /// What an ask about a tradeskill, a recipe or a talent is answered with.
  ForTradeskill(reading: TradeskillReading)
  /// What an ask about a path is answered with.
  ForPath(reading: PathReading)
  /// What an ask about a reward is answered with.
  ForReward(reading: RewardReading)
  /// What an ask of the item store's is answered with.
  ForItemStore(reading: ItemStoreReading)
  /// What the store answers an ask about a loot bag with.
  ForLootBag(reading: LootBagReading)
  /// What an ask of a craft or a gather is answered with.
  ForCraft(reading: CraftReading)
  /// What the store answers an ask about the achievements with.
  ForAchievement(reading: AchievementReading)
  /// What an ask about a title is answered with.
  ForTitle(reading: TitleReading)
  /// The answer of the costumes to a change of them.
  ForCostume(
    change: costume.Change,
    facts: unit_facts.Facts,
    seq: Int,
    answer: store.CostumesAnswer,
  )
  /// The answer of a new look, with what was asked.
  ForStylist(change: stylist.Change, seq: Int, answer: store.StylistAnswer)
  /// What an ask of the guild's is answered with, by the store or the guilds service.
  ForGuild(reading: GuildReading)
  /// What the store answers a character info lookup with.
  ForInfo(reading: InfoReading)
  /// What an ask of friendship's is answered with.
  ForFriendship(reading: FriendshipReading)
  /// What an ask of the mail's is answered with.
  ForMail(reading: MailReading)
  /// What an ask of the markets is answered with.
  ForMarket(reading: MarketReading)
  /// What an ask about a home is answered with.
  ForHome(reading: HomeReading)
  /// What an ask about a support report is answered with.
  ForReport(reading: ReportReading)
  /// What an ask about a key set is answered with.
  ForKeys(reading: KeysReading)
  /// What the store answers an ask about the decor with.
  ForDecor(reading: DecorReading)
  /// What an ask of a trade's is answered with, by the store or the trades service.
  ForTrade(reading: TradeReading)
  /// A save nobody asked for and the next play owes again got no answer (`owed_at_a_play`): the
  /// player plays on, so a store that is away disconnects no player for it.
  OwedAgain(text: String)
}

/// What an ask of the vendors' is answered with.
pub type VendorReading {
  /// The answer of the items to a buy or buy back.
  ReadBuying(
    purchase: vendor_purchase.Purchase,
    facts: unit_facts.Facts,
    seq: Option(Int),
    answer: store.ItemsAnswer,
  )
  /// The answer of the items to a sale.
  ReadSelling(
    sale: vendor_sale.Sale,
    facts: unit_facts.Facts,
    seq: Int,
    answer: store.ItemsAnswer,
  )
  /// The answer of the items to a repair.
  ReadRepairing(
    repair: vendor_repair.Repair,
    facts: unit_facts.Facts,
    seq: Int,
    answer: store.ItemsAnswer,
  )
  /// What became of a repair the guild's bank was to pay (`BankingGuild`).
  ReadGuildRepair(
    worn: List(store.DurabilityChange),
    facts: unit_facts.Facts,
    seq: Int,
    answer: Result(Nil, GuildResult),
  )
}

/// What an ask of a trade's is answered with, by the store or the trades service.
pub type TradeReading {
  /// The answer of the items to a swap, `Error(Nil)` when none says what became of it.
  ReadSwap(
    invite: InviteRef,
    attempt: Int,
    swap: store.TradeSwap,
    answer: Result(store.ItemsAnswer, Nil),
  )
  /// The trades service's answer to a `Ready` (`Readying`), which the trade feature reads.
  ReadTrades(delivery: trades_rule.Delivery)
}

/// What an ask of the guild's is answered with, by the store or the guilds service.
pub type GuildReading {
  ReadFoundingGuild(
    founding: founding.Founding,
    held: Int,
    seq: Int,
    answer: store.GuildsAnswer,
  )
  /// What became of a money move with the guild bank (`BankingGuild`): the purse's credits, or
  /// why nothing was written, of an item move too.
  ReadBank(guild: GuildId, seq: Int, answer: Result(Int, GuildResult))
  /// An item moved (`BankingGuild`): what the bags became.
  ReadGuildItems(seq: Int, facts: unit_facts.Facts, bag: List(store.BagChange))
}

/// What an ask of the markets is answered with.
pub type MarketReading {
  /// The answer of an auction house ask.
  ReadAuction(
    asking: auction.Asking,
    intent: Option(#(Int, unit_facts.Facts)),
    answer: store.AuctionAnswer,
  )
  /// The answer of a commodity ask.
  ReadMarket(
    asking: commodity.Asking,
    intent: Option(#(Int, unit_facts.Facts)),
    answer: store.MarketAnswer,
  )
  /// A commodity read or settlement got no answer: the player plays on, and the timer asks
  /// again.
  MarketUnanswered(
    asking: commodity.Asking,
    intent: Option(#(Int, unit_facts.Facts)),
    text: String,
  )
  /// An auction search or settlement got no answer: the player plays on, a search is answered
  /// with nothing and the timer asks a settlement again.
  AuctionUnanswered(
    asking: auction.Asking,
    intent: Option(#(Int, unit_facts.Facts)),
    text: String,
  )
}

/// What the store answers an ask about the decor with.
pub type DecorReading {
  ReadDecor(save: decor.Save, answer: store.DecorAnswer)
}

/// What the store answers a character info lookup with.
pub type InfoReading {
  /// The answer of a character's row to the request `asked`.
  ReadInfo(asked: CharacterInfoRequest, answer: store.InfoAnswer)
}

/// What the store answers an ask about the achievements with.
pub type AchievementReading {
  /// The answer of the saved achievement bits a kill ticked.
  ReadSavingAchievements(
    changes: List(store.HeldAchievement),
    answer: store.AchievementsAnswer,
  )
}

/// What the store answers an ask about a loot bag with.
pub type LootBagReading {
  /// The answer of the items to the opening of a loot bag.
  ReadOpeningBag(
    bag: HeldItem,
    bag_after: Int,
    yields: List(Int),
    placed: List(store.Placed),
    satchel: List(store.MaterialChange),
    answer: store.ItemsAnswer,
  )
}

/// What the store answers a save of the player's place with.
pub type SaveReading {
  /// The answer of a save of the player's place, with what follows the save.
  ReadSave(then: AfterSave, answer: store.MoveAnswer)
}

/// What the store answers an ask of the loot with.
pub type LootReading {
  /// The answer of the items to the take of cash.
  ReadTakingCash(
    loot_id: Int,
    currency_type_id: Int,
    held: Int,
    looter_unit_id: Int,
    taxing: Option(Taxing),
    answer: store.ItemsAnswer,
  )
}

/// What the store answers an ask about the currencies with.
pub type CurrencyReading {
  /// The answer of the items to a currency set.
  ReadGranting(grant: dev_command.Grant, answer: store.ItemsAnswer)
}

/// What the store answers an ask about the abilities with.
pub type AbilityReading {
  /// The answer of the items to an AMP reset.
  ReadResettingAmps(
    saved: limited_action_set.Saved,
    frames: List(Frame),
    seq: Int,
    answer: store.ItemsAnswer,
  )
  /// The answer of the items to the delete of rented mounts whose time is over.
  ReadEndingRentals(spell4_ids: List(Int), answer: store.ItemsAnswer)
  /// That delete got no answer: the player plays on and the timer asks again.
  RentalsUnanswered(text: String)
}

/// What the store answers an ask of the quests with.
pub type QuestReading {
  /// The answer of the items to a turn-in.
  ReadTurnIn(
    turn_in: TurnIn,
    facts: unit_facts.Facts,
    seq: Option(Int),
    answer: store.ItemsAnswer,
  )
}

/// What the store answers an ask of travel with.
pub type TravelReading {
  /// The answer of the items to the payment of a fare.
  ReadPayingFare(fare: Int, for: FareFor, answer: store.ItemsAnswer)
  /// The answer of a saved taxi node.
  ReadSavingTaxiNode(node_id: Int, seq: Int, answer: store.TaxiNodesAnswer)
  /// The answer of a saved bind point.
  ReadBinding(bind_point_id: Int, answer: store.BindAnswer)
}

/// What an ask about a reward is answered with.
pub type RewardReading {
  /// The answer of the items to a claim of the daily login days.
  ReadClaimingDailyLogin(placed: List(store.Placed), answer: store.ItemsAnswer)
  /// The answer of the items to a claim of a reward track milestone.
  ReadClaimingRewardTrack(
    grow: List(store.StackGrowth),
    credits_held: Int,
    answer: store.ItemsAnswer,
  )
}

/// What an ask about a title is answered with.
pub type TitleReading {
  /// The answer of a saved title.
  ReadSavingTitle(
    title_id: Int,
    received_unix_seconds: Int,
    source: TitleSource,
    answer: store.TitlesAnswer,
  )
  /// The answer of a revoked title.
  ReadRevokingTitle(title_id: Int, answer: store.TitlesAnswer)
  /// The answer of a saved shown title.
  ReadSavingShownTitle(title_id: Int, answer: store.TitlesAnswer)
}

/// What an ask about a key set is answered with.
pub type KeysReading {
  /// The answer of the load of a key set the client asked for.
  ReadKeySetLoaded(set_id: Int, answer: store.KeySetsAnswer)
  /// The answer of the replacement of a key set.
  ReadKeySetSaved(answer: store.KeySetsAnswer)
  /// The answer of the save of the kind of key set the client chose.
  ReadKeySetKindSaved(kind: Int, answer: store.KeySetsAnswer)
}

/// What an ask about a support report is answered with.
pub type ReportReading {
  /// The answer of the find of the character a report about a player names by a typed name.
  ReadReportedPlayerFound(
    facts: report.PlayerFacts,
    own_realm: Int,
    answer: store.FriendshipsAnswer,
  )
  /// The answer of the save of a bug report or a suggestion.
  ReadReportSaved(answer: store.SupportAnswer)
  /// The answer of the save of a report about another player, with what the report asked to
  /// follow.
  ReadPlayerReportSaved(
    ignore: Option(friendship.Asked),
    own_realm: Int,
    answer: store.SupportAnswer,
  )
}

/// What an ask of a craft or a gather is answered with.
pub type CraftReading {
  /// The answer of the items to a craft.
  ReadCrafting(
    crafted: craft.Crafted,
    facts: unit_facts.Facts,
    answer: store.ItemsAnswer,
  )
  /// The answer to a save of a grid craft.
  ReadGridCraft(save: grid_craft.Save, answer: store.GridCraftAnswer)
  /// The answer of the items to a gather.
  ReadGathering(
    gain: gather.Gain,
    facts: unit_facts.Facts,
    answer: store.ItemsAnswer,
  )
}

/// What an ask of the item store's is answered with.
pub type ItemStoreReading {
  /// The answer of the account inventory to a take of an entry.
  ReadTakingAccountItem(
    seq: Int,
    entry_id: Int,
    keeps_entry: Bool,
    grant: store.AccountItemGrant,
    answer: store.AccountItemsAnswer,
  )
  /// The answer of the account inventory to a new entry.
  ReadGivingAccountItem(answer: store.AccountItemsAnswer)
  ReadBuyingOffer(
    seq: Int,
    account_currency_type_id: Int,
    answer: store.AccountItemsAnswer,
  )
  ReadListingPurchases(seq: Int, answer: store.AccountItemsAnswer)
}

/// What an ask about a path is answered with.
pub type PathReading {
  /// The answer of the items to an unlock of a path.
  ReadUnlocking(unlock: path_window.Unlock, seq: Int, answer: store.ItemsAnswer)
  /// The answer of the items to a change of the active path.
  ReadChanging(
    change: path_window.Change,
    seq: Int,
    place: Place,
    answer: store.ItemsAnswer,
  )
  /// The answer of the saved path mission rows.
  ReadSavingPathMissions(
    missions: List(store.HeldPathMission),
    path_experience: store.PathExperience,
    total: Option(Int),
    answer: store.PathMissionsAnswer,
  )
  /// The answer of a path reward's claim.
  ReadClaimingPathReward(
    path_reward_id: Int,
    grow: List(store.StackGrowth),
    answer: store.PathMissionsAnswer,
  )
}

/// What an ask about a tradeskill, a recipe or a talent is answered with.
pub type TradeskillReading {
  /// The answer of learned recipes.
  ReadLearning(messages: List(SchematicLearned), answer: store.SchematicsAnswer)
  /// The answer of the learn of reward recipes (`LearningReward`).
  ReadLearningReward(
    messages: List(SchematicLearned),
    answer: store.SchematicsAnswer,
  )
  /// The answer of saved tradeskill entries.
  ReadTradeskilling(
    changes: List(store.HeldTradeskill),
    facts: unit_facts.Facts,
    seq: Option(Int),
    answer: store.TradeskillsAnswer,
  )
  /// The answer of a change of the picked talents.
  ReadChangingTalents(
    request: store.TalentsRequest,
    seq: Int,
    answer: store.TalentsAnswer,
  )
}

/// What an ask about a held item is answered with.
pub type ItemReading {
  /// The answer of the items to a move, merge, split or delete.
  ReadMovingItem(
    moving: inventory.Moving,
    facts: unit_facts.Facts,
    seq: Option(Int),
    answer: store.ItemsAnswer,
  )
  /// The answer of the items to a move of crafting material.
  ReadMovingSatchel(
    moving: satchel_move.Moving,
    facts: unit_facts.Facts,
    seq: Int,
    answer: store.ItemsAnswer,
  )
  /// The answer of the items to a change of an item's runes.
  ReadChangingRunes(
    change: rune_install.Change,
    facts: unit_facts.Facts,
    seq: Int,
    answer: store.ItemsAnswer,
  )
  /// The answer of the items to a resource conversion.
  ReadConverting(
    converting: conversion.Converting,
    facts: unit_facts.Facts,
    seq: Int,
    answer: store.ItemsAnswer,
  )
  /// The answer of the items to a spend, which the same request made with its recipes.
  ReadSpending(
    ref: Int,
    item: HeldItem,
    spend: item_charge.Spend,
    facts: unit_facts.Facts,
    gives: ItemGives,
    answer: store.ItemsAnswer,
  )
  /// The answer of the items to the use of an item for its generic unlock.
  ReadUnlockingGeneric(
    item: HeldItem,
    spend: item_charge.Spend,
    entries: List(Int),
    answer: store.ItemsAnswer,
  )
  /// The delete of an item that ran out (`inventory.removes_expired`) got no answer: the player
  /// plays on, the item stays and its timer asks again. Nothing the player did waits on it.
  ExpiryUnanswered(text: String)
}

/// What an ask about a home is answered with.
pub type HomeReading {
  /// The answer to whose home was pressed for, `None` when the store gave none.
  ReadHomeFound(
    by: store.HomeBy,
    name: String,
    seq: Int,
    facts: unit_facts.Facts,
    answer: Option(store.HomeAnswer),
  )
  /// The answer of a read of the visited home, `None` when the store gave none.
  ReadHomeRead(
    rows: store.HomeRows,
    facts: unit_facts.Facts,
    answer: Option(store.HomeAnswer),
  )
  /// The answer of the save of who may enter the player's home.
  ReadPrivacySaved(
    level: ResidencePrivacyLevel,
    seq: Int,
    answer: store.ResidenceAnswer,
  )
  /// The answer of the list of the random homes, `None` when the store gave none.
  ReadHomesListed(seq: Int, answer: Option(store.HomeAnswer))
  /// The answer of a saved residence, with who asked for it.
  ReadSettling(asker: SettleAsker, answer: store.ResidenceAnswer)
}

/// What an ask of friendship's is answered with.
pub type FriendshipReading {
  /// The answer of the find of a character by name.
  ReadFound(then: friendship.Then, answer: store.FriendshipsAnswer)
  /// The answer of the write of a friend, ignore or rival entry.
  ReadListing(change: friendship.Change, answer: store.FriendshipsAnswer)
  ReadOwnStatusSaved(write: own_status.Write, answer: store.OwnStatusAnswer)
  /// The store's answer to the read of the account's friends and invites.
  ReadAccountFriends(answer: store.AccountFriendsAnswer)
  /// The store's answer to a write of the account's friends.
  ReadAccountFriendsWritten(
    sent: account_friends.Sent,
    answer: store.AccountFriendsAnswer,
  )
  /// The answer of the write of an accepted invite's two rows.
  ReadAccepting(invite: friend_invite.Held, answer: store.FriendshipsAnswer)
  /// The store's answer about the player an invite to be neighbours names, `None` when it gave
  /// none.
  ReadNeighbourFound(
    by: store.HomeBy,
    name: String,
    answer: Option(store.HomeAnswer),
  )
  /// The answer of the write of a change of the neighbour links.
  ReadNeighbouring(asked: NeighbourAsk, answer: store.NeighbourAnswer)
  /// The read of the account's friends got no answer: the player plays on with the list held,
  /// and the next entry, tell or write of its own reads it again.
  AccountFriendsUnlisted(text: String)
}

/// What an ask of the mail's is answered with.
pub type MailReading {
  /// The answer of the find of the recipient of a mail.
  ReadMailRecipient(
    draft: mail.Draft,
    facts: unit_facts.Facts,
    seq: Int,
    answer: store.FriendshipsAnswer,
  )
  /// The answer of the save of a mail.
  ReadMailSent(
    parcel: mail.Parcel,
    facts: unit_facts.Facts,
    seq: Int,
    answer: store.MailAnswer,
  )
  /// The answer of a take from a mail.
  ReadMailTaken(
    take: mail.Take,
    facts: unit_facts.Facts,
    seq: Int,
    answer: store.MailAnswer,
  )
  /// The answer of the list of the mails due.
  ReadMailListed(listing: mail.Listing, answer: store.MailAnswer)
  /// The answer of the mark of mails read.
  ReadMailOpened(seq: Int, answer: store.MailAnswer)
  /// The answer of the removal of mails.
  ReadMailDeleted(mail_ids: List(Int), seq: Int, answer: store.MailAnswer)
  /// The listing of the mail after the entry's (`mail.MailCame`) got no answer: the player plays
  /// on and the mail timer asks again. A settle can be repeated, and nothing of the player's bags
  /// or purse waits on its answer.
  MailUnlisted(text: String)
}

/// The map's answer to an ask, or that none came, for the feature that asked, with the data of
/// the kind: the rule that reads it matches neither the kind nor another kind's answers.
pub type MapReading {
  ForTravelMap(reading: TravelMapReading)
  ForInstanceMap(reading: InstanceMapReading)
}

/// What the map said to an ask of travel's: a leave (`LeavingMap`) or a summon (`Summoning`).
pub type TravelMapReading {
  /// The map let the player go.
  ReadLeft
  /// No map holds the player (the map was not running, or ended before it answered): the leave
  /// is done, as if the map had said `Left`.
  NoMapHolds
  /// The map started the summoned creature.
  ReadSummoned(unit_id: Int)
  /// The map refused the summon.
  ReadNotSummoned(reason: map_message.NotSummoned)
  /// A summon the map did not answer: one system line says why, and the player goes on.
  NotAnswered(text: String)
}

/// What became of an ask about a dungeon's copy (`Visiting`, `Resetting`).
pub type InstanceMapReading {
  ReadCopyUse(visit: Int, in_use: Bool)
  ReadCopyReset(
    asker: ResetAsker,
    world_id: Int,
    rest: List(Int),
    kept: Bool,
    done: Bool,
  )
}

/// What an ended ask does next.
pub type Next {
  /// An answer of the ask's own that its feature reads: the store's, the guilds or trades
  /// service's, or that none came.
  ReadStore(reading: Reading)
  /// The store's answer of the character's load, which world entry reads.
  ReadWorld(answer: store.WorldAnswer)
  /// The map's answer to a join, which world entry reads.
  ReadJoin(answer: map_message.Outgoing)
  /// The map's answer for the feature that asked.
  ReadMap(reading: MapReading)
  /// A save of the player's place that got no answer: `outcome` is what `save_retry.decide` reads
  /// to say whether the same request is asked again, and `saved` what a warning says of the place
  /// when it is not.
  SaveUnanswered(outcome: save_retry.Outcome, saved: Saved)
  /// The ask ended with nothing for a feature to read.
  Ended(ending: Ending)
}

/// How an ask of any feature ends when there is no answer for the feature to read.
pub type Ending {
  /// The connection ends with reason 8 and the ask's pending work is discarded. The end saves
  /// the player's place, unless the ask's own request did (a turn-in's: a later save would carry
  /// the log from before it, and the store may be committing it).
  Lost(text: String)
  /// A process the connection waits for did not answer (a leave, a load, a join): the connection
  /// ends with reason 8, logged as a warning, since a process that is slow or gone is not by
  /// itself a bug of the server. Nothing is saved: nothing is held, or the place was.
  Unanswered(text: String)
  /// The server began stopping: the connection stops waiting.
  Stopped
  /// The answer is none this ask asked: reason 8, a server's bug.
  NotAsked(text: String)
}

/// The items of the repair the ask is, the player's own or one a guild's bank pays; `None` for
/// any other ask.
pub fn repaired_items(kind kind: Kind) -> Option(List(store.DurabilityChange)) {
  let paid_by_a_guild = case kind {
    BankingGuild(paying:, ..) -> paying
    _ -> None
  }
  let paid_by_the_player = case kind {
    Repairing(repair:, ..) -> Some(repair.repaired)
    _ -> None
  }
  option.or(paid_by_a_guild, paid_by_the_player)
}

/// What follows the place save `kind` is: `Some` for the save, `None` for every other kind
/// of ask. The one place a kind is told a save from the rest.
pub fn saved_then(kind kind: Kind) -> Option(AfterSave) {
  case kind {
    SavingPlace(then:) -> Some(then)
    _ -> None
  }
}

/// Whether `kind` is out in a stay that is ending: the save of an end, a camp or a rejoin, or the
/// leave of the map.
pub fn ends_the_stay(kind kind: Kind) -> Bool {
  case saved_then(kind:), kind {
    Some(after_save.Leaving(..)), _
    | Some(after_save.Camped), _
    | Some(after_save.Rejoining(..)), _
    | None, LeavingMap(..)
    -> True
    Some(after_save.Playing), _ | None, _ -> False
  }
}

/// Whether an end of the connection while `kind` is out saves the player's place: the kinds
/// whose own request holds the place (a turn-in, an AMP reset, a save), that leave the stay or
/// that hold no player yet do not, since the last save stands; every other kind is a player in
/// the world.
pub fn end_saves(kind kind: Kind) -> Bool {
  case kind {
    TurningIn(..)
    | ResettingAmps(..)
    | SavingPlace(..)
    | LeavingMap(..)
    | Loading
    | Joining -> False
    MovingItem(..)
    | MovingSatchel(..)
    | Buying(..)
    | Selling(..)
    | Repairing(..)
    | ChangingRunes(..)
    | Converting(..)
    | Granting(..)
    | TakingCash(..)
    | PayingFare(..)
    | Spending(..)
    | Learning(..)
    | LearningReward(..)
    | Tradeskilling(..)
    | ChangingTalents(..)
    | Unlocking(..)
    | EndingRentals(..)
    | ClaimingDailyLogin(..)
    | ClaimingRewardTrack(..)
    | TakingAccountItem(..)
    | GivingAccountItem
    | BuyingOffer(..)
    | ListingPurchases(..)
    | UnlockingGeneric(..)
    | OpeningBag(..)
    | Crafting(..)
    | GridCrafting(..)
    | Gathering(..)
    | Changing(..)
    | SavingAchievements(..)
    | JudgingAchievements(..)
    | SavingPathMissions(..)
    | ClaimingPathReward(..)
    | SavingTitle(..)
    | SavingTaxiNode(..)
    | RevokingTitle(..)
    | SavingShownTitle(..)
    | Costuming(..)
    | Styling(..)
    | FoundingGuild(..)
    | Binding(..)
    | Informing(..)
    | Finding(..)
    | Listing(..)
    | FindingMailRecipient(..)
    | SendingMail(..)
    | ListingMail(..)
    | OpeningMail(..)
    | TakingMail(..)
    | DeletingMail(..)
    | Marketing(..)
    | Auctioning(..)
    | SavingReport
    | FindingReportedPlayer(..)
    | SavingPlayerReport(..)
    | LoadingKeySet(..)
    | SavingKeySet
    | SavingKeySetKind(..)
    | SavingOwnStatus(..)
    | ListingAccountFriends
    | WritingAccountFriends(..)
    | Accepting(..)
    | Settling(..)
    | SavingPrivacy(..)
    | Decorating(..)
    | FindingHome(..)
    | ReadingHome(..)
    | ListingHomes(..)
    | FindingNeighbour(..)
    | Neighbouring(..)
    | BankingGuild(..)
    | Readying
    | Swapping(..)
    | Summoning(..)
    | Visiting(..)
    | Resetting(..) -> True
  }
}

/// What the ask `kind` does at `outcome`.
pub fn next(kind kind: Kind, outcome outcome: Outcome) -> Next {
  case kind {
    Summoning(..) -> next_of_the_map_or_entry(kind:, ask: Summon, outcome:)
    LeavingMap(..) -> next_of_the_map_or_entry(kind:, ask: Leave, outcome:)
    Visiting(visit:) ->
      next_of_the_copy(
        kind:,
        outcome:,
        unheard: False,
        gone: False,
        said: fn(answer) {
          case answer {
            map_message.CopyUse(in_use:) -> Ok(in_use)
            _ -> Error(Nil)
          }
        },
        read: fn(in_use) { ReadCopyUse(visit:, in_use:) },
      )
    // A copy no map runs is as new as a reset makes it.
    Resetting(asker:, world_id:, rest:, kept:) ->
      next_of_the_copy(
        kind:,
        outcome:,
        unheard: False,
        gone: True,
        said: fn(answer) {
          case answer {
            map_message.CopyReset(reset:) -> Ok(reset)
            _ -> Error(Nil)
          }
        },
        read: fn(done) { ReadCopyReset(asker:, world_id:, rest:, kept:, done:) },
      )
    Loading -> next_of_the_map_or_entry(kind:, ask: Load, outcome:)
    Joining -> next_of_the_map_or_entry(kind:, ask: Join, outcome:)
    Readying -> next_of_the_trades(kind:, outcome:)
    BankingGuild(guild:, seq:, facts:, paying:) ->
      next_of_the_guilds(kind:, guild:, seq:, facts:, paying:, outcome:)
    TurningIn(..)
    | ResettingAmps(..)
    | SavingPlace(..)
    | MovingItem(..)
    | MovingSatchel(..)
    | Buying(..)
    | Selling(..)
    | Repairing(..)
    | ChangingRunes(..)
    | Converting(..)
    | Granting(..)
    | TakingCash(..)
    | PayingFare(..)
    | Spending(..)
    | Learning(..)
    | LearningReward(..)
    | Tradeskilling(..)
    | ChangingTalents(..)
    | Unlocking(..)
    | EndingRentals(..)
    | ClaimingDailyLogin(..)
    | ClaimingRewardTrack(..)
    | TakingAccountItem(..)
    | GivingAccountItem
    | BuyingOffer(..)
    | ListingPurchases(..)
    | UnlockingGeneric(..)
    | OpeningBag(..)
    | Crafting(..)
    | GridCrafting(..)
    | Gathering(..)
    | Changing(..)
    | SavingAchievements(..)
    | JudgingAchievements(..)
    | SavingPathMissions(..)
    | ClaimingPathReward(..)
    | SavingTitle(..)
    | SavingTaxiNode(..)
    | RevokingTitle(..)
    | SavingShownTitle(..)
    | Costuming(..)
    | Styling(..)
    | FoundingGuild(..)
    | Binding(..)
    | Informing(..)
    | Finding(..)
    | Listing(..)
    | FindingMailRecipient(..)
    | SendingMail(..)
    | ListingMail(..)
    | OpeningMail(..)
    | TakingMail(..)
    | DeletingMail(..)
    | Marketing(..)
    | Auctioning(..)
    | SavingReport
    | FindingReportedPlayer(..)
    | SavingPlayerReport(..)
    | LoadingKeySet(..)
    | SavingKeySet
    | SavingKeySetKind(..)
    | SavingOwnStatus(..)
    | ListingAccountFriends
    | WritingAccountFriends(..)
    | Accepting(..)
    | Settling(..)
    | SavingPrivacy(..)
    | Decorating(..)
    | FindingHome(..)
    | ReadingHome(..)
    | ListingHomes(..)
    | FindingNeighbour(..)
    | Neighbouring(..)
    | Swapping(..) -> next_of_the_store(kind:, outcome:)
  }
}

/// No answer to a `Ready` is read as the service's own `Unknown`: the swap may be stored.
fn next_of_the_trades(kind kind: Kind, outcome outcome: Outcome) -> Next {
  case outcome {
    Readied(delivery:) -> ReadStore(reading: ForTrade(ReadTrades(delivery:)))
    StoppedWaiting -> Ended(Stopped)
    NotRunning | EndedBeforeAnswer | NoAnswerInTime ->
      ReadStore(
        reading: ForTrade(ReadTrades(trades_rule.Answered(trades_rule.Unknown))),
      )
    Banked(..) | Answered(..) | Mapped(..) | Misdirected -> not_asked(kind:)
  }
}

/// A move the service did not take, since it was not running, wrote nothing and is refused.
/// With no answer to one it took, the store may have committed it: the connection ends, and the
/// next login reads the purse as stored.
fn next_of_the_guilds(
  kind kind: Kind,
  guild guild: GuildId,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  paying paying: Option(List(store.DurabilityChange)),
  outcome outcome: Outcome,
) -> Next {
  let lost = fn(why) { Ended(Lost(text: what(kind:) <> ": " <> why)) }
  let refused = fn(result) {
    case paying {
      Some(worn) ->
        ReadStore(
          reading: ForVendor(ReadGuildRepair(
            worn:,
            facts:,
            seq:,
            answer: Error(result),
          )),
        )
      None ->
        ReadStore(
          reading: ForGuild(ReadBank(guild:, seq:, answer: Error(result))),
        )
    }
  }
  case outcome {
    Banked(delivery: guilds_rule.BankAnswered(answer:)) ->
      case answer, paying {
        guilds_rule.Moved(purse:), None ->
          ReadStore(
            reading: ForGuild(ReadBank(guild:, seq:, answer: Ok(purse))),
          )
        guilds_rule.ItemMoved(bag:), None ->
          ReadStore(reading: ForGuild(ReadGuildItems(seq:, facts:, bag:)))
        guilds_rule.Repaired, Some(worn) ->
          ReadStore(
            reading: ForVendor(ReadGuildRepair(
              worn:,
              facts:,
              seq:,
              answer: Ok(Nil),
            )),
          )
        guilds_rule.Refused(result:), _ -> refused(result)
        guilds_rule.Unknown, _ -> lost("whether the store moved it is unknown")
        guilds_rule.Moved(..), Some(_)
        | guilds_rule.ItemMoved(..), Some(_)
        | guilds_rule.Repaired, None
        -> not_asked(kind:)
      }
    NotRunning -> refused(guild_result.UnableToProcess)
    EndedBeforeAnswer -> lost("the guilds service ended before it answered")
    NoAnswerInTime -> lost("the guilds service gave no answer in time")
    StoppedWaiting -> Ended(Stopped)
    Banked(..) | Readied(..) | Answered(..) | Mapped(..) | Misdirected ->
      not_asked(kind:)
  }
}

/// The four asks of the map and of world entry, the only kinds `next_of_the_map_or_entry` takes.
type MapOrEntry {
  Summon
  Leave
  Load
  Join
}

fn next_of_the_store(kind kind: Kind, outcome outcome: Outcome) -> Next {
  case outcome {
    StoppedWaiting ->
      case saved_then(kind:) {
        Some(_) ->
          SaveUnanswered(outcome: save_retry.StoppedWaiting, saved: NotSaved)
        None -> Ended(Stopped)
      }
    Mapped(..) | Readied(..) | Banked(..) -> not_asked(kind:)
    Answered(answer:) ->
      case answer, expects(kind:) {
        store.Unavailable, _ ->
          without_answer(
            kind:,
            why: "the store is unavailable",
            saved: NotSaved,
            outcome: save_retry.Unavailable,
          )
        store.ForItems(answer:), ExpectsItems(read:)
        | store.ForItems(answer:), ExpectsExpiry(read:, ..)
        -> ReadStore(reading: read(answer))
        store.ForMove(answer:), ExpectsMove(read:) ->
          ReadStore(reading: read(answer))
        store.ForSchematics(answer:), ExpectsSchematics(read:) ->
          ReadStore(reading: read(answer))
        store.ForTradeskills(answer:), ExpectsTradeskills(read:) ->
          ReadStore(reading: read(answer))
        store.ForTalents(answer:), ExpectsTalents(read:) ->
          ReadStore(reading: read(answer))
        store.ForGridCraft(answer:), ExpectsGridCraft(read:) ->
          ReadStore(reading: read(answer))
        store.ForTaxiNodes(answer:), ExpectsTaxiNodes(read:) ->
          ReadStore(reading: read(answer))
        store.ForBind(answer:), ExpectsBind(read:) ->
          ReadStore(reading: read(answer))
        store.ForInfo(answer:), ExpectsInfo(read:) ->
          ReadStore(reading: read(answer))
        store.ForResidence(answer:), ExpectsResidence(read:) ->
          ReadStore(reading: read(answer))
        store.ForDecor(answer:), ExpectsDecor(read:) ->
          ReadStore(reading: read(answer))
        store.ForAchievements(answer:), ExpectsAchievements(read:) ->
          ReadStore(reading: read(answer))
        store.ForPathMissions(answer:), ExpectsPathMissions(read:) ->
          ReadStore(reading: read(answer))
        store.ForCostumes(answer:), ExpectsCostumes(read:) ->
          ReadStore(reading: read(answer))
        store.ForStylist(answer:), ExpectsStylist(read:) ->
          ReadStore(reading: read(answer))
        store.ForTitles(answer:), ExpectsTitles(read:) ->
          ReadStore(reading: read(answer))
        store.ForFriendships(answer:), ExpectsFriendships(read:) ->
          ReadStore(reading: read(answer))
        store.ForMail(answer:), ExpectsMail(read:) ->
          ReadStore(reading: read(answer))
        store.ForSupport(answer:), ExpectsSupport(read:) ->
          ReadStore(reading: read(answer))
        store.ForAccountFriends(answer:), ExpectsAccountFriends(read:) ->
          ReadStore(reading: read(answer))
        store.ForOwnStatus(answer:), ExpectsOwnStatus(read:) ->
          ReadStore(reading: read(answer))
        store.ForKeySets(answer:), ExpectsKeySets(read:) ->
          ReadStore(reading: read(answer))
        store.ForGuilds(answer:), ExpectsGuilds(read:) ->
          ReadStore(reading: read(answer))
        store.ForMarket(answer:), ExpectsMarket(read:, ..) ->
          ReadStore(reading: read(answer))
        store.ForNeighbours(answer:), ExpectsNeighbours(read:) ->
          ReadStore(reading: read(answer))
        store.ForAuctionHouse(answer:), ExpectsAuction(read:, ..) ->
          ReadStore(reading: read(answer))
        store.ForHomes(answer:), ExpectsHome(read:) ->
          ReadStore(reading: read(Some(answer)))
        store.ForAccountItems(answer:), ExpectsAccountItems(read:) ->
          ReadStore(reading: read(answer))
        store.ForItems(answer:), ExpectsSwap(read:) ->
          ReadStore(reading: read(Ok(answer)))
        store.ForItems(..), _
        | store.ForAccountItems(..), _
        | store.ForMail(..), _
        | store.ForSupport(..), _
        | store.ForKeySets(..), _
        | store.ForOwnStatus(..), _
        | store.ForAccountFriends(..), _
        | store.ForChat(..), _
        | store.ForMove(..), _
        | store.ForSchematics(..), _
        | store.ForTradeskills(..), _
        | store.ForTalents(..), _
        | store.ForGridCraft(..), _
        | store.ForTaxiNodes(..), _
        | store.ForBind(..), _
        | store.ForFriendships(..), _
        | store.ForNeighbours(..), _
        | store.ForInfo(..), _
        | store.ForResidence(..), _
        | store.ForHomes(..), _
        | store.ForDecor(..), _
        | store.ForGuilds(..), _
        | store.ForMarket(..), _
        | store.ForAuctionHouse(..), _
        | store.ForAchievements(..), _
        | store.ForPathMissions(..), _
        | store.ForTitles(..), _
        | store.ForCostumes(..), _
        | store.ForStylist(..), _
        | store.ForLogin(..), _
        | store.ForSelect(..), _
        | store.ForWorld(..), _
        -> not_asked(kind:)
      }
    Misdirected -> not_asked(kind:)
    NotRunning ->
      without_answer(
        kind:,
        why: "the store was not running",
        saved: NotSaved,
        outcome: save_retry.NotRunning,
      )
    EndedBeforeAnswer ->
      without_answer(
        kind:,
        why: "the store ended before it answered",
        saved: NotSaved,
        outcome: save_retry.EndedBeforeAnswer,
      )
    NoAnswerInTime ->
      without_answer(
        kind:,
        why: "the store gave no answer in time",
        saved: MaybeSaved,
        outcome: save_retry.NoAnswerInTime,
      )
  }
}

/// The one group of the store's answers a kind of ask expects, with how it reads an answer of
/// that group: an answer of any other group is none the kind asked for.
type Expects {
  ExpectsItems(read: fn(store.ItemsAnswer) -> Reading)
  /// The items' answer to the delete of what ran out, an item (`inventory.removes_expired`) or
  /// a rented mount, which is no action of the player's, and what no answer reads as.
  ExpectsExpiry(
    read: fn(store.ItemsAnswer) -> Reading,
    unanswered: fn(String) -> Reading,
  )
  /// The items' answer to a swap, or none: the trades service is told of either.
  ExpectsSwap(read: fn(Result(store.ItemsAnswer, Nil)) -> Reading)
  ExpectsMove(read: fn(store.MoveAnswer) -> Reading)
  ExpectsSchematics(read: fn(store.SchematicsAnswer) -> Reading)
  ExpectsTradeskills(read: fn(store.TradeskillsAnswer) -> Reading)
  ExpectsGridCraft(read: fn(store.GridCraftAnswer) -> Reading)
  ExpectsTalents(read: fn(store.TalentsAnswer) -> Reading)
  ExpectsTaxiNodes(read: fn(store.TaxiNodesAnswer) -> Reading)
  ExpectsBind(read: fn(store.BindAnswer) -> Reading)
  ExpectsInfo(read: fn(store.InfoAnswer) -> Reading)
  ExpectsResidence(read: fn(store.ResidenceAnswer) -> Reading)
  ExpectsDecor(read: fn(store.DecorAnswer) -> Reading)
  ExpectsAchievements(read: fn(store.AchievementsAnswer) -> Reading)
  ExpectsPathMissions(read: fn(store.PathMissionsAnswer) -> Reading)
  ExpectsTitles(read: fn(store.TitlesAnswer) -> Reading)
  ExpectsCostumes(read: fn(store.CostumesAnswer) -> Reading)
  ExpectsStylist(read: fn(store.StylistAnswer) -> Reading)
  ExpectsFriendships(read: fn(store.FriendshipsAnswer) -> Reading)
  ExpectsMail(read: fn(store.MailAnswer) -> Reading)
  ExpectsMarket(
    asking: commodity.Asking,
    intent: Option(#(Int, unit_facts.Facts)),
    read: fn(store.MarketAnswer) -> Reading,
  )
  ExpectsAuction(
    asking: auction.Asking,
    intent: Option(#(Int, unit_facts.Facts)),
    read: fn(store.AuctionAnswer) -> Reading,
  )
  ExpectsHome(read: fn(Option(store.HomeAnswer)) -> Reading)
  ExpectsNeighbours(read: fn(store.NeighbourAnswer) -> Reading)
  ExpectsSupport(read: fn(store.SupportAnswer) -> Reading)
  ExpectsKeySets(read: fn(store.KeySetsAnswer) -> Reading)
  ExpectsOwnStatus(read: fn(store.OwnStatusAnswer) -> Reading)
  ExpectsAccountFriends(read: fn(store.AccountFriendsAnswer) -> Reading)
  ExpectsAccountItems(read: fn(store.AccountItemsAnswer) -> Reading)
  ExpectsGuilds(read: fn(store.GuildsAnswer) -> Reading)
  /// The asks of the map and of world entry, which `next_of_the_map_or_entry` takes: they
  /// expect no answer of the store.
  ExpectsNone
}

/// How a line names the way an invite names the invited account.
fn way_named(way way: account_friends.Way) -> String {
  case way {
    account_friends.ByEmail -> "by email"
    account_friends.ByName -> "by name"
    account_friends.ByFriend -> "of a friend"
  }
}

/// The group of the store's answers `kind` expects: the one place a kind is told it.
fn expects(kind kind: Kind) -> Expects {
  case kind {
    TurningIn(turn_in:, facts:, seq:) ->
      ExpectsItems(fn(answer) {
        ForQuest(ReadTurnIn(turn_in:, facts:, seq:, answer:))
      })
    ResettingAmps(saved:, frames:, seq:) ->
      ExpectsItems(fn(answer) {
        ForAbility(ReadResettingAmps(saved:, frames:, seq:, answer:))
      })
    MovingItem(moving:, facts:, seq:) -> {
      let read = fn(answer) {
        ForItem(ReadMovingItem(moving:, facts:, seq:, answer:))
      }
      case inventory.removes_expired(moving.change) {
        True ->
          ExpectsExpiry(read:, unanswered: fn(text) {
            ForItem(ExpiryUnanswered(text:))
          })
        False -> ExpectsItems(read:)
      }
    }
    MovingSatchel(moving:, facts:, seq:) ->
      ExpectsItems(fn(answer) {
        ForItem(ReadMovingSatchel(moving:, facts:, seq:, answer:))
      })
    Buying(purchase:, facts:, seq:) ->
      ExpectsItems(fn(answer) {
        ForVendor(ReadBuying(purchase:, facts:, seq:, answer:))
      })
    Selling(sale:, facts:, seq:) ->
      ExpectsItems(fn(answer) {
        ForVendor(ReadSelling(sale:, facts:, seq:, answer:))
      })
    Repairing(repair:, facts:, seq:) ->
      ExpectsItems(fn(answer) {
        ForVendor(ReadRepairing(repair:, facts:, seq:, answer:))
      })
    ChangingRunes(change:, facts:, seq:) ->
      ExpectsItems(fn(answer) {
        ForItem(ReadChangingRunes(change:, facts:, seq:, answer:))
      })
    Converting(converting:, facts:, seq:) ->
      ExpectsItems(fn(answer) {
        ForItem(ReadConverting(converting:, facts:, seq:, answer:))
      })
    Granting(grant:) ->
      ExpectsItems(fn(answer) { ForCurrency(ReadGranting(grant:, answer:)) })
    TakingCash(loot_id:, currency_type_id:, held:, looter_unit_id:, taxing:) ->
      ExpectsItems(fn(answer) {
        ForLoot(ReadTakingCash(
          loot_id:,
          currency_type_id:,
          held:,
          looter_unit_id:,
          taxing:,
          answer:,
        ))
      })
    PayingFare(fare:, for:) ->
      ExpectsItems(fn(answer) {
        ForTravel(ReadPayingFare(fare:, for:, answer:))
      })
    Spending(ref:, item:, spend:, facts:, gives:) ->
      ExpectsItems(fn(answer) {
        ForItem(ReadSpending(ref:, item:, spend:, facts:, gives:, answer:))
      })
    SavingPlace(then:) ->
      ExpectsMove(fn(answer) { ForSave(ReadSave(then:, answer:)) })
    Learning(messages:) ->
      ExpectsSchematics(fn(answer) {
        ForTradeskill(ReadLearning(messages:, answer:))
      })
    LearningReward(messages:) ->
      ExpectsSchematics(fn(answer) {
        ForTradeskill(ReadLearningReward(messages:, answer:))
      })
    Tradeskilling(changes:, facts:, seq:) ->
      ExpectsTradeskills(fn(answer) {
        ForTradeskill(ReadTradeskilling(changes:, facts:, seq:, answer:))
      })
    ChangingTalents(request:, seq:) ->
      ExpectsTalents(fn(answer) {
        ForTradeskill(ReadChangingTalents(request:, seq:, answer:))
      })
    Unlocking(unlock:, seq:) ->
      ExpectsItems(fn(answer) { ForPath(ReadUnlocking(unlock:, seq:, answer:)) })
    EndingRentals(spell4_ids:) ->
      ExpectsExpiry(
        read: fn(answer) { ForAbility(ReadEndingRentals(spell4_ids:, answer:)) },
        unanswered: fn(text) { ForAbility(RentalsUnanswered(text:)) },
      )
    ClaimingDailyLogin(placed:) ->
      ExpectsItems(fn(answer) {
        ForReward(ReadClaimingDailyLogin(placed:, answer:))
      })
    ClaimingRewardTrack(grow:, credits_held:) ->
      ExpectsItems(fn(answer) {
        ForReward(ReadClaimingRewardTrack(grow:, credits_held:, answer:))
      })
    TakingAccountItem(seq:, entry_id:, keeps_entry:, grant:) ->
      ExpectsAccountItems(fn(answer) {
        ForItemStore(ReadTakingAccountItem(
          seq:,
          entry_id:,
          keeps_entry:,
          grant:,
          answer:,
        ))
      })
    GivingAccountItem ->
      ExpectsAccountItems(fn(answer) {
        ForItemStore(ReadGivingAccountItem(answer:))
      })
    BuyingOffer(seq:, account_currency_type_id:) ->
      ExpectsAccountItems(fn(answer) {
        ForItemStore(ReadBuyingOffer(seq:, account_currency_type_id:, answer:))
      })
    ListingPurchases(seq:) ->
      ExpectsAccountItems(fn(answer) {
        ForItemStore(ReadListingPurchases(seq:, answer:))
      })
    UnlockingGeneric(item:, spend:, entries:) ->
      ExpectsItems(fn(answer) {
        ForItem(ReadUnlockingGeneric(item:, spend:, entries:, answer:))
      })
    OpeningBag(bag:, bag_after:, yields:, placed:, satchel:) ->
      ExpectsItems(fn(answer) {
        ForLootBag(ReadOpeningBag(
          bag:,
          bag_after:,
          yields:,
          placed:,
          satchel:,
          answer:,
        ))
      })
    Crafting(crafted:, facts:) ->
      ExpectsItems(fn(answer) {
        ForCraft(ReadCrafting(crafted:, facts:, answer:))
      })
    GridCrafting(save:) ->
      ExpectsGridCraft(fn(answer) { ForCraft(ReadGridCraft(save:, answer:)) })
    Gathering(gain:, facts:) ->
      ExpectsItems(fn(answer) {
        ForCraft(ReadGathering(gain:, facts:, answer:))
      })
    Changing(change:, seq:, place:) ->
      ExpectsItems(fn(answer) {
        ForPath(ReadChanging(change:, seq:, place:, answer:))
      })
    Binding(bind_point_id:) ->
      ExpectsBind(fn(answer) { ForTravel(ReadBinding(bind_point_id:, answer:)) })
    Informing(asked:) ->
      ExpectsInfo(fn(answer) { ForInfo(ReadInfo(asked:, answer:)) })
    Finding(then:) ->
      ExpectsFriendships(fn(answer) { ForFriendship(ReadFound(then:, answer:)) })
    Listing(change:) ->
      ExpectsFriendships(fn(answer) {
        ForFriendship(ReadListing(change:, answer:))
      })
    FindingMailRecipient(draft:, facts:, seq:) ->
      ExpectsFriendships(fn(answer) {
        ForMail(ReadMailRecipient(draft:, facts:, seq:, answer:))
      })
    SendingMail(parcel:, facts:, seq:) ->
      ExpectsMail(fn(answer) {
        ForMail(ReadMailSent(parcel:, facts:, seq:, answer:))
      })
    TakingMail(take:, facts:, seq:) ->
      ExpectsMail(fn(answer) {
        ForMail(ReadMailTaken(take:, facts:, seq:, answer:))
      })
    ListingMail(listing:) ->
      ExpectsMail(fn(answer) { ForMail(ReadMailListed(listing:, answer:)) })
    OpeningMail(seq:) ->
      ExpectsMail(fn(answer) { ForMail(ReadMailOpened(seq:, answer:)) })
    DeletingMail(mail_ids:, seq:) ->
      ExpectsMail(fn(answer) {
        ForMail(ReadMailDeleted(mail_ids:, seq:, answer:))
      })
    Marketing(asking:, intent:) ->
      ExpectsMarket(asking:, intent:, read: fn(answer) {
        ForMarket(ReadMarket(asking:, intent:, answer:))
      })
    Auctioning(asking:, intent:) ->
      ExpectsAuction(asking:, intent:, read: fn(answer) {
        ForMarket(ReadAuction(asking:, intent:, answer:))
      })
    SavingReport ->
      ExpectsSupport(fn(answer) { ForReport(ReadReportSaved(answer:)) })
    FindingReportedPlayer(facts:, own_realm:) ->
      ExpectsFriendships(fn(answer) {
        ForReport(ReadReportedPlayerFound(facts:, own_realm:, answer:))
      })
    SavingPlayerReport(ignore:, own_realm:) ->
      ExpectsSupport(fn(answer) {
        ForReport(ReadPlayerReportSaved(ignore:, own_realm:, answer:))
      })
    LoadingKeySet(set_id:) ->
      ExpectsKeySets(fn(answer) { ForKeys(ReadKeySetLoaded(set_id:, answer:)) })
    SavingKeySet ->
      ExpectsKeySets(fn(answer) { ForKeys(ReadKeySetSaved(answer:)) })
    Readying | BankingGuild(..) -> ExpectsNone
    Swapping(invite:, attempt:, swap:) ->
      ExpectsSwap(fn(answer) {
        ForTrade(ReadSwap(invite:, attempt:, swap:, answer:))
      })
    SavingKeySetKind(kind:) ->
      ExpectsKeySets(fn(answer) { ForKeys(ReadKeySetKindSaved(kind:, answer:)) })
    SavingOwnStatus(write:) ->
      ExpectsOwnStatus(fn(answer) {
        ForFriendship(ReadOwnStatusSaved(write:, answer:))
      })
    ListingAccountFriends ->
      ExpectsAccountFriends(fn(answer) {
        ForFriendship(ReadAccountFriends(answer:))
      })
    WritingAccountFriends(sent:) ->
      ExpectsAccountFriends(fn(answer) {
        ForFriendship(ReadAccountFriendsWritten(sent:, answer:))
      })
    Accepting(invite:) ->
      ExpectsFriendships(fn(answer) {
        ForFriendship(ReadAccepting(invite:, answer:))
      })
    Settling(asker:) ->
      ExpectsResidence(fn(answer) { ForHome(ReadSettling(asker:, answer:)) })
    Decorating(save:) ->
      ExpectsDecor(fn(answer) { ForDecor(ReadDecor(save:, answer:)) })
    FindingHome(by:, name:, seq:, facts:) ->
      ExpectsHome(fn(answer) {
        ForHome(ReadHomeFound(by:, name:, seq:, facts:, answer:))
      })
    ReadingHome(rows:, facts:) ->
      ExpectsHome(fn(answer) { ForHome(ReadHomeRead(rows:, facts:, answer:)) })
    SavingPrivacy(level:, seq:) ->
      ExpectsResidence(fn(answer) {
        ForHome(ReadPrivacySaved(level:, seq:, answer:))
      })
    ListingHomes(seq:) ->
      ExpectsHome(fn(answer) { ForHome(ReadHomesListed(seq:, answer:)) })
    FindingNeighbour(by:, name:) ->
      ExpectsHome(fn(answer) {
        ForFriendship(ReadNeighbourFound(by:, name:, answer:))
      })
    Neighbouring(asked:) ->
      ExpectsNeighbours(fn(answer) {
        ForFriendship(ReadNeighbouring(asked:, answer:))
      })
    SavingAchievements(changes:) | JudgingAchievements(changes:) ->
      ExpectsAchievements(fn(answer) {
        ForAchievement(ReadSavingAchievements(changes:, answer:))
      })
    SavingPathMissions(missions:, path_experience:, total:) ->
      ExpectsPathMissions(fn(answer) {
        ForPath(ReadSavingPathMissions(
          missions:,
          path_experience:,
          total:,
          answer:,
        ))
      })
    ClaimingPathReward(path_reward_id:, grow:) ->
      ExpectsPathMissions(fn(answer) {
        ForPath(ReadClaimingPathReward(path_reward_id:, grow:, answer:))
      })
    SavingTaxiNode(node_id:, seq:) ->
      ExpectsTaxiNodes(fn(answer) {
        ForTravel(ReadSavingTaxiNode(node_id:, seq:, answer:))
      })
    SavingTitle(title_id:, received_unix_seconds:, source:) ->
      ExpectsTitles(fn(answer) {
        ForTitle(ReadSavingTitle(
          title_id:,
          received_unix_seconds:,
          source:,
          answer:,
        ))
      })
    RevokingTitle(title_id:) ->
      ExpectsTitles(fn(answer) {
        ForTitle(ReadRevokingTitle(title_id:, answer:))
      })
    SavingShownTitle(title_id:) ->
      ExpectsTitles(fn(answer) {
        ForTitle(ReadSavingShownTitle(title_id:, answer:))
      })
    Costuming(change:, facts:, seq:) ->
      ExpectsCostumes(fn(answer) { ForCostume(change:, facts:, seq:, answer:) })
    Styling(change:, seq:) ->
      ExpectsStylist(fn(answer) { ForStylist(change:, seq:, answer:) })
    FoundingGuild(founding:, held:, seq:) ->
      ExpectsGuilds(fn(answer) {
        ForGuild(ReadFoundingGuild(founding:, held:, seq:, answer:))
      })
    Summoning(..)
    | LeavingMap(..)
    | Visiting(..)
    | Resetting(..)
    | Loading
    | Joining -> ExpectsNone
  }
}

/// What the asks of the map and of world entry do at `outcome`, as `summon_answered`,
/// `leave_answered` and `entry_answered` did: a map that is not running or ended before it
/// answered leaves a summon "not summoned" and a leave done, any other ask ends the connection,
/// and an answer none the ask asked for is the server's bug.
fn next_of_the_map_or_entry(
  kind kind: Kind,
  ask ask: MapOrEntry,
  outcome outcome: Outcome,
) -> Next {
  let who = case ask {
    Load -> "the store"
    Summon | Leave | Join -> "the map"
  }
  let travel = fn(reading) { ReadMap(ForTravelMap(reading)) }
  let absent = fn(why) {
    let text = who <> " " <> why
    case ask {
      Summon -> travel(NotAnswered(text:))
      Load | Join | Leave -> Ended(Unanswered(text:))
    }
  }
  case outcome {
    StoppedWaiting -> Ended(Stopped)
    NotRunning ->
      case ask {
        Leave -> travel(NoMapHolds)
        Summon | Load | Join -> absent("was not running")
      }
    EndedBeforeAnswer ->
      case ask {
        Leave -> travel(NoMapHolds)
        Summon | Load | Join -> absent("ended before it answered")
      }
    NoAnswerInTime -> absent("gave no answer in time")
    Misdirected -> not_asked(kind:)
    Answered(answer:) ->
      case ask, answer {
        Load, store.ForWorld(answer:) -> ReadWorld(answer:)
        Load, store.Unavailable | Join, store.Unavailable ->
          Ended(Unanswered(text: "the store is unavailable"))
        Summon, _ | Leave, _ | Load, _ | Join, _ -> not_asked(kind:)
      }
    Readied(..) | Banked(..) -> not_asked(kind:)
    Mapped(answer:) ->
      case ask, answer {
        Summon, map_message.Summoned(unit_id:) -> travel(ReadSummoned(unit_id:))
        Summon, map_message.NotSummoned(reason:) ->
          travel(ReadNotSummoned(reason:))
        Leave, map_message.Left -> travel(ReadLeft)
        Join, map_message.Joined(..) | Join, map_message.NotJoined(..) ->
          ReadJoin(answer:)
        Summon, _ | Leave, _ | Load, _ | Join, _ -> not_asked(kind:)
      }
  }
}

/// What an ask about a dungeon's copy does at `outcome`: none ends the connection. What the
/// copy `said` to the ask is read; a copy no map runs answers `gone`, and one that did not
/// answer `unheard`.
fn next_of_the_copy(
  kind kind: Kind,
  outcome outcome: Outcome,
  unheard unheard: Bool,
  gone gone: Bool,
  said said: fn(map_message.Outgoing) -> Result(Bool, Nil),
  read read: fn(Bool) -> InstanceMapReading,
) -> Next {
  let answered = fn(answer) { ReadMap(ForInstanceMap(read(answer))) }
  case outcome {
    StoppedWaiting -> Ended(Stopped)
    NotRunning -> answered(gone)
    EndedBeforeAnswer | NoAnswerInTime -> answered(unheard)
    Mapped(answer:) ->
      case said(answer) {
        Ok(answer) -> answered(answer)
        Error(Nil) -> not_asked(kind:)
      }
    Answered(..) | Readied(..) | Banked(..) | Misdirected -> not_asked(kind:)
  }
}

/// What the ask is called in a line: the turn-in of its quest, the save, or the change that was
/// not saved.
fn what(kind kind: Kind) -> String {
  case kind {
    TurningIn(turn_in:, ..) -> quest_turn_in.not_turned_in(turn_in:)
    ResettingAmps(..) -> "the AMP reset"
    SavingPlace(..) -> "the save of the player's place"
    MovingItem(moving:, ..) -> inventory.not_done(moving.change)
    MovingSatchel(moving:, ..) -> satchel_move.not_done(change: moving.change)
    Buying(purchase:, ..) -> vendor_purchase.not_bought(purchase:)
    Selling(sale:, ..) -> vendor_sale.not_sold(sale:)
    Repairing(repair:, ..) -> vendor_repair.not_repaired(repair:)
    ChangingRunes(change:, ..) -> rune_install.named(change:)
    Converting(..) -> "the conversion"
    Granting(grant:) -> "dev command " <> dev_command.named(grant:)
    TakingCash(loot_id:, ..) ->
      "the take of the cash of loot " <> int.to_string(loot_id)
    PayingFare(fare:, for: Flight(..)) ->
      "the payment of the flight fare of " <> int.to_string(fare)
    PayingFare(fare:, for: RapidTransport(..)) ->
      "the payment of the rapid transport fare of " <> int.to_string(fare)
    Spending(item:, ..) ->
      "the spend of a charge of the item " <> int.to_string(item.item_guid)
    Learning(messages:) | LearningReward(messages:) ->
      "the learn of "
      <> schematic_book.named(recipes: schematic_book.ids(messages:))
    Tradeskilling(changes:, ..) -> tradeskill_book.save_named(changes:)
    ChangingTalents(request:, ..) -> talents.save_named(request:)
    SavingAchievements(changes:) | JudgingAchievements(changes:) ->
      achievement_book.save_named(changes:)
    SavingPathMissions(missions:, ..) -> path_mission.save_named(missions:)
    ClaimingPathReward(path_reward_id:, ..) ->
      "the claim of path reward " <> int.to_string(path_reward_id)
    SavingTaxiNode(node_id:, ..) ->
      "the save of the taxi node " <> int.to_string(node_id)
    SavingTitle(title_id:, ..) ->
      "the save of the title " <> int.to_string(title_id)
    RevokingTitle(title_id:) ->
      "the revoke of the title " <> int.to_string(title_id)
    SavingShownTitle(title_id:) ->
      "the save of the shown title " <> int.to_string(title_id)
    Costuming(..) -> "a change of the costumes"
    Styling(..) -> "a change of the look"
    FoundingGuild(founding:, ..) ->
      "the founding of the guild " <> founding.name
    Unlocking(unlock:, ..) -> path_window.named(unlock:)
    EndingRentals(..) -> "the end of a rented mount"
    ClaimingDailyLogin(..) -> "the claim of the daily login days"
    ClaimingRewardTrack(..) -> "the claim of a reward track milestone"
    TakingAccountItem(..) -> "the take of an account inventory entry"
    GivingAccountItem -> "a new entry of the account inventory"
    BuyingOffer(..) -> "a purchase of a store offer"
    ListingPurchases(..) -> "a read of the purchase history"
    UnlockingGeneric(item:, ..) ->
      "the generic unlock of the item " <> int.to_string(item.item_guid)
    OpeningBag(bag:, ..) ->
      "the opening of the loot bag " <> int.to_string(bag.item_guid)
    Crafting(crafted:, ..) ->
      "the craft of the schematic " <> int.to_string(crafted.schematic_id)
    GridCrafting(save:) -> grid_craft.save_text(save)
    Gathering(..) -> "the gather of a harvest node"
    Changing(change:, ..) -> path_window.change_named(change:)
    Binding(bind_point_id:) ->
      "the bind at the bind point " <> int.to_string(bind_point_id)
    Summoning(creature2_id:, ..) ->
      "dev command !summon " <> int.to_string(creature2_id.value)
    LeavingMap(..) -> "the map's leave"
    Loading -> "the load of the character"
    Joining -> "the map's join"
    Informing(..) -> "the character info lookup"
    Finding(..) -> "the find of a character by name"
    Listing(..) -> "the write of a friend, ignore or rival entry"
    FindingMailRecipient(..) -> "the find of the recipient of a mail"
    SendingMail(..) -> "the send of a mail"
    ListingMail(..) -> "the list of the mails due"
    OpeningMail(..) -> "the mark of mails read"
    TakingMail(..) -> "a take from a mail"
    DeletingMail(..) -> "the removal of mails"
    Marketing(..) -> "a commodity exchange request"
    Auctioning(..) -> "an auction house request"
    SavingReport -> "the save of a bug report or a suggestion"
    FindingReportedPlayer(..) -> "the find of the character a report names"
    SavingPlayerReport(..) -> "the save of a report about a player"
    LoadingKeySet(..) -> "the load of a key set"
    SavingKeySet -> "the save of a key set"
    Readying -> "the Ready of a trade"
    BankingGuild(..) -> "a move with the guild bank"
    Swapping(..) -> "the swap of a trade"
    SavingKeySetKind(..) -> "the save of the kind of key set"
    Accepting(..) -> "the write of an accepted friend invite"
    SavingOwnStatus(..) -> "the save of the player's own status"
    ListingAccountFriends -> "the read of the account's friends"
    WritingAccountFriends(sent: account_friends.Inviting(way:, ..)) ->
      "an account friend invite " <> way_named(way)
    WritingAccountFriends(sent: account_friends.Accepting(..)) ->
      "the accept of an account friend invite"
    WritingAccountFriends(sent: account_friends.Declining(..)) ->
      "the decline of an account friend invite"
    WritingAccountFriends(sent: account_friends.Seeing(..)) ->
      "the mark of an account friend invite seen"
    WritingAccountFriends(sent: account_friends.Noting(..)) ->
      "the save of a private note on an account friend"
    WritingAccountFriends(sent: account_friends.Removing(..)) ->
      "the removal of an account friend"
    Settling(asker: DevCommand) -> "dev command !settle"
    Settling(asker: HousingQuest) -> "the settle of a housing quest's home"
    Decorating(save:) -> decor.save_named(save:)
    FindingHome(..) -> "the find of a home to visit"
    ReadingHome(..) -> "the read of the visited home"
    SavingPrivacy(..) -> "the save of who may enter the home"
    ListingHomes(..) -> "the list of the random homes"
    FindingNeighbour(..) -> "the find of a player to be neighbours with"
    Neighbouring(asked: AcceptingInvite(..)) ->
      "the accept of a neighbour invite"
    Neighbouring(asked: Evicting(..)) -> "the evict of a neighbour"
    Neighbouring(asked: Leveling(..)) -> "the save of a neighbour's level"
    Visiting(..) -> "the entrance's question about a dungeon copy"
    Resetting(..) -> "the reset of a dungeon copy"
  }
}

/// What a save's log line says of the place when the ask got no answer: the store never took
/// the request, or took it and may have committed it after the connection stopped waiting.
pub type Saved {
  NotSaved
  MaybeSaved
}

/// The warning of a save that is given up: it says whether the place was saved, and `reason`.
pub fn unsaved_line(saved saved: Saved, reason reason: String) -> String {
  case saved {
    NotSaved -> "the place was not saved: " <> reason
    MaybeSaved -> "whether the place was saved is unknown: " <> reason
  }
}

/// Whether the ask is a save of the server's own that a play works out again from what is stored:
/// the judging of the saved state, a reward recipe, the title of an achievement or of a path
/// reward and a level-up's hobby (the load gives it). The item of a path reward is not one: a claim that committed unseen fills a bag slot
/// the character would go on holding as empty.
fn owed_at_a_play(kind kind: Kind) -> Bool {
  case kind {
    JudgingAchievements(..)
    | LearningReward(..)
    | Tradeskilling(seq: None, ..)
    | SavingTitle(source: ByAchievement(..), ..) -> True
    TurningIn(..)
    | ResettingAmps(..)
    | SavingPlace(..)
    | MovingItem(..)
    | MovingSatchel(..)
    | Buying(..)
    | Repairing(..)
    | ChangingRunes(..)
    | Converting(..)
    | Selling(..)
    | Granting(..)
    | TakingCash(..)
    | PayingFare(..)
    | Spending(..)
    | Learning(..)
    | Tradeskilling(..)
    | ChangingTalents(..)
    | Unlocking(..)
    | EndingRentals(..)
    | ClaimingDailyLogin(..)
    | ClaimingRewardTrack(..)
    | TakingAccountItem(..)
    | GivingAccountItem
    | BuyingOffer(..)
    | ListingPurchases(..)
    | UnlockingGeneric(..)
    | OpeningBag(..)
    | Crafting(..)
    | GridCrafting(..)
    | Gathering(..)
    | Changing(..)
    | SavingAchievements(..)
    | SavingPathMissions(..)
    | ClaimingPathReward(..)
    | SavingTaxiNode(..)
    | SavingTitle(..)
    | RevokingTitle(..)
    | SavingShownTitle(..)
    | Costuming(..)
    | Styling(..)
    | FoundingGuild(..)
    | Binding(..)
    | Summoning(..)
    | LeavingMap(..)
    | Loading
    | Joining
    | Informing(..)
    | Finding(..)
    | Listing(..)
    | FindingMailRecipient(..)
    | SendingMail(..)
    | TakingMail(..)
    | ListingMail(..)
    | OpeningMail(..)
    | DeletingMail(..)
    | SavingReport
    | FindingReportedPlayer(..)
    | SavingPlayerReport(..)
    | LoadingKeySet(..)
    | SavingKeySet
    | BankingGuild(..)
    | Readying
    | Swapping(..)
    | SavingKeySetKind(..)
    | SavingOwnStatus(..)
    | ListingAccountFriends
    | WritingAccountFriends(..)
    | Accepting(..)
    | Settling(..)
    | SavingPrivacy(..)
    | Decorating(..)
    | FindingHome(..)
    | ReadingHome(..)
    | ListingHomes(..)
    | FindingNeighbour(..)
    | Neighbouring(..)
    | Marketing(..)
    | Auctioning(..)
    | Visiting(..)
    | Resetting(..) -> False
  }
}

/// An ask that ended with no answer: a save is decided by `save_retry.decide` from `outcome`,
/// the delete of an item that ran out is left to the item timer and that of a rented mount to
/// the rental timer, the listing of the mail after
/// the entry's to the mail timer, and a save the next play owes again to that play
/// (`owed_at_a_play`). Any other is lost, with the player's place saved by the connection's end
/// unless the ask's own request saved it (a turn-in's, an AMP reset's), for the store may be
/// committing it.
fn without_answer(
  kind kind: Kind,
  why why: String,
  saved saved: Saved,
  outcome outcome: save_retry.Outcome,
) -> Next {
  case expects(kind:) {
    // Nobody knows whether the swap is stored, which the trades service is told before the end.
    ExpectsSwap(read:) -> ReadStore(reading: read(Error(Nil)))
    // A read of a home changes nothing, and the visit says what a missing answer leaves.
    ExpectsHome(read:) -> ReadStore(reading: read(None))
    ExpectsExpiry(unanswered:, ..) ->
      ReadStore(reading: unanswered(what(kind:) <> ": " <> why))
    // A settlement and a read of prices change nothing the player waits for, so they can be
    // asked again. A post and a cancel may have committed.
    ExpectsMarket(asking:, intent:, ..) -> {
      let text = what(kind:) <> ": " <> why
      case commodity.changes(asking:) {
        True -> Ended(Lost(text:))
        False ->
          ReadStore(
            reading: ForMarket(MarketUnanswered(asking:, intent:, text:)),
          )
      }
    }
    // As the exchange's: a post, a bid and a cancel may have committed.
    ExpectsAuction(asking:, intent:, ..) -> {
      let text = what(kind:) <> ": " <> why
      case auction.changes(asking:) {
        True -> Ended(Lost(text:))
        False ->
          ReadStore(
            reading: ForMarket(AuctionUnanswered(asking:, intent:, text:)),
          )
      }
    }
    ExpectsCostumes(..)
    | ExpectsStylist(..)
    | ExpectsItems(..)
    | ExpectsGridCraft(..)
    | ExpectsMove(..)
    | ExpectsSchematics(..)
    | ExpectsTradeskills(..)
    | ExpectsTalents(..)
    | ExpectsTaxiNodes(..)
    | ExpectsBind(..)
    | ExpectsInfo(..)
    | ExpectsResidence(..)
    | ExpectsDecor(..)
    | ExpectsAchievements(..)
    | ExpectsPathMissions(..)
    | ExpectsTitles(..)
    | ExpectsFriendships(..)
    | ExpectsNeighbours(..)
    | ExpectsMail(..)
    | ExpectsSupport(..)
    | ExpectsKeySets(..)
    | ExpectsOwnStatus(..)
    | ExpectsAccountFriends(..)
    | ExpectsAccountItems(..)
    | ExpectsGuilds(..)
    | ExpectsNone -> {
      let text = what(kind:) <> ": " <> why
      use <- bool.guard(
        kind == ListingMail(listing: mail.MailCame),
        ReadStore(reading: ForMail(MailUnlisted(text:))),
      )
      use <- bool.guard(
        kind == ListingAccountFriends,
        ReadStore(reading: ForFriendship(AccountFriendsUnlisted(text:))),
      )
      use <- bool.guard(
        owed_at_a_play(kind:),
        ReadStore(reading: OwedAgain(text:)),
      )
      case saved_then(kind:) {
        Some(_) -> SaveUnanswered(outcome:, saved:)
        None -> Ended(Lost(text:))
      }
    }
  }
}

/// An answer none this kind of ask asked for.
fn not_asked(kind kind: Kind) -> Next {
  case kind {
    SavingPlace(..) ->
      Ended(NotAsked(
        text: "the answer is none a save of the player's place asked for",
      ))
    TurningIn(..) ->
      Ended(NotAsked(
        text: what(kind:) <> ": the answer is none a turn-in asked for",
      ))
    ResettingAmps(..) -> asked_for(kind:, asked: "an AMP reset")
    MovingItem(..) -> asked_for(kind:, asked: "an item change")
    MovingSatchel(..) -> asked_for(kind:, asked: "a move of crafting material")
    Buying(..) -> asked_for(kind:, asked: "a buy")
    Selling(..) -> asked_for(kind:, asked: "a sale")
    Repairing(..) -> asked_for(kind:, asked: "a repair")
    ChangingRunes(..) -> asked_for(kind:, asked: "a rune change")
    Converting(..) -> asked_for(kind:, asked: "a conversion")
    Granting(..) -> asked_for(kind:, asked: "a currency set")
    TakingCash(..) -> asked_for(kind:, asked: "a take of cash")
    PayingFare(for: Flight(..), ..) ->
      asked_for(kind:, asked: "a flight fare payment")
    PayingFare(for: RapidTransport(..), ..) ->
      asked_for(kind:, asked: "a rapid transport fare payment")
    Spending(..) -> asked_for(kind:, asked: "a spend")
    Learning(..) | LearningReward(..) -> asked_for(kind:, asked: "a learn")
    Tradeskilling(..) -> asked_for(kind:, asked: "a tradeskill save")
    ChangingTalents(..) -> asked_for(kind:, asked: "a talent change")
    Unlocking(..) -> asked_for(kind:, asked: "a path unlock")
    EndingRentals(..) -> asked_for(kind:, asked: "a rented mount's end")
    ClaimingDailyLogin(..) -> asked_for(kind:, asked: "a daily login claim")
    ClaimingRewardTrack(..) -> asked_for(kind:, asked: "a reward track claim")
    TakingAccountItem(..) ->
      asked_for(kind:, asked: "a take of an account item")
    GivingAccountItem -> asked_for(kind:, asked: "a new account item")
    BuyingOffer(..) -> asked_for(kind:, asked: "a purchase of a store offer")
    ListingPurchases(..) ->
      asked_for(kind:, asked: "a read of the purchase history")
    UnlockingGeneric(..) -> asked_for(kind:, asked: "a generic unlock")
    OpeningBag(..) -> asked_for(kind:, asked: "the opening of a loot bag")
    Crafting(..) -> asked_for(kind:, asked: "a craft")
    GridCrafting(..) -> asked_for(kind:, asked: "a grid or a circuit craft")
    Gathering(..) -> asked_for(kind:, asked: "a gather")
    Changing(..) -> asked_for(kind:, asked: "a path change")
    SavingAchievements(..) | JudgingAchievements(..) ->
      asked_for(kind:, asked: "an achievement save")
    SavingPathMissions(..) -> asked_for(kind:, asked: "a path mission save")
    ClaimingPathReward(..) -> asked_for(kind:, asked: "a path reward claim")
    SavingTaxiNode(..) -> asked_for(kind:, asked: "a taxi node save")
    SavingTitle(..) -> asked_for(kind:, asked: "a title save")
    RevokingTitle(..) -> asked_for(kind:, asked: "a title revoke")
    SavingShownTitle(..) -> asked_for(kind:, asked: "a shown title save")
    Costuming(..) -> asked_for(kind:, asked: "a costume change")
    Styling(..) -> asked_for(kind:, asked: "a new look")
    FoundingGuild(..) -> asked_for(kind:, asked: "the founding of a guild")
    Binding(..) -> asked_for(kind:, asked: "a bind")
    Informing(..) -> asked_for(kind:, asked: "a character info lookup")
    Finding(..) -> asked_for(kind:, asked: "a find of a character by name")
    Listing(..) -> asked_for(kind:, asked: "a write of an entry")
    FindingMailRecipient(..) ->
      asked_for(kind:, asked: "a find of the recipient of a mail")
    SendingMail(..) -> asked_for(kind:, asked: "a send of a mail")
    ListingMail(..) -> asked_for(kind:, asked: "a list of the mails due")
    OpeningMail(..) -> asked_for(kind:, asked: "a mark of mails read")
    TakingMail(..) -> asked_for(kind:, asked: "a take from a mail")
    DeletingMail(..) -> asked_for(kind:, asked: "a removal of mails")
    Marketing(..) -> asked_for(kind:, asked: "a commodity exchange request")
    Auctioning(..) -> asked_for(kind:, asked: "an auction house request")
    SavingReport -> asked_for(kind:, asked: "a save of a report")
    FindingReportedPlayer(..) ->
      asked_for(kind:, asked: "a find of the character a report names")
    SavingPlayerReport(..) ->
      asked_for(kind:, asked: "a save of a report about a player")
    LoadingKeySet(..) -> asked_for(kind:, asked: "a load of a key set")
    SavingKeySet -> asked_for(kind:, asked: "a save of a key set")
    Readying -> asked_for(kind:, asked: "a Ready of a trade")
    BankingGuild(..) -> asked_for(kind:, asked: "a move with the guild bank")
    Swapping(..) -> asked_for(kind:, asked: "a swap of a trade")
    SavingKeySetKind(..) ->
      asked_for(kind:, asked: "a save of the kind of key set")
    Accepting(..) -> asked_for(kind:, asked: "a write of an accepted invite")
    SavingOwnStatus(..) ->
      asked_for(kind:, asked: "a save of the player's own status")
    ListingAccountFriends ->
      asked_for(kind:, asked: "a read of the account's friends")
    WritingAccountFriends(..) ->
      asked_for(kind:, asked: "a write of the account's friends")
    Settling(..) -> asked_for(kind:, asked: "a settle")
    Decorating(save:) -> asked_for(kind:, asked: decor.save_named(save:))
    FindingHome(..) -> asked_for(kind:, asked: "a find of a home")
    ReadingHome(..) -> asked_for(kind:, asked: "a read of a home")
    SavingPrivacy(..) -> asked_for(kind:, asked: "a save of a home's privacy")
    ListingHomes(..) -> asked_for(kind:, asked: "a list of homes")
    FindingNeighbour(..) ->
      asked_for(kind:, asked: "a find of a player to be neighbours with")
    Neighbouring(..) -> asked_for(kind:, asked: "a write of a neighbour link")
    Summoning(..) ->
      Ended(NotAsked(text: "the answer is none a summon asked for"))
    LeavingMap(..) ->
      Ended(NotAsked(text: "the answer is none the leave of the map asked for"))
    Loading | Joining ->
      Ended(NotAsked(text: "the answer is none world entry asked for"))
    Visiting(..) | Resetting(..) -> asked_for(kind:, asked: "a dungeon copy")
  }
}

fn asked_for(kind kind: Kind, asked asked: String) -> Next {
  Ended(NotAsked(
    text: what(kind:) <> ": the answer is none " <> asked <> " asked for",
  ))
}

/// What the store's answer to a save says, for the game connection's rule to
/// write as a log line.
pub type SaveLine {
  /// Log an error: a bug of the server's.
  Fault(text: String)
  /// Log at info.
  Note(text: String)
}

/// What the store's answer to the save says: nothing for a saved place, a note
/// for a save that changed nothing, and an error for a place, a quest row, an
/// action slot, a health or an experience the database refused.
pub fn saved(answer answer: MoveAnswer) -> List(SaveLine) {
  case answer {
    PlaceSaved -> []
    NothingSaved -> [
      Note(
        text: "a save changed nothing: a later login holds the character, a newer save of this login was stored first, or the account has no such character",
      ),
    ]
    PlaceRefused(constraint:) -> [
      Fault(
        text: "the database refused the place it was asked to save, by the constraint "
        <> constraint,
      ),
    ]
    QuestLogRefused(constraint:) -> [
      Fault(
        text: "the database refused a quest row of the log it was asked to save, by the constraint "
        <> constraint,
      ),
    ]
    ActionSetRefused(constraint:) -> [
      Fault(
        text: "the database refused a slot, a tier or an AMP of the action sets it was asked to save, by the constraint "
        <> constraint,
      ),
    ]
    HealthRefused -> [
      Fault(text: "the database refused the health it was asked to save"),
    ]
    ExperienceRefused -> [
      Fault(text: "the database refused the experience it was asked to save"),
    ]
  }
}

/// What the store's answer to a save is to `save_retry.decide`.
pub fn save_outcome(answer answer: MoveAnswer) -> save_retry.Outcome {
  case answer {
    PlaceSaved -> save_retry.Saved
    NothingSaved -> save_retry.NothingSaved
    PlaceRefused(..) -> save_retry.PlaceRefused
    QuestLogRefused(..) -> save_retry.QuestLogRefused
    ActionSetRefused(..) -> save_retry.ActionSetRefused
    HealthRefused -> save_retry.HealthRefused
    ExperienceRefused -> save_retry.ExperienceRefused
  }
}
