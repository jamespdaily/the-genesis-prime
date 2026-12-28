//// The price of a change of the player's look (a costume's dyes, a look bought at a stylist) and
//// its payment, in credits or in Service Tokens.

import genesis_prime/character/account_currency
import genesis_prime/character/item/currency
import genesis_prime/character/path_window
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{
  type CurrencyChange, type Payment, CurrencyChange, PaidInCredits, PaidInTokens,
}
import gleam/bool
import gleam/option.{type Option, None, Some}
import gleam/result

/// What a change costs.
pub type Price {
  Free
  Credits(amount: Int)
  Tokens(amount: Int)
}

/// The currency the player holds too little of.
pub type Short {
  ShortOfCredits
  ShortOfTokens
}

/// The payment of `price` from what is held, none for a free change.
pub fn payment(
  price price: Price,
  currencies currencies: currency.Currencies,
  account_currencies account_currencies: account_currency.AccountCurrencies,
) -> Result(Option(Payment), Short) {
  case price {
    Free -> Ok(None)
    Credits(amount:) ->
      taken(
        currency_type_id: currency.credits_type,
        held: currency.credits(currencies:),
        amount:,
      )
      |> result.map(fn(change) { Some(PaidInCredits(change)) })
      |> result.replace_error(ShortOfCredits)
    Tokens(amount:) ->
      taken(
        currency_type_id: path_window.service_token_type,
        held: path_window.tokens_held(account_currencies:),
        amount:,
      )
      |> result.map(fn(change) { Some(PaidInTokens(change)) })
      |> result.replace_error(ShortOfTokens)
  }
}

/// What the character and its account hold once the store has kept the payment, and the frame
/// that tells the client the total left.
pub fn paid_for(
  currencies currencies: currency.Currencies,
  account_currencies account_currencies: account_currency.AccountCurrencies,
  paid paid: Option(Payment),
) -> #(currency.Currencies, account_currency.AccountCurrencies, List(Frame)) {
  case paid {
    None -> #(currencies, account_currencies, [])
    Some(PaidInCredits(change:)) -> {
      let #(currencies, frames) = currency.paid(currencies:, paid: Some(change))
      #(currencies, account_currencies, frames)
    }
    Some(PaidInTokens(change:)) -> #(
      currencies,
      account_currency.saved_total(
        account_currencies:,
        account_currency_type_id: change.currency_type_id,
        amount: change.after,
      ),
      [
        account_currency.total_frame(
          account_currency_type_id: change.currency_type_id,
          total: change.after,
        ),
      ],
    )
  }
}

/// The change that takes `amount` of a currency from what is held, `Error(Nil)` for less.
fn taken(
  currency_type_id currency_type_id: Int,
  held held: Int,
  amount amount: Int,
) -> Result(CurrencyChange, Nil) {
  use <- bool.guard(held < amount, Error(Nil))
  Ok(CurrencyChange(currency_type_id:, held:, after: held - amount))
}
