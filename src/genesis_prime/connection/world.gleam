//// The player's stay in the world on the game connection
//// (genesis_prime/connection/connection): world entry's answers, the camp, the saves
//// of the player's place and their answers, leaving the map, and joining again
//// at another place (the Holocrypt, a departures landing, a `!go`) or at the same one
//// after the map's crash.
////
//// - **Entering the world** is world entry's own feature
////   (genesis_prime/character/world_entry), as character select is: it asks the
////   store and the map, and the rule turns its effects into writes, the asks
////   and its watch on the map. The map's ask goes through Maps, which starts
////   the map when it is not running (genesis_prime/map/registry); a map
////   that cannot be reached, ends before its answer or gives none in time
////   ends the connection with reason 8, as the store does.
//// - **In the world** the unit watches its map, and the connection watches its unit. The
////   map's crash reaches the connection as the unit's last message `MapLost` (with the unit's
////   last report, as `UnitEnded` has), and the connection stays. The character takes the
////   unit's end as `unit_end_wanted` and `last_report_taken` do, leaves the stay as a map change
////   does (chat groups, loot, its timers) without a leave to the unit, and saves the report's
////   place and health with `after_save.Rejoining`. The answer of that save, whatever it is
////   (a warning when there is none), goes to `rejoin` with that place and health and no
////   `told`, which is a move to the place the player already holds: world entry's `rejoining`
////   builds the in-world burst, Maps starts the map again empty and its Join answers with a new
////   unit. The client is sent a new 0xAD, which makes it remove every unit and load the world
////   again (0x1403b6de0), then the burst of any entry. A map that cannot be reached, that
////   ends before its answer, gives none in time, or whose unit does not start ends the
////   connection with reason 8, as every other join does; the place is saved already. A unit that
////   ended with no last message (`UnitLost`) and the world's own end (`MapEnded`) end the
////   connection with reason 8. The map watches the connection, so a connection that ends leaves
////   its map. A takeover ends it with reason 19, as in character select.
//// - **A leave that has started wins over `MapLost`**, in either order of the two messages: a
////   character with a leave out (`State.leaving`) takes `MapLost` as the old unit's end
////   (`leave_progressed`) and keeps the destination or the exit it asked for, and one with a pull
////   out for a camp or an end answers it with the report `MapLost` carries and goes on to that camp
////   or end, so no recovery starts and no logout continuation is lost. Only a character that
////   still means to play, or whose pull is a periodic save, recovers.
//// - **A recovery is bounded**: the connection's session, which lives in the connection process and so
////   outlives each map and each character state, counts the recoveries: at most 3, and the count restarts when 60 s have
////   passed since the last recovery began (both numbers this project's guesses). A `MapLost` past
////   the budget ends the connection with reason 8, as a world's end does, the report saved.
//// - **A 0xC0 leaves the world in this order** (the character's rule, `save_step` `pull`
////   and `after_save`): its chat groups left, its timers cancelled and its unit's casts and
////   strikes left (the 0x355 of its unit is sent to each viewer), the watch on the map dropped,
////   the place saved (the character's `SavingPlace` with `Camped`), the map's run asked to take the player out
////   (`LeavingMap`), and, once the old unit has ended (`ask_answered`),
////   0x0594 written with the bit set and reason 0 (opcode.0x594). The client
////   can pick a character only after 0x0594, so a play never meets a save still
////   out. The client's 0x07E0 is then answered as at login, on the same
////   connection and claim (opcode.0x594.character_select).
//// - **A save or a leave that fails goes on** when the player is no longer in a
////   map: a save with no answer is a warning, and a leave answered `Left`, to a
////   map that is not running or that ended before its answer is done. A leave
////   with no answer in time, or whose find Maps does not answer in time
////   (genesis_prime/map/registry `ask_run`), ends the connection with
////   0x036A reason 8: the map may still hold the player, and drops it by its
////   watch on the connection. The server stopping, and an answer that is none
////   the ask's, end it too, with no second save.
//// - **The connection stays the player's process** through a camp: the client
////   asks for nothing that needs a character to outlive its connection, and
////   no text says how long one stays (`LocalizedEnum.8879`). The camp is the
////   connection's own state, so a character is in the world only while its
////   connection is.
//// - **Saving the place.** The connection is the player's own process, so it
////   keeps the place and saves it: every `place_save.save_period_ms`, and when
////   any end reaches a connection that holds a player in the world or claims
////   again with one (`end_with`), whatever the cause: the client closing, a
////   socket that fails, a takeover, the map's end, the server stopping, a
////   client that breaks the protocol, a timer or watch the rule did not open. A
////   save is one store ask with the settings' deadline, and the connection
////   takes no other input while it waits. The 60 s save leaves the player in the
////   world whatever the answer, a warning when there is none; an end writes its
////   notice and stops when the answer comes, whatever it is, so a store that does
////   not answer cannot keep a connection open. Its status stays `Waiting`, so
////   no input after it, a failed write of the notice among them, saves a second
////   time. The server's stop gives the save the shorter of the settings' deadline
////   and the time its own deadline leaves, and asks nothing when none is left
////   (a warning says the end made no save). The rate and held-bytes limits end
////   the connection inside `client_connection` and save nothing: the last 60 s
////   save stands, which is all a crash of the connection's process leaves too.
////   A stop that cuts the claim short with the player in the world goes back to
////   the world, and the stop that follows saves.

import genesis_prime/character/challenge/challenge
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_out
import genesis_prime/character/character_rule
import genesis_prime/character/chat/chat
import genesis_prime/character/loot_holder
import genesis_prime/character/mail/mail
import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_log
import genesis_prime/character/residence/visit
import genesis_prime/character/who_list
import genesis_prime/character/world_entry
import genesis_prime/connection/character as connection_character
import genesis_prime/connection/chat as connection_chat
import genesis_prime/connection/effects.{
  type Decided, Chats, StartsSaveTimer, Warning, WatchesUnit,
} as connection_effects
import genesis_prime/connection/entry as connection_entry
import genesis_prime/connection/state.{
  type EntryFrom, type Lookup, type Session, type Status, Asked, Entering,
  FriendRows, FromCharacterSelect, FromInWorld, InWorld, InvitedPresence,
  Looking, NotPlaying, Presence, Refused, Session, Waiting,
} as connection_state
import genesis_prime/connection/unit_handle
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/client_connection
import genesis_prime/platform/hand_off.{type Holder}
import genesis_prime/platform/socket/exchange.{
  AskStore, Continue, Done, FromGame, FromHandOff, FromSessions, FromStore,
} as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionEffect, type Effect, type Now, type Outcome, type WatchId,
  LogWarning,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/item_expiry
import genesis_prime/shared/player/account_entitlement
import genesis_prime/shared/player/after_save.{
  Camped, Leaving, Playing, Rejoining,
}
import genesis_prime/shared/player/save_retry
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/unit/unit_carried
import genesis_prime/unit/exchange.{
  type Answer, type Request, FromFriends, FromMap, FromPresence, FromTrades,
}
import genesis_prime/unit/message as unit_message
import genesis_prime/unit/start as unit_start
import gleam/bool
import gleam/list
import gleam/option.{type Option}
import gleam/result

