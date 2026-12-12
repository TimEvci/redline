# Redline

Redline is an iPad app for reviews in T3 Code. You draw on an image with Apple Pencil and talk. Redline sends the marked image and your words to a T3 Code thread and shows the agent's reply.

## Check

Run `bin/check`. It runs the Swift tests in `ios/Package.swift` on macOS, then a generic iOS build of the app. It builds in a scratch folder and does not touch `ios/Redline.xcodeproj`. The tests also enforce the repo rules: comments start with `Why:`, no personal data, theme fonts and colours, docs that point to real files, and no TypeScript or Bun.

`ios/project.yml` is the source of the Xcode project. `ios/Tests/RedlineT3` links the app's T3 sources into the test package. To test another app file, link it there and add it to the tests.
