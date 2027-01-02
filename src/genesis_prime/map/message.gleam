//// What crosses between a map and the processes that talk to it: the map's inbox
//// (`Message`), what it answers and sends (`Outgoing`, `Notice`, `NotJoined`,
//// `NotSummoned`), and the payloads a creature and a player tell through it
//// (`Payload`, `Delivered`, `Inbound`, `Landing`). Types only: the map's rules and state
//// are in genesis_prime/map/map, and the checks the map makes of each payload's kind
//// in genesis_prime/map/relay (`code_rule/import_rule`, row `MessageModule`, holds the module to types).
////
//// ```
//// connection, creature ─ Message ─▶ map ─ Outgoing ─▶ connection, creature
////                                    (Noticed, Relayed(Delivered) to a player;
////                                     ToldCreature(Inbound) to a creature)
//// ```

import genesis_prime/data/message/duel_end_reason.{type DuelEndReason}
import genesis_prime/data/message/duel_failure.{type DuelFailure}
import genesis_prime/data/message/soldier_event_mode.{type SoldierEventMode}
import genesis_prime/data/message/soldier_event_result.{type SoldierEventResult}
import genesis_prime/data/message/unit_create_player.{type UnitCreatePlayer}
import genesis_prime/data/message/unit_create_plug.{type UnitCreatePlug}
import genesis_prime/data/table/id.{
  type Creature2Id, type PathSoldierEventId, type Spell4Id,
}
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/generation.{type Generation}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/recording/writer.{type Writer}
import genesis_prime/platform/step/step.{
  type ConnectionId, type Now, type RingMember,
}
import genesis_prime/platform/store/store.{type Character}
import genesis_prime/shared/chat/chat_tell.{type Said as ChatSaid}
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/kill_credit.{type Credit}
import genesis_prime/shared/combat/kill_share.{type Hit}
import genesis_prime/shared/combat/player_change.{type PlayerChange}
import genesis_prime/shared/combat/strike_tell.{
  type Answered, type Fight, type PlayerAnswered, type PlayerEvent,
  type PlayerStrike, type Pushed, type Tell as StrikeTell,
}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/player/map_answer.{type Answer, type PlotChange}
import genesis_prime/shared/public_event/news.{type News}
import genesis_prime/shared/quest/visibility.{type SightKey}
import genesis_prime/shared/spell/unit_state
import genesis_prime/shared/unit/unit_casts
import genesis_prime/shared/unit/unit_news.{type PeerNews}
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/start.{type UnitLaunch, type UnitStart}
import gleam/dict.{type Dict}
import gleam/option.{type Option}
import gleam/set.{type Set}

/// What a creature tells one player through the map.
pub type Payload {
  /// The answer to the player's strike on the creature.
  Struck(answered: Answered)
  /// The credit for a kill the player is owed (`KillShared`).
  KillCredit(credit: Credit)
  /// The player's blow broke a harvest node: its items and experience are owed.
  /// Not a re-wrap: a creature can tell only a payload of its map, and the character hears it
  /// only after the connection has judged the stay of the strike.
  Gathered(gathered: harvest_node.Gathered)
  /// The creature threatens, releases or strikes the player.
  Fight(told: Fight)
  /// The creature's ledger replaced casts of the player: their nodes on the creature are over
  /// (genesis_prime/shared/combat/strike_tell `Pushed`, whose table holds what a lost or late tell
  /// does).
  PushedOff(pushed: Pushed)
}

/// What the map sends a player's connection for a creature: the creature's news,
/// which it relays through a relation, or a payload the creature told.
pub type Delivered {
  /// News of the creature's unit, from a snapshot's burst or a broadcast, for a
  /// viewer whose relation the map holds as relaying.
  News(news: PeerNews)
  /// A payload the creature told the player.
  Tell(payload: Payload)
  /// What another player's cast landed on the player, or the answer to what the player
  /// did to it, which the map admitted by its kind (`landing_kind_of`).
  Landed(landing: Landing)
  /// A local chat line (Say, Yell or Emote) of a player the told player sees, for a
  /// viewer whose relation relays.
  Said(said: ChatSaid)
}

/// How the creature of a `Despawn` ends.
pub type UnitEnd {
  /// It leaves the field with no death (a DespawnUnit effect).
  Leaves
  /// It dies by the press of the player whose unit is `unit_id`, in the group `group_id`
  /// (0 for none) as the press's cast went.
  Dies(unit_id: Int, group_id: Int)
}

