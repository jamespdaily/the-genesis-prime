//// The ask table's two kinds for the add, the retype and the removal of an ignore or rival entry
//// (`character_ask` `Finding` and `Listing`): how each ends when the store gives no answer, when
//// the answer is none the kind asked for, and what an end of the connection does while one is
//// out. Expected values come from these places.
//// - The ask table's own doc: an ask that ends with no answer is `Lost` (reason 8), since the
////   write may have committed and the client never asks again; an answer of another group, from
////   another process or from the map is `NotAsked`, a bug of the server; the end saves the
////   player's place while the ask is out, as it does for any ask of a player in the world.
//// - The client sends no retry of an add (`opcode.0x3b4`), so there is nothing to ask again.

import genesis_prime/character/character_ask.{
  Answered, EndedBeforeAnswer, Finding, Listing, Lost, Mapped, Misdirected,
  NoAnswerInTime, NotAsked, NotRunning, ReadFound, ReadListing, ReadStore,
  StoppedWaiting,
}
import genesis_prime/character/friendship/friendship
import genesis_prime/map/message as map_message
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{None}
import gleam/string
import tools/owned_test

/// The request the kinds carry.
fn a_request() -> friendship.Request {
  friendship.Request(
    name: "Zed Qu",
    mark: friendship.Ignore,
    note: "a note",
    own_realm: 5,
  )
}

/// The kinds of the add, the retype and the removal, with what each is called in a line.
fn kinds() -> List(#(String, character_ask.Kind)) {
  let request = a_request()
  let other = store.character_id(number: 1234)
  [
    #("the find", Finding(then: friendship.AddAs(request:))),
    #("the add", Listing(change: friendship.Add(request:, other:))),
    #(
      "the retype",
      Listing(change: friendship.Retype(
        request:,
        friendship_id: 281_474_976_710_657,
      )),
    ),
    #("the find of a removal", Finding(then: friendship.RemoveAs(request:))),
    #(
      "the removal",
      Listing(change: friendship.Remove(
        request:,
        friendship_id: 281_474_976_710_657,
      )),
    ),
  ]
}

pub fn character_ask_friendship_lost_test() -> Nil {
  use <- owned_test.run(10_000)
  // No answer: the write may have committed, so the connection ends with reason 8 and the next
  // entry reads the rows.
  let lost = [
    #(
      "the store unavailable",
      Answered(answer: store.Unavailable),
      "unavailable",
    ),
    #("the store not running", NotRunning, "not running"),
    #(
      "the store ended before it answered",
      EndedBeforeAnswer,
      "ended before it answered",
    ),
    #("no answer in time", NoAnswerInTime, "no answer in time"),
  ]
  list.each(kinds(), fn(kind_row) {
    let #(which, kind) = kind_row
    list.each(lost, fn(row) {
      let #(name, outcome, cause) = row
      let as_well = which <> ", " <> name
      let assert Lost(text:) = character_ask.next(kind:, outcome:)
        as { as_well <> ": is lost" }
      assert string.contains(text, cause)
        as { as_well <> ": the line says what went wrong" }
      assert string.contains(text, case kind {
        Finding(..) -> "find of a character by name"
        _ -> "write of a friend, ignore or rival entry"
      })
        as { as_well <> ": and which ask it was" }
    })
    // An answer of another group, from the map or from another process is a bug of the server.
    let not_asked = [
      #(
        "an answer of the info",
        Answered(answer: store.ForInfo(store.InfoNotFound)),
      ),
      #(
        "an answer of the items",
        Answered(answer: store.ForItems(store.ItemsSaved)),
      ),
      #(
        "an answer of the binds",
        Answered(answer: store.ForBind(store.BindSaved)),
      ),
      #("an answer of the map", Mapped(answer: map_message.Left)),
      #("an answer of another process", Misdirected),
    ]
    list.each(not_asked, fn(row) {
      let #(name, outcome) = row
      let assert NotAsked(..) = character_ask.next(kind:, outcome:)
        as { which <> ", " <> name <> ": is none the ask asked for" }
      Nil
    })
    // The right group is read with the kind's own data.
    let answer = store.FriendshipSaved(friendship_id: 281_474_976_710_657)
    let assert ReadStore(reading:) =
      character_ask.next(
        kind:,
        outcome: Answered(answer: store.ForFriendships(answer:)),
      )
      as { which <> ": an answer of the friendships is read" }
    assert reading
      == case kind {
        Finding(then:) -> ReadFound(then:, answer:)
        Listing(change:) -> ReadListing(change:, answer:)
        _ -> panic as "the kinds are a find and a write"
      }
      as { which <> ": the reading holds the kind's data and the answer" }
    // The server stopping ends the wait, with no end of the connection by the ask.
    assert character_ask.next(kind:, outcome: StoppedWaiting)
      == character_ask.Stopped
      as { which <> ": a stop ends the wait" }
    // An end of the connection while the ask is out saves the player's place: the player is in
    // the world and the ask's own request does not hold the place.
    assert character_ask.end_saves(kind:)
      as { which <> ": the end of the connection saves the place" }
    assert character_ask.saved_then(kind:) == None
      as { which <> ": the ask is no save of the place" }
  })
}
