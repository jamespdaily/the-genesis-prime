//// One load client: a player's whole path on the real protocol, over TCP
//// against the server's listeners, as the client goes it: the STS login, the
//// auth login that hands the player to the game server, the game hello, the
//// character list, the creation of a character, the entry into the world, and
//// then a ping every 500 ms until the step ends. Each player has an account of
//// its own, seeded in the run's database (`seed`), and creates a character of
//// its own, so every step of a run does the whole path for every player.
////
//// A player reports each stage as it finishes it, so a player that fails is
//// known by the last stage it reported. It has no failure of its own: the
//// scripted clients it is made of (`login_client`, `game_client`) stop the
//// process with the reason when the server closes the connection, writes
//// something the client does not expect, or does not answer within 5 s, and
//// the ramp (`load/load_run`) takes that end as the player's failure.
//// The player holds all three of its connections, the STS and the auth one too,
//// until it ends, so each listener holds a connection per player.
////
//// With other players in sight (every player starts at the same place) the server
//// also writes their units' 0x262, 0x638 and 0x355 to the player, which it reads among the
//// pongs (`game_client.pong_among_messages`) and keeps what it counts of them
//// (`load/load_sight`) when `play`'s `reading` is `ReadFrames`; with `DropFrames` it
//// drops each frame unopened. A walking player (`play`'s `walking`) also sends one 0x0637
//// every 125 ms, the client's own movement send interval until the server sets one
//// (opcode.0xf1), moving a few units along x and back, so every player in the map is
//// relayed it, and presses its ability at each time of `presses_at_ms`.
////
//// The pings are the client's own (SendNetworkPings, opcode.0x0, opcode.0x1):
//// the first has number 0, each next is sent only after the last is answered,
//// is the one after it modulo 20, and goes at most once every 500 ms after the
//// last was sent. It is the game connection that is pinged here; the other two
//// are idle.

import argv
import bots/game_client
import bots/login_client.{type Ports}
import bots/socket_read
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/character_list
import genesis_prime/data/message/character_list_entry.{type CharacterListEntry}
import genesis_prime/data/message/create_character.{CreateCharacter}
import genesis_prime/data/message/create_character_result
import genesis_prime/data/message/create_result
import genesis_prime/data/message/game_server_handoff
import genesis_prime/data/message/play_character.{PlayCharacter}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import load/load_sample
import load/load_sight.{type Sight}
import mug
import pog
import tools/add_account

/// A player's account: its login name, the one password every account has, the
/// number its SRP secret is made from, and the name of the character it
/// creates.
pub type Account {
  Account(
    login_name: String,
    password: String,
    seed: Int,
    character_name: String,
  )
}

/// The stages of a player's path, in order.
pub type Stage {
  StsLogin
  AuthLogin
  GameHello
  CharacterList
  Create
  EnterWorld
  FirstPong
}

/// What a player tells the ramp as it goes.
pub type Report {
  /// The player began, this many milliseconds after the time it was to.
  Begun(player: Int, lag_ms: Int)
  /// The player finished a stage, which took this many milliseconds from the
  /// end of the stage before it.
  Reached(player: Int, stage: Stage, took_ms: Int)
  /// The player's step ended, with each ping's round trip in microseconds and what it
  /// sent and read of the others.
  Finished(player: Int, round_trips_us: List(Int), walked: Walked)
}

/// Whether a player opens each frame the server writes it and keeps what it shows of the
/// other players (`load/load_sight`), or drops each unopened, as the client's own
/// reads of a run that does not use them: opening a frame decrypts it, and a run of many
/// players in sight of each other pays for every frame of every one.
pub type Reading {
  ReadFrames
  DropFrames
}

/// What a walking player sent and read: its unit's id, what it read of the other players
/// (none when it dropped its frames), when it sent each move and when it pressed its
/// ability, in milliseconds on the monotonic clock.
pub type Walked {
  Walked(
    unit_id: Int,
    sight: Option(Sight),
    moved_ms: List(Int),
    pressed_ms: List(Int),
  )
}

/// The ability a casting walker presses: the bag index it is held at and the times it
/// is to be pressed, in milliseconds on the monotonic clock, the earliest first.
type Presses {
  Presses(bag_index: Int, due_ms: List(Int), sent_ms: List(Int))
}

