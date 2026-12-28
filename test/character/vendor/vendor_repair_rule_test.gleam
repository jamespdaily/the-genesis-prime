//// The character's rule over a repair at the open vendor: what the unit is given of a
//// repaired item, and an item offered in an open trade. Expected values come from these
//// places.
//// - `0x1403b5400`, GameFormula 559: Item2 13176 (a weapon of power level 5) holds 25
////   points; with none left it is broken. Item2 12585 is a weapon that does not bind when it is
////   picked up (bindFlags 0), so it may be offered.
//// - A broken item gives no stats until it is repaired, which the server chooses.
//// - A repair of an offered item changes it, so the offer is taken back (`trade.changed`,
////   as for any other flow that changes an offered stack).
//// - A repair on a guild's money names the player's own guild; the client fills the limit for
////   a repair of all with what the rank may still spend today, and 0 for one item
////   (`0x1403c28f0`, `0x1403c2a20`). One over what may be spent is vendor result 20.

import character/character_loot_support as loot
import character/quest/dorian_support
import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask.{Answered}
import genesis_prime/character/character_out.{type Out, Ask}
import genesis_prime/character/character_settings.{type Rules, Rules}
import genesis_prime/character/guild/guild
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/message as character_message
import genesis_prime/character/trade/trade
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/repair_asked
import genesis_prime/data/message/trade_asked
import genesis_prime/data/message/trade_invite.{TradeInvite}
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/message/vendor_repair.{VendorRepair}
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/store/store.{type HeldItem, GuildId}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/shared/item/gear
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import gleam/dict
import gleam/list
import gleam/option.{Some}
import map/map_support
import support/character_rule_driver_support as driver
import support/durability_support
import support/facts_support
import support/fixture_tables
import support/guilds_rule_support as guilds
import support/place_support
import support/vendor_support
import tools/owned_test

/// The facts of a player beside Dorian Walker and another player, unit 102.
fn facts() -> unit_facts.Facts {
  let facts =
    facts_support.at(
      picture: vendor_support.picture_with_walker(gap: 1.0),
      now_ms: 0,
    )
  let partner =
    unit_facts.AnotherPlayer(
      address: Some(map_support.address(number: 2)),
      place: Some(facts.place),
      hit_radius: place_support.player_hit_radius,
      faction_id: 167,
    )
  unit_facts.Facts(..facts, units: dict.insert(facts.units, 102, partner))
}

fn sends(intent: intent_character.Intent) -> character_message.Message {
  character_message.Forwarded(seq: 1, intent:, facts: facts())
}

/// The repair of the item `guid` with no guild.
fn repairs(guid guid: Int) -> character_message.Message {
  sends(
    intent_character.Repair(
      repair_asked.VendorRepair(VendorRepair(
        item_guid: guid,
        guild_id: 0,
        limit: 0,
      )),
    ),
  )
}

fn saved() -> character_message.Message {
  character_message.Answered(
    outcome: Answered(answer: store.ForItems(answer: store.ItemsSaved)),
  )
}

/// A weapon of Item2 `item2_id` with `lost` points lost, at a place.
fn weapon(
  item2_id item2_id: Int,
  location location: Int,
  bag_index bag_index: Int,
  lost lost: Int,
) -> HeldItem {
  durability_support.item(guid: 60, item2_id:, location:, bag_index:, lost:)
}

/// A character entered holding `items` and 100,000 credits, at Dorian Walker's open window.
fn at_the_window(items items: List(HeldItem)) -> #(character.State, Rules) {
  let tables = fixture_tables.shared()
  let held = world_entry_support.character(class: 1, faction: 167, level: 3)
  let #(_, played, _) =
    world_entry_support.entry_holding_played(tables:, character: held, items:)
  let rules = world_entry_support.character_rules(character: played, tables:)
  let rules =
    Rules(
      ..rules,
      quests: character_settings.QuestRules(
        ..rules.quests,
        vendors: vendor_support.stocking(creature_ids: [74_812]),
      ),
    )
  let assert Some(opened) = vendor_support.walkers_window()
    as "the window of the test is open"
  #(
    character.State(
      ..played,
      items:,
      currencies: vendor_support.credits(total: 100_000),
      window: Some(interaction.Vendor(opened:)),
    ),
    rules,
  )
}

