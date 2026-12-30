//// What the character's rule and its features decide, for the host to carry out: the outs of
//// a step, in order, and the deadline timers they move.

import genesis_prime/character/character_ask
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/chat/dev_command
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/group/group
import genesis_prime/character/guild/guild
import genesis_prime/character/residence/visit
import genesis_prime/character/trade/trade
import genesis_prime/character/who_list
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/step/step.{type ConnectionId, type LogLevel}
import genesis_prime/platform/store/store
import genesis_prime/platform/trades/trades_rule
import genesis_prime/platform/who_table
import genesis_prime/shared/deadline_timer.{type DeadlineTimer}
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import gleam/option.{type Option}

/// The deadline timers the character moves: each is one timer of the connection, moved by the
/// earliest moment its things run out.
pub type Deadline {
  /// The quests' deadlines.
  OfQuests
  /// The held items' expiry.
  OfItems
  /// The end of the earliest running rental.
  OfRentals
  /// The started challenge's time limit.
  OfChallenge
  /// The loot holder's corpses.
  OfLoot
  /// The next moment the mail changes by itself.
  OfMail
  /// The next moment one of the player's commodity orders runs out.
  OfMarket
  /// The next moment an item auction the player sells or leads runs out.
  OfAuction
  /// The read of the visited home, gathering its owner's changes (`visit`).
  OfVisit
  /// The wait of the held invite to be neighbours (`neighbour_invite.timeout_ms`).
  OfNeighbourInvite
  /// The time until the PvP flag goes off.
  OfPvpFlag
}

