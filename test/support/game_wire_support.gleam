//// The setup the whole-server wire tests (`game_wire_*_test`) share: the tree on a driven
//// clock with the account of the library's vector, the session key its hand-off holds, a
//// player created and played into the world, two players on one map, a world with planted
//// spawns, and the readers of the frames a client hears. A helper only one test file uses sits
//// in that file.

import bots/bot_frames
import bots/fight_bot
import bots/game_client
import bots/item_bot
import bots/silence
import bots/socket_read
import character/world_entry_support
import data/world/terrain_support
import genesis_prime
import genesis_prime/character/quest/arrival_objective
import genesis_prime/character/quest/click_objective
import genesis_prime/character/quest/held_objective
import genesis_prime/character/quest/kill_objective
import genesis_prime/character/quest/objective
import genesis_prime/character/quest/tool_objective
import genesis_prime/character/vendor/vendor
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/character_list
import genesis_prime/data/message/character_list_entry
import genesis_prime/data/message/create_character_result
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/housing_residences
import genesis_prime/data/message/housing_result
import genesis_prime/data/message/play_character.{PlayCharacter}
import genesis_prime/data/message/unit_create_creature
import genesis_prime/data/message/unit_create_player
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/data/world/public_event
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message as map_message
import genesis_prime/map/registry as world_map_registry
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/game_settings.{type GameSettings}
import genesis_prime/platform/hand_off.{Holder, Put, SessionKey}
import genesis_prime/platform/login/guid
import genesis_prime/platform/migration
import genesis_prime/platform/readiness
import genesis_prime/platform/service/service
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{type AccountId, AccountId}
import genesis_prime/root/content/cave_entrance as content_cave_entrance
import genesis_prime/root/content/content
import genesis_prime/root/content/creature_drop as content_creature_drop
import genesis_prime/root/content/creature_set as content_creature_set
import genesis_prime/root/content/harvest as content_harvest
import genesis_prime/root/content/objective_set
import genesis_prime/root/content/place_goal_marker as content_place_goal_marker
import genesis_prime/root/content/projector_landing as content_projector_landing
import genesis_prime/root/content/server_proxy as content_server_proxy
import genesis_prime/root/content/spawn as content_spawn
import genesis_prime/root/content/standing_creature as content_standing_creature
import genesis_prime/root/content/terrain as content_terrain
import genesis_prime/root/content/tutorial_quest as content_tutorial_quest
import genesis_prime/root/content/vendor as content_vendor
import genesis_prime/root/content/zone_welcome as content_zone_welcome
import genesis_prime/root/server
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/creature/static_object
import genesis_prime/shared/unit/unit_fields
import genesis_prime/unit/creature/creature_registry
import gleam/bool
import gleam/dict
import gleam/erlang/process
import gleam/float
import gleam/function
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/system
import gleam/result
import gleam/set
import gleam_community/maths
import pog
import root/ask_support
import shared/combat/rating_support
import shared/creature/spawn_support
import support/character_support
import support/character_tables
import support/connection_rule_support as support
import support/content_support
import support/driven_time
import support/fixture_tables
import support/game_connection_support
import support/language_file_support
import support/late_sends_support
import support/login_support
import support/owned_key
import support/path_unlock_support
import support/place_support
import support/planted_table
import support/vendor_support
import tools/import_world_data
import tools/open_wait

/// Kills the run of the map `map` that the server's Maps holds, starting one if none does.
pub fn crash_map(
  started started: login_support.Started,
  map map: MapId,
) -> Nil {
  let assert Ok(found) =
    open_wait.named("Maps to answer the find", fn() {
      world_map_registry.find_or_start(
        started.settings.world.maps,
        map,
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
      )
    })
    as "the map runs"
  process.kill(found.pid)
}

/// The 16 bytes the client shows as its session key: the wire bytes of the
/// GUID the hand-off holds.
pub fn session_key() -> BitArray {
  guid.to_wire(support.guid_of(1))
}

/// The number of an account, as the client sends it in 0x058F.
pub fn account_number(account: AccountId) -> Int {
  let AccountId(number) = account
  number
}

/// The tree on the driven clock `time` with the account of the library's vector
/// inserted, the game listener's port and the account.
pub fn start(
  time time: driven_time.Time,
) -> #(login_support.Started, Int, AccountId) {
  let #(started, ports, account_id) = login_support.start_with_jim(time:)
  #(started, ports.game_port, AccountId(account_id))
}

/// How long the hand-off holds a session key the auth server gives on this tree:
/// the `session_key_lifetime_ms` of its auth settings, which the auth connection
/// puts in each Put it sends the hand-off.
pub fn session_key_lifetime_ms(started: login_support.Started) -> Int {
  started.settings.login.auth.settings.session_key_lifetime_ms
}

/// Puts `key` in the tree's hand-off, held for the account.
pub fn hold_session_key(
  started started: login_support.Started,
  account account: AccountId,
  login_name login_name: String,
  game_account_id game_account_id: guid.Guid,
  key key: guid.Guid,
) -> Nil {
  assert offer_session_key(
      started:,
      account:,
      login_name:,
      game_account_id:,
      key:,
    )
    == hand_off.Kept
    as "the hand-off kept the session key"
  Nil
}

/// What the hand-off answers a put of `key` for the account: `Kept` when it holds
/// no such key, `AlreadyHeld` when it does.
pub fn offer_session_key(
  started started: login_support.Started,
  account account: AccountId,
  login_name login_name: String,
  game_account_id game_account_id: guid.Guid,
  key key: guid.Guid,
) -> hand_off.Answer {
  let #(_sent, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      service.call(
        started.settings.hand_off,
        Put(
          key: SessionKey(key),
          holder: Holder(account_id: account, login_name:, game_account_id:),
          lifetime_ms: session_key_lifetime_ms(started),
        ),
        reply,
      )
    })
  answer
}

/// A create request for CharacterCreation row 466 with a path of 1 and the
/// look of labels 2 and 22, as the client's bytes.
pub fn create_request(name: String) -> BitArray {
  character_support.create_request_of_row(
    name,
    creation_id: 466,
    labels: [2, 22],
    values: [1, 1],
  )
}

pub fn created_result(
  game: game_client.Game,
) -> create_character_result.CreateCharacterResult {
  character_support.create_result_in(game_client.read(game:, count: 1))
}

/// Connects a client with the account's held session key and sends 0x07E0,
/// reading the list it gets.
pub fn in_select(
  started started: login_support.Started,
  port port: Int,
  account account: AccountId,
) -> game_client.Game {
  connected_as(
    started:,
    port:,
    account:,
    login_name: "jim",
    game_account_id: support.jim().game_account_id,
    key: support.guid_of(1),
  )
}

/// Sends 0x07DD for the character.
pub fn send_play(
  game game: game_client.Game,
  character_id character_id: Int,
) -> Nil {
  let assert Ok(body) = play_character.encode(PlayCharacter(character_id:))
    as "0x07DD encodes"
  game_client.send(game:, message_id: 0x07DD, body:)
}

/// The character plays; gives the bytes read beyond its entry burst.
pub fn plays(
  game game: game_client.Game,
  character_id character_id: Int,
) -> BitArray {
  send_play(game:, character_id:)
  let #(_burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  have
}

/// The character plays: every frame of the entry and of what follows it until the server is
/// quiet, and the bytes read beyond them.
pub fn plays_until_quiet(
  time time: driven_time.Time,
  game game: game_client.Game,
  character_id character_id: Int,
) -> #(List(Frame), BitArray) {
  send_play(game:, character_id:)
  let #(burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  let #(after, have) = read_settled(time:, game:, have:)
  #(list.append(burst, after), have)
}

/// Asks for the list again, as the client does when it opens character select,
/// and gives its entries.
pub fn listed_entries(
  game: game_client.Game,
) -> List(character_list_entry.CharacterListEntry) {
  game_client.send(game:, message_id: 0x07E0, body: <<>>)
  let assert [_tier, _entitlements, _currencies, _level, listed] =
    game_client.read(game:, count: 5)
  let assert Ok(list) = character_list.decode(listed.body)
  list.characters
}

// ---- the player moves and the place is kept ----

/// Sends 0x0637 holding a position and a rotation, as the client's movement
/// update does (opcode.0x637).
pub fn send_move(
  game game: game_client.Game,
  position position: #(Float, Float, Float),
  rotation rotation: #(Float, Float, Float),
) -> Nil {
  let body =
    game_client.moves_body(client_clock: 0x1234, commands: [
      game_client.position_command(x: position.0, y: position.1, z: position.2),
      game_client.rotation_command(
        yaw: rotation.0,
        pitch: rotation.1,
        roll: rotation.2,
      ),
    ])
  game_client.send_world(game:, message_id: 0x0637, body:)
}

/// The health the client is created with: stat 0 of the 0x262 among `frames`
/// (`opcode.0x262`).
pub fn health_in(frames frames: List(Frame)) -> Int {
  let assert Ok(health) =
    unit_fields.stat(
      tail: game_client.unit_create_player_in(frames:).tail,
      stat_id: unit_fields.health_stat,
    )
    as "the player's 0x262 holds stat 0 as an integer"
  health
}

// ---- the camp ----

/// The camp countdown the bot's server is started with, in milliseconds: small,
/// since the bot sends 0xC0 as soon as it has read the 0x92 and never waits it
/// out (opcode.0xc0: a Quit does the same).
pub const bot_countdown_ms = 1500

/// The unit ids the 0x355 among the frames remove, in the order sent.
pub fn destroyed_units(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == unit_destroyed.message_id {
      True ->
        unit_destroyed.decode(frame.body)
        |> result.map(fn(destroyed) { destroyed.unit_id })
        |> result.replace_error(Nil)
      False -> Error(Nil)
    }
  })
}

/// The player `new_player` made as `number`, 2 or more, connected to character select again
/// after its connection closed; its account is the one that holds `character_id`.
pub fn connected_again(
  started started: login_support.Started,
  port port: Int,
  number number: Int,
  character_id character_id: Int,
) -> game_client.Game {
  connected_as(
    started:,
    port:,
    account: AccountId(path_unlock_support.account_of(
      pool: pog.named_connection(started.settings.pool.pool_name),
      character: character_id,
    )),
    login_name: "player" <> int.to_string(number),
    game_account_id: support.guid_of(0x20 + number),
    key: support.guid_of(number),
  )
}

