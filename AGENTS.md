# Ember: guide for agents and contributors

How to work on Ember's code, for a person or a coding assistant.

## Interface: paper_clay first

Ember's look and its way of speaking come from the shared
[`paper_clay`](https://github.com/ElliotCheung/paper_clay) package, which Imprint, Folio, Platen,
Ember and Palimpsest all build on. Its README is the reference: the four ways in and what each
holds, which piece to use when, and how the apps speak. Build on it before building anything here.

1. **Look there first.** Before writing a widget, a dialog, a colour, a gap, a text style or a
   message surface, look for it in paper_clay: `window.dart` holds the look, the pieces and the
   window (`lib/ui/theme.dart` passes it on to every file here), and `assistant.dart` anything an
   assistant did, asks or proposes. If it is there, use it as it is.
2. **Do not copy and adjust.** A copy here drifts, and then there are two. If a piece is close but
   not right, change it in paper_clay, with a new optional argument that leaves the other apps as
   they were. Its public API is frozen: nothing there is renamed or removed.
3. **No raw values.** Colours come from `Tokens` and `KitTokens`, sizes from `Metrics`, text styles
   from `context.body`, `context.caption`, `context.serif(…)` and the rest. A hex colour or a bare
   `fontSize` in app code means something is missing in paper_clay.
4. **New, and only Ember needs it:** build it here from those tokens, and keep it here.
5. **A second app needs it too:** move it to paper_clay, with tests and a changelog line, then
   delete the copy here.
6. **Words** follow "Voice" in the paper_clay README: plain words, a button says what it does,
   always a way back, ask only before what cannot be undone, no blame, quiet when all is well,
   honest about a guess, the owner decides.
7. **Move on purpose.** `pubspec.yaml` pins paper_clay to a tag. Move to a newer tag in a change of
   its own, and let `flutter pub get` write `pubspec.lock`. Do not edit the lock by hand, and do
   not vendor or fork the package to get round it.

The window is paper_clay's too: `lib/ui/shell.dart` says what is in the sidebar, what the search finds
and which page is open, and `PaperWindow` does the rest. A key is written `Ctrl K` everywhere, and
`AppKeys` makes a Mac's of it.

Still Ember's own, until a second app needs them: `Stat` and `Sparkline` in
`lib/ui/widgets/common.dart` (and `TileGrid` there, until paper_clay's is put right), the drawings
in `lib/ui/widgets/`, and the pages themselves.
