//// What the tests of the guilds service's rule and of a character's guild feature share:
//// characters numbered from 1 (each on the
//// connection of its own number), the store rows a settle and a roster read answer with, the
//// inputs of a step and what a step sends to whom. Names, guild ids and counts are the tests'
//// own choices. A character's rank 0 is the leader's and 9 the lowest, a guess the server
//// makes.

import bots/bot_frames
import genesis_prime/character/guild/guild
import genesis_prime/character/guild/guild_invite
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_register.{
  type GuildRegister, GuildRegister,
}
import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_result_notice
import genesis_prime/data/message/guild_standard.{GuildStandard}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/data/table/id.{ClassId}
import genesis_prime/platform/guilds/guild_change.{type Facts, type Write}
import genesis_prime/platform/guilds/guild_influence
import genesis_prime/platform/guilds/guilds_rule.{
  type Addressed, type Command, type Delivery, type Message, type State,
  Addressed, Enter, FromCharacter, Standing,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type AskId, type ConnectionId, type Event, type ServiceEvent, type TimerId,
  type WatchId, ConnectionId, Input, Now, OwnEvent,
}
import genesis_prime/platform/store/store.{
  type CharacterStanding, type GuildChange, type GuildMemberRow,
  type GuildStanding, CharacterStanding, GuildId, GuildMemberRow, GuildPerkHeld,
  GuildRank, GuildStanding,
}
import genesis_prime/shared/guild/guild_tell.{type Tell}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import support/character_tables
import support/trainer_support as trainers

/// The wall clock of the tests' first moment, in Unix milliseconds: a moment in 2023.
pub const start_unix_ms = 1_700_000_000_000

/// The FILETIME of the Unix epoch.
const filetime_at_unix_epoch = 116_444_736_000_000_000

pub type Out =
  step.Effect(step.ServiceEffect(Addressed))

/// What one step did: the new state, its effects and the ask it ended with, if any.
pub type Stepped {
  Stepped(
    state: State,
    effects: List(Out),
    ask: Option(step.Ask(store.Request)),
  )
}

/// The client's cap and daily bonus: GameFormula 744 and 1020.
pub const influence =
  guild_influence.Limits(
    cap: 2_500_000,
    pool: 200_000,
    bonus_factor: 1.0,
    perks: [],
  )

pub fn new() -> State {
  guilds_rule.new(guilds_rule.rule(influence:).settings)
}

/// The step on `event` at `ms` milliseconds after the first moment.
pub fn at(
  state state: State,
  ms ms: Int,
  event event: Event(ServiceEvent(Message, store.Answer)),
) -> Stepped {
  let now =
    Now(
      monotonic_ms: ms,
      filetime: filetime_at_unix_epoch + { start_unix_ms + ms } * 10_000,
    )
  let #(state, taken) = guilds_rule.step(state:, input: Input(now:, event:))
  case taken {
    step.Effects(effects) -> Stepped(state:, effects:, ask: None)
    step.EffectsThenAsk(effects:, ask:) ->
      Stepped(state:, effects:, ask: Some(ask))
  }
}

pub fn character(number: Int) -> store.CharacterId {
  store.character_id(number)
}

/// The session epoch of a character's first login.
pub fn session_epoch() -> store.SessionEpoch {
  let assert Ok(epoch) = store.session_epoch(1) as "a login's epoch"
  epoch
}

/// The character `number`'s player as the guild rule's characters send it, with no name, level
/// or path: a test names over it (`guild.Player(..player(n), ...)`) only the fields it is about.
pub fn player(number number: Int) -> guild.Player {
  guild.Player(
    connection: ConnectionId(number),
    character_id: character(number),
    name: "",
    account_id: store.AccountId(number),
    session_epoch: session_epoch(),
    level: 0,
    path: 0,
    tables: character_tables.shared(),
  )
}

pub fn connection(number: Int) -> ConnectionId {
  ConnectionId(number)
}