// ---- two players see each other ----

/// Puts a session key in the hand-off for an account and connects a client with
/// it, reading its character list: the client is in character select.
pub fn connected_as(
  started started: login_support.Started,
  port port: Int,
  account account: AccountId,
  login_name login_name: String,
  game_account_id game_account_id: guid.Guid,
  key key: guid.Guid,
) -> game_client.Game {
  hold_session_key(started:, account:, login_name:, game_account_id:, key:)
  let game =
    game_client.connect(
      port:,
      account_id: account_number(account),
      session_key: guid.to_wire(key),
      account_name: login_name,
      limit: socket_read.Open,
    )
  game_client.send(game:, message_id: 0x07E0, body: <<>>)
  let assert [_, _, _, _, _] = game_client.read(game:, count: 5)
  game
}

/// The unit id of a 0x262.
pub fn unit_of(frame: Frame) -> Int {
  assert frame.message_id == 0x0262 as "the frame is a 0x262"
  let assert Ok(unit) = unit_create_player.decode(frame.body) as "0x262 decodes"
  unit.unit_id
}

/// Two clients of two accounts, each with a character, connected in character
/// select; the first plays its character into an empty map, then the second
/// plays its own into the same map. What each read of the entry is.
pub type TwoEntered {
  TwoEntered(
    started: login_support.Started,
    first: game_client.Game,
    second: game_client.Game,
    /// The first player's character id, which it plays again after a camp.
    first_character: Int,
    second_character: Int,
    /// The first client's whole entry burst.
    first_burst: List(Frame),
    /// The frames the first client read while it acted before the second played.
    first_acted: List(Frame),
    /// The second client's whole entry burst and, after it, the 0x262 of the
    /// first player.
    second_burst: List(Frame),
    /// The 0x262 of the second player the first client was sent.
    seen_second: Frame,
    first_have: BitArray,
    second_have: BitArray,
  )
}

/// `ids`, the ids of an entry burst, with the Challenge log's list, 0xC7, right after the path's
/// 0x6B4 (`world_entry`), as the burst is at the place `character_support.insert_at_level` stores
/// (world 1387, zone 1100, which sits in top zone 137, where the fixture's Challenge rows 178 and
/// on are listed). A zone with no challenge row writes no 0xC7, so the entry of the created
/// character at zone 6009 is `game_client.world_entry_ids` itself.
pub fn with_challenges(ids ids: List(Int)) -> List(Int) {
  list.flat_map(ids, fn(id) {
    case id {
      0x06B4 -> [id, 0x00C7]
      _ -> [id]
    }
  })
}

/// The messages of an entry burst the client reads before the zone channel's, at that place.
pub fn burst_length() -> Int {
  list.length(with_challenges(ids: game_client.world_entry_ids))
}

/// A player of an account of its own with a character, connected in character
/// select: the first is the library's account, the others are made for a test.
pub fn new_player(
  started started: login_support.Started,
  number number: Int,
  character_name character_name: String,
) -> #(game_client.Game, Int) {
  new_player_of_class(started:, number:, character_name:, class_id: 4)
}

/// A player as `new_player` makes it, of the class given.
pub fn new_player_of_class(
  started started: login_support.Started,
  number number: Int,
  character_name character_name: String,
  class_id class_id: Int,
) -> #(game_client.Game, Int) {
  new_player_at_level(started:, number:, character_name:, class_id:, level: 9)
}

/// A player as `new_player` makes it, of the class and the level given.
pub fn new_player_at_level(
  started started: login_support.Started,
  number number: Int,
  character_name character_name: String,
  class_id class_id: Int,
  level level: Int,
) -> #(game_client.Game, Int) {
  new_player_of_path(
    started:,
    number:,
    character_name:,
    class_id:,
    path: 2,
    level:,
    guid_of: support.guid_of,
  )
}

/// A new player of the server saved on its own plot, holding a residence: the connection, the
/// character and the residence id.
pub fn on_its_plot(
  started started: login_support.Started,
  pool pool: pog.Connection,
  number number: Int,
  name name: String,
) -> #(game_client.Game, Int, Int) {
  let #(game, character) =
    new_player_at_level(
      started:,
      number:,
      character_name: name,
      class_id: 4,
      level: 14,
    )
  let plot = world_entry_support.skyplot_place()
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: start_place.world_id(plot),
    world_zone_id: start_place.world_zone_id(plot),
    position: skyplot_entry,
  )
  let residence_id =
    character_support.give_residence(
      pool:,
      character_id: character,
      housing_property_info_id: 35,
    )
  #(game, character, residence_id)
}

/// The residence ids of the 0x04DF records among the frames.
pub fn residences_of(frames frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(
    frames,
    housing_residences.message_id,
    housing_residences.decode,
  )
  |> list.flat_map(fn(message) { message.residences })
  |> list.map(fn(record) { record.residence_id })
}

/// The character ids of the players the frames create.
pub fn players_in(frames: List(Frame)) -> List(Int) {
  // Creatures are created by the same message, so each frame is read alone.
  list.filter_map(frames, fn(frame) {
    game_client.player_created_in(frames: [frame])
  })
  |> list.map(fn(player) { player.character_id })
}

/// A player as `new_player` makes it, of the class, the path and the level given, with the
/// GUIDs of its account (`guid_of(0x20 + number)`) and its key (`guid_of(number)`) that
/// `guid_of` builds: the library's counts repeat every 256 numbers, so a run of more
/// players brings a count of its own.
pub fn new_player_of_path(
  started started: login_support.Started,
  number number: Int,
  character_name character_name: String,
  class_id class_id: Int,
  path path: Int,
  level level: Int,
  guid_of guid_of: fn(Int) -> guid.Guid,
) -> #(game_client.Game, Int) {
  let port = login_support.ports(started).game_port
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let login_name = case number {
    1 -> "jim"
    _ -> "player" <> int.to_string(number)
  }
  let #(account, game_account_id) = case number {
    1 -> #(
      AccountId(login_support.insert_jim(started)),
      support.jim().game_account_id,
    )
    _ -> {
      let id = guid_of(0x20 + number)
      #(
        AccountId(login_support.insert_other(
          started:,
          login_name:,
          game_account_id: id,
        )),
        id,
      )
    }
  }
  let character =
    character_support.insert_at_level(
      pool:,
      account:,
      name: character_name,
      class_id:,
      path:,
      level:,
    )
  let game =
    connected_as(
      started:,
      port:,
      account:,
      login_name:,
      game_account_id:,
      key: guid_of(number),
    )
  #(game, character)
}

/// Two players enter one map on a server of the driven clock `time`: the first a
/// Medic, the second a Medic, both of level 1.
pub fn two_players_enter_one_map(time time: driven_time.Time) -> TwoEntered {
  two_players_enter(
    started: login_support.start(time:),
    first_class: 4,
    level: 1,
  )
}