/// What a player's connection tells one running creature through the map. No payload
/// names its sender's address but `Strike`, whose `from` the map checks against the relay's:
/// the map names the sender to the creature (`ToldCreature`).
pub type Inbound {
  /// The strike of a cast's go, which the creature's owner process decides
  /// (genesis_prime/shared/combat/strike_tell).
  Strike(tell: StrikeTell)
  /// The player stands at `place`, its move `seq`, with its race's hit radius, for a
  /// creature that holds it on its threat list.
  TargetMoved(place: Place, seq: Int, hit_radius: Float)
  /// The player's answer to the creature's strike on it.
  StrikeAnswered(answered: Answered, spell4_id: Spell4Id)
  /// A property modifier of the player's spell starts on the creature.
  ModifierStarts(
    source: unit_properties.Source,
    modifier: unit_properties.Modifier,
  )
  /// The property modifier of `source` ends on the creature.
  ModifierEnds(source: unit_properties.Source)
  /// A ForcedMove effect of the player's cast throws the creature.
  Thrown(throw: forced_move.Throw)
  /// An effect of the player's cast ends the creature `delay_ms` after `went_at_ms`, the
  /// monotonic time of the go, as `end` says.
  Despawn(delay_ms: Int, went_at_ms: Int, end: UnitEnd)
  /// The UnitStateSet rows of the player's cast hold their states on the creature, each
  /// from `went_at_ms`, the monotonic time of the go, plus its delay.
  UnitStates(rows: List(unit_state.Row), went_at_ms: Int)
  /// The player's cast holds `view` on the creature: its one target, the whole of it.
  CastViewSet(view: unit_casts.CastView)
  /// The player's cast `cast_id` holds nothing on the creature any more.
  CastViewEnds(cast_id: Int)
  /// The player's cast `cast_id` no longer holds a node on the creature that holds the
  /// states the cast landed, so each of those states ends.
  ControlsEnd(cast_id: Int)
}

/// What one player's connection tells another's through the map: what a cast lands on
/// the other player, or the other's answer to it. Each kind is admitted by the map
/// with the checks of `landing_kind_of`, and delivered to the told unit's address.
pub type Landing {
  /// The heal rows of the caster's cast, for the told player's life.
  HealStrike(strike: PlayerStrike)
  /// The told player's answer to a heal strike, for the caster's round.
  HealAnswer(answered: PlayerAnswered)
  /// A change the caster's cast puts on the told player.
  ChangeStart(change: PlayerChange)
  /// The end of a change the caster's cast put on the told player.
  ChangeEnd(change: PlayerChange)
  /// The caster's go has told the told player each of its changes.
  CastWent(change: PlayerChange)
  /// The events of a blow on the told player that the caster's Proc rows on it wait for.
  AllyEvent(event: PlayerEvent)
  /// A blow of the sender's cast on the told player, its duel opponent.
  /// Not a re-wrap: `Inbound.Strike` carries the same tell to a creature, which any player
  /// may strike, while the map passes this one only between the two of a started duel.
  FoeStrike(tell: StrikeTell)
  /// The told player's answer to a blow, for the striker's round.
  /// Not a re-wrap: a creature's answer (`Inbound.StrikeAnswered`) is filed in a
  /// creature's place of the round, while this one is a player's, filed in a player's.
  FoeAnswer(answered: Answered)
}

