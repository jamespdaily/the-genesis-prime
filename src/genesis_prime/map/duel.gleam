//// The duels of one map, as a pure rule. The map owns them: it holds both players' places,
//// lives and departures. A duel is a challenge that waits for its answer, its countdown, or
//// the duel that has started.
////
//// ```
//// Asked ────▶ refused: the asker is told why
////             else: both are told, and whoever sees both; the challenge ends in 30 s
////
//// Waiting ──Accepted──▶ Countdown ──Due (5 s)──▶ Active ──▶ ended, once
////                       both told (0x893)        both told (0x895)
////                       the flag stands                      the flag goes
////
//// Active: beyond the circle ──▶ warned (0x114) ──back──▶ the warning goes (0xC1)
////                                             └─Due (10 s)──▶ ended
//// ```
////
//// | What ends it | Waiting | Countdown | Active |
//// |---|---|---|---|
//// | `Declined`, by the player asked | declined | nothing | nothing |
//// | `Forfeited` | nothing | nothing | forfeit (2) |
//// | `Yielded`, by a player a blow of its opponent left at 1 health | nothing | nothing | defeated (0) |
//// | `Died`, `Left` | cancelled | cancelled | forfeit by leaving (3) |
//// | the player asked `Moved` into a Sanctuary | declined | cancelled | forfeit by leaving |
//// | the challenger `Moved` into a Sanctuary | cancelled | cancelled | forfeit by leaving |
//// | `Due` | cancelled | it starts | who stayed outside the circle loses (1) |
////
//// - **One at a time:** a player is in at most one duel, so it ends once.
//// - **The reasons** of a refusal are the client's (`enum.DuelFailure`); the first that holds
////   is told, in the order `judged` asks them. A countdown counts as a duel there. A target
////   that ignores the asker (11) or ignores duel requests (15) comes after the range,
////   bezgelor's order; a group of both factions (18), after the faction, a server choice.
//// - **The terms** of a player (`message.DuelTerms`) are the ones its character last told the
////   map. Only an ask reads them, so a change leaves an open request as it is.
//// - **Only the player asked** holds a challenge it can answer (`0x140701150`,
////   `0x140701180`). The client's yes and no have no body, so the unit names the challenger
////   it last sent its client: an answer that the unit took before the next question changes
////   nothing, and a later one answers that question (genesis_prime/unit/player/duel).
//// - **A give-up** counts only after the start, as the client sends it only then
////   (`0x1407011b0`).
//// - **Who hears an end:** reasons 4 and 5 go to the two alone, since reason 5 clears the duel
////   of every client that receives it and no other client prints a line for 4
////   (`opcode.0x894`). Every other reason goes also to whoever sees both, whose client prints
////   a line with both names.
//// - **Which of 2 and 3** an end is told as is a guess: the client takes any reason but 0, 4
////   and 5 as a forfeit (`0x1403de240`), and the split is bezgelor's.
//// - **A challenge lasts 30 s and reaches 40 m,** height left out. The client holds neither,
////   so both are marked guesses.
//// - **The circle** is 50 m round the middle of the two as they are at the accept, height
////   left out, from the start on: a marked guess. Who is beyond it, at the start or by a
////   move, has GameFormula 953's time to come back (`opcode.0x114`, `opcode.0xc1`), and the
////   first whose time passes loses. That this end is told as 1 is bezgelor's.
//// - **The flag** stands at that middle from the accept to the end: Creature2 47128 for the
////   Exile and 47130 for the Dominion, by the challenger's faction, bezgelor's choice.

import genesis_prime/data/gap
import genesis_prime/data/message/duel_end_reason.{
  type DuelEndReason, Cancelled, Declined as DeclinedReason, Defeated, Forfeit,
  ForfeitByLeaving, LeftArea, Other,
}
import genesis_prime/data/message/duel_failure.{
  type DuelFailure, AlreadyDueling, CrossFactionGroup, Dead, IgnoredByTarget,
  InCombat, InvalidTarget, NotAllowedHere, NotAllowedWhereTargetIs, OtherFaction,
  RequestPending, TargetAlreadyDueling, TargetDead, TargetInCombat,
  TargetRequestPending, TargetTakesNoRequests, TooFar,
}
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{type Creature2Id, Creature2Id}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/map/message.{
  type DuelNews, type DuelTerms, DuelChallenged, DuelCountsDown, DuelEnded,
  DuelFailed, DuelLeftArea, DuelStarted, DuelTerms, DuelWarningCancelled,
}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/unit/player_faction.{Dominion, Exile}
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