/// Two players of the level given enter one map, the first of the class given and the
/// second a Medic. A test of the entry's burst takes level 1, whose bag is the level-1
/// three and the innate (`game_client.world_entry_ids`); a higher level's bag holds more.
pub fn two_players_enter(
  started started: login_support.Started,
  first_class first_class: Int,
  level level: Int,
) -> TwoEntered {
  two_players_enter_after(
    started:,
    first_class:,
    level:,
    first_acts: fn(_, have) { #([], have) },
  )
}

/// As `two_players_enter`, the first player acting on its entry with `first_acts` (given
/// its connection and the bytes it has read, giving the frames it read and the bytes it has
/// read then) before the second plays.
pub fn two_players_enter_after(
  started started: login_support.Started,
  first_class first_class: Int,
  level level: Int,
  first_acts first_acts: fn(game_client.Game, BitArray) ->
    #(List(Frame), BitArray),
) -> TwoEntered {
  two_players_enter_saved(
    started:,
    first_class:,
    level:,
    saved_health: None,
    first_acts:,
  )
}

/// As `two_players_enter_after`, both characters saved with `saved_health` when it is given
/// (below the level's maximum, so a heal is a real change) before either plays.
pub fn two_players_enter_saved(
  started started: login_support.Started,
  first_class first_class: Int,
  level level: Int,
  saved_health saved_health: Option(Int),
  first_acts first_acts: fn(game_client.Game, BitArray) ->
    #(List(Frame), BitArray),
) -> TwoEntered {
  two_players_enter_saved_each(
    started:,
    first_class:,
    level:,
    first_health: saved_health,
    second_health: saved_health,
    first_acts:,
  )
}

/// As `two_players_enter_saved`, each character saved with the health of its own when it is
/// given.
pub fn two_players_enter_saved_each(
  started started: login_support.Started,
  first_class first_class: Int,
  level level: Int,
  first_health first_health: Option(Int),
  second_health second_health: Option(Int),
  first_acts first_acts: fn(game_client.Game, BitArray) ->
    #(List(Frame), BitArray),
) -> TwoEntered {
  two_players_enter_reading(
    started:,
    first_class:,
    level:,
    first_health:,
    second_health:,
    first_acts:,
    reads_the_sprint: True,
    around_second: no_around,
    seed: no_seed,
  )
}

/// As `two_players_enter`, for a server whose maps hold their sends back until the test lets
/// them go: the second player's sprint reaches the first only then, so the entry does not wait
/// for it.
pub fn two_players_enter_with_late_sends(
  started started: login_support.Started,
  first_class first_class: Int,
  level level: Int,
) -> TwoEntered {
  two_players_enter_reading(
    started:,
    first_class:,
    level:,
    first_health: None,
    second_health: None,
    first_acts: fn(_, have) { #([], have) },
    reads_the_sprint: False,
    around_second: no_around,
    seed: no_seed,
  )
}

/// The two points of the second player's entry at which a test acts: `before_second` runs once
/// the first player has entered and before the second's play is sent; `after_second_entry` runs
/// once the second client has read its entry burst, which ends with the 0x1BC that the unit's
/// `Begin` step writes, so the unit has taken `Begin` (and started its sprint) by then.
pub type Around {
  Around(before_second: fn() -> Nil, after_second_entry: fn() -> Nil)
}

fn no_hook() -> Nil {
  Nil
}

/// An `Around` that acts at neither point.
pub const no_around = Around(before_second: no_hook, after_second_entry: no_hook)

/// As `two_players_enter`, for a server whose maps hold the notice of sight until the test lets
/// it go: `around_second` shuts the hold before the second plays and opens it once the second
/// unit has taken its `Begin`. The second player's sprint then starts with no viewer and is in
/// its create (`Around`), the order the real timing sometimes leaves; the entry still ends.
pub fn two_players_enter_around_second(
  started started: login_support.Started,
  first_class first_class: Int,
  level level: Int,
  around_second around_second: Around,
) -> TwoEntered {
  two_players_enter_reading(
    started:,
    first_class:,
    level:,
    first_health: None,
    second_health: None,
    first_acts: fn(_, have) { #([], have) },
    reads_the_sprint: True,
    around_second:,
    seed: no_seed,
  )
}

fn no_seed(_first_character: Int, _second_character: Int) -> Nil {
  Nil
}

/// As `two_players_enter`, for two level-1 characters whose rows `seed` changes, given their
/// character ids, before either plays.
pub fn two_players_enter_seeded(
  started started: login_support.Started,
  seed seed: fn(Int, Int) -> Nil,
) -> TwoEntered {
  two_players_enter_reading(
    started:,
    first_class: 4,
    level: 1,
    first_health: None,
    second_health: None,
    first_acts: fn(_, have) { #([], have) },
    reads_the_sprint: True,
    around_second: no_around,
    seed:,
  )
}

fn two_players_enter_reading(
  started started: login_support.Started,
  first_class first_class: Int,
  level level: Int,
  first_health first_health: Option(Int),
  second_health second_health: Option(Int),
  first_acts first_acts: fn(game_client.Game, BitArray) ->
    #(List(Frame), BitArray),
  reads_the_sprint reads_the_sprint: Bool,
  around_second around_second: Around,
  seed seed: fn(Int, Int) -> Nil,
) -> TwoEntered {
  let #(first, first_character) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: first_class,
      level:,
    )
  let #(second, second_character) =
    new_player_at_level(
      started:,
      number: 2,
      character_name: "Ann Qu",
      class_id: 4,
      level:,
    )
  list.each(
    [#(first_character, first_health), #(second_character, second_health)],
    fn(saved) {
      case saved.1 {
        Some(health) -> {
          let pool = pog.named_connection(started.settings.pool.pool_name)
          let assert Ok(_) =
            pog.query(
              "update character set health = $1 where character_id = $2",
            )
            |> pog.parameter(pog.int(health))
            |> pog.parameter(pog.int(saved.0))
            |> pog.execute(pool)
            as "each character's row holds the health it saved"
          Nil
        }
        None -> Nil
      }
    },
  )
  seed(first_character, second_character)
  send_play(game: first, character_id: first_character)
  let #(first_burst, first_have) =
    game_client.read_entry_kept(game: first, have: <<>>)
  let #(first_acted, first_have) = first_acts(first, first_have)
  around_second.before_second()
  send_play(game: second, character_id: second_character)
  let #(second_entry, second_have) =
    game_client.read_entry_kept(game: second, have: <<>>)
  around_second.after_second_entry()
  let #(seen_first, second_have) =
    game_client.next(game: second, have: second_have)
  let second_burst = list.append(second_entry, [seen_first])
  let #(seen_second, first_have) =
    next_player_create(game: first, have: first_have)
  let first_have = case reads_the_sprint {
    True ->
      read_the_sprint_property_unless_the_create_lists_it(
        game: first,
        have: first_have,
        created: seen_second,
      )
    False -> first_have
  }
  TwoEntered(
    started:,
    first:,
    second:,
    first_character:,
    second_character:,
    first_burst:,
    first_acted:,
    second_burst:,
    seen_second:,
    first_have:,
    second_have:,
  )
}

/// The next frame the client reads that creates a player: a world with a creature in sight sends
/// the creature's 0x262 first, or after the burst, and it is not the second player's create.
/// The second player's create always comes, so the read ends.
fn next_player_create(
  game game: game_client.Game,
  have have: BitArray,
) -> #(Frame, BitArray) {
  let #(frame, have) = game_client.next(game:, have:)
  case game_client.player_created_in(frames: [frame]) {
    Ok(_) -> #(frame, have)
    Error(Nil) -> next_player_create(game:, have:)
  }
}

/// Reads the 0x093A of property 100 that follows `created`, the create of a player the viewer's
/// client just read, unless the create lists the sprint among its casts. Gives the bytes the
/// viewer's client holds after.
/// A player out of combat at the Sprint setting starts its sprint cast as it enters, and the start
/// reaches a viewer before or after the map's create of that player, in either order. After the
/// create, the viewer reads the 0x7ff, 0x7f4 and the 0x093A beyond it; before it, the create lists
/// the sprint and no start follows, so a read of the 0x093A would wait for ever.
pub fn read_the_sprint_property_unless_the_create_lists_it(
  game game: game_client.Game,
  have have: BitArray,
  created created: Frame,
) -> BitArray {
  use <- bool.guard(when: lists_the_sprint(created), return: have)
  let #(_sprint_property, have) =
    game_client.read_message(game:, have:, message_id: 0x093A)
  have
}

/// Whether the frame is the create of a player that lists the sprint among its casts.
fn lists_the_sprint(frame: Frame) -> Bool {
  case game_client.player_created_in(frames: [frame]) {
    Ok(created) ->
      list.any(created.tail.casts, fn(cast) {
        cast.spell4_id == game_connection_support.sprint_spell
      })
    Error(Nil) -> False
  }
}

/// The results of the refusals (0x7fc) among the frames, in order.
pub fn refusals(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(game_client.casts_in(frames:), fn(event) {
    case event {
      game_client.CastRefused(result:, ..) -> Ok(result)
      game_client.CastConfirmed(..)
      | game_client.CastStarted(..)
      | game_client.CastWent(..)
      | game_client.CastFinished(..)
      | game_client.ThresholdOpened(..)
      | game_client.ThresholdIndex(..)
      | game_client.ThresholdClosed(..)
      | game_client.ThresholdEnded(..) -> Error(Nil)
    }
  })
}

// ---- chat on the whole server ----

/// One scripted client at the table: its connection, the bytes read beyond what
/// it has used, and the id of its zone channel as its own 0x1bc gave it.
pub type Seat {
  Seat(game: game_client.Game, have: BitArray, zone_channel: Int)
}

/// Reads until the server writes a message with this id, and gives it.
pub fn wait_for_frame(
  seat seat: Seat,
  message_id message_id: Int,
) -> #(Frame, Seat) {
  let #(frame, have) =
    game_client.read_message(game: seat.game, have: seat.have, message_id:)
  #(frame, Seat(..seat, have:))
}

/// The server's tree with the world standing the creatures of the spawn table
/// the test's database holds: the 27 Virtual Defense Daguns the migrations seed
/// and the 27 Virtual Battle Beasts of the planted world-database file, loaded
/// through the content load into a key of the test's own, on the driven clock
/// `time`.
pub fn start_with_creatures(
  time time: driven_time.Time,
) -> login_support.Started {
  start_with_world_data(folder: content_support.fixture_folder, time:)
}

/// The server's tree with the world standing the spawns of the planted world-database
/// file in the folder and the migrations' seeded ones, loaded through the content load
/// into a key of the test's own, and the game connections holding the visibility
/// prerequisites and the reused unit objectives the load found (as the server's own
/// start passes them), on the driven clock `time`.
pub fn start_with_world_data(
  folder folder: String,
  time time: driven_time.Time,
) -> login_support.Started {
  start_with_world_data_on(folder:, time:, adjusted: fn(settings) { settings })
}

/// As `start_with_world_data`, the server's settings then passed through
/// `adjusted`: a test whose casts run on timers moves `time` by hand.
pub fn start_with_world_data_on(
  folder folder: String,
  time time: driven_time.Time,
  adjusted adjusted: fn(server.Settings) -> server.Settings,
) -> login_support.Started {
  start_with_world_data_over(
    folder:,
    content: character_tables.content_tables(),
    time:,
    adjusted:,
  )
}

/// As `start_with_world_data_on`, the content load reading `content` in place of the shared
/// content tables: a test that changes a row the content load works a spawn out from (a
/// creature's difficulty) passes the content tables over its own rows
/// (`character_tables.content_over`).
pub fn start_with_world_data_over(
  folder folder: String,
  content content: table_store.Tables,
  time time: driven_time.Time,
  adjusted adjusted: fn(server.Settings) -> server.Settings,
) -> login_support.Started {
  login_support.start_with(
    time:,
    change: with_world_data_over(
      folder:,
      content:,
      terrain: terrain_support.flat_reader(),
      adjusted:,
    ),
  )
}

/// The change of the server's settings that imports the planted world-database file
/// in `folder`, loads the content into a key of the test's own and passes the settings
/// through `adjusted`.
pub fn with_world_data(
  folder folder: String,
  adjusted adjusted: fn(server.Settings) -> server.Settings,
) -> fn(server.Settings) -> server.Settings {
  with_world_data_on_ground(
    folder:,
    terrain: terrain_support.flat_reader(),
    adjusted:,
  )
}

/// As `with_world_data`, the content load reading the ground through `terrain`.
pub fn with_world_data_on_ground(
  folder folder: String,
  terrain terrain: content_terrain.Reader,
  adjusted adjusted: fn(server.Settings) -> server.Settings,
) -> fn(server.Settings) -> server.Settings {
  with_world_data_over(
    folder:,
    content: character_tables.content_tables(),
    terrain:,
    adjusted:,
  )
}

/// As `with_world_data_on_ground`, the content load reading `content` in place of the shared
/// content tables.
pub fn with_world_data_over(
  folder folder: String,
  content content: table_store.Tables,
  terrain terrain: content_terrain.Reader,
  adjusted adjusted: fn(server.Settings) -> server.Settings,
) -> fn(server.Settings) -> server.Settings {
  with_world_data_added(
    folder:,
    content:,
    terrain:,
    add: fn(_) { Nil },
    adjusted:,
  )
}

/// As `with_world_data_over`, with `add` run on the database after the spawn rows are imported
/// and before the content load reads them.
pub fn with_world_data_added(
  folder folder: String,
  content content: table_store.Tables,
  terrain terrain: content_terrain.Reader,
  add add: fn(pog.Connection) -> Nil,
  adjusted adjusted: fn(server.Settings) -> server.Settings,
) -> fn(server.Settings) -> server.Settings {
  with_database_filled(
    fill: fn(db, _database) {
      let assert Ok(_) = import_world_data.import_spawns(db:, folder:)
        as "the planted world-database file imports"
      add(db)
    },
    recorded: genesis_prime.load_migrations(),
    content:,
    terrain:,
    adjusted:,
  )
}

/// As `with_world_data_added`, with `fill` run on the server's database, given with its name,
/// in place of the import of a folder: all the content load finds beside the migrations is what
/// it writes. `recorded` is what the database must have recorded once filled.
pub fn with_database_filled(
  fill fill: fn(pog.Connection, String) -> Nil,
  recorded recorded: List(migration.Migration),
  content content: table_store.Tables,
  terrain terrain: content_terrain.Reader,
  adjusted adjusted: fn(server.Settings) -> server.Settings,
) -> fn(server.Settings) -> server.Settings {
  fn(settings: server.Settings) {
    let pool =
      pog.Config(
        ..settings.pool,
        pool_name: process.new_name("content_pool"),
        pool_size: 1,
      )
    let db = content_support.connect_with(config: pool)
    fill(db, settings.pool.database)
    let key = owned_key.new_fixture_key()
    let assert Ok(Nil) =
      language_file_support.with_no_texts(fn(file) {
        content.load(
          tables: content,
          migrations: recorded,
          pool: pog.Config(..pool, pool_name: process.new_name("load_pool")),
          ask: readiness.Settings(
            within_ms: ask_support.beyond_the_test_ms,
            attempt_ms: ask_support.beyond_the_test_ms,
            pause_ms: 50,
          ),
          probe: content.pool_probe,
          terrain:,
          language_file: file,
          key:,
        )
      })
      as "the content load puts the seeded spawns in the world's term"
    server.Settings(
      ..settings,
      game: server.Served(..settings.game, settings: fn() {
        connection_state.Settings(
          ..settings.game.settings(),
          // The dungeons of this load, not of the key the settings were made over.
          tables: table_store.with_content(
            tables: settings.game.settings().tables,
            key:,
          ),
          server_proxies: content_server_proxy.proxies(key:),
          zone_welcomes: content_zone_welcome.zone_welcomes(key:),
          vendors: content_vendor.vendors(key:),
          drops: content_creature_drop.lists(key:),
          creature_sets: content_creature_set.sets(key:),
          visibility: content_spawn.visibility(key:),
          reused_unit_objectives: content_spawn.reused_unit_objectives(key:),
          loaded_spawns: content_spawn.loaded_spawns(key:),
          bind_places: content_spawn.bind_places(key:),
          cave_pads: content_cave_entrance.pads(key:),
          script_rows: objective.ScriptRows(
            ..settings.game.settings().script_rows,
            touches: content_standing_creature.touch_goals(key:),
          ),
        )
      }),
      world: server.World(..settings.world, spawns: key),
    )
    |> adjusted
  }
}

// ---- the creatures a kill objective's marker places, on the whole server ----
//
// Objective 21290 (QuestObjective: type 8, TargetGroup 14356 of Creature2 73492 then
// 73567, count 3, marker 51740) is the sixth objective of quest 10518 (Quest2
// objective05: `table_rows -- Quest2 10518`), so its progress is the 0x361 of index 5
// (opcode.0x361). The client's marker 51740 is at (-142.06599, -860.46375, 556.80902)
// with radius 38 in World 3460, zone 5967 (`table_rows -- WorldLocation2 51740`);
// the ring of the design is the circle of half that radius, the slot i of
// 3 at the angle 2 pi i / 3 from the +x axis towards +z, the group's creatures in
// order: 73492, 73567, 73492. Creature2 73492 has factionId 170 and no
// prerequisite, hostile to the Exile (Faction2Relationship 686: 167 and 170, level
// 0; Faction2 167 is the Exile, 166 the Dominion), so an Exile character (faction
// 167) may attack it. Paralytic Surge reaches 15
// (Spell4 42352 targetMaxRange), and a creature's aggro range is 10 (migration 0010),
// so the character stands 12 beyond the slot, away from the ring's centre. As the frames carry
// the two places (float32), the character is 12.000007629 m from the slot-0 creature, centre to
// centre: an area of maxRange 12.0 (Spell4AoeTargetConstraints row 210, the constraint of
// Razor Storm's tiers 3, 5 and 9) misses it by 7.6 micrometres, and the sweep's no-target rows
// of those spells hold by that margin alone. A change of the place moves them: retake the rows.

/// The marker's centre and the ring's radius, half the marker's 38.
pub const marker_51740 = #(-142.06599, -860.46375, 556.80902)

pub const ring_radius = 19.0

/// WorldLocation2 17419, HousingPropertyInfo 35's place in World 1229: where a move to a
/// Skyplot lands.
pub const skyplot_entry = #(1573.510009765625, -707.93359375, 1322.6600341796875)

/// Where slot `index` of the 3 on marker 51740's ring is: the point on the circle at
/// 2 pi index / 3 from the +x axis towards +z, at the marker's height.
pub fn ring_slot(index index: Int) -> #(Float, Float, Float) {
  let angle = 2.0 *. maths.pi() *. int.to_float(index) /. 3.0
  #(
    marker_51740.0 +. ring_radius *. maths.cos(angle),
    marker_51740.1,
    marker_51740.2 +. ring_radius *. maths.sin(angle),
  )
}

