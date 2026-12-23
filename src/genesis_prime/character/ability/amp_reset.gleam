//// The client's AMP reset (0x0151) as a rule: what the reset costs, which requests the client
//// would refuse, and which AMPs a reset removes and what answers it.
////
//// The price is the client's (`0x1403d16c0`): the cost of a power point at a level, from
//// GameFormula 1118, times the power of the AMPs the reset removes (`0x1403cde70`), and for a
//// Single reset 1.1 (GameFormula 1190) times the cost of a power point times the power of the AMP
//// and the held AMPs that depend on it. The client sends 0x0151 only for a reset that costs
//// credits (`opcode.0x151`), so a request that costs nothing is one it never sends.
////
//// The answer is the client's (`opcode.0x152`): a 0x0152 naming the set, which empties the set's
//// AMP list on the client, then the 0x01A3 of the AMPs that remain.
////
//// Marked guesses, the server's own: a set other than the active one is refused and a dead player and one in combat are refused (the client's own checks of both are not read
//// closely enough to hold the line). No recording holds a reset, so two more are the server's
//// choice: the credits and the lists are saved as one store change, and a reset that is refused,
//// by this rule or by the store, is answered with nothing.
////
//// A Single reset is also refused when the list that remains fails the save's own check of a
//// list (`amp_spec.check`, `0x1403d02a0`). For a list that passed the check when it was saved,
//// that check agrees with the client's Lua tier rule (`AbilityAMPs.lua`, `tValidTierReset`): a
//// tier left without the power it needs is refused. The check also refuses a list that lacks
//// the power for the level, names a series twice or holds an AMP of another class, so a stored
//// list that fails one of those is refused a Single reset the client would send. A Full and a
//// Section reset are never refused for a tier.