/// The GameFormula row whose `dataint0` is the countdown's length in milliseconds, which the
/// client counts down itself (`0x1403ed371`).
const countdown_formula = 896

/// The GameFormula row whose `dataint0` is the time in milliseconds a player who left the
/// circle has to come back, which the client counts down itself (`opcode.0x114`).
const left_area_formula = 953

/// How far the circle of a duel reaches from its middle on the ground: a marked guess.
const circle_radius = 50.0

/// The Creature2 rows of the duel flags.
const exile_flag = Creature2Id(47_128)

const dominion_flag = Creature2Id(47_130)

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
    character_id: Int,
    /// What it takes of duel requests, as its character last told the map.
    terms: DuelTerms,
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
  /// countdown lasts `countdown_ms`, and a player who leaves the circle of the duel has
  /// `left_area_ms` to come back.
  Accepted(
    from: UnitAddress,
    challenger_unit_id: Int,
    countdown_ms: Int,
    left_area_ms: Int,
  )
  /// The player of `from` declines the challenge of the unit `challenger_unit_id`.
  Declined(from: UnitAddress, challenger_unit_id: Int)
  /// The player of `from` gives up.
  Forfeited(from: UnitAddress)
  Moved(player: Duellist)
  Died(player: UnitAddress)
  Left(player: UnitAddress)
  /// The player of `player` was brought to its least health by its opponent's blow.
  Yielded(player: UnitAddress)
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
  /// The flag of the duel `of` its challenger stands at `place`, as the Creature2
  /// `creature_id`.
  StandFlag(of: UnitAddress, creature_id: Creature2Id, place: Place)
  /// The flag of the duel `of` its challenger is taken away.
  TakeFlag(of: UnitAddress)
}

/// The duels, each held under both its players' addresses.
pub opaque type Duels {
  Duels(of: Dict(UnitAddress, Duel))
}

type Duel {
  Duel(challenger: Side, opponent: Side, stage: Stage)
}

type Stage {
  /// The challenge waits for its answer.
  Waiting(until_ms: Int)
  /// It was accepted and starts at `until_ms`, in the circle it will have.
  Countdown(until_ms: Int, circle: Circle)
  Active(circle: Circle)
}

/// The circle of an accepted duel: its middle, the time a player beyond it has to come back,
/// and for each who is beyond it, when that time is over.
type Circle {
  Circle(centre: Place, left_area_ms: Int, outside: Dict(UnitAddress, Int))
}

/// One of the two, with the place it was last at before the start.
type Side {
  Side(address: UnitAddress, unit_id: Int, faction_id: Int, place: Place)
}

/// The terms of a player whose character told the map none: it refuses nobody.
pub fn open_terms() -> DuelTerms {
  DuelTerms(ignores_all: False, ignored: dict.new(), cross_faction_group: False)
}

/// No duel.
pub fn new() -> Duels {
  Duels(of: dict.new())
}

/// Whether the player is in a duel or a challenge: only such a player's moves and end matter.
pub fn holds(duels duels: Duels, player player: UnitAddress) -> Bool {
  dict.has_key(duels.of, player)
}

/// Whether the two are in one duel that has started, so a blow of one may reach the other.
pub fn fighting(
  duels duels: Duels,
  first first: UnitAddress,
  second second: UnitAddress,
) -> Bool {
  case dict.get(duels.of, first) {
    Ok(Duel(stage: Active(..), ..) as duel) ->
      first != second
      && {
        duel.challenger.address == second || duel.opponent.address == second
      }
    Ok(Duel(stage: Waiting(..), ..))
    | Ok(Duel(stage: Countdown(..), ..))
    | Error(Nil) -> False
  }
}

