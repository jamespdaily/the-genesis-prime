//// The requests of the account friends on the real store, against a migrated database of the
//// test's own (`test/support/database_support.gleam`). Expected values come from the store's
//// contract in the doc comments of `AccountFriendsRequest` and `AccountFriendsAnswer`
//// (`genesis_prime/platform/store/store`) and from the tables of the account friends and their
//// invites (`priv/migrations`). The limits the tests give are the request's own, so a count
//// that reaches one is the statement's. The addresses and names are made up.

import genesis_prime/character/friendship/account_friends
import genesis_prime/platform/store/store.{
  type AccountFriendsAnswer, type AccountFriendsRequest, type AccountId,
}
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{Some}
import gleam/string
import platform/store/account_store_support.{type Store}
import pog
import support/character_support
import support/game_wire_support
import tools/open_wait
import tools/owned_test

/// The least ids the three tables give: a character's friendship (`0074`), an account's
/// friendship and an account friend invite.
const first_character_friendship = 281_474_976_710_656

const first_friendship = 562_949_953_421_312

const first_invite = 1_125_899_906_842_624

const week = 604_800

/// An account and its two characters.
type Side {
  Side(
    account: AccountId,
    first: Int,
    second: Int,
    names: List(String),
    login: String,
  )
}

/// An account of the address `tag`@example.test with the characters "`tag` One" and
/// "`tag` Two".
fn side(store store: Store, tag tag: String) -> Side {
  let login = string.lowercase(tag) <> "@example.test"
  let account = account_store_support.insert_account(store:, login_name: login)
  let names = [tag <> " One", tag <> " Two"]
  let assert [first, second] =
    list.map(names, fn(name) {
      character_support.insert(
        pool: store.pool,
        account:,
        name:,
        class_id: 1,
        path: 2,
      )
    })
  Side(account:, first:, second:, names:, login:)
}

/// The acting character under a new login.
fn actor(
  store store: Store,
  account account: AccountId,
  character character: Int,
) -> store.AcceptParty {
  let character_id = store.character_id(character)
  store.AcceptParty(
    account_id: account,
    character_id:,
    session_epoch: account_store_support.login_epoch(
      store:,
      account:,
      character_id:,
    ),
  )
}

fn acting(store store: Store, side side: Side) -> store.AcceptParty {
  actor(store:, account: side.account, character: side.first)
}

fn ask(
  store store: Store,
  request request: AccountFriendsRequest,
) -> AccountFriendsAnswer {
  let assert store.ForAccountFriends(answer:) =
    account_store_support.ask(store:, request: store.AccountFriends(request:))
    as "a request of the account friends is answered as one"
  answer
}

fn invite(
  store store: Store,
  actor actor: store.AcceptParty,
  invitee invitee: store.AccountInvitee,
) -> store.AccountInviteCase {
  let assert store.AccountInviteJudged(judged:, ..) =
    ask(store:, request: request(actor:, invitee:))
    as "an invite is judged"
  judged
}

fn request(
  actor actor: store.AcceptParty,
  invitee invitee: store.AccountInvitee,
) -> AccountFriendsRequest {
  limited(actor:, invitee:, friend_limit: 100, invite_limit: 10)
}

fn limited(
  actor actor: store.AcceptParty,
  invitee invitee: store.AccountInvitee,
  friend_limit friend_limit: Int,
  invite_limit invite_limit: Int,
) -> AccountFriendsRequest {
  store.InviteAccountFriend(
    actor:,
    invitee:,
    note: "hello",
    friend_limit:,
    invite_limit:,
    wait_seconds: week,
  )
}

fn by_email(side side: Side) -> store.AccountInvitee {
  store.InviteeByEmail(email: side.login)
}

/// The invitee named by the `name`th of the side's characters.
fn by_name(name name: String) -> store.AccountInvitee {
  store.InviteeByName(folded_name: string.lowercase(name))
}

fn list_of(
  store store: Store,
  account account: AccountId,
) -> #(List(store.AccountFriend), List(store.AccountInvite)) {
  let assert store.AccountFriendsListed(friends:, invites:) =
    ask(store:, request: store.LoadAccountFriends(account_id: account))
    as "a load lists the account's friends and invites"
  #(friends, invites)
}

