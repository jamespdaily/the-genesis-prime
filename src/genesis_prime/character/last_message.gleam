//// What the link is told of a unit's messages to the character, and which are a unit's last: the
//// one answer the host's port, the link's telling and the tests share. A unit ends with exactly one
//// of them: `UnitEnded`, `MapEnded`, `MapLost` or `UnitFailed`, or `UnitLost` when the host saw it stop with
//// none.

import genesis_prime/character/message.{type Message}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/unit/unit_carried.{type Carried}

/// What the link is told of a message the unit sent the character.
pub type ForLink {
  /// The unit's last message.
  Last(from: UnitAddress)
  /// The unit forwarded the client message the link numbered `seq`: the character has it.
  Took(seq: Int)
}

/// What the link is told of `message`, or `Error(Nil)` when it is told nothing.
pub fn for_link(message message: Message) -> Result(ForLink, Nil) {
  case message {
    message.Forwarded(seq:, ..) -> Ok(Took(seq:))
    message.UnitEnded(from:, ..)
    | message.MapEnded(from:, ..)
    | message.MapLost(from:, ..)
    | message.UnitFailed(from:, ..)
    | message.UnitLost(from:) -> Ok(Last(from:))
    message.Start(..)
    | message.Stop(..)
    | message.Pause
    | message.Resume
    | message.Event(..)
    | message.Expiring(..)
    | message.VisitReading(..)
    | message.ItemsGiven(..)
    | message.CurrencySet(..)
    | message.AccountCurrencySet(..)
    | message.AccountItemGiven(..)
    | message.Settle
    | message.DailyLoginEntered
    | message.DailyLoginRequested
    | message.RewardTrackClaimRequested(..)
    | message.ChallengeChosen(..)
    | message.GenericUnlockRequested(..)
    | message.ItemSalvageRequested(..)
    | message.PathExperienceAdd(..)
    | message.TitleGranted(..)
    | message.TitleRevoked(..)
    | message.TitleShowRequested(..)
    | message.Credited(..)
    | message.HeldChanged(..)
    | message.MatchMoved(..)
    | message.QuestDone(..)
    | message.Spend(..)
    | message.Learn(..)
    | message.Bind(..)
    | message.Recall(..)
    | message.LeavePlot(..)
    | message.RapidTransport(..)
    | message.Craft(..)
    | message.GridFinish(..)
    | message.Timer(..)
    | message.Completing(..)
    | message.Drawn(..)
    | message.Answered(..)
    | message.Reported(..)
    | message.ReportLate(..)
    | message.MemberReport(..)
    | message.Camped(..)
    | message.Fired(..)
    | message.Faced(..)
    | message.MapChange(..)
    | message.Save(..)
    | message.SaveRetry
    | message.Applied(..)
    | message.Chatted(..)
    | message.Told(..)
    | message.FriendTold(..)
    | message.Informed(..)
    | message.RotationAsked(..)
    | message.RollRequested(..)
    | message.Emoted(..)
    | message.FlightPurchased(..)
    | message.Friended(..)
    | message.MailEntered(..)
    | message.GroupEntered(..)
    | message.GroupAsked(..)
    | message.GroupTold(..)
    | message.GroupDelivered(..)
    | message.ChannelsEntered
    | message.ChannelAsked(..)
    | message.ChannelDelivered(..)
    | message.GuildEntered(..)
    | message.GuildAsked(..)
    | message.GuildDelivered(..)
    | message.GuildTold(..)
    | message.GuildInviteAnswered(..)
    | message.TradeDelivered(..)
    | message.ReportAsked(..)
    | message.KeysAsked(..)
    | message.Presence(..)
    | message.WhoEntered
    | message.WhoAsked(..)
    | message.WhoFound(..)
    | message.EntranceAsked(..)
    | message.ResetAsked(..)
    | message.FriendsEntered
    | message.FriendsRead(..) -> Error(Nil)
  }
}

/// The unit that sent `message` as its last, or `Error(Nil)` for any other message.
pub fn from_unit(message message: Message) -> Result(UnitAddress, Nil) {
  case for_link(message:) {
    Ok(Last(from:)) -> Ok(from)
    Ok(Took(..)) | Error(Nil) -> Error(Nil)
  }
}

/// What the next stay goes on from, when `message` is the unit's end after its leave
/// (`UnitEnded`); `Error(Nil)` for any other message.
pub fn carried_of(message message: Message) -> Result(Carried, Nil) {
  case message {
    message.UnitEnded(carried:, ..) | message.MapLost(carried:, ..) ->
      Ok(carried)
    message.MapEnded(..)
    | message.UnitFailed(..)
    | message.UnitLost(..)
    | message.Start(..)
    | message.Stop(..)
    | message.Pause
    | message.Resume
    | message.Forwarded(..)
    | message.Event(..)
    | message.Expiring(..)
    | message.VisitReading(..)
    | message.ItemsGiven(..)
    | message.CurrencySet(..)
    | message.AccountCurrencySet(..)
    | message.AccountItemGiven(..)
    | message.Settle
    | message.DailyLoginEntered
    | message.DailyLoginRequested
    | message.RewardTrackClaimRequested(..)
    | message.ChallengeChosen(..)
    | message.GenericUnlockRequested(..)
    | message.ItemSalvageRequested(..)
    | message.PathExperienceAdd(..)
    | message.TitleGranted(..)
    | message.TitleRevoked(..)
    | message.TitleShowRequested(..)
    | message.Credited(..)
    | message.HeldChanged(..)
    | message.MatchMoved(..)
    | message.QuestDone(..)
    | message.Spend(..)
    | message.Learn(..)
    | message.Bind(..)
    | message.Recall(..)
    | message.LeavePlot(..)
    | message.RapidTransport(..)
    | message.Craft(..)
    | message.GridFinish(..)
    | message.Timer(..)
    | message.Completing(..)
    | message.Drawn(..)
    | message.Answered(..)
    | message.Reported(..)
    | message.ReportLate(..)
    | message.MemberReport(..)
    | message.Camped(..)
    | message.Fired(..)
    | message.Faced(..)
    | message.MapChange(..)
    | message.Save(..)
    | message.SaveRetry
    | message.Applied(..)
    | message.Chatted(..)
    | message.Told(..)
    | message.FriendTold(..)
    | message.Informed(..)
    | message.RotationAsked(..)
    | message.RollRequested(..)
    | message.Emoted(..)
    | message.FlightPurchased(..)
    | message.Friended(..)
    | message.MailEntered(..)
    | message.GroupEntered(..)
    | message.GroupAsked(..)
    | message.GroupTold(..)
    | message.GroupDelivered(..)
    | message.ChannelsEntered
    | message.ChannelAsked(..)
    | message.ChannelDelivered(..)
    | message.GuildEntered(..)
    | message.GuildAsked(..)
    | message.GuildDelivered(..)
    | message.GuildTold(..)
    | message.GuildInviteAnswered(..)
    | message.TradeDelivered(..)
    | message.ReportAsked(..)
    | message.KeysAsked(..)
    | message.Presence(..)
    | message.WhoEntered
    | message.WhoAsked(..)
    | message.WhoFound(..)
    | message.EntranceAsked(..)
    | message.ResetAsked(..)
    | message.FriendsEntered
    | message.FriendsRead(..) -> Error(Nil)
  }
}
