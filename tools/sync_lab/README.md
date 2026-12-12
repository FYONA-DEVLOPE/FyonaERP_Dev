# Sync lab: the phone's released code against the computer's

`run.sh` starts the real relay API on a throw-away PostgreSQL, then two
separate processes with their own encrypted stores:

* **phone** — the source of the released phone app (`PHONE_REF`, the commit of
  the Google Play build), untouched; only this test file is copied beside it;
* **computer** — this source, with the computer edition on.

They work online, offline, over the same batch, with lost answers and a
restart, then both must hold the same books. `mirror` runs one fixed list of
work on both sources without a network: the rows must be the same, so the
computer changed no rule of the phone. Not a phone itself: no phone is built.

## What it found (12-12), and what was done

Two devices that sell from the same stock offline could end with different
books: when several operations crossed a limit, each device cancelled by the
order it looked at the rows, not by the server's order, so what it decided
depended on how the deliveries happened to be grouped. The released phones
did this among themselves too.

Owner 12-12: one rule on Android, iPhone and the computer. The engine now

* cancels the first operation in server order that cannot hold, then looks
  again (the same decision however the deliveries were grouped);
* asks the relay for the place of its own unsent work before it stores a
  delivery, on every edition (a lost answer no longer makes a device judge
  its own work as «the last»);
* keeps a sale that only drew on the wrong batch: when the product's other
  batches cover it, the part the batch could not give comes from the next
  batch (`_syncReallotBatch`), the same on every device.

    PHONE_REF=HEAD tools/sync_lab/run.sh        # this source on both sides
    tools/sync_lab/run.sh                       # a phone still on the released build

A phone that has not been updated still decides by the old rule, so beside an
updated device it can differ when offline sales collide. The update has to
reach every device of a shop (a required update).
