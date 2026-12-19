# Changelog

## [1.0.0](https://github.com/c0d3ster/nightlight/compare/v0.1.0...v1.0.0) (2026-12-19)


### Bug Fixes

* **gitignore:** ignore .env.* files, keeping .env.example ([7ddd153](https://github.com/c0d3ster/nightlight/commit/7ddd15340c70de0d656e2a2a2383b5c7ce9b5806))
* **guard:** block the call when lib/guard.sh can't run ([02b72cd](https://github.com/c0d3ster/nightlight/commit/02b72cd4f64a2329cf579ff15197b1cd21955985))
* **guard:** catch bash -lc and other combined -c flags (addresses code review) ([0e80036](https://github.com/c0d3ster/nightlight/commit/0e800361de13ff4193ca57b4c14ad714057a6f0b))
* **guard:** catch commands hidden behind &, $(...), bash -c and env prefixes ([7f9b464](https://github.com/c0d3ster/nightlight/commit/7f9b464ed79132236625737adeace8742d744e94))
* **linear-key:** keep LINEAR_API_KEY out of the sessions overnight starts ([66d76a7](https://github.com/c0d3ster/nightlight/commit/66d76a7950115ff86821d84a287fd31cd240b8c2))
* **linear:** use the Linear MCP server's current tool names ([ce7cdd9](https://github.com/c0d3ster/nightlight/commit/ce7cdd9fb3214e068bdca797914d4314711c9abe))
