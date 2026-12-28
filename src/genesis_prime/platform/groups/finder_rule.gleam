//// The group finder's queue, role checks, ready checks and matches: a pure part of the groups
//// service's rule (genesis_prime/platform/groups/groups_rule), which holds its state and tells
//// it of every party that begins, changes or ends and every player who leaves the world. A
//// player is in at most one of a role check, the queue, a ready check and a match. No input
//// makes it panic: a crash here would end every party.
////
//// ```
//// a player alone ─────────────────────▶ entry of one ─┐
//// a leader ─▶ role check, every yes ──▶ entry of all ─┴▶ queue ─▶ ready check ─▶ match
//// match ─▶ vote (match_rule) ─▶ passed: the target, or every player, is out
////       ─▶ finished: its dungeon's event has ended
//// ```
////
//// - **An entry** is taken into a team whole or not at all, and waits `short_ms` of its own:
////   then it starts a team from itself, full or not.
//// - **The wait** of 15 minutes before a player may queue again (`Spell4.pve_deserter`)
////   falls on one who walks out of an unfinished match while another of it is connected, and
////   on one voted out of it. It is held in memory alone.

import genesis_prime/data/message/group_remove_reason.{type GroupRemoveReason}
import genesis_prime/platform/groups/match_rule
import genesis_prime/platform/step/step.{type Now}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/result

/// What a player asks of the finder.
pub type Ask(id) {
  /// Queue alone for the maps of the MatchingGameMap rows; `random` when it named none and
  /// these are the ones it may play.
  Queue(maps: List(Int), roles: Int, random: Bool)
  /// The leader queues its party; its own roles come with its answer to the role check.
  QueueParty(maps: List(Int), random: Bool)
  /// A member's answer to the role check numbered `check`.
  RoleAnswer(check: Int, reply: Reply)
  LeaveQueue
  /// The answer to the ready window.
  Answer(accept: Bool)
  LeaveMatch
  /// Start a vote to kick `target` out of the match.
  StartKick(target: id)
  /// A vote in the vote to kick `target`.
  CastKick(target: id, yes: Bool)
  /// Start a vote to disband the match.
  StartDisband
  /// A vote in the vote to disband.
  CastDisband(yes: Bool)
  /// The asker stands in its match's copy, whose dungeon's event has ended.
  Finished
}

/// What a player is told of its match's votes.
pub type VoteNews(id) {
  KickStarted(starter: id, target: id)
  KickCancelled
  KickFailed
  KickPassed
  KickRefused(why: match_rule.KickRefusal)
  DisbandStarted
  /// The vote to disband is over without passing.
  DisbandFailed
  DisbandRefused(why: match_rule.DisbandRefusal)
  /// A vote put the player out of its match: it is moved out of the copy at once.
  PutOut
}

/// What a member answers to a role check.
pub type Reply {
  Declines
  /// It may play none of a random queue's maps, or not every map that was named.
  Unfit
  /// It takes these roles and may play these of the check's maps.
  Takes(roles: Int, maps: List(Int))
}

/// A party member as the groups service holds it.
pub type Member(id, card) {
  Member(id: id, card: card, online: Bool)
}

/// The asker's party.
pub type Party(id, card) {
  Party(leader: id, members: List(Member(id, card)))
}

/// Why a player is out of a ready check.
pub type Dropped {
  /// It, or somebody of its party, refused or did not answer in time.
  Declined
  /// It, or somebody of its party, left the queue, changed its party or, when `offline`, left
  /// the world.
  Withdrew(offline: Bool)
}

/// Why a queue is refused.
pub type Refusal {
  /// A player alone is in a party or has a place already.
  HasPlace
  /// The asker of a party's queue is in no party or does not lead it.
  NotLeader
  MemberOffline
  /// A member is in a role check, the queue, a ready check or a match.
  MemberBusy
  /// The player, or a member of its party, waits after walking out of a match.
  Barred
}

/// Why a role check is off.
pub type CheckFailure {
  /// A member declined or did not answer, or the party changed.
  Unanswered
  /// A member may not play the maps, or no map is one every member may play.
  NoneFit
}

/// What one player is told of its place in the finder.
pub type Notice(id) {
  Queued(
    maps: List(Int),
    roles: Int,
    random: Bool,
    as_party: Bool,
    average_wait_ms: Int,
  )
  Refused(why: Refusal)
  /// The role check numbered `number` of the party's queue for `maps` started.
  AsksRoles(number: Int, maps: List(Int), random: Bool, leads: Bool)
  /// Another member answered a role check with these roles.
  MemberRoles(member: id, roles: Int)
  RoleCheckFailed(why: CheckFailure)
  LeftQueue
  /// The party's queue is over; `offline` when a member went offline.
  PartyLeftQueue(offline: Bool)
  MatchFound(players: Int)
  MemberAccepted
  DroppedFromCheck(why: Dropped)
  CheckCancelled
  /// The match started. `reset_since` is the start's Unix time when the match's copy may hold
  /// an old run: the copy is then asked to reset unless it was made new since.
  MatchStarted(matching_game_map_id: Int, reset_since: Option(Int))
  /// The match it is in, shown to a player who enters the world.
  MatchShown(matching_game_map_id: Int)
  MatchLeft
  MatchFinished
  /// The time left of the player's wait after walking out of a match, 0 as it ends.
  PenaltyLeft(left_ms: Int)
  Voting(news: VoteNews(id))
}

/// How a player came into its match.
pub type Came {
  /// A match of one, which has no party.
  Alone
  /// It came with the party that queued, which it stays in when it leaves the match.
  WithParty
  /// The finder put it in the match's party, which it leaves to leave the match.
  Added
}

/// Where the finder holds a player.
pub type Held {
  Nowhere
  InRoleCheck
  InQueue
  InCheck
  Matched(came: Came)
}