/// What a connection or a creature tells a map: each a tell, which the map answers no one.
/// It holds no subject, pid or function, so a sender that holds only a `Told` cannot send a join,
/// a leave, a summon or a look (`Message`).
pub type Told {
  /// The player of the unit `unit` now stands at `place`. A tell: the map answers no
  /// one, so a connection's rule goes on at once (8 moves a second per player).
  /// The map decides sight from it and sends no move: the connection sends its
  /// own player's moves to the players who see it. Taken only from a connection
  /// that is in the map. `seq` is the connection's move sequence number, which
  /// grows by one with each accepted 0x637, and which the map passes on with the
  /// place to a creature whose ring the player enters.
  Moved(unit: UnitAddress, place: Place, seq: Int)
  /// The connection's player is ready: its client sent the stay's first 0xF2
  /// (`opcode.0xf2`), so a creature may fight it. `seq` is the connection's move
  /// sequence number then, which counts for the connection's life: a player that
  /// entered again and has not moved is told to creatures with it, not with an
  /// earlier stay's lower one. A tell.
  Ready(unit: UnitAddress, seq: Int)
  /// The connection's player entered stealth (`stealthed` True) or left it, as its
  /// cast rule decided (genesis_prime/unit/cast/cast `StealthChanged`). A tell. A
  /// stealthed player stands in no creature's ring, so no creature is told
  /// `Approached` for it, and one that held it in its ring is told `Withdrew`
  /// (a server choice: the client holds no rule, `UnitProperty2.stealth_detection`).
  /// Taken only from a connection that is in the map.
  StealthChanged(unit: UnitAddress, stealthed: Bool)
  /// The connection's player died (`alive` False) or woke where its body lies
  /// (`alive` True), as its life rule decided (genesis_prime/unit/life/player_life). A
  /// tell. A dead player stands in no creature's ring, and each creature it sees is
  /// told `PlayerDied` (a server choice: the client holds no creature rule). A player
  /// that wakes inside a ring is told to its creatures as `Approached`. Taken only
  /// from a connection that is in the map.
  LifeChanged(unit: UnitAddress, alive: Bool)
  /// The unit's player is in the group `group_id`, 0 for none. Taken only from a unit that is
  /// in the map.
  GroupChanged(unit: UnitAddress, group_id: Int)
  /// The visibility prerequisites that fail for the connection's player are now
  /// `hidden`, as its connection's end-of-step check found
  /// (genesis_prime/shared/quest/visibility `hidden`). A tell, sent only when the set
  /// changed. The map shows the player each unit whose prerequisite left the set
  /// and hides each unit whose prerequisite entered it, within the player's sight:
  /// a shown static object is `ObjectsSeen`, a hidden one `ObjectsUnseen`; a shown
  /// creature's spawn is seen as when it first comes in sight (`Seen`, and a
  /// creature is started for it if none lives), a hidden one is `Unseen` and its
  /// ring `Withdrew`, as when the player leaves its sight; a unit out of sight is
  /// sent nothing. Taken only from a connection that is in the map, and a set equal
  /// to the one held changes nothing.
  VisibilityChanged(unit: UnitAddress, hidden: Set(SightKey))
  /// A creature's answer to the map's `Seen`: the picture the creature `unit_id` of
  /// life `life` builds for the player of the unit `by` from its state when it took
  /// the `Seen` of `generation`, `burst` in the order the player's connection writes it
  /// (empty for a creature that is not shown). A tell, from a creature. The map relays
  /// the burst when the pair holds that generation and awaits its snapshot, and drops it
  /// otherwise (`snapshot_taken`).
  Snapshot(
    unit_id: Int,
    life: Int,
    by: UnitAddress,
    generation: Generation,
    burst: List(PeerNews),
  )
  /// The creature of `credit.unit_id` and life `life` was killed: the players that hit it, in
  /// the order of each one's first blow, whether it fights, and its credit. A tell, from a
  /// creature. The map picks the players the kill is owed to
  /// (genesis_prime/shared/combat/kill_share) and sends each its `KillCredit`.
  KillShared(life: Int, credit: Credit, hits: List(Hit), fights: Bool)
  /// News of the creature `unit_id` of life `life` for every player that holds a
  /// relation with it in the state of relaying. A tell, from a creature. The map relays
  /// it to each such player, in the order of their addresses, and to no player awaiting its snapshot
  /// (`broadcast`).
  Broadcast(unit_id: Int, life: Int, news: PeerNews)
  /// A tell of the creature `unit_id` of life `life` to the player of the unit `to`: an
  /// answer, a credit or a fight tell (`relay`). A tell, from a creature. The map admits
  /// it by the creature's state, the payload's kind and whether `to` is a unit of this run
  /// (one that left or ended is not: the tell is dropped), and sends it as `Relayed` to
  /// `Unit(to)` (`relayed`).
  Relay(unit_id: Int, life: Int, to: UnitAddress, payload: Payload)
  /// The brought unit `unit_id` of life `life` answers the blow of the creature `to_unit_id`
  /// of life `to_life`, whose attack cast `spell4_id` (genesis_prime/map/soldier_event). A
  /// tell, from a creature. The map sends that creature `ToldCreature` with the answer when
  /// the two are of one Soldier event's run, and drops it otherwise (`blow_answered`).
  AnswerCreature(
    unit_id: Int,
    life: Int,
    to_unit_id: Int,
    to_life: Int,
    spell4_id: Spell4Id,
    answered: Answered,
  )
  /// The creature `unit_id` of life `life` lay dead or despawned until its corpse timer
  /// and stops now. A tell, from a creature. A live spawn of that unit and life becomes
  /// `Respawning`; when the creature has ended the map starts its next life
  /// (`expired`).
  Expired(unit_id: Int, life: Int)
  /// A blow killed the creature `unit_id` of life `life`: a despawn is no kill. A tell, from
  /// a creature, sent as the first effect of the kill, so it is queued before the creature's
  /// end is seen. A dungeon copy keeps the spawn killed (genesis_prime/map/dungeon_copy) and a
  /// stored creature an event's record names is noted as down. `shared` says that a player
  /// hit the creature, so a `KillShared` of the same kill follows and the events take the
  /// kill from it; otherwise the public event that uses the unit is told it was slain
  /// (genesis_prime/map/public_event).
  Slain(unit_id: Int, life: Int, shared: Bool)
  /// A tell of the player of the unit `from` to the creature `unit_id` of life `life`: a
  /// strike, a move, an answer or an effect of its casts (`map_message.Inbound`). A tell,
  /// from a connection. The map admits it by the creature's state, the payload's kind and
  /// whether `from` is a unit of this run (only a `TargetMoved`, `ModifierStarts` or `CastViewSet`
  /// of a unit that ended is dropped; the other kinds are delivered), and
  /// sends the creature `ToldCreature` (`told_creature`).
  TellCreature(from: UnitAddress, unit_id: Int, life: Int, payload: Inbound)
  /// The owner's snapshot of the sight `generation` that the unit `viewer` has of the unit
  /// `by` (a snapshot from an address that is not a unit of this run is dropped): the
  /// picture the owner built when it took the
  /// map's `SeenBy` of that generation, `burst` in the order the viewer's connection
  /// writes it (the 0x262 first, then what its client needs of the unit's live casts and
  /// state). A tell, from a connection. The map relays the burst when the pair holds
  /// that generation and awaits its snapshot, and drops it otherwise
  /// (`player_snapshot_taken`).
  PlayerSnapshot(
    by: UnitAddress,
    viewer: UnitAddress,
    generation: Generation,
    burst: List(PeerNews),
  )
  /// News of the unit `from` (news from an address that is not a unit of this run is
  /// dropped), for every viewer whose relation with it
  /// relays. A tell, from a connection. The news names the
  /// unit it is about, and the map drops news that names another unit than the sender's;
  /// a move is no news (`unit_news.News` holds none), the mover tells its viewers
  /// itself. The map relays it to each relaying viewer in the order of their addresses
  /// (`player_broadcast`).
  PlayerBroadcast(from: UnitAddress, news: PeerNews)
  /// News of a bot of the unit `from`, for every viewer whose relation with the owner
  /// relays. A tell, from a connection. The news names the bot's unit, which the map takes
  /// only when its id is one of the owner's (genesis_prime/shared/unit/unit_id_range
  /// `bot_owner`). The map keeps the ids of the bots it was told appeared, until they are
  /// removed, so that each way an owner goes takes every bot from every viewer.
  OwnedNews(from: UnitAddress, news: PeerNews)
  /// What the unit `from` lands on the unit `to`, or answers it: a heal, a change, the end
  /// of one, a go's tell or an event. A tell, from a connection. The map admits it by the
  /// kind's checks (`relay.landing_kind_of`) and sends it as `Relayed(Landed(landing))` to
  /// `Unit(to)` (`landing_told`).
  TellLanding(from: UnitAddress, to: UnitAddress, landing: Landing)
  /// The player of the unit `from` finished a use of the stored unit at `spawn` in a copy
  /// of a dungeon or an expedition. A tell, from a connection, taken from any unit of this
  /// run of the map, also one that has just left, for the map's events
  /// (genesis_prime/map/public_event).
  UsedInCopy(from: UnitAddress, spawn: SpawnId)
  /// The player of the unit `from` asks the player its target names to a duel (0xEC).
  /// `target` is the unit id its client's target is, `None` for none, and the two combat
  /// flags are the unit's own and the one its picture holds of the target. A tell, from a
  /// connection (genesis_prime/map/duel).
  DuelAsked(
    from: UnitAddress,
    target: Option(Int),
    in_combat: Bool,
    target_in_combat: Bool,
  )
  /// The player of the unit `from` declines the challenge of the unit
  /// `challenger_unit_id` (0xE9). A tell, from a connection.
  DuelDeclined(from: UnitAddress, challenger_unit_id: Int)
  /// The player of the unit `from` accepts the challenge of the unit
  /// `challenger_unit_id` (0xE8). A tell, from a connection.
  DuelAccepted(from: UnitAddress, challenger_unit_id: Int)
  /// The player of the unit `from` gives up its duel (0xEA). A tell, from a connection.
  /// Not a re-wrap: the unit builds it from its client's request, and the character's
  /// `UnitLost` is the host's word that a unit stopped, so neither is built from the other.
  DuelForfeited(from: UnitAddress)
  /// The unit `from` was brought to 1 health by its duel opponent's blow: it lost the
  /// duel.
  /// Not a re-wrap: the unit builds it from its player's life, and the character's
  /// `UnitLost` is the host's word that a unit stopped, so neither is built from the other.
  DuelYielded(from: UnitAddress)
  /// The player of the unit `from` used the stored unit at `starter`, whose press starts the
  /// Soldier event `event_id`, with the event's goal open. A tell, from a connection
  /// (genesis_prime/map/soldier_event).
  SoldierPressed(
    from: UnitAddress,
    event_id: PathSoldierEventId,
    starter: SpawnId,
  )
  /// A tell of a player's character, which its unit passes on as the character built it
  /// (genesis_prime/unit/message `TellMap`): the map handles it by its kind (`character_told`).
  FromCharacter(told: CharacterTold)
}

