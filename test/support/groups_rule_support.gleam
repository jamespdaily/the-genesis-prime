//// What the tests of the groups service's rule share: the players of a test, numbered from 1
//// (each character on the connection of its own number), the steps that bring them into the
//// world and into a group, and what a step sends to whom. The player details are the tests'
//// own choices; the leader's flags word is bits 1 (bCanInvite) and 2 (bCanKick) of the
//// client's table at 0x140c39100.

import genesis_prime/data/message/group_character.{type GroupCharacter}
import genesis_prime/platform/groups/groups_rule.{
  type Card, type Command, type Delivery, type GroupId, type Identity,
  type InviteId, type Member, type State, type Token, Card, Identity, Member,
  Message,
}
import genesis_prime/platform/step/step.{
  type EndKind, type Event, type Input, type QuietServiceStep, type TimerId,
  type WatchId, ConnectionId, Input, Now,
}
import gleam/int
import gleam/list
import support/connection_rule_support as support
import tools/group_details

/// The realm every player of a test is of.
pub const realm = 1

/// The leader's flags word: bits 1 and 2.
pub const leader_flags = 6

pub fn name(number: Int) -> String {
  case number {
    1 -> "Ann"
    2 -> "Bo"
    3 -> "Cy"
    4 -> "Dee"
    5 -> "Eve"
    6 -> "Fay"
    _ -> "Gus"
  }
}

pub fn id(number: Int) -> Identity {
  Identity(realm_id: realm, character_id: number)
}

/// The member record's details of a player named `name`, of the faction `faction_id`.
pub fn details(
  name name: String,
  faction_id faction_id: Int,
) -> GroupCharacter {
  group_details.details(realm_id: realm, name:, faction_id:)
}

pub fn card(number: Int) -> Card {
  Card(
    identity: id(number),
    details: details(name: name(number), faction_id: 166),
  )
}

/// The member record of the player `number` as its group's leader.
pub fn leader(number: Int) -> Member {
  Member(card: card(number), flags: leader_flags)
}

/// The member record of the player `number` as a member with no flag.
pub fn member(number: Int) -> Member {
  Member(card: card(number), flags: 0)
}

/// The service's word that its player is in the group `number` that `leader` leads, of five
/// places, with these members.
pub fn joined(
  number number: Int,
  leader leader: Identity,
  members members: List(Member),
) -> Delivery {
  groups_rule.Joined(roster: groups_rule.Roster(
    group: groups_rule.GroupId(number),
    leader:,
    max_size: 5,
    members:,
  ))
}

/// The rule with the settings it ships, and no one in the world.
pub fn empty() -> State {
  groups_rule.new(groups_rule.rule(start: 0).settings)
}

pub type Step =
  QuietServiceStep(groups_rule.Addressed)

/// The step on what the connection `connection` tells.
pub fn told(
  state state: State,
  connection connection: Int,
  command command: Command,
) -> #(State, Step) {
  groups_rule.step(
    state,
    support.input(
      step.OwnEvent(
        step.Told(message: Message(
          connection: ConnectionId(connection),
          command:,
        )),
      ),
    ),
  )
}

/// The step on what the connection `connection` tells at the time `at_ms`.
pub fn told_at(
  state state: State,
  connection connection: Int,
  command command: Command,
  at_ms at_ms: Int,
) -> #(State, Step) {
  let message = Message(connection: ConnectionId(connection), command:)
  groups_rule.step(state, input_at(at_ms, step.OwnEvent(step.Told(message:))))
}

/// The input at the time `at_ms`. The server's monotonic clock is the BEAM's, which runs
/// below zero and apart from the system's clock.
fn input_at(at_ms: Int, event: Event(own)) -> Input(own) {
  let input = support.input_at_time(ms: at_ms, event:)
  let monotonic_ms = input.now.monotonic_ms - 576_000_000_000
  Input(..input, now: Now(..input.now, monotonic_ms:))
}