/// The most players of a match, how long the ready window stays open, how long an entry waits
/// for a full team and how long a role check lasts.
pub type Settings {
  Settings(team_size: Int, ready_ms: Int, short_ms: Int, role_ms: Int)
}

pub type Effect(id, card) {
  Tell(to: id, notice: Notice(id))
  StartTimer(number: Int, after_ms: Int)
  CancelTimer(number: Int)
  /// The players of a match of two or more that starts, whom the groups service puts in one
  /// party: the `others` join the party of `party`, or make a new one when it is empty.
  Form(party: List(card), others: List(card))
  /// A passed vote put the player out: the groups service takes it out of its party.
  Removes(player: id, reason: GroupRemoveReason)
  Ignored(why: String)
}

type Player(id, card) {
  Player(id: id, card: card, roles: Int)
}

/// A player alone, or a party, in the queue or in a ready check. `number` gives its place in
/// the queue and `wait` numbers the timer of its wait.
type Entry(id, card) {
  Entry(
    players: List(Player(id, card)),
    maps: List(Int),
    as_party: Bool,
    number: Int,
    queued_at_ms: Int,
    wait: Int,
  )
}

/// A member's yes to a role check: its roles and the maps it may play.
type Yes {
  Yes(roles: Int, maps: List(Int))
}

/// A party asked for its roles; `answers` holds the yes of each member who gave one.
type RoleCheck(id, card) {
  RoleCheck(
    number: Int,
    members: List(Member(id, card)),
    maps: List(Int),
    random: Bool,
    answers: Dict(id, Yes),
  )
}

/// A ready check.
type Check(id, card) {
  Check(number: Int, entries: List(Entry(id, card)), accepted: List(id))
}

/// Where the finder holds a player, with what holds it.
type Place(id, card) {
  Free
  RoleChecked(check: RoleCheck(id, card))
  Waiting(entry: Entry(id, card))
  /// In the ready check, by its entry of it.
  Checked(check: Check(id, card), entry: Entry(id, card))
  Holding(match: match_rule.Match(id, Came), came: Came)
}

/// The wait of a player who walked out of a match, and the number of its timer.
type Bar {
  Bar(until_ms: Int, timer: Int)
}

pub opaque type State(id, card) {
  State(
    settings: Settings,
    next_number: Int,
    role_checks: List(RoleCheck(id, card)),
    /// In the order the entries queued.
    queue: List(Entry(id, card)),
    checks: List(Check(id, card)),
    matches: match_rule.Matches(id, Came),
    bars: Dict(id, Bar),
    /// The waits of the entries of the last matches, newest last.
    waits: List(Int),
  )
}

type Done(id, card) =
  #(State(id, card), List(Effect(id, card)))

/// How long an entry waits for a full team before it starts a team from itself: bezgelor's
/// value for a dungeon, a guess.
pub const short_wait_ms = 45_000

/// How long a role check lasts: bezgelor's value, a guess.
pub const role_check_ms = 30_000

/// How long a player who walked out of a match waits to queue again (`Spell4.pve_deserter`).
pub const penalty_ms = 900_000

/// How many waits the average is of: bezgelor's value.
const wait_samples = 10

/// The role bits of the client's `MatchMakingLib.Roles`.
pub const tank = 1

pub const healer = 2

pub const damage = 4

pub fn new(settings: Settings) -> State(id, card) {
  State(
    settings:,
    next_number: 1,
    role_checks: [],
    queue: [],
    checks: [],
    matches: match_rule.new(),
    bars: dict.new(),
    waits: [],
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
  case place(state, player) {
    Free -> Nowhere
    RoleChecked(..) -> InRoleCheck
    Waiting(..) -> InQueue
    Checked(..) -> InCheck
    Holding(came:, ..) -> Matched(came)
  }
}

/// Whether the player is in a match whose dungeon is not done, where a player in the world
/// is put out by a vote alone.
pub fn in_unfinished_match(
  state state: State(id, card),
  player player: id,
) -> Bool {
  case match_rule.of(state.matches, player) {
    Ok(match) -> !match.finished
    Error(Nil) -> False
  }
}

/// What the player asks at `now`. `party` is the party it is in, if any, and `online` whether
/// a player is in the world.
pub fn ask(
  state state: State(id, card),
  player player: id,
  card card: card,
  ask ask: Ask(id),
  party party: Option(Party(id, card)),
  online online: fn(id) -> Bool,
  now now: Now,
) -> Done(id, card) {
  let place = place(state, player)
  case ask {
    Queue(maps:, roles:, random:) ->
      case penalty(state, player, now), place, party {
        Some(left), _, _ -> #(state, [
          Tell(player, Refused(Barred)),
          Tell(player, PenaltyLeft(left)),
        ])
        None, Free, None ->
          queued(state:, player:, card:, maps:, roles:, random:, now:)
        None, Free, Some(_)
        | None, RoleChecked(..), _
        | None, Waiting(..), _
        | None, Checked(..), _
        | None, Holding(..), _
        -> #(state, [Tell(player, Refused(HasPlace))])
      }
    QueueParty(maps:, random:) ->
      party_asked(state:, player:, party:, maps:, random:, now:)
    RoleAnswer(check:, reply:) ->
      role_answered(state:, player:, number: check, reply:, now:)
    LeaveQueue -> queue_left(state:, player:, party:, place:)
    Answer(accept:) ->
      case place, accept {
        Checked(check:, ..), True -> accepted(state, check, player, now)
        Checked(check:, entry:), False ->
          dropped(state:, check:, entry:, why: Declined, silent: [])
        Free, _ | RoleChecked(..), _ | Waiting(..), _ | Holding(..), _ -> #(
          state,
          [Ignored("an answer with no ready check")],
        )
      }
    StartKick(target:) -> kick_asked(state:, player:, target:, now:)
    CastKick(target:, yes:) ->
      cast_taken(state, player, match_rule.OnKick(target:, yes:), online, now)
    StartDisband -> disband_asked(state:, player:, online:, now:)
    CastDisband(yes:) ->
      cast_taken(state, player, match_rule.OnDisband(yes:), online, now)
    Finished -> marked_finished(state, player)
    LeaveMatch ->
      case place {
        Holding(..) -> {
          use state <- then(quits(state:, player:, online:, now:))
          unmatched(state, player)
        }
        Free | RoleChecked(..) | Waiting(..) | Checked(..) -> #(state, [
          Ignored("a leave of a match it is not in"),
        ])
      }
  }
}

