//// The character's and the account's currency totals as a development command sets them.
////
//// ```
////   CurrencySet, AccountCurrencySet ─▶ Ask(Granting)
//// ```

import genesis_prime/character/account_currency
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, Ends, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/dev_command
import genesis_prime/character/item/currency
import genesis_prime/data/table/currency_type
import genesis_prime/data/table/id.{CurrencyTypeId}
import genesis_prime/platform/step/step.{type Now, LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/string

/// The answer to an ask of this feature (`character_ask.CurrencyReading`).
pub fn answered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  reading reading: character_ask.CurrencyReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadGranting(grant:, answer:) ->
      grant_answered(state:, rules:, grant:, answer:)
  }
}

/// A development command's `!currency`: the info line, then the store is asked to set the
/// total.
pub fn currency_chosen(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  currency_type_id currency_type_id: Int,
  amount amount: Int,
) -> #(State, List(Out)) {
  let held = currency.held(currencies: state.currencies, currency_type_id:)
  grant_asked(
    state:,
    grant: dev_command.Grant(currency_type_id:, held:),
    amount:,
    request: store.SetCurrency(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      currency_type_id:,
      held:,
      after: amount,
    ),
  )
}

/// A development command's `!currency account`: the info line, then the store is asked to set
/// the account's total, with the total the snapshot holds as the fence. The snapshot takes the
/// new total only from the answer (`grant_answered`).
pub fn account_currency_chosen(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  account_currency_type_id account_currency_type_id: Int,
  total total: Int,
) -> #(State, List(Out)) {
  let held =
    account_currency.held(
      account_currencies: state.account_currencies,
      account_currency_type_id:,
    )
  grant_asked(
    state:,
    grant: dev_command.AccountGrant(account_currency_type_id:, held:),
    amount: total,
    request: store.SetAccountCurrency(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      account_currency_type_id:,
      held:,
      after: total,
    ),
  )
}

/// The ask both currency commands make: the info line with the command's name, the total it
/// asks for and the total held, then the store is asked with that held total as the fence.
fn grant_asked(
  state state: State,
  grant grant: dev_command.Grant,
  amount amount: Int,
  request request: store.ItemsRequest,
) -> #(State, List(Out)) {
  let held = grant.held
  let #(state, asked) =
    character_step.asks_store(
      state:,
      request: store.Items(request),
      kind: character_ask.Granting(grant:),
    )
  #(state, [
    Log(
      level: LogInfo,
      text: "dev command "
        <> dev_command.named(grant:)
        <> " "
        <> int.to_string(amount)
        <> ": held "
        <> int.to_string(held),
    ),
    ..asked
  ])
}

/// The store answered the currency total a development command set, a character's or an
/// account's: the total the answer holds, the client's frames and one system line; or the
/// failure logged and one system line with nothing changed. Any other answer is none a
/// currency set asked for.
pub fn grant_answered(
  state state: State,
  rules rules: Rules,
  grant grant: dev_command.Grant,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let named = dev_command.named(grant:)
  let whose = case grant {
    dev_command.Grant(..) -> "the character's total"
    dev_command.AccountGrant(..) -> "the account's total"
  }
  let not_set = fn(level, because) {
    let #(state, written) =
      character_step.writing(state:, frames: [
        chat.system_line_frame(text: named <> " was not set"),
      ])
    #(state, [
      Log(level:, text: "dev command " <> named <> " was not set: " <> because),
      ..written
    ])
  }
  case answer {
    store.CurrencySet(amount:) ->
      case grant {
        dev_command.Grant(currency_type_id:, held:) ->
          currency_set_answered(
            state:,
            rules:,
            named:,
            currency_type_id:,
            held:,
            amount:,
          )
        dev_command.AccountGrant(account_currency_type_id:, ..) ->
          account_currency_set_answered(
            state:,
            account_currency_type_id:,
            total: amount,
          )
      }
    store.ItemsNotSaved ->
      not_set(
        LogWarning,
        whose
          <> " is not the one the connection held, or another login holds the character; nothing changed",
      )
    store.SaveRefused(constraint:) ->
      not_set(
        LogError,
        "the store refused the change by the constraint "
          <> constraint
          <> "; nothing changed",
      )
    store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) -> #(state, [
      Ends(
        level: LogError,
        text: "dev command "
          <> named
          <> ": the answer is none a currency set asked for",
      ),
    ])
  }
}

/// The account currency `account_currency_type_id` the store set to `total`: the snapshot
/// holds it, the client is sent the 0x0967 and one system line. The 0x0967 alone moves the
/// client's total, so no 0xDD goes with it.
fn account_currency_set_answered(
  state state: State,
  account_currency_type_id account_currency_type_id: Int,
  total total: Int,
) -> #(State, List(Out)) {
  let state =
    State(
      ..state,
      account_currencies: account_currency.saved_total(
        account_currencies: state.account_currencies,
        account_currency_type_id:,
        amount: total,
      ),
    )
  character_step.writing(state:, frames: [
    account_currency.total_frame(account_currency_type_id:, total:),
    chat.system_line_frame(
      text: "account currency "
      <> int.to_string(account_currency_type_id)
      <> " is now "
      <> int.to_string(total),
    ),
  ])
}

/// The character currency `currency_type_id` the store set to `amount`: the total held, the
/// client's frames and one system line.
fn currency_set_answered(
  state state: State,
  rules rules: Rules,
  named named: String,
  currency_type_id currency_type_id: Int,
  held held: Int,
  amount amount: Int,
) -> #(State, List(Out)) {
  let state =
    State(
      ..state,
      currencies: currency.with_amount(
        currencies: state.currencies,
        currency_type_id:,
        total: amount,
      ),
    )
  case
    currency_type.get(
      tables: rules.tables,
      id: CurrencyTypeId(currency_type_id),
    )
  {
    // The command's check requires the type's CurrencyType row.
    Error(Nil) -> #(state, [
      Ends(
        level: LogError,
        text: "dev command "
          <> named
          <> ": the CurrencyType row of the type is missing",
      ),
    ])
    Ok(row) ->
      character_step.writing(
        state:,
        frames: list.append(
          currency.total_frames(currency_type_id:, before: held, total: amount),
          [
            chat.system_line_frame(
              text: string.lowercase(row.description)
              <> " "
              <> int.to_string(amount),
            ),
          ],
        ),
      )
  }
}
