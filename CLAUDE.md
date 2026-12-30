Read HANDOVER.MD first. It has the parts, the rules the owner decided on, how to test, and how to release.

- This is used live in church services. Stable and easy to use come before new features.
- Never commit the update key, `link.json`, `remote.json` or anybody's own slides. This repository is public.
- Never touch `~/Library/Application Support/ProPre2.0` or the ProPre2.0 that is open. Test on a copy: `tests/run.sh`.
- Pushing to `staging` changes the public web page. Ask before pushing, merging or publishing a release.
