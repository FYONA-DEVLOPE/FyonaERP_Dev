# audioplayers_windows 4.4.1, repaired

Upstream 4.4.1 (MIT, see LICENSE) with its lifetime errors fixed; upstream main
(26-12-2026) still has them. The interface to Dart is unchanged.

What closed the program (0xC0000005 / 0xC0000409, about 1 start in 30 on a
computer whose sound does not open; 52 of 60 starts under page heap):
a second player created with the id of an earlier one destroyed the event
channel the earlier one still pointed to, and the thread opening its file then
wrote to it.

- the event sink is shared, and closed by dispose, never a bare pointer;
- a player lives until the thread opening its file has finished;
- the same id again disposes the earlier player first;
- the engine's callbacks are detached before a player goes;
- an error on the media thread returns to the caller (it left the window
  waiting forever) and is an error for Dart, not the end of the program;
- a source that failed is opened again when asked again, not called ready.

Remove this folder and the override in pubspec.yaml once upstream has them.
