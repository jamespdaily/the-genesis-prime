//// A stub that compiles: the values of FriendshipInviteAnswer are not named yet.

pub type FriendshipInviteAnswer {
  Mutual
  Accept
  Decline
  Ignore
  Other(Int)
}

pub fn to_value(_value: FriendshipInviteAnswer) -> Int {
  0
}

pub fn from_value(_number: Int) -> FriendshipInviteAnswer {
  Other(0)
}