/// Whether the outs give the unit new gear.
fn gear_given(outs outs: List(Out)) -> Bool {
  list.any(outs, fn(out) {
    case out {
      character_out.ToUnit(unit_message.Copy(change: copy.GearChanged(..), ..)) ->
        True
      _ -> False
    }
  })
}

pub fn a_repaired_broken_item_gives_its_stats_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let broken = [weapon(item2_id: 13_176, location: 0, bag_index: 16, lost: 25)]
  let #(state, rules) = at_the_window(items: broken)
  let worn = fn(items) {
    gear.of_items(tables: rules.tables, items:, level: state.loaded.level)
  }
  let bare = worn([])
  let whole =
    worn([weapon(item2_id: 13_176, location: 0, bag_index: 16, lost: 0)])
  assert state.gear.properties == bare.properties
    && whole.properties != bare.properties
    as "broken, the weapon gives nothing"
  let #(asked, outs) =
    driver.steps(state:, rules:, messages: [repairs(guid: 60)])
  let assert Ok(Ask(..)) =
    list.find(outs, fn(out) {
      case out {
        Ask(..) -> True
        _ -> False
      }
    })
    as "the store is asked"
  let #(repaired, outs) =
    driver.steps(state: asked, rules:, messages: [saved()])
  assert repaired.gear.properties == whole.properties
    as "it gives its stats again"
  assert gear_given(outs:) as "the unit is given the gear"
}

/// An item offered in an open trade is repaired all the same, and the offer is taken back.
pub fn a_repair_of_an_offered_item_takes_the_offer_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) =
    at_the_window(items: [
      weapon(item2_id: 12_585, location: 1, bag_index: 0, lost: 10),
    ])
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      sends(intent_character.Trade(trade_asked.TradeInvite(TradeInvite(102)))),
    ])
  let assert [trades_rule.Inviting(invite:)] = traded(outs)
    as "the service is told of the invite"
  let deliver = fn(delivery) { character_message.TradeDelivered(delivery) }
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      deliver(trades_rule.Registered(invite:)),
      deliver(trades_rule.Resulted(invite, trades_rule.PlayerAcceptedInvite)),
    ])
  let #(state, outs) =
    driver.steps(state:, rules:, messages: [
      sends(intent_character.Trade(trade_asked.TradeItemAdd(TradeItemAdd(60)))),
    ])
  let assert [trades_rule.OfferItem(..)] = traded(outs) as "the offer is told"
  let #(state, _) = driver.steps(state:, rules:, messages: [repairs(guid: 60)])
  let #(_, outs) = driver.steps(state:, rules:, messages: [saved()])
  let assert [trades_rule.WithdrawItem(item_guid: 60, ..)] = traded(outs)
    as "the repaired item is no longer the one offered"
  Nil
}

fn traded(outs: List(Out)) -> List(trades_rule.Command) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.Traded(effect: trade.TellTrades(message:, ..)) ->
        Ok(message.command)
      _ -> Error(Nil)
    }
  })
}

/// The character as a member of guild 7.
fn member(state: character.State) -> character.State {
  character.State(
    ..state,
    guild: guild.State(
      ..guild.new(),
      service: guild.Up(again: False),
      settled: True,
      realm_id: 1,
      guild: Some(guilds.standing(1, guild: 7, rank: 0, members: 1)),
    ),
  )
}

/// The repair of the item `guid`, 0 for all, on the money of the guild `guild_id`.
fn repairs_on_guild(
  guid guid: Int,
  guild_id guild_id: Int,
  limit limit: Int,
) -> character_message.Message {
  sends(
    intent_character.Repair(
      repair_asked.VendorRepair(VendorRepair(item_guid: guid, guild_id:, limit:)),
    ),
  )
}

