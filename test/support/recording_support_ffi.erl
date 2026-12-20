-module(recording_support_ffi).
-export([add_writer/2, writers_of/1, forget/1]).

%% The processes that write into each test folder: {Folder, Pid}. The table
%% outlives the tests' processes, since the guardian of a folder reads it after
%% the test that registered the writers has ended.
-define(TABLE, test_folder_writers).

add_writer(Folder, Pid) ->
    ensure_table(),
    ets:insert(?TABLE, {Folder, Pid}),
    nil.

writers_of(Folder) ->
    ensure_table(),
    [Pid || {_Folder, Pid} <- ets:lookup(?TABLE, Folder)].

forget(Folder) ->
    ensure_table(),
    ets:delete(?TABLE, Folder),
    nil.

%% The table is made by a process that stays for the life of the VM, by the
%% first caller; a caller that loses the race finds it made.
ensure_table() ->
    case ets:whereis(?TABLE) of
        undefined ->
            Caller = self(),
            Made = make_ref(),
            spawn(fun() ->
                try
                    ets:new(?TABLE, [named_table, public, bag, {write_concurrency, true}])
                of
                    _ ->
                        Caller ! {Made, made},
                        receive stop -> ok end
                catch
                    error:badarg -> Caller ! {Made, made}
                end
            end),
            receive {Made, made} -> ok end;
        _ ->
            ok
    end.