/// A save, quest reset or quest deadline timer fired while the player is not in the
/// world. The three run only while the player is in the world, and the shell takes no timer
/// while an ask is out, so one that reaches here in a status of a stay that is ending is a firing
/// that was already on its way when the leave or camp cancelled the timers, and is dropped. A
/// firing in any other status is a bug.
fn outside_the_world(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  case session.status {
    Waiting(on: Asked(character:, ..), ..) ->
      case character.asking {
        option.Some(character_ask.SavingPlace(then: Leaving(..)))
        | option.Some(character_ask.SavingPlace(then: Camped))
        | option.Some(character_ask.SavingPlace(then: Rejoining(..)))
        | option.Some(character_ask.LeavingMap(..)) -> Continue(session, [])
        option.Some(character_ask.SavingPlace(then: Playing))
        | option.Some(character_ask.TurningIn(..))
        | option.Some(character_ask.MovingItem(..))
        | option.Some(character_ask.MovingSatchel(..))
        | option.Some(character_ask.Buying(..))
        | option.Some(character_ask.Selling(..))
        | option.Some(character_ask.Repairing(..))
        | option.Some(character_ask.ChangingRunes(..))
        | option.Some(character_ask.Converting(..))
        | option.Some(character_ask.Granting(..))
        | option.Some(character_ask.TakingCash(..))
        | option.Some(character_ask.PayingFare(..))
        | option.Some(character_ask.Spending(..))
        | option.Some(character_ask.Learning(..))
        | option.Some(character_ask.LearningReward(..))
        | option.Some(character_ask.Tradeskilling(..))
        | option.Some(character_ask.ChangingTalents(..))
        | option.Some(character_ask.Unlocking(..))
        | option.Some(character_ask.ClaimingDailyLogin(..))
        | option.Some(character_ask.ClaimingRewardTrack(..))
        | option.Some(character_ask.TakingAccountItem(..))
        | option.Some(character_ask.GivingAccountItem)
        | option.Some(character_ask.BuyingOffer(..))
        | option.Some(character_ask.ListingPurchases(..))
        | option.Some(character_ask.UnlockingGeneric(..))
        | option.Some(character_ask.OpeningBag(..))
        | option.Some(character_ask.Crafting(..))
        | option.Some(character_ask.GridCrafting(..))
        | option.Some(character_ask.Decorating(..))
        | option.Some(character_ask.FindingHome(..))
        | option.Some(character_ask.ReadingHome(..))
        | option.Some(character_ask.SavingPrivacy(..))
        | option.Some(character_ask.ListingHomes(..))
        | option.Some(character_ask.FindingNeighbour(..))
        | option.Some(character_ask.Neighbouring(..))
        | option.Some(character_ask.Gathering(..))
        | option.Some(character_ask.Changing(..))
        | option.Some(character_ask.SavingAchievements(..))
        | option.Some(character_ask.JudgingAchievements(..))
        | option.Some(character_ask.SavingPathMissions(..))
        | option.Some(character_ask.ClaimingPathReward(..))
        | option.Some(character_ask.SavingTitle(..))
        | option.Some(character_ask.SavingTaxiNode(..))
        | option.Some(character_ask.RevokingTitle(..))
        | option.Some(character_ask.SavingShownTitle(..))
        | option.Some(character_ask.FoundingGuild(..))
        | option.Some(character_ask.ResettingAmps(..))
        | option.Some(character_ask.Binding(..))
        | option.Some(character_ask.Informing(..))
        | option.Some(character_ask.Finding(..))
        | option.Some(character_ask.Listing(..))
        | option.Some(character_ask.FindingMailRecipient(..))
        | option.Some(character_ask.SendingMail(..))
        | option.Some(character_ask.ListingMail(..))
        | option.Some(character_ask.OpeningMail(..))
        | option.Some(character_ask.TakingMail(..))
        | option.Some(character_ask.DeletingMail(..))
        | option.Some(character_ask.Marketing(..))
        | option.Some(character_ask.Auctioning(..))
        | option.Some(character_ask.SavingReport)
        | option.Some(character_ask.FindingReportedPlayer(..))
        | option.Some(character_ask.SavingPlayerReport(..))
        | option.Some(character_ask.LoadingKeySet(..))
        | option.Some(character_ask.SavingKeySet)
        | option.Some(character_ask.SavingKeySetKind(..))
        | option.Some(character_ask.SavingOwnStatus(..))
        | option.Some(character_ask.ListingAccountFriends)
        | option.Some(character_ask.WritingAccountFriends(..))
        | option.Some(character_ask.Accepting(..))
        | option.Some(character_ask.Settling(..))
        | option.Some(character_ask.Readying)
        | option.Some(character_ask.BankingGuild(..))
        | option.Some(character_ask.Swapping(..))
        | option.Some(character_ask.Summoning(..))
        | option.Some(character_ask.Visiting(..))
        | option.Some(character_ask.Resetting(..))
        | option.Some(character_ask.Loading)
        | option.Some(character_ask.Joining)
        | option.None ->
          connection_state.end_for(
            session:,
            now:,
            text: "a timer the rule did not start fired",
          )
      }
    InWorld(..)
    | NotPlaying
    | Waiting(on: Entering(..), ..)
    | Waiting(on: Refused, ..)
    | Waiting(on: Looking(..), ..) ->
      connection_state.end_for(
        session:,
        now:,
        text: "a timer the rule did not start fired",
      )
  }
}

/// A timer of the stay fired: the character decides it as its own message while the player is in
/// the world, and a firing outside the world is dropped (the timers are cancelled with the
/// stay).
fn fired_in_the_world(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> exchange.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(_) -> connection_character.taken(session:, now:, message:)
    option.None -> outside_the_world(session:, now:)
  }
}

/// The save timer fired: the player's place is saved and the timer started
/// again, and the player goes on playing once the store answers. The timer
/// runs only while the player is in the world.
pub fn save_due(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  fired_in_the_world(
    session:,
    now:,
    message: character_message.Timer(timer: character_message.SaveTimer),
  )
}

/// What the quest log says about the reset time, decided by the character as its reset timer's
/// firing is: the effects `handled` carried come first, then the 0x362 when a reset passed since
/// the client was last told and the reset timer started for the next one. A step that asks or
/// ends the connection has nothing after it.
fn reset_decided(
  handled handled: exchange.Handled(Session),
  now now: Now,
) -> exchange.Handled(Session) {
  decided_by_character(
    handled:,
    now:,
    message: character_message.Timer(timer: character_message.QuestResetTimer),
  )
}

/// The daily login window's state, decided by the character as its entry is: the day counted, the
/// state sent and the day timer started for the next UTC midnight
/// (genesis_prime/character/daily_login).
fn daily_login_decided(
  handled handled: exchange.Handled(Session),
  now now: Now,
) -> exchange.Handled(Session) {
  decided_by_character(
    handled:,
    now:,
    message: character_message.DailyLoginEntered,
  )
}