/// What a player's character tells its map through its unit: the only tells a character may
/// make, so a character cannot send a tell that belongs to a unit or a creature (`Told`). The
/// character builds each with the address of its own unit (`character.State.unit`) and the unit
/// passes it on unchanged, so the address a tell names is the one the map issued for that
/// unit's join.
pub type CharacterTold {
  /// A player's use of the unit `unit_id` counted a unit new to an objective that counts
  /// each unit once (genesis_prime/character/quest/objective `ReleaseUnit`): the
  /// spawn of that unit, and each spawn standing at its x and z (`spawn.captives`),
  /// vanish for every player in the map and stand again after the release time
  /// (`GameNumbers.used_object_release_ms`): a creature under a new unit id, a
  /// static object under the one it had. A tell, with no answer. A unit with
  /// neither a live creature nor an unreleased static object in the map changes
  /// nothing (a second release of it, or a unit the map does not hold).
  Released(unit_id: Int)
  /// The player of the unit `unit` talked to the unit `unit_id`, which an open talk goal of
  /// a public event offers, or which starts a Soldier event by a talk
  /// (genesis_prime/character/interaction). A tell, with no answer, which the map's events
  /// count as a use (genesis_prime/map/public_event), also for a player that has just left,
  /// and which presses the Soldier event's starter.
  TalkedInCopy(unit: UnitAddress, unit_id: Int)
  /// A local chat line of the unit `from`, for every viewer whose relation relays. The map relays it as `Relayed(Said(said))` to `Unit(viewer)`, in the
  /// order of the viewers' addresses (`line_said`); a line from an address that is not a
  /// unit of this run is dropped, and one whose speaker names
  /// another unit than the sender's is dropped with an error line.
  Say(from: UnitAddress, said: ChatSaid)
  /// The player of the unit `unit` asks to sit in the chair that is the unit `chair_unit_id`
  /// of its picture. The map answers the unit with one `Noticed(ForCharacter(answer))`,
  /// `map_answer.ChairClaimed` when it records the claim and `map_answer.ChairRefused` when it
  /// refuses it (a click can reach the map after the player camped or the chair left its
  /// sight, which is refused at info level). Taken only from a connection that is in the map.
  /// It reaches the map after every `Moved` the same unit told before it.
  ClaimChair(unit: UnitAddress, chair_unit_id: Int)
  /// The player of the unit `unit` no longer sits in the chair `chair_unit_id`. A
  /// release from a unit that does not hold the claim changes nothing.
  ReleaseChair(unit: UnitAddress, chair_unit_id: Int)
  /// The player of the unit `unit` calls the creature `creature_id` to where they stand, for
  /// `lasts_ms` (a guild perk's summon, genesis_prime/character/guild): the map makes it a
  /// run-only spawn there and tells it to retire when the time is over. A tell, with no
  /// answer: a creature the map cannot make, or a unit that is not here, is logged.
  CallCreature(unit: UnitAddress, creature_id: Creature2Id, lasts_ms: Int)
  /// The player of the unit `unit` has a decor whose active prop stands: the map holds it as
  /// a static object with no process, under a run-only spawn id, shows it to the players who
  /// see it and answers `map_answer.PropStood` with its unit id. A prop it already holds for
  /// the decor is replaced.
  StandProp(unit: UnitAddress, prop: Prop)
  /// The prop of the decor `decor_id` of the unit's player is gone: the map takes it from the
  /// players who see it.
  RemoveProp(unit: UnitAddress, decor_id: Int)
  /// The plot of the unit's player now holds these plugs: the map takes the units of the plugs
  /// it held for the player (`ObjectsUnseen`) and then makes one for each of these
  /// (`PlugsStood`), since the client loads nothing for a socket that still holds a plug
  /// (`0x1403dc9f0.socket`).
  StandPlugs(unit: UnitAddress, plugs: List(static_object.Plug))
  /// The player of the unit `unit` saved a change of its home while on it: the map takes the
  /// units of the decor that is gone and of the doors of another house than the standing one,
  /// holds those ids until one is placed again, and passes the change to every other player as
  /// `map_answer.PlotChanged`.
  PlotChanged(unit: UnitAddress, change: PlotChange)
  /// What the player of the unit `unit` takes of duel requests, from now on: the map judges
  /// a challenge to it by them (genesis_prime/map/duel). A tell, with no answer.
  DuelTermsSet(unit: UnitAddress, terms: DuelTerms)
}

