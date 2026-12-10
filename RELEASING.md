# SmartHub release conventions

SmartHub 1.1.0 discovers addons from manifest.json and checks launcher.json during normal updates. The initial launcher must be installed manually; its configuration lives in LOCALAPPDATA/SmartHub.

Every new addon must include its own custom SmartHub icon (PNG, maximum 1024x1024). Publish under icons/<AddonName>.png and include an icon object in the addon's manifest entry with path and sha256. Keep the existing addon entries intact and never reactivate retired SmartAuction without explicit authorization.

For launcher updates, use launcher.json with a newer version, a path releases/SmartHub-X.Y.Z.zip and sha256. ZIP contents must be flat files under smarthub3/, with the required launcher files and matching HUB_VERSION. Alternatively, for an exact base_version use patches with file, before, after, and either text or path under launcher/. Include a full ZIP fallback when possible for older versions. Publish artifacts before advancing the manifest. Test hashes, archive integrity, source syntax and installation/rollback. Do not include user settings or credentials.