/// The one invite waiting for the account.
fn waiting(
  store store: Store,
  account account: AccountId,
) -> store.AccountInvite {
  let assert [invite] = list_of(store:, account:).1 as "one invite waits"
  invite
}

fn accept(
  store store: Store,
  actor actor: store.AcceptParty,
  invite invite: store.AccountInvite,
  friend_limit friend_limit: Int,
) -> AccountFriendsAnswer {
  ask(
    store:,
    request: store.AcceptAccountInvite(
      actor:,
      invite_id: invite.invite_id,
      inviter: invite.account_id,
      friend_limit:,
    ),
  )
}

/// Makes `from` and `to` friends by an invite and its accept.
fn befriend(store store: Store, from from: Side, to to: Side) -> Nil {
  let assert store.JudgedStored =
    invite(store:, actor: acting(store:, side: from), invitee: by_email(to))
  let actor = acting(store:, side: to)
  let assert [asking] =
    list.filter(list_of(store:, account: to.account).1, fn(invite) {
      invite.account_id == from.account
    })
    as "the invite of the inviter waits"
  let assert store.AccountInviteAccepted(..) =
    accept(store:, actor:, invite: asking, friend_limit: 100)
    as "the invite was accepted"
  Nil
}

fn execute(store store: Store, sql sql: String, ids ids: List(Int)) -> Nil {
  let query =
    list.fold(ids, pog.query(sql), fn(query, id) {
      pog.parameter(query, pog.int(id))
    })
  let assert Ok(_) = pog.execute(query, store.pool) as "the statement ran"
  Nil
}

fn number(store store: Store, sql sql: String) -> Int {
  let assert Ok(pog.Returned(rows: [value], ..)) =
    pog.query(sql)
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the query answers one number"
  value
}

fn rows(store store: Store, table table: String) -> Int {
  number(store:, sql: "select count(*) from account." <> table)
}

/// Every waiting invite is past its end.
fn run_out(store store: Store) -> Nil {
  execute(
    store:,
    sql: "update account.account_friend_invite set expires_at = now() - interval '1 second'",
    ids: [],
  )
}

/// Both asks run at once; their answers in the order they arrived.
fn at_once(
  store store: Store,
  requests requests: List(AccountFriendsRequest),
) -> List(AccountFriendsAnswer) {
  let answers = process.new_subject()
  list.each(requests, fn(request) {
    process.spawn(fn() { process.send(answers, ask(store:, request:)) })
  })
  list.map(requests, fn(_) {
    open_wait.received(from: answers, what: "an answer of the two writes")
  })
}

