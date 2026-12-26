//// What the character's own flows do with a crafted weapon (`circuit.Crafted`): who may wear
//// it, and what a trade, a mail and a chat link tell of it. Expected values come from these
//// places.
//// - `0x1403b4710.required_level`: the level asked is the power core's. Item2 81404 asks for
////   level 14 and Item2 84107, a power core, for level 15.
//// - `opcode.0x18e`, `opcode.0x5a3.attachment_properties` and `0x1404112e0`: the trade entry,
////   the mail attachment and the chat record each hold the property word, the core and five
////   multipliers, as 32-bit floats; the chat record also holds the maker.
//// - `0x140591bd0`: one click of charge is 1/16 of a multiplier.
//// - `opcode.0x111.shared_item_random_stats`: the word of a weapon whose entries chose
////   properties 32 and 5.

import character/item/equip_requirement_support
import character/world_entry_support
import genesis_prime/character/character_rule
import genesis_prime/character/chat/chat
import genesis_prime/character/item/equip_requirement.{
  type Wearer, Refused, Wearable, Wearer,
}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/chat_format.{ItemGuid}
import genesis_prime/data/message/chat_format_item_guid.{ChatFormatItemGuid}
import genesis_prime/data/message/chat_format_item_record
import genesis_prime/data/message/send_chat_line
import genesis_prime/data/message/trade_asked
import genesis_prime/data/message/trade_item_add.{TradeItemAdd}
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store.{
  type HeldItem, HeldItem, ItemWords, MailedItem,
}
import genesis_prime/shared/tradeskill/circuit.{Crafted}
import gleam/list
import gleam/option.{type Option, None, Some}
import support/character_intent_support
import support/character_tables
import support/chat_support
import support/fixture_tables
import support/mail_support
import support/trade_desk_support as desk
import support/vendor_support
import tools/owned_test

const weapon = 81_404

const core = 84_107

const maker = 900

/// The word of a weapon whose entries chose properties 32 and 5, split to Assault.
const word = 0x0100000000000621

fn crafted() -> Option(circuit.Crafted) {
  Some(Crafted(
    core_item2_id: Item2Id(fixture_tables.root("Item2", core)),
    property_ids: [32, 5, 0, 0, 0],
    charges: [1, -4, 0, 0, 0],
    charge_step: 32,
    split: 0,
    crafter_character_id: maker,
  ))
}

/// The multipliers of `crafted`, as the messages' 32-bit floats.
fn multipliers() -> List(Int) {
  // 1.0625, 0.75 and three times 1.0.
  [0x3F880000, 0x3F400000, 0x3F800000, 0x3F800000, 0x3F800000]
}

fn held(crafted crafted: Option(circuit.Crafted)) -> HeldItem {
  let item =
    vendor_support.in_bag(
      guid: 11,
      item2_id: fixture_tables.root("Item2", weapon),
      index: 0,
      count: 1,
    )
  HeldItem(..item, words: ItemWords(..item.words, crafted:))
}

/// An Engineer of the level who may use the weapon.
fn swordsman(level level: Int) -> Wearer {
  let engineer = equip_requirement_support.engineer()
  equip_requirement_support.at_level(
    wearer: Wearer(..engineer, item_proficiencies: 66 + 16),
    level:,
  )
}

pub fn a_crafted_item_needs_the_cores_required_level_test() -> Nil {
  use <- owned_test.run(10_000)
  let verdict = fn(level, crafted) {
    let assert Ok(verdict) =
      equip_requirement.check(
        tables: fixture_tables.shared(),
        item2_id: Item2Id(fixture_tables.root("Item2", weapon)),
        crafted:,
        wearer: swordsman(level:),
      )
      as "the item's and the core's rows are in the tables"
    verdict
  }
  assert verdict(14, None) == Wearable as "the plain weapon asks for level 14"
  assert verdict(14, crafted()) == Refused(code: 42)
    as "one level below the core's 15"
  assert verdict(15, crafted()) == Wearable
}

pub fn trade_mail_and_chat_carry_a_crafted_items_core_and_multipliers_test() -> Nil {
  use <- owned_test.run(10_000)
  let core_id = fixture_tables.root("Item2", core)
  let item = held(crafted())

  // The trade's entry.
  let played =
    desk.opened()
    |> desk.with_person(number: desk.ann, change: fn(person) {
      desk.Person(..person, items: [item])
    })
    |> desk.does(desk.ann, trade_asked.TradeItemAdd(TradeItemAdd(11)))
  assert desk.written(played, number: desk.bo)
    == [
      desk.CraftedAdded(
        core_item2_id: core_id,
        multipliers: multipliers(),
        random_stats: word,
      ),
    ]
    as "opcode.0x18e"

  // The attachment of a mail.
  let #(state, rules) = mail_support.a_player(credits: 0)
  let #(asking, _) =
    character_rule.step(
      state:,
      rules:,
      now: world_entry_support.now(),
      message: character_message.MailEntered(own_realm: mail_support.realm()),
    )
  let stored =
    store.StoredMail(
      ..mail_support.stored(
        mail_id: 1,
        sender: 77,
        subject: "A",
        body: "B",
        read: False,
      ),
      items: [
        MailedItem(
          item_guid: item.item_guid,
          item2_id: item.item2_id,
          stack_count: 1,
          words: item.words,
        ),
      ],
    )
  let #(_, outs) =
    mail_support.mail_answered(
      state: asking,
      rules:,
      answer: mail_support.due(mails: [stored]),
    )
  let assert [inbox] = mail_support.inboxes_of(outs:)
  let assert [entry] = inbox.mails
  let assert [attachment] = entry.attachments
  let assert [first, second, third, fourth, fifth] = multipliers()
  assert #(
      attachment.random_stat_word,
      attachment.category_id,
      attachment.multipliers,
    )
    == #(word, core_id, <<
      first:size(32)-little,
      second:size(32)-little,
      third:size(32)-little,
      fourth:size(32)-little,
      fifth:size(32)-little,
    >>)
    as "opcode.0x5a3.attachment_properties"

  // A chat line that links it.
  let #(_, effects) =
    chat.take(
      chat: chat_support.a_chat(),
      asked: character_intent_support.chat(
        message_id: send_chat_line.message_id,
        body: chat_support.body(
          type_id: 4,
          channel_id: 0,
          text: "see [Sword] now",
          formats: [
            ItemGuid(ChatFormatItemGuid(start: 4, end: 11, item_guid: 11)),
          ],
          message_id: 1,
        ),
      ),
      realm_name: "Test Realm",
      connection: ConnectionId(1),
      tables: character_tables.shared(),
      dev_commands: False,
      items: [item],
    )
  let assert [said] =
    list.filter_map(effects, fn(effect) {
      case effect {
        chat.TellSay(said:) -> Ok(said)
        _ -> Error(Nil)
      }
    })
    as "the line is said to the map"
  let assert [
    chat_format.ItemRecord(chat_format_item_record.ChatFormatItemRecord(
      item: linked,
      ..,
    )),
  ] = said.line.formats
    as "the link is sent as item data"
  assert #(
      linked.random_stats,
      linked.budget_item_id,
      linked.stat_multipliers,
      linked.crafter_character_id,
    )
    == #(word, core_id, multipliers(), maker)
    as "0x1404112e0"
}
