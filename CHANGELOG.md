# Changelog

All notable changes to this project are documented here. The project
follows [Semantic Versioning](https://semver.org).

## Unreleased

- Source that is too long, too deeply nested, or too large to lay out
  throws `MermaidError.Kind.limitExceeded` instead of hanging or
  exhausting memory. `LayeredLayout.compute` now throws.
- The same source always produces the same layout; subgraph order used to
  depend on the process's hash seed.
- Ordering a layered graph takes time proportional to the layers that
  moved, not the whole graph for every layer.
- Links from inside a subgraph to one that encloses it, and repeated
  subgraph ids, no longer hang.
- Extreme numbers in source or configuration no longer crash.
- Bitmaps are capped at 25 million pixels by default (`maxPixels`).

## 0.1.4

- Project files for open source: security policy, changelog, issue and
  pull request templates.
- Test fixtures use neutral example content.

## 0.1.3

- Edges run straight through their labels when their column crosses the
  label, instead of jogging to the label's center.
- Gaps between ranks grow when edges travel far sideways, so those edges
  are drawn as steep curves rather than near-flat diagonals.

## 0.1.2

- Long edges' bends line up in straight columns, removing wobble.

## 0.1.1

- Long edges no longer zig-zag (and loop) around clusters.
- A literal `\n` in a label breaks the line.

## 0.1.0

- Initial release: native parsing, layout and rendering of every Mermaid
  diagram type, with SVG, CGImage/PNG and SwiftUI output.
