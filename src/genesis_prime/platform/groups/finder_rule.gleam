//// The group finder's queue, ready checks and matches: a pure part of the groups service's
//// rule (genesis_prime/platform/groups/groups_rule), which holds its state and tells it of
//// every party that begins or ends and every player who leaves the world. A player is in at
//// most one of the queue, a ready check and a match. No input makes it panic: a crash here
//// would end every party.

import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// What a player asks of the finder.
pub type Ask {
  /// Queue for the map of the MatchingGameMap row, with the roles the message gave.
  Queue(matching_game_map_id: Int, roles: Int)
  LeaveQueue
  /// The answer to the ready window.
  Answer(accept: Bool)
  LeaveMatch
}

/// Why a player is out of a ready check.
pub type Dropped {
  /// It refused, or did not answer in time.
  Declined
  /// It left the queue, joined a party or left the world.
  Withdrew
}

/// What one player is told of its place in the finder.
pub type Notice {
  Queued(matching_game_map_id: Int, roles: Int)
  /// The queue was refused: the player is in a party or has a place already.
  Refused
  LeftQueue
  MatchFound(players: Int)
  MemberAccepted
  DroppedFromCheck(why: Dropped)
  CheckCancelled
  MatchStarted(matching_game_map_id: Int)
  /// The match it is in, shown to a player who enters the world.
  MatchShown(matching_game_map_id: Int)
  MatchLeft
}

/// Where the finder holds a player.
pub type Held {
  Nowhere
  InQueue
  InCheck
  Matched(alone: Bool)
}

/// The most players of a match, how long the ready window stays open and how long the queue
/// waits for a full team.
pub type Settings {
  Settings(team_size: Int, ready_ms: Int, short_ms: Int)
}

pub type Effect(id, card) {
  Tell(to: id, notice: Notice)
  StartTimer(number: Int, after_ms: Int)
  CancelTimer(number: Int)
  /// The players of a match of two or more that starts, whom the groups service puts in one
  /// party.
  Form(leader: card, others: List(card))
  Ignored(why: String)
}

/// A player in the queue or in a ready check. `number` gives its place in the queue and
/// numbers its wait's timer; `waited` is whether it has waited long enough to start in a team
/// that is not full.
type Entry(id, card) {
  Entry(player: id, card: card, map: Int, roles: Int, number: Int, waited: Bool)
}

type Check(id, card) {
  Check(number: Int, members: List(Entry(id, card)), accepted: List(id))
}

type Match {
  Match(map: Int, alone: Bool)
}

pub opaque type State(id, card) {
  State(
    settings: Settings,
    next_number: Int,
    /// In the order the players queued.
    queue: List(Entry(id, card)),
    checks: List(Check(id, card)),
    matched: Dict(id, Match),
    /// The timer that runs after a cancelled check, while only a full team starts.
    holding: Option(Int),
  )
}

type Done(id, card) =
  #(State(id, card), List(Effect(id, card)))

/// How long the queue waits for a full team before it starts with the players it has, even
/// one, from the later of the oldest entry and the last cancelled check: bezgelor's value for a
/// dungeon, a guess.
pub const short_wait_ms = 45_000

/// The role bits of the client's `MatchMakingLib.Roles`.
pub const tank = 1

pub const healer = 2

pub const damage = 4

pub fn new(settings: Settings) -> State(id, card) {
  State(
    settings:,
    next_number: 1,
    queue: [],
    checks: [],
    matched: dict.new(),
    holding: None,
  )
}

/// The state with the number its next timer takes: the groups service numbers its own timers
/// from the same count (`next_number`).
pub fn numbering(state: State(id, card), next: Int) -> State(id, card) {
  State(..state, next_number: next)
}

pub fn next_number(state: State(id, card)) -> Int {
  state.next_number
}

pub fn held(state state: State(id, card), player player: id) -> Held {
  let queued = list.any(state.queue, fn(entry) { entry.player == player })
  use <- bool.guard(queued, InQueue)
  case check_of(state, player), dict.get(state.matched, player) {
    Ok(_), _ -> InCheck
    Error(Nil), Ok(match) -> Matched(alone: match.alone)
    Error(Nil), Error(Nil) -> Nowhere
  }
}

