//// What a sitting bot says of the loot it takes (`--hunt` with `--loot`): five checks, each
//// PASS, FAIL or NOT SEEN, judged from what the bot sent and what the server told it.
////
//// ```
//// sent (take, vacuum) ─▶ sent ┐
//// heard (kill, notice, ───────┼▶ outcome ─▶ line
////        pickups, 0x08A5, bag) heard ┘
//// the connection's end ─▶ closed
//// ```

import bots/sitting_bot/cast_checks.{Fail, NotSeen, Pass}
import bots/sitting_bot/hunt_checks.{type Outcome, Outcome}
import bots/sitting_bot/loot
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import gleam/string

/// A check of the loot.
pub type Check {
  Notify
  Pickups
  Take
  Vacuum
  BagMessage
}

/// What the bot sent that a check judges.
pub type Sent {
  /// 0x014F naming the corpse and the loot id.
  Took(owner_unit_id: Int, loot_id: Int)
  /// 0x01AD, expected to take the drops of these loot ids in this order. It may also take
  /// cash whose notice the bot had not read when it sent this.
  Vacuumed(loot_ids: List(Int))
}

/// How long after a notice its pickup units must have come, and after a take its answer, in
/// milliseconds (this project's guess: the server answers in the same tick).
const answer_within_ms = 2000

/// What the server told that a check reads, in the order it came.
type Told {
  /// 0x0111 for a new stack, or 0x017F for one more of a stack held: an item was added for
  /// this reason.
  Added(item_id: Int, reason: Int)
  /// 0x08A5: the looter took this drop of this corpse.
  Got(owner_unit_id: Int, looter_unit_id: Int, loot_id: Int, item_id: Int)
}