pub fn account_friends_are_stored_in_pairs_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 4)
  let ann = side(store:, tag: "Ann")
  let bob = side(store:, tag: "Bob")

  // An accept makes the two rows, takes the invite and answers the inviter's characters.
  let assert store.JudgedStored =
    invite(store:, actor: acting(store:, side: ann), invitee: by_email(bob))
  let asking = waiting(store:, account: bob.account)
  assert asking.account_id == ann.account
  assert asking.note == "hello"
  assert asking.seen == False
  assert asking.invite_id >= first_invite
  assert asking.milliseconds_left > { week - 60 } * 1000
  let bob_actor = acting(store:, side: bob)
  let assert store.AccountInviteAccepted(other_names:) =
    accept(store:, actor: bob_actor, invite: asking, friend_limit: 100)
  assert list.sort(other_names, string.compare) == ann.names
  let assert #([of_ann], []) = list_of(store:, account: ann.account)
  let assert #([of_bob], []) = list_of(store:, account: bob.account)
  assert of_ann.account_id == bob.account
  assert of_bob.account_id == ann.account
  assert of_ann.friendship_id != of_bob.friendship_id
  assert of_ann.friendship_id >= first_friendship
  assert of_ann.friendship_id < first_invite
  assert of_ann.public_note == ""
  let assert Some(_) = of_ann.last_played_unix_ms
  assert rows(store:, table: "account_friendship") == 2

  // The same accept sent again finds no invite.
  assert accept(store:, actor: bob_actor, invite: asking, friend_limit: 100)
    == store.AccountInviteMissing

  // The ids of the three stored kinds of friendship and invite are never equal.
  let assert Ok(character_friendship) =
    account_store_support.plant_friendship(
      pool: store.pool,
      character_id: ann.first,
      other_character_id: bob.first,
      friendship_type: 0,
      note: "",
    )
  assert character_friendship >= first_character_friendship
  assert character_friendship < first_friendship

  // The name shown: the nickname, else the character saved last; with no character, the
  // nickname or a fixed name.
  execute(
    store:,
    sql: "update \"character\".character set last_saved_at = now() - interval '1 day' where character_id = $1",
    ids: [bob.first],
  )
  let assert #([friend], _) = list_of(store:, account: ann.account)
  assert friend.name == "Bob Two"
  execute(
    store:,
    sql: "insert into account.account_social (account_id, display_name, public_note) values ($1, 'Robert', 'about me')",
    ids: [game_wire_support.account_number(bob.account)],
  )
  let assert #([friend], _) = list_of(store:, account: ann.account)
  assert #(friend.name, friend.public_note) == #("Robert", "about me")
  list.each([bob.first, bob.second], fn(character) {
    let assert store.ForSelect(store.Deleted(store.CharacterDeleted)) =
      account_store_support.ask(
        store:,
        request: store.Select(store.DeleteCharacter(
          account_id: bob.account,
          character_id: store.character_id(character),
        )),
      )
    Nil
  })
  let assert #([friend], _) = list_of(store:, account: ann.account)
  assert friend.name == "Robert" as "the friend stays with no character"
  execute(
    store:,
    sql: "delete from account.account_social where account_id = $1",
    ids: [game_wire_support.account_number(bob.account)],
  )
  let assert #([friend], _) = list_of(store:, account: ann.account)
  assert friend.name == "Account Friend"

  // Two removals at once, one from each side: one removes both rows, the other finds none.
  let cat = side(store:, tag: "Cat")
  let dan = side(store:, tag: "Dan")
  befriend(store:, from: cat, to: dan)
  let assert #([cats], _) = list_of(store:, account: cat.account)
  let assert #([dans], _) = list_of(store:, account: dan.account)
  let answers =
    at_once(store:, requests: [
      store.RemoveAccountFriend(
        actor: acting(store:, side: cat),
        friendship_id: cats.friendship_id,
        friend: dan.account,
      ),
      store.RemoveAccountFriend(
        actor: acting(store:, side: dan),
        friendship_id: dans.friendship_id,
        friend: cat.account,
      ),
    ])
  assert list.count(answers, fn(answer) { answer == store.AccountFriendMissing })
    == 1
  assert list.count(answers, fn(answer) {
      case answer {
        store.AccountFriendRemoved(..) -> True
        _ -> False
      }
    })
    == 1
  assert list_of(store:, account: cat.account).0 == []
  assert list_of(store:, account: dan.account).0 == []

  // A removal and an accept at once: both finish, and each leaves its rows whole.
  befriend(store:, from: cat, to: dan)
  let eve = side(store:, tag: "Eve")
  let assert store.JudgedStored =
    invite(store:, actor: acting(store:, side: eve), invitee: by_email(dan))
  let from_eve = waiting(store:, account: dan.account)
  let assert #([cats], _) = list_of(store:, account: cat.account)
  let answers =
    at_once(store:, requests: [
      store.RemoveAccountFriend(
        actor: acting(store:, side: cat),
        friendship_id: cats.friendship_id,
        friend: dan.account,
      ),
      store.AcceptAccountInvite(
        actor: acting(store:, side: dan),
        invite_id: from_eve.invite_id,
        inviter: eve.account,
        friend_limit: 100,
      ),
    ])
  assert list.length(answers) == 2
  assert list.map(list_of(store:, account: dan.account).0, fn(friend) {
      friend.account_id
    })
    == [eve.account]
  assert list_of(store:, account: cat.account).0 == []

  // A full list on either side keeps the invite and makes no row.
  let fay = side(store:, tag: "Fay")
  let assert store.JudgedStored =
    invite(store:, actor: acting(store:, side: fay), invitee: by_email(dan))
  let from_fay = waiting(store:, account: dan.account)
  let dan_actor = acting(store:, side: dan)
  assert accept(store:, actor: dan_actor, invite: from_fay, friend_limit: 1)
    == store.AccountInviteOwnFull
  let gus = side(store:, tag: "Gus")
  let assert store.JudgedStored =
    invite(store:, actor: acting(store:, side: eve), invitee: by_email(gus))
  assert accept(
      store:,
      actor: acting(store:, side: gus),
      invite: waiting(store:, account: gus.account),
      friend_limit: 1,
    )
    == store.AccountInviteInviterFull
  assert waiting(store:, account: dan.account).invite_id == from_fay.invite_id
  assert waiting(store:, account: gus.account).account_id == eve.account
  assert list_of(store:, account: gus.account).0 == []

  // Two accepts at once that would pass the limit: one is accepted, the other refused.
  let hal = side(store:, tag: "Hal")
  let ida = side(store:, tag: "Ida")
  let jay = side(store:, tag: "Jay")
  list.each([ida, jay], fn(from) {
    let assert store.JudgedStored =
      invite(store:, actor: acting(store:, side: from), invitee: by_email(hal))
    Nil
  })
  let hal_actor = acting(store:, side: hal)
  let answers =
    at_once(
      store:,
      requests: list.map(list_of(store:, account: hal.account).1, fn(invite) {
        store.AcceptAccountInvite(
          actor: hal_actor,
          invite_id: invite.invite_id,
          inviter: invite.account_id,
          friend_limit: 1,
        )
      }),
    )
  assert list.count(answers, fn(answer) { answer == store.AccountInviteOwnFull })
    == 1
  assert list.length(list_of(store:, account: hal.account).0) == 1

  // A write of an old login changes nothing once a new one has entered.
  let old = acting(store:, side: hal)
  let _new = acting(store:, side: hal)
  let assert #([hals], _) = list_of(store:, account: hal.account)
  assert ask(
      store:,
      request: store.RemoveAccountFriend(
        actor: old,
        friendship_id: hals.friendship_id,
        friend: hals.account_id,
      ),
    )
    == store.AccountFriendsNotHeld
  assert ask(store:, request: request(actor: old, invitee: by_email(gus)))
    == store.AccountFriendsNotHeld
  assert list.length(list_of(store:, account: hal.account).0) == 1

  // An invite past its end is not listed, and its accept deletes it and makes no row.
  let kim = side(store:, tag: "Kim")
  let assert store.JudgedStored =
    invite(store:, actor: acting(store:, side: ida), invitee: by_email(kim))
  let asking = waiting(store:, account: kim.account)
  run_out(store:)
  assert list_of(store:, account: kim.account) == #([], [])
  assert accept(
      store:,
      actor: acting(store:, side: kim),
      invite: asking,
      friend_limit: 100,
    )
    == store.AccountInviteRanOut
  assert list_of(store:, account: kim.account) == #([], [])

  // A deleted account's rows go with it, on both sides.
  let lee =
    account_store_support.insert_account(store:, login_name: "lee@example.test")
  execute(
    store:,
    sql: "insert into account.account_friendship (account_id, friend_account_id) values ($1, $2), ($2, $1)",
    ids: [
      game_wire_support.account_number(kim.account),
      game_wire_support.account_number(lee),
    ],
  )
  execute(
    store:,
    sql: "insert into account.account_friend_invite (inviter_account_id, invitee_account_id, expires_at) values ($1, $2, now() + interval '1 day')",
    ids: [
      game_wire_support.account_number(lee),
      game_wire_support.account_number(ida.account),
    ],
  )
  execute(
    store:,
    sql: "delete from account.account where account_id = $1",
    ids: [game_wire_support.account_number(lee)],
  )
  assert list_of(store:, account: kim.account).0 == []
  assert number(
      store:,
      sql: "select count(*) from account.account_friend_invite where inviter_account_id = "
        <> int.to_string(game_wire_support.account_number(lee)),
    )
    == 0
  account_store_support.stop(store)
}

