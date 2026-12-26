# Changelog

## [1.0.0](https://github.com/c0d3ster/nightlight/compare/v0.1.0...v1.0.0) (2026-12-26)


### Features

* **discover:** finish draft PRDs and add missing units to existing ones ([3d957e6](https://github.com/c0d3ster/nightlight/commit/3d957e679fa992b013a9ef69c5a95bcc227599df))
* **linear:** run Linear mode on the MCP login alone, with no API key ([dea4d15](https://github.com/c0d3ster/nightlight/commit/dea4d156ff45ca12b1b594c466cda9dacda63a4c))
* **plan:** plan finished PRDs directly, make discover the deep scan ([b560bd3](https://github.com/c0d3ster/nightlight/commit/b560bd36d6254b07a46a604b75444d6173e49eee))
* **write-prd:** finish draft PRDs here instead of in discover ([ce688e7](https://github.com/c0d3ster/nightlight/commit/ce688e7352f617d68f3b4b90e336b0b8f1dc78c1))


### Bug Fixes

* **gitignore:** ignore .env.* files, keeping .env.example ([7ddd153](https://github.com/c0d3ster/nightlight/commit/7ddd15340c70de0d656e2a2a2383b5c7ce9b5806))
* **guard:** block the call when lib/guard.sh can't run ([02b72cd](https://github.com/c0d3ster/nightlight/commit/02b72cd4f64a2329cf579ff15197b1cd21955985))
* **guard:** catch bash -lc and other combined -c flags (addresses code review) ([0e80036](https://github.com/c0d3ster/nightlight/commit/0e800361de13ff4193ca57b4c14ad714057a6f0b))
* **guard:** catch commands hidden behind &, $(...), bash -c and env prefixes ([7f9b464](https://github.com/c0d3ster/nightlight/commit/7f9b464ed79132236625737adeace8742d744e94))
* **linear-key:** keep LINEAR_API_KEY out of the sessions overnight starts ([66d76a7](https://github.com/c0d3ster/nightlight/commit/66d76a7950115ff86821d84a287fd31cd240b8c2))
* **linear:** page issue reads by hasMore, not totalCount ([dba44fd](https://github.com/c0d3ster/nightlight/commit/dba44fdea29d87d701e2a26cbd9f93ed1bbd0390))
* **linear:** use the Linear MCP server's current tool names ([ce7cdd9](https://github.com/c0d3ster/nightlight/commit/ce7cdd9fb3214e068bdca797914d4314711c9abe))
* **plugin:** clear directory scan findings that don't depend on verification ([1f404f5](https://github.com/c0d3ster/nightlight/commit/1f404f5d9622db314d89cb94a66a92b1c8eaa47f))
* **plugin:** drop the network field the directory refuses ([99c16f4](https://github.com/c0d3ster/nightlight/commit/99c16f4fb8505e31b4683eaa76827d5450441245))
* **plugin:** move the plugin into plugin/ so the directory scans only what installs ([8a84b31](https://github.com/c0d3ster/nightlight/commit/8a84b31b0d6804b152fd692fca048fa7f6ec9ee5))
* **skills:** drop the guard hook so the plugin directory can accept nightlight ([bc86048](https://github.com/c0d3ster/nightlight/commit/bc860486c2dd3e2376e77a485ea62050a9814d62))