/// The time the earliest challenge runs out, countdown ends or player beyond a circle loses,
/// or `None` with none.
pub fn next_deadline(duels duels: Duels) -> Option(Int) {
  dict.values(duels.of)
  |> list.filter_map(fn(duel) { deadline(duel) })
  |> list.reduce(int.min)
  |> option.from_result
}

fn deadline(duel duel: Duel) -> Result(Int, Nil) {
  case duel.stage {
    Waiting(until_ms:) | Countdown(until_ms:, ..) -> Ok(until_ms)
    Active(circle:) -> dict.values(circle.outside) |> list.reduce(int.min)
  }
}

/// How long the countdown of a duel lasts.
pub fn countdown_ms(tables tables: table_store.Tables) -> Int {
  formula_requirement.required_row(tables:, id: countdown_formula).dataint0
}

/// How long a player who left the circle of its duel has to come back.
pub fn left_area_ms(tables tables: table_store.Tables) -> Int {
  formula_requirement.required_row(tables:, id: left_area_formula).dataint0
}

/// What the tables must hold at load for a duel: GameFormula rows 896 and 953, and the
/// Creature2 rows of the two flags.
pub fn requirements() -> List(table_store.Requirement) {
  [
    formula_requirement.row_present(
      from_table: "the server's duel countdown",
      id: countdown_formula,
    ),
    formula_requirement.row_present(
      from_table: "the server's duel circle",
      id: left_area_formula,
    ),
    table_store.Requirement(
      from_table: "the server's duel flags",
      column: "Creature2 id",
      to_table: "Creature2",
      missing: fn(tables) {
        list.filter_map([exile_flag, dominion_flag], fn(id) {
          case creature2.get(tables:, id:) {
            Ok(_) -> Error(Nil)
            Error(Nil) -> Ok(id.value)
          }
        })
      },
    ),
  ]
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
    Accepted(from:, challenger_unit_id:, countdown_ms:, left_area_ms:) ->
      case asked_of(duels:, from:, challenger_unit_id:) {
        Ok(duel) ->
          accepted(
            duels:,
            duel:,
            until_ms: now_ms + countdown_ms,
            left_area_ms:,
          )
        Error(Nil) -> #(duels, [NoChallenge(from:)])
      }
    Declined(from:, challenger_unit_id:) ->
      case asked_of(duels:, from:, challenger_unit_id:) {
        Ok(duel) ->
          ended(duels:, duel:, loser: duel.opponent, reason: DeclinedReason)
        Error(Nil) -> #(duels, [NoChallenge(from:)])
      }
    Forfeited(from:) ->
      case dict.get(duels.of, from) {
        Ok(Duel(stage: Active(..), ..) as duel) ->
          ended(duels:, duel:, loser: side(duel:, of: from), reason: Forfeit)
        Ok(Duel(stage: Waiting(..), ..))
        | Ok(Duel(stage: Countdown(..), ..))
        | Error(Nil) -> #(duels, [NoDuel(from:)])
      }
    Moved(player:) ->
      case dict.get(duels.of, player.address), player.sanctuary {
        Ok(duel), True ->
          case duel.stage, duel.opponent.address == player.address {
            Waiting(..), True ->
              ended(duels:, duel:, loser: duel.opponent, reason: DeclinedReason)
            Waiting(..), False | Countdown(..), _ | Active(..), _ ->
              broken_off(duels:, duel:, by: player.address)
          }
        Ok(duel), False -> walked(duels:, duel:, player:, now_ms:)
        Error(Nil), _ -> #(duels, [])
      }
    Died(player:) | Left(player:) ->
      case dict.get(duels.of, player) {
        Ok(duel) -> broken_off(duels:, duel:, by: player)
        Error(Nil) -> #(duels, [])
      }
    Yielded(player:) ->
      case dict.get(duels.of, player) {
        Ok(Duel(stage: Active(..), ..) as duel) ->
          ended(duels:, duel:, loser: side(duel:, of: player), reason: Defeated)
        Ok(Duel(stage: Waiting(..), ..))
        | Ok(Duel(stage: Countdown(..), ..))
        | Error(Nil) -> #(duels, [])
      }
    Due ->
      unit_address.sorted_entries(duels.of)
      |> list.filter(fn(entry) {
        entry.0 == { entry.1 }.challenger.address
        && case deadline(entry.1) {
          Ok(until_ms) -> until_ms <= now_ms
          Error(Nil) -> False
        }
      })
      |> list.fold(#(duels, []), fn(taken, entry) {
        let #(duels, effects) = taken
        let #(duels, more) = overdue(duels:, duel: entry.1, now_ms:)
        #(duels, list.append(effects, more))
      })
  }
}