/// The player walks out of its match, if it is in one: it waits `penalty_ms` to queue again
/// when the dungeon is not done and another player of the match is `online`.
pub fn quits(
  state state: State(id, card),
  player player: id,
  online online: fn(id) -> Bool,
  now now: Now,
) -> Done(id, card) {
  let others_play = case match_rule.of(state.matches, player) {
    Ok(match) ->
      !match.finished
      && list.any(match_rule.players(match), fn(other) {
        other != player && online(other)
      })
    Error(Nil) -> False
  }
  case others_play {
    False -> #(state, [])
    True -> {
      let #(state, number) = numbered(state)
      let bar = Bar(until_ms: now.monotonic_ms + penalty_ms, timer: number)
      #(State(..state, bars: dict.insert(state.bars, player, bar)), [
        StartTimer(number:, after_ms: penalty_ms),
        Tell(player, PenaltyLeft(penalty_ms)),
      ])
    }
  }
}

/// What is left of the player's wait to queue.
fn penalty(state: State(id, card), player: id, now: Now) -> Option(Int) {
  case dict.get(state.bars, player) {
    Ok(bar) if bar.until_ms > now.monotonic_ms ->
      Some(bar.until_ms - now.monotonic_ms)
    Ok(_) | Error(Nil) -> None
  }
}

/// The wait whose timer is numbered `number` is over.
fn penalty_over(
  state: State(id, card),
  number: Int,
) -> Result(Done(id, card), Nil) {
  use #(player, _) <- result.map(
    list.find(dict.to_list(state.bars), fn(held) { { held.1 }.timer == number }),
  )
  #(State(..state, bars: dict.delete(state.bars, player)), [
    Tell(player, PenaltyLeft(0)),
  ])
}

/// The timer numbered `number` ran out: an entry's wait, a role check, a ready window, a vote
/// or a player's wait to queue. An error when the finder holds none of that number.
pub fn timer(
  state state: State(id, card),
  number number: Int,
  now now: Now,
) -> Result(Done(id, card), Nil) {
  let waiting = list.find(state.queue, fn(entry) { entry.wait == number })
  let role_check =
    list.find(state.role_checks, fn(check) { check.number == number })
  let check = list.find(state.checks, fn(check) { check.number == number })
  case waiting, role_check, check {
    Ok(entry), _, _ -> Ok(short_team(state, entry))
    Error(Nil), Ok(check), _ ->
      Ok(role_check_failed(state:, check:, why: Unanswered, silent: []))
    Error(Nil), Error(Nil), Ok(check) -> Ok(unanswered(state, check))
    Error(Nil), Error(Nil), Error(Nil) ->
      case
        match_rule.timed_out(
          matches: state.matches,
          number:,
          now_ms: now.monotonic_ms,
        )
      {
        Ok(#(matches, vote)) ->
          Ok(#(State(..state, matches:), vote_failed(vote)))
        Error(Nil) -> penalty_over(state, number)
      }
  }
}

/// The party of the players began or changed: each leaves what it holds of the finder for a
/// player alone, and a role check or the queue of a party among them ends.
pub fn joined(
  state state: State(id, card),
  players players: List(id),
) -> Done(id, card) {
  list.fold(players, #(state, []), fn(done, player) {
    use state <- then(done)
    case place(state, player) {
      RoleChecked(check:) ->
        role_check_failed(state:, check:, why: Unanswered, silent: [])
      Waiting(Entry(as_party: True, ..) as entry) ->
        party_unqueued(state, entry, offline: False, silent: [])
      Waiting(entry) -> left_queue(state, entry, player)
      Checked(check:, entry:) ->
        dropped(
          state:,
          check:,
          entry:,
          why: Withdrew(offline: False),
          silent: [],
        )
      Holding(came: Alone, ..) -> unmatched(state, player)
      Holding(came: WithParty, ..) | Holding(came: Added, ..) | Free -> #(
        state,
        [],
      )
    }
  })
}

/// The player is out of its party: what it holds with the party ends, and its match ends
/// with it.
pub fn parted(
  state state: State(id, card),
  player player: id,
) -> Done(id, card) {
  case place(state, player) {
    RoleChecked(check:) ->
      role_check_failed(state:, check:, why: Unanswered, silent: [])
    Waiting(Entry(as_party: True, ..) as entry) ->
      party_unqueued(state, entry, offline: False, silent: [])
    Checked(check:, entry: Entry(as_party: True, ..) as entry) ->
      dropped(state:, check:, entry:, why: Withdrew(offline: False), silent: [])
    Holding(came: WithParty, ..) | Holding(came: Added, ..) ->
      unmatched(state, player)
    Holding(came: Alone, ..) | Waiting(..) | Checked(..) | Free -> #(state, [])
  }
}