/// The Esper's Telekinetic Strike, Spell4 32893 (tier 1, cast time 1,250 ms, no cost), of
/// Spell4Base 19102: the longest cast a level-1 character of any class holds (`SpellLevel`
/// rows of level 1, `Spell4.castTime`), pressed with no target since its Spell4TargetMechanics
/// row 6 has targetType 2, the caster.
pub const pressed_spell4_base_id = 19_102

/// How long Telekinetic Strike casts, in milliseconds (Spell4 32893 `castTime`): from a
/// press's 0x7ff to its 0x7fe the cast is held, and a viewer reads each move relayed
/// between them.
pub const pressed_cast_ms = 1250

/// How many 0x7ff, and likewise 0x7fe, a viewer is written for one press of the ability from
/// a caster with no target: the ability's own cast and the casts it starts on the caster
/// (`Spell4Effects` Proxy rows of the spell aimed at the caster, and theirs in turn).
pub const frames_per_press = 1

/// The CharacterCreation row of a Warrior (class 1, race 1, sex 1, a PreTutorial start with
/// no entitlement and no cost): the character a walker creates unless it casts.
pub const warrior_creation_id = 466

/// The CharacterCreation row of an Esper (class 3, race 1, sex 1, a PreTutorial start with
/// no entitlement and no cost): the character a casting walker creates, which holds the
/// ability it presses at level 1.
const esper_creation_id = 473

/// The look the load clients' two creation rows ask for: label 2 (faction 0) and label 22, the
/// Exile's skin (CharacterCustomizationLabel 22, faction2Id 167), which the server accepts for
/// rows 466 and 473 as Exile rows. A row of the Dominion asks for `row_data.labels` instead.
pub const exile_labels = [2, 22]

/// The next ping: its number and how long to wait before sending it.
type Ping {
  Ping(number: Int, wait_ms: Int)
}

/// The client's build, which the auth server checks.
const build = 16_042

/// How long a scripted client waits for the server to write, in milliseconds,
/// before it stops the process.
const answer_within = socket_read.Within(wait_ms: 5000)

/// The stages of the path, in the order a player goes them.
pub fn stages() -> List(Stage) {
  [StsLogin, AuthLogin, GameHello, CharacterList, Create, EnterWorld, FirstPong]
}

/// A stage in words, for the run's report.
pub fn describe(stage: Stage) -> String {
  case stage {
    StsLogin -> "the STS login"
    AuthLogin -> "the auth login"
    GameHello -> "the game hello"
    CharacterList -> "the character list"
    Create -> "the create"
    EnterWorld -> "the world entry"
    FirstPong -> "the first pong"
  }
}

/// The number of a run's first account: the program's only argument, 0 with none.
pub fn first_account() -> Int {
  case argv.load().arguments {
    [] -> 0
    [number] ->
      case int.parse(number) {
        Ok(first) -> first
        Error(Nil) -> panic as "the argument is the number of the first account"
      }
    _ -> panic as "the only argument is the number of the first account"
  }
}

/// The accounts numbered `first` up to `count` of them: each its own login
/// name and character name, and a SRP secret of its own.
pub fn accounts(first first: Int, count count: Int) -> List(Account) {
  int.range(from: first + count - 1, to: first - 1, with: [], run: list.prepend)
  |> list.map(fn(index) {
    Account(
      login_name: "load-" <> int.to_string(index),
      password: "load-password",
      seed: index,
      character_name: string.capitalise(letters(index, 5)) <> " Load",
    )
  })
}

/// The index as five lower-case letters, so character names (letters and one
/// space, lua rule 0) differ as the indexes do.
fn letters(index: Int, width: Int) -> String {
  case width {
    0 -> ""
    _ ->
      letters(index / 26, width - 1)
      <> string.slice("abcdefghijklmnopqrstuvwxyz", index % 26, 1)
  }
}

/// Inserts the accounts into the database of the pool, each with its SRP
/// verifier and a game account of its own, as the add-account tool does. A
/// refusal of the database stops the program.
pub fn seed(
  pool pool: pog.Connection,
  accounts accounts: List(Account),
) -> Nil {
  list.each(accounts, fn(account) {
    let #(_game_account_id, query) =
      add_account.new_account(
        login_name: account.login_name,
        password: account.password,
      )
    let assert Ok(_) = query(pool)
      as "the database took the account (a load run needs a database with no `load-` accounts)"
    Nil
  })
}

