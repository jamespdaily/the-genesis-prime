//// Which titles the player may show (`title_grant.can_show`). Expected values come from these
//// places.
//// - `0x1403d6d10` (`IsOwnedTitleHeld`): the client holds an owned title only when it is not
////   revoked and, for a row with a lifetime, before its remaining time ends. The client sends
////   0x78E only for an id it holds, and 0 for none.
//// - The CharacterTitle table: a row with a lifetime is sent in 0x18B with its remaining time while
////   it has any (`title_grant.entries`) and left out when it has run out, so the client holds it
////   exactly then and the server shows it exactly then. 11 rows have a lifetime (ids 4, 5, 6, 7, 8, 11, 12, 13, 14, 15 and 46); ids 1, 2
////   and 3 have none.
//// - The id's range stays with the codec vectors (`title_message_vector_test.gleam`).

import genesis_prime/character/title_grant
import genesis_prime/platform/store/store.{HeldTitle}
import support/character_tables
import tools/owned_test

pub fn a_title_is_shown_only_for_none_or_an_owned_held_title_whose_lifetime_has_not_run_out_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let can_show = fn(owned, title_id) {
    title_grant.can_show(tables:, owned:, title_id:, now_unix_seconds: 1000)
  }
  assert can_show([], 0) as "id 0 clears the shown title and needs no title"
  assert can_show(
    [HeldTitle(title_id: 1, revoked: False, received_unix_seconds: 0)],
    0,
  )
    as "id 0 is accepted whatever the character owns"
  assert can_show(
    [HeldTitle(title_id: 1, revoked: False, received_unix_seconds: 0)],
    1,
  )
    as "an owned title with a row and no lifetime is shown"
  assert can_show(
    [
      HeldTitle(title_id: 3, revoked: False, received_unix_seconds: 0),
      HeldTitle(title_id: 1, revoked: False, received_unix_seconds: 0),
    ],
    1,
  )
    as "it is shown whatever else the character owns"
  assert !can_show(
    [HeldTitle(title_id: 1, revoked: True, received_unix_seconds: 0)],
    1,
  )
    as "IsOwnedTitleHeld: a revoked title is not held, so it is not shown"
  assert !can_show([], 1) as "a title the character does not own is not shown"
  assert !can_show(
    [HeldTitle(title_id: 3, revoked: False, received_unix_seconds: 0)],
    1,
  )
    as "owning another title does not show this one"
  assert !can_show(
    [HeldTitle(title_id: 441, revoked: False, received_unix_seconds: 0)],
    441,
  )
    as "an owned id with no CharacterTitle row is not shown"
  assert !can_show(
    [HeldTitle(title_id: 4, revoked: False, received_unix_seconds: 0)],
    4,
  )
    as "an owned title whose lifetime (120 seconds) ran out before the clock (1000) is not shown: 0x18B left it out, so the client does not hold it"
  assert can_show(
    [HeldTitle(title_id: 4, revoked: False, received_unix_seconds: 900)],
    4,
  )
    as "an owned title whose lifetime has not run out is shown: the client holds it until its end"
  assert !can_show(
    [HeldTitle(title_id: 4, revoked: False, received_unix_seconds: 880)],
    4,
  )
    as "at the end of the lifetime (880 + 120 = 1000) the client holds the title no more (IsOwnedTitleHeld)"
  assert !can_show(
    [HeldTitle(title_id: 4, revoked: True, received_unix_seconds: 900)],
    4,
  )
    as "a revoked title is not shown, whatever time it has left"
}