/// What the player asks. `grouped` is whether it is in a party.
pub fn ask(
  state state: State(id, card),
  player player: id,
  card card: card,
  ask ask: Ask,
  grouped grouped: Bool,
) -> Done(id, card) {
  case ask, held(state:, player:) {
    Queue(matching_game_map_id:, roles:), Nowhere if !grouped ->
      queued(state:, player:, card:, map: matching_game_map_id, roles:)
    Queue(..), Nowhere
    | Queue(..), InQueue
    | Queue(..), InCheck
    | Queue(..), Matched(..)
    -> #(state, [Tell(player, Refused)])
    LeaveQueue, InQueue -> left_queue(state, player)
    LeaveQueue, InCheck -> dropped(state:, player:, why: Withdrew, told: True)
    Answer(accept: True), InCheck -> accepted(state, player)
    Answer(accept: False), InCheck ->
      dropped(state:, player:, why: Declined, told: True)
    LeaveMatch, Matched(..) -> unmatched(state, player)
    LeaveQueue, Nowhere | LeaveQueue, Matched(..) -> #(state, [
      Ignored("a leave of a queue it is not in"),
    ])
    Answer(..), Nowhere | Answer(..), InQueue | Answer(..), Matched(..) -> #(
      state,
      [Ignored("an answer with no ready check")],
    )
    LeaveMatch, Nowhere | LeaveMatch, InQueue | LeaveMatch, InCheck -> #(state, [
      Ignored("a leave of a match it is not in"),
    ])
  }
}

/// The timer numbered `number` ran out: an entry's wait, the wait after a cancelled check or a
/// ready window. An error when the finder holds none of that number.
pub fn timer(
  state state: State(id, card),
  number number: Int,
) -> Result(Done(id, card), Nil) {
  let waits =
    list.any(state.queue, fn(entry) { entry.number == number && !entry.waited })
  let check = list.find(state.checks, fn(check) { check.number == number })
  case waits, state.holding == Some(number), check {
    True, _, _ -> {
      let queue =
        list.map(state.queue, fn(entry) {
          case entry.number == number {
            True -> Entry(..entry, waited: True)
            False -> entry
          }
        })
      Ok(matching(State(..state, queue:), []))
    }
    False, True, _ -> Ok(matching(State(..state, holding: None), []))
    False, False, Ok(check) -> {
      let silent =
        list.filter(check.members, fn(entry) {
          !list.contains(check.accepted, entry.player)
        })
      let told =
        list.map(silent, fn(entry) {
          Tell(entry.player, DroppedFromCheck(Declined))
        })
      let out = list.map(silent, fn(entry) { entry.player })
      Ok(cancelled(state:, check:, out:, told:))
    }
    False, False, Error(Nil) -> Error(Nil)
  }
}

/// The players are in a party now that they were not in before, or a new one was made of them:
/// each leaves the queue, its ready check or its match of one.
pub fn joined(
  state state: State(id, card),
  players players: List(id),
) -> Done(id, card) {
  list.fold(players, #(state, []), fn(done, player) {
    use state <- then(done)
    case held(state:, player:) {
      InQueue -> left_queue(state, player)
      InCheck -> dropped(state:, player:, why: Withdrew, told: True)
      Matched(alone: True) -> unmatched(state, player)
      Matched(alone: False) | Nowhere -> #(state, [])
    }
  })
}

/// The player is out of its party: its match ends with it.
pub fn parted(
  state state: State(id, card),
  player player: id,
) -> Done(id, card) {
  case held(state:, player:) {
    Matched(alone: False) -> unmatched(state, player)
    Matched(alone: True) | Nowhere | InQueue | InCheck -> #(state, [])
  }
}

/// The player's connection is over: it leaves the queue and its ready check, and a match of
/// one ends with it unless another connection has taken its place.
pub fn gone(
  state state: State(id, card),
  player player: id,
  replaced replaced: Bool,
) -> Done(id, card) {
  case held(state:, player:) {
    InQueue -> unqueued(state, player)
    InCheck -> dropped(state:, player:, why: Withdrew, told: False)
    Matched(alone: True) if !replaced -> #(
      State(..state, matched: dict.delete(state.matched, player)),
      [],
    )
    Matched(..) | Nowhere -> #(state, [])
  }
}

