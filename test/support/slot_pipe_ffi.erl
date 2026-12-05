%% A named pipe in place of the health file, to hold the sampler inside its truncating open
%% (a write-only open of a pipe waits for a reader), and a raw handle for a late write. No timer
%% and no timed receive: the test waits by event.
-module(slot_pipe_ffi).
-export([swap/1, guard/1, in_the_open/1, release/1, remove/1,
         open_late/1, write_late/2, close_late/1]).

%% Replaces the regular file with a named pipe at the same path.
swap(File) ->
    _ = file:delete(File),
    "" = os:cmd("mkfifo " ++ quote(unicode:characters_to_list(File))),
    nil.

quote(Path) -> "'" ++ lists:flatten(string:replace(Path, "'", "'\\''", all)) ++ "'".

%% Starts a guardian that, when the calling process ends, lets a call still blocked in the pipe
%% go (a read-write open has a reader and a writer at once, and does not wait) and removes the
%% pipe, so a failed test leaves no thread waiting on it.
guard(File) ->
    Owner = self(),
    _ = spawn(fun() ->
                      Monitor = erlang:monitor(process, Owner),
                      receive {'DOWN', Monitor, process, Owner, _} -> ok end,
                      case file:open(File, [read, write, raw]) of
                          {ok, Handle} -> _ = file:close(Handle);
                          {error, _} -> ok
                      end,
                      _ = file:delete(File)
              end),
    nil.

%% Whether the process is blocked inside the native open: its current function is `prim_file:open_nif/2`
%% and it is running (the NIF holds a dirty IO thread). Before that call it is in Erlang code of
%% `prim_file`, or queued for the thread (status `runnable`), and a kill still stops it there.
in_the_open(Pid) ->
    case {erlang:process_info(Pid, current_function), erlang:process_info(Pid, status)} of
        {{current_function, {prim_file, open_nif, 2}}, {status, running}} -> true;
        _ -> false
    end.

%% A read-only open, which a blocked write-only open is waiting for, and a read to the end of
%% the file: the bytes the writer wrote.
release(File) ->
    {ok, Handle} = file:open(File, [read, raw, binary]),
    Bytes = read_all(Handle, []),
    ok = file:close(Handle),
    Bytes.

read_all(Handle, Chunks) ->
    case file:read(Handle, 65536) of
        {ok, Data} -> read_all(Handle, [Data | Chunks]);
        eof -> iolist_to_binary(lists:reverse(Chunks))
    end.

%% Removes the pipe, so the next write makes a regular file.
remove(File) ->
    ok = file:delete(File),
    nil.

%% A write-only raw open that truncates, as the killed sampler's call did, kept for a write that
%% comes later.
open_late(File) ->
    {ok, Handle} = file:open(File, [write, raw, binary]),
    Handle.

write_late(Handle, Bytes) ->
    ok = file:write(Handle, Bytes),
    nil.

close_late(Handle) ->
    ok = file:close(Handle),
    nil.