/// The places the 0x262s among the frames create a player at.
pub fn players_placed(
  frames frames: List(Frame),
) -> List(#(Float, Float, Float)) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id == 0x0262 {
      False -> Error(Nil)
      True ->
        case game_client.created_unit(body: frame.body) {
          Ok(game_client.PlayerCreated(unit:)) ->
            Ok(game_client.placed_at(unit:))
          _ -> Error(Nil)
        }
    }
  })
}

/// The unit id of the one static object the 0x262s among the frames create (the one station or
/// chair of the planted spawn beside the player). The pads of the hidden caves (migration 0124)
/// within sight are left out: they stand in every migrated database.
pub fn only_object_unit(frames frames: List(Frame)) -> Int {
  let assert [unit_id] =
    list.filter_map(frames, fn(frame) {
      case frame.message_id == 0x0262, unit_create_static.decode(frame.body) {
        True, Ok(object) if object.creature_id == spawn.cave_pad_creature ->
          Error(Nil)
        True, _ ->
          case game_client.created_unit(body: frame.body) {
            Ok(game_client.ObjectCreated(unit_id:, ..)) -> Ok(unit_id)
            _ -> Error(Nil)
          }
        False, _ -> Error(Nil)
      }
    })
    as "opcode.0x262: the entry creates the one object unit for the player beside it"
  unit_id
}

/// The unit id of the one static object of the Creature2 id that the frames create.
pub fn object_unit_of(
  frames frames: List(Frame),
  creature_id creature_id: Int,
) -> Int {
  let assert [unit_id, ..] =
    list.filter_map(frames, fn(frame) {
      case frame.message_id == 0x0262, unit_create_static.decode(frame.body) {
        True, Ok(object) if object.creature_id == creature_id ->
          Ok(object.unit_id)
        _, _ -> Error(Nil)
      }
    })
    |> list.unique
    as "the client is shown the one spawn of the creature"
  unit_id
}

pub fn is_near(
  left left: #(Float, Float, Float),
  right right: #(Float, Float, Float),
) -> Bool {
  float.absolute_value(left.0 -. right.0) <. 0.01
  && float.absolute_value(left.1 -. right.1) <. 0.01
  && float.absolute_value(left.2 -. right.2) <. 0.01
}

/// A world on the planted world data and the content load, whose game connections take
/// the tables given and, with the maps, their time from `time`.
pub fn world_with_the_markers_creatures(
  tables tables: table_store.Tables,
  time time: driven_time.Time,
) -> login_support.Started {
  world_on(
    folder: content_support.fixture_folder,
    tables:,
    time:,
    tutorial: False,
  )
}

/// A world on the planted world data of `folder` and the content load, whose game connections
/// take the tables given and, with the maps, their time from `time`. A world that `tutorial`
/// is on runs the tutorial as the content load read it: the first quest a new character of
/// World 3460 is given, the landing of each projector and the sets of scripts the quest rule
/// chooses its type 5 slots by (arrival, held, kill and click objectives); the others give
/// none.
pub fn world_on(
  folder folder: String,
  tables tables: table_store.Tables,
  time time: driven_time.Time,
  tutorial tutorial: Bool,
) -> login_support.Started {
  world_with_numbers(
    folder:,
    tables:,
    time:,
    tutorial:,
    numbers: function.identity,
  )
}

/// The world of `world_on` whose content load reads the edited `tables` and not the shared
/// content tables, so an edit of a row the load reads (a creature's difficulty, as
/// `on_rows_with_turrets_that_never_deflect` makes) reaches the world's spawns.
pub fn world_on_edited(
  folder folder: String,
  tables tables: table_store.Tables,
  time time: driven_time.Time,
  tutorial tutorial: Bool,
) -> login_support.Started {
  world_over_content(
    folder:,
    content: character_tables.content_over(tables:),
    tables:,
    time:,
    tutorial:,
    numbers: function.identity,
  )
}

/// The world of `world_on` whose game connections take the game numbers `numbers` makes
/// of the tests' own.
pub fn world_with_numbers(
  folder folder: String,
  tables tables: table_store.Tables,
  time time: driven_time.Time,
  tutorial tutorial: Bool,
  numbers numbers: fn(GameNumbers) -> GameNumbers,
) -> login_support.Started {
  world_over_content(
    folder:,
    content: character_tables.content_tables(),
    tables:,
    time:,
    tutorial:,
    numbers:,
  )
}

/// The world of `world_with_numbers` whose content load reads `content` (see
/// `start_with_world_data_over`).
pub fn world_over_content(
  folder folder: String,
  content content: table_store.Tables,
  tables tables: table_store.Tables,
  time time: driven_time.Time,
  tutorial tutorial: Bool,
  numbers numbers: fn(GameNumbers) -> GameNumbers,
) -> login_support.Started {
  world_over_content_with(
    folder:,
    content:,
    tables:,
    time:,
    tutorial:,
    numbers:,
    game: function.identity,
  )
}