/// What the character `number` tells on the connection `on`.
pub fn from(
  on on: Int,
  number number: Int,
  command command: Command,
) -> Event(ServiceEvent(Message, store.Answer)) {
  OwnEvent(
    step.Told(FromCharacter(
      connection: connection(on),
      character: character(number),
      command:,
    )),
  )
}

/// The character `number`, on its own connection, coming into the world at level 12, as
/// `enter_on` does.
pub fn enter(state state: State, ms ms: Int, number number: Int) -> Stepped {
  enter_on(state:, ms:, on: number, number:)
}

/// The character `number` coming into the world on the connection `on`, then the firing of the settle's
/// timer when the entry started one: the effects of both steps, the state and the ask of the
/// last.
pub fn enter_on(
  state state: State,
  ms ms: Int,
  on on: Int,
  number number: Int,
) -> Stepped {
  let command = Enter(level: 12, path: 1, arrived: True, enter_number: 1)
  let told = at(state:, ms:, event: from(on:, number:, command:))
  case list.find(timers(told), fn(timer) { timer.1 == 0 }) {
    Ok(#(timer, _)) -> {
      let settling = fired(state: told.state, ms:, timer:)
      Stepped(..settling, effects: list.append(told.effects, settling.effects))
    }
    Error(Nil) -> told
  }
}

/// The store's answer `answer` to the ask `ask`.
pub fn answered(
  state state: State,
  ms ms: Int,
  ask ask: AskId,
  outcome outcome: step.Outcome(store.Answer),
) -> Stepped {
  at(state:, ms:, event: OwnEvent(step.ServiceAnswered(ask:, outcome:)))
}

pub fn fired(state state: State, ms ms: Int, timer timer: TimerId) -> Stepped {
  at(state:, ms:, event: OwnEvent(step.ServiceTimerFired(timer:)))
}

pub fn ended(
  state state: State,
  ms ms: Int,
  watch watch: WatchId,
  end end: step.EndKind,
) -> Stepped {
  at(state:, ms:, event: step.WatchEnded(watch:, end:))
}

pub fn member(number: Int, rank rank: Int) -> GuildMemberRow {
  GuildMemberRow(
    character_id: character(number),
    rank_index: rank,
    name: "Member" <> int.to_string(number),
    gender: 0,
    class_id: ClassId(4),
    path: 1,
    level: 12,
    last_saved_ms: start_unix_ms - 86_400_000,
    note: "",
  )
}

/// The standing of the character `number` in the circle `guild` of `members` members.
pub fn circle(
  number: Int,
  guild guild: Int,
  rank rank: Int,
  members members: Int,
) -> GuildStanding {
  let standing = standing(number, guild:, rank:, members:)
  GuildStanding(
    ..standing,
    kind: guild_kind.circle,
    name: "Circle" <> int.to_string(guild),
  )
}

/// The standing of the character `number` in the guild `guild` of `members` members.
pub fn standing(
  number: Int,
  guild guild: Int,
  rank rank: Int,
  members members: Int,
) -> GuildStanding {
  GuildStanding(
    guild_id: GuildId(guild),
    kind: guild_kind.guild,
    name: "Guild" <> int.to_string(guild),
    message_of_the_day: "",
    info_message: "",
    created_ms: start_unix_ms,
    ranks: [
      GuildRank(
        rank_index: 0,
        name: "Leader",
        permissions: 0,
        bank: guild_change.no_bank,
      ),
    ],
    member_count: members,
    bank_money: 0,
    bank_use: store.no_bank_use,
    influence: 0,
    bonus_used: 0,
    bank_tabs: [],
    flags: 0,
    perks: [],
    member: member(number, rank:),
    banner: store.no_banner,
  )
}

/// A character's view of its guild once the service settled it: a member of `standing`.
pub fn view(standing standing: GuildStanding) -> guild.State {
  guild.State(
    ..guild.new(),
    service: guild.Up(again: False),
    settled: True,
    realm_id: 1,
    guilds: [standing],
  )
}

