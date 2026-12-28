//// An ask that ends with no answer, through the character's rule
//// (`genesis_prime/character/character_rule`): the asks a feature reads let the player play on,
//// and the rest end the connection. Expected values are the header table of
//// `genesis_prime/character/character_ask` and what the rule did before a feature read its own
//// answers. A case another test holds is left out:
//// - the mail listing with no save held
////   (`character_ask_mail_test.a_listing_with_no_answer_lets_the_player_play_on_test`);
//// - the turn-in with no answer (`achievement_turn_in_test`);
//// - the stop of the wait for a leave
////   (`character_rule_test.a_save_answered_after_a_stop_ends_each_kind_cleanly_test`).

import genesis_prime/character/achievement_earn
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Ends, Log, MovesDeadline, OfItems, OfMail, OfMarket, StopsWaiting,
  ToLink,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/experience.{Credited, Progress}
import genesis_prime/character/friendship/account_friends
import genesis_prime/character/item/inventory
import genesis_prime/character/mail/mail
import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/character/message as character_message
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_turn_in
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/data/message/item_auction_search_results
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/link/message as link_message
import genesis_prime/platform/socket/frame
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/deadline_timer.{
  CancelDeadlineTimer, StartDeadlineTimer,
}
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/unit_report
import gleam/list
import gleam/option.{type Option, None, Some}
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import tools/owned_test

fn answer(
  state state: State,
  rules rules: Rules,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.Answered(outcome:),
  ])
}

/// The wait of an end's save that got no answer, made by the rule itself.
fn end_save_wait(
  player player: driver.Player,
  rules rules: Rules,
) -> Option(character.Retry) {
  let rules = character_settings.Rules(..rules, ending_by_ms: Some(5000))
  let #(pulling, _) =
    driver.steps_at(state: player.character, rules:, ms: 1000, messages: [
      character_message.Save(then: after_save.Leaving(notice: None)),
    ])
  let assert Some(character.Pulling(request:, ..)) = pulling.pulling
  let #(waiting, _) =
    driver.steps_at(state: pulling, rules:, ms: 1000, messages: [
      character_message.Reported(
        from: player.unit.address,
        request:,
        report: unit_report.Report(
          revision: 1,
          place: player.unit.entered_at,
          health: Some(100),
        ),
      ),
      character_message.Answered(outcome: character_ask.Answered(
        answer: store.Unavailable,
      )),
    ])
  let assert Some(_) = waiting.retry as "the end's save waits to be asked again"
  waiting.retry
}

/// The character with the delete of a worn item that ran out asked.
fn deleting_an_expired_item(state state: State, rules rules: Rules) -> State {
  let assert [worn, ..] =
    list.filter(state.items, fn(item) { item.location == 0 })
  let expired =
    store.HeldItem(
      ..worn,
      words: store.ItemWords(..worn.words, expires_at_unix_ms: Some(1)),
    )
  let items =
    list.map(state.items, fn(item) {
      case item.item_guid == worn.item_guid {
        True -> expired
        False -> item
      }
    })
  let #(asking, _) =
    driver.steps(state: State(..state, items:), rules:, messages: [
      character_message.Expiring(facts: facts_support.none()),
    ])
  let assert Some(character_ask.MovingItem(
    moving: inventory.Moving(
      change: inventory.Deleted(by: inventory.RemovedByExpiry, ..),
      ..,
    ),
    ..,
  )) = asking.asking
  asking
}

/// One lost ask a feature reads: the state with it out, the outs of no answer in time and what
/// the state holds then. `alone` says whether the case with no save held is this table's to hold.
type Lost {
  Lost(
    name: String,
    state: State,
    alone: Bool,
    outs: List(Out),
    holds: fn(State) -> Bool,
  )
}