/// The challenge that waits for `from`'s answer and was made by the unit `challenger_unit_id`.
fn asked_of(
  duels duels: Duels,
  from from: UnitAddress,
  challenger_unit_id challenger_unit_id: Int,
) -> Result(Duel, Nil) {
  case dict.get(duels.of, from) {
    Ok(Duel(stage: Waiting(..), ..) as duel)
      if duel.opponent.address == from
      && duel.challenger.unit_id == challenger_unit_id
    -> Ok(duel)
    Ok(_) | Error(Nil) -> Error(Nil)
  }
}

/// The side of the duel the player of `of` is.
fn side(duel duel: Duel, of of: UnitAddress) -> Side {
  case duel.challenger.address == of {
    True -> duel.challenger
    False -> duel.opponent
  }
}

/// The duel broken off by the death, the leave or the Sanctuary of the player `by`: a
/// cancel before the start, and its forfeit after it.
fn broken_off(
  duels duels: Duels,
  duel duel: Duel,
  by by: UnitAddress,
) -> #(Duels, List(Effect)) {
  case duel.stage {
    Waiting(..) | Countdown(..) ->
      ended(duels:, duel:, loser: duel.opponent, reason: Cancelled)
    Active(..) ->
      ended(duels:, duel:, loser: side(duel:, of: by), reason: ForfeitByLeaving)
  }
}

/// The challenge accepted: it counts down to `until_ms`, and the flag stands in the middle
/// of the two.
fn accepted(
  duels duels: Duels,
  duel duel: Duel,
  until_ms until_ms: Int,
  left_area_ms left_area_ms: Int,
) -> #(Duels, List(Effect)) {
  let Duel(challenger:, opponent:, ..) = duel
  let centre = middle(first: challenger.place, second: opponent.place)
  let circle = Circle(centre:, left_area_ms:, outside: dict.new())
  let #(duels, told) =
    moved_on(
      duels:,
      duel: Duel(..duel, stage: Countdown(until_ms:, circle:)),
      news: DuelCountsDown,
    )
  let creature_id = case player_faction.faction_of(challenger.faction_id) {
    Ok(Dominion) -> dominion_flag
    // A player is of one of the two.
    Ok(Exile) | Error(Nil) -> exile_flag
  }
  #(
    duels,
    list.append(told, [
      StandFlag(of: challenger.address, creature_id:, place: centre),
    ]),
  )
}

/// The place in the middle of the two, height included.
fn middle(first first: Place, second second: Place) -> Place {
  let half = fn(one, other) { { one +. other } /. 2.0 }
  start_place.moved(
    place: first,
    x: half(start_place.x(first), start_place.x(second)),
    y: half(start_place.y(first), start_place.y(second)),
    z: half(start_place.z(first), start_place.z(second)),
  )
}

/// The move of a player of the duel, outside any Sanctuary: before the start its place is
/// kept, and after it the circle is judged.
fn walked(
  duels duels: Duels,
  duel duel: Duel,
  player player: Duellist,
  now_ms now_ms: Int,
) -> #(Duels, List(Effect)) {
  case duel.stage {
    Waiting(..) | Countdown(..) -> {
      let placed = fn(side: Side) {
        case side.address == player.address {
          True -> Side(..side, place: player.place)
          False -> side
        }
      }
      let kept =
        Duel(
          ..duel,
          challenger: placed(duel.challenger),
          opponent: placed(duel.opponent),
        )
      #(held(duels:, duel: kept), [])
    }
    Active(circle:) ->
      case circled(circle:, of: player.address, place: player.place, now_ms:) {
        #(_, []) -> #(duels, [])
        #(circle, effects) -> #(
          held(duels:, duel: Duel(..duel, stage: Active(circle:))),
          effects,
        )
      }
  }
}

