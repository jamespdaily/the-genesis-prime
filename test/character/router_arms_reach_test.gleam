//// The messages of the character that no other rule test gives it: each still reaches its
//// feature. Each row holds the whole list of outs, as the rule made it before each of these
//// messages went to its feature in one call.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/group/group
import genesis_prime/character/guild/guild
import genesis_prime/character/guild/guild_invite
import genesis_prime/character/message as character_message
import genesis_prime/data/message/group_invite.{GroupInvite}
import genesis_prime/data/message/guild_bank_tab_request.{GuildBankTabRequest}
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/who_request.{WhoRequest}
import genesis_prime/platform/address/map_id
import genesis_prime/platform/step/step.{ConnectionId}
import genesis_prime/platform/store/store
import genesis_prime/shared/group/group_tell
import genesis_prime/shared/guild/guild_tell
import gleam/list
import gleam/string
import support/character_rule_driver_support as driver
import support/friendship_support
import support/groups_rule_support as groups
import support/out_line_support
import support/who_support
import tools/owned_test

/// The state and outs of one message.
fn taken(
  state: State,
  rules: Rules,
  message: character_message.Message,
) -> #(State, List(Out)) {
  character_rule.step(state:, rules:, now: world_entry_support.now(), message:)
}

fn lines(taken: #(State, List(Out))) -> List(String) {
  list.map(taken.1, out_line_support.line)
}

/// A player whose group, guild and channels features are in the world.
fn entered() -> #(State, Rules) {
  let #(state, rules) = friendship_support.a_player()
  let own_realm = friendship_support.realm()
  let #(state, _) =
    driver.steps(state:, rules:, messages: [
      character_message.GroupEntered(
        own_realm:,
        map: map_id.MapId(world_id: 870, instance: 0),
      ),
      character_message.GuildEntered(own_realm:),
      character_message.ChannelsEntered,
      character_message.WhoEntered,
    ])
  #(state, rules)
}

/// `state` after the watch each feature holds on its service ended.
fn without_services(state: State) -> State {
  let group_down = case state.group.service {
    group.Up(me:, ..) -> group.Down(me:)
    group.Down(..) | group.Unwatched -> panic as "the groups service is watched"
  }
  State(
    ..state,
    group: group.State(..state.group, service: group_down),
    guild: guild.State(..state.guild, service: guild.Down),
    channels: custom_channels.State(
      ..state.channels,
      service: custom_channels.Down,
    ),
  )
}

pub fn each_arm_no_other_test_reaches_gives_its_outs_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = entered()
  let own_realm = friendship_support.realm()
  let down = without_services(state)
  // The guilds service has said which guild the character is in, none, so an invite is shown.
  let settled = State(..state, guild: guild.State(..state.guild, settled: True))
  let #(veteran, veteran_rules) =
    driver.a_player_in(tables: rules.tables, level: 50, quests: [])
  let request = WhoRequest(terms: [], group_values: [])
  let invited =
    taken(
      settled,
      rules,
      character_message.GuildTold(tell: guild_tell.Invite(
        invitation: guild_tell.Invitation(
          from: ConnectionId(2),
          watch: 1,
          inviter: store.character_id(number: 7),
          inviter_name: "Bo",
          guild: store.GuildId(7),
          guild_name: "Herbalists",
        ),
        invitee: string.lowercase(state.loaded.name),
      )),
    )
  list.each(
    [
      #(
        "an invite asked for",
        taken(
          state,
          rules,
          character_message.GroupAsked(
            asked: group.Invites(GroupInvite(name: "Bo", realm_name: "")),
            own_realm:,
          ),
        ),
        ["Grouped Watch", "Grouped TellPeer"],
      ),
      #(
        "another connection's invite",
        taken(
          state,
          rules,
          character_message.GroupTold(
            tell: group_tell.Invite(
              from: ConnectionId(2),
              watch: 1,
              invitee: string.lowercase(state.loaded.name),
              inviter: groups.card(2),
            ),
            own_realm:,
          ),
        ),
        ["Grouped TellGroups"],
      ),
      #(
        "the groups retry",
        taken(
          down,
          rules,
          character_message.Timer(character_message.GroupRetryTimer),
        ),
        ["Grouped Watch", "Grouped TellGroups"],
      ),
      #(
        "a bank tab's text",
        taken(
          state,
          rules,
          character_message.GuildTabAsked(
            request: GuildBankTabRequest(
              realm_id: own_realm,
              guild_id: 7,
              rank: 0,
              data: 100,
              name: "Herbs",
              operation: guild_operation.RenameBankTab,
            ),
            own_realm:,
          ),
        ),
        ["Frames 0x4C9"],
      ),
      #("another connection's guild invite", invited, [
        "Frames 0x491",
        "Guilded Inviting",
        "Guilded Inviting",
      ]),
      #(
        "a held guild invite runs out",
        taken(
          invited.0,
          rules,
          character_message.Timer(
            character_message.GuildInviteTimer(
              invite: guild_invite.first_number(),
            ),
          ),
        ),
        ["Frames 0x4C9", "Guilded Inviting"],
      ),
      #(
        "the guilds retry",
        taken(
          down,
          rules,
          character_message.Timer(character_message.GuildRetryTimer),
        ),
        ["Guilded Watch", "Guilded TellGuilds"],
      ),
      #(
        "the channels retry",
        taken(
          down,
          rules,
          character_message.Timer(character_message.ChannelRetryTimer),
        ),
        ["Channelled Watch", "Channelled TellChannels"],
      ),
      #(
        "the rotation asked for",
        taken(
          veteran.character,
          veteran_rules,
          character_message.RotationAsked(content_type: 2),
        ),
        ["Frames 0x7CA"],
      ),
      #(
        "a who request",
        taken(state, rules, character_message.WhoAsked(request:)),
        ["Listed ReadTable"],
      ),
      #(
        "the who table's rows",
        taken(
          state,
          rules,
          character_message.WhoFound(
            asker: who_support.player(character: 1, name: "Ann"),
            request:,
            found: Ok([]),
          ),
        ),
        ["Frames 0x95A"],
      ),
    ],
    fn(row) {
      let #(name, outs, expected) = row
      assert #(name, lines(outs)) == #(name, expected)
    },
  )
}
