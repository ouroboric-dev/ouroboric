# Brief: Example Studio, its version, its name and the status page

Example Studio is a made-up photography studio. Its server should say its version and hold the studio's name in one
place each, and its web app should have one page, at /status, that says whether the studio takes bookings.

- The server's code has a package whose function answers the version, `0.1.0`, for its log and its pages to read
  later.
- The server answers `GET /api/version` with that version, as JSON.
- The server's code has a package whose function answers the studio's name, `Example Studio`.
- The page at /status says one sentence: that the studio is being asked, that it takes bookings, or that it takes
  none now.

Nothing else: no login, no other page.
