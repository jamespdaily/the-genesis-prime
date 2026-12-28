%% The who list's ETS table (genesis_prime/platform/who_table). The table is protected and
%% named: the process that made it writes it, any process reads it by the name, and it ends
%% with the process. A row is stored as `{CharacterId, Row}` with the Gleam record as it is,
%% and each account with a row has `{{account, AccountId}, CharacterId, account}`, which names
%% the character whose row was put last. One more object, `{started, SinceMs, Start}`, records
%% when the table was made. Both kinds have three elements, so the match of `all` and `select`,
%% which is of two, never meets them.
-module(genesis_prime_who_table_ffi).

-export([create/1, put/3, remove/2, all/1, select/3, look_up/3, look_up_accounts/3]).

%% Makes the table, named `Name`, owned by the calling process.
create(Name) ->
    Name = ets:new(Name, [named_table, protected, set, {read_concurrency, true}]),
    true = ets:insert(Name, {started, erlang:monotonic_time(millisecond),
                             erlang:unique_integer([positive])}),
    nil.

%% `{ok, {looked_up, Players, Hidden, Start, AgeMs}}`: the players of the rows of `CharacterIds`
%% that are shown to `Asker` and the ids of those kept from it, one `ets:lookup` each, or
%% `{error, table_gone}`, also for a table read between the two steps of `create`, which has no
%% start yet.
look_up(Name, Asker, CharacterIds) ->
    read(Name, Asker,
         fun() ->
             [Row || CharacterId <- CharacterIds,
                     {_, Row} <- ets:lookup(Name, CharacterId)]
         end,
         %% The row's character id.
         2).

%% As `look_up`, of the rows the keys of `AccountIds` name, with `Hidden` the account ids of
%% those kept from `Asker`.
look_up_accounts(Name, Asker, AccountIds) ->
    read(Name, Asker,
         fun() ->
             [Row || AccountId <- AccountIds,
                     {_, CharacterId, account} <- ets:lookup(Name, {account, AccountId}),
                     {_, Row} <- ets:lookup(Name, CharacterId)]
         end,
         %% The row's account id.
         6).

%% The rows `RowsOf` reads, told apart by whether `Asker` is shown them; a hidden row is named
%% by its element `Id`.
read(Name, Asker, RowsOf, Id) ->
    try
        case ets:lookup(Name, started) of
            [] ->
                {error, table_gone};
            [{started, SinceMs, Start}] ->
                {Hidden, Shown} = lists:partition(
                                    fun(Row) -> hidden_from(Asker, Row) end, RowsOf()),
                {ok, {looked_up, [element(4, Row) || Row <- Shown],
                      [element(Id, Row) || Row <- Hidden], Start,
                      erlang:monotonic_time(millisecond) - SinceMs}}
        end
    catch
        error:badarg -> {error, table_gone}
    end.

%% Whether the row is kept from the character `Asker`. `select` tests the same rule in its match
%% specification.
hidden_from(Asker, {who_row, CharacterId, _, _, Hides, _}) ->
    'genesis_prime@platform@who_index':hidden_from(Asker, CharacterId, Hides).

%% Keeps `Row` as the character's row, replacing the one it had, and as the row of its
%% account, both in one insert.
put(Name, CharacterId, Row) ->
    true = ets:insert(Name, [{CharacterId, Row},
                             {{account, element(6, Row)}, CharacterId, account}]),
    nil.

%% Drops the character's row; nothing happens when it has none. The account's key is dropped
%% only while it still names this character, so that the late removal of an older login's row
%% leaves the newer one's.
remove(Name, CharacterId) ->
    case ets:lookup(Name, CharacterId) of
        [{_, Row}] ->
            true = ets:delete(Name, CharacterId),
            true = ets:delete_object(
                     Name, {{account, element(6, Row)}, CharacterId, account}),
            nil;
        [] ->
            nil
    end.

%% Every row, in no order; `{error, table_gone}` when no table has the name (its process
%% ended, or it was never made).
all(Name) ->
    try
        {ok, ets:select(Name, [{{'_', '$1'}, [], ['$1']}])}
    catch
        error:badarg -> {error, table_gone}
    end.

%% The players of the rows shown to `Asker` that meet every condition of one of the groups, or
%% `{error, table_gone}`. The table matches by a match specification, so no other
%% row is copied to the caller. A condition names a field of the player's record,
%% the third field of the row, by its place; a group with no condition keeps every
%% row, and no group keeps none. The row's fields are bound by the pattern, not
%% taken by `element` in a guard, which copies the ignored map of each row.
select(Name, Asker, Groups) ->
    Row = {who_row, '$1', '_', '$2', {hides, '$3', '$4'}, '_'},
    Shown = {'orelse', {'=:=', '$1', Asker},
                       {'not', {'orelse', '$3', {is_map_key, Asker, '$4'}}}},
    Kept = any_of([all_of([guard(Condition, '$2') || Condition <- Group])
                   || Group <- Groups]),
    try
        {ok, ets:select(Name, [{{'_', Row}, [Shown, Kept], ['$2']}])}
    catch
        error:badarg -> {error, table_gone}
    end.

guard({at_least, Field, Value}, Player) -> {'>=', {element, Field, Player}, Value};
guard({below, Field, Value}, Player) -> {'<', {element, Field, Player}, Value};
%% A map lookup, since a zone term holds every zone under the zone and a chain
%% of comparisons is walked for each row.
guard({one_of, Field, Values}, Player) ->
    {is_map_key, {element, Field, Player}, maps:from_keys(Values, true)}.

all_of([]) -> true;
all_of([Guard]) -> Guard;
all_of(Guards) -> list_to_tuple(['andalso' | Guards]).

any_of([]) -> false;
any_of([Guard]) -> Guard;
any_of(Guards) -> list_to_tuple(['orelse' | Guards]).
