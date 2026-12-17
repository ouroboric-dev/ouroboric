# Brief: slotbook, the booking-sheet checker of Example Studio

Example Studio is a made-up photography studio. It keeps its bookings in a plain text sheet, and it wants a small
server, `slotbook`, that its staff tools call to check a sheet and to ask when the studio is free. The server keeps
nothing: it has no database and no files, each request carries the whole sheet, and each answer depends only on that
request. There is no login.

## 1. The sheet

The sheet is text, one booking on each line:

```text
2026-03-14 09:30-11:00 Ana Souza
```

That is a date, a time range and a name, separated by single spaces. The name is the rest of the line. Lines end with
a line feed, or a carriage return and a line feed.

- Blank lines, and lines whose first character is `#`, are ignored.
- The date is a real calendar date in the form `YYYY-MM-DD`: `2026-02-30` is a fault.
- A time is `HH:MM` on a 24-hour clock, and a range is `START-END`. The end is after the start, on the same day. Both
  times fall on a quarter of an hour (`:00`, `:15`, `:30` or `:45`).
- The studio is open from 09:00 to 18:00. A booking inside those hours may start at 09:00 and may end at 18:00; a
  booking outside them is a fault.
- The name is 1 to 60 characters after the spaces around it are removed.

## 2. Faults

A line that breaks a rule above is a fault. So is a booking that overlaps another on the same date: two bookings
overlap when each starts before the other ends. A booking that ends at 10:00 and one that starts at 10:00 do not
overlap.

A fault is an object with the number of the line, counted from 1, and a message that says what is wrong in plain
words. An overlap is reported once, on the later of the two lines, and its message names the number of the earlier
line. A line with more than one fault is reported once, with the first one found. A line with a fault is not a
booking: it is not counted, and it takes no part in the overlap check of the lines after it. The faults are listed in
the order of their lines.

## 3. The interface

All the requests are `POST` and carry the sheet as their body, as `text/plain`. All the answers that hold data are
JSON. Times in answers are `HH:MM`, ranges are `START-END`.

- `POST /api/check`. It answers 200 and `{"bookings": N, "faults": [{"line": L, "message": "..."}]}`. `faults` is an
  empty list for a good sheet, and `bookings` counts the bookings that are not faults.
- `POST /api/free?date=YYYY-MM-DD`. It answers 200 and `{"date": D, "free": ["09:00-10:00", ...]}`: the free time of
  that date, from 09:00 to 18:00, in time order. Two free ranges never touch: a free range is as long as it can be. A
  date with no booking has one range, `09:00-18:00`; a date that is full has none.
- `POST /api/next?date=YYYY-MM-DD&minutes=M`. It answers 200 and `{"date": D, "start": "HH:MM"}`: the start of the
  earliest free time of that date that is at least M minutes long, or `"start": null` when there is no such time. M is
  a whole number that is a multiple of 15, at least 15 and at most 540.
- A sheet with faults is not used for `free` or `next`: they answer 422 and `{"faults": [...]}`, as listed above.
- A missing, repeated or malformed parameter (a date that is not a real date, an M that is not valid) answers 400 and
  `{"error": "..."}`, and a body of more than 65,536 bytes answers 413 and `{"error": "..."}`. A request that is both
  too big and has a bad parameter answers 413.

## 4. Running it

The product has two leaves. The API is the Go service described above: it listens on the port that its environment
names, serves only over plain HTTP, and needs nothing else to run (no database and no object store). A route that is not
listed answers 404 and a listed route with another method answers 405, each with `{"error": "..."}`. A line that has a
tab, or two spaces, where the format has one space is a fault.

The other leaf is a small web app with one page, at `/`, for the staff's wall screen. It says, in one sentence, that
Example Studio is open from 09:00 to 18:00, and that its booking sheet is checked by slotbook. The page calls nothing,
and the web app has no other page of its own, no login and no form. It keeps the routes that its realm's template
gives every web app (such as its style guide and the forwarding of `/api/` to the API), and it is wired to the API
leaf as that template is: it consumes the API leaf, although its page does not call it.

## 5. Out of scope

Keeping or changing bookings, time zones, other opening hours, more than one studio, authentication, any other
route or page.
