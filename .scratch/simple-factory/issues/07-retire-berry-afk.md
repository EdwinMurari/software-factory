# 07: Retire berry-afk

**What to build:** After the first ticket set lands through the new factory, the `berry-afk` command and its install are removed from Berry. Old run folders stay on disk, untouched.

**Blocked by:** 06

**Status:** ready-for-human

- [ ] `berry-afk` is no longer on Berry's `PATH` and its release install is removed
- [ ] Nothing on Berry still calls `berry-afk`
- [ ] Old run evidence is left in place