/// The ping that follows the last one answered, with its number the one after
/// the answered number modulo 20 and its wait the rest of the 500 ms since the
/// last was sent (SendNetworkPings).
fn next_ping(
  answered answered: Int,
  sent_at_ms sent_at_ms: Int,
  now_ms now_ms: Int,
) -> Ping {
  Ping(
    number: { answered + 1 } % 20,
    wait_ms: int.max(0, sent_at_ms + 500 - now_ms),
  )
}

/// Plays the whole path as the account's player, beginning at `begin_at_ms` on
/// the monotonic clock and pinging until `until_ms`, telling `report` as it
/// goes. A step of the server that is not what the client expects stops the
/// process.
pub fn play(
  player player: Int,
  account account: Account,
  ports ports: Ports,
  begin_at_ms begin_at_ms: Int,
  until_ms until_ms: Int,
  walking walking: Bool,
  presses_at_ms presses_at_ms: List(Int),
  reading reading: Reading,
  report report: Subject(Report),
) -> Nil {
  process.sleep(int.max(0, begin_at_ms - runtime.now().monotonic_ms))
  let begun = load_sample.microseconds()
  process.send(report, Begun(player:, lag_ms: begun / 1000 - begin_at_ms))
  let reached = fn(stage, since) {
    let now = load_sample.microseconds()
    process.send(
      report,
      Reached(player:, stage:, took_ms: { now - since } / 1000),
    )
    now
  }
  let login =
    login_client.sts_login(
      ports:,
      name: account.login_name,
      password: account.password,
      seed: account.seed,
      limit: answer_within,
    )
  let mark = reached(StsLogin, begun)
  let auth =
    login_client.auth_login(ports:, login:, build:, limit: answer_within)
  let handed = handed_off(auth)
  let mark = reached(AuthLogin, mark)
  let game =
    game_client.connect(
      port: ports.game_port,
      account_id: handed.account_id,
      session_key: handed.session_key,
      account_name: account.login_name,
      limit: answer_within,
    )
  let mark = reached(GameHello, mark)
  list_characters(game)
  let mark = reached(CharacterList, mark)
  let character_id =
    create_character(
      game:,
      name: account.character_name,
      creation_id: case presses_at_ms {
        [] -> warrior_creation_id
        [_, ..] -> esper_creation_id
      },
      labels: exile_labels,
    )
  let mark = reached(Create, mark)
  let #(burst, have) = enter_world(game:, character_id:)
  let mark = reached(EnterWorld, mark)
  let sent_at_ms = runtime.now().monotonic_ms
  let unit_id = game_client.unit_create_player_in(frames: burst).unit_id
  let sight = case reading {
    ReadFrames ->
      Some(load_sight.read_all(
        at_us: load_sample.microseconds(),
        sight: load_sight.new(own_unit_id: unit_id),
        frames: burst,
      ))
    DropFrames -> None
  }
  let #(first, read, have) = round_trip(game:, have:, number: 0)
  let _mark = reached(FirstPong, mark)
  let kept =
    keep_playing(
      game:,
      have:,
      answered: 0,
      sent_at_ms:,
      until_ms:,
      trips: [first],
      walk: case walking {
        True -> Some(Walk(last_move_ms: sent_at_ms, sent_ms: []))
        False -> None
      },
      presses: Presses(
        bag_index: case presses_at_ms {
          [] -> 0
          [_, ..] -> pressed_bag_index(burst:)
        },
        due_ms: presses_at_ms,
        sent_ms: [],
      ),
      sight: read_into(open: opened_by(game:), sight:, outers: read),
    )
  process.send(
    report,
    Finished(
      player:,
      round_trips_us: kept.trips,
      walked: Walked(
        unit_id:,
        sight: kept.sight,
        moved_ms: kept.moved_ms,
        pressed_ms: kept.presses.sent_ms,
      ),
    ),
  )
  game_client.close(game:)
  let _closed = mug.shutdown(auth)
  Nil
}

