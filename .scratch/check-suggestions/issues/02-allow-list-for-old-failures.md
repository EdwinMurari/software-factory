# 02: Allow list for old failures

**What to build:** When a suggested rule fails on old code at the landed commit, the patch carries an allow list of the old places. The check then passes on the landed commit and still blocks a new failure. The suggestion gets the state `ready-with-old-failures`, and the data file and the text report list the old places. See "Old failures and the allow list" in [the spec](../spec.md).

**Blocked by:** 01

**Status:** ready-for-agent

- [ ] The builder prompt tells the builder to add an allow list, as data next to the rule, when the rule fails on old code
- [ ] The data file records each old place and the count for a suggestion with an allow list
- [ ] A suggestion that is red, and green only because of its allow list, gets the state `ready-with-old-failures`
- [ ] The red proof still fails at the finding's commit with the allow list applied, because the fixed place is not on the list
- [ ] A suggestion whose allow list names the place of its own finding is `unproven`
- [ ] The text report shows the old places and their count
- [ ] The factory's test file proves these cases with a fake builder: a rule with two old failures and an allow list, and an allow list that hides the finding
- [ ] The glossary describes the term "allow list"

## Notes

- The form of the allow list depends on the tool of the project. The factory checks only the proof results and the recorded places.