/// The step on the timer `timer` firing.
pub fn fired(state state: State, timer timer: TimerId) -> #(State, Step) {
  groups_rule.step(
    state,
    support.input(step.OwnEvent(step.ServiceTimerFired(timer:))),
  )
}

/// The step on the timer `timer` firing at the time `at_ms`.
pub fn fired_at(
  state state: State,
  timer timer: TimerId,
  at_ms at_ms: Int,
) -> #(State, Step) {
  let event = step.OwnEvent(step.ServiceTimerFired(timer:))
  groups_rule.step(state, input_at(at_ms, event))
}

/// The step on the end of the watch `watch`.
pub fn ended(
  state state: State,
  watch watch: WatchId,
  end end: EndKind,
) -> #(State, Step) {
  groups_rule.step(state, support.input(step.WatchEnded(watch:, end:)))
}

/// The player of `card` is in the world, and waits for no answer if it is in no group.
pub fn here(card card: Card) -> Command {
  groups_rule.Present(card:, awaits_answer: False)
}

/// The player `number` enters the world on its own connection: the state after and the watch
/// opened on the connection.
pub fn present(state state: State, number number: Int) -> #(State, WatchId) {
  let #(state, done) =
    told(state:, connection: number, command: here(card(number)))
  let assert [#(watch, _)] = support.watches(done)
    as "a player who enters the world is watched"
  #(state, watch)
}

/// The players `numbers` in the world.
pub fn world(numbers numbers: List(Int)) -> State {
  list.fold(numbers, empty(), fn(state, number) { present(state:, number:).0 })
}

/// `inviter` invites `target`, as the target's connection tells it after its ignore check.
pub fn offer(
  state state: State,
  inviter inviter: Int,
  target target: Int,
) -> #(State, Step) {
  told(
    state:,
    connection: target,
    command: groups_rule.Offer(from: card(inviter), to: card(target)),
  )
}

/// The invite the step shows the player `number`.
pub fn invite_in(done done: Step, number number: Int) -> InviteId {
  let assert [invite] =
    list.filter_map(to(done:, number:), fn(delivery) {
      case delivery {
        groups_rule.Invited(invite:, ..) -> Ok(invite)
        _ -> Error(Nil)
      }
    })
    as "the player is shown one invite"
  invite
}

/// The timer the step starts, and how long it is.
pub fn timer_in(done: Step) -> TimerId {
  let assert [#(timer, _)] = support.service_timers_started(done)
    as "the step starts one timer"
  timer
}

/// The player `number` answers the invite.
pub fn answer(
  state state: State,
  number number: Int,
  invite invite: InviteId,
  accept accept: Bool,
) -> #(State, Step) {
  told(
    state:,
    connection: number,
    command: groups_rule.Answer(invite:, accept:, card: card(number)),
  )
}

/// `inviter` invites `target` and `target` accepts.
pub fn join(
  state state: State,
  inviter inviter: Int,
  target target: Int,
) -> #(State, Step) {
  let #(state, offered) = offer(state:, inviter:, target:)
  answer(
    state:,
    number: target,
    invite: invite_in(done: offered, number: target),
    accept: True,
  )
}

/// The group the step tells the player `number` it has joined.
pub fn group_in(done done: Step, number number: Int) -> GroupId {
  let assert [group] =
    list.filter_map(to(done:, number:), fn(delivery) {
      case delivery {
        groups_rule.Joined(roster:) -> Ok(roster.group)
        _ -> Error(Nil)
      }
    })
    as "the player is told it has joined one group"
  group
}

/// The players in the world with the group `leader` leads, `members` in the order they joined.
pub fn group_of(
  state state: State,
  leader leader: Int,
  members members: List(Int),
) -> #(State, GroupId) {
  let assert [first, ..rest] = members as "a group has a second member"
  let #(state, joined) = join(state:, inviter: leader, target: first)
  let group = group_in(done: joined, number: first)
  let state =
    list.fold(rest, state, fn(state, number) {
      join(state:, inviter: leader, target: number).0
    })
  #(state, group)
}