/// The STS login, the auth login and the game hello of the account's player: its
/// game connection and its auth connection.
pub fn log_in(
  account account: Account,
  ports ports: Ports,
) -> #(game_client.Game, mug.Socket) {
  let login =
    login_client.sts_login(
      ports:,
      name: account.login_name,
      password: account.password,
      seed: account.seed,
      limit: answer_within,
    )
  let auth =
    login_client.auth_login(ports:, login:, build:, limit: answer_within)
  let handed = handed_off(auth)
  let game =
    game_client.connect(
      port: ports.game_port,
      account_id: handed.account_id,
      session_key: handed.session_key,
      account_name: account.login_name,
      limit: answer_within,
    )
  #(game, auth)
}

/// What the auth server hands the player to the game server with: 0x0591 and
/// 0x03DB answer the login, and 0x03DB carries the session key.
fn handed_off(auth: mug.Socket) -> game_server_handoff.GameServerHandoff {
  let assert [_accepted, handoff] =
    login_client.read_frames(
      client: auth,
      have: <<>>,
      count: 2,
      limit: answer_within,
    )
    as "the auth server answers a login with 0x0591 and 0x03DB"
  let assert Ok(handed) =
    game_server_handoff.decode(login_client.in_the_auth_wrapper(handoff).body)
    as "0x03DB decodes"
  handed
}

/// Asks for the character list, which 0x097F, 0x0968, 0x0966, 0x0036 and 0x0117
/// answer.
pub fn list_characters(game: game_client.Game) -> Nil {
  characters(game)
  Nil
}

/// Asks for the character list as `list_characters` does and gives its characters.
pub fn characters(game: game_client.Game) -> List(CharacterListEntry) {
  game_client.send(game:, message_id: 0x07E0, body: <<>>)
  let assert [_tier, _entitlements, _currencies, _level, list] =
    game_client.read(game:, count: 5)
    as "0x097F, 0x0968, 0x0966, 0x0036 and 0x0117 answer 0x07E0"
  case character_list.decode(list.body) {
    Ok(list) -> list.characters
    Error(error) ->
      panic as { "0x0117 decodes: " <> bit_stream.describe_decode(error:) }
  }
}

/// Creates the player's character from the CharacterCreation row `creation_id` with the look
/// of `labels`, and its id.
pub fn create_character(
  game game: game_client.Game,
  name name: String,
  creation_id creation_id: Int,
  labels labels: List(Int),
) -> Int {
  game_client.send_create(
    game:,
    body: create_request(name:, creation_id:, labels:),
  )
  let assert [created] = game_client.read(game:, count: 1)
    as "one 0x00DC answers a create"
  let assert Ok(created) = create_character_result.decode(created.body)
    as "0x00DC decodes"
  assert created.result == create_result.CreateOk
    as "the server created the character"
  created.character_id
}

/// Plays the character into the world, and the messages that put it there,
/// with the bytes the server wrote after them. The messages are the ones of a
/// character that holds the Novice set of a level-1 class: 11 items
/// (`game_client.world_entry_ids`), and, on a server that holds the tutorial's
/// quests, the 0x35C that begins the tutorial's first quest right after the quest
/// log's 0x35F (`genesis_prime/character/quest/quest`).
fn enter_world(
  game game: game_client.Game,
  character_id character_id: Int,
) -> #(List(Frame), BitArray) {
  let #(burst, have) = play_into_world(game:, character_id:)
  let with_the_first_quest =
    list.flat_map(game_client.world_entry_ids, fn(id) {
      case id {
        0x035F -> [id, 0x035C]
        _ -> [id]
      }
    })
  let ids = list.map(burst, fn(frame) { frame.message_id })
  assert ids == game_client.world_entry_ids || ids == with_the_first_quest
    as "the player enters the world with the messages of game_client.world_entry_ids, and the 0x35C that begins the first quest where the server holds the tutorial"
  #(burst, have)
}

/// Plays the character into the world as `enter_world` does and gives the
/// messages as the server wrote them, whatever number of items the character
/// holds: a character above level 1 holds the abilities its level has reached.
pub fn play_into_world(
  game game: game_client.Game,
  character_id character_id: Int,
) -> #(List(Frame), BitArray) {
  let assert Ok(play_body) = play_character.encode(PlayCharacter(character_id:))
    as "0x07DD encodes"
  game_client.send(game:, message_id: 0x07DD, body: play_body)
  game_client.read_entry_kept(game:, have: <<>>)
}

