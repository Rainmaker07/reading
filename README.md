# Constellate

A personal iOS app for tracking books and finding new ones. Books carry tags in facets
(genre, tropes, mood, pace, style, setting and more), and the app connects books that share them,
always showing why.

## Layout

- `Constellate/`: the SwiftUI app (iOS 26+, Liquid Glass, SwiftData).
- `Packages/ConstellateCore/`: plain-Swift logic with its own tests: the tag vocabulary,
  similarity engine, taste-map layout, StoryGraph/Goodreads CSV import and Open Library search.
- `ConstellateUITests/`: a UI test that tours the app with sample books and saves screenshots.
- `project.yml`: the Xcode project definition, for [XcodeGen](https://github.com/yonaskolb/XcodeGen).

## Installing with Xcode

`Constellate.xcodeproj` is committed to this repo and kept up to date by CI, so there is nothing to generate.
Pull the branch, open `Constellate.xcodeproj`, then:

1. Select the **Constellate** target, then **Signing & Capabilities**.
2. Choose your **Team**. If Xcode says the bundle identifier is taken, change `app.constellate.Constellate` to something unique.
3. Pick your iPhone and press Run. The app needs iOS 26 or later.

To rebuild the project after editing `project.yml`: `brew install xcodegen`, then `xcodegen generate`.

## App icons

Six icons ship with the app: the original plus five alternates (Lamplight, Night, Bookmark, Shelf, Glow).
Switch between them from the paint palette button on the Library screen.

## CI

`.github/workflows/ios.yml` runs the core tests on Linux and builds and UI-tests the app on
GitHub's Xcode 27 runners. It only runs when started from the Actions tab or when a pushed
commit message contains the run marker. Every run generates `Constellate.xcodeproj`, commits it back to
the branch if it changed, and uploads it as the `Constellate-xcodeproj` artifact. Screenshots from the UI test
are printed in the log and uploaded as an artifact.