/// The mail inbox's list, asked of the store as the player enters the world
/// (genesis_prime/character/mail/mail `listing_request`). It is the last decision of the entry,
/// because the connection takes no frame while the store's answer is awaited.
fn mail_entered_decided(
  handled handled: exchange.Handled(Session),
  now now: Now,
) -> exchange.Handled(Session) {
  use session <- client_connection.then(handled)
  connection_character.taken(
    session:,
    now:,
    message: character_message.MailEntered(own_realm: session.settings.realm_id),
  )
}

/// What the character decides for `message`, after the effects `handled` carried.
fn decided_by_character(
  handled handled: exchange.Handled(Session),
  now now: Now,
  message message: character_message.Message,
) -> exchange.Handled(Session) {
  use session <- client_connection.then(handled)
  connection_character.taken(session:, now:, message:)
}

/// The effects `decided` carried out after what `handled` wrote.
fn then_carried(
  handled handled: exchange.Handled(Session),
  now now: Now,
  decided decided: List(Decided),
) -> exchange.Handled(Session) {
  case handled {
    Continue(session, effects) ->
      connection_effects.carry_out(
        session:,
        now:,
        effects: decided,
        written: list.reverse(effects),
      )
    connection_exchange.Asking(..) | connection_exchange.Done(..) -> handled
  }
}

/// The quest reset timer fired: the quest log says whether a reset passed
/// (genesis_prime/character/quest/quest_log `reset_due`); a reset sends 0x362, and the timer
/// starts again for the next one. The timer runs only while the player is in the
/// world.
pub fn quest_reset_due(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  fired_in_the_world(
    session:,
    now:,
    message: character_message.Timer(timer: character_message.QuestResetTimer),
  )
}

/// The daily login timer fired: the character counts the new day and sends the window's state
/// (genesis_prime/character/daily_login), and the timer starts again for the day after. The
/// timer runs only while the player is in the world.
pub fn daily_login_due(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  fired_in_the_world(
    session:,
    now:,
    message: character_message.Timer(timer: character_message.DailyLoginTimer),
  )
}

/// A deadline timer of the character fired, and the character decides it as that deadline's own
/// message while the player is in the world.
///
/// - The quest deadline: every quest whose time has run out is botched
///   (genesis_prime/character/quest/quest_log `expire`), the client is told of each with 0x35C
///   state 4, the timer starts again for the next deadline, and the log is saved so the botch
///   outlasts the connection.
/// - The item expiry: the first held item whose moment has come is deleted as the player's own
///   delete is, with the reason Expired (genesis_prime/shared/item/item_expiry), and the answer
///   moves the timer on to the next moment.
/// - The loot holder: the drops whose corpse's time has run out are taken out of the holder, the
///   client is told of each (genesis_prime/character/loot_holder `due`), and the timer starts
///   again for the next deadline.
/// - The mail timer: the inbox is asked of the store again (genesis_prime/character/mail/mail),
///   and the answer sets the timer for the next moment.
///
/// A firing before the earliest deadline, or after what it was for left, only starts the timer
/// again.
pub fn deadline_due(
  session session: Session,
  now now: Now,
  deadline deadline: character_out.Deadline,
) -> exchange.Handled(Session) {
  let message = case deadline {
    character_out.OfQuests ->
      character_message.Timer(timer: character_message.QuestDeadlineTimer)
    character_out.OfItems ->
      character_message.Fired(trigger: character_message.ItemExpiry)
    character_out.OfLoot ->
      character_message.Timer(timer: character_message.LootHolderTimer)
    character_out.OfChallenge ->
      character_message.Timer(timer: character_message.ChallengeTimer)
    character_out.OfMail ->
      character_message.Timer(timer: character_message.MailTimer)
    character_out.OfMarket ->
      character_message.Timer(timer: character_message.MarketTimer)
    character_out.OfAuction ->
      character_message.Timer(timer: character_message.AuctionTimer)
    character_out.OfVisit ->
      character_message.Fired(trigger: character_message.VisitDue)
    character_out.OfNeighbourInvite ->
      character_message.Timer(timer: character_message.NeighbourInviteTimer)
  }
  case deadline {
    // The invite outlasts a map change, so its wait may end with the player between two maps.
    character_out.OfNeighbourInvite ->
      connection_character.taken(session:, now:, message:)
    character_out.OfQuests
    | character_out.OfItems
    | character_out.OfLoot
    | character_out.OfChallenge
    | character_out.OfMail
    | character_out.OfMarket
    | character_out.OfAuction
    | character_out.OfVisit -> fired_in_the_world(session:, now:, message:)
  }
}

/// The effects that start the quest deadline timer for the earliest time limit of the log, the
/// item expiry timer for the earliest moment a held item runs out and the loot holder timer for
/// the earliest moment a drop's corpse ends and the challenge timer for the started challenge's
/// time limit, when no timer runs, and the mail timer of a player whose mail was listed
/// (`mail.timer_started`): at entry and when the claim is made again.
fn stay_timers_started(
  character character: character.State,
  now now: Now,
) -> List(Decided) {
  list.flatten([
    list.map(
      deadline_timer.moved(
        before: option.None,
        after: quest_log.next_deadline(log: character.quests),
        now_ms: now.monotonic_ms,
      ),
      connection_effects.MovesDeadlineTimer(character_out.OfQuests, _),
    ),
    item_expiry_started(character:, now:),
    list.map(
      mail.timer_started(state: character.mail),
      connection_effects.MovesDeadlineTimer(character_out.OfMail, _),
    ),
    list.map(
      commodity.timer_started(state: character.market, now_ms: now.monotonic_ms),
      connection_effects.MovesDeadlineTimer(character_out.OfMarket, _),
    ),
    list.map(visit.timer_started(visit: character.visiting), fn(after_ms) {
      connection_effects.MovesDeadlineTimer(
        character_out.OfVisit,
        deadline_timer.StartDeadlineTimer(after_ms:),
      )
    }),
    list.map(
      auction.timer_started(state: character.auction, now_ms: now.monotonic_ms),
      connection_effects.MovesDeadlineTimer(character_out.OfAuction, _),
    ),
    list.map(
      deadline_timer.moved(
        before: option.None,
        after: loot_holder.next_deadline(holder: character.loot_holder),
        now_ms: now.monotonic_ms,
      ),
      connection_effects.MovesDeadlineTimer(character_out.OfLoot, _),
    ),
    list.map(
      deadline_timer.moved(
        before: option.None,
        after: challenge.next_deadline(book: character.challenges),
        now_ms: now.monotonic_ms,
      ),
      connection_effects.MovesDeadlineTimer(character_out.OfChallenge, _),
    ),
  ])
}

/// The effects that start the item expiry timer for the earliest moment a held item runs out,
/// when no timer runs: at entry and when the claim is made again.
fn item_expiry_started(
  character character: character.State,
  now now: Now,
) -> List(Decided) {
  list.map(
    item_expiry.timer_moved(
      before: [],
      after: character.items,
      now_unix_ms: step.unix_milliseconds(now:),
    ),
    connection_effects.MovesDeadlineTimer(character_out.OfItems, _),
  )
}