/// What the invited account holds before an invite, by a name for the failure.
type Setup {
  Setup(which: String, prepare: fn(Store, Side, Side) -> Nil)
}

fn mark(
  store store: Store,
  from from: Int,
  about about: Int,
  kind kind: Int,
) -> Nil {
  let assert Ok(_) =
    account_store_support.plant_friendship(
      pool: store.pool,
      character_id: from,
      other_character_id: about,
      friendship_type: kind,
      note: "",
    )
    as "the entry was planted"
  Nil
}

fn block(store store: Store, character character: Int) -> Nil {
  execute(
    store:,
    sql: "update \"character\".character set friend_requests_blocked = true where character_id = $1",
    ids: [character],
  )
}

fn ignore_strangers(store store: Store, account account: AccountId) -> Nil {
  execute(
    store:,
    sql: "insert into account.account_social (account_id, ignores_strangers) values ($1, true)",
    ids: [game_wire_support.account_number(account)],
  )
}

pub fn account_invites_are_stored_once_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 4)
  let ann = side(store:, tag: "Ann")
  let ann_actor = acting(store:, side: ann)
  let judged = fn(invitee) { invite(store:, actor: ann_actor, invitee:) }

  // Nobody has the name, the id or the address.
  list.each(
    [
      store.InviteeByEmail(email: "nobody@example.test"),
      store.InviteeByName(folded_name: "no body"),
      store.InviteeByCharacter(character_id: store.character_id(999_999)),
    ],
    fn(invitee) {
      assert judged(invitee) == store.JudgedNobodyFound
    },
  )
  // The player's own account, by its address and by another of its characters.
  assert judged(by_email(ann)) == store.JudgedOwnAccount
  assert judged(by_name("Ann Two")) == store.JudgedOwnAccount
  assert rows(store:, table: "account_friend_invite") == 0

  // A stored invite answers the invited account's characters, whatever the case of the address.
  let bob = side(store:, tag: "Bob")
  let assert store.AccountInviteJudged(judged: store.JudgedStored, other_names:) =
    ask(
      store:,
      request: request(
        actor: ann_actor,
        invitee: store.InviteeByEmail(email: "BOB@Example.TEST"),
      ),
    )
  assert list.sort(other_names, string.compare) == bob.names
  assert waiting(store:, account: bob.account).account_id == ann.account

  // An invite waits between the two, either way.
  assert judged(by_email(bob)) == store.JudgedInviteWaits
  assert invite(
      store:,
      actor: acting(store:, side: bob),
      invitee: by_email(ann),
    )
    == store.JudgedInviteWaits
  assert rows(store:, table: "account_friend_invite") == 1

  // One that ran out makes room for the next, under a new id.
  let old = waiting(store:, account: bob.account)
  run_out(store:)
  assert judged(by_email(bob)) == store.JudgedStored
  assert rows(store:, table: "account_friend_invite") == 1
  assert waiting(store:, account: bob.account).invite_id > old.invite_id

  // Both invite each other at once: one row, and the other reads that an invite waits.
  let cat = side(store:, tag: "Cat")
  let dan = side(store:, tag: "Dan")
  let answers =
    at_once(store:, requests: [
      request(actor: acting(store:, side: cat), invitee: by_email(dan)),
      request(actor: acting(store:, side: dan), invitee: by_email(cat)),
    ])
  let cases =
    list.map(answers, fn(answer) {
      let assert store.AccountInviteJudged(judged:, ..) = answer
      judged
    })
  assert list.contains(cases, store.JudgedStored)
  assert list.contains(cases, store.JudgedInviteWaits)
  assert rows(store:, table: "account_friend_invite") == 2

  // Already friends, and a full list of the player's own.
  let eve = side(store:, tag: "Eve")
  befriend(store:, from: ann, to: eve)
  let ann_actor = acting(store:, side: ann)
  assert invite(store:, actor: ann_actor, invitee: by_email(eve))
    == store.JudgedAlreadyFriends
  let fay = side(store:, tag: "Fay")
  let assert store.AccountInviteJudged(judged: store.JudgedOwnFriendsFull, ..) =
    ask(
      store:,
      request: limited(
        actor: ann_actor,
        invitee: by_email(fay),
        friend_limit: 1,
        invite_limit: 10,
      ),
    )

  // Invites past their end don't count: ten of them refuse no eleventh.
  let gus = side(store:, tag: "Gus")
  list.each(
    ["Aa", "Bb", "Cc", "Dd", "Ee", "Ff", "Gg", "Hh", "Ii", "Jj"],
    fn(tag) {
      let from = side(store:, tag: "Asker" <> tag)
      let assert store.JudgedStored =
        invite(
          store:,
          actor: acting(store:, side: from),
          invitee: by_email(gus),
        )
      Nil
    },
  )
  assert invite(store:, actor: ann_actor, invitee: by_email(gus))
    == store.JudgedInvitesFull
  run_out(store:)
  assert invite(store:, actor: ann_actor, invitee: by_email(gus))
    == store.JudgedStored

  // The invited account's boxes and ignores, each through another of its characters. A friend
  // request blocked by a character is judged for an invite by name alone.
  let cases = [
    #(
      Setup("blocked, by name", fn(store, _, other) {
        block(store:, character: other.second)
      }),
      fn(_) { by_name("Name Two") },
      store.JudgedCharacterBlocks,
    ),
    #(
      Setup("blocked, of a friend", fn(store, _, other) {
        block(store:, character: other.second)
      }),
      fn(other: Side) {
        store.InviteeByCharacter(character_id: store.character_id(other.second))
      },
      store.JudgedStored,
    ),
    #(
      Setup("blocked, by email", fn(store, _, other) {
        block(store:, character: other.second)
      }),
      by_email,
      store.JudgedStored,
    ),
    #(
      Setup("ignores strangers", fn(store, _, other) {
        ignore_strangers(store:, account: other.account)
      }),
      by_email,
      store.JudgedRefusesStrangers,
    ),
    #(
      Setup("ignores strangers but lists one of them", fn(store, own, other) {
        ignore_strangers(store:, account: other.account)
        mark(store:, from: other.second, about: own.second, kind: 0)
      }),
      by_email,
      store.JudgedStored,
    ),
    #(
      Setup("ignores one of them", fn(store, own, other) {
        mark(store:, from: other.second, about: own.second, kind: 1)
      }),
      by_email,
      store.JudgedIgnored,
    ),
  ]
  list.index_map(cases, fn(row, index) {
    let #(Setup(which:, prepare:), invitee, expected) = row
    let tag = string.repeat("x", index + 1)
    let own = side(store:, tag: "Own" <> tag)
    let other = side(store:, tag: "Name" <> tag)
    prepare(store, own, other)
    let invitee = case invitee(other) {
      store.InviteeByName(..) -> by_name("Name" <> tag <> " Two")
      invitee -> invitee
    }
    assert invite(store:, actor: acting(store:, side: own), invitee:)
      == expected
      as which
  })
  account_store_support.stop(store)
}