import genesis_prime/character/ability/ability_book_frame
import genesis_prime/data/gap
import genesis_prime/data/message/amp_reset_request.{type AmpResetRequest}
import genesis_prime/data/message/float32
import genesis_prime/data/table/id.{
  type ClassId, type EldanAugmentationCategoryId, type EldanAugmentationId,
  EldanAugmentationCategoryId, EldanAugmentationId,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/amp_spec
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/result

/// The reset types the client sends: the first three values of its type field.
const full = 0

const section = 1

const single = 2

/// A reset type with the id it carries.
type Kind {
  Full
  Section(category: EldanAugmentationCategoryId)
  Single(id: EldanAugmentationId)
}

fn kind_of(request request: AmpResetRequest) -> Result(Kind, Refusal) {
  case request.reset_type {
    reset_type if reset_type == full -> Ok(Full)
    reset_type if reset_type == section ->
      Ok(Section(category: EldanAugmentationCategoryId(request.id)))
    reset_type if reset_type == single ->
      Ok(Single(id: EldanAugmentationId(request.id)))
    reset_type -> Error(UnknownType(reset_type:))
  }
}

/// What the rule knows of the player.
pub type Player {
  Player(
    level: Int,
    class_id: ClassId,
    credits: Int,
    dead: Bool,
    in_combat: Bool,
    /// The set the player plays.
    active_set: Int,
  )
}

/// A reset the rule accepts: the set it is for, the credits it costs, the AMPs it removes and
/// the AMPs that remain, each in the order the list was held.
pub type Reset {
  Reset(
    set: Int,
    cost: Int,
    removed: List(EldanAugmentationId),
    remaining: List(EldanAugmentationId),
  )
}

/// Why a request is refused.
pub type Refusal {
  /// The reset costs nothing: the client changes its own picks and sends no request.
  FreeReset
  /// The type is above 2, which the client never sends.
  UnknownType(reset_type: Int)
  /// A Section reset of a category with no row.
  NoCategoryRow(category: EldanAugmentationCategoryId)
  /// A Single reset of an AMP with no row.
  NoAmpRow(id: EldanAugmentationId)
  /// A Single reset of an AMP the player does not hold.
  NotHeld(id: EldanAugmentationId)
  /// A set other than the active one.
  OtherSet(set: Int)
  Dead
  InCombat
  /// The reset costs more credits than the player holds.
  NotEnoughCredits(cost: Int, credits: Int)
  /// A Single reset after which the list that remains is one the client's check refuses.
  LeavesListRefused(refusal: amp_spec.Refusal)
}

/// A sentence for why a request is refused.
pub fn describe(refusal refusal: Refusal) -> String {
  case refusal {
    FreeReset -> "it costs no credit, and the client sends no such request"
    UnknownType(reset_type:) ->
      "the type "
      <> int.to_string(reset_type)
      <> " is none of the client's three"
    NoCategoryRow(category:) ->
      "category "
      <> int.to_string(category.value)
      <> " has no EldanAugmentationCategory row"
    NoAmpRow(id:) ->
      "AMP " <> int.to_string(id.value) <> " has no EldanAugmentation row"
    NotHeld(id:) -> "AMP " <> int.to_string(id.value) <> " is not held"
    OtherSet(set:) -> "set " <> int.to_string(set) <> " is not the active set"
    Dead -> "the player is dead"
    InCombat -> "the player is in combat"
    NotEnoughCredits(cost:, credits:) ->
      "it costs "
      <> int.to_string(cost)
      <> " credits and the player holds "
      <> int.to_string(credits)
    LeavesListRefused(refusal:) ->
      "the AMPs that remain are refused: " <> amp_spec.describe(refusal)
  }
}

/// The credits one power point costs to reset at a level (`0x1403d16c0`), in single
/// precision as the client computes it: `max(1, trunc(powf(level + offset, exponent) * scale /
/// (level - 5)))`. The client divides by `(float)(unsigned level - 5)`: at level 5 the divisor is
/// 0 and the quotient is +infinity, below level 5 the unsigned difference wraps to about 4.29e9
/// and the quotient truncates to 0. An infinite or not-a-number quotient converts to an integer
/// whose low word is 0, so the base is 1 at level 5 and below, as for a quotient of 0.
pub fn base_cost(specs specs: amp_spec.Specs, level level: Int) -> Int {
  let amp_spec.ResetFormulas(scale:, offset:, exponent:, ..) =
    amp_spec.reset_formulas(specs:)
  case level <= 5 {
    True -> 1
    False ->
      case
        float.power(
          float32.sum(left: int.to_float(level), right: offset),
          exponent,
        )
      {
        Ok(raised) -> {
          let scaled =
            float32.product(left: float32.rounded(value: raised), right: scale)
          let per_level =
            float32.quotient(left: scaled, right: int.to_float(level - 5))
          int.max(1, float.truncate(per_level))
        }
        // A level above 5 with the table's offset of -4.6 keeps the power finite, so this is not
        // reached; a not-a-number quotient converts to a low word of 0 and the base is 1
        // (`0x1403d16c0`).
        Error(Nil) -> 1
      }
  }
}

/// The power of the AMPs among `ids` that have a row, summed (`0x1403cde70`). A held list is
/// bounded by the power a level gives, so the client's 16-bit sum cannot wrap.
fn power_of(
  specs specs: amp_spec.Specs,
  ids ids: List(EldanAugmentationId),
) -> Int {
  list.filter_map(ids, fn(id) { amp_spec.amp(specs:, id:) })
  |> list.fold(0, fn(total, row) { total + row.power_cost })
}

/// Whether the AMP `id` is `target` or depends on it through the chain of the AMPs each
/// requires (the walk of the client's dependants, which goes through an AMP that is not held).
fn depends_on(
  specs specs: amp_spec.Specs,
  id id: EldanAugmentationId,
  target target: EldanAugmentationId,
  seen seen: List(Int),
) -> Bool {
  use <- bool.guard(when: id == target, return: True)
  case amp_spec.amp(specs:, id:) {
    Error(Nil) -> False
    Ok(row) ->
      case row.required.value == 0 || list.contains(seen, id.value) {
        True -> False
        False ->
          depends_on(specs:, id: row.required, target:, seen: [id.value, ..seen])
      }
  }
}

/// The AMPs a reset removes among the held ones, in the order held, and its price before the
/// checks of the player: `Error` for a request the client would refuse before it sends.
fn priced(
  specs specs: amp_spec.Specs,
  level level: Int,
  kind kind: Kind,
  held held: List(EldanAugmentationId),
) -> Result(#(Int, List(EldanAugmentationId)), Refusal) {
  let base = base_cost(specs:, level:)
  case kind {
    Full -> Ok(#(base * power_of(specs:, ids: held), held))
    Section(category:) -> {
      use <- bool.guard(
        when: !amp_spec.has_category(specs:, category:),
        return: Error(NoCategoryRow(category:)),
      )
      let removed =
        list.filter(held, fn(id) {
          case amp_spec.amp(specs:, id:) {
            Ok(row) -> row.category == category
            Error(Nil) -> False
          }
        })
      Ok(#(base * power_of(specs:, ids: removed), removed))
    }
    Single(id:) -> {
      use _ <- result.try(
        amp_spec.amp(specs:, id:) |> result.replace_error(NoAmpRow(id:)),
      )
      use <- bool.guard(
        when: !list.contains(held, id),
        return: Error(NotHeld(id:)),
      )
      let removed =
        list.filter(held, fn(other) {
          depends_on(specs:, id: other, target: id, seen: [])
        })
      let sum = power_of(specs:, ids: removed)
      let multiplier = amp_spec.reset_formulas(specs:).single
      let cost =
        float32.product(
          left: float32.product(left: int.to_float(base), right: multiplier),
          right: int.to_float(sum),
        )
        |> float.truncate
      Ok(#(cost, removed))
    }
  }
}

/// The reset a request asks of the AMPs the player holds in the active set, or why it is
/// refused. The
/// checks come in this order: the type, the set, the player's life and fight, the request's rows
/// and what it removes, the list a Single reset leaves, the price and the credits.
pub fn take(
  specs specs: amp_spec.Specs,
  player player: Player,
  request request: AmpResetRequest,
  held held: List(EldanAugmentationId),
) -> Result(Reset, Refusal) {
  let Player(level:, class_id:, credits:, dead:, in_combat:, active_set:) =
    player
  use kind <- result.try(kind_of(request:))
  use <- bool.guard(
    when: request.action_set_index != active_set,
    return: Error(OtherSet(set: request.action_set_index)),
  )
  use <- bool.guard(when: dead, return: Error(Dead))
  use <- bool.guard(when: in_combat, return: Error(InCombat))
  use #(cost, removed) <- result.try(priced(specs:, level:, kind:, held:))
  let remaining = list.filter(held, fn(id) { !list.contains(removed, id) })
  use _ <- result.try(case kind {
    Single(..) ->
      amp_spec.check(specs:, class_id:, level:, held: [], picks: remaining)
      |> result.map_error(fn(refusal) { LeavesListRefused(refusal:) })
    Full | Section(..) -> Ok(Nil)
  })
  use <- bool.guard(when: cost == 0, return: Error(FreeReset))
  use <- bool.guard(
    when: cost > credits,
    return: Error(NotEnoughCredits(cost:, credits:)),
  )
  Ok(Reset(set: active_set, cost:, removed:, remaining:))
}

/// The frames that answer an accepted reset: the 0x0152 naming its set, which empties that
/// set's list on the client, then the 0x01A3 of the AMPs that remain.
pub fn answer(reset reset: Reset) -> List(Frame) {
  [
    ability_book_frame.amp_reset_result(set: reset.set),
    ability_book_frame.amp_list(set: reset.set, ids: reset.remaining),
  ]
}

/// What the reset leaves unchecked or undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Ability builder",
      missing: "An AMP reset (0x0151) is judged for the active action set alone, and the client's own check for a running Update Action Set cast before a reset is not made.",
    ),
  ]
}
