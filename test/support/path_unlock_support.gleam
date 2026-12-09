//// What the tests of the path unlock share: the frames the client reads, and the character
//// rule's step on a forwarded request and on the store's outcome of its ask.

import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, type Rules, Ask, ToLink, ToUnit,
}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/character/world_entry
import genesis_prime/data/message/account_currency_set.{AccountCurrencySet}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/path_unlock_request.{PathUnlockRequest}
import genesis_prime/data/message/path_unlock_result.{PathUnlockResult}
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store.{
  CharacterCreated, NewCharacter, PathExperience, PlaceSaved,
}
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts.{type Facts, Facts, OwnLife}
import genesis_prime/unit/message as unit_message
import gleam/dynamic/decode
import gleam/list
import platform/store/account_store_support.{type Stored, Stored}
import pog
import support/character_tables
import support/facts_support
import support/tradeskill_learn_support as learning

/// The AccountCurrencyType of the Service Token (row 9).
pub const service_token = 9

/// The 0x06BE the client reads: `result`, then the mask.
pub fn result_frame(result result: Int, mask mask: Int) -> Frame {
  Frame(
    message_id: 0x06BE,
    body: bit_stream.must(
      PathUnlockResult(result:, unlocked_paths: mask),
      path_unlock_result.encode,
    ),
  )
}

/// The 0x0967 of the Service Token's new total, both bonus words 0.
pub fn total_frame(total total: Int) -> Frame {
  Frame(
    message_id: 0x0967,
    body: bit_stream.must(
      AccountCurrencySet(
        account_currency_type_id: service_token,
        total:,
        signature_bonus: 0,
        field_4: 0,
      ),
      account_currency_set.encode,
    ),
  )
}

/// The facts the unit read, with the fight flag as given.
pub fn facts(in_combat in_combat: Bool) -> Facts {
  let none = facts_support.none()
  Facts(..none, life: OwnLife(..none.life, in_combat:))
}

/// The request for `path` the unit forwarded as intent `seq`, with the combat it read.
pub fn requested(
  state state: State,
  rules rules: Rules,
  seq seq: Int,
  path path: Int,
  in_combat in_combat: Bool,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq:,
      intent: intent_character.PathUnlock(request: PathUnlockRequest(path:)),
      facts: facts(in_combat:),
    ),
  )
}

/// The frames each settled intent carries, in order, with its number.
pub fn settled(outs outs: List(Out)) -> List(#(Int, List(Frame))) {
  list.filter_map(outs, fn(out) {
    case out {
      ToLink(link_message.Settled(seq:, frames:)) -> Ok(#(seq, frames))
      _ -> Error(Nil)
    }
  })
}

/// The store requests the outs ask.
pub fn asked(outs outs: List(Out)) -> List(store.Request) {
  list.filter_map(outs, fn(out) {
    case out {
      Ask(request:, ..) -> Ok(request)
      _ -> Error(Nil)
    }
  })
}

/// The experience on the four paths of the stored characters of the path tests: four values
/// that differ from each other, so a change that loses one or swaps two is seen.
pub const distinct =
  PathExperience(
    soldier: 1111,
    settler: 22_222,
    scientist: 333_333,
    explorer: 4_444_444,
  )

/// A stored character of path 0 whose account earned 100 Service Tokens by a turn-in and
/// whose experience on the four paths is `distinct`.
pub fn stored_with_tokens() -> Stored {
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_saved_at(
      store:,
      account:,
      character: NewCharacter(
        ..account_store_support.a_new_character("Ab Cd"),
        path: 0,
      ),
      slots: 1,
      saved_at_unix_ms: account_store_support.machine_unix_ms(),
    )
    as "a character of path 0"
  let stored = Stored(store:, account:, character_id:)
  account_store_support.earn_account_currency(
    stored:,
    account_currency_type_id: service_token,
    amount: 100,
  )
  let epoch = account_store_support.login_epoch(store:, account:, character_id:)
  assert account_store_support.saved_at_a_spot(
      store:,
      account:,
      character_id: store.character_id_number(character_id),
      epoch:,
      sequence: 1,
      saved_at_unix_ms: account_store_support.machine_unix_ms(),
      rest_experience: 0,
      path_experience: distinct,
    )
    == PlaceSaved
    as "the character's experience on the four paths is saved"
  stored
}

/// The stored character's next login: the effects of its entry, the character the entry builds
/// and the rule that decides for it.
pub fn logged_in(
  stored stored: Stored,
) -> #(List(world_entry.Effect), State, Rules) {
  let tables = character_tables.shared()
  let #(effects, character) =
    world_entry_support.entry_after_the_stored_load(
      tables:,
      answer: store_support.found(stored:),
    )
  #(
    effects,
    character,
    world_entry_support.character_rules(character:, tables:),
  )
}

/// The Service Token total the character holds.
pub fn tokens_of(state state: State) -> Int {
  account_currency.held(
    account_currencies: state.account_currencies,
    account_currency_type_id: service_token,
  )
}

/// The rule's step on the store's answer to the ask of a path unlock or a path change.
pub fn answered(
  state state: State,
  rules rules: Rules,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  learning.answered(
    state:,
    rules:,
    outcome: character_ask.Answered(answer: store.ForItems(answer:)),
  )
}

/// The copies the outs send the unit, as the unit takes them.
pub fn copies_sent(
  outs outs: List(Out),
) -> List(unit_message.CharacterMessage) {
  list.filter_map(outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(..) as message) -> Ok(message)
      _ -> Error(Nil)
    }
  })
}

/// The rule's step on the unit's `Applied` of each copy `outs` send, in the order sent, from
/// the state the outs left: the outs and the state after all the steps. An intent that changed a
/// copy settles at its `Applied` (`barrier`), so a test that reads what a saved answer settles
/// reads these.
pub fn applied(
  state state: State,
  rules rules: Rules,
  outs outs: List(Out),
) -> #(State, List(Out)) {
  list.fold(copies_sent(outs:), #(state, outs), fn(held, message) {
    let #(state, outs) = held
    let assert unit_message.Copy(revision:, change:, ..) = message
      as "copies_sent holds copies"
    let #(applied, then) =
      character_rule.step(
        state:,
        rules:,
        now: world_entry_support.now(),
        message: character_message.Applied(
          from: state.unit,
          kind: copy.kind_of(change:),
          revision:,
        ),
      )
    #(applied, list.append(outs, then))
  })
}

/// The rule's step on the store's answer, then on the unit's `Applied` of each copy the answer
/// sent (`applied`).
pub fn answered_and_applied(
  state state: State,
  rules rules: Rules,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let #(answered, outs) = answered(state:, rules:, answer:)
  applied(state: answered, rules:, outs:)
}

/// The one store request an allowed request asks.
pub fn the_ask(outs outs: List(Out)) -> store.Request {
  let assert [request] = asked(outs:)
    as "an allowed request asks the store once"
  request
}

/// The account that holds the character, as the database has it.
pub fn account_of(pool pool: pog.Connection, character character: Int) -> Int {
  let assert Ok(pog.Returned(rows: [account], ..)) =
    pog.query("select account_id from character where character_id = $1")
    |> pog.parameter(pog.int(character))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the character's account was read"
  account
}
