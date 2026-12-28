//// Which money of a member of a guild with the tax on is taxed, decided by the character's rule
//// (`genesis_prime/character/character_rule`). Expected values come from the client's texts
//// 634078 and 620531: 5% of the money members loot goes to the bank, and item sales, auctions,
//// public event rewards and quest rewards are not taxed. A mail's money is no loot either.

import character/character_loot_support as loot
import character/character_take_support as take_support
import character/quest/dorian_support
import character/vendor/vendor_window_support
import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{type Out, Guilded}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/guild/guild
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency
import genesis_prime/character/mail/mail
import genesis_prime/character/message as character_message
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/mail_take_credits.{MailTakeCredits}
import genesis_prime/data/message/vendor_sale as vendor_sale_message
import genesis_prime/data/table/id.{Creature2Id, Faction2Id, Item2Id}
import genesis_prime/platform/guilds/guild_change
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{GuildId, GuildPerkHeld, GuildStanding}
import genesis_prime/shared/combat/kill_credit.{Credit, Full}
import gleam/list
import gleam/option.{Some}
import support/character_intent_support
import support/character_rule_driver_support as driver
import support/character_tables
import support/facts_support
import support/guilds_rule_support as guilds
import support/item_builder
import support/mail_support
import support/path_unlock_support
import support/vendor_support
import tools/owned_test

/// Credits, the first currency type.
const credits = 1

/// The guild of the taxed member; the number is the test's own.
const our_guild = 7

/// The character as a member of guild 7 whose tax is on.
fn taxed(state: State) -> State {
  let standing = guilds.standing(1, guild: our_guild, rank: 0, members: 1)
  let standing = GuildStanding(..standing, flags: guild_change.tax_flag)
  State(..state, guild: guilds.view(standing:))
}

/// What the outs tell the guilds service of.
fn told(outs: List(Out)) -> List(guilds_rule.Command) {
  list.filter_map(outs, fn(out) {
    case out {
      Guilded(effect: guild.TellGuilds(
        message: guilds_rule.FromCharacter(command:, ..),
        ..,
      )) -> Ok(command)
      _ -> Error(Nil)
    }
  })
}

/// The asks of the store that a sale of a stack at the open vendor makes.
fn sale_asks(member: fn(State) -> State) -> List(store.Request) {
  let items = [
    item_builder.made(
      item_guid: 11,
      item2_id: Item2Id(14_838),
      stack: store.NewStack(
        location: 1,
        bag_index: 2,
        stack_count: 7,
        words: store.plain_words,
      ),
    ),
  ]
  let #(state, rules) = vendor_window_support.at_the_window(items:)
  let assert Ok(body) =
    vendor_sale_message.encode(vendor_sale_message.VendorSale(
      place: ItemPlace(location: 1, bag_index: 2),
      quantity: 7,
    ))
    as "a place and a quantity fit the message"
  let sale =
    intent_character.Sale(asked: character_intent_support.stack_sale(body:))
  let facts =
    facts_support.at(
      picture: vendor_support.picture_with_walker(gap: 1.0),
      now_ms: 0,
    )
  let #(_, outs) =
    driver.steps(state: member(state), rules:, messages: [
      character_message.Forwarded(seq: 1, intent: sale, facts:),
    ])
  path_unlock_support.asked(outs:)
}

/// The asks of the store that the turn-in of quest 10520 at Dorian makes.
fn turn_in_asks(member: fn(State) -> State) -> List(store.Request) {
  let #(player, rules, facts) =
    dorian_support.a_player_at_dorian(tables: character_tables.shared())
  let player = driver.Player(..player, character: member(player.character))
  let #(_, outs) = dorian_support.turn_in_asked(player, rules, facts)
  path_unlock_support.asked(outs:)
}

/// The asks of the store that the take of a mail's money makes.
fn mail_asks(member: fn(State) -> State) -> List(store.Request) {
  let #(state, rules) =
    mail_support.a_receiver(credits: 1000, items: [], mails: [
      mail_support.held(mail_id: 1, gift_credits: 500, items: []),
    ])
  let #(_, outs) =
    mail_support.taken_seeing(
      state: member(state),
      rules:,
      facts: mail_support.at_mailbox(),
      asked: mail.TakesCredits(message: MailTakeCredits(
        mail_id: 1,
        mailbox_unit_id: mail_support.mailbox_unit,
      )),
    )
  path_unlock_support.asked(outs:)
}

