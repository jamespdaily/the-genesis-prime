//// What the game connection's rule tests share (`genesis_prime/connection/connection`):
//// the settings, the client's messages built by `game_client`, and the inputs
//// that bring a connection to each stage, from the hello to a player in the
//// world, its camp, its fight and its death.

import bots/game_client
import character/quest/tutorial_support
import character/world_entry_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/group/group
import genesis_prime/character/guild/guild
import genesis_prime/character/guild/guild_invite
import genesis_prime/character/item_store/store_catalog
import genesis_prime/character/quest/objective
import genesis_prime/character/vendor/vendor.{type Vendors}
import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state.{type Settings, Settings} as connection_state
import genesis_prime/connection/unit_handle
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/chat_format.{type ChatFormat}
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/combat_log.{CombatLog}
import genesis_prime/data/message/combat_log_entry
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/create_character.{CreateCharacter}
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/disconnect_notice.{DisconnectNotice}
import genesis_prime/data/message/disconnect_reason
import genesis_prime/data/message/float32
import genesis_prime/data/message/game_hello_reply.{
  type GameHelloReply, GameHelloReply,
}
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/item_move
import genesis_prime/data/message/item_place
import genesis_prime/data/message/item_visual.{type ItemVisual, ItemVisual}
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/movement_face_point.{MovementFacePoint}
import genesis_prime/data/message/movement_float_vector.{MovementFloatVector}
import genesis_prime/data/message/movement_kind_3.{MovementKind3}
import genesis_prime/data/message/movement_mode.{MovementMode}
import genesis_prime/data/message/movement_rotation.{MovementRotation}
import genesis_prime/data/message/movement_state_flags.{MovementStateFlags}
import genesis_prime/data/message/play_character.{PlayCharacter}
import genesis_prime/data/message/player_health
import genesis_prime/data/message/professions_list
import genesis_prime/data/message/relayed_movement
import genesis_prime/data/message/residence_privacy_level
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/message/send_chat_line.{SendChatLine}
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/message/spell_damage_description.{
  SpellDamageDescription,
}
import genesis_prime/data/message/spell_finished
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/spell_position
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_create_cast.{
  type UnitCreateCast, UnitCreateCast,
}
import genesis_prime/data/message/unit_create_player.{
  type UnitCreatePlayer, UnitCreatePlayer,
}
import genesis_prime/data/message/unit_create_tail.{UnitCreateTail}
import genesis_prime/data/message/unit_movement
import genesis_prime/data/message/unit_position_command.{
  type UnitPositionCommand, UnitPositionCommand,
}
import genesis_prime/data/message/unit_properties_changed
import genesis_prime/data/message/unit_property.{type UnitProperty, UnitProperty}
import genesis_prime/data/message/unit_stealth
import genesis_prime/data/message/vendor_buyback.{VendorBuyback}
import genesis_prime/data/message/vendor_purchase.{VendorPurchase}
import genesis_prime/data/message/vendor_sale.{VendorSale}
import genesis_prime/data/message/world_zone_changed.{WorldZoneChanged}
import genesis_prime/data/table/id.{
  ClassId, Creature2Id, RaceId, Spell4BaseId, Spell4Id,
}
import genesis_prime/data/table/loader/store as store_tables
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/link/link as game_link
import genesis_prime/map/map
import genesis_prime/map/message.{Join, Leave, Left, SeenBy, Summon} as map_message
import genesis_prime/platform/account_session.{Claim, Claimed, TakenOver}
import genesis_prime/platform/address/generation
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/client_connection
import genesis_prime/platform/game_settings.{GameSettings}
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/hand_off.{Holder, NoHolder, Taken}
import genesis_prime/platform/login/guid
import genesis_prime/platform/random
import genesis_prime/platform/socket/cipher.{type Cipher}
import genesis_prime/platform/socket/encrypted_frame
import genesis_prime/platform/socket/exchange.{
  AskGame, AskHandOff, AskSessions, AskStore, FromGame, FromHandOff,
  FromSessions, FromStore,
} as connection_exchange
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type ConnectionStep, type Event, type Outcome,
  type TimerId, CallerId, CancelTimer, ConnectionId, EndedBeforeAnswer, Map,
  NoAnswerInTime, NotRunning, OwnEffect, OwnEvent, StartTimer, TimerFired,
  TimerId, Unwatch, Watch, WatchEnded, WatchId, Woken,
}
import genesis_prime/platform/store/store.{
  AccountId, Character, CharacterLoaded, ForMove, ForSelect, ForWorld,
  HeldCurrency, Listed, Move, NameStands, NotTheAccounts, PlaceSaved, SavePlace,
  Unavailable,
}
import genesis_prime/root/server
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/combat/ability_charges
import genesis_prime/shared/combat/hit.{type Offence, Blow, Offence, Worked}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_drop
import genesis_prime/shared/creature/creature_kind.{Kind, Kinds}
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/creature_unit
import genesis_prime/shared/creature/creature_unit_type.{NonPlayer}
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object.{type Created}
import genesis_prime/shared/item/loadout
import genesis_prime/shared/item/loot_bag_content
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/spell/server_proxy
import genesis_prime/shared/spell/sprint as sprint_rule
import genesis_prime/shared/tradeskill/harvest_yield
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/move_stamp
import genesis_prime/shared/unit/unit_carried
import genesis_prime/shared/unit/unit_news.{
  type News, type PeerNews, Appeared, CreatureAppeared, PeerNews,
}
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/exchange.{
  type Answer, type Message, type Request, AskMap, AskMapRun, FromMap, SentByMap,
  SentByPeer, SentBySessions, TellChat,
}
import genesis_prime/unit/state as unit_state
import gleam/bit_array
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set
import map/map_support
import shared/creature/spawn_support
import shared/player/zone_welcome_support
import shared/spell/server_proxy_support
import support/character_support
import support/character_tables
import support/client_tables
import support/connection_rule_support as support
import support/fixture_tables
import support/join_support
import support/map_spawn_support as spawns
import support/message_support
import support/place_support
import support/planted_table
import support/unit_driver
import support/world_support
import unit/cast/cast_support
import unit/cast/class_resource_support
import unit/life/player_life_support
import unit/movement/pad_support
import unit/movement/projector_support
import unit/spell/strike_support

/// Every timer that runs while the player stays in the world, in the order the connection
/// cancels them when a stay pauses or ends: save, quest reset, quest deadline, item expiry, loot
/// holder, challenge, daily login, who list, mail, commodity exchange, friend status, auction
/// house, visit and account friends' status. The save retry's timer (19) is none of them: the
/// character's rule cancels a periodic wait and keeps an end's.
pub const stay_timers = [2, 10, 11, 13, 17, 21, 18, 23, 25, 27, 28, 29, 30, 32]

/// The cancels of the stay's timers.
pub fn stay_timers_cancelled() -> List(
  step.Effect(step.ConnectionEffect(Request)),
) {
  list.map(stay_timers, fn(number) { OwnEffect(CancelTimer(TimerId(number))) })
}

/// What the tests' game connections are made with: a realm id and a
/// character limit the hello and the list must carry, the number of character
/// slots a create is told, the client's tables and a deadline.
pub fn settings() -> game_connection.Settings {
  Settings(
    realm_id: 5,
    max_characters: 9,
    game: GameSettings(
      camp_countdown_ms: 12_345,
      character_slots: 3,
      dev_commands: False,
    ),
    realm_name: "Test Realm",
    tables: character_tables.shared(),
    ask_deadline_ms: 4000,
    rate: support.roomy(),
    class_resources: class_resource_support.classes(),
    server_proxies: server_proxy_support.none(),
    zone_welcomes: zone_welcome_support.none(),
    vendors: vendor.none(),
    drops: creature_drop.none(),
    bag_contents: loot_bag_content.none(),
    store_catalog: store_catalog.none(),
    harvest: harvest_yield.none(),
    creature_sets: creature_set.none(),
    numbers: spawn_support.numbers,
    visibility: dict.new(),
    tutorial_chain: tutorial_support.none(),
    projector_landings: projector_support.landings(),
    cave_pads: pad_support.none(),
    reused_unit_objectives: set.new(),
    loaded_spawns: spawn_id.LoadedSpawns(ids: set.new(), beaconed: set.new()),
    bind_places: dict.new(),
    arrival_objectives: set.new(),
    held_objectives: set.new(),
    script_rows: objective.no_rows(),
  )
}

/// The same settings with the development chat commands on
/// (`genesis_prime/character/chat/dev_command`).
pub fn settings_with_dev_commands() -> game_connection.Settings {
  let settings = settings()
  Settings(..settings, game: GameSettings(..settings.game, dev_commands: True))
}

/// The 16 bytes the client shows as its session key: 01 .. 10, as in the
/// client's vector (vector.opcode.0x58f.body), the wire bytes of the GUID
/// `support.guid_of(1)` the hand-off is asked for.
pub fn session_key() -> BitArray {
  guid.to_wire(support.guid_of(1))
}

pub fn holder() -> hand_off.Holder {
  Holder(
    account_id: AccountId(7),
    login_name: "jim",
    game_account_id: support.guid_of(0x11),
  )
}

pub fn base() -> Cipher {
  cipher.base()
}

pub fn keyed() -> Cipher {
  game_client.session_cipher(session_key: session_key())
}

/// Whether the frame goes in a wrapper: `encrypted_frame.wrap` refuses an inner body
/// over `largest_inner_body`, which ends a player's connection.
pub fn wraps(inner inner: Frame) -> Bool {
  result.is_ok(encrypted_frame.wrap(
    wrapper: encrypted_frame.GameWrapper,
    inner:,
    cipher: keyed(),
  ))
}

/// The system time every answer of the tests carries, as a FILETIME.
pub const filetime = world_entry_support.filetime

pub fn feed(
  state state: game_connection.State,
  event event: Event(ConnectionEvent(Message, Answer)),
) -> #(game_connection.State, ConnectionStep(Request)) {
  feed_at(state:, filetime:, event:)
}

/// The connection in the world after `events` are fed to it in order.
pub fn fed(
  events events: List(Event(ConnectionEvent(Message, Answer))),
) -> game_connection.State {
  list.fold(events, in_world(), fn(state, event) { feed(state:, event:).0 })
}

/// An event that reaches the connection at this system time, as a FILETIME.
/// The connection's step on `input`, with the player's unit beside it (`unit_driver`).
pub fn step(
  state state: game_connection.State,
  input input: step.Input(ConnectionEvent(Message, Answer)),
) -> #(game_connection.State, ConnectionStep(Request)) {
  unit_driver.step(
    state:,
    default_unit_settings: fn() {
      server.unit_settings_of(settings: settings())
    },
    input:,
  )
}

pub fn feed_at(
  state state: game_connection.State,
  filetime filetime: Int,
  event event: Event(ConnectionEvent(Message, Answer)),
) -> #(game_connection.State, ConnectionStep(Request)) {
  step(state:, input: support.input_at(filetime:, event:))
}

pub fn read(
  state state: game_connection.State,
  bytes bytes: BitArray,
) -> #(game_connection.State, ConnectionStep(Request)) {
  feed(state:, event: step.OwnEvent(step.Read(bytes)))
}

pub fn answer(
  state state: game_connection.State,
  taken taken: ConnectionStep(Request),
  outcome outcome: Outcome(Answer),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Some(ask) = support.asked(taken) as "the step ends in an ask"
  feed(state:, event: step.OwnEvent(step.Answered(ask: ask.ask, outcome:)))
}

/// The map's answer to the join, taken: the entry as it wrote it. The entry's two store asks, the
/// read of the character's due mail (`mail.listing_request`) and then of the account's friends,
/// are answered with none by the unit driver, which sends nothing; a test that holds the asks
/// itself calls `unit_driver.hold_the_inbox_ask` first.
pub fn map_joined(
  state state: game_connection.State,
  taken taken: ConnectionStep(Request),
) -> #(game_connection.State, ConnectionStep(Request)) {
  answer(
    state:,
    taken:,
    outcome: step.Answer(FromGame(FromMap(map_answer(taken)))),
  )
}

/// What the connection takes after an ask's answer, as the shell gives it: the step of the answer,
/// then each of what `arrived` while the ask was out (a message, a timer), in arrival order,
/// each taken on the state the step before left. A step that asks or stops before an arrival
/// panics, since the shell takes no input while an ask is out and leaves the rest in its mailbox
/// (`genesis_prime/platform/step/asking`, `ask_test`), so the row would not check that arrival. The steps
/// are joined as one.
pub fn taken_after(
  answered answered: #(game_connection.State, ConnectionStep(Request)),
  arrived arrived: List(
    fn(game_connection.State) ->
      #(game_connection.State, ConnectionStep(Request)),
  ),
) -> #(game_connection.State, ConnectionStep(Request)) {
  list.fold(arrived, answered, fn(so_far, taking) {
    let #(state, before) = so_far
    case support.asked(before) == None && !support.stops(before) {
      False ->
        panic as "an arrival was given to taken_after after a step that asks or stops: the shell would leave it in its mailbox, so the row would pass without checking it"
      True -> {
        let #(state, more) = taking(state)
        #(state, joined(before, more))
      }
    }
  })
}

/// One step of two: the effects of both in order, and the ask of the second.
fn joined(
  first first: ConnectionStep(Request),
  second second: ConnectionStep(Request),
) -> ConnectionStep(Request) {
  let effects =
    list.append(support.effects_of(first), support.effects_of(second))
  case second {
    step.Effects(..) -> step.Effects(effects)
    step.EffectsThenAsk(ask:, ..) -> step.EffectsThenAsk(effects:, ask:)
  }
}

/// A connection the server has accepted, made with these settings; the step
/// is the hello.
pub fn accepted(
  settings: game_connection.Settings,
) -> #(game_connection.State, ConnectionStep(Request)) {
  unit_driver.use_unit_settings(unit_settings: server.unit_settings_of(
    settings:,
  ))
  feed(
    state: game_connection.new(settings),
    event: step.OwnEvent(step.Accepted(
      ConnectionId(1),
      support.peer,
      support.seed(1),
      1,
    )),
  )
}

pub fn connected() -> game_connection.State {
  accepted(settings()).0
}

/// The reply the client sends to the server's hello: the account id of the
/// holder's 0x03DB, the session key, 0, the holder's login name and 3
/// (opcode.0x58f).
pub fn reply() -> GameHelloReply {
  let AccountId(account_id) = holder().account_id
  GameHelloReply(
    account_id:,
    session_key: session_key(),
    zero: 0,
    account_name: "jim",
    three: 3,
  )
}

/// The body of the reply, as the client sends it.
pub fn hello_reply_body() -> BitArray {
  game_client.hello_reply_body(
    account_id: reply().account_id,
    session_key: session_key(),
    account_name: "jim",
  )
}

/// What the client sends first: 0x058F, under the base key.
pub fn hello_reply() -> BitArray {
  hello_reply_of(reply())
}

/// A 0x058F with these values, under the base key.
pub fn hello_reply_of(reply: GameHelloReply) -> BitArray {
  let assert Ok(body) = game_hello_reply.encode(reply) as "0x058F encodes"
  game_client.client_bytes(
    message_id: game_hello_reply.message_id,
    body:,
    cipher: base(),
  )
}

/// A message of the client's under the session key.
pub fn keyed_message(
  message_id message_id: Int,
  body body: BitArray,
) -> BitArray {
  game_client.client_bytes(message_id:, body:, cipher: keyed())
}

/// A 0x038C carrying the world message `message_id` with this body, at the kind the client sends
/// the id through (`game_client.world_message_body`), under the session key. `world_message` is
/// the same with the kind fixed at 3, which is not the kind every id goes through.
pub fn keyed_world_message(
  message_id message_id: Int,
  body body: BitArray,
) -> BitArray {
  keyed_message(
    message_id: 0x038C,
    body: game_client.world_message_body(message_id:, body:),
  )
}

/// The bodies a request the client's reader refuses can have when its whole body is `whole`: none,
/// one byte, and the whole body without its last byte. The last is short only when the whole body
/// is more than a byte.
pub fn short_bodies(whole whole: BitArray) -> List(#(String, BitArray)) {
  let assert Ok(cut) = bit_array.slice(whole, 0, bit_array.byte_size(whole) - 1)
    as "the whole body is more than a byte"
  [
    #("an empty body", <<>>),
    #("one byte", <<1>>),
    #("the body without its last byte", cut),
  ]
}

/// Each of `bodies`, framed by `frame` and read by a player in the world, is a request the
/// client's reader refuses: it ends the connection with the player's place saved first, writes
/// nothing, logs one error, and after the place is saved only stops. `name` says which message.
pub fn assert_short_bodies_end_the_connection(
  name name: String,
  bodies bodies: List(#(String, BitArray)),
  frame frame: fn(BitArray) -> BitArray,
) -> Nil {
  list.each(bodies, fn(row) {
    let #(what, body) = row
    let #(state, taken) = read(state: in_world(), bytes: frame(body))
    assert ask_request(taken) == save_asked(sequence: 1, place: entry_place())
      as {
        name
        <> " with "
        <> what
        <> ": a body the client's reader refuses ends the connection, the player's place saved first"
      }
    assert support.writes(taken) == [] && !support.stops(taken)
      as {
        name
        <> " with "
        <> what
        <> ": nothing is written yet, and it is not stopped"
      }
    assert list.length(support.logs_of(step: taken, level: step.LogError)) == 1
      as {
        name <> " with " <> what <> ": one error line says what the client did"
      }
    let #(_, ended) = answer(state:, taken:, outcome: place_saved())
    assert support.effects_of(ended) == [step.Stop]
      as {
        name
        <> " with "
        <> what
        <> ": nothing is written to a client that is no client"
      }
  })
}

pub fn select_start() -> BitArray {
  keyed_message(message_id: 0x07E0, body: <<>>)
}

/// 0x038C carrying the store-catalog request, as the client sends it after
/// 0x07E0 (opcode.0x82d: the value 0x13, then a 14-bit value in two bytes).
pub fn store_request() -> BitArray {
  keyed_message(
    message_id: 0x038C,
    body: game_client.world_body(kind: 0x13, message_id: 0x082D, body: <<
      0x34,
      0x12,
    >>),
  )
}

/// 0x038C carrying 0x07CC, the reward rotation request for `content_type`, at the kind the client
/// sends it through: one 32-bit content type (opcode.0x7cc, fact 0x1403f4740).
pub fn rotation_request(content_type content_type: Int) -> BitArray {
  keyed_message(
    message_id: 0x038C,
    body: game_client.world_message_body(message_id: 0x07CC, body: <<
      content_type:size(32)-little,
    >>),
  )
}

/// The connection after the hand-off held the key: Sessions asked to claim
/// the account.
pub fn claiming() -> #(game_connection.State, ConnectionStep(Request)) {
  claiming_from(connected())
}

/// `fresh`, a connection the server has accepted, after the hand-off held the
/// key: Sessions asked to claim the account.
pub fn claiming_from(
  fresh: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) = read(state: fresh, bytes: hello_reply())
  answer(
    state:,
    taken:,
    outcome: step.Answer(FromHandOff(Taken(holder: holder()))),
  )
}

/// The claim the connection asks Sessions: its account and its id.
pub fn claim_ask() -> Request {
  AskSessions(Claim(account: AccountId(7), connection: ConnectionId(1)))
}

/// Sessions' answer to the claim in `taken`.
pub fn claimed(
  state state: game_connection.State,
  taken taken: ConnectionStep(Request),
) -> #(game_connection.State, ConnectionStep(Request)) {
  answer(state:, taken:, outcome: step.Answer(FromSessions(Claimed)))
}

/// The connection after Sessions answered the claim: in character select,
/// nothing asked.
pub fn in_select() -> game_connection.State {
  in_select_from(connected())
}

/// `fresh`, a connection the server has accepted, after Sessions answered the
/// claim: in character select, nothing asked.
pub fn in_select_from(fresh: game_connection.State) -> game_connection.State {
  let #(state, taken) = claiming_from(fresh)
  claimed(state:, taken:).0
}

/// The connection after 0x07E0, with its ask to the store.
pub fn listing() -> #(game_connection.State, ConnectionStep(Request)) {
  read(state: in_select(), bytes: select_start())
}

/// The connection after the store's rows, the list written.
pub fn listed(
  characters characters: List(store.Character),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) = listing()
  answer(
    state:,
    taken:,
    outcome: step.Answer(
      FromStore(
        ForSelect(
          Listed(
            characters: character_support.unequipped(characters),
            account_currencies: [],
          ),
        ),
      ),
    ),
  )
}

