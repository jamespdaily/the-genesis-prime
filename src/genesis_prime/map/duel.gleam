//// The duels of one map, as a pure rule. The map owns them: it holds both players' places,
//// lives and departures. A duel here is a challenge that waits for its answer.
////
//// ```
//// Asked ────▶ refused: the asker is told why
////             else: both are told, and whoever sees both; the challenge ends in 30 s
//// Declined (the player asked, naming the challenger) ──▶ ended: declined
//// Moved into a Sanctuary ──▶ ended: the player asked declines, the challenger cancels
//// Died, Left, Due ─────────▶ ended: cancelled
//// ```
////
//// - **One at a time:** a player is in at most one challenge, so it ends once.
//// - **The reasons** of a refusal are the client's (`enum.DuelFailure`); the first that holds
////   is told, in the order `judged` asks them.
//// - **Only the player asked** holds a challenge it can decline (`0x140701180`). The client's
////   no has no body, so the unit names the challenger it last sent its client: a no that the
////   unit took before the next question changes nothing, and a later one answers that question.
//// - **The end** is message 0x894 to the two alone, since its reason 5 clears the duel of
////   every client that receives it (`opcode.0x894`).
//// - **A challenge lasts 30 s and reaches 40 m,** height left out. The client holds neither,
////   so both are marked guesses.

import genesis_prime/data/gap
import genesis_prime/data/message/duel_end_reason.{
  type DuelEndReason, Cancelled, Declined as DeclinedReason,
}
import genesis_prime/data/message/duel_failure.{
  type DuelFailure, Dead, InCombat, InvalidTarget, NotAllowedHere,
  NotAllowedWhereTargetIs, OtherFaction, RequestPending, TargetDead,
  TargetInCombat, TargetRequestPending, TooFar,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message.{
  type DuelNews, DuelChallenged, DuelEnded, DuelFailed,
}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/result

/// How long a challenge waits for its answer: a marked guess.
const request_ms = 30_000

/// How far a challenge reaches on the ground: a marked guess.
const range = 40.0

/// What the rule reads of one player in the map.
pub type Duellist {
  Duellist(
    address: UnitAddress,
    unit_id: Int,
    faction_id: Int,
    place: Place,
    alive: Bool,
    /// Its client has sent its first 0xF2, so it has a unit of its own.
    loaded: Bool,
    /// The zone it is in is a Sanctuary, which allows no duel.
    sanctuary: Bool,
  )
}

/// What happens to the duels.
pub type Input {
  /// `challenger` asks `target`, `None` when its target is no player of the map.
  Asked(
    challenger: Duellist,
    target: Option(Duellist),
    in_combat: Bool,
    target_in_combat: Bool,
  )
  /// The player of `from` accepts the challenge of the unit `challenger_unit_id`: the
  /// countdown lasts `countdown_ms`.
  Accepted(from: UnitAddress, challenger_unit_id: Int, countdown_ms: Int)
  /// The player of `from` declines the challenge of the unit `challenger_unit_id`.
  Declined(from: UnitAddress, challenger_unit_id: Int)
  /// The player of `from` gives up.
  Forfeited(from: UnitAddress)
  Moved(player: Duellist)
  Died(player: UnitAddress)
  Left(player: UnitAddress)
  /// The time of the earliest deadline has come.
  Due
}

/// What the map does.
pub type Effect {
  Tell(to: UnitAddress, news: DuelNews)
  /// Told to both and to every other player that sees both.
  Announce(first: UnitAddress, second: UnitAddress, news: DuelNews)
  /// An answer that fits no challenge made to `from`.
  NoChallenge(from: UnitAddress)
  /// A player that gives up is in no duel that has started.
  NoDuel(from: UnitAddress)
}

/// The challenges that wait, each held under both its players' addresses.
pub opaque type Duels {
  Duels(of: Dict(UnitAddress, Request))
}

type Request {
  Request(challenger: Side, opponent: Side, until_ms: Int)
}

type Side {
  Side(address: UnitAddress, unit_id: Int)
}

/// No duel.
pub fn new() -> Duels {
  Duels(of: dict.new())
}

/// Whether the player is in a challenge: only such a player's moves and end matter.
pub fn holds(duels duels: Duels, player player: UnitAddress) -> Bool {
  dict.has_key(duels.of, player)
}

/// The time the earliest challenge ends, or `None` with none.
pub fn next_deadline(duels duels: Duels) -> Option(Int) {
  dict.values(duels.of)
  |> list.map(fn(request) { request.until_ms })
  |> list.reduce(int.min)
  |> option.from_result
}

/// How long the countdown of a duel lasts.
pub fn countdown_ms(tables _tables: table_store.Tables) -> Int {
  0
}

/// The duels after `input` at `now_ms`, and what the map does.
pub fn step(
  duels duels: Duels,
  input input: Input,
  now_ms now_ms: Int,
) -> #(Duels, List(Effect)) {
  case input {
    Asked(challenger:, target:, in_combat:, target_in_combat:) ->
      case judged(duels:, challenger:, target:, in_combat:, target_in_combat:) {
        Ok(opponent) -> made(duels:, challenger:, opponent:, now_ms:)
        Error(reason) -> #(duels, [
          Tell(to: challenger.address, news: DuelFailed(reason:)),
        ])
      }
    Accepted(..) | Forfeited(..) -> #(duels, [])
    Declined(from:, challenger_unit_id:) ->
      case dict.get(duels.of, from) {
        Ok(request)
          if request.opponent.address == from
          && request.challenger.unit_id == challenger_unit_id
        -> ended(duels:, request:, reason: DeclinedReason)
        Ok(_) | Error(Nil) -> #(duels, [NoChallenge(from:)])
      }
    Moved(player:) ->
      case dict.get(duels.of, player.address), player.sanctuary {
        Ok(request), True ->
          ended(
            duels:,
            request:,
            reason: case request.opponent.address == player.address {
              True -> DeclinedReason
              False -> Cancelled
            },
          )
        Ok(_), False | Error(Nil), _ -> #(duels, [])
      }
    Died(player:) | Left(player:) ->
      case dict.get(duels.of, player) {
        Ok(request) -> ended(duels:, request:, reason: Cancelled)
        Error(Nil) -> #(duels, [])
      }
    Due ->
      unit_address.sorted_entries(duels.of)
      |> list.filter(fn(entry) {
        entry.0 == { entry.1 }.challenger.address
        && { entry.1 }.until_ms <= now_ms
      })
      |> list.fold(#(duels, []), fn(taken, entry) {
        let #(duels, effects) = taken
        let #(duels, more) = ended(duels:, request: entry.1, reason: Cancelled)
        #(duels, list.append(effects, more))
      })
  }
}

