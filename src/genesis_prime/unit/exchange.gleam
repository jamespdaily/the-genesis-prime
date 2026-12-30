//// What the game's connection rule asks the map beyond the platform's asks, what comes
//// back, and what other processes send it: the vocabulary of the game connection's rule
//// that the link, the character and the unit all write or read. The platform's half (what
//// every connection rule asks the store, the hand-off and the sessions, and what one step
//// decided) is `genesis_prime/platform/socket/exchange`; this module fills its `game` place
//// (`Request`, `Answer`, `Handled`). Types only (`code_rule/import_rule`, row
//// `MessageModule`).

import genesis_prime/character/message as character_message
import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/map/message as map_message
import genesis_prime/platform/account_session
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/socket/exchange
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/platform/who_index
import genesis_prime/platform/who_table.{type LookedUp}
import genesis_prime/shared/chat/chat_tell.{
  type Said as ChatSaid, type Tell as ChatTell,
}
import genesis_prime/shared/chat/who
import genesis_prime/shared/combat/kill_credit.{type Credit}
import genesis_prime/shared/combat/player_change.{type PlayerChange}
import genesis_prime/shared/combat/strike_tell.{
  type Answered, type Fight, type PlayerAnswered, type PlayerEvent,
  type PlayerStrike, type Pushed, type Tell,
}
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/friendship/friend_tell.{type Tell as FriendTell}
import genesis_prime/shared/group/group_tell.{type Tell as GroupTell}
import genesis_prime/shared/guild/guild_tell
import genesis_prime/shared/trade/trade_tell
import genesis_prime/shared/unit/move_stamp
import genesis_prime/shared/unit/unit_news.{type PeerNews}
import genesis_prime/unit/message.{type HostTold}
import gleam/option.{type Option}

/// What a connection rule asks, by the process asked: the platform's asks and the game's
/// (`GameAsk`).
pub type Request =
  exchange.Request(GameAsk)

/// What comes back from an ask, by the process asked.
pub type Answer =
  exchange.Answer(GameAnswer)

/// What taking one request or frame, or one answer, decided.
pub type Handled(session) =
  exchange.Handled(session, GameAsk)