/// What decides whether a player is asked to a duel, beside what the map sees of it.
pub type DuelTerms {
  DuelTerms(
    /// The player turned duel requests off (0x170).
    ignores_all: Bool,
    /// The characters it ignores.
    ignored: Dict(Int, Nil),
    /// Its group holds characters of both factions.
    cross_faction_group: Bool,
  )
}

/// One decor's active prop as the character asks the map to stand it.
pub type Prop {
  Prop(
    decor_id: Int,
    /// HousingDecorInfo.creature2IdActiveProp of the decor.
    creature_id: Creature2Id,
    /// Where the client reported the prop to stand, and its facing.
    place: Place,
    /// The decor's model, which the unit claims (`opcode.0x262.simple`), `None` for a decor
    /// whose model is an invisible box.
    link: Option(WorldLink),
    stands_for: StandsFor,
  )
}

/// What a prop stands for, by which the map tells a second report of the same thing from a
/// report of a moved decor or of another house's door.
pub type StandsFor {
  /// A decor where the store holds it.
  StoredAt(placement: store.Placement)
  /// A door of the house of this plug, a HousingPlugItem id.
  DoorOf(plug_item_id: Int)
}

/// A world object a unit claims: its 64-bit id and its WorldSocket id.
pub type WorldLink {
  WorldLink(world_object_id: Int, world_socket_id: Int)
}

