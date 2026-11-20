# 03: Apply choices with `factory checks`

**What to build:** A new command, `factory checks <set> --accept <ids> --fix-old <ids> --ticket <ids> --reject <ids>`, applies the user's choices. It commits accepted patches to `main` after the fast check passes, writes one new ticket set for clean-up and ticket choices, and records rejected classes in a project file that later runs give to the builder. See "`factory checks` command" in [the spec](../spec.md).

**Blocked by:** 02

**Status:** ready-for-agent

- [ ] The command refuses a main checkout that is not clean, an unknown ID, an ID in two options and a choice that the state of the suggestion does not permit
- [ ] The command takes the landing lock, so it cannot run during a landing
- [ ] For each `--accept` ID, the command applies the patch with a three-way merge, runs the fast check and makes one commit that names the class and the ticket set
- [ ] If a patch does not apply or the fast check fails, the command undoes that patch, reports the ID and the reason, and continues with the next ID
- [ ] `--fix-old` does the same as `--accept` and adds a ticket that removes the old places and their allow list entries
- [ ] `--ticket` adds a ticket that builds the suggestion, with the rule, the findings and the proof results
- [ ] All tickets from one call go into one new ticket set with a spec, and `factory run` accepts that set
- [ ] `--reject` adds the class to the project's rejected-classes file with the date and the source ticket set, and commits the file
- [ ] The command records the result of each ID in the ticket set, and a second call does not apply or record an ID twice
- [ ] The command exits non-zero if any ID failed, and prints one line for each ID
- [ ] A later run gives the rejected-classes file to the builder in the `checks` stage
- [ ] The factory's test file proves these cases in a throwaway repo: accept, a failing patch that is skipped, fix-old with its ticket set, ticket, reject, a repeated call and a later run that reads the rejections
- [ ] The README, the usage text and the glossary describe the command and the term "rejected class"

## Notes

- Use the existing fast check call and the existing landing lock. Do not add a second way to commit to `main`.
