# Player accounts

Accounts use [Supabase](https://supabase.com/docs/guides/auth) with Sign in with Apple and a 6-digit email code. They stay off until both values below are filled in. Until then the app shows no sign-in buttons and works without an account.

Don't release a build with accounts on yet. Saving debriefs and settings to the account isn't built, and neither is deleting an account in the app, which [Apple requires](https://developer.apple.com/support/offering-account-deletion-in-your-app).

## 1. Supabase project

1. Create a project at supabase.com.
2. Copy the project URL and the **publishable** (or legacy **anon**) key into `ApexAccountURL` and `ApexAccountKey` in Info.plist. These two are safe in a public repository. Never put the secret or service role key in this repository or the app.

## 2. Email codes

1. Connect your own email service under custom SMTP. Supabase's built-in sender [only reaches your project's team members](https://supabase.com/docs/guides/auth/auth-smtp) and allows very few messages, so it works for your own first test only.
2. Put `{{ .Token }}` in both the **Magic link or OTP** and **Confirm sign up** templates and [remove the links](https://supabase.com/docs/guides/auth/auth-email-passwordless). The app only accepts the 6-digit code.

## 3. Sign in with Apple

1. In Xcode, select the Apex target, then Signing & Capabilities, and add **Sign in with Apple**. It isn't in the project yet because it can stop the app from signing on an Apple account without that capability.
2. In Supabase, open Authentication, Providers, Apple and add the app's bundle ID to **Client IDs**. The app [needs no secret key](https://supabase.com/docs/guides/auth/social-login/auth-apple).

## Staying signed in

The session is kept in the iPhone's Keychain and renewed when the app opens. Supabase sessions [don't expire by default](https://supabase.com/docs/guides/auth/sessions), so leave the time limits off. Being offline never signs a player out. Only Sign out or a refused renewal does.