/// The player entered the world: it is shown the match it is in.
pub fn shown(
  state state: State(id, card),
  player player: id,
) -> Done(id, card) {
  case dict.get(state.matched, player) {
    Ok(match) -> #(state, [Tell(player, MatchShown(match.map))])
    Error(Nil) -> #(state, [])
  }
}

fn then(
  done: Done(id, card),
  next: fn(State(id, card)) -> Done(id, card),
) -> Done(id, card) {
  let #(state, after) = next(done.0)
  #(state, list.append(done.1, after))
}

fn numbered(state: State(id, card)) -> #(State(id, card), Int) {
  #(State(..state, next_number: state.next_number + 1), state.next_number)
}

fn check_of(
  state: State(id, card),
  player: id,
) -> Result(Check(id, card), Nil) {
  list.find(state.checks, fn(check) {
    list.any(check.members, fn(entry) { entry.player == player })
  })
}

fn queued(
  state state: State(id, card),
  player player: id,
  card card: card,
  map map: Int,
  roles roles: Int,
) -> Done(id, card) {
  let #(state, number) = numbered(state)
  let entry = Entry(player:, card:, map:, roles:, number:, waited: False)
  let state = State(..state, queue: list.append(state.queue, [entry]))
  matching(state, [
    Tell(player, Queued(matching_game_map_id: map, roles:)),
    StartTimer(number:, after_ms: state.settings.short_ms),
  ])
}

/// The player out of the queue, with its wait's timer.
fn unqueued(state: State(id, card), player: id) -> Done(id, card) {
  let #(out, queue) =
    list.partition(state.queue, fn(entry) { entry.player == player })
  #(State(..state, queue:), stopped_waits(out))
}

/// The player out of the queue, told that it left.
fn left_queue(state: State(id, card), player: id) -> Done(id, card) {
  let #(state, effects) = unqueued(state, player)
  #(state, list.append(effects, [Tell(player, LeftQueue)]))
}

fn stopped_waits(entries: List(Entry(id, card))) -> List(Effect(id, card)) {
  list.filter_map(entries, fn(entry) {
    case entry.waited {
      False -> Ok(CancelTimer(entry.number))
      True -> Error(Nil)
    }
  })
}

fn unmatched(state: State(id, card), player: id) -> Done(id, card) {
  #(State(..state, matched: dict.delete(state.matched, player)), [
    Tell(player, MatchLeft),
  ])
}

/// The ready check of `player` is cancelled by it.
fn dropped(
  state state: State(id, card),
  player player: id,
  why why: Dropped,
  told told: Bool,
) -> Done(id, card) {
  case check_of(state, player) {
    Error(Nil) -> #(state, [])
    Ok(check) -> {
      let told = case told {
        True -> [Tell(player, DroppedFromCheck(why))]
        False -> []
      }
      cancelled(state:, check:, out: [player], told:)
    }
  }
}

/// The check is off: the players of `out` leave the finder and the rest are back in their
/// places in the queue, where only a full team starts until the wait after it is over.
fn cancelled(
  state state: State(id, card),
  check check: Check(id, card),
  out out: List(id),
  told told: List(Effect(id, card)),
) -> Done(id, card) {
  let rest =
    check.members
    |> list.filter(fn(entry) { !list.contains(out, entry.player) })
    |> list.map(fn(entry) { Entry(..entry, waited: True) })
  let queue =
    list.append(state.queue, rest)
    |> list.sort(fn(a, b) { int.compare(a.number, b.number) })
  let checks =
    list.filter(state.checks, fn(other) { other.number != check.number })
  let held_before = case state.holding {
    Some(number) -> [CancelTimer(number)]
    None -> []
  }
  let #(state, holding) = numbered(State(..state, queue:, checks:))
  let state = State(..state, holding: Some(holding))
  matching(
    state,
    list.flatten([
      told,
      list.map(rest, fn(entry) { Tell(entry.player, CheckCancelled) }),
      [CancelTimer(check.number)],
      held_before,
      [StartTimer(number: holding, after_ms: state.settings.short_ms)],
    ]),
  )
}

