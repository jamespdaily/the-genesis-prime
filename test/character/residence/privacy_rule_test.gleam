//// Who may enter a home (`privacy.may_enter`). Expected values come from the names of the
//// client's levels (`opcode.0xc9`: Public, NeighborsOnly, RoommatesOnly, Private) and the
//// neighbour levels (`HousingLib.NeighborPermissionLevel`: 0 Normal, 1 Roommate, 2 Account);
//// which level lets whom in follows those names, a marked guess. 26 is "residence is private"
//// and 27 "is ignoring you" (`HousingLib.HousingResult.visit`).

import genesis_prime/character/residence/privacy
import genesis_prime/data/message/neighbour_level.{Account, Normal, Roommate}
import genesis_prime/data/message/residence_privacy_level.{
  NeighborsOnly, Private, Public, RoommatesOnly,
}
import gleam/list
import gleam/option.{None, Some}
import tools/owned_test

pub fn who_may_enter_follows_the_level_and_the_link_test() -> Nil {
  use <- owned_test.run(10_000)
  let owner = #("the owner", True, None)
  let roommate = #("a roommate", False, Some(Roommate))
  let account = #("an account link", False, Some(Account))
  let neighbour = #("a neighbour", False, Some(Normal))
  let stranger = #("a stranger", False, None)
  let yes = Ok(Nil)
  let no = Error(26)
  list.each(
    [
      #(Public, [yes, yes, yes, yes, yes]),
      #(NeighborsOnly, [yes, yes, yes, yes, no]),
      #(RoommatesOnly, [yes, yes, yes, no, no]),
      #(Private, [yes, no, no, no, no]),
    ],
    fn(row) {
      let #(level, expected) = row
      let entered =
        list.map([owner, roommate, account, neighbour, stranger], fn(who) {
          let #(_, owns, link) = who
          privacy.may_enter(owner: owns, ignored: False, level:, link:)
        })
      assert entered == expected as { "a level of the table" }
      list.each([roommate, neighbour, stranger], fn(who) {
        let #(name, owns, link) = who
        assert privacy.may_enter(owner: owns, ignored: True, level:, link:)
          == Error(27)
          as { name <> " whom the owner ignores, whatever the level" }
      })
    },
  )
}