/// What the game's connection rule asks beyond the store, the hand-off and the sessions.
pub type GameAsk {
  /// Ask the map, which Maps starts when it is not running
  /// (genesis_prime/map/registry).
  AskMap(map: MapId, message: map_message.Message)
  /// Ask the run of the map with this incarnation, which Maps never starts: a
  /// map that is not running, or runs as another incarnation, is not running
  /// for this ask (genesis_prime/map/registry).
  AskMapRun(map: MapId, incarnation: Int, message: map_message.Message)
  /// Ask the map when it is running, whichever its run; Maps never starts it for this.
  AskRunning(map: MapId, message: map_message.Message)
  /// Ask the registry whether a connection holds the folded character name
  /// (genesis_prime/platform/socket/registry `find_named`): the character's lookup of another
  /// character's online state. With `read_as`, the who table's row is read first as the asker is
  /// shown it, so that a player who hides from the asker reads offline
  /// (genesis_prime/character/friendship/friend_status `presence_online`). The directory answers
  /// it at once, with no process asked.
  AskPresence(folded_name: String, read_as: Option(ReadAs))
  /// Ask for the who table's rows of the characters or the accounts `named`
  /// (genesis_prime/platform/who_table `look_up`, `look_up_accounts`): the character's read of
  /// its friends' status. The directory answers it at once, in the asker's own process.
  AskFriends(asker: Int, named: who_table.Named)
  /// What a `Tell` effect sends the run of a map: one of the map's tells (genesis_prime/map/message
  /// `Told`), which holds no join, leave, summon or look, so no ask can be built from it. The map
  /// admits it by its own checks and relays it in the order the unit told it. Never asked: the
  /// directory answers an ask of it as no process running.
  TellMap(told: map_message.Told)
  /// What a `Tell` effect sends the connection of a player who sees this one
  /// (genesis_prime/platform/step/step `Unit`, the viewer's address): a chunk of this player's move,
  /// stamped with the generation of the relation, which the mover's copy of
  /// its viewers holds (genesis_prime/shared/unit/move_stamp). The only message of a player's
  /// move: no map carries one. Never asked, and never told to a map.
  TellMove(move: move_stamp.Move)
  /// What a `Tell` effect sends the connection of another player, or every
  /// connection of a zone channel, or the connection that holds a character's
  /// name (genesis_prime/platform/step/step `Connection`, `ZoneChannel`, `CharacterNamed`): a
  /// zone line or a whisper's reply (genesis_prime/shared/chat/chat_tell). Never asked,
  /// and never told to a map.
  TellChat(tell: ChatTell)
  /// What a `Tell` effect sends the connection of another player, or the connection that holds a
  /// character's name: a friend invite or a reply to one (genesis_prime/shared/friendship/friend_tell).
  /// Never asked, and never told to a map.
  TellFriend(tell: FriendTell)
  /// What a `Tell` effect sends the who index (genesis_prime/platform/step/step `WhoIndex`): the
  /// connection's player entered the world or left it. Never asked.
  TellWhoIndex(message: who_index.Message(who.WhoPlayer))
  /// What a `Tell` effect sends the who table (genesis_prime/platform/step/step `WhoTable`): the
  /// connection reads the players a /who `request` of the row `asker` may match, those that meet
  /// the conditions of one of the groups, in its own process, and takes them as `SentByWho`.
  /// Never asked.
  ReadWho(
    asker: who.WhoPlayer,
    request: WhoRequest,
    conditions: List(List(who_index.Condition)),
  )
  /// What a `Tell` effect sends the groups service (genesis_prime/platform/step/step `Groups`).
  /// Never asked.
  TellGroups(message: groups_rule.Message)
  /// What a `Tell` effect sends the guilds service (genesis_prime/platform/step/step `Guilds`).
  /// Never asked.
  TellGuilds(message: guilds_rule.Message)
  /// What a `Tell` effect sends the trades service (genesis_prime/platform/step/step `Trades`).
  /// Never asked.
  TellTrades(message: trades_rule.Message)
  /// Asks the trades service what it answers (`Ready`), never told to a map.
  ///
  /// Not a re-wrap: a tell to the service waits for nothing, while this one is asked, and the
  /// connection takes no other input until it is answered.
  AskTrades(message: trades_rule.Message)
  /// Asks the guilds service what it answers (`BankMoney`), never told to a map.
  ///
  /// Not a re-wrap: a tell to the service waits for nothing, while this one is asked, and the
  /// connection takes no other input until it is answered.
  AskGuilds(message: guilds_rule.Message)
  /// What a `Tell` effect sends the unit of another player about a trade
  /// (genesis_prime/shared/trade/trade_tell); the unit hands it to its connection with the facts
  /// of the player. Never asked, and never told to a map.
  TellTrader(tell: trade_tell.Tell)
  /// What a `Tell` effect sends the connection of another player, or the connection that holds a
  /// character's name, about an invite or a join request (genesis_prime/shared/group/group_tell).
  /// Never asked, and never told to a map.
  TellGroupPeer(tell: GroupTell)
  /// What a `Tell` effect sends the connection of another player, or the connection that holds a
  /// character's name, about a guild invite (genesis_prime/shared/guild/guild_tell). Never
  /// asked, and never told to a map.
  TellGuildPeer(tell: guild_tell.Tell)
  /// What a `Tell` effect sends the channels service (genesis_prime/platform/step/step
  /// `Channels`).
  TellChannels(message: channels_rule.Message)
  /// What a `Tell` effect sends the unit of the connection's own player, which is a process
  /// of its own: the link's, the character's or the decoded client message it takes
  /// (genesis_prime/unit/message `HostTold`), with the time `stamp` of the input the rule was
  /// taking, which the unit takes as the time of its own input. The shell counts it as a tell to
  /// a peer of the player (genesis_prime/platform/socket/script `dispatched`). Never asked.
  TellUnit(unit: UnitAddress, told: HostTold, stamp: Now)
}