/// The view of a member whose guild has the perks `perks` active until `until_ms`, in Unix
/// milliseconds.
pub fn view_with_perks(
  perks perks: List(Int),
  until_ms until_ms: Int,
) -> guild.State {
  let held =
    list.map(perks, fn(perk) {
      GuildPerkHeld(perk_id: perk, active_until_ms: Some(until_ms))
    })
  view(
    standing: GuildStanding(
      ..standing(1, guild: 7, rank: 0, members: 1),
      perks: held,
      banner: store.no_banner,
    ),
  )
}

/// `player(number)` of the name `name`, at level 12 on the path 1.
pub fn named_player(number number: Int, name name: String) -> guild.Player {
  guild.Player(..player(number), name:, level: 12, path: 1)
}

/// The 0x0481 that founds a guild at the registrar `trainers.unit`.
pub fn a_request() -> GuildRegister {
  let none = GuildStandardPart(part_id: 0, color_1: 0, color_2: 0, color_3: 0)
  GuildRegister(
    unit_id: trainers.unit,
    guild_type: 1,
    name: "The Dawn Guard",
    master_rank_name: "Captain",
    council_rank_name: "Council",
    member_rank_name: "Recruit",
    standard: GuildStandard(
      background_icon: none,
      foreground_icon: none,
      scan_lines: none,
    ),
    alternate_cost: 0,
  )
}

/// The tells about a guild invite that the effects send other connections.
pub fn tells(effects: List(guild.Effect)) -> List(Tell) {
  list.filter_map(effects, fn(effect) {
    case effect {
      guild.Shell(guild.Inviting(guild_invite.TellWatched(tell:, ..)))
      | guild.Shell(guild.Inviting(guild_invite.Tell(tell:, ..))) -> Ok(tell)
      _ -> Error(Nil)
    }
  })
}

/// The feature of the character `player` that entered the world of the realm `realm_id`.
pub fn entered(
  player player: guild.Player,
  realm_id realm_id: Int,
) -> guild.State {
  guild.entered(state: guild.new(), player:, realm_id:).0
}

/// What a character in no guild is told.
pub const of_none = Standing(guilds: [], enter_number: 1)

/// What a character is told of these guilds, alone in the world of each, for its first Enter.
pub fn standing_of(guilds: List(GuildStanding)) -> Delivery {
  Standing(
    guilds: list.map(guilds, guilds_rule.Counted(guild: _, online_count: 1)),
    enter_number: 1,
  )
}

/// What the feature of `player` makes of the delivery, as it is.
pub fn delivered(
  state state: guild.State,
  player player: guild.Player,
  delivery delivery: Delivery,
  now_unix_ms now_unix_ms: Int,
) -> #(guild.State, List(guild.Effect)) {
  guild.delivered(
    state:,
    player:,
    addressed: Addressed(to: player.character_id, delivery:),
    now_unix_ms:,
  )
}

/// As `delivered`, with the delivery as the service sends it now: a standing answers the
/// feature's last Enter.
pub fn given(
  state state: guild.State,
  player player: guild.Player,
  delivery delivery: Delivery,
  now_unix_ms now_unix_ms: Int,
) -> #(guild.State, List(guild.Effect)) {
  let delivery = case delivery {
    Standing(guilds:, ..) -> Standing(guilds:, enter_number: state.enter_number)
    _ -> delivery
  }
  delivered(state:, player:, delivery:, now_unix_ms:)
}

/// The frames the effects send, in order.
pub fn frames(effects: List(guild.Effect)) -> List(Frame) {
  list.filter_map(effects, fn(effect) {
    case effect {
      guild.Send(frame:) -> Ok(frame)
      _ -> Error(Nil)
    }
  })
}

/// The commands the effects tell the service, in order.
pub fn told(effects: List(guild.Effect)) -> List(Command) {
  list.filter_map(effects, fn(effect) {
    case effect {
      guild.Shell(guild.TellGuilds(message: FromCharacter(command:, ..), ..)) ->
        Ok(command)
      _ -> Error(Nil)
    }
  })
}

/// The result of each 0x4C9 in `frames`.
pub fn results(frames: List(Frame)) -> List(GuildResult) {
  bot_frames.decoded(
    frames,
    guild_result_notice.message_id,
    guild_result_notice.decode,
  )
  |> list.map(fn(notice) { notice.result })
}