/// The world of `world_over_content` whose game connections hold the game settings `game`
/// makes of the tests' own: a test that drives a character by the development chat commands
/// turns them on here.
pub fn world_over_content_with(
  folder folder: String,
  content content: table_store.Tables,
  tables tables: table_store.Tables,
  time time: driven_time.Time,
  tutorial tutorial: Bool,
  numbers numbers: fn(GameNumbers) -> GameNumbers,
  game game: fn(GameSettings) -> GameSettings,
) -> login_support.Started {
  start_with_world_data_over(
    folder:,
    content:,
    time:,
    adjusted: game_adjusted(tables:, tutorial:, numbers:, game:),
  )
}

/// The change of the server's settings `world_over_content_with` passes through: the game
/// connections take the game numbers `numbers` and the game settings `game` makes of the
/// tests' own, the tables `tables` and the load's gathering content; with `tutorial`, the tables name the load's
/// content, and the connections take what the load put under the settings' spawn key (the tutorial's chain, its
/// landings and the objectives' scripts).
pub fn game_adjusted(
  tables tables: table_store.Tables,
  tutorial tutorial: Bool,
  numbers numbers: fn(GameNumbers) -> GameNumbers,
  game game: fn(GameSettings) -> GameSettings,
) -> fn(server.Settings) -> server.Settings {
  fn(settings: server.Settings) {
    let key = settings.world.spawns
    let held =
      connection_state.Settings(
        ..settings.game.settings(),
        numbers: numbers(settings.game.settings().numbers),
        game: game(settings.game.settings().game),
        harvest: content_harvest.content(key:),
      )
    server.Settings(
      ..settings,
      game: server.Served(..settings.game, settings: fn() {
        case tutorial {
          True ->
            connection_state.Settings(
              ..held,
              // The content of this load, not of a key the tables were made over.
              tables: table_store.with_content(tables:, key:),
              tutorial_chain: content_tutorial_quest.chain(key:),
              projector_landings: content_projector_landing.landings(key:),
              arrival_objectives: objective_set.read(
                key:,
                table: arrival_objective.table,
              ),
              held_objectives: objective_set.read(
                key:,
                table: held_objective.table,
              ),
              script_rows: script_rows(key:),
            )
          False -> connection_state.Settings(..held, tables:)
        }
      }),
    )
  }
}

/// The settings with the kill, click and tool objectives and the stored places the load put
/// under their spawn key, as the server reads them: with none, a use or a kill counts no
/// scripted objective (type 5), and a goal with no marker counts nowhere.
pub fn with_script_rows(settings settings: server.Settings) -> server.Settings {
  let rows = script_rows(key: settings.world.spawns)
  server.Settings(
    ..settings,
    game: server.Served(..settings.game, settings: fn() {
      connection_state.Settings(..settings.game.settings(), script_rows: rows)
    }),
  )
}

fn script_rows(key key: table_store.Key) -> objective.ScriptRows {
  objective.ScriptRows(
    kills: objective_set.read(key:, table: kill_objective.table),
    clicks: objective_set.read(key:, table: click_objective.table),
    tools: objective_set.read(key:, table: tool_objective.table),
    virtual_panes: content_spawn.virtual_pane_objectives(key:),
    virtual_presses: content_spawn.virtual_press_objectives(key:),
    uncountable_hidden: objective_set.read(
      key:,
      table: objective.uncountable_hidden_table,
    ),
    stored_places: content_place_goal_marker.places(key:),
    touches: content_standing_creature.touch_goals(key:),
  )
}

/// The same Medic of the level given, holding the experience its last save kept (`None`
/// for the least of its level).
pub fn a_medic_of_a_level_at_the_marker_ring(
  started started: login_support.Started,
  sixth sixth: Int,
  level level: Int,
  saved_experience saved_experience: Option(Int),
) -> #(game_client.Game, List(Frame), BitArray, Int) {
  a_player_of_a_level_at_the_marker_ring(
    started:,
    class_id: 4,
    sixth:,
    level:,
    saved_experience:,
  )
}

/// The same player of the class given.
pub fn a_player_of_a_level_at_the_marker_ring(
  started started: login_support.Started,
  class_id class_id: Int,
  sixth sixth: Int,
  level level: Int,
  saved_experience saved_experience: Option(Int),
) -> #(game_client.Game, List(Frame), BitArray, Int) {
  a_player_of_a_faction_at_the_marker_ring(
    started:,
    class_id:,
    faction_id: 167,
    sixth:,
    level:,
    saved_experience:,
  )
}

/// The same player of the class and the faction given (166 the Dominion, 167 the Exile).
pub fn a_player_of_a_faction_at_the_marker_ring(
  started started: login_support.Started,
  class_id class_id: Int,
  faction_id faction_id: Int,
  sixth sixth: Int,
  level level: Int,
  saved_experience saved_experience: Option(Int),
) -> #(game_client.Game, List(Frame), BitArray, Int) {
  a_numbered_player_at_the_marker_ring(
    started:,
    number: 1,
    character_name: "Zed Qu",
    class_id:,
    faction_id:,
    sixth:,
    level:,
    saved_experience:,
  )
}

/// The same player as the account number and the character name given make it: a test of
/// two players at the ring gives each its own account (`new_player_at_level`).
pub fn a_numbered_player_at_the_marker_ring(
  started started: login_support.Started,
  number number: Int,
  character_name character_name: String,
  class_id class_id: Int,
  faction_id faction_id: Int,
  sixth sixth: Int,
  level level: Int,
  saved_experience saved_experience: Option(Int),
) -> #(game_client.Game, List(Frame), BitArray, Int) {
  a_numbered_player_standing_off(
    started:,
    number:,
    character_name:,
    class_id:,
    faction_id:,
    sixth:,
    level:,
    saved_experience:,
    standoff: 12.0,
  )
}

/// The same player, standing `standoff` metres from the creature at ring slot 0.
pub fn a_numbered_player_standing_off(
  started started: login_support.Started,
  number number: Int,
  character_name character_name: String,
  class_id class_id: Int,
  faction_id faction_id: Int,
  sixth sixth: Int,
  level level: Int,
  saved_experience saved_experience: Option(Int),
  standoff standoff: Float,
) -> #(game_client.Game, List(Frame), BitArray, Int) {
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(started:, number:, character_name:, class_id:, level:)
  case saved_experience {
    Some(experience) -> {
      let assert Ok(_) =
        pog.query(
          "update character set experience = $2 where character_id = $1",
        )
        |> pog.parameter(pog.int(character))
        |> pog.parameter(pog.int(experience))
        |> pog.execute(pool)
        as "the character's last save kept this experience"
      Nil
    }
    None -> Nil
  }
  let assert Ok(_) =
    pog.query("update character set faction_id = $2 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(faction_id))
    |> pog.execute(pool)
    as "the character is of the faction given; the Exile's (167) is the one Creature2 73492 is hostile to"
  let assert Ok(_) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 10518, 1, 0, true, 31, '{5,1,1,1,2,"
      <> int.to_string(sixth)
      <> "}', 0, '{0,0,0,0,0,0}', '{0,0,0,0,0,0}', '{}', '{}')",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character holds quest 10518 with its first five objectives done: the client opens an objective of flag 2 (21290's 0x603) only when every earlier one is done (0x140553790)"
  let slot = ring_slot(index: 0)
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 3460,
    world_zone_id: 5967,
    position: #(slot.0 +. standoff, slot.1, slot.2),
  )
  send_play(game:, character_id: character)
  let #(frames, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      list.length(targets_in(frames:)) >= 2
    })
  #(game, frames, have, character)
}

/// The creatures the frames create that are Creature2 73492.
pub fn targets_in(
  frames frames: List(Frame),
) -> List(unit_create_creature.UnitCreateCreature) {
  list.filter(game_client.creatures_created_in(frames:), fn(creature) {
    creature.creature_id == 73_492
  })
}

/// The 73492 of the frames that stands at ring slot 0.
pub fn the_target_at_slot_0(
  frames frames: List(Frame),
) -> unit_create_creature.UnitCreateCreature {
  let assert Ok(target) =
    list.find(targets_in(frames:), fn(creature) {
      is_near(
        left: game_client.placed_by_tail(tail: creature.tail),
        right: ring_slot(index: 0),
      )
    })
    as "a Creature2 73492 stands at ring slot 0"
  target
}

/// The player at the marker ring faces the target at ring slot 0 and presses Paralytic Surge on
/// the driven clock until it dies: the frames up to its death and the bytes beyond them.
pub fn kills_the_target_at_slot_0(
  game game: game_client.Game,
  have have: BitArray,
  frames frames: List(Frame),
  time time: driven_time.Time,
) -> #(List(Frame), BitArray) {
  let target = the_target_at_slot_0(frames:)
  let slot = ring_slot(index: 0)
  game_client.face(
    game:,
    yaw: game_client.yaw_toward(from: #(slot.0 +. 12.0, slot.2), target: #(
      slot.0,
      slot.2,
    )),
    clock: 100,
  )
  let assert Ok(killed) =
    fight_bot.presses_until_the_target_dies(
      ability: fight_bot.paralytic_surge,
      aim: fn(_) { Nil },
      reading: fn(game, have) { read_settled(time:, game:, have:) },
      advance: driven_time.advance(time:, ms: _),
      recharge_ms: 0,
      game:,
      have:,
      caster: game_client.unit_create_player_in(frames:).unit_id,
      target: target.unit_id,
      cast_id: 1,
      seen: [],
      silence: silence.Final,
    )
  killed
}