/// What a connection asks or tells a map: the four asks, each answered, and `Tells`.
pub type Message {
  /// Put the character in the map as the connection's player, placed at
  /// `place`, the bounded place the client is told, as one unit the map issues an address
  /// for (`Joined`). `joiner` is the connection that hosts the player: the map registers it
  /// as the member of the address's group (`step.Register`) and watches it. `alive` is False for a player that
  /// enters dead (its saved health is 0, genesis_prime/unit/life/player_life `entering`),
  /// True otherwise and for the Holocrypt's join. `hidden` is the visibility
  /// prerequisites of the world that fail for the player (genesis_prime/shared/quest/visibility
  /// `hidden_at_entry`): the map shows it no static object and no creature whose
  /// visibility prerequisite is in it, from the join on. An ask, answered `Joined`.
  Join(
    joiner: ConnectionId,
    character: Character,
    place: Place,
    alive: Bool,
    hidden: Set(SightKey),
    /// What the unit the map starts for the join is made from beside the map's own placement
    /// (genesis_prime/unit/start), and the accept ordinal of the joiner's connection, by which the
    /// unit finds its player's script. The unit's link is `joiner`.
    start: UnitStart,
    ordinal: Int,
    /// The time of the input of the connection's shell that asked, which the unit's start
    /// takes for its own (genesis_prime/unit/start `UnitLaunch`).
    stamp: Now,
    /// The writer of the joiner's recording, when its connection is recorded: the map copies it
    /// into the unit's launch, and the unit writes the inputs it takes through it. The
    /// connection's own join (`character/world_entry`) holds `None`; the connection's shell
    /// puts its writer in before the ask leaves (`platform/socket/shell`, `Settings.recorded`).
    writer: Option(Writer),
    /// The plugs of the joiner's plot, for which the map makes the units the answer holds
    /// (`Joined.buildings`): the client loads a plot's building, and then its decor, only from
    /// its plug's unit (`opcode.0x262.plug`). Empty off a plot.
    plugs: List(static_object.Plug),
  )
  /// Take the player of the unit `unit` out of the map, with its unit, the watch on its
  /// connection and the registration of its address. An ask, answered `Left` whether the
  /// unit was in the map or not.
  /// Not a re-wrap: `UnitNamed` of the link names the unit whose frames it holds, while this
  /// ask takes the unit out of the map; the one address field is all they share.
  Leave(unit: UnitAddress)
  /// A development command of the connection's player: start `creature_id` as a
  /// run-only spawn at the place and facing the map holds for the player, and
  /// show it to the players who see that place, at `level` when there is one and
  /// else at the creature's own minLevel. An ask, answered `Summoned` or
  /// `NotSummoned`, with the connection's ask deadline; a map that is not running
  /// or ends before it answers is the asker's outcome, not a `NotSummoned`.
  /// Taken only from a connection that is in the map.
  Summon(unit: UnitAddress, creature_id: Creature2Id, level: Option(Int))
  /// Ask the map where its players stand and where its spawns that have a creature
  /// or a failure are at home, for the live map page. An ask, answered `Looked`;
  /// it changes nothing in the map, and asks no creature (a creature is shown at
  /// its spawn's place, not where it walks).
  Look
  /// Is this copy of a dungeon in use (genesis_prime/map/dungeon_copy `in_use`)? An ask,
  /// answered `CopyUse`. A login gives the time of its save, in Unix milliseconds, and the
  /// copy is in use for it only if it was made new before that time; the entrance's question
  /// gives none.
  InUse(saved_at_unix_ms: Option(Int))
  /// Reset this copy of a dungeon, when no player is inside or starting, nor, with a Unix
  /// time, when it was made new then or later: a match's late reset then leaves the run made
  /// since its start. An ask, answered `CopyReset`.
  ResetCopy(unless_made_since_unix_ms: Option(Int))
  /// Every tell of a connection or a creature, held in this one variant (`Delivered` has a `Tell` already) so a sender that holds only
  /// a `Told` cannot build an ask. No one answers a tell.
  Tells(told: Told)
}

/// Why a join is refused: the data of the one character, which the load's
/// requirements cannot rule out for a character stored with a class, a faction
/// or a level no table holds.
pub type NotJoined {
  /// No Novice set holds the character's class and faction
  /// (genesis_prime/shared/item/loadout).
  NoLoadout(class_id: Int, faction_id: Int)
}

/// Why a summon is refused: the data of the one request, since the command's
/// text is the player's to get wrong.
pub type NotSummoned {
  /// The connection has no player in this run of the map (it left, or it never
  /// joined), so there is no place to stand the creature at.
  NoPlayerHere
  /// The creature does not pass a spawn's checks (genesis_prime/shared/creature/spawn
  /// `summoned`).
  CreatureRefused(refusal: spawn.SummonRefusal)
  /// The creature was made a run-only spawn and its start failed, as the creature
  /// supervisor reported it (`step.CreatureNotStarted`): the spawn was dropped and
  /// nothing stands there.
  CreatureNotStarted(reason: String)
}

