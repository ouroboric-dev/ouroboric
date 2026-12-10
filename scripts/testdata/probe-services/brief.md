# Brief: Example Studio, the API's version

Example Studio is a made-up photography studio. Its API should tell anyone who asks which version of it is running.

- The server answers `GET /api/version` with the JSON `{"version": "0.1.0"}`. Any other method gets a 405.

Nothing else: no login, no galleries, no web app.