/// The player's connection is over: it leaves the role check, the queue and its ready check,
/// its party with it, and a match of one ends with it unless another connection has taken its
/// place.
pub fn gone(
  state state: State(id, card),
  player player: id,
  replaced replaced: Bool,
) -> Done(id, card) {
  case place(state, player) {
    RoleChecked(check:) ->
      role_check_failed(state:, check:, why: Unanswered, silent: [player])
    Waiting(Entry(as_party: True, ..) as entry) ->
      party_unqueued(state, entry, offline: !replaced, silent: [player])
    Waiting(entry) -> unqueued(state, entry.number)
    Checked(check:, entry:) ->
      dropped(
        state:,
        check:,
        entry:,
        why: Withdrew(offline: !replaced),
        silent: [player],
      )
    Holding(came: Alone, ..) if !replaced -> #(
      State(..state, matches: match_rule.removed(state.matches, player).0),
      [],
    )
    Holding(..) | Free -> #(state, [])
  }
}

/// The player entered the world: it is shown the match it is in, that it is finished, and what
/// is left of its wait to queue.
pub fn shown(
  state state: State(id, card),
  player player: id,
  now now: Now,
) -> Done(id, card) {
  use state <- then(match_shown(state, player))
  case penalty(state, player, now) {
    Some(left) -> #(state, [Tell(player, PenaltyLeft(left))])
    None -> #(state, [])
  }
}