/// What one step decided, in order, for the host to carry out.
pub type Out {
  /// A message for the link.
  ToLink(message: link_message.Message)
  /// A message for the unit.
  ToUnit(message: unit_message.CharacterMessage)
  /// A log line; the host says whom it is about.
  Log(level: LogLevel, text: String)
  /// The host draws `count` values of the connection's random stream and answers `Drawn`: the
  /// turn-in's rewards need them.
  Draw(count: Int)
  /// The character's ask: the host waits for its answer and the character's next message is
  /// `Answered`. It ends the step: nothing follows it.
  Ask(request: store.Request, kind: character_ask.Kind)
  /// The save ended, with an answer or without one, and what follows it goes on
  /// (genesis_prime/character/character_ask `AfterSave`): the host carries on with the player, the
  /// leave or the camp. It ends the step.
  SaveDone(then: after_save.AfterSave)
  /// The connection ends with reason 8 and this error line, and the ask's pending work is
  /// discarded: nothing more is saved. It ends the step.
  Ends(level: LogLevel, text: String)
  /// The server began stopping, so the connection stops waiting. It ends the step.
  StopsWaiting
  /// The server began stopping while the periodic save was out: the player goes on in the world
  /// and takes no more of this step, and the stop that follows saves. It ends the step.
  WaitsForTheStop
  /// The character's ask of the player's map (`Summon`, `Leave`): the host sends it to the map
  /// and incarnation of the unit and waits for the answer, which is the next message
  /// (`Answered`). It ends the step.
  AskMap(message: map_message.Message, kind: character_ask.Kind)
  /// The character's ask of the map `map`, whichever its run, which Maps never starts for it
  /// (`InUse`, `ResetCopy`). It ends the step.
  AskCopy(map: MapId, message: map_message.Message, kind: character_ask.Kind)
  /// The character's `Ready` for an attempt of its open trade: the host asks the trades service,
  /// with the moment it stops waiting, and the answer is the next message (`Answered`). It ends
  /// the step.
  AsksReady(
    connection: step.ConnectionId,
    invite: trades_rule.InviteRef,
    attempt: Int,
    trader: trades_rule.Trader,
  )
  /// The character's money move with its guild's bank: the host asks the guilds service, with
  /// the moment it stops waiting, and the answer is the next message (`Answered`). It ends the
  /// step.
  AsksGuildBank(
    connection: step.ConnectionId,
    guild: store.GuildId,
    amount: Int,
    held: Int,
    cap: Int,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
  )
  /// Asks the guilds service that the bank of `guild` pay the repair of `worn`, as
  /// `AsksGuildBank` asks a move of money.
  AsksGuildRepair(
    connection: step.ConnectionId,
    guild: store.GuildId,
    worn: List(store.DurabilityChange),
    cost: Int,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
  )
  /// An item move with the guild bank, asked of the guilds service with the player held.
  AsksGuildItem(
    connection: ConnectionId,
    guild: store.GuildId,
    move: store.BankItemMove,
    limits: store.BankItemLimits,
    account_id: store.AccountId,
    session_epoch: store.SessionEpoch,
  )
  /// `Ask` with no more time than to the monotonic time `by_ms`. It ends the step.
  AskBy(request: store.Request, kind: character_ask.Kind, by_ms: Int)
  /// The old unit has ended after a map change's leave: the host asks the map of `place`'s
  /// world to take the player there (`world_entry.rejoining`: the unit's own movement is the
  /// connection's) and waits for the answer in `Joining`. It ends the step.
  Joins(place: Place, health: Option(Int), told: Option(String))
  /// The character's timers (the save, the quest reset, the quest deadline, the item
  /// expiry, the loot holder and the challenge) are cancelled: the stay is ending (they are the character's, so the unit's `Leave`
  /// does not end them).
  CancelsStayTimers
  /// Start the timer that saves the player's place.
  StartsSaveTimer
  /// Start the timer that fires in `after_ms` milliseconds, when the place save that got no
  /// answer is asked again (`SaveRetry`). Always after a `CancelsSaveRetry`, since a timer id
  /// that is already running ends the connection.
  StartsSaveRetry(after_ms: Int)
  /// Cancel the save retry timer.
  CancelsSaveRetry
  /// Start the timer that fires at the next quest reset, in `after_ms`.
  StartsQuestResetTimer(after_ms: Int)
  /// The daily login timer starts, to fire in `after_ms` milliseconds: the next UTC midnight.
  StartsDailyLoginTimer(after_ms: Int)
  /// Start or cancel the deadline timer of `timer`: the quests' deadline, the earliest moment a
  /// held item runs out, or the earliest moment a drop's corpse runs out.
  MovesDeadline(timer: Deadline, move: DeadlineTimer)
  /// A tell, watch, group join or log of the chat that the host carries out as it does for the
  /// entry's and the camp's. Never a `Send` (a frame goes to the link), a `TellSay` (it goes to
  /// the unit as `Say`) or a `RunCommand` (it is `RunCommand` here).
  Chatted(effect: chat.Effect)
  /// The host asks the directory whether the character of `row`, which the client's 0x597 `asked`
  /// is about, is online (`AskPresence`: the who row as this character is shown it, then the
  /// registry's group of the row's folded name) and takes the answer as `Presence`: the 0x0599 is
  /// written then. It ends the step.
  Online(row: store.CharacterInfo, asked: CharacterInfoRequest)
  /// The host asks the directory whether the player `name` is online, by the registry's group
  /// alone, since a hidden player still gets invites, and takes the answer as `InvitedPresence`
  /// with `target`. It ends the step.
  LooksUpInvited(name: String, target: Int)
  /// Start the timer of the next round of the account friends' status, to fire in `after_ms`.
  StartsAccountRound(after_ms: Int)
  /// The host reads the who table's rows of `named` in its own process (`AskFriends`)
  /// and takes the answer as `FriendsRead` with `reading`. It ends the step.
  ReadFriends(named: who_table.Named, reading: friend_status.Reading)
  /// Start the timer of the next round of the friends' and neighbours' status, to fire in
  /// `after_ms`.
  StartsFriendRound(after_ms: Int)
  /// A watch, unwatch, tell or timer of the friend invites that the host carries out as it does
  /// for the chat's.
  Invited(effect: friend_invite.ShellEffect)
  /// A watch, tell or retry timer of the group feature that the host carries out.
  Grouped(effect: group.ShellEffect)
  /// A change of the group of a home's visitors, or a tell to it, that the host carries out.
  Visitors(effect: visit.VisitorsEffect)
  /// A watch, unwatch, tell, channel change or retry timer of the guild feature that the host
  /// carries out.
  Guilded(effect: guild.ShellEffect)
  /// A watch, unwatch, tell, group change or retry timer of the custom channels feature that
  /// the host carries out.
  Channelled(effect: custom_channels.ShellEffect)
  /// What the trade feature has the connection carry out.
  Traded(effect: trade.ShellEffect)
  /// A tell, table read or resend timer of the who list that the host carries out.
  Listed(effect: who_list.ShellEffect)
  /// A development command line the tables allow, to be run by the host after what came
  /// before it; always the last out of its step.
  RunCommand(command: dev_command.Command)
  /// A `!go` to `destination`, with the facts the unit read when it answered the probe the
  /// command made and the residence the character holds: the host runs the command's checks
  /// against them. Always the last out of its step.
  Goes(
    destination: dev_command.Destination,
    facts: unit_facts.Facts,
    residence: Option(store.HeldResidence),
  )
  /// Start the deadline of the pull numbered `request`: when it passes the host sends
  /// `ReportLate(request)`.
  StartsReportDeadline(request: Int)
  /// The pull numbered `request` was answered or superseded: its deadline is cancelled.
  CancelsReportDeadline(request: Int)
  /// The unit failed (`UnitFailed`): the connection ends as `end_for` does when `notice` is none
  /// and, with a notice, tells the client it first. The place and health saved are the unit's
  /// last report. It ends the step. A failure while an end's pull is out gives no `Fails`: that
  /// end has begun, so the report answers its pull.
  Fails(text: String, notice: Option(DisconnectReason))
  /// The connection ends with this error line and nothing written to the client: a message its
  /// own code never sends, or the server's own state broken. The player's place is saved as in
  /// the world. It ends the step.
  Breaks(text: String)
}