fn accepted(state: State(id, card), player: id) -> Done(id, card) {
  case check_of(state, player) {
    Error(Nil) -> #(state, [])
    Ok(check) -> {
      use <- bool.guard(
        list.contains(check.accepted, player),
        #(state, [
          Ignored("a second accept of one ready check"),
        ]),
      )
      let check = Check(..check, accepted: [player, ..check.accepted])
      let told =
        list.map(check.members, fn(entry) { Tell(entry.player, MemberAccepted) })
      let checks =
        list.map(state.checks, fn(other) {
          case other.number == check.number {
            True -> check
            False -> other
          }
        })
      let state = State(..state, checks:)
      case list.length(check.accepted) == list.length(check.members) {
        False -> #(state, told)
        True -> started(state, check, told)
      }
    }
  }
}

/// Every player of the check accepted: it is a match, of one party when there are two or more.
fn started(
  state: State(id, card),
  check: Check(id, card),
  told: List(Effect(id, card)),
) -> Done(id, card) {
  let alone = list.length(check.members) == 1
  let matched =
    list.fold(check.members, state.matched, fn(matched, entry) {
      dict.insert(matched, entry.player, Match(map: entry.map, alone:))
    })
  let checks =
    list.filter(state.checks, fn(other) { other.number != check.number })
  let party = case list.map(check.members, fn(entry) { entry.card }) {
    [leader, second, ..rest] -> [Form(leader:, others: [second, ..rest])]
    [_] | [] -> []
  }
  let starts =
    list.map(check.members, fn(entry) {
      Tell(entry.player, MatchStarted(entry.map))
    })
  #(
    State(..state, matched:, checks:),
    list.flatten([told, [CancelTimer(check.number)], party, starts]),
  )
}

/// Every team the queue can make now is taken into a ready check.
fn matching(
  state: State(id, card),
  effects: List(Effect(id, card)),
) -> Done(id, card) {
  let team =
    state.queue
    |> list.map(fn(entry) { entry.map })
    |> list.unique
    |> list.find_map(fn(map) {
      team(state, list.filter(state.queue, fn(entry) { entry.map == map }))
    })
  case team {
    Error(Nil) -> #(state, effects)
    Ok(members) -> {
      let queue =
        list.filter(state.queue, fn(entry) {
          !list.any(members, fn(member) { member.number == entry.number })
        })
      let #(state, number) = numbered(State(..state, queue:))
      let check = Check(number:, members:, accepted: [])
      let state = State(..state, checks: list.append(state.checks, [check]))
      let found = MatchFound(players: list.length(members))
      matching(
        state,
        list.flatten([
          effects,
          stopped_waits(members),
          list.map(members, fn(entry) { Tell(entry.player, found) }),
          [StartTimer(number:, after_ms: state.settings.ready_ms)],
        ]),
      )
    }
  }
}

/// The team those queued for one map make now: a full one, or, once one of them has waited and
/// no cancelled check holds the queue, the first of them.
fn team(
  state: State(id, card),
  entries: List(Entry(id, card)),
) -> Result(List(Entry(id, card)), Nil) {
  let size = state.settings.team_size
  let slots = [tank, healer, ..list.repeat(damage, int.max(size - 2, 0))]
  // Each player is kept, in the order queued, if the ones kept can still each take a place:
  // this finds a full team whenever the queue holds one, of the players who queued first.
  let full =
    list.fold(entries, [], fn(kept, entry) {
      use <- bool.guard(list.length(kept) == size, kept)
      let more = list.append(kept, [entry])
      case seated(more, slots) {
        True -> more
        False -> kept
      }
    })
  let short =
    state.holding == None && list.any(entries, fn(entry) { entry.waited })
  case list.length(full) == size, short {
    True, _ -> Ok(full)
    False, True -> Ok(list.take(entries, size))
    False, False -> Error(Nil)
  }
}

/// Whether each of the entries can take a role of its own among `slots`.
fn seated(entries: List(Entry(id, card)), slots: List(Int)) -> Bool {
  case entries {
    [] -> True
    [entry, ..rest] ->
      list.any(list.unique(slots), fn(slot) {
        int.bitwise_and(entry.roles, slot) != 0
        && seated(rest, without(slots, slot))
      })
  }
}

/// `slots` less one `slot`.
fn without(slots: List(Int), slot: Int) -> List(Int) {
  case slots {
    [] -> []
    [first, ..rest] if first == slot -> rest
    [first, ..rest] -> [first, ..without(rest, slot)]
  }
}
