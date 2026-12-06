%% A named pipe in place of the health file, to hold the sampler inside its truncating open
%% (a write-only open of a pipe waits for a reader), and a raw handle for a late write. No timer
%% and no timed receive: the test waits by event.
-module(slot_pipe_ffi).
-export([swap/1, guard/1, in_the_open/1, open_reader/1, open_reader_that_waits_for_no_writer/1,
         drain/1, remove/1, open_late/1, write_late/2, close_late/1]).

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

%% Whether the process runs in the native open: its current function is `prim_file:open_nif/2`
%% and it is running (the NIF holds a dirty IO thread). That does not tell that the native code
%% has reached `open(2)`. Before the call it is in Erlang code of `prim_file`, or queued for the
%% thread (status `runnable`).
in_the_open(Pid) ->
    case {erlang:process_info(Pid, current_function), erlang:process_info(Pid, status)} of
        {{current_function, {prim_file, open_nif, 2}}, {status, running}} -> true;
        _ -> false
    end.

%% A read-only open, which a blocked write-only open is waiting for and which returns once a
%% writer has reached `open(2)`. The reader stays open until `drain`.
open_reader(File) ->
    {ok, Reader} = file:open(File, [read, raw, binary]),
    Reader.

%% A read-only open that waits for no writer: a read-write open has both ends and does not wait,
%% so the read-only open finds a writer at once; closing the read-write handle leaves the reader,
%% which lets in a writer that comes later.
open_reader_that_waits_for_no_writer(File) ->
    {ok, Both} = file:open(File, [read, write, raw]),
    {ok, Reader} = file:open(File, [read, raw, binary]),
    ok = file:close(Both),
    Reader.

%% A read to the end of the pipe, and the close of the reader: the bytes written while it was
%% open.
drain(Reader) ->
    Bytes = read_all(Reader, []),
    ok = file:close(Reader),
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