/// What a player's connection lands on the connection of another player, or answers it,
/// as the map relays it (`Landed`) and the connection takes it as `SentByPlayer`.
pub type PlayerTell {
  /// The heal rows the caster's cast applies to the told player's life
  /// (genesis_prime/unit/life/landing); the strike holds the caster's stay.
  Strike(strike: PlayerStrike)
  /// The change the caster's cast holds on the told player, or the end of it
  /// (genesis_prime/unit/life/landing); the change holds the caster's stay.
  /// No answer comes back.
  Change(change: PlayerChange)
  /// The answer to a `Strike` that the told player's connection took: the told stay
  /// is the caster's, which the strike named, and the strike rule takes the answer
  /// into the round it belongs to (genesis_prime/unit/spell/strike).
  Answer(answered: PlayerAnswered)
  /// A blow of the duel opponent's cast on the told player
  /// (genesis_prime/unit/life/life `struck`).
  /// Not a re-wrap: the delivered route's own form of `Landing.FoeStrike`, which the
  /// connection takes out of the map's message, as `Strike` is of `Landing.HealStrike`.
  FoeStrike(tell: Tell)
  /// The duel opponent's answer to a blow, which the strike rule takes into its round.
  /// Not a re-wrap: the delivered route's own form of `Landing.FoeAnswer`, as `Answer` is
  /// of `Landing.HealAnswer`; a creature's answer of the same fields (`SentByTarget`) is
  /// filed in a creature's place of the round.
  FoeAnswer(answered: Answered)
  /// The events of a blow on the told player's ally that the told player's own Proc rows on
  /// that ally wait for, which the ally's connection tells the caster
  /// (genesis_prime/unit/life/landing `events_told`): the caster raises them as events
  /// of that ally and fires the rows it holds on it (genesis_prime/unit/spell/casting
  /// `ally_event_taken`). Never asked, so no answer comes back.
  Event(event: PlayerEvent)
}

/// Who asks about whom, for a presence lookup that reads the who table's row first: the row of
/// the character `target` as the character `asker` is shown it.
pub type ReadAs {
  ReadAs(asker: Int, target: Int)
}

/// What comes back from an ask of the game's part, by the process asked.
pub type GameAnswer {
  FromMap(answer: map_message.Outgoing)
  /// The answer to an `AskPresence`: whether the asker is to see the player online now.
  FromPresence(online: Bool)
  /// The who table's answer to an `AskFriends`, or `Error(Nil)` when there was no table.
  FromFriends(found: Result(LookedUp(who.WhoPlayer), Nil))
  /// The trades service's answer to an `AskTrades`.
  ///
  /// Not a re-wrap: it ends the connection's ask, while what the service tells on its own
  /// (`SentByTrades`) may arrive with no ask open.
  FromTrades(delivery: trades_rule.Delivery)
  /// The guilds service's answer to an `AskGuilds`; what it tells on its own is
  /// `SentByGuilds`.
  FromGuilds(delivery: guilds_rule.Delivery)
}

/// What another process sends a connection rule, by the process that sent
/// it. Only the game rule is sent anything; the login's rules take `Nil`.
pub type Message {
  SentBySessions(message: account_session.Outgoing)
  /// What the player's unit sent the link, at the time `stamp` of the input the unit was taking
  /// (genesis_prime/unit/mail `ToLink`): the connection takes it only while the unit is the one
  /// it holds, and drops it otherwise.
  SentToLink(stamp: Now, mail: LinkMail)
  /// What the player's unit `from` sent the character, in its place among its writes
  /// (genesis_prime/unit/mail `ToCharacter`): taken only from the unit the connection holds.
  SentToCharacter(
    stamp: Now,
    from: UnitAddress,
    message: character_message.Message,
  )
  /// What the connection of another player sent it without waiting: a chat line
  /// or a whisper's reply, written while this player is in the world
  /// (genesis_prime/character/chat/chat).
  SentByChat(tell: ChatTell)
  /// What the connection of another player sent it without waiting: a friend invite, or a reply
  /// to the invite this player sent (genesis_prime/shared/friendship/friend_tell).
  SentByFriend(tell: FriendTell)
  /// What the groups service tells this connection's player.
  SentByGroups(addressed: groups_rule.Addressed)
  /// What the guilds service tells this connection's player.
  SentByGuilds(addressed: guilds_rule.Addressed)
  /// What the channels service sent the connection, or a custom channel's group all of its
  /// members (genesis_prime/platform/channels/channels_rule).
  SentByChannels(addressed: channels_rule.Addressed)
  /// What the connection of another player sent it without waiting: a guild invite, or a reply
  /// to the invite this player sent (genesis_prime/shared/guild/guild_tell).
  SentByGuildPeer(tell: guild_tell.Tell)
  /// What the trades service tells this connection's player.
  SentByTrades(delivery: trades_rule.Delivery)
  /// What another connection tells this one about an invite or a join request.
  SentByGroupPeer(tell: GroupTell)
  /// What the connection read from the who table for its /who `request` of the row `asker`
  /// (`ReadWho`), or `Error(Nil)` when there was no table.
  SentByWho(
    asker: who.WhoPlayer,
    request: WhoRequest,
    found: Result(List(who.WhoPlayer), Nil),
  )
}