/// The link paused the character because Sessions went away: the player's save, quest
/// reset, quest deadline, item expiry, loot holder and mail timers, among the stay's
/// (`connection_state.stay_timers_cancelled`), are cancelled until `Resume`. Only a
/// player in the world is paused: a character in an ask, which the shell takes no watch
/// end in, is a bug; one that holds no player has nothing to pause.
pub fn paused(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(_) if !session.paused ->
      connection_character.taken(
        session: Session(..session, paused: True),
        now:,
        message: character_message.Pause,
      )
      |> client_connection.prepended(
        effects: connection_state.stay_timers_cancelled(),
      )
    // The character left the world before the pause came: the link's legal order.
    option.None if session.status == NotPlaying -> Continue(session, [])
    option.Some(_) | option.None ->
      connection_state.end_for(
        session:,
        now:,
        text: "a watch the rule did not open ended",
      )
  }
}

/// The end of the watch on the player's unit: the unit stopped with no last message (a unit that
/// sent one is unwatched as the host takes it), so the character saves the last report it holds
/// and the client is told the server failed (0x036A reason 8). A watch the rule did not open, or
/// one that ends where the connection holds no player in the world, is a bug.
pub fn unit_watch_ended(
  session session: Session,
  now now: Now,
  watch watch: WatchId,
) -> exchange.Handled(Session) {
  case session.status, watch {
    InWorld(unit:, ..), id if id == connection_state.unit_watch ->
      connection_character.taken(
        session:,
        now:,
        message: character_message.UnitLost(from: unit.address),
      )
    InWorld(..), _ | NotPlaying, _ | Waiting(..), _ ->
      connection_state.end_for(
        session:,
        now:,
        text: "a watch the rule did not open ended",
      )
  }
}

/// What the player's unit sent the link: the burst that attaches it, the frames it writes, or a
/// word that it is gone. The link takes only what the unit it named sends; a message from a unit
/// the connection does not hold is dropped, and a first `Entered` attaches the handle.
pub fn unit_linked(
  session session: Session,
  now now: Now,
  mail mail: exchange.LinkMail,
) -> exchange.Handled(Session) {
  let from = case mail {
    exchange.Entered(from:, ..)
    | exchange.Wrote(from:, ..)
    | exchange.Gone(from:) -> from
  }
  case connection_state.entered_of(session.status) {
    option.Some(unit) ->
      case unit_handle.attached(unit:, from:), mail {
        Ok(attached), exchange.Entered(..) ->
          connection_character.linked(
            session: connection_state.with_entered(session:, change: fn(_) {
              attached
            }),
            now:,
            mail:,
          )
        Ok(_), exchange.Wrote(..) | Ok(_), exchange.Gone(..) ->
          connection_character.linked(session:, now:, mail:)
        Error(Nil), _ ->
          unit_dropped(
            session:,
            text: "a message of a unit other than the connection's",
          )
      }
    option.None ->
      unit_dropped(
        session:,
        text: "a message of a unit with no player in the world",
      )
  }
}

fn unit_dropped(
  session session: Session,
  text text: String,
) -> exchange.Handled(Session) {
  Continue(session, [
    connection_state.log(session:, level: step.LogDebug, text:),
  ])
}

/// What the player's unit sent the character, taken as the message it is: only from the unit the
/// connection holds, in the order the unit made it. The unit's last message carries the counters
/// the next stay goes on from, and the end of a leaving unit goes on to the join (`rejoin`).
/// A `!go` whose facts the unit read goes to the development commands' module
/// (`connection_chat.Went`).
pub fn unit_told(
  session session: Session,
  now now: Now,
  from from: UnitAddress,
  message message: character_message.Message,
) -> connection_chat.Taken {
  case connection_state.entered_of(session.status) {
    option.Some(unit) ->
      case unit_handle.from_the_unit(unit:, from:) {
        True -> told_by_the_unit(session:, now:, message:)
        False ->
          connection_chat.Taken(unit_dropped(
            session:,
            text: "a message for the character of a unit other than the connection's",
          ))
      }
    option.None ->
      connection_chat.Taken(unit_dropped(
        session:,
        text: "a message for the character of a unit with no player in the world",
      ))
  }
}

fn told_by_the_unit(
  session session: Session,
  now now: Now,
  message message: character_message.Message,
) -> connection_chat.Taken {
  case connection_character.step_message(session:, now:, message:) {
    connection_chat.Rejoin(session:, written:, place:, health:, told:) ->
      case
        connection_state.holder_of(session.status),
        connection_state.character_of(session.status)
      {
        option.Some(holder), option.Some(character) ->
          connection_chat.Taken(rejoin(
            session:,
            now:,
            holder:,
            character:,
            carried: session.carried,
            place:,
            health:,
            told:,
            written:,
          ))
        _, _ -> panic as "a unit's end that joins holds the player"
      }
    connection_chat.Taken(..) as other
    | connection_chat.Command(..) as other
    | connection_chat.Went(..) as other -> other
  }
}

/// The link claimed the account again after Sessions went away (`Resume`), and the player
/// is in the world as it was: the timers cancelled by the pause start again, the
/// save timer, the quest reset timer, which also sends the 0x362 of a reset that passed
/// during the wait, and the quest deadline timer, which for a quest whose time ran out
/// meanwhile fires at once. A character that holds no player has nothing to resume.
pub fn claimed_again(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  case connection_state.in_the_world(session.status) {
    option.Some(#(_, character, _)) if session.paused ->
      resumed(session:, now:, character:)
    // The character left the world before the resume came: the link's legal order.
    option.None if session.status == NotPlaying -> Continue(session, [])
    option.Some(_) | option.None ->
      connection_state.end_for(
        session:,
        now:,
        text: "the character was resumed with no pause in the world",
      )
  }
}

fn resumed(
  session session: Session,
  now now: Now,
  character character: character.State,
) -> exchange.Handled(Session) {
  use session <- client_connection.then(connection_character.taken(
    session: Session(..session, paused: False),
    now:,
    message: character_message.Resume,
  ))
  connection_effects.carry_out(
    session:,
    now:,
    effects: [StartsSaveTimer],
    written: [],
  )
  |> reset_decided(now:)
  |> daily_login_decided(now:)
  |> then_carried(now:, decided: stay_timers_started(character:, now:))
}

/// The store's answer to the save of the player's place: the character takes it by its ask
/// table (genesis_prime/character/character_ask: what the answer says is logged, a save that gets no
/// answer is a warning), and then the player goes on playing or the connection ends, as the
/// ask's `then` says. The status of a connection that ends stays `Waiting`, so an input
/// after its notice, a failed write among them, never saves a second time.
pub fn save_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  let then = connection_state.after_save(character:)
  case connection_character.answered(session:, now:, outcome:) {
    Continue(session, lines) ->
      case then, connection_state.waits_to_ask_again(session:) {
        // A save that got no answer is asked again when its timer fires: an end's notice and a
        // camp's leave wait for the answer of that ask.
        Playing, _ | Leaving(..), True | Camped, True ->
          Continue(
            Session(..session, status: in_world_status(session:, holder:)),
            lines,
          )
        Leaving(notice:), False ->
          connection_state.left(session:, lines:, notice:)
        Camped, False ->
          panic as "a camp's save goes on to the map's leave inside the character"
        Rejoining(place:, health:), _ ->
          recovered(session:, now:, holder:, lines:, place:, health:)
      }
    connection_exchange.Asking(..) as ended | Done(..) as ended -> ended
  }
}