/// The location-4 items of the entry frames as (bag index, base).
pub fn location_4_items(frames frames: List(Frame)) -> List(#(Int, Int)) {
  list.filter_map(item_bot.answer_in(frames:).added, fn(held) {
    case held.item.location {
      4 -> Ok(#(held.item.bag_index, held.item.item_id))
      _ -> Error(Nil)
    }
  })
}

/// The collected spells among the abilities the frames add, from bag index 256: each one's bag
/// index and Spell4Base.
pub fn collected_items(frames frames: List(Frame)) -> List(#(Int, Int)) {
  list.filter(location_4_items(frames:), fn(item) { item.0 >= 256 })
}

/// Where a Beast stands in World 1387, zone 1100, at `x` and `z`: the world and
/// zone a new test character stands in, at 1.5, 2.5, 3.5, facing -z.
pub fn beast_place(x x: Float, z z: Float) -> Place {
  place_support.at(world_id: 1387, world_zone_id: 1100, x:, y: 2.5, z:)
}

/// Supplier Ingavak (Creature2 28739), the vendor of the start zone, as a spawn of World 1387
/// 3.0 from the edge of a new test character: `ahead` puts him in the player's way (z less),
/// otherwise behind it. The player is an Exile (faction 167), to whom his faction 171 is
/// friendly (Faction2Relationship 771), and he is within the 9.0 a vendor request is
/// answered up to (opcode.0x7ea).
pub fn supplier_ingavak(
  vendors vendors: vendor.Vendors,
  ahead ahead: Bool,
) -> creature_spawn.Spawn {
  beside_the_player(
    row: spawn.Row(
      ..spawn_support.beast_row(number: 10_706),
      creature_id: 28_739,
      display_info_id: 29_772,
      outfit_info_id: 9029,
      faction_id: 171,
      base_faction_id: 171,
    ),
    vendors:,
    edge_gap: 3.0,
    ahead:,
  )
}

/// A whole server where Supplier Ingavak stands behind a new test character and sells `item`.
pub fn ingavak_selling(
  time time: driven_time.Time,
  item item: Int,
) -> login_support.Started {
  let vendors =
    vendor_support.stocking_items(creature_ids: [28_739], items: [item])
  let ingavak = supplier_ingavak(vendors:, ahead: False)
  login_support.start_with(time:, change: fn(settings) {
    server.Settings(
      ..settings,
      game: server.Served(..settings.game, settings: fn() {
        connection_state.Settings(..settings.game.settings(), vendors:)
      }),
      world: server.World(
        ..settings.world,
        spawns: spawn_support.key_in(
          world_id: 1387,
          spawns: [ingavak],
          respawn_ms: 1000,
        ),
      ),
    )
  })
}

/// A new level 3 character of class 4 and of the faction Supplier Ingavak is friendly to: its
/// game and its id.
pub fn ingavak_buyer(
  started started: login_support.Started,
  number number: Int,
  character_name character_name: String,
) -> #(game_client.Game, Int) {
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    new_player_at_level(
      started:,
      number:,
      character_name:,
      class_id: 4,
      level: 3,
    )
  let assert Ok(_) =
    pog.query("update character set faction_id = 167 where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character is of the faction Ingavak is friendly to"
  #(game, character)
}

/// The spawn of `row` as a spawn of World 1387 `edge_gap` from the edge of a new test
/// character, in its way (z less) when `ahead`, otherwise behind it: the row passes the spawn
/// checks, and the place is the row's own gap and hit radius from the character's position.
pub fn beside_the_player(
  row row: spawn.Row,
  vendors vendors: vendor.Vendors,
  edge_gap edge_gap: Float,
  ahead ahead: Bool,
) -> creature_spawn.Spawn {
  let selection =
    spawn.select(
      kills: set.new(),
      rows: [row],
      tables: character_tables.content_tables(),
      formulas: rating_support.formulas(),
      kinds: spawn_support.kinds(),
      vendor_creatures: set.from_list(vendor.creatures(vendors:)),
      factions: creature_faction.none(),
    )
  assert selection.refusals == [] as "the row passes the spawn checks"
  let assert Ok(spawns) = dict.get(selection.worlds, row.world_id)
    as "the row is of its own world"
  let assert Ok(selected) = dict.get(spawns.by_id, row.id)
    as "the row is selected"
  let gap = edge_gap +. 1.2 +. selected.combat.hit_radius
  creature_spawn.Spawn(
    ..selected,
    place: beast_place(x: 1.5, z: case ahead {
      True -> 3.5 -. gap
      False -> 3.5 +. gap
    }),
  )
}

/// A world with a Virtual Battle Beast at each of these places, none of which
/// deflects, and which respawn after 1000 ms (the least a creature kind may hold, the
/// strike deadline), on the tables given. The game connections and the World take
/// their time and timers from `time`: a Beast's swing, strike deadline,
/// respawn and leash fire only when the test advances it.
pub fn world_with_beasts(
  places places: List(Place),
  tables tables: table_store.Tables,
  time time: driven_time.Time,
) -> login_support.Started {
  world_with_spawns(
    spawns: list.index_map(places, fn(place, index) {
      spawn_support.beast_without_deflect_at(number: index + 1, place:)
    }),
    tables:,
    time:,
  )
}

/// A server holding these tables, its game connections and its World taking their time and
/// their timers from `time`.
pub fn started_on(
  tables tables: table_store.Tables,
  time time: driven_time.Time,
) -> login_support.Started {
  login_support.start_with(time:, change: fn(settings) {
    server.Settings(
      ..settings,
      game: server.Served(..settings.game, settings: fn() {
        connection_state.Settings(..settings.game.settings(), tables:)
      }),
    )
  })
}

/// A server as `started_on` makes it, with the sends of its maps to the connection that
/// entered second held back by `delay_ms` of real time each, in the order the maps sent them
/// (`late_sends_support`): the map's notices and the snapshots it relays to that connection
/// arrive late, and nothing a connection sends another directly.
pub fn started_with_the_maps_sends_delayed(
  tables tables: table_store.Tables,
  time time: driven_time.Time,
  delay_ms delay_ms: Int,
) -> login_support.Started {
  started_with_late_maps(
    tables:,
    time:,
    maps_reach: late_sends_support.delaying(owner: process.self(), delay_ms:),
  )
}

/// A server on the driven clock `time` with the maps' reach `maps_reach` (a reach of
/// `late_sends_support`).
pub fn started_with_late_maps(
  tables tables: table_store.Tables,
  time time: driven_time.Time,
  maps_reach maps_reach: fn(service.Reach(map_message.Outgoing)) ->
    service.Reach(map_message.Outgoing),
) -> login_support.Started {
  login_support.start_with(time:, change: fn(settings) {
    server.Settings(
      ..settings,
      world: server.World(..settings.world, maps_reach:),
      game: server.Served(..settings.game, settings: fn() {
        connection_state.Settings(..settings.game.settings(), tables:)
      }),
    )
  })
}

/// A server on the driven clock `time` whose maps run `hold` (a sleep of real time, or a wait
/// at a gate of `late_sends_support`) inside their own process before each send that tells a player another player has left its sight
/// (`late_sends_support.slowing`): the map is a participant of the clock that is busy, so a
/// barrier over the participants waits for it and a read to a pong does not.
pub fn started_with_a_slow_map(
  time time: driven_time.Time,
  hold hold: fn() -> Nil,
) -> login_support.Started {
  login_support.start_with(time:, change: fn(settings) {
    server.Settings(
      ..settings,
      world: server.World(
        ..settings.world,
        maps_reach: late_sends_support.slowing(hold:),
      ),
    )
  })
}

/// Where the Dagun stands: 23.5 units along -z from where a new test character
/// stands in World 1387, zone 1100, at 1.5, 2.5, 3.5.
pub const dagun_z = -20.0

/// The Dagun's attack tick: the attack interval of the creature kinds the tests'
/// worlds are planted with. The interval is a server choice (the client's effect
/// 184741 has no tickTime), so it is read from those kinds.
pub fn dagun_attack_interval_ms() -> Int {
  spawn_support.kinds().default.attack_interval_ms
}

/// A world with one Dagun at x 1.5, z `dagun_z` on the tables given, its blow the `blow` given
/// when it is `Some` (planted test data) and its own otherwise. Its map's and creature's timers
/// and the connections' are on the clock `time`, so the Dagun's attack tick and home timer
/// fire only when the test advances it.
pub fn world_with_a_dagun_on(
  tables tables: table_store.Tables,
  blow blow: Option(Int),
  time time: driven_time.Time,
) -> login_support.Started {
  let dagun = spawn_support.dagun(number: 1, x: 0.0)
  let dagun = case blow {
    Some(damage) -> spawn_support.spawn_dealing(spawn: dagun, damage:)
    None -> dagun
  }
  world_with_spawns_respawning(
    spawns: [
      creature_spawn.Spawn(..dagun, place: beast_place(x: 1.5, z: dagun_z)),
    ],
    respawn_ms: 60_000,
    tables:,
    time:,
  )
}

/// `world_with_a_dagun_on` with the maps' reach `maps_reach` (a reach of `late_sends_support`).
pub fn world_with_a_dagun_and_late_maps(
  tables tables: table_store.Tables,
  time time: driven_time.Time,
  maps_reach maps_reach: fn(service.Reach(map_message.Outgoing)) ->
    service.Reach(map_message.Outgoing),
) -> login_support.Started {
  let dagun = spawn_support.dagun(number: 1, x: 0.0)
  login_support.start_with(time:, change: fn(settings) {
    server.Settings(
      ..settings,
      game: server.Served(..settings.game, settings: fn() {
        connection_state.Settings(..settings.game.settings(), tables:)
      }),
      world: server.World(
        ..settings.world,
        maps_reach:,
        spawns: spawn_support.key_in(
          world_id: 1387,
          spawns: [
            creature_spawn.Spawn(
              ..dagun,
              place: beast_place(x: 1.5, z: dagun_z),
            ),
          ],
          respawn_ms: 60_000,
        ),
      ),
    )
  })
}

/// A world 1387 with these spawns, which respawn after 1000 ms, on the tables given, its
/// game connections and World taking their time and timers from `time`.
pub fn world_with_spawns(
  spawns spawns: List(creature_spawn.Spawn),
  tables tables: table_store.Tables,
  time time: driven_time.Time,
) -> login_support.Started {
  world_with_spawns_respawning(spawns:, respawn_ms: 1000, tables:, time:)
}

/// As `world_with_spawns`, the spawns respawning after `respawn_ms`.
pub fn world_with_spawns_respawning(
  spawns spawns: List(creature_spawn.Spawn),
  respawn_ms respawn_ms: Int,
  tables tables: table_store.Tables,
  time time: driven_time.Time,
) -> login_support.Started {
  world_with_spawns_in(world_id: 1387, spawns:, respawn_ms:, tables:, time:)
}

/// As `world_with_spawns_respawning`, the spawns standing in the world `world_id`.
pub fn world_with_spawns_in(
  world_id world_id: Int,
  spawns spawns: List(creature_spawn.Spawn),
  respawn_ms respawn_ms: Int,
  tables tables: table_store.Tables,
  time time: driven_time.Time,
) -> login_support.Started {
  world_with_objects_in(
    world_id:,
    spawns:,
    objects: [],
    respawn_ms:,
    tables:,
    time:,
  )
}

/// As `world_with_spawns_in`, with these static objects in that world too.
pub fn world_with_objects_in(
  world_id world_id: Int,
  spawns spawns: List(creature_spawn.Spawn),
  objects objects: List(static_object.StaticObject),
  respawn_ms respawn_ms: Int,
  tables tables: table_store.Tables,
  time time: driven_time.Time,
) -> login_support.Started {
  world_keyed(
    key: spawn_support.key_in_with_objects(
      world_id:,
      spawns:,
      objects:,
      respawn_ms:,
    ),
    tables:,
    time:,
  )
}

/// As `world_with_spawns_in`, the maps running the public events of these records.
pub fn world_with_events_in(
  world_id world_id: Int,
  spawns spawns: List(creature_spawn.Spawn),
  events events: List(public_event.Record),
  respawn_ms respawn_ms: Int,
  tables tables: table_store.Tables,
  time time: driven_time.Time,
) -> login_support.Started {
  world_keyed(
    key: spawn_support.key_in_with_events(
      world_id:,
      spawns:,
      events:,
      respawn_ms:,
    ),
    tables:,
    time:,
  )
}

/// A server whose world's content is the terms under `key` and whose game connections
/// take `tables`.
fn world_keyed(
  key key: table_store.Key,
  tables tables: table_store.Tables,
  time time: driven_time.Time,
) -> login_support.Started {
  login_support.start_with(time:, change: fn(settings) {
    server.Settings(
      ..settings,
      game: server.Served(..settings.game, settings: fn() {
        connection_state.Settings(..settings.game.settings(), tables:)
      }),
      world: server.World(..settings.world, spawns: key),
    )
  })
}

/// The run of the world 1387 map and the process of the Dagun's creature, unit
/// `dagun`. The first player's connection takes the map's watch 1, so the first
/// creature has life 2 (genesis_prime/map/map `joined_new`).
pub fn the_dagun_and_its_map(
  started started: login_support.Started,
  dagun dagun: Int,
) -> #(world_map_registry.MapProcess, process.Pid) {
  let assert Ok(run) =
    open_wait.named("Maps to answer the find", fn() {
      world_map_registry.find_or_start(
        started.settings.world.maps,
        MapId(world_id: 1387, instance: 0),
        deadline_ms: ask_support.deadline_far_beyond_the_tests_deadline(),
      )
    })
    as "the map is running, started by the play"
  let assert Ok(creature) =
    creature_registry.find(
      started.settings.world.creatures,
      map: MapId(world_id: 1387, instance: 0),
      incarnation: run.incarnation,
      unit_id: dagun,
      life: 2,
    )
    as "the Dagun runs under its address"
  #(run, creature)
}