/// Every message the step writes, as the client reads it: each in a 0x3DC
/// wrapper, opened under `cipher`.
pub fn heard(
  taken taken: ConnectionStep(Request),
  cipher cipher: Cipher,
) -> List(Frame) {
  list.map(support.written_frames(taken), game_client.in_the_game_wrapper(
    _,
    cipher,
  ))
}

/// The one 0x036A the step writes, under `cipher`, with the connection ended.
pub fn disconnect(
  taken taken: ConnectionStep(Request),
  cipher cipher: Cipher,
) -> disconnect_reason.DisconnectReason {
  let assert [Frame(message_id: 0x036A, body:)] = heard(taken:, cipher:)
    as "one 0x036A in its wrapper, under the cipher the connection holds"
  let assert Ok(DisconnectNotice(reason:)) = disconnect_notice.decode(body)
    as "0x036A decodes"
  assert support.stops(taken) as "the connection ends after 0x036A"
  reason
}

pub fn ask_request(taken: ConnectionStep(Request)) -> Request {
  let assert Some(ask) = support.asked(taken) as "the step ends in an ask"
  ask.request
}

/// A stored character whose gender is 2 or 3, which no CharacterCustomization
/// row has, so its entry holds no body visuals whatever its race
/// (`character_customization.all` below shows it).
pub fn character(
  id id: Int,
  name name: String,
  seed seed: Int,
) -> store.Character {
  Character(
    character_id: store.character_id(id),
    name:,
    gender: 2 + seed % 2,
    race_id: RaceId(1 + seed % 30),
    class_id: ClassId(1 + seed % 20),
    faction_id: 166 - seed % 2,
    level: 10 + seed,
    path: seed % 4,
    place: Some(place_support.at(
      world_id: 1000 + seed,
      world_zone_id: 2000 + seed,
      x: 1.5,
      y: 2.5,
      z: 3.5,
    )),
    look: [],
    bones: [],
    naming: NameStands,
    shown_title_id: 0,
    input_key_set: 3,
  )
}

/// What each effect of a step is, in order: the bytes of a write are not
/// compared here, only what kind of effect leaves and when.
pub fn kinds(taken: ConnectionStep(Request)) -> List(String) {
  list.map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Write(..)) -> "write"
      step.Log(..) -> "log"
      step.Stop -> "stop"
      OwnEffect(..) | step.Watch(..) | step.Unwatch(..) -> "other"
    }
  })
}

/// A create request for CharacterCreation row 466 with a path of 2 and the
/// look of labels 2 and 22 (the Exile face of CharacterCustomization row 604).
pub fn a_create_request(name: String) -> create_character.CreateCharacter {
  CreateCharacter(
    ..character_support.create_request(name),
    path: 2,
    customisation_labels: [2, 22],
    customisation_values: [1, 2],
  )
}

/// The bytes of a create request as the client sends it: the whole frame of
/// 0x025B as the body of 0x025C (opcode.0x25c), under the session key.
pub fn create_message(request: create_character.CreateCharacter) -> BitArray {
  let assert Ok(body) = create_character.encode(request)
    as "the request encodes"
  let assert Ok(plain) = frame.encode(0x025B, body) as "0x025B frames"
  keyed_message(message_id: 0x025C, body: plain)
}

pub fn play_message(character_id: Int) -> BitArray {
  let assert Ok(body) = play_character.encode(PlayCharacter(character_id:))
    as "0x07DD encodes"
  keyed_message(message_id: 0x07DD, body:)
}

/// The connection after 0x07DD for the character, with its ask to the store.
pub fn playing(
  character_id: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  playing_from(in_character_select: in_select(), character_id:)
}

/// `in_character_select` after 0x07DD for the character, with its ask to the
/// store.
pub fn playing_from(
  in_character_select in_character_select: game_connection.State,
  character_id character_id: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  read(state: in_character_select, bytes: play_message(character_id))
}

/// The watch the character's group feature opens on the groups service at its world entry.
pub const groups_watch = WatchId(500_000_000)

/// What the connection 1 tells the groups service through that watch.
pub fn groups_told(
  command command: groups_rule.Command,
) -> step.Effect(step.ConnectionEffect(Request)) {
  OwnEffect(step.TellWatched(
    groups_watch,
    connection_exchange.AskGame(
      exchange.TellGroups(groups_rule.Message(ConnectionId(1), command)),
    ),
  ))
}

/// What the connection 1 tells the guilds service through the watch the character's guild
/// feature opens at its world entry.
pub fn guilds_told(
  command command: guilds_rule.Command,
) -> step.Effect(step.ConnectionEffect(Request)) {
  OwnEffect(step.TellWatched(
    guild.service_watch,
    connection_exchange.AskGame(
      exchange.TellGuilds(guilds_rule.FromCharacter(
        ConnectionId(1),
        store.character_id(42),
        command,
      )),
    ),
  ))
}

/// What the connection 1 tells the channels service for its character's entry `number`,
/// through the watch the character's custom channels open.
pub fn channels_told(
  number number: Int,
  command command: channels_rule.Command,
) -> step.Effect(step.ConnectionEffect(Request)) {
  OwnEffect(step.TellWatched(
    custom_channels.service_watch,
    connection_exchange.AskGame(
      exchange.TellChannels(channels_rule.FromCharacter(
        entry: channels_rule.Entry(
          character: store.character_id(42),
          connection: ConnectionId(1),
          number:,
        ),
        command:,
      )),
    ),
  ))
}

/// The character of `world_character` as the groups service knows it.
pub fn groups_identity() -> groups_rule.Identity {
  groups_rule.Identity(realm_id: settings().realm_id, character_id: 42)
}

/// A Dominion human male, class 2, who stands in World 3460 at the place of
/// WorldLocation2 row 51596 (the Novice start): its body is the look of
/// CharacterCustomization row 10 (labels 21 = 2 and 2 = 1, display 137 on slot
/// 25), and it has the 48 bone values race 1, sex 0 carries
/// (opcode.0x25b.counts).
pub fn world_character() -> store.Character {
  Character(
    character_id: store.character_id(42),
    name: "Ab Cd",
    gender: 0,
    race_id: RaceId(1),
    class_id: ClassId(2),
    faction_id: 166,
    level: 1,
    path: 3,
    place: Some(place_support.at(
      world_id: 3460,
      world_zone_id: 6009,
      x: 29.128599166870117,
      y: -853.87158203125,
      z: -560.18798828125,
    )),
    look: character_tables.row_10_look(),
    bones: character_support.bones(48),
    naming: NameStands,
    shown_title_id: 0,
    input_key_set: 3,
  )
}

/// The connection after the store gave `character`: the map is asked.
pub fn joining_as(
  character: store.Character,
) -> #(game_connection.State, ConnectionStep(Request)) {
  joining_from(in_character_select: in_select(), character:)
}

/// `in_character_select` after the store gave `character`, which has no saved
/// health: the map is asked.
pub fn joining_from(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
) -> #(game_connection.State, ConnectionStep(Request)) {
  joining_saved(in_character_select:, character:, saved_health: None)
}

/// `in_character_select` after the store gave `character` with the health its
/// last save kept: the map is asked.
pub fn joining_saved(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  saved_health saved_health: Option(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  joining_holding(
    in_character_select:,
    character:,
    saved_health:,
    saved_experience: None,
    quests: [],
  )
}

/// `in_character_select` after the store gave `character` with the health, the
/// experience (`None` for none) and the quest rows its last save kept: the map
/// is asked.
pub fn joining_holding(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  saved_health saved_health: Option(Int),
  saved_experience saved_experience: Option(Int),
  quests quests: List(store.QuestRow),
) -> #(game_connection.State, ConnectionStep(Request)) {
  joining_holding_items(
    in_character_select:,
    character:,
    saved_health:,
    saved_experience:,
    quests:,
    items: world_entry_support.novice_items(character:),
  )
}

/// `joining_holding` for a character whose store holds these items.
pub fn joining_holding_items(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  saved_health saved_health: Option(Int),
  saved_experience saved_experience: Option(Int),
  quests quests: List(store.QuestRow),
  items items: List(store.HeldItem),
) -> #(game_connection.State, ConnectionStep(Request)) {
  joining_holding_currencies(
    in_character_select:,
    character:,
    saved_health:,
    saved_experience:,
    quests:,
    items:,
    currencies: [],
    action_sets: no_action_sets(),
    reputations: [],
  )
}

/// The action sets of a character that saved none.
pub fn no_action_sets() -> store.ActionSets {
  limited_action_set.rows(saved: limited_action_set.none())
}

/// `joining_holding_items` for a character whose store holds these currency rows and action
/// sets.
pub fn joining_holding_currencies(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  saved_health saved_health: Option(Int),
  saved_experience saved_experience: Option(Int),
  quests quests: List(store.QuestRow),
  items items: List(store.HeldItem),
  currencies currencies: List(store.HeldCurrency),
  action_sets action_sets: store.ActionSets,
  reputations reputations: List(store.HeldReputation),
) -> #(game_connection.State, ConnectionStep(Request)) {
  joining_holding_account_totals(
    in_character_select:,
    character:,
    saved_health:,
    saved_experience:,
    quests:,
    items:,
    currencies:,
    action_sets:,
    reputations:,
    account_currencies: [],
  )
}

/// `joining_holding_currencies` for a character whose account holds these account totals.
pub fn joining_holding_account_totals(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  saved_health saved_health: Option(Int),
  saved_experience saved_experience: Option(Int),
  quests quests: List(store.QuestRow),
  items items: List(store.HeldItem),
  currencies currencies: List(store.HeldCurrency),
  action_sets action_sets: store.ActionSets,
  reputations reputations: List(store.HeldReputation),
  account_currencies account_currencies: List(store.HeldAccountCurrency),
) -> #(game_connection.State, ConnectionStep(Request)) {
  joining_holding_rested(
    in_character_select:,
    character:,
    saved_health:,
    saved_experience:,
    quests:,
    items:,
    currencies:,
    action_sets:,
    reputations:,
    friendships: [],
    account_currencies:,
    residence: None,
    rest_experience: 0,
    seconds_away: 0,
    return_place: None,
    copy: None,
    decor: [],
  )
}

/// `joining_holding_currencies` for a character whose store holds these ignore and rival
/// entries, this residence (`None` for none) and this rested pool, saved it this many seconds
/// before the entry, and whose saved place lies in the dungeon copy `copy` (`None` for none).
pub fn joining_holding_rested(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  saved_health saved_health: Option(Int),
  saved_experience saved_experience: Option(Int),
  quests quests: List(store.QuestRow),
  items items: List(store.HeldItem),
  currencies currencies: List(store.HeldCurrency),
  action_sets action_sets: store.ActionSets,
  reputations reputations: List(store.HeldReputation),
  friendships friendships: List(store.HeldFriendship),
  account_currencies account_currencies: List(store.HeldAccountCurrency),
  residence residence: Option(store.HeldResidence),
  rest_experience rest_experience: Int,
  seconds_away seconds_away: Int,
  return_place return_place: Option(Place),
  copy copy: Option(Int),
  decor decor: List(store.HeldDecor),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) = playing_from(in_character_select:, character_id: 42)
  answer(
    state:,
    taken:,
    outcome: step.Answer(
      FromStore(
        ForWorld(CharacterLoaded(
          character,
          character_support.epoch(1),
          saved_health,
          saved_experience,
          items,
          [],
          quests,
          currencies,
          action_sets,
          reputations,
          [],
          collected: [],
          reward_tracks: [],
          bind_point_id: 0,
          account_currencies:,
          tradeskills: [],
          current_craft: None,
          talent_picks: [],
          hidden_centres: [],
          achievements: [],
          path_missions: [],
          path_rewards: [],
          titles: [],
          materials: [],
          daily_login: store.no_daily_login,
          taxi_nodes: [],
          generic_unlocks: [],
          account_items: [],
          account_entitlements: [],
          own_status: store.no_own_status,
          friendships:,
          friend_cards: [],
          neighbours: [],
          privacy: residence_privacy_level.Public,
          residence:,
          decor:,
          rest_experience:,
          path_experience: character_support.no_path_experience,
          unlocked_paths: character_support.only_its_own_path(character:),
          path_changed_at: None,
          saved_at_unix_ms: world_entry_support.saved_at_entry()
            - seconds_away
            * 1000,
          return_place:,
          copy:,
        )),
      ),
    ),
  )
}

/// The connection in character select after the store gave `character`, whose saved place
/// lies in the dungeon copy `copy`.
pub fn joining_in_copy(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  copy copy: Option(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  joining_in_copy_holding(
    in_character_select:,
    character:,
    copy:,
    residence: None,
  )
}

/// `joining_in_copy` for a character that holds `residence`. The copy of a saved place in the
/// Skyplot is the visited residence's id.
pub fn joining_in_copy_holding(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  copy copy: Option(Int),
  residence residence: Option(store.HeldResidence),
) -> #(game_connection.State, ConnectionStep(Request)) {
  joining_holding_rested(
    in_character_select:,
    character:,
    saved_health: None,
    saved_experience: None,
    quests: [],
    items: world_entry_support.novice_items(character:),
    currencies: [],
    action_sets: no_action_sets(),
    reputations: [],
    friendships: [],
    account_currencies: [],
    residence:,
    rest_experience: 0,
    seconds_away: 0,
    return_place: None,
    copy:,
    decor: [],
  )
}

/// The connection after the store gave the character: the map is asked.
pub fn joining() -> #(game_connection.State, ConnectionStep(Request)) {
  joining_as(world_character())
}

/// The tests' map: the world the tests' character is saved in, and its one
/// open instance.
pub fn camp_map() -> MapId {
  MapId(world_id: 3460, instance: 0)
}

/// The run of the tests' map.
pub const incarnation = 77

/// A map of the tests' realm and tables, as the server starts one for the tests'
/// connections, with four other connections joined, so the next join is unit 5.
pub fn map_with_four_players() -> map.State {
  map_run_with_four_players(incarnation)
}

/// The same as the run `run` of the tests' map.
pub fn map_run_with_four_players(run: Int) -> map.State {
  map_of_world_with_four_players(map: camp_map(), run:)
}

/// A map of the tests' realm and tables, the map `map_id` running as `run`, with four
/// other connections joined, for a join into another world than the tests' own.
pub fn map_of_world_with_four_players(
  map map_id: MapId,
  run run: Int,
) -> map.State {
  let state = empty_map_of_world(map: map_id, run:)
  list.fold([2, 3, 4, 5], state, fn(state, other) {
    let assert Some(place) = world_character().place
      as "the tests' character has a saved place"
    let #(state, _) =
      map_started(
        state,
        support.input(
          OwnEvent(step.Asked(
            caller: CallerId(other),
            message: Join(
              joiner: ConnectionId(other),
              character: world_character(),
              place:,
              alive: True,
              hidden: set.new(),
              start: join_support.start(),
              ordinal: 1,
              stamp: step.Now(monotonic_ms: 0, filetime: 0),
              writer: None,
              plugs: [],
            ),
          )),
        ),
      )
    state
  })
}

/// A map of the tests' realm and tables, as the server starts one for the tests'
/// connections, with no player and no spawn: the map `map_id` running as `run`.
pub fn empty_map_of_world(map map_id: MapId, run run: Int) -> map.State {
  map.new(
    map.Settings(
      map: map_id,
      incarnation: run,
      realm_id: settings().realm_id,
      tables: settings().tables,
      spawns: spawn.no_spawns(),
      summons: spawn_support.summon_checks(),
      kinds: Kinds(
        default: Kind(
          respawn_ms: 60_000,
          attack_spell4_id: Spell4Id(5649),
          alternate_spell4_ids: [],
          attack_interval_ms: 1500,
          guard: option.None,
          specials: [],
        ),
        no_strike: set.new(),
        by_creature: dict.new(),
      ),
      numbers: spawn_support.numbers,
      idle_stop_ms: 60_000,
      sweep_ms: 10_000,
      creature_sets: creature_set.none(),
      event_records: [],
    ),
  )
}

/// The map's answer to the join the connection asked, which the real map gives:
/// the ask is stepped through a map of the tests' realm and tables with four
/// other players (`mapped`).
pub fn map_answer(taken: ConnectionStep(Request)) -> map_message.Outgoing {
  mapped(map_state: map_with_four_players(), taken:).1
}

/// The map's answer to a join of the tests' player, for the tests that need an
/// answer and read nothing in it.
pub fn a_join_answer() -> map_message.Outgoing {
  map_answer(joining().1)
}

/// The connection after the map took `character`: the burst is written.
pub fn entered_as(
  character: store.Character,
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_from(in_character_select: in_select(), character:)
}

/// `in_character_select` after the map took `character`: the burst is written.
pub fn entered_from(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_saved(in_character_select:, character:, saved_health: None)
}

/// `in_character_select` after a camp, the map that took the player once taking it again:
/// the address it answers is the next one the real map issues, `own_address_again`.
pub fn entered_again_from(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_again_holding(
    in_character_select:,
    character:,
    saved_experience: None,
  )
}

/// `entered_again_from` for a character whose last save kept this experience (`None` for none).
pub fn entered_again_holding(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  saved_experience saved_experience: Option(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_holding_in(
    map_state: map_after_a_stay(),
    in_character_select:,
    character:,
    saved_experience:,
  )
}

/// `in_character_select` after the store gave `character` with the health its
/// last save kept and the map took it: the burst is written.
pub fn entered_saved(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  saved_health saved_health: Option(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) =
    joining_saved(in_character_select:, character:, saved_health:)
  map_joined(state:, taken:)
}

/// `in_character_select` after the store gave `character` with the experience its
/// last save kept and the map took it: the burst is written.
pub fn entered_holding(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  saved_experience saved_experience: Option(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_holding_in(
    map_state: map_with_four_players(),
    in_character_select:,
    character:,
    saved_experience:,
  )
}

/// `entered_holding` for the map `map_state` that takes the character.
pub fn entered_holding_in(
  map_state map_state: map.State,
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  saved_experience saved_experience: Option(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) =
    joining_holding(
      in_character_select:,
      character:,
      saved_health: None,
      saved_experience:,
      quests: [],
    )
  let answer_of = mapped(map_state:, taken:).1
  answer(state:, taken:, outcome: step.Answer(FromGame(FromMap(answer_of))))
}

/// `in_character_select` after the store gave `character` holding this rested pool, saved this
/// many seconds before the entry, and the map took it: the burst is written.
pub fn entered_after_rest(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  rest_experience rest_experience: Int,
  seconds_away seconds_away: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_after_the_load(
    in_character_select:,
    character:,
    friendships: [],
    rest_experience:,
    seconds_away:,
  )
}

/// The tests' connection in character select after the store gave the tests' character holding
/// these ignore and rival entries and the map took it: the burst is written.
pub fn entered_holding_friendships(
  friendships friendships: List(store.HeldFriendship),
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_after_the_load(
    in_character_select: in_select(),
    character: world_character(),
    friendships:,
    rest_experience: 0,
    seconds_away: 0,
  )
}

fn entered_after_the_load(
  in_character_select in_character_select: game_connection.State,
  character character: store.Character,
  friendships friendships: List(store.HeldFriendship),
  rest_experience rest_experience: Int,
  seconds_away seconds_away: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) =
    joining_holding_rested(
      in_character_select:,
      character:,
      saved_health: None,
      saved_experience: None,
      quests: [],
      items: world_entry_support.novice_items(character:),
      currencies: [],
      action_sets: no_action_sets(),
      reputations: [],
      friendships:,
      account_currencies: [],
      residence: None,
      rest_experience:,
      seconds_away:,
      return_place: None,
      copy: None,
      decor: [],
    )
  let answer_of = mapped(map_state: map_with_four_players(), taken:).1
  answer(state:, taken:, outcome: step.Answer(FromGame(FromMap(answer_of))))
}

/// The tests' connection in character select after the store gave `character`, with the
/// experience its last save kept and these held items, and the map took it.
pub fn entered_with_items(
  character character: store.Character,
  saved_experience saved_experience: Option(Int),
  items items: List(store.HeldItem),
) -> game_connection.State {
  let #(state, taken) =
    joining_holding_items(
      in_character_select: in_select(),
      character:,
      saved_health: None,
      saved_experience:,
      quests: [],
      items:,
    )
  map_joined(state:, taken:).0
}

/// The connection after the store gave the tests' character these quest rows and
/// the map took it: the burst is written.
pub fn entered_with_quests(
  quests quests: List(store.QuestRow),
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_under(settings: settings(), character: world_character(), quests:)
}

/// The tests' connection in the world after the store gave `character` these quest rows and
/// this residence and the map took it: the burst is written.
pub fn entered_residing(
  character character: store.Character,
  quests quests: List(store.QuestRow),
  residence residence: store.HeldResidence,
) -> #(game_connection.State, ConnectionStep(Request)) {
  residing(
    character:,
    quests:,
    residence:,
    return_place: None,
    decor: [],
    currencies: [],
    account_currencies: [],
  )
}

