//// Which titles the player may show (`title_grant.can_show`). Expected values come from these
//// places.
//// - `0x1403d6d10` (`IsOwnedTitleHeld`): the client holds an owned title only when it is not
////   revoked and, for a row with a lifetime, before its remaining time ends. The client sends
////   0x78E only for an id it holds, and 0 for none.
//// - The CharacterTitle table: a row with a lifetime is not sent in 0x18B (`title_grant.entries`,
////   the store keeps no remaining time), so the client cannot hold it and the server does not
////   show it. 11 rows have a lifetime (ids 4, 5, 6, 7, 8, 11, 12, 13, 14, 15 and 46); ids 1, 2
////   and 3 have none.
//// - The id's range stays with the codec vectors (`title_message_vector_test.gleam`).

import genesis_prime/character/title_grant
import genesis_prime/platform/store/store.{HeldTitle}
import support/character_tables
import tools/owned_test

pub fn a_title_is_shown_only_for_none_or_an_owned_held_title_with_no_lifetime_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let can_show = fn(owned, title_id) {
    title_grant.can_show(tables:, owned:, title_id:)
  }
  assert can_show([], 0) as "id 0 clears the shown title and needs no title"
  assert can_show([HeldTitle(title_id: 1, revoked: False)], 0)
    as "id 0 is accepted whatever the character owns"
  assert can_show([HeldTitle(title_id: 1, revoked: False)], 1)
    as "an owned title with a row and no lifetime is shown"
  assert can_show(
    [
      HeldTitle(title_id: 3, revoked: False),
      HeldTitle(title_id: 1, revoked: False),
    ],
    1,
  )
    as "it is shown whatever else the character owns"
  assert !can_show([HeldTitle(title_id: 1, revoked: True)], 1)
    as "IsOwnedTitleHeld: a revoked title is not held, so it is not shown"
  assert !can_show([], 1) as "a title the character does not own is not shown"
  assert !can_show([HeldTitle(title_id: 3, revoked: False)], 1)
    as "owning another title does not show this one"
  assert !can_show([HeldTitle(title_id: 441, revoked: False)], 441)
    as "an owned id with no CharacterTitle row is not shown"
  assert !can_show([HeldTitle(title_id: 4, revoked: False)], 4)
    as "an owned title whose row has a lifetime is not shown: 0x18B left it out, so the client does not hold it"
}