/// The invite ids' sequence as it stands.
fn sequence(store store: Store) -> Int {
  number(
    store:,
    sql: "select last_value from account.account_friend_invite_invite_id_seq",
  )
}

pub fn an_invite_answer_ties_no_email_to_a_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let setups = [
    Setup("no box", fn(_, _, _) { Nil }),
    Setup("its first character blocks requests", fn(store, _, other) {
      block(store:, character: other.first)
    }),
    Setup("its second character blocks requests", fn(store, _, other) {
      block(store:, character: other.second)
    }),
    Setup("it ignores strangers", fn(store, _, other) {
      ignore_strangers(store:, account: other.account)
    }),
    Setup("its first character ignores the inviter", fn(store, own, other) {
      mark(store:, from: other.first, about: own.first, kind: 1)
    }),
    Setup("its second character ignores the inviter", fn(store, own, other) {
      mark(store:, from: other.second, about: own.first, kind: 1)
    }),
  ]
  list.index_map(setups, fn(setup, index) {
    let tag = string.repeat("x", index + 1)
    // The results of the two invites by name, with and without an invite by email before them.
    let results = fn(run: String, emails_first: Bool) {
      let own = side(store:, tag: "Own" <> run <> tag)
      let other = side(store:, tag: "Other" <> run <> tag)
      setup.prepare(store, own, other)
      let actor = acting(store:, side: own)
      case emails_first {
        True -> {
          let _judged = invite(store:, actor:, invitee: by_email(other))
          Nil
        }
        False -> Nil
      }
      list.map(other.names, fn(name) {
        account_friends.invite_result(
          judged: invite(store:, actor:, invitee: by_name(name)),
          way: account_friends.ByName,
        )
      })
    }
    assert results("With", True) == results("Without", False) as setup.which
  })

  // Every invite takes one invite id, so the ids tell nobody whether an address was found.
  let own = side(store:, tag: "Ann")
  let other = side(store:, tag: "Bob")
  let actor = acting(store:, side: own)
  let _judged = invite(store:, actor:, invitee: by_email(other))
  list.each(
    [
      store.InviteeByEmail(email: "nobody@example.test"),
      by_email(own),
      by_email(other),
    ],
    fn(invitee) {
      let before = sequence(store:)
      let _judged = invite(store:, actor:, invitee:)
      assert sequence(store:) == before + 1
    },
  )
  let third = side(store:, tag: "Cat")
  let before = sequence(store:)
  assert invite(store:, actor:, invitee: by_email(third)) == store.JudgedStored
  assert waiting(store:, account: third.account).invite_id == before + 1
  assert sequence(store:) == before + 1
  account_store_support.stop(store)
}