/// `entered_residing` of no quests for a character whose store also holds the place it left
/// for a plot.
pub fn entered_returning(
  character character: store.Character,
  residence residence: store.HeldResidence,
  return_place return_place: Place,
) -> #(game_connection.State, ConnectionStep(Request)) {
  residing(
    character:,
    quests: [],
    residence:,
    return_place: Some(return_place),
    decor: [],
    currencies: [],
    account_currencies: [],
  )
}

fn residing(
  character character: store.Character,
  quests quests: List(store.QuestRow),
  residence residence: store.HeldResidence,
  return_place return_place: Option(Place),
  decor decor: List(store.HeldDecor),
  currencies currencies: List(store.HeldCurrency),
  account_currencies account_currencies: List(store.HeldAccountCurrency),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) =
    joining_holding_rested(
      in_character_select: in_select(),
      character:,
      saved_health: None,
      saved_experience: None,
      quests:,
      items: world_entry_support.novice_items(character:),
      currencies:,
      action_sets: no_action_sets(),
      reputations: [],
      friendships: [],
      account_currencies:,
      residence: Some(residence),
      rest_experience: 0,
      seconds_away: 0,
      return_place:,
      copy: None,
      decor:,
    )
  map_joined(state:, taken:)
}

/// The player in the world on its plot, holding this residence and its decor, this money and
/// these account totals.
pub fn entered_decorating(
  character character: store.Character,
  residence residence: store.HeldResidence,
  decor decor: List(store.HeldDecor),
  currencies currencies: List(store.HeldCurrency),
  account_currencies account_currencies: List(store.HeldAccountCurrency),
) -> #(game_connection.State, ConnectionStep(Request)) {
  residing(
    character:,
    quests: [],
    residence:,
    return_place: None,
    decor:,
    currencies:,
    account_currencies:,
  )
}

/// The connection made with these settings after the store gave `character` these quest
/// rows and the map took it: the burst is written.
pub fn entered_under(
  settings settings: game_connection.Settings,
  character character: store.Character,
  quests quests: List(store.QuestRow),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) =
    joining_holding(
      in_character_select: in_select_from(accepted(settings).0),
      character:,
      saved_health: None,
      saved_experience: None,
      quests:,
    )
  map_joined(state:, taken:)
}

/// The connection after the store gave the tests' character exactly these items and
/// quest rows and the map took it.
pub fn entered_with_items_and_quests(
  items items: List(store.HeldItem),
  quests quests: List(store.QuestRow),
) -> game_connection.State {
  let #(state, taken) =
    joining_holding_items(
      in_character_select: in_select(),
      character: world_character(),
      saved_health: None,
      saved_experience: None,
      quests:,
      items:,
    )
  map_joined(state:, taken:).0
}

/// The connection in the world, with its burst taken, for a character whose
/// store holds these items.
pub fn in_world_holding(
  items items: List(store.HeldItem),
) -> game_connection.State {
  let #(state, taken) =
    joining_holding_items(
      in_character_select: in_select(),
      character: world_character(),
      saved_health: None,
      saved_experience: None,
      quests: [],
      items:,
    )
  map_joined(state:, taken:).0
}

/// The tests' player's health at full: 736, the Engineer's level 1 maximum
/// (`player.level1_base_health`: CreatureLevel row 1's 135.97 and the Novice
/// armor's 600).
pub const full_health = 736

/// The stream of the unit the tests' map gives the player, which a draw of the unit takes from
/// (`genesis_prime/platform/random`): the sub-seed of the connection's seed (`support.seed(1)`) for the
/// label of the connection's first unit start (`stream_label`), as the unit starts it.
pub fn unit_stream() -> random.Random {
  random.new(seed: random.sub_seed(
    random.new(seed: support.seed(1)),
    label: unit_state.stream_label(stay: 1),
  ))
}

/// The connection after the map took the player: the burst is written.
pub fn entered() -> #(game_connection.State, ConnectionStep(Request)) {
  entered_as(world_character())
}

/// The connection in the world, with its burst taken.
pub fn in_world() -> game_connection.State {
  entered().0
}

/// The connection in the world whose unit is `entered`, which takes the tests' player's address
/// so that what the tests send the player reaches it.
pub fn in_world_holding_unit(
  entered entered: unit_state.State,
) -> game_connection.State {
  unit_driver.with_unit(state: in_world(), change: fn(unit) {
    unit_state.State(..entered, address: unit.address)
  })
}

/// The connection in the world as a map other than the tests' answered its join: `address` is
/// the one that map issued the player, the one its messages for the player name.
pub fn in_world_at(address address: UnitAddress) -> game_connection.State {
  let #(state, taken) = joining()
  let assert map_message.Joined(
    unit:,
    loadout:,
    incarnation:,
    clock_origin_ms:,
    ..,
  ) = map_answer(taken)
    as "the map takes the player"
  answer(
    state:,
    taken:,
    outcome: step.Answer(
      FromGame(
        FromMap(
          map_message.Joined(
            unit:,
            loadout:,
            address:,
            incarnation:,
            clock_origin_ms:,
            buildings: [],
          ),
        ),
      ),
    ),
  ).0
}

/// The connection in the world of an Exile, with its burst taken: the character
/// of `in_world` (a Dominion one) with the Exile faction.
pub fn in_world_as_exile() -> game_connection.State {
  in_world_as_exile_holding(quests: [])
}

/// The connection in the world of an Exile, with its burst taken, whose log holds
/// these quests.
pub fn in_world_as_exile_holding(
  quests quests: List(store.QuestRow),
) -> game_connection.State {
  let #(state, taken) =
    joining_holding(
      in_character_select: in_select(),
      character: Character(
        ..world_character(),
        faction_id: faction_level.exile_faction,
      ),
      saved_health: None,
      saved_experience: None,
      quests:,
    )
  map_joined(state:, taken:).0
}

/// The connection in the world, with its burst taken, made with the
/// development chat commands on.
pub fn in_world_with_dev_commands() -> game_connection.State {
  entered_from(
    in_character_select: in_select_from(
      accepted(settings_with_dev_commands()).0,
    ),
    character: world_character(),
  ).0
}

/// The connection in the world of an Exile, with its burst taken, made with these
/// vendors.
pub fn in_world_stocking(vendors vendors: Vendors) -> game_connection.State {
  entered_from(
    in_character_select: in_select_from(
      accepted(Settings(..settings(), vendors:)).0,
    ),
    character: Character(
      ..world_character(),
      faction_id: faction_level.exile_faction,
    ),
  ).0
}

/// `in_world_stocking`'s Exile, whose store holds `credits` credits for it.
pub fn in_world_stocking_holding_credits(
  vendors vendors: Vendors,
  credits credits: Int,
) -> game_connection.State {
  in_world_stocking_holding(vendors:, credits:, items: [])
}

/// `in_world_stocking`'s Exile, whose store holds `credits` credits and, besides the
/// Novice set, these `items` for it.
pub fn in_world_stocking_holding(
  vendors vendors: Vendors,
  credits credits: Int,
  items items: List(store.HeldItem),
) -> game_connection.State {
  entered_stocking_holding(
    in_character_select: in_select_from(
      accepted(Settings(..settings(), vendors:)).0,
    ),
    credits:,
    items:,
  )
}

/// `in_character_select` after the store gave its Exile `credits` credits and, besides the
/// Novice set, these `items`, and the map took it: the burst is written, and the vendors are
/// those of the connection's settings.
pub fn entered_stocking_holding(
  in_character_select in_character_select: game_connection.State,
  credits credits: Int,
  items items: List(store.HeldItem),
) -> game_connection.State {
  entered_stocking_with_quests(
    in_character_select:,
    credits:,
    items:,
    quests: [],
  )
}

/// `entered_stocking_holding` for a character whose log holds these quest rows.
pub fn entered_stocking_with_quests(
  in_character_select in_character_select: game_connection.State,
  credits credits: Int,
  items items: List(store.HeldItem),
  quests quests: List(store.QuestRow),
) -> game_connection.State {
  let character =
    Character(..world_character(), faction_id: faction_level.exile_faction)
  let #(state, taken) = playing_from(in_character_select:, character_id: 42)
  let #(state, taken) =
    answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(
          ForWorld(CharacterLoaded(
            character,
            character_support.epoch(1),
            None,
            None,
            list.append(world_entry_support.novice_items(character:), items),
            [],
            quests,
            [HeldCurrency(currency_type_id: 1, amount: credits)],
            limited_action_set.rows(saved: limited_action_set.none()),
            [],
            [],
            collected: [],
            reward_tracks: [],
            bind_point_id: 0,
            account_currencies: [],
            tradeskills: [],
            current_craft: None,
            talent_picks: [],
            hidden_centres: [],
            achievements: [],
            path_missions: [],
            path_rewards: [],
            titles: [],
            materials: [],
            daily_login: store.no_daily_login,
            taxi_nodes: [],
            generic_unlocks: [],
            account_items: [],
            account_entitlements: [],
            own_status: store.no_own_status,
            friendships: [],
            friend_cards: [],
            neighbours: [],
            privacy: residence_privacy_level.Public,
            residence: None,
            decor: [],
            rest_experience: 0,
            path_experience: character_support.no_path_experience,
            unlocked_paths: character_support.only_its_own_path(character:),
            path_changed_at: None,
            saved_at_unix_ms: world_entry_support.saved_at_entry(),
            return_place: None,
            copy: None,
          )),
        ),
      ),
    )
  map_joined(state:, taken:).0
}

/// The client's 0x00BE for the stock position and the quantity of lots (`vendor_purchase`),
/// read by the connection in the world.
pub fn purchase_requested(
  state state: game_connection.State,
  unique_id unique_id: Int,
  quantity quantity: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Ok(body) =
    vendor_purchase.encode(VendorPurchase(unique_id:, quantity:))
    as "a unique id and a quantity of 32 bits fit the message"
  read(state:, bytes: world_message(message_id: 0x00BE, body:))
}

/// The client's 0x00BB for the buyback entry with this id (`vendor_purchase`), read by the
/// connection in the world.
pub fn buyback_requested(
  state state: game_connection.State,
  buyback_id buyback_id: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Ok(body) = vendor_buyback.encode(VendorBuyback(buyback_id:))
    as "a buyback id of 32 bits fits the message"
  read(state:, bytes: world_message(message_id: 0x00BB, body:))
}

/// The client's 0x0166 for `quantity` of the stack at a place (`vendor_sale`), read by the
/// connection in the world.
pub fn sale_requested(
  state state: game_connection.State,
  place place: item_place.ItemPlace,
  quantity quantity: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Ok(body) = vendor_sale.encode(VendorSale(place:, quantity:))
    as "a place and a quantity of 32 bits fit the message"
  read(state:, bytes: world_message(message_id: 0x0166, body:))
}

/// The ask of a `!summon` line of the tests' player: the run of the map that
/// took the player, 77 (`incarnation`), with the connection's id, the
/// Creature2 id and the level the line named, if any.
pub fn summon_asked(
  creature2_id creature2_id: Int,
  level level: Option(Int),
) -> Request {
  AskGame(AskMapRun(
    map: camp_map(),
    incarnation:,
    message: Summon(
      unit: own_address(),
      creature_id: Creature2Id(creature2_id),
      level:,
    ),
  ))
}

/// The 0x262 among the burst, decoded.
pub fn player_in(taken: ConnectionStep(Request)) -> UnitCreatePlayer {
  game_client.unit_create_player_in(frames: heard(taken:, cipher: keyed()))
}

/// A 0x1c3 on (type, 0) inside 0x038C, as the client sends it, with slot 1.
pub fn chat_line_message(type_id type_id: Int, text text: String) -> BitArray {
  chat_line_with(type_id:, text:, message_id: 1)
}

pub fn chat_line_with(
  type_id type_id: Int,
  text text: String,
  message_id message_id: Int,
) -> BitArray {
  chat_line_on(type_id:, channel_id: 0, text:, message_id:)
}

/// A 0x1c3 on the channel (type, id) inside 0x038C, as the client sends it.
pub fn chat_line_on(
  type_id type_id: Int,
  channel_id channel_id: Int,
  text text: String,
  message_id message_id: Int,
) -> BitArray {
  chat_line_formatted(type_id:, channel_id:, text:, formats: [], message_id:)
}

/// `chat_line_on` with these formats over the text.
pub fn chat_line_formatted(
  type_id type_id: Int,
  channel_id channel_id: Int,
  text text: String,
  formats formats: List(ChatFormat),
  message_id message_id: Int,
) -> BitArray {
  let assert Ok(body) =
    send_chat_line.encode(SendChatLine(
      channel_type: type_id,
      channel_id:,
      text: bit_stream.utf16_units(text),
      formats:,
      chat_message_id: message_id,
    ))
  world_message(message_id: send_chat_line.message_id, body:)
}

/// The text of each system line the step writes, in order.
pub fn system_lines(taken taken: ConnectionStep(Request)) -> List(String) {
  list.filter_map(heard(taken:, cipher: keyed()), fn(frame) {
    case frame.message_id == chat_line.message_id {
      False -> Error(Nil)
      True -> {
        let assert Ok(line) = chat_line.decode(frame.body)
        assert line.channel_type == 2 && line.channel_id == 0
          as "chat.system_line: channel type 2"
        assert line.sender_name == "" && line.unit_id == 0
          as "chat.system_line: no speaker"
        let assert Ok(text) = bit_stream.from_utf16(line.text)
        Ok(text)
      }
    }
  })
}

/// A world message as the client sends it: inside 0x038C, whose first byte is
/// the 5-bit value 3 of SendWorldMessage (opcode.0x38c), under the session key.
pub fn world_message(
  message_id message_id: Int,
  body body: BitArray,
) -> BitArray {
  keyed_message(
    message_id: 0x038C,
    body: game_client.world_body(kind: 3, message_id:, body:),
  )
}

/// The client's 0x07EA of the unit and kind (`interaction_request`), read by the
/// connection in the world.
pub fn interaction_requested(
  state state: game_connection.State,
  unit_id unit_id: Int,
  kind kind: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Ok(body) =
    interaction_request.encode(InteractionRequest(unit_id:, kind:))
    as "a unit id and a 7-bit kind fit the message"
  read(state:, bytes: world_message(message_id: 0x07EA, body:))
}

pub fn move_message(message_id: Int) -> BitArray {
  keyed_message(message_id:, body: <<0, 0, 0, 0>>)
}

/// 0x637 holding `commands`, as the client writes it, under the session key.
pub fn moves_message(
  commands: List(movement_command.MovementCommand),
) -> BitArray {
  world_message(
    message_id: 0x0637,
    body: game_client.moves_body(client_clock: 0x1234, commands:),
  )
}

/// A place in World 3460, zone 6009, as `world_character()` has.
pub fn standing_at(x x: Float, y y: Float, z z: Float) -> Place {
  place_support.at(world_id: 3460, world_zone_id: 6009, x:, y:, z:)
}

/// Where `world_character()` is saved: the place of WorldLocation2 row 51596.
pub fn entry_place() -> Place {
  standing_at(x: 29.128599166870117, y: -853.87158203125, z: -560.18798828125)
}

/// The ask of a save of the tests' player at full health: the account and
/// character of the tests' connection, the epoch its load gave, the save's
/// number and the place, the full health (`full_health`) and the level 1 the
/// character has with the 0 experience that is the least of level 1 (XpPerLevel
/// ID 1's minXpForLevel, `opcode.0x25e.safe_body`).
pub fn save_asked(sequence sequence: Int, place place: Place) -> Request {
  save_asked_keeping(sequence:, place:, health: Some(full_health))
}

/// The same with the health the save keeps: `None` for none.
pub fn save_asked_keeping(
  sequence sequence: Int,
  place place: Place,
  health health: Option(Int),
) -> Request {
  save_asked_wearing(sequence:, place:, health:, lost: 0)
}

/// The save of a player that died once in the world and has not come back: health 0, and
/// the death's point of durability on each item of its novice gear.
pub fn save_asked_after_a_death(
  sequence sequence: Int,
  place place: Place,
) -> Request {
  save_asked_wearing(sequence:, place:, health: Some(0), lost: 1)
}

/// The save of the tests' player with its novice gear (`world_entry_support.novice_items`):
/// each item that holds durability is held by the save at the points lost given.
fn save_asked_wearing(
  sequence sequence: Int,
  place place: Place,
  health health: Option(Int),
  lost lost: Int,
) -> Request {
  AskStore(
    Move(SavePlace(
      account_id: AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
      save_sequence: sequence,
      saved_at_unix_ms: world_entry_support.saved_at_entry(),
      place:,
      health:,
      experience: 0,
      rest_experience: 0,
      path_experience: character_support.no_path_experience,
      level: 1,
      quests: [],
      action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      daily_login: world_entry_support.daily_login_at_entry,
      return_place: None,
      copy: None,
      wear: list.map([1, 2, 3, 4, 5, 7], fn(item_guid) {
        store.DurabilityChange(item_guid:, lost:)
      }),
    )),
  )
}

/// The store's answer that a place was saved.
pub fn place_saved() -> Outcome(Answer) {
  step.Answer(FromStore(ForMove(PlaceSaved)))
}

/// The store's answer to a save of the place, whatever it says.
pub fn move_answered(answer answer: store.MoveAnswer) -> Outcome(Answer) {
  step.Answer(FromStore(ForMove(answer)))
}

/// The connection after the client moved the player to x, y, z.
pub fn moved_to(
  state state: game_connection.State,
  x x: Float,
  y y: Float,
  z z: Float,
) -> game_connection.State {
  read(state:, bytes: moves_message([game_client.position_command(x:, y:, z:)])).0
}

/// The outcomes in which a store ask gets no answer, for a save.
pub fn no_answers() -> List(Outcome(Answer)) {
  [
    step.Answer(FromStore(Unavailable)),
    NotRunning,
    NoAnswerInTime,
    EndedBeforeAnswer,
  ]
}

/// A message the client's code never sends, with what makes it so.
pub fn refused_messages() -> List(#(BitArray, String)) {
  [
    #(
      world_message(message_id: 0x063B, body: <<3, 0, 0, 0>>),
      "a move speed setting above 2",
    ),
    ..refused_moves()
  ]
}

/// A 0x637 the client's code never sends, with what makes it so
/// (`movement_command.position_bound` and the commands' records).
pub fn refused_moves() -> List(#(BitArray, String)) {
  let not_a_number = 0x7FC00000
  let infinity = 0x7F800000
  let position_of = fn(x, y, z) {
    movement_command.Position(UnitPositionCommand(x:, y:, z:, blends: 0))
  }
  let zero = 0
  let one = 0x3F800000
  [
    #(
      moves_message([position_of(not_a_number, one, one)]),
      "a position that is not a number",
    ),
    #(moves_message([position_of(one, infinity, one)]), "a height of infinity"),
    #(moves_message([position_of(zero, 0xFF800000, zero)]), "minus infinity"),
    #(
      moves_message([game_client.position_command(x: 0.0, y: -2048.5, z: 0.0)]),
      "a height below -2048",
    ),
    #(
      moves_message([
        movement_command.Rotation(MovementRotation(
          yaw: one,
          pitch: not_a_number,
          roll: one,
          blends: 0,
        )),
      ]),
      "a rotation that is not a number",
    ),
    #(
      moves_message([
        movement_command.StateFlags(MovementStateFlags(flags: 0x40000)),
      ]),
      "state flags above 0x3ffff",
    ),
    #(
      moves_message([movement_command.Mode(MovementMode(mode: 2))]),
      "a mode other than 0, 1 and 3",
    ),
    #(
      moves_message([
        movement_command.FacePoint(MovementFacePoint(
          x: zero,
          y: zero,
          z: zero,
          blends: 0,
        )),
      ]),
      "a kind the client never sends (opcode.0x637.sent_kinds)",
    ),
    #(
      moves_message([
        movement_command.Kind3(MovementKind3(
          times: [1],
          points: [MovementFloatVector(x: zero, y: zero, z: zero)],
          path_type: 1,
          time_offset: 0,
          blends: 0,
        )),
      ]),
      "a flight path of a type the client never writes (opcode.0x637.kinds_3_to_6)",
    ),
    #(
      moves_message([
        game_client.position_command(x: 99.0, y: 99.0, z: 99.0),
        position_of(one, not_a_number, one),
      ]),
      "a refused command after a good one, of which nothing is kept",
    ),
  ]
}