/// The save retry timer fired: the character asks the held save again, or, when an end's save
/// has no time left, gives it up, and then the connection ends with the notice the end held.
pub fn save_retry_due(
  session session: Session,
  now now: Now,
) -> exchange.Handled(Session) {
  let held_end = case connection_state.character_of(session.status) {
    option.Some(character.State(
      retry: option.Some(character.Retry(then: Leaving(notice:), ..)),
      asking: option.None,
      ..,
    )) -> option.Some(notice)
    option.Some(_) | option.None -> option.None
  }
  case
    connection_character.taken(
      session:,
      now:,
      message: character_message.SaveRetry,
    )
  {
    Continue(session, lines) ->
      case held_end, connection_state.waits_to_ask_again(session:) {
        option.Some(notice), False ->
          connection_state.left(session:, lines:, notice:)
        option.Some(_), True | option.None, _ -> Continue(session, lines)
      }
    connection_exchange.Asking(..) as asking -> asking
    Done(..) as done -> done
  }
}

/// The save of a map's loss is answered: the player joins `place` again in a new map, unless
/// the connection has made all the recoveries its budget allows (`recovery_begun`), when it ends
/// with reason 8 as a world's end does. That end saves the held report first, for the loss's own
/// save may have got no answer.
fn recovered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  lines lines: List(Effect(ConnectionEffect(Request))),
  place place: Place,
  health health: Option(Int),
) -> exchange.Handled(Session) {
  case connection_state.recovery_begun(recoveries: session.recoveries, now:) {
    Error(Nil) ->
      connection_state.end_with(
        session: Session(..session, status: in_world_status(session:, holder:)),
        now:,
        ending: character_message.Ending(
          log: option.Some(#(
            LogWarning,
            "the map was lost again after the recoveries the connection's budget allows, so the connection ends",
          )),
          notice: option.Some(LostUserServer),
        ),
        within_ms: session.settings.ask_deadline_ms,
      )
      |> client_connection.prepended(effects: lines)
    Ok(recoveries) ->
      case connection_state.character_of(session.status) {
        option.Some(character) ->
          rejoin(
            session: Session(..session, recoveries:),
            now:,
            holder:,
            character:,
            carried: session.carried,
            place:,
            health:,
            told: option.None,
            written: lines,
          )
        option.None ->
          panic as "the player is in the world while its ask is answered"
      }
  }
}

/// The status of the player the session holds after the character took the answer to its ask.
fn in_world_status(session session: Session, holder holder: Holder) -> Status {
  case connection_state.in_world(session.status, holder:) {
    option.Some(status) -> status
    option.None ->
      panic as "the player is in the world while its ask is answered"
  }
}

/// A player in the world moves to `place`, which may be in another world: the character asks
/// the map to take it out (`travel_step` `map_change_taken`: its chat groups and timers and
/// its unit's casts and strikes leave first), and the join at `place` follows the unit's end
/// (`ask_answered`), with `health` as its saved health (`None` is a full one) and the system
/// line `told` after the entry burst. Nothing is saved: the next stay's timer saves the new
/// place. The effects `before` are written first.
pub fn leaving_to(
  session session: Session,
  now now: Now,
  entered entered: unit_handle.Unit,
  place place: Place,
  health health: Option(Int),
  told told: Option(String),
  before before: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  connection_character.taken(
    session:,
    now:,
    message: character_message.MapChange(
      from: entered.address,
      move: character_message.Move(
        place:,
        health:,
        told:,
        // A command's way to a place of the Skyplot is to the player's own plot.
        kind: character_message.ToHome,
      ),
    ),
  )
  |> client_connection.prepended(effects: before)
}

/// The answer to an ask of the character (a store ask, a summon, the map's leave): the character
/// takes it by its ask table (genesis_prime/character/character_ask), and the player is in the world
/// again with what the answer left. A leave the map has answered goes on once the old unit's last
/// message is taken (`unit_told`): the camp ends in a new character select, a map change joins
/// the map of its place (`rejoin`).
pub fn ask_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  in_world_again(
    holder:,
    taken: connection_character.answered_step(session:, now:, outcome:),
  )
}

/// The directory's answer to the read `what` names, for the character that asked (`Looking`):
/// the registry's, whether the character of the row is online, or the who table's rows of the
/// friends. The character takes it and the player is in the world again. An outcome that is not
/// that answer ends the connection, the place saved, as a lookup the store left unanswered does
/// (genesis_prime/character/character_ask `Informing`): an error line for no answer, the
/// server's stop for the server beginning to stop.
pub fn looked(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  what what: Lookup,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  case what, outcome {
    Presence(row:, asked:), step.Answer(FromGame(FromPresence(online:))) ->
      in_world_again(
        holder:,
        taken: connection_character.in_world_step(
          session:,
          now:,
          message: character_message.Presence(row:, asked:, online:),
        ),
      )
    InvitedPresence(name:, target:),
      step.Answer(FromGame(FromPresence(online:)))
    ->
      in_world_again(
        holder:,
        taken: connection_character.in_world_step(
          session:,
          now:,
          message: character_message.InvitedPresence(name:, target:, online:),
        ),
      )
    FriendRows(reading:, ..), step.Answer(FromGame(FromFriends(found:))) ->
      in_world_again(
        holder:,
        taken: connection_character.in_world_step(
          session:,
          now:,
          message: character_message.FriendsRead(reading:, found:),
        ),
      )
    _, step.Answer(..) ->
      connection_state.end_for(
        session:,
        now:,
        text: "the directory's read was answered by another process",
      )
    _, step.NotRunning | _, step.NoAnswerInTime | _, step.EndedBeforeAnswer ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogError,
        text: client_connection.without_answer(who: "the directory", outcome:),
      )
    _, step.StoppedWaiting -> connection_state.stopped(session, now)
  }
}

/// What the character's step on an answer left, with the player in the world again.
fn in_world_again(
  holder holder: Holder,
  taken taken: connection_chat.Taken,
) -> exchange.Handled(Session) {
  case taken {
    connection_chat.Taken(handled: connection_exchange.Asking(..) as asked) ->
      asked
    connection_chat.Taken(handled: Done(..) as ended) -> ended
    connection_chat.Taken(handled: Continue(session, effects)) ->
      Continue(
        Session(..session, status: in_world_status(session:, holder:)),
        effects,
      )
    connection_chat.Rejoin(..)
    | connection_chat.Command(..)
    | connection_chat.Went(..) ->
      panic as "an answer is neither a join nor a command"
  }
}

