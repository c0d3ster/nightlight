# nightlight (repo)

The plugin is the `plugin/` folder: that is what installs and the plugin directory get. Its `plugin/CLAUDE.md` holds the session topology and design principles; read it, and `plugin/rules/overnight.md`, before changing the runner, its prompts or the skills. The repo root holds only development files: `test/`, `docs/`, CI and the release setup.

- Run the tests with `bash test/run.sh` (or one file: `bash test/run.sh test/<name>.test.sh`).
- Keep `.claude/settings.json` a copy of `plugin/.claude/settings.json` (a test checks it): sessions started here read the root copy, the runner reads the plugin's.