/// What the link takes from a unit.
pub type LinkMail {
  /// The unit has written its burst and the client holds the player: the link attaches it and
  /// writes `frames` first, then what the character wrote before it.
  Entered(from: UnitAddress, frames: List(Frame))
  /// Frames the attached unit writes.
  Wrote(from: UnitAddress, frames: List(Frame))
  /// The unit has ended: the link holds the character's frames until the next unit enters.
  /// Not a re-wrap: five last messages of the character (`UnitEnded`, `MapEnded`, `MapLost`,
  /// `UnitFailed`, `UnitLost`) feed this one variant through `last_message.for_link`, so it is
  /// no copy of `UnitLost` alone.
  Gone(from: UnitAddress)
}

/// What another process sends a unit: the map's notices and relays, a viewer's move, another
/// player's tell and a creature's fight (genesis_prime/unit/mail `StaySent`).
pub type StaySent {
  /// What a map sends the connection of a player in it: who sees this
  /// connection's player (`SeenBy`, `UnseenBy`), and a unit whose owner ended
  /// (`Gone`). A map's answers (`Joined`, `Left`) come as an ask's outcome,
  /// never as this.
  SentByMap(notice: map_message.Notice)
  /// What the map relays to the connection of a player that sees a unit: news of the
  /// unit (genesis_prime/connection/connection).
  SentByPeer(news: PeerNews)
  /// What the connection of another player sends it of that player's move, stamped
  /// with the generation of the sight (genesis_prime/shared/unit/move_stamp).
  SentByMove(move: move_stamp.Move)
  /// What the map relays to the connection of a player that sees a speaker: a local chat
  /// line (`Said`) for this stay, written by the chat feature (genesis_prime/character/chat/chat).
  SentByLine(said: ChatSaid)
  /// What a creature that fights this connection's player sends it: that it
  /// threatens or releases the player, or its strike
  /// (genesis_prime/unit/life/player_life).
  SentByFoe(fight: Fight)
  /// What a creature this connection's player struck answers: the answer to a
  /// strike its caster told in this stay, which the strike rule takes into the
  /// round it belongs to (genesis_prime/unit/spell/strike).
  SentByTarget(answered: Answered)
  /// What the connection of another player tells this one: heal rows to apply or a
  /// change to hold or end (genesis_prime/unit/life/landing), or the answer to
  /// a strike this connection's player told in this stay (genesis_prime/unit/spell/strike),
  /// each taken by its own rule (`PlayerTell`).
  SentByPlayer(tell: PlayerTell)
  /// The credit for a kill this connection's player is owed, which the map sends to each such
  /// player whether or not it struck (genesis_prime/shared/combat/kill_share) and the character
  /// turns into quests, loot and experience (genesis_prime/character/event_step).
  SentByKill(credit: Credit)
  /// What a harvest node that this connection's player broke sends it, told in the stay of the
  /// strike that broke it, which the character turns into the node's items and experience
  /// (genesis_prime/character/tradeskill/gather).
  /// Not a re-wrap: it carries the stay the strike was told in, which the unit judges before the
  /// character is told; neither the map's payload nor the character's event is told in a stay.
  SentByGather(gathered: harvest_node.Gathered)
  /// What a creature's ledger tells this connection's player: casts of the player it replaced,
  /// whose nodes on the creature end (genesis_prime/unit/cast/cast `pushed_off`).
  SentByPushOff(pushed: Pushed)
  /// What the connection of another player tells this one about a trade, which the unit hands
  /// to its own connection with the facts of the player.
  SentByTrader(tell: trade_tell.Tell)
}