/// Pings and reads all the server wrote for the connection after what the test sent
/// has crossed the map and the creature. It rests on one ordering assumption, which
/// nothing but the first pong links: the connection takes what the test sent (the
/// first pong is written after its tells to the map), so the map holds the
/// connection's `Moved` before the test's `get_state` of the map; the map then
/// holds nothing for the creature that is not already in the creature's mailbox
/// (a local send lands at once), so the `get_state` of the creature follows its
/// `Approached`; and the creature has queued what it tells the connection before
/// the second ping, which the connection takes after it. The frames of both reads.
pub fn read_after_the_map_and_the_creature_took_it(
  game game: game_client.Game,
  have have: BitArray,
  started started: login_support.Started,
  dagun dagun: Int,
  pongs pongs: #(Int, Int),
) -> #(List(Frame), BitArray) {
  let #(first, have) =
    game_client.read_until_pong(game:, have:, number: pongs.0)
  let #(run, creature) = the_dagun_and_its_map(started:, dagun:)
  let _map_took_it = system.get_state(run.pid)
  let _creature_took_it = system.get_state(creature)
  let #(second, have) =
    game_client.read_until_pong(game:, have:, number: pongs.1)
  #(list.append(first, second), have)
}

/// The frames of this message id, in the order they came.
pub fn of_id(frames frames: List(Frame), id id: Int) -> List(Frame) {
  list.filter(frames, fn(frame) { frame.message_id == id })
}

/// Every frame the connection wrote once the processes that read the driven clock
/// (`driven_time.participants`: the connections, hand-off, Sessions, the maps, the creatures)
/// had taken all they were sent, whatever chain of them it took. A ping and its pong first:
/// the connection has taken what the test sent, so the map has what the connection told it.
/// Then `driven_time.wait_until_quiet`: every participant has taken everything in its
/// mailbox, what the participants sent each other meanwhile too. Then a second ping and its
/// pong: the connection has written what that last round gave it. The numbers 1 and 2 are the
/// connection's own pings, each read to its own pong.
///
/// Its first limit: the pings are the reading connection's own, so they show that connection
/// has taken what the test sent on that socket. An input the test sent on another connection's
/// socket may still be bytes on their way, which no mailbox shows the barrier: a settled read
/// of the sending game comes first.
///
/// Its second limit: a hop through a process that is no participant (a forwarder, a gate, a
/// registry) is invisible to the barrier, so news held there is not waited for.
/// `server_tree.outside_the_clock` names those the server's own tree starts, and none of them
/// sits on a map's send to a connection or a creature, so in the real server a frame made by
/// the participants is there when this read returns. Only a test that puts a process outside
/// the clock on that path itself (`late_sends_support.delaying`) can see a frame absent that
/// comes later.
///
/// Which read to use:
/// - a frame the test needs: `await_settled`, which fails at once naming the frame when the
///   participants are quiet and it is absent. It is the default: a test that waits for a frame
///   with a read that has no end hangs when the server is wrong, and a hang names nothing.
/// - a window or an absence (nothing of a kind arrived, a frame came before another): this
///   read; the absence holds for good until the clock moves, for the frames the participants
///   make.
/// - `game_client.read_until` only where the test itself holds a process outside the clock on
///   the path (`late_sends_support.delaying`), for the frame that process lets go.
/// A pong read (`read_until_pong`) is for no test under `test/`: the pong rule lists the
/// functions that still have one.
pub fn read_settled(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
) -> #(List(Frame), BitArray) {
  let #(first, have) = game_client.read_until_pong(game:, have:, number: 1)
  driven_time.wait_until_quiet(time)
  let #(second, have) = game_client.read_until_pong(game:, have:, number: 2)
  #(list.append(first, second), have)
}

/// The frames of the change of world the client has asked for, whose join is one millisecond
/// on: one 0x00AD, to the world `world_id`.
pub fn changed_to(
  world_id world_id: Int,
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
) -> #(List(Frame), BitArray) {
  let #(leaving, have) = read_settled(time:, game:, have:)
  driven_time.advance(time:, ms: 1)
  let #(after, have) = read_settled(time:, game:, have:)
  let frames = list.append(leaving, after)
  let assert [change] = of_id(frames, enter_world.message_id)
    as "opcode.0xad: the player changes world once"
  let assert Ok(change) = enter_world.decode(change.body)
  assert change.world_id == world_id as "into the world asked for"
  #(frames, have)
}

/// Whether the player the frames create stands at the place.
pub fn player_stands_at(
  frames frames: List(Frame),
  place place: Place,
) -> Bool {
  let own = game_client.unit_create_player_in(frames:)
  is_near(left: game_client.placed_by_tail(tail: own.tail), right: #(
    start_place.x(place),
    start_place.y(place),
    start_place.z(place),
  ))
}

/// The player's frames once the driven clock has moved past one friends' round, 5 seconds.
pub fn after_a_round(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
) -> #(List(Frame), BitArray) {
  driven_time.wait_until_quiet(time)
  driven_time.advance(time:, ms: 5000)
  read_settled(time:, game:, have:)
}

/// The settled read (`read_settled`), failing when the frame `found` looks for is not among
/// the frames it read: the participants are quiet and no input waits for them, so nothing
/// more can happen before the clock moves, and the panic names `what`. It has no deadline of
/// its own. The frames read, which `found` was true of.
pub fn await_settled(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  what what: String,
  found found: fn(List(Frame)) -> Bool,
) -> #(List(Frame), BitArray) {
  let #(frames, have) = read_settled(time:, game:, have:)
  case found(frames) {
    True -> #(frames, have)
    False ->
      panic as {
        "the driven clock's participants are quiet and no input waits for them, so nothing more can happen before the clock moves: "
        <> what
        <> " never came"
      }
  }
}

/// The edit that takes Paralytic Surge's recharge off: Spell4 42352's spellCoolDown of
/// 25000 ms would refuse each press after the first unless the clock moved on by that much
/// between presses, which would move every timer the Beast holds with it. The one place the
/// row and column are named.
pub const without_paralytic_surges_recharge = #("Spell4", 42_352, [
  #("spellCoolDown", planted_table.Integer(0)),
])

/// The edits that take the recharge off the other five Exile classes' stuns, the interrupters
/// the measure's bots press at a Sim-Turret's charge: Kick (Spell4 58591, 20 000 ms), Zap
/// (41438, 30 000), Crush (32812, 35 000), Stagger (38791, 25 000) and Gate (34355, 30 000).
/// Each would refuse the second opening's interrupt (result 15) unless the clock moved on by
/// that much, which would move every timer the turret holds with it, as Paralytic Surge's
/// 25 000 ms would (`without_paralytic_surges_recharge`). A fixture condition of the measure,
/// not of the client's rows.
pub const without_the_interrupters_recharge = [
  #("Spell4", 58_591, [#("spellCoolDown", planted_table.Integer(0))]),
  #("Spell4", 41_438, [#("spellCoolDown", planted_table.Integer(0))]),
  #("Spell4", 32_812, [#("spellCoolDown", planted_table.Integer(0))]),
  #("Spell4", 38_791, [#("spellCoolDown", planted_table.Integer(0))]),
  #("Spell4", 34_355, [#("spellCoolDown", planted_table.Integer(0))]),
]