/// The answers a save never gets: those of another group of asks.
pub fn answers_to_other_asks() -> List(Outcome(Answer)) {
  [
    step.Answer(FromStore(ForSelect(Listed([], [])))),
    step.Answer(FromStore(ForWorld(NotTheAccounts))),
    step.Answer(FromHandOff(NoHolder)),
    step.Answer(FromSessions(Claimed)),
    step.Answer(FromGame(FromMap(a_join_answer()))),
  ]
}

pub fn taken_over() -> Event(ConnectionEvent(Message, Answer)) {
  OwnEvent(Woken(message: SentBySessions(message: TakenOver)))
}

/// A connection in character select with its list shown, which Sessions' end
/// finds with state to keep.
pub fn in_select_with_a_list() -> game_connection.State {
  listed(characters: []).0
}

/// The connection `held` after Sessions ended and the wait ran out: the claim
/// is out again.
pub fn claiming_again(
  held: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, _) =
    feed(state: held, event: WatchEnded(WatchId(1), step.Crashed))
  let #(state, taken) = feed(state:, event: OwnEvent(TimerFired(TimerId(1))))
  assert ask_request(taken) == claim_ask()
  #(state, taken)
}

/// 0xBF inside 0x038C: one bit, 1 to start a camp and 0 to cancel it
/// (opcode.0xbf).
pub fn camp_request_message(start: Bool) -> BitArray {
  world_message(message_id: 0x00BF, body: case start {
    True -> <<1>>
    False -> <<0>>
  })
}

/// 0xC0 inside 0x038C: its body is empty (opcode.0xc0).
pub fn camp_finished_message() -> BitArray {
  world_message(message_id: 0x00C0, body: <<>>)
}

/// The connection with the player's camp running, its 0x92 written.
pub fn camping() -> game_connection.State {
  read(state: in_world(), bytes: camp_request_message(True)).0
}

/// The connection after 0xC0 of a running camp: the save is asked.
pub fn saving_the_camp() -> #(game_connection.State, ConnectionStep(Request)) {
  read(state: camping(), bytes: camp_finished_message())
}

/// The connection after the camp's save was answered: the map's run is asked
/// to let the player leave.
pub fn leaving_the_map() -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) = saving_the_camp()
  answer(state:, taken:, outcome: place_saved())
}

/// The ask of the player's leave: the run of the map that took the player, 77
/// (`incarnation`), with the connection's id.
pub fn leave_asked() -> Request {
  leave_asked_from(map: camp_map())
}

/// The ask of the leave of a player the map `map` took, for a player who joined
/// another world than the tests' camp.
pub fn leave_asked_from(map map: MapId) -> Request {
  AskGame(AskMapRun(map:, incarnation:, message: Leave(unit: own_address())))
}

/// The ask of the leave of a player the map `map` took when the tests' player joined it itself
/// (`entered_holding_in`): its address names that map, where `leave_asked_from`'s is the camp's.
pub fn leave_asked_in(map map: MapId) -> Request {
  AskGame(AskMapRun(
    map:,
    incarnation:,
    message: Leave(unit: unit_address.issue(
      map:,
      incarnation:,
      number: 5,
      rank: 1,
    )),
  ))
}

/// The connection after the map answered `Left`: 0x594 is written and the
/// client is in character select.
pub fn camped_out() -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) = leaving_the_map()
  answer(state:, taken:, outcome: step.Answer(FromGame(FromMap(Left))))
}

/// The frames the step writes, as the client reads them, opened under the keyed
/// cipher.
pub fn written(taken taken: ConnectionStep(Request)) -> List(Frame) {
  heard(taken:, cipher: keyed())
}

/// The Spell4 id of each `spell_started` (0x07FF) among the frames, in order.
pub fn started_spells(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == spell_started.message_id {
      True -> {
        let assert Ok(start) = spell_started.decode(frame.body)
          as "a spell_started decodes"
        Ok(start.spell4_id)
      }
      False -> Error(Nil)
    }
  })
}

/// Spell4 80529, "Sprint - Tier 2": the cast a living player starts out of combat at the default
/// Sprint setting, which a begin's frames hold after the cast of the class's passive and of the
/// worn items.
pub const sprint_spell = 80_529

/// The item level of each `spell_started` (0x07FF) among the frames, in order, with the Spell4
/// id of its spell: what the start tells the client's buff tooltip in place of the player's level
/// (`opcode.0x7ff.caster_item_level`).
pub fn started_item_levels(frames frames: List(Frame)) -> List(#(Int, Int)) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == spell_started.message_id {
      True -> {
        let assert Ok(start) = spell_started.decode(frame.body)
          as "a spell_started decodes"
        Ok(#(start.spell4_id, start.caster_item_level))
      }
      False -> Error(Nil)
    }
  })
}

/// The stealth bits of each `unit_stealth` (0x08F5) among the frames, in order.
pub fn stealth_bits(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == unit_stealth.message_id {
      True -> {
        let assert Ok(change) = unit_stealth.decode(frame.body)
          as "a unit_stealth decodes"
        Ok(change.stealthed)
      }
      False -> Error(Nil)
    }
  })
}

/// The message ids from the first frame with this id on, that frame included.
pub fn from_id(frames frames: List(Frame), id id: Int) -> List(Int) {
  list.drop_while(cast_support.ids(frames:), fn(found) { found != id })
}

/// News of the unit `unit_id` as its owner's connection sends it, for the tests'
/// player's first stay.
pub fn news_sent_by_a_peer(
  unit_id unit_id: Int,
  news news: News,
) -> Event(ConnectionEvent(Message, Answer)) {
  sent_by_a_peer(news_of(unit_id:, news:))
}

/// The items of the snapshots a step tells the map, in order: what the player's connection
/// builds for each viewer the map names, for the map to relay.
pub fn snapshot_items(taken: ConnectionStep(Request)) -> List(PeerNews) {
  list.flat_map(told_the_map(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        request: connection_exchange.AskGame(exchange.TellMap(told: map_message.PlayerSnapshot(
          burst:,
          ..,
        ))),
        ..,
      )) -> burst
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop -> []
    }
  })
}

/// The `unit_create_player` (0x0262) the tests' player's connection builds for the arriving
/// viewer connection `viewer`: the first item of the snapshot it tells the map, taken from the
/// state (a player in combat adds its 0x89A after it).
pub fn created_for(
  state state: game_connection.State,
  viewer viewer: Int,
) -> UnitCreatePlayer {
  let assert [PeerNews(news: Appeared(unit:, ..), ..), ..] =
    snapshot_items(
      feed(
        state:,
        event: sent_by_the_map(SeenBy(
          by: viewer_address(viewer),
          unit_id: viewer_unit_id(viewer),
          generation: viewer_sight(viewer),
        )),
      ).1,
    )
    as "the player's connection builds the arriving viewer its unit_create_player"
  without_the_sprint_cast(unit:)
}

/// The `unit_create_player` (0x0262) the tests' player's connection builds for the arriving viewer
/// connection `viewer` at the monotonic time `ms`.
pub fn created_at(
  state state: game_connection.State,
  viewer viewer: Int,
  ms ms: Int,
) -> UnitCreatePlayer {
  let #(_, taken) =
    at(
      state:,
      ms:,
      event: sent_by_the_map(SeenBy(
        by: viewer_address(viewer),
        unit_id: viewer_unit_id(viewer),
        generation: viewer_sight(viewer),
      )),
    )
  let assert [PeerNews(news: Appeared(unit:, ..), ..)] = snapshot_items(taken)
    as "the player's connection builds the arriving viewer its unit_create_player"
  without_the_sprint_cast(unit:)
}

/// The unit without the sprint's cast in its list of live casts: a player out of combat at the
/// default Sprint setting holds that cast, and the tests of other casts read the list without it.
pub fn without_the_sprint_cast(
  unit unit: UnitCreatePlayer,
) -> UnitCreatePlayer {
  UnitCreatePlayer(
    ..unit,
    tail: UnitCreateTail(
      ..unit.tail,
      casts: list.filter(unit.tail.casts, fn(cast) {
        cast.spell4_id != sprint_spell
      }),
    ),
  )
}

/// A viewer connection that shows the unit 9.
pub fn viewer_showing_unit_9() -> game_connection.State {
  feed(state: in_world(), event: event_of(Appears)).0
}

/// The results of the cast refusals (0x7fc) the step writes, in order.
pub fn refusal_results(
  taken taken: ConnectionStep(Request),
) -> List(cast_result.CastResult) {
  decoded(
    heard(taken:, cipher: keyed()),
    spell_cast_refused.message_id,
    spell_cast_refused.decode,
  )
  |> list.map(fn(refused) { refused.result })
}

/// A play entry's ids for a character the tests' store answers with no tradeskill: no 0x856. The
/// real store's load always holds Cooking, so its entry is `game_client.world_entry_written_ids`.
pub fn entry_ids_with_no_tradeskill() -> List(Int) {
  list.filter(game_client.world_entry_written_ids(), fn(id) {
    id != professions_list.message_id
  })
}

/// The messages the step writes, as the client reads them.
pub fn written_ids(taken: ConnectionStep(Request)) -> List(Int) {
  list.map(heard(taken:, cipher: keyed()), fn(frame) { frame.message_id })
}

/// The map's answer to the ask in the step, from the map's rule: `map_state`
/// takes the ask's message as the map's caller 1 and answers it.
pub fn mapped(
  map_state map_state: map.State,
  taken taken: ConnectionStep(Request),
) -> #(map.State, map_message.Outgoing) {
  let #(map_state, outgoing, _) = mapped_logging(map_state:, taken:)
  #(map_state, outgoing)
}

/// `mapped`, with the log lines the map wrote for the ask.
pub fn mapped_logging(
  map_state map_state: map.State,
  taken taken: ConnectionStep(Request),
) -> #(map.State, map_message.Outgoing, List(step.LogLine)) {
  let message = case ask_request(taken) {
    AskGame(AskMap(message:, ..))
    | AskGame(AskMapRun(message:, ..))
    | AskGame(exchange.AskRunning(message:, ..)) -> message
    AskStore(..)
    | AskHandOff(..)
    | AskSessions(..)
    | connection_exchange.AskGame(exchange.TellMap(..))
    | connection_exchange.AskGame(exchange.TellMove(..))
    | connection_exchange.AskGame(exchange.TellUnit(..))
    | AskGame(TellChat(..))
    | AskGame(exchange.TellFriend(..))
    | AskGame(exchange.TellGroups(..))
    | AskGame(exchange.TellGuilds(..))
    | AskGame(exchange.TellChannels(..))
    | AskGame(exchange.TellGroupPeer(..))
    | AskGame(exchange.TellGuildPeer(..))
    | AskGame(exchange.TellTrades(..))
    | AskGame(exchange.TellTrader(..))
    | AskGame(exchange.TellWhoIndex(..))
    | AskGame(exchange.ReadWho(..))
    | connection_exchange.AskGame(exchange.AskPresence(..))
    | connection_exchange.AskGame(exchange.AskFriends(..))
    | connection_exchange.AskGame(exchange.AskTrades(..))
    | connection_exchange.AskGame(exchange.AskGuilds(..)) ->
      panic as "the step ends in an ask of the map: a store, hand-off or Sessions ask, the registry's presence ask, or a tell, is none"
  }
  let #(map_state, mapped) =
    map_started(
      map_state,
      support.input(OwnEvent(step.Asked(caller: CallerId(1), message:))),
    )
  let assert [#(CallerId(1), outgoing)] = support.replies(mapped)
    as "the map answers the ask once, to its caller"
  #(map_state, outgoing, support.logs(mapped))
}

/// The ask of the map `request`, with the start and the stamp its join carries replaced by `join_support.start()` and
/// `join_support.stamp()`:
/// the start the connection builds is of the character it plays, whose every field
/// `world_entry_start_test` checks against the rows; a test of the ask's other fields compares
/// the rest.
pub fn without_start(request request: Request) -> Request {
  case request {
    AskGame(AskMap(map:, message: Join(..) as join)) ->
      AskGame(AskMap(
        map:,
        message: Join(
          ..join,
          start: join_support.start(),
          stamp: join_support.stamp(),
        ),
      ))
    AskGame(AskMapRun(map:, incarnation:, message: Join(..) as join)) ->
      AskGame(AskMapRun(
        map:,
        incarnation:,
        message: Join(
          ..join,
          start: join_support.start(),
          stamp: join_support.stamp(),
        ),
      ))
    other -> other
  }
}

/// The map's step on `input`, then, when it started a unit, the step that takes the unit's start,
/// which is the step the join's answer and sends come from.
pub fn map_started(
  state state: map.State,
  input input: step.Input(step.ServiceEvent(map_message.Message, step.NoAnswer)),
) -> #(map.State, step.QuietServiceStep(map_message.Outgoing)) {
  let #(state, first) = map.step(state, input)
  spawns.with_unit_started(state:, first:, take: fn(state, event) {
    map.step(state, support.input(event))
  })
}

/// A message sent to the unit `address` of the tests' player.
pub fn for_unit(
  address address: UnitAddress,
  sent sent: exchange.StaySent,
) -> Event(ConnectionEvent(Message, Answer)) {
  unit_driver.event(to_unit: unit_driver.Sent(address:, sent:))
}

/// The event of a send of the map or a creature to a unit, as `world_support` hands it to a
/// stand-in: for the unit it names.
pub fn event_of_the_stand_in(
  message message: world_support.Message,
) -> Event(ConnectionEvent(Message, Answer)) {
  case message {
    world_support.ForUnit(address:, sent:) -> for_unit(address:, sent:)
    world_support.Marker -> panic as "a marker is no send to a unit"
  }
}

/// The same message as `event`, sent to the tests' player's first unit, for
/// its second: the address of its next join, after a camp or the Holocrypt.
pub fn in_second_unit(
  event: Event(ConnectionEvent(Message, Answer)),
) -> Event(ConnectionEvent(Message, Answer)) {
  in_unit(count: 2, event:)
}

/// The same message as `event`, for the player's `count`th unit: the address the tests' map
/// issues its connection `count - 1` joins after the first.
pub fn in_unit(
  count count: Int,
  event event: Event(ConnectionEvent(Message, Answer)),
) -> Event(ConnectionEvent(Message, Answer)) {
  let assert Ok(sent) = unit_driver.sent_of(event:) as "a message for a unit"
  for_unit(
    address: map_support.address_for(incarnation:, number: 4 + count, rank: 1),
    sent:,
  )
}

/// A notice of the map to the connection, for the tests' player's first stay.
pub fn sent_by_the_map(
  notice: map_message.Notice,
) -> Event(ConnectionEvent(Message, Answer)) {
  for_unit(address: own_address(), sent: SentByMap(notice))
}

/// The address the tests' map (`map_with_four_players`) issues the tests' player, which is its
/// fifth join: connection 1's, in the run the tests' connection watches.
pub fn own_address() -> UnitAddress {
  map_support.address_for(incarnation:, number: 5, rank: 1)
}

/// The address the tests' map issues the tests' player after its camp and entry again: the
/// next of its connection's joins.
pub fn own_address_again() -> UnitAddress {
  map_support.address_for(incarnation:, number: 6, rank: 1)
}

/// The address of the player of connection `viewer`, as the map's `SeenBy` names it:
/// its `viewer`th join, so each viewer's is its own.
pub fn viewer_address(viewer: Int) -> UnitAddress {
  map_support.address(number: viewer)
}

/// The unit id the map gave the player of connection `viewer`, as the map's `SeenBy` names
/// it: the viewer's number past 100, which no other unit of the tests holds.
pub fn viewer_unit_id(viewer: Int) -> Int {
  100 + viewer
}

/// News of the unit `unit_id` as its owner sends it to the tests' player.
pub fn news_of(unit_id unit_id: Int, news news: News) -> PeerNews {
  PeerNews(unit_id:, news:)
}

/// News of the tests' player's unit as its connection sends it to a viewer.
pub fn told(news news: News) -> PeerNews {
  PeerNews(unit_id: own_unit_id, news:)
}

/// The generation the tests' map gave the player of connection `viewer` for its sight of
/// the tests' player: its `viewer`th, so each viewer's is its own and a later viewer's is
/// later.
pub fn viewer_sight(viewer: Int) -> generation.Generation {
  list.fold(list.repeat(Nil, viewer - 1), generation.first(), fn(held, _) {
    generation.after(held)
  })
}

/// A chunk of a move of the unit `unit_id` for the sight `generation`, stamped
/// `server_time_ms`.
pub fn moving(
  unit_id unit_id: Int,
  generation generation: generation.Generation,
  server_time_ms server_time_ms: Int,
  commands commands: List(relayed_movement.RelayedMovement),
) -> move_stamp.Move {
  move_stamp.Move(
    unit_id:,
    generation:,
    server_time_ms:,
    commands:,
    ride: None,
    place: player_life_support.place(),
  )
}

/// A chunk of a move of the tests' player's unit, which ends at `place`, as its connection
/// sends it to the player of connection `viewer`, for the sight the map gave that viewer.
pub fn moved_for(
  viewer viewer: Int,
  server_time_ms server_time_ms: Int,
  commands commands: List(relayed_movement.RelayedMovement),
  place place: Place,
) -> move_stamp.Move {
  move_stamp.Move(
    ..moving(
      unit_id: own_unit_id,
      generation: viewer_sight(viewer),
      server_time_ms:,
      commands:,
    ),
    place:,
  )
}

/// A send of another player's connection to the connection of its move, for the tests'
/// player's first stay.
pub fn sent_by_a_mover(
  move: move_stamp.Move,
) -> Event(ConnectionEvent(Message, Answer)) {
  for_unit(address: own_address(), sent: exchange.SentByMove(move))
}

/// The kind of each tell of a step that is a move to a viewer or the map's place, in order.
pub fn move_order(taken taken: ConnectionStep(Request)) -> List(String) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        request: AskGame(exchange.TellMap(told: map_message.Moved(..))),
        ..,
      )) -> Ok("the map's place")
      OwnEffect(step.Tell(
        request: connection_exchange.AskGame(exchange.TellMove(..)),
        ..,
      )) -> Ok("a viewer's move")
      _ -> Error(Nil)
    }
  })
}

/// Whether a step tells no other player's connection anything: no move (`TellMove`) and no
/// other tell to a connection.
pub fn tells_no_player(taken taken: ConnectionStep(Request)) -> Bool {
  tells_to_players_but_moves(taken) == [] && move_tells(taken:) == []
}

/// The moves a step tells the connections of other players: the number of the viewer's
/// address and the chunk, in the order of the viewers' numbers and the order sent.
pub fn viewer_moves(
  taken taken: ConnectionStep(Request),
) -> List(#(Int, move_stamp.Move)) {
  move_tells(taken:)
}