fn match_shown(state: State(id, card), player: id) -> Done(id, card) {
  case match_rule.of(state.matches, player) {
    Ok(match) -> {
      let finished = case match.finished {
        True -> [Tell(player, MatchFinished)]
        False -> []
      }
      #(state, [Tell(player, MatchShown(match.map)), ..finished])
    }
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

// ---- where a player is ----

fn has_player(entry: Entry(id, card), player: id) -> Bool {
  list.any(entry.players, fn(held) { held.id == player })
}

fn entry_of(
  entries: List(Entry(id, card)),
  player: id,
) -> Result(Entry(id, card), Nil) {
  list.find(entries, has_player(_, player))
}

fn role_check_of(
  state: State(id, card),
  player: id,
) -> Result(RoleCheck(id, card), Nil) {
  list.find(state.role_checks, fn(check) {
    list.any(check.members, fn(member) { member.id == player })
  })
}

/// The ready check `player` is in, with its entry of it.
fn check_of(
  state: State(id, card),
  player: id,
) -> Result(#(Check(id, card), Entry(id, card)), Nil) {
  list.find_map(state.checks, fn(check) {
    entry_of(check.entries, player)
    |> result.map(fn(entry) { #(check, entry) })
  })
}

fn place(state: State(id, card), player: id) -> Place(id, card) {
  let queued = entry_of(state.queue, player)
  case queued, role_check_of(state, player) {
    Ok(entry), _ -> Waiting(entry)
    Error(Nil), Ok(check) -> RoleChecked(check)
    Error(Nil), Error(Nil) ->
      case check_of(state, player), holding(state, player) {
        Ok(#(check, entry)), _ -> Checked(check:, entry:)
        Error(Nil), Ok(place) -> place
        Error(Nil), Error(Nil) -> Free
      }
  }
}

/// The match the player is in, as its place.
fn holding(state: State(id, card), player: id) -> Result(Place(id, card), Nil) {
  use match <- result.try(match_rule.of(state.matches, player))
  use came <- result.map(match_rule.came(match:, player:))
  Holding(match:, came:)
}

fn everybody(entries: List(Entry(id, card))) -> List(Player(id, card)) {
  list.flat_map(entries, fn(entry) { entry.players })
}

fn size(entries: List(Entry(id, card))) -> Int {
  list.length(everybody(entries))
}

/// The notice to each of the players but the `silent`.
fn told(
  players: List(id),
  silent: List(id),
  notice: fn(id) -> Notice(id),
) -> List(Effect(id, card)) {
  players
  |> list.filter(fn(player) { !list.contains(silent, player) })
  |> list.map(fn(player) { Tell(player, notice(player)) })
}

fn ids(players: List(Player(id, card))) -> List(id) {
  list.map(players, fn(player) { player.id })
}

fn member_ids(members: List(Member(id, card))) -> List(id) {
  list.map(members, fn(member) { member.id })
}

/// The `maps` that every one of `others` holds too, in their order.
fn common(maps: List(Int), others: List(List(Int))) -> List(Int) {
  list.filter(maps, fn(map) { list.all(others, list.contains(_, map)) })
}

fn average_wait(state: State(id, card)) -> Int {
  case state.waits {
    [] -> state.settings.short_ms
    waits -> int.sum(waits) / list.length(waits)
  }
}

// ---- the role check ----

fn party_asked(
  state state: State(id, card),
  player player: id,
  party party: Option(Party(id, card)),
  maps maps: List(Int),
  random random: Bool,
  now now: Now,
) -> Done(id, card) {
  let refused = fn(why) { #(state, [Tell(player, Refused(why))]) }
  case party {
    Some(Party(leader:, members:)) if leader == player -> {
      let waits =
        list.filter_map(members, fn(member) {
          penalty(state, member.id, now)
          |> option.map(fn(left) { Tell(member.id, PenaltyLeft(left)) })
          |> option.to_result(Nil)
        })
      use <- bool.guard(
        waits != [],
        #(state, [Tell(player, Refused(Barred)), ..waits]),
      )
      use <- bool.lazy_guard(
        list.any(members, fn(member) { !member.online }),
        fn() { refused(MemberOffline) },
      )
      use <- bool.lazy_guard(
        list.any(members, fn(member) {
          held(state:, player: member.id) != Nowhere
        }),
        fn() { refused(MemberBusy) },
      )
      let #(state, number) = numbered(state)
      let check =
        RoleCheck(number:, members:, maps:, random:, answers: dict.new())
      let state =
        State(..state, role_checks: list.append(state.role_checks, [check]))
      let asked =
        list.map(members, fn(member) {
          Tell(
            member.id,
            AsksRoles(number:, maps:, random:, leads: member.id == leader),
          )
        })
      #(
        state,
        list.append(asked, [
          StartTimer(number:, after_ms: state.settings.role_ms),
        ]),
      )
    }
    Some(_) | None -> refused(NotLeader)
  }
}

fn role_answered(
  state state: State(id, card),
  player player: id,
  number number: Int,
  reply reply: Reply,
  now now: Now,
) -> Done(id, card) {
  let ignored = #(state, [
    Ignored("a role answer with no role check open for it"),
  ])
  case role_check_of(state, player) {
    Error(Nil) -> ignored
    Ok(check) -> {
      use <- bool.guard(
        check.number != number || dict.has_key(check.answers, player),
        ignored,
      )
      case reply {
        Declines ->
          role_check_failed(state:, check:, why: Unanswered, silent: [])
        Unfit -> role_check_failed(state:, check:, why: NoneFit, silent: [])
        Takes(roles:, maps:) -> {
          let answers = dict.insert(check.answers, player, Yes(roles:, maps:))
          let check = RoleCheck(..check, answers:)
          let others =
            member_ids(check.members)
            |> told([player], fn(_) { MemberRoles(member: player, roles:) })
          let role_checks =
            list.map(state.role_checks, fn(other) {
              case other.number == check.number {
                True -> check
                False -> other
              }
            })
          let state = State(..state, role_checks:)
          case dict.size(check.answers) == list.length(check.members) {
            False -> #(state, others)
            True -> {
              use state <- then(#(state, others))
              party_queued(state, check, now)
            }
          }
        }
      }
    }
  }
}

/// The role check is off, and every member but the `silent` told why.
fn role_check_failed(
  state state: State(id, card),
  check check: RoleCheck(id, card),
  why why: CheckFailure,
  silent silent: List(id),
) -> Done(id, card) {
  #(without_role_check(state, check), [
    CancelTimer(check.number),
    ..told(member_ids(check.members), silent, fn(_) { RoleCheckFailed(why) })
  ])
}

fn without_role_check(
  state: State(id, card),
  check: RoleCheck(id, card),
) -> State(id, card) {
  let role_checks =
    list.filter(state.role_checks, fn(other) { other.number != check.number })
  State(..state, role_checks:)
}

/// Every member said yes: the party is one entry of the queue, for the maps every one of
/// them may play.
fn party_queued(
  state: State(id, card),
  check: RoleCheck(id, card),
  now: Now,
) -> Done(id, card) {
  let answered = list.map(dict.values(check.answers), fn(yes) { yes.maps })
  let maps = common(check.maps, answered)
  use <- bool.lazy_guard(maps == [], fn() {
    role_check_failed(state:, check:, why: NoneFit, silent: [])
  })
  let players =
    list.filter_map(check.members, fn(member) {
      dict.get(check.answers, member.id)
      |> result.map(fn(yes) {
        Player(id: member.id, card: member.card, roles: yes.roles)
      })
    })
  let state = without_role_check(state, check)
  let #(state, number) = numbered(state)
  let entry =
    Entry(
      players:,
      maps:,
      as_party: True,
      number:,
      queued_at_ms: now.monotonic_ms,
      wait: number,
    )
  let #(state, effects) = added(state, entry, random: check.random)
  #(state, [CancelTimer(check.number), ..effects])
}

// ---- the queue ----

fn queued(
  state state: State(id, card),
  player player: id,
  card card: card,
  maps maps: List(Int),
  roles roles: Int,
  random random: Bool,
  now now: Now,
) -> Done(id, card) {
  let #(state, number) = numbered(state)
  let entry =
    Entry(
      players: [Player(id: player, card:, roles:)],
      maps:,
      as_party: False,
      number:,
      queued_at_ms: now.monotonic_ms,
      wait: number,
    )
  added(state, entry, random:)
}

/// The new entry in the queue, told of it, and the teams it completes.
fn added(
  state: State(id, card),
  entry: Entry(id, card),
  random random: Bool,
) -> Done(id, card) {
  let average_wait_ms = average_wait(state)
  let state = State(..state, queue: list.append(state.queue, [entry]))
  let told =
    list.map(entry.players, fn(player) {
      Tell(
        player.id,
        Queued(
          maps: entry.maps,
          roles: player.roles,
          random:,
          as_party: entry.as_party,
          average_wait_ms:,
        ),
      )
    })
  matching(
    state,
    list.append(told, [
      StartTimer(number: entry.wait, after_ms: state.settings.short_ms),
    ]),
    entry.maps,
  )
}

/// The entry numbered `number` out of the queue, with its wait's timer.
fn unqueued(state: State(id, card), number: Int) -> Done(id, card) {
  let #(out, queue) =
    list.partition(state.queue, fn(entry) { entry.number == number })
  #(
    State(..state, queue:),
    list.map(out, fn(entry) { CancelTimer(entry.wait) }),
  )
}

/// The player alone out of the queue, told that it left.
fn left_queue(
  state: State(id, card),
  entry: Entry(id, card),
  player: id,
) -> Done(id, card) {
  let #(state, effects) = unqueued(state, entry.number)
  #(state, list.append(effects, [Tell(player, LeftQueue)]))
}

/// The party's entry out of the queue, each of its players but the `silent` told.
fn party_unqueued(
  state: State(id, card),
  entry: Entry(id, card),
  offline offline: Bool,
  silent silent: List(id),
) -> Done(id, card) {
  let #(state, effects) = unqueued(state, entry.number)
  let told =
    told(ids(entry.players), silent, fn(_) { PartyLeftQueue(offline:) })
  #(state, list.append(effects, told))
}

/// A leave of the queue, or of the role check or ready check: a party's is its leader's
/// alone.
fn queue_left(
  state state: State(id, card),
  player player: id,
  party party: Option(Party(id, card)),
  place place: Place(id, card),
) -> Done(id, card) {
  let by_leader = fn(leave: fn() -> Done(id, card)) {
    case party {
      Some(Party(leader:, ..)) if leader == player -> leave()
      Some(_) | None -> #(state, [
        Ignored("a member's leave of its party's queue"),
      ])
    }
  }
  case place {
    RoleChecked(check:) ->
      by_leader(fn() {
        role_check_failed(state:, check:, why: Unanswered, silent: [])
      })
    Waiting(Entry(as_party: True, ..) as entry) ->
      by_leader(fn() {
        party_unqueued(state, entry, offline: False, silent: [])
      })
    Waiting(entry) -> left_queue(state, entry, player)
    Checked(check:, entry: Entry(as_party: True, ..) as entry) ->
      by_leader(fn() {
        dropped(
          state:,
          check:,
          entry:,
          why: Withdrew(offline: False),
          silent: [],
        )
      })
    Checked(check:, entry:) ->
      dropped(state:, check:, entry:, why: Withdrew(offline: False), silent: [])
    Free | Holding(..) -> #(state, [Ignored("a leave of a queue it is not in")])
  }
}

