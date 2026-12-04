# Redline

Redline lets a coding agent ask a human for a review. The agent posts an image, the human draws on it with Apple Pencil, and the agent gets the annotated image and stroke data back.

## Check

Run `bun run check`: typecheck, lint and tests. The tests also enforce the repo rules: no `any`, comments start with `Why:`, no personal data, and docs in sync with the code.

CI runs on Linux and does not build iOS. For iOS changes, also run `cd ios && xcodegen generate && xcodebuild -project Redline.xcodeproj -scheme Redline -destination 'generic/platform=iOS' build`. `ios/project.yml` is the source; the Xcode project is generated.

## Docs

`docs/decisions.md` holds the "why not X" decisions. `docs/architecture.md` holds the system and lifecycle diagrams. User docs are `README.md` and `docs/reference.md`. Product UI rules are in `DESIGN.md`.
