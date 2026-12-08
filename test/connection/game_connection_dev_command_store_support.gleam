//// What the development command tests on the real store share: a connection's
//// ask made the stored character's own and answered by the store.

import character/world_entry_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/achievement_entry.{type AchievementEntry}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{
  type HeldAchievement, CharacterLoaded, ForWorld, Items, LoadCharacter, Move,
  SavePlace, Schematics, World,
}
import genesis_prime/unit/exchange
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support.{type Stored}
import root/game_connection_dev_command_support as dev_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support

/// The store's answer to the connection's ask, made the stored character's
/// own: the ask names the account, character and session epoch the tests'
/// connection holds (account 7, character 42, epoch 1), none of which the real
/// store's character has, so they are replaced by the stored character's and
/// the epoch of a login just before (`account_store_support.loaded`). An items
/// ask, a recipe learn, a tradeskill save, an achievement save, a bind, a settle, an add, a
/// retype or a removal of a friendship (a find is read as it is) and a place save are covered;
/// any other ask is a mistake of the test.
pub fn through_the_store(
  stored stored: Stored,
  request request: store.Request,
) -> store.Answer {
  let own = case request {
    Items(asked) ->
      Items(account_store_support.own_request(stored:, request: asked))
    Move(SavePlace(..) as save) -> {
      let session_epoch = login_epoch(stored:)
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
      let session_epoch = login_epoch(stored:)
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
      let session_epoch = login_epoch(stored:)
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
      let session_epoch = login_epoch(stored:)
      store.Tradeskills(
        store.SaveTradeskills(
          ..save,
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch:,
        ),
      )
    }
    store.Achievements(store.SaveAchievements(..) as save) -> {
      let session_epoch = login_epoch(stored:)
      store.Achievements(
        store.SaveAchievements(
          ..save,
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch:,
        ),
      )
    }
    store.Residence(store.SettleCharacter(..) as settle) -> {
      let session_epoch = login_epoch(stored:)
      store.Residence(
        store.SettleCharacter(
          ..settle,
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch:,
        ),
      )
    }
    // A lookup of a character's row names the id the test chose, which is read as it is.
    store.Info(..) as info -> info
    // A find of a name asks of no character's own: it is read as it is.
    store.Friendships(store.FindCharacterByName(..)) as find -> find
    store.Friendships(store.AddFriendship(..) as add) -> {
      let session_epoch = login_epoch(stored:)
      store.Friendships(
        store.AddFriendship(
          ..add,
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch:,
        ),
      )
    }
    store.Friendships(store.RetypeFriendship(..) as retype) -> {
      let session_epoch = login_epoch(stored:)
      store.Friendships(
        store.RetypeFriendship(
          ..retype,
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch:,
        ),
      )
    }
    store.Friendships(store.RemoveFriendship(..) as remove) -> {
      let session_epoch = login_epoch(stored:)
      store.Friendships(
        store.RemoveFriendship(
          ..remove,
          account_id: stored.account,
          character_id: stored.character_id,
          session_epoch:,
        ),
      )
    }
    store.Login(..) | store.Select(..) | store.World(..) ->
      panic as "through_the_store makes an items ask, a recipe learn, a tradeskill save, an achievement save, a bind, a settle, an add, retype or removal of a friendship and a place save the stored character's"
  }
  account_store_support.ask(store: stored.store, request: own)
}

/// The epoch of a login of the stored character just before (`account_store_support.loaded`).
fn login_epoch(stored stored: Stored) -> store.SessionEpoch {
  account_store_support.login_epoch(
    store: stored.store,
    account: stored.account,
    character_id: stored.character_id,
  )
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

/// The achievement rows the stored character's next login finds, in achievement id order.
pub fn achievements_found(
  stored stored: Stored,
) -> List(store.HeldAchievement) {
  let assert CharacterLoaded(achievements:, ..) = found(stored:)
    as "the account's character loads"
  achievements
}

/// The ignore and rival entries the stored character's next login finds, in friendship id order.
pub fn friendships_found(stored stored: Stored) -> List(store.HeldFriendship) {
  let assert CharacterLoaded(friendships:, ..) = found(stored:)
    as "the account's character loads"
  friendships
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

/// The changes of the achievement save the step ends in; none when the step asks nothing, and any
/// other ask is a mistake of the test.
pub fn saved_achievements(
  taken taken: step.ConnectionStep(exchange.Request),
) -> List(HeldAchievement) {
  case rule_support.asked(taken) {
    None -> []
    Some(ask) -> {
      let assert store.Achievements(store.SaveAchievements(changes:, ..)) =
        store_request(request: ask.request)
        as "the ask is the store's save of achievements"
      changes
    }
  }
}

/// The character of the stored account as the next login loads it, in the world with the
/// development commands on.
pub fn entered(
  stored stored: account_store_support.Stored,
) -> game_connection.State {
  let assert ForWorld(CharacterLoaded(character:, saved_experience:, ..)) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the account's character loads"
  dev_support.in_world_as(character:, experience: saved_experience)
}

/// The entries of the one 0xAE the stored character's next play sends, on these tables.
pub fn next_plays_achievement_entries(
  tables tables: table_store.Tables,
  stored stored: Stored,
) -> List(AchievementEntry) {
  let #(effects, _) =
    world_entry_support.entry_after_the_stored_load(
      tables:,
      answer: found(stored:),
    )
  let assert [listing] =
    world_entry_support.achievement_lists(frames: world_entry_support.frames_of(
      effects:,
    ))
    as "the play sends one 0xAE"
  listing.entries
}