/// The player is out of its match, and the vote that runs in it is cancelled first.
fn unmatched(state: State(id, card), player: id) -> Done(id, card) {
  let #(matches, vote) = match_rule.removed(state.matches, player)
  #(
    State(..state, matches:),
    list.append(vote_cancelled(vote), [Tell(player, MatchLeft)]),
  )
}

// ---- the votes of a match ----

fn kick_asked(
  state state: State(id, card),
  player player: id,
  target target: id,
  now now: Now,
) -> Done(id, card) {
  let #(state, number) = numbered(state)
  case
    match_rule.start_kick(
      matches: state.matches,
      starter: player,
      target:,
      number:,
      now_ms: now.monotonic_ms,
    )
  {
    Error(why) -> #(state, [Tell(player, Voting(KickRefused(why:)))])
    Ok(#(matches, vote)) ->
      vote_opened(
        State(..state, matches:),
        vote,
        KickStarted(starter: player, target:),
      )
  }
}

/// A vote of those connected, which a starter alone among them passes as it starts.
fn disband_asked(
  state state: State(id, card),
  player player: id,
  online online: fn(id) -> Bool,
  now now: Now,
) -> Done(id, card) {
  let #(state, number) = numbered(state)
  case
    match_rule.start_disband(
      matches: state.matches,
      starter: player,
      connected: online,
      number:,
      now_ms: now.monotonic_ms,
    )
  {
    Error(why) -> #(state, [Tell(player, Voting(DisbandRefused(why:)))])
    Ok(#(matches, vote)) ->
      case match_rule.tallied(matches:, player:, now_ms: now.monotonic_ms) {
        #(matches, match_rule.Passed(..)) ->
          disbanded(State(..state, matches:), player)
        #(_, match_rule.Open) | #(_, match_rule.Failed(..)) ->
          vote_opened(State(..state, matches:), vote, DisbandStarted)
      }
  }
}

/// Each voter is asked, and the vote's time begins.
fn vote_opened(
  state: State(id, card),
  vote: match_rule.Vote(id),
  news: VoteNews(id),
) -> Done(id, card) {
  #(
    state,
    list.append(told(vote.voters, [], fn(_) { Voting(news) }), [
      StartTimer(number: vote.number, after_ms: match_rule.vote_ms),
    ]),
  )
}

fn cast_taken(
  state: State(id, card),
  player: id,
  ballot: match_rule.Ballot(id),
  online: fn(id) -> Bool,
  now: Now,
) -> Done(id, card) {
  case match_rule.cast(matches: state.matches, player:, ballot:) {
    Error(match_rule.StartersOwn) -> #(state, [])
    Error(match_rule.NoSuchVote) -> #(state, [
      Ignored("an answer to no vote of the player's"),
    ])
    Ok(matches) -> {
      let #(matches, tally) =
        match_rule.tallied(matches:, player:, now_ms: now.monotonic_ms)
      let state = State(..state, matches:)
      case tally {
        match_rule.Open -> #(state, [])
        match_rule.Failed(vote:) -> #(state, [
          CancelTimer(vote.number),
          ..vote_failed(vote)
        ])
        match_rule.Passed(vote:) -> {
          use state <- then(#(state, [CancelTimer(vote.number)]))
          case vote.kind {
            match_rule.Kick(target:) ->
              voted_out(state, vote, target, online, now)
            match_rule.Disband -> disbanded(state, player)
          }
        }
      }
    }
  }
}

fn vote_failed(vote: match_rule.Vote(id)) -> List(Effect(id, card)) {
  let news = case vote.kind {
    match_rule.Kick(..) -> KickFailed
    match_rule.Disband -> DisbandFailed
  }
  told(vote.voters, [], fn(_) { Voting(news) })
}

/// The vote a change of its match ends, if one ran: a vote to kick is cancelled, one to
/// disband fails.
fn vote_cancelled(vote: Option(match_rule.Vote(id))) -> List(Effect(id, card)) {
  case vote {
    None -> []
    Some(vote) -> {
      let news = case vote.kind {
        match_rule.Kick(..) -> KickCancelled
        match_rule.Disband -> DisbandFailed
      }
      [
        CancelTimer(vote.number),
        ..told(vote.voters, [], fn(_) { Voting(news) })
      ]
    }
  }
}

/// A passed vote to kick: the target is moved out and taken out of the party, which ends its
/// match, and then told what it waits.
fn voted_out(
  state: State(id, card),
  vote: match_rule.Vote(id),
  target: id,
  online: fn(id) -> Bool,
  now: Now,
) -> Done(id, card) {
  let news = told(vote.voters, [], fn(_) { Voting(KickPassed) })
  // Judged while the target is still of the match, and said after it is out.
  let #(state, waits) = quits(state:, player: target, online:, now:)
  #(
    state,
    list.flatten([
      news,
      [
        Tell(target, Voting(PutOut)),
        Removes(player: target, reason: group_remove_reason.VoteKicked),
      ],
      waits,
    ]),
  )
}

