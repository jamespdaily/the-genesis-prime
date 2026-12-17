//// Generated from `schema.toml` by `tools/generate_messages`;
//// never edited by hand.
////
//// The values of GuildResult that `schema.toml` names, each with the evidence
//// for its meaning, and `Other` for any value it does not name.

/// The values of a field, as the client's code names them.
pub type GuildResult {
  /// The value 0, the fact file's `lua.GuildLib.GuildResult`.
  Success
  /// The value 1, the fact file's `lua.GuildLib.GuildResult`.
  AtMaxGuildCount
  /// The value 2, the fact file's `lua.GuildLib.GuildResult`.
  InvalidEmblemSelected
  /// The value 3, the fact file's `lua.GuildLib.GuildResult`.
  InvalidGuildName
  /// The value 4, the fact file's `lua.GuildLib.GuildResult`.
  NotInAGuild
  /// The value 5, the fact file's `lua.GuildLib.GuildResult`.
  RankLacksSufficientPermissions
  /// The value 6, the fact file's `lua.GuildLib.GuildResult`.
  UnknownCharacter
  /// The value 7, the fact file's `lua.GuildLib.GuildResult`.
  CharacterCannotJoinMoreGuilds
  /// The value 8, the fact file's `lua.GuildLib.GuildResult`.
  CharacterAlreadyHasAGuildInvite
  /// The value 9, the fact file's `lua.GuildLib.GuildResult`.
  CharacterInvited
  /// The value 10, the fact file's `lua.GuildLib.GuildResult`.
  GuildmasterCannotLeaveGuild
  /// The value 11, the fact file's `lua.GuildLib.GuildResult`.
  CharacterNotInYourGuild
  /// The value 12, the fact file's `lua.GuildLib.GuildResult`.
  CannotKickHigherOrEqualRankedMember
  /// The value 13, the fact file's `lua.GuildLib.GuildResult`.
  KickedMember
  /// The value 14, the fact file's `lua.GuildLib.GuildResult`.
  NoPendingInvites
  /// The value 15, the fact file's `lua.GuildLib.GuildResult`.
  PendingInviteExpired
  /// The value 16, the fact file's `lua.GuildLib.GuildResult`.
  CannotPromoteMemberAboveYourRank
  /// The value 17, the fact file's `lua.GuildLib.GuildResult`.
  PromotedToGuildMaster
  /// The value 18, the fact file's `lua.GuildLib.GuildResult`.
  PromotedMember
  /// The value 19, the fact file's `lua.GuildLib.GuildResult`.
  CanOnlyDemoteLowerRankedMembers
  /// The value 20, the fact file's `lua.GuildLib.GuildResult`.
  MemberIsAlreadyLowestRank
  /// The value 21, the fact file's `lua.GuildLib.GuildResult`.
  DemotedMember
  /// The value 22, the fact file's `lua.GuildLib.GuildResult`.
  InvalidRank
  /// The value 23, the fact file's `lua.GuildLib.GuildResult`.
  InvalidRankName
  /// The value 24, the fact file's `lua.GuildLib.GuildResult`.
  CanOnlyDeleteEmptyRanks
  /// The value 25, the fact file's `lua.GuildLib.GuildResult`.
  VoteAlreadyInProgress
  /// The value 26, the fact file's `lua.GuildLib.GuildResult`.
  AlreadyCastAVote
  /// The value 27, the fact file's `lua.GuildLib.GuildResult`.
  InvalidElection
  /// The value 28, the fact file's `lua.GuildLib.GuildResult`.
  VoteFailedToPass
  /// The value 29, the fact file's `lua.GuildLib.GuildResult`.
  NoVoteInProgress
  /// The value 30, the fact file's `lua.GuildLib.GuildResult`.
  MemberAlreadyGuildMaster
  /// The value 31, the fact file's `lua.GuildLib.GuildResult`.
  VoteStarted
  /// The value 32, the fact file's `lua.GuildLib.GuildResult`.
  InviteAccepted
  /// The value 33, the fact file's `lua.GuildLib.GuildResult`.
  InviteDeclined
  /// The value 34, the fact file's `lua.GuildLib.GuildResult`.
  GuildNameUnavailable
  /// The value 35, the fact file's `lua.GuildLib.GuildResult`.
  GuildDisbanded
  /// The value 36, the fact file's `lua.GuildLib.GuildResult`.
  RankModified
  /// The value 37, the fact file's `lua.GuildLib.GuildResult`.
  RankCreated
  /// The value 38, the fact file's `lua.GuildLib.GuildResult`.
  RankDeleted
  /// The value 39, the fact file's `lua.GuildLib.GuildResult`.
  UnableToProcess
  /// The value 40, the fact file's `lua.GuildLib.GuildResult`.
  MemberQuit
  /// The value 41, the fact file's `lua.GuildLib.GuildResult`.
  Voted
  /// The value 42, the fact file's `lua.GuildLib.GuildResult`.
  VotePassed
  /// The value 43, the fact file's `lua.GuildLib.GuildResult`.
  GuildLoading
  /// The value 44, the fact file's `lua.GuildLib.GuildResult`.
  KickedYou
  /// The value 45, the fact file's `lua.GuildLib.GuildResult`.
  CanOnlyModifyRanksBelowYours
  /// The value 46, the fact file's `lua.GuildLib.GuildResult`.
  YouQuit
  /// The value 47, the fact file's `lua.GuildLib.GuildResult`.
  YouJoined
  /// The value 48, the fact file's `lua.GuildLib.GuildResult`.
  RankRenamed
  /// The value 49, the fact file's `lua.GuildLib.GuildResult`.
  MemberOnline
  /// The value 50, the fact file's `lua.GuildLib.GuildResult`.
  MemberOffline
  /// The value 51, the fact file's `lua.GuildLib.GuildResult`.
  CannotInviteGuildFull
  /// The value 52, the fact file's `lua.GuildLib.GuildResult`.
  VoteTooRecentToHaveAnother
  /// The value 53, the fact file's `lua.GuildLib.GuildResult`.
  NotInThatGuild
  /// The value 54, the fact file's `lua.GuildLib.GuildResult`.
  InvalidFlags
  /// The value 55, the fact file's `lua.GuildLib.GuildResult`.
  AtMaxCircleCount
  /// The value 56, the fact file's `lua.GuildLib.GuildResult`.
  EmblemChanged
  /// The value 57, the fact file's `lua.GuildLib.GuildResult`.
  EmblemColorChanged
  /// The value 58, the fact file's `lua.GuildLib.GuildResult`.
  StandardChanged
  /// The value 59, the fact file's `lua.GuildLib.GuildResult`.
  NotAGuild
  /// The value 60, the fact file's `lua.GuildLib.GuildResult`.
  InvalidStandard
  /// The value 61, the fact file's `lua.GuildLib.GuildResult`.
  YouCreated
  /// The value 62, the fact file's `lua.GuildLib.GuildResult`.
  MaxWarPartyCount
  /// The value 63, the fact file's `lua.GuildLib.GuildResult`.
  VendorOutOfRange
  /// The value 64, the fact file's `lua.GuildLib.GuildResult`.
  NotABankTab
  /// The value 65, the fact file's `lua.GuildLib.GuildResult`.
  BankerOutOfRange
  /// The value 66, the fact file's `lua.GuildLib.GuildResult`.
  NoBank
  /// The value 67, the fact file's `lua.GuildLib.GuildResult`.
  BankTabAlreadyLoaded
  /// The value 68, the fact file's `lua.GuildLib.GuildResult`.
  NoBankItemSelected
  /// The value 69, the fact file's `lua.GuildLib.GuildResult`.
  BankItemMoved
  /// The value 70, the fact file's `lua.GuildLib.GuildResult`.
  RankLacksRankRenamePermission
  /// The value 71, the fact file's `lua.GuildLib.GuildResult`.
  InvalidBankTabName
  /// The value 72, the fact file's `lua.GuildLib.GuildResult`.
  CannotWithdrawBankItem
  /// The value 73, the fact file's `lua.GuildLib.GuildResult`.
  BankTabNotLoaded
  /// The value 74, the fact file's `lua.GuildLib.GuildResult`.
  CannotDepositBankItem
  /// The value 75, the fact file's `lua.GuildLib.GuildResult`.
  MaxArenaTeamCount
  /// The value 76, the fact file's `lua.GuildLib.GuildResult`.
  AlreadyAMember
  /// The value 77, the fact file's `lua.GuildLib.GuildResult`.
  BankTabWithdrawsExceeded
  /// The value 78, the fact file's `lua.GuildLib.GuildResult`.
  BankTabNotVisible
  /// The value 79, the fact file's `lua.GuildLib.GuildResult`.
  BankTabDoesNotAcceptDeposits
  /// The value 80, the fact file's `lua.GuildLib.GuildResult`.
  BankTabRequiresAuthenticator
  /// The value 81, the fact file's `lua.GuildLib.GuildResult`.
  BankTabCannotWithdraw
  /// The value 82, the fact file's `lua.GuildLib.GuildResult`.
  InsufficientInfluence
  /// The value 83, the fact file's `lua.GuildLib.GuildResult`.
  RequiresPrereq
  /// The value 84, the fact file's `lua.GuildLib.GuildResult`.
  BankTabBought
  /// The value 85, the fact file's `lua.GuildLib.GuildResult`.
  ExceededMoneyWithdrawLimitToday
  /// The value 86, the fact file's `lua.GuildLib.GuildResult`.
  InsufficientMoneyInGuild
  /// The value 87, the fact file's `lua.GuildLib.GuildResult`.
  InsufficientMoneyOnCharacter
  /// The value 88, the fact file's `lua.GuildLib.GuildResult`.
  NotEnoughRenown
  /// The value 89, the fact file's `lua.GuildLib.GuildResult`.
  InvalidEmblemColorSelected
  /// The value 90, the fact file's `lua.GuildLib.GuildResult`.
  CannotDisbandTeamWithActiveGame
  /// The value 91, the fact file's `lua.GuildLib.GuildResult`.
  CannotLeaveTeamWithActiveGame
  /// The value 92, the fact file's `lua.GuildLib.GuildResult`.
  CannotRemoveFromTeamWithActiveGame
  /// The value 93, the fact file's `lua.GuildLib.GuildResult`.
  InsufficientWarCoins
  /// The value 94, the fact file's `lua.GuildLib.GuildResult`.
  PerkDoesNotExist
  /// The value 95, the fact file's `lua.GuildLib.GuildResult`.
  PerkIsAlreadyUnlocked
  /// The value 96, the fact file's `lua.GuildLib.GuildResult`.
  RequiresPerkPurchase
  /// The value 97, the fact file's `lua.GuildLib.GuildResult`.
  PerkNotActivateable
  /// The value 98, the fact file's `lua.GuildLib.GuildResult`.
  CannotModifyResidenceWithActiveGame
  /// The value 99, the fact file's `lua.GuildLib.GuildResult`.
  NotHighEnoughLevel
  /// The value 100, the fact file's `lua.GuildLib.GuildResult`.
  GenericActiveGameFailure
  /// The value 101, the fact file's `lua.GuildLib.GuildResult`.
  CannotChangeRanksWithActiveGame
  /// The value 102, the fact file's `lua.GuildLib.GuildResult`.
  CannotChangePermissionsWithActiveGame
  /// The value 103, the fact file's `lua.GuildLib.GuildResult`.
  CannotEditBankWithActiveGame
  /// The value 104, the fact file's `lua.GuildLib.GuildResult`.
  InvalidMessageOfTheDay
  /// The value 105, the fact file's `lua.GuildLib.GuildResult`.
  InvalidMemberNote
  /// The value 106, the fact file's `lua.GuildLib.GuildResult`.
  InsufficentMembers
  /// The value 107, the fact file's `lua.GuildLib.GuildResult`.
  NotAWarParty
  /// The value 108, the fact file's `lua.GuildLib.GuildResult`.
  RequiresAchievement
  /// The value 109, the fact file's `lua.GuildLib.GuildResult`.
  NotAValidWarPartyItem
  /// The value 110, the fact file's `lua.GuildLib.GuildResult`.
  InvalidGuildRecruitDescription
  /// The value 111, the fact file's `lua.GuildLib.GuildResult`.
  UnusableGuildRecruitDescription
  /// The value 112, the fact file's `lua.GuildLib.GuildResult`.
  InvalidGuildInfo
  /// The value 113, the fact file's `lua.GuildLib.GuildResult`.
  NotEnoughCredits
  /// The value 115, the fact file's `lua.GuildLib.GuildResult`.
  CannotDeleteDefaultRanks
  /// The value 116, the fact file's `lua.GuildLib.GuildResult`.
  DuplicateRankName
  /// The value 117, the fact file's `lua.GuildLib.GuildResult`.
  InviteSent
  /// The value 118, the fact file's `lua.GuildLib.GuildResult`.
  BankTabInvalidPermissions
  /// The value 119, the fact file's `lua.GuildLib.GuildResult`.
  Busy
  /// The value 120, the fact file's `lua.GuildLib.GuildResult`.
  PerkIsAlreadyActive
  /// The value 121, the fact file's `lua.GuildLib.GuildResult`.
  CannotCreateWhileInQueue
  /// The value 122, the fact file's `lua.GuildLib.GuildResult`.
  PrivilegeRestricted
  /// The value 123, the fact file's `lua.GuildLib.GuildResult`.
  AtMaxCommunityCount
  /// The value 124, the fact file's `lua.GuildLib.GuildResult`.
  MustBeHomeowner
  /// The value 125, the fact file's `lua.GuildLib.GuildResult`.
  CharacterNotAHomeowner
  /// The value 126, the fact file's `lua.GuildLib.GuildResult`.
  RenameNotAvailable
  /// The value 127, the fact file's `lua.GuildLib.GuildResult`.
  InviteRestrictedNoEntitlement
  /// The value 128, the fact file's `lua.GuildLib.GuildResult`.
  ExceedsMoneyTradeLimit
  /// A value the schema does not name.
  Other(Int)
}

