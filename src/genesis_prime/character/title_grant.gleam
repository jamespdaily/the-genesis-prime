//// A character's owned titles: whether a grant of a CharacterTitle is made, the set after it,
//// and the entries a play sends the client (0x18B).
////
//// The client holds an owned title only when `IsOwnedTitleHeld` (0x1403d6d10) says so: not
//// revoked, and for a row with a lifetime (`lifeTimeSeconds` above 0), while its clock is below
//// the receive time plus the remaining time (`opcode.0x18b.remaining_unit`). A title with no
//// lifetime is always held. The store keeps the time a title was received; a play sends the
//// time left from the moment it is built, and leaves out a title whose lifetime has run out.
////
//// Open: the client's check also needs `scheduleId` 0 or the entry's scheduled word above 0; `entries`
//// sends `scheduled: 0` and no CharacterTitle row has a scheduleId today (0 of 427 rows), so a row
//// with one would be offered and then held as not owned by the client.

import genesis_prime/data/gap
import genesis_prime/data/message/owned_title_entry.{
  type OwnedTitleEntry, OwnedTitleEntry,
}
import genesis_prime/data/table/character_title
import genesis_prime/data/table/id.{CharacterTitleId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store.{type HeldTitle, HeldTitle}
import gleam/bool
import gleam/int
import gleam/list
import gleam/result

/// What a grant of a title does.
pub type Decision {
  /// The title is a CharacterTitle row that the character does not own: it is saved. A row with
  /// a lifetime is granted as any other: the client counts the lifetime from the message that
  /// adds the entry (`opcode.0x18a.alert_text`).
  Granted
  /// The character owns the title already, revoked or not: nothing is saved or sent. That a
  /// revoked title stays revoked when it is granted again is the server's guess: the client's
  /// 0x18A add path clears the revoked word of an entry it holds.
  AlreadyOwned
  /// The CharacterTitle table has no row with the id.
  NoSuchTitle
}

/// Why a title is left out of the entries and not shown.
pub type Refusal {
  NoRow
  /// The row has a lifetime of `seconds` and it has run out.
  Expired(seconds: Int)
}

/// The milliseconds the client's entry for `title` carries when the play is built at
/// `now_unix_seconds`: 0 for a title whose row has no lifetime, the time left until the receipt
/// plus the lifetime for one that has, at most the lifetime (a receipt later than the clock, which
/// a clock stepped back makes, does not lengthen it); otherwise why the title is left out (no row,
/// or a lifetime that ran out at the end second, which the client's strict clock check does not hold).
fn remaining_milliseconds(
  tables tables: table_store.Tables,
  title title: HeldTitle,
  now_unix_seconds now_unix_seconds: Int,
) -> Result(Int, Refusal) {
  case character_title.get(tables:, id: CharacterTitleId(title.title_id)) {
    Error(Nil) -> Error(NoRow)
    Ok(row) if row.life_time_seconds > 0 -> {
      let left =
        int.min(
          title.received_unix_seconds + row.life_time_seconds - now_unix_seconds,
          row.life_time_seconds,
        )
      case left > 0 {
        True -> Ok(left * 1000)
        False -> Error(Expired(seconds: row.life_time_seconds))
      }
    }
    Ok(_) -> Ok(0)
  }
}

/// What a grant of the title `title_id` does for a character that owns `owned`: the table
/// decides first, so a title with no row is refused whether or not it is held.
pub fn decide(
  tables tables: table_store.Tables,
  owned owned: List(HeldTitle),
  title_id title_id: Int,
) -> Decision {
  case character_title.get(tables:, id: CharacterTitleId(title_id)) {
    Error(Nil) -> NoSuchTitle
    Ok(_) ->
      case holds(owned:, title_id:) {
        True -> AlreadyOwned
        False -> Granted
      }
  }
}

/// Whether the player may show the title `title_id` (0x078E): 0 shows none, and any other id is
/// shown only when it is owned, not revoked, and its row has no lifetime or one that has not run
/// out at `now_unix_seconds` (`IsOwnedTitleHeld` 0x1403d6d10, which the owned titles of 0x18B
/// follow). Only the choice is judged: a title shown and later revoked stays shown (see `gaps`).
/// Open: the scheduleId clause of the client's check is not judged (see the module doc; 0 of 427 rows have one).
pub fn can_show(
  tables tables: table_store.Tables,
  owned owned: List(HeldTitle),
  title_id title_id: Int,
  now_unix_seconds now_unix_seconds: Int,
) -> Bool {
  use <- bool.guard(when: title_id == 0, return: True)
  case list.find(owned, fn(held) { held.title_id == title_id }) {
    Ok(held) ->
      !held.revoked
      && result.is_ok(remaining_milliseconds(
        tables:,
        title: held,
        now_unix_seconds:,
      ))
    Error(Nil) -> False
  }
}

fn holds(owned owned: List(HeldTitle), title_id title_id: Int) -> Bool {
  list.any(owned, fn(held) { held.title_id == title_id })
}

/// The owned set with the title `title_id` added, not revoked, in id order, or as it was when it
/// holds the id already.
pub fn with_title(
  owned owned: List(HeldTitle),
  title_id title_id: Int,
  received_unix_seconds received_unix_seconds: Int,
) -> List(HeldTitle) {
  use <- bool.guard(when: holds(owned:, title_id:), return: owned)
  list.sort(
    [HeldTitle(title_id:, revoked: False, received_unix_seconds:), ..owned],
    fn(a, b) { int.compare(a.title_id, b.title_id) },
  )
}

/// What a revoke of the title `title_id` does for a character that owns `owned`.
pub type Revocation {
  /// The title is owned and not revoked: the store is asked and 0x18A is sent with the revoked bit.
  Revokes
  /// The character does not own the title: nothing is asked or sent.
  NotOwned
  /// The title is owned and revoked already: nothing is asked or sent.
  AlreadyRevoked
}

pub fn revocation(
  owned owned: List(HeldTitle),
  title_id title_id: Int,
) -> Revocation {
  case list.find(owned, fn(held) { held.title_id == title_id }) {
    Error(Nil) -> NotOwned
    Ok(HeldTitle(revoked: True, ..)) -> AlreadyRevoked
    Ok(_) -> Revokes
  }
}

/// The owned set with the title `title_id` marked revoked, or as it was when it is not owned.
pub fn with_revoked(
  owned owned: List(HeldTitle),
  title_id title_id: Int,
) -> List(HeldTitle) {
  list.map(owned, fn(held) {
    case held.title_id == title_id {
      True -> HeldTitle(..held, revoked: True)
      False -> held
    }
  })
}

/// The entries of 0x18B for the owned set, and the ids it leaves out, each with its reason.
pub type Entries {
  Entries(sent: List(OwnedTitleEntry), left_out: List(#(Int, Refusal)))
}

/// The reason a title is left out, in words.
pub fn refusal_text(refusal refusal: Refusal) -> String {
  case refusal {
    NoRow -> "it has no CharacterTitle row"
    Expired(seconds:) ->
      "its CharacterTitle row has a lifetime of "
      <> int.to_string(seconds)
      <> " seconds and it has run out"
  }
}

/// The entries a play sends for what the store holds at `now_unix_seconds`: the titles with a
/// row whose lifetime has not run out, in the saved order, each with its remaining time in
/// milliseconds (0 for a title with no lifetime), and the ids of the others with their reasons.
/// The scheduled bit is 0: no CharacterTitle row has a scheduleId (`IsOwnedTitleHeld`).
pub fn entries(
  tables tables: table_store.Tables,
  held held: List(HeldTitle),
  now_unix_seconds now_unix_seconds: Int,
) -> Entries {
  let judged =
    list.map(held, fn(title) {
      #(title, remaining_milliseconds(tables:, title:, now_unix_seconds:))
    })
  Entries(
    sent: list.filter_map(judged, fn(judgment) {
      case judgment {
        #(title, Ok(remaining_time)) ->
          Ok(OwnedTitleEntry(
            title_id: title.title_id,
            revoked: case title.revoked {
              True -> 1
              False -> 0
            },
            scheduled: 0,
            remaining_time:,
          ))
        #(_, Error(_)) -> Error(Nil)
      }
    }),
    left_out: list.filter_map(judged, fn(judgment) {
      case judgment {
        #(_, Ok(_)) -> Error(Nil)
        #(title, Error(refusal)) -> Ok(#(title.title_id, refusal))
      }
    }),
  )
}

/// What titles do not do, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Titles",
      missing: "a shown title that is later revoked or expires: nothing takes it off the unit, so it stays shown until the player chooses again, and a login shows the saved title whatever the owned set holds",
    ),
    gap.Entry(
      area: "Titles",
      missing: "a grant of a title the character owns, revoked or not: the server sends nothing and a development command tells the player the title is held",
    ),
    gap.Entry(
      area: "Titles",
      missing: "a title whose lifetime ran out is not granted again: the stored row stays and the server sends no 0x18A for it, so it is left out of every list",
    ),
  ]
}