/// A passed vote to disband ends the match of `player` for everyone. In three passes, so that
/// no player is taken out of a party before it was moved out: every player is moved out, those
/// the finder added leave the party, and every player is told its match is over.
fn disbanded(state: State(id, card), player: id) -> Done(id, card) {
  case match_rule.of(state.matches, player) {
    Error(Nil) -> #(state, [])
    Ok(match) -> {
      let players = match_rule.players(match)
      let added =
        list.filter_map(match.players, fn(held) {
          case held.1 {
            Added -> Ok(Removes(held.0, group_remove_reason.Disband))
            Alone | WithParty -> Error(Nil)
          }
        })
      #(
        State(..state, matches: match_rule.ended(state.matches, match)),
        list.flatten([
          told(players, [], fn(_) { Voting(PutOut) }),
          added,
          told(players, [], fn(_) { MatchLeft }),
        ]),
      )
    }
  }
}

/// The dungeon's event of the player's match ended.
fn marked_finished(state: State(id, card), player: id) -> Done(id, card) {
  case match_rule.finished(state.matches, player) {
    Error(Nil) -> #(state, [])
    Ok(#(matches, match, vote)) -> #(
      State(..state, matches:),
      list.append(
        vote_cancelled(vote),
        told(match_rule.players(match), [], fn(_) { MatchFinished }),
      ),
    )
  }
}

// ---- the ready check ----

/// The entry is out of its ready check because of one of its players.
fn dropped(
  state state: State(id, card),
  check check: Check(id, card),
  entry entry: Entry(id, card),
  why why: Dropped,
  silent silent: List(id),
) -> Done(id, card) {
  cancelled(
    state:,
    check:,
    out: [entry],
    told: told(ids(entry.players), silent, fn(_) { DroppedFromCheck(why) }),
  )
}

/// The ready window ran out: every entry with a player who did not accept is out.
fn unanswered(
  state: State(id, card),
  check: Check(id, card),
) -> Done(id, card) {
  let out =
    list.filter(check.entries, fn(entry) {
      list.any(entry.players, fn(player) {
        !list.contains(check.accepted, player.id)
      })
    })
  let told = told(ids(everybody(out)), [], fn(_) { DroppedFromCheck(Declined) })
  cancelled(state:, check:, out:, told:)
}

/// The check is off: the entries of `out` leave the finder and the rest are back in their
/// places in the queue, each with a new wait.
fn cancelled(
  state state: State(id, card),
  check check: Check(id, card),
  out out: List(Entry(id, card)),
  told told_out: List(Effect(id, card)),
) -> Done(id, card) {
  let #(state, rest) =
    check.entries
    |> without_entries(out)
    |> list.map_fold(state, fn(state, entry) {
      let #(state, wait) = numbered(state)
      #(state, Entry(..entry, wait:))
    })
  let queue =
    list.append(state.queue, rest)
    |> list.sort(fn(a, b) { int.compare(a.number, b.number) })
  let checks =
    list.filter(state.checks, fn(other) { other.number != check.number })
  matching(
    State(..state, queue:, checks:),
    list.flatten([
      told_out,
      told(ids(everybody(rest)), [], fn(_) { CheckCancelled }),
      [CancelTimer(check.number)],
      list.map(rest, fn(entry) {
        StartTimer(number: entry.wait, after_ms: state.settings.short_ms)
      }),
    ]),
    list.flat_map(rest, fn(entry) { entry.maps }),
  )
}

fn accepted(
  state: State(id, card),
  check: Check(id, card),
  player: id,
  now: Now,
) -> Done(id, card) {
  use <- bool.guard(
    list.contains(check.accepted, player),
    #(state, [
      Ignored("a second accept of one ready check"),
    ]),
  )
  let check = Check(..check, accepted: [player, ..check.accepted])
  let told = told(ids(everybody(check.entries)), [], fn(_) { MemberAccepted })
  let checks =
    list.map(state.checks, fn(other) {
      case other.number == check.number {
        True -> check
        False -> other
      }
    })
  let state = State(..state, checks:)
  case list.length(check.accepted) == size(check.entries) {
    False -> #(state, told)
    True -> started(state, check, told, now)
  }
}

/// Every player of the check accepted: it is a match, of one party when there are two or
/// more. The largest party that queued is kept, on a tie the earlier queued.
fn started(
  state: State(id, card),
  check: Check(id, card),
  told: List(Effect(id, card)),
  now: Now,
) -> Done(id, card) {
  let players = everybody(check.entries)
  let alone = list.length(players) == 1
  let kept =
    check.entries
    |> list.filter(fn(entry) { entry.as_party })
    |> list.max(fn(a, b) {
      int.compare(size([a]), size([b]))
      |> order.break_tie(int.compare(b.number, a.number))
    })
    |> result.map(fn(entry) { entry.players })
    |> result.unwrap([])
  let others =
    list.filter(players, fn(player) { !list.contains(ids(kept), player.id) })
  let map = picked(shared(check.entries), now)
  let reset_since = case alone || kept != [] {
    True -> Some(step.unix_milliseconds(now:))
    False -> None
  }
  let matched =
    list.map(players, fn(player) {
      let came = case alone, list.contains(ids(kept), player.id) {
        True, _ -> Alone
        False, True -> WithParty
        False, False -> Added
      }
      #(player.id, came)
    })
  let matches =
    match_rule.started(
      matches: state.matches,
      number: check.number,
      map:,
      players: matched,
    )
  let checks =
    list.filter(state.checks, fn(other) { other.number != check.number })
  let cards = fn(players: List(Player(id, card))) {
    list.map(players, fn(player) { player.card })
  }
  let party = case alone, others {
    True, _ | False, [] -> []
    False, _ -> [Form(party: cards(kept), others: cards(others))]
  }
  // A match of one entry says nothing about how long a team takes.
  let waits = case check.entries {
    [_] | [] -> state.waits
    _ -> {
      let waits =
        list.append(
          state.waits,
          list.map(check.entries, fn(entry) {
            now.monotonic_ms - entry.queued_at_ms
          }),
        )
      list.drop(waits, list.length(waits) - wait_samples)
    }
  }
  #(
    State(..state, matches:, checks:, waits:),
    list.flatten([
      told,
      [CancelTimer(check.number)],
      party,
      list.map(players, fn(player) {
        Tell(player.id, MatchStarted(map, reset_since:))
      }),
    ]),
  )
}