/// The number the encoder writes for a value.
pub fn to_value(value: GuildResult) -> Int {
  case value {
    Success -> 0
    AtMaxGuildCount -> 1
    InvalidEmblemSelected -> 2
    InvalidGuildName -> 3
    NotInAGuild -> 4
    RankLacksSufficientPermissions -> 5
    UnknownCharacter -> 6
    CharacterCannotJoinMoreGuilds -> 7
    CharacterAlreadyHasAGuildInvite -> 8
    CharacterInvited -> 9
    GuildmasterCannotLeaveGuild -> 10
    CharacterNotInYourGuild -> 11
    CannotKickHigherOrEqualRankedMember -> 12
    KickedMember -> 13
    NoPendingInvites -> 14
    PendingInviteExpired -> 15
    CannotPromoteMemberAboveYourRank -> 16
    PromotedToGuildMaster -> 17
    PromotedMember -> 18
    CanOnlyDemoteLowerRankedMembers -> 19
    MemberIsAlreadyLowestRank -> 20
    DemotedMember -> 21
    InvalidRank -> 22
    InvalidRankName -> 23
    CanOnlyDeleteEmptyRanks -> 24
    VoteAlreadyInProgress -> 25
    AlreadyCastAVote -> 26
    InvalidElection -> 27
    VoteFailedToPass -> 28
    NoVoteInProgress -> 29
    MemberAlreadyGuildMaster -> 30
    VoteStarted -> 31
    InviteAccepted -> 32
    InviteDeclined -> 33
    GuildNameUnavailable -> 34
    GuildDisbanded -> 35
    RankModified -> 36
    RankCreated -> 37
    RankDeleted -> 38
    UnableToProcess -> 39
    MemberQuit -> 40
    Voted -> 41
    VotePassed -> 42
    GuildLoading -> 43
    KickedYou -> 44
    CanOnlyModifyRanksBelowYours -> 45
    YouQuit -> 46
    YouJoined -> 47
    RankRenamed -> 48
    MemberOnline -> 49
    MemberOffline -> 50
    CannotInviteGuildFull -> 51
    VoteTooRecentToHaveAnother -> 52
    NotInThatGuild -> 53
    InvalidFlags -> 54
    AtMaxCircleCount -> 55
    EmblemChanged -> 56
    EmblemColorChanged -> 57
    StandardChanged -> 58
    NotAGuild -> 59
    InvalidStandard -> 60
    YouCreated -> 61
    MaxWarPartyCount -> 62
    VendorOutOfRange -> 63
    NotABankTab -> 64
    BankerOutOfRange -> 65
    NoBank -> 66
    BankTabAlreadyLoaded -> 67
    NoBankItemSelected -> 68
    BankItemMoved -> 69
    RankLacksRankRenamePermission -> 70
    InvalidBankTabName -> 71
    CannotWithdrawBankItem -> 72
    BankTabNotLoaded -> 73
    CannotDepositBankItem -> 74
    MaxArenaTeamCount -> 75
    AlreadyAMember -> 76
    BankTabWithdrawsExceeded -> 77
    BankTabNotVisible -> 78
    BankTabDoesNotAcceptDeposits -> 79
    BankTabRequiresAuthenticator -> 80
    BankTabCannotWithdraw -> 81
    InsufficientInfluence -> 82
    RequiresPrereq -> 83
    BankTabBought -> 84
    ExceededMoneyWithdrawLimitToday -> 85
    InsufficientMoneyInGuild -> 86
    InsufficientMoneyOnCharacter -> 87
    NotEnoughRenown -> 88
    InvalidEmblemColorSelected -> 89
    CannotDisbandTeamWithActiveGame -> 90
    CannotLeaveTeamWithActiveGame -> 91
    CannotRemoveFromTeamWithActiveGame -> 92
    InsufficientWarCoins -> 93
    PerkDoesNotExist -> 94
    PerkIsAlreadyUnlocked -> 95
    RequiresPerkPurchase -> 96
    PerkNotActivateable -> 97
    CannotModifyResidenceWithActiveGame -> 98
    NotHighEnoughLevel -> 99
    GenericActiveGameFailure -> 100
    CannotChangeRanksWithActiveGame -> 101
    CannotChangePermissionsWithActiveGame -> 102
    CannotEditBankWithActiveGame -> 103
    InvalidMessageOfTheDay -> 104
    InvalidMemberNote -> 105
    InsufficentMembers -> 106
    NotAWarParty -> 107
    RequiresAchievement -> 108
    NotAValidWarPartyItem -> 109
    InvalidGuildRecruitDescription -> 110
    UnusableGuildRecruitDescription -> 111
    InvalidGuildInfo -> 112
    NotEnoughCredits -> 113
    CannotDeleteDefaultRanks -> 115
    DuplicateRankName -> 116
    InviteSent -> 117
    BankTabInvalidPermissions -> 118
    Busy -> 119
    PerkIsAlreadyActive -> 120
    CannotCreateWhileInQueue -> 121
    PrivilegeRestricted -> 122
    AtMaxCommunityCount -> 123
    MustBeHomeowner -> 124
    CharacterNotAHomeowner -> 125
    RenameNotAvailable -> 126
    InviteRestrictedNoEntitlement -> 127
    ExceedsMoneyTradeLimit -> 128
    Other(number) -> number
  }
}