/// What the checks have read. `told` holds the oldest first; `took` and `vacuumed` hold the
/// number of things told when the bot sent them, so the answers to each are those after it.
///
/// - `last_ms` is the latest time the bot sent or read something: once the connection is
///   closed, a check is judged no later than it.
pub opaque type State {
  State(
    own_unit_id: Int,
    kills: List(Int),
    notices: List(#(Int, List(Int), Int)),
    /// The loot ids the notices named as cash.
    cash: set.Set(Int),
    shown: set.Set(Int),
    told: List(Told),
    held: List(#(Int, Int)),
    took: Option(#(Int, Int, Int, Int)),
    /// With it, the loot ids the notices had named when the vacuum was sent.
    vacuumed: Option(#(List(Int), Int, Int, set.Set(Int))),
    closed: Option(String),
    last_ms: Int,
  )
}

/// The checks of the bot with this own unit id.
pub fn new(own_unit_id own_unit_id: Int) -> State {
  State(
    own_unit_id:,
    kills: [],
    notices: [],
    cash: set.new(),
    shown: set.new(),
    told: [],
    held: [],
    took: None,
    vacuumed: None,
    closed: None,
    last_ms: 0,
  )
}

/// The checks after the bot sent something at `at_ms` since the sitting began.
pub fn sent(state state: State, sent sent: Sent, at_ms at_ms: Int) -> State {
  case state.closed {
    Some(_) -> state
    None -> {
      let state = State(..state, last_ms: int.max(state.last_ms, at_ms))
      let told_so_far = list.length(state.told)
      case sent {
        Took(owner_unit_id:, loot_id:) ->
          State(
            ..state,
            took: Some(#(owner_unit_id, loot_id, at_ms, told_so_far)),
          )
        Vacuumed(loot_ids:) ->
          State(
            ..state,
            vacuumed: Some(#(loot_ids, at_ms, told_so_far, noticed(state))),
          )
      }
    }
  }
}

/// The loot ids every notice read so far has named.
fn noticed(state: State) -> set.Set(Int) {
  list.fold(state.notices, set.new(), fn(ids, notice) {
    list.fold(notice.1, ids, set.insert)
  })
}

/// The checks after the server told something at `at_ms` since the sitting began.
pub fn heard(
  state state: State,
  heard heard: loot.Heard,
  at_ms at_ms: Int,
) -> State {
  case state.closed {
    Some(_) -> state
    None -> {
      let state = State(..state, last_ms: int.max(state.last_ms, at_ms))
      case heard {
        loot.Killed(unit_id:) ->
          case list.contains(state.kills, unit_id) {
            True -> state
            False -> State(..state, kills: list.append(state.kills, [unit_id]))
          }
        loot.Notified(owner_unit_id:, items:, ..) ->
          State(
            ..state,
            cash: list.fold(items, state.cash, fn(cash, item) {
              case item.loot_type == loot.cash_loot_type {
                True -> set.insert(cash, item.loot_id)
                False -> cash
              }
            }),
            notices: list.append(state.notices, [
              #(
                owner_unit_id,
                list.map(items, fn(item) { item.loot_id }),
                at_ms,
              ),
            ]),
          )
        loot.PickupShown(loot_id:, ..) ->
          State(..state, shown: set.insert(state.shown, loot_id))
        loot.ItemAdded(item_id:, item_guid:, reason:) ->
          State(
            ..state,
            told: list.append(state.told, [Added(item_id:, reason:)]),
            held: [#(item_guid, item_id), ..state.held],
          )
        loot.ItemCounted(item_guid:, reason:) ->
          case list.key_find(state.held, item_guid) {
            Ok(item_id) ->
              State(
                ..state,
                told: list.append(state.told, [Added(item_id:, reason:)]),
              )
            Error(Nil) -> state
          }
        loot.Taken(owner_unit_id:, looter_unit_id:, loot_id:, item_id:) ->
          State(
            ..state,
            told: list.append(state.told, [
              Got(owner_unit_id:, looter_unit_id:, loot_id:, item_id:),
            ]),
          )
        loot.PickupGone(..)
        | loot.Removed(..)
        | loot.Placed(..)
        | loot.OwnDied -> state
      }
    }
  }
}

/// The checks after the server closed the connection, for this reason.
pub fn closed(state state: State, reason reason: String) -> State {
  State(..state, closed: Some(reason))
}

/// What the check says at `now_ms` since the sitting began. A closed connection stops the
/// clock at the last thing the bot sent or read, and a check still open says NOT SEEN with
/// the closing reason.
pub fn outcome(
  state state: State,
  check check: Check,
  now_ms now_ms: Int,
) -> Outcome {
  let now_ms = case state.closed {
    Some(_) -> int.min(now_ms, state.last_ms)
    None -> now_ms
  }
  let judged = case check {
    Notify -> notify_outcome(state)
    Pickups -> pickups_outcome(state, now_ms)
    Take -> take_outcome(state, now_ms)
    Vacuum -> vacuum_outcome(state)
    BagMessage -> bag_outcome(state)
  }
  case judged.verdict, state.closed {
    NotSeen, Some(reason) ->
      Outcome(..judged, reason: judged.reason <> "; " <> reason)
    _, _ -> judged
  }
}

fn ids_text(ids: List(Int)) -> String {
  string.join(list.map(ids, int.to_string), ", ")
}

fn notify_outcome(state: State) -> Outcome {
  let owners = list.map(state.notices, fn(notice) { notice.0 })
  let foreign =
    list.find(owners, fn(owner) { !list.contains(state.kills, owner) })
  let unnoticed =
    list.filter(state.kills, fn(kill) { !list.contains(owners, kill) })
  case state.kills, foreign, unnoticed {
    [], _, _ -> Outcome(NotSeen, "the hunt killed nothing")
    _, Ok(owner), _ ->
      Outcome(
        Fail,
        "a loot notice names unit "
          <> int.to_string(owner)
          <> ", which the bot did not kill",
      )
    _, Error(Nil), [first, ..] ->
      Outcome(
        NotSeen,
        "no loot notice names the killed unit " <> int.to_string(first),
      )
    _, Error(Nil), [] ->
      Outcome(
        Pass,
        "each killed unit ("
          <> ids_text(state.kills)
          <> ") has a loot notice that names it",
      )
  }
}

fn pickups_outcome(state: State, now_ms: Int) -> Outcome {
  let missing =
    list.filter_map(state.notices, fn(notice) {
      case list.find(notice.1, fn(id) { !set.contains(state.shown, id) }) {
        Ok(id) -> Ok(#(id, notice.2))
        Error(Nil) -> Error(Nil)
      }
    })
  case state.notices, missing {
    [], _ -> Outcome(NotSeen, "no loot notice came")
    _, [] -> Outcome(Pass, "every notified loot id has a pickup unit")
    _, [#(id, noticed_ms), ..] ->
      case now_ms - noticed_ms >= answer_within_ms {
        True ->
          Outcome(
            Fail,
            "loot id "
              <> int.to_string(id)
              <> " has no pickup unit (type 18) 2 s after its notice",
          )
        False ->
          Outcome(
            NotSeen,
            "loot id " <> int.to_string(id) <> " has no pickup unit yet",
          )
      }
  }
}

/// What was told after the bot's send, which had `count` things told before it, up to the
/// next send of the other kind (`until`, when there is one).
fn told_between(state: State, from: Int, until: Option(Int)) -> List(Told) {
  let after = list.drop(state.told, from)
  case until {
    Some(count) -> list.take(after, int.max(0, count - from))
    None -> after
  }
}

fn take_outcome(state: State, now_ms: Int) -> Outcome {
  case state.took {
    None -> Outcome(NotSeen, "no take was sent")
    Some(#(owner, loot_id, sent_ms, count)) -> {
      let vacuum_count = case state.vacuumed {
        Some(#(_, _, vacuum_count, _)) -> Some(vacuum_count)
        None -> None
      }
      let own_gots =
        list.filter_map(told_between(state, count, vacuum_count), fn(told) {
          case told {
            Got(looter_unit_id:, ..) as got
              if looter_unit_id == state.own_unit_id
            -> Ok(got)
            Got(loot_id: got_id, ..) as got if got_id == loot_id -> Ok(got)
            Got(..) | Added(..) -> Error(Nil)
          }
        })
      case own_gots {
        [] ->
          case now_ms - sent_ms >= answer_within_ms {
            True ->
              Outcome(
                NotSeen,
                "no 0x08A5 followed the take of loot id "
                  <> int.to_string(loot_id)
                  <> " in 2 s: the server sends nothing for a full bag, and the bot does not read its free slots",
              )
            False -> Outcome(NotSeen, "the take is waiting for its answer")
          }
        [Got(owner_unit_id:, looter_unit_id:, loot_id: got_id, ..), ..] ->
          case
            owner_unit_id == owner
            && looter_unit_id == state.own_unit_id
            && got_id == loot_id
          {
            True ->
              Outcome(
                Pass,
                "the bot's take of loot id "
                  <> int.to_string(loot_id)
                  <> " of unit "
                  <> int.to_string(owner)
                  <> " was answered by its 0x08A5",
              )
            False ->
              Outcome(
                Fail,
                "the take of loot id "
                  <> int.to_string(loot_id)
                  <> " of unit "
                  <> int.to_string(owner)
                  <> " was answered by a 0x08A5 of loot id "
                  <> int.to_string(got_id)
                  <> " of unit "
                  <> int.to_string(owner_unit_id)
                  <> " for looter "
                  <> int.to_string(looter_unit_id),
              )
          }
        [Added(..), ..] ->
          Outcome(NotSeen, "the take is waiting for its answer")
      }
    }
  }
}

fn vacuum_outcome(state: State) -> Outcome {
  case state.vacuumed {
    None -> Outcome(NotSeen, "no vacuum was sent")
    Some(#(expected, _, count, known)) -> {
      // Cash first noticed after the send: the server held it, the bot could not name it.
      let unread = set.difference(state.cash, known)
      let got =
        list.filter_map(told_between(state, count, None), fn(told) {
          case told {
            Got(looter_unit_id:, loot_id:, ..)
              if looter_unit_id == state.own_unit_id
            -> Ok(loot_id)
            Got(..) | Added(..) -> Error(Nil)
          }
        })
        |> list.filter(fn(id) { !set.contains(unread, id) })
      let extra = list.find(got, fn(id) { !list.contains(expected, id) })
      let missing = list.find(expected, fn(id) { !list.contains(got, id) })
      case got, extra, missing {
        [], _, _ -> Outcome(NotSeen, "no 0x08A5 followed the vacuum")
        _, Ok(id), _ ->
          Outcome(
            Fail,
            "the vacuum took loot id "
              <> int.to_string(id)
              <> ", which it was not expected to take",
          )
        _, _, Ok(id) ->
          Outcome(
            Fail,
            "the vacuum took ["
              <> ids_text(got)
              <> "] and not loot id "
              <> int.to_string(id),
          )
        _, _, _ ->
          case got == expected {
            True ->
              Outcome(
                Pass,
                "the vacuum took [" <> ids_text(got) <> "], in loot-id order",
              )
            False ->
              Outcome(
                Fail,
                "the vacuum took ["
                  <> ids_text(got)
                  <> "], not in loot-id order ["
                  <> ids_text(expected)
                  <> "]",
              )
          }
      }
    }
  }
}

/// The bag message of each of the bot's own 0x08A5 of an item: an item added before it, with
/// reason 15. Cash goes to the purse, so its 0x08A5 has no bag message.
fn bag_outcome(state: State) -> Outcome {
  let of_items =
    list.filter(state.told, fn(told) {
      case told {
        Got(loot_id:, ..) -> !set.contains(state.cash, loot_id)
        Added(..) -> True
      }
    })
  let judged =
    list.fold(of_items, #([], [], 0), fn(kept, told) {
      let #(pending, verdicts, goods) = kept
      case told {
        Added(item_id:, reason:) -> #(
          list.append(pending, [#(item_id, reason)]),
          verdicts,
          goods,
        )
        Got(looter_unit_id:, item_id:, ..)
          if looter_unit_id == state.own_unit_id
        ->
          case list.key_find(pending, item_id) {
            Ok(15) -> #(remove_added(pending, item_id), verdicts, goods + 1)
            Ok(reason) -> #(
              remove_added(pending, item_id),
              list.append(verdicts, [
                "item "
                <> int.to_string(item_id)
                <> " was added for reason "
                <> int.to_string(reason)
                <> ", not 15",
              ]),
              goods,
            )
            Error(Nil) -> #(
              pending,
              list.append(verdicts, [
                "no item "
                <> int.to_string(item_id)
                <> " was added before its 0x08A5",
              ]),
              goods,
            )
          }
        Got(..) -> kept
      }
    })
  case judged {
    #(_, [], 0) ->
      Outcome(NotSeen, "no 0x08A5 of an item of the bot's own came")
    #(_, [], goods) ->
      Outcome(
        Pass,
        int.to_string(goods)
          <> " taken drop(s) had an item added with reason 15 before their 0x08A5",
      )
    #(_, [first, ..], _) -> Outcome(Fail, first)
  }
}

fn remove_added(pending: List(#(Int, Int)), item_id: Int) -> List(#(Int, Int)) {
  case pending {
    [] -> []
    [#(id, _), ..rest] if id == item_id -> rest
    [first, ..rest] -> [first, ..remove_added(rest, item_id)]
  }
}

/// The lines the sitting ends with: the five checks.
pub fn lines(state state: State, now_ms now_ms: Int) -> List(String) {
  let of = fn(check) { outcome(state:, check:, now_ms:) }
  [
    hunt_checks.line("loot notify", of(Notify)),
    hunt_checks.line("loot pickup units", of(Pickups)),
    hunt_checks.line("loot take", of(Take)),
    hunt_checks.line("loot vacuum", of(Vacuum)),
    hunt_checks.line("loot bag message", of(BagMessage)),
  ]
}