pub fn a_login_name_is_unique_without_regard_to_case_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 1)
  let _first =
    account_store_support.insert_account(
      store:,
      login_name: "Case@example.test",
    )
  let second =
    pog.query(
      "insert into account.account (login_name, srp_salt, srp_verifier, game_account_id) values ('case@EXAMPLE.test', '\\x01', '\\x02', gen_random_uuid())",
    )
    |> pog.execute(store.pool)
  let assert Error(pog.ConstraintViolated(constraint:, ..)) = second
    as "the second name differs in case alone and is refused"
  assert constraint == "account_login_name_folded"
  account_store_support.stop(store)
}

fn set_note(
  store store: Store,
  actor actor: store.AcceptParty,
  friendship_id friendship_id: Int,
  note note: String,
) -> AccountFriendsAnswer {
  ask(
    store:,
    request: store.SetAccountFriendNote(actor:, friendship_id:, note:),
  )
}

/// The private notes of the account's friendship and of the friend's side of it.
fn notes(
  store store: Store,
  own own: Side,
  other other: Side,
) -> #(String, String) {
  let assert #([mine], _) = list_of(store:, account: own.account)
  let assert #([theirs], _) = list_of(store:, account: other.account)
  #(mine.private_note, theirs.private_note)
}

pub fn a_private_note_belongs_to_one_side_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 4)
  let ann = side(store:, tag: "Ann")
  let bob = side(store:, tag: "Bob")
  befriend(store:, from: ann, to: bob)
  let assert #([anns], _) = list_of(store:, account: ann.account)
  let assert #([bobs], _) = list_of(store:, account: bob.account)
  assert notes(store:, own: ann, other: bob) == #("", "")

  // The note is on the player's own row alone, and a load gives it again.
  let actor = acting(store:, side: ann)
  assert set_note(
      store:,
      actor:,
      friendship_id: anns.friendship_id,
      note: "from work",
    )
    == store.AccountFriendNoted(note: "from work")
  assert notes(store:, own: ann, other: bob) == #("from work", "")

  // Another account's friendship is no row of the player's.
  assert set_note(store:, actor:, friendship_id: bobs.friendship_id, note: "x")
    == store.AccountFriendMissing
  assert set_note(
      store:,
      actor:,
      friendship_id: first_friendship + 999,
      note: "x",
    )
    == store.AccountFriendMissing
  assert notes(store:, own: ann, other: bob) == #("from work", "")

  // A write of an old login changes nothing once a new one has entered, even when both write
  // at once.
  let new = acting(store:, side: ann)
  let answers =
    at_once(store:, requests: [
      store.SetAccountFriendNote(
        actor:,
        friendship_id: anns.friendship_id,
        note: "old",
      ),
      store.SetAccountFriendNote(
        actor: new,
        friendship_id: anns.friendship_id,
        note: "new",
      ),
    ])
  assert list.contains(answers, store.AccountFriendsNotHeld)
  assert list.contains(answers, store.AccountFriendNoted(note: "new"))
  assert notes(store:, own: ann, other: bob) == #("new", "")

  // An empty note clears it.
  assert set_note(
      store:,
      actor: new,
      friendship_id: anns.friendship_id,
      note: "",
    )
    == store.AccountFriendNoted(note: "")
  assert notes(store:, own: ann, other: bob) == #("", "")
  account_store_support.stop(store)
}
