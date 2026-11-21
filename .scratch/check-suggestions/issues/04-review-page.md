# 04: Review page

**What to build:** The `checks` stage renders one standalone HTML page from the data file and publishes it as a private Berry artefact. Each suggestion is a card with tick boxes for its permitted choices. The page builds the `factory checks` command from the ticked choices. `factory status` shows the link. See "Review page" in [the spec](../spec.md).

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] The factory renders the page from the data file with one fixed template, and the builder writes no HTML
- [ ] The page is one HTML file with inline CSS and JavaScript, with no network call, no browser storage and no form submit
- [ ] The first line gives the number of suggestions and a time estimate for the review
- [ ] Each card shows the class, the finding count, the findings, the fix that worked, the rule, the error message, the red and green results and, where they exist, the old places with their count
- [ ] Each card offers only the choices that its state permits, and an `unproven` card shows a warning
- [ ] At most five cards show at first, sorted by finding count, and one control shows the rest
- [ ] The command text updates when a tick box changes, names the ticket set and matches the form that `factory checks` accepts
- [ ] The command is selectable text, and the copy button is an addition that can fail with no error on the page
- [ ] The page is readable at phone width and in light and dark colour schemes
- [ ] The factory publishes the page with the File Publisher helper, with the project and the ticket set in the title, and records the artefact ID and URL in the evidence
- [ ] A retry of the stage replaces the same artefact ID
- [ ] If publishing fails, the stage ends with a warning, the page stays in the evidence folder and `factory status` gives its path
- [ ] A run with no suitable findings publishes no page
- [ ] `factory status` shows the page URL when the stage passed
- [ ] The factory's test file proves these cases with a fake publish helper: the page content for four states, the five-card limit, the command text for a set of choices, a failed publish and a retry that replaces the ID
- [ ] The proof on Berry publishes one real page and reads it back at its private URL

## Notes

- The artefact viewer runs HTML in a sandbox with an opaque origin. Read `services/file-publisher/ARTEFACTS.md` in the Berry workspace for the limits and the publish command.
- On Berry the helper needs `--local`. On the Mac it does not.
- Tickets 02 and 03 can run at the same time as this ticket, so their code can be absent here. Take the `ready-with-old-failures` state, the old places and the form of the `factory checks` command from the spec, not from their code.