fn guild_answered(outcome: character_ask.Outcome) -> character_message.Message {
  character_message.Answered(outcome:)
}

fn service_says(answer: guilds_rule.BankAnswer) -> character_message.Message {
  guild_answered(character_ask.Banked(guilds_rule.BankAnswered(answer:)))
}

/// The guild repairs the outs ask of the guilds service: the guild, what is worn and the cost.
fn asked_of_the_guild(outs: List(Out)) {
  list.filter_map(outs, fn(out) {
    case out {
      character_out.AsksGuildRepair(guild:, worn:, cost:, ..) ->
        Ok(#(guild, worn, cost))
      _ -> Error(Nil)
    }
  })
}

pub fn a_repair_with_the_players_own_guild_is_asked_and_another_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let items = [
    weapon(item2_id: 13_176, location: 0, bag_index: 16, lost: 25),
  ]
  let #(state, rules) = at_the_window(items:)
  let state = member(state)
  let credits = state.currencies
  let worn = [store.DurabilityChange(item_guid: 60, lost: 25)]
  let refusal = durability_support.refusal_frame(code: 20)

  let #(asked, outs) =
    driver.steps(state:, rules:, messages: [
      repairs_on_guild(guid: 60, guild_id: 7, limit: 0),
    ])
  let assert [#(GuildId(7), named, cost)] = asked_of_the_guild(outs)
    as "one item: the client's limit of 0 is not read"
  assert named == worn && cost > 0
  assert asked.items == items as "worn until the guild has paid"

  // The purse does not count: the guild pays.
  let penniless =
    character.State(..state, currencies: vendor_support.credits(total: 0))
  let #(_, outs) =
    driver.steps(state: penniless, rules:, messages: [
      repairs_on_guild(guid: 0, guild_id: 7, limit: cost),
    ])
  assert asked_of_the_guild(outs) == [#(GuildId(7), worn, cost)]
    as "all, within the client's limit"

  list.each(
    [
      #("another guild", state, repairs_on_guild(60, 8, 0)),
      #("no guild at all", at_the_window(items:).0, repairs_on_guild(60, 7, 0)),
      #("all over the limit", state, repairs_on_guild(0, 7, cost - 1)),
    ],
    fn(row) {
      let #(what, state, message) = row
      let #(_, outs) = driver.steps(state:, rules:, messages: [message])
      assert asked_of_the_guild(outs) == [] as what
      assert dorian_support.frames_of(outs:) == [refusal] as what
    },
  )

  // The guild paid: the item is whole and the purse as it was.
  let #(repaired, outs) =
    driver.steps(state: asked, rules:, messages: [
      service_says(guilds_rule.Repaired),
    ])
  assert repaired.items
    == [weapon(item2_id: 13_176, location: 0, bag_index: 16, lost: 0)]
  assert repaired.currencies == credits
  assert loot.written(outs:)
    == [
      durability_support.durability_frame(guid: 60, fraction: 1.0),
      durability_support.repair_done_frame(),
    ]
  assert gear_given(outs:)

  // The service refused: nothing changes.
  list.each(
    [
      service_says(guilds_rule.Refused(guild_result.InsufficientMoneyInGuild)),
      guild_answered(character_ask.NotRunning),
    ],
    fn(answer) {
      let #(after, outs) =
        driver.steps(state: asked, rules:, messages: [answer])
      assert after.items == items && after.currencies == credits
      assert dorian_support.frames_of(outs:) == [refusal]
    },
  )

  // No answer: the guild may have paid, so the save at the connection's end must not write
  // the old wear over the repair.
  list.each(
    [
      service_says(guilds_rule.Unknown),
      guild_answered(character_ask.NoAnswerInTime),
      guild_answered(character_ask.EndedBeforeAnswer),
    ],
    fn(answer) {
      let #(after, _) = driver.steps(state: asked, rules:, messages: [answer])
      assert after.items == []
    },
  )
}