/// The player `target` names when the challenge can be made, or the first reason it cannot.
fn judged(
  duels duels: Duels,
  challenger challenger: Duellist,
  target target: Option(Duellist),
  in_combat in_combat: Bool,
  target_in_combat target_in_combat: Bool,
) -> Result(Duellist, DuelFailure) {
  use <- bool.guard(when: !challenger.alive, return: Error(Dead))
  use opponent <- result.try(option.to_result(target, InvalidTarget))
  use <- bool.guard(
    when: opponent.address == challenger.address || !opponent.loaded,
    return: Error(InvalidTarget),
  )
  use <- bool.guard(
    when: holds(duels:, player: challenger.address),
    return: Error(RequestPending),
  )
  use <- bool.guard(
    when: holds(duels:, player: opponent.address),
    return: Error(TargetRequestPending),
  )
  use <- bool.guard(when: !opponent.alive, return: Error(TargetDead))
  use <- bool.guard(when: challenger.sanctuary, return: Error(NotAllowedHere))
  use <- bool.guard(
    when: opponent.sanctuary,
    return: Error(NotAllowedWhereTargetIs),
  )
  use <- bool.guard(
    when: challenger.faction_id != opponent.faction_id,
    return: Error(OtherFaction),
  )
  use <- bool.guard(when: in_combat, return: Error(InCombat))
  use <- bool.guard(when: target_in_combat, return: Error(TargetInCombat))
  use <- bool.guard(
    when: start_place.squared_ground_distance(
      first: challenger.place,
      second: opponent.place,
    )
      >. range *. range,
    return: Error(TooFar),
  )
  Ok(opponent)
}

fn made(
  duels duels: Duels,
  challenger challenger: Duellist,
  opponent opponent: Duellist,
  now_ms now_ms: Int,
) -> #(Duels, List(Effect)) {
  let request =
    Request(
      challenger: Side(challenger.address, challenger.unit_id),
      opponent: Side(opponent.address, opponent.unit_id),
      until_ms: now_ms + request_ms,
    )
  let of =
    duels.of
    |> dict.insert(challenger.address, request)
    |> dict.insert(opponent.address, request)
  #(Duels(of:), [
    Announce(
      first: challenger.address,
      second: opponent.address,
      news: DuelChallenged(
        challenger_unit_id: challenger.unit_id,
        opponent_unit_id: opponent.unit_id,
      ),
    ),
  ])
}

/// The challenge is over, the challenger named as its winner, and the two are told.
fn ended(
  duels duels: Duels,
  request request: Request,
  reason reason: DuelEndReason,
) -> #(Duels, List(Effect)) {
  let Request(challenger:, opponent:, ..) = request
  let news =
    DuelEnded(
      winner_unit_id: challenger.unit_id,
      loser_unit_id: opponent.unit_id,
      reason:,
    )
  #(Duels(of: dict.drop(duels.of, [challenger.address, opponent.address])), [
    Tell(to: challenger.address, news:),
    Tell(to: opponent.address, news:),
  ])
}

/// What the duels do not do.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Duels",
      missing: "An accept of a challenge (0xE8) is logged as unhandled, so no duel is fought: the challenge runs out after 30 s. So the client's reasons 5 and 6, a player who duels already, are never sent.",
    ),
    gap.Entry(
      area: "Duels",
      missing: "The map's zone is that of a player's last move or zone change, and the first terrain report of a stay brings it no place, so a challenge right after an arrival reads the Sanctuary rule of the zone the player joined at.",
    ),
    gap.Entry(
      area: "Duels",
      missing: "The client's no (0xE9) names no challenge, so a no sent before the client read that its challenge had ended declines the next challenge, if one reached the unit in between.",
    ),
    gap.Entry(
      area: "Duels",
      missing: "A player cannot ignore duel requests (0x170), so the reasons 11 and 15 are never sent, and reason 18, a cross-faction group, is not sent.",
    ),
    gap.Entry(
      area: "Duels",
      missing: "The reason 7, that a player cannot duel at the moment, and the reason 10, another phase, are never sent.",
    ),
  ]
}
