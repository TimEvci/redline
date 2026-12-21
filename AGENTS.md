# Redline

Redline lets a coding agent ask a human for a review. The agent posts an image, the human draws on it with Apple Pencil, and the agent gets the annotated image and stroke data back.

## Check

Check command: `bun run check`

Deploys: a merge ships nothing. TestFlight and App Store builds are uploaded by hand, and each upload is a stop.

`bun run check` runs typecheck, lint and tests. The tests also enforce the repo rules: no `any`, comments start with `Why:`, no personal data, and docs in sync with the code.

CI runs on Linux and does not build iOS. For iOS changes, also run `cd ios && xcodegen generate && xcodebuild -project Redline.xcodeproj -scheme Redline -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`. `ios/project.yml` is the source; the Xcode project is generated.
