%% The who list's ETS table (genesis_prime/platform/who_table). The table is protected and
%% named: the process that made it writes it, any process reads it by the name, and it ends
%% with the process. A row is stored as `{CharacterId, Row}` with the Gleam record as it is.
%% One more object, `{started, SinceMs, Start}`, records when the table was made; it has three
%% elements, so the match of `all` and `select`, which is of two, never meets it.
-module(genesis_prime_who_table_ffi).

-export([create/1, put/3, remove/2, all/1, select/3, look_up/3]).

%% Makes the table, named `Name`, owned by the calling process.
create(Name) ->
    Name = ets:new(Name, [named_table, protected, set, {read_concurrency, true}]),
    true = ets:insert(Name, {started, erlang:monotonic_time(millisecond),
                             erlang:unique_integer([positive])}),
    nil.

%% `{ok, {looked_up, Players, Start, AgeMs}}`: the players of the rows of `CharacterIds`, one
%% `ets:lookup` each, or `{error, table_gone}`, also for a table read between the two steps of
%% `create`, which has no start yet.
look_up(Name, _Asker, CharacterIds) ->
    try
        case ets:lookup(Name, started) of
            [] ->
                {error, table_gone};
            [{started, SinceMs, Start}] ->
                Players = [element(4, Row) || CharacterId <- CharacterIds,
                                              {_, Row} <- ets:lookup(Name, CharacterId)],
                {ok, {looked_up, Players, [], Start,
                      erlang:monotonic_time(millisecond) - SinceMs}}
        end
    catch
        error:badarg -> {error, table_gone}
    end.

%% Keeps `Row` as the character's row, replacing the one it had.
put(Name, CharacterId, Row) ->
    true = ets:insert(Name, {CharacterId, Row}),
    nil.

%% Drops the character's row; nothing happens when it has none.
remove(Name, CharacterId) ->
    true = ets:delete(Name, CharacterId),
    nil.

%% Every row, in no order; `{error, table_gone}` when no table has the name (its process
%% ended, or it was never made).
all(Name) ->
    try
        {ok, ets:select(Name, [{{'_', '$1'}, [], ['$1']}])}
    catch
        error:badarg -> {error, table_gone}
    end.

%% The players of the rows that meet every condition of one of the groups, or
%% `{error, table_gone}`. The table matches by a match specification, so no other
%% row is copied to the caller. A condition names a field of the player's record,
%% the third field of the row, by its place; a group with no condition keeps every
%% row, and no group keeps none.
select(Name, _Asker, Groups) ->
    Player = {element, 4, '$1'},
    Kept = any_of([all_of([guard(Condition, Player) || Condition <- Group])
                   || Group <- Groups]),
    try
        {ok, ets:select(Name, [{{'_', '$1'}, [Kept], [Player]}])}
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
