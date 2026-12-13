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

## Building on a Mac

```bash
brew install xcodegen
```

```bash
xcodegen generate && open Constellate.xcodeproj
```

## CI

`.github/workflows/ios.yml` runs the core tests on Linux and builds and UI-tests the app on
GitHub's Xcode 27 runners. It only runs when started from the Actions tab or when a pushed
commit message contains `[run ci]`. Screenshots from the UI test are uploaded as an artifact.