// ---- the teams ----

/// The one of `maps` the time picks: the groups service's rule holds no random seed, and
/// this is a guess.
fn picked(maps: List(Int), now: Now) -> Int {
  let at =
    int.modulo(now.monotonic_ms, list.length(maps))
    |> result.unwrap(0)
  // A check has a map: its entries were gathered for one.
  list.drop(maps, at) |> list.first |> result.unwrap(0)
}

/// The maps every one of the entries names.
fn shared(entries: List(Entry(id, card))) -> List(Int) {
  case entries {
    [] -> []
    [first, ..rest] ->
      common(first.maps, list.map(rest, fn(entry) { entry.maps }))
  }
}

/// `start` and each of `entries`, in order, that fits the team whole with `fits`.
fn gathered(
  state: State(id, card),
  start: List(Entry(id, card)),
  entries: List(Entry(id, card)),
  fits: fn(List(Entry(id, card))) -> Bool,
) -> List(Entry(id, card)) {
  list.fold(entries, start, fn(kept, entry) {
    let more = list.append(kept, [entry])
    case size(more) <= state.settings.team_size && fits(more) {
      True -> more
      False -> kept
    }
  })
}

/// Every full team one of `maps` can make now is taken into a ready check.
fn matching(
  state: State(id, card),
  effects: List(Effect(id, card)),
  maps: List(Int),
) -> Done(id, card) {
  let team =
    state.queue
    |> list.flat_map(fn(entry) { entry.maps })
    |> list.unique
    |> list.filter(list.contains(maps, _))
    |> list.find_map(full_team(state, _))
  case team {
    Error(Nil) -> #(state, effects)
    Ok(entries) -> {
      let #(state, taken) = found(state, entries, fired: None)
      matching(state, list.append(effects, taken), maps)
    }
  }
}

/// A full team of those queued for the map: a party that fills it, or else the entries, in the
/// order queued, that fit while each player can still take a role of its own. That finds a
/// full team of players alone whenever the queue holds one. A party can be passed over, and its
/// wait ends that.
fn full_team(
  state: State(id, card),
  map: Int,
) -> Result(List(Entry(id, card)), Nil) {
  let team_size = state.settings.team_size
  let entries =
    list.filter(state.queue, fn(entry) { list.contains(entry.maps, map) })
  case list.find(entries, fn(entry) { size([entry]) >= team_size }) {
    Ok(entry) -> Ok([entry])
    Error(Nil) -> {
      let slots = [
        tank,
        healer,
        ..list.repeat(damage, int.max(team_size - 2, 0))
      ]
      let kept =
        gathered(state, [], entries, fn(more) {
          seated(list.map(everybody(more), fn(player) { player.roles }), slots)
        })
      case size(kept) == team_size {
        True -> Ok(kept)
        False -> Error(Nil)
      }
    }
  }
}

/// The wait of `entry` is over: it starts a team with those who fit, for the map that gives
/// the most players.
fn short_team(
  state: State(id, card),
  entry: Entry(id, card),
) -> Done(id, card) {
  let others =
    list.filter(state.queue, fn(other) { other.number != entry.number })
  let team =
    list.fold(entry.maps, [entry], fn(best, map) {
      let queued =
        list.filter(others, fn(other) { list.contains(other.maps, map) })
      let team = gathered(state, [entry], queued, fn(_) { True })
      case size(team) > size(best) {
        True -> team
        False -> best
      }
    })
  found(state, team, fired: Some(entry.wait))
}

/// `entries` less those of `taken`, told apart by their numbers.
fn without_entries(
  entries: List(Entry(id, card)),
  taken: List(Entry(id, card)),
) -> List(Entry(id, card)) {
  list.filter(entries, fn(entry) {
    !list.any(taken, fn(other) { other.number == entry.number })
  })
}

/// The entries out of the queue and into a ready check; `fired` is the wait that just ran
/// out.
fn found(
  state: State(id, card),
  entries: List(Entry(id, card)),
  fired fired: Option(Int),
) -> Done(id, card) {
  let queue = without_entries(state.queue, entries)
  let #(state, number) = numbered(State(..state, queue:))
  let check = Check(number:, entries:, accepted: [])
  let state = State(..state, checks: list.append(state.checks, [check]))
  let players = everybody(entries)
  let found = MatchFound(players: list.length(players))
  let waits =
    entries
    |> list.filter(fn(entry) { fired != Some(entry.wait) })
    |> list.map(fn(entry) { CancelTimer(entry.wait) })
  #(
    state,
    list.flatten([
      waits,
      list.map(players, fn(player) { Tell(player.id, found) }),
      [StartTimer(number:, after_ms: state.settings.ready_ms)],
    ]),
  )
}

/// Whether each player of `roles` can take a role of its own among `slots`.
fn seated(roles: List(Int), slots: List(Int)) -> Bool {
  case roles {
    [] -> True
    [first, ..rest] ->
      list.any(list.unique(slots), fn(slot) {
        int.bitwise_and(first, slot) != 0 && seated(rest, without(slots, slot))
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