/// The second step of a move inside the game (the Holocrypt, a departures terminal, a `!go`),
/// after the old unit's end: the map `residence_map.map_of` gives for `place` is asked to take the player at `place`
/// for a new stay, with the earlier stay's movement and `health` as its saved health
/// (`world_entry.rejoining`), in `Waiting(Entering)` from the world.
fn rejoin(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  carried carried: unit_carried.Carried,
  place place: Place,
  health health: Option(Int),
  told told: Option(String),
  written written: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  let session = Session(..session, starts: session.starts + 1)
  case
    world_entry.rejoining(
      character:,
      moving: carried.moving,
      place:,
      health:,
      told:,
      connection: client_connection.connection(session.link),
      tables: session.settings.tables,
      visibility: session.settings.visibility,
      origin: origin_of(
        session: connection_state.carrying(session:, carried:),
        now:,
      ),
    )
  {
    Error(fault) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogError,
        text: world_entry.describe_fault(fault:, what: "a move"),
      )
    Ok(#(entry, effects)) ->
      connection_entry.entering_world(
        session: connection_state.carrying(session:, carried:),
        now:,
        holder:,
        entry:,
        from: FromInWorld,
        effects:,
        written:,
      )
  }
}

/// The answer to world entry's ask, which is the store's or the map's: the
/// failures every ask shares tell the client the server failed; any other
/// answer is world entry's to take. A refusal hands the client back to
/// character select.
pub fn entry_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entry entry: world_entry.State,
  from from: EntryFrom,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  use <- bool.lazy_guard(
    when: world_entry.awaiting(entry) == world_entry.AwaitingCopy,
    return: fn() {
      saved_copy_answered(session:, now:, holder:, entry:, from:, outcome:)
    },
  )
  use <- bool.lazy_guard(
    when: world_entry.awaiting(entry) == world_entry.AwaitingHome,
    return: fn() {
      saved_home_answered(session:, now:, holder:, entry:, from:, outcome:)
    },
  )
  case outcome {
    step.Answer(FromStore(store.ForWorld(answer))) ->
      world_entry.loaded(
        entry,
        answer:,
        connection: client_connection.connection(session.link),
        tables: session.settings.tables,
        visibility: session.settings.visibility,
        spawns: session.settings.loaded_spawns,
        invite_numbers: session.invite_numbers,
        next_group_watch: session.next_group_watch,
        next_guild_invite: session.next_guild_invite,
        last_channel_entry: session.last_channel_entry,
        origin: origin_of(session:, now:),
        now:,
      )
      |> entry_taken_on(session:, now:, holder:, from:, loaded: _)
    step.Answer(FromGame(FromMap(answer))) ->
      case
        world_entry.joined(
          entry,
          answer:,
          realm_id: session.settings.realm_id,
          next_whisper: session.next_whisper,
          numbers: session.settings.numbers,
          chain: session.settings.tutorial_chain,
          arrival_objectives: session.settings.arrival_objectives,
          scripts: session.settings.script_rows,
          held_objectives: session.settings.held_objectives,
          tables: session.settings.tables,
          given_entitlements: account_entitlement.given(
            character_slots: session.settings.game.character_slots,
          ),
          origin: origin_of(session:, now:),
          now:,
        )
      {
        Ok(world_entry.InTheWorld(
          character:,
          told:,
          start:,
          placement:,
          block:,
          warnings:,
        )) ->
          in_the_world(
            session:,
            now:,
            holder:,
            character:,
            start:,
            placement:,
            block:,
            warnings:,
            told:,
          )
        Ok(world_entry.GearFault(text:))
        | Ok(world_entry.ActionSlotFault(text:))
        | Ok(world_entry.UnitNotStarted(text:)) ->
          connection_state.told(
            session:,
            now:,
            reason: LostUserServer,
            level: step.LogError,
            text:,
          )
        Ok(world_entry.NotInTheWorld(character_id:, warning:)) ->
          case from {
            FromCharacterSelect -> refused(session:, character_id:, warning:)
            FromInWorld -> {
              let #(session, left) =
                world_entry.group_held(entry:)
                |> result.map(connection_character.groups_left(
                  session:,
                  held: _,
                ))
                |> result.unwrap(#(session, []))
              let #(session, unguilded) =
                world_entry.guild_held(entry:)
                |> result.map(fn(held) {
                  connection_character.guild_left(
                    session:,
                    held: held.0,
                    character_id: held.1,
                  )
                })
                |> result.unwrap(#(session, []))
              let #(session, unchannelled) =
                world_entry.channels_held(entry:)
                |> result.map(fn(held) {
                  connection_character.channels_left(
                    session:,
                    held: held.0,
                    character_id: held.1,
                    name: held.2,
                  )
                })
                |> result.unwrap(#(session, []))
              let #(session, uninvited) =
                world_entry.invites_held(entry:)
                |> result.map(connection_character.invites_left(
                  session:,
                  held: _,
                ))
                |> result.unwrap(#(session, []))
              let neighbour_uninvited =
                world_entry.neighbour_invite_held(entry:)
                |> result.map(fn(held) {
                  connection_character.neighbour_invite_left(
                    neighbouring: held.0,
                    own: held.1,
                  )
                })
                |> result.unwrap([])
              // No map takes the player, so it is in the world no more.
              let unlisted =
                connection_character.who_effect(effect: who_list.exit(
                  character_id:,
                  connection: client_connection.connection(session.link),
                ))
              let written = [
                connection_state.log(session:, level: LogWarning, text: warning),
                unlisted,
                ..list.flatten([
                  left,
                  unguilded,
                  unchannelled,
                  uninvited,
                  neighbour_uninvited,
                ])
              ]
              case
                world_entry.refused_save(
                  entry:,
                  account_id: holder.account_id,
                  tables: session.settings.tables,
                  now:,
                )
              {
                Ok(save) ->
                  connection_state.ask(
                    session: Session(
                      ..session,
                      status: Waiting(holder:, on: Refused),
                    ),
                    now:,
                    request: AskStore(store.Move(save)),
                    before: written,
                  )
                Error(Nil) -> in_character_select(session:, written:)
              }
            }
          }
        Error(Nil) -> entry_unasked(session, now)
      }
    step.Answer(FromStore(store.Unavailable))
    | step.Answer(FromStore(store.ForLogin(..)))
    | step.Answer(FromStore(store.ForSelect(..)))
    | step.Answer(FromStore(store.ForMove(..)))
    | step.Answer(FromStore(store.ForItems(..)))
    | step.Answer(FromStore(store.ForSchematics(..)))
    | step.Answer(FromStore(store.ForAccountItems(..)))
    | step.Answer(FromStore(store.ForTaxiNodes(..)))
    | step.Answer(FromStore(store.ForTradeskills(..)))
    | step.Answer(FromStore(store.ForTalents(..)))
    | step.Answer(FromStore(store.ForGridCraft(..)))
    | step.Answer(FromStore(store.ForAchievements(..)))
    | step.Answer(FromStore(store.ForPathMissions(..)))
    | step.Answer(FromStore(store.ForTitles(..)))
    | step.Answer(FromStore(store.ForBind(..)))
    | step.Answer(FromStore(store.ForFriendships(..)))
    | step.Answer(FromStore(store.ForNeighbours(..)))
    | step.Answer(FromStore(store.ForMail(..)))
    | step.Answer(FromStore(store.ForMarket(..)))
    | step.Answer(FromStore(store.ForAuctionHouse(..)))
    | step.Answer(FromStore(store.ForSupport(..)))
    | step.Answer(FromStore(store.ForKeySets(..)))
    | step.Answer(FromStore(store.ForOwnStatus(..)))
    | step.Answer(FromStore(store.ForAccountFriends(..)))
    | step.Answer(FromStore(store.ForChat(..)))
    | step.Answer(FromStore(store.ForInfo(..)))
    | step.Answer(FromStore(store.ForResidence(..)))
    | step.Answer(FromStore(store.ForHomes(..)))
    | step.Answer(FromStore(store.ForDecor(..)))
    | step.Answer(FromStore(store.ForGuilds(..)))
    | step.Answer(FromHandOff(..))
    | step.Answer(FromSessions(..))
    | step.Answer(FromGame(FromPresence(..)))
    | step.Answer(FromGame(FromFriends(..)))
    | step.Answer(FromGame(FromTrades(..)))
    | step.Answer(FromGame(exchange.FromGuilds(..)))
    | step.NotRunning
    | step.NoAnswerInTime
    | step.EndedBeforeAnswer
    | step.StoppedWaiting ->
      entry_not_answered(session:, now:, entry:, outcome:)
  }
}

/// What the unit of a join starts from beside the character: the connection's play, the counters
/// its last unit left, and the connection's seed, from which the unit derives its stream for
/// its stay, the count of the connection's unit starts (genesis_prime/unit/state `stream_label`).
fn origin_of(session session: Session, now now: Now) -> world_entry.Origin {
  world_entry.Origin(
    play: session.plays,
    move_seq: session.carried.move_seq,
    report_seq: session.carried.report_seq,
    unrelayed_logged: session.carried.unrelayed_logged,
    sprint_setting: session.carried.sprint_setting,
    charges: session.carried.charges,
    camping: session.carried.camping,
    seed: client_connection.seed(session.link),
    stay: session.starts,
    ordinal: client_connection.ordinal(session.link),
    stamp: now,
  )
}

/// What world entry made of the store's answer, or of the answer about the saved copy,
/// carried out: the join goes on, or the play is refused.
fn entry_taken_on(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  from from: EntryFrom,
  loaded loaded: Result(world_entry.Loaded, Nil),
) -> exchange.Handled(Session) {
  case loaded {
    Ok(world_entry.Join(state:, effects:))
    | Ok(world_entry.Fill(state:, effects:)) ->
      connection_entry.entering_world(
        session:,
        now:,
        holder:,
        entry: state,
        from:,
        effects:,
        written: [],
      )
    Ok(world_entry.Refused(character_id:, warning:)) ->
      refused(session:, character_id:, warning:)
    Ok(world_entry.Fault(text:)) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogError,
        text:,
      )
    Error(Nil) -> entry_unasked(session, now)
  }
}

/// The outcome of the ask about the saved copy of a dungeon: only the map's word that it is in
/// use takes the character back into it. A server that is stopping goes on with nothing.
fn saved_copy_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entry entry: world_entry.State,
  from from: EntryFrom,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  case outcome {
    step.StoppedWaiting -> connection_state.stopped(session, now)
    step.Answer(_)
    | step.NotRunning
    | step.NoAnswerInTime
    | step.EndedBeforeAnswer -> {
      let in_use =
        outcome
        == step.Answer(FromGame(FromMap(map_message.CopyUse(in_use: True))))
      world_entry.copy_answered(entry, in_use:)
      |> entry_taken_on(session:, now:, holder:, from:, loaded: _)
    }
  }
}

/// The outcome of the ask of the home a saved place names: an ask with no answer sends the
/// player where a home that is gone does. A server that is stopping goes on with nothing.
fn saved_home_answered(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  entry entry: world_entry.State,
  from from: EntryFrom,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  let answered = fn(answer) {
    world_entry.home_answered(
      entry,
      answer:,
      bind_places: session.settings.bind_places,
    )
    |> entry_taken_on(session:, now:, holder:, from:, loaded: _)
  }
  case outcome {
    step.StoppedWaiting -> connection_state.stopped(session, now)
    step.Answer(FromStore(store.ForHomes(answer))) ->
      answered(option.Some(answer))
    step.Answer(_)
    | step.NotRunning
    | step.NoAnswerInTime
    | step.EndedBeforeAnswer -> answered(option.None)
  }
}

/// An outcome of world entry's ask that is none of its own answers: the ask table says what
/// it is (genesis_prime/character/character_ask `Loading` and `Joining`, by the ask that is out).
fn entry_not_answered(
  session session: Session,
  now now: Now,
  entry entry: world_entry.State,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  let kind = case world_entry.awaiting(entry) {
    world_entry.AwaitingStore -> character_ask.Loading
    world_entry.AwaitingMap -> character_ask.Joining
    world_entry.AwaitingCopy ->
      panic as "the saved copy's answer is read before any other"
    world_entry.AwaitingHome ->
      panic as "the saved home's answer is read before any other"
  }
  case
    character_ask.next(
      kind:,
      outcome: connection_character.ask_outcome(outcome:),
    )
  {
    character_ask.Unanswered(text:) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: LogWarning,
        text:,
      )
    character_ask.NotAsked(text:) ->
      connection_state.told(
        session:,
        now:,
        reason: LostUserServer,
        level: step.LogError,
        text:,
      )
    character_ask.Stopped -> connection_state.stopped(session, now)
    character_ask.ReadStore(..)
    | character_ask.ReadWorld(..)
    | character_ask.ReadMap(..)
    | character_ask.ReadTrades(..)
    | character_ask.ReadBank(..)
    | character_ask.ReadGuildItems(..)
    | character_ask.ReadGuildRepair(..)
    | character_ask.NoMapHolds
    | character_ask.NotAnswered(..)
    | character_ask.MailUnlisted(..)
    | character_ask.AccountFriendsUnlisted(..)
    | character_ask.OwedAgain(..)
    | character_ask.MarketUnanswered(..)
    | character_ask.AuctionUnanswered(..)
    | character_ask.SaveUnanswered(..)
    | character_ask.ExpiryUnanswered(..)
    | character_ask.Lost(..) ->
      panic as "world entry's ask has no other ending in the table"
  }
}

