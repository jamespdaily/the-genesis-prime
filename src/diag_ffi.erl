-module(diag_ffi).
-export([note/1, notes/0]).
table() ->
    case ets:whereis(diag_notes) of
        undefined ->
            Self = self(),
            spawn(fun() ->
                try ets:new(diag_notes, [named_table, public, ordered_set]) of
                    _ -> Self ! diag_ready, receive stop -> ok end
                catch _:_ -> Self ! diag_ready
                end
            end),
            receive diag_ready -> ok after 1000 -> ok end,
            diag_notes;
        _ -> diag_notes
    end.
note(N) ->
    ets:insert(table(), {erlang:unique_integer([monotonic]), N}),
    nil.
notes() ->
    [N || {_, N} <- ets:tab2list(table())].