/// The moves a step tells the connections of other players: the number of the viewer's
/// address and the chunk, in the order of the viewers' numbers and the order sent.
pub fn move_tells(
  taken taken: ConnectionStep(Request),
) -> List(#(Int, move_stamp.Move)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        to: step.Unit(address:),
        request: connection_exchange.AskGame(exchange.TellMove(move:)),
      )) -> Ok(#(unit_address.number(address:), move))
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// A send of another player's connection to the connection, for the tests'
/// player's first stay.
pub fn sent_by_a_peer(
  news: PeerNews,
) -> Event(ConnectionEvent(Message, Answer)) {
  for_unit(address: own_address(), sent: SentByPeer(news))
}

/// Another player's unit: the tests' player's own record, as unit 9. The entry it is read from
/// leaves the units beside the test's states as they were (`unit_driver.unharmed`).
pub fn another_unit() -> UnitCreatePlayer {
  let record = unit_driver.unharmed(fn() { player_in(entered().1) })
  UnitCreatePlayer(..record, unit_id: 9, name: "Zed Other")
}

/// The unit 9's record with the casts a create lists and the cast in progress.
pub fn another_unit_casting(
  casts casts: List(UnitCreateCast),
  cast_id cast_id: Int,
) -> UnitCreatePlayer {
  let unit = another_unit()
  UnitCreatePlayer(..unit, tail: UnitCreateTail(..unit.tail, casts:, cast_id:))
}

/// One entry of a create's cast list: the cast `cast_id` of the unit `caster`, which
/// has not gone (bit 1), with no target and no position.
pub fn listed_cast(cast_id cast_id: Int, caster caster: Int) -> UnitCreateCast {
  UnitCreateCast(
    caster_unit_id: caster,
    primary_target_unit_id: caster,
    cast_id:,
    spell4_id: 32_893,
    started: 1,
    targets: [],
    initial_positions: [],
    telegraph_positions: [],
  )
}

pub fn moved_unit_commands() -> List(relayed_movement.RelayedMovement) {
  [
    relayed_movement.Position(UnitPositionCommand(
      x: 0x3F800000,
      y: 0x40000000,
      z: 0xC0400000,
      blends: 1,
    )),
    relayed_movement.Mode(MovementMode(mode: 3)),
  ]
}

/// What can reach a viewer about the unit 9, from the unit's owner or the map. A
/// player's removal is the map's `PlayerUnseen` of the sight its `Appears` showed; the
/// `Later` steps are of the next sight the map gives that pair.
pub type Step {
  Appears
  AppearsLater
  Moves
  MovesLater
  Removes
  MapSaysGone
}

pub fn event_of(step: Step) -> Event(ConnectionEvent(Message, Answer)) {
  case step {
    Appears ->
      sent_by_a_peer(news_of(
        unit_id: 9,
        news: Appeared(
          unit: another_unit(),
          generation: generation.first(),
          ride: None,
          place: player_life_support.place(),
        ),
      ))
    AppearsLater ->
      sent_by_a_peer(news_of(
        unit_id: 9,
        news: Appeared(
          unit: another_unit(),
          generation: generation.after(generation: generation.first()),
          ride: None,
          place: player_life_support.place(),
        ),
      ))
    Moves ->
      sent_by_a_mover(moving(
        unit_id: 9,
        generation: generation.first(),
        server_time_ms: 7,
        commands: moved_unit_commands(),
      ))
    MovesLater ->
      sent_by_a_mover(moving(
        unit_id: 9,
        generation: generation.after(generation: generation.first()),
        server_time_ms: 7,
        commands: moved_unit_commands(),
      ))
    Removes ->
      sent_by_the_map(map_message.PlayerUnseen(
        unit_id: 9,
        generation: generation.first(),
      ))
    MapSaysGone -> sent_by_the_map(map_message.Gone(unit_id: 9))
  }
}

/// The news a step tells the map to relay to each viewer of the player's unit
/// (`TellBroadcast`), in order, with the unit it names.
pub fn broadcasts(
  taken: ConnectionStep(Request),
) -> List(#(UnitAddress, PeerNews)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        to: Map(..),
        request: connection_exchange.AskGame(exchange.TellMap(told: map_message.PlayerBroadcast(
          from: unit,
          news:,
        ))),
      )) -> Ok(#(unit, news))
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
}

/// The news a step tells the map to relay to the player's viewers, in order.
pub fn news_broadcast(taken: ConnectionStep(Request)) -> List(News) {
  list.map(broadcasts(taken), fn(broadcast) { { broadcast.1 }.news })
}

/// The cast id of the sprint the tests' player starts at its entry, which stands lingering in its
/// unit's cast state (the sprint never ends by time).
pub fn entry_sprint_cast_id() -> Int {
  let assert Some(unit) = unit_driver.unit_of(state: in_world())
    as "the tests' player stands in the world"
  let assert [cast_id] =
    unit.cast.lingering
    |> dict.to_list
    |> list.filter_map(fn(held) {
      case { held.1 }.spell.spell4_id == Spell4Id(sprint_spell) {
        True -> Ok(held.0)
        False -> Error(Nil)
      }
    })
    as "the tests' player enters holding one sprint cast"
  cast_id
}

/// Whether the news is the sprint's own: the start of a cast of Spell4 80529, the go and the end
/// of a cast in `sprint_cast_ids`, and the change of property 100 to 1.5 or back to 1, which
/// its modifier makes. News of any other cast or property is not.
pub fn is_the_sprints_news(
  news news: News,
  sprint_cast_ids sprint_cast_ids: List(Int),
) -> Bool {
  case news {
    unit_news.CastStarted(start:) -> start.spell4_id == sprint_spell
    unit_news.CastWent(go:) -> list.contains(sprint_cast_ids, go.cast_id)
    unit_news.CastFinished(cast_id:) -> list.contains(sprint_cast_ids, cast_id)
    unit_news.PropertiesChanged(properties:) ->
      list.all(properties, fn(property) {
        property.property_id == 100
        && list.contains(
          [float32.to_bits(1.0), float32.to_bits(1.5)],
          property.value,
        )
      })
    _ -> False
  }
}

/// The ids of the sprint's casts in the news: the entry's, and each start of Spell4 80529.
pub fn sprint_cast_ids(news news: List(News)) -> List(Int) {
  [
    entry_sprint_cast_id(),
    ..list.filter_map(news, fn(news) {
      case news {
        unit_news.CastStarted(start:) if start.spell4_id == sprint_spell ->
          Ok(start.cast_id)
        _ -> Error(Nil)
      }
    })
  ]
}

/// The frames but the sprint's own: the 0x7ff of Spell4 80529, the 0x7f4 and the 0x7fe of a
/// cast in `sprint_cast_ids` (the entry's, and each 0x7ff of Spell4 80529 among the frames), and
/// a 0x93A of property 100 to 1.5 or back to 1 (`is_the_sprints_news`). A frame of any other
/// cast or property is left in.
pub fn frames_but_the_sprint(frames frames: List(Frame)) -> List(Frame) {
  let started =
    list.filter_map(frames, fn(frame) {
      case frame.message_id == spell_started.message_id {
        True -> {
          let assert Ok(start) = spell_started.decode(frame.body)
            as "a 0x7ff the connection wrote decodes"
          Ok(start)
        }
        False -> Error(Nil)
      }
    })
  let ids = [
    entry_sprint_cast_id(),
    ..list.filter_map(started, fn(start) {
      case start.spell4_id == sprint_spell {
        True -> Ok(start.cast_id)
        False -> Error(Nil)
      }
    })
  ]
  list.filter(frames, fn(frame) {
    let news = case frame.message_id {
      0x07FF -> {
        let assert Ok(start) = spell_started.decode(frame.body)
        Ok(unit_news.CastStarted(start:))
      }
      0x07F4 -> {
        let assert Ok(go) = spell_go.decode(frame.body)
          as "a 0x7f4 the connection wrote decodes"
        Ok(unit_news.CastWent(go:))
      }
      0x07FE -> {
        let assert Ok(finished) = spell_finished.decode(frame.body)
          as "a 0x7fe the connection wrote decodes"
        Ok(unit_news.CastFinished(cast_id: finished.cast_id))
      }
      0x093A -> {
        let assert Ok(changed) = unit_properties_changed.decode(frame.body)
          as "a 0x93a the connection wrote decodes"
        Ok(unit_news.PropertiesChanged(properties: changed.properties))
      }
      _ -> Error(Nil)
    }
    case news {
      Ok(news) -> !is_the_sprints_news(news:, sprint_cast_ids: ids)
      Error(Nil) -> True
    }
  })
}

/// The news a step tells the map to relay, in order, but for the sprint's own (`is_the_sprints_news`).
/// A player out of combat at the Sprint setting starts the cast and combat or a death ends it, so
/// the step that does either tells the viewers those too; the sprint's tests hold them, and the
/// news of any other cast or property change is left in.
pub fn news_broadcast_but_the_sprint(
  taken: ConnectionStep(Request),
) -> List(News) {
  let news = news_broadcast(taken)
  let ids = sprint_cast_ids(news)
  list.filter(news, fn(news) {
    !is_the_sprints_news(news:, sprint_cast_ids: ids)
  })
}

/// The effects of a step that are no log line: what the step does beyond saying something.
pub fn effects_but_logs(
  taken: ConnectionStep(Request),
) -> List(step.Effect(step.ConnectionEffect(Request))) {
  list.filter(support.effects_of(taken), fn(effect) {
    case effect {
      step.Log(..) -> False
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Stop -> True
    }
  })
}

/// The tells of a step to the connections of other players that are no move, with the
/// connection's number: a player tells another's connection only its move (`TellMove`), and
/// everything else it has for another player it tells the map.
pub fn tells_to_players_but_moves(
  taken: ConnectionStep(Request),
) -> List(#(Int, Request)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        to: step.Unit(_),
        request: connection_exchange.AskGame(exchange.TellMove(..)),
      )) -> Error(Nil)
      OwnEffect(step.Tell(to: step.Connection(ConnectionId(viewer)), request:)) ->
        Ok(#(viewer, request))
      OwnEffect(step.Tell(to: step.Unit(address:), request:)) ->
        Ok(#(unit_address.number(address:), request))
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// The tell of `request` to the run of the map that took the tests' player, as the
/// connection's rule asks for it.
pub fn map_tell(
  request request: Request,
) -> step.Effect(step.ConnectionEffect(Request)) {
  OwnEffect(step.Tell(to: Map(map: camp_map(), incarnation:), request:))
}

/// The tells of a step to the map: where each goes and what it says, the player's news
/// for its viewers (`TellBroadcast`) among them, in the order the map takes them.
pub fn told_the_map(
  taken: ConnectionStep(Request),
) -> List(step.Effect(step.ConnectionEffect(Request))) {
  list.filter(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(to: Map(..), ..)) -> True
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop -> False
    }
  })
}

/// The tells of a step to the map that decide something there: `told_the_map` without a
/// creature's tells and without the player's news for its viewers (`TellBroadcast`, in
/// `broadcasts`).
pub fn told_the_map_decisions(
  taken: ConnectionStep(Request),
) -> List(step.Effect(step.ConnectionEffect(Request))) {
  list.filter(told_the_map_but_creatures(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        request: connection_exchange.AskGame(exchange.TellMap(
          told: map_message.PlayerBroadcast(..),
        )),
        ..,
      )) -> False
      _ -> True
    }
  })
}

/// The tells of a step to the map that are not tells to a creature: a player's move, life,
/// stealth, readiness and visibility. The creatures' are `told_creatures`.
pub fn told_the_map_but_creatures(
  taken: ConnectionStep(Request),
) -> List(step.Effect(step.ConnectionEffect(Request))) {
  list.filter(told_the_map(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        request: connection_exchange.AskGame(exchange.TellMap(
          told: map_message.TellCreature(..),
        )),
        ..,
      )) -> False
      _ -> True
    }
  })
}

/// The state after the map told the connection that these connections see its
/// player.
pub fn watched_by(
  state state: game_connection.State,
  viewers viewers: List(Int),
) -> game_connection.State {
  list.fold(viewers, state, fn(state, viewer) {
    feed(
      state:,
      event: sent_by_the_map(SeenBy(
        by: viewer_address(viewer),
        unit_id: viewer_unit_id(viewer),
        generation: viewer_sight(viewer),
      )),
    ).0
  })
}

/// The tests' player's unit id: the map's fifth.
pub const own_unit_id = 5

/// The player's look in a slot: `slot` with `display`, colour set 0 and dye 0.
pub fn look(slot slot: Int, display display: Int) -> ItemVisual {
  ItemVisual(slot:, display_id: display, item_color_set_id: 0, dye: 0)
}

/// The 0x93a entry of a property whose base and value are `number`.
pub fn property(id id: Int, number number: Float) -> UnitProperty {
  UnitProperty(
    property_id: id,
    base: float32.to_bits(number),
    value: float32.to_bits(number),
  )
}

/// The Engineer's properties without its chest: Base Health 586, Armor 187.5 and Assault
/// Rating 194.0625, as `game_connection_inventory_test` works them out.
pub fn without_the_chest() -> List(UnitProperty) {
  [
    property(id: 7, number: 586.0),
    property(id: 35, number: 194.0625),
    property(id: 42, number: 187.5),
  ]
}

pub fn zone_group(top_zone_id: Int) -> step.Address {
  step.ZoneChannel(map: camp_map(), incarnation:, top_zone_id:)
}

pub fn terrain_loaded_message(world_zone_id: Int) -> BitArray {
  let assert Ok(body) = terrain_loaded.encode(TerrainLoaded(world_zone_id:))
  world_message(message_id: terrain_loaded.message_id, body:)
}

/// The client's 0x63a: the zone the player left and the zone it entered.
pub fn zone_changed_message(old old: Int, new new: Int) -> BitArray {
  let assert Ok(body) =
    world_zone_changed.encode(WorldZoneChanged(
      old_world_zone_id: old,
      new_world_zone_id: new,
    ))
  world_message(message_id: world_zone_changed.message_id, body:)
}

/// The bag index of an ability of the Stalker's Novice set (class 5, Exile) at level 1,
/// from the fixture's rows.
pub fn stalker_bag_index_of(base base: Int) -> Int {
  bag_index_of(
    tables: fixture_tables.shared(),
    class_id: 5,
    level: 1,
    ability: base,
  )
}

/// The healths the step's 0x92f frames carry, in order.
pub fn healths(taken taken: ConnectionStep(Request)) -> List(Int) {
  decoded(
    heard(taken:, cipher: keyed()),
    player_health.message_id,
    player_health.decode,
  )
  |> list.map(fn(told) { told.health })
}

/// The Medic of level 1 in the world, who presses Paralytic Surge at bag index 2.
pub fn medic_in_world() -> game_connection.State {
  entered_as(Character(..world_character(), class_id: ClassId(4))).0
}

/// The Medic of these tables in the world.
pub fn medic_in(tables tables: store_tables.Tables) -> game_connection.State {
  medic_in_holding(tables:, quests: [])
}

/// The connection of the test's character in the world on these tables, whose log holds
/// these quests, and the step that took it in.
pub fn entered_with_quests_on(
  tables tables: store_tables.Tables,
  quests quests: List(store.QuestRow),
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_as_with_quests_on(tables:, character: world_character(), quests:)
}

/// `entered_with_quests_on` for this character.
pub fn entered_as_with_quests_on(
  tables tables: store_tables.Tables,
  character character: store.Character,
  quests quests: List(store.QuestRow),
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_as_with_quests_in(
    settings: Settings(..settings(), tables:),
    character:,
    quests:,
  )
}

/// `entered_with_quests_on` with these settings.
pub fn entered_with_quests_in(
  settings settings: game_connection.Settings,
  quests quests: List(store.QuestRow),
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_as_with_quests_in(settings:, character: world_character(), quests:)
}

/// `entered_with_quests_in` for this character.
pub fn entered_as_with_quests_in(
  settings settings: game_connection.Settings,
  character character: store.Character,
  quests quests: List(store.QuestRow),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) =
    joining_holding(
      in_character_select: in_select_from(accepted(settings).0),
      character:,
      saved_health: None,
      saved_experience: None,
      quests:,
    )
  map_joined(state:, taken:)
}

/// `entered_with_quests_on` for a character whose store holds these items besides the
/// Novice set.
pub fn entered_with_quests_and_items_on(
  tables tables: store_tables.Tables,
  quests quests: List(store.QuestRow),
  items items: List(store.HeldItem),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let fresh = accepted(Settings(..settings(), tables:)).0
  let character = world_character()
  let #(state, taken) =
    joining_holding_items(
      in_character_select: in_select_from(fresh),
      character:,
      saved_health: None,
      saved_experience: None,
      quests:,
      items: list.append(world_entry_support.novice_items(character:), items),
    )
  map_joined(state:, taken:)
}

/// `entered_with_quests_and_items_on` with the development commands on, for a character that
/// holds `credits` (no credits row when 0), its burst taken.
pub fn entered_with_dev_commands(
  tables tables: store_tables.Tables,
  quests quests: List(store.QuestRow),
  items items: List(store.HeldItem),
  credits credits: Int,
) -> game_connection.State {
  let fresh = accepted(Settings(..settings_with_dev_commands(), tables:)).0
  let character = world_character()
  let #(state, taken) =
    playing_from(in_character_select: in_select_from(fresh), character_id: 42)
  let #(state, taken) =
    answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(
          ForWorld(CharacterLoaded(
            character,
            character_support.epoch(1),
            None,
            None,
            list.append(world_entry_support.novice_items(character:), items),
            [],
            quests,
            case credits {
              0 -> []
              _ -> [HeldCurrency(currency_type_id: 1, amount: credits)]
            },
            limited_action_set.rows(saved: limited_action_set.none()),
            [],
            [],
            collected: [],
            reward_tracks: [],
            bind_point_id: 0,
            account_currencies: [],
            tradeskills: [],
            current_craft: None,
            talent_picks: [],
            hidden_centres: [],
            achievements: [],
            path_missions: [],
            path_rewards: [],
            titles: [],
            materials: [],
            daily_login: store.no_daily_login,
            taxi_nodes: [],
            generic_unlocks: [],
            account_items: [],
            account_entitlements: [],
            own_status: store.no_own_status,
            friendships: [],
            friend_cards: [],
            neighbours: [],
            privacy: residence_privacy_level.Public,
            residence: None,
            decor: [],
            rest_experience: 0,
            path_experience: character_support.no_path_experience,
            unlocked_paths: character_support.only_its_own_path(character:),
            path_changed_at: None,
            saved_at_unix_ms: world_entry_support.saved_at_entry(),
            return_place: None,
            copy: None,
          )),
        ),
      ),
    )
  map_joined(state:, taken:).0
}

/// The Medic of these tables in the world, whose log holds these quests.
pub fn medic_in_holding(
  tables tables: store_tables.Tables,
  quests quests: List(store.QuestRow),
) -> game_connection.State {
  let fresh = accepted(Settings(..settings(), tables:)).0
  let #(state, taken) =
    joining_holding(
      in_character_select: in_select_from(fresh),
      character: Character(..world_character(), class_id: ClassId(4)),
      saved_health: None,
      saved_experience: None,
      quests:,
    )
  map_joined(state:, taken:).0
}

/// The place of the Stalker's Stealth in its ability bag: Spell4 46073, whose press
/// starts Stealth 38784 and, when the caster is stealthed, its Cancel 38783
/// (`Spell4Effects` 107792 and 107793, behind Prerequisites 7050 and 8127).
pub const stealth_bag_index = 3

/// A press of the Stalker's Stealth at 1000 ms by a Stalker of the fixture's rows
/// (`settings()`), seen by the connections 2 and 3, and the first press's step. The
/// state is taken to 3000 ms with the cast's timers fired, so a second press at 3000 ms
/// or later is no longer refused as a cast in progress or a recharge (Spell4Effects
/// 159128: 1000 ms out of combat).
pub fn stealthed_stalker() -> #(game_connection.State, ConnectionStep(Request)) {
  stealthed_stalker_in(settings: settings())
}

/// The same on the settings given.
pub fn stealthed_stalker_in(
  settings settings: Settings,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, _) = entered_with(settings:, class_id: 5, saved_health: None)
  let #(state, steps) =
    pressed_until(
      state: watched_by(state:, viewers: [2, 3]),
      bag_index: stealth_bag_index,
      client_cast_id: 1,
      ms: 1000,
      until_ms: 3000,
    )
  let assert [pressed, ..] = steps as "the press is the first step"
  #(state, pressed)
}

/// A press of the Stalker's Stealth on tables that keep it on damage
/// (`with_stealth_kept_on_damage`).
pub fn stealthed_stalker_kept_on_damage() -> #(
  game_connection.State,
  ConnectionStep(Request),
) {
  use tables <- with_stealth_kept_on_damage
  stealthed_stalker_in(settings: Settings(..settings(), tables:))
}

/// A second press of the Stalker's Stealth at `ms`, which cancels the stealth held.
pub fn press_stealth_again(
  state state: game_connection.State,
  client_cast_id client_cast_id: Int,
  ms ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  at(
    state:,
    ms:,
    event: step.OwnEvent(
      step.Read(world_message(
        message_id: 0x009A,
        body: cast_support.press_body(
          client_cast_id:,
          bag_index: stealth_bag_index,
          target: 0,
          press: 1,
        ),
      )),
    ),
  )
}

/// Runs the body on tables where the Stalker's Stealth is kept on damage. The client's
/// Stealth 38784 holds two Stealth rows: 83834, broken by damage, for a caster that holds
/// no Spell4 59389 (Prerequisite 16152), and 95774, kept on damage, for one that does
/// (16153). 59389 is the Stalker's level 70 series cap, which no level 1 character holds,
/// so the two comparisons are swapped to give the caster 95774.
pub fn with_stealth_kept_on_damage(
  body body: fn(store_tables.Tables) -> a,
) -> a {
  let swapped = fn(rows, id, comparison) {
    let assert Ok(rows) =
      fixture_tables.change(rows:, table: "Prerequisite", id:, with: [
        #("prerequisiteComparisonId0", planted_table.Integer(comparison)),
      ])
    rows
  }
  fixture_tables.on_rows(
    rows: swapped(swapped(fixture_tables.rows(), 16_152, 1), 16_153, 2),
    reaching: [],
    body:,
  )
}