/// The save of a character whose map refused its join ended: character select follows, whatever
/// the answer is, with a warning when the save got none, for it is asked once. A server that is
/// stopping goes on with nothing.
pub fn refused_save_answered(
  session session: Session,
  now now: Now,
  outcome outcome: Outcome(Answer),
) -> exchange.Handled(Session) {
  let unsaved = fn(saved, outcome) {
    in_character_select(session:, written: [
      connection_state.log(
        session:,
        level: LogWarning,
        text: character_ask.unsaved_line(
          saved:,
          reason: save_retry.reason(outcome:),
        ),
      ),
    ])
  }
  case outcome {
    step.StoppedWaiting -> connection_state.stopped(session, now)
    step.Answer(FromStore(store.ForMove(answer))) ->
      in_character_select(
        session:,
        written: list.map(character_ask.saved(answer:), fn(line) {
          case line {
            character_ask.Fault(text:) ->
              connection_state.log(session:, level: step.LogError, text:)
            character_ask.Note(text:) ->
              connection_state.log(session:, level: step.LogInfo, text:)
          }
        }),
      )
    step.Answer(_) -> unsaved(character_ask.NotSaved, save_retry.Unavailable)
    step.NotRunning -> unsaved(character_ask.NotSaved, save_retry.NotRunning)
    step.EndedBeforeAnswer ->
      unsaved(character_ask.MaybeSaved, save_retry.EndedBeforeAnswer)
    step.NoAnswerInTime ->
      unsaved(character_ask.MaybeSaved, save_retry.NoAnswerInTime)
  }
}