pub fn a_lost_ask_that_a_feature_reads_lets_the_player_play_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  let base = player.character
  let asking = fn(kind) { State(..base, asking: Some(kind)) }
  let timer = fn(timer, after_ms) {
    [
      MovesDeadline(timer:, move: CancelDeadlineTimer),
      MovesDeadline(timer:, move: StartDeadlineTimer(after_ms:)),
    ]
  }
  let warning = fn(text) { Log(level: LogWarning, text:) }
  let why = ": the store gave no answer in time"
  let intent = Some(#(1, facts_support.none()))
  let asked = achievement_earn.Zone(world_zone_id: 6)
  let owing =
    State(..base, titles_owed: [7], recipes_owed: [8], achievements_owed: [
      asked,
    ])
  let owes_nothing = fn(after: State, subjects) {
    after.titles_owed == []
    && after.recipes_owed == []
    && after.achievements_owed == subjects
  }
  let settled = ToLink(link_message.Settled(seq: 1, frames: []))
  let rows = [
    Lost(
      name: "the listing of mail that came",
      state: asking(character_ask.ListingMail(listing: mail.MailCame)),
      alone: False,
      outs: [
        warning("the list of the mails due" <> why),
        ..timer(OfMail, 60_000)
      ],
      holds: fn(_) { True },
    ),
    Lost(
      name: "the read of the account's friends",
      state: asking(character_ask.ListingAccountFriends),
      alone: True,
      outs: [warning("the read of the account's friends" <> why)],
      holds: fn(after) {
        base.account_friends == account_friends.NotRead
        && after.account_friends
        == account_friends.Read(friends: [], invites: [])
      },
    ),
    Lost(
      name: "the title of an achievement",
      state: State(
        ..owing,
        stands: character.StandsJudged,
        asking: Some(character_ask.SavingTitle(
          title_id: 9,
          received_unix_seconds: 1,
          source: character_ask.ByAchievement(then: []),
        )),
      ),
      alone: True,
      outs: [
        warning(
          "the save of the title 9" <> why <> "; the next play owes it again",
        ),
      ],
      holds: owes_nothing(_, [asked]),
    ),
    Lost(
      name: "a judging of the saved state",
      state: State(
        ..owing,
        stands: character.StandsAsked(played_filetime: 1),
        asking: Some(
          character_ask.JudgingAchievements(changes: [
            store.HeldAchievement(
              achievement_id: 20_001,
              word_a: 1,
              word_b: 0,
              completed_filetime: 0,
            ),
          ]),
        ),
      ),
      alone: True,
      outs: [
        warning(
          "the save of the achievements 20001"
          <> why
          <> "; the next play owes it again; 1 subjects owed to the achievements are dropped",
        ),
      ],
      holds: owes_nothing(_, []),
    ),
    Lost(
      name: "a settlement of the commodity exchange",
      state: asking(character_ask.Marketing(
        asking: commodity.SettlingAsked,
        intent:,
      )),
      alone: True,
      outs: [
        warning("the commodity exchange: a commodity exchange request" <> why),
        settled,
        MovesDeadline(timer: OfMarket, move: StartDeadlineTimer(60_000)),
      ],
      holds: fn(_) { True },
    ),
    Lost(
      name: "a search of the auction house",
      state: asking(character_ask.Auctioning(
        asking: auction.Searching(page: 0),
        intent:,
      )),
      alone: True,
      outs: [
        warning("the auction house: an auction house request" <> why),
        ToLink(
          link_message.Settled(seq: 1, frames: [
            frame.Frame(
              message_id: item_auction_search_results.message_id,
              body: <<0:size(96)>>,
            ),
          ]),
        ),
      ],
      holds: fn(_) { True },
    ),
    Lost(
      name: "the delete of an item that ran out",
      state: deleting_an_expired_item(state: base, rules:),
      alone: True,
      outs: [
        warning("the item was not deleted" <> why),
        ..timer(OfItems, 60_000)
      ],
      holds: fn(_) { True },
    ),
  ]
  let held = end_save_wait(player:, rules:)
  list.each(rows, fn(row) {
    let waits = [
      #("with no save held", None),
      #("with an end's save held", held),
    ]
    list.each(waits, fn(wait) {
      let #(how, retry) = wait
      let name = row.name <> ", " <> how
      case row.alone || retry != None {
        False -> Nil
        True -> {
          let #(after, outs) =
            answer(
              state: State(..row.state, retry:),
              rules:,
              outcome: character_ask.NoAnswerInTime,
            )
          assert outs == row.outs as name
          assert row.holds(after) as name
          assert after.asking == None && after.retry == retry as name
        }
      }
    })
  })
}

/// A turn-in of the quest 10520, as the store would be asked to save it.
fn turning_in() -> character_ask.Kind {
  let assert Ok(log) =
    quest_log.from_rows(rows: [], tables: character_tables.shared())
  character_ask.TurningIn(
    turn_in: quest_turn_in.TurnIn(
      source: quest_turn_in.OfQuest(10_520),
      log:,
      credited: Credited(
        progress: Progress(experience: 0, level: 1, rest_experience: 0),
        effects: [],
      ),
      credits_held: 0,
      credits_after: 0,
      currencies: [],
      placed: [],
      gains: [],
      account_currencies: [],
      tradeskills: [],
      achievements: [],
      track_points: None,
    ),
    facts: facts_support.none(),
    seq: Some(3),
  )
}

pub fn a_lost_ask_that_no_feature_reads_ends_the_connection_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(player, rules) = driver.a_player_with(quests: [])
  let buying =
    character_ask.Buying(
      purchase: vendor_purchase.Purchase(
        kind: vendor_purchase.Bought,
        unit_id: 7,
        item2_id: Item2Id(91_747),
        reuse_item_guid: None,
        items_bought: 1,
        cost: 5,
        currency_type_id: 1,
        held: 100,
        grow: [],
        make: [],
        satchel: [],
      ),
      facts: facts_support.none(),
      seq: Some(4),
    )
  let leaving = character_ask.LeavingMap(then: character_ask.ToCharacterSelect)
  let wrong =
    character_ask.Answered(answer: store.ForMove(answer: store.PlaceSaved))
  let ends = fn(level, text) { [Ends(level:, text:)] }
  let not_bought =
    "the purchase of 1 of Item2 91747 for 5 of currency type 1 was not saved: "
  // The kind, the outcome and every out.
  let rows = [
    #(
      "a purchase with no answer",
      buying,
      character_ask.NoAnswerInTime,
      ends(LogError, not_bought <> "the store gave no answer in time"),
    ),
    #(
      "a purchase with a wrong answer",
      buying,
      wrong,
      ends(LogError, not_bought <> "the answer is none a buy asked for"),
    ),
    #("a purchase at a stop", buying, character_ask.StoppedWaiting, [
      StopsWaiting,
    ]),
    #(
      "a turn-in with a wrong answer",
      turning_in(),
      wrong,
      ends(
        LogError,
        "the turn-in of quest 10520: the answer is none a turn-in asked for",
      ),
    ),
    #("a turn-in at a stop", turning_in(), character_ask.StoppedWaiting, [
      StopsWaiting,
    ]),
    #(
      "a leave with no answer",
      leaving,
      character_ask.NoAnswerInTime,
      ends(LogWarning, "the map gave no answer in time"),
    ),
    #(
      "a leave with a wrong answer",
      leaving,
      wrong,
      ends(LogError, "the answer is none the leave of the map asked for"),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, kind, outcome, expected) = row
    let #(after, outs) =
      answer(
        state: State(..player.character, asking: Some(kind)),
        rules:,
        outcome:,
      )
    assert outs == expected as name
    assert after.asking == None as name
  })
}
