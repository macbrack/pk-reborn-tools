# Change fragments

A PR that changes what players get (`patch/`, `tools/build.rb`) adds one file here, named after its topic:

```
---
bump: minor
---
- One line per change, written for players.
```

`patch` is a fix or tweak, `minor` a new feature, `major` a change that breaks existing installs or saves. Never edit
`version.json` or add a `CHANGELOG.md` heading: the `release` workflow does both.
