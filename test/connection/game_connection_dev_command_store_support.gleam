//// What the development command tests on the real store share: a connection's
//// ask made the stored character's own and answered by the store.

import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{
  CharacterLoaded, ForWorld, Items, LoadCharacter, Move, SavePlace, Schematics,
  World,
}
import genesis_prime/unit/exchange
import gleam/int
import gleam/list
import platform/store/account_store_support.{type Stored}
import support/game_connection_support as support

/// The store's answer to the connection's ask, made the stored character's
/// own: the ask names the account, character and session epoch the tests'
/// connection holds (account 7, character 42, epoch 1), none of which the real
/// store's character has, so they are replaced by the stored character's and
/// the epoch of a login just before (`account_store_support.loaded`). An items
/// ask, a recipe learn, a tradeskill save, a bind and a place save are covered; any other ask is a mistake of the test.
pub fn through_the_store(
  stored stored: Stored,
  request request: store.Request,
) -> store.Answer {
  let own = case request {
    Items(asked) ->
      Items(account_store_support.own_request(stored:, request: asked))
    Move(SavePlace(..) as save) -> {
      let #(epoch, _) = account_store_support.loaded(stored:)
      let assert Ok(session_epoch) = store.session_epoch(epoch)
        as "a login's epoch is 1 or more"
      Move(
        SavePlace(
          ..save,
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch:,
        ),
      )
    }
    Schematics(store.LearnSchematic(..) as learn) -> {
      let #(epoch, _) = account_store_support.loaded(stored:)
      let assert Ok(session_epoch) = store.session_epoch(epoch)
        as "a login's epoch is 1 or more"
      Schematics(
        store.LearnSchematic(
          ..learn,
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch:,
        ),
      )
    }
    store.Bind(store.SaveBindPoint(..) as bind) -> {
      let #(epoch, _) = account_store_support.loaded(stored:)
      let assert Ok(session_epoch) = store.session_epoch(epoch)
        as "a login's epoch is 1 or more"
      store.Bind(
        store.SaveBindPoint(
          ..bind,
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch:,
        ),
      )
    }
    store.Tradeskills(store.SaveTradeskills(..) as save) -> {
      let #(epoch, _) = account_store_support.loaded(stored:)
      let assert Ok(session_epoch) = store.session_epoch(epoch)
        as "a login's epoch is 1 or more"
      store.Tradeskills(
        store.SaveTradeskills(
          ..save,
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch:,
        ),
      )
    }
    // A lookup of a character's row names the id the test chose, which is read as it is.
    store.Info(..) as info -> info
    store.Login(..) | store.Select(..) | store.World(..) ->
      panic as "through_the_store makes an items ask, a recipe learn, a tradeskill save, a bind and a place save the stored character's"
  }
  account_store_support.ask(store: stored.store, request: own)
}

/// What the stored character's next login finds, whole.
pub fn found(stored stored: Stored) -> store.WorldAnswer {
  let assert ForWorld(answer) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the account's character loads"
  answer
}

/// The currency rows the stored character's next login finds, sorted by type.
pub fn currencies_found(stored stored: Stored) -> List(store.HeldCurrency) {
  let assert CharacterLoaded(currencies:, ..) = found(stored:)
    as "the account's character loads"
  list.sort(currencies, fn(a, b) {
    int.compare(a.currency_type_id, b.currency_type_id)
  })
}

/// The tradeskill entries the stored character's next login finds, in tradeskill id order.
pub fn tradeskills_found(stored stored: Stored) -> List(store.HeldTradeskill) {
  let assert CharacterLoaded(tradeskills:, ..) = found(stored:)
    as "the account's character loads"
  tradeskills
}

/// The recipe ids the stored character's next login finds, in id order.
pub fn schematics_found(stored stored: Stored) -> List(Int) {
  let assert CharacterLoaded(schematics:, ..) = found(stored:)
    as "the account's character loads"
  schematics
}

/// The store's answer to the ask `taken` ends with, as an outcome of the connection.
pub fn stored_answer(
  stored stored: Stored,
  taken taken: step.ConnectionStep(exchange.Request),
) -> step.Outcome(exchange.Answer) {
  step.Answer(
    connection_exchange.FromStore(through_the_store(
      stored:,
      request: store_request(request: support.ask_request(taken)),
    )),
  )
}

/// The store request of an ask of the store.
pub fn store_request(request request: exchange.Request) -> store.Request {
  let assert connection_exchange.AskStore(request) = request
    as "the ask is the store's"
  request
}
