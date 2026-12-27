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
import genesis_prime/platform/store/store
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/visit_support
import tools/owned_test

pub fn who_may_enter_follows_the_level_and_the_link_test() -> Nil {
  use <- owned_test.run(10_000)
  let home = visit_support.home(residence: visit_support.yard())
  let other = store.character_id(42)
  let owner = #("the owner", home.owner, None)
  let roommate = #("a roommate", other, Some(Roommate))
  let account = #("an account link", other, Some(Account))
  let neighbour = #("a neighbour", other, Some(Normal))
  let stranger = #("a stranger", other, None)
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
          let #(_, reader, link) = who
          privacy.may_enter(home:, reader:, ignored: False, level:, link:)
        })
      assert entered == expected as string.inspect(level)
      list.each([roommate, neighbour, stranger], fn(who) {
        let #(name, reader, link) = who
        assert privacy.may_enter(home:, reader:, ignored: True, level:, link:)
          == Error(27)
          as { name <> " whom the owner ignores, whatever the level" }
      })
    },
  )
}