/// What a map answers and sends.
pub type Outgoing {
  /// The player is in this run of the map as this unit, which the map keeps, and as
  /// the unit `address`, which the map issued for this join, registered the joiner as
  /// `Unit(address)` before this answer and watches the joiner there; the joiner names
  /// `address` in every tell it makes of its player and takes only a message sent to it
  /// as its own; it watches `Map(map, incarnation)`. `unit` is the player's own
  /// 0x262, which its connection sends the players who see it, at its place and
  /// stamped from the map's clock; `clock_origin_ms` is the monotonic time the
  /// map started at, from which the connection stamps (`server_time`).
  Joined(
    unit: UnitCreatePlayer,
    loadout: Loadout,
    address: UnitAddress,
    incarnation: Int,
    clock_origin_ms: Int,
    /// One 0x262 for each plug of the join, under unit ids of this run.
    buildings: List(UnitCreatePlug),
  )
  /// The character cannot be in the map: nothing was kept, no unit id was
  /// given and no watch was opened. An answer to a join, never a send.
  NotJoined(reason: NotJoined)
  /// The summoned creature starts under this unit id, as a run-only spawn at the
  /// player's place and facing: the answer to a `Summon`, never a send.
  Summoned(unit_id: Int)
  /// No creature was started and nothing in the map changed: an answer to a
  /// `Summon`, never a send.
  NotSummoned(reason: NotSummoned)
  /// The unit is not in the map any more, whether it was there or not. An answer to a
  /// leave, and a send to `Unit(address)` of the player taken out, which its unit takes as the
  /// map's notice that it was taken out (genesis_prime/unit/mail `TakenOut`): it runs its leave's
  /// cleanup if it has not run and sends its last message.
  Left
  /// The unit of the join could not be started (`step.UnitNotStarted`): `reason` is the unit
  /// supervisor's. An answer to a join, never a send. The map kept nothing of the join and told
  /// no viewer anything, because the join's sends are those of the step that takes the unit's
  /// start. It is the server's failure, not the player's: the connection ends as for a unit it
  /// lost, never as for a character the map refuses (`NotJoined`).
  UnitFailedToStart(reason: String)
  /// The unit of this join, to be started: the last effect of the join's step
  /// (`step.StartUnit`), carried by the reach as the unit supervisor's start. The join's answer
  /// and sends are the step of the unit's outcome, so a failed start publishes none. Never
  /// answered or sent to a process.
  StartsUnit(launch: UnitLaunch)
  /// A send to `Unit(address)` of a player, never an answer: the notice.
  Noticed(notice: Notice)
  /// The answer to `InUse`, never a send.
  CopyUse(in_use: Bool)
  /// The answer to `ResetCopy`: whether the copy was reset. Never a send.
  CopyReset(reset: Bool)
  /// A send to a creature: the player of the unit `by` sees it from the sight
  /// `generation` names, so it answers with a snapshot of that generation.
  Seen(by: UnitAddress, generation: Generation)
  /// A send to a creature: the sight `generation` of the player of the unit `by`
  /// ended, so the creature drops the player from its copy of its viewers and from its
  /// threat list.
  Unseen(by: UnitAddress, generation: Generation)
  /// A send to `Unit(address)` of a player, never an answer: what a creature or another
  /// player told it, news through the player's relation or a payload.
  Relayed(delivered: Delivered)
  /// A send to a creature, never to a connection: the map has no more use for it, so it
  /// ends (genesis_prime/unit/creature/creature says when).
  Retire
  /// A send to a creature: the dungeon's event has it on this path, a run or a stand.
  Walk(path: creature_path.Path)
  /// A send to a creature: the ready player `member` entered the creature's ring at
  /// its place and move; or stood in it when it became ready or when the creature
  /// started.
  Approached(member: RingMember)
  /// A send to a creature: the player of the unit `by` left its ring.
  Withdrew(by: UnitAddress)
  /// A send to a creature: the player of the unit `by` died. It leaves the
  /// creature's ring's players and its threat list.
  PlayerDied(by: UnitAddress)
  /// A send to a creature: the player of the unit `by` told it `payload`. `by` is the
  /// relay's, never the payload's.
  ToldCreature(by: UnitAddress, payload: Inbound)
  /// A send to a creature in any running state: the player of the unit `by` is gone
  /// from the map, by its leave or by its connection's end, so the sources and views it
  /// held on the creature end. The map sends it once for each running
  /// creature, in spawn order, after the sends the removal makes.
  CasterGone(by: UnitAddress)
  /// What the map holds now: the answer to a `Look`, never a send.
  Looked(look: MapLook)
}

/// What a map says of itself to a `Look`: which run it is, so a page can tell a map
/// that restarted, each player in it and each of its spawns that is not dormant. The
/// players are in the order of their addresses (`unit_address.compare`), the spawns in
/// the order the map holds them, which is no order a reader may rely on.
pub type MapLook {
  MapLook(
    map: MapId,
    incarnation: Int,
    players: List(PlayerLook),
    spawns: List(SpawnLook),
  )
}

/// One player in a map: the address of its unit and the place its last move (or its
/// join) gave it.
pub type PlayerLook {
  PlayerLook(address: UnitAddress, place: Place)
}

/// One spawn of a map that is not dormant: its id, the place it is at home (the spawn's
/// own place, not where its creature walks) and what its creature is doing.
pub type SpawnLook {
  SpawnLook(spawn: SpawnId, place: Place, state: SpawnLookState)
}

/// What a spawn's creature is doing, one word for each state the map keeps for a spawn
/// that is not dormant (`map.SpawnState`).
pub type SpawnLookState {
  SpawnLive
  SpawnRetiring
  SpawnRespawning
  SpawnReleasing
  SpawnWaitingForRestart
  SpawnFailed
}

/// What a map tells a player of a duel, each a message of its client, in unit ids.
pub type DuelNews {
  /// The player's challenge cannot be made (0xEB).
  DuelFailed(reason: DuelFailure)
  /// A player challenged another (0x896).
  DuelChallenged(challenger_unit_id: Int, opponent_unit_id: Int)
  /// A challenge was accepted and counts down (0x893).
  DuelCountsDown(challenger_unit_id: Int, opponent_unit_id: Int)
  /// The duel starts (0x895).
  DuelStarted(challenger_unit_id: Int, opponent_unit_id: Int)
  /// A challenge or a duel is over (0x894).
  DuelEnded(winner_unit_id: Int, loser_unit_id: Int, reason: DuelEndReason)
  /// The player left the circle of its duel (0x114).
  DuelLeftArea
  /// The player is back in the circle of its duel (0xC1).
  DuelWarningCancelled
}

