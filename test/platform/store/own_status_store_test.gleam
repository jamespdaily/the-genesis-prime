//// The player's own status on the real store, against a migrated database of the test's own.
//// Expected values come from these places.
//// - Migration 0136: one row for each account that set anything, its display name unique without
////   regard to case, a busy reply only with the busy presence, and the block of friend requests
////   a column of the character.
//// - `opcode.0xfe`, `opcode.0x3a6`: the client reads the block from the character's flags and the
////   rest from the account's status, so the block is each character's and the rest the account's.
//// - The store's contract in the doc comments of `store.OwnStatusRequest`: a write changes
////   nothing unless the character is the account's and at the login's epoch.

import genesis_prime/data/message/friendship_presence.{
  Available, Busy, Invisible,
}
import genesis_prime/platform/store/store.{
  type AccountId, type OwnStatus, type SessionEpoch, AccountSocial,
  CharacterLoaded, DisplayNameTaken, ForOwnStatus, ForWorld, GuildId,
  LoadCharacter, OwnStatus, OwnStatusNotHeld, OwnStatusRefused, OwnStatusSaved,
  OwnStatusWrite, SaveAccountSocial, SaveFriendRequestsBlocked,
  SaveHolomarkChoice, SaveNameplateGuild, World,
}
import gleam/option.{None, Some}
import platform/store/account_store_support.{type Store}
import support/character_support
import tools/owned_test

/// What a load of the character gives: the epoch it raised and the status.
fn loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> #(SessionEpoch, OwnStatus) {
  let assert ForWorld(CharacterLoaded(session_epoch:, own_status:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  #(session_epoch, own_status)
}

fn write(
  store store: Store,
  request request: store.OwnStatusRequest,
) -> store.OwnStatusAnswer {
  let assert ForOwnStatus(answer:) =
    account_store_support.ask(store:, request: OwnStatusWrite(request))
    as "a save of the own status is answered as one"
  answer
}

pub fn the_status_is_stored_and_loaded_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let stranger =
    character_support.insert(
      pool: store.pool,
      account: other,
      name: "Cy Dee",
      class_id: 1,
      path: 2,
    )

  // No row is the defaults.
  let #(epoch, status) = loaded(store:, account:, character_id: mine)
  assert status == store.no_own_status

  let social =
    AccountSocial(
      display_name: Some("Émile"),
      public_note: "A note",
      presence: Busy,
      ignores_strangers: True,
      busy_reply: Some("Later"),
    )
  let save = fn(account, character_id, epoch, social) {
    write(
      store:,
      request: SaveAccountSocial(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
        social:,
      ),
    )
  }
  assert save(account, mine, epoch, social) == OwnStatusSaved
  let #(newer, status) = loaded(store:, account:, character_id: mine)
  assert status
    == OwnStatus(
      social:,
      friend_requests_blocked: False,
      holomark: store.no_holomark_choice,
      nameplate_guild: None,
    )

  // The row is the account's: the other character of it loads the same.
  let #(_, status) = loaded(store:, account:, character_id: theirs)
  assert status.social == social

  // A login that is not the character's newest changes nothing, nor does another account's.
  let changed = AccountSocial(..social, public_note: "Changed")
  assert save(account, mine, epoch, changed) == OwnStatusNotHeld
  assert save(other, mine, newer, changed) == OwnStatusNotHeld
  let #(epoch, status) = loaded(store:, account:, character_id: mine)
  assert status.social == social

  // A row the table refuses is named by its check.
  assert save(
      account,
      mine,
      epoch,
      AccountSocial(..social, presence: Available),
    )
    == OwnStatusRefused("account_social_busy_reply_is_of_busy")

  // A display name is taken without regard to case, and a second row is not made.
  let #(others, _) = loaded(store:, account: other, character_id: stranger)
  assert save(
      other,
      stranger,
      others,
      AccountSocial(
        ..store.no_own_status.social,
        display_name: Some("émile"),
        presence: Invisible,
      ),
    )
    == DisplayNameTaken
  let #(_, status) = loaded(store:, account: other, character_id: stranger)
  assert status == store.no_own_status

  // The block is the character's own.
  let block = fn(epoch, blocked) {
    write(
      store:,
      request: SaveFriendRequestsBlocked(
        account_id: account,
        character_id: store.character_id(mine),
        session_epoch: epoch,
        blocked:,
      ),
    )
  }
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  assert block(epoch, True) == OwnStatusSaved
  let #(newer, status) = loaded(store:, account:, character_id: mine)
  assert status
    == OwnStatus(
      social:,
      friend_requests_blocked: True,
      holomark: store.no_holomark_choice,
      nameplate_guild: None,
    )
  let #(_, status) = loaded(store:, account:, character_id: theirs)
  assert status.friend_requests_blocked == False
  assert block(epoch, False) == OwnStatusNotHeld
  assert block(newer, False) == OwnStatusSaved
  let #(_, status) = loaded(store:, account:, character_id: mine)
  assert status.friend_requests_blocked == False

  // A row with nothing set holds no name, note or reply.
  let #(epoch, _) = loaded(store:, account:, character_id: mine)
  let empty =
    AccountSocial(
      display_name: None,
      public_note: "",
      presence: Available,
      ignores_strangers: False,
      busy_reply: None,
    )
  assert save(account, mine, epoch, empty) == OwnStatusSaved
  let #(_, status) = loaded(store:, account:, character_id: mine)
  assert status.social == empty

  account_store_support.stop(store)
}

