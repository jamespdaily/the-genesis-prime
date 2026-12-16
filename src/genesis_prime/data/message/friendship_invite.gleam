//// A stub that compiles: the record of one friend invite of the 0x03BA list.

pub type FriendshipInvite {
  FriendshipInvite(
    invite_id: Int,
    realm_id: Int,
    character_id: Int,
    state: Int,
    days_until_expiry: Int,
    note: String,
    character_name: String,
    class_id: Int,
    path_id: Int,
    level: Int,
  )
}
