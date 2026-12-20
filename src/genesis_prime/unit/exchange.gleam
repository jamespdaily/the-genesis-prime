//// What the game's connection rule asks the map beyond the platform's asks, what comes
//// back, and what other processes send it: the vocabulary of the game connection's rule
//// that the link, the character and the unit all write or read. The platform's half (what
//// every connection rule asks the store, the hand-off and the sessions, and what one step
//// decided) is `genesis_prime/platform/socket/exchange`; this module fills its `game` place
//// (`Request`, `Answer`, `Handled`). Types only (`code_rule/import_rule`, row
//// `MessageModule`).

import genesis_prime/character/message as character_message
import genesis_prime/data/table/id.{type PrerequisiteId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message.{type Inbound, type Landing} as map_message
import genesis_prime/platform/account_session
import genesis_prime/platform/address/generation.{type Generation}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/socket/exchange
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/chat/chat_tell.{
  type Said as ChatSaid, type Tell as ChatTell,
}
import genesis_prime/shared/combat/kill_credit.{type Credit}
import genesis_prime/shared/combat/player_change.{type PlayerChange}
import genesis_prime/shared/combat/strike_tell.{
  type Answered, type Fight, type PlayerAnswered, type PlayerEvent,
  type PlayerStrike,
}
import genesis_prime/shared/friendship/friend_tell.{type Tell as FriendTell}
import genesis_prime/shared/unit/move_stamp
import genesis_prime/shared/unit/unit_news.{type PeerNews}
import genesis_prime/unit/message.{type HostTold}
import gleam/set.{type Set}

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
  /// Ask the registry whether a connection holds the folded character name
  /// (genesis_prime/platform/socket/registry `find_named`): the character's lookup of another
  /// character's online state. The directory answers it at once, with no process asked.
  AskPresence(folded_name: String)
  /// What a `Tell` effect sends the run of a map: one of the map's tells (genesis_prime/map/message
  /// `Told`), which holds no join, leave, summon or look, so no ask can be built from it. The map
  /// admits it by its own checks and relays it in the order the unit told it. Never asked: the
  /// directory answers an ask of it as no process running.
  TellMap(told: map_message.Told)
  /// What a `Tell` effect sends the run of a map (genesis_prime/platform/step/step): that the
  /// player of the unit `unit` moved to `place`, the connection's move `seq`
  /// (genesis_prime/map/map `Moved`), for the map to decide who sees whom
  /// and whose ring the player stands in. A tell of a join or a leave cannot be
  /// built. It is never asked: the directory answers an ask of it as no process
  /// running.
  TellMoved(unit: UnitAddress, place: Place, seq: Int)
  /// What a `Tell` effect sends the run of a map: the player of `unit` is
  /// ready, its client's first 0xF2 of the stay (genesis_prime/map/map
  /// `Ready`) with the connection's move sequence number, so a creature may fight
  /// it. Never asked.
  TellReady(unit: UnitAddress, seq: Int)
  /// What a `Tell` effect sends the run of a map: the player of `unit` entered
  /// or left stealth, as its cast rule decided (genesis_prime/map/map
  /// `StealthChanged`), so a creature's ring holds only a player that is not
  /// stealthed. Told only on a change, once per change, after the player's own
  /// 0x8f5 and the viewers' news; never asked.
  TellStealthChanged(unit: UnitAddress, stealthed: Bool)
  /// What a `Tell` effect sends the run of a map: the player of `unit` died or
  /// woke where its body lies, as its life rule decided (genesis_prime/map/map
  /// `LifeChanged`), so the map keeps a dead player out of every creature's ring and
  /// tells the creatures it sees `PlayerDied`. Told only on a change, once per change,
  /// before the death's `StealthChanged` and after a waking's frames and news; never asked.
  TellLifeChanged(unit: UnitAddress, alive: Bool)
  /// What a `Tell` effect sends the run of a map: the visibility prerequisites that
  /// fail for the player of `unit` now, as its connection worked them out
  /// (genesis_prime/map/map `VisibilityChanged`, genesis_prime/shared/quest/visibility),
  /// so the map shows the player a unit with a prerequisite only while it does not
  /// fail. Told only when the set changed, once per change, after the step's own
  /// frames; never asked.
  TellVisibilityChanged(unit: UnitAddress, hidden: Set(PrerequisiteId))
  /// What a `Tell` effect sends the run of a map: a use of the unit `unit_id` by a
  /// player counted a unit new to an objective that counts each unit once
  /// (genesis_prime/map/map `Released`, genesis_prime/character/quest/objective
  /// `ReleaseUnit`), so the map takes the unit out of every player's sight
  /// until the release time has passed. Told once per such use, after the
  /// use's own frames; never asked.
  TellReleased(unit_id: Int)
  /// What a `Tell` effect sends the run of a map: the player of `unit` asks to sit in the chair
  /// `chair_unit_id` (genesis_prime/map/map `ClaimChair`). The map answers the unit with a
  /// `ChairClaimed` or a `ChairRefused` notice. Never asked.
  TellClaimChair(unit: UnitAddress, chair_unit_id: Int)
  /// What a `Tell` effect sends the run of a map: the player of `unit` leaves the chair
  /// `chair_unit_id` (genesis_prime/map/map `ReleaseChair`). Never asked.
  TellReleaseChair(unit: UnitAddress, chair_unit_id: Int)
  /// What a `Tell` effect sends the connection of a player who sees this one
  /// (genesis_prime/platform/step/step `Unit`, the viewer's address): a chunk of this player's move,
  /// stamped with the generation of the relation, which the mover's copy of
  /// its viewers holds (genesis_prime/shared/unit/move_stamp). The only message of a player's
  /// move: no map carries one. Never asked, and never told to a map.
  TellMove(move: move_stamp.Move)
  /// What a `Tell` effect sends the run of a map: news of the player's own unit, for the
  /// map to relay to each viewer whose relation relays (genesis_prime/map/map
  /// `PlayerBroadcast`), the player being the unit `unit`. Never asked.
  TellBroadcast(unit: UnitAddress, news: PeerNews)
  /// What a `Tell` effect sends the run of a map: the player's snapshot of the sight
  /// `generation` that `viewer` has of it, built when it took the map's `SeenBy` of that
  /// generation (genesis_prime/map/map `PlayerSnapshot`), for the map to relay when
  /// the pair awaits it. Never asked.
  TellSnapshot(
    unit: UnitAddress,
    viewer: UnitAddress,
    generation: Generation,
    burst: List(PeerNews),
  )
  /// What a `Tell` effect sends the run of a map: what the player's cast lands on the
  /// unit `to`, or its answer to one
  /// (genesis_prime/map/map `TellLanding`), for the map to admit by the kind's
  /// checks and deliver. Never asked.
  TellLanding(unit: UnitAddress, to: UnitAddress, landing: Landing)
  /// What a `Tell` effect sends the run of a map: a local chat line of the player, for
  /// the map to relay to each viewer whose relation relays (genesis_prime/map/map
  /// `Say`). Never asked.
  TellSay(unit: UnitAddress, said: ChatSaid)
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
  /// What a `Tell` effect sends the run of a map (genesis_prime/platform/step/step `Map`): the player
  /// of the unit `from` tells the creature `unit_id` of life `life`
  /// `payload`, a strike, a move, an answer or an effect of its casts
  /// (genesis_prime/map/map `TellCreature`), for the map to admit by the
  /// creature's state and the payload's kind and send the creature. Never asked.
  TellCreature(from: UnitAddress, unit_id: Int, life: Int, payload: Inbound)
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
  /// The events of a blow on the told player's ally that the told player's own Proc rows on
  /// that ally wait for, which the ally's connection tells the caster
  /// (genesis_prime/unit/life/landing `events_told`): the caster raises them as events
  /// of that ally and fires the rows it holds on it (genesis_prime/unit/spell/casting
  /// `ally_event_taken`). Never asked, so no answer comes back.
  Event(event: PlayerEvent)
}

/// What comes back from an ask of the game's part, by the process asked.
pub type GameAnswer {
  FromMap(answer: map_message.Outgoing)
  /// The registry's answer to an `AskPresence`: whether a connection holds the name now.
  FromPresence(online: Bool)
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
}

/// What the link takes from a unit.
pub type LinkMail {
  /// The unit has written its burst and the client holds the player: the link attaches it and
  /// writes `frames` first, then what the character wrote before it.
  Entered(from: UnitAddress, frames: List(Frame))
  /// Frames the attached unit writes.
  Wrote(from: UnitAddress, frames: List(Frame))
  /// The unit has ended: the link holds the character's frames until the next unit enters.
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
  /// What a creature that this connection's player killed with its blow sends it:
  /// the credit for the kill, told in the stay of the strike that killed it, which
  /// the experience rule turns into experience (genesis_prime/character/experience).
  SentByKill(credit: Credit)
}
