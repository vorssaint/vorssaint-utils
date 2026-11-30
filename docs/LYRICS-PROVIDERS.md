# Better Lyrics and Unison

Settings → Dynamic Island → Content → Now Playing has a **Lyrics provider**
menu with LRCLIB, Better Lyrics and Unison. LRCLIB remains the default. Online
lookup is a separate opt-in; the selected provider alone receives the current
recording lookup. All providers use the same native renderer described in
[TTML lyrics](TTML-LYRICS.md).

These integrations use documented HTTPS APIs. They do not retrieve Apple web
assets, ask for an Apple Music subscriber token, run JavaScript or embed a
WebView. A song can come from any player supported by the existing Now Playing
integration. Availability and timing quality depend on the selected source.

## Better Lyrics

The app requests `https://api.betterlyrics.org/getLyrics` with title, artist,
album and whole-second duration in the `s`, `a`, `al` and `d` query parameters.
The returned `ttml` is decoded by the native bounded parser. A low match score,
when supplied, is rejected. The lyric footer links to Better Lyrics.

[The documented API](https://docs.betterlyrics.org/) allows cached responses
without an API key. An uncached request can return 401, and new API keys are not
currently being issued according to the service's
[authentication guide](https://docs.betterlyrics.org/docs/authentication).
This integration has no bundled key, browser-token workaround or key-entry UI.
A key-required response tells the user to choose another source or import a file.

## Unison

The app requests `https://unison.betterlyrics.org/lyrics` with song, artist, album
and duration. Reading needs no account or signature. The response identifies its
format as TTML, LRC or plain text. The decoder checks the returned recording
metadata, accepts a complete shared artist credit, and rejects hidden records,
unsupported formats and unsafe attribution fields.

The footer includes a **Lyrics from Unison** link to the song and a **Submitted
by** link to its contributor. Both credits appear with synchronized and untimed
lyrics. They are distinct from songwriter credits. Returned identifiers are
validated before being used in links, whose hosts and paths are fixed by the app.

The [Unison API guide](https://docs.betterlyrics.org/unison) explains matching,
caching and attribution. Its [Community License](https://github.com/better-lyrics/unison/blob/master/LICENSE-DATA.md)
covers collection data, permits qualifying open-source use with lyrics free to
all users, and requires attribution; it does not grant rights in the underlying
song lyrics. Integration acceptance remains a maintainer decision.

## Requests and lifecycle

Settings explains the selected host and the title, artist, album and duration
sent there. Sessions are ephemeral with no stored cookies, credentials or URL
cache. Redirects are rejected. Response envelopes are bounded to 512 KiB, and
the decoded lyric text keeps the existing 128 KiB bound.

A parsed result stays in memory for the current recording. Hiding and reopening
that recording does not fetch it again. Changing sources clears the result and
cancels the request. Late replies recheck recording, provider, generation,
visibility and online consent before being accepted. Missing/error attempts
use the existing short retry cache; manual Retry requests another attempt.
There is no polling, submission, voting, translation request or database export.

## Verification

Provider tests use synthetic JSON/TTML/LRC/plain envelopes. They cover request
encoding, player-independent lookup, required attribution, malformed links,
recording mismatches, input limits, API-key responses, provider switching and
late replies. Every supported locale supplies the provider descriptions and
credit labels. A restored unknown or removed Apple provider defaults to LRCLIB.

Public documentation examples were queried on 30 November 2026: Better Lyrics
returned a TTML envelope and Unison returned TTML with song/contributor metadata.
Those checks establish connectivity and response shape, not full catalog
coverage or a successful lookup for every user song. Current build/test results
and remaining manual checks are recorded in the PR verification section.
