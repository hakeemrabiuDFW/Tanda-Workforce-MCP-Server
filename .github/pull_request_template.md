<!-- The merge gate (.github/scripts/gate.sh) requires every heading below, and the pr-intent check requires a filled-in ## Intent block. -->

## Summary

Closes #

What changed and why, in a few lines.

## Intent

<!-- The pr-intent check (.github/scripts/pr-intent.sh) fails the PR until every line below is filled in. -->
**Type:** feature | bugfix | ci | codebase
**Issue:** #
**Serves:** #
**Users get:** <who> can now <do what>, in one sentence
**Proven by:** <the test, screenshot, smoke or live run that shows it works for users>

## Evidence

- [ ] `npm run lint`, `npx tsc --noEmit`, `npm test`, `npm run build` pass locally
- [ ] Tests added for the change, including the failure path
- Staging live test (after merge to `staging`): result of `npm run smoke` and the issue's acceptance check

## Merge Danger

**Door:** one-way / two-way (can this be rolled back by redeploying the previous image?)

**Blast Radius:** which tools, env vars or users are affected if this is wrong