/// A player with the novice set and 500 looted credits in the holder, and the take of them.
fn looting(member: fn(State) -> State) -> #(State, Rules, List(Out)) {
  let #(player, rules) = driver.a_player_with(quests: [])
  let held =
    take_support.holding(state: player.character, drops: [#(credits, 1, 1.0)])
    |> take_support.made_cash(index: 0, currency_type_id: credits, amount: 500)
  let drop = take_support.drop_at(state: held, index: 0)
  let #(asked, outs) =
    take_support.input(
      state: member(held),
      rules:,
      message: take_support.take(drop:),
    )
  #(asked, rules, outs)
}

pub fn character_only_looted_cash_is_taxed_test() -> Nil {
  use <- owned_test.run(60_000)
  let alone = fn(state) { state }
  list.each(
    [
      #("a sale", sale_asks),
      #("a quest reward", turn_in_asks),
      #("a mail", mail_asks),
    ],
    fn(row) {
      let #(what, asks_of) = row
      assert asks_of(alone) != [] as what
      assert asks_of(taxed) == asks_of(alone) as what
    },
  )

  // Looted money of a character in no guild is set, as before.
  let #(_, _, outs) = looting(alone)
  let assert [store.Items(store.SetCurrency(..))] =
    path_unlock_support.asked(outs:)
    as "no guild, no tax"

  let #(asked, rules, outs) = looting(taxed)
  let before = currency.credits(currencies: asked.currencies)
  let assert [store.Items(store.TakeTaxedCredits(held:, after:, guild:, ..))] =
    path_unlock_support.asked(outs:)
    as "the store is asked for the purse and the guild's part together"
  assert #(held, after, guild) == #(before, before + 500, GuildId(our_guild))

  // The purse got the sum less 5%, so the service is told that the bank changed.
  let #(done, outs) =
    take_support.input(
      state: asked,
      rules:,
      message: loot.answered(store.CurrencySet(amount: before + 475)),
    )
  assert currency.credits(currencies: done.currencies) == before + 475
  assert told(outs) == [guilds_rule.TaxPaid(GuildId(our_guild))]

  // The store found no tax due, so the full sum is paid and nothing is told.
  let #(_, outs) =
    take_support.input(
      state: asked,
      rules:,
      message: loot.answered(store.CurrencySet(amount: before + 500)),
    )
  assert told(outs) == []
}

pub fn a_shared_kills_money_is_split_then_raised_and_taxed_once_for_its_taker_test() -> Nil {
  use <- owned_test.run(60_000)
  // A member of a guild with the tax on and the money perk active (GuildPerk 20, 10%) is one
  // of two paid for a kill of Creature2 4148 (difficulty 4) at level 20: the kill's 400 copper
  // is split at the kill, and this member's own take raises its 200 and asks the tax of it.
  let #(player, rules) = driver.a_player_with(quests: [])
  let until_ms =
    step.unix_milliseconds(now: world_entry_support.now()) + 86_400_000
  let standing = guilds.standing(1, guild: our_guild, rank: 0, members: 1)
  let standing =
    GuildStanding(..standing, flags: guild_change.tax_flag, perks: [
      GuildPerkHeld(perk_id: 20, active_until_ms: Some(until_ms)),
    ])
  let member = State(..player.character, guild: guilds.view(standing:))
  let kill =
    character_message.Event(
      from: player.unit.address,
      facts: facts_support.none(),
      event: character_message.Killed(credit: Credit(
        unit_id: take_support.first_corpse,
        creature_id: Creature2Id(4148),
        faction_id: Faction2Id(0),
        level: 20,
        place: take_support.east_of_the_player(distance: 1.0),
        corpse_for_ms: take_support.corpse_ends_ms,
        share: Full(sharers: 2),
        checklist_index: 0,
      )),
    )
  let #(held, _) =
    take_support.inputs(state: member, rules:, messages: [
      kill,
      loot.drawn(<<0x80000000:32>>),
    ])
  let assert [drop] = held.loot_holder.drops as "the kill's money is held"
  assert drop.count == 200 as "half of the kill's money, before any bonus"
  let #(asked, outs) =
    take_support.input(state: held, rules:, message: take_support.take(drop:))
  let before = currency.credits(currencies: asked.currencies)
  let assert [store.Items(store.TakeTaxedCredits(held:, after:, guild:, ..))] =
    path_unlock_support.asked(outs:)
    as "one take of this member's own share, taxed for its own guild"
  assert #(held, after, guild) == #(before, before + 220, GuildId(our_guild))
    as "the perk raises the share once"
  let #(done, outs) =
    take_support.input(
      state: asked,
      rules:,
      message: loot.answered(store.CurrencySet(amount: before + 209)),
    )
  assert currency.credits(currencies: done.currencies) == before + 209
  assert told(outs) == [guilds_rule.TaxPaid(GuildId(our_guild))]
}