/// What a map tells the connection of a player in it about who sees whom, sent to the
/// player's `Unit` (`Noticed`).
pub type Notice {
  /// The unit `by`, as the unit id `unit_id`, sees this connection's player, from the
  /// sight `generation` names, so this connection sends `by` its 0x262 at its place and
  /// then its moves, each to `Unit(by)` and stamped with `generation`, and knows `unit_id`
  /// as the client's name of that player.
  SeenBy(by: UnitAddress, unit_id: Int, generation: Generation)
  /// The unit `by` no longer sees this connection's player, from the
  /// sight `generation` names, by distance, by leaving the map or by its connection
  /// ending, so this connection sends `by` its 0x355 and no more moves. A notice of
  /// an earlier generation than the one this connection holds for `by` changes
  /// nothing.
  /// Not a re-wrap: the map builds this for a player's unit and `Outgoing`'s `Seen` and
  /// `Unseen` for a creature, each from its own sight; neither is built from the other.
  UnseenBy(by: UnitAddress, generation: Generation)
  /// The player no longer sees the creature `unit_id`, from the sight `generation`
  /// names: the connection writes the 0x355 of the unit if its client shows it, after
  /// the finishes of its casts.
  UnitUnseen(unit_id: Int, generation: Generation)
  /// The player of unit `unit_id` is out of the viewer's sight from the sight `generation`
  /// names: by distance, by leaving the map, by its connection ending or by a second
  /// join, whether or not the viewer took the unit's snapshot of that generation. The
  /// connection finishes the unit's casts, writes its 0x355 if its client shows it, ends
  /// the sources the unit's sight ended, and remembers that generation as the last that
  /// ended, so a late move of it is dropped (genesis_prime/shared/unit/move_stamp).
  PlayerUnseen(unit_id: Int, generation: Generation)
  /// The unit `unit_id` has no owner any more, since its connection or its
  /// creature ended, which sends nothing as it ends. It goes to every player in
  /// the map, also one that stopped seeing the unit a moment before. The
  /// connection of a player removes the unit from its client if it shows it, and
  /// shows it no more.
  Gone(unit_id: Int)
  /// The player sees these static objects now, each as its 0x262 under the unit
  /// id the map gave its spawn for the run, with the spawn's id, in spawn order:
  /// the connection writes each one its client does not show
  /// (genesis_prime/shared/creature/static_object). A chair among them that has a holder is
  /// followed by its own `ChairInUse` notice in the same step, since a chair the client
  /// creates starts free.
  ObjectsSeen(units: List(#(SpawnId, static_object.Created)))
  /// The player no longer sees the static objects, or the plot's buildings, of these unit ids:
  /// the connection writes a 0x355 for each one its client shows.
  ObjectsUnseen(unit_ids: List(Int))
  /// The units of the plugs the player's plot now holds (`StandPlugs`), each as its 0x262.
  PlugsStood(buildings: List(UnitCreatePlug))
  /// The chair `chair_unit_id` is taken (`in_use` True) or free again (`in_use` False): the
  /// connection writes 0x0755 for it when its client shows the unit. Sent to each player that
  /// shows the chair, the holder included.
  ChairInUse(chair_unit_id: Int, in_use: Bool)
  /// The door `unit_id` now stands as `stand`: the connection writes 0x93c when its
  /// client shows the unit. Sent to each player the map showed the door.
  DoorStands(unit_id: Int, stand: static_object.DoorStand)
  /// What the map tells the player about a public event.
  PublicEvent(news: News)
  /// What the map tells the player about a duel.
  Duel(news: DuelNews)
  /// What the map tells the player about a Soldier event.
  SoldierEvent(news: SoldierNews)
  /// The map's answer to a tell of the player's character, sent to the asker's unit only (a
  /// chair claim's answer goes before the `ChairInUse` of the same step): the unit adds the
  /// facts it holds and hands `answer` to the character unchanged
  /// (`character_message.MapAnswered`).
  ForCharacter(answer: Answer)
}

/// What a map tells a player of a Soldier event it takes part in.
pub type SoldierNews {
  /// The event's whole state (0x67b): `event_unit_id` is its starter's unit, `stage_ms` the
  /// time spent in this stage and `since_start_ms` the time since the event began. `units` holds
  /// the unit id of each defended unit that lives, which the map writes in: the rule gives none.
  SoldierStatus(
    event_id: PathSoldierEventId,
    event_unit_id: Int,
    mode: SoldierEventMode,
    wave_index: Int,
    boss: Bool,
    stage_ms: Int,
    since_start_ms: Int,
    units: List(Int),
  )
  /// The next wave (0x679).
  SoldierNextWave(event_id: PathSoldierEventId, wave_index: Int, boss: Bool)
  /// The death notice (0x67f).
  SoldierDeath(event_id: PathSoldierEventId)
  /// The end (0x67c).
  SoldierEnded(event_id: PathSoldierEventId, result: SoldierEventResult)
}
