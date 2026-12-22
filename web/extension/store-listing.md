# Chrome Web Store listing

This file gives the Curfew release engineer the exact dashboard copy and declarations for the
public release. The engineer must upload the keyless draft first, pin the assigned public key and
item ID in the production package, and submit that replacement with deferred publishing.

## Listing

- Name: `Curfew Browser`
- Summary: `Limits Chrome to the websites you choose during a Curfew work block.`
- Category: `Productivity`
- Language: `English (United States)`
- Homepage: `https://thecurfew.app`
- Privacy policy: `https://thecurfew.app/privacy`

Use this detailed description:

> Curfew Browser adds the website limits from Curfew for Mac to Chrome. During a work block, you can
> open the websites you saved in that block's profile. Any other website is checked on your Mac. If it
> doesn't fit the work, you see a page that says when the block ends. You can start a block by hand,
> from your calendar, from a script, or from a Docket task.
>
> To open a blocked website, type a reason or take the block's one 15-minute break. If you connect
> Docket, you can ask to open a website outside your task: you say what you will do there and what you
> will produce, and an approved request lasts up to 30 minutes. The website's address and your answer
> are sent to Docket.
>
> If you quit Curfew during a block, the website limits still apply until the block's planned end.
> You need the Curfew app for Mac to use this extension. After you add it, you see a setup page with a
> link to the app at https://thecurfew.app/download.

## Single purpose and permissions

Use this single-purpose statement:

> Enforce Curfew's work block website limits on top-level HTTP and HTTPS navigation.

Use these permission justifications:

- `declarativeNetRequest`: Curfew must block a site outside the running work block before the page
  loads, and install higher-priority allow rules for the block's sites.
- Host access for `http://*/*` and `https://*/*`: Curfew applies the same limits to every site a
  user can visit. It does not block or inspect page subresources. To show a blocked site's name,
  it reads that site's home page without cookies at most once a month.
- `tabs` and `webNavigation`: Curfew must identify the blocked top-level tab, show the extension's
  local blocked page, and reopen the requested URL only after access is granted.
- `nativeMessaging`: The extension exchanges versioned policy, review, and heartbeat messages with
  the locally installed Curfew app.
- `storage`: The extension caches the last policy and any pending request so limits stay in force
  across worker suspension, browser restart, or loss of the Curfew app.
- `alarms`: Chrome can suspend the MV3 worker. Alarms refresh policy, expire grants and breaks, and
  restore the policy watcher after the Curfew app restarts.

## Data declarations

Declare handling of website activity because the extension observes top-level destination URLs.
Without Docket, nothing leaves the device: the extension compares each destination with the rules
the local Curfew app publishes. With Docket connected, a request for an unknown destination sends
the normalized origin and path, the current organization and task identifiers, and the user's
answer to Docket and Athena. Normalization removes URL credentials, query strings, fragments, and
default ports.

To show a blocked site by name, the extension requests that site's home page without cookies at
most once a month and keeps only the name it finds on the device. The request carries nothing about
the user.

Declare that Curfew does not sell data, use it for advertising, use it for credit decisions, or
transfer it outside the work-limit purpose. Curfew does not inspect page content or subresources.
It does not persist completed justifications or answers. The local audit log stores only the
hostname, decision, and scope kind.

## Distribution and review

Choose `Public` distribution and deferred publishing, so the app and the help page can link to the
listing and people can find it by name. Give the reviewer the notarized Curfew app through the
dashboard's private test-instructions field. No account is needed. Use these instructions:

> Install Curfew from the attached link and open it. In Settings → Work blocks, add a profile named
> Review with the website example.com, and turn on Chrome websites on the same page. Choose
> Start… on the Review profile and pick 25 minutes. In Chrome,
> example.com opens and any other site shows Curfew's blocked page with the block's end time.