/// The player's game connection with its character, made from the CharacterCreation row
/// `warrior_creation_id`, in the world, the auth connection that goes with it, the character's id
/// and the bytes the entry's read kept beyond its last message.
pub fn enter(
  account account: Account,
  ports ports: Ports,
) -> #(game_client.Game, mug.Socket, Int, BitArray) {
  let #(game, auth) = log_in(account:, ports:)
  list_characters(game)
  let character_id =
    create_character(
      game:,
      name: account.character_name,
      creation_id: warrior_creation_id,
      labels: exile_labels,
    )
  let #(_entry, have) = play_into_world(game:, character_id:)
  #(game, auth, character_id, have)
}

/// `enter`, then a wait that takes the frames the server still writes after the entry's last
/// message (0x01BC), so what the caller reads next is its own. No message ends those writes, so
/// this waits for the time, not an event. Gives the game connection, the auth connection and the
/// bytes kept beyond what was read.
pub fn enter_settled(
  account account: Account,
  ports ports: Ports,
) -> #(game_client.Game, mug.Socket, BitArray) {
  let #(game, auth, _character_id, kept) = enter(account:, ports:)
  process.sleep(1000)
  let #(_late, have) = game_client.drain(game:, have: kept)
  #(game, auth, have)
}

/// Where a walking player is: when it sent its last 0x0637, and when it sent each,
/// the last first.
type Walk {
  Walk(last_move_ms: Int, sent_ms: List(Int))
}

/// How often a walking player sends its movement, in milliseconds: the client's
/// own movement send interval until the server sets one (opcode.0xf1).
const move_every_ms = 125

/// How many units a walking player steps along x before it steps back.
const steps_out = 10

/// What a player holds when its step ends.
type Kept {
  Kept(
    trips: List(Int),
    sight: Option(Sight),
    moved_ms: List(Int),
    presses: Presses,
  )
}

/// The bag index of the ability a casting walker presses, among the abilities its entry
/// burst holds.
fn pressed_bag_index(burst burst: List(Frame)) -> Int {
  let assert Ok(#(bag_index, _)) =
    list.find(game_client.loadout_in(frames: burst).abilities, fn(slot) {
      slot.1 == pressed_spell4_base_id
    })
    as "a level-1 Esper's entry holds Telekinetic Strike among its abilities"
  bag_index
}

/// Opens the frames the server wrote `game`'s client from their 0x3DC wrapper.
fn opened_by(game game: game_client.Game) -> fn(List(Frame)) -> List(Frame) {
  fn(outers) { game_client.opened(game:, outers:) }
}

/// The sight after the client read the `outers` the server wrote it, opened by `open` (from
/// their 0x3DC wrapper) as they are read, or none for a player that keeps no sight and so
/// opens none.
pub fn read_into(
  open open: fn(List(Frame)) -> List(Frame),
  sight sight: Option(Sight),
  outers outers: List(Frame),
) -> Option(Sight) {
  option.map(sight, fn(sight) {
    load_sight.read_all(
      sight:,
      frames: open(outers),
      at_us: load_sample.microseconds(),
    )
  })
}

/// Pings until the step ends, each ping as the client's rule has it, and, for a
/// walking player, sends a 0x0637 every `move_every_ms` and presses its ability at
/// each time of `presses`; what else the server writes meanwhile is read into `sight`, when
/// the player keeps one, and dropped unopened when it does not.
fn keep_playing(
  game game: game_client.Game,
  have have: BitArray,
  answered answered: Int,
  sent_at_ms sent_at_ms: Int,
  until_ms until_ms: Int,
  trips trips: List(Int),
  walk walk: Option(Walk),
  presses presses: Presses,
  sight sight: Option(Sight),
) -> Kept {
  let now = runtime.now().monotonic_ms
  let ping = next_ping(answered:, sent_at_ms:, now_ms: now)
  let ping_at = now + ping.wait_ms
  let move_at = case walk {
    Some(Walk(last_move_ms:, ..)) -> last_move_ms + move_every_ms
    None -> ping_at
  }
  let press_at = case presses.due_ms {
    [due_ms, ..] -> due_ms
    [] -> ping_at
  }
  let next_at = int.min(ping_at, int.min(move_at, press_at))
  case next_at >= until_ms {
    True ->
      Kept(
        trips:,
        sight:,
        moved_ms: case walk {
          Some(Walk(sent_ms:, ..)) -> sent_ms
          None -> []
        },
        presses:,
      )
    False -> {
      process.sleep(int.max(0, next_at - now))
      let presses = case presses.due_ms {
        [due_ms, ..later] if due_ms <= next_at -> {
          game_client.press_ability(
            game:,
            client_cast_id: list.length(presses.sent_ms) + 2,
            bag_index: presses.bag_index,
            target: 0,
          )
          Presses(..presses, due_ms: later, sent_ms: [
            runtime.now().monotonic_ms,
            ..presses.sent_ms
          ])
        }
        _ -> presses
      }
      let #(walk, have, sight) = case walk {
        Some(Walk(sent_ms:, ..)) if move_at <= next_at -> {
          game_client.send_world(
            game:,
            message_id: 0x0637,
            body: step_of_the_walk(list.length(sent_ms)),
          )
          let sent_at_ms = runtime.now().monotonic_ms
          let #(read, have) = game_client.drain(game:, have:)
          #(
            Some(
              Walk(last_move_ms: runtime.now().monotonic_ms, sent_ms: [
                sent_at_ms,
                ..sent_ms
              ]),
            ),
            have,
            read_into(open: opened_by(game:), sight:, outers: read),
          )
        }
        Some(_) | None -> #(walk, have, sight)
      }
      case ping_at <= next_at {
        True -> {
          let sent_at_ms = runtime.now().monotonic_ms
          let #(trip, read, have) =
            round_trip(game:, have:, number: ping.number)
          keep_playing(
            game:,
            have:,
            answered: ping.number,
            sent_at_ms:,
            until_ms:,
            trips: [trip, ..trips],
            walk:,
            presses:,
            sight: read_into(open: opened_by(game:), sight:, outers: read),
          )
        }
        False ->
          keep_playing(
            game:,
            have:,
            answered:,
            sent_at_ms:,
            until_ms:,
            trips:,
            walk:,
            presses:,
            sight:,
          )
      }
    }
  }
}