/// Whether the effect is a tell to the map that decides something there: any tell to the
/// map but the player's news for its viewers (`TellBroadcast`).
fn is_the_map_tell(
  effect: step.Effect(step.ConnectionEffect(Request)),
) -> Bool {
  case effect {
    OwnEffect(step.Tell(
      to: Map(..),
      request: connection_exchange.AskGame(exchange.TellMap(
        told: map_message.PlayerBroadcast(..),
      )),
    )) -> False
    OwnEffect(step.Tell(to: Map(..), ..)) -> True
    OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop -> False
  }
}

/// The frames the step writes before and after its tell to the map, each in order. The
/// tell stands between the writes that come before it in the step's effects and those
/// that follow.
pub fn written_around_the_map_tell(
  taken taken: ConnectionStep(Request),
) -> #(List(Frame), List(Frame)) {
  let before =
    support.effects_of(taken)
    |> list.take_while(fn(effect) { !is_the_map_tell(effect) })
    |> list.count(fn(effect) {
      case effect {
        OwnEffect(step.Write(..)) -> True
        OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
          False
      }
    })
  list.split(written(taken:), before)
}

/// The news the step tells the map to relay, after its first tell to the map.
pub fn news_told_after_the_map_tell(
  taken taken: ConnectionStep(Request),
) -> List(News) {
  let after =
    support.effects_of(taken)
    |> list.drop_while(fn(effect) { !is_the_map_tell(effect) })
  list.filter_map(after, fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        to: Map(..),
        request: connection_exchange.AskGame(exchange.TellMap(told: map_message.PlayerBroadcast(
          news: PeerNews(news:, ..),
          ..,
        ))),
      )) -> Ok(news)
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
}

/// The cast starts (0x07FF) among these news, in order.
pub fn cast_starts(news: List(News)) -> List(spell_started.SpellStarted) {
  list.filter_map(news, fn(each) {
    case each {
      unit_news.CastStarted(start:) -> Ok(start)
      _ -> Error(Nil)
    }
  })
}

/// Whether the news takes a cast off some units (0x0811).
pub fn is_cast_removal(news: News) -> Bool {
  case news {
    unit_news.CastTargetsRemoved(..) -> True
    _ -> False
  }
}

/// The Medic of these tables in the world, the Beast unit 40 shown before it.
pub fn medic_with_beast_in_world(
  tables tables: store_tables.Tables,
) -> game_connection.State {
  feed(state: medic_in(tables:), event: beast_appears(unit_id: 40)).0
}

/// Runs the body on the Medic's tables with Paralytic Surge given the client's Fluff row
/// 66766 (type 17, flags 2: until removed, aimed at the units the area strikes). Kept
/// edit: the three type 17 rows of this kind (66766, 67116, 68647) belong to deprecated
/// spells (34011, 34031, 34620) that no starting ability reaches, so no level 1 press
/// leaves a lasting effect on a creature.
pub fn with_a_lingering_node_row(body body: fn(store_tables.Tables) -> a) -> a {
  fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 66_766,
    id: 99_911,
    with: [
      #("spellId", planted_table.Integer(42_352)),
      #("orderIndex", planted_table.Integer(2)),
    ],
    body:,
  )
}

/// The Medic of `with_a_lingering_node_row`'s tables with the Beast 40 in the world and the
/// connection 2 watching, after a Paralytic Surge pressed and landed: the Beast holds a
/// node of the cast, which lingers with no 0x7fe. The state, the step of the landing and
/// the cast's id as the viewer was told it.
pub fn medic_with_a_lingering_node_on_beast(
  tables tables: store_tables.Tables,
) -> #(game_connection.State, ConnectionStep(Request), Int) {
  let state =
    watched_by(state: medic_with_beast_in_world(tables:), viewers: [2])
  let #(state, pressed) = press_paralytic_surge(state:, client_cast_id: 1)
  let assert [unit_news.CastStarted(start:)] = news_broadcast(pressed)
  let assert [#(40, key)] = strikes_told(pressed)
  let #(state, landed) = feed(state:, event: landed(key:))
  #(state, landed, start.cast_id)
}

/// The 0x262 news of a Beast, as its process sends it, standing 3 m ahead of the
/// Medic, who stands at the place the tests' character is saved at and faces -z.
pub fn beast_appears(
  unit_id unit_id: Int,
) -> Event(ConnectionEvent(Message, Answer)) {
  beast_appears_facing(unit_id:, yaw: 0.0)
}

/// The 0x262 news of a Beast standing where `beast_appears` puts it, its 0x262 giving it
/// the yaw `yaw`.
pub fn beast_appears_facing(
  unit_id unit_id: Int,
  yaw yaw: Float,
) -> Event(ConnectionEvent(Message, Answer)) {
  beast_appears_listing(unit_id:, yaw:, casts: [])
}

/// The news `beast_appears_facing` gives, of a Beast whose Creature2 row is `creature_id`:
/// it stays attackable and hostile as the Beast is.
pub fn creature_of_beast_appears_facing(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  yaw yaw: Float,
) -> Event(ConnectionEvent(Message, Answer)) {
  creature_of_beast_appears_listing(unit_id:, creature_id:, yaw:, casts: [])
}

/// A connection (the map's clock starts at 600) whose client shows a Beast for each of `units`.
pub fn showing_beasts(units units: List(Int)) -> game_connection.State {
  let #(state, taken) = joining()
  let assert map_message.Joined(
    unit: entered,
    loadout:,
    address:,
    incarnation:,
    ..,
  ) = map_answer(taken)
    as "the map answers the join"
  let #(state, _) =
    answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromGame(
          FromMap(
            map_message.Joined(
              unit: entered,
              loadout:,
              address:,
              incarnation:,
              clock_origin_ms: 600,
              buildings: [],
            ),
          ),
        ),
      ),
    )
  list.fold(units, state, fn(state, unit_id) {
    feed(
      state,
      creature_of_beast_appears_facing(unit_id:, creature_id: 11_070, yaw: 0.7),
    ).0
  })
}

/// The news of the Beast `unit_id` standing where `beast_appears` puts it, its 0x262
/// giving it the yaw `yaw` and listing these casts.
pub fn beast_appears_listing(
  unit_id unit_id: Int,
  yaw yaw: Float,
  casts casts: List(UnitCreateCast),
) -> Event(ConnectionEvent(Message, Answer)) {
  let Creature2Id(creature_id) =
    spawn_support.beast_at(
      number: 1,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 6009,
        x: 0.0,
        y: 0.0,
        z: 0.0,
      ),
    ).creature_id
  creature_of_beast_appears_listing(unit_id:, creature_id:, yaw:, casts:)
}

fn creature_of_beast_appears_listing(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  yaw yaw: Float,
  casts casts: List(UnitCreateCast),
) -> Event(ConnectionEvent(Message, Answer)) {
  beast_appearing(unit_id:, yaw:, casts:, as_spawn: fn(beast) {
    creature_spawn.Spawn(..beast, creature_id: Creature2Id(creature_id))
  })
}

/// The news `beast_appears` gives, of a Beast no area may pick
/// (`creature_combat.Combat.area_pickable`), as the process of a creature drawn lying dead sends it.
pub fn beast_appears_lying_dead(
  unit_id unit_id: Int,
) -> Event(ConnectionEvent(Message, Answer)) {
  beast_appearing(unit_id:, yaw: 0.0, casts: [], as_spawn: fn(beast) {
    creature_spawn.Spawn(
      ..beast,
      combat: creature_combat.Combat(..beast.combat, area_pickable: False),
    )
  })
}

/// The news of a Beast as its process sends it, standing 3 m ahead of the Medic, with the
/// yaw `yaw`, the casts `casts` and the spawn `as_spawn` changes.
pub fn beast_news(
  unit_id unit_id: Int,
  yaw yaw: Float,
  casts casts: List(UnitCreateCast),
  as_spawn as_spawn: fn(creature_spawn.Spawn) -> creature_spawn.Spawn,
) -> PeerNews {
  let place =
    start_place.turned(
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 6009,
        x: 29.128599166870117,
        y: -853.87158203125,
        z: -563.18798828125,
      ),
      facing: start_place.Facing(yaw:, pitch: 0.0, roll: 0.0),
    )
  let beast = as_spawn(spawn_support.beast_at(number: 1, place:))
  news_of(
    unit_id:,
    news: CreatureAppeared(
      spawn_id: SpawnId(unit_id),
      unit_type: NonPlayer,
      unit: creature_unit.with_casts(
        creature_unit.create(
          spawn: beast,
          unit_id:,
          health: 52,
          shield: option.None,
          interrupt_armor: option.None,
          server_time_estimate_start: 0,
        ),
        casts,
      ),
      life: 4,
      place:,
      hit_radius: beast.combat.hit_radius,
      attackable: beast.combat.attackable,
      hostile_to: beast.combat.hostile_to,
      area_pickable: beast.combat.area_pickable,
    ),
  )
}

fn beast_appearing(
  unit_id unit_id: Int,
  yaw yaw: Float,
  casts casts: List(UnitCreateCast),
  as_spawn as_spawn: fn(creature_spawn.Spawn) -> creature_spawn.Spawn,
) -> Event(ConnectionEvent(Message, Answer)) {
  sent_by_a_peer(beast_news(unit_id:, yaw:, casts:, as_spawn:))
}

/// The 0x262 news of the creature `creature_id` as unit `unit_id` at `place`, alive, as
/// its process sends it. Its spawn is numbered as the unit, so the news and the unit name
/// one spawn; its health and the rest of its spawn are Dorian Walker's; the identity the
/// client's marking reads (creature id, display, outfit and hit radius) is the creature's
/// own, and it is hostile to the factions `hostile_to` names.
pub fn creature_appears(
  unit_id unit_id: Int,
  creature_id creature_id: Int,
  display_info_id display_info_id: Int,
  outfit_info_id outfit_info_id: Int,
  hit_radius hit_radius: Float,
  place place: Place,
  hostile_to hostile_to: creature_combat.Hostile,
) -> Event(ConnectionEvent(Message, Answer)) {
  let walker = spawn_support.dorian_walker(number: unit_id, place:)
  let target =
    creature_spawn.Spawn(
      ..walker,
      creature_id: id.Creature2Id(creature_id),
      display_info_id:,
      outfit_info_id:,
      combat: creature_combat.Combat(
        ..walker.combat,
        hit_radius:,
        attackable: creature_combat.Attackable(exile: False, dominion: False),
        hostile_to:,
      ),
    )
  sent_by_a_peer(news_of(
    unit_id:,
    news: CreatureAppeared(
      spawn_id: SpawnId(unit_id),
      unit_type: NonPlayer,
      unit: creature_unit.create(
        spawn: target,
        unit_id:,
        health: 52,
        shield: option.None,
        interrupt_armor: option.None,
        server_time_estimate_start: 0,
      ),
      life: 4,
      place:,
      hit_radius:,
      attackable: target.combat.attackable,
      hostile_to: target.combat.hostile_to,
      area_pickable: target.combat.area_pickable,
    ),
  ))
}

/// A press of Paralytic Surge.
pub fn press_paralytic_surge(
  state state: game_connection.State,
  client_cast_id client_cast_id: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  read(
    state:,
    bytes: world_message(
      message_id: 0x009A,
      body: cast_support.press_body(
        client_cast_id:,
        bag_index: 2,
        target: 0,
        press: 1,
      ),
    ),
  )
}

/// A press of Paralytic Surge at the monotonic time `ms`: the spell recharges
/// for a round (Spell4 42352 spellCoolDown), so a press a cast's round later
/// has to be made later.
pub fn press_paralytic_surge_at(
  state state: game_connection.State,
  client_cast_id client_cast_id: Int,
  ms ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  at(
    state:,
    ms:,
    event: step.OwnEvent(
      step.Read(world_message(
        message_id: 0x009A,
        body: cast_support.press_body(
          client_cast_id:,
          bag_index: 2,
          target: 0,
          press: 1,
        ),
      )),
    ),
  )
}

/// The strikes a step tells the creatures through its map, as the creature's unit and the
/// strike.
pub fn strikes_of(
  taken: ConnectionStep(Request),
) -> List(#(Int, strike_tell.Tell)) {
  list.filter_map(creature_tells(taken), fn(told) {
    case told {
      #(unit_id, _, map_message.Strike(tell:)) -> Ok(#(unit_id, tell))
      #(_, _, map_message.TargetMoved(..))
      | #(_, _, map_message.StrikeAnswered(..))
      | #(_, _, map_message.ModifierStarts(..))
      | #(_, _, map_message.ModifierEnds(..))
      | #(_, _, map_message.Thrown(..))
      | #(_, _, map_message.Despawn(..))
      | #(_, _, map_message.UnitStates(..))
      | #(_, _, map_message.CastViewSet(..))
      | #(_, _, map_message.CastViewEnds(..))
      | #(_, _, map_message.ControlsEnd(..)) -> Error(Nil)
    }
  })
}

/// The strikes a step tells the creatures, as the creature's unit and the strike's key.
pub fn strikes_told(
  taken: ConnectionStep(Request),
) -> List(#(Int, strike_tell.Key)) {
  list.map(strikes_of(taken), fn(strike) { #(strike.0, { strike.1 }.key) })
}

/// The rolls of the strikes the steps tell creatures, in order.
pub fn strike_rolls(steps: List(ConnectionStep(Request))) -> List(hit.Rolls) {
  list.flat_map(steps, fn(taken) {
    list.filter_map(strikes_of(taken), fn(strike) {
      case { strike.1 }.striker {
        strike_tell.PlayerStriker(rolls:, ..) -> Ok(rolls)
        strike_tell.CreatureStriker(..) -> Error(Nil)
      }
    })
  })
}

/// The strikes a step tells the creatures, as the creature's unit and the Spell4Effects id of
/// each damage row the strike carries.
pub fn strike_blows_told(
  taken: ConnectionStep(Request),
) -> List(#(Int, List(Int))) {
  list.map(strikes_of(taken), fn(strike) {
    #(
      strike.0,
      list.map({ strike.1 }.offence.blows, fn(blow) { blow.spell4_effects_id }),
    )
  })
}

/// The Spell4Effects ids each unit's entry of the steps' gos lists, by unit, in unit order.
pub fn listed_by_unit(
  steps steps: List(ConnectionStep(Request)),
) -> List(#(Int, List(Int))) {
  list.flat_map(steps, fn(taken) { heard(taken:, cipher: keyed()) })
  |> decoded(spell_go.message_id, spell_go.decode)
  |> list.flat_map(fn(go) { go.targets })
  |> list.map(fn(info) {
    #(
      info.unit_id,
      list.map(info.effects, fn(effect) { effect.spell4_effects_id }),
    )
  })
  |> list.filter(fn(entry) { entry.1 != [] })
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// The units the steps' gos name as struck, whether or not an effect is listed on them.
pub fn struck_units(steps steps: List(ConnectionStep(Request))) -> List(Int) {
  list.flat_map(steps, fn(taken) { heard(taken:, cipher: keyed()) })
  |> decoded(spell_go.message_id, spell_go.decode)
  |> list.flat_map(fn(go) { list.map(go.targets, fn(info) { info.unit_id }) })
}

/// A creature's answer that the strike of `key` ended as `outcome`, for the tests' player's
/// first stay.
pub fn answered(
  key key: strike_tell.Key,
  outcome outcome: strike_tell.Outcome,
) -> Event(ConnectionEvent(Message, Answer)) {
  for_unit(
    address: own_address(),
    sent: exchange.SentByTarget(answered: strike_tell.Answered(key:, outcome:)),
  )
}

/// The creature's answer that a strike landed, as the connection is sent it.
pub fn landed(
  key key: strike_tell.Key,
) -> Event(ConnectionEvent(Message, Answer)) {
  answered(
    key:,
    outcome: strike_tell.Landed(
      descriptions: [],
      controls: [],
      armor_removed: 0,
      gates_passed: [],
      stack: None,
    ),
  )
}

/// The creature's answer that a strike landed with one plain blow of damage: the one
/// description that each hit a proc watches for counts.
pub fn landed_with_damage(
  key key: strike_tell.Key,
) -> Event(ConnectionEvent(Message, Answer)) {
  answered(
    key:,
    outcome: strike_tell.Landed(
      descriptions: [
        hit.Description(
          spell4_effects_id: 1,
          delay_ms: 0,
          damage: SpellDamageDescription(
            raw_damage: 8,
            scaled_raw_damage: 8,
            absorbed: 0,
            shield_absorbed: 0,
            health_damage_with_overkill: 8,
            overkill: 0,
            glance: 0,
            killed: 0,
            combat_result: combat_result.Hit,
            damage_type: damage_type.Tech,
            hits: [],
          ),
        ),
      ],
      controls: [],
      armor_removed: 0,
      gates_passed: [],
      stack: None,
    ),
  )
}

/// The creature that fights the tests' player: unit 7 of life 3 in the tests' run.
pub fn fighter() -> step.Address {
  step.Creature(map: camp_map(), incarnation:, unit_id: 7, life: 3)
}

/// A creature's tell of its fight, for the tests' player's first stay.
pub fn foe(
  fight: strike_tell.Fight,
) -> Event(ConnectionEvent(Message, Answer)) {
  for_unit(address: own_address(), sent: exchange.SentByFoe(fight:))
}

/// The tells of a step to creatures, as the creature's unit and what the map is told to pass
/// on.
pub fn told_creatures(
  taken: ConnectionStep(Request),
) -> List(#(Int, map_message.Inbound)) {
  list.map(creature_tells(taken), fn(tell) { #(tell.0, tell.2) })
}

/// The tells of a step to creatures, as the creature's unit, its life and what the map is
/// told to pass on: each is a `TellCreature` to the run of the player's map.
pub fn creature_tells(
  taken: ConnectionStep(Request),
) -> List(#(Int, Int, map_message.Inbound)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        request: connection_exchange.AskGame(exchange.TellMap(told: map_message.TellCreature(
          unit_id:,
          life:,
          payload:,
          ..,
        ))),
        ..,
      )) -> Ok(#(unit_id, life, payload))
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
}

/// The sequence numbers of the step's tells of a move to the map.
pub fn moves_told(taken: ConnectionStep(Request)) -> List(Int) {
  list.map(moved_told(taken), fn(moved) { moved.1 })
}

/// The places of the moves a step tells the map, in order.
pub fn places_told(taken: ConnectionStep(Request)) -> List(Place) {
  list.map(moved_told(taken), fn(moved) { moved.0 })
}

/// The place and sequence number of each move a step tells the map, in order.
fn moved_told(taken: ConnectionStep(Request)) -> List(#(Place, Int)) {
  list.filter_map(told_the_map(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(
        request: AskGame(exchange.TellMap(told: map_message.Moved(
          place:,
          seq:,
          ..,
        ))),
        ..,
      )) -> Ok(#(place, seq))
      OwnEffect(_) | Watch(..) | step.Log(..) | step.Stop | Unwatch(..) ->
        Error(Nil)
    }
  })
}

/// The places of the player a step tells the creatures that fight it, in order.
pub fn targets_told(taken: ConnectionStep(Request)) -> List(Place) {
  list.filter_map(creature_tells(taken), fn(told) {
    case told {
      #(_, _, map_message.TargetMoved(place:, ..)) -> Ok(place)
      #(_, _, map_message.Strike(..))
      | #(_, _, map_message.StrikeAnswered(..))
      | #(_, _, map_message.ModifierStarts(..))
      | #(_, _, map_message.ModifierEnds(..))
      | #(_, _, map_message.Thrown(..))
      | #(_, _, map_message.Despawn(..))
      | #(_, _, map_message.UnitStates(..))
      | #(_, _, map_message.CastViewSet(..))
      | #(_, _, map_message.CastViewEnds(..))
      | #(_, _, map_message.ControlsEnd(..)) -> Error(Nil)
    }
  })
}

pub fn a_move(x: Float) -> BitArray {
  moves_message([game_client.position_command(x:, y: 2.5, z: 3.5)])
}

/// A creature's strike, of the Beast's offence (12 Physical), on `unit_id`.
pub fn a_beast_strike(unit_id: Int) -> Event(ConnectionEvent(Message, Answer)) {
  a_strike_of(
    striker: spawn_support.beast_striker(),
    offence: spawn_support.beast_attack().offence,
    unit_id:,
  )
}