/// The players 1 to `size` in the world, in one group the player 1 leads.
pub fn group(size size: Int) -> #(State, GroupId) {
  let numbers = numbers(size)
  let assert [leader, ..members] = numbers as "a group has a leader"
  group_of(state: world(numbers), leader:, members:)
}

/// The numbers 1 to `count`.
pub fn numbers(count: Int) -> List(Int) {
  int.range(from: count, to: 0, with: [], run: list.prepend)
}

/// What the step sends the connection `connection`: each delivery with the character it is for.
pub fn reaching(
  done done: Step,
  connection connection: Int,
) -> List(#(Identity, Delivery)) {
  list.filter_map(support.sends(done), fn(send) {
    case send {
      #(number, addressed) if number == connection ->
        Ok(#(addressed.to, addressed.delivery))
      _ -> Error(Nil)
    }
  })
}

/// What the step sends the player `number` on its own connection, in order.
pub fn to(done done: Step, number number: Int) -> List(Delivery) {
  list.map(reaching(done:, connection: number), fn(sent) {
    assert sent.0 == id(number)
      as "a delivery names the character of the connection it goes to"
    sent.1
  })
}

/// The number of deliveries the step sends.
pub fn sent_count(done: Step) -> Int {
  list.length(support.sends(done))
}

/// The join request the step shows the player `number`.
pub fn token_in(done done: Step, number number: Int) -> Token {
  let assert [token] =
    list.filter_map(to(done:, number:), fn(delivery) {
      case delivery {
        groups_rule.JoinRequested(token:, ..) -> Ok(token)
        _ -> Error(Nil)
      }
    })
    as "the player is shown one join request"
  token
}

/// The player `requester` asks to join the group of `member`, as the member's connection tells
/// it after its ignore check.
pub fn request(
  state state: State,
  requester requester: Int,
  member member: Int,
) -> #(State, Step) {
  told(
    state:,
    connection: member,
    command: groups_rule.Request(
      requester: card(requester),
      member: card(member),
    ),
  )
}

/// The values of the player `number`, whose health is `health`: the rest are the tests' own.
pub fn values(
  number number: Int,
  health health: Int,
) -> groups_rule.MemberValues {
  groups_rule.MemberValues(
    level: 12,
    path: 1,
    health:,
    max_health: 1000,
    shield: 0,
    max_shield: 0,
    interrupt_armor: 0,
    max_interrupt_armor: 0,
    absorption: 0,
    max_absorption: 0,
    mana: 0.0,
    max_mana: 0.0,
    world_id: 870,
    world_zone_id: 1417,
    x: int.to_float(number),
    y: 0.0,
    z: 0.0,
    in_combat: False,
    terrain_loaded: True,
  )
}

/// The player `number` reports `health` on its own connection, as the request `number`.
pub fn report(
  state state: State,
  number number: Int,
  health health: Int,
) -> #(State, Step) {
  told(
    state:,
    connection: number,
    command: groups_rule.Report(
      from: id(number),
      request: number,
      values: values(number:, health:),
    ),
  )
}

/// The members and health of each `MemberNews` the step sends the player `number`.
pub fn news(done done: Step, number number: Int) -> List(List(#(Int, Int))) {
  list.filter_map(to(done:, number:), fn(delivery) {
    case delivery {
      groups_rule.MemberNews(members:, ..) ->
        Ok(
          list.map(members, fn(changed) {
            #(changed.member.character_id, changed.values.health)
          }),
        )
      _ -> Error(Nil)
    }
  })
}

/// The group 3 of the players 1 and 2, which the player 1 leads.
pub fn roster_of_group_3() -> groups_rule.Roster {
  groups_rule.Roster(
    group: groups_rule.GroupId(3),
    leader: id(1),
    max_size: 5,
    members: [leader(1), member(2)],
  )
}