pub fn in_guild(
  number: Int,
  standing standing: GuildStanding,
) -> CharacterStanding {
  in_guilds(number, standings: [standing])
}

/// The settle's row of the character `number` in the guilds `standings`, in the order joined.
pub fn in_guilds(
  number: Int,
  standings standings: List(GuildStanding),
) -> CharacterStanding {
  CharacterStanding(character_id: character(number), guilds: standings)
}

pub fn in_none(number: Int) -> CharacterStanding {
  in_guilds(number, standings: [])
}

/// The settle's answer with these standings.
pub fn settled(
  standings: List(CharacterStanding),
) -> step.Outcome(store.Answer) {
  step.Answer(store.ForGuilds(store.GuildsSettled(epoch: 1, standings:)))
}

/// The characters a step's ask settles.
pub fn settling(stepped: Stepped) -> List(Int) {
  let assert Some(step.Ask(
    request: store.Guilds(store.SettleGuilds(characters:)),
    ..,
  )) = stepped.ask
    as "the step ends in a settle"
  list.map(characters, store.character_id_number) |> list.sort(int.compare)
}

pub fn ask_id(stepped: Stepped) -> AskId {
  let assert Some(ask) = stepped.ask as "the step ends in an ask"
  ask.ask
}

/// Each delivery a step sends: the connection it goes to, the character it is for and it.
pub fn sent(stepped: Stepped) -> List(#(Int, Int, Delivery)) {
  list.filter_map(stepped.effects, fn(effect) {
    case effect {
      step.OwnEffect(step.Send(
        to: step.Connection(ConnectionId(on)),
        message: Addressed(to:, delivery:),
      )) -> Ok(#(on, store.character_id_number(to), delivery))
      _ -> Error(Nil)
    }
  })
}

/// The deliveries a step sends the character `number`, in order.
pub fn sent_to(stepped: Stepped, number number: Int) -> List(Delivery) {
  list.filter_map(sent(stepped), fn(delivery) {
    case delivery {
      #(_, to, delivery) if to == number -> Ok(delivery)
      _ -> Error(Nil)
    }
  })
}

pub fn watches(stepped: Stepped) -> List(#(WatchId, step.Address)) {
  list.filter_map(stepped.effects, fn(effect) {
    case effect {
      step.Watch(watch:, target:) -> Ok(#(watch, target))
      _ -> Error(Nil)
    }
  })
}

pub fn unwatched(stepped: Stepped) -> List(WatchId) {
  list.filter_map(stepped.effects, fn(effect) {
    case effect {
      step.Unwatch(watch:) -> Ok(watch)
      _ -> Error(Nil)
    }
  })
}

pub fn timers(stepped: Stepped) -> List(#(TimerId, Int)) {
  list.filter_map(stepped.effects, fn(effect) {
    case effect {
      step.OwnEffect(step.StartServiceTimer(timer:, after_ms:)) ->
        Ok(#(timer, after_ms))
      _ -> Error(Nil)
    }
  })
}

/// The character `number` in the world with the standing `standing`, on its own connection,
/// with the watch the service opened on it.
pub fn present(
  state state: State,
  ms ms: Int,
  number number: Int,
  standing standing: CharacterStanding,
) -> #(State, Stepped, WatchId) {
  let entered = enter(state:, ms:, number:)
  let assert [#(watch, _)] = watches(entered) as "a new connection is watched"
  let done =
    answered(
      state: entered.state,
      ms:,
      ask: ask_id(entered),
      outcome: settled([standing]),
    )
  #(done.state, done, watch)
}

/// Each row's facts decide its change as it expects, named for the failure.
pub fn check_decisions(
  rows: List(#(String, Facts, GuildChange, Result(Write, GuildResult))),
) -> Nil {
  list.each(rows, fn(row) {
    let #(name, facts, change, expected) = row
    assert guild_change.decide(facts:, change:) == expected as name
  })
}