/// The player is in no map any more (the camp's leave, or a refused join at the
/// Holocrypt): after the effects `written`, 0x0594 puts the client in character
/// select, which the link starts anew (`ToSelect`).
fn in_character_select(
  session session: Session,
  written written: List(Effect(ConnectionEffect(Request))),
) -> exchange.Handled(Session) {
  Continue(
    Session(
      ..session,
      status: NotPlaying,
      paused: False,
      to_link: list.append(session.to_link, [
        link_message.ToSelect(frames: [character_frame.leave_world_frame()]),
      ]),
    ),
    written,
  )
}

/// An answer that is none world entry asked for: a bug, so the client is told
/// the server failed.
fn entry_unasked(session: Session, now: Now) -> exchange.Handled(Session) {
  connection_state.told(
    session:,
    now:,
    reason: LostUserServer,
    level: step.LogError,
    text: "the answer is none world entry asked for",
  )
}

/// The play world entry refused: the link takes the refusal, warns, sends 0x0162
/// and asks for the list again.
fn refused(
  session session: Session,
  character_id character_id: Int,
  warning warning: String,
) -> exchange.Handled(Session) {
  Continue(
    Session(
      ..session,
      status: NotPlaying,
      paused: False,
      to_link: list.append(session.to_link, [
        link_message.Refused(character_id:, warning:),
      ]),
    ),
    [],
  )
}

/// The player is in the world: its unit is the map's answer and the character begins it, the
/// chat burst and the system line `told` are the character's frames, which the link holds until
/// the unit's burst has been written, the unit is watched and the player's place is saved every
/// `place_save.save_period_ms`.
fn in_the_world(
  session session: Session,
  now now: Now,
  holder holder: Holder,
  character character: character.State,
  start start: unit_start.UnitStart,
  placement placement: unit_start.Placement,
  block block: List(Frame),
  warnings warnings: List(String),
  told told: Option(String),
) -> exchange.Handled(Session) {
  let unit = unit_handle.started(placement:, character: character.address)
  let #(updated, burst) =
    chat.entered_world(
      chat: character.chat,
      world_zone_id: start_place.world_zone_id(
        start_place.within_the_worlds_box(start.place),
      ),
      top_zones: top_zone.top_zones(session.settings.tables),
    )
  let character = character.State(..character, chat: updated)
  let #(character, attached) = character_rule.attached(state: character)
  let #(burst_frames, burst_effects) = chat_frames(burst)
  let frames = case told {
    option.Some(text) ->
      list.append(burst_frames, [chat.system_line_frame(text:)])
    option.None -> burst_frames
  }
  // The unit is watched before it is told to begin, so its end is seen whenever it comes. The
  // unit begins: its burst, then what the barrier held for the unit that left, then the
  // character's own frames (the chat burst, the system line), which the link holds until the
  // unit's `Entered`. A play entry has just told the client the latest reset, so nothing is
  // due; a rejoin after the Holocrypt holds the log it left with, and a reset that passed
  // during the transfer is sent now (the reset timer was cancelled on the way out).
  connection_effects.carry_out(
    session: Session(..session, status: InWorld(holder:, character:, unit:)),
    now:,
    effects: [WatchesUnit(address: placement.address)],
    written: [],
  )
  |> then_character(now:, outs: [
    character_out.ToLink(link_message.UnitNamed(unit: placement.address)),
    character_out.ToUnit(unit_message.Begin(
      from: character.address,
      block:,
      quests: character.sent_quests,
    )),
    ..list.append(attached, case frames {
      [] -> []
      [_, ..] -> [character_out.ToLink(link_message.Frames(frames:))]
    })
  ])
  // Before any other step of the character, which would tell the row as a change.
  |> decided_by_character(now:, message: character_message.WhoEntered)
  |> decided_by_character(now:, message: character_message.FriendsEntered)
  |> then_carried(
    now:,
    decided: list.flatten([
      list.map(warnings, fn(text) { Warning(text:) }),
      [Chats(effects: burst_effects)],
      [StartsSaveTimer],
    ]),
  )
  |> reset_decided(now:)
  |> daily_login_decided(now:)
  |> then_carried(now:, decided: stay_timers_started(character:, now:))
  |> decided_by_character(
    now:,
    message: character_message.GroupEntered(
      own_realm: session.settings.realm_id,
      map: placement.map,
    ),
  )
  |> decided_by_character(
    now:,
    message: character_message.GuildEntered(
      own_realm: session.settings.realm_id,
    ),
  )
  |> decided_by_character(now:, message: character_message.ChannelsEntered)
  |> mail_entered_decided(now:)
}

/// The frames among the chat's effects of the entry burst, in order, and the effects that are
/// none, in order.
fn chat_frames(burst: List(chat.Effect)) -> #(List(Frame), List(chat.Effect)) {
  list.fold_right(burst, #([], []), fn(so_far, effect) {
    let #(frames, others) = so_far
    case effect {
      chat.Send(frame:) -> #([frame, ..frames], others)
      chat.Tell(..)
      | chat.TellSay(..)
      | chat.TellWatched(..)
      | chat.UnknownZone(..)
      | chat.Watch(..)
      | chat.Unwatch(..)
      | chat.JoinGroup(..)
      | chat.LeaveGroup(..)
      | chat.Unhandled(..)
      | chat.SaysToParty(..)
      | chat.SaysToGuild(..)
      | chat.SaysToCustom(..)
      | chat.RunCommand(..) -> #(frames, [effect, ..others])
    }
  })
}

/// What the character decided as it entered (`outs`: the unit's `Begin` and what its barrier
/// released), carried out after what `handled` wrote.
fn then_character(
  handled handled: exchange.Handled(Session),
  now now: Now,
  outs outs: List(character_out.Out),
) -> exchange.Handled(Session) {
  use session <- client_connection.then(handled)
  connection_character.entering(session:, now:, outs:)
}
