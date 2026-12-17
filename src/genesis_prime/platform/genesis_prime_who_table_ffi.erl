%% The who list's ETS table (genesis_prime/platform/who_table). The table is protected and
%% named: the process that made it writes it, any process reads it by the name, and it ends
%% with the process. A row is stored as `{CharacterId, Row}` with the Gleam record as it is.
-module(genesis_prime_who_table_ffi).

-export([create/1, put/3, remove/2, all/1]).

%% Makes the table, named `Name`, owned by the calling process.
create(Name) ->
    Name = ets:new(Name, [named_table, protected, set, {read_concurrency, true}]),
    nil.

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
