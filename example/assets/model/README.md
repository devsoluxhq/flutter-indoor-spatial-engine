This example intentionally contains no model.

Before enabling `_configured` in `lib/main.dart`, add an externally generated and verified:

- `lingbot.ort`
- `lingbot.ort.metadata.json`
- `lingbot.contract.json`

Then add those exact files to `example/pubspec.yaml` and replace the expected model identity/version/SHA-256 constants. Do not use placeholder values in a production build.
