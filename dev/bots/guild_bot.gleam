//// The guild actions of a scripted client (found a guild at a registrar, invite, kick and the
//// other operations, answer an invite, move money with the bank): each encodes its message with
//// the codec and sends it as a world message.

import bots/game_client.{type Game}
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/guild_bank_bag_move.{type GuildBankBagMove}
import genesis_prime/data/message/guild_bank_item_move.{type GuildBankItemMove}
import genesis_prime/data/message/guild_bank_money_request.{
  GuildBankMoneyRequest,
}
import genesis_prime/data/message/guild_bank_tab_open.{GuildBankTabOpen}
import genesis_prime/data/message/guild_bank_tab_request.{GuildBankTabRequest}
import genesis_prime/data/message/guild_invite_response.{GuildInviteResponse}
import genesis_prime/data/message/guild_operation.{type GuildOperation}
import genesis_prime/data/message/guild_operation_request.{GuildOperationRequest}
import genesis_prime/data/message/guild_perk_activate.{GuildPerkActivate}
import genesis_prime/data/message/guild_register.{GuildRegister}
import genesis_prime/data/message/guild_standard.{GuildStandard}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}

/// Asks the registrar `unit_id`, whose window the client has opened, to found the guild `name`
/// with three ranks and no holomark.
pub fn found(game game: Game, unit_id unit_id: Int, name name: String) -> Nil {
  register(game:, guild_type: guild_kind.guild.guild_type, unit_id:, name:)
}

/// Founds the circle `name`, which takes no registrar (`0x140584490.circle`).
pub fn found_circle(game game: Game, name name: String) -> Nil {
  register(game:, guild_type: guild_kind.circle.guild_type, unit_id: 0, name:)
}

fn register(
  game game: Game,
  guild_type guild_type: Int,
  unit_id unit_id: Int,
  name name: String,
) -> Nil {
  let none = GuildStandardPart(part_id: 0, color_1: 0, color_2: 0, color_3: 0)
  game_client.send_encoded(
    game:,
    message_id: guild_register.message_id,
    encoded: guild_register.encode(GuildRegister(
      unit_id:,
      guild_type:,
      name:,
      master_rank_name: "Leader",
      council_rank_name: "Council",
      member_rank_name: "Member",
      standard: GuildStandard(
        background_icon: none,
        foreground_icon: none,
        scan_lines: none,
      ),
      alternate_cost: 0,
    )),
  )
}

/// The operation on the guild `guild_id`, about the player `name` where it names one.
pub fn operate(
  game game: Game,
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  operation operation: GuildOperation,
  name name: String,
) -> Nil {
  operate_rank(game:, realm_id:, guild_id:, operation:, rank: 0, data: 0, name:)
}

/// The operation about the rank slot `rank`, counted from 0, with its data value: a rank's
/// permission word, say.
pub fn operate_rank(
  game game: Game,
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  operation operation: GuildOperation,
  rank rank: Int,
  data data: Int,
  name name: String,
) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: guild_operation_request.message_id,
    encoded: guild_operation_request.encode(GuildOperationRequest(
      realm_id:,
      guild_id:,
      rank:,
      data:,
      name:,
      operation:,
    )),
  )
}

/// Activates the guild's perk `perk` with the client's 0x4B2 (`0x14057fc00`).
pub fn activate_perk(
  game game: Game,
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  perk perk: Int,
) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: guild_perk_activate.message_id,
    encoded: guild_perk_activate.encode(GuildPerkActivate(
      realm_id:,
      guild_id:,
      rank: 0,
      data: perk,
      name: "",
      operation: guild_operation.ActivatePerk,
    )),
  )
}

/// Names the bank tab `tab`, counted from 0, with the client's 0x4B3, whose data is the tab
/// plus 100 (`0x14057f920`).
pub fn rename_tab(
  game game: Game,
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  tab tab: Int,
  name name: String,
) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: guild_bank_tab_request.message_id,
    encoded: guild_bank_tab_request.encode(GuildBankTabRequest(
      realm_id:,
      guild_id:,
      rank: 0,
      data: 100 + tab,
      name:,
      operation: guild_operation.RenameBankTab,
    )),
  )
}

/// Accepts the guild invite the client was shown.
pub fn accept(game game: Game) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: guild_invite_response.message_id,
    encoded: guild_invite_response.encode(GuildInviteResponse(accepted: 1)),
  )
}

/// Moves `amount` credits between the character and the guild's bank, at the banker whose window
/// the client has opened: a negative amount puts money in, in two's complement on the wire.
pub fn bank(
  game game: Game,
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  amount amount: Int,
) -> Nil {
  let written = case amount < 0 {
    True -> 0x1_0000_0000_0000_0000 + amount
    False -> amount
  }
  game_client.send_encoded(
    game:,
    message_id: guild_bank_money_request.message_id,
    encoded: guild_bank_money_request.encode(GuildBankMoneyRequest(
      realm_id:,
      guild_id:,
      amount: written,
    )),
  )
}

/// Asks for what the guild bank tab at the item location `location` holds, at the banker whose
/// window the client has opened.
pub fn open_tab(
  game game: Game,
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  location location: Int,
) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: guild_bank_tab_open.message_id,
    encoded: guild_bank_tab_open.encode(GuildBankTabOpen(
      realm_id:,
      guild_id:,
      location:,
    )),
  )
}

/// Moves an item between the bags and the guild bank.
pub fn move_bag_item(game game: Game, move move: GuildBankBagMove) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: guild_bank_bag_move.message_id,
    encoded: guild_bank_bag_move.encode(move),
  )
}

/// Moves an item inside the guild bank.
pub fn move_item(game game: Game, move move: GuildBankItemMove) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: guild_bank_item_move.message_id,
    encoded: guild_bank_item_move.encode(move),
  )
}