pub fn character_holomark_choice_survives_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let #(epoch, status) = loaded(store:, account:, character_id: mine)
  assert status.holomark == store.no_holomark_choice

  let choice =
    store.HolomarkChoice(
      left_hidden: True,
      right_hidden: False,
      back_hidden: True,
      near: True,
    )
  let save = fn(epoch, choice) {
    write(
      store:,
      request: SaveHolomarkChoice(
        account_id: account,
        character_id: store.character_id(mine),
        session_epoch: epoch,
        choice:,
      ),
    )
  }
  assert save(epoch, choice) == OwnStatusSaved
  let #(_, status) = loaded(store:, account:, character_id: mine)
  assert status == OwnStatus(..store.no_own_status, holomark: choice)
    as "the choice is the character's, and nothing else changes"
  let #(_, status) = loaded(store:, account:, character_id: theirs)
  assert status.holomark == store.no_holomark_choice
    as "the other character has its own"

  // A login that is not the character's newest changes nothing.
  assert save(epoch, store.no_holomark_choice) == OwnStatusNotHeld
  let #(_, status) = loaded(store:, account:, character_id: mine)
  assert status.holomark == choice

  account_store_support.stop(store)
}

pub fn character_nameplate_pick_survives_a_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, mine, theirs) =
    account_store_support.two_characters(store:, class_id: 1)
  let #(epoch, status) = loaded(store:, account:, character_id: mine)
  assert status.nameplate_guild == None

  let save = fn(epoch, guild) {
    write(
      store:,
      request: SaveNameplateGuild(
        account_id: account,
        character_id: store.character_id(mine),
        session_epoch: epoch,
        guild: GuildId(guild),
      ),
    )
  }
  assert save(epoch, 7) == OwnStatusSaved
  let #(_, status) = loaded(store:, account:, character_id: mine)
  assert status
    == OwnStatus(..store.no_own_status, nameplate_guild: Some(GuildId(7)))
    as "the pick is the character's, and nothing else changes"
  let #(_, status) = loaded(store:, account:, character_id: theirs)
  assert status.nameplate_guild == None as "the other character has its own"

  // A login that is not the character's newest changes nothing.
  assert save(epoch, 8) == OwnStatusNotHeld
  let #(_, status) = loaded(store:, account:, character_id: mine)
  assert status.nameplate_guild == Some(GuildId(7))

  account_store_support.stop(store)
}
