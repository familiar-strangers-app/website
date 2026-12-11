# Ticket 05: direct table reads the current app makes

Listed before the read rules change, from `main` at `542ff1e` (`grep -n ".from('<table>')" docs/app/*.js docs/*.js`).
Writes (insert, update, delete) are listed only where they read back a row. `docs/*.js` (the website) reads none of these tables.
The public pages (`card.js`, `event.js`, `business.js`, `claim.js`, `email.js`, `help.js`) read none of them directly; they go through functions.

"Member" below means the screen only runs once `me` (your own profile) has loaded: `render()` returns early when there's no profile.
"Before a profile" means the screen also runs for a signed-in person who hasn't saved a profile yet.

## profiles
| file:line | what | who |
|---|---|---|
| app.js:5158 | `loadMe`: your own row (`eq('id', uid)`) | anyone signed in, before a profile too (must keep working: it's how the app knows there's no profile yet) |
| app.js:422 | first save: `insert(row)`, no read back | before a profile |
| app.js:669 | `profileByHandle` | member |
| app.js:675 | `profilesById` | member |
| app.js:980 | member page | member |
| app.js:2623 | everyone in a group | member |
| app.js:4638 | a contact's card, passed on | member |

## events
| file:line | what | who |
|---|---|---|
| app.js:864, 904, 1002 | titles for your history and a member's page | member |
| app.js:1152-1154, 1169 | your events (host, organizer, business admin) | member |
| app.js:2039, 2057 | events lists | member |
| app.js:3108, 3141, 3168, 3184-3188 | events pages, calendar, map | member |
| app.js:3460-3461 | one event (`select('*')`, includes the street address) | member |
| app.js:3796, 3874 | a business's events; a series' first night | member |

## rsvps
| file:line | what | who |
|---|---|---|
| app.js:861, 2040, 3142, 3171, 3829 | your own RSVPs | member |
| app.js:3467 | an event's RSVPs | member |
| app.js:3532 | your RSVP after saving it | member |

## business_members (teams)
| file:line | what | who |
|---|---|---|
| app.js:993 | a member's teams, on their page | member |
| app.js:1147, 2396, 3174, 3668 | your own teams | member |
| app.js:1918 | your role on a series' business | member |
| app.js:3792 | a business's team | member |
| wire_sender.js:61 | your own teams | member |

## businesses
| file:line | what | who |
|---|---|---|
| app.js:692 | the business list for the work emails editor | **before a profile too** (first-time setup shows the work section) |
| app.js:713, 719 | making a business page and reading it back | member (first-time setup makes it after the profile is saved) |
| app.js:658 | your work faces' businesses (`loadMyWork`) | member |
| app.js:665, 2152, 2428, 3136 | find a business by handle | member |
| app.js:1001, 1175, 1671, 2400, 2688, 3198, 3357-3358, 3549, 3667, 3787-3795 | names, pages, lists | member |
| places.js:37 | venue finder | member |
| wire.js:150, wire_sender.js:77 | wire pages | member |

## event_organizers, event_series
| file:line | what | who |
|---|---|---|
| app.js:1146, 3173, 3468 | organizers | member |
| app.js:1914, 3471 | a series | member |

## work_emails (work cards)
| file:line | what | who |
|---|---|---|
| app.js:656, 691 | your own work emails (own-row rule, unchanged) | member |
| app.js:994 | `rpc('member_work')`: another member's work faces | member |
