//// The results the rule sends in a 0x03C4 (`genesis_prime/character/friendship/friendship`):
//// the set is exactly the fourteen the add, the note and the removal of a friend, ignore or rival entry need, each
//// with the name and number the client's table gives it. Expected values come from these places.
//// - `lua.FriendshipLib.FriendshipResult`: 0 PlayerNotFound, 1 RealmNotFound, 3
////   PlayerAlreadyFriend, 5 FriendshipNotFound, 10 InvalidNote, 11 MaxFriends, 12 MaxRivals, 13 MaxIgnored, 18 PlayerAlreadyRival, 20 PlayerAlreadyIgnored, 21
////   PlayerOnIgnored, 22 PlayerNotRival, 23 PlayerNotIgnored, 29 CannotInviteSelf.
//// - `opcode.0x3c4`: the result is 6 bits, so a number is 0 to 63.
//// - `FriendsList.ktFriendshipResult`: the client prints a text for each of these fourteen; no other
////   result is one of an add or a removal. The client raises 22 and 23 itself nowhere, so the
////   server's use of them for a removal of a pair not held is a marked guess, and so is its use of 5 for
////   a removal of a friend not held and for a note on a character the player does not list.

import genesis_prime/character/friendship/friendship
import gleam/list
import tools/owned_test

pub fn friendship_results_are_the_named_ones_test() -> Nil {
  use <- owned_test.run(10_000)
  let named = [
    #(friendship.PlayerNotFound, 0),
    #(friendship.RealmNotFound, 1),
    #(friendship.PlayerAlreadyFriend, 3),
    #(friendship.FriendshipNotFound, 5),
    #(friendship.InvalidNote, 10),
    #(friendship.MaxFriends, 11),
    #(friendship.MaxRivals, 12),
    #(friendship.MaxIgnored, 13),
    #(friendship.PlayerAlreadyRival, 18),
    #(friendship.PlayerAlreadyIgnored, 20),
    #(friendship.PlayerOnIgnored, 21),
    #(friendship.PlayerNotRival, 22),
    #(friendship.PlayerNotIgnored, 23),
    #(friendship.CannotInviteSelf, 29),
  ]
  let sent =
    list.map(friendship.refusals(), fn(refusal) {
      #(refusal, friendship.result_number(refusal:))
    })
  assert sent == named
    as "the results the rule sends are exactly the fourteen, each with the number the client's table names it by"
  assert list.all(sent, fn(row) { row.1 >= 0 && row.1 <= 63 })
    as "each fits the 6 bits of the result"
}
