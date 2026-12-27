# Tanda-Workforce-MCP-Server

A TypeScript MCP server that lets Claude read Martinez Cleaning's workforce
data, and change it in four guarded cases. Domain words are in `CONTEXT.md`.
The Martinez team knows this system as "Workforce": use that name in anything
they see, and "Tanda" only in code and developer docs.

## Working here

- Before pushing:
  `npm run lint && npx tsc --noEmit && npm test -- --ci && npm run build`
- Building an issue: follow `.claude/skills/pick-up-issue`, from the branch
  through staging to production.
- Reviewing: `CODING_STANDARDS.md`. Anything about auth, scopes or personal
  data: read `docs/SECURITY.md` first.
- Never commit or print a token, a pay rate or a real employee's details.

## Gotchas

- **Writes are an allowlist.** The Tanda client refuses every write verb that
  `src/config/writes.ts` doesn't list. Widening it needs Hakeem's sign-off and
  a change to `docs/SECURITY.md` in the same PR.
- **The production service has a misleading name.** In Railway,
  `tanda-mcp-v4-staging` is production and `tanda-mcp-stage` is staging. Check
  `/health` for the commit before testing either one.
- **Old tool names still answer but are hidden.** `src/mcp/tools/aliases.ts`
  maps them to the current tools. Write skills and docs with current names.

## Talking to Hakeem

- He isn't a software engineer. Report coding work in a few lines: the problem,
  the fix, visual proof it works, done or not done, and what is risky. Other
  detail goes in the PR body.
- Refer to issues and PRs by what they're about, not by number alone.

`retro` is Hakeem's to run: never call it from a workflow, Routine or another
skill.
