# Curfew website visual identity

The current Astro site uses `landing/src/layouts/Experience.astro` for the
landing, Download, Support, and legal pages. Reusable colors, typography,
controls, landscape treatment, and motion live in `landing/public/site-assets/design/`;
the page layout and responsive composition live in `landing/public/curfew.css`.
The legal text was moved intact into `landing/src/content/` so presentation can
change without silently rewriting policy.

The opening says what happens: you choose your work hours, and your Mac locks when they end. The page shows enforcement first, then weekly
schedules and flexibility, followed by Sync/MCP, FAQ, and a closing landscape.
Curfew Plus is explicitly coming soon and covers cross-platform end-to-end encrypted sync
(previewed during the Curfew Account and Android beta) and widgets. Curfew for Android
(Android 13+) is presented as open source and in beta on GitHub while Google Play release
is underway. State availability once per page: under the opening button,
in the Plus section, and in the lede of Download. Buttons that lead to Download say Get Curfew until
a public download exists.
The Security page states each boundary in plain words and names the algorithms and protocols behind it
(AES-256-GCM, HKDF-SHA256, P-256, HPKE, OAuth 2.1 with PKCE), including 5-minute freshness for
sensitive actions, Android Keystore parity, local Wi-Fi nearby unlock encryption, and Android limits,
because people use it to decide whether to trust Curfew. Check every claim against the source. It leaves out names that only describe our own
code, such as AAL2, Better Auth and the coordinator. Support is organized by problem, with the first
fix on the page and a link to the full guide. The former standalone
MCP fixture has been removed because it was not a real assistant conversation;
reintroduce an image only after an actual host interaction is captured.

The shared design is a public source package that can be consumed by the
account experience, but this change does not deploy or alter account backend
behavior. Account navigation still requires its hosted route to be verified.

Validation: `pnpm --dir landing site:check`, the website browser acceptance
suite, and mobile/desktop light/dark visual review. These checks cover source,
rendering, and layout; they do not prove hosted account sign-in or an MCP lock.
Rollback is the previous website commit and its verified static artifact.

The home page leads directly from navigation into the product introduction.
Policy dates, change notices, and version history belong on the policy pages;
footer links keep them accessible. Fragment links use native scrolling so late
webfont layout changes do not strand the requested section outside the viewport.
Browser acceptance covers the Plus deep link with delayed font responses and
home/footer keyboard navigation at desktop and narrow widths.

Purchase-page configuration lives in TypeScript under `landing/src/lib/` and
is checked by Astro and the shared TypeScript lint rules. Production activation
links open Curfew; staging and local links open the canonical Curfew Dev scheme.
The browser acceptance suite checks both deployment modes. Node test and
configuration files retain their existing module format.

The marketing and Support guide links now open the published Mintlify project
at `curfew.mintlify.site/docs`. Staging and production serve
the published guides at `/docs`. `docs.html` and `mcp.html` only send visitors there. The old HTML
guide and its separate stylesheet are gone, so the guides have one source. Mintlify navigation includes installation, scheduling,
exceptions, accounts, and MCP setup. The account guide follows the live
email-first recovery flow and introduces recovery codes only after a user
selects that available method. Roll back this routing change with the previous
landing and docs commit. This does not change authentication or device
enforcement.

The home page publishes schema.org structured data: a `SoftwareApplication`
for the free macOS app and a `FAQPage`. `landing/src/lib/structured-data.mjs`
builds the FAQ from the page's own `<details>` blocks, so an edited answer
updates the structured data with it. Only the home page publishes the graph,
because search engines require FAQ data to match visible content. Add a paid
offer only once Curfew Plus is on sale. `landing/tests/unit/structured-data.test.mjs`
checks the graph against the page.
