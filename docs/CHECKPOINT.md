# Checkpoint: Trakt sign-in UI ready, needs client id

Slice: free-tv trakt-auth. Repo: sensei-hq/free-tv.
Done: OAuth on auth.trakt.tv, optional secret (PKCE), revoke,
expiry fields; TraktStore + Settings device-flow UI + UI test.
81 core, 10 UI green.
Remains: TRAKT_CLIENT_ID in .env (user), CI secret, live device
flow verify, history/ratings surfaces, player scrobble.
Next: user adds TRAKT_CLIENT_ID; run setup-keys.sh; live-verify.
Open questions: Tubi/YuppTV schemes still unverified.
Known-broken: none.