/// A creature's strike on `unit_id` by this striker, with this offence.
pub fn a_strike_of(
  striker striker: strike_tell.Striker,
  offence offence: Offence,
  unit_id unit_id: Int,
) -> Event(ConnectionEvent(Message, Answer)) {
  a_strike_with(
    striker:,
    offence:,
    unit_id:,
    cast_id: 2_147_500_000,
    controls: [],
  )
}

/// A creature's strike of the cast `cast_id` on `unit_id` by this striker, with this offence
/// and these states.
pub fn a_strike_with(
  striker striker: strike_tell.Striker,
  offence offence: Offence,
  unit_id unit_id: Int,
  cast_id cast_id: Int,
  controls controls: List(strike_tell.ControlTell),
) -> Event(ConnectionEvent(Message, Answer)) {
  foe(
    strike_tell.Attacks(tell: strike_tell.Strike(
      key: strike_tell.Key(
        cast_id:,
        occasion: strike_tell.AtGo(phase: 0),
        unit_id:,
      ),
      from: fighter(),
      striker:,
      offence:,
      controls:,
      gates: [],
      stack: None,
    )),
  )
}

/// A heal strike of the caster's connection `from` on the tests' player, as the
/// connection takes it for its first unit: the cast `cast_id`, the caster `from`
/// (whose unit the answer is told to) and the heal rows `heals` in order, each healing the
/// vital by the amount before any multiplier, with the caster's HealingMultiplierOutgoing
/// `outgoing`. The row `index` is Spell4Effects 62019 + `index`, which the answer echoes.
pub fn a_player_strike(
  from from: Int,
  cast_id cast_id: Int,
  outgoing outgoing: Float,
  heals heals: List(#(effect_kind.Vital, Int)),
) -> exchange.StaySent {
  exchange.SentByPlayer(
    tell: exchange.Strike(strike: strike_support.heal_strike(
      from: viewer_address(from),
      cast_id:,
      unit_id: own_unit_id,
      outgoing:,
      heals:,
    )),
  )
}

/// The healed player's answer a caster's connection takes for its stay: `outcome` to the
/// heal strike of the cast `cast_id`'s first phase on the unit `unit_id`.
pub fn an_answer_from_a_player(
  cast_id cast_id: Int,
  unit_id unit_id: Int,
  outcome outcome: strike_tell.PlayerOutcome,
) -> exchange.StaySent {
  exchange.SentByPlayer(
    tell: exchange.Answer(answered: strike_tell.PlayerAnswered(
      key: strike_tell.Key(
        cast_id:,
        occasion: strike_tell.AtGo(phase: 0),
        unit_id:,
      ),
      outcome:,
    )),
  )
}

/// The chat tells of a step: the address each goes to and what it says, in the order of the
/// step's effects.
pub fn chat_tells(
  taken: ConnectionStep(Request),
) -> List(#(step.Address, chat_tell.Tell)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(to:, request: AskGame(TellChat(tell:)))) ->
        Ok(#(to, tell))
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
}

/// What a step tells other processes: the address and the request, in the order told.
pub fn tells(taken: ConnectionStep(Request)) -> List(#(step.Address, Request)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.Tell(to:, request:)) -> Ok(#(to, request))
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
}

/// The heal strikes a step tells the map for the connections of players: the address of
/// the told player's unit and the strike, in the order told.
pub fn player_strikes(
  taken: ConnectionStep(Request),
) -> List(#(step.Address, strike_tell.PlayerStrike)) {
  list.filter_map(tells(taken), fn(told) {
    case told.1 {
      connection_exchange.AskGame(exchange.TellMap(told: map_message.TellLanding(
        to:,
        landing: map_message.HealStrike(strike:),
        ..,
      ))) -> Ok(#(step.Unit(to), strike))
      _ -> Error(Nil)
    }
  })
}

/// The answers a step tells the map for the connections of casters: the caster's
/// unit's address number and the answer, in the order told.
pub fn player_answers(
  taken: ConnectionStep(Request),
) -> List(#(Int, strike_tell.PlayerAnswered)) {
  list.filter_map(tells(taken), fn(told) {
    case told.1 {
      connection_exchange.AskGame(exchange.TellMap(told: map_message.TellLanding(
        to:,
        landing: map_message.HealAnswer(answered:),
        ..,
      ))) -> Ok(#(unit_address.number(address: to), answered))
      _ -> Error(Nil)
    }
  })
}

/// A creature's strike of one blow of `damage` of the damage type `damage_type` (1 Physical,
/// 2 Tech, 3 Magic) on `unit_id`, with no crit chance.
pub fn a_creatures_blow(
  unit_id unit_id: Int,
  damage_type damage_type: Int,
  damage damage: Int,
) -> Event(ConnectionEvent(Message, Answer)) {
  foe(
    strike_tell.Attacks(tell: strike_tell.Strike(
      key: strike_tell.Key(
        cast_id: 2_147_500_000,
        occasion: strike_tell.AtGo(phase: 0),
        unit_id:,
      ),
      from: fighter(),
      striker: spawn_support.beast_striker(),
      offence: Offence(
        blows: [
          Blow(
            spell4_effects_id: 62_159,
            damage_type:,
            damage: Worked(damage),
            delay_ms: 0,
            threat_multiplier: 1.0,
          ),
        ],
        crit_chance: 0.0,
        crit_severity: 1.5,
        strikethrough: 0.0,
      ),
      controls: [],
      gates: [],
      stack: None,
    )),
  )
}

/// The connection camped out of the world from `state`: the camp, its save and the
/// map's `Left`, back in character select.
pub fn camp_from(state: game_connection.State) -> game_connection.State {
  camp_steps(state:).0
}

/// The camp from `state`, with the step of each input in order: the 0xBF, the 0xC0 (the stay is
/// left and the save asked), the save's answer (the map's leave is asked) and the map's `Left`.
pub fn camp_steps(
  state state: game_connection.State,
) -> #(game_connection.State, List(ConnectionStep(Request))) {
  let #(state, started) = read(state:, bytes: camp_request_message(True))
  let #(state, finished) = read(state:, bytes: camp_finished_message())
  let #(state, saved) = answer(state:, taken: finished, outcome: place_saved())
  let #(state, left) =
    answer(state:, taken: saved, outcome: step.Answer(FromGame(FromMap(Left))))
  #(state, [started, finished, saved, left])
}

/// The frames of these ids, decoded by `decode`.
pub fn decoded(
  frames: List(Frame),
  id: Int,
  decode: fn(BitArray) -> Result(a, b),
) -> List(a) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == id {
      True -> decode(frame.body) |> result.replace_error(Nil)
      False -> Error(Nil)
    }
  })
}

/// The casts the frames start, in order.
pub fn starts_in(
  frames frames: List(Frame),
) -> List(spell_started.SpellStarted) {
  decoded(frames, spell_started.message_id, spell_started.decode)
}

/// The gos of the frames' casts, in order.
pub fn gos_in(frames frames: List(Frame)) -> List(spell_go.SpellGo) {
  decoded(frames, spell_go.message_id, spell_go.decode)
}

/// The ids of the casts the frames finish, in order.
pub fn finishes_in(frames frames: List(Frame)) -> List(Int) {
  decoded(frames, spell_finished.message_id, spell_finished.decode)
  |> list.map(fn(finished) { finished.cast_id })
}

/// The recipes the 0x085F frames the step writes tell the client, in order, by their
/// TradeskillSchematic2 ids.
pub fn recipes_told(taken taken: ConnectionStep(Request)) -> List(Int) {
  decoded(heard(taken, keyed()), 0x085F, schematic_learned.decode)
  |> list.map(fn(message) { message.tradeskill_schematic2_id })
}

/// The value each 0x93A among the frames gives property `property_id`, in order.
pub fn property_values(
  frames frames: List(Frame),
  property_id property_id: Int,
) -> List(Int) {
  decoded(frames, 0x093A, unit_properties_changed.decode)
  |> list.flat_map(fn(changed) { changed.properties })
  |> list.filter(fn(entry) { entry.property_id == property_id })
  |> list.map(fn(entry) { entry.value })
}

/// A creature's strike on the tests' player that kills it at once: the Beast's
/// strike with its blow raised to 100000, a blow no creature of the client strikes,
/// so a test reaches the death in one step. What the death writes does not read
/// the blow.
pub fn a_killing_strike() -> Event(ConnectionEvent(Message, Answer)) {
  a_strike_dealing(damage: 100_000)
}

/// The Battle Beast's strike on the tests' player, of `damage`.
pub fn a_strike_dealing(
  damage damage: Int,
) -> Event(ConnectionEvent(Message, Answer)) {
  a_strike_carrying(damage:, controls: [])
}

/// The same, carrying these crowd-control states.
pub fn a_strike_carrying(
  damage damage: Int,
  controls controls: List(strike_tell.ControlTell),
) -> Event(ConnectionEvent(Message, Answer)) {
  let offence = spawn_support.beast_attack().offence
  foe(
    strike_tell.Attacks(tell: strike_tell.Strike(
      key: strike_tell.Key(
        cast_id: 2_147_500_001,
        occasion: strike_tell.AtGo(phase: 0),
        unit_id: own_unit_id,
      ),
      from: fighter(),
      striker: spawn_support.beast_striker(),
      offence: spawn_support.dealing(offence:, damage:),
      controls:,
      gates: [],
      stack: None,
    )),
  )
}

/// `state`, fought by the Beast 7 and struck dead: the state, and the step of the
/// killing strike.
pub fn killed(
  state: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, _) =
    feed(state:, event: foe(strike_tell.Threatened(unit_id: 7, life: 3)))
  feed(state:, event: a_killing_strike())
}

/// The frames that are not of a death's wear (0x1a7, and 0x247 of type 29), in their order.
/// Where the wear stands among a death's frames is the order of two processes, which the unit
/// driver does not keep, so a test of what else a death writes leaves them out.
pub fn without_the_wear(frames frames: List(Frame)) -> List(Frame) {
  list.filter(frames, fn(frame) {
    case frame.message_id, combat_log.decode(frame.body) {
      0x01A7, _ -> False
      0x0247, Ok(CombatLog(entry: combat_log_entry.DurabilityLoss(_))) -> False
      _, _ -> True
    }
  })
}

/// Whether the step cancels the timer and then starts it for `after_ms`: the shell ends a
/// connection that starts a timer id already running, so the start follows a cancel.
pub fn restarts_timer(
  taken taken: ConnectionStep(Request),
  timer timer: step.TimerId,
  after_ms after_ms: Int,
) -> Bool {
  let cancel = OwnEffect(step.CancelTimer(timer:))
  let start = OwnEffect(step.StartTimer(timer:, after_ms:))
  let effects = support.effects_of(taken)
  list.contains(effects, start)
  && list.contains(
    list.take_while(effects, fn(effect) { effect != start }),
    cancel,
  )
}

/// The tests' player in the world, seen by connection 2, struck dead.
pub fn dead_in_world() -> #(game_connection.State, ConnectionStep(Request)) {
  killed(watched_by(state: in_world(), viewers: [2]))
}

/// 0x15a for the unit, the choice and the value, inside 0x038C.
pub fn choice_message(
  unit_id unit_id: Int,
  choice choice: Int,
  value value: Int,
) -> BitArray {
  world_message(
    message_id: 0x015A,
    body: message_support.choice_body(unit_id:, choice:, value:),
  )
}

/// Wake Here, as the Death addon sends it: the player's own unit, 1 and 0.
pub fn wake_here() -> BitArray {
  choice_message(unit_id: own_unit_id, choice: 1, value: 0)
}

/// The Holocrypt, as the Death addon sends it: the player's own unit, 2 and 0.
pub fn holocrypt() -> BitArray {
  choice_message(unit_id: own_unit_id, choice: 2, value: 0)
}

/// A map of the tests' realm that took the tests' player once and let it leave,
/// so its next join is unit 6, as the real map gives a new id to each join. The connections
/// it builds to ask its joins leave the join the test's host asked last, and the units beside
/// the test's states, as they were (`unit_driver.unharmed`): a test that builds the map
/// between the host's ask of a join and its answer would otherwise make the unit of the
/// answer from the join of the first entry.
pub fn map_after_a_stay() -> map.State {
  unit_driver.unharmed(fn() {
    let #(map_state, _) =
      mapped(map_state: map_with_four_players(), taken: joining().1)
    let #(map_state, left) = mapped(map_state:, taken: leaving_the_map().1)
    assert left == Left
    map_state
  })
}

/// The tests' player dead, after choosing the Holocrypt: the leave asked.
pub fn holocrypt_chosen() -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, _) = dead_in_world()
  read(state:, bytes: holocrypt())
}

/// The Holocrypt's leave answered `Left`: the join at the Holocrypt place asked.
pub fn holocrypt_joining() -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) = holocrypt_chosen()
  answer(state:, taken:, outcome: step.Answer(FromGame(FromMap(Left))))
}

/// The Holocrypt chosen by the dead player `dead`, its leave answered `Left` and its join
/// refused for want of a loadout, up to what that refusal makes.
pub fn holocrypt_refusing(
  dead dead: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) = read(state: dead, bytes: holocrypt())
  let #(state, taken) =
    answer(state:, taken:, outcome: step.Answer(FromGame(FromMap(Left))))
  answer(
    state:,
    taken:,
    outcome: step.Answer(
      FromGame(
        FromMap(
          map_message.NotJoined(reason: map_message.NoLoadout(
            class_id: 1,
            faction_id: 166,
          )),
        ),
      ),
    ),
  )
}

/// `holocrypt_refusing` with the save it asks answered: the client goes to character select. The
/// step is the refusal's.
pub fn holocrypt_refused(
  dead dead: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, refused) = holocrypt_refusing(dead:)
  let #(state, _) = answer(state:, taken: refused, outcome: place_saved())
  #(state, refused)
}

/// The Holocrypt's join answered by a map that gave the player's first unit
/// before: the player is in the world as unit 6.
pub fn at_the_holocrypt() -> #(game_connection.State, ConnectionStep(Request)) {
  at_the_holocrypt_in(map_after_a_stay())
}

/// The Holocrypt chosen by the dead player `dead`, its leave answered `Left`
/// and its join answered by a map that gave the player's first unit before.
pub fn at_the_holocrypt_from(
  dead dead: game_connection.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  at_the_holocrypt_from_at(dead:, filetime:)
}

/// The same, with the choice and both answers reaching the connection at this
/// system time, as a FILETIME.
pub fn at_the_holocrypt_from_at(
  dead dead: game_connection.State,
  filetime filetime: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let answered = fn(state, taken: ConnectionStep(Request), outcome) {
    let assert Some(ask) = support.asked(taken) as "the step ends in an ask"
    feed_at(
      state:,
      filetime:,
      event: step.OwnEvent(step.Answered(ask: ask.ask, outcome:)),
    )
  }
  let #(state, taken) =
    feed_at(
      state: dead,
      filetime:,
      event: step.OwnEvent(step.Read(holocrypt())),
    )
  let #(state, taken) =
    answered(state, taken, step.Answer(FromGame(FromMap(Left))))
  let #(_, joined) = mapped(map_state: map_after_a_stay(), taken:)
  answered(state, taken, step.Answer(FromGame(FromMap(joined))))
}

/// The Holocrypt's join answered by the map `map_state`.
pub fn at_the_holocrypt_in(
  map_state: map.State,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) = holocrypt_joining()
  let #(_, joined) = mapped(map_state:, taken:)
  answer(state:, taken:, outcome: step.Answer(FromGame(FromMap(joined))))
}

/// 0x7ff for the cast `cast_id` of `caster`, as a caster's rule tells it:
/// `opcode.0x7ff`'s fields with the safe values of the decode (0, 1 and 0).
pub fn spell_started_of(
  cast_id cast_id: Int,
  caster caster: Int,
) -> spell_started.SpellStarted {
  let position = spell_position.SpellPosition(x: 0, y: 0, z: 0)
  spell_started.SpellStarted(
    cast_id:,
    spell4_id: 32_893,
    root_spell4_id: 32_893,
    parent_spell4_id: 0,
    caster_unit_id: caster,
    caster_item_level: 0,
    primary_target_unit_id: caster,
    position:,
    yaw: 0,
    initial_positions: [],
    telegraph_positions: [],
    own_cast: 1,
    creature_activate: 0,
  )
}

/// The map's answer to the join, with the loadout these tables give the
/// character's class and faction in place of the planted one.
pub fn with_the_tables_loadout(
  joined joined: map_message.Outgoing,
  tables tables: store_tables.Tables,
  class_id class_id: Int,
) -> map_message.Outgoing {
  let assert map_message.Joined(
    unit:,
    address:,
    incarnation:,
    clock_origin_ms:,
    ..,
  ) = joined
    as "the map took the player"
  let assert Ok(held) =
    loadout.of(tables:, class_id: ClassId(class_id), faction_id: 166)
    as "the tables hold a Novice set for the class"
  map_message.Joined(
    unit:,
    loadout: held,
    address:,
    incarnation:,
    clock_origin_ms:,
    buildings: [],
  )
}

/// The connection after the map took a character of the class, with its entry burst,
/// on the client's tables.
pub fn entered_on_the_clients_tables(
  class_id class_id: Int,
  saved_health saved_health: Option(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_with(
    settings: Settings(..settings(), tables: client_tables.shared()),
    class_id:,
    saved_health:,
  )
}

/// The same with these settings; the map's answer carries the loadout their
/// tables give the class.
pub fn entered_with(
  settings settings: game_connection.Settings,
  class_id class_id: Int,
  saved_health saved_health: Option(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  entered_at_level(settings:, class_id:, level: 1, saved_health:)
}

/// The same for a character of this level.
pub fn entered_at_level(
  settings settings: game_connection.Settings,
  class_id class_id: Int,
  level level: Int,
  saved_health saved_health: Option(Int),
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) =
    joining_saved(
      in_character_select: in_select_from(accepted(settings).0),
      character: Character(
        ..world_character(),
        class_id: ClassId(class_id),
        level:,
      ),
      saved_health:,
    )
  answer(
    state:,
    taken:,
    outcome: step.Answer(
      FromGame(
        FromMap(with_the_tables_loadout(
          joined: map_answer(taken),
          tables: settings.tables,
          class_id:,
        )),
      ),
    ),
  )
}

/// The tests' player of this class in the world, its connection reading the
/// starting abilities' own trees (`character_tables.shared`), with
/// its unit id and the bag index of the ability of this Spell4Base.
pub fn entered_with_spell_trees(
  class_id class_id: Int,
  ability ability: Int,
) -> #(game_connection.State, Int, Int) {
  entered_with_server_proxies(
    class_id:,
    ability:,
    proxies: server_proxy_support.none(),
    tables: character_tables.shared(),
  )
}

/// The same with the server's Proxies planted into the abilities' trees
/// (genesis_prime/shared/spell/server_proxy) and these tables.
pub fn entered_with_server_proxies(
  class_id class_id: Int,
  ability ability: Int,
  proxies proxies: server_proxy.ServerProxies,
  tables tables: store_tables.Tables,
) -> #(game_connection.State, Int, Int) {
  let #(state, _, unit_id, bag_index) =
    entered_burst_with_server_proxies(
      class_id:,
      level: 1,
      ability:,
      proxies:,
      tables:,
    )
  #(state, unit_id, bag_index)
}

/// `entered_with_spell_trees` for a player of this level, who holds the abilities its
/// class has gained by it, and the step that took the player in, whose frames are the
/// entry burst.
pub fn entered_burst_with_spell_trees(
  class_id class_id: Int,
  level level: Int,
  ability ability: Int,
) -> #(game_connection.State, ConnectionStep(Request), Int, Int) {
  entered_burst_with_server_proxies(
    class_id:,
    level:,
    ability:,
    proxies: server_proxy_support.none(),
    tables: character_tables.shared(),
  )
}

fn entered_burst_with_server_proxies(
  class_id class_id: Int,
  level level: Int,
  ability ability: Int,
  proxies proxies: server_proxy.ServerProxies,
  tables tables: store_tables.Tables,
) -> #(game_connection.State, ConnectionStep(Request), Int, Int) {
  entered_burst_with_settings(
    settings: Settings(..settings(), tables:, server_proxies: proxies),
    class_id:,
    level:,
    ability:,
  )
}

