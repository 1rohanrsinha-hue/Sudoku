# web-deletion

Public, login-free-to-reach account-deletion page for **Killer Sudoku and
Splendid Sudoku**, which share one account: deleting it removes access to both.
Submission-mandatory for both the Google Play Data Safety form and Apple's
account-deletion requirement.

A user signs in with their email and password, types `DELETE` to confirm, and
the page deletes their Firestore `users/{uid}` profile doc and then their
Firebase Auth user — client-side, via the Firebase JS SDK. It mirrors the
in-app flow (Settings → Delete Account, commit `d689a8d`).

Static page. No npm, no build step, no Cloud Functions. The Firebase JS SDK
(v12.4.0, modular) loads from the gstatic CDN.

## Layout

```
firebase.json     hosting block ONLY — no firestore key, so a deploy from this
                  directory cannot touch the live Firestore rules
.firebaserc       pinned to sudoku-b934f (the real project)
public/index.html the entire page — HTML + inline CSS + inline ES-module JS
```

This folder is **self-contained**. It deliberately does not share config with
`../app`, whose `firebase.json` / `.firebaserc` point at the `demo-sudoku-app`
emulator project and are rewritten by `flutterfire configure`. Running
`firebase emulators:start` from `app/` still resolves `app/.firebaserc` first,
so the emulator workflow is unaffected by anything here.

## Preview locally

The page **cannot** be opened via `file://` — ES-module imports are blocked by
CORS on the `file:` origin and the page will silently fail to boot. Serve it
over HTTP:

```sh
cd public
python3 -m http.server 8000
```

Then open <http://localhost:8000>.

This runs against the **real `sudoku-b934f` backend**, not an emulator.
`localhost` is in Firebase Auth's authorized-domains list by default, and
Firestore's web transport is origin-agnostic. Use a **throwaway account** — a
successful run deletes it for real. Verify in the Firebase console that both
the `users/{uid}` doc (Firestore → Data) and the Auth user (Authentication →
Users) are gone; a success message on the page is not by itself proof.

## Deploy

```sh
firebase deploy --only hosting
```

from this directory. Ships to `https://sudoku-b934f.web.app`.

## Design notes

- **Doc-first delete order is mandatory.** The owner-lock rule
  (`request.auth.uid == uid`, `app/firestore.rules`) only permits the doc
  delete while still authenticated. Auth-first would strand a doc nobody could
  ever remove.
- **`deleteDoc` is idempotent**, which is the recovery path: if a prior attempt
  deleted the doc but failed at `deleteUser`, signing back in and retrying
  succeeds. Do not add an existence check.
- **Enumeration-safe errors.** `user-not-found` / `wrong-password` /
  `invalid-credential` / `invalid-login-credentials` all collapse to one
  message, so the page cannot reveal which emails have accounts. Ported from
  `AuthService._friendlyMessage`.
- **Firestore errors do not go through the auth-code map** — different code
  namespace; they get one honest generic message with the real error logged.
- **`inMemoryPersistence`**: the session dies with the tab, so an abandoned
  visit never leaves a signed-in session in the browser.
- **Email verification is not gated.** Deletion must be reachable; the
  Firestore rule does not require verification, and gating it would strand
  exactly the users the store requirement protects.
- The `firebaseConfig` values in `index.html` are public by design and are not
  secrets. The Firestore rules are the enforcement boundary.
