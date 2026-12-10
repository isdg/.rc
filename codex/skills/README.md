# Standalone Codex skills

Give each skill its own directory with a `SKILL.md` entrypoint. Bootstrap
links each skill directory into `~/.agents/skills`.

The shared `isg-skills` package is maintained under
[`claude/skills-plugin`](../../claude/skills-plugin). Codex and Claude
Code read the same skill files through their respective manifests. Add
shared workflows to that package and keep this directory for standalone
Codex skills.