/// `entered_burst_with_spell_trees` on these settings, whose tables the class's set is read
/// from.
pub fn entered_burst_with_settings(
  settings settings: game_connection.Settings,
  class_id class_id: Int,
  level level: Int,
  ability ability: Int,
) -> #(game_connection.State, ConnectionStep(Request), Int, Int) {
  let fresh = accepted(settings).0
  let #(state, entered) =
    entered_from(
      in_character_select: in_select_from(fresh),
      character: Character(
        ..world_character(),
        class_id: ClassId(class_id),
        level:,
      ),
    )
  let unit_id = player_in(entered).unit_id
  let bag_index =
    bag_index_of(tables: settings.tables, class_id:, level:, ability:)
  #(state, entered, unit_id, bag_index)
}

/// The bag index at which a player of the class at this level holds the ability (a
/// Spell4Base id), by the class's Novice set in the tables.
pub fn bag_index_of(
  tables tables: store_tables.Tables,
  class_id class_id: Int,
  level level: Int,
  ability ability: Int,
) -> Int {
  let assert Ok(set) =
    loadout.of(tables:, class_id: ClassId(class_id), faction_id: 166)
    as "the tables hold the class's Novice set"
  let assert Ok(bag_index) =
    list.index_map(ability_book.bag(loadout: set, level:), fn(base, index) {
      #(base, index)
    })
    |> list.key_find(Spell4BaseId(ability))
    as "a player of the class at this level holds the ability"
  bag_index
}

/// A step of the connection at the monotonic time `ms`.
pub fn at(
  state state: game_connection.State,
  ms ms: Int,
  event event: step.Event(
    step.ConnectionEvent(exchange.Message, exchange.Answer),
  ),
) -> #(game_connection.State, ConnectionStep(Request)) {
  step(state:, input: support.input_at_ms(ms:, event:))
}

/// The connection after `timer` fired at the monotonic time `ms`.
pub fn fired_at(
  state state: game_connection.State,
  timer timer: TimerId,
  ms ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  at(state:, ms:, event: OwnEvent(TimerFired(timer)))
}

/// The 0x35C bodies the step writes, in order.
pub fn quest_states(taken taken: ConnectionStep(Request)) -> List(BitArray) {
  written(taken:)
  |> list.filter(fn(frame) { frame.message_id == 0x035C })
  |> list.map(fn(frame) { frame.body })
}

/// The step, and each strike it and the steps after it tell a creature answered as
/// landed at `ms`, in order.
pub fn landing(
  state state: game_connection.State,
  ms ms: Int,
  taken taken: ConnectionStep(Request),
) -> #(game_connection.State, List(ConnectionStep(Request))) {
  landing_but_deflected(state:, ms:, taken:, deflecting: [])
}

/// `landing`, with the strikes told to the units `deflecting` answered as deflected.
pub fn landing_but_deflected(
  state state: game_connection.State,
  ms ms: Int,
  taken taken: ConnectionStep(Request),
  deflecting deflecting: List(Int),
) -> #(game_connection.State, List(ConnectionStep(Request))) {
  list.fold(strikes_told(taken), #(state, [taken]), fn(so_far, strike) {
    let #(state, steps) = so_far
    let event = case list.contains(deflecting, strike.0) {
      True ->
        answered(
          key: strike.1,
          outcome: strike_tell.Deflected(gates_passed: []),
        )
      False -> landed(key: strike.1)
    }
    let #(state, after) = at(state:, ms:, event:)
    let #(state, more) =
      landing_but_deflected(state:, ms:, taken: after, deflecting:)
    #(state, list.append(steps, more))
  })
}

/// The step, and each strike it and the steps after it tell a creature answered as
/// landed at `ms` with a description of each blow the strike carries, in order.
pub fn landing_with_its_blows(
  state state: game_connection.State,
  ms ms: Int,
  taken taken: ConnectionStep(Request),
) -> #(game_connection.State, List(ConnectionStep(Request))) {
  let told = list.map(strikes_of(taken), fn(strike) { strike.1 })
  list.fold(told, #(state, [taken]), fn(so_far, tell) {
    let #(state, steps) = so_far
    let described =
      list.map(tell.offence.blows, fn(blow) {
        let assert Worked(whole) = blow.damage
          as "a creature's blow is worked out at the creature"
        hit.Description(
          spell4_effects_id: blow.spell4_effects_id,
          delay_ms: blow.delay_ms,
          damage: spell_damage_description.SpellDamageDescription(
            raw_damage: whole,
            scaled_raw_damage: whole,
            absorbed: 0,
            shield_absorbed: 0,
            health_damage_with_overkill: whole,
            overkill: 0,
            glance: 0,
            killed: 0,
            combat_result: combat_result.Hit,
            damage_type: damage_type.Magic,
            hits: [],
          ),
        )
      })
    let #(state, after) =
      at(
        state:,
        ms:,
        event: answered(
          key: tell.key,
          outcome: strike_tell.Landed(
            descriptions: described,
            controls: [],
            armor_removed: 0,
            gates_passed: [],
            stack: None,
          ),
        ),
      )
    let #(state, more) = landing_with_its_blows(state:, ms:, taken: after)
    #(state, list.append(steps, more))
  })
}

/// The cast rule's timers the steps start, due from `ms`, less those they cancel.
pub fn cast_timers(
  steps steps: List(ConnectionStep(Request)),
  ms ms: Int,
) -> List(#(Int, TimerId)) {
  let effects = list.flat_map(steps, support.effects_of)
  let cancelled =
    list.filter_map(effects, fn(effect) {
      case effect {
        OwnEffect(CancelTimer(timer:)) -> Ok(timer)
        OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
          Error(Nil)
      }
    })
  list.filter_map(effects, fn(effect) {
    case effect {
      OwnEffect(StartTimer(timer:, after_ms:)) ->
        case cast_state.owns(timer:) && !list.contains(cancelled, timer) {
          True -> Ok(#(ms + after_ms, timer))
          False -> Error(Nil)
        }
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
}

/// How a step is answered: the world beside the connection (nothing, a creature, a
/// flag), the connection and the monotonic time `ms` in, the world and the connection
/// after, and the steps the answers took, the step itself first (`landing`).
pub type Answering(world) =
  fn(world, game_connection.State, Int, ConnectionStep(Request)) ->
    #(world, game_connection.State, List(ConnectionStep(Request)))

/// The answer where every strike told lands at once (`landing`).
fn landed_at_once(
  world world: Nil,
  state state: game_connection.State,
  ms ms: Int,
  taken taken: ConnectionStep(Request),
) -> #(Nil, game_connection.State, List(ConnectionStep(Request))) {
  let #(state, steps) = landing(state:, ms:, taken:)
  #(world, state, steps)
}

/// The answer where every strike told lands at once with a description of each of its
/// blows (`landing_with_its_blows`).
pub fn landed_with_its_blows(
  world world: Nil,
  state state: game_connection.State,
  ms ms: Int,
  taken taken: ConnectionStep(Request),
) -> #(Nil, game_connection.State, List(ConnectionStep(Request))) {
  let #(state, steps) = landing_with_its_blows(state:, ms:, taken:)
  #(world, state, steps)
}

/// The cast rule's timers fired in time order up to `until_ms`, each step answered
/// by `answer`: the connection, the world and every step taken.
pub fn casts_run_answered(
  state state: game_connection.State,
  world world: world,
  pending pending: List(#(Int, TimerId)),
  until_ms until_ms: Int,
  steps steps: List(ConnectionStep(Request)),
  answer answer: Answering(world),
) -> #(game_connection.State, world, List(ConnectionStep(Request))) {
  let #(state, world, _, steps) =
    casts_left_answered(state:, world:, pending:, until_ms:, steps:, answer:)
  #(state, world, steps)
}

/// `casts_run_answered`, and the timers still due after `until_ms` as well, to run on
/// from a later point.
pub fn casts_left_answered(
  state state: game_connection.State,
  world world: world,
  pending pending: List(#(Int, TimerId)),
  until_ms until_ms: Int,
  steps steps: List(ConnectionStep(Request)),
  answer answer: Answering(world),
) -> #(
  game_connection.State,
  world,
  List(#(Int, TimerId)),
  List(ConnectionStep(Request)),
) {
  case
    list.sort(pending, fn(first, second) { int.compare(first.0, second.0) })
  {
    [#(due, timer), ..rest] if due <= until_ms -> {
      let #(state, fired) =
        at(state:, ms: due, event: OwnEvent(TimerFired(timer:)))
      let #(world, state, more) = answer(world, state, due, fired)
      casts_left_answered(
        state:,
        world:,
        pending: list.append(rest, cast_timers(steps: more, ms: due)),
        until_ms:,
        steps: list.append(steps, more),
        answer:,
      )
    }
    sorted -> #(state, world, sorted, steps)
  }
}

/// The step of a press (0x009A) of the bag index with the client's cast id, at the unit
/// `target` (0 for none), at the monotonic time `ms`.
pub fn pressed_at(
  state state: game_connection.State,
  bag_index bag_index: Int,
  client_cast_id client_cast_id: Int,
  target target: Int,
  ms ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  at(
    state:,
    ms:,
    event: OwnEvent(
      step.Read(world_message(
        message_id: 0x009A,
        body: cast_support.press_body(
          client_cast_id:,
          bag_index:,
          target:,
          press: 1,
        ),
      )),
    ),
  )
}

/// Phantasmal Armor (Spell4Base 19033, an Esper's at level 6; the tables need the
/// SpellLevel row that gives it) pressed at 1000 ms at the player of connection
/// `ally_connection`, unit `ally_unit`, which the caster's connection shows: the connection
/// after the press, with connection 2 among its viewers, and the press's step.
pub fn armor_pressed_at_the_ally(
  tables tables: store_tables.Tables,
  ally_connection ally_connection: Int,
  ally_unit ally_unit: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, _) =
    entered_at_level(
      settings: Settings(..settings(), tables:),
      class_id: 3,
      level: 6,
      saved_health: None,
    )
  let bag_index = bag_index_of(tables:, class_id: 3, level: 6, ability: 19_033)
  let state = watched_by(state:, viewers: [2])
  let #(state, _) =
    feed(
      state:,
      event: sent_by_the_map(SeenBy(
        by: viewer_address(ally_connection),
        unit_id: ally_unit,
        generation: viewer_sight(ally_connection),
      )),
    )
  let #(state, _) =
    feed(
      state:,
      event: sent_by_a_peer(news_of(
        unit_id: ally_unit,
        news: Appeared(
          unit: UnitCreatePlayer(..another_unit(), unit_id: ally_unit),
          generation: generation.first(),
          ride: None,
          place: player_life_support.place(),
        ),
      )),
    )
  pressed_at(state:, bag_index:, client_cast_id: 1, target: ally_unit, ms: 1000)
}

/// A press of the bag index at `ms`, and the cast timers it leads to up to
/// `until_ms`, each step answered by `answer`: the connection, the world and every
/// step taken.
pub fn pressed_until_answered(
  state state: game_connection.State,
  world world: world,
  bag_index bag_index: Int,
  client_cast_id client_cast_id: Int,
  ms ms: Int,
  until_ms until_ms: Int,
  answer answer: Answering(world),
) -> #(game_connection.State, world, List(ConnectionStep(Request))) {
  let #(state, pressed) =
    pressed_at(state:, bag_index:, client_cast_id:, target: 0, ms:)
  let #(world, state, steps) = answer(world, state, ms, pressed)
  casts_run_answered(
    state:,
    world:,
    pending: cast_timers(steps:, ms:),
    until_ms:,
    steps:,
    answer:,
  )
}

/// The cast rule's timers fired in time order up to `until_ms`, with every strike
/// landing: the connection and every step taken.
pub fn casts_run(
  state state: game_connection.State,
  pending pending: List(#(Int, TimerId)),
  until_ms until_ms: Int,
  steps steps: List(ConnectionStep(Request)),
) -> #(game_connection.State, List(ConnectionStep(Request))) {
  let #(state, _, steps) =
    casts_run_answered(
      state:,
      world: Nil,
      pending:,
      until_ms:,
      steps:,
      answer: landed_at_once,
    )
  #(state, steps)
}

/// `casts_run`, and the timers still due after `until_ms` as well.
pub fn casts_left(
  state state: game_connection.State,
  pending pending: List(#(Int, TimerId)),
  until_ms until_ms: Int,
  steps steps: List(ConnectionStep(Request)),
) -> #(
  game_connection.State,
  List(#(Int, TimerId)),
  List(ConnectionStep(Request)),
) {
  let #(state, _, pending, steps) =
    casts_left_answered(
      state:,
      world: Nil,
      pending:,
      until_ms:,
      steps:,
      answer: landed_at_once,
    )
  #(state, pending, steps)
}

/// A press of the bag index at `ms`, and the cast timers it leads to up to
/// `until_ms`, each strike landing.
pub fn pressed_until(
  state state: game_connection.State,
  bag_index bag_index: Int,
  client_cast_id client_cast_id: Int,
  ms ms: Int,
  until_ms until_ms: Int,
) -> #(game_connection.State, List(ConnectionStep(Request))) {
  let #(state, _, steps) =
    pressed_until_answered(
      state:,
      world: Nil,
      bag_index:,
      client_cast_id:,
      ms:,
      until_ms:,
      answer: landed_at_once,
    )
  #(state, steps)
}

/// The body of a 0x182 of the item at `from` to the empty or other place `to`.
pub fn item_move_body(
  from from: item_place.ItemPlace,
  to to: item_place.ItemPlace,
) -> BitArray {
  let assert Ok(body) = item_move.encode(item_move.ItemMove(from:, to:))
    as "two places of 9 and 32 bits fit the message"
  body
}

/// A 0x182 of the item at `from` to the empty or other place `to`, as the client sends
/// it, inside 0x038C.
pub fn item_moved_message(
  from from: item_place.ItemPlace,
  to to: item_place.ItemPlace,
) -> BitArray {
  world_message(
    message_id: item_move.message_id,
    body: item_move_body(from:, to:),
  )
}

/// The connection that took the client's message that changes a held item at `ms`,
/// asked the store, and was given its answer that the change is saved, at the same
/// time: the state and the step of the answer.
pub fn item_change_saved(
  state state: game_connection.State,
  ms ms: Int,
  message message: BitArray,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let #(state, taken) = at(state:, ms:, event: OwnEvent(step.Read(message)))
  let assert Some(ask) = support.asked(taken) as "the step ends in an ask"
  at(
    state:,
    ms:,
    event: OwnEvent(step.Answered(
      ask: ask.ask,
      outcome: step.Answer(FromStore(store.ForItems(store.ItemsSaved))),
    )),
  )
}

/// The handle of the unit the tests' map started for the tests' player, not yet entered.
pub fn the_unit() -> unit_handle.Unit {
  unit_handle.started(
    placement: world_entry_support.start_inputs(class_id: 4, level: 1).1,
    character: world_entry_support.a_character().address,
  )
}

/// A connection's session in `status`, on the tests' settings, as its first input finds
/// it: for a test that gives a function of the connection's rule a session directly.
pub fn session_in(
  status status: connection_state.Status,
) -> connection_state.Session {
  let settings = settings()
  connection_state.Session(
    settings:,
    link: client_connection.link(
      connection: ConnectionId(1),
      peer: support.peer,
      seed: <<1>>,
      ordinal: 1,
      bucket: settings.rate,
      now: step.Now(monotonic_ms: 0, filetime: 0),
    ),
    pending: <<>>,
    linking: game_link.accepted(
      settings: connection_state.link_settings(settings),
      connection: ConnectionId(1),
    ).0,
    to_link: [],
    unhandled_channels_logged: set.new(),
    unknown_zones_logged: set.new(),
    next_whisper: 1,
    invite_numbers: friend_invite.first_numbers(),
    next_group_watch: group.new().next_watch,
    next_guild_invite: guild_invite.first_number(),
    last_channel_entry: 0,
    carried: unit_carried.Carried(
      move_seq: 0,
      report_seq: 0,
      unrelayed_logged: set.new(),
      sprint_setting: sprint_rule.sprint_setting,
      charges: ability_charges.new(),
      camping: False,
      moving: False,
    ),
    plays: 0,
    starts: 0,
    paused: False,
    ending: None,
    recoveries: connection_state.no_recoveries,
    status:,
  )
}

/// The timers the step starts with their waits, in order.
pub fn timers_started(
  taken taken: ConnectionStep(Request),
) -> List(#(step.TimerId, Int)) {
  list.filter_map(support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(StartTimer(timer:, after_ms:)) -> Ok(#(timer, after_ms))
      OwnEffect(_) | Watch(..) | Unwatch(..) | step.Log(..) | step.Stop ->
        Error(Nil)
    }
  })
}

/// The ids and bodies the step writes to the client, in order.
pub fn written_pairs(
  taken taken: ConnectionStep(Request),
) -> List(#(Int, BitArray)) {
  list.map(written(taken:), fn(frame: Frame) { #(frame.message_id, frame.body) })
}

/// The position the one 0x638 among the frames puts the player at.
pub fn placed_at(frames frames: List(Frame)) -> UnitPositionCommand {
  let assert [placement] =
    list.filter(frames, fn(frame) { frame.message_id == 0x0638 })
    as "the move writes one 0x638"
  let assert Ok(moved) = unit_movement.decode(placement.body)
    as "the frame is a 0x638"
  let assert [relayed_movement.Position(position), ..] = moved.commands
    as "the first command is the position"
  position
}

/// A Spellslinger of level 10 on the client's tables (the files must be on the machine) that
/// pressed Healing Salve (Spell4Base 23468) at 2000 ms with the unit 9, connection 3's player,
/// in its sight, and whose go has run: the cast holds Proc row 86457 on the ally and has told
/// the ally's connection. The state and the steps of the press and its timers.
pub fn spellslinger_holding_a_salve_on_the_ally() -> #(
  game_connection.State,
  List(ConnectionStep(Request)),
) {
  let tables = client_tables.shared()
  let #(state, _) =
    entered_at_level(
      settings: Settings(..settings(), tables:),
      class_id: 7,
      level: 10,
      saved_health: None,
    )
  let bag_index = bag_index_of(tables:, class_id: 7, level: 10, ability: 23_468)
  let #(state, _) =
    feed(
      state:,
      event: sent_by_the_map(SeenBy(
        by: viewer_address(3),
        unit_id: 9,
        generation: generation.first(),
      )),
    )
  let #(state, _) = feed(state:, event: event_of(Appears))
  let #(state, pressed) =
    at(
      state:,
      ms: 2000,
      event: OwnEvent(
        step.Read(world_message(
          message_id: 0x009A,
          body: cast_support.press_body(
            client_cast_id: 2000,
            bag_index:,
            target: 0,
            press: 1,
          ),
        )),
      ),
    )
  list.fold(
    cast_timers(steps: [pressed], ms: 2000),
    #(state, [pressed]),
    fn(so_far, due) {
      let #(state, taken) = so_far
      let #(state, more) = fired_at(state:, timer: due.1, ms: due.0)
      #(state, list.append(taken, [more]))
    },
  )
}

/// Spell4Effects 62024 on the ally alone with instance count 1, ignore-cooldown 1 and no
/// positions (`opcode.0x7ff`, `opcode.0x7f4`), written out here, not built by `held_start`.
pub fn held_cast_started(
  cast_id cast_id: Int,
  caster caster: Int,
) -> unit_news.News {
  unit_news.HeldCastStarted(
    start: spell_started.SpellStarted(
      ..spell_started_of(cast_id:, caster:),
      spell4_id: 32_823,
      root_spell4_id: 32_823,
      primary_target_unit_id: 9,
    ),
    go: spell_go.SpellGo(
      cast_id:,
      ignore_cooldown: 1,
      destination: spell_position.SpellPosition(x: 0, y: 0, z: 0),
      targets: [
        cast_support.listed_target_info(
          unit_id: 9,
          index: 0,
          count: 1,
          effects: [
            cast_support.listed_effect_info(
              effect_id: 62_024,
              instance_id: 1,
              delay_ms: 0,
              lifetime_ms: 10_000,
            ),
          ],
        ),
      ],
      initial_positions: [],
      telegraph_positions: [],
      missiles: [],
      phase: 0,
    ),
  )
}

/// The 0x262 of a Holoring (Creature2 73416, a type 10 object of world 3460's
/// start) as unit `unit_id`.
pub fn object_unit(unit_id: Int) -> #(SpawnId, Created) {
  spawn_support.seen(
    object: spawn_support.holoring(
      number: unit_id,
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 5967,
        x: 1.0,
        y: 2.0,
        z: 3.0,
      ),
    ),
    unit_id:,
  )
}
