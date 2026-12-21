# Changelog

## [1.0.1](https://github.com/c0d3ster/nightlight/compare/v1.0.0...v1.0.1) (2026-12-21)


### Bug Fixes

* **plugin:** clear directory scan findings that don't depend on verification ([1f404f5](https://github.com/c0d3ster/nightlight/commit/1f404f5d9622db314d89cb94a66a92b1c8eaa47f))
* **plugin:** drop the network field the directory refuses ([99c16f4](https://github.com/c0d3ster/nightlight/commit/99c16f4fb8505e31b4683eaa76827d5450441245))
* **plugin:** move the plugin into plugin/ so the directory scans only what installs ([8a84b31](https://github.com/c0d3ster/nightlight/commit/8a84b31b0d6804b152fd692fca048fa7f6ec9ee5))
* **skills:** drop the guard hook so the plugin directory can accept nightlight ([bc86048](https://github.com/c0d3ster/nightlight/commit/bc860486c2dd3e2376e77a485ea62050a9814d62))

## [1.0.0](https://github.com/c0d3ster/nightlight/compare/v0.1.0...v1.0.0) (2026-12-19)


### Bug Fixes

* **gitignore:** ignore .env.* files, keeping .env.example ([7ddd153](https://github.com/c0d3ster/nightlight/commit/7ddd15340c70de0d656e2a2a2383b5c7ce9b5806))
* **guard:** block the call when lib/guard.sh can't run ([02b72cd](https://github.com/c0d3ster/nightlight/commit/02b72cd4f64a2329cf579ff15197b1cd21955985))
* **guard:** catch bash -lc and other combined -c flags (addresses code review) ([0e80036](https://github.com/c0d3ster/nightlight/commit/0e800361de13ff4193ca57b4c14ad714057a6f0b))
* **guard:** catch commands hidden behind &, $(...), bash -c and env prefixes ([7f9b464](https://github.com/c0d3ster/nightlight/commit/7f9b464ed79132236625737adeace8742d744e94))
* **linear-key:** keep LINEAR_API_KEY out of the sessions overnight starts ([66d76a7](https://github.com/c0d3ster/nightlight/commit/66d76a7950115ff86821d84a287fd31cd240b8c2))
* **linear:** use the Linear MCP server's current tool names ([ce7cdd9](https://github.com/c0d3ster/nightlight/commit/ce7cdd9fb3214e068bdca797914d4314711c9abe))