/// The circle once the player `of` is at `place`: one that left it is warned and given its
/// time to come back, and one that came back has the warning taken away.
fn circled(
  circle circle: Circle,
  of of: UnitAddress,
  place place: Place,
  now_ms now_ms: Int,
) -> #(Circle, List(Effect)) {
  let beyond =
    start_place.squared_ground_distance(first: circle.centre, second: place)
    >. circle_radius *. circle_radius
  case beyond, dict.has_key(circle.outside, of) {
    True, False -> #(
      Circle(
        ..circle,
        outside: dict.insert(circle.outside, of, now_ms + circle.left_area_ms),
      ),
      [Tell(to: of, news: DuelLeftArea)],
    )
    False, True -> #(
      Circle(..circle, outside: dict.delete(circle.outside, of)),
      [
        Tell(to: of, news: DuelWarningCancelled),
      ],
    )
    True, True | False, False -> #(circle, [])
  }
}

/// A duel whose time has come: a challenge runs out, a countdown starts the duel, and of
/// those beyond the circle the one whose time was over first loses.
fn overdue(
  duels duels: Duels,
  duel duel: Duel,
  now_ms now_ms: Int,
) -> #(Duels, List(Effect)) {
  case duel.stage {
    Waiting(..) -> ended(duels:, duel:, loser: duel.opponent, reason: Cancelled)
    Countdown(circle:, ..) -> started(duels:, duel:, circle:, now_ms:)
    Active(circle:) ->
      case
        unit_address.sorted_entries(circle.outside)
        |> list.sort(fn(first, second) { int.compare(first.1, second.1) })
      {
        [#(loser, _), ..] ->
          ended(duels:, duel:, loser: side(duel:, of: loser), reason: LeftArea)
        [] -> #(duels, [])
      }
  }
}

/// The duel starts, and who stands beyond its circle by then is warned.
fn started(
  duels duels: Duels,
  duel duel: Duel,
  circle circle: Circle,
  now_ms now_ms: Int,
) -> #(Duels, List(Effect)) {
  let #(circle, warnings) =
    list.fold([duel.challenger, duel.opponent], #(circle, []), fn(judged, side) {
      let #(circle, warnings) = judged
      let #(circle, more) =
        circled(circle:, of: side.address, place: side.place, now_ms:)
      #(circle, list.append(warnings, more))
    })
  let #(duels, told) =
    moved_on(
      duels:,
      duel: Duel(..duel, stage: Active(circle:)),
      news: DuelStarted,
    )
  #(duels, list.append(told, warnings))
}

/// The duel in its next stage, and the two told of it.
fn moved_on(
  duels duels: Duels,
  duel duel: Duel,
  news news: fn(Int, Int) -> DuelNews,
) -> #(Duels, List(Effect)) {
  #(
    held(duels:, duel:),
    told_to_both(
      duel:,
      news: news(duel.challenger.unit_id, duel.opponent.unit_id),
    ),
  )
}

/// The duels with this one held under both its players.
fn held(duels duels: Duels, duel duel: Duel) -> Duels {
  Duels(
    of: duels.of
    |> dict.insert(duel.challenger.address, duel)
    |> dict.insert(duel.opponent.address, duel),
  )
}

