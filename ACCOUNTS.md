# Player accounts

Accounts use [Supabase](https://supabase.com/docs/guides/auth) with Sign in with Apple and a 6-digit email code. Each way to sign in has a switch in Info.plist, `ApexAccountEmail` and `ApexAccountApple`. Both are off. Turn one on after finishing its section below. With both off, a release build shows no sign-in buttons and works without an account.

**Test builds** (Run in Xcode) use a stand-in while both are off: enter any email and the code **123456**. Saving, restoring, signing out and deleting all work, but only on that iPhone. The stand-in is in TestAccounts.swift and is left out of release builds. Turning on `ApexAccountEmail` replaces it, with no other change.

An account keeps the player's settings and race debriefs. A new phone gets the settings and the latest debrief back. Older debriefs are stored but the app has no list of them yet. **Delete account** on the connection page erases everything in the account.

**Before release:** Apple also asks apps to [revoke Sign in with Apple tokens](https://developer.apple.com/support/offering-account-deletion-in-your-app) when an account is deleted. That needs a small server function holding an Apple key, which isn't built yet.

## 1. Supabase project (done)

The app points at the **apex-radio** project through `ApexAccountURL` and `ApexAccountKey` in Info.plist. The publishable key is meant to be public. Never put the secret or service role key in this repository or the app.

[The accounts migration](supabase/migrations/20261227220522_accounts.sql) has been applied. It creates two tables, limits each player to their own rows and caps the size of a row.

## 2. Email codes

1. Connect your own email service under custom SMTP. Supabase's built-in sender [only reaches your project's team members](https://supabase.com/docs/guides/auth/auth-smtp) and allows very few messages, so it works for your own first test only.
2. Put `{{ .Token }}` in both the **Magic link or OTP** and **Confirm sign up** templates and [remove the links](https://supabase.com/docs/guides/auth/auth-email-passwordless). The app only accepts the 6-digit code.

Before release, also:

- Lower **Email OTP expiration** from one hour to 10 minutes.
- Raise the email rate limit to suit your launch. Turning on custom SMTP is what [unlocks that setting](https://supabase.com/docs/guides/deployment/going-into-prod).
- Turn off link tracking in the email service.
- Run Supabase's Security and Performance Advisors and clear what they find.
- Plan for the free tier: a project may be [paused after seven quiet days](https://supabase.com/docs/guides/deployment/going-into-prod) and has no downloadable backups. While it's paused, players stay signed in and the app works, but nothing saves to the account.

## 3. Sign in with Apple

1. In Xcode, select the Apex target, then Signing & Capabilities, and add **Sign in with Apple**. It isn't in the project yet because it can stop the app from signing on an Apple account without that capability.
2. In Supabase, open Authentication, Providers, Apple and add the app's bundle ID to **Client IDs**. Sign-in [needs no secret key](https://supabase.com/docs/guides/auth/social-login/auth-apple).

## Staying signed in

The session is kept in the iPhone's Keychain and renewed when the app opens. Supabase sessions [don't expire by default](https://supabase.com/docs/guides/auth/sessions), so leave the time limits off. Being offline never signs a player out. Only Sign out or a refused renewal does.