/// The value for a number the decoder read.
pub fn from_value(number: Int) -> GuildResult {
  case number {
    0 -> Success
    1 -> AtMaxGuildCount
    2 -> InvalidEmblemSelected
    3 -> InvalidGuildName
    4 -> NotInAGuild
    5 -> RankLacksSufficientPermissions
    6 -> UnknownCharacter
    7 -> CharacterCannotJoinMoreGuilds
    8 -> CharacterAlreadyHasAGuildInvite
    9 -> CharacterInvited
    10 -> GuildmasterCannotLeaveGuild
    11 -> CharacterNotInYourGuild
    12 -> CannotKickHigherOrEqualRankedMember
    13 -> KickedMember
    14 -> NoPendingInvites
    15 -> PendingInviteExpired
    16 -> CannotPromoteMemberAboveYourRank
    17 -> PromotedToGuildMaster
    18 -> PromotedMember
    19 -> CanOnlyDemoteLowerRankedMembers
    20 -> MemberIsAlreadyLowestRank
    21 -> DemotedMember
    22 -> InvalidRank
    23 -> InvalidRankName
    24 -> CanOnlyDeleteEmptyRanks
    25 -> VoteAlreadyInProgress
    26 -> AlreadyCastAVote
    27 -> InvalidElection
    28 -> VoteFailedToPass
    29 -> NoVoteInProgress
    30 -> MemberAlreadyGuildMaster
    31 -> VoteStarted
    32 -> InviteAccepted
    33 -> InviteDeclined
    34 -> GuildNameUnavailable
    35 -> GuildDisbanded
    36 -> RankModified
    37 -> RankCreated
    38 -> RankDeleted
    39 -> UnableToProcess
    40 -> MemberQuit
    41 -> Voted
    42 -> VotePassed
    43 -> GuildLoading
    44 -> KickedYou
    45 -> CanOnlyModifyRanksBelowYours
    46 -> YouQuit
    47 -> YouJoined
    48 -> RankRenamed
    49 -> MemberOnline
    50 -> MemberOffline
    51 -> CannotInviteGuildFull
    52 -> VoteTooRecentToHaveAnother
    53 -> NotInThatGuild
    54 -> InvalidFlags
    55 -> AtMaxCircleCount
    56 -> EmblemChanged
    57 -> EmblemColorChanged
    58 -> StandardChanged
    59 -> NotAGuild
    60 -> InvalidStandard
    61 -> YouCreated
    62 -> MaxWarPartyCount
    63 -> VendorOutOfRange
    64 -> NotABankTab
    65 -> BankerOutOfRange
    66 -> NoBank
    67 -> BankTabAlreadyLoaded
    68 -> NoBankItemSelected
    69 -> BankItemMoved
    70 -> RankLacksRankRenamePermission
    71 -> InvalidBankTabName
    72 -> CannotWithdrawBankItem
    73 -> BankTabNotLoaded
    74 -> CannotDepositBankItem
    75 -> MaxArenaTeamCount
    76 -> AlreadyAMember
    77 -> BankTabWithdrawsExceeded
    78 -> BankTabNotVisible
    79 -> BankTabDoesNotAcceptDeposits
    80 -> BankTabRequiresAuthenticator
    81 -> BankTabCannotWithdraw
    82 -> InsufficientInfluence
    83 -> RequiresPrereq
    84 -> BankTabBought
    85 -> ExceededMoneyWithdrawLimitToday
    86 -> InsufficientMoneyInGuild
    87 -> InsufficientMoneyOnCharacter
    88 -> NotEnoughRenown
    89 -> InvalidEmblemColorSelected
    90 -> CannotDisbandTeamWithActiveGame
    91 -> CannotLeaveTeamWithActiveGame
    92 -> CannotRemoveFromTeamWithActiveGame
    93 -> InsufficientWarCoins
    94 -> PerkDoesNotExist
    95 -> PerkIsAlreadyUnlocked
    96 -> RequiresPerkPurchase
    97 -> PerkNotActivateable
    98 -> CannotModifyResidenceWithActiveGame
    99 -> NotHighEnoughLevel
    100 -> GenericActiveGameFailure
    101 -> CannotChangeRanksWithActiveGame
    102 -> CannotChangePermissionsWithActiveGame
    103 -> CannotEditBankWithActiveGame
    104 -> InvalidMessageOfTheDay
    105 -> InvalidMemberNote
    106 -> InsufficentMembers
    107 -> NotAWarParty
    108 -> RequiresAchievement
    109 -> NotAValidWarPartyItem
    110 -> InvalidGuildRecruitDescription
    111 -> UnusableGuildRecruitDescription
    112 -> InvalidGuildInfo
    113 -> NotEnoughCredits
    115 -> CannotDeleteDefaultRanks
    116 -> DuplicateRankName
    117 -> InviteSent
    118 -> BankTabInvalidPermissions
    119 -> Busy
    120 -> PerkIsAlreadyActive
    121 -> CannotCreateWhileInQueue
    122 -> PrivilegeRestricted
    123 -> AtMaxCommunityCount
    124 -> MustBeHomeowner
    125 -> CharacterNotAHomeowner
    126 -> RenameNotAvailable
    127 -> InviteRestrictedNoEntitlement
    128 -> ExceedsMoneyTradeLimit
    other -> Other(other)
  }
}