fn told_to_both(duel duel: Duel, news news: DuelNews) -> List(Effect) {
  [
    Tell(to: duel.challenger.address, news:),
    Tell(to: duel.opponent.address, news:),
  ]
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
  use Nil <- result.try(free(
    duels:,
    player: challenger.address,
    asked: RequestPending,
    dueling: AlreadyDueling,
  ))
  use Nil <- result.try(free(
    duels:,
    player: opponent.address,
    asked: TargetRequestPending,
    dueling: TargetAlreadyDueling,
  ))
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
  use <- bool.guard(
    when: challenger.terms.cross_faction_group
      || opponent.terms.cross_faction_group,
    return: Error(CrossFactionGroup),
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
  use <- bool.guard(
    when: dict.has_key(opponent.terms.ignored, challenger.character_id),
    return: Error(IgnoredByTarget),
  )
  use <- bool.guard(
    when: opponent.terms.ignores_all,
    return: Error(TargetTakesNoRequests),
  )
  Ok(opponent)
}

/// Nothing when the player is in no duel, else the reason that fits the stage it is in.
fn free(
  duels duels: Duels,
  player player: UnitAddress,
  asked asked: DuelFailure,
  dueling dueling: DuelFailure,
) -> Result(Nil, DuelFailure) {
  case dict.get(duels.of, player) {
    Error(Nil) -> Ok(Nil)
    Ok(Duel(stage: Waiting(..), ..)) -> Error(asked)
    Ok(Duel(stage: Countdown(..), ..)) | Ok(Duel(stage: Active(..), ..)) ->
      Error(dueling)
  }
}

fn made(
  duels duels: Duels,
  challenger challenger: Duellist,
  opponent opponent: Duellist,
  now_ms now_ms: Int,
) -> #(Duels, List(Effect)) {
  let side_of = fn(player: Duellist) {
    Side(
      address: player.address,
      unit_id: player.unit_id,
      faction_id: player.faction_id,
      place: player.place,
    )
  }
  let duel =
    Duel(
      challenger: side_of(challenger),
      opponent: side_of(opponent),
      stage: Waiting(until_ms: now_ms + request_ms),
    )
  #(held(duels:, duel:), [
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

/// The duel is over, the other of `loser` named as its winner: told to the two, and to
/// whoever sees both for a reason whose line their clients print.
fn ended(
  duels duels: Duels,
  duel duel: Duel,
  loser loser: Side,
  reason reason: DuelEndReason,
) -> #(Duels, List(Effect)) {
  let Duel(challenger:, opponent:, ..) = duel
  let winner = case loser == challenger {
    True -> opponent
    False -> challenger
  }
  let news =
    DuelEnded(
      winner_unit_id: winner.unit_id,
      loser_unit_id: loser.unit_id,
      reason:,
    )
  let effects = case reason {
    DeclinedReason | Cancelled -> told_to_both(duel:, news:)
    Defeated | Forfeit | ForfeitByLeaving | LeftArea | Other(_) -> [
      Announce(first: challenger.address, second: opponent.address, news:),
    ]
  }
  // A flag stands from the accept on.
  let flag = case duel.stage {
    Waiting(..) -> []
    Countdown(..) | Active(..) -> [TakeFlag(of: challenger.address)]
  }
  #(
    Duels(of: dict.drop(duels.of, [challenger.address, opponent.address])),
    list.append(effects, flag),
  )
}

/// What the duels do not do.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Duels",
      missing: "Only damage that lands once at an ability's go reaches the duel opponent: damage over time, the blows of a field or of an area that strikes again, damage behind a condition on the struck unit, debuffs, stuns and other controls of a duellist's ability never land on the other.",
    ),
    gap.Entry(
      area: "Duels",
      missing: "A duellist's drains, and its procs but the ones that wait for a deflected attack, and the blows of a bot, a summon or a pet of it, never reach the opponent, and a class's automatic attack strikes nobody.",
    ),
    gap.Entry(
      area: "Duels",
      missing: "A player outside the duel can heal a duellist.",
    ),
    gap.Entry(
      area: "Duels",
      missing: "A duel's blows are worked out as a player's on a creature: GameFormula 1238 and 1239, the PvP damage ratings, are not read, and the players keep their own stats while their clients show those of item level 90.",
    ),
    gap.Entry(
      area: "Duels",
      missing: "The edge of a duel's circle is not drawn: no message for it was found in the client.",
    ),
    gap.Entry(
      area: "Duels",
      missing: "A duellist on a moving platform is judged at the last place it had off the platform, so the platform carries it out of the circle, or back in, unseen.",
    ),
    gap.Entry(
      area: "Duels",
      missing: "The client's yes (0xE8) names no challenge: one that comes 1,000 ms or more after the end of the question before it starts the next player's duel, also when the client sent it before it read that player's question.",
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
      missing: "The reason 7, that a player cannot duel at the moment, and the reason 10, another phase, are never sent.",
    ),
    gap.Entry(
      area: "Duels",
      missing: "A duel's start takes neither player off its mount, and a mount summoned in the countdown or in the duel does not end it. That it should is a guess: bezgelor does so.",
    ),
  ]
}