/// Runs the body on the client's rows with Paralytic Surge's recharge taken off
/// (`without_paralytic_surges_recharge`): the fight presses it four times in a row. The tables
/// are stored for the run (`fixture_tables.stored_changes`).
pub fn on_rows_without_paralytic_surges_recharge(
  body body: fn(table_store.Tables) -> a,
) -> a {
  body(
    fixture_tables.stored_changes(
      name: "without_paralytic_surges_recharge",
      edits: [
        without_paralytic_surges_recharge,
      ],
    ),
  )
}

/// Paralytic Surge's damage (Spell4Effects 96125) at a thousand times its share of the caster's
/// power, so one press kills an ordinary creature. For a walk through a whole expedition, whose
/// creatures only have to die: with the client's own damage one took up to 3.3 s of presses.
const paralytic_surge_that_kills = #("Spell4Effects", 96_125, [
  #("parameterValue00", planted_table.Float(100.0)),
  #("parameterValue01", planted_table.Float(100.0)),
])

/// `on_rows_without_paralytic_surges_recharge` with `paralytic_surge_that_kills`.
pub fn on_rows_with_a_paralytic_surge_that_kills(
  body body: fn(table_store.Tables) -> a,
) -> a {
  body(
    fixture_tables.stored_changes(name: "paralytic_surge_that_kills", edits: [
      without_paralytic_surges_recharge,
      paralytic_surge_that_kills,
    ]),
  )
}

/// Whether the frames hold the 0x7fe of the cast.
pub fn finishes(frames frames: List(Frame), cast_id cast_id: Int) -> Bool {
  list.contains(
    game_client.casts_in(frames:),
    game_client.CastFinished(cast_id:),
  )
}

/// Whether the frames hold the finish of a cast (0x7fe).
pub fn holds_a_finish(frames frames: List(Frame)) -> Bool {
  list.any(game_client.casts_in(frames:), fn(event) {
    case event {
      game_client.CastFinished(..) -> True
      game_client.CastRefused(..)
      | game_client.CastConfirmed(..)
      | game_client.CastStarted(..)
      | game_client.ThresholdOpened(..)
      | game_client.ThresholdIndex(..)
      | game_client.ThresholdClosed(..)
      | game_client.ThresholdEnded(..)
      | game_client.CastWent(..) -> False
    }
  })
}

/// Presses the ability of the bag index and moves the clock on by its cast time, so
/// the timer of its go fires: the first pong shows the connection took the press and
/// started the go's timer on the clock. The Beast answers the strike on its own
/// process, so the read after the advance goes on until the go is written with its
/// outcome (a health, a miss, or no target at all), and the second pong follows it.
/// The frames of the reads and the bytes beyond.
pub fn press_and_fire(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  bag_index bag_index: Int,
  cast_ms cast_ms: Int,
  cast_id cast_id: Int,
) -> #(List(Frame), BitArray) {
  game_client.press_ability(
    game:,
    client_cast_id: cast_id,
    bag_index:,
    target: 0,
  )
  let #(taken, have) = game_client.read_until_pong(game:, have:, number: 1)
  driven_time.advance(time:, ms: cast_ms)
  let #(went, have) =
    game_client.read_until(game:, have:, found: fn(went) {
      let seen = list.append(taken, went)
      let gos = game_client.go_targets_in(frames: seen)
      gos != []
      && {
        list.all(gos, fn(go) { go.1 == [] })
        || game_client.health_in(frames: seen) != []
        || game_client.missed_in(frames: seen) != []
      }
    })
  let #(settled, have) = game_client.read_until_pong(game:, have:, number: 2)
  #(list.flatten([taken, went, settled]), have)
}

/// The place of the first frame of the message in the frames, or -1.
pub fn position_of(
  frames frames: List(Frame),
  message_id message_id: Int,
) -> Int {
  case
    list.index_map(frames, fn(frame, index) { #(frame.message_id, index) })
    |> list.find(fn(entry) { entry.0 == message_id })
  {
    Ok(#(_, index)) -> index
    Error(Nil) -> -1
  }
}

/// As `press_until_dead`, with every frame the presses were answered with, in order.
pub fn press_until_dead_reading(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  bag_index bag_index: Int,
  cast_ms cast_ms: Int,
  lingers_ms lingers_ms: Int,
  beast beast: Int,
  cast_id cast_id: Int,
) -> #(BitArray, List(Int), List(Frame)) {
  press_loop(
    time:,
    game:,
    have:,
    bag_index:,
    cast_ms:,
    lingers_ms:,
    beast:,
    cast_id:,
    healths: [],
    seen: [],
  )
}

pub fn press_loop(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  bag_index bag_index: Int,
  cast_ms cast_ms: Int,
  lingers_ms lingers_ms: Int,
  beast beast: Int,
  cast_id cast_id: Int,
  healths healths: List(Int),
  seen seen: List(Frame),
) -> #(BitArray, List(Int), List(Frame)) {
  let #(frames, have) =
    press_and_fire(time:, game:, have:, bag_index:, cast_ms:, cast_id:)
  let seen = list.append(seen, frames)
  assert game_client.health_in(frames:) != []
    || game_client.missed_in(frames:) != []
    as "the press's hit or miss is written once the clock has fired its timer"
  assert list.is_empty(game_client.health_in(frames:))
    || position_of(frames:, message_id: 0x07F4)
    < position_of(frames:, message_id: 0x0937)
    as "the caster's client is written the go, with the number, before the health it caused: a creature's news for a unit of the caster's open round is held until the go is written"
  let hits =
    list.filter_map(game_client.health_in(frames:), fn(health) {
      case health.0 == beast {
        True -> Ok(health.1)
        False -> Error(Nil)
      }
    })
  let healths = list.append(healths, hits)
  case list.last(healths) {
    Ok(0) -> {
      // The Beast sends its health and then its death on its own process, so the
      // pong does not show the death is written.
      let #(more, have) = case
        list.contains(game_client.deaths_in(frames:), #(beast, True))
      {
        True -> #([], have)
        False ->
          game_client.read_until(game:, have:, found: fn(more) {
            list.contains(game_client.deaths_in(frames: more), #(beast, True))
          })
      }
      assert list.contains(
        game_client.deaths_in(frames: list.append(frames, more)),
        #(beast, True),
      )
        as "the killing hit is followed by the Beast's 0x88c"
      #(have, healths, list.append(seen, more))
    }
    Ok(_) | Error(Nil) -> {
      driven_time.advance(time:, ms: lingers_ms)
      let #(later, have) = game_client.read_until_pong(game:, have:, number: 3)
      let seen = list.append(seen, later)
      assert holds_a_finish(frames: list.append(frames, later))
        as "the cast of the press has finished when the next press comes"
      press_loop(
        time:,
        game:,
        have:,
        bag_index:,
        cast_ms:,
        lingers_ms:,
        beast:,
        cast_id: cast_id + 1,
        healths:,
        seen:,
      )
    }
  }
}

pub fn walk_to(
  game game: game_client.Game,
  z z: Float,
  clock clock: Int,
) -> Nil {
  game_client.send_world(
    game:,
    message_id: 0x0637,
    body: game_client.moves_body(client_clock: clock, commands: [
      game_client.position_command(x: 1.5, y: 2.5, z:),
    ]),
  )
}

/// The stat of the player's own 0x262.
pub fn entry_stat(entry entry: List(Frame), stat_id stat_id: Int) -> Int {
  let player = game_client.unit_create_player_in(frames: entry)
  let assert Ok(value) = unit_fields.stat(tail: player.tail, stat_id:)
    as "the player's 0x262 holds the stat as an integer"
  value
}

/// Runs the body on the client's rows with Paralytic Surge's recharge taken off (as
/// `on_rows_without_paralytic_surges_recharge`), the other classes' stuns' recharge taken off
/// (`without_the_interrupters_recharge`) and the deflect of every Creature2Difficulty 1 creature
/// taken off: their base deflect chance is 0.016 (CreatureLevel row 101 0.05 times
/// Creature2Difficulty 1's multiplier 101 of 0.32, as `Creature2.73464.crit_deflect_glance` has
/// it), and the presses the opening holds are only enough to destroy a creature of the quest's
/// fights when none of them deflects. In `test/fixture/world_data_bot_measure` the edit reaches
/// 443 spawn rows of 36 Creature2 ids (the Virtual Battle Beast 73464 27 times, the Sim-Turret
/// 73494 twice, 182 Levian Longsnout critters 50812, 115 lightning hazards 38674, 40 Jabbits 27183).
pub fn on_rows_with_turrets_that_never_deflect(
  body body: fn(table_store.Tables) -> a,
) -> a {
  let assert Ok(rows) =
    fixture_tables.change_all(
      rows: fixture_tables.rows(),
      edits: list.append(without_the_interrupters_recharge, [
        without_paralytic_surges_recharge,
        #("Creature2Difficulty", 1, [
          #("unitPropertyMultiplier101", planted_table.Float(0.0)),
        ]),
      ]),
    )
    as "Spell4 42352 holds the column spellCoolDown, and Creature2Difficulty 1, the Sim-Turret's difficulty, unitPropertyMultiplier101"
  fixture_tables.on_rows(rows:, reaching: [], body:)
}

/// How many of the frames are of the message.
pub fn count_of(frames frames: List(Frame), message_id message_id: Int) -> Int {
  list.count(frames, fn(frame) { frame.message_id == message_id })
}

/// Every message of the frames that this reader takes: several layouts share 0x0262.
pub fn creates(
  frames frames: List(Frame),
  decode decode: fn(BitArray) -> Result(a, e),
) -> List(a) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x0262 -> decode(frame.body) |> result.replace_error(Nil)
      _ -> Error(Nil)
    }
  })
}

/// The code and the name of each 0x0536 among the frames.
pub fn results_in(frames: List(Frame)) -> List(#(Int, String)) {
  bot_frames.decoded(frames, housing_result.message_id, housing_result.decode)
  |> list.map(fn(sent) { #(sent.result, sent.name) })
}