/// Where the characters start in World 3460 (WorldLocation2 row 51596) and where a
/// walking player walks out and back along x.
pub const walk_x = 29.128599166870117

pub const walk_y = -853.87158203125

pub const walk_z = -560.18798828125

/// The 0x0637 of a walking player's `moves`th step: one kind 2 command at a
/// place a few units along x from where the characters start (World 3460, the
/// WorldLocation2 row 51596 position), out and back.
fn step_of_the_walk(moves: Int) -> BitArray {
  let along = moves % { 2 * steps_out }
  let offset = case along <= steps_out {
    True -> along
    False -> 2 * steps_out - along
  }
  game_client.moves_body(client_clock: moves * move_every_ms, commands: [
    game_client.position_command(
      x: walk_x +. int.to_float(offset),
      y: walk_y,
      z: walk_z,
    ),
  ])
}

/// Sends a ping and waits for its pong, which must carry the ping's number; the round
/// trip in microseconds, the other players' messages that came first and the bytes read
/// beyond the pong.
fn round_trip(
  game game: game_client.Game,
  have have: BitArray,
  number number: Int,
) -> #(Int, List(Frame), BitArray) {
  let sent = load_sample.microseconds()
  game_client.send_ping(game:, number:)
  let #(answered, read, have) = game_client.pong_among_messages(game:, have:)
  assert answered == number as "opcode.0x1: the pong carries the ping's number"
  #(load_sample.microseconds() - sent, read, have)
}

/// The create request of CharacterCreation row `creation_id` (a race 1, sex 1 row with a
/// PreTutorial start, no entitlement and no cost) for a path of 1, the look of two customisation
/// labels `labels` (strictly increasing, each of faction 0 or the row's faction; `row_data.labels`)
/// at the value 1 each, and the 46 bone values race 1, sex 1 carries (opcode.0x25b.counts),
/// each the float 1.0 plus one step (0x3F800001).
pub fn create_request(
  name name: String,
  creation_id creation_id: Int,
  labels labels: List(Int),
) -> BitArray {
  let assert Ok(body) =
    create_character.encode(CreateCharacter(
      creation_id:,
      name:,
      path: 1,
      customisation_labels: labels,
      customisation_values: [1, 1],
      bone_values: list.repeat(0x3F800001, 46),
    ))
    as "the request encodes"
  body
}
